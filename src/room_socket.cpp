#include "room_socket.hpp"
#include "media_transport.hpp"
#include "tls_identity.hpp"

#include <QJsonDocument>
#include <QLoggingCategory>
#include <QSslServer>
#include <QThread>
#include <QtEndian>
#include <algorithm>
#include <atomic>

namespace {
Q_LOGGING_CATEGORY(connectionLog, "squadspeak.connection", QtWarningMsg)
bool trustedLocalErrors(const QList<QSslError>& errors) {
    // Device keys and room admission establish trust. Never waive expiry,
    // revocation, missing certificates or other validation failures.
    return std::all_of(errors.begin(), errors.end(), [](const auto& error) {
        return error.error() == QSslError::SelfSignedCertificate
            || error.error() == QSslError::CertificateUntrusted
            || error.error() == QSslError::HostNameMismatch;
    });
}

QByteArray frame(const QByteArray& data) {
    QByteArray result(4, '\0');
    qToBigEndian<quint32>(quint32(data.size()), result.data());
    result.append(data);
    return result;
}
}

struct RoomSocket::Flow {
    std::atomic_bool cancelled{false}, paused{false};
    std::atomic<qint64> queued{0}, awaitingRoom{0};
    std::atomic_int barriers{0};
    std::atomic<qsizetype> expected{0};
};

class RoomWire final : public QObject {
    Q_OBJECT
public:
    using Media = squad::MediaTransport;
    QSslSocket* const tls;
    const std::shared_ptr<RoomSocket::Flow> flow;
    std::weak_ptr<Media> audio;
    qint64 nativeBytes = 0;
    QByteArray partial;
    bool probe = false;

    RoomWire(QSslSocket* socket, std::shared_ptr<RoomSocket::Flow> state)
        : tls(socket), flow(std::move(state)) {
        tls->setParent(this);
        tls->setReadBufferSize(2 * RoomSocket::maximumFrame);
        connect(tls, &QSslSocket::readyRead, this, &RoomWire::drain);
        connect(tls, &QSslSocket::encrypted, this, [this] {
            tls->setSocketOption(QAbstractSocket::LowDelayOption, 1);
            emit established(tls->peerCertificate(), tls->peerAddress(), tls->peerPort());
        });
        connect(tls, &QSslSocket::errorOccurred, this, [this](QAbstractSocket::SocketError code) {
            emit failed(code, tls->state(), tls->errorString(), !tls->peerCertificate().isNull());
        });
        connect(tls, &QSslSocket::disconnected, this, [this] {
            drain();
            emit ended();
        });
        connect(tls, &QSslSocket::encryptedBytesWritten, this, [this] { updateBacklog(); });
    }

    // One counter covers both queued UI writes and native TLS buffers. Moving
    // bytes between them must never lose a screen producer's wake-up.
    void updateBacklog(qint64 reserved = 0) {
        const auto now = tls->bytesToWrite() + tls->encryptedBytesToWrite();
        const auto delta = now - std::exchange(nativeBytes, now) - reserved;
        const auto before = flow->queued.fetch_add(delta);
        if (before >= RoomSocket::screenWindow && before + delta < RoomSocket::screenWindow) emit writable();
    }
    void write(const QByteArray& bytes, qint64 reserved = 0) {
        if (flow->cancelled || !tls->isEncrypted()) return;
        if (tls->write(bytes) != bytes.size()) { tls->abort(); return; }
        updateBacklog(reserved);
    }

    void drain() {
        // Never accumulate arbitrary data in the UI event queue. Backpressure
        // belongs on the native socket. A pending roster/leave/ban is a barrier.
        constexpr auto budget = 2 * RoomSocket::maximumFrame;
        QByteArray batch;
        bool barrier = false;
        while (!flow->cancelled) {
            // TLS records can be smaller than one room frame. Reading just
            // the prefix and waiting for the full frame leaves Qt's encrypted
            // buffer full, preventing the next readyRead under backpressure.
            if (tls->bytesAvailable() && partial.size() < budget)
                partial.append(tls->read(budget - partial.size()));
            if (partial.isEmpty()) break;
            auto count = partial.size();
            if (!probe) {
                if (count < 4) break;
                const auto size = qFromBigEndian<quint32>(partial.constData());
                if (!size || size > RoomSocket::maximumFrame) { tls->abort(); return; }
                if (count < size + 4) break;
                count = size + 4;
            }
            if (flow->awaitingRoom + batch.size() + count > budget) {
                flow->paused = true;
                if (!batch.isEmpty() || flow->awaitingRoom + count > budget) break;
                flow->paused = false;
            }
            auto bytes = count == partial.size() ? std::exchange(partial, {}) : partial.first(count);
            if (!partial.isEmpty()) partial.remove(0, count);
            // Keep control frames ordered across the room dispatcher. Only
            // heartbeat traffic can safely pass without a routing decision.
            if (!barrier && !flow->barriers && !flow->expected && !audio.expired() && quint8(bytes[4]) < 0x80) {
                const auto message = QJsonDocument::fromJson(bytes.mid(4)).object();
                const auto type = message.value("type").toString();
                if (type == "media") {
                    const auto kind = message.value("kind").toString();
                    // A client may bind only its authenticated voice. A host
                    // relays the roster's sources. All other signalling stays
                    // in order with admission, roster updates and revocation.
                    const bool binding = kind == "source" && (tls->mode() == QSslSocket::SslClientMode
                        || message.value("id") == TlsIdentity::peerId(tls->peerCertificate()));
                    if (binding || kind == "sourceAck" || kind == "frame") {
                        if (const auto link = audio.lock()) {
                            if (!link->receive(message)) { tls->abort(); return; }
                            continue;
                        }
                    }
                }
                barrier = type != "ping" && type != "pong" && type != "audioAck" && type != "audioProbe";
            } else barrier = true;
            if (batch.isEmpty()) batch = std::move(bytes);
            else batch.append(bytes);
        }
        if (!batch.isEmpty()) {
            flow->awaitingRoom += batch.size();
            if (barrier) ++flow->barriers;
            emit received(batch, barrier);
        }
    }

signals:
    void received(const QByteArray& bytes, bool barrier);
    void established(const QSslCertificate& certificate, const QHostAddress& address, quint16 port);
    void rejected();
    void failed(QAbstractSocket::SocketError code, QAbstractSocket::SocketState state, const QString& error, bool certificate);
    void ended();
    void writable();
};

RoomSocket::RoomSocket(QObject* parent, QThread& worker, QSslSocket* socket)
    : QObject(parent), flow_(std::make_shared<Flow>()), wire_(new RoomWire(socket, flow_)) {
    connect(&worker, &QThread::finished, wire_, &QObject::deleteLater);
    connect(this, &QObject::destroyed, wire_, &QObject::deleteLater);
    connect(wire_, &RoomWire::established, this, [this](const QSslCertificate& cert, const QHostAddress& addr, quint16 port) {
        if (!open_) return;
        setProperty("squadTlsSeen", true);
        certificate_ = cert;
        address_ = addr;
        port_ = port;
        state_ = QAbstractSocket::ConnectedState;
        emit encrypted();
    }, Qt::QueuedConnection);
    connect(wire_, &RoomWire::rejected, this, [this] {
        if (!open_) return;
        setProperty("squadTlsSeen", true);
        emit identityRejected();
    }, Qt::QueuedConnection);
    connect(wire_, &RoomWire::failed, this, [this](auto code, auto state, const QString& error, bool certificate) {
        if (!open_) return;
        if (certificate) setProperty("squadTlsSeen", true);
        state_ = state;
        error_ = error;
        emit errorOccurred(code);
    }, Qt::QueuedConnection);
    connect(wire_, &RoomWire::received, this, [this](const QByteArray& bytes, bool barrier) {
        if (!open_) return;
        input_.append(bytes);
        emit readyRead();
        if (barrier) --flow_->barriers;
        flow_->awaitingRoom -= bytes.size();
        if (flow_->paused.exchange(false) && open_)
            QMetaObject::invokeMethod(wire_, &RoomWire::drain, Qt::QueuedConnection);
    }, Qt::QueuedConnection);
    connect(wire_, &RoomWire::ended, this, [this] {
        if (!open_) return;
        state_ = QAbstractSocket::UnconnectedState;
        emit disconnected();
    }, Qt::QueuedConnection);
    connect(wire_, &RoomWire::writable, this, &RoomSocket::writable, Qt::QueuedConnection);
}

RoomSocket::RoomSocket(QObject* parent, QThread& worker, const QSslConfiguration& config,
                       const QString& pin, const QString& prefix, Mode mode)
    : RoomSocket(parent, worker, new QSslSocket) {
    wire_->probe = mode == Mode::Probe;
    auto* tls = wire_->tls;
    tls->setSslConfiguration(config);
    connect(tls, &QSslSocket::sslErrors, wire_, [tls, wire=wire_, pin, prefix](const QList<QSslError>& errors) {
        const auto id = TlsIdentity::peerId(tls->peerCertificate());
        if (!id.isEmpty() && (pin.isEmpty() || id == pin) && id.startsWith(prefix) && trustedLocalErrors(errors))
            tls->ignoreSslErrors(errors);
        else emit wire->rejected();
    });
    wire_->moveToThread(&worker);
}

RoomSocket::~RoomSocket() { flow_->cancelled = true; }

void RoomSocket::connectToHostEncrypted(const QString& address, quint16 port, const QString& host,
                                        QAbstractSocket::NetworkLayerProtocol protocol) {
    state_ = QAbstractSocket::ConnectingState;
    QMetaObject::invokeMethod(wire_, [wire=wire_, address, port, host, protocol] {
        if (!wire->flow->cancelled)
            wire->tls->connectToHostEncrypted(address, port, host.isEmpty() ? address : host, QIODevice::ReadWrite, protocol);
    }, Qt::QueuedConnection);
}

void RoomSocket::bindAudio(const std::shared_ptr<squad::MediaTransport>& media) {
    const auto weak = std::weak_ptr(media);
    QMetaObject::invokeMethod(wire_, [wire=wire_, weak] { wire->audio = weak; }, Qt::QueuedConnection);
    connect(media.get(), &squad::MediaTransport::signaling, wire_, [wire=wire_, weak](QJsonObject message) {
        const auto current = weak.lock();
        if (!current || wire->audio.lock() != current || wire->flow->cancelled) return;
        const auto pending = wire->flow->queued.load();
        if (message.value("kind") == "frame" && pending > maximumQueuedAudio) return;
        message.insert("type", "media");
        const auto body = QJsonDocument(message).toJson(QJsonDocument::Compact);
        if (body.size() > maximumFrame || pending > 4 * maximumFrame) { wire->tls->abort(); return; }
        wire->write(frame(body));
    });
}

qint64 RoomSocket::queuedBytes() const { return flow_->queued; }

qsizetype RoomSocket::expectedTransfer() const { return flow_->expected; }
void RoomSocket::expectTransfer(qsizetype bytes) { flow_->expected = bytes; }

bool RoomSocket::send(std::span<const QByteArray> messages) {
    if (!isEncrypted() || messages.empty()) return false;
    // Transfer every part in one worker turn, preserving the existing wire
    // frames without letting a concurrent microphone split the transfer.
    QByteArray bytes;
    for (const auto& body : messages) {
        if (body.isEmpty() || body.size() > maximumFrame || queuedBytes() + bytes.size() > 4 * maximumFrame) {
            abort();
            return false;
        }
        if (bytes.isEmpty()) bytes = frame(body);
        else bytes.append(frame(body));
    }
    flow_->queued += bytes.size();
    return QMetaObject::invokeMethod(wire_, [wire=wire_, bytes] {
        wire->write(bytes, bytes.size());
    }, Qt::QueuedConnection);
}

void RoomSocket::abort() {
    if (!open_) return;
    flow_->cancelled = true;
    open_ = false;
    QMetaObject::invokeMethod(wire_, [wire=wire_] { wire->tls->abort(); }, Qt::QueuedConnection);
    const auto previous = std::exchange(state_, QAbstractSocket::UnconnectedState);
    if (previous != QAbstractSocket::UnconnectedState) emit disconnected();
}

void RoomSocket::disconnectFromHost() {
    state_ = QAbstractSocket::ClosingState;
    QMetaObject::invokeMethod(wire_, [wire=wire_] { wire->tls->disconnectFromHost(); }, Qt::QueuedConnection);
}

bool RoomListener::listen(QObject* owner, QThread& worker, const QSslConfiguration& config,
                          const QHostAddress& address, quint16 port, int limit, std::function<void(RoomSocket*)> accept) {
    auto server = std::make_unique<QSslServer>();
    server->setMaxPendingConnections(limit);
    server->setSslConfiguration(config);
    server->setHandshakeTimeout(5000);
    QObject::connect(server.get(), &QSslServer::errorOccurred, server.get(), [](QSslSocket* socket, QAbstractSocket::SocketError) {
        qCDebug(connectionLog) << "Incoming TLS handshake ended:" << socket->errorString();
    });
    QObject::connect(server.get(), &QSslServer::sslErrors, server.get(), [](QSslSocket* socket, const QList<QSslError>& errors) {
        if (!TlsIdentity::peerId(socket->peerCertificate()).isEmpty() && trustedLocalErrors(errors))
            socket->ignoreSslErrors(errors);
    });
    if (!server->listen(address, port)) { error_ = server->errorString(); return false; }
    port_ = server->serverPort();
    address_ = server->serverAddress();
    auto* listener = server.release();
    QObject::connect(&worker, &QThread::finished, listener, &QObject::deleteLater);
    QObject::connect(listener, &QSslServer::pendingConnectionAvailable, listener,
        [listener, owner, ui=owner->thread(), accept=std::move(accept), limit, pending=std::make_shared<std::atomic_int>()] {
            while (listener->hasPendingConnections()) {
                auto* socket = qobject_cast<QSslSocket*>(listener->nextPendingConnection());
                if (!socket) continue;
                if (*pending >= limit || !socket->isEncrypted() || TlsIdentity::peerId(socket->peerCertificate()).isEmpty()) {
                    socket->abort(); socket->deleteLater(); continue;
                }
                socket->setSocketOption(QAbstractSocket::LowDelayOption, 1);
                auto* front = new RoomSocket(nullptr, *listener->thread(), socket);
                front->certificate_ = socket->peerCertificate();
                front->address_ = socket->peerAddress();
                front->port_ = socket->peerPort();
                front->state_ = QAbstractSocket::ConnectedState;
                auto* wire = front->wire_;
                front->moveToThread(ui);
                ++*pending;
                // The service joins the worker before its QObject is destroyed.
                // A cancelled handoff must release the unclaimed endpoint too.
                QMetaObject::invokeMethod(owner, [handoff=std::unique_ptr<RoomSocket>(front), pending, accept]() mutable {
                    --*pending;
                    accept(handoff.release());
                }, Qt::QueuedConnection);
                wire->drain();
            }
        });
    listener->moveToThread(&worker);
    return true;
}

#include "room_socket.moc"
