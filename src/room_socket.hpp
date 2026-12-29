#pragma once

#include <QHostAddress>
#include <QSslConfiguration>
#include <QSslSocket>
#include <functional>
#include <memory>
#include <utility>
#include <span>

class RoomWire;

namespace squad { class MediaTransport; }

// The room owns admission and protocol state. Only the network thread ever
// touches a live TLS socket, including certificate checks and orderly EOF.
class RoomSocket final : public QObject {
    Q_OBJECT
public:
    static constexpr qint64 screenWindow = 32768;
    static constexpr qsizetype maximumFrame = 65536;
    static constexpr qint64 maximumQueuedAudio = 128 * 1024;
    enum class Mode { Room, Probe };
    RoomSocket(QObject* parent, QThread& worker, const QSslConfiguration& config,
               const QString& pin = {}, const QString& prefix = {}, Mode mode = Mode::Room);
    ~RoomSocket() override;
    void connectToHostEncrypted(const QString& address, quint16 port, const QString& host = {},
                                QAbstractSocket::NetworkLayerProtocol protocol = QAbstractSocket::AnyIPProtocol);
    void bindAudio(const std::shared_ptr<squad::MediaTransport>& media);
    bool send(std::span<const QByteArray> messages);
    qsizetype expectedTransfer() const;
    void expectTransfer(qsizetype bytes);
    void abort();
    void disconnectFromHost();
    QByteArray readAll() { return std::exchange(input_, {}); }
    QByteArray peek(qsizetype n) const { return input_.first(n); }
    qsizetype bytesAvailable() const { return input_.size(); }
    qint64 queuedBytes() const;
    bool isOpen() const { return open_; }
    bool isEncrypted() const { return open_ && state_ == QAbstractSocket::ConnectedState; }
    auto state() const { return state_; }
    auto peerAddress() const { return address_; }
    auto peerPort() const { return port_; }
    auto peerCertificate() const { return certificate_; }
    auto errorString() const { return error_; }

signals:
    void encrypted();
    void identityRejected();
    void readyRead();
    void writable();
    void disconnected();
    void errorOccurred(QAbstractSocket::SocketError error);

private:
    friend class RoomListener;
    RoomSocket(QObject* parent, QThread& worker, QSslSocket* socket);
    struct Flow;
    friend class RoomWire;
    std::shared_ptr<Flow> flow_;
    RoomWire* wire_;
    QByteArray input_;
    QString error_;
    QHostAddress address_;
    QSslCertificate certificate_;
    quint16 port_ = 0;
    QAbstractSocket::SocketState state_ = QAbstractSocket::ConnectingState;
    bool open_ = true;
};

class RoomListener final {
public:
    bool listen(QObject* owner, QThread& worker, const QSslConfiguration& config,
                const QHostAddress& address, quint16 port, int limit, std::function<void(RoomSocket*)> accept);
    bool isListening() const { return port_ != 0; }
    quint16 serverPort() const { return port_; }
    auto serverAddress() const { return address_; }
    auto errorString() const { return error_; }

private:
    QHostAddress address_;
    quint16 port_ = 0;
    QString error_;
};
