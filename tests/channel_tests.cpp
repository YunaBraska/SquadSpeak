#include "local_channel.hpp"
#include "channel_wire.hpp"
#include "voice_mixer.hpp"
#include "video_codec.hpp"
#include "chat_content.hpp"
#include "license.hpp"
#include "event_wait.hpp"
#include "voice_join.hpp"
#include <QImage>
#include <QCborValue>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QLoggingCategory>
#include <QFutureWatcher>
#include <QPromise>
#if QT_CONFIG(process)
#include <QProcess>
#endif
#include <QThreadPool>
#include <QtEndian>
#include <QBuffer>
#include <cmath>
#include <ctime>
#include <cstdio>
#include <iostream>
#include <thread>
#include <array>
#include <optional>
#include <numbers>
#include <QFile>
#include <QDir>
#include <QJsonDocument>
#include <QCryptographicHash>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>
#if defined(Q_OS_IOS)
#include <qtkeychain/keychain.h>
#include <QGuiApplication>
#endif
#include <QTcpServer>
#include <QTcpSocket>
#include <QSslSocket>
#include <QSslKey>
#include <QSslServer>
#include <QUdpSocket>
#include <QNetworkDatagram>
#include <QNetworkInterface>
#include <QTranslator>
#include <QScopeGuard>
#include <deque>
#include <exception>
#include <memory>
#include <vector>
#include <numeric>
#include <utility>
#include <opus.h>

namespace {
// Sanitizers change scheduling for the host and simulated clients.
// Release builds own the realtime thresholds; both builds verify delivery.
#if defined(__SANITIZE_ADDRESS__)
constexpr bool instrumentedTiming = true;
#elif defined(__has_feature)
constexpr bool instrumentedTiming = __has_feature(address_sanitizer);
#else
constexpr bool instrumentedTiming = false;
#endif

// A port occupied by a different test can be released before we try
// to listen. Only assert exclusions for a complete range held by this fixture.
using UdpRange = std::vector<std::unique_ptr<QUdpSocket>>;
UdpRange reserveUdpRange(int count, const QHostAddress& address) {
    UdpRange held;
    quint16 port = 0;
    for (int attempt = 0; attempt < 65536 - 1024; ++attempt) {
        auto socket = std::make_unique<QUdpSocket>();
        if (socket->bind(address, port, QUdpSocket::DontShareAddress)) {
            port = socket->localPort();
            held.push_back(std::move(socket));
            if (int(held.size()) == count) return held;
        } else {
            if (!port || (socket->error() != QAbstractSocket::AddressInUseError
                && socket->error() != QAbstractSocket::SocketAccessError)) return {};
            held.clear();
        }
        port = port == 65535 ? 1024 : quint16(port + 1);
    }
    return {};
}

struct Device final {
    VoiceSession session;
    LocalChannel channel;
    Device(const QString& path, const QString& name, TlsIdentity identity = TlsIdentity::create(),
           std::function<qint64()> clock = QDateTime::currentMSecsSinceEpoch)
        : session(path + ".session"), channel(session, path + ".channel", std::move(identity), std::move(clock)) {
        if (qEnvironmentVariableIsSet("SQUAD_TEST_TRACE"))
            QObject::connect(&channel, &LocalChannel::stateChanged, &channel, [this, name] { qInfo() << name << channel.status(); });
        if (!session.setUserName(name)) throw std::runtime_error("Fixture name failed");
    }
    bool join(LocalChannel& host) { return channel.join(host.ownId(), "127.0.0.1", host.port()); }
    bool joinAndWait(LocalChannel& host) {
        return waitForMediaAdmission() && join(host) && waitForVoiceJoin(channel, host.ownId());
    }
    bool waitForOfficePresence() {
        // The layout arrives before our own avatar and its build permission.
        return waitForEvents(&channel, &LocalChannel::officeChanged, [&] {
            return channel.office()["people"].toMap().contains(channel.ownId());
        });
    }
    bool listenWithUdp(quint16 firstPort = 0) {
        return listenTestChannel(channel, firstPort);
    }
};
#if QT_CONFIG(process)
int controlledProcess(QCoreApplication& application, std::function<void(const QJsonObject&)> command = {}) {
    std::thread input([&] {
        std::string line;
        while (std::getline(std::cin, line)) {
            const auto request = QJsonDocument::fromJson(QByteArray::fromStdString(line)).object();
            if (request.value("operation") == "stop") break;
            QMetaObject::invokeMethod(&application, [&, request] { if (command) command(request); }, Qt::QueuedConnection);
        }
        QMetaObject::invokeMethod(&application, [&] {
            qInfo() << "Capacity stop requested";
            application.quit();
        }, Qt::QueuedConnection);
    });
    const auto result = application.exec();
    qInfo() << "Capacity event loop stopped";
    input.join();
    return result;
}
#endif
QVariantMap participant(const LocalChannel& channel, const QString& id) {
    for (const auto& entry : channel.participants())
        if (entry.toMap().value("id").toString() == id) return entry.toMap();
    return {};
}

QVariantMap firstGame(const LocalChannel& channel) {
    const auto games = channel.games();
    return games.isEmpty() ? QVariantMap{} : games.constFirst().toMap();
}

QVariantMap lastGame(const LocalChannel& channel) {
    const auto games = channel.games();
    return games.isEmpty() ? QVariantMap{} : games.constLast().toMap();
}
QVariantList memberMessages(const LocalChannel& channel) {
    QVariantList records;
    for (const auto& record : channel.messages())
        if (!record.toMap().contains("event")) records.append(record);
    return records;
}
class DiscoveryChanges final : public QObject {
public:
    DiscoveryChanges(LocalChannel& channel, const QSet<QString>& ids) {
        const auto read = [&channel, ids] {
            std::array<QVariantList, 2> lists;
            for (const auto& value : channel.hosts())
                lists[ids.contains(value.toMap().value("id").toString()) ? 0 : 1].append(value);
            return lists;
        };
        state_ = read();
        connect(&channel, &LocalChannel::hostsChanged, this, [this, read] {
            const auto next = read();
            // Other running apps may legitimately change the directory. Still
            // count every redundant signal when neither set has changed.
            if (next[0] != state_[0] || next[1] == state_[1]) ++count_;
            state_ = next;
        });
    }
    const QVariantList& hosts() const { return state_[0]; }
    qsizetype size() const { return count_; }
    void clear() { count_ = 0; }
private:
    std::array<QVariantList, 2> state_;
    qsizetype count_ = 0;
};
QByteArray voicePacket(double frequency = 440) {
    squad::VoiceMixer encoder(2);
    std::array<float, 1920> samples{};
    for (size_t i = 0; i < 960; ++i) {
        samples[i * 2] = float(0.2 * std::sin(2 * std::numbers::pi * frequency * i / 48000));
        samples[i * 2 + 1] = float(0.1 * std::sin(2 * std::numbers::pi * frequency * 2 * i / 48000));
    }
    return encoder.encode(samples, 48000).first();
}
QByteArray capacityVoicePacket(int channels) {
    const auto application = channels == 1 ? OPUS_APPLICATION_VOIP : OPUS_APPLICATION_AUDIO;
    int error = OPUS_OK;
    std::unique_ptr<OpusEncoder, decltype(&opus_encoder_destroy)> encoder(
        opus_encoder_create(48000, channels, application, &error), opus_encoder_destroy);
    if (!encoder) throw std::runtime_error(opus_strerror(error));
    if (opus_encoder_ctl(encoder.get(), OPUS_SET_BITRATE(channels == 1 ? 32000 : 128000)) != OPUS_OK)
        throw std::runtime_error("Capacity fixture Opus encoder could not be configured");
    std::array<float, 1920> samples{};
    for (size_t frame = 0; frame < 960; ++frame) {
        samples[frame * size_t(channels)] = float(0.1 * std::sin(2 * std::numbers::pi * 440 * frame / 48000));
        if (channels == 2)
            samples[frame * 2 + 1] = float(0.1 * std::sin(2 * std::numbers::pi * 660 * frame / 48000));
    }
    QByteArray packet(4000, '\0');
    const auto bytes = opus_encode_float(encoder.get(), samples.data(), 960,
        reinterpret_cast<unsigned char*>(packet.data()), int(packet.size()));
    if (bytes < 0) throw std::runtime_error(opus_strerror(bytes));
    packet.resize(bytes);
    return packet;
}
QByteArray framedBytes(const QByteArray& data) {
    QByteArray frame(4, '\0');
    qToBigEndian<quint32>(quint32(data.size()), frame.data());
    return frame + data;
}
QByteArray wireFrame(const QJsonObject& object) {
    return framedBytes(QJsonDocument(object).toJson(QJsonDocument::Compact));
}
QNetworkInterface multicastInterface() {
    // A runner can briefly lose its IPv4 address. Wait before joining the group.
    QNetworkInterface selected;
    const auto ready = [&] {
        for (const auto& interface : QNetworkInterface::allInterfaces()) {
            const auto flags = interface.flags();
            if (!flags.testFlag(QNetworkInterface::IsUp) || !flags.testFlag(QNetworkInterface::IsRunning)
                || !flags.testFlag(QNetworkInterface::CanMulticast) || flags.testFlag(QNetworkInterface::IsLoopBack)) continue;
            for (const auto& entry : interface.addressEntries()) {
                if (entry.ip().protocol() != QAbstractSocket::IPv4Protocol) continue;
                selected = interface;
                return true;
            }
        }
        return false;
    };
    return waitForEvents(ready) ? selected : QNetworkInterface{};
}
// Delay encrypted bytes without changing their order on either side of the TLS link.
class DelayedLink final : public QObject {
    struct Link final { QPointer<QTcpSocket> downstream, upstream; bool delayed = false; };
    QTcpServer server_;
    QUdpSocket udp_;
    QHash<quint16, QUdpSocket*> udpRoutes_;
    QElapsedTimer clock_;
    QTimer timer_;
    std::deque<std::tuple<qint64, QPointer<QTcpSocket>, QByteArray>> pending_;
    QPointer<QTcpSocket> primary_;
    static void forward(QTcpSocket* target, const QByteArray& bytes) {
        if (!target || target->state() != QAbstractSocket::ConnectedState) return;
        target->write(bytes);
        // A transparent proxy must not add a second event-loop write delay
        // to either leg when its configured impairment is zero.
        target->flush();
    }
    void forwardReady() {
        // Preserve order per TLS connection, without delaying another link.
        QSet<QTcpSocket*> held;
        for (auto it = pending_.begin(); it != pending_.end();) {
            auto& [at, target, bytes] = *it;
            if (!target || target->state() != QAbstractSocket::ConnectedState) it = pending_.erase(it);
            else if (!holdReliable && !holdUpstream && at <= clock_.elapsed() && !held.contains(target)) { forward(target, bytes); it = pending_.erase(it); }
            else { held.insert(target); ++it; }
        }
    }
public:
    void releaseHeld() {
        holdUpstream = holdReliable = false;
        forwardReady();
    }
    qint64 receivedBytes = 0, upstreamBytes = 0;
    int delay = 0, udpDelay = -1, audioDatagrams = 0, videoDatagrams = 0, audioDropEvery = 0;
    bool blockUdp = false, holdReliable = false, holdUpstream = false;
    int microphoneDatagrams = 0;
    bool dropLargeDatagrams = false;
    bool videoOnly = false;
    explicit DelayedLink(quint16 port, int connectDelay = 0) : server_(this) {
        clock_.start(); timer_.setInterval(5);
        connect(&server_, &QTcpServer::newConnection, this, [this, port, connectDelay] {
            auto link = std::make_shared<Link>();
            link->downstream = server_.nextPendingConnection();
            link->upstream = new QTcpSocket(this);
            link->downstream->setSocketOption(QAbstractSocket::LowDelayOption, 1);
            link->delayed = !videoOnly || primary_;
            if (videoOnly && !primary_) primary_ = link->downstream;
            connect(link->downstream, &QTcpSocket::readyRead, this, [this, link] {
                if (!link->upstream || link->upstream->state() != QAbstractSocket::ConnectedState) return;
                upstreamBytes += link->downstream->bytesAvailable();
                if (holdUpstream) pending_.emplace_back(clock_.elapsed(), link->upstream, link->downstream->readAll());
                else forward(link->upstream, link->downstream->readAll());
            });
            connect(link->upstream, &QTcpSocket::connected, this, [link] {
                link->upstream->setSocketOption(QAbstractSocket::LowDelayOption, 1);
                if (link->downstream) forward(link->upstream, link->downstream->readAll());
            });
            connect(link->upstream, &QTcpSocket::readyRead, this, [this, link] {
                receivedBytes += link->upstream->bytesAvailable();
                const bool waiting = std::any_of(pending_.begin(), pending_.end(), [link](const auto& item) {
                    return std::get<1>(item) == link->downstream;
                });
                if (!link->delayed || (delay == 0 && !waiting && !holdReliable)) {
                    forward(link->downstream, link->upstream->readAll());
                    return;
                }
                const auto at = clock_.elapsed() + (link->delayed ? delay : 0);
                pending_.emplace_back(at, link->downstream, link->upstream->readAll());
            });
            connect(link->downstream, &QTcpSocket::disconnected, this, [this, link] {
                if (primary_ == link->downstream) primary_.clear();
                if (link->upstream) link->upstream->abort();
            });
            connect(link->upstream, &QTcpSocket::disconnected, this, [link] { if (link->downstream) link->downstream->abort(); });
            const auto connectUpstream = [link, port] {
                if (link->downstream && link->downstream->state() == QAbstractSocket::ConnectedState)
                    link->upstream->connectToHost(QHostAddress::LocalHost, port);
            };
            if (connectDelay) QTimer::singleShot(connectDelay, link->upstream, connectUpstream);
            else connectUpstream();
        });
        connect(&timer_, &QTimer::timeout, this, &DelayedLink::forwardReady);
        QString endpointError;
        if (!listenWithReservedUdp(server_, udp_, &endpointError, 0, QHostAddress::LocalHost)) throw std::runtime_error(endpointError.toStdString());
        // Match the media library's bounded receive window. OS defaults must
        // not add packet loss to a link configured without impairment.
        udp_.setSocketOption(QAbstractSocket::ReceiveBufferSizeSocketOption, 1024 * 1024);
        connect(&udp_, &QUdpSocket::readyRead, this, [this, port] {
            while (udp_.hasPendingDatagrams()) {
                const auto request = udp_.receiveDatagram();
                if (blockUdp) continue;
                const auto clientPort = quint16(request.senderPort());
                if (!udpRoutes_.contains(clientPort)) {
                    auto* route = new QUdpSocket(this);
                    if (!route->bind(QHostAddress::LocalHost)) throw std::runtime_error("UDP fixture route cannot bind.");
                    route->setSocketOption(QAbstractSocket::ReceiveBufferSizeSocketOption, 1024 * 1024);
                    udpRoutes_.insert(clientPort, route);
                    connect(route, &QUdpSocket::readyRead, this, [this, route, port, clientPort] {
                        while (route->hasPendingDatagrams()) {
                            const auto response = route->receiveDatagram();
                            if (response.senderPort() != port || blockUdp) continue;
                            const auto bytes = response.data();
                            const bool videoData = !bytes.isEmpty() && quint8(bytes[0]) == 23;
                            if (bytes.size() > 12 && (quint8(bytes[0]) >> 6) == 2 && (quint8(bytes[1]) & 127) == 111) {
                                ++audioDatagrams;
                                if (audioDropEvery && audioDatagrams % audioDropEvery == 0) continue;
                            }
                            if (videoData) ++videoDatagrams;
                            if (dropLargeDatagrams && videoData && bytes.size() > 512) continue;
                            const int hold = !videoOnly || videoData ? (udpDelay < 0 ? delay : udpDelay) : 0;
                            if (hold) QTimer::singleShot(hold, this, [this, bytes, clientPort] { udp_.writeDatagram(bytes, QHostAddress::LocalHost, clientPort); });
                            else udp_.writeDatagram(bytes, QHostAddress::LocalHost, clientPort);
                        }
                    });
                }
                const auto bytes = request.data();
                if (bytes.size()>12 && (quint8(bytes[0])>>6)==2 && (quint8(bytes[1])&127)==111) ++microphoneDatagrams;
                udpRoutes_.value(clientPort)->writeDatagram(bytes, QHostAddress::LocalHost, port);
            }
        });
        timer_.start();
    }
    ~DelayedLink() override {
        timer_.stop();
        const auto sockets = findChildren<QTcpSocket*>();
        for (auto* socket : sockets) socket->disconnect(this);
        for (auto* socket : sockets) socket->abort();
    }
    quint16 port() const { return server_.serverPort(); }
    void disconnectAll() {
        for(auto* connection:server_.findChildren<QTcpSocket*>())connection->abort();
    }
    bool disconnectPrimary() {
        if (!primary_) return false;
        primary_->abort();
        return true;
    }
};
}

class ChannelTests final : public QObject {
    Q_OBJECT
private slots:
    void arcadeTickContinuesWhenAnotherMatchEnds() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        for (auto* device : {&host, &guest}) {
            QVERIFY(device->join(host.channel));
            QTRY_VERIFY(device->channel.chatReady());
        }
        auto send = [](LocalChannel& channel, const QString& action) {
            const auto view = channel.currentGame();
            QVariantMap request{{"id",view["id"]}, {"round",view["round"]}};
            if (action == "play") request.insert("input",QVariantMap{{"op","deploy"},{"kind",0},{"lane",0}});
            return channel.gameAction(action, request);
        };
        auto energy = [](LocalChannel& channel) { return channel.currentGame()["data"].toMap()["power"].toInt(); };
        for (auto* device : {&host, &guest}) {
            auto& channel = device->channel;
            QVERIFY(channel.gameAction("start", {{"id",""},{"round",0},{"game","storm"},{"capacity",2},{"teams",2}}));
            QTRY_COMPARE(channel.currentGame()["phase"].toString(), "waiting");
            QVERIFY(send(channel, "launch"));
            QTRY_COMPARE(energy(channel), 600);
        }
        QVERIFY(send(host.channel, "play"));
        QTRY_VERIFY(energy(host.channel) > 400 && energy(host.channel) < 600);
        QCOMPARE(energy(guest.channel), 600);
        QVERIFY(send(guest.channel, "play"));
        QTRY_VERIFY(energy(guest.channel) > 400 && energy(guest.channel) < 600);
        QVERIFY(send(host.channel, "leave"));
        QTRY_VERIFY(host.channel.currentGame()["phase"].toString() != "playing");
        const int before = energy(guest.channel);
        QTRY_VERIFY(energy(guest.channel) > before);
    }

    void motionCompressionIsOptionalAndBounded() {
        QJsonArray rows;
        for(int i=0;i<16;++i) rows.append(QJsonArray{400+i,QString(80,'B')});
        QJsonObject delta{{"data",QJsonObject{{"snakes",rows}}}};
        QJsonObject update{{"kind","game"},{"id",QUuid::createUuid().toString(QUuid::WithoutBraces)},
                           {"now",1750000000000LL},{"delta",delta}};
        const auto ordinary=ChannelWire::payload(update), packed=ChannelWire::payload(update,true);
        QVERIFY(packed.size()<ordinary.size()/2);
        QCOMPARE(ChannelWire::unpack(packed,true),update);
        QCOMPARE(ChannelWire::unpack(ordinary,true),update);
        QVERIFY(ChannelWire::unpack(packed).isEmpty());
        QVERIFY(ChannelWire::unpack(packed.left(5),true).isEmpty());
        auto bad=packed;
        qToBigEndian<quint32>(0xffffffffu,bad.data()+1);
        QVERIFY(ChannelWire::unpack(bad,true).isEmpty());
        qToBigEndian<quint32>(ordinary.size()-1,bad.data()+1);
        QVERIFY(ChannelWire::unpack(bad,true).isEmpty());
        QVERIFY(ChannelWire::unpack(packed.leftJustified(ChannelWire::maxPackedMotion+2,'x'),true).isEmpty());
        delta.insert("players",QJsonArray{12,34});
        update.insert("delta",delta);
        const auto scored=ChannelWire::payload(update,true);
        QVERIFY(scored.size()<ordinary.size()/2);
        QCOMPARE(ChannelWire::unpack(scored,true),update);
        delta.insert("players",QJsonArray{QJsonObject{{"name","Player"}}});
        update.insert("delta",delta);
        QCOMPARE(ChannelWire::payload(update,true),ChannelWire::payload(update));
        update.insert("kind","message");
        QCOMPARE(ChannelWire::payload(update,true),ChannelWire::payload(update));
    }

    void channelWirePreservesSparseAndDenseGameChanges() {
        const auto id=QUuid::createUuid().toString(QUuid::WithoutBraces);
        const QJsonArray units{QJsonArray{1,2,-32768},QJsonArray{3,4,32767}};
        const QJsonObject data{{"units",units},{"other",QJsonArray{true,"ok"}}};
        const QJsonObject delta{{"data",data},{"round",2}};
        QJsonObject payload{{"kind","game"},{"id",id},{"now",1750000000000LL},{"delta",delta}};
        const auto bytes=ChannelWire::payload(payload);
        QVERIFY(bytes.size()<QJsonDocument(payload).toJson(QJsonDocument::Compact).size());
        QCOMPARE(ChannelWire::unpack(bytes),payload);
        for(int size=0;size<bytes.size();++size) QVERIFY(ChannelWire::unpack(bytes.left(size)).isEmpty());
        auto malformed=bytes;
        malformed[25]=char(255);
        QVERIFY(ChannelWire::unpack(malformed).isEmpty());
        malformed=bytes;
        malformed[26]=char(255);
        QVERIFY(ChannelWire::unpack(malformed).isEmpty());
        for(const auto& rows : {QJsonArray{},QJsonArray{QJsonValue(QJsonArray{1,65536})},QJsonArray{QJsonValue(QJsonArray{1,2.1})},
                                QJsonArray{QJsonArray{1,2},QJsonArray{3}}}) {
            payload.insert("delta",QJsonObject{{"data",QJsonObject{{"units",rows}}}});
            QCOMPARE(ChannelWire::unpack(ChannelWire::payload(payload)),payload);
        }
        payload.insert("delta",QJsonObject{{"round",5}});
        QCOMPARE(ChannelWire::unpack(ChannelWire::payload(payload)),payload);
        payload.insert("request",id);
        QCOMPARE(ChannelWire::unpack(ChannelWire::payload(payload)),payload);
    }

    void officeWireRejectsInvalidLengthsDirectionsAndHandles() {
        const auto move=ChannelWire::move({{"room",31},{"x",35},{"y",27},{"sit",true}});
        QJsonArray rows;
        rows.append(QJsonArray{65535,35,27,1});
        const auto batch=ChannelWire::positions(rows);
        QCOMPARE(batch.toHex(),QByteArray("83ffff239b"));
        QVERIFY(ChannelWire::decode(move,true).message.isEmpty());
        QVERIFY(ChannelWire::decode(batch,false).message.isEmpty());
        QVERIFY(ChannelWire::decode(move.chopped(1),false).message.isEmpty());
        QVERIFY(ChannelWire::decode(batch.chopped(1),true).message.isEmpty());
        QVERIFY(ChannelWire::decode(QByteArray(1,char(0x83))+QByteArray(4,0),true).message.isEmpty());
        QVERIFY(ChannelWire::decode(QByteArray(1,char(0x83))+QByteArray(4*129,1),true).message.isEmpty());
        QVERIFY(ChannelWire::decode(QByteArray(1,char(0x81))+QByteArray(43,1),true).message.isEmpty());
        QVERIFY(ChannelWire::move({{"room",0},{"x",256},{"y",0}}).isEmpty());
        QCOMPARE(ChannelWire::decode(move,false).message["action"].toObject()["sit"],true);
        QCOMPARE(ChannelWire::decode(batch,true).message["moves"].toArray().at(0).toArray(),QJsonArray({65535,35,27,1}));
    }

    void arcadeUpdatesAvoidRepeatingMapAndRoster_data() {
        QTest::addColumn<QString>("mode");
        QTest::addColumn<int>("capacity");
        QTest::newRow("neon") << QString("neon") << 16;
        QTest::newRow("trail") << QString("trail") << 16;
        QTest::newRow("territory") << QString("territory") << 16;
        QTest::newRow("islands") << QString("islands") << 4;
        QTest::newRow("forest") << QString("forest") << 8;
        QTest::newRow("storm") << QString("storm") << 8;
        for(int n:{2,4,6,8,12}) QTest::addRow("frontier-%d",n) << QString("frontier") << n;
        QTest::newRow("echo") << QString("echo") << 2;
        QTest::newRow("funken") << QString("funken") << 2;
    }
    void arcadeUpdatesAvoidRepeatingMapAndRoster() {
        QFETCH(QString, mode);
        const bool forest = mode == "forest";
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY2(host.joinAndWait(host.channel), qPrintable(host.channel.status()));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY2(waitForVoiceJoin(guest.channel, host.channel.ownId()), qPrintable(guest.channel.status()));
        QTRY_VERIFY(guest.channel.chatReady());
        const bool twoSides = mode=="storm" || mode=="frontier";
        QFETCH(int, capacity);
        const bool trail = mode=="trail" || mode=="territory";
        const int teams = trail ? 16 : twoSides ? 2 : mode=="echo" ? 1 : mode=="funken" ? capacity : 4;
        QVariantMap config{{"id", ""}, {"round", 0}, {"game", trail ? QString("trail") : mode}, {"capacity",capacity}, {"teams",teams}};
        if (mode=="territory") config.insert("mode",mode);
        QVERIFY(host.channel.gameAction("start", config));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        auto send = [&](Device& d, const QString& action, const QVariantMap& input = {}) {
            const auto view = firstGame(d.channel);
            QVariantMap request{{"id", view["id"]}, {"round", view["round"]}};
            if (action == "play") request.insert("input", input);
            return d.channel.gameAction(action, request);
        };
        QVERIFY(send(guest, "join"));
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), 2);
        QVERIFY(send(host, "launch"));
        auto data = [&] { return guest.channel.currentGame()["data"].toMap(); };
        if (mode=="funken") {
            QTRY_COMPARE(data()["limit"].toInt(),48);
            const int width=guest.channel.arcadeRules()["funken"].toMap()["width"].toInt();
            qint64 start=0, fullBytes=0;
            for(int move=0;move<46;++move) {
                if(move==32) start=link.receivedBytes;
                const auto sites=guest.channel.funkenMap()["sites"].toList();
                QVERIFY(!sites.isEmpty());
                const auto site=sites.at(move%sites.size()).toList();
                const int cell=site[0].toInt(),bits=site[1].toInt();
                QVERIFY(bits>0 && bits<4096);
                int slot=move%12;
                while(!(bits&(1<<slot)))slot=(slot+1)%12;
                QVERIFY(send(move%2 ? guest : host,"play",{{"op","place"},{"x",cell%width},{"y",cell/width},
                                                          {"kind",slot/4},{"rotation",slot%4}}));
                QTRY_COMPARE(data()["moves"].toInt(),move+1);
                QTRY_COMPARE(host.channel.currentGame()["data"].toMap(),data());
                if(move>=32) fullBytes+=QJsonDocument::fromVariant(guest.channel.currentGame()).toJson(QJsonDocument::Compact).size();
            }
            const auto sent=link.receivedBytes-start;
            qInfo()<<"Funkenhain moves 33-46, mean TLS bytes to guest"<<sent/14<<"mean local JSON snapshot bytes"<<fullBytes/14;
            QVERIFY(sent>0 && sent<fullBytes);
            return;
        }
        if (trail || mode=="islands") {
            QTRY_COMPARE(data()[trail?"snakes":"ports"].toList().size(), trail?16:17);
            if (!trail) QVERIFY(send(host,"play",{{"op","route"},{"from",0},{"to",1}}));
            QSignalSpy updates(&guest.channel,&LocalChannel::gameUpdated);
            const auto start=link.receivedBytes;
            QTRY_VERIFY_WITH_TIMEOUT(updates.size()>=12,8000);
            const auto bytes=(link.receivedBytes-start)/updates.size();
            qInfo()<<mode<<"host-to-guest TLS bytes per update"<<bytes;
            if (mode=="territory") {
                const auto snapshot=guest.channel.currentGame();
                const auto players=snapshot["players"].toList();
                QCOMPARE(players.size(),16);
                const auto arena=snapshot["data"].toMap();
                const auto rows=arena["marks"].toStringList();
                QCOMPARE(rows.size()*30,arena["h"].toInt());
                for(const auto& row:rows) QCOMPARE(row.size()*30,arena["w"].toInt());
                const auto grid=rows.join("");
                for (int i=0; i<players.size(); ++i) {
                    const auto player=players[i].toMap();
                    QVERIFY(!player["name"].toString().isEmpty());
                    QCOMPARE(player["score"].toInt(),grid.count(QChar('A'+i)));
                }
            }
            QVERIFY(bytes < (trail ? 1450 : 1250));
            QVERIFY(guest.channel.joined());
            return;
        }
        if (mode=="echo" || twoSides) {
            const bool storm=mode=="storm";
            auto hostData = [&] { return host.channel.currentGame()["data"].toMap(); };
            QTRY_VERIFY(data().contains(twoSides ? "units" : "sites"));
            const auto start=link.receivedBytes;
            QSignalSpy updates(&guest.channel,&LocalChannel::gameUpdated);
            if (mode=="frontier") {
                const auto initial=data();
                QCOMPARE(initial["map"].toList().size(),initial["w"].toInt());
                QCOMPARE(initial["homes"].toList().size(),capacity);
                QVERIFY(send(guest,"play",{{"op","move"},{"id",0},{"kind",0},
                            {"cell",initial["homes"].toList().first()}}));
                QTRY_VERIFY_WITH_TIMEOUT(updates.size()>=12,6000);
                QVERIFY(initial["map"]!=data()["map"]);
                QVERIFY(initial["units"]!=data()["units"]);
            } else if (storm) {
                QVERIFY(data().contains("crossing") && data().contains("links"));
                QCOMPARE(data()["crossing"],hostData()["crossing"]);
                QCOMPARE(data()["links"],hostData()["links"]);
                QVERIFY(send(host,"play",{{"op","deploy"},{"kind",1},{"lane",2}}));
                QTRY_VERIFY(!data()["units"].toList().isEmpty());
                QCOMPARE(data()["power"].toInt(),600);
                QVERIFY(send(guest,"play",{{"op","deploy"},{"kind",2},{"lane",0}}));
                QTRY_VERIFY(hostData()["units"].toList().size()>=2);
                QTRY_VERIFY_WITH_TIMEOUT(updates.size()>=12,6000);
                QCOMPARE(data()["wind"],hostData()["wind"]);
                QVERIFY(data()["power"].toInt()<600);
            } else {
                QCOMPARE(data()["seed"],hostData()["seed"]);
                QVERIFY(send(host,"play",{{"op","visit"},{"site",0},{"role",0}}));
                QTRY_COMPARE(data()["turn"].toInt(),1);
                QCOMPARE(data()["clues"].toList().size(),1);
                QTRY_COMPARE(hostData()["turn"].toInt(),1);
                QCOMPARE(data()["sites"],hostData()["sites"]);
                QVERIFY(send(guest,"play",{{"op","home"}}));
                QTRY_COMPARE(data()["stage"].toString(),"bunker");
                // Host and guest receive the same decision over independent sockets.
                QTRY_COMPARE(hostData()["stage"].toString(),"bunker");
                QCOMPARE(hostData()["saved"].toInt(),1);
                QCOMPARE(data()["routes"],hostData()["routes"]);
                const auto old=data()["seed"];
                QVERIFY(send(host,"play",{{"op","next"},{"route",1}}));
                QTRY_COMPARE(data()["sector"].toInt(),2);
                QVERIFY(data()["seed"]!=old);
                QTRY_COMPARE(data(),hostData());
            }
            QVERIFY(updates.size()>0);
            const auto perUpdate=(link.receivedBytes-start)/updates.size();
            qInfo()<<mode<<"host-to-guest TLS bytes per update"<<perUpdate;
            QVERIFY(perUpdate < (mode=="frontier" ? 600 : 2000));
            if (mode == "echo") {
                // Both peers act against the same snapshot with independent sequence numbers.
                const auto meeting = data()["encounter"].toMap();
                const int kind = meeting["kind"].toInt();
                QVERIFY(send(guest, "play", {{"op", "visit"}, {"site", meeting["site"]}, {"role", 1},
                                             {"help", kind}, {"sector", 2}}));
                QTRY_COMPARE(hostData()["support"].toList().value(kind).toInt(), 3);
                QVERIFY(send(host, "play", {{"op", "home"}}));
                QTRY_COMPARE(data()["stage"].toString(), "bunker");
                QCOMPARE(data()["turn"].toInt(), 1);
                QVERIFY(send(guest, "play", {{"op", "build"}, {"kind", 1}, {"sector", 2}}));
                QVERIFY(send(host, "play", {{"op", "equip"}, {"kind", 3}, {"sector", 2}}));
                QTRY_COMPARE(data()["gear"].toList(), (QVariantList{3, 1}));
                QTRY_COMPARE(data()["rooms"].toList(), QVariantList{1});
                QCOMPARE(data()["turn"].toInt(), 1);
                QTRY_COMPARE(data(), hostData());
                QVERIFY(send(guest, "play", {{"op", "next"}, {"route", 0}}));
                QTRY_COMPARE(data()["support"].toList().value(kind).toInt(), 2);
                QTRY_COMPARE(data(), hostData());
            }
            QVERIFY(send(host,"leave"));
            QTRY_VERIFY(guest.channel.currentGame()["players"].toList().value(0).toMap()["computer"].toBool());
            QCOMPARE(guest.channel.currentGame()["phase"].toString(),"playing");
            return;
        }
        const QString map = forest ? "paths" : "map";
        QTRY_COMPARE(data()[map].toList().size(), forest ? 2 * teams : 41);
        const auto initial = data()[map];
        const int seconds = data()["seconds"].toInt();
        if (forest) {
            const auto hostView = [&] { return host.channel.currentGame()["data"].toMap(); };
            QCOMPARE(initial, hostView()[map]);
            QCOMPARE(data()["width"].toInt(), 37);
            const int corner = data()["width"].toInt() * data()["width"].toInt() - 1;
            QVERIFY(send(guest, "play", {{"op","build"}, {"cell",corner}, {"kind","wind"}}));
            const auto guestBuilt = [corner](QVariantMap view) {
                for (const auto& entry : view["towers"].toList()) {
                    const auto tower = entry.toMap();
                    if (tower["cell"] == corner && tower["owner"] == 1 && tower["kind"] == "wind") return true;
                }
                return false;
            };
            QTRY_VERIFY(guestBuilt(hostView()) && guestBuilt(data()));
            // Selecting a card commits the whole team. Finish construction first.
            const int card = data()["offers"].toList().at(1).toList().at(2).toInt();
            QVERIFY(send(guest, "play", {{"op","card"}, {"wave",1}, {"card",card}}));
            QTRY_COMPARE(data()["offers"].toList().at(1).toList().last().toInt(), card);
            QVERIFY(hostView()["offers"].toList().at(1).toList().isEmpty());
            QVERIFY(send(host, "play", {{"op","ready"}}));
            QTRY_COMPARE(data()["phase"].toString(), "fight");
            QCOMPARE(data()["boosts"], hostView()["boosts"]);
            QCOMPARE(data()["boosts"].toList().at(1).toList().at(card).toInt(), 1);
        }
        const auto start = link.receivedBytes;
        QSignalSpy updates(&guest.channel, &LocalChannel::gameUpdated);
        QTRY_VERIFY(updates.size() >= 12);
        const auto perUpdate = (link.receivedBytes - start) / updates.size();
        qInfo() << mode << "host-to-guest TLS bytes per update" << perUpdate;
        QCOMPARE(data()[map], initial);
        if (forest) {
            QVERIFY(!data()["mobs"].toList().isEmpty());
        } else {
            QVERIFY(seconds > 0);
            QTRY_VERIFY(data()["seconds"].toInt() > 0 && data()["seconds"].toInt() < seconds);
            QCOMPARE(data()["pilots"].toList().size(), 16);
        }
        QVERIFY(perUpdate < 2900);
        QVERIFY(send(host, "leave"));
        QTRY_VERIFY(guest.channel.currentGame()["players"].toList().value(0).toMap()["computer"].toBool());
        QCOMPARE(guest.channel.currentGame()["phase"].toString(), "playing");
    }

    void neonSteeringBurstEndsAtTheLatestHeadingAndKeepsTheShot() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        auto& channel=host.channel;
        QVERIFY(channel.gameAction("start",{{"id",""},{"round",0},{"game","neon"},{"capacity",2},{"teams",2}}));
        QTRY_COMPARE(channel.currentGame()["phase"].toString(),"waiting");
        const auto lobby=channel.currentGame();
        QVERIFY(channel.gameAction("launch",{{"id",lobby["id"]},{"round",lobby["round"]}}));
        auto pilot=[&] {return channel.currentGame()["data"].toMap()["pilots"].toList().value(0).toList();};
        QTRY_COMPARE(pilot().size(),14);
        const auto game=channel.currentGame();
        const auto play=[&](const QVariantMap& input) {
            return channel.gameAction("play",{{"id",game["id"]},{"round",game["round"]},{"input",input}});
        };
        for(int i=1;i<=8;++i) {
            QVERIFY(play({{"op","walk"},{"x",0},{"y",0},{"angle",i*.25}}));
            if(i==4) QVERIFY(play({{"op","pulse"},{"angle",1.0}}));
        }
        QTRY_COMPARE(pilot().value(2).toDouble(),2.0);
        QCOMPARE(pilot().value(11).toInt(),1);
        QVERIFY(channel.joined());
    }

    void arcadeRequiresMatchingGameVersion_data() {
        QTest::addColumn<QJsonArray>("capabilities");
        QTest::addColumn<QString>("mode");
        QTest::addColumn<bool>("compatible");
        // Exercise the real join for each registered game, including newly
        // added titles. A mismatched game must leave the room chat usable.
        for (const auto& game : Arcade::titles()) {
            const auto protocol = [&](int revision) {
                return QJsonArray{"binary-chat", "channel-games",
                                  "arcade." + game.id + "." + QString::number(revision)};
            };
            QTest::newRow(qPrintable(game.id)) << protocol(game.revision) << game.id << true;
            QTest::newRow(qPrintable(game.id + "-newer")) << protocol(game.revision + 1) << game.id << false;
            if (game.revision > 1)
                QTest::newRow(qPrintable(game.id + "-older")) << protocol(game.revision - 1) << game.id << false;
        }
        QTest::newRow("trail-with-compression")
            << QJsonArray{"binary-chat", "channel-games", Arcade::protocols().value("trail"), "motion-zip"}
            << QString("trail") << true;
        QJsonArray library{"binary-chat", "channel-games"};
        for (int i = 0; i < 60; ++i) library.append(QString("arcade.extra%1.1").arg(i));
        library.append("arcade.cloud.1");
        QTest::newRow("growing-catalogue") << library << QString("cloud") << true;
        QTest::newRow("missing-envelope") << QJsonArray{"channel-games","arcade.cloud.1"} << QString("cloud") << false;
        QTest::newRow("classic") << QJsonArray{"channel-games"} << QString("cloud") << false;
        QTest::newRow("different-game") << QJsonArray{"binary-chat", "channel-games", "arcade.trail.1"}
                                        << QString("cloud") << false;
        QTest::newRow("cloud-with-future-games")
            << QJsonArray{"binary-chat", "channel-games", "arcade.cloud.1", "arcade.cloud.99", "arcade.future.1"}
            << QString("cloud") << true;
    }
    void arcadeRequiresMatchingGameVersion() {
        QFETCH(QString, mode);
        QFETCH(bool, compatible);
        QFETCH(QJsonArray, capabilities);
        const bool binary = capabilities.contains("binary-chat");
        bool compressed=false;
        QJsonArray more;
        while (capabilities.size()>32) more.prepend(capabilities.takeAt(capabilities.size()-1));
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        const auto identity = TlsIdentity::create();
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(identity.id(), true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        QSslSocket socket;
        socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket, [&socket] { socket.ignoreSslErrors(); });
        QByteArray incoming;
        QJsonObject key;
        QList<QJsonObject> payloads;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            incoming += socket.readAll();
            while (incoming.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(incoming.constData());
                if (incoming.size() < size + 4) break;
                const auto body = incoming.mid(4, size);
                incoming.remove(0, size + 4);
                const auto message = QJsonDocument::fromJson(body).object();
                if (message.value("type") == "chatKey") key = message;
                if (message.value("type") != "chat" && quint8(body.front()) != 0x81) continue;
                QCOMPARE(quint8(body.front()) == 0x81, binary);
                if (binary) QCOMPARE(body.mid(1,16), QUuid(key["epoch"].toString()).toRfc4122());
                const auto context = "SquadSpeak/chat/v1/" + host.channel.ownId().toUtf8() + '/' + key.value("epoch").toString().toUtf8() + "/host";
                const auto data = TlsIdentity::open(binary ? body.mid(17) : QByteArray::fromBase64(message.value("data").toString().toLatin1()),
                    QByteArray::fromBase64(key.value("key").toString().toLatin1()), context);
                if(!data.isEmpty() && quint8(data.front())==ChannelWire::CompressedDelta) compressed=true;
                payloads.append(ChannelWire::unpack(data,capabilities.contains("motion-zip")));
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        QJsonObject hello{{"type","hello"},{"version",1},{"name","Reader"},{"available",true},
                          {"muted",true},{"observer",false},{"capabilities",capabilities}};
        if (!more.isEmpty()) hello.insert("moreCapabilities",more);
        socket.write(wireFrame(hello));
        QTRY_VERIFY(!key.isEmpty());
        const int seats = mode == "relic" ? 2 : mode == "trail" ? 16 : 4;
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}, {"game", mode},
                                                   {"capacity", seats}, {"teams", Arcade::teamCount(mode, seats)}}));
        QTRY_COMPARE(host.channel.currentGame()["phase"].toString(), "waiting");
        const auto game = host.channel.currentGame();
        const auto context = "SquadSpeak/chat/v1/" + host.channel.ownId().toUtf8() + '/' +
                             key.value("epoch").toString().toUtf8() + '/' + identity.id().toUtf8();
        const auto request = QUuid::createUuid().toString(QUuid::WithoutBraces);
        const auto command = QJsonObject{{"kind", "game"},
                                         {"action", "join"},
                                         {"request", request},
                                         {"id", game["id"].toString()},
                                         {"round", game["round"].toInt()}};
        const auto sealed = TlsIdentity::seal(QJsonDocument(command).toJson(QJsonDocument::Compact),
                                              QByteArray::fromBase64(key.value("key").toString().toLatin1()), context);
        if (binary) socket.write(framedBytes(QByteArray(1,char(0x81)) + QUuid(key["epoch"].toString()).toRfc4122() + sealed));
        else socket.write(wireFrame(
            {{"type", "chat"}, {"epoch", key.value("epoch")}, {"data", QString::fromLatin1(sealed.toBase64())}}));
        QTRY_VERIFY(
            std::any_of(payloads.cbegin(), payloads.cend(), [&](auto& p) { return p.value("request") == request; }));
        for (const auto& p : std::as_const(payloads)) {
            if (!compatible) QVERIFY(p.value("state").toObject().isEmpty());
            if (p.value("request") == request) {
                QCOMPARE(p.value("error").toString().isEmpty(), compatible);
                if (compatible) QCOMPARE(p.value("state").toObject().value("game").toString(), mode);
            }
        }
        QCOMPARE(std::any_of(payloads.cbegin(), payloads.cend(),
                             [&](auto& p) {
                                 return p.value("invitation").toBool() &&
                                        p.value("state").toObject().value("game").toString() == mode;
                             }),
                 compatible);
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), compatible ? 2 : 1);
        if (compatible && mode == "trail") {
            QVERIFY(host.channel.gameAction("launch", {{"id",game["id"]},{"round",host.channel.currentGame()["round"]}}));
            QTRY_VERIFY(std::any_of(payloads.cbegin(),payloads.cend(),[&](const auto& p) {
                return p["delta"].toObject()["data"].toObject()["snakes"].toArray().size()==seats;
            }));
            QCOMPARE(compressed,capabilities.contains("motion-zip"));
        }
        if (compatible && mode == "relic") {
            QVERIFY(host.channel.gameAction("resize", {{"id", game["id"]}, {"round", game["round"]}, {"capacity", 4}}));
            QTRY_COMPARE(host.channel.currentGame()["capacity"].toInt(), 4);
            QVERIFY(host.channel.gameAction("launch", {{"id", game["id"]}, {"round", host.channel.currentGame()["round"]}}));
            QTRY_VERIFY(std::any_of(payloads.cbegin(), payloads.cend(), [](const auto& p) {
                const auto state = p.value("state").toObject();
                return state["phase"] == "playing" && state["capacity"] == 4 && state["players"].toArray().size() == 4;
            }));
        }
        QVERIFY(host.channel.sendSystemMessage("Still connected"));
        QTRY_VERIFY(std::any_of(payloads.cbegin(), payloads.cend(), [](auto& p) { return p.value("kind") == "message"; }));
        QVERIFY(host.channel.gameAction("leave", {{"id",game["id"]},{"round",game["round"]}}));
        QTRY_VERIFY(host.channel.canStartGame());
        QVERIFY(host.channel.gameAction("start", {{"id",""},{"round",0}}));
        QTRY_VERIFY(std::any_of(payloads.cbegin(), payloads.cend(), [](auto& p) { return p.value("state").toObject().value("game") == "elements"; }));
        socket.abort();
    }

    void convoyPeersShareOnlyTheirTeamsFleetAndContacts() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), rival(dir.filePath("rival"),"Rival"), mate(dir.filePath("mate"),"Mate");
        QVERIFY(host.listenWithUdp());
        for (auto *peer:{&host,&rival,&mate}) {
            if (peer!=&host) QVERIFY(host.channel.decide(peer->channel.ownId(),true));
            QVERIFY(peer->join(host.channel));
            QTRY_VERIFY(peer->channel.chatReady());
        }
        QVERIFY(host.channel.gameAction("start",{{"id",""},{"round",0},{"game","convoy"},{"capacity",8},{"teams",2}}));
        auto send=[](Device& d,const QString& action,const QVariantMap& input={}) {
            const auto view=firstGame(d.channel);
            QVariantMap request{{"id",view["id"]},{"round",view["round"]}};
            if (action=="play") request.insert("input",input);
            return d.channel.gameAction(action,request);
        };
        for(auto *peer:{&rival,&mate}) {
            QTRY_COMPARE(peer->channel.games().size(),1);
            QVERIFY(send(*peer,"join"));
            QTRY_COMPARE(firstGame(host.channel)["players"].toList().size(), peer==&rival ? 2 : 3);
        }
        QVERIFY(send(host,"launch"));
        auto data=[](Device& d){return d.channel.currentGame()["data"].toMap();};
        for(auto *peer:{&host,&rival,&mate}) {
            QTRY_COMPARE(data(*peer)["fleets"].toList().size(),8);
            QCOMPARE(data(*peer)["fleets"].toList()[0].toList().size(),peer==&rival ? 0 : 3);
            QVERIFY(send(*peer,"play",{{"op","ready"}}));
        }
        for(auto *peer:{&host,&rival,&mate}) QTRY_COMPARE(data(*peer)["wave"].toInt(),1);
        auto gun=[&](Device& d,int seat){return data(d)["fleets"].toList()[seat].toList()[0].toList()[1].toInt();};
        const int aim=gun(rival,1);
        QVERIFY(send(host,"play",{{"op","order"},{"wave",1},{"kind",1},{"target",1},{"cell",aim}}));
        QTRY_COMPARE(data(mate)["orders"].toList().size(),1);
        QVERIFY(data(rival)["orders"].toList().isEmpty());
        QVERIFY(send(mate,"play",{{"op","order"},{"wave",1},{"kind",0},{"target",1},{"cell",aim}}));
        QVERIFY(send(rival,"play",{{"op","order"},{"wave",1},{"kind",0},{"target",0},{"cell",gun(host,0)}}));
        QTRY_VERIFY(!data(host)["echoes"].toList().isEmpty());
        QTRY_COMPARE(data(mate)["echoes"],data(host)["echoes"]);
        QTRY_COMPARE(data(rival)["marks"],data(host)["marks"]);
        for (auto *peer:{&host,&rival,&mate}) {
            const auto shots=data(*peer)["volley"].toList();
            QVERIFY(!shots.isEmpty());
            for (const auto& shot:shots) {
                const auto line=shot.toList();
                const bool incoming=line[1].toInt()%2==(peer==&rival ? 1 : 0);
                QCOMPARE(line[0].toInt()==-1,incoming);
                QCOMPARE(line[4].toInt()==-1,incoming);
            }
        }
        // Rival bots may send their own contacts. No sonar report may cross the team boundary.
        for (auto *peer:{&host,&rival,&mate}) {
            const int side=peer==&rival ? 1 : 0;
            const auto contacts=data(*peer)["echoes"].toList();
            for (const auto& ping:contacts) {
                QCOMPARE(ping.toList()[0].toInt()%2,side);
                QCOMPARE(ping.toList()[1].toInt()%2,1-side);
            }
        }
        QVERIFY(data(rival)["fleets"].toList()[0].toList().isEmpty());
        // An eight-seat volley can occupy six one-second ticks before the next wave is sent.
        QTRY_COMPARE_WITH_TIMEOUT(data(rival)["wave"].toInt(), 2, 8000);
    }

    void arcadeFunkenPeersAgreeOnGuardsAndEndScoring() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id",""},{"round",0},{"game","funken"},{"capacity",8},{"teams",8}}));
        QTRY_COMPARE(guest.channel.games().size(),1);
        auto send = [&](Device& d, const QString& action, const QVariantMap& input = {}) {
            const auto view=firstGame(d.channel);
            QVariantMap request{{"id",view["id"]},{"round",view["round"]}};
            if(action=="play") request.insert("input",input);
            return d.channel.gameAction(action,request);
        };
        QVERIFY(send(guest,"join"));
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(),2);
        QVERIFY(send(host,"launch"));
        auto data=[](const Device& d) {return d.channel.currentGame()["data"].toMap();};
        QTRY_COMPARE(data(guest)["limit"].toInt(),120);
        QTRY_COMPARE(data(host),data(guest));
        QCOMPARE(data(host)["offer"].toList().size(),3);
        const auto initial=host.channel.funkenMap();
        QCOMPARE(initial["free"].toList().size(),8);
        QCOMPARE(initial["pending"].toList().size(),8);
        for(const auto& guards:initial["free"].toList()) QCOMPARE(guards.toInt(),5);
        for(const auto& points:initial["pending"].toList()) QCOMPARE(points.toInt(),0);
        for (auto *actor : {&host,&guest}) {
            const auto prior=data(*actor);
            const auto board=prior["board"].toList();
            const auto atlas=actor->channel.funkenMap();
            QCOMPARE(atlas,actor==&host ? guest.channel.funkenMap() : host.channel.funkenMap());
            const auto sites=atlas["sites"].toList();
            QVERIFY(!sites.isEmpty());
            const auto point=sites.first().toList();
            const int cell=point[0].toInt(), bits=point[1].toInt();
            QVERIFY(bits>0 && bits<4096);
            const int width=actor->channel.arcadeRules()["funken"].toMap()["width"].toInt();
            int slot=0;
            while(!(bits&(1<<slot)))++slot;
            const auto preview=actor->channel.funkenPreview(cell%width,cell/width,slot/4,slot%4);
            QVERIFY(!preview.isEmpty());
            const int guard=preview["guard"].toInt();
            QVERIFY(guard>=0 && guard<preview["deferred"].toList().size());
            QVERIFY(send(*actor,"play",{{"op","place"},{"x",cell%width},{"y",cell/width},{"kind",slot/4},{"rotation",slot%4},{"guard",guard}}));
            QTRY_COMPARE(data(guest)["moves"].toInt(),prior["moves"].toInt()+1);
            QTRY_COMPARE(data(host)["moves"],data(guest)["moves"]);
            QCOMPARE(data(host),data(guest));
            QCOMPARE(data(host)["board"].toList().size(),board.size()+1);
            const int seat=actor==&host ? 0 : 1;
            QCOMPARE(data(host)["board"].toList().last().toList().at(4).toInt(),seat);
            const auto settled=host.channel.funkenMap();
            QCOMPARE(settled,guest.channel.funkenMap());
            QCOMPARE(settled["pending"].toList().at(seat),preview["deferred"].toList().at(guard));
            QCOMPARE(settled["free"].toList().at(seat).toInt(),5-int(guard!=0)+preview["returned"].toInt());
        }
    }

    void funkenhainPreviewFollowsTheGameWhenAnotherChatIsOpen() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(guest.listenWithUdp());
        const auto channel=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(guest.channel.gameAction("start",{{"id",""},{"round",0},{"game","funken"},{"capacity",1},{"teams",1}}));
        QTRY_VERIFY(!guest.channel.currentGame().isEmpty());
        const auto game=guest.channel.currentGame();
        QVERIFY(guest.channel.gameAction("launch",{{"id",game["id"]},{"round",game["round"]}}));
        QTRY_COMPARE(guest.channel.currentGame()["phase"].toString(),QString("playing"));
        const auto preview=guest.channel.funkenPreview(9,8,0,0);
        QVERIFY(preview.contains("points"));
        QVERIFY(guest.channel.openChat(guest.channel.ownId(),"127.0.0.1",guest.channel.port()));
        QTRY_VERIFY(guest.channel.chatReady());
        QCOMPARE(guest.channel.joinedHostId(),channel);
        QCOMPARE(guest.channel.funkenPreview(9,8,0,0),preview);
    }

    void arcadeEchoBothPeersSeeTheSameMissionAndIndividualResults() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        DelayedLink hostLink(host.channel.port());
        QVERIFY(host.channel.join(host.channel.ownId(), "127.0.0.1", hostLink.port()));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start",
                                        {{"id", ""}, {"round", 0}, {"game", "echo"}, {"capacity", 2}, {"teams", 1}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        auto send = [&](Device& d, const QString& action, const QVariantMap& input = {}) {
            const auto view = firstGame(d.channel);
            QVariantMap request{{"id", view["id"]}, {"round", view["round"]}};
            if (action == "play") request.insert("input", input);
            return d.channel.gameAction(action, request);
        };
        QVERIFY(send(guest, "join"));
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), 2);
        hostLink.holdReliable = true;
        QVERIFY(send(host, "launch"));
        QTRY_COMPARE(guest.channel.currentGame()["phase"].toString(), "playing");
        hostLink.holdReliable = false;
        QTRY_COMPARE(host.channel.currentGame()["phase"].toString(), "playing");
        QVERIFY(guest.channel.currentGame()["teamVoice"].toBool());
        auto data = [](const Device& d) { return d.channel.currentGame()["data"].toMap(); };
        bool solved = false;
        for (int step = 0; step < 48; ++step) {
            const auto state = data(host);
            QCOMPARE(data(guest), state);
            auto& actor = state["turn"].toInt() == 0 ? host : guest;
            const auto stage = state["stage"].toString();
            const auto mission = state["mission"].toInt();
            QVariantMap action;
            if (stage == "finished") break;
            if (stage == "puzzle") {
                QVERIFY(state["missionSeat"].toInt() >= 0);
                QVERIFY(state["choices"].toList().isEmpty());
                const auto panel = state["panel"].toList();
                auto tiles = panel.mid(1);
                if (panel[0] == 5) {
                    const auto [low, high] = std::minmax_element(
                        tiles.cbegin(), tiles.cend(), [](const auto& a, const auto& b) { return a.toInt() < b.toInt(); });
                    const int minimum = low->toInt(), maximum = high->toInt();
                    int total = 0;
                    for (const auto& v : tiles) total += v.toInt();
                    for (auto& v : tiles) v = int(v == maximum || (2 * maximum < total && v == minimum));
                }
                action = {{"op", "solve"}, {"tiles", tiles}};
                solved = true;
            } else if (stage == "final") {
                QVERIFY(solved);
                const auto clues = state["clues"].toList();
                const int a = clues.at(0).toInt() / 3, b = clues.at(1).toInt() / 3, c = clues.at(2).toInt() / 3;
                action = {{"op", "final"},
                          {"choice", int(state["choices"].toList().indexOf(a == b || a == c ? a : b))}};
            } else if (stage == "bunker") {
                if (state["rooms"].toList().isEmpty() && state["saved"].toInt() > 0)
                    action = {{"op", "build"}, {"sector", state["sector"]}, {"kind", 1}};
                else
                    action = {{"op", "next"}, {"route", state["hp"].toInt() < 5 ? 1 : 0}};
            } else if (state["saved"].toInt() == 3 && state["missionSeat"] == -1 && state["items"].toList().isEmpty()) {
                action = {{"op", "visit"},
                          {"site", mission == 0   ? 3
                                   : mission == 1 ? 2
                                                  : 1},
                          {"role", mission == 1 ? 2 : 1}};
            } else if (state["sites"].toList().at(0).toMap()["used"].toBool() || state["focus"].toInt() < 0 ||
                       state["saved"].toInt() == 3) {
                action = {{"op", "home"}};
            } else {
                action = {{"op", "visit"}, {"site", state["focus"]}, {"role", state["role"]}};
            }
            QVERIFY(send(actor, "play", action));
            QTRY_VERIFY(data(host) != state);
            QTRY_COMPARE(data(guest), data(host));
        }
        QVERIFY(solved);
        for (auto* d : {&guest, &host}) {
            QCOMPARE(d->channel.currentGame()["phase"].toString(), "finished");
            QVERIFY(!d->channel.currentGame().contains("teamVoice"));
        }
        QVERIFY(data(guest)["success"].toBool());
        QCOMPARE(data(guest)["results"].toList().size(), 2);
        QCOMPARE(host.channel.currentGame()["players"], guest.channel.currentGame()["players"]);
    }

    void arcadeReconnectReclaimsSeatWithCurrentSnapshot() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        link.videoOnly = true;
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id",""},{"round",0},{"game","forest"},{"capacity",2},{"teams",1}}));
        QTRY_COMPARE(guest.channel.games().size(),1);
        const auto id=firstGame(guest.channel)["id"];
        auto send = [&](Device& d, const QString& op) {
            const auto view=firstGame(d.channel);
            QVariantMap m{{"id",id},{"round",view["round"]}};
            if (op!="ready") return d.channel.gameAction(op,m);
            m.insert("input",QVariantMap{{"op",op}});
            return d.channel.gameAction("play",m);
        };
        QVERIFY(send(guest,"join"));
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(),2);
        QVERIFY(send(host,"launch"));
        QTRY_COMPARE(guest.channel.currentGame()["phase"].toString(),"playing");
        QVERIFY(guest.channel.currentGame()["teamVoice"].toBool());
        QVERIFY(link.disconnectPrimary());
        auto other=[&]{return host.channel.currentGame()["players"].toList().value(1).toMap();};
        QTRY_VERIFY(other()["computer"].toBool());
        QVERIFY(host.channel.currentGame()["teamVoice"].toBool());
        auto data=[&](Device& d){return d.channel.currentGame()["data"].toMap();};
        QTRY_VERIFY(!data(host)["towers"].toList().isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(other()["id"].toString(),guest.channel.ownId(),10000);
        QTRY_VERIFY(participant(host.channel, guest.channel.ownId()).value("playing").toBool());
        QTRY_COMPARE(data(guest),data(host));
        QCOMPARE(guest.channel.currentGame()["id"],id);
        QVERIFY(guest.channel.currentGame()["teamVoice"].toBool());
        QVERIFY(send(guest,"ready"));
        QTRY_COMPARE(data(host)["ready"].toList().value(1).toInt(),1);
        QVERIFY(send(host,"ready"));
        QTRY_COMPARE(data(guest)["phase"].toString(),"fight");
        QVERIFY(send(guest,"leave"));
        QTRY_VERIFY(other()["computer"].toBool());
        QTRY_VERIFY(guest.channel.currentGame().isEmpty());
        QTRY_VERIFY(!participant(host.channel, guest.channel.ownId()).value("playing").toBool());
        QVERIFY(!participant(host.channel, guest.channel.ownId()).isEmpty());
        QVERIFY(participant(guest.channel, host.channel.ownId()).value("playing").toBool());
        QCOMPARE(host.channel.currentGame()["phase"].toString(),"playing");
    }

    void hostCanDiscardOnePausedGameWithoutAffectingAnother() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), a(dir.filePath("a"), "Ada"), b(dir.filePath("b"), "Bela");
        QVERIFY(host.listenWithUdp());
        DelayedLink first(host.channel.port()), second(host.channel.port());
        first.videoOnly = second.videoOnly = true;
        const auto paused = [&] { return host.channel.pausedGames(); };
        for (auto *peer : {&a, &b}) {
            QVERIFY(host.channel.decide(peer->channel.ownId(), true));
            QVERIFY(peer->channel.join(host.channel.ownId(), "127.0.0.1", peer == &a ? first.port() : second.port()));
            QTRY_VERIFY(peer->channel.chatReady());
            QVERIFY(peer->channel.gameAction("start", {{"id",""},{"round",0},{"game","draw"},{"capacity",2},{"teams",2}}));
            QTRY_COMPARE(peer->channel.currentGame()["phase"].toString(), "waiting");
            const auto view = peer->channel.currentGame();
            QVERIFY(peer->channel.gameAction("launch", {{"id",view["id"]},{"round",view["round"]}}));
            QTRY_COMPARE(peer->channel.currentGame()["phase"].toString(), "playing");
        }
        const auto aId = a.channel.gameId(), bId = b.channel.gameId();
        QVERIFY(paused().isEmpty());
        QVERIFY(!host.channel.stopPausedGame(aId));
        QVERIFY(first.disconnectPrimary());
        QTRY_COMPARE_WITH_TIMEOUT(paused().size(), 1, 1200);
        QCOMPARE(paused()[0].toMap()["id"], aId);
        QCOMPARE(paused()[0].toMap()["game"], "draw");
        QCOMPARE(paused()[0].toMap()["name"], "Ada");
        QVERIFY(second.disconnectPrimary());
        QTRY_COMPARE_WITH_TIMEOUT(paused().size(), 2, 1200);
        QVERIFY(!a.channel.stopPausedGame(aId));
        QVERIFY(!host.channel.stopPausedGame("missing"));
        QVERIFY(host.channel.stopPausedGame(aId));
        QVERIFY(!host.channel.stopPausedGame(aId));
        QCOMPARE(paused().size(), 1);
        QCOMPARE(paused()[0].toMap()["id"], bId);
        QVERIFY(host.channel.hosting());
        QTRY_VERIFY_WITH_TIMEOUT(b.channel.chatReady(), 10000);
        QTRY_COMPARE(b.channel.gameId(), bId);
        QTRY_VERIFY(paused().isEmpty());
        QVERIFY(!host.channel.stopPausedGame(bId));
        QTRY_VERIFY_WITH_TIMEOUT(a.channel.chatReady(), 10000);
        QVERIFY(a.channel.currentGame()["phase"] != "playing");
    }

    void pausedGameExpiresAfterOneMinute() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), artist(dir.filePath("artist"),"Artist");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(artist.channel.ownId(),true));
        QVERIFY(artist.join(host.channel));
        QTRY_VERIFY(artist.channel.chatReady());
        auto& client=artist.channel;
        QVERIFY(client.gameAction("start", {{"id",""},{"round",0},{"game","draw"},{"capacity",2},{"teams",2}}));
        QTRY_COMPARE(client.currentGame()["phase"].toString(),"waiting");
        QVERIFY(client.gameAction("launch", {{"id",client.gameId()},{"round",client.currentGame()["round"]}}));
        QTRY_COMPARE(client.currentGame()["phase"].toString(),"playing");
        QElapsedTimer elapsed;
        elapsed.start();
        QVERIFY(host.channel.kick(client.ownId()));
        QCOMPARE(host.channel.pausedGames().size(),1);
        QTRY_VERIFY_WITH_TIMEOUT(host.channel.pausedGames().isEmpty(),65000);
        QVERIFY(elapsed.elapsed()>=60000);
        QVERIFY(host.channel.hosting());
    }

    void arcadeLastPlayerCanReconnectToTheLiveHost() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), artist(dir.filePath("artist"), "Artist");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        link.videoOnly = true;
        QVERIFY(host.channel.decide(artist.channel.ownId(), true));
        auto& client = artist.channel;
        QVERIFY(client.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(client.chatReady());
        QVERIFY(client.gameAction("start", {{"id",""},{"round",0},{"game","draw"},{"capacity",2},{"teams",2}}));
        auto view = [&] { return client.currentGame(); };
        QTRY_COMPARE(view()["phase"].toString(), "waiting");
        const auto id = view()["id"];
        QVERIFY(client.gameAction("launch", {{"id",id},{"round",view()["round"]}}));
        QTRY_COMPARE(view()["phase"].toString(), "playing");
        const auto choices = view()["data"].toMap()["choices"];
        QCOMPARE(choices.toList().size(), 3);
        QVERIFY(link.disconnectPrimary());
        QTRY_VERIFY(!client.chatReady());
        QTRY_VERIFY_WITH_TIMEOUT(client.chatReady(), 10000);
        QTRY_COMPARE(view()["phase"].toString(), "playing");
        QCOMPARE(view()["id"], id);
        QCOMPARE(view()["data"].toMap()["choices"], choices);
        QVERIFY(client.gameAction("play", {{"id",id},{"round",view()["round"]},
                                           {"input",QVariantMap{{"op","select"},{"index",0}}}}));
        QTRY_COMPARE(view()["data"].toMap()["mask"].toString(), choices.toList()[0].toString());
    }

    void frontierOrdersKeepOnlyTheLastUnsentDestinationAndRespectFog() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        DelayedLink link(host.channel.port());
        QVERIFY(guest.channel.join(host.channel.ownId(),"127.0.0.1",link.port()));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id",""},{"round",0},{"game","frontier"},{"capacity",4},{"teams",2}}));
        QTRY_COMPARE(guest.channel.games().size(),1);
        const auto id=host.channel.gameId();
        QVERIFY(guest.channel.gameAction("join", {{"id",id},{"round",firstGame(guest.channel)["round"]}}));
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(),2);
        QVERIFY(host.channel.gameAction("launch", {{"id",id},{"round",host.channel.currentGame()["round"]}}));
        auto view=[&] {return guest.channel.currentGame();};
        auto data=[&] {return view()["data"].toMap();};
        QTRY_COMPARE(view()["phase"].toString(),"playing");
        const int base=data()["home"].toInt(), w=data()["w"].toInt();
        const int serial=view()["round"].toInt();
        auto send=[&](QVariantMap input) {
            return guest.channel.gameAction("play", {{"id",id},{"round",view()["round"]},{"input",input}});
        };
        // The channel can bend across the sixth tile west of the castle.
        // Keep all orders on the starting clearing, as the board rejects water.
        const int destinations[]={base-2,base-1,base+2,base+1};
        link.holdReliable=true;
        for(int i=0;i<35;++i)
            QVERIFY(send({{"op","move"},{"id",0},{"kind",2},{"cell",destinations[i%4]}}));
        QVERIFY(send({{"op","build"},{"kind",1},{"cell",base-2*w}}));
        QVERIFY(send({{"op","move"},{"id",0},{"kind",1},{"cell",base+2*w}}));
        link.holdReliable=false;
        QTRY_COMPARE(view()["round"].toInt(),serial+4);
        const auto state=host.channel.currentGame()["data"].toMap();
        QCOMPARE(state["map"].toList()[base/w].toString().at(base%w),'?');
        for(const auto& site:state["sites"].toList()) QCOMPARE(site.toList()[1].toInt()%2,0);
        for(const auto& unit:state["units"].toList()) QCOMPARE(unit.toList()[1].toInt()%2,0);
        for(const auto& unit:data()["units"].toList()) {
            const auto row=unit.toList();
            if(row[1].toInt()==1) QCOMPARE(row[6].toInt(),row[2].toInt()==2 ? base+2 : base+2*w);
        }
        QVERIFY(guest.channel.chatError().isEmpty());
    }

    void sketchRestoresUnacknowledgedStrokeOnceAfterReconnect() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), artist(dir.filePath("artist"), "Artist");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        QVERIFY(host.channel.decide(artist.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        auto& client = artist.channel;
        QVERIFY(client.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(client.chatReady());
        QVERIFY(client.gameAction("start", {{"id",""},{"round",0},{"game","draw"},{"capacity",2},{"teams",2}}));
        QTRY_COMPARE(host.channel.games().size(), 1);
        const auto game = firstGame(host.channel);
        const auto id = game["id"];
        QVERIFY(host.channel.gameAction("join", {{"id",id},{"round",game["round"]}}));
        auto view = [&] { return client.currentGame(); };
        QTRY_COMPARE(view()["players"].toList().size(), 2);
        QVERIFY(client.gameAction("launch", {{"id",id},{"round",view()["round"]}}));
        QTRY_COMPARE(view()["phase"].toString(), "playing");
        auto play = [&](QVariantMap input) {
            return client.gameAction("play", {{"id",id},{"round",view()["round"]},{"input",input}});
        };
        QVERIFY(play({{"op","select"},{"index",0}}));
        QTRY_COMPARE(view()["data"].toMap()["phase"].toInt(), 1);
        auto strokes = [](LocalChannel& c) {
            return c.currentGame()["data"].toMap()["strokes"].toList();
        };
        // Prove the other player saw the ink before losing the artist's reply.
        const QVariantList first{-10,11,12};
        link.holdReliable = true;
        QVERIFY(play({{"op","ink"},{"points",first}}));
        QTRY_COMPARE(strokes(host.channel), first);
        link.disconnectAll();
        link.holdReliable = false;
        QTRY_VERIFY(!client.chatReady());
        QTRY_VERIFY_WITH_TIMEOUT(client.chatReady(), 10000);
        // The substitute may have added its own points while the artist was away.
        QTRY_COMPARE(view()["id"], id);
        QTRY_COMPARE(strokes(client), strokes(host.channel));
        const auto restored = strokes(client);
        QCOMPARE(restored.mid(0, first.size()), first);
        QCOMPARE(restored.count(first.first()), 1);
        const QVariantList second{-20,21};
        QVERIFY(play({{"op","ink"},{"points",second}}));
        QTRY_COMPARE(strokes(host.channel), restored + second);
        QTRY_COMPARE(strokes(client), restored + second);
    }

    void arcadeDrawingKeepsBatchesAcrossDelayedAcknowledgements_data() {
        QTest::addColumn<bool>("memberLeaves");
        QTest::newRow("delayed receipt") << false;
        QTest::newRow("room member disconnects before the first batch") << true;
    }

    void arcadeDrawingKeepsBatchesAcrossDelayedAcknowledgements() {
        QFETCH(bool, memberLeaves);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), artist(dir.filePath("artist"), "Artist");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        QVERIFY(host.channel.decide(artist.channel.ownId(), true));
        QVERIFY(artist.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        auto& client = artist.channel;
        QTRY_VERIFY(client.chatReady());
        QVERIFY(client.gameAction("start", {{"id",""},{"round",0},{"game","draw"},{"capacity",2},{"teams",2}}));
        auto view = [&] { return client.currentGame(); };
        auto send = [&](const QString& op, QVariantMap input = {}) {
            QVariantMap command{{"id",view()["id"]}, {"round",view()["round"]}};
            if (op == "launch") return client.gameAction(op,command);
            input.insert("op",op);
            command.insert("input",input);
            return client.gameAction("play",command);
        };
        QTRY_COMPARE(view()["phase"].toString(), "waiting");
        QVERIFY(send("launch"));
        QTRY_COMPARE(view()["phase"].toString(), "playing");
        QVERIFY(send("select", {{"index",1}}));
        QTRY_COMPARE(view()["data"].toMap()["phase"].toInt(), 1);
        if (memberLeaves) {
            // Hold the room update so the first batch crosses the disconnect.
            QVERIFY(host.join(host.channel));
            QTRY_VERIFY(host.channel.chatReady());
            auto visitor = std::make_unique<Device>(dir.filePath("visitor"), "Visitor");
            QVERIFY(host.channel.decide(visitor->channel.ownId(), true));
            QVERIFY(visitor->join(host.channel));
            QTRY_VERIFY(visitor->channel.chatReady());
            QTRY_COMPARE(host.channel.participants().size(), 3);
            QTRY_COMPARE(client.participants().size(), 3);
            link.holdReliable = true;
            visitor.reset();
            QTRY_COMPARE(host.channel.participants().size(), 2);
        }
        link.delay = 185;
        auto ink = [&] { return view()["data"].toMap()["strokes"].toList(); };
        const auto start = link.receivedBytes;
        const int serial = view()["round"].toInt();
        QVariantList expected;
        for (int i = 1; i <= 25; ++i) {
            const int point = i % 5 == 1 ? -i : i;
            expected.append(point);
            QVERIFY(send("ink", {{"points",QVariantList{point}}}));
        }
        link.holdReliable = false;
        QTRY_COMPARE_WITH_TIMEOUT(ink(), expected, 8500);
        const int commands = view()["round"].toInt() - serial;
        qInfo() << "25 points, accepted batches" << commands << "TLS return bytes" << link.receivedBytes - start;
        QCOMPARE(commands, 3);
        QVERIFY(send("clear"));
        QVERIFY(send("ink",{{"points",QVariantList{-10,11}}}));
        QTRY_COMPARE_WITH_TIMEOUT(ink(), (QVariantList{-10,11}), 2400);
    }

    void remotePlayerCanStillPlayAfterGameCreatorLeaves() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest"),
               controller(dir.filePath("controller"),"Controller");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* player:{&host,&guest}) {
            QVERIFY(player->join(host.channel));
            QTRY_VERIFY(player->channel.chatReady());
        }
        auto& remote=controller.channel;
        QVERIFY(remote.pairAddress("127.0.0.1:"+QString::number(host.channel.port())));
        QTRY_COMPARE(host.channel.controlRequests().size(),1);
        QVERIFY(host.channel.decideControl(remote.ownId(),true));
        QTRY_VERIFY(remote.controlConnected());
        QVERIFY(host.channel.setRemotePermission(remote.ownId(),true));
        QTRY_VERIFY(remote.remoteAllowed());
        QVERIFY(remote.setRemoteMode(true));
        QTRY_VERIFY(remote.remoteView()["canStartArcade"].toBool());
        QVERIFY(guest.channel.gameAction("start",{{"id",""},{"round",0},{"game","forest"},{"capacity",2},{"teams",1}}));
        QTRY_COMPARE(host.channel.games().size(),1);
        const auto id=guest.channel.gameId();
        auto view=[&] { return remote.remoteView()["currentGame"].toMap(); };
        QVERIFY(host.channel.gameAction("join",{{"id",id},{"round",firstGame(host.channel)["round"]}}));
        QTRY_COMPARE(guest.channel.currentGame()["players"].toList().size(),2);
        QVERIFY(guest.channel.gameAction("launch",{{"id",id},{"round",guest.channel.currentGame()["round"]}}));
        QTRY_COMPARE(view()["phase"].toString(),"playing");
        QCOMPARE(view()["owner"],guest.channel.ownId());
        QVERIFY(guest.channel.gameAction("leave",{{"id",id},{"round",guest.channel.currentGame()["round"]}}));
        QTRY_COMPARE(host.channel.currentGame()["owner"],host.channel.ownId());
        QTRY_COMPARE(view()["owner"],host.channel.ownId());
        QVERIFY(remote.controlConnected());
        QVERIFY(remote.gameAction("play",{{"id",id},{"round",view()["round"]},{"input",QVariantMap{{"op","ready"}}}}));
        QTRY_COMPARE(view()["data"].toMap()["phase"].toString(),"fight");
    }

    void remoteGuestCanJoinAnInviteAfterLosingStartPermission() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(host.listenWithUdp());
        QVERIFY(guest.listenWithUdp());
        const auto room = host.channel.ownId();
        const auto peer = guest.channel.ownId();
        QVERIFY(host.channel.decide(peer, true));
        QVERIFY(host.join(host.channel));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(host.channel.canStartArcade() && guest.channel.canStartArcade());
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(guest.channel.port())));
        QTRY_COMPARE(guest.channel.controlRequests().size(), 1);
        QVERIFY(guest.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(guest.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        auto view = [&] { return controller.channel.remoteView(); };
        QTRY_VERIFY(view().value("canStartArcade").toBool());
        const QVariantMap request{{"id",""},{"round",0},{"game","cloud"},{"capacity",2},{"teams",2}};
        QVERIFY(host.channel.gameAction("start", request));
        QTRY_COMPARE(view().value("games").toList().size(), 1);
        QVERIFY(host.channel.manageRoom(room, "deny:games", peer));
        QTRY_VERIFY(view().value("canJoinGame").toBool());
        QVERIFY(!view().value("canStartGame").toBool());
        QVERIFY(!view().value("canStartArcade").toBool());
        const auto invite = view().value("games").toList().first().toMap();
        QVERIFY(controller.channel.gameAction("join", {{"id",invite["id"]},{"round",invite["round"]}}));
        QTRY_COMPARE(guest.channel.currentGame().value("id"), invite["id"]);
        QTRY_COMPARE(view().value("currentGame").toMap().value("id"), invite["id"]);
        QVERIFY(!view().value("canJoinGame").toBool());
    }

    void arcadeControllerReceivesLiveDrawingWithoutRepeatedChatSnapshots() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(host.channel.port())));
        QTRY_COMPARE(host.channel.controlRequests().size(), 1);
        QVERIFY(host.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(host.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QTRY_VERIFY(controller.channel.remoteView().value("canStartArcade").toBool());
        QVERIFY(controller.channel.gameAction("start", {{"id",""}, {"round",0}, {"game","draw"}, {"capacity",2}, {"teams",2}}));
        auto view = [&] { return controller.channel.remoteView()["currentGame"].toMap(); };
        QTRY_COMPARE(view()["phase"].toString(), "waiting");
        auto send = [&](const QString& action, const QVariantMap& input = {}) {
            QVariantMap command{{"id",view()["id"]}, {"round",view()["round"]}};
            if (!input.isEmpty()) command.insert("input",input);
            return controller.channel.gameAction(action, command);
        };
        QVERIFY(send("launch"));
        QTRY_COMPARE(view()["phase"].toString(), "playing");
        QVERIFY(send("play", {{"op","select"}, {"index",1}}));
        QTRY_COMPARE(view()["data"].toMap()["phase"].toInt(), 1);
        QSignalSpy updates(&controller.channel, &LocalChannel::gameUpdated);
        for (int i = 1; i <= 3; ++i) {
            QVERIFY(send("play", {{"op","ink"}, {"points",QVariantList{-i, 42}}}));
            QTRY_COMPARE(view()["data"].toMap()["strokes"].toList().size(), 2*i);
        }
        QVERIFY(updates.size() >= 3);
        QVERIFY(send("play", {{"op","clear"}}));
        QTRY_VERIFY(view()["data"].toMap()["strokes"].toList().isEmpty());
        QVERIFY(send("leave"));
        QTRY_COMPARE(view()["phase"].toString(), "finished");
    }

    void guestCanTakeTheLastSeatWhileTheLobbyUpdateIsInFlight() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        DelayedLink link(host.channel.port());
        QVERIFY(guest.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start",
                                        {{"id", ""}, {"round", 0}, {"game", "convoy"}, {"capacity", 4}, {"teams", 2}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto invite = firstGame(guest.channel);
        const QVariantMap action{{"id", invite["id"]}, {"round", invite["round"]}};
        // The guest taps the visible invitation before the smaller capacity reaches them.
        link.holdReliable = true;
        auto resize = action;
        resize.insert("capacity", 2);
        QVERIFY(host.channel.gameAction("resize", resize));
        QTRY_COMPARE(host.channel.currentGame()["capacity"].toInt(), 2);
        QCOMPARE(firstGame(guest.channel)["capacity"].toInt(), 4);
        QVERIFY(guest.channel.gameAction("join", action));
        link.holdReliable = false;
        QTRY_VERIFY(!guest.channel.currentGame().isEmpty() || !guest.channel.chatError().isEmpty());
        QCOMPARE(guest.channel.currentGame()["id"], invite["id"]);
        QCOMPARE(guest.channel.currentGame()["capacity"].toInt(), 2);
        QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), 2);
    }

    void arcadeLobbyStaysOpenUntilItsCreatorFillsTheRemainingSeats() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest"),
            later(dir.filePath("later"), "Later");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.channel.decide(later.channel.ownId(), true));
        DelayedLink hostLink(host.channel.port());
        QVERIFY(host.channel.join(host.channel.ownId(), "127.0.0.1", hostLink.port()));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start",
                                        {{"id", ""}, {"round", 0}, {"game", "cloud"}, {"capacity", 6}, {"teams", 2}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = firstGame(guest.channel).value("id");
        auto send = [&](Device& d, const QString& action, QVariantMap input = {}) {
            if (action == "play") input = {{"input", input}};
            input.insert("id", id);
            input.insert("round", firstGame(d.channel).value("round"));
            return d.channel.gameAction(action, input);
        };
        QVERIFY(send(guest, "join"));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QTRY_COMPARE(guest.channel.currentGame().value("phase").toString(), "waiting");
        QVERIFY(send(guest, "launch"));
        QTRY_VERIFY(!guest.channel.chatError().isEmpty());
        QVERIFY(later.join(host.channel));
        QTRY_COMPARE(later.channel.games().size(), 1);
        QVERIFY(send(later, "join"));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 3);
        QTRY_COMPARE(later.channel.currentGame().value("id"), id);
        QVERIFY(send(later, "leave"));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QTRY_VERIFY(later.channel.canStartGame());
        // Let the guest see the launch before the host receives its own playing round.
        hostLink.holdReliable = true;
        QVERIFY(send(host, "launch"));
        QTRY_COMPARE(guest.channel.currentGame().value("phase").toString(), "playing");
        QTRY_VERIFY(later.channel.games().isEmpty());
        hostLink.holdReliable = false;
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), "playing");
        const auto players = guest.channel.currentGame().value("players").toList();
        QCOMPARE(players.size(), 6);
        QCOMPARE(players[1].toMap().value("id").toString(), guest.channel.ownId());
        for (int i = 2; i < 6; ++i) {
            QVERIFY(players[i].toMap()["computer"].toBool());
            QVERIFY(players[i].toMap()["name"].toString().startsWith('#'));
        }
        for (auto* player : {&host, &guest})
            for (int i = 0; i < 4; ++i) {
                QVERIFY(send(*player, "play", {{"op", "place"}, {"lane", i / 2}, {"slot", i % 2}, {"kind", 2}}));
                QTRY_COMPARE(
                    firstGame(player->channel)["data"].toMap()["line"].toList().value(4 * (i / 2) + i % 2).toInt(), 2);
            }
        QTRY_VERIFY(firstGame(guest.channel)["data"].toMap()["ready"].toList().value(0).toBool());
        QTRY_VERIFY(firstGame(host.channel)["data"].toMap()["fighting"].toBool());
        QVERIFY(send(host, "leave"));
        QTRY_VERIFY(guest.channel.currentGame()["players"].toList().value(0).toMap()["computer"].toBool());
        QCOMPARE(guest.channel.currentGame()["phase"].toString(), "playing");
        QVERIFY(guest.channel.joined());
        QVERIFY(guest.channel.messages().isEmpty());
    }

    void computerOpponentUsesOnlyTheGameSeatAndCancelsPendingWork() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel)); QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = firstGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("computer", {{"id", id}, {"round", 1}}));
        QTRY_VERIFY(!guest.channel.chatError().isEmpty());
        QCOMPARE(host.channel.currentGame().value("players").toList().size(), 1);
        QVERIFY(host.channel.gameAction("computer", {{"id", id}, {"round", 0}}));
        QTRY_VERIFY(!host.channel.chatError().isEmpty());
        QCOMPARE(host.channel.currentGame().value("players").toList().size(), 1);
        QVERIFY(host.channel.gameAction("computer", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QVERIFY(host.channel.currentGame().value("players").toList()[1].toMap().value("computer").toBool());
        QTRY_VERIFY(guest.channel.games().isEmpty());
        QVERIFY(participant(host.channel, "computer").isEmpty());
        QVERIFY(participant(guest.channel, "computer").isEmpty());
        QVERIFY(host.channel.gameView(host.channel.ownId(), id.toString(), "computer").isEmpty());
        QVERIFY(!host.channel.gameAction("leave", {{"id", id}, {"round", 1}}, host.channel.ownId(), "computer"));
        for (const auto& value : host.channel.savedChannels()) {
            QVERIFY(value.toMap().value("id") != "computer");
            QVERIFY(value.toMap().value("deviceId") != "computer");
        }
        QVERIFY(host.channel.gameAction("computer", {{"id", id}, {"round", 1}}));
        QTRY_VERIFY(!host.channel.chatError().isEmpty());
        QCOMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QVERIFY(host.channel.gameAction("setup", {{"id", id}, {"round", 1}, {"core", 35}, {"trap", 36}}));
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("playing"));
        QTRY_COMPARE(host.channel.currentGame().value("turn").toString(), host.channel.ownId());
        const auto round = host.channel.currentGame().value("round");
        QVERIFY(host.channel.gameAction("move", {{"id", id}, {"round", round}, {"from", 28}, {"to", 21}}));
        QTRY_COMPARE(host.channel.currentGame().value("turn").toString(), QString("computer"));
        QVERIFY(host.channel.gameAction("leave", {{"id", id}, {"round", host.channel.currentGame().value("round")}}));
        QTRY_COMPARE(host.channel.currentGame().value("winner").toString(), QString("computer"));
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("waiting"));
        const auto next = host.channel.currentGame();
        QTimer fence; fence.setSingleShot(true); fence.start(1400);
        QVERIFY(waitForEvents(&fence, &QTimer::timeout, [&] { return !fence.isActive(); }, 4000));
        QCOMPARE(host.channel.currentGame(), next);
        QCOMPARE(host.channel.currentGame().value("players").toList().size(), 1);
        QVERIFY(host.channel.hostHistory().value("records").toArray().isEmpty());
    }

    void computerWorkStopsOnConnectionLossOrHostClose_data() {
        QTest::addColumn<bool>("hostClose");
        QTest::newRow("creator-disconnect") << false;
        QTest::newRow("host-close") << true;
    }
    void computerWorkStopsOnConnectionLossOrHostClose() {
        QFETCH(bool, hostClose);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), creator(dir.filePath("creator"), "Creator");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(creator.channel.ownId(), true));
        DelayedLink link(host.channel.port()); link.videoOnly = true;
        QVERIFY(creator.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(creator.channel.chatReady());
        QVERIFY(creator.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_VERIFY(!creator.channel.gameId().isEmpty());
        const auto previous = creator.channel.gameId();
        QVERIFY(creator.channel.gameAction("computer", {{"id", previous}, {"round", 1}}));
        QTRY_COMPARE(creator.channel.currentGame().value("players").toList().size(), 2);
        if (hostClose) QVERIFY(host.channel.stopHost());
        else QVERIFY(link.disconnectPrimary());
        QTRY_VERIFY(!creator.channel.chatReady());
        QTRY_COMPARE(creator.channel.currentGame().value("phase").toString(), QString("cancelled"));
        QTRY_VERIFY(participant(host.channel, creator.channel.ownId()).isEmpty());
        if (hostClose) QVERIFY(host.listenWithUdp());
        QVERIFY(creator.join(host.channel)); QTRY_VERIFY(creator.channel.chatReady());
        QVERIFY(creator.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(creator.channel.currentGame().value("phase").toString(), QString("waiting"));
        QVERIFY(creator.channel.gameId() != previous);
        const auto next = creator.channel.currentGame();
        QTimer fence; fence.setSingleShot(true); fence.start(1400);
        QVERIFY(waitForEvents(&fence, &QTimer::timeout, [&] { return !fence.isActive(); }, 4000));
        QCOMPARE(creator.channel.currentGame(), next);
        QCOMPARE(creator.channel.currentGame().value("players").toList().size(), 1);
    }

    void humanJoinAndComputerSeatRace_data() {
        QTest::addColumn<bool>("computerFirst");
        QTest::newRow("computer-sent-first") << true;
        QTest::newRow("human-sent-first") << false;
    }
    void humanJoinAndComputerSeatRace() {
        QFETCH(bool, computerFirst);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel)); QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = firstGame(guest.channel).value("id");
        const auto computer = [&] { return host.channel.gameAction("computer", {{"id", id}, {"round", 1}}); };
        const auto human = [&] { return guest.channel.gameAction("join", {{"id", id}, {"round", 1}}); };
        if (computerFirst) { QVERIFY(computer()); QVERIFY(human()); }
        else { QVERIFY(human()); QVERIFY(computer()); }
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        const auto seat = host.channel.currentGame().value("players").toList()[1].toMap();
        if (seat.value("computer").toBool()) {
            QCOMPARE(seat.value("id").toString(), QString("computer"));
            QTRY_VERIFY(!guest.channel.chatError().isEmpty());
            QVERIFY(guest.channel.currentGame().isEmpty());
            QVERIFY(guest.channel.games().isEmpty());
        } else {
            QCOMPARE(seat.value("id").toString(), guest.channel.ownId());
            QTRY_VERIFY(!host.channel.chatError().isEmpty());
            QTRY_COMPARE(guest.channel.currentGame().value("id"), id);
        }
        QCOMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QVERIFY(host.channel.gameAction("leave", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("finished"));
    }

    void officeKeepsFutureFurnitureAndFinishesReadOnlyAcrossRestarts() {
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        const auto path=dir.filePath("host");
        QString hostId;
        {
            Device host(path,"Host",key);
            hostId=host.channel.ownId();
            QVERIFY(host.listenWithUdp());
            QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
        }
        // Open a newer host's saved office, including a future seat, tabletop item and wall.
        const QJsonArray next{3,2,200,1,0}, top{3,2,201,3,0,2}, floor{5,3,0,2,0}, mug{5,3,209,3,0,2};
        const QJsonArray style{0,34,0,0};
        QFile file(path+".channel");
        QVERIFY(file.open(QIODevice::ReadOnly));
        auto config=QJsonDocument::fromJson(file.readAll()).object();
        file.close();
        config.insert("channelName","Future");
        const QJsonObject decoration{{"colour",3},{"texture","bamboo"}};
        const QJsonObject layout{{"w",15},{"h",11},{"theme",0},{"style",style},{"items",QJsonArray{next,top,floor,mug}},
                                 {"futureDecor",decoration}};
        config.insert("channelLayouts",QJsonObject{{hostId,layout}});
        QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(config).toJson())>0);
        file.close();
        for(int run=0;run<2;++run) {
            Device host(path,"Host",key), guest(dir.filePath("guest"),"Guest");
            QVERIFY(host.listenWithUdp());
            const auto id=host.channel.ownId();
            QVERIFY(host.channel.decide(guest.channel.ownId(),true));
            for(auto* d:{&host,&guest}) {
                QVERIFY(d->join(host.channel));QTRY_VERIFY(!d->channel.office().isEmpty());
            }
            auto room=[&]{return guest.channel.office()["rooms"].toList().first().toMap();};
            QCOMPARE(room()["name"].toString(),QString("Future"));
            QVERIFY(!room().contains("futureDecor")); // Unknown local data isn't implicitly public.
            QCOMPARE(room()["style"].toList(),style.toVariantList());
            const QVariantList plant{1,1,2,1,0};
            if(!run) {
                QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
                for(const auto point:{QPoint(3,2),QPoint(5,3)})
                    QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",point.x()},{"y",point.y()},{"layer",0}}));
                QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,2,1,1,0}}}));
                QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{1,1,202,1,0}}}));
                QTRY_COMPARE(denied.size(),4);
                QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",plant}}));
            }
            QTRY_COMPARE(room()["items"].toList().size(),5);
            QVERIFY(file.open(QIODevice::ReadOnly));
            QCOMPARE(QJsonDocument::fromJson(file.readAll()).object()["channelLayouts"].toObject()[hostId].toObject()
                     ["futureDecor"].toObject(),decoration);
            file.close();
            QCOMPARE(room()["items"].toList().last().toList(),plant);
            QCOMPARE(room()["items"].toList().first().toList(),next.toVariantList());
            QVERIFY(host.channel.chatReady() && guest.channel.chatReady());
        }
    }

    void officeShowsLegacyVoiceGuestsWithoutSendingThemOfficeFrames() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
        const auto key=TlsIdentity::create();
        QVERIFY(host.channel.decide(key.id(),true));
        QSslSocket guest;
        guest.setSslConfiguration(key.configuration());
        connect(&guest,&QSslSocket::sslErrors,&guest,[&](const QList<QSslError>&){guest.ignoreSslErrors();});
        guest.connectToHostEncrypted("127.0.0.1",host.channel.port());
        QTRY_VERIFY(guest.isEncrypted());
        guest.write(wireFrame({{"type","hello"},{"version",1},{"name","Visitor"},{"available",true},{"muted",true}}));
        auto visitors=[&]{return host.channel.office()["people"].toMap();};
        QTRY_VERIFY(visitors().contains(key.id()));
        QCOMPARE(visitors()[key.id()].toMap()["room"].toInt(),0);
        QVERIFY(!visitors()[key.id()].toMap()["edit"].toBool());
        QVERIFY(visitors()[key.id()].toMap()["readOnly"].toBool());
        QVERIFY(host.channel.officeAction(host.channel.ownId(),{{"op","move"},{"room",0},{"x",4},{"y",4}}));
        QVERIFY(host.channel.sendChat("Lobby visitor message"));
        QTRY_VERIFY(!host.channel.chatPending());
        guest.write(wireFrame({{"type","ping"}}));
        QByteArray received;
        QTRY_VERIFY((received+=guest.readAll()).contains("\"pong\""));
        QJsonObject chatKey;
        bool delivered=false;
        while(received.size()>=4) {
            const auto size=qFromBigEndian<quint32>(received.constData());
            if(received.size()<size+4) break;
            const auto frame=QJsonDocument::fromJson(received.mid(4,size)).object();
            received.remove(0,size+4);
            QVERIFY(frame["type"]!="office");
            if(frame["type"]=="chatKey") chatKey=frame;
            if(frame["type"]!="chat") continue;
            const auto context="SquadSpeak/chat/v1/"+host.channel.ownId().toUtf8()+'/'+chatKey["epoch"].toString().toUtf8()+"/host";
            const auto plain=TlsIdentity::open(QByteArray::fromBase64(frame["data"].toString().toLatin1()),
                QByteArray::fromBase64(chatKey["key"].toString().toLatin1()),context);
            if(QJsonDocument::fromJson(plain).object()["record"].toObject()["text"]=="Lobby visitor message") delivered=true;
        }
        QVERIFY(delivered);
        guest.abort();
        QTRY_VERIFY(!visitors().contains(key.id()));
    }

    void officeEditorsCanOnlyReplaceObjectsInTheirOwnCatalogue() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
        const auto key=TlsIdentity::create();
        QVERIFY(host.channel.decide(key.id(),true));
        QSslSocket guest;
        guest.setSslConfiguration(key.configuration());
        connect(&guest,&QSslSocket::sslErrors,&guest,[&](const QList<QSslError>&){guest.ignoreSslErrors();});
        guest.connectToHostEncrypted("127.0.0.1",host.channel.port());
        QTRY_VERIFY(guest.isEncrypted());
        guest.write(wireFrame({{"type","hello"},{"version",1},{"name","Builder"},{"available",true},{"muted",true},
                               {"capabilities",QJsonArray{"office"}},{"catalog",QJsonArray{64,6,6,16,7}}}));
        auto editor=[&]{return host.channel.office()["people"].toMap()[key.id()].toMap();};
        QTRY_VERIFY(!editor().isEmpty());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.manageRoom(id,"grant:build",key.id()));
        QTRY_VERIFY(editor()["edit"].toBool());
        // The garden mirrors its outer planters. Keep the permitted edit on a free cell.
        const QVariantList future{1,1,87,1,0}, plant{3,1,2,1,0};
        auto items=[&]{return host.channel.office()["rooms"].toList().first().toMap()["items"].toList();};
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",future}}));
        QTRY_VERIFY(items().contains(future));
        guest.write(wireFrame({{"type","office"},{"action",QJsonObject{{"room",0},{"op","erase"},{"x",1},{"y",1}}}}));
        QByteArray received;
        QTRY_VERIFY((received+=guest.readAll()).contains("\"denied\":true"));
        guest.write(wireFrame({{"type","office"},{"action",QJsonObject{{"room",0},{"op","place"},{"item",QJsonArray::fromVariantList(plant)}}}}));
        QTRY_VERIFY(items().contains(plant));
        QVERIFY(items().contains(future));
        guest.abort();
    }

    void buildersShareEightPetsAndKeepConcurrentEditsAcrossRestart() {
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        for(int visit=0;visit<2;++visit) {
            Device host(dir.filePath("host"),"Host",key), guest(dir.filePath("guest"),"Guest");
            QVERIFY(host.listenWithUdp());
            if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
            QVERIFY(host.session.setSupporterEnabled(true));
            const auto id=host.channel.ownId(), peer=guest.channel.ownId();
            QVERIFY(host.channel.decide(peer,true));
            for(auto* d:{&host,&guest}) {
                QVERIFY2(d->joinAndWait(host.channel), qPrintable(d->channel.status()));
                QVERIFY(d->waitForOfficePresence());
            }
            const auto set=[&](Device& d,int index,int kind,int before=0) {
                return d.channel.officeAction(id,{{"op","pet"},{"room",0},{"slot",index},{"kind",kind},{"before",before}});
            };
            const auto pets=[&](Device& d){return d.channel.office()["pets"].toList();};
            QVERIFY(!set(guest,0,1));
            if(!visit) {
                QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
                QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
                QVERIFY(!set(host,8,1));
                QVERIFY(!set(host,-1,1));
                QVERIFY(!set(guest,0,12));
                for(int i=0;i<8;i++) QVERIFY(set(i%2?host:guest,i,i+1));
            }
            QTRY_COMPARE(pets(guest),QVariantList({1,2,3,4,5,6,7,8}));
            QTRY_COMPARE(pets(host),pets(guest));
            QTRY_COMPARE(host.channel.office()["trips"],guest.channel.office()["trips"]);
            if(!visit) {
                QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
                QVERIFY(set(guest,0,4,0)); // stale selection
                QTRY_COMPARE(denied.size(),1);
                QVERIFY(set(guest,7,11,8));
                QTRY_COMPARE(pets(host).last().toInt(),11);
                QVERIFY(set(host,7,8,11));
                QTRY_COMPARE(pets(host).last().toInt(),8);
                QVERIFY(host.channel.manageRoom(id,"deny:build",peer));
                QTRY_VERIFY(!guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
                QVERIFY(!set(guest,1,0,2));
            } else {
                QVERIFY(set(host,7,0,8));
                QTRY_COMPARE(pets(guest).last().toInt(),0);
            }
        }
    }

    void microphoneReachesAMutedListenerThroughTheVoiceMixer() {
        QTemporaryDir dir;
        Device source(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Listener");
        QVERIFY(source.listenWithUdp());
        QVERIFY(source.channel.decide(guest.channel.ownId(),true));
        QVERIFY(source.session.setMuted(false));
        QVERIFY(guest.session.setMuted(true));
        QVERIFY(source.joinAndWait(source.channel));
        QVERIFY(guest.joinAndWait(source.channel));
        QTRY_COMPARE(source.channel.microphoneMode(), squad::MicrophoneMode::Send);
        squad::VoiceMixer capture(2), playback(2,40);
        capture.setNoiseSuppression(0.5).setPacketLimit(source.channel.audioPacketLimit());
        QElapsedTimer elapsed;
        elapsed.start();
        int received=0;
        const auto id=source.channel.ownId();
        double peak=0;
        int sent=0;
        QTimer timer;
        connect(&guest.channel,&LocalChannel::audioReceived,&timer,[&](const QString& sender,const QByteArray& packet) {
            if(sender==id && playback.receive(sender,packet,elapsed.elapsed())) ++received;
        });
        timer.setTimerType(Qt::PreciseTimer);
        connect(&timer,&QTimer::timeout,&timer,[&] {
            std::array<float,1920> input{};
            for(int i=0;i<960;++i) {
                const auto t=double(sent*960+i)/48000;
                input[i*2]=input[i*2+1]=float(0.16*std::sin(2*std::numbers::pi*303*t));
            }
            const auto packets=capture.encode(input,48000);
            QCOMPARE(packets.size(),1);
            QVERIFY(source.channel.sendAudio(packets.front()));
            for(const auto sample:playback.render(48000,elapsed.elapsed()))peak=std::max(peak,std::abs(double(sample)));
            if(++sent==120)timer.stop();
        });
        const auto start=std::clock();
        timer.start(20);
        QVERIFY(waitForEvents([&]{return sent==120;},7000));
        // Let the last datagram reach the receiver. Real UDP can drop packets.
        if (received<sent) QTestEventLoop().enterLoopMSecs(40);
        QVERIFY(received>=110);
        qInfo()<<"Two voice clients, packets / elapsed ms / process CPU %"<<received<<elapsed.elapsed()
               <<100000.0*(std::clock()-start)/CLOCKS_PER_SEC/elapsed.elapsed();
        QVERIFY(peak>0.01);
    }
    void microphoneStaysLocalUntilAListenerJoins() {
        using Mode = squad::MicrophoneMode;
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.session.setMuted(false));
        QVERIFY(guest.session.setMuted(true));
        QVERIFY(host.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.participants().size(), 1);
        QCOMPARE(host.channel.microphoneMode(), Mode::LocalLevel);
        QVERIFY(guest.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.microphoneMode(), Mode::Send);
        QCOMPARE(guest.channel.microphoneMode(), Mode::Off);
        QVERIFY(host.session.setMuted(true));
        QCOMPARE(host.channel.microphoneMode(), Mode::Off);
        QVERIFY(host.session.setMuted(false));
        QCOMPARE(host.channel.microphoneMode(), Mode::Send);
        QVERIFY(guest.channel.leave());
        QTRY_COMPARE(host.channel.microphoneMode(), Mode::LocalLevel);
        QVERIFY(host.channel.leave());
        QCOMPARE(host.channel.microphoneMode(), Mode::Off);
    }
    void officeReactionIsLiveAndLeavesStatusIntact() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        const auto room=host.channel.ownId(), actor=guest.channel.ownId();
        QVERIFY(host.joinAndWait(host.channel));
        QVERIFY(guest.joinAndWait(host.channel));
        // The host can see the guest before the guest has received the room.
        QVERIFY(guest.waitForOfficePresence());
        auto person=[&](Device& d){return d.channel.office()["people"].toMap()[actor].toMap();};
        QTRY_VERIFY(!person(host).isEmpty());
        QSignalSpy seen(&host.channel,&LocalChannel::officeReaction);
        QSignalSpy own(&guest.channel,&LocalChannel::officeReaction);
        QVERIFY(guest.channel.officeAction(room,{{"op","mood"},{"mood",7}}));
        for (auto* device : {&host, &guest}) QTRY_COMPARE(person(*device)["mood"].toInt(),7);
        for(int i=1;i<=2;++i) {
            QVERIFY(guest.channel.reactInOffice(room,23));
            QTRY_COMPARE(seen.size(),i);
            QTRY_COMPARE(own.size(),i);
            QCOMPARE(seen.last(),QVariantList({room,actor,23}));
            for (auto* device : {&host, &guest}) {
                const auto status = person(*device);
                QCOMPARE(status["mood"].toInt(),7);
                QVERIFY(!status.contains("reaction"));
            }
        }
        QVERIFY(!guest.channel.reactInOffice(room,32));
        QVERIFY(guest.channel.reactInOffice(room,13));
        QCOMPARE(guest.channel.reactionOrder(),QVariantList({23,13}));
        QVERIFY(guest.channel.reactInOffice(room,13));
        QCOMPARE(guest.channel.reactionOrder(),QVariantList({13,23}));
        QVERIFY(host.channel.reactionOrder().isEmpty());
        QVERIFY(!guest.channel.office().contains("reactionCounts"));
    }
    void officePetTouchAndLureFollowTheSharedRouteAcrossLateJoins() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest"), late(dir.filePath("late"),"Late");
        QVERIFY(host.listenWithUdp());
        if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id=host.channel.ownId(), actor=guest.channel.ownId();
        for(auto* d:{&host,&guest,&late}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            if(d==&late)continue;
            QVERIFY(d->join(host.channel));
            QVERIFY(d->waitForOfficePresence());
        }
        const auto send=[&](Device& d,QVariantMap a) {a.insert("room",0);return d.channel.officeAction(id,a);};
        QVERIFY(send(host,{{"op","place"},{"item",QVariantList{3,4,100,2,0,0}}}));
        QVERIFY(send(host,{{"op","place"},{"item",QVariantList{11,4,99,2,0,0}}}));
        QVERIFY(send(host,{{"op","pet"},{"slot",0},{"kind",3},{"before",0}}));
        const auto trip=[](Device& d){return d.channel.office()["trips"].toList().value(0).toList();};
        QTRY_VERIFY(!trip(guest).isEmpty());
        QSignalSpy seen(&host.channel,&LocalChannel::officePetTouched), mine(&guest.channel,&LocalChannel::officePetTouched);
        QSignalSpy other(&late.channel,&LocalChannel::officePetTouched);
        const QVariantMap touch{{"op","stroke"},{"slot",0}};
        QVERIFY(send(guest,touch));
        QVERIFY(send(guest,touch)); // repeat is coalesced by the host
        QTRY_COMPARE(seen.size(),1);
        QTRY_COMPARE(mine.size(),1);
        QCOMPARE(seen.first(),QVariantList({id,0,actor}));
        QCOMPARE(mine.first(),seen.first());
        const auto prior=trip(guest);
        QVERIFY(send(guest,{{"op","lure"},{"x",11},{"y",4}}));
        QTRY_VERIFY(trip(host)!=prior);
        QVERIFY(trip(host).size()>5); // at least one step, not a second spawn
        QTRY_COMPARE(trip(guest),trip(host));
        QVERIFY(late.join(host.channel));
        QTRY_COMPARE(trip(late),trip(host));
        QCOMPARE(other.size(),0);
        QVERIFY(guest.channel.leave());
        QTRY_VERIFY(guest.channel.office().isEmpty());
        QVERIFY(guest.join(host.channel));
        QTRY_COMPARE(trip(guest),trip(host));
        QCOMPARE(seen.size(),1);
        QCOMPARE(mine.size(),1);
        QVERIFY(send(host,{{"op","room"},{"name","Study"},{"side",1},{"door",4},{"w",12},{"h",9},{"theme",1}}));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),2);
        const auto study=guest.channel.office()["rooms"].toList().last().toMap()["id"].toString();
        QVERIFY(host.channel.ownChannel(study)->decide(actor,true));
        QTRY_VERIFY(guest.channel.office()["rooms"].toList().value(1).toMap().contains("w"));
        QVERIFY(send(guest,{{"op","jump"},{"to",1},{"x",4},{"y",4}}));
        QTRY_COMPARE(guest.channel.office()["people"].toMap()[actor].toMap()["room"].toInt(),1);
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(study,{{"op","stroke"},{"slot",0},{"room",1}}));
        QTRY_COMPARE(denied.size(),1);
        QCOMPARE(seen.size(),1);
    }

    void officeReroutesPetsOnlyWhenAnEditBlocksTheirRemainingPath() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QVERIFY(d->waitForOfficePresence());
        }
        const auto send=[&](QVariantMap a) {a.insert("room",0);return host.channel.officeAction(id,a);};
        const auto trip=[](Device& d){return d.channel.office()["trips"].toList().value(0).toList();};
        QVERIFY(send({{"op","place"},{"item",QVariantList{3,4,100,2,0,0}}}));
        QVERIFY(send({{"op","place"},{"item",QVariantList{11,4,99,2,0,0}}}));
        QVERIFY(send({{"op","pet"},{"slot",0},{"kind",4},{"before",0}}));
        QTRY_VERIFY(!trip(guest).isEmpty());
        QVERIFY(send({{"op","lure"},{"x",11},{"y",4}}));
        QTRY_VERIFY(trip(guest).size()>5);
        const auto initial=trip(guest);
        QVERIFY(initial.mid(4).contains(167));
        QVERIFY(send({{"op","place"},{"item",QVariantList{1,1,13,1,0,0}}}));
        QVERIFY(send({{"op","group"},{"items",QVariantList{QVariant(QVariantList{7,4,13,1,0,0})}}}));
        QTRY_VERIFY(trip(guest)!=initial);
        QTRY_COMPARE(trip(host),trip(guest));
        QCOMPARE(trip(guest).last(),initial.last());
        QVERIFY(!trip(guest).mid(4).contains(167));
        const auto detour=trip(guest);
        QVERIFY(send({{"op","erase"},{"x",1},{"y",1}}));
        QTRY_COMPARE(guest.channel.office()["rooms"],host.channel.office()["rooms"]);
        QCOMPARE(trip(guest),detour);
    }

    void officeDogFollowsTheOwnerAfterAWait() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        QVERIFY(host.session.setSupporterEnabled(true));
        QVERIFY(host.join(host.channel));
        QVERIFY(host.waitForOfficePresence());
        const auto id=host.channel.ownId();
        const auto dog=[&]{return host.channel.office()["trips"].toList().value(0).toList();};
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,4,100,2,0,0}}}));
        QVERIFY(host.channel.officeAction(id,{{"op","pet"},{"room",0},{"slot",0},{"kind",2},{"before",0}}));
        QTRY_COMPARE(dog().value(4).toInt(),163);
        const auto start=host.channel.officeNow();
        QVERIFY(host.channel.officeAction(id,{{"op","move"},{"room",0},{"x",1},{"y",9}}));
        QTRY_VERIFY_WITH_TIMEOUT(dog().size()>5,11000);
        QVERIFY(dog()[1].toLongLong()>=start+3000);
        const auto end=dog().last().toInt();
        QVERIFY(std::abs(end%40-1)+std::abs(end/40-9)<=2);
    }

    void officeQuietPetRetreatsWithoutRevealingAPrivateRoom() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest"), late(dir.filePath("late"),"Late");
        QVERIFY(host.listenWithUdp());
        if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id=host.channel.ownId();
        auto join=[&](Device& d) {
            QVERIFY(host.channel.decide(d.channel.ownId(),true));
            QVERIFY(d.join(host.channel));
            QVERIFY(d.waitForOfficePresence());
        };
        join(host);
        auto send=[&](QVariantMap a) {a.insert("room",0);return host.channel.officeAction(id,a);};
        const auto rabbit=[&]{return host.channel.office()["trips"].toList().value(1).toList();};
        // A ball attracts the first available pet. A second animal finishing
        // its walk while the room is created must not decide this scenario.
        QVERIFY(send({{"op","move"},{"x",1},{"y",9}}));
        QVERIFY(send({{"op","room"},{"name","Garden"},{"side",1},{"door",4},{"w",9},{"h",8},{"theme",1}}));
        QVERIFY(send({{"op","place"},{"item",QVariantList{3,4,100,2,0,0}}}));
        QVERIFY(send({{"op","place"},{"item",QVariantList{11,4,101,2,0,0}}}));
        QVERIFY(send({{"op","pet"},{"slot",1},{"kind",3},{"before",0}}));
        QTRY_COMPARE(rabbit().value(4).toInt(),163);
        QVERIFY(send({{"op","lure"},{"x",11},{"y",4}}));
        QTRY_COMPARE(rabbit().value(3).toInt(),2);
        join(guest);join(late);
        QTRY_VERIFY_WITH_TIMEOUT(rabbit().last().toInt()>=1200,15500);
        // An animal crossing a private threshold must not disclose its route.
        QTRY_VERIFY(late.channel.office()["trips"].toList().value(1).toList().isEmpty());
        const auto garden=host.channel.office()["rooms"].toList().last().toMap()["id"].toString();
        QVERIFY(host.channel.ownChannel(garden)->decide(late.channel.ownId(),true));
        QTRY_COMPARE(late.channel.office()["trips"],host.channel.office()["trips"]);
        QCOMPARE(host.channel.office()["people"].toMap()[id].toMap()["room"].toInt(),0);
    }

    void officeClockAccountsForTheLinkDelayOnEntry() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QVERIFY(waitForEvents(&host.channel, &LocalChannel::officeChanged, [&] { return !host.channel.office().isEmpty(); }));
        DelayedLink link(host.channel.port());
        link.delay=180; // one-way impairment, so the midpoint can only compensate half
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QSignalSpy synced(&guest.channel, &LocalChannel::officeClockChanged);
        QVERIFY(guest.channel.join(host.channel.ownId(),"127.0.0.1",link.port()));
        QVERIFY(waitForEvents(&guest.channel, &LocalChannel::officeChanged, [&] { return !guest.channel.office().isEmpty(); }));
        // The initial room snapshot precedes the round-trip correction.
        QVERIFY(!synced.isEmpty() || synced.wait(4000));
        const auto skew = std::abs(host.channel.officeNow() - guest.channel.officeNow());
        QVERIFY2(skew < link.delay * 3 / 4, qPrintable(QString("Clock skew after sync: %1 ms").arg(skew)));
    }

    void officeHostEnforcesThreeRoomsEvenForAnExtendedEditor() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), editor=guest.channel.ownId();
        QVERIFY(host.channel.decide(editor,true));
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(guest.session.setSupporterEnabled(true));
#endif
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        QVERIFY(host.channel.manageRoom(id,"grant:build",editor));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[editor].toMap()["edit"].toBool());
        auto rooms=[&] { return guest.channel.office()["rooms"].toList(); };
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QSignalSpy full(&host.channel,&LocalChannel::officeRejected);
        for(int i=1;i<=3;i++) {
            const QVariantMap create{{"op","room"},{"room",0},{"side",1},{"door",i},
                                      {"w",10},{"h",7},{"theme",1},{"name","Summer"}};
            if(i==1) {
                QVERIFY(guest.channel.officeAction(id,create));
                QTRY_COMPARE(denied.size(),1);
                QCOMPARE(rooms().size(),1);
            }
            QVERIFY(host.channel.officeAction(id,create));
            if(i<3)QTRY_COMPARE(rooms().size(),i+1);
        }
        QTRY_COMPARE(full.size(),1);
        QCOMPARE(host.channel.ownedChannels().size(),3);
        QCOMPARE(rooms().size(),3);
        QVERIFY(!guest.channel.office()["petSupport"].toBool());
        QVERIFY(!guest.channel.officeAction(id,{{"op","pet"},{"room",0},{"slot",0},{"kind",1},{"before",0}}));
        // The two local rooms can each have another door. No external
        // destination or editor with structural permissions is offered.
        const auto targets=host.channel.officePortalTargets();
        QCOMPARE(targets.size(),2);
        for (const auto& target : targets)
            QVERIFY(target.toMap().value("owned").toBool());
        QVERIFY(guest.channel.officePortalTargets().isEmpty());
    }

    void officeSharesGeometryOnlyWithAdmittedVisitors() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Visitor");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), who=guest.channel.ownId();
        QVERIFY(host.channel.decide(who,true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Gallery"},{"theme",9},
                                               {"side",1},{"door",4},{"w",17},{"h",7}}));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),2);
        const auto target=host.channel.office()["rooms"].toList().value(1).toMap()["id"].toString();
        auto* gallery=host.channel.ownChannel(target);
        QVERIFY(gallery);
        QVERIFY(!host.channel.addOwnedChannel("Unlinked").isEmpty());
        QVERIFY(guest.join(host.channel));
        auto rooms=[&]{return guest.channel.office()["rooms"].toList();};
        auto door=[&]{return rooms().value(1).toMap();};
        QTRY_COMPARE(rooms().size(),3);
        QVERIFY(!door().contains("w"));
        QCOMPARE(door().keys(),QStringList({"gate","id","name"}));
        QVERIFY(rooms()[2].toMap().isEmpty());
        QVERIFY(!guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",4}}));
        QVERIFY(gallery->decide(who,true));
        QTRY_COMPARE(door()["w"].toInt(),17);
        QVERIFY(gallery->setBlocked(who,true));
        QTRY_VERIFY(!door().contains("theme"));
        QVERIFY(gallery->setBlocked(who,false));
        QTRY_COMPARE(door()["w"].toInt(),17);
        QVERIFY(gallery->setHostPassword("art"));
        QTRY_VERIFY(!gallery->passwordBusy());
        QTRY_VERIFY(!door().contains("w"));
        QVERIFY(gallery->setHostPassword(""));
        QTRY_COMPARE(door()["w"].toInt(),17);
        QVERIFY(gallery->decide(who,false));
        QTRY_VERIFY(!door().contains("h"));
    }

    void officeDockingFindsTheNearestFreeReturnDoor() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), hall=host.channel.addOwnedChannel("Hall");
        const auto annex=host.channel.addOwnedChannel("Annex");
        QVERIFY(host.join(host.channel));
        auto plan=[&]{return host.channel.office()["rooms"].toList();};
        QTRY_COMPARE(plan().size(),3);
        QVERIFY(host.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",4}}));
        QTRY_COMPARE(host.channel.office()["host"].toString(),hall);
        QVERIFY(host.channel.officeAction(hall,{{"op","link"},{"room",1},{"to",annex},{"side",3},{"door",5}}));
        QTRY_COMPARE(plan()[2].toMap()["parent"].toInt(),1);
        QVERIFY(host.channel.officeAction(hall,{{"op","jump"},{"room",1},{"to",0},{"x",4},{"y",4}}));
        QTRY_COMPARE(host.channel.office()["host"].toString(),id);
        QVERIFY(host.channel.officeAction(id,{{"op","link"},{"room",0},{"to",hall},{"side",1},{"door",4}}));
        QTRY_COMPARE(plan()[1].toMap()["parent"].toInt(),0);
        QCOMPARE(std::abs(plan()[1].toMap()["back"].toInt()-5),1);
        QCOMPARE(plan()[2].toMap()["door"].toInt(),5);
    }

    void officeRepositionsEitherEndAndRejectsConflictingMoves() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Builder");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), user=guest.channel.ownId();
        const auto gallery=host.channel.addOwnedChannel("Gallery");
        const auto kitchen=host.channel.addOwnedChannel("Kitchen");
        QVERIFY(host.channel.decide(user,true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_COMPARE(d->channel.office()["rooms"].toList().size(),3);
        }
        auto room=[&]{return host.channel.office()["rooms"].toList().value(1).toMap();};
        QVERIFY(host.channel.manageRoom(id,"grant:build",user));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[user].toMap()["edit"].toBool());
        QVERIFY(host.channel.officeAction(id,{{"op","link"},{"room",0},{"side",1},{"door",3},{"to",gallery}}));
        QTRY_COMPARE(room()["door"].toInt(),3);
        const QVariantMap move{{"op","shift"},{"room",0},{"side",2},{"door",6},{"back",4},{"to",gallery}};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(id,move));
        QTRY_COMPARE(denied.size(),1);
        QCOMPARE(room()["door"].toInt(),3);
        QVERIFY(host.channel.officeAction(id,move));
        QTRY_COMPARE(room()["back"].toInt(),4);
        QCOMPARE(room()["side"].toInt(),2);
        QVERIFY(host.channel.officeAction(id,{{"op","link"},{"room",0},{"side",1},{"door",5},{"to",kitchen}}));
        QTRY_COMPARE(host.channel.office()["rooms"].toList()[2].toMap()["door"].toInt(),5);
        QSignalSpy conflict(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","shift"},{"room",0},{"side",1},{"door",5},{"back",4},{"to",gallery}}));
        QTRY_COMPARE(conflict.size(),1);
        QCOMPARE(room()["door"].toInt(),6);
        QVERIFY(host.channel.officeAction(id,{{"op","move"},{"room",0},{"x",6},{"y",10}}));
        QTRY_COMPARE(host.channel.office()["people"].toMap()[id].toMap()["y"].toInt(),10);
        QVERIFY(host.channel.officeAction(id,{{"op","enter"},{"room",0},{"to",1}}));
        QTRY_COMPARE(host.channel.office()["host"].toString(),gallery);
        QTRY_COMPARE(host.channel.office()["people"].toMap()[id].toMap()["x"].toInt(),4);
        QVERIFY(host.channel.officeAction(gallery,{{"op","shift"},{"room",1},{"side",0},{"door",8},{"back",7},{"to",id}}));
        QTRY_COMPARE(room()["back"].toInt(),8);
        QCOMPARE(room()["door"].toInt(),7);
        // A missing local offset must not silently reset the return door to centre.
        QVERIFY(host.channel.officeAction(gallery,{{"op","shift"},{"room",1},{"side",0},{"back",7},{"to",id}}));
        QTRY_COMPARE(conflict.size(),2);
        QCOMPARE(room()["back"].toInt(),8);
    }

    void officeUnlinkKeepsTheChannelAndRequiresTheOwner() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Builder");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        const auto child=host.channel.addOwnedChannel("Cinema");
        QVERIFY(!child.isEmpty());
        QVERIFY(host.channel.decide(peer,true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_COMPARE(d->channel.office()["rooms"].toList().size(),2);
        }
        auto cinema=[&]{return guest.channel.office()["rooms"].toList().value(1).toMap();};
        QVERIFY(cinema().isEmpty());
        QVERIFY(host.channel.ownChannel(child)->decide(peer,true));
        QTRY_COMPARE(cinema()["id"].toString(),child);
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
        const QVariantMap link{{"op","link"},{"room",0},{"side",1},{"door",4},{"to",child}};
        const QVariantMap unlink{{"op","unlink"},{"room",0},{"to",child}};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(id,link));
        QTRY_COMPARE(denied.size(),1);
        QCOMPARE(cinema()["parent"].toInt(),-1);
        QVERIFY(host.channel.officeAction(id,link));
        QTRY_COMPARE(cinema().value("parent",-1).toInt(),0);
        QVERIFY(guest.channel.officeAction(id,unlink));
        QTRY_COMPARE(denied.size(),2);
        QCOMPARE(cinema()["parent"].toInt(),0);
        QVERIFY(host.channel.officeAction(id,unlink));
        QTRY_COMPARE(cinema()["parent"].toInt(),-1);
        QCOMPARE(cinema()["id"].toString(),child);
        QVERIFY(host.channel.ownChannel(child)->setChannelName("Stage"));
        QTRY_COMPARE(cinema()["name"].toString(),QString("Stage"));
        QVERIFY(host.channel.removeOwnedChannel(child));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),1);
    }

    void officeGroupBudgetCoversConfiguredObjects() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        const auto id=host.channel.ownId();
        const auto code=LocalChannel::phoneTarget("mumble://127.0.0.1:1").value("code");
        QVariantList items;
        for(int i=0;i<4;++i)
            items.append(QVariant(QVariantList{5+i,2,105,4,0,0,0,code,QString(32,QChar(0x6797))}));
        const QVariantMap group{{"op","group"},{"room",0},{"items",items}};
        QVERIFY(QJsonDocument::fromVariant(group).toJson(QJsonDocument::Compact).size()>512);
        QVERIFY(host.channel.officeAction(id,group));
        for(const auto& item:items)
            QTRY_VERIFY(host.channel.office()["rooms"].toList().value(0).toMap()["items"].toList().contains(item));
    }

    void officeLargePlanArrivesIntactBeforeEditsAndChat() {
        QTemporaryDir dir;
        const auto key = TlsIdentity::create();
        const auto path = dir.filePath("host");
        QString id;
        {
            Device host(path,"Host",key);
            QVERIFY(host.listenWithUdp());
            id = host.channel.ownId();
            QVERIFY(host.join(host.channel));
            QTRY_VERIFY(!host.channel.office().isEmpty());
        }
        // One valid room can exceed the old per-packet limit, even with no neighbours.
        QJsonArray items;
        const auto domain = QString("a").repeated(60);
        const auto address = QStringList{domain,domain,domain,domain,"example"}.join('.');
        for(int i=0;i<96;++i) {
            const auto target = QString("%1").arg(i+1,64,16,QChar('0'));
            items.append(QJsonArray{i%12,i/12,106,0,0,0,0,
                          QJsonArray{target,target,address,5000,QString(96,QChar(0x6797))}});
        }
        QVERIFY(QJsonDocument(items).toJson(QJsonDocument::Compact).size()>65536);
        QFile file(path+".channel");
        QVERIFY(file.open(QIODevice::ReadOnly));
        auto config=QJsonDocument::fromJson(file.readAll()).object();
        file.close();
        config.insert("channelLayouts",QJsonObject{{id,QJsonObject{{"w",15},{"h",11},{"theme",0},{"items",items}}}});
        QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(config).toJson())>0);
        file.close();
        Device host(path,"Host",key), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office()["rooms"].toList().isEmpty());
            QCOMPARE(d->channel.office()["rooms"].toList()[0].toMap()["items"].toList(),items.toVariantList());
        }
        // An office client that only understands single-frame plans remains
        // present as a voice participant. No partial layout or later edit reaches it.
        const auto old=TlsIdentity::create();
        QVERIFY(host.channel.decide(old.id(),true));
        QSslSocket reader;
        reader.setSslConfiguration(old.configuration());
        connect(&reader,&QSslSocket::sslErrors,&reader,[&]{reader.ignoreSslErrors();});
        reader.connectToHostEncrypted("127.0.0.1",host.channel.port());
        QTRY_VERIFY(reader.isEncrypted());
        reader.write(wireFrame({{"type","hello"},{"version",1},{"name","Reader"},{"muted",true},
                                {"available",true},{"capabilities",QJsonArray{"office"}},{"catalog",QJsonArray{64,6,6,16}}}));
        QByteArray received;
        QTRY_VERIFY((received+=reader.readAll()).contains("\"denied\":true"));
        QTRY_VERIFY_WITH_TIMEOUT(host.channel.office()["people"].toMap()[old.id()].toMap()["readOnly"].toBool(),1500);
        QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",0},{"y",0},{"layer",0}}));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().value(0).toMap()["items"].toList().size(),95);
        reader.write(wireFrame({{"type","ping"}}));
        QTRY_VERIFY((received+=reader.readAll()).contains("\"pong\""));
        QVERIFY(!received.contains("\"rooms\":") && !received.contains("\"delta\":"));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(guest.channel.sendChat("hello"));
        QTRY_VERIFY(!host.channel.messages().isEmpty());
        QCOMPARE(host.channel.messages().last().toMap()["text"].toString(),QString("hello"));
    }

    void officeThirtyTwoFullRoomsSurviveJoinAndRejectAnotherRoom() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        const auto path=dir.filePath("host");
        QStringList ids;
        {
            Device host(path,"Host",key);
            QVERIFY(host.session.setSupporterEnabled(true));
            QVERIFY(host.listenWithUdp());
            ids.append(host.channel.ownId());
            for(int i=1;i<32;++i) {
                const auto added=host.channel.addOwnedChannel(QString("Atrium %1").arg(i));
                QVERIFY(!added.isEmpty());
                ids.append(added);
            }
            QVERIFY(host.join(host.channel));QTRY_VERIFY(!host.channel.office().isEmpty());
        }
        QJsonArray items,ink;
        QJsonObject rooms;
        for(int i=0;i<96;++i)items.append(QJsonArray{10+i%16,10+i/16,i?91:51,10,2,0,1});
        for(int i=0;i<360;++i)ink.append(-100001-i);
        for(int i=0;i<32;++i) {
            QJsonObject layout{{"w",36},{"h",28},{"theme",16},{"items",items},{"ink",ink}};
            if(i) {layout.insert("parent",ids[i-1]);layout.insert("door",4);}
            rooms.insert(ids[i],layout);
        }
        QVERIFY(QJsonDocument(rooms).toJson(QJsonDocument::Compact).size()>65536);
        QFile file(path+".channel");
        QVERIFY(file.open(QIODevice::ReadOnly));
        auto config=QJsonDocument::fromJson(file.readAll()).object();
        file.close();
        config.insert("channelLayouts",rooms);
        QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(config).toJson())>0);
        file.close();
        Device host(path,"Host",key), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.session.setSupporterEnabled(true));
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        const auto id=host.channel.ownId();
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_COMPARE_WITH_TIMEOUT(d->channel.office()["rooms"].toList().size(),32,3000);
            const auto view=d->channel.office()["rooms"].toList();
            QCOMPARE(view[0].toMap()["items"].toList(),items.toVariantList());
            QVERIFY(!view[0].toMap().contains("ink")); // Layout data cannot inject strokes into chat history.
            for(int i=1;i<32;++i) {
                const auto room=view[i].toMap();
                if(d==&guest) {
                    if(i==1)QCOMPARE(room.keys(),QStringList({"gate","id","name"}));
                    else QVERIFY(room.isEmpty());
                    continue;
                }
                QCOMPARE(room["id"].toString(),ids[i]);
                QCOMPARE(room["parent"].toInt(),i-1);
                QVERIFY(!room.contains("ink"));
                QCOMPARE(room["items"].toList().size(),d==&host && i==1?96:0);
            }
        }
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Too many"},
                                              {"w",10},{"h",8},{"theme",1},{"door",6}}));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(host.channel.officeAction(id,{{"op","move"},{"room",0},{"x",4},{"y",3}}));
        QTRY_COMPARE(guest.channel.office()["people"].toMap()[id].toMap()["x"].toInt(),4);
        QCOMPARE(guest.channel.office()["rooms"].toList().size(),32);
#endif
    }

    void officeExpiryKeepsExistingRoomsAndPetsButOnlyAllowsRemovalAboveTheLimit() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        QVERIFY(host.channel.decide(peer,true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));QVERIFY(d->waitForOfficePresence());
        }
        auto send=[&](QVariantMap action){return host.channel.officeAction(id,action);};
        auto rooms=[&] {return guest.channel.office()["rooms"].toList();};
        auto people=[&] {return guest.channel.office()["people"].toMap();};
        QVERIFY(host.session.setSupporterEnabled(true));
        QTRY_COMPARE(guest.channel.office()["roomLimit"].toInt(),32);
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(people()[peer].toMap()["edit"].toBool());
        for(int i=1;i<=3;i++) {
            QVERIFY(send({{"op","room"},{"room",0},{"name",QString::number(i)},{"w",10},{"h",7},
                          {"theme",1},{"door",i},{"side",1}}));
            QTRY_COMPARE(rooms().size(),i+1);
        }
        const QVariantList plant{7,5,2,0,0};
        QVERIFY(send({{"op","place"},{"room",0},{"item",plant}}));
        QTRY_VERIFY(rooms()[0].toMap()["items"].toList().contains(plant));
        QVERIFY(send({{"op","pet"},{"room",0},{"slot",0},{"kind",2},{"before",0}}));
        QTRY_COMPARE(guest.channel.office()["pets"].toList().value(0).toInt(),2);
        QVERIFY(host.session.setSupporterEnabled(false));
        QTRY_COMPARE(guest.channel.office()["roomLimit"].toInt(),3);
        QCOMPARE(rooms().size(),4);
        QCOMPARE(guest.channel.office()["pets"].toList().value(0).toInt(),2);
        QVERIFY(guest.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",7},{"y",5}}));
        QTRY_VERIFY(!rooms()[0].toMap()["items"].toList().contains(plant));
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(send({{"op","place"},{"room",0},{"item",plant}}));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(guest.channel.officeAction(id,{{"op","pet"},{"room",0},{"slot",0},{"kind",0},{"before",2}}));
        QTRY_COMPARE(guest.channel.office()["pets"].toList().value(0).toInt(),0);
        QVERIFY(host.channel.removeOwnedChannel(rooms().last().toMap()["id"].toString()));
        QTRY_COMPARE(rooms().size(),3);
        QVERIFY(host.channel.addOwnedChannel("Full").isEmpty());
        QVERIFY(guest.channel.officeAction(id,{{"op","place"},{"room",0},{"item",plant}}));
        QTRY_VERIFY(rooms()[0].toMap()["items"].toList().contains(plant));
#endif
    }

    void officeSameSpeciesKeepsDistinctSeededPacesOnRestart() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        QList<int> previous;
        for(int pass=0;pass<2;++pass) {
            Device host(dir.filePath("host"),"Host",key);
            QVERIFY(host.session.setSupporterEnabled(true));
            QVERIFY(host.listenWithUdp());
            QVERIFY(host.join(host.channel));QVERIFY(host.waitForOfficePresence());
            const auto trips=[&]{return host.channel.office()["trips"].toList();};
            QList<int> speeds;
            for(int i=0;i<5;++i) {
                if(!pass)QVERIFY(host.channel.officeAction(host.channel.ownId(),{{"op","pet"},{"room",0},
                    {"slot",i},{"kind",2},{"before",0}}));
                QTRY_VERIFY(!trips().value(i).toList().isEmpty());
                speeds.append(trips()[i].toList().at(2).toInt());
            }
            QVERIFY(QSet<int>(speeds.begin(),speeds.end()).size()>1);
            if(pass)QCOMPARE(speeds,previous);
            previous=speeds;
        }
#endif
    }

    void officeJumpsToTheFirstUnreadMessageWithoutMarkingItRead() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(host.join(host.channel)); QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(!guest.channel.office().isEmpty() && guest.channel.chatReady() && host.channel.chatReady());
        QTRY_VERIFY(!guest.channel.historyLoading());
        QVERIFY(!guest.channel.loadMessage(0));
        QCOMPARE(guest.channel.firstUnread(),0);
        QVERIFY(host.channel.sendChat("Start"));
        QTRY_VERIFY(guest.channel.firstUnread()>0);
        const auto first=guest.channel.firstUnread();
        QTRY_VERIFY(!host.channel.chatPending());
        QVERIFY(host.channel.sendChat("End"));
        QTRY_COMPARE(memberMessages(guest.channel).size(),2);
        QCOMPARE(guest.channel.firstUnread(),first);
        const auto last=guest.channel.messages().last().toMap()["sequence"].toLongLong();
        QVERIFY(!guest.channel.loadMessage(last+1));
        QVERIFY(guest.channel.loadMessage(last));
        QTRY_VERIFY(!guest.channel.historyLoading());
        QCOMPARE(memberMessages(guest.channel).size(),1);
        QVERIFY(guest.channel.hasOlderMessages());
        QCOMPARE(guest.channel.firstUnread(),first);
        QVERIFY(guest.channel.loadMessage(first));
        QTRY_VERIFY(!guest.channel.historyLoading());
        QCOMPARE(memberMessages(guest.channel).size(),2);
        QVERIFY(guest.channel.markChatRead(host.channel.ownId(), last));
        QCOMPARE(guest.channel.firstUnread(),0);
    }

    void officePrimaryRoomCannotBeRemovedOrForgottenWhileJoined() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto lobby=host.channel.ownId();
        QVERIFY(host.join(host.channel));
        QTRY_COMPARE(host.channel.joinedHostId(),lobby);
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(!host.channel.removeOwnedChannel(lobby));
        QVERIFY(!host.channel.manageRoom(lobby,"delete",lobby));
        QVERIFY(!host.channel.removeChannel(lobby));
        QCOMPARE(host.channel.joinedHostId(),lobby);
        QCOMPARE(host.channel.ownedChannels().first().toMap()["id"].toString(),lobby);
        QVERIFY(host.channel.sendChat("Still here"));
    }

    void officeLobbyResizePreservesPaintAndWalls() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel));
        const auto room=[&] { return host.channel.office()["rooms"].toList().value(0).toMap(); };
        QTRY_COMPARE(room()["w"].toInt(),15);
        const auto resize=[&](int w) { return host.channel.officeAction(id,{{"op","resize"},{"room",0},
            {"name",room()["name"]},{"w",w},{"h",room()["h"]},{"theme",room()["theme"]},{"style",room()["style"]}}); };
        QVERIFY(resize(16));
        QTRY_COMPARE(room()["w"].toInt(),16);
        QVERIFY(host.channel.officeAction(id,{{"op","wall"},{"room",0},{"wall",QVariantList{15,5,1,1}}}));
        QTRY_VERIFY(room()["walls"].toString().contains("f511"));
        QSignalSpy rejected(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(resize(15));
        QTRY_COMPARE(rejected.count(),1);
        QCOMPARE(room()["w"].toInt(),16);
        QVERIFY(room()["walls"].toString().contains("f511"));
        QVERIFY(host.channel.officeAction(id,{{"op","wall"},{"room",0},{"wall",QVariantList{15,5,1,-1}}}));
        QTRY_VERIFY(!room()["walls"].toString().contains("f511"));
        QVERIFY(host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{15,5,6}}}));
        QTRY_COMPARE(room()["tiles"].toString().at(5*16+15),QChar('6'));
        rejected.clear();
        QVERIFY(resize(15));
        QTRY_COMPARE(rejected.count(),1);
        QCOMPARE(room()["tiles"].toString().at(5*16+15),QChar('6'));
        QVERIFY(host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{15,5,7}}}));
        QTRY_COMPARE(room()["tiles"].toString().at(5*16+15),QChar('7'));
        QVERIFY(resize(15));
        QTRY_COMPARE(room()["w"].toInt(),15);
        // Clear the original garden's two partitions and coloured edge tiles.
        for (const int y : {3,6}) {
            QVERIFY(host.channel.officeAction(id,{{"op","wall"},{"room",0},{"wall",QVariantList{14,y,2,-1,true}}}));
            const auto key=QString("e%12").arg(y);
            QTRY_VERIFY(!room()["partitions"].toString().contains(key));
        }
        for (const int y : {0,1,2,3,7,8,9,10}) {
            QVERIFY(host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{14,y,-1}}}));
            QTRY_COMPARE(room()["tiles"].toString().at(y*15+14),QChar('.'));
        }
        QVERIFY(resize(14));
        QTRY_COMPARE(room()["w"].toInt(),14);
        QVERIFY(!host.channel.removeOwnedChannel(id));
    }

    void officeLobbyBelongsToTheHostAndSurvivesRestart() {
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        QVariantList plan;
        for(int visit=0;visit<2;++visit) {
            Device host(dir.filePath("host"),"Host",key);
            QVERIFY(host.listenWithUdp());
            QVERIFY(host.join(host.channel));
            QTRY_VERIFY(host.channel.chatReady());
            const auto rooms=[&] { return host.channel.property("office").toMap()["rooms"].toList(); };
            QTRY_VERIFY(!rooms().isEmpty());
            if(visit) {
                QCOMPARE(rooms(),plan);
                QVERIFY(!host.channel.office().contains("chat"));
                QCOMPARE(host.channel.office()["sidebar"].toInt(), 417);
                QVERIFY(!host.channel.office()["pinned"].toBool());
                continue;
            }
            const auto garden=rooms().first().toMap();
            QCOMPARE(garden["theme"].toInt(),8);
            QCOMPARE(garden["style"].toList(),QVariantList({2,5,0,0}));
            QSet<int> objects;
            for (const auto& entry : garden["items"].toList()) objects.insert(entry.toList().at(2).toInt());
            QVERIFY(objects.contains(102) && objects.contains(103) && objects.contains(104));
            for (int kind : {0, 7, 9, 36, 46, 51, 87, 89, 97}) QVERIFY(objects.contains(kind));
            const QVariantList boards{0,3,0,0};
            QVERIFY(host.channel.officeAction(host.channel.ownId(),{{"op","resize"},{"room",0},{"name","Studio"},
                {"w",15},{"h",11},{"theme",1},{"style",boards}}));
            QTRY_COMPARE(rooms().first().toMap()["style"].toList(),boards);
            QVERIFY(host.channel.officeAction(host.channel.ownId(),{{"op","room"},{"room",0},{"name","Kino"},{"w",15},{"h",9},{"theme",3},{"door",4},{"style",QVariantList{2,3,1,1}}}));
            QTRY_COMPARE(rooms().size(),2);
            const QVariantList expected{2,3,1,1};
            QCOMPARE(rooms().last().toMap()["style"].toList(),expected);
            QVERIFY(!host.channel.officeAction(host.channel.ownId(),{{"op","view"},{"sidebar",-1}}));
            QVERIFY(host.channel.officeAction(host.channel.ownId(),{{"op","view"},{"sidebar",417},{"pinned",false}}));
            QVERIFY(!host.channel.officeAction(host.channel.ownId(),{{"op","view"},{"chat",true}}));
            plan=rooms();
        }
    }

    void officeExternalPadRequiresConsentAndChecksTheDestination() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        qint64 now=QDateTime::currentMSecsSinceEpoch();
        Device source(dir.filePath("source"),"Source"),
               target(dir.filePath("target"),"Target",TlsIdentity::create(),[&]{return now;}),
               visitor(dir.filePath("visitor"),"Visitor");
        QVERIFY(source.listenWithUdp());
        QVERIFY(source.session.setSupporterEnabled(true));
        QVERIFY(target.listenWithUdp());
        const auto from=source.channel.ownId(), to=target.channel.ownId(), guest=visitor.channel.ownId();
        QVERIFY(target.channel.decide(from,true));
        QVERIFY(source.channel.decide(from,true));
        QVERIFY(source.channel.decide(guest,true));
        QVERIFY(source.join(target.channel)); // authenticate and save the target first
        QTRY_COMPARE(source.channel.joinedHostId(),to);
        QTRY_VERIFY(!source.channel.office().isEmpty());
        QVERIFY(source.join(source.channel));
        QTRY_VERIFY(!source.channel.office().isEmpty());
        const QVariantList pad{5,5,106,2,0,0,0,to};
        QVariantMap place{{"op","place"},{"room",0},{"item",pad}};
        QSignalSpy denied(&source.channel,&LocalChannel::officeRejected);
        QVERIFY(source.channel.officeAction(from,place));
        QTRY_COMPARE(denied.size(),1);
        place.insert("shareAddress",true);
        place.insert("address","127.0.0.1:1");
        QVERIFY(source.channel.officeAction(from,place));
        QTRY_COMPARE(denied.size(),2);
        const auto address=QString("127.0.0.1:%1").arg(target.channel.port());
        place.insert("address",address);
        QVERIFY(source.channel.officeAction(from,place));
        QVERIFY(visitor.join(source.channel));
        auto installed=[&]() -> QVariantList {
            const auto rooms=visitor.channel.office()["rooms"].toList();
            for(const auto& item:rooms.value(0).toMap()["items"].toList())
                if(item.toList().value(2)==106)return item.toList();
            return {};
        };
        QTRY_VERIFY(!installed().isEmpty());
        auto spec=installed();
        QCOMPARE(spec.value(7).toList().value(0).toString(),to);
        QVariantMap jump{{"op","jump"},{"room",0},{"channel",to},{"pad",spec}};
        QVERIFY(!visitor.channel.officeAction(from,jump));
        jump.insert("address",address);
        QVERIFY(visitor.channel.officeAction(from,jump));
        QTRY_VERIFY(!target.channel.requests().isEmpty());
        QVERIFY(target.channel.decide(guest,true));
        QTRY_COMPARE(visitor.channel.joinedHostId(),to);
#else
        QSKIP("Requires a supporter host");
#endif
    }

    void officeExternalPortalRequiresConsentAndReturnsToTheVerifiedSource() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        qint64 now=QDateTime::currentMSecsSinceEpoch();
        Device source(dir.filePath("source"),"Source"),
               target(dir.filePath("target"),"Target",TlsIdentity::create(),[&]{return now;}),
               visitor(dir.filePath("visitor"),"Visitor");
        QVERIFY(source.listenWithUdp());
        QVERIFY(source.session.setSupporterEnabled(true));
        QVERIFY(target.listenWithUdp());
        const auto from=source.channel.ownId(), to=target.channel.ownId(), guest=visitor.channel.ownId();
        QVERIFY(target.channel.decide(from,true));
        QVERIFY(source.channel.decide(from,true));
        QVERIFY(source.channel.decide(guest,true));
        QVERIFY(source.join(target.channel)); // authenticate and save the target first
        QTRY_COMPARE(source.channel.joinedHostId(),to);
        QTRY_VERIFY(!source.channel.office().isEmpty());
        QVERIFY(source.join(source.channel));
        QTRY_VERIFY(!source.channel.office().isEmpty());
        const auto portal=QVariantMap{{"op","portal"},{"room",0},{"side",0},{"x",4},{"to",to}};
        QSignalSpy denied(&source.channel,&LocalChannel::officeRejected);
        QVERIFY(source.channel.officeAction(from,portal));
        QTRY_COMPARE(denied.size(),1); // no address sharing without explicit consent
        const auto address=QString("127.0.0.1:%1").arg(target.channel.port());
        auto shared=portal;shared.insert("shareAddress",true);shared.insert("address",address);
        QVERIFY(source.channel.officeAction(from,shared));
        const auto doorId=[&] {
            const auto doors=source.channel.office()["rooms"].toList().value(0).toMap()["doors"].toList();
            return doors.value(0).toList().value(0).toString();
        };
        QTRY_VERIFY(!doorId().isEmpty());
        const auto door=doorId();
        QTRY_COMPARE(source.channel.office()["externalPortals"].toMap().value(door).toString(),address);
        auto secondPortal=shared;secondPortal.insert("x",8);
        QVERIFY(source.channel.officeAction(from,secondPortal));
        QTRY_COMPARE(source.channel.office()["externalPortals"].toMap().size(),2);
        const auto other=source.channel.office()["rooms"].toList().value(0).toMap()["doors"].toList().value(1).toList().value(0).toString();
        QVERIFY(!other.isEmpty() && other!=door);
        QVERIFY(visitor.join(source.channel)); // initial office snapshot includes the external route
        QTRY_COMPARE(visitor.channel.office()["externalPortals"].toMap().value(door).toString(),address);
        QVERIFY(source.channel.officeAction(from,{{"op","shift"},{"room",0},{"side",0},{"door",6},{"doorId",door},{"to",to}}));
        QTRY_COMPARE(visitor.channel.office()["rooms"].toList().value(0).toMap()["doors"].toList().value(0).toList().value(3).toInt(),6);
        QCOMPARE(visitor.channel.office()["externalPortals"].toMap().value(door).toString(),address);
        QVERIFY(visitor.channel.officeAction(from,{{"op","move"},{"room",0},{"x",6},{"y",0}}));
        QTRY_COMPARE(visitor.channel.office()["people"].toMap()[guest].toMap()["x"].toInt(),6);
        QVERIFY(target.channel.setHostPassword("portal-password"));
        QTRY_VERIFY(!target.channel.passwordBusy());
        QVERIFY(!visitor.channel.officeAction(from,{{"op","cross"},{"to",to},{"doorId",other},{"address",address}}));
        QVERIFY(!visitor.channel.officeAction(from,{{"op","cross"},{"to",to},{"doorId",door},{"address","127.0.0.1:1"}}));
        QVERIFY(visitor.channel.officeAction(from,{{"op","cross"},{"to",to},{"doorId",door},{"address",address}}));
        QTRY_VERIFY(visitor.channel.passwordRequired());
        QVERIFY(visitor.channel.status().contains("password",Qt::CaseInsensitive));
        QCOMPARE(visitor.channel.chatHostId(),from);
        QCOMPARE(visitor.channel.joinedHostId(),from);
        QCOMPARE(visitor.channel.office()["host"].toString(),from);
        QVERIFY(!visitor.channel.canStartGame());
        QVERIFY(!visitor.channel.gameAction("start",{{"game","elements"}}));
        QVERIFY(visitor.channel.sendChat("Quellchat bleibt offen"));
        auto received=[&] {
            for(const auto& message:source.channel.messages())
                if(message.toMap().value("text")=="Quellchat bleibt offen") return true;
            return false;
        };
        QTRY_VERIFY(received());
        QVERIFY(visitor.channel.submitPassword("portal-password",false));
        QTRY_VERIFY(!target.channel.requests().isEmpty());
        QCOMPARE(visitor.channel.chatHostId(),from);
        QVERIFY(target.channel.decide(guest,false));
        QTRY_COMPARE(visitor.channel.office()["portalStatus"].toString(),QString("rejected"));
        QCOMPARE(visitor.channel.chatHostId(),from);
        QCOMPARE(visitor.channel.joinedHostId(),from);
        QCOMPARE(visitor.channel.office()["host"].toString(),from);
        now+=600001; // The host's normal join-request cooldown remains in force.
        QVERIFY(visitor.channel.officeAction(from,{{"op","cross"},{"to",to},{"doorId",door},{"address",address}}));
        QTRY_VERIFY(visitor.channel.passwordRequired());
        QVERIFY(visitor.channel.submitPassword("portal-password",false));
        QTRY_VERIFY(!target.channel.requests().isEmpty());
        QVERIFY(target.channel.decide(guest,true));
        QTRY_COMPARE(visitor.channel.joinedHostId(),to);
        QTRY_VERIFY(visitor.channel.office()["canReturn"].toBool());
        QVERIFY(visitor.channel.officeAction(to,{{"op","return"}}));
        QTRY_COMPARE(visitor.channel.joinedHostId(),from);
        QTRY_COMPARE(visitor.channel.office()["host"].toString(),from);
        QTRY_VERIFY(!visitor.channel.office()["canReturn"].toBool());
#endif
    }

    void officeReciprocalHostDoorsFollowAMovedEntranceAndForgetADeletedOne() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        Device a(dir.filePath("a"),"A"), b(dir.filePath("b"),"B"), guest(dir.filePath("guest"),"Guest");
        const auto first=a.channel.ownId(), second=b.channel.ownId(), who=guest.channel.ownId();
        for (auto* host:{&a,&b}) {
            QVERIFY(host->listenWithUdp());
            QVERIFY(host->session.setSupporterEnabled(true));
            QVERIFY(host->channel.decide(who,true));
            QVERIFY(host->channel.decide(first,true));
            QVERIFY(host->channel.decide(second,true));
        }
        auto endpoint=[](Device& d){return QString("127.0.0.1:%1").arg(d.channel.port());};
        auto doors=[](Device& d){return d.channel.office()["rooms"].toList().value(0).toMap()["doors"].toList();};
        for(auto* host:{&a,&b}) {
            auto& peer=host==&a?b:a;
            QVERIFY(host->join(peer.channel));
            QTRY_VERIFY(!host->channel.office().isEmpty());
            QVERIFY(host->join(host->channel));
            QTRY_COMPARE(host->channel.office()["host"].toString(),host->channel.ownId());
            const QVariantMap door{{"op","portal"},{"room",0},{"side",0},{"x",4},{"to",peer.channel.ownId()},
                                   {"shareAddress",true},{"address",endpoint(peer)}};
            QVERIFY(host->channel.officeAction(host->channel.ownId(),door));
            QTRY_COMPARE(doors(*host).size(),1);
        }
        const auto entrance=doors(a).first().toList().first().toString();
        const auto back=doors(b).first().toList().first().toString();
        QVERIFY(a.channel.officeAction(first,{{"op","portal"},{"room",0},{"side",0},{"x",8},{"to",second},
                                              {"shareAddress",true},{"address",endpoint(b)}}));
        QTRY_COMPARE(doors(a).size(),2);
        QVERIFY(guest.join(a.channel));
        QTRY_COMPARE(doors(guest).size(),2);
        const auto position=[&]{return guest.channel.office()["people"].toMap()[who].toMap();};
        QVERIFY(guest.channel.officeAction(first,{{"op","move"},{"room",0},{"x",4},{"y",0}}));
        QTRY_COMPARE(position().value("x",-1).toInt(),4);
        QTRY_COMPARE(position().value("y",-1).toInt(),0);
        // The layout arrives before the guest's roster entry. Wait for both,
        // then check the first actual landing without polling for a better one.
        const auto arrived=[&](const QString& host) {
            const auto view=guest.channel.office();
            return view["host"]==host && view["people"].toMap().contains(who);
        };
        const QVariantMap cross{{"op","cross"},{"doorId",entrance},{"to",second},{"address",endpoint(b)}};
        QVERIFY(guest.channel.officeAction(first,cross));
        QTRY_VERIFY(arrived(second));
        QCOMPARE(position().value("x",-1).toInt(),4);
        QCOMPARE(position().value("y",-1).toInt(),0);
        QVERIFY(a.channel.officeAction(first,{{"op","shift"},{"room",0},{"side",0},{"door",6},{"to",second},{"doorId",entrance}}));
        QTRY_COMPARE(doors(a).first().toList().at(3).toInt(),6);
        QVERIFY(guest.channel.officeAction(second,{{"op","cross"},{"doorId",back},{"to",first},{"address",endpoint(a)}}));
        QTRY_VERIFY(arrived(first));
        QCOMPARE(position().value("x",-1).toInt(),6);
        QCOMPARE(position().value("y",-1).toInt(),0);
        QVERIFY(guest.channel.officeAction(first,cross));
        QTRY_VERIFY(arrived(second));
        QVERIFY(a.channel.officeAction(first,{{"op","unlink"},{"room",0},{"doorId",entrance},{"to",second}}));
        QTRY_COMPARE(doors(a).size(),1);
        QVERIFY(guest.channel.officeAction(second,{{"op","return"}}));
        QTRY_VERIFY(arrived(first));
        QVERIFY(position().value("y",-1).toInt()>0); // No shortcut through the other entrance.
#endif
    }

    void officeDeletedOriginCanReturnOnlyToThePinnedLobby() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        Device source(dir.filePath("source"),"Source"), target(dir.filePath("target"),"Target"),
               visitor(dir.filePath("visitor"),"Visitor");
        QVERIFY(source.listenWithUdp());
        QVERIFY(source.session.setSupporterEnabled(true));
        QVERIFY(target.listenWithUdp());
        const auto root=source.channel.ownId(), dest=target.channel.ownId(), guest=visitor.channel.ownId();
        const auto child=source.channel.addOwnedChannel("Cinema");
        QVERIFY(!child.isEmpty());
        QVERIFY(source.channel.decide(root,true));
        QVERIFY(source.channel.decide(guest,true));
        QVERIFY(source.channel.ownChannel(child)->decide(guest,true));
        QVERIFY(target.channel.decide(root,true));
        QVERIFY(target.channel.decide(guest,true));
        QVERIFY(source.join(target.channel));
        QTRY_COMPARE(source.channel.office().value("host").toString(),dest);
        QVERIFY(source.join(source.channel));
        QTRY_COMPARE(source.channel.office().value("host").toString(),root);
        // Configure a door in the actual origin room.
        QVERIFY(source.channel.officeAction(root,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",3}}));
        QTRY_COMPARE(source.channel.office().value("host").toString(),child);
        const auto address=QString("127.0.0.1:%1").arg(target.channel.port());
        QVERIFY(source.channel.officeAction(child,{{"op","portal"},{"room",1},{"side",0},{"x",4},
            {"to",dest},{"shareAddress",true},{"address",address}}));
        auto door=[&] {
            return source.channel.office()["rooms"].toList().value(1).toMap()["doors"].toList().value(0).toList().value(0).toString();
        };
        QTRY_VERIFY(!door().isEmpty());
        const auto key=door();
        const auto invitation=source.channel.channelInvitation(child,QString("127.0.0.1:%1").arg(source.channel.port()))["code"].toString();
        QVERIFY(visitor.channel.joinAddress(invitation));
        QTRY_COMPARE(visitor.channel.office().value("host").toString(),child);
        QVERIFY(visitor.channel.officeAction(child,{{"op","move"},{"room",1},{"x",4},{"y",0}}));
        QTRY_COMPARE(visitor.channel.office()["people"].toMap()[guest].toMap()["x"].toInt(),4);
        QVERIFY(visitor.channel.officeAction(child,{{"op","cross"},{"to",dest},{"doorId",key},{"address",address}}));
        QTRY_COMPARE(visitor.channel.office().value("host").toString(),dest);
        QTRY_VERIFY(visitor.channel.office()["canReturn"].toBool());
        QVERIFY(source.channel.removeOwnedChannel(child));
        QVERIFY(visitor.channel.officeAction(dest,{{"op","return"}}));
        QTRY_VERIFY(visitor.channel.office()["canReturnLobby"].toBool());
        QCOMPARE(visitor.channel.joinedHostId(),dest);
        QVERIFY(visitor.channel.officeAction(dest,{{"op","returnLobby"}}));
        QTRY_COMPARE(visitor.channel.office().value("host").toString(),root);
        QTRY_VERIFY(!visitor.channel.office()["canReturn"].toBool());
#endif
    }

    void officePortalTargetsUpdateWhenAnOwnedChannelIsCreated() {
#if !SQUADSPEAK_STORE_BUILD
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.session.setSupporterEnabled(true));
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(host.join(host.channel));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QTRY_VERIFY(!guest.channel.office().isEmpty());
        QSignalSpy changed(&host.channel,&LocalChannel::hostsChanged);
        const auto id=host.channel.addOwnedChannel("Cinema");
        QVERIFY(!id.isEmpty());
        QVERIFY(!changed.isEmpty());
        QTRY_COMPARE(host.channel.officePortalTargets().size(),1);
        const auto targets=host.channel.property("officePortalTargets");
        QVERIFY(targets.isValid());
        bool found=false;
        for(const auto& item:targets.toList()) {
            const auto row=item.toMap();
            if(row.value("id")==id && row.value("owned").toBool()) found=true;
        }
        QVERIFY(found);
        QVERIFY(guest.channel.property("officePortalTargets").toList().isEmpty());
        QVERIFY(!host.channel.office().contains("portalTargets"));
#endif
    }

    void officePairedDoorsMeetAtTheirThresholdAndRejectAnOccupiedSlot() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), dest=host.channel.addOwnedChannel("Cinema");
        QVERIFY(host.join(host.channel));
        auto me=[&] {return host.channel.office()["people"].toMap()[id].toMap();};
        auto cinema=[&]{return host.channel.office()["rooms"].toList().value(1).toMap();};
        QTRY_COMPARE(cinema()["id"].toString(),dest);
        const QVariantMap link{{"op","link"},{"room",0},{"side",1},{"to",dest},{"door",4}};
        QVERIFY(host.channel.officeAction(id,link));
        QTRY_COMPARE(cinema().value("parent",-1).toInt(),0);
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,link));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(host.channel.officeAction(id,{{"op","move"},{"room",0},{"x",14},{"y",4}}));
        QTRY_COMPARE(me()["x"].toInt(),14);
        QVERIFY(host.channel.officeAction(id,{{"op","enter"},{"room",0},{"to",1}}));
        QTRY_COMPARE(me()["room"].toInt(),1);
        QCOMPARE(host.channel.joinedHostId(),dest);
        QCOMPARE(me()["x"].toInt(),0);
        QCOMPARE(me()["y"].toInt(),5);
        QVERIFY(!host.channel.office()["canReturn"].toBool());
        QVERIFY(host.channel.officeAction(dest,{{"op","enter"},{"room",1},{"to",0}}));
        QTRY_COMPARE(me().value("room",-1).toInt(),0);
        QCOMPARE(host.channel.joinedHostId(),id);
        QTRY_VERIFY_WITH_TIMEOUT(host.channel.ownChannel(dest)->hostClients().isEmpty(),2000);
        QCOMPARE(me()["x"].toInt(),14);
        QCOMPARE(me()["y"].toInt(),4);
    }

    void officeDoorDesignsFollowEachPassageOnBothSides() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), dest=host.channel.addOwnedChannel("Cinema");
        QVERIFY(host.join(host.channel));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),2);
        auto room=[&](int i){return host.channel.office()["rooms"].toList().value(i).toMap();};
        auto door=[&](int i){return room(i)["doors"].toList().value(0).toList();};
        QSignalSpy rejected(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","link"},{"room",0},{"side",1},{"to",dest},{"door",4},{"entry",2}}));
        QTRY_COMPARE(room(1).value("parent",-1).toInt(),0);
        QCOMPARE(room(1)["style"].toList().value(3).toInt(),2);
        QVERIFY(host.channel.officeAction(id,{{"op","link"},{"room",0},{"side",3},{"to",dest},{"door",3},{"back",3},{"entry",4}}));
        QTRY_COMPARE(door(0).value(5).toInt(),4);
        const auto key=door(0).first().toString();
        QVariantMap shift{{"op","shift"},{"room",0},{"side",3},{"door",3},{"back",3},{"doorId",key},{"to",dest},{"entry",5}};
        QVERIFY(host.channel.officeAction(id,shift));
        QTRY_COMPARE(rejected.size(),1);
        QCOMPARE(door(0).value(5).toInt(),4);
        shift["entry"]=1;
        QVERIFY(host.channel.officeAction(id,shift));
        QTRY_COMPARE(door(0).value(5).toInt(),1);
        QCOMPARE(room(1)["style"].toList().value(3).toInt(),2);
        QVERIFY(host.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",3}}));
        QTRY_COMPARE(host.channel.office()["host"].toString(),dest);
        QTRY_COMPARE(door(1).value(5).toInt(),1);
        QCOMPARE(door(1).value(0).toString(),key);
    }

    void officeMultipleDoorsReturnToTheUsedThreshold() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), dest=host.channel.addOwnedChannel("Cinema");
        QVERIFY(host.join(host.channel));
        QTRY_COMPARE(host.channel.office()["host"].toString(),id);
        const auto position=[&] {
            const auto person=host.channel.office()["people"].toMap()[id].toMap();
            return QPoint(person.value("x",-1).toInt(),person.value("y",-1).toInt());
        };
        const auto action=[&](const QVariantMap& a){return host.channel.officeAction(id,a);};
        QVERIFY(action({{"op","link"},{"room",0},{"side",1},{"to",dest},{"door",4}}));
        auto doors=[&]{return host.channel.office()["rooms"].toList().value(0).toMap()["doors"].toList();};
        QTRY_COMPARE(host.channel.office()["rooms"].toList().value(1).toMap().value("parent",-1).toInt(),0);
        QVERIFY(action({{"op","link"},{"room",0},{"side",3},{"to",dest},{"door",3},{"back",3}}));
        QTRY_COMPARE(doors().size(),1);
        QCOMPARE(doors().value(0).toList().size(),5); // No extra field for an open passage.
        const auto second=doors().value(0).toList().value(0).toString();
        QVERIFY(!second.isEmpty());
        QVERIFY(action({{"op","move"},{"room",0},{"x",0},{"y",3}}));
        QTRY_COMPARE(position(),QPoint(0,3));
        QVERIFY(action({{"op","enter"},{"room",0},{"to",1},{"doorId",second}}));
        QTRY_COMPARE(host.channel.joinedHostId(),dest);
        QTRY_COMPARE(host.channel.office()["people"].toMap()[id].toMap()["room"].toInt(),1);
        QVERIFY(host.channel.officeAction(dest,{{"op","enter"},{"room",1},{"to",0},{"doorId",second}}));
        QTRY_COMPARE(host.channel.joinedHostId(),id);
        QTRY_COMPARE(position(),QPoint(0,3));
        const auto primary="tree:"+dest;
        QVERIFY(action({{"op","shift"},{"room",0},{"to",dest},{"doorId",primary},{"side",0},{"door",7},{"back",7}}));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().value(1).toMap()["door"].toInt(),7);
        QCOMPARE(doors().value(0).toList().value(0).toString(),second);
        QVERIFY(action({{"op","unlink"},{"room",0},{"to",dest},{"doorId",primary}}));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().value(1).toMap()["parent"].toInt(),-1);
        QCOMPARE(doors().value(0).toList().value(0).toString(),second);
        // The parallel door remains usable after removing the primary one.
        QVERIFY(action({{"op","enter"},{"room",0},{"to",1},{"doorId",second}}));
        QTRY_COMPARE(host.channel.joinedHostId(),dest);
        QTRY_COMPARE(position(),QPoint(14,3));
    }

    void officeDoorWaitsForChannelAccessWithoutLeavingVoice_data() {
        QTest::addColumn<bool>("teleport");
        QTest::addColumn<int>("replyMs");
        QTest::newRow("walk")<<false<<0;
        QTest::newRow("walk with delayed admission")<<false<<180;
        QTest::newRow("teleport without door")<<true<<0;
    }

    void officeDoorWaitsForChannelAccessWithoutLeavingVoice() {
        QFETCH(bool,teleport);
        QFETCH(int,replyMs);
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        DelayedLink route(host.channel.port());
        route.delay=replyMs;
        const auto id=host.channel.ownId(), dest=host.channel.addOwnedChannel("Cinema");
        QVERIFY(!dest.isEmpty());
        auto* cinema=host.channel.ownChannel(dest);
        QVERIFY(cinema && cinema->setHostPassword("cinema-session"));
        QTRY_VERIFY(!cinema->passwordBusy());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(guest.channel.join(id,"127.0.0.1",replyMs ? route.port() : host.channel.port()));
        QTRY_VERIFY(!guest.channel.office().isEmpty());
        if(teleport) {
            const QVariantList pad{5,5,106,0,0,0,0,dest};
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",pad}}));
            auto rooms=[&]{return guest.channel.office()["rooms"].toList();};
            QTRY_VERIFY(rooms().first().toMap()["items"].toList().contains(pad));
            QVERIFY(rooms().last().toMap().isEmpty());
            auto changed=pad;changed[0]=6;
            QVERIFY(!guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"pad",changed},{"channel",dest}}));
            QVERIFY(!guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"pad",pad},{"channel",id}}));
            QVERIFY(guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"pad",pad},{"channel",dest}}));
        } else {
            auto linked=[&]{return guest.channel.office()["rooms"].toList().value(1).toMap().contains("gate");};
            const QVariantMap link{{"op","link"},{"room",0},{"to",dest},{"side",0},{"door",4}};
            const QVariantMap enter{{"op","enter"},{"room",0},{"to",1}};
            QSignalSpy rejected(&guest.channel,&LocalChannel::officeRejected);
            QVERIFY(guest.channel.officeAction(id,link));
            QTRY_COMPARE(rejected.size(),1);
            QVERIFY(host.channel.officeAction(id,link));
            QTRY_VERIFY(linked());
            QVERIFY(!guest.channel.officeAction(id,enter));
            QVERIFY(guest.channel.officeAction(id,{{"op","move"},{"room",0},{"x",4},{"y",0}}));
            QTRY_COMPARE(guest.channel.office()["people"].toMap()[guest.channel.ownId()].toMap()["x"].toInt(),4);
            QTRY_COMPARE(guest.channel.office()["people"].toMap()[guest.channel.ownId()].toMap()["y"].toInt(),0);
            QVERIFY(guest.channel.officeAction(id,enter));
        }
        QTRY_VERIFY(guest.channel.passwordRequired());
        QCOMPARE(guest.channel.joinedHostId(),id);
        QVERIFY(guest.channel.joined());
        QVERIFY(guest.channel.submitPassword("cinema-session",false));
        QTRY_VERIFY(!cinema->requests().isEmpty());
        QCOMPARE(guest.channel.joinedHostId(),id);
        QCOMPARE(guest.channel.office()["host"].toString(),id);
        if(replyMs)route.holdReliable=true;
        const auto received=route.receivedBytes;
        QVERIFY(cinema->decide(guest.channel.ownId(),true));
        if(replyMs) {
            QTRY_VERIFY(route.receivedBytes>received);
            QCOMPARE(guest.channel.joinedHostId(),id);
            QCOMPARE(guest.channel.office()["host"].toString(),id);
            route.holdReliable=false;
        }
        QTRY_COMPARE(guest.channel.joinedHostId(),dest);
        QTRY_COMPARE(guest.channel.office()["host"].toString(),dest);
        QVERIFY(guest.channel.joined());
        if(!teleport)QVERIFY(host.channel.officeAction(id,{{"op","unlink"},{"room",0},{"to",dest}}));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().value(1).toMap()["parent"].toInt(),-1);
    }

    void reconnectingMainChatCannotReplacePendingSiblingVoice() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto room = host.channel.addOwnedChannel("Kitchen");
        QVERIFY(!room.isEmpty());
        const auto key = TlsIdentity::create();
        QVERIFY(host.channel.decide(key.id(),true));
        QVERIFY(host.channel.ownChannel(room)->decide(key.id(),true));
        QSslSocket main, sibling;
        // Both TLS handshakes complete before either connection declares its channel.
        for (auto* socket : {&main, &sibling}) {
            socket->setSslConfiguration(key.configuration());
            connect(socket, &QSslSocket::sslErrors, socket, [socket](const QList<QSslError>&) { socket->ignoreSslErrors(); });
            socket->connectToHostEncrypted("127.0.0.1", host.channel.port());
            QTRY_VERIFY(socket->isEncrypted());
        }
        QJsonObject hello{{"type","hello"},{"version",1},{"name","Visitor"},{"available",true},{"muted",true},
                          {"targetChannel",host.channel.ownId()},{"observer",true}};
        main.write(wireFrame(hello));
        QByteArray primaryReply, siblingReply;
        QTRY_VERIFY((primaryReply += main.readAll()).contains("\"result\":\"accepted\""));
        hello["targetChannel"] = room;
        hello["observer"] = false;
        sibling.write(wireFrame(hello));
        QTRY_VERIFY(sibling.state() == QAbstractSocket::UnconnectedState ||
                    (siblingReply += sibling.readAll()).contains("\"result\":\"accepted\""));
        QCOMPARE(sibling.state(), QAbstractSocket::ConnectedState);
        main.write(wireFrame({{"type","ping"}}));
        QTRY_VERIFY((primaryReply += main.readAll()).contains("\"pong\""));
    }

    void officeReconnectRestoresBuildingRightsOnlyForTheApprovedRoom() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        link.videoOnly=true;
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        QVERIFY(host.channel.decide(peer,true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Kino"},{"w",12},{"h",9},{"theme",3},{"door",3}}));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),2);
        const auto child=host.channel.office()["rooms"].toList().last().toMap()["id"].toString();
        QVERIFY(host.channel.ownChannel(child)->decide(peer,true));
        QVERIFY(host.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",3}}));
        QTRY_COMPARE(host.channel.office()["host"].toString(),child);
        QVERIFY(guest.channel.join(id,"127.0.0.1",link.port()));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),2);
        QVERIFY(guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",3}}));
        auto person=[&](Device& d) {return d.channel.office()["people"].toMap()[peer].toMap();};
        QTRY_COMPARE(person(guest).value("room",-1).toInt(),1);
        QVERIFY(host.channel.manageRoom(child,"grant:build",peer));
        QTRY_VERIFY(person(guest)["edit"].toBool());
        QTRY_COMPARE(person(guest)["room"].toInt(),1);
        link.disconnectAll();
        QTRY_VERIFY(person(host).isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(person(host).value("room",-1).toInt(),1,10000);
        QTRY_COMPARE(person(guest),person(host));
        QVERIFY(person(guest)["edit"].toBool());
        QVERIFY(guest.channel.leave());
        QTRY_VERIFY(person(host).isEmpty());
        QVERIFY(guest.join(host.channel));
        QTRY_COMPARE(person(guest).value("room",-1).toInt(),0);
    }

    void officeMovesAndEditsSendOnlyOneDeltaOverTls_data() {
        QTest::addColumn<bool>("pets");
        QTest::newRow("office") << false;
        QTest::newRow("with-pets") << true;
    }

    void officeMovesAndEditsSendOnlyOneDeltaOverTls() {
        QFETCH(bool,pets);
        QJsonArray capabilities{"office"};
        if(pets)capabilities.append("office-pets");
        QTemporaryDir dir;
        const auto identity=TlsIdentity::create();
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        if (pets && SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        if (!SQUADSPEAK_STORE_BUILD) QVERIFY(host.session.setSupporterEnabled(true));
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(id,true));
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(host.channel.decide(identity.id(),true));
        QByteArray incoming;
        QList<QJsonObject> messages;
        QList<QByteArray> moves;
        QSslSocket socket;
        socket.setSslConfiguration(identity.configuration());
        connect(&socket,&QSslSocket::sslErrors,&socket,[&](const QList<QSslError>& errors){socket.ignoreSslErrors(errors);});
        connect(&socket,&QSslSocket::readyRead,&socket,[&]{
            incoming+=socket.readAll();
            while(incoming.size()>=4) {
                const auto n=qFromBigEndian<quint32>(incoming.constData());
                if(incoming.size()<n+4) break;
                const auto msg=QJsonDocument::fromJson(incoming.mid(4,n)).object();
                // A forecast can arrive independently while the peer edits furniture.
                // Keep counting snapshots and any mixed payload as protocol traffic.
                if(msg["type"]=="office" && !(msg.size()==2 && msg["sky"].isArray())) messages.append(msg);
                if(n && quint8(incoming[4])==0x83) moves.append(incoming.mid(4,n));
                incoming.remove(0,n+4);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1",host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        socket.write(wireFrame({{"type","hello"},{"version",1},{"name","Visitor"},{"available",true},
                                {"muted",true},{"capabilities",capabilities}}));
        QTRY_VERIFY(std::any_of(messages.cbegin(),messages.cend(),[&](const auto& m){return m["id"]==identity.id();}));
        QVERIFY(!messages.first()["rooms"].toArray().isEmpty());
        int handle=0;
        for(const auto& m:std::as_const(messages)) if(m["id"]==id) handle=m["handle"].toInt();
        QVERIFY(handle>0 && handle<=65535);
        messages.clear();
        // Install the seat whose coordinates are asserted in the movement frame.
        // Changes to the starter room must not turn this into an invalid sit.
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{4,3,102,2,0,0}}}));
        QTRY_COMPARE(messages.size(),1);
        messages.clear();
        if(pets) {
            // Start the walk clear of the occupied seat, independent of the office seed.
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,4,100,2,0,0}}}));
            QTRY_COMPARE(messages.size(),1);
            messages.clear();
        }
        const QVariantMap pet{{"op","pet"},{"room",0},{"slot",0},{"kind",2},{"before",0}};
        if(host.session.supporterEnabled()) {
            QVERIFY(host.channel.officeAction(id,pet));
            QVERIFY(host.channel.officeAction(id,pet));
        }
        QVERIFY(host.channel.officeAction(id,{{"op","move"},{"room",0},{"x",4},{"y",3},{"sit",true}}));
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{1,1,13,1,0,0}}}));
        QTRY_COMPARE(messages.size(),pets?2:1);
        QTRY_COMPARE(moves.size(),1);
        const auto motion=moves.takeFirst();
        QCOMPARE(motion.size(),5);
        QCOMPARE(qFromBigEndian<quint16>(motion.constData()+1),handle);
        QCOMPARE(quint8(motion[3]),4);
        QCOMPARE(quint8(motion[4]),0x83); // sitting at y=3
        if(pets) {
            const auto update=messages.takeFirst();
            QCOMPARE(update["pet"].toArray().at(0).toInt(-1),0);
            QCOMPARE(update["pet"].toArray().at(1).toArray().at(0).toInt(),2);
            QVERIFY(!update.contains("rooms"));
            qInfo()<<"One changed pet slot, frame bytes"<<wireFrame(update).size();
        }
        QCOMPARE(messages[0]["delta"].toArray(),QJsonArray({1,1,13,1,0,0}));
        const auto update=wireFrame(messages[0]).size();
        const auto room=host.channel.office()["rooms"].toList().first();
        const auto full=wireFrame({{"type","office"},{"index",0},{"changed",QJsonValue::fromVariant(room)}}).size();
        qInfo()<<"Office frame bytes: move"<<motion.size()+4<<"object"<<update<<"whole room"<<full;
        QVERIFY(update*4<full);
        QVERIFY(!messages[0].contains("person"));
        if(pets) {
            messages.clear();
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{1,9,100,2,0,0}}}));
            QVERIFY(host.channel.officeAction(id,{{"op","lure"},{"room",0},{"x",1},{"y",9}}));
            QTRY_COMPARE(messages.size(),2);
            const auto route=messages.last()["pet"].toArray().at(1).toArray();
            const auto steps=route.size()-5;
            QVERIFY(steps>=3);
            const auto end=route[1].toInteger()+route[2].toInt()*steps;
            QTRY_VERIFY_WITH_TIMEOUT(host.channel.officeNow()>=end,10000);
            QCOMPARE(messages.size(),2); // one accessory and one route, no individual steps
            qInfo()<<"Pet steps"<<steps<<"route frame bytes"<<wireFrame(messages.last()).size();
        }
        socket.abort();
    }

    void officeDefaultsToHostTimeZoneAndLocalVisiblePictures() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        for(auto* d:{&host,&guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
            const auto time=d->channel.officeNow();
            const auto now=QDateTime::currentDateTime();
            QVERIFY(std::abs(time-(now.toMSecsSinceEpoch()+1000LL*now.offsetFromUtc()))<2000);
            QTRY_VERIFY(d->channel.officeNow()>time);
            QVERIFY(!d->channel.office().contains("photos"));
            QVERIFY(d->channel.officePictures().isEmpty());
        }
        QVERIFY(host.channel.office().contains("city"));
        QVERIFY(!guest.channel.office().contains("city"));
        QVERIFY(!guest.channel.officeAction(id,{{"op","weather"},{"enabled",true},{"city","Paris"}}));
        QVERIFY(!host.channel.officeAction(id,{{"op","weather"},{"enabled",true},{"city","Paris"}}));
        QVERIFY(!guest.channel.officeAction(id,{{"op","photos"},{"enabled",true}}));
    }

    void officeKeepsTheLastWeatherAcrossRestartsAndDropsStaleReadings() {
        QTemporaryDir dir;
        const auto key=TlsIdentity::create();
        const auto path=dir.filePath("host");
        const auto now=QDateTime::currentMSecsSinceEpoch();
        QString city;
        {
            Device host(path,"Host",key);
            QVERIFY(host.listenWithUdp());
            QVERIFY(host.join(host.channel));
            QTRY_VERIFY(!host.channel.office().isEmpty());
            city=host.channel.office()["city"].toString();
        }
        // Persisted external weather is the input, without contacting a real service.
        QFile file(path+".channel");
        QVERIFY(file.open(QIODevice::ReadOnly));
        auto config=QJsonDocument::fromJson(file.readAll()).object();
        file.close();
        const QJsonArray sky{440,1110,2,1};
        // A host starting in UTC must discard a reading from its previous location.
        config.insert("officeWeather",QJsonObject{{"city",city.isEmpty() ? QStringLiteral("Berlin") : city},
                                                   {"received",now},{"sky",sky}});
        QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(config).toJson())>0);
        file.close();
        qint64 time=now+1000;
        Device host(path,"Host",key,[&]{return time;});
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QCOMPARE(host.channel.office()["city"].toString(),city);
        QTRY_COMPARE(host.channel.office()["sky"].toList(),city.isEmpty() ? QVariantList{} : sky.toVariantList());
        time=now+21600001;
        QTRY_VERIFY(host.channel.office()["sky"].toList().isEmpty());
        QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(!QJsonDocument::fromJson(file.readAll()).object().contains("officeWeather"));
    }

    void officeBoardSupportsFiftyWritersAtOneStandingPosition() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,51,3,0,1}}}));
        std::vector<std::unique_ptr<Device>> guests;
        for(int i=1;i<50;++i) {
            const auto name=QString("Writer%1").arg(i);
            auto& guest=*guests.emplace_back(std::make_unique<Device>(dir.filePath(name),name));
            QVERIFY(host.channel.decide(guest.channel.ownId(),true));
            QVERIFY(guest.join(host.channel));
            QTRY_VERIFY(!guest.channel.office().isEmpty());
        }
        auto peer=[&](int i)->LocalChannel& {return i ? guests[i-1]->channel : host.channel;};
        for(int i=0;i<50;++i)
            QVERIFY(peer(i).officeAction(id,{{"op","move"},{"room",0},{"x",3},{"y",1}}));
        const auto present=[&] {
            auto people=host.channel.office()["people"].toMap();
            for(int i=0;i<50;++i) {
                const auto p=people.value(peer(i).ownId()).toMap();
                if(p["x"]!=3 || p["y"]!=1)return false;
            }
            return true;
        };
        QTRY_VERIFY(present());
        for(int i=0;i<50;++i) {
            const QVariantList line{-1-i,501+i,1001+i};
            QVERIFY(peer(i).officeAction(id,{{"op","previewInk"},{"room",0},{"offset",0},{"points",line}}));
            QVERIFY(peer(i).officeAction(id,{{"op","ink"},{"room",0},{"points",line}}));
        }
        const auto sheet=[&](int i){return peer(i).office()["rooms"].toList().value(0).toMap()["ink"].toList();};
        QTRY_COMPARE(sheet(0).size(),150);
        for(int i=1;i<50;++i)QTRY_COMPARE(sheet(i),sheet(0));
        for(int i=0;i<50;++i)QVERIFY(sheet(0).contains(-1-i));
    }

    void officeBoardLabelsAreValidatedSharedAndErasedByTheirOwner() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&guest,&host}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,51,3,0,1}}}));
        const auto room=[&]{return guest.channel.office()["rooms"].toList().value(0).toMap();};
        QTRY_VERIFY(!room()["items"].toList().isEmpty() && room()["items"].toList().contains(QVariantList{3,0,51,3,0,1}));
        const auto ink=[&](QVariantList row){return guest.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",row}});};
        const QVariantList label{-5011,15111,QStringLiteral("Ziel 水")};
        QVERIFY(ink(label));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().value(0).toMap()["ink"].toList(),label);
        QTRY_VERIFY(room()["mayUndo"].toBool());
        QVERIFY(guest.channel.leave());
        QVERIFY(guest.join(host.channel));
        QTRY_COMPARE(room()["ink"].toList(),label);
        QSignalSpy rejected(&guest.channel,&LocalChannel::officeRejected);
        for(const auto& row:{QVariantList{-1,2,"bad\nline"},QVariantList{-5011,15111,QString(25,'x')},
                             QVariantList{-1001,500,"bad"},QVariantList{-1,10011,"ok",4}}) {
            const auto count=rejected.count();
            QVERIFY(ink(row));
            QTRY_COMPARE(rejected.count(),count+1);
        }
        QCOMPARE(room()["ink"].toList(),label);
        QVERIFY(guest.channel.officeAction(id,{{"op","eraseInk"},{"room",0},{"fromX",60},{"fromY",21},{"x",60},{"y",21}}));
        QTRY_VERIFY(room()["ink"].toList().isEmpty());
    }

    void officeBoardSharesStrokesAndLimitsUndoToTheirAuthor() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        const QVariantList line{-5001,6002,7010};
        const QVariantMap stroke{{"op","ink"},{"room",0},{"points",line}};
        const auto ink=[&] {return guest.channel.office()["rooms"].toList().first().toMap()["ink"].toList();};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,51,3,0,1}}}));
        const auto boards=[&] {
            QVariantList result;
            const auto rooms=guest.channel.office().value("rooms").toList();
            for(const auto& item:rooms.value(0).toMap().value("items").toList())
                if(item.toList().value(2).toInt()==51) result.append(item);
            return result;
        };
        QTRY_COMPARE(boards().size(),2);
        QVERIFY(guest.channel.officeAction(id,stroke));
        QTRY_COMPARE(ink(),line);
        const auto canUndo=[](Device& device) {
            return device.channel.office()["rooms"].toList().value(0).toMap()["mayUndo"].toBool();
        };
        QVERIFY(canUndo(guest));
        QVERIFY(!canUndo(host));
        const QVariantList other{-21,22};
        QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",other}}));
        QTRY_COMPARE(ink(),line+other);
        QVERIFY(guest.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",QVariantList{}}}));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(guest.channel.officeAction(id,{{"op","undoInk"},{"room",0},{"author",id}}));
        QTRY_COMPARE(ink(),other);
        QVERIFY(!canUndo(guest));
        QTRY_VERIFY(canUndo(host));
        QVERIFY(guest.channel.officeAction(id,{{"op","undoInk"},{"room",0}}));
        QTRY_COMPARE(denied.size(),2);
        QSignalSpy invalid(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",QVariantList{-498,4}}}));
        QTRY_COMPARE(invalid.size(),1);
        // An unknown pen must never reach a peer or get stored as coordinates.
        QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",QVariantList{-ChatHistory::penCount*ChatHistory::penStride-1,4}}}));
        QTRY_COMPARE(invalid.size(),2);
        QVERIFY(host.channel.officeAction(id,{{"op","previewInk"},{"room",0},{"offset",ChatHistory::maximumStrokePoints},{"points",QVariantList{4}}}));
        QTRY_COMPARE(invalid.size(),3);
        QCOMPARE(ink(),other);
        QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",QVariantList{}}}));
        QTRY_VERIFY(ink().isEmpty());
        QVERIFY(host.channel.officeAction(id,stroke));
        QTRY_COMPARE(ink(),line);
        QVERIFY(host.channel.manageRoom(id,"admin",guest.channel.ownId()));
        QTRY_VERIFY(!guest.channel.roomManagement(id).isEmpty());
        QVERIFY(guest.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",QVariantList{}}}));
        QTRY_VERIFY(ink().isEmpty());
        QVERIFY(host.channel.officeAction(id,stroke));
        QTRY_COMPARE(ink(),line);
        QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",3},{"y",0},{"layer",1}}));
        QTRY_COMPARE(boards().size(),1);
        QCOMPARE(ink(),line); // Removing one display leaves the room's shared drawing visible.
        const auto last=boards().first().toList();
        QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",last[0]},{"y",last[1]},{"layer",last[5]}}));
        QTRY_VERIFY(ink().isEmpty());
    }

    void officeBoardErasesOnlyTheTouchedStrokeWithRoomRights() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,51,3,0,1}}}));
        const auto ink=[&] {return guest.channel.office()["rooms"].toList().value(0).toMap()["ink"].toList();};
        const QVariantList horizon{-10001,10401}, line{-30001,30401}, other{-50001,50401};
        const auto draw=[&](Device& d,const QVariantList& points){
            return d.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",points}});
        };
        QVERIFY(draw(host,horizon));
        QTRY_COMPARE(ink(),horizon);
        QVERIFY(draw(guest,line));
        QVERIFY(draw(guest,other));
        QTRY_COMPARE(ink(),horizon+line+other);
        const auto erase=[&](Device& d,int y){
            return d.channel.officeAction(id,{{"op","eraseInk"},{"room",0},{"x",200},{"y",y},{"fromX",200},{"fromY",y}});
        };
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(erase(guest,20));
        QVERIFY(erase(guest,60));
        QTRY_COMPARE(ink(),horizon+other);
        QCOMPARE(denied.size(),0); // Moving over empty or protected space is normal.
        QVERIFY(erase(host,100));
        QTRY_COMPARE(ink(),horizon);
        QVERIFY(host.channel.manageRoom(id,"admin",guest.channel.ownId()));
        QTRY_VERIFY(!guest.channel.roomManagement(id).isEmpty());
        QVERIFY(erase(guest,20));
        QTRY_VERIFY(ink().isEmpty());
    }

    void officeBoardKeepsLongStrokesAtomicAtCapacity() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        const auto items=host.channel.office()["rooms"].toList().first().toMap()["items"].toList();
        const auto found=std::find_if(items.cbegin(),items.cend(),[](const QVariant& entry){return entry.toList().value(2).toInt()==51;});
        QVERIFY(found!=items.cend());
        const auto board=found->toList();
        const auto ink=[&] {return host.channel.office()["rooms"].toList().value(0).toMap()["ink"].toList();};
        const auto send=[&](const QVariantList& points) {
            return host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",points}});
        };
        QVariantList line{-120001}, expected;
        for(int i=1;i<256;++i)line.append(120001+i);
        for(int i=0;i<7;++i) {
            QVERIFY(send(line));
            expected+=line;
            QTRY_COMPARE(ink().size(),expected.size());
        }
        QVERIFY(send(line.mid(0,8)));
        expected+=line.mid(0,8);
        QTRY_COMPARE(ink(),expected);
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(send(line.mid(0,2)));
        QTRY_COMPARE(denied.size(),1);
        QCOMPARE(ink(),expected);
        QVERIFY(host.channel.officeAction(id,{{"op","undoInk"},{"room",0}}));
        expected.resize(expected.size()-8);
        QTRY_COMPARE(ink(),expected);
        QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",board[0]},{"y",board[1]},{"layer",board[5]}}));
        QTRY_VERIFY(ink().isEmpty());
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",board}}));
        QTRY_COMPARE(ink(),expected);
    }

    void officeBoardExpiresIndividualStrokesAcrossRestart() {
        QTemporaryDir dir;
        qint64 now=1700000000000;
        const auto key=TlsIdentity::create();
        const auto clock=[&]{return now;};
        const auto path=dir.filePath("host");
        const auto id=key.id();
        const QVariantList first{-1,6},second{-34,94};
        {
            Device host(path,"Host",key,clock);
            QVERIFY(host.listenWithUdp());
            QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,51,3,0,1}}}));
            auto ink=[&] {return host.channel.office()["rooms"].toList().first().toMap()["ink"].toList();};
            QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",first}}));
            QTRY_COMPARE(ink(),first);
            now+=60000;
            QVERIFY(host.channel.officeAction(id,{{"op","ink"},{"room",0},{"points",second}}));
            QTRY_COMPARE(ink(),first+second);
        }
        now+=ChatHistory::lifetime-60000;
        Device host(path,"Host",key,clock);
        QVERIFY(host.listenWithUdp()); QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        auto ink=[&] {return host.channel.office()["rooms"].toList().first().toMap()["ink"].toList();};
        QCOMPARE(ink(),second);
        now+=60000;
        QTRY_VERIFY(ink().isEmpty());
    }

    void officeVisiblePicturesUseABoundedLocalCache() {
        if(!qEnvironmentVariableIsSet("SQUAD_TEST_OFFICE_ONLINE")) QSKIP("Requires explicit access to NASA");
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
        host.channel.officeTelevision(false,{0,0,1,-1,888});
        QTRY_COMPARE_WITH_TIMEOUT(host.channel.officePictures().size(),2,30000);
        const auto cached=host.channel.officePictures();
        QVERIFY(cached["0"].toString().startsWith("data:image/png;base64,"));
        QVERIFY(cached["0"]!=cached["1"]);
        QVERIFY(host.channel.officePhoto().isEmpty());
        host.channel.officeTelevision(false);
        host.channel.officeTelevision(false,{1});
        QCOMPARE(host.channel.officePictures(),cached);
        host.channel.officeTelevision(false);
        QCOMPARE(host.channel.officePictures(),cached);
    }

    void officeOnlineSourcesProvideDaylightAndIdleTv() {
        if(!qEnvironmentVariableIsSet("SQUAD_TEST_OFFICE_ONLINE")) QSKIP("Requires explicit access to weather and NASA");
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        for(auto* d:{&host,&guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        QVERIFY(!host.channel.office()["city"].toString().isEmpty());
        guest.channel.officeTelevision(true);
        QTRY_VERIFY_WITH_TIMEOUT(!guest.channel.officePhoto().isEmpty(),20000);
        const auto image=guest.channel.officePhoto();
        QVERIFY(image.startsWith("data:image/png;base64,"));
        guest.channel.officeTelevision(false);
        guest.channel.officeTelevision(true);
        QCOMPARE(guest.channel.officePhoto(),image);
        QTRY_COMPARE_WITH_TIMEOUT(guest.channel.office()["sky"].toList().size(),4,20000);
        QCOMPARE(guest.channel.office()["sky"],host.channel.office()["sky"]);
        guest.channel.officeTelevision(false);
        QVERIFY(!guest.channel.office().contains("city"));
    }

    void officeFurnitureGroupsArePrivateUntilPlacedAndCannotOverwriteObjects() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        auto items=[](Device& d){return d.channel.office()["rooms"].toList().first().toMap()["items"].toList();};
        const auto n=items(guest).size();
        const QVariantList group{QVariantList{5,2,0,9,0,0},QVariantList{5,2,97,5,0,2},
                                 QVariantList{6,2,0,9,0,0},QVariantList{6,2,98,1,0,3}};
        auto place=[&](Device& d,const QVariantList& list) {
            return d.channel.officeAction(id,{{"op","group"},{"room",0},{"items",list}});
        };
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(place(guest,group));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(place(host,group));
        QTRY_COMPARE(items(guest).size(),n+4);
        QTRY_COMPARE(items(host),items(guest));
        QVERIFY(host.channel.officeAction(id,{{"op","remember"},{"room",0},{"corner",QVariantList{5,2,6,2}}}));
        const auto saved=host.channel.office()["groups"].toList();
        QCOMPARE(saved.size(),1);
        QCOMPARE(saved.first().toList().first().toList(),QVariantList({0,0,0,9,0,0}));
        QVERIFY(guest.channel.office()["groups"].toList().isEmpty());
        QSignalSpy failed(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(place(host,{QVariantList{8,2,5,3,0},group.first()}));
        QVERIFY(place(host,{QVariantList{8,2,5,3,0},QVariantList{99,2,97,1,0}}));
        QVERIFY(place(host,{QVariantList{8,2,97,1,0,2}}));
        QTRY_COMPARE(failed.size(),3);
        QCOMPARE(items(host).size(),n+4);
        QCOMPARE(items(guest),items(host));
    }

    void officeDeskAndRugShareATileWithoutLosingTheirAccessories() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        auto items=[&](Device& d){return d.channel.office()["rooms"].toList().first().toMap()["items"].toList();};
        const auto initial=items(host);
        const QVariantList rug{3,4,70,2,0,3}, desk{3,4,72,8,0,0}, laptop{3,4,64,5,0,2};
        const auto put=[&](const QVariantList& v){return host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",v}});};
        for(const auto& item:{rug,desk,laptop}) {
            QVERIFY(put(item));
            QTRY_VERIFY(items(guest).contains(item));
        }
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(put({3,4,64,5,0,3}));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(host.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",3},{"y",4},{"layer",3}}));
        QTRY_COMPARE(items(guest).size(),initial.size()+2);
        QVERIFY(items(guest).contains(laptop) && items(guest).contains(desk));
        QCOMPARE(items(guest),items(host));
    }

    void officeFloorGrowsFromDoorAndRejectsFloatingOrOccupiedCuts() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        DelayedLink hostLink(host.channel.port());
        QVERIFY(host.channel.join(id,"127.0.0.1",hostLink.port()));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(!guest.channel.office().isEmpty());
        const auto grid=[&](Device& d,int n){return d.channel.office()["rooms"].toList().value(n).toMap()["tiles"].toString();};
        const auto paint=[&](int x,int y,int floor){
            return host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{x,y,floor}}});
        };
        QVERIFY(paint(2,2,8));
        QTRY_COMPARE(grid(guest,0).mid(32,1),"8");
        // A late undo must not overwrite a newer tile from another editor.
        QSignalSpy staleEdit(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{2,2,7}},{"expect",6}}));
        QTRY_COMPARE(staleEdit.count(),1);
        QCOMPARE(grid(host,0).mid(32,1),"8");
        QVERIFY(paint(2,2,7));
        QTRY_COMPARE(grid(guest,0).mid(32,1),"7");
        QVERIFY(paint(2,2,6));
        QTRY_COMPARE(grid(host,0).mid(32,1),"6");
        QTRY_COMPARE(grid(guest,0).mid(32,1),"6");
        // The guest can receive the entire row before the host sees its own edits.
        hostLink.holdReliable = true;
        for(int x=3;x<=9;++x) QVERIFY(paint(x,2,6));
        QTRY_COMPARE(grid(guest,0).mid(32,8),"66666666");
        hostLink.holdReliable = false;
        QTRY_COMPARE(grid(host,0).mid(32,8),"66666666");
        QCOMPARE(grid(guest,0),grid(host,0));
        QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Park"},{"w",12},{"h",9},
            {"theme",8},{"side",0},{"door",4},{"singleTile",true}}));
        QTRY_COMPARE(grid(host,1).count('.'),107);
        QCOMPARE(grid(host,1).at(8*12+6),QChar('7'));
        QVERIFY(grid(guest,1).isEmpty());
        const auto suite=host.channel.office()["rooms"].toList()[1].toMap()["id"].toString();
        QVERIFY(host.channel.joinSaved(suite));
        QTRY_COMPARE(host.channel.office()["host"].toString(),suite);
        const auto tile=[&](int x,int y,int floor){
            return host.channel.officeAction(suite,{{"op","tile"},{"room",1},{"tile",QVariantList{x,y,floor}}});
        };
        QSignalSpy rejected(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(tile(6,5,0));
        QTRY_VERIFY(!rejected.isEmpty());
        QVERIFY(tile(6,7,1));
        QTRY_COMPARE(grid(host,1).count('.'),106);
        QVERIFY(tile(6,6,2));
        QTRY_COMPARE(grid(host,1).count('.'),105);
        rejected.clear();
        QVERIFY(tile(6,7,-1));
        QTRY_VERIFY(!rejected.isEmpty());
        QCOMPARE(grid(host,1).count('.'),105);
        QVERIFY(tile(6,6,-1));
        QTRY_COMPARE(grid(host,1).count('.'),106);
    }

    void officeExteriorDoorFramesRequireRoomManagementEvenToRepaint() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Builder");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        QVERIFY(host.channel.decide(peer,true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
        auto paint=[&](Device& d,int material) {
            return d.channel.officeAction(id,{{"op","wall"},{"room",0},{"wall",QVariantList{0,3,3,material}}});
        };
        const auto walls=[&]{return guest.channel.office()["rooms"].toList().first().toMap()["walls"].toString();};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(paint(guest,7));QTRY_COMPARE(denied.size(),1);
        QVERIFY(paint(host,7));QTRY_COMPARE(walls(),QString("0337"));
        QVERIFY(paint(guest,1));QTRY_COMPARE(denied.size(),2);
        QVERIFY(paint(guest,-1));QTRY_COMPARE(denied.size(),3);
        QCOMPARE(walls(),QString("0337"));
        QVERIFY(paint(host,-1));QTRY_VERIFY(walls().isEmpty());
        QVERIFY(paint(guest,1));QTRY_COMPARE(walls(),QString("0331"));
    }

    void officeWallSegmentsSurviveConcurrentEditsAndHostRestart() {
        QTemporaryDir dir;
        const auto identity=TlsIdentity::create();
        Device guest(dir.filePath("guest"),"Guest");
        const auto walls=[](Device& d){return d.channel.office()["rooms"].toList().first().toMap()["walls"].toString();};
        const auto paint=[](Device& d,const QString& id,int x,int y,int side,int material,int expected=-2) {
            QVariantMap action{{"op","wall"},{"room",0},{"wall",QVariantList{x,y,side,material}}};
            if(expected!=-2)action.insert("expect",expected);
            return d.channel.officeAction(id,action);
        };
        {
            Device host(dir.filePath("host"),"Host",identity);
            QVERIFY(host.listenWithUdp());
            const auto id=host.channel.ownId(), peer=guest.channel.ownId();
            QVERIFY(host.channel.decide(peer,true));
            for(auto* d:{&host,&guest}) {
                QVERIFY(d->join(host.channel));QTRY_VERIFY(!d->channel.office().isEmpty());
            }
            QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected), invalid(&host.channel,&LocalChannel::officeRejected);
            QVERIFY(paint(guest,id,0,3,3,1));QTRY_COMPARE(denied.size(),1);
            QVERIFY(walls(host).isEmpty());
            QVERIFY(paint(host,id,0,3,3,1,-1));QTRY_COMPARE(walls(guest),QString("0331"));
            QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
            QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
            QVERIFY(paint(guest,id,4,0,0,2,-1));QTRY_COMPARE(walls(host),QString("03314002"));
            QVERIFY(paint(guest,id,0,3,3,4,1));QTRY_COMPARE(walls(host),QString("03344002"));
            QVERIFY(paint(host,id,0,3,3,-1,1));QTRY_COMPARE(invalid.size(),1);
            QCOMPARE(walls(host),QString("03344002"));
            QVERIFY(paint(host,id,4,0,0,-1,2));QTRY_COMPARE(walls(guest),QString("0334"));
            QVERIFY(paint(host,id,4,0,0,2,-1));QTRY_COMPARE(walls(guest),QString("03344002"));
            QVERIFY(host.channel.manageRoom(id,"deny:build",peer));
            QTRY_VERIFY(!guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
            QVERIFY(paint(guest,id,0,3,3,2));QTRY_COMPARE(denied.size(),2);
            QVERIFY(paint(host,id,3,3,0,1));QTRY_COMPARE(invalid.size(),2);
            QVERIFY(paint(host,id,0,3,4,1));QTRY_COMPARE(invalid.size(),3);
            QVERIFY(paint(host,id,15,3,1,1));QTRY_COMPARE(invalid.size(),4);
            QVERIFY(paint(host,id,0,0,3,7));QTRY_COMPARE(invalid.size(),5);
            QCOMPARE(walls(host),walls(guest));
            // Removing and restoring the floor may hide a finish temporarily.
            const auto hole=[&](int material){return host.channel.officeAction(id,{{"op","tile"},{"room",0},{"tile",QVariantList{2,2,material}}});};
            QVERIFY(hole(-1));QTRY_COMPARE(host.channel.office()["rooms"].toList().first().toMap()["tiles"].toString().mid(32,1),QString("."));
            QVERIFY(paint(host,id,3,2,3,3));QTRY_COMPARE(walls(guest),QString("033440023233"));
            QVERIFY(hole(7));QTRY_COMPARE(host.channel.office()["rooms"].toList().first().toMap()["tiles"].toString().mid(32,1),QString("7"));
            QVERIFY(paint(host,id,3,2,3,1));QTRY_COMPARE(invalid.size(),6);
            QCOMPARE(walls(host),QString("033440023233"));
            QVERIFY(hole(-1));QTRY_COMPARE(host.channel.office()["rooms"].toList().first().toMap()["tiles"].toString().mid(32,1),QString("."));
            QVERIFY(paint(host,id,3,2,3,-1,3));QTRY_COMPARE(walls(guest),QString("03344002"));
            QVERIFY(hole(7));QTRY_COMPARE(host.channel.office()["rooms"].toList().first().toMap()["tiles"].toString().mid(32,1),QString("7"));
            // A new aperture must not accept a material edit on its threshold.
            QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Suite"},{"w",10},{"h",8},
                {"theme",1},{"side",0},{"door",4}}));
            QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),2);
            QVERIFY(paint(host,id,4,0,0,6));QTRY_COMPARE(invalid.size(),7);
            QCOMPARE(walls(host),QString("03344002"));
            const auto suite=host.channel.office()["rooms"].toList().last().toMap()["id"].toString();
            QVERIFY(host.channel.ownChannel(suite)->decide(peer,true));
            QTRY_VERIFY(guest.channel.office()["rooms"].toList().last().toMap().contains("w"));
            QVERIFY(guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",4}}));
            QTRY_COMPARE(guest.channel.office()["host"].toString(),suite);
            QTRY_COMPARE(walls(guest),QString("03344002"));
            // A glossy panel keeps its finish across projection and restart.
            QVERIFY(paint(host,id,14,3,1,25));QTRY_COMPARE(walls(guest),QString("03344002e31p"));
            QVERIFY(paint(host,id,14,3,1,32));QTRY_COMPARE(invalid.size(),8);
            guest.channel.leave();host.channel.leave();
        }
        Device host(dir.filePath("host"),"Host",identity);
        QVERIFY(host.listenWithUdp());
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));QTRY_VERIFY(!d->channel.office().isEmpty());
            QCOMPARE(walls(*d),QString("03344002e31p"));
        }
    }

    void officeHouseholdRoomsAndMaterialsReachOtherEditors() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        if (SQUADSPEAK_STORE_BUILD) QSKIP("Requires a supporter host");
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        auto rooms=[&] { return guest.channel.office()["rooms"].toList(); };
        const QVariantList style{1,1,0,0,2,3};
        for(int i=0;i<4;i++) {
            const QVariantMap create{{"op","room"},{"room",0},{"side",i},{"name","Suite"},{"w",12},{"h",9},
                {"theme",13+i},{"door",4},{"style",style},{"furnish",true}};
            QVERIFY(host.channel.officeAction(id,create));
            QTRY_COMPARE_WITH_TIMEOUT(rooms().size(),i+2,2000);
            QVERIFY(!rooms().last().toMap().contains("style"));
            const auto suite=rooms().last().toMap()["id"].toString();
            QVERIFY(host.channel.ownChannel(suite)->decide(guest.channel.ownId(),true));
            QTRY_COMPARE(rooms().last().toMap()["style"].toList(),style);
            QCOMPARE(rooms().last().toMap()["side"].toInt(),i);
            QVERIFY(!rooms().last().toMap()["items"].toList().isEmpty());
            QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),i+2);
            const auto items=host.channel.office()["rooms"].toList().last().toMap()["items"].toList();
            const int kinds[]{78,82,89,90};
            QVERIFY(std::any_of(items.begin(),items.end(),[&](auto v){return v.toList()[2]==kinds[i];}));
        }
        const auto paints=host.channel.officeCatalog()["furniturePaintCount"].toInt();
        QCOMPARE(paints,12);
        for(int paint=0;paint<paints;++paint) {
            const QVariantList desk{3,4,72,paint,0,0,3};
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",desk}}));
            QTRY_VERIFY(rooms().first().toMap()["items"].toList().contains(desk));
        }
    }

    void officeOnlyStreamsNearbyMovementAndRefreshesTheViewThroughADoor() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        const auto child=host.channel.addOwnedChannel("Studio");
        QVERIFY(host.channel.decide(peer,true));
        QVERIFY(host.channel.ownChannel(child)->decide(peer,true));
        QVERIFY(host.join(host.channel));
        QVERIFY(guest.join(host.channel));
        auto occupants=[&]{return host.channel.office()["people"].toMap();};
        QTRY_VERIFY(occupants().contains(peer));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),2);
        QVERIFY(guest.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",5},{"y",3}}));
        QTRY_COMPARE(guest.channel.office()["host"].toString(),child);
        QTRY_VERIFY(!occupants().contains(peer));
        QVERIFY(guest.channel.officeAction(child,{{"op","move"},{"room",1},{"x",3},{"y",6}}));
        QTRY_COMPARE(guest.channel.office()["people"].toMap()[peer].toMap()["x"].toInt(),3);
        QVERIFY(!occupants().contains(peer));
        QVERIFY(host.channel.officeAction(id,{{"op","jump"},{"room",0},{"to",1},{"x",4},{"y",6}}));
        QTRY_COMPARE(occupants()[peer].toMap()["x"].toInt(),3);
        QCOMPARE(host.channel.joinedHostId(),child);
    }

    void officeSideDoorAndTeleportFollowRoomAudio() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        for(auto* d:{&host,&guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            QVERIFY(d->session.setMuted(false));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        auto who=[&] {return guest.channel.office()["people"].toMap()[peer].toMap();};
        const QVariantMap create{{"op","room"},{"room",0},{"name","Court"},{"side",1},{"door",4},
                                 {"w",12},{"h",9},{"theme",16},{"furnish",true}};
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,create));
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),2);
        QVERIFY(host.channel.officeAction(id,create));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(guest.channel.officeAction(id,{{"op","move"},{"room",0},{"x",14},{"y",4}}));
        const auto child=guest.channel.office()["rooms"].toList().last().toMap()["id"].toString();
        QVERIFY(host.channel.ownChannel(child)->decide(peer,true));
        QTRY_COMPARE(who()["x"].toInt(),14);
        QVERIFY(guest.channel.officeAction(id,{{"op","enter"},{"room",0},{"to",1}}));
        QTRY_COMPARE_WITH_TIMEOUT(who()["room"].toInt(),1,1800);
        QCOMPARE(who()["x"].toInt(),0);
        QCOMPARE(who()["y"].toInt(),4);
        QSignalSpy audio(&host.channel,&LocalChannel::audioReceived);
        QVERIFY(guest.channel.sendAudio(voicePacket()));
        QVERIFY(!guest.channel.officeAction(child,{{"op","jump"},{"room",1},{"to",0},{"x",15},{"y",3}}));
        QCOMPARE(who()["room"].toInt(),1);
        QVERIFY(guest.channel.officeAction(child,{{"op","jump"},{"room",1},{"to",0},{"x",8},{"y",3}}));
        QTRY_COMPARE(who().value("room",-1).toInt(),0);
        QCOMPARE(who()["x"].toInt(),8);
        QCOMPARE(audio.size(),0);
        QVERIFY(guest.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(audio.size(),1);
    }

    void officeOnlyBuildersCanSelectTheSharedPicture() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        for(auto* d:{&host,&guest}) {
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        const QVariantList picture{3,0,12,2,0,1,1,3};
        const QVariantMap command{{"op","place"},{"room",0},{"item",picture}};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(id,command));
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(host.channel.officeAction(id,command));
        QTRY_VERIFY(guest.channel.office()["rooms"].toList().first().toMap()["items"].toList().contains(picture));
        QVERIFY(guest.channel.officePictures().isEmpty());
        QVERIFY(guest.channel.officePhoto().isEmpty());
    }

    void officeRejectsInvalidFinishAndUntrustedPictureReferences() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(!host.channel.office().isEmpty());
        const auto before=host.channel.office()["rooms"];
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        for(const auto item : {QVariantList{2,2,0,1,0,0,4},QVariantList{3,0,12,1,0,1,2,"https://invalid.example/bad"},
                              QVariantList{4,0,12,3,0,1,2,990},QVariantList{1,2,89,2,0,0,1,3}}) {
            QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",item}}));
        }
        QTRY_COMPARE(denied.size(),4);
        QCOMPARE(host.channel.office()["rooms"],before);
    }

    void officeJapaneseSuiteHasUsableWindowsAndDesks() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId();
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(!host.channel.office().isEmpty());
        const QVariantMap create{{"op","room"},{"room",0},{"name","Hanami"},{"w",14},{"h",9},
             {"theme",12},{"door",7},{"style",QVariantList{6,6,0,0}},{"furnish",true}};
        QVERIFY(host.channel.officeAction(id,create));
        QTRY_COMPARE(host.channel.office()["rooms"].toList().size(),2);
        const auto room=host.channel.office()["rooms"].toList().last().toMap();
        QCOMPARE(room["style"].toList(),create["style"].toList());
        const auto furniture=room["items"].toList();
        QVERIFY(std::count_if(furniture.begin(),furniture.end(),[](auto v){return v.toList()[2]==68;})>=3);
        QVERIFY(std::any_of(furniture.begin(),furniture.end(),[](auto v){return v.toList()[2]==72;}));
    }

    void officeFurnitureAndSeatsStayConsistentAcrossClients() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        for(auto* d:{&host,&guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office().isEmpty());
        }
        const auto items=[&](Device& d) {return d.channel.office()["rooms"].toList().first().toMap()["items"].toList();};
        const auto seated=[&](Device& d,const QString& who) {return d.channel.office()["people"].toMap()[who].toMap()["sit"].toBool();};
        const auto put=[&](int kind,int layer) {
            return host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{3,0,kind,1,0,layer}}});
        };
        QSignalSpy denied(&host.channel,&LocalChannel::officeRejected);
        const auto n=items(guest).size();
        QVERIFY(put(48,1)); // wall clock
        QTRY_COMPARE(items(guest).size(),n+1);
        QVERIFY(put(13,2)); // unsupported
        QTRY_COMPARE(denied.size(),1);
        QVERIFY(put(0,0)); // table
        QVERIFY(put(13,2));
        QTRY_COMPARE(items(guest).size(),n+3);
        QVERIFY(put(5,0)); // replace table and remove the object on top
        QTRY_COMPARE(items(guest).size(),n+2);
        QCOMPARE(items(guest),items(host));
        const QVariantMap sit{{"op","move"},{"room",0},{"x",3},{"y",0},{"sit",true}};
        QVERIFY(guest.channel.officeAction(id,sit));
        QTRY_VERIFY(seated(host,peer));
        QVERIFY(host.channel.officeAction(id,sit));
        QTRY_COMPARE(denied.size(),2);
        QVERIFY(!seated(guest,id));
        QVERIFY(guest.channel.officeAction(id,{{"op","move"},{"room",0},{"x",4},{"y",0}}));
        QTRY_VERIFY(!seated(host,peer));
        QVERIFY(host.channel.officeAction(id,sit));
        QTRY_VERIFY(seated(guest,id));
        QSignalSpy invalid(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(id,{{"op","move"},{"room",0},{"x",4},{"y",0},{"sit",true}}));
        QTRY_COMPARE(invalid.size(),1);
    }

    void officeBuildingRightsAndRoomAudioFollowAuthenticatedOccupants() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest"), visitor(dir.filePath("visitor"),"Visitor");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        for(auto* d:{&host,&guest,&visitor}) {
            QVERIFY(host.channel.decide(d->channel.ownId(),true));
            QVERIFY(d->session.setMuted(false));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(!d->channel.office()["rooms"].toList().isEmpty());
        }
        const auto member=[&](const QString& who) {return host.channel.office()["people"].toMap()[who].toMap();};
        const auto rooms=[&] {return host.channel.office()["rooms"].toList();};
        const QVariantMap create{{"op","room"},{"room",0},{"name","Kino"},{"w",12},{"h",10},{"theme",3},{"door",7}};
        QSignalSpy blocked(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(host.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{5,0,14,2,0,1}}}));
        QTRY_COMPARE(rooms().first().toMap()["items"].toList().last().toList(),QVariantList({5,0,14,2,0,1}));
        auto overWindow=create;
        overWindow["door"]=5;
        QVERIFY(host.channel.officeAction(id,overWindow));
        QTRY_COMPARE(blocked.size(),1);
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(guest.channel.officeAction(id,create));
        QTRY_COMPARE(denied.size(),1);
        QCOMPARE(rooms().size(),1);
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(member(peer)["edit"].toBool());
        QVERIFY(guest.channel.officeAction(id,create));
        QTRY_COMPARE(denied.size(),2);
        QVERIFY(guest.channel.officeAction(id,{{"op","place"},{"room",0},{"item",QVariantList{2,3,7,5,0}}}));
        QTRY_COMPARE(rooms()[0].toMap()["items"].toList().last().toList(),QVariantList({2,3,7,5,0}));
        QVERIFY(host.channel.officeAction(id,create));
        QTRY_COMPARE(rooms().size(),2);
        const auto child=rooms()[1].toMap()["id"].toString();
        QVERIFY(host.channel.ownChannel(child)->decide(peer,true));
        const QVariantMap enter{{"op","enter"},{"room",0},{"to",1}};
        QTRY_COMPARE(guest.channel.office()["rooms"].toList().size(),2);
        QVERIFY(!guest.channel.officeAction(id,enter));
        const QVariantMap walk{{"op","move"},{"room",0},{"x",7},{"y",0}};
        for(auto* d:{&guest,&host}) {
            QVERIFY(d->channel.officeAction(id,walk));
            QTRY_COMPARE(d->channel.office()["people"].toMap()[d->channel.ownId()].toMap().value("y",-1).toInt(),0);
            QVERIFY(d->channel.officeAction(id,enter));
            QTRY_COMPARE(d->channel.office()["host"].toString(),child);
        }
        QTRY_VERIFY(member(peer).contains("edit"));
        QVERIFY(!member(peer)["edit"].toBool());
        QVERIFY(guest.channel.officeAction(child,{{"op","place"},{"room",1},{"item",QVariantList{2,3,7,5,0}}}));
        QTRY_COMPARE(denied.size(),3);
        QSignalSpy atHost(&host.channel,&LocalChannel::audioReceived), atVisitor(&visitor.channel,&LocalChannel::audioReceived);
        QVERIFY(guest.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atHost.size(),1);
        QVERIFY(guest.channel.sendChat("Cinema only"));
        QTRY_VERIFY(!memberMessages(host.channel).isEmpty());
        QCOMPARE(atVisitor.size(),0);
        QVERIFY(memberMessages(visitor.channel).isEmpty());
#if SQUADSPEAK_RADIO_ENABLED
        QVERIFY(host.channel.setMusicState("Station","playing",true));
        QTRY_VERIFY(visitor.channel.chatBot()["musicActive"].toBool());
        QVERIFY(host.channel.sendMusic(voicePacket(220)));
        QTRY_COMPARE(atVisitor.size(),1);
        QCOMPARE(atVisitor.first().first().toString(),host.channel.musicId());
        atVisitor.clear();
#endif
        QCOMPARE(atHost.size(),1);
        QVERIFY(guest.channel.officeAction(child,{{"op","enter"},{"room",1},{"to",0}}));
        QTRY_COMPARE(guest.channel.office()["host"].toString(),id);
        QVERIFY(guest.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atVisitor.size(),1);
        QCOMPARE(atVisitor.last().first().toString(),peer);
        QCOMPARE(atHost.size(),1);
    }

    void profileMovesPreferencesAndRoomBookmarksWithoutTrustOrAutoJoin() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), a(dir.filePath("a"), "Robin"), b(dir.filePath("b"), "New");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(a.channel.ownId(), true));
        QVERIFY(a.join(host.channel)); QTRY_VERIFY(a.channel.chatReady());
        QVERIFY(a.session.setTheme("dark"));
        QVERIFY(a.session.setPalette("forest"));
        QVERIFY(a.session.setTextScale(125));
        QVERIFY(a.session.setMuted(false));
        QVERIFY(b.session.setMuted(true));
        const auto id = b.channel.ownId();
        auto path = QUrl::fromLocalFile(dir.filePath("profile.json"));
        QVERIFY(a.channel.exportProfile(path));
        QFile f(path.toLocalFile());
        QVERIFY(f.open(QIODevice::ReadOnly));
        const auto bytes = f.readAll(); f.close();
        QVERIFY(!bytes.contains("password") && !bytes.contains("security") && !bytes.contains("muted"));
        auto doc = QJsonDocument::fromJson(bytes).object();
        QCOMPARE(doc["rooms"].toArray().size(), 1);
        auto replace = [&](const QJsonObject& o) {
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            QVERIFY(f.write(QJsonDocument(o).toJson()) > 0); f.close();
        };
        doc.insert("extra", "next release"); doc.insert("muted", false);
        doc.insert("textScale", 999);
        replace(doc);
        QVERIFY(!b.channel.importProfile(path));
        QCOMPARE(b.session.userName(), "New");
        doc.insert("textScale", 125);
        auto invalid = doc;
        auto room = doc.value("rooms").toArray().at(0).toObject();
        room.insert("protocol", 42);
        invalid.insert("rooms", QJsonArray{room});
        replace(invalid);
        QVERIFY(!b.channel.importProfile(path));
        QCOMPARE(b.session.userName(), "New");
        QVERIFY(b.channel.savedChannels().isEmpty());
        replace(doc);
        QVERIFY(b.channel.importProfile(path));
        QVERIFY(b.channel.importProfile(path));
        QCOMPARE(b.session.userName(), "Robin");
        QCOMPARE(b.session.textScale(), 125); QCOMPARE(b.session.theme(), "dark");
        QCOMPARE(b.session.palette(), "forest");
        QCOMPARE(b.channel.ownId(), id); QVERIFY(b.session.muted()); QVERIFY(!b.channel.joined());
        QCOMPARE(b.channel.savedChannels().size(), 1);
        QVERIFY(!b.channel.savedChannels().first().toMap()["autoJoin"].toBool());
        doc.insert("version",2); doc.insert("userName","No"); replace(doc);
        QVERIFY(!b.channel.importProfile(path));
        QCOMPARE(b.session.userName(), "Robin");
    }

    void fullTeamReceivesLongMessageExactlyOnce() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(host.channel.gameAction("start",{{"id",""},{"round",0},{"game","forest"},{"capacity",12},{"teams",1}}));
        QTRY_VERIFY(!host.channel.gameId().isEmpty());
        const QVariantMap match{{"id",host.channel.gameId()},{"round",1}};
        std::vector<std::unique_ptr<Device>> allies;
        for(int i=1;i<12;++i) {
            const auto name=QString("Ally%1").arg(i);
            auto& peer=allies.emplace_back(std::make_unique<Device>(dir.filePath(name),name))->channel;
            QVERIFY(host.channel.decide(peer.ownId(),true));
            QVERIFY(allies.back()->join(host.channel));
            QTRY_VERIFY(peer.chatReady() && !peer.games().isEmpty());
            QVERIFY(peer.gameAction("join",match));
            QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(),i+1);
            QTRY_VERIFY(host.channel.canPrivateChat(host.channel.channelId(),peer.ownId()));
        }
        QVERIFY(host.channel.gameAction("launch",match));
        QTRY_VERIFY(host.channel.currentGame()["teamVoice"].toBool());
        const auto team="team:"+host.channel.gameId();
        const QString message(4096,'x');
        QVERIFY(!host.channel.sendScopedChat(team,message+"x"));
        QVERIFY(host.channel.sendScopedChat(team,message));
        for(const auto& ally:allies) {
            QTRY_COMPARE(ally->channel.scopedMessages().size(),1);
            QCOMPARE(ally->channel.scopedMessages().first().toMap()["text"].toString(),message);
            QVERIFY(memberMessages(ally->channel).isEmpty());
        }
        QTRY_COMPARE(host.channel.scopedMessages().size(),1);
        QVERIFY(host.channel.chatReady());
    }

    void whispersAndTeamChatNeverEnterPublicRoomHistory_data() {
        QTest::addColumn<QString>("game");
        QTest::addColumn<QString>("mode");
        for (const auto& title : Arcade::titles()) QTest::newRow(qPrintable(title.id)) << title.id << QString("classic");
        QTest::newRow("trail-relay") << QString("trail") << QString("baton");
    }
    void whispersAndTeamChatNeverEnterPublicRoomHistory() {
        QFETCH(QString, game);
        QFETCH(QString, mode);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), rival(dir.filePath("rival"), "Rival"),
            ally(dir.filePath("ally"), "Ally"), visitor(dir.filePath("visitor"), "Visitor");
        QVERIFY(host.listenWithUdp());
        for (auto* d : {&host, &rival, &ally, &visitor}) {
            QVERIFY(host.channel.decide(d->channel.ownId(), true));
            QVERIFY(d->session.setMuted(false));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(d->channel.joined() && d->channel.chatReady());
        }
        const int seats = host.channel.arcadeRules()[game].toMap()["sizes"].toList().last().toInt();
        const int teams = mode == "baton" ? Arcade::groups(seats) : Arcade::teamCount(game, seats);
        const bool shared = teams < seats;
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}, {"game", game},
                                                  {"capacity", seats}, {"teams", teams}, {"mode", mode}}));
        QTRY_VERIFY(!host.channel.gameId().isEmpty());
        QVariantMap match{{"id", host.channel.gameId()}, {"round", 1}};
        int count = 1;
        for (auto* d : {&ally, &rival}) {
            QTRY_COMPARE(d->channel.games().size(), 1);
            QVERIFY(d->channel.gameAction("join", match));
            ++count;
            QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), count);
        }
        if (shared && teams > 1) {
            // Start the invitee opposite the host, then trade with a human or vacant seat.
            auto swap = match;
            swap.insert("slot", 1);
            swap.insert("with", teams);
            QVERIFY(host.channel.gameAction("team", swap));
            QTRY_COMPARE(host.channel.currentGame()["round"].toInt(), 2);
            match.insert("round", 2);
        }
        const auto dest = rival.channel.ownId();
        const auto team = "team:" + host.channel.gameId();
        QVERIFY(!ally.channel.sendScopedChat(team, "not yet"));
        QTRY_VERIFY(ally.channel.canPrivateChat(host.channel.channelId(), dest));
        QVERIFY(!ally.channel.sendScopedChat(dest, {}));
        QVERIFY(!ally.channel.sendScopedChat(visitor.channel.ownId() + "x", "bad"));
        QVERIFY(ally.channel.sendScopedChat(dest, "whisper"));
        QTRY_COMPARE(rival.channel.scopedMessages().size(), 1);
        QTRY_COMPARE(ally.channel.scopedMessages().size(), 1);
        QCOMPARE(rival.channel.scopedMessages().first().toMap()["text"].toString(), "whisper");
        QVERIFY(host.channel.gameAction("launch", match));
        for (auto* d : {&host, &ally, &rival}) {
            QTRY_COMPARE(d->channel.currentGame()["players"].toList().size(), seats);
            QCOMPARE(d->channel.currentGame()["teamVoice"].toBool(), shared);
        }
        QSignalSpy atAlly(&ally.channel, &LocalChannel::audioReceived), atRival(&rival.channel, &LocalChannel::audioReceived),
            atVisitor(&visitor.channel, &LocalChannel::audioReceived);
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atAlly.size(), 1);
        QCOMPARE(atAlly.first().first().toString(), host.channel.ownId());
        QVERIFY(!visitor.channel.sendScopedChat(team, "outside"));
        QVERIFY(!ally.channel.sendScopedChat(team + "bad", "expired"));
        QCOMPARE(ally.channel.sendScopedChat(team, "attack"), shared);
        if (shared) {
            QTRY_COMPARE(host.channel.scopedMessages().size(), 1);
            QTRY_COMPARE(ally.channel.scopedMessages().size(), 2);
            QCOMPARE(host.channel.scopedMessages().first().toMap()["text"].toString(), "attack");
        }
        QVERIFY(ally.channel.sendChat("public"));
        for (auto* d : {&host, &rival, &ally, &visitor}) {
            QTRY_COMPARE(memberMessages(d->channel).size(), 1);
            QCOMPARE(memberMessages(d->channel).first().toMap()["text"].toString(), "public");
        }
        QTRY_COMPARE(rival.channel.scopedMessages().size(), teams == 1 ? 2 : 1);
        QVERIFY(visitor.channel.scopedMessages().isEmpty());
        QTRY_COMPARE(atRival.size(), !shared || teams == 1 ? 1 : 0);
        QTRY_COMPARE(atVisitor.size(), shared ? 0 : 1);
    }

    void teamVoiceIsolatesMicrophonesOnlyWhilePlaying() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), rival(dir.filePath("rival"), "Rival"),
            ally(dir.filePath("ally"), "Ally"), visitor(dir.filePath("visitor"), "Visitor");
        QVERIFY(host.listenWithUdp());
        for (auto* d : {&host, &rival, &ally, &visitor}) {
            QVERIFY(host.channel.decide(d->channel.ownId(), true));
            QVERIFY(d->session.setMuted(false));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(d->channel.joined() && d->channel.chatReady());
        }
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}, {"game", "cloud"}, {"capacity", 4}, {"teams", 2}}));
        QTRY_VERIFY(!host.channel.gameId().isEmpty());
        const QVariantMap match{{"id", host.channel.gameId()}, {"round", 1}};
        int count = 1;
        for (auto* d : {&rival, &ally}) {
            QTRY_COMPARE(d->channel.games().size(), 1);
            QVERIFY(d->channel.gameAction("join", match));
            ++count;
            QTRY_COMPARE(host.channel.currentGame()["players"].toList().size(), count);
        }
        QSignalSpy atRival(&rival.channel, &LocalChannel::audioReceived), atVisitor(&visitor.channel, &LocalChannel::audioReceived),
            atAlly(&ally.channel, &LocalChannel::audioReceived), atHost(&host.channel, &LocalChannel::audioReceived);
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atRival.size(), 1);
        QTRY_COMPARE(atVisitor.size(), 1);
        QTRY_COMPARE(atAlly.size(), 1);
        QVERIFY(host.channel.gameAction("launch", match));
        for (auto* d : {&host, &rival, &ally}) QTRY_COMPARE(d->channel.currentGame()["phase"].toString(), QString("playing"));
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atAlly.size(), 2);
        QVERIFY(visitor.channel.sendAudio(voicePacket()));
        QVERIFY(rival.channel.sendAudio(voicePacket()));
        QVERIFY(ally.channel.sendAudio(voicePacket()));
        QVERIFY(host.channel.sendChat("Open chat"));
        for (auto* d : {&rival, &visitor, &ally}) QTRY_VERIFY(!memberMessages(d->channel).isEmpty());
        QTRY_VERIFY(!atHost.isEmpty());
        QCOMPARE(atRival.size(), 1);
        QCOMPARE(atVisitor.size(), 1);
        QCOMPARE(atAlly.size(), 2);
        QCOMPARE(atHost.size(), 1);
        QCOMPARE(atHost.first().first().toString(), ally.channel.ownId());
#if SQUADSPEAK_RADIO_ENABLED
        QVERIFY(host.channel.setMusicState("Station", "playing", true));
        for (auto* d : {&host, &rival, &ally, &visitor})
            QTRY_VERIFY(d->channel.chatBot().value("musicActive").toBool());
        QVERIFY(host.channel.sendMusic(voicePacket(220)));
        for (auto* spy : {&atHost, &atRival, &atAlly, &atVisitor}) {
            QTRY_COMPARE(spy->last().first().toString(), host.channel.musicId());
            spy->removeLast();
        }
        QVERIFY(host.channel.setMusicState({}, {}, false));
#endif
        QVERIFY(ally.channel.gameAction("leave", match));
        QTRY_VERIFY(ally.channel.currentGame().isEmpty());
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QVERIFY(ally.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atVisitor.size(), 2);
        QCOMPARE(atVisitor.last().first().toString(), ally.channel.ownId());
        QCOMPARE(atRival.size(), 1);
        QCOMPARE(atHost.size(), 1);

        // Both matches now have a team zero in the same voice channel.
        QVERIFY(visitor.channel.gameAction("start", {{"id",""},{"round",0},{"game","echo"},{"capacity",2},{"teams",1}}));
        QTRY_COMPARE(ally.channel.games().size(), 1);
        const QVariantMap other{{"id", firstGame(ally.channel)["id"]}, {"round", 1}};
        QVERIFY(ally.channel.gameAction("join", other));
        QTRY_COMPARE(visitor.channel.currentGame()["players"].toList().size(), 2);
        QVERIFY(visitor.channel.gameAction("launch", other));
        QTRY_VERIFY(ally.channel.currentGame()["teamVoice"].toBool());
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QVERIFY(visitor.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atAlly.size(), 3);
        QCOMPARE(atAlly.last().first().toString(), visitor.channel.ownId());
        QCOMPARE(atVisitor.size(), 2);
        QCOMPARE(atHost.size(), 1);
        QVERIFY(ally.channel.gameAction("leave", other));
        QVERIFY(visitor.channel.gameAction("leave", other));
        QTRY_VERIFY(!ally.channel.currentGame()["teamVoice"].toBool());
        QTRY_VERIFY(!visitor.channel.currentGame()["teamVoice"].toBool());
        QVERIFY(host.channel.gameAction("leave", match));
        QTRY_VERIFY(host.channel.currentGame().isEmpty());
        QVERIFY(host.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(atVisitor.size(), 3);
        QTRY_COMPARE(atAlly.size(), 4);
        QCOMPARE(atRival.size(), 1);
    }

    void parallelGamesRequireVoiceAndRetainOnlyPersonalResults() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), first(dir.filePath("first"), "First"),
            second(dir.filePath("second"), "Second"), fourth(dir.filePath("fourth"), "Fourth"),
            observer(dir.filePath("observer"), "Observer"), late(dir.filePath("late"), "Late");
        QVERIFY(host.listenWithUdp());
        for (auto* d : {&host, &first, &second, &fourth, &observer, &late})
            QVERIFY(host.channel.decide(d->channel.ownId(), true));
        for (auto* d : {&host, &first, &second, &fourth}) {
            QVERIFY(d->joinAndWait(host.channel));
            QTRY_VERIFY(d->channel.chatReady());
        }
        QVERIFY(observer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady());
        QVERIFY(!observer.channel.canStartGame());
        QVERIFY(!observer.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QVERIFY(first.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_VERIFY(!first.channel.gameId().isEmpty());
        const auto a = first.channel.gameId();
        QTRY_COMPARE(second.channel.games().size(), 1);
        QVERIFY(second.channel.gameId().isEmpty());
        QVERIFY(second.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_VERIFY(!second.channel.gameId().isEmpty());
        const auto b = second.channel.gameId();
        QVERIFY(a != b);
        QTRY_COMPARE(host.channel.games().size(), 2);
        QVERIFY(host.channel.gameAction("join", {{"id", a}, {"round", 1}}));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QTRY_COMPARE(fourth.channel.games().size(), 1);
        QCOMPARE(firstGame(fourth.channel).value("id").toString(), b);
        QVERIFY(fourth.channel.gameAction("join", {{"id", b}, {"round", 1}}));
        QTRY_COMPARE(second.channel.currentGame().value("players").toList().size(), 2);
        for (auto* d : {&host, &first, &second, &fourth}) QTRY_COMPARE(d->channel.games().size(), 1);
        QVERIFY(observer.channel.games().isEmpty());
        QVERIFY(!first.channel.gameAction("join", {{"id", a}, {"round", 1}}));
        QVERIFY(!first.channel.gameAction("join", {{"id", b}, {"round", 1}}));
        QVERIFY(late.joinAndWait(host.channel)); QTRY_VERIFY(late.channel.chatReady());
        QVERIFY(late.channel.gameAction("join", {{"id", a}, {"round", 1}}));
        QTRY_VERIFY(!late.channel.chatError().isEmpty());
        QVERIFY(late.channel.games().isEmpty());
        // A late arrival can see who is playing, but receives neither private board.
        for (auto* d : {&host, &first, &second, &fourth})
            QTRY_VERIFY(participant(late.channel, d->channel.ownId()).value("playing").toBool());
        QVERIFY(host.channel.gameAction("leave", {{"id", a}, {"round", 1}}));
        QTRY_VERIFY(!participant(late.channel, first.channel.ownId()).value("playing").toBool());
        QVERIFY(!participant(late.channel, host.channel.ownId()).value("playing").toBool());
        QVERIFY(participant(late.channel, second.channel.ownId()).value("playing").toBool());
        QVERIFY(participant(late.channel, fourth.channel.ownId()).value("playing").toBool());
        QTRY_COMPARE(first.channel.currentGame().value("winner").toString(), first.channel.ownId());
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("finished"));
        QCOMPARE(second.channel.currentGame().value("id").toString(), b);
        QVERIFY(late.channel.gameAction("join", {{"id", a}, {"round", 1}}));
        QTRY_VERIFY(!late.channel.chatError().isEmpty());
        for (int repeat = 0; repeat < 3; ++repeat) {
            QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
            QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("waiting"));
            const auto next = host.channel.gameId(); QVERIFY(next != a);
            QVERIFY(host.channel.gameAction("leave", {{"id", next}, {"round", 1}}));
            QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("cancelled"));
            QCOMPARE(host.channel.games().size(), 1);
        }
        QVERIFY(host.channel.gameAction("dismiss", {{"id", host.channel.gameId()}}));
        QVERIFY(host.channel.currentGame().isEmpty()); QVERIFY(host.channel.gameId().isEmpty());
        QVERIFY(host.channel.hostHistory().value("records").toArray().isEmpty());
        QVERIFY(observer.channel.games().isEmpty());
    }

    void gameInvitationsNotifyOnceAndNeverForExistingGamesOrChatOnlyObservers() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), player(dir.filePath("player"), "Player"),
            reader(dir.filePath("reader"), "Reader"), observer(dir.filePath("observer"), "Observer");
        QVERIFY(host.listenWithUdp());
        for (auto* device : {&player, &reader, &observer}) QVERIFY(host.channel.decide(device->channel.ownId(), true));
        QVERIFY(player.join(host.channel)); QTRY_VERIFY(player.channel.chatReady());
        QSignalSpy creator(&player.channel, &LocalChannel::gameInvitation);
        QSignalSpy incoming(&reader.channel, &LocalChannel::gameInvitation);
        QSignalSpy chatOnly(&observer.channel, &LocalChannel::gameInvitation);
        QVERIFY(observer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady());
        QVERIFY(player.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_VERIFY(!player.channel.gameId().isEmpty());
        const auto first = player.channel.gameId();
        QVERIFY(reader.join(host.channel)); QTRY_COMPARE(reader.channel.games().size(), 1);
        QCOMPARE(incoming.size(), 0); // Joining loads an existing invitation, not a new event.
        QVERIFY(player.channel.gameAction("leave", {{"id", first}, {"round", 1}}));
        QTRY_VERIFY(reader.channel.games().isEmpty());
        QTRY_COMPARE(player.channel.currentGame().value("phase").toString(), QString("cancelled"));
        QVERIFY(player.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(incoming.size(), 1);
        QCOMPARE(incoming.first().at(0).toString(), host.channel.ownId());
        const auto id = incoming.first().at(1).toMap().value("id").toString();
        QVERIFY(id != first);
        QCOMPARE(creator.size(), 0); QCOMPARE(chatOnly.size(), 0);
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(incoming.size(), 1);
        QVERIFY(reader.channel.leave());
        QVERIFY(reader.join(host.channel)); QTRY_COMPARE(reader.channel.games().size(), 1);
        QCOMPARE(incoming.size(), 1); // Rejoining must not notify for the same waiting game.
        QVERIFY(reader.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(reader.channel.currentGame().value("players").toList().size(), 2);
        QVERIFY(reader.channel.gameAction("leave", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(player.channel.currentGame().value("phase").toString(), QString("finished"));
        QCOMPARE(incoming.size(), 1); QCOMPARE(creator.size(), 0); QCOMPARE(chatOnly.size(), 0);
    }

    void gameOwnedChannelsAndRemoteControlShareAuthorization_data() {
        QTest::addColumn<bool>("additionalChannel");
        QTest::newRow("primary") << false;
#if !SQUADSPEAK_STORE_BUILD
        QTest::newRow("additional") << true;
#endif
    }

    void gameOwnedChannelsAndRemoteControlShareAuthorization() {
        QFETCH(bool, additionalChannel);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), guest(dir.filePath("guest"), "Guest"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(host.listenWithUdp());
        if (additionalChannel) QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = additionalChannel ? host.channel.addOwnedChannel("Games") : host.channel.ownId();
        QVERIFY(!id.isEmpty());
        auto* owner = host.channel.ownChannel(id); QVERIFY(owner);
        QVERIFY(owner->decide(guest.channel.ownId(), true));
        if (additionalChannel) {
            QVERIFY(guest.channel.openAddress("127.0.0.1:" + QString::number(host.channel.port())));
            QTRY_VERIFY(!guest.channel.directBusy());
            QTRY_VERIFY(guest.channel.availableHosts().size() >= 2);
        }
        QVERIFY(host.channel.join(id, "127.0.0.1", host.channel.port()));
        QVERIFY(guest.channel.join(id, "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(host.channel.canStartGame()); QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(host.channel.port())));
        QTRY_COMPARE(host.channel.controlRequests().size(), 1);
        QVERIFY(host.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(!controller.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QVERIFY(host.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QTRY_VERIFY(controller.channel.remoteView().value("canStartGame").toBool());
        QVERIFY(controller.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto gameId = lastGame(guest.channel).value("id");
        QCOMPARE(lastGame(guest.channel).value("owner").toString(), host.channel.ownId());
        QTRY_COMPARE(controller.channel.remoteView().value("games").toList().size(), 1);
        QVERIFY(guest.channel.gameAction("join", {{"id", gameId}, {"round", 1}}));
        QTRY_COMPARE(lastGame(host.channel).value("players").toList().size(), 2);
        // Switching to remote control closes local connections. An old game
        // window must never act using the replacement participant.
        QVERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(controller.listenWithUdp());
        QVERIFY(controller.join(controller.channel));
        QTRY_VERIFY(controller.channel.canStartGame());
        QVERIFY(controller.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_VERIFY(!controller.channel.currentGame().isEmpty());
        const auto localGame = controller.channel.currentGame().value("id").toString();
        QVERIFY(controller.channel.setRemoteMode(true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        // Permission arrives before the restored remote game snapshot.
        QTRY_COMPARE(controller.channel.gameView(id, gameId.toString(), host.channel.ownId()).value("id"), gameId);
        QVERIFY(controller.channel.gameView(controller.channel.ownId(), localGame, controller.channel.ownId()).isEmpty());
        QVERIFY(controller.channel.gameView(id, gameId.toString(), guest.channel.ownId()).isEmpty());
        QVERIFY(!controller.channel.gameAction("leave", {{"id", gameId}, {"round", 1}}, id, guest.channel.ownId()));
        QVERIFY(!controller.channel.gameAction("leave", {{"id", localGame}, {"round", 1}}, controller.channel.ownId(), controller.channel.ownId()));
        QCOMPARE(lastGame(guest.channel).value("phase").toString(), QString("preparing"));
        QVERIFY(controller.channel.gameAction("leave", {{"id", gameId}, {"round", 1}}, id, host.channel.ownId()));
        QTRY_COMPARE(lastGame(guest.channel).value("phase").toString(), QString("finished"));
        QVERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(controller.channel.gameView(id, gameId.toString(), host.channel.ownId()).isEmpty());
        QVERIFY(!controller.channel.gameAction("leave", {{"id", gameId}, {"round", 1}}, id, host.channel.ownId()));
        // Guest and owner receive the final state on separate connections.
        QTRY_COMPARE(host.channel.gameView(id, gameId.toString()).value("phase").toString(), QString("finished"));
        QVERIFY(host.channel.gameAction("dismiss", {{"id", gameId}}));
        if (!additionalChannel) host.channel.leave();
        QVERIFY(host.join(host.channel));
        QTRY_VERIFY(host.channel.canStartGame()); QVERIFY(host.channel.games().isEmpty());
        QVERIFY(host.channel.gameAction("join", {{"id", gameId}, {"round", 1}}));
        QTRY_VERIFY(!host.channel.chatError().isEmpty()); QVERIFY(host.channel.games().isEmpty());
        QVERIFY(host.channel.openPrivateChat(id, guest.channel.ownId()));
        QTRY_VERIFY(host.channel.chatReady()); QVERIFY(host.channel.privateChat());
        QVERIFY(!host.channel.canStartGame());
        QVERIFY(!host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
    }

    void gameParticipationIsExclusiveAcrossHosts() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp()); QVERIFY(guest.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(host.channel.chatReady()); QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto game = lastGame(guest.channel);
        QVERIFY(guest.channel.openChat(guest.channel.ownId(), "127.0.0.1", guest.channel.port()));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(guest.channel.gameAction("join", {{"id", game.value("id")}, {"round", 1}}, host.channel.ownId()));
        QVERIFY(!guest.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.currentGame().value("id"), game.value("id"));
        QVERIFY(!guest.channel.canStartGame());
        QVERIFY(!guest.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        // Actions still address the game after the displayed chat changes.
        QVERIFY(guest.channel.gameAction("leave", {{"id", game.value("id")}, {"round", 1}}, host.channel.ownId()));
        QTRY_COMPARE(guest.channel.currentGame().value("phase").toString(), QString("finished"));
        QVERIFY(guest.joinAndWait(guest.channel));
        QTRY_VERIFY(guest.channel.canStartGame());
        QVERIFY(guest.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.currentGame().value("hostId").toString(), guest.channel.ownId());
    }

    void gameModerationEndsMatch_data() {
        QTest::addColumn<bool>("ban");
        QTest::newRow("kick") << false;
        QTest::newRow("ban") << true;
    }
    void gameModerationEndsMatch() {
        QFETCH(bool, ban);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        for (auto* d : {&host, &guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(), true));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(d->channel.chatReady());
        }
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = lastGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(lastGame(host.channel).value("players").toList().size(), 2);
        QVERIFY(ban ? host.channel.setBlocked(guest.channel.ownId(), true) : host.channel.kick(guest.channel.ownId()));
        QTRY_COMPARE(lastGame(host.channel).value("phase").toString(), QString("finished"));
        QVERIFY(host.channel.canStartGame());
    }

    void gameSetupStartsImmediatelyAndLeaveForfeits() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        for (auto* d : {&host, &guest}) {
            QVERIFY(host.channel.decide(d->channel.ownId(), true));
            QVERIFY(d->join(host.channel));
            QTRY_VERIFY(d->channel.chatReady());
        }
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = lastGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(lastGame(host.channel).value("players").toList().size(), 2);
        QVERIFY(!host.channel.gameAction("ready", {{"id", id}, {"round", 1}}));
        QCOMPARE(lastGame(host.channel).value("phase").toString(), QString("preparing"));
        QVERIFY(host.channel.gameAction("setup", {{"id", id}, {"round", 1}, {"core", 35}, {"trap", 36}}));
        QVERIFY(guest.channel.gameAction("setup", {{"id", id}, {"round", 1}, {"core", 0}, {"trap", 1}}));
        QTRY_COMPARE(lastGame(host.channel).value("phase").toString(), QString("playing"));
        QVERIFY(guest.channel.gameAction("leave", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(lastGame(host.channel).value("phase").toString(), QString("finished"));
        QCOMPARE(lastGame(host.channel).value("reason").toString(), QString("left"));
    }

    void voiceGameKeepsChoicesPrivateAndHistoryUnchanged() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), guest(dir.filePath("guest"), "Guest"), observer(dir.filePath("observer"), "Observer");
        QVERIFY(host.listenWithUdp());
        for (auto* device : {&host, &guest, &observer}) {
            QVERIFY(host.channel.decide(device->channel.ownId(), true));
            QVERIFY(device == &observer ? device->channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()) : device->join(host.channel));
            QTRY_VERIFY(device->channel.chatReady());
            QCOMPARE(device->channel.joined(), device != &observer);
        }
        const auto current = [](const Device& d) { return lastGame(d.channel); };
        const auto act = [&](Device& d, const QString& action) {
            const auto state = current(d);
            return d.channel.gameAction(action, {{"id", state.value("id", QString{})}, {"round", state.value("round", 0)}});
        };
        QVERIFY(host.channel.canStartGame()); QVERIFY(guest.channel.canStartGame());
        QVERIFY(!act(observer, "start"));
        QVERIFY(act(host, "start")); QVERIFY(!act(host, "start")); // Reserve the pending game before another click.
        QTRY_COMPARE(guest.channel.games().size(), 1);
        QVERIFY(observer.channel.games().isEmpty());
        QTRY_COMPARE(current(host).value("phase").toString(), QString("waiting"));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        QVERIFY(act(guest, "join"));
        QTRY_COMPARE(current(host).value("players").toList().size(), 2);
        QVERIFY(!act(observer, "join"));
        QVERIFY(observer.channel.games().isEmpty());
        QVERIFY(host.channel.gameAction("setup", {{"id", current(host).value("id")}, {"round", 1}, {"core", 35}, {"trap", 36}}));
        QVERIFY(guest.channel.gameAction("setup", {{"id", current(guest).value("id")}, {"round", 1}, {"core", 0}, {"trap", 1}}));
        QTRY_VERIFY(current(host).value("setup").toBool()); QTRY_VERIFY(current(guest).value("setup").toBool());
        QVERIFY(observer.channel.games().isEmpty());
        QCOMPARE(current(guest).value("board").toList()[35].toMap().value("kind").toString(), QString("hidden"));
        QCOMPARE(current(host).value("board").toList()[0].toMap().value("kind").toString(), QString("hidden"));
        QTRY_COMPARE(current(host).value("phase").toString(), QString("playing"));
        QTRY_COMPARE(current(guest).value("phase").toString(), QString("playing"));
        auto& mover = current(host).value("turn").toString() == host.channel.ownId() ? host : guest;
        const int from = &mover == &host ? 28 : 7;
        const int to = &mover == &host ? 21 : 14;
        QVERIFY(mover.channel.gameAction("move", {{"id", current(mover).value("id")}, {"round", 1}, {"from", from}, {"to", to}}));
        QTRY_COMPARE(current(host).value("round").toInt(), 2);
        QTRY_COMPARE(current(guest).value("round").toInt(), 2);
        QCOMPARE(current(&mover == &host ? guest : host).value("board").toList()[to].toMap().value("kind").toString(), QString("hidden"));
        QVERIFY(mover.channel.gameAction("move", {{"id", current(mover).value("id")}, {"round", 1}, {"from", to}, {"to", from}}));
        QTRY_VERIFY(!mover.channel.chatError().isEmpty());
        QCOMPARE(current(host).value("round").toInt(), 2);
        auto& responder = &mover == &host ? guest : host;
        const int responseFrom = &mover == &host ? 7 : 28, responseTo = &mover == &host ? 14 : 21;
        const auto move = [&](Device& d, int source, int target) {
            return d.channel.gameAction("move", {{"id", current(d).value("id")}, {"round", current(d).value("round")},
                {"from", source}, {"to", target}});
        };
        const auto choose = [&](Device& d, const QString& element) {
            return d.channel.gameAction("choose", {{"id", current(d).value("id")}, {"round", current(d).value("round")}, {"choice", element}});
        };
        QVERIFY(move(responder, responseFrom, responseTo));
        QTRY_COMPARE(current(mover).value("round").toInt(), 3);
        QVERIFY(move(mover, to, responseTo));
        QTRY_COMPARE(current(host).value("phase").toString(), QString("duel"));
        QTRY_COMPARE(current(mover).value("phase").toString(), QString("duel"));
        QTRY_COMPARE(current(responder).value("phase").toString(), QString("duel"));
        QVERIFY(choose(mover, "fire"));
        QTRY_COMPARE(current(mover).value("choice").toString(), QString("fire"));
        QVERIFY(current(responder).value("choice").toString().isEmpty());
        QCOMPARE(current(host).value("board").toList()[to].toMap().value("kind").toString(), QString("neutral"));
        QVERIFY(choose(responder, "fire"));
        QTRY_COMPARE(current(mover).value("round").toInt(), 4);
        QTRY_COMPARE(current(responder).value("round").toInt(), 4);
        QTRY_COMPARE(current(host).value("lastBattle").toMap().value("effect").toString(), QString("tie"));
        QVERIFY(choose(mover, "water"));
        QTRY_COMPARE(current(mover).value("choice").toString(), QString("water"));
        QVERIFY(current(responder).value("choice").toString().isEmpty());
        QVERIFY(choose(responder, "fire"));
        QTRY_COMPARE(current(host).value("round").toInt(), 5);
        QCOMPARE(current(host).value("lastBattle").toMap().value("effect").toString(), QString("extinguish"));
        QCOMPARE(current(host).value("board").toList()[responseTo].toMap().value("kind").toString(), QString("water"));
        QTRY_COMPARE(current(guest).value("round").toInt(), 5);
        QVERIFY(act(guest, "leave"));
        QTRY_COMPARE(current(host).value("phase").toString(), QString("finished"));
        QTRY_VERIFY(host.channel.canStartGame());
        QVERIFY(host.channel.messages().isEmpty()); QVERIFY(guest.channel.messages().isEmpty());
        QVERIFY(host.channel.hostHistory().value("records").toArray().isEmpty());
        QVERIFY(guest.channel.sendChat("Still here"));
        QTRY_COMPARE(observer.channel.messages().size(), 1);
        QVERIFY(host.channel.joined()); QVERIFY(guest.channel.joined()); QVERIFY(!observer.channel.joined());
    }

    void externalVoiceJoinDefersUntilConfirmationButNativeBrowseDoesNot() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest"),
            other(dir.filePath("other"), "Native browser target");
        QVERIFY(host.listenWithUdp()); QVERIFY(other.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(other.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(host.channel.chatReady());
        QVERIFY(guest.join(host.channel)); QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = firstGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(guest.channel.currentGame().value("players").toList().size(), 2);
        QSignalSpy confirmation(&guest.channel, &LocalChannel::externalJoinConfirmationRequested);
        QVERIFY(guest.channel.openAddress("127.0.0.1:" + QString::number(other.channel.port())));
        QTRY_COMPARE(guest.channel.chatHostId(), other.channel.ownId());
        QTRY_VERIFY(guest.channel.chatReady());
        QCOMPARE(confirmation.size(), 0);
        const auto before = guest.channel.currentGame();
        QVERIFY(guest.channel.addTeamSpeak("127.0.0.1:1", "temporary input"));
        QCOMPARE(confirmation.size(), 1);
        QCOMPARE(guest.channel.currentGame(), before);
        QCOMPARE(guest.channel.joinedHostId(), host.channel.ownId());
        QVERIFY(guest.channel.addTeamSpeak("127.0.0.1:1"));
        QCOMPARE(confirmation.size(), 1);
        QVERIFY(guest.channel.confirmExternalJoin(false));
        QVERIFY(!guest.channel.confirmExternalJoin(true));
        QCOMPARE(guest.channel.currentGame(), before);
        QCOMPARE(guest.channel.joinedHostId(), host.channel.ownId());
        QVERIFY(guest.channel.addTeamSpeak("127.0.0.1:1"));
        QCOMPARE(confirmation.size(), 2);
        QVERIFY(guest.channel.leave());
        QVERIFY(!guest.channel.confirmExternalJoin(true));
        QTRY_COMPARE(host.channel.currentGame().value("winner").toString(), host.channel.ownId());
    }

    void voiceDepartureForfeitsWithoutDisclosure_data() {
        QTest::addColumn<QString>("mode");
        for (const auto* mode : {"leave", "switch", "disconnect"}) QTest::newRow(mode) << QString(mode);
    }
    void voiceDepartureForfeitsWithoutDisclosure() {
        QFETCH(QString, mode);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest"),
            other(dir.filePath("other"), "Other host");
        QVERIFY(host.listenWithUdp()); QVERIFY(other.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(other.channel.decide(guest.channel.ownId(), true));
        QVERIFY(host.join(host.channel)); QTRY_VERIFY(host.channel.chatReady());
        DelayedLink link(host.channel.port());
        link.videoOnly = true; // Track the primary TLS stream for explicit disconnection.
        QVERIFY(guest.channel.join(host.channel.ownId(), "127.0.0.1", mode == "disconnect" ? link.port() : host.channel.port()));
        QVERIFY(waitForVoiceJoin(guest.channel, host.channel.ownId()));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(host.channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = firstGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(host.channel.currentGame().value("players").toList().size(), 2);
        QTRY_COMPARE(guest.channel.currentGame().value("players").toList().size(), 2);
        if (mode == "leave") QVERIFY(guest.channel.leave());
        else if (mode == "switch") QVERIFY(guest.join(other.channel));
        else QVERIFY(link.disconnectPrimary());
        QTRY_COMPARE(host.channel.currentGame().value("phase").toString(), QString("finished"));
        QCOMPARE(host.channel.currentGame().value("winner").toString(), host.channel.ownId());
        QTRY_COMPARE(guest.channel.currentGame().value("phase").toString(), mode == "disconnect" ? QString("cancelled") : QString("finished"));
        if (mode == "leave") {
            QVERIFY(!guest.channel.joined());
            QVERIFY(!guest.channel.canStartGame());
            QVERIFY(!guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        }
        QVERIFY(host.channel.canStartGame());
    }

    void gameEntryDuringAnotherGuestsDeparture_data() {
        QTest::addColumn<bool>("invited");
        QTest::addColumn<bool>("leave");
        QTest::newRow("start") << false << false;
        QTest::newRow("join") << true << false;
        QTest::newRow("leave-before-delivery") << false << true;
    }

    void gameEntryDuringAnotherGuestsDeparture() {
        QFETCH(bool, invited);
        QFETCH(bool, leave);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest"),
            departing(dir.filePath("departing"), "Departing");
        QVERIFY(host.listenWithUdp());
        const auto room = host.channel.ownId();
        for (auto* device : {&guest, &departing}) QVERIFY(host.channel.decide(device->channel.ownId(), true));
        QVERIFY(host.joinAndWait(host.channel));
        DelayedLink link(host.channel.port());
        QVERIFY(guest.channel.join(room, QHostAddress(QHostAddress::LocalHost).toString(), link.port()));
        QVERIFY(departing.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.participants().size(), 3);
        QTRY_VERIFY(guest.channel.canStartGame() && host.channel.canStartGame());
        QVariantMap selection{{"id", ""}, {"round", 0}};
        if (invited) {
            QVERIFY(host.channel.gameAction("start", selection));
            QTRY_COMPARE(guest.channel.games().size(), 1);
            const auto invite = firstGame(guest.channel);
            selection = {{"id", invite["id"]}, {"round", invite["round"]}};
        }
        // Keep the command in flight while the room's membership changes.
        link.holdUpstream = true;
        QVERIFY(guest.channel.gameAction(invited ? "join" : "start", selection));
        QVERIFY(!guest.channel.canStartGame());
        if (leave) QVERIFY(guest.channel.leave());
        QVERIFY(departing.channel.closeChat(room));
        QTRY_COMPARE(host.channel.hostClients().size(), 2);
        link.releaseHeld();
        if (leave) {
            QTRY_COMPARE(host.channel.participants().size(), 1);
            QVERIFY(host.channel.games().isEmpty());
            return;
        }
        QTRY_COMPARE(guest.channel.currentGame()["phase"].toString(), invited ? "preparing" : "waiting");
        QTRY_COMPARE(host.channel.games().size(), 1);
        QTRY_COMPARE(firstGame(host.channel)["players"].toList().size(), invited ? 2 : 1);
        QCOMPARE(firstGame(host.channel)["id"], guest.channel.currentGame()["id"]);
        QVERIFY(guest.channel.chatError().isEmpty());
    }

    void gameDisconnectForfeitsAndRestartHasNoStoredGame() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Owner", identity);
        Device guest(dir.filePath("guest"), "Guest"), late(dir.filePath("late"), "Late reader");
        QVERIFY(host->listenWithUdp());
        for (auto* device : {host.get(), &guest, &late}) QVERIFY(host->channel.decide(device->channel.ownId(), true));
        for (auto* device : {host.get(), &guest}) {
            QVERIFY(device->join(host->channel));
            QTRY_VERIFY(device->channel.chatReady());
        }
        QVERIFY(host->channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(guest.channel.games().size(), 1);
        const auto id = lastGame(guest.channel).value("id");
        QVERIFY(guest.channel.gameAction("join", {{"id", id}, {"round", 1}}));
        QTRY_COMPARE(lastGame(host->channel).value("players").toList().size(), 2);
        QVERIFY(late.channel.openChat(host->channel.ownId(), "127.0.0.1", host->channel.port()));
        QTRY_VERIFY(late.channel.chatReady());
        QVERIFY(late.channel.games().isEmpty());
        QVERIFY(guest.channel.closeChat(host->channel.ownId()));
        QCOMPARE(guest.channel.currentGame().value("phase").toString(), QString("cancelled"));
        QTRY_COMPARE(host->channel.currentGame().value("phase").toString(), QString("finished"));
        QCOMPARE(host->channel.currentGame().value("winner").toString(), host->channel.ownId());
        const auto departure = host->channel.currentGame().value("reason").toString();
        QVERIFY(departure == "left" || departure == "disconnected");
        QTRY_VERIFY(host->channel.canStartGame());
        QVERIFY(host->channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(host->channel.currentGame().value("phase").toString(), QString("waiting"));
        QCOMPARE(host->channel.games().size(), 1);
        QVERIFY(host->channel.stopHost());
        QTRY_COMPARE(host->channel.currentGame().value("phase").toString(), QString("cancelled"));
        QVERIFY(host->channel.closeChat(host->channel.ownId()));
        QVERIFY(host->listenWithUdp());
        QVERIFY(host->join(host->channel));
        QTRY_VERIFY(host->channel.canStartGame());
        QVERIFY(host->channel.gameAction("start", {{"id", ""}, {"round", 0}}));
        QTRY_COMPARE(host->channel.currentGame().value("phase").toString(), QString("waiting"));
        QVERIFY(host->channel.stopHost());
        host.reset();
        host = std::make_unique<Device>(dir.filePath("host"), "Owner", identity);
        QVERIFY(host->listenWithUdp());
        QVERIFY(host->join(host->channel));
        QTRY_VERIFY(host->channel.canStartGame());
        QVERIFY(host->channel.games().isEmpty());
        QVERIFY(host->channel.hostHistory().value("records").toArray().isEmpty());
    }

#if QT_CONFIG(process)
    void capacityProcessesStopCleanly_data() {
        QTest::addColumn<QString>("mode");
        QTest::addColumn<bool>("closeInput");
        QTest::newRow("host-command") << QString("--capacity-host") << false;
        QTest::newRow("host-eof") << QString("--capacity-host") << true;
        QTest::newRow("receivers-command") << QString("--capacity-receivers") << false;
        QTest::newRow("receivers-eof") << QString("--capacity-receivers") << true;
    }
    void capacityProcessesStopCleanly() {
        QFETCH(QString, mode);
        QFETCH(bool, closeInput);
        QTemporaryDir dir;
        QProcess child;
        QByteArray readiness;
        connect(&child, &QProcess::readyReadStandardOutput, &child,
            [&] { readiness += child.readAllStandardOutput(); });
        const auto cleanup = qScopeGuard([&] {
            if (child.state() != QProcess::NotRunning) { child.kill(); child.waitForFinished(5000); }
        });
        QStringList arguments{mode, mode == "--capacity-host" ? dir.filePath("host") : dir.path()};
        if (mode == "--capacity-receivers") arguments.append({"2", "1"});
        child.start(QCoreApplication::applicationFilePath(), arguments);
        QVERIFY(child.waitForStarted(5000));
        QVERIFY(waitForEvents(&child, &QProcess::readyReadStandardOutput,
            [&] { return readiness.contains('\n'); }, 10000));
        if (closeInput) child.closeWriteChannel();
        else {
            const QByteArray stop = "{\"operation\":\"stop\"}\n";
            QCOMPARE(child.write(stop), stop.size());
        }
        QVERIFY(waitForEvents(&child, &QProcess::stateChanged,
            [&] { return child.state() == QProcess::NotRunning; }));
        QCOMPARE(child.exitStatus(), QProcess::NormalExit);
        QCOMPARE(child.exitCode(), 0);
    }
    void completedSignalSurvivesNestedEventProcessing() {
        QObject source;
        QTimer::singleShot(0, &source, [&] {
            source.setObjectName("ready");
            // A later UI callback can pump events before the outer wait returns.
            QEventLoop nested;
            QTimer::singleShot(50, &nested, &QEventLoop::quit);
            nested.exec();
        });
        QVERIFY(waitForEvents(&source, &QObject::objectNameChanged,
            [&] { return source.objectName() == "ready"; }, 20));
    }
    void failedTestStillDrainsCleanupEvents() {
        if (qEnvironmentVariableIsSet("SQUAD_TEST_CLEANUP_FAILURE")) {
            const auto cleanup = qScopeGuard([] {
                QTimer signal;
                signal.setSingleShot(true);
                signal.start(0);
                const bool signalled = waitForEvents(&signal, &QTimer::timeout,
                    [&] { return !signal.isActive(); });
                bool completed = false;
                QTimer::singleShot(0, &signal, [&] { completed = true; });
                const bool polled = waitForEvents([&] { return completed; });
                // Verify cleanup event delivery, not an exact wall-clock boundary.
                completed = false;
                QTimer::singleShot(0, &signal, [&] { completed = true; });
                const bool expired = !waitForEvents([] { return false; }, 10)
                    && completed;
                qInfo("cleanup signalled=%d polled=%d expired=%d", signalled, polled, expired);
            });
            QFAIL("Intentional failure before asynchronous cleanup");
        }
        QProcess child;
        auto environment = QProcessEnvironment::systemEnvironment();
        environment.insert("SQUAD_TEST_CLEANUP_FAILURE", "1");
        child.setProcessEnvironment(environment);
        child.setProcessChannelMode(QProcess::MergedChannels);
        child.start(QCoreApplication::applicationFilePath(), {"failedTestStillDrainsCleanupEvents"});
        const auto stop = qScopeGuard([&] {
            if (child.state() != QProcess::NotRunning) { child.kill(); child.waitForFinished(5000); }
        });
        QVERIFY(child.waitForFinished(15000));
        const auto output = child.readAll();
        QCOMPARE(child.exitStatus(), QProcess::NormalExit);
        QCOMPARE(child.exitCode(), 1);
        QVERIFY2(output.contains("Intentional failure before asynchronous cleanup"), output.constData());
        QVERIFY2(output.contains("cleanup signalled=1 polled=1 expired=1"), output.constData());
    }
#endif
#if defined(Q_OS_IOS)
    void simulatorIdentitySurvivesReload() {
        const auto slot = "simulator-contract-" + QUuid::createUuid().toString(QUuid::WithoutBraces);
        const auto cleanup = qScopeGuard([&] {
            QKeychain::DeletePasswordJob job("SquadSpeak");
            job.setAutoDelete(false); job.setKey(slot); job.setInsecureFallback(false);
            QSignalSpy finished(&job, &QKeychain::Job::finished); job.start();
            QTRY_VERIFY_WITH_TIMEOUT(finished.count() > 0, 5000);
            QVERIFY(job.error() == QKeychain::NoError || job.error() == QKeychain::EntryNotFound);
        });
        QString previous;
        for (int attempt = 0; attempt < 2; ++attempt) {
            QObject context;
            bool completed = false;
            QString id, error;
            QVERIFY(TlsIdentity::load(slot, &context, [&](std::optional<TlsIdentity> identity, QString diagnostic) {
                if (identity) id = identity->id();
                error = diagnostic; completed = true;
            }));
            QTRY_VERIFY_WITH_TIMEOUT(completed, 10000);
            QVERIFY2(error.isEmpty(), qPrintable(error));
            QCOMPARE(id.size(), 64);
            if (attempt) QCOMPARE(id, previous);
            previous = id;
        }
    }
#endif
    void permissionStoreRetainsLargeApprovalLists() {
        QTemporaryDir dir;
        const auto path = dir.filePath("host");
        { Device initial(path, "Host"); QVERIFY(initial.channel.setChannelName("Large host")); }
        QFile store(path + ".channel"); QVERIFY(store.open(QIODevice::ReadOnly));
        auto object = QJsonDocument::fromJson(store.readAll()).object(); store.close();
        QJsonArray approved;
        for (int i = 1; i <= 20000; ++i) approved.append(QString::number(i, 16).rightJustified(64, '0'));
        object.insert("approved", approved);
        QVERIFY(store.open(QIODevice::WriteOnly | QIODevice::Truncate));
        const auto bytes = QJsonDocument(object).toJson(QJsonDocument::Compact);
        QVERIFY(bytes.size() > 1024 * 1024); QCOMPARE(store.write(bytes), bytes.size()); store.close();
        try {
            Device loaded(path, "Host");
            QVERIFY(loaded.channel.setChannelName("Renamed large host"));
        } catch (const std::exception& error) { QFAIL(error.what()); }
        QVERIFY(store.open(QIODevice::ReadOnly));
        const auto saved = QJsonDocument::fromJson(store.readAll()).object();
        QCOMPARE(saved.value("approved").toArray().size(), approved.size());
        QCOMPARE(saved.value("channelName").toString(), QString("Renamed large host"));
        store.close();
        QVERIFY(store.open(QIODevice::WriteOnly | QIODevice::Append));
        const QByteArray padding(16 * 1024 * 1024 + 1 - store.size(), ' ');
        QCOMPARE(store.write(padding), padding.size()); store.close();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, Device(path, "Host"));
    }

    void privateContactsRecoverAfterAdmissionStorageFailure() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"),
            a(dir.filePath("a"), "Alice"), b(dir.filePath("b"), "Bea");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) QVERIFY(host.channel.decide(client->channel.ownId(), true));
        const auto store = dir.filePath("host.channel");
        QVERIFY(QFile::rename(store, store + ".saved"));
        QVERIFY(QDir().mkdir(store));
        QVERIFY(a.joinAndWait(host.channel));
        QTRY_VERIFY(host.channel.status().contains("could not be saved"));
        QVERIFY(a.session.setUserName("Alice updated"));
        QTRY_VERIFY(([&] { const auto participants = host.channel.hostParticipants(); return std::any_of(participants.cbegin(), participants.cend(),
            [](const QVariant& value) { return value.toMap().value("name") == "Alice updated"; }); }()));
        QVERIFY(QDir().rmdir(store));
        QVERIFY(QFile::rename(store + ".saved", store));
        bool disconnected = false;
        QObject observation;
        connect(&a.channel, &LocalChannel::stateChanged, &observation, [&] { disconnected |= !a.channel.joined(); });
        QVERIFY(b.joinAndWait(host.channel));
        QTRY_VERIFY(b.channel.canPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(b.channel.sendChat("Storage recovered"));
        QTRY_COMPARE(a.channel.messages().size(), 1);
        QCOMPARE(a.channel.messages().first().toMap().value("text").toString(), QString("Storage recovered"));
        QVERIFY(!disconnected);
        // Loading the persisted permission file also checks reciprocal contact integrity.
        Device restored(dir.filePath("host"), "Host", TlsIdentity::create());
        QVERIFY(restored.channel.ready());
    }

    void privateChatPersistenceFailureAndPagingRecover() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), clock),
            a(dir.filePath("a"), "Alice", TlsIdentity::create(), clock), b(dir.filePath("b"), "Bea", TlsIdentity::create(), clock);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) {
            QVERIFY(host.channel.decide(client->channel.ownId(), true)); QVERIFY(client->join(host.channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        const auto conversation = a.channel.chatHostId();
        QVERIFY(a.channel.sendChat("First receipt")); QTRY_VERIFY(!a.channel.chatPending());
        QTRY_COMPARE(b.channel.messages().size(), 1);
        const auto connection = QUuid::createUuid().toString();
        {
            auto locked = QSqlDatabase::addDatabase("QSQLITE", connection);
            locked.setDatabaseName(dir.filePath("host.channel.private/") + conversation + ".sqlite");
            QVERIFY(locked.open());
            QSqlQuery query(locked); QVERIFY(query.exec("BEGIN IMMEDIATE"));
            QSignalSpy sent(&a.channel, &LocalChannel::chatSent);
            QVERIFY(a.channel.sendChat("Retry after storage failure"));
            QTRY_VERIFY(!a.channel.chatPending());
            QVERIFY(!a.channel.chatError().isEmpty()); QCOMPARE(sent.size(), 0);
            QCOMPARE(b.channel.messages().size(), 1);
            QVERIFY(query.exec("ROLLBACK")); locked.close();
        }
        QSqlDatabase::removeDatabase(connection);
        QVERIFY(a.channel.sendChat("Retry after storage failure")); QTRY_VERIFY(!a.channel.chatPending());
        QTRY_COMPARE(b.channel.messages().size(), 2);
        for (int i = 2; i < 45; ++i) {
            if (i % 8 == 0) now += 10000;
            QVERIFY(a.channel.sendChat(QString("Message %1").arg(i)));
            QTRY_VERIFY(!a.channel.chatPending());
            QVERIFY2(a.channel.chatError().isEmpty(), qPrintable(a.channel.chatError()));
        }
        QTRY_COMPARE(b.channel.messages().size(), 45);
        QVERIFY(b.channel.openSavedChat(host.channel.ownId()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QTRY_VERIFY(!b.channel.historyLoading());
        QVERIFY(b.channel.messages().size() > 0 && b.channel.messages().size() <= ChatHistory::maximumPageMessages);
        QVERIFY(b.channel.hasOlderMessages());
        while (b.channel.hasOlderMessages()) {
            const auto loaded = b.channel.messages().size();
            QVERIFY(b.channel.loadOlderMessages()); QTRY_VERIFY(!b.channel.historyLoading());
            QVERIFY(b.channel.messages().size() > loaded && b.channel.messages().size() <= 45);
        }
        QCOMPARE(b.channel.messages().size(), 45); QVERIFY(!b.channel.hasOlderMessages());
        QCOMPARE(b.channel.messages().first().toMap().value("text").toString(), QString("First receipt"));
        QVERIFY(a.session.setUserName("Alice renamed"));
        QTRY_COMPARE(b.channel.privateChats().first().toMap().value("name").toString(), QString("Alice renamed"));
        QVERIFY(b.channel.refreshChat()); QTRY_VERIFY(!b.channel.historyLoading());
        QCOMPARE(b.channel.messages().last().toMap().value("name").toString(), QString("Alice renamed"));
    }

    void privateReceiptSurvivesPermissionStoreFailureAndRestart() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        Device a(dir.filePath("a"), "Alice"), b(dir.filePath("b"), "Bea");
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) {
            QVERIFY(host->channel.decide(client->channel.ownId(), true)); QVERIFY(client->join(host->channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(identity.id(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(identity.id(), b.channel.ownId()));
        b.channel.leave();
        const auto store = dir.filePath("host.channel");
        QVERIFY(QFile::rename(store, store + ".saved")); QVERIFY(QDir().mkdir(store));
        QSignalSpy sent(&a.channel, &LocalChannel::chatSent);
        QVERIFY(a.channel.sendChat("Durable offline message"));
        QTRY_VERIFY(!a.channel.chatPending());
        QCOMPARE(sent.size(), 1);
        QVERIFY2(a.channel.chatError().isEmpty(), qPrintable(a.channel.chatError()));
        QVERIFY(QDir().rmdir(store)); QVERIFY(QFile::rename(store + ".saved", store));
        a.channel.leave(); host.reset();
        host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost)); QVERIFY(b.join(host->channel));
        QTRY_VERIFY(b.channel.chatReady());
        QTRY_VERIFY(b.channel.privateChats().size() == 1 && b.channel.privateChats().first().toMap().value("hasMessages").toBool());
        QVERIFY(b.channel.openPrivateChat(identity.id(), a.channel.ownId()));
        QTRY_COMPARE(b.channel.messages().size(), 1);
        QCOMPARE(b.channel.messages().first().toMap().value("text").toString(), QString("Durable offline message"));
    }

    void privateContactReadFailureDoesNotHideExistingConversation() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), a(dir.filePath("a"), "Alice"), b(dir.filePath("b"), "Bea");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) {
            QVERIFY(host.channel.decide(client->channel.ownId(), true)); QVERIFY(client->join(host.channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.sendChat("Keep this conversation visible")); QTRY_VERIFY(!a.channel.chatPending());
        QTRY_VERIFY(b.channel.privateChats().first().toMap().value("hasMessages").toBool());
        const auto connection = QUuid::createUuid().toString();
        {
            auto locked = QSqlDatabase::addDatabase("QSQLITE", connection);
            locked.setDatabaseName(dir.filePath("host.channel.private/") + a.channel.chatHostId() + ".sqlite");
            QVERIFY(locked.open()); QSqlQuery query(locked); QVERIFY(query.exec("BEGIN EXCLUSIVE"));
            QElapsedTimer responsiveness; responsiveness.start();
            QVERIFY(a.session.setUserName("Alice during storage failure"));
            QTRY_VERIFY_WITH_TIMEOUT(!host.channel.chatError().isEmpty(), 10000);
            qInfo() << "Locked private storage response:" << responsiveness.elapsed() << "ms";
            QVERIFY2(responsiveness.elapsed() < 750, "A database lock must not stall the channel event loop.");
            QVERIFY(b.channel.privateChats().first().toMap().value("hasMessages").toBool());
            QVERIFY(b.channel.joined());
            QVERIFY(query.exec("ROLLBACK")); locked.close();
        }
        QSqlDatabase::removeDatabase(connection);
        QVERIFY(a.session.setUserName("Alice after recovery"));
        QTRY_COMPARE(b.channel.privateChats().first().toMap().value("name").toString(), QString("Alice after recovery"));
        QVERIFY(b.channel.privateChats().first().toMap().value("hasMessages").toBool());
    }

    void privateExpiryContinuesAfterRestartWithoutReaders() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
        Device a(dir.filePath("a"), "Alice", TlsIdentity::create(), clock), b(dir.filePath("b"), "Bea", TlsIdentity::create(), clock);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) {
            QVERIFY(host->channel.decide(client->channel.ownId(), true)); QVERIFY(client->join(host->channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(identity.id(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(identity.id(), b.channel.ownId()));
        const auto conversation = a.channel.chatHostId();
        for (int i = 0; i < 530; ++i) {
            if (i % 8 == 0) now += 10000;
            QVERIFY(a.channel.sendChat(QString::number(i)));
            QVERIFY(waitForEvents(&a.channel, &LocalChannel::chatChanged, [&] { return !a.channel.chatPending(); }));
            QVERIFY2(a.channel.chatError().isEmpty(), qPrintable(a.channel.chatError()));
        }
        a.channel.leave(); b.channel.leave();
        const auto connection = QUuid::createUuid().toString();
        {
            auto disk = QSqlDatabase::addDatabase("QSQLITE", connection);
            disk.setDatabaseName(dir.filePath("host.channel.private/") + conversation + ".sqlite");
            QVERIFY(disk.open());
            const auto remaining = [&] {
                QSqlQuery query(disk);
                return query.exec("SELECT COUNT(*) FROM messages") && query.next() ? query.value(0).toInt() : -1;
            };
            QCOMPARE(remaining(), 530);
            now += ChatHistory::lifetime + 1;
            QTRY_VERIFY(remaining() < 530);
            QVERIFY(remaining() > 0);
            host.reset();
            host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
            QVERIFY(host->channel.listen(QHostAddress::LocalHost));
            QTRY_COMPARE_WITH_TIMEOUT(remaining(), 0, 10000);
            disk.close();
        }
        QSqlDatabase::removeDatabase(connection);
    }

    void contactExpiryPreservesPrivateReceiptsAfterInterruptedMetadataSave() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
        Device a(dir.filePath("a"), "Alice", TlsIdentity::create(), clock), b(dir.filePath("b"), "Bea", TlsIdentity::create(), clock);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&a, &b}) {
            QVERIFY(host->channel.decide(client->channel.ownId(), true)); QVERIFY(client->join(host->channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(identity.id(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(identity.id(), b.channel.ownId()));
        const auto conversation = a.channel.chatHostId();
        QVERIFY(a.channel.sendChat("Unexpired receipt")); QTRY_VERIFY(!a.channel.chatPending());
        QVERIFY(a.channel.chatError().isEmpty());
        a.channel.leave(); b.channel.leave(); host.reset();
        // A crash can leave the permission file at its older committed revision.
        QFile store(dir.filePath("host.channel")); QVERIFY(store.open(QIODevice::ReadOnly));
        auto saved = QJsonDocument::fromJson(store.readAll()).object(); store.close();
        auto security = saved.value("security").toObject();
        auto states = security.value("privateStates").toObject();
        states.insert(conversation, QJsonObject{{"expires", 0}}); security.insert("privateStates", states);
        auto seen = security.value("lastSeen").toObject();
        seen.insert(conversation, now - 365LL * 86400000); security.insert("lastSeen", seen);
        saved.insert("security", security);
        QVERIFY(store.open(QIODevice::WriteOnly | QIODevice::Truncate));
        const auto bytes = QJsonDocument(saved).toJson(); QCOMPARE(store.write(bytes), bytes.size()); store.close();
        host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        const auto path = dir.filePath("host.channel.private/") + conversation;
        QVERIFY(QFile::exists(path + ".sqlite"));
        ChatHistory history(path, identity, now);
        QCOMPARE(history.page().value("records").toArray().size(), 1);
    }

    void privateChatRejectsMalformedPeerContentWithoutLosingVoice_data() {
        QTest::addColumn<bool>("badCiphertext");
        QTest::newRow("invalid-pixels") << false;
        QTest::newRow("invalid-ciphertext") << true;
    }
    void privateChatRejectsMalformedPeerContentWithoutLosingVoice() {
        QFETCH(bool, badCiphertext);
        QTemporaryDir dir;
        const auto sender = TlsIdentity::create(), receiver = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host"), b(dir.filePath("b"), "Bea", receiver);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(sender.id(), true));
        QVERIFY(host.channel.decide(receiver.id(), true));
        QVERIFY(b.join(host.channel));
        QTRY_VERIFY(b.channel.chatReady());
        QSslSocket socket; socket.setSslConfiguration(sender.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket, [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray incoming; QList<QJsonObject> responses;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            incoming += socket.readAll();
            while (incoming.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(incoming.constData());
                if (incoming.size() < size + 4) break;
                responses.append(QJsonDocument::fromJson(incoming.mid(4, size)).object());
                incoming.remove(0, size + 4);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        socket.write(wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Sender"}, {"available", true},
            {"muted", true}, {"capabilities", QJsonArray{"private-chat"}}}));
        QTRY_VERIFY(b.channel.canPrivateChat(host.channel.ownId(), sender.id()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), sender.id()));
        QTRY_VERIFY(!b.channel.historyLoading());
        const auto id = b.channel.chatHostId();
        const auto send = [&](QJsonObject payload) {
            payload.insert("peer", receiver.id()); payload.insert("conversation", id);
            socket.write(wireFrame({{"type", "privateChat"}, {"payload", payload}}));
        };
        const auto hashOf = [](const QByteArray& bytes) { return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex()); };
        QImage image(2, 2, QImage::Format_ARGB32); image.fill(Qt::red);
        QByteArray source; QBuffer buffer(&source); QVERIFY(buffer.open(QIODevice::WriteOnly)); QVERIFY(image.save(&buffer, "PNG"));
        auto png = ChatContent::sanitizeImage(source);
        // Keep the allowed chunk structure but invalidate the compressed pixels.
        const auto dataOffset = png.indexOf("IDAT") + 4;
        QVERIFY(dataOffset > 4); if (!badCiphertext) png[dataOffset] = char(png[dataOffset] ^ 0x7f);
        QCOMPARE(ChatContent::sanitizedImageSize(png), image.size());
        const auto request = QUuid::createUuid().toString(QUuid::WithoutBraces);
        const auto binding = ("SquadSpeak/private/v1/" + host.channel.ownId() + '/' + id + '/' + request + '/' + sender.id()).toUtf8();
        const auto key = TlsIdentity::newKey();
        auto encrypted = TlsIdentity::seal(png, key, binding + "/image");
        if (badCiphertext) encrypted.back() = char(encrypted.back() ^ 0x7f);
        const auto hash = hashOf(png), wireHash = hashOf(encrypted);
        const QJsonObject content{{"text", "Modified sender"}, {"image", QJsonObject{{"hash", hash}, {"size", png.size()}, {"width", 2}, {"height", 2},
            {"key", QString::fromLatin1(key.toBase64())}, {"context", QString::fromLatin1(binding.toBase64())}, {"wireHash", wireHash}, {"wireSize", encrypted.size()}}}};
        const auto sealed = sender.sealFor(QCborValue::fromJsonValue(content).toCbor(), receiver.configuration().localCertificate(), binding);
        send({{"kind", "imageStart"}, {"request", request}, {"issued", QDateTime::currentMSecsSinceEpoch()},
            {"sealed", QString::fromLatin1(sealed.toBase64())}, {"hash", wireHash}, {"size", encrypted.size()}});
        QTRY_VERIFY(std::any_of(responses.begin(), responses.end(), [](const auto& r) { return r.value("payload").toObject().value("kind") == "imageOffset"; }));
        send({{"kind", "imageChunk"}, {"request", request}, {"offset", 0}, {"data", QString::fromLatin1(encrypted.toBase64())}});
        QTRY_COMPARE(b.channel.messages().size(), 1);
        QVERIFY(b.channel.requestImage(hash));
        QTRY_VERIFY(!b.channel.chatError().isEmpty() || !b.channel.imageSource(hash).isEmpty());
        QVERIFY2(b.channel.imageSource(hash).isEmpty(), "A structurally valid PNG with invalid pixel data must never reach the renderer.");
        QVERIFY(b.channel.joined());
        QVERIFY(b.channel.sendChat("Valid image after invalid input", source)); QTRY_VERIFY(!b.channel.chatPending());
        const auto validHash = b.channel.messages().last().toMap().value("image").toMap().value("hash").toString();
        QVERIFY(b.channel.requestImage(validHash)); QTRY_VERIFY(!b.channel.imageSource(validHash).isEmpty());
        // A replay returns the same durable receipt, without creating a second message.
        const auto receipts = [&] {
            QJsonArray result;
            for (const auto& reply : responses) {
                const auto record = reply.value("payload").toObject().value("record").toObject();
                if (record.value("request") == request) result.append(record);
            }
            return result;
        };
        QTRY_COMPARE(receipts().size(), 1);
        send({{"kind", "imageStart"}, {"request", request}, {"issued", QDateTime::currentMSecsSinceEpoch()},
            {"sealed", QString::fromLatin1(sealed.toBase64())}, {"hash", wireHash}, {"size", encrypted.size()}});
        send({{"kind", "imageChunk"}, {"request", request}, {"offset", 0}, {"data", QString::fromLatin1(encrypted.toBase64())}});
        QTRY_COMPARE(receipts().size(), 2);
        QCOMPARE(receipts().first(), receipts().last()); QCOMPARE(b.channel.messages().size(), 2);
        send({{"kind", "send"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)},
            {"issued", QDateTime::currentMSecsSinceEpoch()}, {"sealed", QString::fromLatin1(QByteArray("invalid CMS").toBase64())}});
        QTRY_VERIFY(!b.channel.chatError().isEmpty());
        QVERIFY(b.channel.sendChat("Still connected"));
        QTRY_VERIFY(!b.channel.chatPending());
        QVERIFY(b.channel.joined());
        QVERIFY(b.channel.openSavedChat(host.channel.ownId()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), sender.id()));
        QTRY_VERIFY(!b.channel.historyLoading());
        const auto retained = b.channel.messages();
        QVERIFY(std::any_of(retained.begin(), retained.end(), [](const auto& value) {
            return value.toMap().value("text") == "Still connected";
        }));
        QVERIFY(b.channel.joined());
        send({{"kind", "futureMessageKind"}});
        socket.write(wireFrame({{"type", "ping"}}));
        QTRY_VERIFY(std::any_of(responses.begin(), responses.end(), [](const auto& r) { return r.value("type") == "pong"; }));
        // Route forgery uses a valid but unrelated recipient, never its private content.
        socket.write(wireFrame({{"type", "privateChat"}, {"payload", QJsonObject{{"kind", "history"}, {"peer", TlsIdentity::create().id()}, {"conversation", QString(64, 'b')}}}}));
        QTRY_COMPARE(socket.state(), QAbstractSocket::UnconnectedState);
        QVERIFY(b.channel.joined());
    }

    void privateBlockRejectsWireMessagesAndOnlyItsOwnerCanLiftIt() {
        QTemporaryDir dir;
        const auto sender = TlsIdentity::create(), receiver = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host"), recipient(dir.filePath("recipient"), "Recipient", receiver);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(sender.id(), true));
        QVERIFY(host.channel.decide(recipient.channel.ownId(), true));
        QVERIFY(recipient.join(host.channel));
        QTRY_VERIFY(recipient.channel.chatReady());
        QSslSocket socket; socket.setSslConfiguration(sender.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket, [&](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray incoming; QList<QJsonObject> responses;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            incoming += socket.readAll();
            while (incoming.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(incoming.constData());
                if (incoming.size() < size + 4) break;
                responses.append(QJsonDocument::fromJson(incoming.mid(4, size)).object());
                incoming.remove(0, size + 4);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        socket.write(wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Sender"}, {"available", true},
            {"muted", true}, {"capabilities", QJsonArray{"private-chat"}}}));
        QTRY_VERIFY(recipient.channel.canPrivateChat(host.channel.ownId(), sender.id()));
        QVERIFY(recipient.channel.openPrivateChat(host.channel.ownId(), sender.id()));
        QTRY_VERIFY(!recipient.channel.historyLoading());
        const auto conversation = recipient.channel.chatHostId();
        const auto send = [&](QJsonObject payload) {
            payload.insert("conversation", conversation); payload.insert("peer", recipient.channel.ownId());
            socket.write(wireFrame({{"type", "privateChat"}, {"payload", payload}}));
        };
        const auto request = QUuid::createUuid().toString(QUuid::WithoutBraces);
        const auto binding = ("SquadSpeak/private/v1/" + host.channel.ownId() + '/' + conversation + '/' + request + '/' + sender.id()).toUtf8();
        const auto sealed = sender.sealFor(QCborValue::fromJsonValue(QJsonObject{{"text", "Allowed only after unblock"}}).toCbor(),
            receiver.configuration().localCertificate(), binding);
        const QJsonObject message{{"kind", "send"}, {"request", request}, {"issued", QDateTime::currentMSecsSinceEpoch()},
            {"sealed", QString::fromLatin1(sealed.toBase64())}};
        QVERIFY(recipient.channel.setPrivateBlocked(conversation, true));
        QTRY_VERIFY(recipient.channel.privateBlockedByMe());
        for (int attempt = 0; attempt < 2; ++attempt) {
            responses.clear();
            if (attempt) send({{"kind", "block"}, {"value", false}, {"sender", recipient.channel.ownId()}});
            send(message);
            QTRY_VERIFY(std::any_of(responses.begin(), responses.end(), [](const auto& response) {
                const auto payload = response.value("payload").toObject();
                return payload.value("kind") == "error" && payload.value("error") == "Blocked";
            }));
            QVERIFY(recipient.channel.privateBlockedByMe());
            QVERIFY(recipient.channel.messages().isEmpty());
        }
        QVERIFY(recipient.channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!recipient.channel.privateBlocked());
        send(message);
        QTRY_COMPARE(recipient.channel.messages().size(), 1);
        QCOMPARE(recipient.channel.messages().first().toMap().value("text").toString(), QString("Allowed only after unblock"));
        QVERIFY(recipient.channel.joined());
    }

    void privateBlockPersistenceFailureKeepsCommittedState_data() {
        QTest::addColumn<bool>("initiallyBlocked");
        QTest::newRow("block") << false;
        QTest::newRow("unblock") << true;
    }
    void privateBlockPersistenceFailureKeepsCommittedState() {
        QFETCH(bool, initiallyBlocked);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), a(dir.filePath("a"), "Alice"), b(dir.filePath("b"), "Bea");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (auto* peer : {&a, &b}) {
            QVERIFY(host.channel.decide(peer->channel.ownId(), true));
            QVERIFY(peer->join(host.channel));
            QTRY_VERIFY(peer->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QTRY_VERIFY(!a.channel.historyLoading() && !b.channel.historyLoading());
        const auto conversation = b.channel.chatHostId();
        if (initiallyBlocked) {
            QVERIFY(b.channel.setPrivateBlocked(conversation, true));
            QTRY_VERIFY(a.channel.privateBlocked() && b.channel.privateBlockedByMe());
        }
        const auto path = dir.filePath("host.channel"), backup = path + ".backup";
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(b.channel.setPrivateBlocked(conversation, !initiallyBlocked));
        QTRY_VERIFY(!b.channel.chatError().isEmpty());
        QCOMPARE(a.channel.privateBlocked(), initiallyBlocked);
        QCOMPARE(b.channel.privateBlockedByMe(), initiallyBlocked);
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(b.channel.setPrivateBlocked(conversation, !initiallyBlocked));
        QTRY_COMPARE(a.channel.privateBlocked(), !initiallyBlocked);
        QTRY_COMPARE(b.channel.privateBlockedByMe(), !initiallyBlocked);
        QVERIFY(b.channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!a.channel.privateBlocked() && !b.channel.privateBlocked());
        QVERIFY(a.channel.sendChat("Still usable"));
        QTRY_COMPARE(b.channel.messages().size(), 1);
    }

    void privateChatScopeAndRemoteControlUseTheSameConversation() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), otherHost(dir.filePath("other-host"), "Other host"),
            a(dir.filePath("a"), "Alice"), b(dir.filePath("b"), "Bea"), controller(dir.filePath("controller"), "Control");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(otherHost.channel.listen(QHostAddress::LocalHost));
        QString extra;
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(host.session.setSupporterEnabled(true));
        extra = host.channel.addOwnedChannel("Second");
        QVERIFY(!extra.isEmpty());
#endif
        for (auto* client : {&a, &b}) {
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QVERIFY(otherHost.channel.decide(client->channel.ownId(), true));
            if (!extra.isEmpty()) QVERIFY(host.channel.ownChannel(extra)->decide(client->channel.ownId(), true));
            QVERIFY(client->join(host.channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        const auto conversation = a.channel.chatHostId();
        QVERIFY(a.channel.sendChat("Shared host conversation"));
        QTRY_VERIFY(!a.channel.chatPending());
        if (!extra.isEmpty()) {
            QVERIFY(a.channel.joinAddress("127.0.0.1:" + QString::number(host.channel.port())));
            QTRY_VERIFY(a.channel.availableHosts().size() >= 1);
            QVERIFY(a.channel.join(extra, "127.0.0.1", host.channel.port()));
            QVERIFY2(waitForVoiceJoin(a.channel, extra), qPrintable(a.channel.status()));
            QCOMPARE(a.channel.joinedHostId(), extra);
            QTRY_VERIFY(a.channel.canPrivateChat(extra, b.channel.ownId()));
            QVERIFY(a.channel.openPrivateChat(extra, b.channel.ownId()));
            QCOMPARE(a.channel.chatHostId(), conversation);
            QTRY_COMPARE(a.channel.messages().size(), 1);
        }
        for (auto* client : {&a, &b}) {
            QVERIFY(client->join(otherHost.channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(otherHost.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(otherHost.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.chatHostId() != conversation);
        QTRY_VERIFY(!a.channel.historyLoading());
        QVERIFY(a.channel.messages().isEmpty());
        QVERIFY(a.channel.openSavedChat(conversation));
        QTRY_COMPARE(a.channel.messages().size(), 1);
        QVERIFY(a.channel.listen(QHostAddress::LocalHost));
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(a.channel.port())));
        QTRY_COMPARE(a.channel.controlRequests().size(), 1);
        QVERIFY(a.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(a.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QTRY_COMPARE(controller.channel.remoteView().value("chatHostId").toString(), conversation);
        QTRY_COMPARE(controller.channel.remoteView().value("messages").toList().size(), 1);
        QVERIFY(!controller.channel.joined());
        QVERIFY(controller.channel.remoteAction("chat", {{"hostId", conversation}, {"text", "Sent by remote control"}}));
        QTRY_COMPARE(a.channel.messages().size(), 2);
        QCOMPARE(a.channel.messages().last().toMap().value("sender").toString(), a.channel.ownId());
        QImage image(3, 4, QImage::Format_ARGB32); image.fill(QColor(10, 80, 140, 90));
        QByteArray png; QBuffer buffer(&png); QVERIFY(buffer.open(QIODevice::WriteOnly)); QVERIFY(image.save(&buffer, "PNG"));
        QVERIFY(a.channel.sendChat("Remote image", png)); QTRY_VERIFY(!a.channel.chatPending());
        QTRY_COMPARE(controller.channel.remoteView().value("messages").toList().size(), 3);
        const auto imageHash = controller.channel.remoteView().value("messages").toList().last().toMap().value("image").toMap().value("hash").toString();
        QVERIFY(controller.channel.requestImage(imageHash)); QTRY_VERIFY(!controller.channel.imageSource(imageHash).isEmpty());
        QCOMPARE(QImage::fromData(QByteArray::fromBase64(controller.channel.imageSource(imageHash).section(',', 1).toLatin1())).pixelColor(0, 0), QImage::fromData(ChatContent::sanitizeImage(png)).pixelColor(0, 0));
        QVERIFY(controller.channel.setPrivateBlocked(conversation, true));
        QTRY_VERIFY(controller.channel.remoteView().value("privateBlockedByMe").toBool());
        QVERIFY(controller.channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!controller.channel.remoteView().value("privateBlocked").toBool());
        QVERIFY(a.channel.setRemotePermission(controller.channel.ownId(), false));
        QTRY_VERIFY(controller.channel.remoteView().isEmpty());
        QVERIFY(!controller.channel.remoteAction("chat", {{"hostId", conversation}, {"text", "revoked"}}));
        QCOMPARE(a.channel.messages().size(), 3);
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        const auto aliceOnline = [&] {
            for (const auto& value : b.channel.privateChats()) if (value.toMap().value("id") == conversation)
                return value.toMap().value("peerOnline").toBool();
            return false;
        };
        QVERIFY(aliceOnline());
        QVERIFY(host.channel.kick(a.channel.ownId()));
        if (!extra.isEmpty()) QVERIFY(host.channel.ownChannel(extra)->kick(a.channel.ownId()));
        QTRY_VERIFY(!aliceOnline());
    }

    void privateChatImagesAndOfflineHistorySurviveRestart() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto relayIdentity = TlsIdentity::create();
        const auto aliceIdentity = TlsIdentity::create();
        const auto beaIdentity = TlsIdentity::create();
        auto relay = std::make_unique<Device>(dir.filePath("relay"), "Relay", relayIdentity, clock);
        Device alice(dir.filePath("alice"), "Alice", aliceIdentity, clock);
        auto bea = std::make_unique<Device>(dir.filePath("bea"), "Bea", beaIdentity, clock);
        QVERIFY(relay->channel.listen(QHostAddress::LocalHost));
        QVERIFY(relay->channel.setMessageLifetimeDays(30));
        for (auto* client : {&alice, bea.get()}) {
            QVERIFY(relay->channel.decide(client->channel.ownId(), true));
            QVERIFY(client->join(relay->channel));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(alice.channel.canPrivateChat(relay->channel.ownId(), bea->channel.ownId()));
        QVERIFY(alice.channel.openPrivateChat(relay->channel.ownId(), bea->channel.ownId()));
        const auto conversation = alice.channel.chatHostId();
        QTRY_COMPARE(alice.channel.chatLifetimeDays(), 1);
        QVERIFY(relay->channel.setPrivateLifetimeDays(7));
        QTRY_COMPARE(alice.channel.chatLifetimeDays(), 7);
        // The 16 KiB text boundary includes control characters expanded by JSON.
        const QString text = "Private " + QString(16000, QChar('\t'));
        QVERIFY(alice.channel.sendChat(text));
        QTRY_VERIFY(!alice.channel.chatPending());
        QVERIFY2(alice.channel.chatError().isEmpty(), qPrintable(alice.channel.chatError()));
        QVERIFY(bea->channel.openPrivateChat(relay->channel.ownId(), alice.channel.ownId()));
        QTRY_COMPARE(bea->channel.messages().size(), 1);
        QCOMPARE(bea->channel.messages().first().toMap().value("text").toString(), text);
        const auto firstExpiry = bea->channel.messages().first().toMap().value("expires").toLongLong();
        QCOMPARE(firstExpiry, now + 7 * ChatHistory::lifetime);
        {
            ChatHistory stored(dir.filePath("relay.channel.private/") + conversation, relayIdentity, now);
            const auto record = stored.page().value("records").toArray().first().toObject();
            QVERIFY(record.value("text").toString().isEmpty());
            QVERIFY(record.contains("sealed"));
            const auto context = ("SquadSpeak/private/v1/" + relayIdentity.id() + '/' + conversation + '/'
                + record.value("request").toString() + '/' + aliceIdentity.id()).toUtf8();
            QVERIFY_THROWS_EXCEPTION(std::runtime_error, static_cast<void>(relayIdentity.openFrom(
                QByteArray::fromBase64(record.value("sealed").toString().toLatin1()), aliceIdentity.configuration().localCertificate(), context)));
        }
        QImage original(17, 23, QImage::Format_ARGB32);
        original.fill(QColor(30, 140, 210, 120)); original.setText("Private metadata", "must not be uploaded");
        QByteArray source; QBuffer imageBuffer(&source); QVERIFY(imageBuffer.open(QIODevice::WriteOnly));
        QVERIFY(original.save(&imageBuffer, "PNG"));
        QVERIFY(alice.channel.sendChat("Image", source));
        QTRY_VERIFY_WITH_TIMEOUT(!alice.channel.chatPending(), 10000);
        QVERIFY2(alice.channel.chatError().isEmpty(), qPrintable(alice.channel.chatError()));
        QTRY_COMPARE(bea->channel.messages().size(), 2);
        const auto attachment = bea->channel.messages().last().toMap().value("image").toMap();
        const auto hash = attachment.value("hash").toString();
        QVERIFY(bea->channel.requestImage(hash));
        QTRY_VERIFY(!bea->channel.imageSource(hash).isEmpty());
        const auto png = QByteArray::fromBase64(bea->channel.imageSource(hash).section(',', 1).toLatin1());
        const auto image = QImage::fromData(png);
        QCOMPARE(image.size(), original.size());
        QCOMPARE(image.pixelColor(0, 0), original.pixelColor(0, 0));
        QVERIFY(image.textKeys().isEmpty());
        QVERIFY(alice.channel.setPrivateBlocked(conversation, true));
        QTRY_VERIFY(bea->channel.privateBlocked());
        QVERIFY(bea->channel.setPrivateBlocked(conversation, true));
        QTRY_VERIFY(bea->channel.privateBlockedByMe());
        QVERIFY(alice.channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!alice.channel.privateBlockedByMe());
        QVERIFY(alice.channel.privateBlocked());
        QVERIFY(!alice.channel.sendChat("still blocked by Bea"));
        bea.reset();
        relay.reset();
        relay = std::make_unique<Device>(dir.filePath("relay"), "Relay", relayIdentity, clock);
        QCOMPARE(relay->channel.privateLifetimeDays(), 7);
        QVERIFY(relay->channel.listen(QHostAddress::LocalHost));
        QVERIFY(alice.join(relay->channel));
        QTRY_VERIFY(alice.channel.chatReady());
        QVERIFY(alice.channel.openPrivateChat(relayIdentity.id(), beaIdentity.id()));
        QTRY_VERIFY(alice.channel.privateBlocked());
        QVERIFY(!alice.channel.sendChat("block survived"));
        bea = std::make_unique<Device>(dir.filePath("bea"), "Bea renamed", beaIdentity, clock);
        QVERIFY(bea->join(relay->channel));
        QTRY_VERIFY(bea->channel.canPrivateChat(relayIdentity.id(), aliceIdentity.id()));
        QVERIFY(bea->channel.openPrivateChat(relayIdentity.id(), aliceIdentity.id()));
        QTRY_COMPARE(bea->channel.messages().size(), 2);
        QCOMPARE(bea->channel.messages().first().toMap().value("expires").toLongLong(), firstExpiry);
        QVERIFY(bea->channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!alice.channel.privateBlocked());
        bea.reset();
        QVERIFY(!relay->channel.setPrivateLifetimeDays(90));
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(relay->session.setSupporterEnabled(true));
        QVERIFY(relay->channel.setPrivateLifetimeDays(90));
        QTRY_COMPARE(alice.channel.chatLifetimeDays(), 90);
        QVERIFY(relay->session.setSupporterEnabled(false));
        QTRY_COMPARE(alice.channel.chatLifetimeDays(), 30);
#endif
        QVERIFY(relay->channel.setPrivateLifetimeDays(1));
        QTRY_COMPARE(alice.channel.chatLifetimeDays(), 1);
        QVERIFY(alice.channel.sendChat("Queued while offline"));
        QTRY_VERIFY(!alice.channel.chatPending());
        now += 2 * ChatHistory::lifetime;
        bea = std::make_unique<Device>(dir.filePath("bea"), "Bea", beaIdentity, clock);
        QVERIFY(bea->join(relay->channel));
        QTRY_VERIFY(bea->channel.canPrivateChat(relayIdentity.id(), aliceIdentity.id()));
        QVERIFY(bea->channel.openPrivateChat(relayIdentity.id(), aliceIdentity.id()));
        QTRY_COMPARE(bea->channel.messages().size(), 2);
        QCOMPARE(bea->channel.messages().first().toMap().value("expires").toLongLong(), firstExpiry);
        QVERIFY(!alice.channel.sendChat("Corrupt", QByteArray("not an image")) || alice.channel.chatPending());
        QTRY_VERIFY(!alice.channel.chatPending());
        QVERIFY(!alice.channel.chatError().isEmpty());
        QCOMPARE(bea->channel.messages().size(), 2);
    }

    void privateChatsReuseHistoryWithoutExposingContentToHost() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto hostIdentity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host", hostIdentity, [&] { return now; });
        Device a(dir.filePath("a"), "Alice", TlsIdentity::create(), [&] { return now; });
        Device b(dir.filePath("b"), "Bea", TlsIdentity::create(), [&] { return now; });
        Device unrelated(dir.filePath("other"), "Other", TlsIdentity::create(), [&] { return now; });
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        DelayedLink senderLink(host.channel.port());
        for (auto* client : {&a, &b, &unrelated}) {
            QVERIFY(client->channel.join(host.channel.ownId(), "127.0.0.1",
                client == &a ? senderLink.port() : host.channel.port()));
            QTRY_VERIFY(!host.channel.requests().isEmpty());
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QTRY_VERIFY(a.channel.canPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QVERIFY(a.channel.openPrivateChat(host.channel.ownId(), b.channel.ownId()));
        QTRY_VERIFY(a.channel.chatReady());
        const auto conversation = a.channel.chatHostId();
        QVERIFY(conversation != host.channel.ownId());
        QVERIFY(a.channel.sendChat("A secret only Alice and Bea can read"));
        QTRY_VERIFY(!a.channel.chatPending());
        QTRY_VERIFY(b.channel.privateChats().size() >= 1);
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QTRY_COMPARE(b.channel.messages().size(), 1);
        QCOMPARE(b.channel.messages().first().toMap().value("text").toString(), QString("A secret only Alice and Bea can read"));
        QCOMPARE(b.channel.chatHostId(), conversation);
        QVERIFY(!unrelated.channel.openSavedChat(conversation));
        for (const auto& message : unrelated.channel.messages())
            QVERIFY(!message.toMap().value("text").toString().contains("A secret"));
        QVERIFY(b.channel.setPrivateBlocked(conversation, true));
        QTRY_VERIFY(a.channel.privateBlocked());
        QVERIFY(!a.channel.sendChat("blocked"));
        QVERIFY(!b.channel.sendChat("also blocked"));
        QVERIFY(b.channel.setPrivateBlocked(conversation, false));
        QTRY_VERIFY(!a.channel.privateBlocked());
        // Receiving a message does not confirm delivery back to its sender.
        senderLink.holdReliable = true;
        QVERIFY(a.channel.sendChat("allowed again"));
        QTRY_COMPARE(b.channel.messages().size(), 2);
        QVERIFY(a.channel.chatPending());
        QVERIFY(!a.channel.sendChat("Wait for the receipt"));
        senderLink.holdReliable = false;
        QTRY_VERIFY(!a.channel.chatPending());
        QVERIFY(b.channel.closeChat(host.channel.ownId()));
        QVERIFY(a.channel.sendChat("Stored while Bea is offline"));
        QTRY_VERIFY(!a.channel.chatPending());
        QVERIFY(b.join(host.channel));
        QTRY_VERIFY(b.channel.chatReady());
        QVERIFY(b.channel.openPrivateChat(host.channel.ownId(), a.channel.ownId()));
        QTRY_COMPARE(b.channel.messages().size(), 3);
        now += ChatHistory::lifetime;
        QVERIFY(b.channel.refreshChat());
        QTRY_VERIFY(b.channel.messages().isEmpty());
        const auto stillListed = [&] {
            const auto entries = b.channel.savedChannels();
            return std::any_of(entries.begin(), entries.end(), [&](const auto& row) { return row.toMap().value("id") == conversation; });
        };
        QTRY_VERIFY(!stillListed());
    }
    void delayedLinkPreservesBytesBeforeUpstreamConnects() {
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        DelayedLink link(server.serverPort(), 200);
        QTcpSocket client;
        client.connectToHost(QHostAddress::LocalHost, link.port());
        QTRY_COMPARE(client.state(), QAbstractSocket::ConnectedState);
        const QByteArray request = "early handshake bytes";
        QCOMPARE(client.write(request), request.size());
        client.flush();
        QTRY_VERIFY(server.hasPendingConnections());
        auto* upstream = server.nextPendingConnection();
        QTRY_COMPARE(upstream->bytesAvailable(), request.size());
        QCOMPARE(upstream->readAll(), request);
        const QByteArray response = "server reply";
        QCOMPARE(upstream->write(response), response.size());
        upstream->flush();
        QTRY_COMPARE(client.bytesAvailable(), response.size());
        QCOMPARE(client.readAll(), response);
        client.abort();
        QTRY_COMPARE(upstream->state(), QAbstractSocket::UnconnectedState);
    }
    void pendingExpiryCanStopHostingDuringSocketMaintenance() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        std::array<QSslSocket, 2> pending;
        for (auto& socket : pending) {
            socket.setSslConfiguration(TlsIdentity::create().configuration());
            connect(&socket, &QSslSocket::sslErrors, &socket,
                [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
            socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
            QTRY_VERIFY(socket.isEncrypted());
            const auto hello = wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Pending member"},
                {"available", true}, {"muted", true}});
            QCOMPARE(socket.write(hello), hello.size());
        }
        QTRY_COMPARE(host.channel.requests().size(), 2);
        Device otherHost(dir.filePath("other-host"), "Other owner");
        QVERIFY(otherHost.channel.listen(QHostAddress::LocalHost));
        QSslSocket other;
        other.setSslConfiguration(TlsIdentity::create().configuration());
        connect(&other, &QSslSocket::sslErrors, &other,
            [&other](const QList<QSslError>& errors) { other.ignoreSslErrors(errors); });
        other.connectToHostEncrypted("127.0.0.1", otherHost.channel.port());
        QTRY_VERIFY(other.isEncrypted());
        other.write(wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Other pending member"},
            {"available", true}, {"muted", true}}));
        QTRY_COMPARE(otherHost.channel.requests().size(), 1);
        QTimer keepAlive;
        connect(&keepAlive, &QTimer::timeout, &other, [&] { other.write(wireFrame({{"type", "ping"}})); });
        keepAlive.start(1000);
        bool stopped = false;
        const auto stopOnExpiry = connect(&host.channel, &LocalChannel::requestsChanged, &host.channel, [&] {
            if (!stopped && host.channel.requests().size() < 2) {
                stopped = true;
                host.channel.stopHost();
            }
        });
        const auto disconnectOnExit = qScopeGuard([&] { disconnect(stopOnExpiry); });
        // Pending peers expire after eight seconds. Stopping the host from the
        // first departure also removes the remaining maintenance snapshot entry.
        QVERIFY(waitForEvents(&host.channel, &LocalChannel::requestsChanged, [&] { return stopped; }, 10000));
        disconnect(stopOnExpiry);
        QVERIFY(host.channel.requests().isEmpty());
        for (auto& socket : pending) QTRY_COMPARE(socket.state(), QAbstractSocket::UnconnectedState);
        keepAlive.stop();
        // The independent connection already exists, so its expiry services
        // later maintenance without reusing either destroyed socket's address.
        QVERIFY(waitForEvents(&otherHost.channel, &LocalChannel::requestsChanged,
            [&] { return otherHost.channel.requests().isEmpty(); }, 10000));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        Device member(dir.filePath("member"), "Member");
        QVERIFY(host.channel.decide(member.channel.ownId(), true));
        QVERIFY(member.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.hostParticipants().size(), 1);
    }
    void approvalSurvivesClientSourceAddressChangeButNotIdentityReplacement() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::Any));
        QHostAddress firstSource;
        for (int attempt = 0; attempt < 3; ++attempt) {
            QSslSocket socket;
            socket.setSslConfiguration((attempt == 2 ? TlsIdentity::create() : identity).configuration());
            connect(&socket, &QSslSocket::sslErrors, &socket,
                [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
            const auto source = attempt == 0 ? QHostAddress(QHostAddress::LocalHost) : QHostAddress(QHostAddress::LocalHostIPv6);
            QVERIFY2(socket.bind(source, 0), qPrintable(socket.errorString()));
            socket.connectToHostEncrypted(source.toString(), host.channel.port());
            QTRY_VERIFY_WITH_TIMEOUT(socket.isEncrypted(), 3000);
            if (attempt == 0) firstSource = socket.localAddress();
            else QVERIFY(socket.localAddress() != firstSource);
            const auto hello = wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Travelling member"},
                {"available", true}, {"muted", true}, {"futureField", QJsonObject{{"camera", true}}}});
            QCOMPARE(socket.write(hello), hello.size());
            if (attempt == 0) {
                QTRY_COMPARE(host.channel.requests().size(), 1);
                QVERIFY(host.channel.decide(identity.id(), true));
            }
            if (attempt < 2) {
                QTRY_COMPARE(host.channel.hostClients().size(), 1);
                QVERIFY(host.channel.requests().isEmpty());
            } else {
                QTRY_COMPARE(host.channel.requests().size(), 1);
                QVERIFY(host.channel.hostClients().isEmpty());
            }
            socket.abort();
            QTRY_VERIFY(host.channel.hostClients().isEmpty() && host.channel.requests().isEmpty());
        }
    }
    void inactiveContactsExpirePermissionsAndSavedConnections() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto hostId = TlsIdentity::create(), visitorId = TlsIdentity::create(), bannedId = TlsIdentity::create();
        {
            Device host(dir.filePath("host"), "Host", hostId, clock), visitor(dir.filePath("visitor"), "Visitor", visitorId, clock);
            QVERIFY(host.channel.decide(visitorId.id(), true));
            QVERIFY(host.channel.setBlocked(bannedId.id(), true));
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            QVERIFY(visitor.joinAndWait(host.channel));
            QVERIFY(!visitor.channel.savedChannels().isEmpty());
            QVERIFY(host.channel.setRemotePermission(visitorId.id(), true));
            QCOMPARE(host.channel.controllers().size(), 1);
            QVERIFY(visitor.channel.leave());
        }
        now += 365LL * 86400000 - 1;
        {
            QFile file(dir.filePath("host.channel")); QVERIFY(file.open(QIODevice::ReadOnly));
            auto object = QJsonDocument::fromJson(file.readAll()).object(); file.close();
            object.insert("futureOption", "preserved");
            auto security = object.value("security").toObject(); security.insert("futureSecurity", true);
            object.insert("security", security);
            QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
            file.write(QJsonDocument(object).toJson());
        }
        {
            Device host(dir.filePath("host"), "Host", hostId, clock), visitor(dir.filePath("visitor"), "Visitor", visitorId, clock);
            QCOMPARE(host.channel.blockedClients().size(), 1);
            QCOMPARE(host.channel.controllers().size(), 1);
            QVERIFY(!visitor.channel.savedChannels().isEmpty());
        }
        ++now;
        Device host(dir.filePath("host"), "Host", hostId, clock), visitor(dir.filePath("visitor"), "Visitor", visitorId, clock);
        QVERIFY(host.channel.blockedClients().isEmpty());
        QVERIFY(host.channel.controllers().isEmpty());
        QVERIFY(visitor.channel.savedChannels().isEmpty());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(visitor.join(host.channel));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        QVERIFY(!visitor.channel.joined());
        QVERIFY(host.channel.decide(visitorId.id(), true));
        QVERIFY2(waitForVoiceJoin(visitor.channel, host.channel.ownId()), qPrintable(visitor.channel.status()));
        QFile file(dir.filePath("host.channel")); QVERIFY(file.open(QIODevice::ReadOnly));
        const auto stored = QJsonDocument::fromJson(file.readAll()).object();
        QCOMPARE(stored.value("futureOption").toString(), QString("preserved"));
        QVERIFY(stored.value("security").toObject().value("futureSecurity").toBool());
    }
    void connectedContactsRenewPermissionsAcrossTheYearBoundary() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host", identity, clock), visitor(dir.filePath("visitor"), "Visitor", TlsIdentity::create(), clock);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(visitor.channel.ownId(), true));
        QVERIFY(visitor.joinAndWait(host.channel));
        QSignalSpy observed(&host.channel, &LocalChannel::contactsObserved);
        QSignalSpy visitorObserved(&visitor.channel, &LocalChannel::contactsObserved);
        now += 365LL * 86400000;
        QTRY_VERIFY(!observed.isEmpty() && !visitorObserved.isEmpty());
        QVERIFY(observed.last().first().toStringList().contains(visitor.channel.ownId()));
        QVERIFY(visitorObserved.last().first().toStringList().contains(host.channel.ownId()));
        QVERIFY(visitor.channel.leave());
        QVERIFY(visitor.channel.closeChat(host.channel.ownId()));
        QTRY_VERIFY(host.channel.hostClients().isEmpty());
        QVERIFY(visitor.joinAndWait(host.channel));
        QVERIFY(host.channel.requests().isEmpty());
    }
    void contactCleanupWaitsForTheProtectedIdentity() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto identity = TlsIdentity::create();
        const auto path = dir.filePath("host");
        {
            Device host(path, "Host", identity, clock);
            QVERIFY(host.channel.decide(identity.id(), true));
        }
        now += 365LL * 86400000;
        VoiceSession session(path + ".session");
        LocalChannel waiting(session, path + ".channel", std::nullopt, clock);
        QVERIFY(!waiting.ready());
        QFile file(path + ".channel"); QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(QJsonDocument::fromJson(file.readAll()).object().value("approved").toArray().contains(identity.id()));
    }
    void briefContactRenewsPermissionsBetweenMaintenancePasses() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), clock),
            visitor(dir.filePath("visitor"), "Visitor", TlsIdentity::create(), clock);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(visitor.channel.ownId(), true));
        QSignalSpy observed(&host.channel, &LocalChannel::contactsObserved);
        now += 365LL * 86400000 - 60000;
        QTRY_VERIFY(!observed.isEmpty()); observed.clear();
        now += 1000;
        QVERIFY(visitor.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.hostClients().size(), 1);
        QVERIFY(visitor.channel.leave()); QVERIFY(visitor.channel.closeChat(host.channel.ownId()));
        QTRY_VERIFY(host.channel.hostClients().isEmpty());
        now += 60000;
        QTRY_VERIFY(!observed.isEmpty());
        QVERIFY(visitor.joinAndWait(host.channel));
        QVERIFY(host.channel.requests().isEmpty());
    }
    void olderPermissionsGetOneYearFromFirstLoad_data() {
        QTest::addColumn<bool>("emptyTimestamps");
        QTest::newRow("missing") << false;
        QTest::newRow("empty") << true;
    }
    void olderPermissionsGetOneYearFromFirstLoad() {
        QFETCH(bool, emptyTimestamps);
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto identity = TlsIdentity::create();
        const auto path = dir.filePath("host");
        {
            Device host(path, "Host", identity, clock);
            QVERIFY(host.channel.setBlocked(TlsIdentity::create().id(), true));
        }
        QFile file(path + ".channel"); QVERIFY(file.open(QIODevice::ReadOnly));
        auto saved = QJsonDocument::fromJson(file.readAll()).object(); file.close();
        auto security = saved.value("security").toObject(); security.remove("lastSeen");
        if (emptyTimestamps) security.insert("lastSeen", QJsonObject{});
        saved.insert("security", security);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(saved).toJson()) > 0); file.close();
        now += 365LL * 86400000;
        { Device loaded(path, "Host", identity, clock); QCOMPARE(loaded.channel.blockedClients().size(), 1); }
        now += 365LL * 86400000 - 1;
        { Device loaded(path, "Host", identity, clock); QCOMPARE(loaded.channel.blockedClients().size(), 1); }
        ++now;
        Device expired(path, "Host", identity, clock);
        QVERIFY(expired.channel.blockedClients().isEmpty());
    }
    void failedContactCleanupRetainsPermissionsAndRetries() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto path = dir.filePath("host");
        Device host(path, "Host", TlsIdentity::create(), [&] { return now; });
        QVERIFY(host.channel.setBlocked(TlsIdentity::create().id(), true));
        QVERIFY(QFile::rename(path + ".channel", path + ".saved"));
        QVERIFY(QDir().mkdir(path + ".channel"));
        now += 365LL * 86400000;
        QTRY_VERIFY(host.channel.status().contains("could not be saved"));
        QCOMPARE(host.channel.blockedClients().size(), 1);
        QVERIFY(QDir().rmdir(path + ".channel"));
        QVERIFY(QFile::rename(path + ".saved", path + ".channel"));
        now += 60000;
        QTRY_VERIFY(host.channel.blockedClients().isEmpty());
    }
    void expiredPrivateContactsRemoveConversationFilesAndBlocks() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        const auto hostId = TlsIdentity::create();
        QString conversation;
        {
            Device host(dir.filePath("host"), "Host", hostId, clock),
                alice(dir.filePath("alice"), "Alice", TlsIdentity::create(), clock),
                bea(dir.filePath("bea"), "Bea", TlsIdentity::create(), clock);
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            for (auto* client : {&alice, &bea}) {
                QVERIFY(host.channel.decide(client->channel.ownId(), true));
                QVERIFY(client->join(host.channel)); QTRY_VERIFY(client->channel.chatReady());
            }
            QTRY_VERIFY(alice.channel.canPrivateChat(host.channel.ownId(), bea.channel.ownId()));
            QVERIFY(alice.channel.openPrivateChat(host.channel.ownId(), bea.channel.ownId()));
            conversation = alice.channel.chatHostId();
            QVERIFY(alice.channel.sendChat("Expires")); QTRY_VERIFY(!alice.channel.chatPending());
            QVERIFY(alice.channel.setPrivateBlocked(conversation, true));
            QTRY_VERIFY(alice.channel.privateBlockedByMe());
        }
        const auto file = dir.filePath("host.channel.private/") + conversation + ".sqlite";
        QVERIFY(QFile::exists(file));
        now += 365LL * 86400000;
        Device host(dir.filePath("host"), "Host", hostId, clock);
        QVERIFY(!QFile::exists(file));
        QFile store(dir.filePath("host.channel")); QVERIFY(store.open(QIODevice::ReadOnly));
        const auto security = QJsonDocument::fromJson(store.readAll()).object().value("security").toObject();
        QVERIFY(security.value("privatePeers").toObject().isEmpty());
        QVERIFY(security.value("privateStates").toObject().isEmpty());
        QVERIFY(security.value("lastSeen").toObject().isEmpty());
    }
    void tlsWithoutDeviceCertificateCannotReachAdmission() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto messagesBefore = host.channel.messages().size();
        const auto statusBefore = host.channel.status();

        QSslSocket socket;
        auto configuration = QSslConfiguration::defaultConfiguration();
        configuration.setLocalCertificate(QSslCertificate{});
        configuration.setPrivateKey(QSslKey{});
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        configuration.setProtocol(QSsl::TlsV1_2OrLater);
        configuration.setAllowedNextProtocols({"squadspeak/1"});
        socket.setSslConfiguration(configuration);
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QSignalSpy connected(&socket, &QSslSocket::connected);
        QSignalSpy disconnected(&socket, &QSslSocket::disconnected);
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY_WITH_TIMEOUT(!connected.isEmpty(), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!disconnected.isEmpty(), 5000);
        QVERIFY(!socket.isEncrypted());
        QVERIFY(host.channel.hostClients().isEmpty());
        QVERIFY(host.channel.requests().isEmpty());
        QCOMPARE(host.channel.messages().size(), messagesBefore);
        QCOMPARE(host.channel.status(), statusBefore);
    }
    void cancelledIncomingConnectionPreservesHostStatus() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        const auto statusBefore = host.channel.status();
        QTcpSocket probe;
        probe.connectToHost(QHostAddress::LocalHost, host.channel.port());
        QVERIFY(waitForEvents(&probe, &QTcpSocket::connected, [&] { return probe.state() == QAbstractSocket::ConnectedState; }));
        probe.disconnectFromHost();
        QVERIFY(waitForEvents(&probe, &QTcpSocket::disconnected, [&] { return probe.state() == QAbstractSocket::UnconnectedState; }));
        QVERIFY(client.joinAndWait(host.channel));
        QVERIFY(host.channel.hosting());
        QCOMPARE(host.channel.status(), statusBefore);
    }
    void extensionsPreserveAdmissionAndKnownMessageValidation_data() {
        QTest::addColumn<QString>("scenario");
        for (const auto* scenario : {"admitted", "pending", "malformed-capabilities", "malformed-tail", "orphan-tail", "malformed-presence", "malformed-type",
                                    "chat-extension", "chat-malformed-kind", "chat-malformed-history",
                                    "valid-language", "future-language", "malformed-language", "oversized-language", "malformed-language-presence"})
            QTest::newRow(scenario) << QString::fromLatin1(scenario);
    }
    void extensionsPreserveAdmissionAndKnownMessageValidation() {
        QFETCH(QString, scenario);
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        if (scenario != "pending") QVERIFY(host.channel.decide(identity.id(), true));
        QSslSocket socket;
        socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray incoming;
        QList<QJsonObject> messages;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            incoming += socket.readAll();
            while (incoming.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(incoming.constData());
                if (incoming.size() < size + 4) break;
                messages.append(QJsonDocument::fromJson(incoming.mid(4, size)).object());
                incoming.remove(0, size + 4);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        QJsonObject hello{{"type", "hello"}, {"version", 1}, {"name", "Future client"}, {"available", true},
            {"muted", true}, {"adaptiveAudio", true}, {"remoteOffers", true},
            {"capabilities", QJsonArray{"camera.v2"}}, {"futureField", QJsonObject{{"nested", true}}}};
        if (scenario == "malformed-capabilities") hello.insert("capabilities", QJsonArray{42});
        if (scenario == "malformed-tail") hello.insert("moreCapabilities", QJsonArray{"arcade.draw.1",42});
        if (scenario == "orphan-tail") {
            hello.remove("capabilities");
            hello.insert("moreCapabilities", QJsonArray{"office"});
        }
        if (scenario == "valid-language") hello.insert("language", "de-DE");
        if (scenario == "future-language") hello.insert("language", "qaa");
        if (scenario == "malformed-language") hello.insert("language", 42);
        if (scenario == "oversized-language") hello.insert("language", QString(1024, 'a'));
        socket.write(wireFrame(hello));
        if (scenario == "malformed-capabilities" || scenario.endsWith("-tail") ||
            scenario == "malformed-language" || scenario == "oversized-language") {
            QTRY_COMPARE(socket.state(), QAbstractSocket::UnconnectedState);
            QVERIFY(host.channel.hostClients().isEmpty()); return;
        }
        QTRY_VERIFY(!messages.isEmpty());
        QJsonObject extension{{"type", "cameraOffer"}, {"futurePayload", QJsonArray{1, "unknown"}}};
        if (scenario == "malformed-presence") extension = {{"type", "presence"}, {"name", "Missing required fields"}};
        if (scenario == "malformed-type") extension.insert("type", 12);
        if (scenario == "malformed-language-presence")
            extension = {{"type", "presence"}, {"name", "Member"}, {"available", true}, {"muted", true}, {"language", "../../de"}};
        if (scenario.startsWith("chat-")) {
            const auto chatKey = [&] {
                for (const auto& message : messages) if (message.value("type") == "chatKey") return message;
                return QJsonObject{};
            };
            QTRY_VERIFY(!chatKey().isEmpty());
            const auto key = chatKey();
            const auto epoch = key.value("epoch").toString();
            QJsonObject payload{{"kind", "reaction.v2"}, {"future", true}};
            if (scenario == "chat-malformed-kind") payload.insert("kind", 42);
            if (scenario == "chat-malformed-history") payload.insert("kind", "history");
            const auto context = "SquadSpeak/chat/v1/" + host.channel.ownId().toUtf8() + '/' + epoch.toUtf8() + '/' + identity.id().toUtf8();
            const auto data = TlsIdentity::seal(QJsonDocument(payload).toJson(QJsonDocument::Compact),
                QByteArray::fromBase64(key.value("key").toString().toLatin1()), context);
            extension = {{"type", "chat"}, {"epoch", epoch}, {"data", QString::fromLatin1(data.toBase64())}};
        }
        socket.write(wireFrame(extension));
        socket.write(wireFrame({{"type", "ping"}}));
        if (scenario != "admitted" && scenario != "chat-extension" && scenario != "valid-language" && scenario != "future-language") {
            QTRY_COMPARE(socket.state(), QAbstractSocket::UnconnectedState); return;
        }
        QTRY_VERIFY(std::any_of(messages.begin(), messages.end(), [](const auto& message) { return message.value("type") == "pong"; }));
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
        const auto joined = std::find_if(messages.begin(), messages.end(), [](const auto& message) { return message.value("type") == "join"; });
        QVERIFY(joined != messages.end()); QCOMPARE(joined->value("result").toString(), QString("accepted"));
        QCOMPARE(joined->value("adaptiveAudio").toBool(), false);
        if (scenario == "valid-language" || scenario == "future-language")
            QCOMPARE(host.channel.hostClients().first().toMap().value("language").toString(), scenario == "valid-language" ? "de-DE" : "qaa");
        else QVERIFY(host.channel.hostClients().first().toMap().value("language").toString().isEmpty());
        QVERIFY(std::none_of(messages.begin(), messages.end(), [](const auto& message) { return message.value("type") == "remoteOffer"; }));
    }
    void futureChatResponsesPreserveTheClientConnection_data() {
        QTest::addColumn<QJsonObject>("payload"); QTest::addColumn<bool>("accepted");
        QTest::addColumn<QString>("language");
        QTest::newRow("unknown") << QJsonObject{{"kind", "reaction.v2"}, {"future", true}} << true << QString("en");
        VoiceSession languages;
        for (const auto& entry : languages.languages()) {
            const auto language = entry.toMap().value("code").toString();
            for (const auto* kind : {"error", "imageError"}) {
                for (const auto* text : {"Invalid chat timestamp.", "Peer extension failure: camera.v3"}) {
                    QTest::newRow(qPrintable(language + '/' + kind + '/' + text))
                        << QJsonObject{{"kind", kind}, {"now", 1000}, {"error", text}} << true << language;
                }
            }
        }
        for (const auto* kind : {"error", "imageError"})
            QTest::newRow(qPrintable(QString(kind) + "-embedded-null"))
                << QJsonObject{{"kind", kind}, {"now", 1000},
                    {"error", QString("Invalid chat timestamp.") + QChar::Null + "future"}} << true << QString("de");
        const QJsonObject announcement{{"sequence", 1}, {"created", 1000}, {"expires", 1000 + ChatHistory::lifetime},
            {"sender", QString(64, 'a')}, {"name", "Channel news"}, {"avatarId", "system"},
            {"request", "b3244c2f-ae65-4d02-a355-a20539808cb1"}, {"text", "Still compatible"},
            {"event", QJsonObject{{"kind", "announcement"}, {"futureMetadata", QJsonObject{{"priority", 2}}}}}};
        QTest::newRow("announcement-extension") << QJsonObject{{"kind", "message"}, {"now", 1000}, {"record", announcement}} << true << QString("en");
        auto future = announcement;
        future.insert("event", QJsonObject{{"kind", "game.invitation.v2"}, {"future", QJsonObject{{"format", 2}}}});
        QTest::newRow("future-system-event") << QJsonObject{{"kind", "message"}, {"now", 1000}, {"record", future}} << true << QString("en");
        for (const QJsonValue& kind : {QJsonValue{}, QJsonValue(42), QJsonValue(""), QJsonValue(" "),
            QJsonValue(QString(65, 'x')), QJsonValue("future\n"), QJsonValue("joined")}) {
            auto malformed = announcement;
            malformed.insert("event", QJsonObject{{"kind", kind}});
            QTest::newRow(qPrintable("invalid-event-" + QJsonDocument(QJsonArray{kind}).toJson(QJsonDocument::Compact)))
                << QJsonObject{{"kind", "message"}, {"now", 1000}, {"record", malformed}} << false << QString("en");
        }
        auto invalid = announcement;
        invalid.insert("avatarId", "mossling");
        QTest::newRow("invalid-announcement") << QJsonObject{{"kind", "message"}, {"now", 1000}, {"record", invalid}} << false << QString("en");
        QTest::newRow("missing-kind") << QJsonObject{} << false << QString("en");
        QTest::newRow("malformed-kind") << QJsonObject{{"kind", 42}} << false << QString("en");
        QTest::newRow("malformed-message") << QJsonObject{{"kind", "message"}, {"now", 1000}} << false << QString("en");
    }
    void futureChatResponsesPreserveTheClientConnection() {
        QFETCH(QJsonObject, payload); QFETCH(bool, accepted); QFETCH(QString, language);
        QTranslator catalog;
        if (language != "en") {
            QVERIFY(catalog.load(":/i18n/squadspeak_" + language + ".qm"));
            QVERIFY(QCoreApplication::installTranslator(&catalog));
        }
        const auto remove = qScopeGuard([&] { QCoreApplication::removeTranslator(&catalog); });
        // Every row keeps its own profile, sockets and keys. Reuse only the
        // immutable device certificates, whose generation is tested separately.
        static const auto identity = TlsIdentity::create();
        static const auto clientIdentity = TlsIdentity::create();
        QTemporaryDir dir; Device client(dir.filePath("client"), "Member", clientIdentity);
        auto configuration = identity.configuration();
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QVERIFY(waitForEvents(&server, &QTcpServer::pendingConnectionAvailable, [&] { return server.hasPendingConnections(); }));
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QVERIFY(waitForEvents(socket, &QSslSocket::readyRead, [&] { return socket->bytesAvailable() > 4; }));
        socket->readAll();
        const auto key = TlsIdentity::newKey(); const auto epoch = QUuid::createUuid().toString(QUuid::WithoutBraces);
        socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
        socket->write(wireFrame({{"type", "chatKey"}, {"key", QString::fromLatin1(key.toBase64())}, {"epoch", epoch}, {"now", 1000}}));
        QVERIFY(waitForEvents(&client.channel, &LocalChannel::chatChanged, [&] { return client.channel.chatReady(); }));
        QSignalSpy notifications(&client.channel, &LocalChannel::chatNotification);
        const auto data = TlsIdentity::seal(QJsonDocument(payload).toJson(QJsonDocument::Compact), key,
            "SquadSpeak/chat/v1/" + identity.id().toUtf8() + '/' + epoch.toUtf8() + "/host");
        socket->write(wireFrame({{"type", "chat"}, {"epoch", epoch}, {"data", QString::fromLatin1(data.toBase64())}}));
        if (!accepted) {
            QVERIFY(waitForEvents(socket, &QSslSocket::disconnected, [&] { return socket->state() == QAbstractSocket::UnconnectedState; }));
            QVERIFY(!client.channel.chatReady()); return;
        }
        // A supported roster after the extension proves both frames were parsed.
        socket->write(wireFrame({{"type", "roster"}, {"host", identity.id()}, {"members", QJsonArray{
            QJsonObject{{"id", identity.id()}, {"name", "Future host"}, {"available", true}, {"muted", false}}}}}));
        QVERIFY(waitForEvents(&client.channel, &LocalChannel::participantsChanged, [&] { return client.channel.participants().size() == 1; }));
        QCOMPARE(participant(client.channel, identity.id()).value("name").toString(), QString("Future host"));
        QVERIFY(client.channel.chatReady());
        if (payload.value("kind") == "error" || payload.value("kind") == "imageError") {
            const auto source = payload.value("error").toString();
            const auto expected = source.contains(QChar::Null) ? source : LocalChannel::tr(source.toUtf8().constData());
            if (language != "en" && source == "Invalid chat timestamp.") QVERIFY(expected != source);
            else if (source.startsWith("Peer extension")) QCOMPARE(expected, source);
            QCOMPARE(client.channel.chatError(), expected);
            socket->write(wireFrame({{"type", "chatKey"}, {"key", QString::fromLatin1(key.toBase64())}, {"epoch", epoch}, {"now", 1000}}));
            QVERIFY(waitForEvents(&client.channel, &LocalChannel::chatChanged, [&] { return client.channel.chatError().isEmpty(); }));
            QVERIFY(client.channel.chatReady());
        } else QVERIFY(client.channel.chatError().isEmpty());
        if (payload.value("kind") == "message") {
            QCOMPARE(client.channel.messages().size(), 1);
            QCOMPARE(client.channel.messages().first().toMap().value("text").toString(), QString("Still compatible"));
            QCOMPARE(notifications.size(), payload.value("record").toObject().value("event").toObject().value("kind") == "announcement" ? 1 : 0);
        }
    }
    void liveChatKeepsSequenceOrderAndRejectsConflictingReplay() {
        QTemporaryDir dir; Device client(dir.filePath("client"), "Reader");
        const auto identity = TlsIdentity::create();
        auto configuration = identity.configuration(); configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.openChat(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable() > 4); socket->readAll();
        const auto key = TlsIdentity::newKey();
        const auto epoch = QUuid::createUuid().toString(QUuid::WithoutBraces);
        socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
        socket->write(wireFrame({{"type", "chatKey"}, {"key", QString::fromLatin1(key.toBase64())}, {"epoch", epoch}, {"now", 1000}}));
        QTRY_VERIFY(client.channel.chatReady());
        const auto send = [&](const QJsonObject& record) {
            const auto data = TlsIdentity::seal(QJsonDocument(QJsonObject{{"kind", "message"}, {"record", record}, {"now", 1000}})
                .toJson(QJsonDocument::Compact), key, "SquadSpeak/chat/v1/" + identity.id().toUtf8() + '/' + epoch.toUtf8() + "/host");
            return socket->write(wireFrame({{"type", "chat"}, {"epoch", epoch}, {"data", QString::fromLatin1(data.toBase64())}})) > 0;
        };
        QJsonObject replay;
        for (const auto sequence : {3, 1, 2}) {
            replay = {{"sender", identity.id()}, {"name", "Writer"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)},
                {"text", QString::number(sequence)}, {"created", 1000}, {"expires", 1000 + ChatHistory::lifetime}, {"sequence", sequence}};
            QVERIFY(send(replay));
        }
        QTRY_COMPARE(client.channel.messages().size(), 3);
        for (int i = 0; i < 3; ++i) QCOMPARE(client.channel.messages().at(i).toMap().value("sequence").toInt(), i + 1);
        replay.insert("name", "Renamed writer"); QVERIFY(send(replay));
        QTRY_COMPARE(client.channel.messages().at(1).toMap().value("name").toString(), QString("Renamed writer"));
        QCOMPARE(client.channel.messages().size(), 3);
        replay.insert("text", "Changed content with the same sequence"); QVERIFY(send(replay));
        QTRY_COMPARE(socket->state(), QAbstractSocket::UnconnectedState);
        QVERIFY(!client.channel.chatReady());
        QVERIFY(client.channel.chatError().contains("Conflicting chat order"));
    }
#if SQUADSPEAK_RADIO_ENABLED
    void homeRadioPlaysWithoutOpeningTheMicrophoneAndLeavesWithTheOffice() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), other(dir.filePath("other"),"Other");
        QVERIFY(host.listenWithUdp());
        QVariantList playbackSources;
        QObject receiver;
        connect(&host.channel,&LocalChannel::participantsChanged,&receiver,[&] {
            playbackSources=host.channel.audioSources();
        });
        std::optional<QVariantList> firstPlayback;
        connect(&host.channel,&LocalChannel::chatChanged,&receiver,[&] {
            if (!firstPlayback && host.channel.chatReady()) firstPlayback = playbackSources;
        });
        QVERIFY(host.channel.setMusicState("Station","playing",true));
        QVERIFY(host.channel.initialize());
        QTRY_VERIFY(host.channel.chatReady() && !host.channel.office().isEmpty());
        QVERIFY(firstPlayback.has_value());
        QCOMPARE(*firstPlayback,host.channel.audioSources());
        QVERIFY(!host.channel.joined());
        QCOMPARE(host.channel.microphoneMode(), squad::MicrophoneMode::Off);
        QSignalSpy packets(&host.channel,&LocalChannel::audioReceived);
        const auto packet=voicePacket(220);
        QVERIFY(host.channel.sendMusic(packet));
        QTRY_COMPARE_WITH_TIMEOUT(packets.size(),1,1200);
        QCOMPARE(packets.first().first().toString(),host.channel.musicId());
        QCOMPARE(packets.first().at(1).toByteArray(),packet);
        QCOMPARE(playbackSources,host.channel.audioSources());
        QCOMPARE(playbackSources.size(),1);
        QVERIFY(playbackSources.first().toMap()["music"].toBool());
        QVERIFY(host.channel.participants().isEmpty());
        QVERIFY(other.listenWithUdp());
        QVERIFY(other.channel.decide(host.channel.ownId(),true));
        QVERIFY(host.joinAndWait(other.channel));
        packets.clear();
        QVERIFY(host.channel.sendMusic(packet));
        QTest::qWait(120);
        QVERIFY(packets.isEmpty());
        QVERIFY(host.channel.leave());
        QVERIFY(host.channel.openSavedChat(host.channel.ownId()));
        QTRY_VERIFY(host.channel.chatReady());
        QCOMPARE(playbackSources,host.channel.audioSources());
        QVERIFY(host.channel.sendMusic(packet));
        QTRY_COMPARE(packets.size(),1);
    }

    void lateRadioListenerHearsTheRunningStationAfterRejoining() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Listener");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QVERIFY(host.channel.setMusicState("Station","playing",true));
        const auto packet=voicePacket(220);
        QVERIFY(host.channel.sendMusic(packet));
        QSignalSpy packets(&guest.channel,&LocalChannel::audioReceived);
        for(int visit=0;visit<2;++visit) {
            QVERIFY(guest.joinAndWait(host.channel));
            const auto listening=[&] {
                for (const auto& member:guest.channel.audioSources())
                    if(member.toMap()["id"]==host.channel.musicId())return !member.toMap()["muted"].toBool();
                return false;
            };
            QTRY_VERIFY(listening());
            packets.clear();
            QTimer station;
            connect(&station,&QTimer::timeout,&host.channel,[&] { host.channel.sendMusic(packet); });
            station.start(20);
            QTRY_VERIFY_WITH_TIMEOUT(!packets.isEmpty(),1800);
            station.stop();
            QCOMPARE(packets.first().first().toString(),host.channel.musicId());
            QCOMPARE(packets.first().at(1).toByteArray(),packet);
            QVERIFY(guest.channel.leave());
            QVERIFY(!guest.channel.joined());
        }
    }

    void radioResumesWhenScreenAudioIsSilent() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Screen owner"), guest(dir.filePath("guest"), "Listener");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(guest.joinAndWait(host.channel));
        QVERIFY(host.channel.setMusicState("Station", "playing", true));
        const auto music = voicePacket(220);
        squad::VoiceMixer screenEncoder(2);
        std::array<float, 1920> samples{};
        const auto silence = screenEncoder.encode(samples, 48000).first();
        for (size_t i=0;i<960;++i)
            samples[2*i] = samples[2*i+1] = float(.2 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
        const auto audible = screenEncoder.encode(samples, 48000).first();
        const auto audibleLevel = screenEncoder.transmitLevel();
        samples.fill(0);
        QSignalSpy packets(&guest.channel, &LocalChannel::audioReceived);
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(host.channel.sendMusic(music));
        QTRY_COMPARE(packets.size(), 1);
        QCOMPARE(packets.last().at(1).toByteArray(), music);
        QVERIFY(host.channel.setScreenAudio(true));
        QVERIFY(host.channel.sendScreenAudio(silence, 0));
        QVERIFY(host.channel.sendMusic(music));
        QTRY_COMPARE(packets.size(), 2);
        QCOMPARE(packets.last().at(1).toByteArray(), music);
        QVERIFY(host.channel.sendScreenAudio(audible, audibleLevel));
        QTRY_COMPARE(packets.size(), 3);
        QCOMPARE(packets.last().at(1).toByteArray(), audible);
        QVERIFY(!host.channel.sendMusic(music));
        for (int i=0;i<55;++i) {
            const auto packet = screenEncoder.encode(samples, 48000).first();
            QVERIFY(host.channel.sendScreenAudio(packet, screenEncoder.transmitLevel()));
            QTest::qWait(20);
        }
        QVERIFY(host.channel.sendMusic(music));
        QTRY_VERIFY(packets.size() >= 4);
        QTRY_COMPARE(packets.last().at(1).toByteArray(), music);
        QVERIFY(host.channel.sendScreenAudio(audible, audibleLevel));
        QVERIFY(!host.channel.sendMusic(music));
        // A paused or suspended capture may stop delivering even silent frames.
        QTest::qWait(550);
        QVERIFY(host.channel.sendMusic(music));
        QVERIFY(host.channel.sendScreenAudio(audible, audibleLevel));
        QVERIFY(!host.channel.sendMusic(music));
        QVERIFY(host.channel.setScreenAudio(false));
        QVERIFY(host.channel.sendMusic(music));
    }

#endif
    void screenAudioFollowsVoiceOrExplicitViewerAndNeverPreview() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Screen owner"), other(dir.filePath("other"), "Other host"),
            voice(dir.filePath("voice"), "Listener"), viewer(dir.filePath("viewer"), "Viewer"),
            preview(dir.filePath("preview"), "Preview"), pending(dir.filePath("pending"), "Pending");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(other.channel.listen(QHostAddress::LocalHost));
        QVERIFY(!host.channel.setScreenAudio(true));
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(other.channel.decide(viewer.channel.ownId(), true));
        QVERIFY(viewer.joinAndWait(other.channel));
        for (auto* device : {&voice, &viewer, &preview}) {
            QVERIFY(host.channel.decide(device->channel.ownId(), true));
            QVERIFY(device->channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
            QTRY_VERIFY(device->channel.chatReady());
            QTRY_VERIFY(device->channel.screenInfo(host.channel.ownId()).value("available").toBool());
        }
        QVERIFY(voice.joinAndWait(host.channel));
        // The host can reconnect to its own TLS endpoint with its own device
        // identity. It must not receive its own system-audio relay.
        QVERIFY(host.joinAndWait(host.channel));
        QVERIFY(pending.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        QVERIFY(!pending.channel.watchScreen(host.channel.ownId(), true, 0, true));
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), true, 0, true));
        QVERIFY(preview.channel.watchScreen(host.channel.ownId(), true, 3, false));
        QTRY_COMPARE(viewer.channel.screenInfo(host.channel.ownId()).value("tier").toInt(), 1);
        QTRY_COMPARE(preview.channel.screenInfo(host.channel.ownId()).value("tier").toInt(), 3);
        squad::VoiceMixer encoder, decoder;
        std::array<float, 960> samples{};
        for (size_t i = 0; i < samples.size(); ++i)
            samples[i] = float(0.1 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
        const auto packet = encoder.encode(samples, 48000).first();
        QVERIFY(!host.channel.sendScreenAudio(packet));
        QVERIFY(host.channel.setScreenAudio(true));
        const auto hasScreenAudio = [&](const Device& device) {
            const auto sources = device.channel.audioSources();
            return std::any_of(sources.cbegin(), sources.cend(), [&](const auto& source) {
                const auto member = source.toMap();
                return member.value("id").toString() == host.channel.musicId() && member.value("musicActive").toBool();
            });
        };
        QTRY_VERIFY(hasScreenAudio(voice)); QTRY_VERIFY(hasScreenAudio(viewer));
        QVERIFY(!hasScreenAudio(preview));
        QSignalSpy hostPackets(&host.channel, &LocalChannel::audioReceived),
            voicePackets(&voice.channel, &LocalChannel::audioReceived), viewerPackets(&viewer.channel, &LocalChannel::audioReceived),
            previewPackets(&preview.channel, &LocalChannel::audioReceived), pendingPackets(&pending.channel, &LocalChannel::audioReceived);
        QVERIFY(host.channel.sendScreenAudio(packet));
        QTRY_COMPARE(voicePackets.size(), 1); QTRY_COMPARE(viewerPackets.size(), 1);
        QTest::qWait(50); QCOMPARE(hostPackets.size(), 0);
        QCOMPARE(viewerPackets.first().at(0).toString(), host.channel.musicId());
        QVERIFY(decoder.receive(host.channel.musicId(), viewerPackets.first().at(1).toByteArray(), 0));
        QCOMPARE(previewPackets.size(), 0); QCOMPARE(pendingPackets.size(), 0);
        // Closing the separate window keeps its preview, but stops audio from
        // that channel while the viewer still speaks in the other channel.
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), true, 3, false));
        QTRY_COMPARE(viewer.channel.screenInfo(host.channel.ownId()).value("tier").toInt(), 3);
        QVERIFY(!hasScreenAudio(viewer));
        QVERIFY(host.channel.sendScreenAudio(packet)); QTRY_COMPARE(voicePackets.size(), 2);
        QTest::qWait(50); QCOMPARE(viewerPackets.size(), 1);
        QCOMPARE(viewer.channel.joinedHostId(), other.channel.ownId());
        // A preview is audible once its own channel becomes the voice channel.
        QVERIFY(preview.joinAndWait(host.channel));
        QTRY_VERIFY(hasScreenAudio(preview));
        QVERIFY(host.channel.sendScreenAudio(packet)); QTRY_COMPARE(previewPackets.size(), 1);
        QVERIFY(!host.channel.sendScreenAudio({}));
        QVERIFY(!host.channel.sendScreenAudio(QByteArray(4001, 'x')));
        QVERIFY(host.channel.setScreenAudio(false));
        QVERIFY(!host.channel.sendScreenAudio(packet));
        QVERIFY(host.channel.screenSharing());
        QTRY_VERIFY(!hasScreenAudio(preview));
        QVERIFY(host.channel.setScreenSharing(false));
        QVERIFY(!host.channel.setScreenAudio(true));
    }
    void screenOnlyViewerReceivesUdpAudioWithoutPersonalParticipation_data() {
        QTest::addColumn<bool>("reducedQuality");
        QTest::addColumn<bool>("lostFirstFrame");
        QTest::newRow("normal") << false << false;
        QTest::newRow("reduced-quality") << true << false;
        QTest::newRow("lost-first-frame") << false << true;
    }
    void screenOnlyViewerReceivesUdpAudioWithoutPersonalParticipation() {
        QFETCH(bool, reducedQuality);
        QFETCH(bool, lostFirstFrame);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), viewer(dir.filePath("viewer"), "Viewer");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.setScreenSharing(true)); QVERIFY(host.channel.setScreenAudio(true));
        DelayedLink link(host.channel.port()); link.udpDelay = 0;
        QVERIFY(host.channel.decide(viewer.channel.ownId(), true));
        QVERIFY(viewer.channel.openChat(host.channel.ownId(), "127.0.0.1", link.port()));
        QTRY_VERIFY(viewer.channel.screenInfo(host.channel.ownId()).value("available").toBool());
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), true, 0, true));
        QTRY_COMPARE(viewer.channel.screenInfo(host.channel.ownId()).value("tier").toInt(), 1);
        squad::VoiceMixer encoder;
        std::array<float, 960> samples{};
        QSet<QByteArray> originals;
        const auto encode = [&] {
            const auto packet = encoder.encode(samples, 48000).first();
            originals.insert(packet);
            return packet;
        };
        int received = 0;
        bool transcoded = false;
        int error = 0;
        const std::unique_ptr<OpusDecoder, decltype(&opus_decoder_destroy)> decoder(
            opus_decoder_create(48000, 1, &error), opus_decoder_destroy);
        QVERIFY(decoder && error == OPUS_OK);
        QObject reception;
        connect(&viewer.channel, &LocalChannel::audioReceived, &reception, [&](const QString& id, const QByteArray& packet) {
            if (id != host.channel.musicId()) return;
            if (!originals.contains(packet)) transcoded = true;
            std::array<float, 960> samples{};
            QCOMPARE(opus_decode_float(decoder.get(), reinterpret_cast<const unsigned char*>(packet.constData()),
                int(packet.size()), samples.data(), int(samples.size()), 0), 960);
            // Adaptation may re-encode Opus. Check audible content rather than
            // requiring the original compressed bytes to survive the relay.
            const auto energy = std::inner_product(samples.begin(), samples.end(), samples.begin(), 0.0);
            if (energy > 0.1) ++received;
        });
        QTimer producer; producer.setInterval(20);
        connect(&producer, &QTimer::timeout, this, [&] { QVERIFY(host.channel.sendScreenAudio(encode())); });
        producer.start();
        if (reducedQuality) {
            link.audioDropEvery = 2;
            QVERIFY(waitForEvents(&viewer.channel, &LocalChannel::audioReceived, [&] { return transcoded; }, 10000));
            link.audioDropEvery = 0;
        }
        const int warmupDatagrams = link.audioDatagrams;
        QTRY_VERIFY_WITH_TIMEOUT(link.audioDatagrams > warmupDatagrams + 5, 5000); producer.stop();
        // Keep reliable traffic held until audio arrives. Prove UDP delivery
        // directly, without racing scheduler jitter against a second timeout.
        link.holdReliable = true;
        // Keep encoder history continuous across silence and the audible marker.
        // Splicing a fresh encoder here creates an artificial codec discontinuity.
        for (size_t i = 0; i < samples.size(); ++i)
            samples[i] = float(0.2 * std::sin(2 * std::numbers::pi * 880 * i / 48000));
        const auto marker = encode();
        const auto beforeMarker = link.audioDatagrams;
        if (lostFirstFrame) link.audioDropEvery = 1;
        QVERIFY(host.channel.sendScreenAudio(marker));
        producer.start();
        if (lostFirstFrame) {
            QTRY_VERIFY(link.audioDatagrams > beforeMarker);
            link.audioDropEvery = 0;
        }
        // Audio is a stream over a lossy transport. A missing first frame must
        // not make the routing contract depend on one guaranteed datagram.
        QVERIFY(waitForEvents(&viewer.channel, &LocalChannel::audioReceived, [&] { return received >= 3; }));
        producer.stop();
        QVERIFY(!viewer.channel.joined()); QVERIFY(!viewer.channel.sendAudio(marker));
        QVERIFY(viewer.channel.chatReady());
        link.holdReliable = false;
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), false));
        const auto beforeClosed = received;
        QVERIFY(host.channel.sendScreenAudio(marker)); QTest::qWait(100); QCOMPARE(received, beforeClosed);
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), true, 0, true));
        QTRY_COMPARE(viewer.channel.screenInfo(host.channel.ownId()).value("tier").toInt(), 1);
        producer.start();
        QVERIFY(waitForEvents(&viewer.channel, &LocalChannel::audioReceived, [&] { return received >= beforeClosed + 3; }));
        producer.stop();
        QVERIFY(!viewer.channel.joined());
    }
    void screenAudioRequiresNegotiatedAndValidViewerRequests_data() {
        QTest::addColumn<QString>("scenario");
        for (const auto* scenario : {"enabled", "preview", "legacy-control", "legacy-viewer", "no-capabilities",
                                    "invalid-hello", "invalid-limit"})
            QTest::newRow(scenario) << QString::fromLatin1(scenario);
    }
    void screenAudioRequiresNegotiatedAndValidViewerRequests() {
        QFETCH(QString, scenario);
        QTemporaryDir dir; Device host(dir.filePath("host"), "Owner");
        const auto identity = TlsIdentity::create();
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(host.channel.setScreenAudio(true));
        QVERIFY(host.channel.decide(identity.id(), true));
        QByteArray incoming;
        QSslSocket control, media;
        for (auto* socket : {&control, &media}) {
            socket->setSslConfiguration(identity.configuration());
            connect(socket, &QSslSocket::sslErrors, socket,
                [socket](const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        }
        connect(&control, &QSslSocket::readyRead, &control, [&] { incoming += control.readAll(); });
        control.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(control.isEncrypted());
        QJsonArray capabilities{"screen-share", "screen-audio"};
        QJsonObject hello{{"type", "hello"}, {"version", 1}, {"name", "Viewer"},
            {"available", true}, {"muted", true}, {"observer", true}, {"capabilities", capabilities}};
        if (scenario == "legacy-control") hello.insert("capabilities", QJsonArray{"screen-share"});
        if (scenario == "no-capabilities") hello.remove("capabilities");
        control.write(wireFrame(hello));
        QTRY_VERIFY(incoming.contains("\"accepted\""));
        media.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(media.isEncrypted());
        QJsonObject request{{"type", "screenHello"}, {"version", 1}, {"minimumTier", 3},
            {"audio", scenario != "preview"}, {"capabilities", capabilities}};
        if (scenario == "legacy-viewer") request.insert("capabilities", QJsonArray{"screen-share"});
        if (scenario == "no-capabilities") request.remove("capabilities");
        if (scenario == "invalid-hello") request.insert("audio", "true");
        media.write(wireFrame(request));
        if (scenario == "invalid-hello") QTRY_COMPARE(media.state(), QAbstractSocket::UnconnectedState);
        else {
            QTRY_COMPARE(host.channel.screenTiers(), QSet<int>{3});
            if (scenario == "invalid-limit") {
                media.write(wireFrame({{"type", "screenLimit"}, {"minimumTier", 3}, {"audio", 1}}));
                QTRY_COMPARE(media.state(), QAbstractSocket::UnconnectedState);
            }
        }
        squad::VoiceMixer encoder;
        const std::array<float, 960> samples{};
        const auto packet = encoder.encode(samples, 48000).first();
        QVERIFY(host.channel.sendScreenAudio(packet));
        control.write(wireFrame({{"type", "ping"}}));
        // A later reply on the same TLS stream proves all prior audio was read.
        QTRY_VERIFY(incoming.contains("\"type\":\"pong\""));
        QCOMPARE(incoming.contains("\"type\":\"screenAudio\""), scenario == "enabled");
        QCOMPARE(control.state(), QAbstractSocket::ConnectedState);
        if (scenario == "enabled") {
            media.abort(); QTRY_VERIFY(host.channel.screenTiers().isEmpty());
            incoming.clear();
            QVERIFY(host.channel.sendScreenAudio(packet));
            control.write(wireFrame({{"type", "ping"}}));
            QTRY_VERIFY(incoming.contains("\"type\":\"pong\""));
            QVERIFY(!incoming.contains("\"type\":\"screenAudio\""));
        }
    }
    void mediaAdmissionExceeds64AcrossOwnedChannels() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto secondId = host.channel.addOwnedChannel("Second");
        auto* second = host.channel.ownChannel(secondId); QVERIFY(second);
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(!second->setScreenSharing(true));
        QVERIFY(host.channel.setScreenSharing(false));
        QVERIFY(second->setScreenSharing(true));
        QVERIFY(!host.channel.setScreenSharing(true));
        std::vector<std::unique_ptr<Device>> clients;
        for (int n = 0; n < 72; ++n) {
            auto device = std::make_unique<Device>(dir.filePath(QString::number(n)), QString("Member %1").arg(n));
            QVERIFY(host.channel.decide(device->channel.ownId(), true));
            QVERIFY(second->decide(device->channel.ownId(), true));
            clients.push_back(std::move(device));
        }
        const auto address = QString("localhost:%1").arg(host.channel.port());
        // Resolve channel-to-device identities before the simultaneous join.
        // Discovery overload has a separate pending-admission contract.
        for (const auto& client : clients) {
            QVERIFY(client->channel.openAddress(address));
            QTRY_VERIFY_WITH_TIMEOUT(!client->channel.directBusy(), 15000);
            const auto hosts = client->channel.hosts();
            QVERIFY(std::any_of(hosts.begin(), hosts.end(), [&](const auto& value) {
                const auto entry = value.toMap();
                return entry.value("id") == secondId && entry.value("deviceId") == host.channel.ownId();
            }));
        }
        for (int n = 0; n < 64; ++n)
            QVERIFY(clients[size_t(n)]->channel.join(n % 2 ? secondId : host.channel.ownId(), "localhost", host.channel.port()));
        QTRY_COMPARE_WITH_TIMEOUT(host.channel.hostParticipants().size(), 32, 15000);
        QTRY_COMPARE_WITH_TIMEOUT(second->hostParticipants().size(), 32, 15000);
        // The preceding participant milestones use the same bounded 15-second
        // admission budget. Individual client notifications may arrive after
        // the aggregate host roster is already complete on native runners.
        for (int n = 0; n < 64; ++n)
            QTRY_VERIFY_WITH_TIMEOUT(clients[size_t(n)]->channel.joined(), 15000);
        auto& overflow = clients[64]->channel;
        QVERIFY(overflow.openChat(secondId, "localhost", host.channel.port()));
        QTRY_VERIFY(overflow.chatReady());
        QTRY_VERIFY(overflow.screenInfo(secondId).value("available").toBool());
        QVERIFY(overflow.watchScreen(secondId, true));
        QTRY_COMPARE(overflow.screenInfo(secondId).value("tier").toInt(), 1);
        QVERIFY(overflow.chatReady());
        QVERIFY(overflow.join(host.channel.ownId(), "localhost", host.channel.port()));
        QTRY_VERIFY_WITH_TIMEOUT(overflow.joined(), 15000);
        QCOMPARE(host.channel.hostParticipants().size(), 33);
        QCOMPARE(second->hostParticipants().size(), 32);
        const auto longName = QString::fromUcs4(U"🌊").repeated(64);
        for (int n = 0; n < 65; ++n) {
            const auto& client = clients[size_t(n)];
            QVERIFY(client->session.setUserName(longName));
            if (client->channel.joinedHostId() != host.channel.ownId()) {
                QVERIFY(client->channel.join(host.channel.ownId(), "localhost", host.channel.port()));
                QTRY_VERIFY_WITH_TIMEOUT(client->channel.joined(), 15000);
            }
        }
        for (int n = 65; n < 72; ++n) {
            const auto& client = clients[size_t(n)];
            QVERIFY(client->session.setUserName(longName));
            QVERIFY(client->join(host.channel));
            QTRY_VERIFY_WITH_TIMEOUT(client->channel.joined(), 15000);
        }
        QTRY_COMPARE_WITH_TIMEOUT(clients.back()->channel.participants().size(), 72, 15000);
        QVERIFY(clients.front()->channel.joined());
        QTRY_VERIFY(clients.back()->channel.chatReady());
        QVERIFY(clients.back()->channel.sendChat("Large roster still has working chat"));
        QTRY_VERIFY(!clients.back()->channel.chatPending());
        // Move one listener back to verify isolation between owned channels.
        QVERIFY(clients[1]->channel.join(secondId, "localhost", host.channel.port()));
        QVERIFY2(waitForVoiceJoin(clients[1]->channel, secondId), qPrintable(clients[1]->channel.status()));
        QSignalSpy same(&clients[4]->channel, &LocalChannel::audioReceived), other(&clients[1]->channel, &LocalChannel::audioReceived);
        QVERIFY(clients[2]->session.setMuted(false));
        QTRY_VERIFY(!participant(clients[4]->channel, clients[2]->channel.ownId()).value("muted", true).toBool());
        squad::VoiceMixer encoder;
        std::array<float, 960> samples{};
        for (size_t n = 0; n < samples.size(); ++n) samples[n] = float(0.1 * std::sin(2 * std::numbers::pi * 440 * n / 48000));
        const auto packet = encoder.encode(samples, 48000).first();
        QVERIFY(clients[2]->channel.sendAudio(packet));
        QTRY_COMPARE(same.size(), 1); QCOMPARE(other.size(), 0);
        QVERIFY(host.session.setSupporterEnabled(false));
        QVERIFY(second->hosting()); QVERIFY(clients[1]->channel.joined());
        QVERIFY(host.channel.hosting()); QVERIFY(clients[2]->channel.joined());
#endif
    }
    void encoderOverloadProtectsMediaAcrossOwnedChannels() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto secondId = host.channel.addOwnedChannel("Second");
        auto* second = host.channel.ownChannel(secondId); QVERIFY(second);
        QVERIFY(joinSavedVoice(host.channel, host.channel.ownId()));
        QVERIFY(second->setScreenSharing(true));
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        QVERIFY(second->decide(guest.channel.ownId(), true));
        QVERIFY(guest.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!guest.channel.directBusy());
        QVERIFY(guest.channel.openChat(secondId, "localhost", host.channel.port())); QTRY_VERIFY(guest.channel.chatReady());
        QTRY_VERIFY(guest.channel.screenInfo(secondId).value("available").toBool());
        QVERIFY(second->reportScreenEncodeTime(1200));
        QVERIFY(guest.channel.watchScreen(secondId, true));
        QTRY_COMPARE(guest.channel.screenInfo(secondId).value("status").toString(), QString("busy"));
        QVERIFY(guest.channel.sendChat("Text remains available")); QTRY_VERIFY(!guest.channel.chatPending());
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.status().contains("busy"));
        QVERIFY(!guest.channel.joined()); QVERIFY(host.channel.joined());
        QTimer retry;
        connect(&retry, &QTimer::timeout, &guest.channel, [&] { if (!guest.channel.joined()) guest.join(host.channel); });
        retry.start(250); QTRY_VERIFY_WITH_TIMEOUT(guest.channel.joined(), 10000); retry.stop();
        QVERIFY(guest.channel.watchScreen(secondId, true));
        QTRY_COMPARE(guest.channel.screenInfo(secondId).value("tier").toInt(), 1);
        QVERIFY(host.channel.joined());
#endif
    }

    void ownedChannelsCanJoinWithoutPreviouslyOpeningChat() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = host.channel.addOwnedChannel("Second");
        QVERIFY(!id.isEmpty());
        QVERIFY(joinSavedVoice(host.channel, id));
        QVERIFY(host.channel.ownChannel(id)->hostClients().size() == 1);
#endif
    }
    void secondaryChannelGrantsDeviceControlWithoutDuplicateOffers() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Controller");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = host.channel.addOwnedChannel("Second");
        auto* second = host.channel.ownChannel(id); QVERIFY(second);
        QVERIFY(client.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!client.channel.directBusy());
        QVERIFY(second->decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(id, "localhost", host.channel.port()));
        QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(second->setRemotePermission(client.channel.ownId(), true));
        QTRY_COMPARE(client.channel.remoteOffers().size(), 1);
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(host.channel.ownId(), "localhost", host.channel.port()));
        QTRY_VERIFY(client.channel.chatReady());
        QCOMPARE(client.channel.remoteOffers().size(), 1);
        QVERIFY(client.channel.chooseRemoteOffer(id));
        QTRY_VERIFY(client.channel.controlConnected());
        QVERIFY(client.channel.setRemoteMode(true));
        QTRY_VERIFY(client.channel.remoteAllowed());
        QVERIFY(client.channel.remoteAction("mute", {{"value", false}}));
        QTRY_VERIFY(!host.session.muted());
        QVERIFY(client.channel.remoteAction("join", {{"hostId", id}}));
        QVERIFY(waitForVoiceJoin(host.channel, id));
        QVERIFY(client.channel.remoteAction("openChat", {{"hostId", id}}));
        QTRY_COMPARE(client.channel.remoteView().value("chatHostId").toString(), id);
        QVERIFY(client.channel.removeChannel(host.channel.ownId()));
        QVERIFY(host.channel.setRemotePermission(client.channel.ownId(), false));
        QTRY_VERIFY(client.channel.remoteOffers().isEmpty());
        QTRY_VERIFY(!client.channel.controlConnected());
#endif
    }
    void ownedChannelsSharePasswordWorkAndReleaseRemovedJobs() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto first = host.channel.addOwnedChannel("First");
        const auto second = host.channel.addOwnedChannel("Second");
        QVERIFY(!first.isEmpty()); QVERIFY(!second.isEmpty());
        auto* a = host.channel.ownChannel(first);
        auto* b = host.channel.ownChannel(second);
        QVERIFY(a->setHostPassword("first-password"));
        QVERIFY(b->setHostPassword("second-password"));
        QVERIFY(!host.channel.setHostPassword("busy-password"));
        QVERIFY(host.channel.removeOwnedChannel(first));
        QTRY_VERIFY(!b->passwordBusy());
        QVERIFY(host.channel.setHostPassword("after-removal"));
        QTRY_VERIFY(!host.channel.passwordBusy());
        QVERIFY(host.channel.passwordProtected());
#endif
    }
    void ownedChannelsShareImageUploadBudget_data() {
        QTest::addColumn<bool>("secondary");
        QTest::addColumn<bool>("invalidImage");
        QTest::newRow("main-after-disconnect") << false << false;
        QTest::newRow("secondary-after-disconnect") << true << false;
        QTest::newRow("main-after-decoder-error") << false << true;
        QTest::newRow("secondary-after-decoder-error") << true << true;
    }
    void ownedChannelsShareImageUploadBudget() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QFETCH(bool, secondary);
        QFETCH(bool, invalidImage);
        QTemporaryDir dir;
        constexpr qint64 now = 1700000000000;
        Device host(dir.filePath("host"), "Owner", TlsIdentity::create(), [] { return now; });
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto childId = host.channel.addOwnedChannel("Second");
        QVERIFY(!childId.isEmpty());
        auto* child = host.channel.ownChannel(childId);
        std::array<LocalChannel*, 5> channels{&host.channel, child, &host.channel, child,
            secondary ? child : &host.channel};
        std::array<TlsIdentity, 5> identities{TlsIdentity::create(), TlsIdentity::create(),
            TlsIdentity::create(), TlsIdentity::create(), TlsIdentity::create()};
        std::array<QByteArray, 5> incoming;
        std::array<QJsonObject, 5> keys;
        std::array<QList<QJsonObject>, 5> replies;
        std::array<QSslSocket, 5> sockets;
        for (size_t i = 0; i < sockets.size(); ++i) {
            QVERIFY(channels[i]->decide(identities[i].id(), true));
            auto& socket = sockets[i];
            socket.setSslConfiguration(identities[i].configuration());
            connect(&socket, &QSslSocket::sslErrors, &socket,
                [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
            connect(&socket, &QSslSocket::readyRead, &socket, [&, i] {
                auto& buffer = incoming[i];
                buffer += sockets[i].readAll();
                while (buffer.size() >= 4) {
                    const auto size = qFromBigEndian<quint32>(buffer.constData());
                    if (buffer.size() < size + 4) break;
                    const auto message = QJsonDocument::fromJson(buffer.mid(4, size)).object();
                    buffer.remove(0, size + 4);
                    if (message.value("type") == "chatKey") keys[i] = message;
                    if (message.value("type") != "chat") continue;
                    const auto context = "SquadSpeak/chat/v1/" + channels[i]->channelId().toUtf8()
                        + '/' + keys[i].value("epoch").toString().toUtf8() + "/host";
                    const auto plain = TlsIdentity::open(QByteArray::fromBase64(message.value("data").toString().toLatin1()),
                        QByteArray::fromBase64(keys[i].value("key").toString().toLatin1()), context);
                    replies[i].append(QJsonDocument::fromJson(plain).object());
                }
            });
            socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
            QTRY_VERIFY(socket.isEncrypted());
            socket.write(wireFrame({{"type", "hello"}, {"version", 1}, {"targetChannel", channels[i]->channelId()},
                {"name", "Uploader"}, {"available", true}, {"muted", true}, {"observer", true}}));
            QTRY_VERIFY(!keys[i].isEmpty());
        }
        const auto send = [&](size_t i, const QJsonObject& payload) {
            replies[i].clear();
            const auto epoch = keys[i].value("epoch").toString();
            const auto context = "SquadSpeak/chat/v1/" + channels[i]->channelId().toUtf8()
                + '/' + epoch.toUtf8() + '/' + identities[i].id().toUtf8();
            const auto sealed = TlsIdentity::seal(QJsonDocument(payload).toJson(QJsonDocument::Compact),
                QByteArray::fromBase64(keys[i].value("key").toString().toLatin1()), context);
            const auto frame = wireFrame({{"type", "chat"}, {"epoch", epoch}, {"data", QString::fromLatin1(sealed.toBase64())}});
            return sockets[i].write(frame) == frame.size();
        };
        const QByteArray invalid = "not an image";
        QImage image(8, 8, QImage::Format_RGB32); image.fill(Qt::blue);
        QByteArray png; QBuffer imageBuffer(&png);
        QVERIFY(imageBuffer.open(QIODevice::WriteOnly)); QVERIFY(image.save(&imageBuffer, "PNG"));
        const auto start = [&](const QByteArray& source) {
            return QJsonObject{{"kind", "imageStart"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)},
                {"issued", now}, {"size", source.size()},
                {"hash", QString::fromLatin1(QCryptographicHash::hash(source, QCryptographicHash::Sha256).toHex())}};
        };
        auto first = start(invalid);
        for (size_t i = 0; i < 4; ++i) {
            QVERIFY(send(i, i == 0 ? first : start(png)));
            QTRY_VERIFY(!replies[i].isEmpty());
            QCOMPARE(replies[i].last().value("kind").toString(), QString("imageOffset"));
        }
        // Replacing an unfinished upload keeps its existing slot.
        first = start(invalid);
        QVERIFY(send(0, first));
        QTRY_VERIFY(!replies[0].isEmpty());
        QCOMPARE(replies[0].last().value("kind").toString(), QString("imageOffset"));
        const auto fifth = start(png);
        QVERIFY(send(4, fifth));
        QTRY_VERIFY(!replies[4].isEmpty());
        QCOMPARE(replies[4].last().value("kind").toString(), QString("error"));
        QVERIFY(replies[4].last().value("error").toString().contains("Four images"));
        if (invalidImage) {
            QVERIFY(send(0, {{"kind", "imageChunk"}, {"request", first.value("request")},
                {"offset", 0}, {"data", QString::fromLatin1(invalid.toBase64())}}));
            QTRY_VERIFY(!replies[0].isEmpty());
            QCOMPARE(replies[0].last().value("kind").toString(), QString("error"));
        } else {
            const auto epoch = keys[4].value("epoch");
            sockets[0].abort();
            QTRY_COMPARE(host.channel.hostClients().size(), secondary ? 1 : 2);
            if (!secondary) QTRY_VERIFY(keys[4].value("epoch") != epoch);
        }
        QVERIFY(send(4, fifth));
        QTRY_VERIFY(!replies[4].isEmpty());
        QCOMPARE(replies[4].last().value("kind").toString(), QString("imageOffset"));
        QCOMPARE(replies[4].last().value("offset").toInt(), 0);
        QVERIFY(send(4, {{"kind", "imageChunk"}, {"request", fifth.value("request")},
            {"offset", 0}, {"data", QString::fromLatin1(png.toBase64())}}));
        QTRY_VERIFY(!replies[4].isEmpty());
        QCOMPARE(replies[4].last().value("kind").toString(), QString("message"));
        QCOMPARE(replies[4].last().value("record").toObject().value("image").toObject().value("width").toInt(), 8);
        QCOMPARE(sockets[4].state(), QAbstractSocket::ConnectedState);
#endif
    }
    void ownedChannelsShareOneEndpointButKeepAccessAndHistorySeparate() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = host.channel.addOwnedChannel("Second");
        QVERIFY(!id.isEmpty()); QVERIFY(id != host.channel.ownId());
        auto* second = host.channel.ownChannel(id);
        QVERIFY(second); QCOMPARE(second->ownId(), host.channel.ownId());
        QCOMPARE(second->port(), host.channel.port());
        QCOMPARE(host.channel.ownedChannels().size(), 2);
        QVERIFY(client.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!client.channel.directBusy());
        QCOMPARE(client.channel.availableHosts().size(), 2);
        QVERIFY(!client.channel.chatReady());
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(host.channel.ownId(), "localhost", host.channel.port()));
        QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(client.channel.sendChat("Only in the main channel"));
        QTRY_COMPARE(memberMessages(client.channel).size(), 1);
        QCOMPARE(client.channel.availableHosts().size(), 1);
        QSignalSpy events(&host.channel, &LocalChannel::channelEvent);
        QVERIFY(second->setHostPassword("separate-password"));
        QTRY_VERIFY(!second->passwordBusy()); QVERIFY(second->passwordProtected());
        QVERIFY(!host.channel.passwordProtected());
        QVERIFY(client.channel.openChat(id, "localhost", host.channel.port()));
        QTRY_VERIFY(client.channel.passwordRequired());
        QVERIFY(client.channel.submitPassword("separate-password", true));
        QTRY_COMPARE(second->requests().size(), 1);
        QCOMPARE(events.size(), 1);
        QCOMPARE(events.first().first().toString(), QString("request"));
        QCOMPARE(host.channel.requests().first().toMap().value("hostId").toString(), id);
        QVERIFY(!client.channel.chatReady());
        QVERIFY(second->decide(client.channel.ownId(), true));
        QTRY_VERIFY(client.channel.chatReady());
        QCOMPARE(memberMessages(client.channel).size(), 0);
        QVERIFY(client.channel.sendChat("Only in the second channel"));
        QTRY_COMPARE(memberMessages(client.channel).size(), 1);
        QVERIFY(client.channel.openSavedChat(host.channel.ownId()));
        QTRY_COMPARE(memberMessages(client.channel).size(), 1);
        QCOMPARE(memberMessages(client.channel).first().toMap().value("text").toString(), QString("Only in the main channel"));
        QVERIFY(second->setBlocked(client.channel.ownId(), true));
        QVERIFY(client.channel.chatReady());
        QTRY_COMPARE(second->hostClients().size(), 0);
        QCOMPARE(host.channel.hostClients().size(), 1);
#endif
    }
    void standardOwnChannelsIncludeTheMainChannel() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QCOMPARE(host.channel.ownedChannelLimit(), 3);
        const auto first = host.channel.addOwnedChannel("First");
        const auto second = host.channel.addOwnedChannel("Second");
        QVERIFY(!first.isEmpty()); QVERIFY(!second.isEmpty());
        QCOMPARE(host.channel.ownedChannels().size(), 3);
        QVERIFY(host.channel.addOwnedChannel("Too many").isEmpty());
        QVERIFY(host.channel.ownChannel(first)->hosting());
        QVERIFY(host.channel.removeOwnedChannel(first));
        QVERIFY(!host.channel.addOwnedChannel("Replacement").isEmpty());
    }
    void ownedChannelLimitExpiryRestartAndConfirmedRemoval() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        QString first, last;
        {
            Device host(dir.filePath("host"), "Owner", identity, clock);
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            QVERIFY(host.session.setSupporterEnabled(true));
            QCOMPARE(host.channel.ownedChannelLimit(), 32);
            for (int n = 0; n < 31; ++n) {
                last = host.channel.addOwnedChannel(QString("Channel %1").arg(n));
                QVERIFY(!last.isEmpty()); if (n == 0) first = last;
            }
            QCOMPARE(host.channel.ownedChannels().size(), 32);
            QVERIFY(host.channel.addOwnedChannel("One too many").isEmpty());
            QVERIFY(host.channel.ownChannel(first)->sendSystemMessage("Saved across expiry"));
            // Older clients reject directories containing more than ten entries.
            // Inspect the actual TLS identity response before using the new client.
            {
                const auto legacyIdentity = TlsIdentity::create();
                QSslSocket legacy;
                legacy.setSslConfiguration(legacyIdentity.configuration());
                connect(&legacy, &QSslSocket::sslErrors, &legacy, [&] { legacy.ignoreSslErrors(); });
                QByteArray incoming;
                QJsonObject response;
                connect(&legacy, &QSslSocket::readyRead, &legacy, [&] {
                    incoming += legacy.readAll();
                    if (incoming.size() < 4) return;
                    const auto size = qFromBigEndian<quint32>(incoming.constData());
                    if (incoming.size() >= size + 4)
                        response = QJsonDocument::fromJson(incoming.mid(4, size)).object();
                });
                legacy.connectToHostEncrypted("127.0.0.1", host.channel.port());
                QTRY_VERIFY(legacy.isEncrypted());
                legacy.write(wireFrame({{"type", "identify"}, {"version", 1}}));
                QTRY_VERIFY(!response.isEmpty());
                QCOMPARE(response.value("channels").toArray().size(), 10);
                QCOMPARE(response.value("moreChannels").toArray().size(), 22);
                QCOMPARE(response.value("channels").toArray().first().toObject().value("id").toString(), host.channel.ownId());
            }
            Device guest(dir.filePath("guest"), "Guest");
            QVERIFY(guest.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
            QTRY_VERIFY(!guest.channel.directBusy());
            QTRY_COMPARE(guest.channel.availableHosts().size(), 32);
            QVERIFY(!guest.channel.chatReady());
            QVERIFY(guest.channel.openChat(last, "localhost", host.channel.port()));
            QTRY_COMPARE(host.channel.ownChannel(last)->requests().size(), 1);
            QVERIFY(host.channel.ownChannel(last)->decide(guest.channel.ownId(), true));
            QTRY_VERIFY(guest.channel.chatReady());
            QVERIFY(host.session.setSupporterEnabled(false));
            QCOMPARE(host.channel.ownedChannelLimit(), 3);
            QVERIFY(host.channel.ownChannel(first)->hosting());
            QVERIFY(host.channel.ownChannel(last)->hosting());
            QVERIFY(host.channel.addOwnedChannel("Expired").isEmpty());
        }
        now += 365LL * 86400000;
        Device restored(dir.filePath("host"), "Owner", identity, clock);
        QVERIFY(restored.channel.listen(QHostAddress::LocalHost));
        QCOMPARE(restored.channel.ownedChannels().size(), 32);
        QVERIFY(restored.channel.ownChannel(first)->hosting());
        QVERIFY(!restored.channel.removeOwnedChannel(restored.channel.ownId()));
        QVERIFY(restored.channel.removeOwnedChannel(first));
        QCOMPARE(restored.channel.ownedChannels().size(), 31);
        QVERIFY(restored.channel.addOwnedChannel("Still full").isEmpty());
        QVERIFY(!restored.channel.ownChannel(first));
#endif
    }
    void ownedChannelRemovalFailureKeepsHistoryAvailable() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), reader(dir.filePath("reader"), "Reader");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = host.channel.addOwnedChannel("Retained history");
        auto* child = host.channel.ownChannel(id); QVERIFY(child);
        QVERIFY(reader.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!reader.channel.directBusy());
        QVERIFY(child->decide(reader.channel.ownId(), true));
        QVERIFY(reader.channel.openChat(id, "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(reader.channel.chatReady());
        QVERIFY(child->sendSystemMessage("Before removal"));
        QTRY_COMPARE(reader.channel.messages().size(), 1);
        const auto directory = dir.filePath("host.channel.hosts/") + id;
        QVERIFY(QDir().mkpath(directory + ".deleted/occupied"));
        QVERIFY(!host.channel.removeOwnedChannel(id));
        QVERIFY(child->hosting()); QVERIFY(reader.channel.chatReady());
        QVERIFY(child->sendSystemMessage("After failed preparation"));
        QTRY_COMPARE(reader.channel.messages().size(), 2);
        QVERIFY(QDir(directory + ".deleted").removeRecursively());
        const auto config = dir.filePath("host.channel");
        QVERIFY(QFile::rename(config, config + ".backup"));
        QVERIFY(QDir().mkpath(config));
        QVERIFY(!host.channel.removeOwnedChannel(id));
        QVERIFY(child->hosting()); QVERIFY(QFile::exists(directory + "/channel.json.chat.sqlite"));
        QVERIFY(child->sendSystemMessage("After failed settings save"));
        QTRY_COMPARE(reader.channel.messages().size(), 3);
        QVERIFY(QDir().rmdir(config)); QVERIFY(QFile::rename(config + ".backup", config));
        QVERIFY(host.channel.removeOwnedChannel(id));
        QVERIFY(!QFile::exists(directory)); QVERIFY(!QFile::exists(directory + ".deleted"));
        QVERIFY(host.channel.hosting());
#endif
    }
    void screenSocketHandoffPreservesBufferedMessages_data() {
        QTest::addColumn<bool>("fragmented");
        QTest::newRow("coalesced") << false;
        QTest::newRow("fragmented") << true;
    }
    void screenSocketHandoffPreservesBufferedMessages() {
        QFETCH(bool, fragmented);
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Viewer", identity);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(client.channel.chatReady());
        QSslSocket socket;
        socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket, [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        const auto frame = [](const QJsonObject& object) {
            const auto data = QJsonDocument(object).toJson(QJsonDocument::Compact);
            QByteArray result(4, '\0'); qToBigEndian<quint32>(quint32(data.size()), result.data());
            return result + data;
        };
        const auto hello = frame({{"type", "screenHello"}, {"version", 1}, {"capabilities", QJsonArray{"screen-share", "camera.v2"}}, {"futureField", QJsonObject{{"x", 1}}}});
        const auto limit = frame({{"type", "screenLimit"}, {"minimumTier", 3}});
        const auto first = hello + (fragmented ? limit.first(7) : limit);
        QCOMPARE(socket.write(first), first.size());
        if (fragmented) {
            QTRY_VERIFY(socket.bytesAvailable() > 0);
            const auto rest = limit.mid(7);
            QCOMPARE(socket.write(rest), rest.size());
        }
        QTRY_COMPARE(host.channel.screenTiers(), QSet<int>{3});
        const auto extension = frame({{"type", "cameraOffer"}, {"unknown", QJsonObject{{"future", true}}}})
            + frame({{"type", "screenLimit"}, {"minimumTier", 2}});
        QCOMPARE(socket.write(extension), extension.size());
        QTRY_COMPARE(host.channel.screenTiers(), QSet<int>{2});
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
        QCOMPARE(host.channel.hostClients().size(), 1);
        QVERIFY(client.channel.chatReady());
    }
    void futureScreenResponsesPreserveTheClientConnection_data() {
        QTest::addColumn<bool>("qualityFirst");
        QTest::addColumn<QJsonObject>("extension");
        QTest::addColumn<bool>("accepted");
        const QJsonObject future{{"type", "cameraOffer"}, {"futureField", true}};
        QTest::newRow("before-quality") << false << future << true;
        QTest::newRow("after-quality") << true << future << true;
        QTest::newRow("malformed-envelope") << false << QJsonObject{{"type", 42}} << false;
        QTest::newRow("invalid-known-message") << false << QJsonObject{{"type", "screenQuality"}, {"tier", 20}} << false;
    }
    void futureScreenResponsesPreserveTheClientConnection() {
        QFETCH(bool, qualityFirst); QFETCH(QJsonObject, extension); QFETCH(bool, accepted);
        QTemporaryDir dir; Device client(dir.filePath("client"), "Viewer");
        const auto identity = TlsIdentity::create();
        auto configuration = identity.configuration();
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* control = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(control);
        QTRY_VERIFY(control->bytesAvailable() > 4); control->readAll();
        control->write(wireFrame({{"type", "join"}, {"result", "accepted"}, {"capabilities", QJsonArray{"screen-share"}}})
            + wireFrame({{"type", "roster"}, {"host", identity.id()}, {"screen", true}, {"members", QJsonArray{}}}));
        QTRY_VERIFY(client.channel.screenView().value("available").toBool());
        QVERIFY(client.channel.watchScreen(identity.id(), true));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* media = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(media);
        QTRY_VERIFY(media->bytesAvailable() > 4); media->readAll();
        if (qualityFirst) {
            media->write(wireFrame({{"type", "screenQuality"}, {"tier", 1}}));
            QTRY_COMPARE(client.channel.screenView().value("tier").toInt(), 1);
        }
        QSignalSpy frames(&client.channel, &LocalChannel::screenFrameReceived);
        media->write(wireFrame(extension));
        if (!accepted) {
            QTRY_COMPARE(media->state(), QAbstractSocket::UnconnectedState);
            QCOMPARE(frames.size(), 0);
        } else {
            const QByteArray packet("next supported frame");
            const QJsonObject format{{"codec", "h264"}, {"width", 640}, {"height", 360}, {"extra", ""}};
            media->write(wireFrame({{"type", "screenQuality"}, {"tier", 2}})
                + wireFrame({{"type", "screenFrame"}, {"serial", 1}, {"size", packet.size()}, {"format", format}})
                + wireFrame({{"type", "screenChunk"}, {"serial", 1}, {"offset", 0}, {"data", QString::fromLatin1(packet.toBase64())}}));
            QTRY_COMPARE(frames.size(), 1);
            QCOMPARE(frames.first().at(3).toByteArray(), packet);
            QCOMPARE(client.channel.screenView().value("tier").toInt(), 2);
            QVERIFY(client.channel.acknowledgeScreen(identity.id(), 1, 1));
            QTRY_VERIFY(media->bytesAvailable() > 4);
            QCOMPARE(media->state(), QAbstractSocket::ConnectedState);
        }
        // Media extensions or invalid media must not close the control connection.
        control->write(wireFrame({{"type", "roster"}, {"host", identity.id()}, {"screen", false},
            {"members", QJsonArray{QJsonObject{{"id", identity.id()}, {"name", "Still connected"}, {"available", true}, {"muted", false}}}}}));
        QTRY_COMPARE(client.channel.participants().size(), 1);
        QCOMPARE(control->state(), QAbstractSocket::ConnectedState);
    }
    void screenDatagramValidationAndReassembly_data() {
        QTest::addColumn<QString>("scenario");
        for (const auto* value : {"reorder-duplicate", "replace-incomplete", "udp-range-unavailable", "unknown", "short-header", "oversize",
            "unaligned", "invalid-json", "invalid-format", "empty-metadata", "oversize-metadata", "missing-payload",
            "oversize-payload", "changing-size", "invalid-serial"})
            QTest::newRow(value) << QString(value);
    }
    void screenDatagramValidationAndReassembly() {
        QFETCH(QString, scenario);
        QTemporaryDir dir; Device client(dir.filePath("client"), "Viewer");
        const auto identity = TlsIdentity::create(); auto configuration = identity.configuration();
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        UdpRange occupiedRange;
        quint16 firstPort = 0;
        if (scenario == "udp-range-unavailable") {
            occupiedRange = reserveUdpRange(64, QHostAddress::LocalHost);
            QCOMPARE(occupiedRange.size(), 64u);
            firstPort = occupiedRange.front()->localPort();
        }
        // Hold both protocols until the real media transport takes over UDP.
        QUdpSocket reservation;
        QString endpointError;
        QVERIFY2(listenWithReservedUdp(server, reservation, &endpointError, firstPort), qPrintable(endpointError));
        for (const auto& socket : occupiedRange)
            QVERIFY(server.serverPort() != socket->localPort());
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* control = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(control);
        QTRY_VERIFY(control->bytesAvailable() > 4); control->readAll();
        control->write(wireFrame({{"type", "join"}, {"result", "accepted"}, {"capabilities", QJsonArray{"screen-share", "udp-screen"}}})
            + wireFrame({{"type", "roster"}, {"host", identity.id()}, {"screen", true}, {"members", QJsonArray{}}}));
        QTRY_VERIFY(client.channel.screenView().value("available").toBool());
        QVERIFY(client.channel.watchScreen(identity.id(), true)); QTRY_VERIFY(server.hasPendingConnections());
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable() > 4); socket->readAll();
        reservation.close();
        squad::MediaTransport transport(true, server.serverPort(), QHostAddress::LocalHost, 0, squad::MediaTransport::Medium::Data);
        connect(&transport, &squad::MediaTransport::signaling, socket, [socket](QJsonObject message) {
            message.insert("type", "screenMedia"); socket->write(wireFrame(message));
        });
        QByteArray signaling;
        connect(socket, &QSslSocket::readyRead, &transport, [&] {
            signaling += socket->readAll();
            while (signaling.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(signaling.constData());
                if (signaling.size() < size + 4) return;
                const auto message = QJsonDocument::fromJson(signaling.mid(4, size)).object(); signaling.remove(0, size + 4);
                if (message.value("type") == "screenMedia") QVERIFY(transport.receive(message));
            }
        });
        socket->write(wireFrame({{"type", "screenQuality"}, {"tier", 1}, {"udp", true}}));
        // MediaTransport retries an initially stalled UDP negotiation after
        // five seconds. Wait through that product-owned recovery once before
        // treating the authenticated local route as unavailable.
        QVERIFY(waitForEvents(&transport, &squad::MediaTransport::writable,
            [&] { return transport.udpActive(); }, 10000));
        QSignalSpy frames(&client.channel, &LocalChannel::screenFrameReceived);
        const auto sendDatagram = [&](const QByteArray& bytes) {
            bool sent = false;
            return waitForEvents(&transport, &squad::MediaTransport::writable,
                [&] { return sent || (sent = transport.sendDatagram(bytes)); }, 2000);
        };
        QJsonObject format{{"codec", "mpeg4"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        if (scenario == "invalid-format") format.insert("width", 99999);
        const auto metadata = scenario == "invalid-json" ? QByteArray("not JSON") : QJsonDocument(format).toJson(QJsonDocument::Compact);
        const QByteArray payload(scenario == "oversize-payload" ? 2 * 1024 * 1024 + 1 : 20000, 'p');
        QByteArray envelope(4, '\0'); qToBigEndian<quint32>(quint32(metadata.size()), envelope.data()); envelope += metadata; envelope += payload;
        const auto fragment = [&](quint64 serial, quint32 offset) {
            QByteArray bytes(20, '\0'); bytes.replace(0, 4, "SQVF");
            qToBigEndian(serial, bytes.data() + 4); qToBigEndian<quint32>(quint32(envelope.size()), bytes.data() + 12);
            qToBigEndian(offset, bytes.data() + 16); bytes += envelope.mid(offset, 16364); return bytes;
        };
        const bool accepted = scenario == "reorder-duplicate" || scenario == "replace-incomplete"
            || scenario == "udp-range-unavailable" || scenario == "unknown";
        auto first = fragment(1, 0);
        if (scenario == "short-header") first = "SQVF";
        if (scenario == "oversize") qToBigEndian<quint32>(3000000, first.data() + 12);
        if (scenario == "unaligned") qToBigEndian<quint32>(1, first.data() + 16);
        if (scenario == "invalid-serial") qToBigEndian<quint64>(0, first.data() + 4);
        if (scenario == "empty-metadata") qToBigEndian<quint32>(0, first.data() + 20);
        if (scenario == "oversize-metadata") qToBigEndian<quint32>(32769, first.data() + 20);
        if (scenario == "missing-payload") qToBigEndian<quint32>(quint32(envelope.size() - 4), first.data() + 20);
        if (scenario == "unknown") QVERIFY(sendDatagram("camera.future"));
        if (scenario == "reorder-duplicate") {
            QVERIFY(sendDatagram(fragment(1, 16364))); QVERIFY(sendDatagram(fragment(1, 16364)));
        }
        QVERIFY(sendDatagram(first));
        if (scenario == "changing-size") {
            auto changed = fragment(1, 16364); qToBigEndian<quint32>(quint32(envelope.size() + 1), changed.data() + 12); changed += 'x';
            QVERIFY(sendDatagram(changed));
        } else if (scenario == "replace-incomplete") {
            QVERIFY(sendDatagram(fragment(2, 0))); QVERIFY(sendDatagram(fragment(1, 16364)));
            QVERIFY(sendDatagram(fragment(2, 16364)));
        } else if (!QStringList{"short-header", "oversize", "oversize-payload", "unaligned", "invalid-serial",
            "empty-metadata", "oversize-metadata", "missing-payload"}.contains(scenario)) {
            QVERIFY(sendDatagram(fragment(1, 16364)));
        }
        if (accepted) {
            QVERIFY(waitForEvents([&] { return frames.size() == 1; }));
            QCOMPARE(frames.first().at(3).toByteArray(), payload);
            QVERIFY(client.channel.acknowledgeScreen(identity.id(), frames.first().at(1).toLongLong(), 1));
            QVERIFY(sendDatagram(fragment(1, 0)));
            QVERIFY(sendDatagram(fragment(3, 0))); QVERIFY(sendDatagram(fragment(3, 16364)));
            QVERIFY(waitForEvents([&] { return frames.size() == 2; }));
            QCOMPARE(frames.last().at(1).toLongLong(), qint64(3));
            QCOMPARE(frames.last().at(3).toByteArray(), payload);
            QCOMPARE(socket->state(), QAbstractSocket::ConnectedState);
        } else {
            QVERIFY(waitForEvents(socket, &QSslSocket::disconnected,
                [&] { return socket->state() == QAbstractSocket::UnconnectedState; }));
            QCOMPARE(frames.size(), 0);
        }
        QCOMPARE(control->state(), QAbstractSocket::ConnectedState);
    }
    void screenSharingStartsOffAndHasNoPublicDiscoveryMetadata() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.property("screenSharing").isValid());
        QCOMPARE(host.channel.property("screenSharing").toBool(), false);
        for (const auto& value : host.channel.hosts()) QVERIFY(!value.toMap().contains("screen"));
    }
    void screenTransportUsesAdmissionAndDoesNotBlockChat() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), first(dir.filePath("first"), "First"), second(dir.filePath("second"), "Second");
        QVERIFY(!host.channel.setScreenSharing(true));
        QVERIFY(host.listenWithUdp());
        // This contract requires delivery of each exact frame to inspect ACK
        // backpressure. Fence off UDP, where a dropped frame is valid and the
        // capture source supplies another keyframe. The adjacent UDP contract
        // verifies that loss and recovery path explicitly.
        DelayedLink link(host.channel.port()); link.blockUdp = true;
        QVERIFY(!host.session.supporterEnabled());
        QVERIFY(host.channel.setScreenSharing(true));
        for (auto* client : {&first, &second}) {
            QVERIFY(!client->channel.watchScreen(host.channel.ownId(), true));
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QVERIFY(client->channel.openChat(host.channel.ownId(), "127.0.0.1", link.port()));
            QTRY_VERIFY(client->channel.chatReady());
            QTRY_VERIFY(client->channel.screenView().value("available").toBool());
            QVERIFY(client->channel.watchScreen(host.channel.ownId(), true));
            QTRY_COMPARE(client->channel.screenView().value("tier").toInt(), 1);
        }
        QCOMPARE(host.channel.hostParticipants().size(), 0);
        QCOMPARE(host.channel.hostClients().size(), 2);
        QSignalSpy one(&first.channel, &LocalChannel::screenFrameReceived), two(&second.channel, &LocalChannel::screenFrameReceived);
        const QJsonObject format{{"codec", "h264"}, {"width", 1920}, {"height", 1080}, {"extra", ""}};
        const QByteArray large(512 * 1024, 'x');
        QVERIFY(!host.channel.sendScreenFrame(1, format, QByteArray(2 * 1024 * 1024 + 1, 'x'), true));
        QTRY_COMPARE(host.channel.screenTiers(), QSet<int>{1});
        QVERIFY(host.channel.sendScreenFrame(1, format, large, true));
        QTRY_COMPARE(one.size(), 1); QTRY_COMPARE(two.size(), 1);
        QVERIFY(host.channel.screenTiers().isEmpty());
        QCOMPARE(one.first().at(3).toByteArray(), large);
        QCOMPARE(two.first().at(3).toByteArray(), large);
        QVERIFY(second.channel.acknowledgeScreen(host.channel.ownId(), two.first().at(1).toLongLong(), 1));
        QVERIFY(first.channel.sendChat("Chat works while a video receiver holds its acknowledgement."));
        QTRY_COMPARE(memberMessages(second.channel).size(), 1);
        QTRY_COMPARE(host.channel.screenTiers(), QSet<int>{1});
        QVERIFY(host.channel.sendScreenFrame(1, format, QByteArray("next"), true));
        QTRY_COMPARE(two.size(), 2); QCOMPARE(one.size(), 1);
        QVERIFY(host.channel.screenTiers().isEmpty());
        QVERIFY(host.channel.setBlocked(first.channel.ownId(), true));
        QTRY_VERIFY(!first.channel.chatReady());
        QVERIFY(host.channel.screenSharing());
        QVERIFY(!first.channel.screenView().value("watching").toBool());
        QCOMPARE(first.channel.screenView().value("tier", -1).toInt(), -1);
        QVERIFY(second.channel.screenView().value("watching").toBool());
        QVERIFY(!first.channel.acknowledgeScreen(host.channel.ownId(), one.first().at(1).toLongLong(), 1));
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(host.session.setSupporterEnabled(true));
#endif
        QVERIFY(host.session.setMuted(false));
        QVERIFY(host.session.setSupporterEnabled(false));
        QVERIFY(host.channel.screenSharing());
        QVERIFY(host.channel.setScreenSharing(false));
        QTRY_VERIFY(!host.channel.screenSharing());
        QTRY_VERIFY(!second.channel.screenView().value("available").toBool());
        QVERIFY(second.channel.chatReady());
    }
    void screenUsesUdpWhileReliableTrafficIsDelayed_data() {
        QTest::addColumn<bool>("loseFirstLargeFrame");
        QTest::addColumn<int>("decodeMs");
        QTest::addColumn<bool>("slowStart");
        QTest::newRow("unimpaired") << false << 1 << false;
        QTest::newRow("lost-keyframe") << true << 1 << false;
        QTest::newRow("lost-keyframe-slow-decoder") << true << 100 << false;
        QTest::newRow("adapted-before-stream") << false << 1 << true;
    }
    void screenUsesUdpWhileReliableTrafficIsDelayed() {
        QFETCH(bool, loseFirstLargeFrame);
        QFETCH(int, decodeMs);
        QFETCH(bool, slowStart);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), viewer(dir.filePath("viewer"), "Viewer");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.setScreenSharing(true));
        DelayedLink link(host.channel.port()); link.udpDelay = 0;
        QVERIFY(host.channel.decide(viewer.channel.ownId(), true));
        QVERIFY(viewer.channel.openChat(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(waitForEvents([&] { return viewer.channel.screenView().value("available").toBool(); }));
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), true));
        QVERIFY(waitForEvents([&] { return viewer.channel.screenView().value("tier").toInt() == 1; }));
        if (slowStart) {
            QVERIFY(host.channel.reportScreenEncodeTime(1000));
            QCOMPARE(host.channel.screenTiers(), QSet<int>{2});
        }
        QSignalSpy frames(&viewer.channel, &LocalChannel::screenFrameReceived);
        int acknowledgmentMs = 1;
        connect(&viewer.channel, &LocalChannel::screenFrameReceived, &viewer.channel, [&](const QString& id, qint64 serial, const QJsonObject&, const QByteArray&) {
            QVERIFY(viewer.channel.acknowledgeScreen(id, serial, acknowledgmentMs));
        });
        const QJsonObject format{{"codec", "mpeg4"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        const QByteArray payload(120000, 'v');
        QTimer source;
        source.setInterval(34);
        const auto warmup = connect(&source, &QTimer::timeout, &viewer.channel, [&] {
            for (int tier : host.channel.screenTiers())
                QVERIFY(host.channel.sendScreenFrame(tier, format, QByteArray(120000, 'w'), true));
        });
        source.start();
        QVERIFY2(waitForEvents([&] {
            if (link.videoDatagrams <= 20 || frames.isEmpty()) return false;
            // Once delivery is proven, drain the final ACK instead of racing
            // another producer tick for the momentary send-ready state.
            source.stop();
            return !host.channel.screenTiers().isEmpty();
        }, 5000), qPrintable(QString("UDP warmup: %1 datagrams, %2 frames, viewer tier %3")
            .arg(link.videoDatagrams).arg(frames.size()).arg(viewer.channel.screenView().value("tier").toInt())));
        source.stop(); disconnect(warmup); frames.clear();
        // Quality may already have adapted during setup. Readiness means a
        // frame can be sent, not that its initial quality tier stayed fixed.
        const int initialTier = *host.channel.screenTiers().begin();
        acknowledgmentMs = decodeMs;
        // Hold TLS until this frame and its ACK arrive. Heartbeat counts do
        // not establish readiness, and timer races can measure runner stalls.
        link.holdReliable = true; const auto previous = link.videoDatagrams;
        QElapsedTimer latency; latency.start();
        QVERIFY(host.channel.sendScreenFrame(initialTier, format, payload, true));
        QVERIFY(waitForEvents([&] { return frames.size() == 1; }, 5000));
        QCOMPARE(frames.first().at(3).toByteArray(), payload);
        QVERIFY(link.videoDatagrams > previous);
        QVERIFY(waitForEvents([&] { return !host.channel.screenTiers().isEmpty(); }, 5000));
        qInfo() << "Screen frame and decode acknowledgment bypass delayed TLS in" << latency.elapsed() << "ms";
        link.holdReliable = false; link.delay = 2000;
        const QByteArray largest(2 * 1024 * 1024, 'L');
        // UDP may discard a frame. Keep supplying keyframes as the real capture
        // source does, but never queue one behind a frame awaiting its ACK.
        int largeFramesSent = 0;
        const auto largeSource = connect(&source, &QTimer::timeout, &viewer.channel, [&] {
            if (frames.size() != 1) return;
            const auto tiers = host.channel.screenTiers();
            if (tiers.isEmpty()) return;
            link.dropLargeDatagrams = loseFirstLargeFrame && largeFramesSent == 0;
            QVERIFY(host.channel.sendScreenFrame(*tiers.begin(), format, largest, true));
            ++largeFramesSent;
        });
        // Loss detection takes up to two maintenance ticks. The replacement
        // can use TLS, which this link deliberately delays, before delivery.
        const int recoveryTimeout = 2000 + link.delay + 2000;
        latency.restart(); source.start();
        QVERIFY(waitForEvents([&] { return frames.size() == 2; }, recoveryTimeout));
        source.stop(); disconnect(largeSource);
        if (loseFirstLargeFrame) {
            QVERIFY(largeFramesSent > 1);
            QVERIFY(frames.last().at(1).toLongLong() > frames.first().at(1).toLongLong() + 1);
        }
        qInfo() << "Maximum-size screen frame received after" << largeFramesSent << "source frames in" << latency.elapsed() << "ms";
        QCOMPARE(frames.last().at(3).toByteArray(), largest);
        QVERIFY(waitForEvents([&] { return !host.channel.screenTiers().isEmpty(); }));
        const int fallbackTier = *host.channel.screenTiers().begin();
        QVERIFY(fallbackTier >= initialTier && fallbackTier <= std::min(3, initialTier + 1));
        if (decodeMs == 100) QCOMPARE(fallbackTier, std::min(3, initialTier + 1));
        link.blockUdp = true; QTestEventLoop().enterLoopMSecs(450);
        latency.restart(); QVERIFY(host.channel.sendScreenFrame(fallbackTier, format, payload, true));
        QVERIFY(waitForEvents([&] { return frames.size() == 3; }, 5000));
        QVERIFY(latency.elapsed() >= 2000);
        QVERIFY(waitForEvents([&] { return !host.channel.screenTiers().isEmpty(); }));
        const int recoveredTier = *host.channel.screenTiers().begin();
        QVERIFY(recoveredTier >= fallbackTier && recoveredTier <= fallbackTier + 1);
        link.blockUdp = false;
        // Datagram counts can include old retransmissions. Require a fresh
        // frame and its ACK to bypass delayed TLS before dropping UDP again.
        bool udpRestored = false;
        connect(&source, &QTimer::timeout, &viewer.channel, [&] {
            const auto tiers = host.channel.screenTiers();
            if (tiers.isEmpty() || udpRestored) return;
            if (frames.size() > 3 && latency.elapsed() < 1000) { udpRestored = true; return; }
            latency.restart();
            QVERIFY(host.channel.sendScreenFrame(*tiers.begin(), format, "UDP restored", true));
        });
        source.start();
        QVERIFY(waitForEvents([&] { return udpRestored; }, recoveryTimeout + link.delay));
        source.stop(); link.delay = 0;
        const int stableTier = *host.channel.screenTiers().begin();
        const auto received = frames.size();
        // Lose a whole in-flight UDP frame. It must expire without closing chat,
        // and the next frame must be a fresh keyframe, not a growing backlog.
        link.blockUdp = true;
        QVERIFY(host.channel.sendScreenFrame(stableTier, format, payload, true));
        QVERIFY(waitForEvents([&] { return !host.channel.screenTiers().isEmpty(); }, 3000));
        const int nextTier = *host.channel.screenTiers().begin();
        QVERIFY(nextTier >= stableTier && nextTier <= stableTier + 1);
        QVERIFY(host.channel.screenNeedsKeyFrame(nextTier));
        QCOMPARE(frames.size(), received);
        QVERIFY(host.channel.sendScreenFrame(nextTier, format, payload, false));
        QTestEventLoop().enterLoopMSecs(80); QCOMPARE(frames.size(), received);
        QVERIFY(host.channel.sendScreenFrame(nextTier, format, payload, true));
        QVERIFY(waitForEvents([&] { return frames.size() == received + 1; }));
        QVERIFY(viewer.channel.chatReady());
        // Close the separate screen transport before the next data row. Its
        // network callbacks otherwise overlap the next loopback negotiation.
        QVERIFY(viewer.channel.watchScreen(host.channel.ownId(), false));
        QVERIFY(waitForEvents([&] { return host.channel.screenTiers().isEmpty(); }, 5000));
    }
    void hostingClientsKeepVoiceAndScreenDatagramsIndependent_data() {
        QTest::addColumn<QString>("occupiedProtocol");
        QTest::addColumn<int>("occupiedCount");
        QTest::newRow("available") << QString{} << 0;
        QTest::newRow("udp-unavailable") << QString("udp") << 1;
        QTest::newRow("tcp-unavailable") << QString("tcp") << 1;
        QTest::newRow("udp-range-unavailable") << QString("udp") << 64;
    }
    void hostingClientsKeepVoiceAndScreenDatagramsIndependent() {
        QFETCH(QString, occupiedProtocol);
        QFETCH(int, occupiedCount);
        QTcpServer occupiedTcp;
        UdpRange occupiedRange;
        quint16 firstPort = 0;
        if (occupiedProtocol == "udp") {
            occupiedRange = reserveUdpRange(occupiedCount, QHostAddress::Any);
            QCOMPARE(int(occupiedRange.size()), occupiedCount);
            firstPort = occupiedRange.front()->localPort();
        } else if (occupiedProtocol == "tcp") {
            QVERIFY(occupiedTcp.listen(QHostAddress::LocalHost, 0));
            firstPort = occupiedTcp.serverPort();
        }
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Viewer"), speaker(dir.filePath("speaker"), "Speaker");
        QVERIFY(host.listenWithUdp(firstPort)); QVERIFY(client.listenWithUdp());
        if (occupiedTcp.isListening()) QVERIFY(host.channel.port() != occupiedTcp.serverPort());
        for (const auto& socket : occupiedRange)
            QVERIFY(host.channel.port() != socket->localPort());
        QVERIFY(host.channel.setScreenSharing(true));
        QVERIFY(host.channel.decide(client.channel.ownId(), true)); QVERIFY(host.channel.decide(speaker.channel.ownId(), true));
        DelayedLink link(host.channel.port()); link.udpDelay = 0;
        QVERIFY(client.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
        QVERIFY2(speaker.joinAndWait(host.channel), qPrintable(speaker.channel.status()));
        QVERIFY(waitForEvents(&client.channel, &LocalChannel::participantsChanged,
            [&] { return client.channel.participants().size() == 2; }));
        QVERIFY(client.channel.watchScreen(host.channel.ownId(), true));
        QVERIFY(waitForEvents(&client.channel, &LocalChannel::screenChanged,
            [&] { return client.channel.screenInfo(host.channel.ownId()).value("tier").toInt() == 1; }));
        QVERIFY(speaker.session.setMuted(false));
        QVERIFY(waitForEvents(&client.channel, &LocalChannel::participantsChanged,
            [&] { return !participant(client.channel, speaker.channel.ownId()).value("muted", true).toBool(); }));
        connect(&client.channel, &LocalChannel::screenFrameReceived, &client.channel, [&](const QString& id, qint64 serial, const QJsonObject&, const QByteArray&) {
            QVERIFY(client.channel.acknowledgeScreen(id, serial, 1));
        });
        auto voice = voicePacket(0);
        QByteArray image = "warmup";
        const QJsonObject format{{"codec", "mpeg4"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        int deliveredAudio = 0, receivedAudio = 0, receivedVideo = 0;
        const std::unique_ptr<OpusDecoder, decltype(&opus_decoder_destroy)> decoder(
            opus_decoder_create(48000, 2, nullptr), opus_decoder_destroy);
        QVERIFY(decoder);
        QObject reception;
        connect(&client.channel, &LocalChannel::audioReceived, &reception, [&](const QString& id, const QByteArray& packet) {
            QCOMPARE(id, speaker.channel.ownId());
            std::array<float, 1920> samples{};
            QCOMPARE(opus_decode_float(decoder.get(), reinterpret_cast<const unsigned char*>(packet.constData()),
                int(packet.size()), samples.data(), 960, 0), 960);
            ++deliveredAudio;
            if (std::inner_product(samples.begin(), samples.end(), samples.begin(), 0.0) > 0.1) ++receivedAudio;
        });
        connect(&client.channel, &LocalChannel::screenFrameReceived, &reception,
            [&](const QString& id, qint64, const QJsonObject&, const QByteArray& frame) {
                QCOMPARE(id, host.channel.ownId());
                if (frame == image) ++receivedVideo;
            });
        QTimer producer; producer.setInterval(34);
        connect(&producer, &QTimer::timeout, this, [&] {
            QVERIFY(speaker.channel.sendAudio(voice));
            for (int tier : host.channel.screenTiers()) QVERIFY(host.channel.sendScreenFrame(tier, format, image, true));
        });
        producer.start();
        // DTLS traffic also includes handshake and probe records. Wait for
        // delivered media and its final acknowledgement before blocking TLS.
        QVERIFY2(waitForEvents([&] {
            const bool delivered = link.audioDatagrams >= 10 && link.videoDatagrams >= 10
                && deliveredAudio >= 5 && receivedVideo >= 5;
            // Do not replace an acknowledged warmup frame while waiting for
            // that acknowledgement to finish the phase.
            if (delivered) producer.stop();
            return delivered && !host.channel.screenTiers().isEmpty();
        }, 8000), qPrintable(QString("Warmup audio=%1 video=%2; proxy audio=%3 video=%4")
            .arg(deliveredAudio).arg(receivedVideo).arg(link.audioDatagrams).arg(link.videoDatagrams)));
        // Fresh audio and video must still arrive while reliable traffic is held.
        link.holdReliable = true;
        voice = voicePacket(880); image = "UDP marker";
        receivedAudio = receivedVideo = 0;
        producer.start();
        QVERIFY2(waitForEvents([&] { return receivedAudio >= 5 && receivedVideo >= 5; }),
            qPrintable(QString("Received audio=%1 video=%2; proxy audio=%3 video=%4; joined=%5 screen=%6")
                .arg(receivedAudio).arg(receivedVideo).arg(link.audioDatagrams).arg(link.videoDatagrams)
                .arg(client.channel.joined()).arg(client.channel.screenInfo(host.channel.ownId()).value("tier").toInt())));
        link.holdReliable = false;
        producer.stop(); QVERIFY(client.channel.hosting()); QVERIFY(client.channel.joined());
    }
    void screenQualityPrioritizesVoiceInAnotherOwnedChannel() {
#if SQUADSPEAK_STORE_BUILD
        return;
#else
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), viewer(dir.filePath("viewer"), "Viewer");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto id = host.channel.addOwnedChannel("Video room");
        auto* video = host.channel.ownChannel(id); QVERIFY(video);
        QVERIFY(viewer.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!viewer.channel.directBusy());
        QVERIFY(host.channel.decide(viewer.channel.ownId(), true));
        QVERIFY(video->decide(viewer.channel.ownId(), true));
        DelayedLink audioLink(host.channel.port());
        QVERIFY(viewer.channel.join(host.channel.ownId(), "127.0.0.1", audioLink.port()));
        QVERIFY2(waitForVoiceJoin(viewer.channel, host.channel.ownId()), qPrintable(viewer.channel.status()));
        audioLink.delay = 400;
        QTRY_VERIFY_WITH_TIMEOUT(viewer.channel.receiveAudioBitrate() < 128, 7000);
        QVERIFY(video->setScreenSharing(true));
        QVERIFY(viewer.channel.openChat(id, "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(viewer.channel.screenView().value("available").toBool());
        QVERIFY(viewer.channel.watchScreen(id, true, 2));
        QTRY_COMPARE(viewer.channel.screenView().value("tier").toInt(), 2);
        QSignalSpy frames(&viewer.channel, &LocalChannel::screenFrameReceived);
        const QJsonObject format{{"codec", "h264"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        for (int n = 0; n < 3; ++n) {
            QVERIFY(video->sendScreenFrame(2, format, QByteArray("frame"), true));
            QTRY_COMPARE(frames.size(), n + 1);
            QVERIFY(viewer.channel.acknowledgeScreen(id, frames.last().at(1).toLongLong(), 1));
            QTRY_COMPARE(video->screenTiers(), QSet<int>{n < 2 ? 2 : 3});
        }
        QTRY_COMPARE(viewer.channel.screenView().value("tier").toInt(), 3);
        QVERIFY(viewer.channel.joined());
        QCOMPARE(viewer.channel.joinedHostId(), host.channel.ownId());
#endif
    }
    void screenQualityAdaptsForOnlyTheSlowReceiver() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), slow(dir.filePath("slow"), "Slow"), fast(dir.filePath("fast"), "Fast");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setScreenSharing(true));
        for (auto* client : {&slow, &fast}) {
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QVERIFY(client->channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
            QVERIFY(waitForEvents(&client->channel, &LocalChannel::screenChanged,
                [&] { return client->channel.screenView().value("available").toBool(); }));
            QVERIFY(client->channel.watchScreen(host.channel.ownId(), true, client == &fast ? 1 : 0));
            QVERIFY(waitForEvents(&client->channel, &LocalChannel::screenChanged,
                [&] { return client->channel.screenView().value("tier").toInt() == 1; }));
        }
        QSignalSpy frames(&slow.channel, &LocalChannel::screenFrameReceived), fastFrames(&fast.channel, &LocalChannel::screenFrameReceived);
        connect(&fast.channel, &LocalChannel::screenFrameReceived, &fast.channel, [&](const QString& id, qint64 serial, const QJsonObject&, const QByteArray&) {
            QVERIFY(fast.channel.acknowledgeScreen(id, serial, 1));
        });
        const QJsonObject format{{"codec", "h264"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        QTimer capture;
        capture.setInterval(34);
        capture.setTimerType(Qt::PreciseTimer);
        connect(&capture, &QTimer::timeout, &host.channel, [&] {
            // Keep both viewers receiving throughout degradation and recovery.
            for (int tier = 1; tier <= 3; ++tier)
                QVERIFY(host.channel.sendScreenFrame(tier, format, QByteArray("frame"), true));
        });
        capture.start();
        qsizetype acknowledged = 0;
        for (int tier = 1; tier <= 3; ++tier) {
            for (int sample = 0; sample < 3; ++sample) {
                QVERIFY(waitForEvents(&slow.channel, &LocalChannel::screenFrameReceived,
                    [&] { return frames.size() == acknowledged + 1; }));
                QVERIFY(slow.channel.acknowledgeScreen(host.channel.ownId(), frames.at(acknowledged++).at(1).toLongLong(), 500));
            }
            QVERIFY(waitForEvents(&slow.channel, &LocalChannel::screenChanged,
                [&] { return slow.channel.screenView().value("tier").toInt() == tier + 1; }));
            QCOMPARE(fast.channel.screenView().value("tier").toInt(), 1);
        }
        QVERIFY(host.channel.screenSharing());
        QVERIFY(fastFrames.size() >= 3);
        const auto beforeRecovery = fastFrames.size();
        const auto acknowledgement = connect(&slow.channel, &LocalChannel::screenFrameReceived, &slow.channel,
            [&](const QString& id, qint64 serial, const QJsonObject&, const QByteArray&) {
            // Capture continues while an earlier frame is still being decoded.
            QTimer::singleShot(50, &slow.channel, [&, id, serial] {
                QVERIFY(slow.channel.acknowledgeScreen(id, serial, 1));
            });
        });
        // The state-change signal ends the wait; the timeout only bounds failure.
        QVERIFY(waitForEvents(&slow.channel, &LocalChannel::screenChanged,
            [&] { return slow.channel.screenView().value("tier").toInt() == 2; }, 25000));
        capture.stop(); disconnect(acknowledgement);
        QCOMPARE(slow.channel.screenView().value("tier").toInt(), 2);
        QCOMPARE(fast.channel.screenView().value("tier").toInt(), 1);
        QVERIFY(fastFrames.size() > beforeRecovery);
        QVERIFY(slow.channel.chatReady()); QVERIFY(fast.channel.chatReady());
    }
    void sixtyFourVideoViewersKeepIndependentQualityAndVoice() {
        QElapsedTimer elapsed; elapsed.start();
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setScreenSharing(true));
        std::vector<std::unique_ptr<Device>> viewers;
        viewers.reserve(64);
        for (int i = 0; i < 64; ++i) {
            viewers.push_back(std::make_unique<Device>(dir.filePath(QString("viewer%1").arg(i)), QString("Viewer %1").arg(i)));
            QVERIFY(host.channel.decide(viewers.back()->channel.ownId(), true));
        }
        qInfo() << "64-viewer identities prepared in ms" << elapsed.elapsed();
        std::array<QPair<QJsonObject, QByteArray>, 6> screenFrames;
        for (size_t i = 0; i < screenFrames.size(); ++i) {
            const int tier = i < 3 ? 1 : 3;
            QImage source(i < 3 ? QSize(1920, 1080) : QSize(640, 360), QImage::Format_RGB32);
            // Native encoders may buffer input. Independent keyframes keep
            // each packet's expected color unambiguous during warm-up.
            VideoCodec screenEncoder;
            source.fill(QColor(30, 80 + int(i % 3) * 40, 180));
            for (int attempt = 0; attempt < 12 && screenFrames[i].second.isEmpty(); ++attempt)
                screenFrames[i] = screenEncoder.encode(source, tier, true);
            QVERIFY(!screenFrames[i].second.isEmpty());
            QVERIFY(screenFrames[i].first.value("key").toBool());
        }
        DelayedLink slowLink(host.channel.port()); slowLink.videoOnly = true;
        QVERIFY(viewers.front()->channel.openChat(host.channel.ownId(), "127.0.0.1", slowLink.port()));
        QTRY_VERIFY(viewers.front()->channel.chatReady());
        QVERIFY(slowLink.disconnectPrimary());
        QTRY_VERIFY(!viewers.front()->channel.chatReady());
        QTRY_VERIFY_WITH_TIMEOUT(viewers.front()->channel.chatReady(), 5000);
        // Two viewers also speak; the other 62 receive video through text sessions.
        // The separate 64-voice test covers audio fanout without placing 64
        // client-side audio-probe timers in this video's single event loop.
        for (size_t i = 1; i < viewers.size(); ++i) {
            if (i <= 2) QVERIFY(viewers[i]->join(host.channel));
            else QVERIFY(viewers[i]->channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        }
        slowLink.delay = 500;
        qInfo() << "64-viewer joins started in ms" << elapsed.elapsed();
        for (const auto& viewer : viewers) QTRY_VERIFY_WITH_TIMEOUT(viewer->channel.chatReady(), 15000);
        for (size_t i = 0; i < viewers.size(); ++i) {
            const auto& viewer = viewers[i];
            QTRY_VERIFY_WITH_TIMEOUT(viewer->channel.screenInfo(host.channel.ownId()).value("available").toBool(), 15000);
            QVERIFY(viewer->channel.watchScreen(host.channel.ownId(), true, 1));
            QTRY_COMPARE_WITH_TIMEOUT(viewer->channel.screenView().value("tier").toInt(), 1, 15000);
        }
        // The two probes below decode the 1080p source. The other receivers
        // verify capacity at 360p. Keeping them out of the high-resolution
        // probe prevents the test process's shared event loop from turning
        // synthetic decoder contention into a false per-receiver regression.
        for (size_t i = 2; i < viewers.size(); ++i) {
            QVERIFY(viewers[i]->channel.watchScreen(host.channel.ownId(), true, 3));
            QTRY_COMPARE_WITH_TIMEOUT(viewers[i]->channel.screenView().value("tier").toInt(), 3, 15000);
        }
        qInfo() << "64-viewer screen links ready in ms" << elapsed.elapsed();
        // Let both voice links recover from TLS admission before measuring
        // video, which deliberately yields to impaired speech connections.
        const auto audioQualities = [&] {
            QStringList values;
            for (size_t i : {1, 2}) values.append(QString::number(viewers[i]->channel.receiveAudioBitrate()));
            return values.join(',');
        };
        const auto audioReady = [&] {
            return viewers[1]->channel.receiveAudioBitrate() == 128
                && viewers[2]->channel.receiveAudioBitrate() == 128;
        };
        QElapsedTimer audioRecovery; audioRecovery.start();
        QEventLoop audioReadyLoop;
        QTimer audioRecoveryProgress;
        audioRecoveryProgress.setTimerType(Qt::CoarseTimer);
        connect(&viewers[1]->channel, &LocalChannel::stateChanged, &audioReadyLoop,
            [&] { if (audioReady()) audioReadyLoop.quit(); });
        connect(&viewers[2]->channel, &LocalChannel::stateChanged, &audioReadyLoop,
            [&] { if (audioReady()) audioReadyLoop.quit(); });
        connect(&audioRecoveryProgress, &QTimer::timeout, &audioReadyLoop, [&] {
            qWarning() << "Waiting for 64-viewer audio recovery after" << audioRecovery.elapsed()
                       << "ms. Bitrates:" << audioQualities();
        });
        // Connection state, not elapsed time, determines readiness. The CI job
        // watchdog remains the only failure boundary for a stuck integration.
        if (!audioReady()) {
            audioRecoveryProgress.start(30000);
            audioReadyLoop.exec();
            audioRecoveryProgress.stop();
        }
        QVERIFY2(audioReady(), qPrintable(audioQualities()));
        std::vector<std::unique_ptr<QSignalSpy>> frames;
        frames.reserve(viewers.size());
        std::array<VideoCodec, 2> decoders;
        std::array<int, 2> decoded{};
        QString decodeError;
        QObject reception;
        QThreadPool decoding;
        decoding.setMaxThreadCount(2);
        for (size_t i = 0; i < viewers.size(); ++i) {
            auto* viewer = viewers[i].get();
            frames.push_back(std::make_unique<QSignalSpy>(&viewer->channel, &LocalChannel::screenFrameReceived));
            connect(&viewer->channel, &LocalChannel::screenFrameReceived, &reception,
                [&, viewer, i](const QString& id, qint64 serial, const QJsonObject& format, const QByteArray& packet) {
                    if (i >= decoders.size()) {
                        if (!viewer->channel.acknowledgeScreen(id, serial, 0)) decodeError = "Video acknowledgement failed";
                        return;
                    }
                    // As in ScreenShare, decoding must not block the host and
                    // every other receiver sharing this test's event loop.
                    QElapsedTimer began; began.start();
                    auto* watcher = new QFutureWatcher<QImage>(&reception);
                    connect(watcher, &QFutureWatcher<QImage>::finished, &reception, [&, watcher, viewer, i, id, serial, began] {
                        watcher->deleteLater();
                        try {
                            const auto image = watcher->result();
                            const auto color = image.isNull() ? QColor{} : image.pixelColor(100, 100);
                            const auto expectedSize = decoded[i] < 3 ? QSize(1920, 1080) : QSize(640, 360);
                            const QColor expectedColor(30, 80 + (decoded[i] % 3) * 40, 180);
                            if (image.size() != expectedSize || std::abs(color.red() - expectedColor.red()) > 12
                                || std::abs(color.green() - expectedColor.green()) > 12 || std::abs(color.blue() - expectedColor.blue()) > 12)
                                decodeError = QString("Viewer %1 frame %2 decoded %3x%4 color %5; expected %6x%7 color %8")
                                    .arg(i).arg(decoded[i]).arg(image.width()).arg(image.height()).arg(color.name())
                                    .arg(expectedSize.width()).arg(expectedSize.height()).arg(expectedColor.name());
                            ++decoded[i];
                        } catch (const std::exception& error) { decodeError = QString::fromUtf8(error.what()); }
                        if (!viewer->channel.acknowledgeScreen(id, serial, int(began.elapsed())))
                            decodeError = "Video acknowledgement failed";
                    });
                    QPromise<QImage> promise; watcher->setFuture(promise.future());
                    decoding.start([&, i, format, packet, promise = std::move(promise)]() mutable {
                        promise.start();
                        try { promise.addResult(decoders[i].decode(format, packet)); }
                        catch (...) { promise.setException(std::current_exception()); }
                        promise.finish();
                    });
                });
        }
        squad::VoiceMixer encoder, playback;
        std::array<float, 960> samples{};
        for (size_t i = 0; i < samples.size(); ++i)
            samples[i] = float(0.1 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
        const auto packet = encoder.encode(samples, 48000).first();
        int audioPackets = 0, audibleFrames = 0;
        bool validAudio = true;
        QElapsedTimer playout; playout.start();
        QObject audioReception;
        connect(&viewers[2]->channel, &LocalChannel::audioReceived, &audioReception,
            [&](const QString& id, const QByteArray& bytes) {
                ++audioPackets;
                validAudio &= playback.receive(id, bytes, playout.elapsed());
            });
        QVERIFY(viewers[1]->session.setMuted(false));
        QTimer audio;
        audio.setTimerType(Qt::PreciseTimer);
        connect(&audio, &QTimer::timeout, &audioReception, [&] {
            validAudio &= viewers[1]->channel.sendAudio(packet);
            const auto output = playback.render(48000, playout.elapsed());
            if (std::any_of(output.begin(), output.end(), [](float value) { return std::abs(value) > 0.005f; }))
                ++audibleFrames;
        });
        audio.start(20);
        for (int frame = 0; frame < int(screenFrames.size()); ++frame) {
            if (frame == 3) {
                // Decode/network pressure may legitimately reduce 1080p on a
                // shared runner. Move the two decoder probes to the lowest
                // tier before sending the shared 360p capacity frames.
                for (size_t i = 0; i < 2; ++i) QVERIFY(viewers[i]->channel.watchScreen(host.channel.ownId(), true, 3));
                for (const auto& viewer : viewers) QTRY_COMPARE(viewer->channel.screenView().value("tier").toInt(), 3);
            }
            const auto& encoded = screenFrames[size_t(frame)];
            QVERIFY(host.channel.sendScreenFrame(frame < 3 ? 1 : 3, encoded.first, encoded.second, true));
            QVERIFY(waitForEvents([&] {
                const int lowResolutionFrames = std::max(0, frame - 2);
                bool framesReady = decoded[0] == frame + 1 && decoded[1] == frame + 1;
                for (size_t viewer = 0; framesReady && viewer < frames.size(); ++viewer)
                    framesReady = frames[viewer]->size() == (viewer < 2 ? frame + 1 : lowResolutionFrames);
                return !decodeError.isEmpty() || framesReady;
            }));
            QVERIFY2(decodeError.isEmpty(), qPrintable(decodeError));
            QTestEventLoop settling; settling.enterLoopMSecs(40);
        }
        audio.stop();
        QVERIFY(validAudio);
        QVERIFY(audioPackets >= 20); QVERIFY(audibleFrames >= 20);
        QCOMPARE(decoded[0], 6); QCOMPARE(decoded[1], 6);
        qInfo() << "Two viewers received three 1080p and three 360p frames; 62 viewers received three 360p frames; voice packets"
                << audioPackets << "non-silent playout frames" << audibleFrames;
        QVERIFY(waitForEvents([&] { return viewers.front()->channel.screenView().value("tier").toInt() == 4; }));
        // The two decoding probes intentionally perform real H.264 work. On
        // macOS a busy VideoToolbox encoder may make one of those probes slow
        // enough to adapt. The idle receivers are the independence contract.
        const int decodingProbeTier = viewers[1]->channel.screenView().value("tier").toInt();
        QVERIFY2(decodingProbeTier >= 3 && decodingProbeTier <= 4,
            qPrintable(QString("Decoding probe changed to invalid tier %1").arg(decodingProbeTier)));
        for (size_t i = 2; i < viewers.size(); ++i) {
            const int tier = viewers[i]->channel.screenView().value("tier").toInt();
            QVERIFY2(tier == 3, qPrintable(QString("Unaffected viewer %1 changed to tier %2").arg(i).arg(tier)));
        }
        for (const auto& viewer : viewers) QVERIFY(viewer->channel.closeChat(host.channel.ownId()));
        QVERIFY(host.channel.setScreenSharing(false));
    }
    void aDelayedVideoConnectionLeavesOtherReceiversAndChatResponsive() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), slow(dir.filePath("slow"), "Slow"), fast(dir.filePath("fast"), "Fast");
        QVERIFY(host.listenWithUdp());
        QVERIFY(host.channel.setScreenSharing(true));
        DelayedLink link(host.channel.port()); link.videoOnly = true;
        QSignalSpy slowFrames(&slow.channel, &LocalChannel::screenFrameReceived);
        QSignalSpy fastFrames(&fast.channel, &LocalChannel::screenFrameReceived);
        for (auto* client : {&slow, &fast}) {
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QVERIFY(client->channel.openChat(host.channel.ownId(), "127.0.0.1", client == &slow ? link.port() : host.channel.port()));
            QTRY_VERIFY(client->channel.screenView().value("available").toBool());
            QVERIFY(client->channel.watchScreen(host.channel.ownId(), true));
            QTRY_COMPARE(client->channel.screenView().value("tier").toInt(), 1);
            connect(&client->channel, &LocalChannel::screenFrameReceived, &client->channel,
                [client](const QString& id, qint64 serial, const QJsonObject&, const QByteArray&) {
                    QVERIFY(client->channel.acknowledgeScreen(id, serial, 1));
                });
        }
        const QJsonObject format{{"codec", "h264"}, {"width", 640}, {"height", 360}, {"extra", ""}};
        QTestEventLoop delivery;
        QTimer capture; capture.setInterval(34); capture.setTimerType(Qt::PreciseTimer);
        connect(&capture, &QTimer::timeout, &host.channel, [&] {
            QVERIFY(host.channel.sendScreenFrame(1, format, QByteArray(50000, 'x'), true));
            const bool ready = link.delay ? slow.channel.screenView().value("tier").toInt() >= 2
                : slowFrames.size() >= 10 && fastFrames.size() >= 10 && link.videoDatagrams >= 10;
            if (ready) delivery.exitLoop();
        });
        capture.start(); delivery.enterLoopMSecs(5000);
        QVERIFY(slowFrames.size() >= 10 && fastFrames.size() >= 10 && link.videoDatagrams >= 10);
        QCOMPARE(slow.channel.screenView().value("tier").toInt(), 1);
        QCOMPARE(fast.channel.screenView().value("tier").toInt(), 1);
        link.delay = 180;
        // Three lost frames can each expire on the second one-second
        // maintenance tick; the quality notice then crosses the delayed TLS
        // link. Six seconds races that final notice instead of testing it.
        delivery.enterLoopMSecs(7000);
        capture.stop();
        QVERIFY2(slow.channel.screenView().value("tier").toInt() >= 2,
            qPrintable(QString("Slow tier %1, fast tier %2, slow/fast frames %3/%4, proxied video datagrams %5, deadline %6")
                .arg(slow.channel.screenView().value("tier").toInt()).arg(fast.channel.screenView().value("tier").toInt())
                .arg(slowFrames.size()).arg(fastFrames.size()).arg(link.videoDatagrams).arg(delivery.timeout())));
        QCOMPARE(fast.channel.screenView().value("tier").toInt(), 1);
        QVERIFY(slow.channel.sendChat("The control connection is independent of video."));
        QTRY_COMPARE_WITH_TIMEOUT(memberMessages(fast.channel).size(), 1, 1000);
        QVERIFY(slow.channel.chatReady()); QVERIFY(fast.channel.chatReady());
        for (int sample = 0; sample < 9; ++sample) QVERIFY(host.channel.reportScreenEncodeTime(400));
        QVERIFY(host.channel.screenSharing());
    }
    void firstAvatarUsesIdentityAndPersistsWithoutReplacingSelections() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        const auto hash = QCryptographicHash::hash(identity.id().toUtf8(), QCryptographicHash::Sha256);
        const auto expected = VoiceSession::avatars().at(qFromBigEndian<quint32>(hash.constData()) % 10);
        for (int attempt = 0; attempt < 2; ++attempt) {
            const auto path = dir.filePath(QString::number(attempt));
            VoiceSession session(path + ".session");
            // Settings may be edited before the asynchronous identity load finishes.
            QVERIFY(session.setUserName("New member"));
            {
                LocalChannel channel(session, path + ".channel", identity);
                QVERIFY(channel.startService(QHostAddress::LocalHost, 0));
                QVERIFY(channel.initialize());
                QCOMPARE(session.avatar(), expected);
            }
            VoiceSession restored(path + ".session");
            QCOMPARE(restored.avatar(), expected);
            QFile saved(path + ".session");
            QVERIFY(saved.open(QIODevice::ReadOnly));
            QCOMPARE(QJsonDocument::fromJson(saved.readAll()).object().value("avatar").toString(), expected);
            saved.close();
            QVERIFY(restored.setAvatar("mossling"));
            VoiceSession selected(path + ".session");
            LocalChannel reopened(selected, path + ".channel", identity);
            QVERIFY(reopened.startService(QHostAddress::LocalHost, 0));
            QVERIFY(reopened.initialize());
            QCOMPARE(selected.avatar(), QString("mossling"));
        }
    }

    void firstAvatarSaveFailureCanBeRetriedBeforeHosting() {
        QTemporaryDir dir;
        const auto path = dir.filePath("missing/session");
        VoiceSession session(path);
        LocalChannel channel(session, dir.filePath("channel"), TlsIdentity::create());
        QVERIFY(channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(!channel.initialize());
        QVERIFY(!channel.hosting());
        QVERIFY(!session.error().isEmpty());
        QCOMPARE(channel.status(), session.error());
        QVERIFY(QDir(dir.path()).mkdir("missing"));
        QVERIFY(channel.initialize());
        QVERIFY(channel.hosting());
        VoiceSession restored(path);
        QCOMPARE(restored.avatar(), session.avatar());
    }

    void firstChannelNameIsGeneratedOnceWithoutCreatingExtraChannels() {
        QTemporaryDir dir;
        VoiceSession session;
        const auto path = dir.filePath("channel.json");
        const auto identity = TlsIdentity::create();
        LocalChannel first(session, path, identity);
        const auto name = first.channelName();
        QVERIFY(name != "My channel");
        QVERIFY(!QFile::exists(path));
        QVERIFY(first.listen(QHostAddress::LocalHost));
        QCOMPARE(VoiceSession::validatedName(name), name);
        QCOMPARE(first.ownedChannels().size(), 1);
        LocalChannel restored(session, path, identity);
        QCOMPARE(restored.channelName(), name);
        QVERIFY(restored.setChannelName("My channel"));
        LocalChannel existing(session, path, identity);
        QCOMPARE(existing.channelName(), QString("My channel"));
    }

    void channelNameBelongsToHostStorageAndMigratesTheOldProfile_data() {
        QTest::addColumn<bool>("existingPermissions");
        QTest::newRow("new-channel-store") << false;
        QTest::newRow("existing-channel-store") << true;
    }
    void channelNameBelongsToHostStorageAndMigratesTheOldProfile() {
        QFETCH(bool, existingPermissions);
        QTemporaryDir dir;
        const auto profilePath = dir.filePath("session.json");
        QFile profile(profilePath);
        QVERIFY(profile.open(QIODevice::WriteOnly));
        profile.write(R"({"version":1,"userName":"Person","channelName":"Existing channel","muted":true})");
        profile.close();
        if (existingPermissions) {
            QFile permissions(dir.filePath("channel.json"));
            QVERIFY(permissions.open(QIODevice::WriteOnly));
            const QJsonObject settings{{"version", 1}, {"approved", QJsonArray{QString(64, 'a')}},
                {"attempts", QJsonObject{}}, {"requestsAllowed", false}, {"servicePort", 48765}};
            QVERIFY(permissions.write(QJsonDocument(settings).toJson()) > 0);
        }
        VoiceSession session(profilePath);
        LocalChannel channel(session, dir.filePath("channel.json"), TlsIdentity::create());
        QCOMPARE(channel.property("channelName").toString(), QString("Existing channel"));
        if (existingPermissions) {
            QCOMPARE(channel.configuredPort(), 48765);
            QVERIFY(!channel.requestsAllowed());
            QFile permissions(dir.filePath("channel.json"));
            QVERIFY(permissions.open(QIODevice::ReadOnly));
            QCOMPARE(QJsonDocument::fromJson(permissions.readAll()).object().value("approved").toArray(),
                     QJsonArray{QString(64, 'a')});
        }
        bool renamed = false;
        QVERIFY(QMetaObject::invokeMethod(&channel, "setChannelName", Q_RETURN_ARG(bool, renamed), Q_ARG(QString, "Server name")));
        QVERIFY(renamed);
        QVERIFY(session.setUserName("Another person"));
        VoiceSession noPersonalProfile(QString{});
        LocalChannel restored(noPersonalProfile, dir.filePath("channel.json"), TlsIdentity::create());
        QCOMPARE(restored.property("channelName").toString(), QString("Server name"));
    }
    void hostPresetsAreAtomicAndCannotUndoRuntimeBans() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Person");
        const auto clientId = TlsIdentity::create().id();
        QVERIFY(host.channel.configureHost({{"channelName", "Server"}, {"approvedClients", QJsonArray{clientId}}, {"messageLifetimeDays", 7}}));
        QVERIFY(host.channel.setBlocked(clientId, true));
        QVERIFY(host.channel.configureHost({{"approvedClients", QJsonArray{clientId}}}));
        QCOMPARE(host.channel.blockedClients().size(), 1);
        const auto expected = host.channel.hostConfiguration();
        QVERIFY(!host.channel.configureHost({{"channelName", "Changed"}, {"port", 0}}));
        QCOMPARE(host.channel.hostConfiguration(), expected);
        QVERIFY(!host.channel.setChannelName("Line\nTwo"));
        QCOMPARE(host.channel.hostConfiguration(), expected);
        QVERIFY(!host.channel.configureHost({{"channelName", "Changed"}, {"blockedClients", QJsonArray{QString(64, 'f'), "bad"}}}));
        QCOMPARE(host.channel.hostConfiguration(), expected);
        Device restored(dir.filePath("host"), "Person");
        QCOMPARE(restored.channel.hostConfiguration(), expected);
        QVERIFY(restored.channel.setBlocked(clientId, false));
        QVERIFY(restored.channel.blockedClients().isEmpty());
        VoiceSession transient;
        LocalChannel unwritable(transient, dir.filePath("missing/channel.json"), TlsIdentity::create());
        const auto before = unwritable.hostConfiguration();
        QVERIFY(!unwritable.configureHost({{"hostName", "Changed host"}, {"channelName", "Changed"}, {"port", 54321}, {"messageLifetimeDays", 30}}));
        QCOMPARE(unwritable.hostConfiguration(), before);
    }
    void addChannelCandidatesExcludeSavedHostsAndDuplicateEndpoints() {
        QTemporaryDir dir;
        const auto fixedClock = [] { return qint64(1700000000000LL); };
        QHostAddress discoveryDestination;
        const auto discoveryInterface = multicastInterface();
        for (const auto& entry : discoveryInterface.addressEntries())
            if (entry.ip().protocol() == QAbstractSocket::IPv4Protocol) { discoveryDestination = entry.ip(); break; }
        QVERIFY(!discoveryDestination.isNull());
        Device observer(dir.filePath("observer"), "Observer", TlsIdentity::create(), fixedClock);
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), fixedClock);
        QVERIFY(observer.channel.listen(discoveryDestination));
        QVERIFY(host.channel.listen(discoveryDestination));
        QVERIFY(observer.channel.startDiscovery());
        QUdpSocket announcements;
        QVERIFY(announcements.bind(discoveryDestination, 0));
        announcements.setMulticastInterface(discoveryInterface);
        announcements.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        announcements.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        QTcpServer anotherEndpoint;
        QVERIFY(anotherEndpoint.listen(QHostAddress::LocalHost));
        const auto advertise = [&](QString id, QString name, int port) {
            const auto data = QJsonDocument(QJsonObject{{"protocol", "squadspeak/1"},
                {"id", id}, {"name", name}, {"port", port}}).toJson(QJsonDocument::Compact);
            return announcements.writeDatagram(data, QHostAddress("239.255.85.73"), 48762) == data.size();
        };
        const auto duplicate = TlsIdentity::create().id();
        const auto another = TlsIdentity::create().id();
        QVERIFY(advertise(host.channel.ownId(), "Host", host.channel.port()));
        QVERIFY(advertise(duplicate, "Duplicate endpoint", host.channel.port()));
        const auto hasHost = [&](const QString& id) {
            const auto hosts = observer.channel.hosts();
            return std::any_of(hosts.cbegin(), hosts.cend(),
                [&](const auto& value) { return value.toMap().value("id").toString() == id; });
        };
        QTRY_VERIFY(hasHost(host.channel.ownId()));
        QTRY_VERIFY(hasHost(duplicate));
        auto candidates = [&] {
            QVariantList deliberate;
            for (const auto& value : observer.channel.property("availableHosts").toList()) {
                const auto id = value.toMap().value("id").toString();
                if (id == host.channel.ownId() || id == duplicate || id == another)
                    deliberate.append(value);
            }
            return deliberate;
        };
        QTRY_COMPARE(candidates().size(), 1);
        QVERIFY(host.channel.decide(observer.channel.ownId(), true));
        QVERIFY(observer.channel.openChat(host.channel.ownId(), discoveryDestination.toString(), host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady());
        QTRY_VERIFY(hasHost(host.channel.ownId()));
        QTRY_VERIFY(hasHost(duplicate));
        QTRY_VERIFY(candidates().isEmpty());
        QVERIFY(advertise(host.channel.ownId(), "Renamed host", host.channel.port()));
        QTest::qWait(50);
        QVERIFY(candidates().isEmpty());
        QVERIFY(observer.channel.removeChannel(host.channel.ownId()));
        const auto anotherPort = anotherEndpoint.serverPort();
        QTRY_VERIFY([&] {
            advertise(host.channel.ownId(), "Host", host.channel.port());
            advertise(duplicate, "Duplicate endpoint", host.channel.port());
            return candidates().size() == 1;
        }());
        QTRY_VERIFY([&] {
            advertise(host.channel.ownId(), "Host", host.channel.port());
            advertise(duplicate, "Duplicate endpoint", host.channel.port());
            advertise(another, "Another port", anotherPort);
            return candidates().size() == 2;
        }());
    }

    void absoluteDnsNamesKeepTheirTrailingDot() {
        QTemporaryDir dir;
        Device client(dir.filePath("client"), "Client");
        const auto targetId = TlsIdentity::create().id();
        for (const auto& name : {QString("Voice.Example."), QString("LOCALHOST."), QString("Voice.LOCALHOST.")}) {
            QVERIFY(client.channel.openChat(targetId, name, 48763));
            QCOMPARE(client.channel.savedChannels().first().toMap().value("address").toString(), name.toLower());
            QVERIFY(client.channel.closeChat(targetId));
        }
    }
    void dnsNamesReachIpv6OnlyChatAndControlTargets_data() {
        QTest::addColumn<QString>("name");
        QTest::newRow("localhost") << QString("localhost");
        QTest::newRow("localhost-subdomain") << QString("device.localhost");
        QTest::newRow("absolute-localhost") << QString("device.localhost.");
    }
    void dnsNamesReachIpv6OnlyChatAndControlTargets() {
        QFETCH(QString, name);
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), client(dir.filePath("client"), "Client");
        QVERIFY(target.channel.listen(QHostAddress::LocalHostIPv6));
        QVERIFY(target.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openAddress(name + ":" + QString::number(target.channel.port())));
        // Address discovery and chat admission are separate TLS handshakes.
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.chatReady(), 10000);
        QCOMPARE(client.channel.savedChannels().first().toMap().value("address").toString(), name);
        QVERIFY(target.channel.setRemotePermission(client.channel.ownId(), true));
        QTRY_COMPARE(client.channel.remoteOffers().size(), 1);
        QVERIFY(client.channel.chooseRemoteOffer(target.channel.ownId()));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.controlConnected(), 10000);
    }

    void dnsReconnectFollowsAddressFamilyChange() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        Device client(dir.filePath("client"), "Client");
        QVERIFY(host->channel.listen(QHostAddress::LocalHostIPv6));
        const auto port = host->channel.port();
        QVERIFY(host->channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.joinAddress("localhost:" + QString::number(port)));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 10000);
        host.reset();
        QTRY_VERIFY(!client.channel.joined());
        host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost, port));
        // Voice admission and the fresh chat key arrive in separate frames.
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined() && client.channel.chatReady(), 30000);
        QCOMPARE(client.channel.savedChannels().first().toMap().value("address").toString(), QString("localhost"));
        QVERIFY(client.channel.sendChat("After address change"));
        QTRY_COMPARE(memberMessages(client.channel).size(), 1);
    }

    void dnsIdentityFailureDoesNotTryAnotherAddressFamily() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), client(dir.filePath("client"), "Client");
        QVERIFY(target.channel.listen(QHostAddress::LocalHostIPv6));
        const auto port = target.channel.port();
        QVERIFY(target.channel.decide(client.channel.ownId(), true));
        const auto address = "localhost:" + QString::number(port);
        QVERIFY(client.channel.openAddress(address));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.chatReady(), 10000);
        QVERIFY(client.channel.closeChat(target.channel.ownId()));
        Device replacement(dir.filePath("replacement"), "Replacement");
        QVERIFY(replacement.channel.listen(QHostAddress::LocalHost, port));
        QVERIFY(client.channel.openAddress(address));
        QTRY_VERIFY_WITH_TIMEOUT(!client.channel.directBusy(), 10000);
        QVERIFY2(client.channel.status().contains("different device identity"), qPrintable(client.channel.status()));
        QVERIFY(!client.channel.chatReady());
        QVERIFY(replacement.channel.requests().isEmpty());
    }

    void headlessTemporarilySuspendsRemoteControlWithoutErasingGrants() {
        QTemporaryDir dir;
        const auto targetIdentity = TlsIdentity::create(), controllerIdentity = TlsIdentity::create();
        auto target = std::make_unique<Device>(dir.filePath("target"), "Target", targetIdentity);
        auto controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", controllerIdentity);
        QVERIFY(target->channel.listen(QHostAddress::LocalHost));
        const auto port = target->channel.port();
        QVERIFY(target->channel.decide(controllerIdentity.id(), true));
        QVERIFY(controller->join(target->channel)); QTRY_VERIFY(controller->channel.chatReady());
        QVERIFY(target->channel.setRemotePermission(controllerIdentity.id(), true));
        QTRY_COMPARE(controller->channel.remoteOffers().size(), 1);
        QVERIFY(controller->channel.chooseRemoteOffer(targetIdentity.id()));
        QTRY_VERIFY(controller->channel.controlConnected());
        target.reset();
        target = std::make_unique<Device>(dir.filePath("target"), "Target", targetIdentity);
        QVERIFY(target->channel.listen(QHostAddress::LocalHost, port));
        QVERIFY(target->channel.initialize(true));
        QTRY_VERIFY_WITH_TIMEOUT(controller->channel.controlStatus().contains("unavailable"), 6000);
        QVERIFY(controller->channel.remoteMode());
        QVERIFY(!controller->channel.controlConnected());
        target.reset();
        target = std::make_unique<Device>(dir.filePath("target"), "Target", targetIdentity);
        QVERIFY(target->channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(controller->channel.controlConnected(), 6000);
        controller.reset();
        {
            Device server(dir.filePath("controller"), "Controller", controllerIdentity);
            QVERIFY(server.channel.startService(QHostAddress::LocalHost, 0));
            QVERIFY(server.channel.initialize(true));
            QTest::qWait(150);
            QVERIFY(!server.channel.remoteMode()); QVERIFY(!server.channel.controlConnected());
            QVERIFY(!server.channel.chooseRemoteOffer(targetIdentity.id()));
            QVERIFY(!server.channel.openChat(server.channel.ownId(), "127.0.0.1", server.channel.port()));
            QVERIFY(!server.channel.chatReady());
        }
        controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", controllerIdentity);
        QVERIFY(controller->channel.remoteMode());
        QTRY_VERIFY_WITH_TIMEOUT(controller->channel.controlConnected(), 6000);
    }

    void remoteAvailabilityFollowsTargetModeWithoutRevokingPermissions() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), destination(dir.filePath("destination"), "Destination"),
            viewer(dir.filePath("viewer"), "Viewer"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(destination.channel.listen(QHostAddress::LocalHost));
        for (auto* client : {&viewer, &controller}) {
            QVERIFY(target.channel.decide(client->channel.ownId(), true));
            QVERIFY(client->channel.openChat(target.channel.ownId(), "127.0.0.1", target.channel.port()));
            QTRY_VERIFY(client->channel.chatReady());
            QVERIFY(target.channel.setRemotePermission(client->channel.ownId(), true));
            QTRY_COMPARE(client->channel.remoteOffers().size(), 1);
        }
        QVERIFY(controller.channel.chooseRemoteOffer(target.channel.ownId()));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(destination.channel.decide(target.channel.ownId(), true));
        QVERIFY(target.channel.openChat(destination.channel.ownId(), "127.0.0.1", destination.channel.port()));
        QTRY_VERIFY(target.channel.chatReady());
        QVERIFY(destination.channel.setRemotePermission(target.channel.ownId(), true));
        QTRY_COMPARE(target.channel.remoteOffers().size(), 1);
        QVERIFY(target.channel.chooseRemoteOffer(destination.channel.ownId()));
        QTRY_VERIFY(target.channel.controlConnected());
        QTRY_VERIFY(viewer.channel.remoteOffers().isEmpty());
        QVERIFY(!viewer.channel.chooseRemoteOffer(target.channel.ownId()));
        QTRY_VERIFY(!controller.channel.controlConnected());
        QVERIFY(controller.channel.remoteMode());
        QCOMPARE(target.channel.controllers().size(), 2);
        QVERIFY(viewer.channel.chatReady());
        QTRY_VERIFY(target.channel.setRemoteMode(false));
        QTRY_COMPARE(viewer.channel.remoteOffers().size(), 1);
        QTRY_VERIFY_WITH_TIMEOUT(controller.channel.controlConnected(), 6000);
        QCOMPARE(target.channel.controllers().size(), 2);
        QVERIFY(target.channel.initialize(true));
        QTRY_VERIFY(viewer.channel.remoteOffers().isEmpty());
        QTRY_VERIFY(!controller.channel.controlConnected());
        QVERIFY(controller.channel.remoteMode());
        QCOMPARE(target.channel.controllers().size(), 2);
        QVERIFY(viewer.channel.chatReady());
    }

    void savedEndpointSurvivesDiscoveryAndExplicitRejoins_data() {
        QTest::addColumn<QString>("address");
        QTest::newRow("dns") << QString("localhost");
        QTest::newRow("loopback") << QString("127.0.0.1");
    }

    void savedEndpointSurvivesDiscoveryAndExplicitRejoins() {
        QFETCH(QString, address);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::AnyIPv4));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openAddress(address + ":" + QString::number(host.channel.port())));
        QTRY_VERIFY(client.channel.chatReady());
        const auto interface = multicastInterface();
        QVERIFY(interface.isValid());
        QVERIFY(client.channel.startDiscovery());
        QUdpSocket publisher;
        QVERIFY(publisher.bind(QHostAddress(QHostAddress::AnyIPv4), 0));
        publisher.setMulticastInterface(interface);
        publisher.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        publisher.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        const auto announcement = QJsonDocument(QJsonObject{{"protocol", "squadspeak/1"}, {"id", host.channel.ownId()},
            {"name", "Host"}, {"port", host.channel.port()}}).toJson(QJsonDocument::Compact);
        QVERIFY(publisher.writeDatagram(announcement, QHostAddress("239.255.85.73"), 48762) > 0);
        const auto discovered = [&] {
            for (const auto& value : client.channel.hosts()) {
                const auto entry = value.toMap();
                if (entry.value("id").toString() == host.channel.ownId()) {
                    const QHostAddress endpoint(entry.value("address").toString());
                    return !endpoint.isNull() && !endpoint.isLoopback();
                }
            }
            return false;
        };
        QTRY_VERIFY(discovered());
        QVERIFY(joinSavedVoice(client.channel, host.channel.ownId()));
        QCOMPARE(client.channel.savedChannels().first().toMap().value("address").toString(), address);
        QVERIFY(client.channel.closeChat(host.channel.ownId()));
        QVERIFY(client.channel.openSavedChat(host.channel.ownId()));
        QTRY_VERIFY(client.channel.chatReady());
        QCOMPARE(client.channel.savedChannels().first().toMap().value("address").toString(), address);
    }

    void hostOnlyIgnoresSavedVoiceAndRemoteIntent() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device target(dir.filePath("target"), "Target");
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.channel.decide(identity.id(), true));
        {
            Device client(dir.filePath("server"), "Server", identity);
            QVERIFY(client.join(target.channel)); QTRY_VERIFY(client.channel.chatReady());
            QVERIFY(client.channel.setAutoJoin(target.channel.ownId(), true));
        }
        Device server(dir.filePath("server"), "Server", identity);
        QVERIFY(server.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(server.channel.initialize(true));
        QTest::qWait(150);
        QVERIFY(server.channel.hosting()); QVERIFY(!server.channel.joined());
        QVERIFY(!server.channel.chatReady());
        QVERIFY(!server.channel.joinSaved(target.channel.ownId()));
        QVERIFY(!server.channel.openSavedChat(target.channel.ownId()));
        QVERIFY(!server.channel.join(server.channel.ownId(), "127.0.0.1", server.channel.port()));
        QVERIFY(!server.channel.openChat(server.channel.ownId(), "127.0.0.1", server.channel.port()));
        QVERIFY(!server.channel.chatReady());
        QVERIFY(!server.channel.setRemoteMode(true));
        QVERIFY(!server.channel.remoteMode());
        QVERIFY(!server.channel.savedChannels().isEmpty());
    }

    void headlessRequiresApprovalEvenWithNoOwnerOrAfterPassword() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Headless host");
        Device client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(host.channel.initialize(true));
        QVERIFY(client.join(host.channel));
        QTRY_VERIFY(client.channel.joined() || !host.channel.requests().isEmpty());
        QVERIFY(!client.channel.joined());
        QCOMPARE(host.channel.requests().size(),1);
        QVERIFY(host.channel.decide(client.channel.ownId(),true));
        QTRY_VERIFY(client.channel.joined());
        QVERIFY(host.channel.requests().isEmpty());

        Device passwordHost(dir.filePath("password-host"), "Password host");
        Device passwordClient(dir.filePath("password-client"), "Password client");
        QVERIFY(passwordHost.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(passwordHost.channel.initialize(true));
        QVERIFY(passwordHost.channel.setHostPassword("headless-secret"));
        QTRY_VERIFY(!passwordHost.channel.passwordBusy());
        QVERIFY(passwordClient.join(passwordHost.channel));
        QTRY_VERIFY_WITH_TIMEOUT(passwordClient.channel.passwordRequired(), 6000);
        QVERIFY(!passwordClient.channel.joined());
        QVERIFY(passwordClient.channel.submitPassword("headless-secret", false));
        QTRY_COMPARE(passwordHost.channel.requests().size(),1);
        QVERIFY(!passwordClient.channel.joined());
        QVERIFY(passwordHost.channel.decide(passwordClient.channel.ownId(),true));
        QTRY_VERIFY_WITH_TIMEOUT(passwordClient.channel.joined(), 6000);

        Device wrongPasswordClient(dir.filePath("wrong-password-client"), "Wrong password");
        QVERIFY(wrongPasswordClient.join(passwordHost.channel));
        QTRY_VERIFY(wrongPasswordClient.channel.passwordRequired());
        QVERIFY(wrongPasswordClient.channel.submitPassword("wrong-secret", false));
        QTRY_VERIFY(wrongPasswordClient.channel.passwordRetrySeconds() > 0);
        QVERIFY(!wrongPasswordClient.channel.joined());
        QVERIFY(!wrongPasswordClient.channel.chatReady());
        QVERIFY(passwordHost.channel.requests().isEmpty());

        Device bannedHost(dir.filePath("banned-host"), "Banned host");
        Device bannedClient(dir.filePath("banned-client"), "Banned client");
        QVERIFY(bannedHost.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(bannedHost.channel.setBlocked(bannedClient.channel.ownId(), true));
        QVERIFY(bannedHost.channel.setHostPassword("headless-secret"));
        QTRY_VERIFY(!bannedHost.channel.passwordBusy());
        QVERIFY(bannedHost.channel.initialize(true));
        QVERIFY(bannedClient.join(bannedHost.channel));
        QTRY_VERIFY_WITH_TIMEOUT(bannedClient.channel.status().contains("blocked"), 6000);
        QVERIFY(!bannedClient.channel.joined());
        QVERIFY(!bannedClient.channel.passwordRequired());
        QVERIFY(bannedHost.channel.requests().isEmpty());
    }

    void accessDecisionsNotifyBothSides_data() {
        QTest::addColumn<bool>("allow");
        QTest::addColumn<bool>("control");
        QTest::newRow("access-accepted") << true << false;
        QTest::newRow("access-rejected") << false << false;
        QTest::newRow("control-accepted") << true << true;
        QTest::newRow("control-rejected") << false << true;
    }
    void accessDecisionsNotifyBothSides() {
        QFETCH(bool, allow);
        QFETCH(bool, control);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        if (control) QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QSignalSpy hostEvents(&host.channel, &LocalChannel::channelEvent);
        QSignalSpy clientEvents(&client.channel, &LocalChannel::channelEvent);
        QVERIFY(control ? client.channel.pairAddress("127.0.0.1:" + QString::number(host.channel.port())) : client.join(host.channel));
        QTRY_COMPARE(control ? host.channel.controlRequests().size() : host.channel.requests().size(), 1);
        QTRY_COMPARE(hostEvents.size(), 1);
        QCOMPARE(hostEvents.first().first().toString(), QString("request"));
        QVERIFY(hostEvents.first().at(1).toString().contains("Client"));
        QVERIFY(control ? host.channel.decideControl(client.channel.ownId(), allow) : host.channel.decide(client.channel.ownId(), allow));
        const auto kind = allow ? QString("accepted") : QString("rejected");
        QTRY_COMPARE(hostEvents.size(), 2);
        QCOMPARE(hostEvents.last().first().toString(), kind);
        QTRY_VERIFY(std::any_of(clientEvents.cbegin(), clientEvents.cend(), [&](const auto& event) {
            return event.first().toString() == kind && !event.at(1).toString().isEmpty();
        }));
        const auto count = hostEvents.size();
        if (control && allow) QVERIFY(!host.channel.decideControl(client.channel.ownId(), true));
        else QVERIFY(control ? host.channel.decideControl(client.channel.ownId(), false) : host.channel.decide(client.channel.ownId(), allow));
        QCOMPARE(hostEvents.size(), count); // Reapplying a stored decision is silent.
    }
    void accessRequestsExposeAuthenticatedPeerServiceMetadata() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        Device client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.setChannelName("Client service"));
        QVERIFY(client.join(host.channel));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        const auto request = host.channel.requests().first().toMap();
        QCOMPARE(request.value("id").toString(), client.channel.ownId());
        QCOMPARE(request.value("name").toString(), QString("Client"));
        QCOMPARE(request.value("avatarId").toString(), QString("mossling"));
        QCOMPARE(request.value("address").toString(), QString("127.0.0.1"));
        QCOMPARE(request.value("channel").toString(), QString("Client service"));
        QCOMPARE(request.value("port").toInt(), int(client.channel.port()));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
    }

    void headlessRequiresApprovalAndDesktopKeepsItsOwnRequestSetting() {
        QTemporaryDir dir;
        const auto hostIdentity = TlsIdentity::create(), clientIdentity = TlsIdentity::create();
        {
            Device headless(dir.filePath("host"), "Headless host", hostIdentity);
            Device client(dir.filePath("client"), "Client", clientIdentity);
            QVERIFY(headless.channel.configureHost({{"requestsAllowed", false}}));
            QVERIFY(headless.channel.startService(QHostAddress::LocalHost, 0));
            QVERIFY(headless.channel.initialize(true));
            const auto generated = headless.channel.hostConfiguration().value("hostName").toString();
            QVERIFY(!generated.isEmpty());
            QCOMPARE(VoiceSession::validatedName(generated), generated);
            {
                Device restored(dir.filePath("host"), "Unused profile", hostIdentity);
                QCOMPARE(restored.channel.hostConfiguration().value("hostName").toString(), generated);
            }
            QVERIFY(headless.channel.configureHost({{"hostName", "Willow Station"}}));
            QVERIFY(!headless.channel.configureHost({{"hostName", "Changed"}, {"port", 0}}));
            QCOMPARE(headless.channel.hostConfiguration().value("hostName").toString(), QString("Willow Station"));
            QVERIFY(headless.channel.requestsAllowed());
            QVERIFY(client.join(headless.channel));
            QTRY_COMPARE(headless.channel.requests().size(),1);
            QVERIFY(!client.channel.joined());
            QVERIFY(headless.channel.decide(client.channel.ownId(),true));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 6000);
            QTRY_COMPARE(client.channel.savedChannels().first().toMap().value("ownerName").toString(), QString("Willow Station"));
            QVERIFY(headless.channel.hostParticipants().size() == 1);
            QVERIFY(!headless.channel.joined());
            QVERIFY(headless.channel.requests().isEmpty());
        }
        {
            Device desktop(dir.filePath("host"), "Desktop host", hostIdentity);
            QCOMPARE(desktop.channel.hostConfiguration().value("hostName").toString(), QString("Willow Station"));
            Device client(dir.filePath("client-restarted"), "Client restarted", clientIdentity);
            QVERIFY(!desktop.channel.requestsAllowed());
            QVERIFY(desktop.channel.hostConfiguration().value("approvedClients").toArray().contains(clientIdentity.id()));
            QVERIFY(desktop.channel.setRequestsAllowed(true));
            QVERIFY(desktop.channel.listen(QHostAddress::LocalHost));
            QVERIFY(client.join(desktop.channel));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 6000);
            QVERIFY(desktop.channel.requests().isEmpty());
            Device other(dir.filePath("new-client"),"New client");
            QVERIFY(other.join(desktop.channel));
            QTRY_COMPARE(desktop.channel.requests().size(),1);
            QVERIFY(!other.channel.joined());
        }
    }

    void repeatedVoiceJoinKeepsConnectionAndHistory() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), member(dir.filePath("member"), "Member");
        Device observer(dir.filePath("observer"), "Observer");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(member.channel.ownId(), true));
        QVERIFY(host.channel.decide(observer.channel.ownId(), true));
        QVERIFY(observer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady());
        QVERIFY(member.joinAndWait(host.channel));
        QTRY_COMPARE(observer.channel.notices().size(), 1);
        QVERIFY(observer.channel.messages().isEmpty());
        QSignalSpy events(&member.channel, &LocalChannel::channelEvent);
        for (int repeat = 0; repeat < 3; ++repeat) {
            QVERIFY(member.join(host.channel));
            QVERIFY(member.channel.joined());
            QVERIFY(member.channel.joinSaved(host.channel.ownId()));
            QVERIFY(member.channel.joined());
        }
        QVERIFY(member.channel.sendChat("Still connected"));
        QTRY_COMPARE(observer.channel.messages().size(), 1);
        QCOMPARE(observer.channel.messages().last().toMap().value("text").toString(), QString("Still connected"));
        QCOMPARE(observer.channel.notices().size(), 1);
        QCOMPARE(events.size(), 0);
        QCOMPARE(host.channel.hostParticipants().size(), 1);
    }

    void leavingAndClosingPublishOneLocalNoticeWithoutStoredMessages() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), witness(dir.filePath("witness"), "Witness");
        auto member = std::make_unique<Device>(dir.filePath("member"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(witness.channel.ownId(), true));
        QVERIFY(host.channel.decide(member->channel.ownId(), true));
        QVERIFY(witness.join(host.channel));
        QTRY_VERIFY(witness.channel.joined() && witness.channel.chatReady());
        QSignalSpy events(&witness.channel, &LocalChannel::channelEvent);
        QVERIFY(member->join(host.channel));
        QTRY_COMPARE(witness.channel.notices().size(), 2);
        QVERIFY(member->channel.leave());
        QTRY_COMPARE(witness.channel.notices().size(), 3);
        QCOMPARE(member->channel.notices().last().toMap().value("event").toMap().value("kind").toString(), QString("left"));
        QVERIFY(member->channel.leave());
        QCOMPARE(member->channel.notices().size(), 2);
        QVERIFY(member->join(host.channel));
        QTRY_COMPARE(witness.channel.notices().size(), 4);
        member.reset();
        QTRY_COMPARE_WITH_TIMEOUT(witness.channel.notices().size(), 5, 2000);
        QCOMPARE(events.size(), 4);
        QCOMPARE(events.last().first().toString(), QString("memberLeave"));
        QVERIFY(witness.channel.messages().isEmpty());
        QTRY_VERIFY(!witness.channel.historyLoading());
        QVERIFY(witness.channel.refreshChat());
        QTRY_VERIFY(!witness.channel.historyLoading());
        QCOMPARE(witness.channel.notices().size(), 5);
        QCOMPARE(events.size(), 4);
    }

    void membershipNoticesAreLocalAndModerationKeepsHostLifetime() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("events"), "Host", identity, [&] { return now; });
        Device observer(dir.filePath("observer"), "Observer"), member(dir.filePath("member"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setMessageLifetimeDays(7));
        QVERIFY(host.channel.decide(observer.channel.ownId(), true));
        QVERIFY(host.channel.decide(member.channel.ownId(), true));
        QVERIFY(observer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QVERIFY(member.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady() && member.channel.chatReady());
        QVERIFY(observer.channel.messages().isEmpty());
        QVERIFY(observer.channel.property("notices").toList().isEmpty());
        QVERIFY(member.joinAndWait(host.channel));
        QTRY_COMPARE(observer.channel.property("notices").toList().size(), 1);
        QVERIFY(observer.channel.messages().isEmpty());
        QVERIFY(member.channel.leave()); QTRY_VERIFY(!member.channel.joined());
        QTRY_COMPARE(observer.channel.property("notices").toList().size(), 2);
        QVERIFY(observer.channel.messages().isEmpty());
        QVERIFY(member.joinAndWait(host.channel));
        QTRY_COMPARE(observer.channel.property("notices").toList().size(), 3);
        QVERIFY(observer.channel.messages().isEmpty());
        QVERIFY(host.channel.kick(member.channel.ownId())); QTRY_VERIFY(!member.channel.joined());
        QTRY_COMPARE(observer.channel.messages().size(), 1);
        QVERIFY(member.joinAndWait(host.channel));
        QTRY_COMPARE(observer.channel.property("notices").toList().size(), 4);
        QVERIFY(host.channel.setBlocked(member.channel.ownId(), true)); QTRY_VERIFY(!member.channel.joined());
        QTRY_COMPARE(observer.channel.messages().size(), 2);
        QCOMPARE(observer.channel.property("notices").toList().size(), 4);
        const QStringList localKinds{"joined", "left", "joined", "joined"};
        for (int i = 0; i < localKinds.size(); ++i) {
            const auto event = observer.channel.property("notices").toList().at(i).toMap().value("event").toMap();
            QCOMPARE(event.value("kind").toString(), localKinds.at(i));
            QCOMPARE(event.value("name").toString(), QString("Member"));
        }
        QVERIFY(observer.channel.refreshChat()); QTRY_VERIFY(!observer.channel.historyLoading());
        QCOMPARE(observer.channel.property("notices").toList().size(), 4);
        const QStringList kinds{"kicked", "banned"};
        const QStringList texts{"Member was kicked.", "Member was banned from the channel."};
        for (int i = 0; i < kinds.size(); ++i) {
            const auto record = observer.channel.messages().at(i).toMap();
            QCOMPARE(record.value("text").toString(), texts.at(i));
            const auto event = record.value("event").toMap();
            QCOMPARE(event.value("kind").toString(), kinds.at(i));
            QCOMPARE(event.value("member").toString(), member.channel.ownId());
            QCOMPARE(event.value("name").toString(), QString("Member"));
            QCOMPARE(record.value("name").toString(), QString("System"));
            QCOMPARE(record.value("avatarId").toString(), QString("system"));
            QVERIFY(record.value("sender").toString() != host.channel.ownId());
            QCOMPARE(record.value("expires").toLongLong() - record.value("created").toLongLong(), 7 * ChatHistory::lifetime);
        }
        QVERIFY(observer.channel.sendChat("System-looking user text is still a member message."));
        QTRY_COMPARE(observer.channel.messages().size(), 3);
        QVERIFY(!observer.channel.messages().last().toMap().contains("event"));
        host.channel.stopHost();
        ChatHistory saved(dir.filePath("events.channel.chat"), identity, now);
        QCOMPARE(saved.page().value("records").toArray().size(), 3);
        QVERIFY(ChatHistory::validMessage(saved.page().value("records").toArray().first().toObject()));
        auto malformed = saved.page().value("records").toArray().first().toObject();
        malformed.insert("event", QJsonObject{{"kind", "joined"}, {"member", "invalid-device"}, {"name", "Member"}});
        QVERIFY(!ChatHistory::validMessage(malformed));
        QVERIFY(saved.expire(now + 7 * ChatHistory::lifetime)); QVERIFY(saved.page().value("records").toArray().isEmpty());
    }

    void futureSystemEventSurvivesEncryptedHistoryRestart() {
        QTemporaryDir directory;
        const auto identity = TlsIdentity::create();
        const qint64 now = 1700000000000;
        const auto path = directory.filePath("history");
        QJsonObject receipt;
        {
            ChatHistory history(path, identity, now);
            receipt = history.append(identity.id(), "System", QUuid::createUuid().toString(QUuid::WithoutBraces),
                "A feature this client does not know.", now, {}, "system", ChatHistory::lifetime,
                {{"kind", "future.notice.v2"}, {"future", QJsonObject{{"value", 2}}}});
            QCOMPARE(history.page().value("records").toArray().size(), 1);
        }
        ChatHistory restored(path, identity, now + 1);
        QCOMPARE(restored.page().value("records").toArray().size(), 1);
        QCOMPARE(restored.page().value("records").toArray().first().toObject(), receipt);
        QVERIFY(restored.expire(now + ChatHistory::lifetime));
        QVERIFY(restored.page().value("records").toArray().isEmpty());
    }

    void rosterDepartureExtensionsPreserveBaseline_data() {
        QTest::addColumn<QJsonValue>("departures"); QTest::addColumn<QString>("expected");
        const QString id(64, 'f');
        QTest::newRow("missing") << QJsonValue{} << QString("memberLeave");
        QTest::newRow("future-kind") << QJsonValue(QJsonObject{{id, "moved-v2"}}) << QString("memberLeave");
        QTest::newRow("future-value") << QJsonValue(QJsonObject{{id, QJsonObject{{"v2", true}}}}) << QString("memberLeave");
        QTest::newRow("future-envelope") << QJsonValue(QJsonArray{id}) << QString("memberLeave");
        QTest::newRow("kick") << QJsonValue(QJsonObject{{id, "kicked"}}) << QString("kick");
        QTest::newRow("ban") << QJsonValue(QJsonObject{{id, "banned"}}) << QString("ban");
    }
    void rosterDepartureExtensionsPreserveBaseline() {
        QFETCH(QJsonValue, departures); QFETCH(QString, expected);
        QTemporaryDir dir; Device client(dir.filePath("client"), "Listener");
        const auto identity = TlsIdentity::create();
        auto configuration = identity.configuration(); configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable() > 4); socket->readAll();
        socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
        const QJsonObject listener{{"id", client.channel.ownId()}, {"name", "Listener"}, {"available", true}, {"muted", false}};
        const QJsonObject departing{{"id", QString(64, 'f')}, {"name", "Departing"}, {"available", true}, {"muted", false}};
        QJsonObject roster{{"type", "roster"}, {"host", identity.id()}, {"members", QJsonArray{listener, departing}}};
        socket->write(wireFrame(roster)); QTRY_COMPARE(client.channel.participants().size(), 2);
        QSignalSpy events(&client.channel, &LocalChannel::channelEvent);
        roster.insert("members", QJsonArray{listener}); roster.insert("departures", departures);
        socket->write(wireFrame(roster)); QTRY_COMPARE(client.channel.participants().size(), 1);
        QCOMPARE(events.count(), 1); QCOMPARE(events.first().first().toString(), expected);
        auto updated = listener; updated.insert("name", "Barrier");
        roster.insert("members", QJsonArray{updated});
        socket->write(wireFrame(roster));
        QTRY_COMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Barrier"));
        QCOMPARE(events.count(), 1); QVERIFY(client.channel.joined());
    }

    void officeClientAcceptsOnlyCompleteCompatiblePlans_data() {
        QTest::addColumn<QString>("scenario");
        for(const auto* name:{"new-decoration","oversize","missing-start","repeated-part","interleaved","media-interleaved",
                               "changed-size","no-capability","label-overflow"})
            QTest::newRow(name)<<QString::fromLatin1(name);
    }

    void officeClientAcceptsOnlyCompleteCompatiblePlans() {
        QFETCH(QString,scenario);
        QTemporaryDir dir;
        static const auto identity=TlsIdentity::create(), reader=TlsIdentity::create();
        Device client(dir.filePath("client"),"Reader",reader);
        auto config=identity.configuration();
        config.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server;
        server.setSslConfiguration(config);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(),"127.0.0.1",server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* socket=qobject_cast<QSslSocket*>(server.nextPendingConnection());
        QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable()>4);
        socket->readAll();
        QJsonArray capabilities{"office"};
        if (scenario == "media-interleaved") capabilities.append("udp-audio");
        if(scenario!="no-capability") capabilities.append("office-plan-parts");
        socket->write(wireFrame({{"type","join"},{"result","accepted"},{"capabilities",capabilities}}));
        QJsonObject room{{"id",identity.id()},{"name","Gallery"},{"parent",-1},{"door",-1},
                         {"w",10},{"h",9},{"theme",0},{"items",QJsonArray{QJsonValue(QJsonArray{3,0,51,3,0,1})}}};
        const QJsonArray label{-5011,15111,QString(24,'A')};
        if(scenario=="label-overflow") {
            QJsonArray ink;
            for(int i=0;i<69;++i)for(const auto v:label)ink.append(v);
            room.insert("ink",ink); // 1,794 of 1,800 units
        }
        if(scenario=="new-decoration")room.insert("futureLight",true);
        socket->write(wireFrame({{"type","office"},{"time",1000},{"extended",false},{"rooms",QJsonArray{room}}}));
        QTRY_VERIFY(!client.channel.office().isEmpty());
        if(scenario=="new-decoration") {
            const auto view=client.channel.office()["rooms"].toList().first().toMap();
            QCOMPARE(view["name"].toString(),QString("Gallery"));
            QVERIFY(!view.contains("futureLight"));
            return;
        }
        if(scenario=="label-overflow") {
            socket->write(wireFrame({{"type","office"},{"index",0},{"ink",label}}));
        } else {
            auto part=[](int size,int offset) {
                QByteArray bytes(65536,' ');
                bytes[0]=char(ChannelWire::PlanPart);
                qToBigEndian<quint32>(size,bytes.data()+1);
                qToBigEndian<quint32>(offset,bytes.data()+5);
                return framedBytes(bytes);
            };
            const auto first=part(scenario=="oversize"?300000:160000,scenario=="missing-start"?65527:0);
            socket->write(first);
            if (scenario == "media-interleaved") {
                // A separately delivered source binding cannot split a plan,
                // even after the first part has left the socket's read queue.
                QTest::qWait(150);
                socket->write(wireFrame({{"type","media"},{"kind","source"},{"id",identity.id()},
                                         {"ssrc",42},{"sequence",1}}));
            }
            if(scenario=="repeated-part")socket->write(first);
            if(scenario=="changed-size")socket->write(part(160001,65527));
            if(scenario=="interleaved")socket->write(wireFrame({{"type","office"},{"time",2000}}));
        }
        QTRY_COMPARE(socket->state(),QAbstractSocket::UnconnectedState);
        QVERIFY(client.channel.office().isEmpty());
    }

    void rosterSnapshotsAreAtomicAndBounded_data() {
        QTest::addColumn<QString>("failure");
        for (const auto* value : {"", "unaccepted", "oversize", "fractional-size", "invalid-id", "nested-start",
            "wrong-id", "wrong-offset", "fractional-offset", "bad-base64", "empty-chunk", "large-chunk", "overrun",
            "early-end", "wrong-end", "invalid-json", "wrong-type", "interleaved-roster", "repeat-chunk"})
            QTest::newRow(*value ? value : "complete-and-repeat") << QString::fromLatin1(value);
    }
    void rosterSnapshotsAreAtomicAndBounded() {
        QFETCH(QString, failure);
        QTemporaryDir dir;
        static const auto identity = TlsIdentity::create();
        static const auto clientIdentity = TlsIdentity::create();
        Device client(dir.filePath("client"), "Reader", clientIdentity);
        auto configuration = identity.configuration(); configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QVERIFY(waitForEvents(&server, &QTcpServer::pendingConnectionAvailable, [&] { return server.hasPendingConnections(); }));
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QVERIFY(waitForEvents(socket, &QSslSocket::readyRead, [&] { return socket->bytesAvailable() > 4; })); socket->readAll();
        QByteArray incoming;
        const auto receivedAck = [&](qint64 offset) {
            bool received = false;
            return waitForEvents(socket, &QSslSocket::readyRead, [&] {
                if (received) return true;
                incoming.append(socket->readAll());
                while (incoming.size() >= 4) {
                    const auto size = qFromBigEndian<quint32>(incoming.constData());
                    if (incoming.size() < size + 4) break;
                    const auto message = QJsonDocument::fromJson(incoming.mid(4, size)).object();
                    incoming.remove(0, size + 4);
                    if (message.value("type") == "rosterAck" && message.value("offset").toInteger(-1) == offset) return received = true;
                }
                return false;
            });
        };
        QJsonObject roster{{"type", "roster"}, {"host", identity.id()}, {"members", QJsonArray{
            QJsonObject{{"id", client.channel.ownId()}, {"name", "Before"}, {"available", true}, {"muted", true}},
            QJsonObject{{"id", identity.id()}, {"name", "Speaker"}, {"available", true}, {"muted", false}}}}};
        if (failure != "unaccepted") {
            socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}) + wireFrame(roster));
            QTRY_COMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Before"));
        }
        auto members = roster.value("members").toArray(); auto member = members.first().toObject();
        member.insert("name", "After"); members[0] = member; roster.insert("members", members);
        auto bytes = QJsonDocument(roster).toJson(QJsonDocument::Compact);
        if (failure == "invalid-json") bytes = "not JSON";
        if (failure == "wrong-type") bytes = "{\"type\":\"rosterStart\"}";
        const auto id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        QJsonObject start{{"type", "rosterStart"}, {"id", id}, {"size", bytes.size()}};
        if (failure == "oversize") start.insert("size", 2 * 1024 * 1024 + 1);
        if (failure == "fractional-size") start.insert("size", 2.5);
        if (failure == "invalid-id") start.insert("id", "invalid");
        socket->write(wireFrame(start));
        if (failure == "nested-start") socket->write(wireFrame(start));
        if (failure == "interleaved-roster") socket->write(wireFrame(roster));
        QJsonObject chunk{{"type", "rosterChunk"}, {"id", id}, {"offset", 0}, {"data", QString::fromLatin1(bytes.first(1).toBase64())}};
        if (failure == "wrong-id") chunk.insert("id", QUuid::createUuid().toString(QUuid::WithoutBraces));
        if (failure == "wrong-offset") chunk.insert("offset", 1);
        if (failure == "fractional-offset") chunk.insert("offset", 0.5);
        if (failure == "bad-base64") chunk.insert("data", "%%%%");
        if (failure == "empty-chunk") chunk.insert("data", "");
        if (failure == "large-chunk") chunk.insert("data", QString::fromLatin1(QByteArray(16385, 'x').toBase64()));
        if (failure == "overrun") chunk.insert("data", QString::fromLatin1((bytes + 'x').toBase64()));
        socket->write(wireFrame(chunk));
        const bool validChunk = failure.isEmpty() || failure == "early-end" || failure == "wrong-end"
            || failure == "invalid-json" || failure == "wrong-type" || failure == "repeat-chunk";
        if (validChunk) {
            QVERIFY(receivedAck(0));
            QCOMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Before"));
            if (failure.isEmpty()) {
                squad::VoiceMixer encoder;
                const std::array<float, 960> samples{};
                const auto audio = encoder.encode(samples, 48000).first();
                QSignalSpy heard(&client.channel, &LocalChannel::audioReceived);
                socket->write(wireFrame({{"type", "audio"}, {"sender", identity.id()}, {"data", QString::fromLatin1(audio.toBase64())}}));
                QVERIFY(waitForEvents(&client.channel, &LocalChannel::audioReceived, [&] { return heard.size() == 1; }));
                QCOMPARE(heard.first().at(1).toByteArray(), audio);
                QCOMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Before"));
            }
            if (failure == "repeat-chunk") socket->write(wireFrame(chunk));
            else if (failure != "early-end") {
                chunk.insert("offset", 1); chunk.insert("data", QString::fromLatin1(bytes.mid(1).toBase64()));
                socket->write(wireFrame(chunk));
                QVERIFY(receivedAck(1));
            }
            socket->write(wireFrame({{"type", "rosterEnd"}, {"id", failure == "wrong-end" ? "wrong" : id}}));
        }
        if (!failure.isEmpty()) {
            QVERIFY(waitForEvents(socket, &QSslSocket::disconnected, [&] { return socket->state() == QAbstractSocket::UnconnectedState; }));
            QVERIFY(!client.channel.joined()); return;
        }
        QTRY_COMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("After"));
        // A completed snapshot releases its buffer and allows the next update.
        member.insert("name", "Again"); members[0] = member; roster.insert("members", members);
        bytes = QJsonDocument(roster).toJson(QJsonDocument::Compact); start.insert("size", bytes.size());
        socket->write(wireFrame(start) + wireFrame({{"type", "rosterChunk"}, {"id", id}, {"offset", 0},
            {"data", QString::fromLatin1(bytes.toBase64())}}));
        QVERIFY(receivedAck(0));
        socket->write(wireFrame({{"type", "rosterEnd"}, {"id", id}}));
        QTRY_COMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Again"));
        QVERIFY(client.channel.joined());
    }

    void rosterOwnerNameValidation_data() {
        QTest::addColumn<QJsonValue>("ownerName");
        QTest::addColumn<bool>("accepted");
        QTest::newRow("older-peer") << QJsonValue(QJsonValue::Undefined) << true;
        QTest::newRow("headless") << QJsonValue("") << true;
        QTest::newRow("profile") << QJsonValue("Moonlit Fox") << true;
        QTest::newRow("null") << QJsonValue(QJsonValue::Null) << false;
        QTest::newRow("number") << QJsonValue(42) << false;
        QTest::newRow("object") << QJsonValue(QJsonObject{}) << false;
        QTest::newRow("line-break") << QJsonValue("One\nTwo") << false;
        QTest::newRow("too-long") << QJsonValue(QString(81, 'x')) << false;
    }

    void rosterOwnerNameValidation() {
        QFETCH(QJsonValue, ownerName); QFETCH(bool, accepted);
        QTemporaryDir dir;
        Device client(dir.filePath("client"), "Reader");
        const auto identity = TlsIdentity::create();
        QSslServer server; server.setSslConfiguration(identity.configuration());
        connect(&server, &QSslServer::sslErrors, &server,
            [](QSslSocket* socket, const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable() > 4); socket->readAll();
        QSignalSpy disconnected(socket, &QSslSocket::disconnected);
        socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
        QVERIFY2(waitForVoiceJoin(client.channel, identity.id()), qPrintable(client.channel.status()));
        QJsonObject roster{{"type", "roster"}, {"host", identity.id()}, {"name", "Room"},
            {"members", QJsonArray{QJsonObject{{"id", client.channel.ownId()}, {"name", "Received roster"},
                {"available", true}, {"muted", true}}}}};
        if (!ownerName.isUndefined()) roster.insert("ownerName", ownerName);
        socket->write(wireFrame(roster));
        if (!accepted) {
            QTRY_COMPARE(disconnected.size(), 1);
            QVERIFY(!client.channel.savedChannels().first().toMap().contains("ownerName"));
            return;
        }
        QTRY_COMPARE(participant(client.channel, client.channel.ownId()).value("name").toString(), QString("Received roster"));
        QCOMPARE(client.channel.savedChannels().first().toMap().value("ownerName").toString(), ownerName.toString());
        QVERIFY(client.channel.joined());
    }

    void rosterDepartureReasonsReachRemainingVoiceListeners() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        Device listener(dir.filePath("listener"), "Listener");
        Device listenerTwo(dir.filePath("listener-two"), "Listener Two");
        Device observer(dir.filePath("observer"), "Observer");
        Device first(dir.filePath("first"), "First");
        Device second(dir.filePath("second"), "Second");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (const auto* client : {&listener, &listenerTwo, &observer, &first, &second})
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
        QVERIFY(observer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(observer.channel.chatReady());
        QVERIFY(listener.join(host.channel));
        QVERIFY(listenerTwo.join(host.channel));
        QVERIFY(first.join(host.channel));
        QVERIFY(second.join(host.channel));
        QTRY_VERIFY(listener.channel.joined() && listenerTwo.channel.joined() && first.channel.joined() && second.channel.joined());
        QSignalSpy listenerEvents(&listener.channel, &LocalChannel::channelEvent);
        QSignalSpy listenerTwoEvents(&listenerTwo.channel, &LocalChannel::channelEvent);
        QSignalSpy observerEvents(&observer.channel, &LocalChannel::channelEvent);
        QSignalSpy firstEvents(&first.channel, &LocalChannel::channelEvent);
        QSignalSpy secondEvents(&second.channel, &LocalChannel::channelEvent);

        QTRY_COMPARE(listener.channel.participants().size(), 4);
        QTRY_COMPARE(listenerTwo.channel.participants().size(), 4);
        QTRY_COMPARE(first.channel.participants().size(), 4);
        QTRY_COMPARE(second.channel.participants().size(), 4);
        listenerEvents.clear();
        listenerTwoEvents.clear();

        QVERIFY(first.channel.leave());
        QTRY_COMPARE(listenerEvents.count(), 1);
        QCOMPARE(listenerEvents.first().first().toString(), QString("memberLeave"));
        QTRY_COMPARE(listenerTwoEvents.count(), 1);
        QCOMPARE(listenerTwoEvents.first().first().toString(), QString("memberLeave"));
        QTRY_COMPARE(second.channel.participants().size(), 3);
        listenerEvents.clear();
        listenerTwoEvents.clear();
        QVERIFY(first.joinAndWait(host.channel));
        QTRY_COMPARE(listener.channel.participants().size(), 4);
        QTRY_COMPARE(listenerTwo.channel.participants().size(), 4);
        QTRY_COMPARE(first.channel.participants().size(), 4);
        QTRY_COMPARE(second.channel.participants().size(), 4);
        listenerEvents.clear();
        listenerTwoEvents.clear();
        firstEvents.clear();
        secondEvents.clear();

        QVERIFY(host.channel.kick(first.channel.ownId()));
        QVERIFY(host.channel.setBlocked(second.channel.ownId(), true));
        QTRY_COMPARE(firstEvents.count(), 1);
        QTRY_COMPARE(secondEvents.count(), 1);
        QCOMPARE(firstEvents.first().first().toString(), QString("kick"));
        QCOMPARE(secondEvents.first().first().toString(), QString("ban"));
        QTRY_COMPARE(listenerEvents.count(), 2);
        QStringList kinds;
        for (const auto& event : listenerEvents) kinds.append(event.first().toString());
        QVERIFY(kinds.contains("kick"));
        QVERIFY(kinds.contains("ban"));
        QVERIFY(!kinds.contains("memberLeave"));
        QTRY_COMPARE(listenerTwoEvents.count(), 2);
        QStringList secondKinds;
        for (const auto& event : listenerTwoEvents) secondKinds.append(event.first().toString());
        QVERIFY(secondKinds.contains("kick"));
        QVERIFY(secondKinds.contains("ban"));
        QCOMPARE(observerEvents.count(), 0);
        QVERIFY(listenerTwo.session.setUserName("Updated listener"));
        QTRY_COMPARE(participant(listener.channel, listenerTwo.channel.ownId()).value("name").toString(), QString("Updated listener"));
        QCOMPARE(listenerEvents.count(), 2);
        QCOMPARE(listenerTwoEvents.count(), 2);
        QTRY_VERIFY(!first.channel.joined() && !second.channel.joined());
    }

    void hostSettingsPersistAndTtlChangesOnlyNewMessages() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host-settings"), "Host", identity, [&] { return now; });
        Device client(dir.filePath("client-settings"), "Client", TlsIdentity::create(), [&] { return now; });
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto activePort = host.channel.port();
        QVERIFY(!host.channel.setConfiguredPort(0)); QVERIFY(!host.channel.setConfiguredPort(65536));
        QVERIFY(host.channel.setConfiguredPort(49152)); QCOMPARE(host.channel.port(), activePort);
        QVERIFY(!host.channel.setMessageLifetimeDays(2));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.join(host.channel)); QTRY_VERIFY(client.channel.chatReady());
        const auto send = [&](const QString& text, int count) {
            if (!client.channel.sendChat(text)) return false;
            QElapsedTimer timer; timer.start();
            while (memberMessages(client.channel).size() < count && timer.elapsed() < 3000) QTest::qWait(10);
            return memberMessages(client.channel).size() == count;
        };
        QCOMPARE(client.channel.chatLifetimeDays(), 1);
        QVERIFY(send("one day", 1));
        QVERIFY(host.channel.setMessageLifetimeDays(7));
        QTRY_COMPARE(client.channel.chatLifetimeDays(), 7);
        QVERIFY(send("one week", 2));
        QVERIFY(host.channel.setMessageLifetimeDays(30));
        QTRY_COMPARE(client.channel.chatLifetimeDays(), 30);
        QVERIFY(send("thirty days", 3));
        const auto messages = memberMessages(client.channel);
        for (int i = 0; i < 3; ++i) {
            const auto record = messages[i].toMap();
            QCOMPARE(record.value("expires").toLongLong() - record.value("created").toLongLong(),
                     (ChatHistory::lifetime * std::array<int, 3>{1, 7, 30}[i]));
        }
        Device restored(dir.filePath("host-settings"), "Host", identity, [&] { return now; });
        QCOMPARE(restored.channel.configuredPort(), 49152); QCOMPARE(restored.channel.messageLifetimeDays(), 30);
        ChatHistory history(dir.filePath("host-settings.channel.chat"), identity, now + ChatHistory::lifetime);
        QCOMPARE(history.page().value("records").toArray().size(), 2);
        QVERIFY(history.expire(now + 7 * ChatHistory::lifetime)); QCOMPARE(history.page().value("records").toArray().size(), 1);
        QVERIFY(history.expire(now + 30 * ChatHistory::lifetime)); QVERIFY(history.page().value("records").toArray().isEmpty());
    }

    void hostsOfferControlWithoutClientPairingAndRevokeIt() {
        QTemporaryDir dir;
        Device first(dir.filePath("first"), "First"), second(dir.filePath("second"), "Second"), client(dir.filePath("client"), "Client");
        QVERIFY(first.channel.listen(QHostAddress::LocalHost));
        QVERIFY(second.channel.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.listen(QHostAddress::LocalHost));
        QVERIFY(!client.channel.chooseRemoteOffer(first.channel.ownId()));
        for (auto* host : {&first, &second}) {
            QVERIFY(host->channel.decide(client.channel.ownId(), true));
            QVERIFY(client.channel.openChat(host->channel.ownId(), "127.0.0.1", host->channel.port()));
            QTRY_VERIFY(client.channel.chatReady());
            QVERIFY(host->channel.setRemotePermission(client.channel.ownId(), true));
        }
        QTRY_COMPARE(client.channel.remoteOffers().size(), 2);
        QVERIFY(!client.channel.remoteMode());
        QVERIFY(first.channel.controlRequests().isEmpty());
        QVERIFY(second.channel.controlRequests().isEmpty());
        QVERIFY(first.joinAndWait(first.channel));
        QVERIFY(client.joinAndWait(client.channel));
        QTRY_COMPARE(client.channel.chatHostId(), client.channel.ownId());
        QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(client.channel.sendChat("Personal history")); QTRY_VERIFY(!client.channel.chatPending());
        QVERIFY(!client.channel.messages().isEmpty());
        QVERIFY(client.channel.chooseRemoteOffer(first.channel.ownId()));
        QTRY_VERIFY(client.channel.remoteAllowed());
        QVERIFY(!client.channel.joined());
        QVERIFY(!client.channel.chatReady());
        QVERIFY(client.channel.chatHostId().isEmpty());
        QVERIFY(client.channel.messages().isEmpty());
        QVERIFY(client.channel.participants().isEmpty());
        QVERIFY(client.channel.hosting());
        const auto hasController = [&](const LocalChannel& host) {
            for (const auto& value : host.hostClients())
                if (value.toMap().value("id").toString() == client.channel.ownId()) return true;
            return false;
        };
        QTRY_VERIFY(!hasController(first.channel) && !hasController(second.channel) && !hasController(client.channel));
        QVERIFY(!client.channel.openChat(second.channel.ownId(), "127.0.0.1", second.channel.port()));
        QVERIFY(!client.channel.sendAudio(QByteArray("controller microphone")));
        QVERIFY(!client.channel.sendChat("controller identity"));
        QTRY_COMPARE(client.channel.remoteView().value("joinedHostId").toString(), first.channel.ownId());
        QVERIFY(client.channel.remoteAction("chat", {{"text", "Sent through the target"}}));
        QTRY_COMPARE(memberMessages(first.channel).size(), 1);
        QCOMPARE(memberMessages(first.channel).first().toMap().value("sender").toString(), first.channel.ownId());
        QVERIFY(client.channel.setRemoteMode(false));
        QVERIFY(client.channel.chooseRemoteOffer(second.channel.ownId()));
        QTRY_VERIFY(client.channel.remoteAllowed());
        QTRY_COMPARE(client.channel.remoteView().value("ownId").toString(), second.channel.ownId());
        QVERIFY(second.channel.setRemotePermission(client.channel.ownId(), false));
        QTRY_VERIFY(!client.channel.remoteMode());
        QVERIFY(!client.channel.remoteAllowed()); QVERIFY(client.channel.remoteView().isEmpty());
        QCOMPARE(client.channel.remoteOffers().size(), 1);
        QVERIFY(!client.channel.chooseRemoteOffer(second.channel.ownId()));
        QVERIFY(second.channel.controlRequests().isEmpty());
        // The grant survives closing the ordinary chat, and is re-announced after reconnect.
        QVERIFY(client.channel.openSavedChat(first.channel.ownId())); QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(first.channel.setRemotePermission(client.channel.ownId(), false));
        QTRY_VERIFY(client.channel.remoteOffers().isEmpty());
        QVERIFY(first.channel.setRemotePermission(client.channel.ownId(), true));
        QTRY_COMPARE(client.channel.remoteOffers().size(), 1);
        QVERIFY(client.channel.closeChat(first.channel.ownId()));
        QVERIFY(client.channel.openSavedChat(first.channel.ownId())); QTRY_VERIFY(client.channel.chatReady());
        QTRY_COMPARE(client.channel.remoteOffers().size(), 1);
        LocalChannel restored(client.session, dir.filePath("client.channel"), TlsIdentity::create());
        QCOMPARE(restored.remoteOffers().size(), 1);
    }

    void initializationHostsExactlyOneChannelAndOpensItsChatWithoutVoice() {
        QTemporaryDir dir;
        Device device(dir.filePath("device"), "Member");
        QVERIFY(device.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(device.channel.initialize());
        QTRY_VERIFY(device.channel.chatReady());
        QVERIFY(device.channel.hosting()); QVERIFY(!device.channel.joined());
        QCOMPARE(device.channel.chatHostId(), device.channel.ownId());
        QCOMPARE(device.channel.savedChannels().size(), 1);
        QVERIFY(device.channel.initialize());
        QCOMPARE(device.channel.savedChannels().size(), 1);
        QVERIFY(device.channel.setChannelName("One channel"));
        QTRY_COMPARE(device.channel.savedChannels().first().toMap().value("name").toString(), QString("One channel"));
    }

    void multicastDiscoveryFindsIndependentHostsAndJoinsDiscoveredEndpoint() {
        QTemporaryDir dir;
        QUdpSocket probeFirst, probeSecond;
        const auto interface = multicastInterface();
        QVERIFY(interface.isValid());
        const QHostAddress group(QStringLiteral("239.255.85.73"));
        const auto probeOptions = QUdpSocket::ShareAddress | QUdpSocket::ReuseAddressHint;
        if (!probeFirst.bind(QHostAddress::AnyIPv4, 0, probeOptions))
            QSKIP("The test host cannot bind a multicast probe socket.");
        if (!probeSecond.bind(QHostAddress::AnyIPv4, probeFirst.localPort(), probeOptions))
            QSKIP("The test host cannot share a multicast probe port between local sockets.");
        if (!probeFirst.joinMulticastGroup(group, interface) || !probeSecond.joinMulticastGroup(group, interface))
            QSKIP("The test host cannot join the multicast probe group.");
        probeFirst.setMulticastInterface(interface);
        probeFirst.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        probeFirst.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        probeFirst.writeDatagram("probe", group, probeFirst.localPort());
        QTest::qWait(500);
        if (!probeFirst.hasPendingDatagrams() || !probeSecond.hasPendingDatagrams())
            QSKIP("The test host does not replicate multicast datagrams to both local sockets.");
        probeFirst.receiveDatagram(); probeSecond.receiveDatagram();

        Device first(dir.filePath("discovery-first"), "First host");
        Device second(dir.filePath("discovery-second"), "Second host");
        QVERIFY(first.channel.listen(QHostAddress::AnyIPv4, 0));
        QVERIFY(second.channel.listen(QHostAddress::AnyIPv4, 0));
        QVERIFY(first.channel.startDiscovery());
        QVERIFY(second.channel.startDiscovery());

        QVariantMap discovered;
        LocalChannel* host = nullptr;
        LocalChannel* client = nullptr;
        bool firstSawSecond = false;
        bool secondSawFirst = false;
        const auto findDiscoveredHosts = [&] {
            for (const auto& value : first.channel.hosts()) {
                const auto entry = value.toMap();
                if (entry.value("id").toString() == second.channel.ownId()) {
                    discovered = entry;
                    host = &second.channel; client = &first.channel;
                    firstSawSecond = true;
                }
            }
            for (const auto& value : second.channel.hosts()) {
                const auto entry = value.toMap();
                if (entry.value("id").toString() == first.channel.ownId()) {
                    secondSawFirst = true;
                    if (!host) { discovered = entry; host = &first.channel; client = &second.channel; }
                }
            }
            return firstSawSecond && secondSawFirst && host != nullptr && client != nullptr;
        };
        QTest::qWait(3000);
        QVERIFY(findDiscoveredHosts());
        QVERIFY(!discovered.value("address").toString().isEmpty());
        QVERIFY(discovered.value("port").toInt() > 0);
        QVERIFY(host && client);
        QVERIFY(host->decide(client->ownId(), true));
        QVERIFY(client->join(discovered.value("id").toString(), discovered.value("address").toString(), discovered.value("port").toInt()));
        QTRY_VERIFY_WITH_TIMEOUT(client->joined(), 10000);
        QTRY_COMPARE_WITH_TIMEOUT(client->participants().size(), 1, 10000);
        QCOMPARE(client->participants().first().toMap().value("id").toString(), client->ownId());
        QVERIFY(client->sendChat("Discovered over multicast."));
        QTRY_COMPARE_WITH_TIMEOUT(memberMessages(*client).size(), 1, 10000);
        QCOMPARE(memberMessages(*client).first().toMap().value("text").toString(), QString("Discovered over multicast."));
    }

    void boundedDiscoverySearchFindsLoopbackHostWithoutSideEffects() {
        QTemporaryDir dir;
        QTcpServer reservation;
        quint16 port = 0;
        for (quint16 candidate = 48763; candidate <= 48783; ++candidate) {
            if (reservation.listen(QHostAddress::LocalHost, candidate)) {
                port = candidate; reservation.close(); break;
            }
        }
        QVERIFY2(port != 0, "No bounded discovery port is available.");
        Device host(dir.filePath("scan-host"), "Scanned host");
        Device scanner(dir.filePath("scan-client"), "Scanner");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, port));
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        const auto hostStore = dir.filePath("scan-host.channel");
        QFile beforeHostStore(hostStore);
        const auto hostExisted = beforeHostStore.exists();
        QByteArray beforeHost;
        if (hostExisted) {
            QVERIFY(beforeHostStore.open(QIODevice::ReadOnly));
            beforeHost = beforeHostStore.readAll();
            beforeHostStore.close();
        }
        const auto scannerStore = dir.filePath("scan-client.channel");
        QFile beforeStore(scannerStore);
        const auto existed = beforeStore.exists();
        QByteArray before;
        if (existed) {
            QVERIFY(beforeStore.open(QIODevice::ReadOnly));
            before = beforeStore.readAll();
            beforeStore.close();
        }
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            for (const auto& value : scanner.channel.hosts())
                if (value.toMap().value("id").toString() == host.channel.ownId()) return true;
            return false;
        }(), 10000);
        QVERIFY(!scanner.channel.joined());
        QVERIFY(scanner.channel.chatHostId().isEmpty());
        QVERIFY(scanner.channel.savedChannels().isEmpty());
        QVERIFY(scanner.channel.requests().isEmpty());
        QVERIFY(host.channel.requests().isEmpty());
        QFile afterStore(scannerStore);
        QCOMPARE(afterStore.exists(), existed);
        if (existed) { QVERIFY(afterStore.open(QIODevice::ReadOnly)); QCOMPARE(afterStore.readAll(), before); afterStore.close(); }
        QFile afterHostStore(hostStore);
        QCOMPARE(afterHostStore.exists(), hostExisted);
        if (hostExisted) { QVERIFY(afterHostStore.open(QIODevice::ReadOnly)); QCOMPARE(afterHostStore.readAll(), beforeHost); afterHostStore.close(); }
        int foundCount = 0;
        for (const auto& value : scanner.channel.hosts())
            if (value.toMap().value("id").toString() == host.channel.ownId()) ++foundCount;
        QCOMPARE(foundCount, 1);
        QVERIFY(host.channel.decide(scanner.channel.ownId(), true));
        QVERIFY(scanner.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY_WITH_TIMEOUT(scanner.channel.chatReady(), 10000);
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            const auto saved = scanner.channel.savedChannels();
            return std::any_of(saved.cbegin(), saved.cend(),
                [&](const QVariant& value) { return value.toMap().value("id").toString() == host.channel.ownId(); });
        }(), 10000);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            for (const auto& value : scanner.channel.hosts())
                if (value.toMap().value("id").toString() == host.channel.ownId()) return true;
            return false;
        }(), 10000);
        int repeatedCount = 0;
        for (const auto& value : scanner.channel.hosts())
            if (value.toMap().value("id").toString() == host.channel.ownId()) ++repeatedCount;
        QCOMPARE(repeatedCount, 1);
        bool offered = false;
        for (const auto& value : scanner.channel.availableHosts())
            offered |= value.toMap().value("id").toString() == host.channel.ownId();
        QVERIFY(!offered);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
    }

    void repeatedDiscoveryDoesNotRebuildUnchangedChannels() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        Device scanner(dir.filePath("scanner"), "Scanner");
        quint16 port = 48763;
        while (port <= 48783 && !host.channel.listen(QHostAddress::LocalHost, port)) ++port;
        QVERIFY(port <= 48783);
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        DiscoveryChanges changes(scanner.channel, {host.channel.ownId()});
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTRY_VERIFY(!scanner.channel.discoverySearching());
        QCOMPARE(changes.hosts().size(), 1);
        QCOMPARE(changes.size(), 1);
        const auto original = changes.hosts();
        changes.clear();
        for (int repeat = 0; repeat < 3; ++repeat) {
            QVERIFY(scanner.channel.setDiscoverySearch(true));
            QTRY_VERIFY(!scanner.channel.discoverySearching());
            QCOMPARE(changes.hosts(), original);
            QCOMPARE(changes.size(), 0);
        }
        QVERIFY(host.channel.setChannelName("Renamed"));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTRY_VERIFY(!scanner.channel.discoverySearching());
        QCOMPARE(changes.size(), 1);
        QCOMPARE(changes.hosts().first().toMap().value("name").toString(), QString("Renamed"));
    }

    void discoveryRefreshesLivenessWithoutRepeatingVisibleUpdates() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        Device observer(dir.filePath("observer"), "Observer", TlsIdentity::create(), [&] { return now; });
        const auto interface = multicastInterface();
        QVERIFY(interface.isValid());
        QVERIFY(observer.channel.startDiscovery());
        QUdpSocket source;
        QVERIFY(source.bind(QHostAddress::AnyIPv4, 0));
        source.setMulticastInterface(interface);
        source.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        source.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        const QString device(64, 'a'), second(64, 'b');
        QJsonObject message{{"protocol", "squadspeak/1"}, {"id", device}, {"name", "Host"}, {"port", 50100},
            {"channels", QJsonArray{QJsonObject{{"id", device}, {"name", "First"}},
                                   QJsonObject{{"id", second}, {"name", "Second"}}}}};
        const auto send = [&] {
            const auto data = QJsonDocument(message).toJson(QJsonDocument::Compact);
            // Unicast to a shared port can reach a different running app.
            return source.writeDatagram(data, QHostAddress("239.255.85.73"), 48762) == data.size();
        };
        DiscoveryChanges changes(observer.channel, {device, second});
        QVERIFY(send());
        QTRY_COMPARE(changes.hosts().size(), 2);
        QCOMPARE(changes.size(), 1);
        changes.clear();
        now += 5000;
        for (int repeat = 0; repeat < 5; ++repeat) QVERIFY(send());
        // A changed datagram is the completion barrier for preceding repeats.
        message.insert("port", 50101);
        QVERIFY(send());
        QTRY_COMPARE(changes.hosts().first().toMap().value("port").toInt(), 50101);
        QCOMPARE(changes.size(), 1);
        changes.clear();
        now += 3000;
        QTest::qWait(1700); // Original announcement expired, refreshed hosts must remain.
        QCOMPARE(changes.hosts().size(), 2);
        QCOMPARE(changes.size(), 0);
        message.insert("channels", QJsonArray{QJsonObject{{"id", device}, {"name", "Renamed"}}});
        QVERIFY(send());
        QTRY_COMPARE(changes.hosts().size(), 1);
        QCOMPARE(changes.hosts().first().toMap().value("name").toString(), QString("Renamed"));
        QCOMPARE(changes.size(), 1);
        now += 6001;
        QTRY_VERIFY_WITH_TIMEOUT(changes.hosts().isEmpty(), 3000);
        QCOMPARE(changes.size(), 2);
    }

    void unchangedDiscoveryHeartbeatDoesNotRebuildChannels() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, 0));
        QVERIFY(host.channel.startDiscovery());
        DiscoveryChanges changes(host.channel, {host.channel.ownId()});
        const auto original = changes.hosts();
        QTest::qWait(3200); // Observe two scheduled discovery announcements.
        QCOMPARE(changes.hosts(), original);
        QCOMPARE(changes.size(), 0);
        QVERIFY(host.channel.setChannelName("Renamed"));
        QCOMPARE(changes.size(), 1);
        QCOMPARE(changes.hosts().first().toMap().value("name").toString(), QString("Renamed"));
    }

    void boundedDiscoveryResultsSurviveUntilTheDialogCloses_data() {
        QTest::addColumn<bool>("selected");
        QTest::newRow("unselected") << false;
        QTest::newRow("pending-request") << true;
    }
    void boundedDiscoveryResultsSurviveUntilTheDialogCloses() {
        QFETCH(bool, selected);
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        Device host(dir.filePath("host"), "TCP only");
        QVERIFY(host.channel.setChannelName("Bea - local test"));
        quint16 port = 48763;
        while (port <= 48783 && !host.channel.listen(QHostAddress::LocalHost, port)) ++port;
        QVERIFY(port <= 48783);
        Device scanner(dir.filePath("scanner"), "Scanner", TlsIdentity::create(), [&] { return now; });
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        const auto interface = multicastInterface();
        QVERIFY(interface.isValid());
        QVERIFY(scanner.channel.startDiscovery());
        const auto found = [&] {
            for (const auto& value : scanner.channel.availableHosts())
                if (value.toMap().value("id").toString() == host.channel.ownId()) return true;
            return false;
        };
        const auto discovered = [&] {
            for (const auto& value : scanner.channel.hosts())
                if (value.toMap().value("id").toString() == host.channel.ownId()) return value.toMap();
            return QVariantMap{};
        };
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTRY_VERIFY(found());
        QTRY_VERIFY(!scanner.channel.discoverySearching());
        QVERIFY(discovered().value("reachable").toBool());
        QUdpSocket source;
        QVERIFY(source.bind(QHostAddress::AnyIPv4, 0));
        source.setMulticastInterface(interface);
        source.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        source.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        QJsonObject message{{"protocol", "squadspeak/1"}, {"id", host.channel.ownId()},
            {"name", "Reachability baseline"}, {"port", port}};
        const auto send = [&] {
            const auto data = QJsonDocument(message).toJson(QJsonDocument::Compact);
            return source.writeDatagram(data, QHostAddress("239.255.85.73"), 48762) == data.size();
        };
        QVERIFY(send());
        QTRY_COMPARE(discovered().value("name").toString(), QString("Reachability baseline"));
        message.insert("name", host.channel.channelName());
        QVERIFY(send());
        QTRY_COMPARE(discovered().value("name").toString(), host.channel.channelName());
        now += 10000;
        QTRY_VERIFY_WITH_TIMEOUT(!discovered().value("reachable").toBool(), 3000);
        QVERIFY(found());
        DiscoveryChanges changes(scanner.channel, {host.channel.ownId()});
        QVERIFY(send());
        QTRY_VERIFY(discovered().value("reachable").toBool());
        QCOMPARE(changes.size(), 1);
        changes.clear();
        for (int repeat = 0; repeat < 5; ++repeat) QVERIFY(send());
        // A changed announcement confirms the preceding identical ones were consumed.
        message.insert("name", "Reachability barrier");
        QVERIFY(send());
        QTRY_COMPARE(discovered().value("name").toString(), QString("Reachability barrier"));
        QCOMPARE(changes.size(), 1);
        message.insert("name", host.channel.channelName());
        QVERIFY(send());
        QTRY_COMPARE(discovered().value("name").toString(), host.channel.channelName());
        QVERIFY(!scanner.channel.joined());
        QVERIFY(scanner.channel.savedChannels().isEmpty());
        QVERIFY(host.channel.requests().isEmpty());
        if (selected) {
            // The multicast fixture uses its local interface address. Rediscover
            // the TCP-only fixture's loopback endpoint before opening its chat.
            QVERIFY(scanner.channel.setDiscoverySearch(true));
            QTRY_VERIFY(!scanner.channel.discoverySearching());
            QCOMPARE(discovered().value("address").toString(), QString("127.0.0.1"));
            QVERIFY(scanner.channel.openSavedChat(host.channel.ownId()));
            QTRY_COMPARE(host.channel.requests().size(), 1);
            QTRY_COMPARE(scanner.channel.savedChannels().first().toMap().value("access").toString(), QString("pending"));
            QVERIFY(scanner.channel.savedChannels().first().toMap().value("reachable").toBool());
            QVERIFY(!scanner.channel.savedChannels().first().toMap().value("online").toBool());
        }
        now += 6001;
        QTRY_VERIFY_WITH_TIMEOUT(!discovered().value("reachable").toBool(), 3000);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
        QTRY_VERIFY(!found());
        if (selected) {
            const auto saved = scanner.channel.savedChannels();
            QCOMPARE(saved.size(), 1);
            QCOMPARE(saved.first().toMap().value("name").toString(), host.channel.channelName());
            QCOMPARE(saved.first().toMap().value("access").toString(), QString("pending"));
            QVERIFY(!saved.first().toMap().value("reachable").toBool());
            QVERIFY(!scanner.channel.chatReady());
            QVERIFY(scanner.channel.participants().isEmpty());
            QVERIFY(host.channel.decide(scanner.channel.ownId(), true));
            QTRY_VERIFY(scanner.channel.chatReady());
            QVERIFY(scanner.channel.savedChannels().first().toMap().value("reachable").toBool());
            QCOMPARE(scanner.channel.savedChannels().first().toMap().value("name").toString(), host.channel.channelName());
        }
    }

    void boundedDiscoverySearchCanBeCancelledAndReopened() {
        QTemporaryDir dir;
        Device scanner(dir.filePath("scan-cancel"), "Scanner");
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QVERIFY(scanner.channel.discoverySearching());
        QVERIFY(scanner.channel.setDiscoverySearch(false));
        QVERIFY(!scanner.channel.discoverySearching());
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QVERIFY(scanner.channel.setDiscoverySearch(false));
        QVERIFY(!scanner.channel.discoverySearching());
    }

    void destroyingDiscoveryClosesOutstandingConnections() {
        QTemporaryDir dir;
        QTcpServer stalled;
        for (quint16 port = 48763; port <= 48783 && !stalled.isListening(); ++port)
            stalled.listen(QHostAddress::LocalHost, port);
        QVERIFY2(stalled.isListening(), "No bounded discovery port is available.");
        for (int cycle = 0; cycle < 3; ++cycle) {
            auto scanner = std::make_unique<Device>(dir.filePath(QString::number(cycle)), "Scanner");
            QVERIFY(scanner->channel.startService(QHostAddress::LocalHost, 0));
            QTcpSocket* connection = nullptr;
            bool connectedBeforeDestruction = false;
            const auto accepted = connect(&stalled, &QTcpServer::newConnection, &stalled, [&] {
                connection = stalled.nextPendingConnection();
                connectedBeforeDestruction = connection && connection->state() == QAbstractSocket::ConnectedState;
                scanner.reset();
            });
            QVERIFY(scanner->channel.setDiscoverySearch(true));
            QTRY_VERIFY(connection);
            disconnect(accepted);
            QVERIFY(connectedBeforeDestruction);
            QVERIFY(!scanner);
            QTRY_COMPARE(connection->state(), QAbstractSocket::UnconnectedState);
            connection->deleteLater();
        }
    }

    void boundedDiscoverySearchIgnoresNonHostingEndpoint() {
        QTemporaryDir dir;
        QTcpServer reservation;
        quint16 port = 0;
        for (quint16 candidate = 48763; candidate <= 48783; ++candidate) {
            if (reservation.listen(QHostAddress::LocalHost, candidate)) {
                port = candidate; reservation.close(); break;
            }
        }
        QVERIFY2(port != 0, "No bounded discovery port is available.");
        Device endpoint(dir.filePath("scan-endpoint"), "Closed endpoint");
        Device scanner(dir.filePath("scan-nonhost"), "Scanner");
        QVERIFY(endpoint.channel.startService(QHostAddress::LocalHost, port));
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTest::qWait(2000);
        bool found = false;
        for (const auto& value : scanner.channel.hosts()) found |= value.toMap().value("id") == endpoint.channel.ownId();
        QVERIFY(!found);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
    }

    void boundedDiscoverySearchIgnoresOutsidePortRange() {
        QTemporaryDir dir;
        QTcpServer reservation;
        quint16 port = 48800;
        while (port < 48820 && !reservation.listen(QHostAddress::LocalHost, port)) ++port;
        QVERIFY2(port < 48820, "No outside-range test port is available.");
        reservation.close();
        Device endpoint(dir.filePath("scan-outside"), "Outside range");
        Device scanner(dir.filePath("scan-outside-client"), "Scanner");
        QVERIFY(endpoint.channel.listen(QHostAddress::LocalHost, port));
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTest::qWait(2000);
        bool found = false;
        for (const auto& value : scanner.channel.hosts()) found |= value.toMap().value("id") == endpoint.channel.ownId();
        QVERIFY(!found);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
    }

    void boundedDiscoverySearchRejectsMalformedResponse() {
        QTemporaryDir dir;
        QTcpServer reservation;
        quint16 port = 0;
        for (quint16 candidate = 48763; candidate <= 48783; ++candidate) {
            if (reservation.listen(QHostAddress::LocalHost, candidate)) {
                port = candidate; reservation.close(); break;
            }
        }
        QVERIFY2(port != 0, "No bounded discovery port is available.");
        const auto identity = TlsIdentity::create();
        QSslServer malformed;
        malformed.setSslConfiguration(identity.configuration());
        QObject::connect(&malformed, &QSslServer::sslErrors, &malformed,
            [](QSslSocket* socket, const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        QObject::connect(&malformed, &QSslServer::pendingConnectionAvailable, &malformed, [&] {
            auto* socket = qobject_cast<QSslSocket*>(malformed.nextPendingConnection());
            QObject::connect(socket, &QSslSocket::readyRead, &malformed, [socket] {
                socket->readAll();
                QByteArray frame(4, '\0'); qToBigEndian<quint32>(2 * 1024 * 1024, frame.data()); socket->write(frame);
            });
        });
        QVERIFY(malformed.listen(QHostAddress::LocalHost, port));
        Device scanner(dir.filePath("scan-malformed"), "Scanner");
        QVERIFY(scanner.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(scanner.channel.setDiscoverySearch(true));
        QTest::qWait(2000);
        bool found = false;
        for (const auto& value : scanner.channel.hosts()) found |= value.toMap().value("id") == identity.id();
        QVERIFY(!found);
        QVERIFY(scanner.channel.setDiscoverySearch(false));
    }

    void outgoingHandshakeCompletesDuringBlockedUi() {
        struct Endpoint final : QTcpServer {
            QSslSocket peer;
            void incomingConnection(qintptr fd) override {
                if (peer.setSocketDescriptor(fd)) peer.startServerEncryption();
            }
        } server;
        QTemporaryDir dir;
        Device client(dir.filePath("guest"), "Guest");
        const auto identity = TlsIdentity::create();
        server.peer.setSslConfiguration(identity.configuration());
        connect(&server.peer, &QSslSocket::sslErrors, &server, [&](const QList<QSslError>& errors) {
            if (TlsIdentity::peerId(server.peer.peerCertificate()) == client.channel.ownId()) server.peer.ignoreSslErrors(errors);
        });
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        // Pump only the peer's native TCP/TLS sockets, never the app dispatcher.
        QVERIFY(server.waitForNewConnection(1600));
        QVERIFY(server.peer.waitForEncrypted(1600));
        QCOMPARE(TlsIdentity::peerId(server.peer.peerCertificate()), client.channel.ownId());
    }

    void kickedSpeakerCannotDeliverHeldTlsAudioAfterReadmission() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source"), listener(dir.filePath("listener"), "Listener");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        link.blockUdp = true;
        const auto id = source.channel.ownId();
        QVERIFY(host.channel.decide(id, true));
        QVERIFY(host.channel.decide(listener.channel.ownId(), true));
        QVERIFY(listener.joinAndWait(host.channel));
        QVERIFY(source.session.setMuted(false));
        QVERIFY(source.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(waitForVoiceJoin(source.channel, host.channel.ownId()));
        QTRY_VERIFY(!participant(listener.channel, id).isEmpty());
        QSignalSpy heard(&listener.channel, &LocalChannel::audioReceived);
        const auto warm = voicePacket(), late = voicePacket(880), fresh = voicePacket(660);
        QVERIFY(source.channel.sendAudio(warm));
        QTRY_COMPARE(heard.size(), 1);
        QCOMPARE(heard.takeFirst().at(1).toByteArray(), warm);
        link.holdUpstream = true;
        const auto before = link.upstreamBytes;
        QVERIFY(source.channel.sendAudio(late));
        QTRY_VERIFY(link.upstreamBytes >= before + late.size());
        QVERIFY(host.channel.kick(id));
        QTRY_VERIFY(participant(listener.channel, id).isEmpty());
        link.holdUpstream = false;
        QTRY_VERIFY(!source.channel.joined());
        QVERIFY(source.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(waitForVoiceJoin(source.channel, host.channel.ownId()));
        QTRY_VERIFY(!participant(listener.channel, id).isEmpty());
        QVERIFY(source.channel.sendAudio(fresh));
        QTRY_COMPARE(heard.size(), 1);
        QCOMPARE(heard.takeFirst().at(1).toByteArray(), fresh);
    }

    void reopenedRoomIdentifiesUdpPortConflictAndKeepsVoiceConnected() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), guest(dir.filePath("guest"), "Guest");
        QVERIFY(host.listenWithUdp());
        const auto port = host.channel.port();
        QVERIFY(host.channel.stopHost());
        QUdpSocket occupying;
        QVERIFY(occupying.bind(QHostAddress::Any, port, QUdpSocket::DontShareAddress));
        QVERIFY(host.listenWithUdp());
        QCOMPARE(host.channel.port(), port);
        QVERIFY(host.channel.decide(guest.channel.ownId(), true));
        const QRegularExpression conflict("^UDP bind failed, errno=[0-9]+$");
        QTest::ignoreMessage(QtWarningMsg, conflict);
        QVERIFY(host.joinAndWait(host.channel));
        QTest::ignoreMessage(QtWarningMsg, conflict);
        QVERIFY(guest.session.setMuted(false));
        QVERIFY(guest.joinAndWait(host.channel));
        QTRY_COMPARE(host.channel.participants().size(), 2);
        QSignalSpy heard(&host.channel, &LocalChannel::audioReceived);
        const auto packet = voicePacket();
        QVERIFY(guest.channel.sendAudio(packet));
        QTRY_COMPARE_WITH_TIMEOUT(heard.size(), 1, 1500);
        QCOMPARE(heard.front().at(1).toByteArray(), packet);
    }

    void unmuteKeepsTheFirstWordInOrder_data() {
        QTest::addColumn<bool>("delaySender");
        QTest::addColumn<bool>("expired");
        QTest::newRow("speaker-presence") << true << false;
        QTest::newRow("listener-roster") << false << false;
        QTest::newRow("discard-after-stall") << false << true;
    }
    void unmuteKeepsTheFirstWordInOrder() {
        QFETCH(bool, delaySender);
        QFETCH(bool, expired);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source"), listener(dir.filePath("listener"), "Listener");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        link.udpDelay = 0;
        const auto id = source.channel.ownId();
        QVERIFY(host.channel.decide(id, true));
        QVERIFY(host.channel.decide(listener.channel.ownId(), true));
        auto& delayed = delaySender ? source : listener;
        auto& direct = delaySender ? listener : source;
        QVERIFY(direct.joinAndWait(host.channel));
        QVERIFY(delayed.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(source.session.setMuted(false));
        const auto ready = [&] {
            const auto person = participant(listener.channel, id);
            return !person.isEmpty() && !person.value("muted").toBool();
        };
        QTRY_VERIFY(ready());
        const auto warmup = voicePacket();
        QTimer speaker;
        speaker.setInterval(20);
        int probes = 0;
        connect(&speaker, &QTimer::timeout, &source.channel, [&] {
            QVERIFY(source.channel.sendAudio(warmup));
            ++probes;
        });
        const auto& datagrams = delaySender ? link.microphoneDatagrams : link.audioDatagrams;
        QSignalSpy delivered(&listener.channel, &LocalChannel::audioReceived);
        speaker.start();
        QVERIFY(waitForEvents([&] { return datagrams > 5; }));
        speaker.stop();
        QVERIFY(waitForEvents([&] { return delivered.size() == probes; }));
        QVERIFY(source.session.setMuted(true));
        QTRY_VERIFY(participant(listener.channel, id).value("muted").toBool());
        QList<QByteArray> heard, sent;
        connect(&listener.channel, &LocalChannel::audioReceived, &listener.channel,
                [&](const QString& who, const QByteArray& packet) {
            if (who != id) return;
            QVERIFY(ready());
            heard.append(packet);
        });
        // The simulated 200 ms roster delay must not include Opus setup or
        // accumulate timer overshoot. Stale frames expire after 320 ms.
        for (int i = 0; i < 10; ++i) sent.append(voicePacket(600 + 30*i));
        const int first = datagrams;
        link.holdUpstream = delaySender;
        link.holdReliable = !delaySender;
        QVERIFY(source.session.setMuted(false));
        QElapsedTimer cadence;
        cadence.start();
        for (int i = 0; i < sent.size(); ++i) {
            QVERIFY(source.channel.sendAudio(sent.at(i)));
            const auto remaining = (i + 1) * 20 - cadence.elapsed();
            if (remaining > 0) QTestEventLoop().enterLoopMSecs(int(remaining));
        }
        if (expired) QTestEventLoop().enterLoopMSecs(450);
        QVERIFY(heard.isEmpty());
        const auto released = cadence.elapsed();
        // Release at the configured deadline and keep the socket event loop
        // running until the actual roster arrives. Polling can stall the proxy.
        link.releaseHeld();
        QVERIFY(waitForEvents(&listener.channel, &LocalChannel::participantsChanged, ready));
        const auto acknowledged = cadence.elapsed();
        const auto expected = expired ? QList<QByteArray>{} : sent;
        {
            // Keep the failure evidence without recording identities or speech.
            const auto report = qScopeGuard([&] {
                if (heard == expected) return;
                QList<int> order;
                for (const auto& frame : heard) order.append(sent.indexOf(frame));
                qInfo() << "Unmute release/ready ms, proxy RTP packets, received frame indices:"
                        << released << acknowledged << datagrams - first << order;
            });
            QTRY_COMPARE(heard.size(), expected.size());
            QCOMPARE(heard, expected);
        }
        if (expired) {
            // A stalled listener may switch bitrate before the next word. Make
            // that transition explicit and keep listening for any late replay.
            link.udpDelay = 400;
            QVERIFY(waitForEvents([&] { return listener.channel.receiveAudioBitrate() < 128; }, 7000));
            link.udpDelay = 0;
            QVERIFY(heard.isEmpty());
        }
        // The relay can re-encode fresh probes. Count every send and delivery
        // instead of filtering on byte equality with the source encoder.
        const auto before = datagrams;
        probes = 0;
        speaker.start();
        QVERIFY(waitForEvents([&] { return datagrams > before + 3; }));
        speaker.stop();
        QVERIFY(waitForEvents([&] { return heard.size() >= expected.size() + probes; }));
        QCOMPARE(heard.size(), expected.size() + probes);
        for (auto i = expected.size(); i < heard.size(); ++i) {
            const auto& packet = heard.at(i);
            QVERIFY(!sent.contains(packet));
            if (packet == warmup) continue;
            const auto rate = listener.channel.receiveAudioBitrate();
            QVERIFY(rate < 128);
            QCOMPARE(packet.size(), rate * 1000 / 8 / 50);
            QCOMPARE(opus_packet_get_nb_samples(reinterpret_cast<const unsigned char*>(packet.constData()),
                                                int(packet.size()), 48000), 960);
        }
    }
    void voiceUsesUdpWhileReliableTrafficIsDelayedThenFallsBackAndRecovers() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source"), listener(dir.filePath("listener"), "Listener");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port()); link.udpDelay = 0;
        QVERIFY(host.channel.decide(source.channel.ownId(), true)); QVERIFY(host.channel.decide(listener.channel.ownId(), true));
        QVERIFY(source.join(host.channel)); QVERIFY(listener.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(waitForEvents([&] { return source.channel.participants().size() == 2; })); QVERIFY(waitForEvents([&] { return listener.channel.participants().size() == 2; }));
        QVERIFY(source.session.setMuted(false));
        QVERIFY(waitForEvents([&] { return !participant(listener.channel, source.channel.ownId()).value("muted").toBool(); }));
        const auto warmup = voicePacket(), packet = voicePacket(880);
        QVERIFY(warmup != packet);
        int received = 0;
        connect(&listener.channel, &LocalChannel::audioReceived, this, [&](const QString& id, const QByteArray& bytes) {
            if (id == source.channel.ownId() && bytes == packet) ++received;
        });
        QTimer sender; sender.setInterval(20);
        connect(&sender, &QTimer::timeout, this, [&] { QVERIFY(source.channel.sendAudio(warmup)); });
        sender.start(); QVERIFY(waitForEvents([&] { return link.audioDatagrams > 5; }, 5000)); sender.stop();
        QTestEventLoop().enterLoopMSecs(150); received = 0;
        link.delay = 500; const auto before = link.audioDatagrams;
        QElapsedTimer latency; latency.start(); QVERIFY(source.channel.sendAudio(packet));
        QVERIFY(waitForEvents([&] { return received == 1; }, 250));
        QVERIFY(latency.elapsed() < 250); QVERIFY(link.audioDatagrams > before);
        const auto udpMs = latency.elapsed();
        link.blockUdp = true; QTestEventLoop().enterLoopMSecs(450); received = 0;
        latency.restart(); QVERIFY(source.channel.sendAudio(packet)); QVERIFY(waitForEvents([&] { return received == 1; }, 2000));
        QVERIFY(latency.elapsed() >= 500);
        qInfo() << "Voice during 500 ms TLS delay: UDP" << udpMs << "ms; fallback" << latency.elapsed() << "ms";
        link.blockUdp = false; link.delay = 0; const auto recovering = link.audioDatagrams;
        sender.start(); QVERIFY(waitForEvents([&] { return link.audioDatagrams > recovering + 5; }, 5000)); sender.stop();
        QVERIFY(listener.channel.joined());
        QVERIFY(host.channel.setBlocked(source.channel.ownId(), true)); QVERIFY(waitForEvents([&] { return !source.channel.joined(); }));
        QVERIFY(!source.channel.sendAudio(packet));
    }

    void legacyHostKeepsItsQualityLabelsAndDecodableAudio_data() {
        QTest::addColumn<bool>("adaptive");
        QTest::newRow("baseline") << false;
        QTest::newRow("adaptive-32") << true;
    }
    void legacyHostKeepsItsQualityLabelsAndDecodableAudio() {
        QFETCH(bool, adaptive);
        QTemporaryDir dir; Device client(dir.filePath("client"), "Listener");
        const auto identity = TlsIdentity::create();
        auto configuration = identity.configuration(); configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* control = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(control);
        QTRY_VERIFY(control->bytesAvailable() > 4); control->readAll();
        QJsonObject accepted{{"type", "join"}, {"result", "accepted"}, {"adaptiveAudio", adaptive}};
        if (adaptive) accepted.insert("capabilities", QJsonArray{"adaptive-audio"});
        const QJsonObject member{{"id", identity.id()}, {"name", "Speaker"}, {"muted", false}, {"available", true}};
        control->write(wireFrame(accepted) + wireFrame({{"type", "roster"}, {"host", identity.id()}, {"members", QJsonArray{member}}}));
        QTRY_COMPARE(client.channel.participants().size(), 1);
        QCOMPARE(client.channel.receiveAudioBitrate(), 32);
        const auto packet = voicePacket();
        QSignalSpy received(&client.channel, &LocalChannel::audioReceived);
        // An older host forwards the source unchanged under its original tier label.
        control->write(wireFrame({{"type", "audio"}, {"sender", identity.id()}, {"bitrate", 32},
            {"data", QString::fromLatin1(packet.toBase64())}}));
        QTRY_COMPARE(received.size(), 1); QCOMPARE(received.first().at(1).toByteArray(), packet);
        squad::VoiceMixer playback;
        QVERIFY(playback.receive(identity.id(), received.first().at(1).toByteArray(), 0));
        const auto samples = playback.render(48000, 0);
        QVERIFY(std::any_of(samples.begin(), samples.end(), [](float sample) { return std::abs(sample) > 0.005f; }));
        QCOMPARE(client.channel.receiveAudioBitrate(), 32);
        QVERIFY(client.channel.joined());
        if (adaptive) {
            for (const int bitrate : {20, 12, 8, 12, 20, 32}) {
                control->write(wireFrame({{"type", "audioQuality"}, {"bitrate", bitrate}}));
                QTRY_COMPARE(client.channel.receiveAudioBitrate(), bitrate);
            }
        }
        QVERIFY(client.channel.joined());
    }

    void receiverQualityHonorsNegotiatedCapabilities_data() {
        QTest::addColumn<int>("generation");
        QTest::newRow("baseline") << 0;
        QTest::newRow("adaptive-32") << 1;
        QTest::newRow("adaptive-64") << 2;
        QTest::newRow("adaptive-stereo") << 3;
    }
    void receiverQualityHonorsNegotiatedCapabilities() {
        QFETCH(int, generation);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source");
        const auto identity = TlsIdentity::create();
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(source.channel.ownId(), true));
        QVERIFY(host.channel.decide(identity.id(), true));
        QVERIFY(source.joinAndWait(host.channel));
        QVERIFY(source.session.setMuted(false));
        QSslSocket socket; socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray buffer;
        QList<QJsonObject> packets;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            buffer += socket.readAll();
            while (buffer.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(buffer.constData());
                if (buffer.size() < size + 4) break;
                const auto message = QJsonDocument::fromJson(buffer.mid(4, size)).object();
                buffer.remove(0, size + 4);
                if (message.value("type") == "audioProbe")
                    socket.write(wireFrame({{"type", "audioAck"}, {"serial", message.value("serial")}}));
                if (message.value("type") == "audio") packets.append(message);
                if (message.value("type") == "audioQuality" && generation < 2)
                    QVERIFY(message.value("bitrate").toInt() <= 32);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port()); QTRY_VERIFY(socket.isEncrypted());
        QJsonObject hello{{"type", "hello"}, {"version", 1}, {"name", "Receiver"}, {"muted", false}, {"available", true}};
        if (generation) {
            hello.insert("adaptiveAudio", true);
            hello.insert("capabilities", generation == 1 ? QJsonArray{"adaptive-audio"} : generation == 2 ? QJsonArray{"adaptive-audio", "audio-64"}
                : QJsonArray{"adaptive-audio", "audio-64", "audio-stereo"});
        }
        socket.write(wireFrame(hello));
        QTRY_COMPARE(source.channel.participants().size(), 2);
        const auto original = voicePacket();
        QVERIFY(source.channel.sendAudio(original)); QTRY_COMPARE(packets.size(), 1);
        const auto received = QByteArray::fromBase64(packets.first().value("data").toString().toLatin1());
        QCOMPARE(packets.first().value("bitrate").toInt(), generation == 3 ? 128 : generation == 2 ? 64 : 32);
        if (generation == 3) QCOMPARE(received, original);
        else { QCOMPARE(received.size(), generation == 2 ? 160 : 80); QVERIFY(received != original); }
        squad::VoiceMixer decoder;
        decoder.setAutomatic(false);
        QVERIFY(decoder.receive("source", received, 0));
        const auto audible = decoder.render(48000, 0);
        QVERIFY(std::any_of(audible.begin(), audible.end(), [](float sample) { return std::abs(sample) > 0.005f; }));
        // A baseline peer can also send its lower-rate packet back to the new peer.
        QSignalSpy incoming(&source.channel, &LocalChannel::audioReceived);
        socket.write(wireFrame({{"type", "audio"}, {"data", QString::fromLatin1(received.toBase64())}}));
        QTRY_COMPARE(incoming.size(), 1);
        QCOMPARE(incoming.first().at(1).toByteArray(), received);
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
    }

    void receiverQualityAdaptsWithoutChangingOtherReceivers() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source"),
            second(dir.filePath("second"), "Second"), healthy(dir.filePath("healthy"), "Healthy"),
            slow(dir.filePath("slow"), "Slow");
        QVERIFY(host.listenWithUdp());
        DelayedLink link(host.channel.port());
        for (auto* device : {&source, &second, &healthy, &slow}) QVERIFY(host.channel.decide(device->channel.ownId(), true));
        QVERIFY(source.join(host.channel)); QVERIFY(second.join(host.channel)); QVERIFY(healthy.join(host.channel));
        QVERIFY(slow.channel.join(host.channel.ownId(), "127.0.0.1", link.port()));
        QVERIFY(waitForEvents([&] { return slow.channel.participants().size() == 4; }));
        QVERIFY(source.session.setMuted(false)); QVERIFY(second.session.setMuted(false));
        QVERIFY(waitForEvents([&] { return !participant(healthy.channel, source.channel.ownId()).value("muted").toBool(); }));
        QSignalSpy goodAudio(&healthy.channel, &LocalChannel::audioReceived), slowAudio(&slow.channel, &LocalChannel::audioReceived);
        squad::VoiceMixer decoder(2);
        const auto packet = voicePacket();
        QCOMPARE(healthy.channel.receiveAudioBitrate(), 128); QCOMPARE(slow.channel.receiveAudioBitrate(), 128);
        // Impair an established media path, not its still-pending ICE/DTLS handshake.
        QTimer warmup; warmup.setInterval(20); int warmupFrames = 0;
        connect(&warmup, &QTimer::timeout, this, [&] { QVERIFY(source.channel.sendAudio(packet)); ++warmupFrames; });
        warmup.start(); QVERIFY(waitForEvents([&] { return link.audioDatagrams > 5; }, 5000)); warmup.stop();
        QVERIFY(waitForEvents([&] { return goodAudio.size() == warmupFrames; })); QVERIFY(waitForEvents([&] { return slowAudio.size() == warmupFrames; }));
        goodAudio.clear(); slowAudio.clear();
        qint64 playbackTime = 0;
        QVERIFY(source.channel.sendAudio(packet));
        QVERIFY(waitForEvents([&] { return goodAudio.size() == 1; })); QVERIFY(waitForEvents([&] { return slowAudio.size() == 1; }));
        QCOMPARE(goodAudio.first().at(1).toByteArray(), packet); QCOMPARE(slowAudio.first().at(1).toByteArray(), packet);
        // A single brief delay cannot lower the tier.
        link.delay = 400; QTestEventLoop().enterLoopMSecs(450); link.delay = 0; QTestEventLoop().enterLoopMSecs(500);
        QCOMPARE(slow.channel.receiveAudioBitrate(), 128);
        for (const auto bitrate : {64, 32, 20, 12, 8}) {
            link.delay = 400;
            QVERIFY(waitForEvents([&] { return slow.channel.receiveAudioBitrate() == bitrate; }, 7000));
            // Stop degrading while checking this tier's real Opus packets.
            // The ordered TLS queue drains with the packets received below.
            link.delay = 0;
            const auto goodBefore = goodAudio.size(), slowBefore = slowAudio.size();
            for (auto* speaker : {&source, &second}) QVERIFY(speaker->channel.sendAudio(packet));
            QVERIFY(waitForEvents([&] { return goodAudio.size() == goodBefore + 2; })); QVERIFY(waitForEvents([&] { return slowAudio.size() == slowBefore + 2; }));
            for (qsizetype i = goodBefore; i < goodAudio.size(); ++i) QCOMPARE(goodAudio.at(i).at(1).toByteArray(), packet);
            for (qsizetype i = slowBefore; i < slowAudio.size(); ++i) {
                const auto compressed = slowAudio.at(i).at(1).toByteArray();
                QCOMPARE(compressed.size(), bitrate * 1000 / 8 / 50);
                QVERIFY(compressed != packet);
                QCOMPARE(opus_packet_get_nb_channels(reinterpret_cast<const unsigned char*>(compressed.constData())), bitrate >= 64 ? 2 : 1);
                playbackTime += 20;
                QVERIFY(decoder.receive(slowAudio.at(i).at(0).toString(), compressed, playbackTime));
                const auto audible = decoder.render(48000, playbackTime);
                QVERIFY(std::any_of(audible.begin(), audible.end(), [](float sample) { return std::abs(sample) > 0.005f; }));
            }
            QCOMPARE(healthy.channel.receiveAudioBitrate(), 128);
        }
        QVERIFY(slow.session.setMuted(false));
        QVERIFY(waitForEvents([&] { return !participant(healthy.channel, slow.channel.ownId()).value("muted").toBool(); }));
        const auto beforeUplink = goodAudio.size();
        QVERIFY(slow.channel.sendAudio(packet));
        QVERIFY(waitForEvents([&] { return goodAudio.size() == beforeUplink + 1; }));
        QCOMPARE(goodAudio.last().at(1).toByteArray(), packet);
        link.delay = 0;
        QTestEventLoop().enterLoopMSecs(2500); QCOMPARE(slow.channel.receiveAudioBitrate(), 8);
        for (const auto bitrate : {12, 20, 32, 64, 128}) QVERIFY(waitForEvents([&] { return slow.channel.receiveAudioBitrate() == bitrate; }, 16000));
        const auto beforeRecovery = slowAudio.size();
        QVERIFY(source.channel.sendAudio(packet));
        QVERIFY(waitForEvents([&] { return slowAudio.size() == beforeRecovery + 1; })); QCOMPARE(slowAudio.last().at(1).toByteArray(), packet);
        QCOMPARE(healthy.channel.receiveAudioBitrate(), 128);
        QVERIFY(slow.channel.leave()); QCOMPARE(slow.channel.receiveAudioBitrate(), 0);
        QVERIFY(slow.channel.join(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QVERIFY(waitForEvents([&] { return slow.channel.joined(); })); QCOMPARE(slow.channel.receiveAudioBitrate(), 128);
    }
    void localPreferencesDoNotRepublishUnchangedPresence() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), speaker(dir.filePath("speaker"), "Speaker"), listener(dir.filePath("listener"), "Listener");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(speaker.channel.ownId(), true));
        QVERIFY(host.channel.decide(listener.channel.ownId(), true));
        QVERIFY(host.join(host.channel)); QVERIFY(speaker.join(host.channel)); QVERIFY(listener.join(host.channel));
        QTRY_COMPARE(listener.channel.participants().size(), 3);
        QVERIFY(speaker.session.setMuted(false));
        QTRY_COMPARE(participant(listener.channel, speaker.channel.ownId()).value("muted").toBool(), false);
        QSignalSpy changed(&listener.channel, &LocalChannel::participantsChanged);
        QVERIFY(host.session.setTheme("dark"));
        QVERIFY(speaker.session.setTheme("light"));
        QVERIFY(speaker.session.setPushToTalk(true));
        QVERIFY(speaker.session.setPttKeyHeld(true));
        QVERIFY(!changed.wait(150));
        QCOMPARE(changed.size(), 0);
        QVERIFY(speaker.session.transmissionAllowed());
        QVERIFY(speaker.session.setMuted(true));
        QTRY_COMPARE(participant(listener.channel, speaker.channel.ownId()).value("muted").toBool(), true);
        QVERIFY(speaker.session.setUserName("Renamed"));
        QTRY_COMPARE(participant(listener.channel, speaker.channel.ownId()).value("name").toString(), "Renamed");
        QVERIFY(speaker.session.setAvatar("mechanic"));
        QTRY_COMPARE(participant(listener.channel, speaker.channel.ownId()).value("avatarId").toString(), "mechanic");
        const auto port = host.channel.port();
        QVERIFY(host.channel.stopHost());
        QTRY_VERIFY(!listener.channel.joined());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, port));
        QTRY_COMPARE(listener.channel.participants().size(), 3);
        QCOMPARE(participant(listener.channel, speaker.channel.ownId()).value("name").toString(), "Renamed");
        QCOMPARE(participant(listener.channel, speaker.channel.ownId()).value("avatarId").toString(), "mechanic");
        QVERIFY(participant(listener.channel, speaker.channel.ownId()).value("muted").toBool());
    }

    void presenceWireSendsOnlyChangedStateAndResendsAfterReconnect() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        QSslServer server; server.setSslConfiguration(identity.configuration());
        connect(&server, &QSslServer::sslErrors, &server,
            [](QSslSocket* socket, const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        QList<QJsonObject> presence;
        connect(&server, &QSslServer::pendingConnectionAvailable, &server, [&] {
            auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection());
            const auto buffer = std::make_shared<QByteArray>();
            const auto read = [socket, &presence, buffer] {
                *buffer += socket->readAll();
                while (buffer->size() >= 4) {
                    const auto size = qFromBigEndian<quint32>(buffer->constData());
                    if (buffer->size() < size + 4) return;
                    const auto message = QJsonDocument::fromJson(buffer->mid(4, size)).object();
                    buffer->remove(0, size + 4);
                    if (message.value("type") == "hello") socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
                    else if (message.value("type") == "presence") presence.append(message);
                }
            };
            connect(socket, &QSslSocket::readyRead, socket, read);
            read();
        });
        QVERIFY(server.listen(QHostAddress::LocalHost));
        Device client(dir.filePath("client"), "Speaker");
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_COMPARE(presence.size(), 1);
        QVERIFY(client.session.setTheme("dark"));
        QVERIFY(client.session.setPushToTalk(true));
        QVERIFY(client.session.setPttKeyHeld(true));
        QVERIFY(client.session.setUserName("Renamed"));
        QTRY_VERIFY(!presence.isEmpty() && presence.last().value("name") == "Renamed");
        QCOMPARE(presence.size(), 2);
        QVERIFY(client.channel.leave());
        QVERIFY(client.channel.closeChat(identity.id()));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_COMPARE(presence.size(), 3);
        QCOMPARE(presence.last().value("name").toString(), "Renamed");
    }

    void profileLanguageReachesListenersAndSurvivesReconnect() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), speaker(dir.filePath("speaker"), "Speaker"), listener(dir.filePath("listener"), "Listener");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.session.setLanguage("fr"));
        QVERIFY(speaker.session.setLanguage("de"));
        QVERIFY(host.channel.decide(speaker.channel.ownId(), true));
        QVERIFY(host.channel.decide(listener.channel.ownId(), true));
        QVERIFY(host.join(host.channel));
        QVERIFY(speaker.join(host.channel));
        QVERIFY(listener.join(host.channel));
        QTRY_COMPARE(listener.channel.participants().size(), 3);
        QCOMPARE(participant(listener.channel, host.channel.ownId()).value("language").toString(), "fr");
        QCOMPARE(participant(listener.channel, speaker.channel.ownId()).value("language").toString(), "de");
        QVERIFY(host.session.setLanguage("es"));
        QVERIFY(speaker.session.setLanguage("en"));
        QTRY_COMPARE(participant(listener.channel, host.channel.ownId()).value("language").toString(), "es");
        QTRY_COMPARE(participant(listener.channel, speaker.channel.ownId()).value("language").toString(), "en");
        QVERIFY(speaker.channel.leave());
        QTRY_COMPARE(listener.channel.participants().size(), 2);
        QVERIFY(speaker.join(host.channel));
        QTRY_COMPARE(listener.channel.participants().size(), 3);
        QCOMPARE(participant(listener.channel, speaker.channel.ownId()).value("language").toString(), "en");
    }
    void profileChangesUpdateEarlierMessagesForTextClientsAndSurviveRestart() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        Device writer(dir.filePath("writer"), "Before"), reader(dir.filePath("reader"), "Reader");
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        const auto port = host->channel.port();
        QVERIFY(host->channel.decide(writer.channel.ownId(), true));
        QVERIFY(host->channel.decide(reader.channel.ownId(), true));
        QVERIFY(writer.channel.openChat(host->channel.ownId(), "127.0.0.1", port));
        QVERIFY(reader.join(host->channel));
        QTRY_VERIFY(writer.channel.chatReady() && reader.channel.chatReady());
        QVERIFY(writer.channel.sendChat("The message stays the same."));
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        const auto before = memberMessages(reader.channel).first().toMap();
        QVERIFY(writer.session.setUserName("After"));
        QVERIFY(writer.session.setAvatar("mechanic"));
        QTRY_COMPARE(memberMessages(reader.channel).first().toMap().value("name").toString(), QString("After"));
        QTRY_COMPARE(memberMessages(reader.channel).first().toMap().value("avatarId").toString(), QString("mechanic"));
        const auto after = memberMessages(reader.channel).first().toMap();
        for (const auto* key : {"sender", "sequence", "request", "created", "expires", "text"}) QCOMPARE(after.value(key), before.value(key));
        QVERIFY(writer.channel.closeChat(host->channel.ownId()));
        host.reset(); host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(reader.channel.chatReady(), 5000);
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QCOMPARE(memberMessages(reader.channel).first().toMap().value("name").toString(), QString("After"));
        QCOMPARE(memberMessages(reader.channel).first().toMap().value("avatarId").toString(), QString("mechanic"));
    }
    void initTestCase() { qputenv("QT_SSL_USE_TEMPORARY_KEYCHAIN", "1"); qInfo() << QSslSocket::activeBackend() << QSslSocket::availableBackends(); QVERIFY2(QSslSocket::supportsSsl(), qPrintable(QSslSocket::sslLibraryVersionString())); }
    void futureAvatarUsesBaselineOnLegacyHelloBoundary() {
        QTemporaryDir dir;
        QFile profile(dir.filePath("writer.session")); QVERIFY(profile.open(QIODevice::WriteOnly));
        profile.write(R"({"version":1,"userName":"Writer","channelName":"Channel","muted":true,"avatar":"future-dragon-v2"})");
        profile.close();
        const auto identity = TlsIdentity::create();
        QSslServer legacy; legacy.setSslConfiguration(identity.configuration());
        QObject::connect(&legacy, &QSslServer::sslErrors, &legacy,
            [](QSslSocket* socket, const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        QByteArray buffer;
        QJsonObject hello;
        QObject::connect(&legacy, &QSslServer::pendingConnectionAvailable, &legacy, [&] {
            auto* socket = qobject_cast<QSslSocket*>(legacy.nextPendingConnection());
            const auto read = [&, socket] {
                buffer += socket->readAll();
                if (buffer.size() < 4) return;
                const auto length = qFromBigEndian<quint32>(buffer.constData());
                if (length > 65536 || buffer.size() < 4 + length) return;
                hello = QJsonDocument::fromJson(buffer.mid(4, length)).object();
            };
            QObject::connect(socket, &QSslSocket::readyRead, &legacy, read);
            read();
        });
        QVERIFY(legacy.listen(QHostAddress::LocalHost));
        Device writer(dir.filePath("writer"), "Writer");
        QVERIFY(writer.channel.openChat(identity.id(), "127.0.0.1", legacy.serverPort()));
        QTRY_VERIFY(!hello.isEmpty());
        QCOMPARE(hello.value("type").toString(), QString("hello"));
        QVERIFY(QStringList({"mossling", "courier", "mechanic"}).contains(hello.value("avatar").toString()));
        QCOMPARE(hello.value("avatarId").toString(), QString("future-dragon-v2"));
        QCOMPARE(hello.value("avatar").toString(), VoiceSession::avatarFallback("future-dragon-v2"));
    }
    void futureAvatarsAndOfflineSendersSurviveHostRestart() {
        QTemporaryDir dir;
        const auto hostIdentity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", hostIdentity);
        QFile profile(dir.filePath("writer.session")); QVERIFY(profile.open(QIODevice::WriteOnly));
        profile.write(R"({"version":1,"userName":"Writer","channelName":"Channel","muted":true,"avatar":"future-dragon-v2"})");
        profile.close();
        Device writer(dir.filePath("writer"), "Writer"), reader(dir.filePath("reader"), "Reader");
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        const auto port = host->channel.port();
        QVERIFY(host->channel.decide(writer.channel.ownId(), true));
        QVERIFY(host->channel.decide(reader.channel.ownId(), true));
        QVERIFY(writer.join(host->channel)); QVERIFY(reader.join(host->channel));
        QTRY_VERIFY(writer.channel.chatReady() && reader.channel.chatReady());
        QTRY_VERIFY(reader.channel.chatPresenceKnown());
        QTRY_VERIFY(reader.channel.chatOnlineIds().contains(writer.channel.ownId()));
        QTRY_COMPARE(participant(reader.channel, writer.channel.ownId()).value("avatarId").toString(), QString("future-dragon-v2"));
        QVERIFY(writer.channel.sendChat("My portrait outlives this connection."));
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QCOMPARE(memberMessages(reader.channel).first().toMap().value("avatarId").toString(), QString("future-dragon-v2"));
        QCOMPARE(memberMessages(reader.channel).first().toMap().value("avatar").toString(), VoiceSession::avatarFallback("future-dragon-v2"));
        QVERIFY(writer.channel.leave());
        QTRY_COMPARE(reader.channel.participants().size(), 1);
        QVERIFY(reader.channel.chatOnlineIds().contains(writer.channel.ownId())); // Text access is still online.
        QVERIFY(writer.channel.closeChat(host->channel.ownId()));
        QTRY_VERIFY(!reader.channel.chatOnlineIds().contains(writer.channel.ownId()));
        QCOMPARE(memberMessages(reader.channel).size(), 1);
        host.reset();
        host = std::make_unique<Device>(dir.filePath("host"), "Host", hostIdentity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(reader.channel.chatReady(), 5000);
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QTRY_VERIFY(reader.channel.chatPresenceKnown());
        QVERIFY(!reader.channel.chatOnlineIds().contains(writer.channel.ownId()));
        QCOMPARE(memberMessages(reader.channel).first().toMap().value("avatarId").toString(), QString("future-dragon-v2"));
        QVERIFY(host->channel.setBlocked(reader.channel.ownId(), true));
        QTRY_VERIFY(!reader.channel.chatReady());
        QVERIFY(reader.channel.chatOnlineIds().isEmpty()); QVERIFY(!reader.channel.chatPresenceKnown());
    }
    void historyOpensAtTheLatestBoundedPage() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        const auto now = QDateTime::currentMSecsSinceEpoch();
        ChatHistory history(dir.filePath("host.channel.chat"), identity, now);
        for (int i = 1; i <= 200; ++i)
            history.append(identity.id(), "Earlier member", QUuid::createUuid().toString(QUuid::WithoutBraces),
                QString("Message %1").arg(i), now);
        Device host(dir.filePath("host"), "Host", identity), client(dir.filePath("client"), "Reader");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(!client.channel.messages().isEmpty());
        QTRY_COMPARE(client.channel.messages().last().toMap().value("sequence").toInt(), 200);
        QVERIFY2(client.channel.messages().size() <= 40, "Opening chat must not download all retained history.");
        while (client.channel.hasOlderMessages()) {
            QVERIFY(client.channel.loadOlderMessages()); QTRY_VERIFY(!client.channel.historyLoading());
            QVERIFY(client.channel.messages().size() <= 160);
        }
        QCOMPARE(client.channel.messages().first().toMap().value("sequence").toInt(), 1);
        QCOMPARE(client.channel.messages().size(), 160);
        QVERIFY(client.channel.hasNewerMessages());
    }
    void historyScrollsBothWaysWithinByteAndMessageLimits() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        qint64 now = 1800000000000;
        ChatHistory history(dir.filePath("host.channel.chat"), identity, now);
        for (int i = 1; i <= 180; ++i)
            history.append(identity.id(), "Writer", QUuid::createUuid().toString(QUuid::WithoutBraces),
                QString::number(i) + QString(4000, 'x'), now, {}, "courier");
        Device host(dir.filePath("host"), "Host", identity, [&] { return now; });
        Device reader(dir.filePath("reader"), "Reader");
        QVERIFY(reader.session.setAvatar("courier"));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(reader.channel.ownId(), true));
        QVERIFY(reader.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(reader.channel.chatReady() && !reader.channel.historyLoading());
        QVERIFY(!reader.channel.joined()); QVERIFY(reader.channel.hasOlderMessages());
        QVERIFY(reader.channel.messages().size() <= 10);
        QSet<int> seen;
        auto inspect = [&] {
            const auto records = reader.channel.messages();
            if (records.size() > 160 || QJsonDocument(QJsonArray::fromVariantList(records)).toJson(QJsonDocument::Compact).size() > 512 * 1024) return false;
            int previous = 0;
            for (const auto& value : records) {
                const auto entry = value.toMap(); const auto sequence = entry.value("sequence").toInt();
                if (previous && sequence != previous + 1) return false;
                if (entry.value("avatar").toString() != "courier") return false;
                previous = sequence; seen.insert(sequence);
            }
            return true;
        };
        QVERIFY(inspect());
        while (reader.channel.hasOlderMessages()) {
            QVERIFY(reader.channel.loadOlderMessages());
            QVERIFY(!reader.channel.loadOlderMessages());
            QTRY_VERIFY(!reader.channel.historyLoading());
            QVERIFY(inspect());
        }
        QCOMPARE(seen.size(), 180); QVERIFY(reader.channel.hasNewerMessages());
        QCOMPARE(reader.channel.messages().first().toMap().value("sequence").toInt(), 1);
        const auto beforeLiveMessage = reader.channel.messages();
        QVERIFY(reader.channel.sendChat("A new message while reading old pages")); QTRY_VERIFY(!reader.channel.chatPending());
        QCOMPARE(reader.channel.messages(), beforeLiveMessage);
        while (reader.channel.hasNewerMessages()) {
            QVERIFY(reader.channel.loadNewerMessages()); QTRY_VERIFY(!reader.channel.historyLoading()); QVERIFY(inspect());
        }
        QCOMPARE(reader.channel.messages().last().toMap().value("sequence").toInt(), 181);
        now += ChatHistory::lifetime;
        QTRY_VERIFY(reader.channel.messages().isEmpty());
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QVERIFY(reader.channel.messages().isEmpty()); QVERIFY(!reader.channel.hasOlderMessages());
    }
    void textAccessToAnotherHostDoesNotMoveVoiceOrExposePendingMembers() {
        QTemporaryDir dir;
        Device a(dir.filePath("a"), "Host A"), b(dir.filePath("b"), "Host B");
        Device reader(dir.filePath("reader"), "Reader"), voiceA(dir.filePath("voice-a"), "Voice A"), voiceB(dir.filePath("voice-b"), "Voice B");
        QVERIFY(a.channel.listen(QHostAddress::LocalHost)); QVERIFY(b.channel.listen(QHostAddress::LocalHost));
        QVERIFY(a.channel.decide(reader.channel.ownId(), true)); QVERIFY(a.channel.decide(voiceA.channel.ownId(), true));
        QVERIFY(b.channel.decide(voiceB.channel.ownId(), true));
        QVERIFY(reader.join(a.channel)); QVERIFY(voiceA.join(a.channel)); QVERIFY(voiceB.join(b.channel));
        QTRY_VERIFY(reader.channel.chatReady() && voiceA.channel.chatReady() && voiceB.channel.chatReady());
        QVERIFY(voiceB.channel.sendChat("Visible only after approval")); QTRY_VERIFY(!voiceB.channel.chatPending());
        QVERIFY(reader.channel.openChat(b.channel.ownId(), "127.0.0.1", b.channel.port()));
        QTRY_COMPARE(b.channel.requests().size(), 1);
        QTRY_VERIFY(reader.channel.status().contains("Waiting for host approval"));
        QVERIFY(reader.channel.joined()); QCOMPARE(reader.channel.joinedHostId(), a.channel.ownId());
        QVERIFY(!reader.channel.chatReady()); QVERIFY(reader.channel.chatMembers().isEmpty()); QVERIFY(memberMessages(reader.channel).isEmpty());
        for (const auto& value : reader.channel.savedChannels()) {
            const auto entry = value.toMap();
            if (entry.value("id").toString() != b.channel.ownId()) continue;
            QCOMPARE(entry.value("access").toString(), QString("pending")); QVERIFY(entry.value("members").toList().isEmpty());
        }
        QVERIFY(b.channel.decide(reader.channel.ownId(), true));
        QTRY_VERIFY(reader.channel.chatReady() && !reader.channel.historyLoading());
        QTRY_COMPARE(reader.channel.chatMembers().size(), 1);
        QCOMPARE(b.channel.hostParticipants().size(), 1);
        QCOMPARE(b.channel.hostClients().size(), 2);
        QCOMPARE(memberMessages(reader.channel).size(), 1);
        QVERIFY(reader.channel.sendChat("Text in B, voice in A")); QTRY_VERIFY(!reader.channel.chatPending());
        QTRY_COMPARE(memberMessages(voiceB.channel).size(), 2); QVERIFY(memberMessages(voiceA.channel).isEmpty());
        QVERIFY(reader.session.setMuted(false)); QVERIFY(voiceA.session.setMuted(false)); QVERIFY(voiceB.session.setMuted(false));
        QTRY_VERIFY(!participant(voiceA.channel, reader.channel.ownId()).value("muted").toBool());
        QSignalSpy atA(&voiceA.channel, &LocalChannel::audioReceived), atB(&voiceB.channel, &LocalChannel::audioReceived), atReader(&reader.channel, &LocalChannel::audioReceived);
        QVERIFY(reader.channel.sendAudio(voicePacket())); QTRY_COMPARE(atA.size(), 1); QCOMPARE(atB.size(), 0);
        QCOMPARE(atReader.size(), 0);
        QVERIFY(voiceA.channel.sendAudio(voicePacket())); QTRY_COMPARE(atReader.size(), 1);
        QVERIFY(voiceB.channel.sendAudio(voicePacket())); QTest::qWait(100); QCOMPARE(atReader.size(), 1);
        QVERIFY(b.channel.setBlocked(reader.channel.ownId(), true));
        QTRY_VERIFY(!reader.channel.chatReady()); QVERIFY(memberMessages(reader.channel).isEmpty()); QVERIFY(reader.channel.chatMembers().isEmpty());
        QVERIFY(reader.channel.joined()); QCOMPARE(reader.channel.joinedHostId(), a.channel.ownId());
        QVERIFY(reader.channel.openSavedChat(a.channel.ownId())); QTRY_VERIFY(reader.channel.chatReady());
        QVERIFY(reader.channel.sendChat("Still here")); QTRY_COMPARE(memberMessages(voiceA.channel).size(), 1);
        QVERIFY(reader.channel.leave()); QVERIFY(!reader.channel.joined());
        QVERIFY(reader.channel.chatReady());
        QTRY_COMPARE(a.channel.hostParticipants().size(), 1);
        QVERIFY(!reader.channel.sendAudio("must not leave the device"));
        QVERIFY(reader.channel.sendChat("Chat stays open after leaving voice")); QTRY_COMPARE(memberMessages(voiceA.channel).size(), 2);
        QCOMPARE(reader.channel.chatHostId(), a.channel.ownId());
    }
    void textOnlyAccessUsesPasswordsAndReconnectsWithoutJoiningVoice() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), reader(dir.filePath("reader"), "Reader");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto port = host.channel.port();
        QVERIFY(host.channel.decide(reader.channel.ownId(), true));
        QVERIFY(host.channel.setHostPassword("text access secret")); QTRY_VERIFY(!host.channel.passwordBusy());
        QVERIFY(reader.channel.openAddress("127.0.0.1:" + QString::number(port)));
        QTRY_VERIFY(reader.channel.passwordRequired());
        QVERIFY(memberMessages(reader.channel).isEmpty()); QVERIFY(reader.channel.chatMembers().isEmpty());
        QVERIFY(!reader.channel.joined());
        QVERIFY(reader.channel.submitPassword("text access secret", true)); QTRY_VERIFY(reader.channel.chatReady());
        QVERIFY(!reader.channel.joined()); QVERIFY(host.channel.hostParticipants().isEmpty());
        QVERIFY(reader.channel.sendChat("A text-only message")); QTRY_VERIFY(!reader.channel.chatPending());
        QVERIFY(host.channel.stopHost()); QTRY_VERIFY(!reader.channel.chatReady());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QTRY_VERIFY_WITH_TIMEOUT(reader.channel.chatReady(), 8000);
        QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(memberMessages(reader.channel).size(), 1); QVERIFY(!reader.channel.joined());
        QVERIFY(reader.channel.removeChannel(host.channel.ownId()));
        QVERIFY(reader.channel.savedChannels().isEmpty()); QVERIFY(!reader.channel.chatReady());
    }
    void finalHostDecisionClosesClientWithoutReconnect_data() {
        QTest::addColumn<QString>("result"); QTest::addColumn<QString>("status"); QTest::addColumn<int>("extensions");
        for (const int count : {4, 20}) {
            const auto suffix = count == 4 ? QByteArray{} : QByteArray("-buffered");
            QTest::newRow(("kick" + suffix).constData()) << QString("kicked") << QString("removed") << count;
            QTest::newRow(("ban" + suffix).constData()) << QString("blocked") << QString("blocked") << count;
            QTest::newRow(("replacement" + suffix).constData()) << QString("replaced") << QString("newer connection") << count;
            QTest::newRow(("capacity" + suffix).constData()) << QString("busy") << QString("busy") << count;
        }
    }
    void finalHostDecisionClosesClientWithoutReconnect() {
        QFETCH(QString, result); QFETCH(QString, status); QFETCH(int, extensions);
        QStringList trace;
        QTemporaryDir dir; Device client(dir.filePath("client"), "Member");
        const auto identity = TlsIdentity::create();
        auto configuration = identity.configuration(); configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QTRY_VERIFY(socket->bytesAvailable() > 4); socket->readAll();
        socket->write(wireFrame({{"type", "join"}, {"result", "accepted"}}));
        QVERIFY2(waitForVoiceJoin(client.channel, identity.id()), qPrintable(client.channel.status()));
        // Keep socket-event evidence on failure without changing delivery or timing.
        const auto watch = [&trace](QSslSocket* peer, const QString& side) {
            const auto record = [&trace, peer, side](const QString& event) {
                trace.append(QString("%1 %2 state=%3 open=%4 encrypted=%5 available=%6 queued=%7/%8 error=%9")
                    .arg(side, event).arg(peer->state()).arg(peer->isOpen()).arg(peer->isEncrypted())
                    .arg(peer->bytesAvailable()).arg(peer->bytesToWrite()).arg(peer->encryptedBytesToWrite()).arg(peer->error()));
            };
            QObject::connect(peer, &QSslSocket::readyRead, peer, [record] { record("read"); });
            QObject::connect(peer, &QSslSocket::stateChanged, peer, [record] { record("state"); });
            QObject::connect(peer, &QSslSocket::errorOccurred, peer, [record] { record("error"); });
            QObject::connect(peer, &QSslSocket::disconnected, peer, [record] { record("disconnected"); });
            QObject::connect(peer, &QSslSocket::encryptedBytesWritten, peer, [record](qint64 bytes) { record(QString("wrote=%1").arg(bytes)); });
            record("watch");
        };
        watch(socket, "host");
        for (auto* peer : client.channel.findChildren<RoomSocket*>(QString{}, Qt::FindDirectChildrenOnly))
            connect(peer, &RoomSocket::errorOccurred, peer, [&trace](auto error) { trace.append(QString("client error=%1").arg(error)); });
        // Several frames and TLS records precede the final decision and EOF.
        // Unknown additive extensions must not conceal the supported result.
        const auto extension = wireFrame({{"type", "futureExtension"}, {"data", QString(8192, 'x')}});
        QByteArray frames;
        for (int i = 0; i < extensions; ++i) frames += extension;
        frames += wireFrame({{"type", "join"}, {"result", result}});
        QCOMPARE(socket->write(frames), qint64(frames.size()));
        QTRY_VERIFY(!client.channel.joined());
        QVERIFY2(client.channel.status().contains(status), qPrintable(client.channel.status() + "\n" + trace.join('\n')));
        QTRY_COMPARE(socket->state(), QAbstractSocket::UnconnectedState);
        // The normal reconnect delay is two seconds; a final decision stops it.
        QTest::qWait(2500);
        QVERIFY(!server.hasPendingConnections()); QVERIFY(!client.channel.joined());
        QVERIFY2(client.channel.status().contains(status), qPrintable(client.channel.status()));
    }
    void finalHostDecisionRevokesImmediatelyAndBoundsLegacyConnections_data() {
        QTest::addColumn<bool>("control");
        QTest::newRow("kick") << false;
        QTest::newRow("unavailable-control") << true;
    }
    void finalHostDecisionRevokesImmediatelyAndBoundsLegacyConnections() {
        QFETCH(bool, control);
        QTemporaryDir dir; Device host(dir.filePath("host"), "Owner"), witness(dir.filePath("witness"), "Listener");
        const auto identity = TlsIdentity::create();
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        if (control) QVERIFY(host.channel.initialize(true));
        QVERIFY(host.channel.decide(identity.id(), true));
        QVERIFY(host.channel.decide(witness.channel.ownId(), true));
        QVERIFY(witness.joinAndWait(host.channel));
        QByteArray received;
        QSslSocket socket; socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        connect(&socket, &QSslSocket::readyRead, &socket, [&] { received += socket.readAll(); });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        const auto hello = wireFrame({{"type", "hello"}, {"version", 1}, {"name", "Legacy member"},
            {"available", true}, {"muted", true}});
        socket.write(hello);
        QTRY_COMPARE(host.channel.hostParticipants().size(), 2);
        QTRY_COMPARE(witness.channel.participants().size(), 2);
        QSignalSpy events(&witness.channel, &LocalChannel::channelEvent);
        if (control) socket.write(wireFrame({{"type", "controlHello"}}));
        else QVERIFY(host.channel.kick(identity.id()));
        QTRY_COMPARE(host.channel.hostParticipants().size(), 1);
        QTRY_VERIFY(received.contains(control ? "\"result\":\"unavailable\"" : "\"result\":\"kicked\""));
        QTRY_COMPARE(witness.channel.participants().size(), 1);
        QTRY_COMPARE(events.size(), 1);
        QCOMPARE(events.first().first().toString(), control ? QString("memberLeave") : QString("kick"));
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
        // A legacy client can keep its socket open, but cannot regain access,
        // change the roster or prolong closure with traffic or a new approval.
        received.clear();
        QVERIFY(host.channel.decide(identity.id(), true));
        QTimer traffic; traffic.setInterval(100);
        connect(&traffic, &QTimer::timeout, &socket, [&] {
            if (socket.state() == QAbstractSocket::ConnectedState)
                socket.write(hello + wireFrame({{"type", "ping"}}));
        });
        traffic.start();
        QTRY_COMPARE_WITH_TIMEOUT(socket.state(), QAbstractSocket::UnconnectedState, 10000);
        QCOMPARE(host.channel.hostParticipants().size(), 1);
        QCOMPARE(events.size(), 1);
        QVERIFY(received.isEmpty());
        // The retained device approval is usable by a fresh connection.
        Device next(dir.filePath("next"), "Member", identity);
        QVERIFY(next.joinAndWait(host.channel));
    }
    void officeAccessReflectsCurrentRightsAndForgetsKicksOnReadmission() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Mira");
        QVERIFY(host.listenWithUdp());
        const auto room=host.channel.ownId(), id=guest.channel.ownId();
        auto row=[&]() -> QVariantMap {
            for (const auto& entry:host.channel.property("roomAccess").toList())
                if (entry.toMap()["id"]==id) return entry.toMap();
            return {};
        };
        QVERIFY(host.join(host.channel));
        QVERIFY(guest.join(host.channel));
        QTRY_COMPARE(host.channel.requests().size(),1);
        QVERIFY(row()["pending"].toBool());
        QVERIFY(host.channel.decide(id,true));
        QTRY_VERIFY(guest.channel.chatReady() && row()["canBuild"].toBool());
        QVERIFY(row()["approved"].toBool());
        QVERIFY(!guest.channel.officeAction(room,{{"op","grant"},{"id",id},{"edit",true}}));
        QVERIFY(!host.channel.officeAction(room,{{"op","grant"},{"id",id},{"edit","true"}}));
        QVERIFY(!row()["builder"].toBool());
        QVERIFY(host.channel.manageRoom(room,"grant:build",id));
        QTRY_VERIFY(row()["builder"].toBool());
        QVERIFY(host.channel.kick(id));
        QTRY_VERIFY(!guest.channel.joined());
        QVERIFY(row()["kicked"].toBool() && row()["builder"].toBool() && row()["approved"].toBool());
        QCOMPARE(row()["name"].toString(),QString("Mira"));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.chatReady());
        QVERIFY(!row()["kicked"].toBool() && row()["builder"].toBool());
        QVERIFY(host.channel.setBlocked(id,true));
        QTRY_VERIFY(!guest.channel.joined());
        QVERIFY(row()["blocked"].toBool() && !row()["approved"].toBool());
        QVERIFY(host.channel.setBlocked(id,false));
        QVERIFY(row()["approved"].toBool());
        QVERIFY(host.channel.decide(id,false));
        QVERIFY(row().isEmpty());
    }

    void ownerCanKickBanAndUnblockWithoutJoining() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Owner", identity);
        Device a(dir.filePath("a"), "Member A"), b(dir.filePath("b"), "Member B");
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        QVERIFY(host->channel.decide(a.channel.ownId(), true));
        QVERIFY(host->channel.decide(b.channel.ownId(), true));
        QVERIFY(a.join(host->channel)); QVERIFY(b.join(host->channel));
        QTRY_VERIFY(a.channel.chatReady() && b.channel.chatReady());
        QTRY_COMPARE(host->channel.hostParticipants().size(), 2);
        QVERIFY(!host->channel.joined());
        QVERIFY(!host->channel.kick(host->channel.ownId()));
        QStringList states;
        QObject trace;
        connect(&a.channel, &LocalChannel::stateChanged, &trace, [&] { states.append(a.channel.status()); });
        for (int attempt = 0; attempt < 12; ++attempt) {
            states.clear();
            QVERIFY(host->channel.kick(a.channel.ownId()));
            QTRY_VERIFY(!a.channel.joined());
            QVERIFY2(a.channel.status().contains("removed"), qPrintable(states.join(" | ")));
            QTRY_COMPARE(host->channel.hostParticipants().size(), 1);
            QVERIFY(a.join(host->channel)); QTRY_VERIFY(a.channel.chatReady());
        }
        QVERIFY(host->channel.setBlocked(a.channel.ownId(), true));
        QTRY_VERIFY(!a.channel.joined());
        QCOMPARE(host->channel.blockedClients().size(), 1);
        QVERIFY(!host->channel.decide(a.channel.ownId(), true));
        QVERIFY(a.join(host->channel)); QTRY_VERIFY(a.channel.status().contains("blocked"));
        QVERIFY(!a.channel.joined()); QVERIFY(host->channel.requests().isEmpty());
        QVERIFY(b.channel.sendChat("still connected")); QTRY_VERIFY(!b.channel.chatPending());
        host.reset();
        host = std::make_unique<Device>(dir.filePath("host"), "Owner", identity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        QCOMPARE(host->channel.blockedClients().size(), 1);
        QVERIFY(a.join(host->channel)); QTRY_VERIFY(a.channel.status().contains("blocked"));
        QVERIFY(host->channel.requests().isEmpty());
        QVERIFY(host->channel.setBlocked(a.channel.ownId(), false));
        QVERIFY(host->channel.blockedClients().isEmpty());
        QVERIFY(a.join(host->channel)); QTRY_VERIFY(a.channel.chatReady());
    }

    void failedBanPersistenceKeepsExistingAccess() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.join(host.channel)); QTRY_VERIFY(client.channel.chatReady());
        const auto path = dir.filePath("host.channel"), backup = path + ".backup";
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(!host.channel.setBlocked(client.channel.ownId(), true));
        QVERIFY(host.channel.blockedClients().isEmpty()); QVERIFY(client.channel.joined());
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(host.channel.setBlocked(client.channel.ownId(), true)); QTRY_VERIFY(!client.channel.joined());
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(!host.channel.setBlocked(client.channel.ownId(), false));
        QCOMPARE(host.channel.blockedClients().size(), 1);
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(!host.channel.setBlocked("invalid", true));
        QVERIFY(!host.channel.setBlocked(host.channel.ownId(), true));
        QVERIFY(!host.channel.kick(QString(64, 'a')));
    }

    void announcingManagementSupportDoesNotGrantRoomRights() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto key=TlsIdentity::create();
        QVERIFY(host.channel.decide(key.id(),true));
        const auto id=host.channel.ownId();
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        const auto token=host.channel.roomManagement(id)["token"].toString();
        QVERIFY(!token.isEmpty());
        QSslSocket guest;
        guest.setSslConfiguration(key.configuration());
        connect(&guest,&QSslSocket::sslErrors,&guest,[&](const QList<QSslError>&){
            if (TlsIdentity::peerId(guest.peerCertificate())==id) guest.ignoreSslErrors();
        });
        guest.connectToHostEncrypted("127.0.0.1",host.channel.port());
        QTRY_VERIFY(guest.isEncrypted());
        guest.write(wireFrame({{"type","hello"},{"version",1},{"name","Visitor"},{"available",true},{"muted",true},
                               {"capabilities",QJsonArray{"room-management"}}}));
        QTRY_COMPARE(host.channel.hostClients().size(),1);
        guest.write(wireFrame({{"type","roomManagement"},{"action","create"},{"value","Not allowed"}}));
        guest.write(wireFrame({{"type","roomManagement"},{"action","revoke"}}));
        guest.write(wireFrame({{"type","ping"}}));
        QByteArray received;
        QTRY_VERIFY((received+=guest.readAll()).contains("\"pong\""));
        QCOMPARE(received.count("\"denied\":true"),2);
        QVERIFY(!received.contains(token.toLatin1()));
        QCOMPARE(host.channel.ownedChannels().size(),1);
        QCOMPARE(host.channel.roomManagement(id)["token"].toString(),token);
    }

    void roomRightsAreIndependentAndRevocable() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Mira"), other(dir.filePath("other"),"Lee");
        QVERIFY(host.listenWithUdp());
        const auto room=host.channel.ownId(), id=guest.channel.ownId();
        QVERIFY(host.channel.decide(id,true));
        QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.canStartArcade());
        QSignalSpy radio(&host.channel,&LocalChannel::roomRadioRequested);
        QVERIFY(!guest.channel.manageRoom(room,"radio","1"));
        QVERIFY(!host.channel.manageRoom(room,"grant:unknown",id));
        QVERIFY(!host.channel.manageRoom(room,"grant:radio",other.channel.ownId()));
        auto permissions=[&]{return guest.channel.roomManagement(room);};
#if SQUADSPEAK_RADIO_ENABLED
        QVERIFY(host.channel.manageRoom(room,"grant:radio",id));
        QTRY_VERIFY(permissions()["radio"].toBool());
        QVERIFY(!permissions().contains("members"));
        QVERIFY(!permissions().contains("token"));
        QVERIFY(!guest.channel.manageRoom(room,"grant:configure",id));
        QVERIFY(!guest.channel.manageRoom(room,"rename","Forbidden"));
        QVERIFY(guest.channel.manageRoom(room,"radio","1"));
        QTRY_COMPARE(radio.size(),1);
        QVERIFY(guest.channel.manageRoom(room,"station","catalog-choice"));
        QTRY_COMPARE(radio.size(),2);
        QCOMPARE(radio.last().at(1).toString(),"catalog-choice");
        QVERIFY(!host.channel.manageRoom(room,"station","https://invalid.invalid"));
        QVERIFY(host.channel.manageRoom(room,"deny:radio",id));
#else
        QVERIFY(!host.channel.manageRoom(room,"grant:radio",id));
        QVERIFY(!guest.channel.manageRoom(room,"station","catalog-choice"));
        QVERIFY(radio.isEmpty());
#endif
        QTRY_VERIFY(permissions().isEmpty());
        QVERIFY(!guest.channel.manageRoom(room,"radio","1"));
        QVERIFY(host.channel.manageRoom(room,"deny:games",id));
        QTRY_VERIFY(!guest.channel.canStartGame());
        QVERIFY(!guest.channel.gameAction("start",{{"id",""},{"round",0}}));
        QVERIFY(host.channel.manageRoom(room,"grant:games",id));
        QTRY_VERIFY(guest.channel.canStartGame());
        QVERIFY(host.channel.manageRoom(room,"grant:moderate",id));
        QVERIFY(other.join(host.channel));
        QTRY_COMPARE(guest.channel.requests().size(),1);
        QVERIFY(guest.channel.manageRoom(room,"approve",other.channel.ownId()));
        QTRY_VERIFY(other.channel.joined());
        QVERIFY(!guest.channel.manageRoom(room,"admin",other.channel.ownId()));
        QVERIFY(!guest.channel.manageRoom(room,"kick",room));
        QVERIFY(host.channel.manageRoom(room,"deny:moderate",id));
        QTRY_VERIFY(permissions().isEmpty());
        QVERIFY(!guest.channel.manageRoom(room,"kick",other.channel.ownId()));
        QVERIFY(host.channel.manageRoom(room,"grant:configure",id));
        QTRY_VERIFY(permissions()["configure"].toBool());
        QVERIFY(guest.channel.manageRoom(room,"rename","Quiet garden"));
        QTRY_COMPARE(host.channel.channelName(),"Quiet garden");
        QVERIFY(guest.channel.manageRoom(room,"password","room-specific"));
        QTRY_VERIFY(host.channel.passwordProtected());
        QVERIFY(!guest.channel.manageRoom(room,"delete",room));
        QVERIFY(!guest.channel.manageRoom(room,"create","Another"));
    }

    void roomRightsPersistWithoutMembershipEscalation() {
        QTemporaryDir dir;
        auto key=TlsIdentity::create();
        Device guest(dir.filePath("g"),"Mira");
        const auto peer=guest.channel.ownId();
        for(int run=0;run<2;++run) {
            Device host(dir.filePath("h"),"Host",key);
            QVERIFY(host.listenWithUdp());
            const auto room=host.channel.ownId();
            if(!run) {
                QVERIFY(host.channel.decide(peer,true));
                QVERIFY(host.channel.manageRoom(room,"grant:build",peer));
                QVERIFY(host.channel.manageRoom(room,"deny:games",peer));
            }
            QVERIFY(guest.join(host.channel));
            QTRY_VERIFY(guest.channel.joined() && guest.channel.roomManagement(room).contains("games"));
            QVERIFY(!guest.channel.canStartGame());
            QVERIFY(!guest.channel.roomManagement(room).contains("members"));
            QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
            QVERIFY(guest.channel.leave());
            if(!run) continue;
            const auto id=host.channel.addOwnedChannel("Cinema");
            QVERIFY(!id.isEmpty());
            auto* child=host.channel.ownChannel(id);
            QVERIFY(child && child->decide(peer,true));
            QVERIFY(guest.channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
            QTRY_VERIFY(!guest.channel.directBusy());
            QVERIFY(guest.channel.join(id,"127.0.0.1",host.channel.port()));
            QTRY_VERIFY(guest.channel.canStartGame());
            QVERIFY(guest.channel.roomManagement(id).isEmpty());
            QVERIFY(!guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
        }
    }

    void remoteMovementOnlyTransfersChangedPeopleAndResyncsAfterDisconnect() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), phone(dir.filePath("phone"), "Phone");
        QVERIFY(target.listenWithUdp());
        const auto room = target.channel.ownId();
        QVERIFY(target.join(target.channel));
        QVERIFY(target.channel.decide(phone.channel.ownId(), true));
        QVERIFY(phone.join(target.channel));
        QTRY_VERIFY(phone.channel.chatReady());
        QVERIFY(target.channel.setRemotePermission(phone.channel.ownId(), true));
        std::vector<std::unique_ptr<Device>> guests;
        for (int i = 0; i < 11; ++i) {
            const auto name = QString("Guest%1").arg(i);
            auto& guest = *guests.emplace_back(std::make_unique<Device>(dir.filePath(name), name));
            QVERIFY(target.channel.decide(guest.channel.ownId(), true));
            QVERIFY(guest.join(target.channel));
        }
        DelayedLink link(target.channel.port());
        QVERIFY(phone.channel.pairAddress("127.0.0.1:" + QString::number(link.port())));
        const auto people = [&] { return phone.channel.office().value("people").toMap(); };
        for (const auto& guest : guests) QTRY_VERIFY(guest->channel.joined());
        QTRY_VERIFY(people().size() == 12 && !people().contains(phone.channel.ownId()));
        const auto x = [&] { return people().value(room).toMap().value("x").toInt(); };
        const auto move = [&](int column) {
            return target.channel.officeAction(room, {{"op","move"},{"room",0},{"x",column},{"y",3}});
        };
        QVERIFY(move(4));
        QTRY_COMPARE(x(), 4);
        QTRY_COMPARE(people(), target.channel.office().value("people").toMap());
        // Positions and the voice roster arrive independently. Finish a late profile
        // update on both ends before measuring movement alone.
        QVERIFY(guests.back()->session.setUserName("Last guest"));
        QTRY_COMPARE(participant(target.channel, guests.back()->channel.ownId()).value("name").toString(), QString("Last guest"));
        QTRY_COMPARE(target.channel.participants().size(), 12);
        QTRY_COMPARE(phone.channel.remoteView().value("participants").toList(), target.channel.participants());
        const auto before = link.receivedBytes;
        for (int i = 0; i < 10; ++i) {
            const int column = 5 - i % 2;
            QVERIFY(move(column));
            QTRY_COMPARE(x(), column);
            // A local status change is not a new roster. Rejecting an unknown
            // room must leave the live connection (and its baseline) intact.
            if (i == 4) QVERIFY(!target.channel.joinSaved("unknown"));
        }
        const auto bytesPerMove = (link.receivedBytes - before) / 10;
        QCOMPARE(people(), target.channel.office().value("people").toMap());
        // Include TLS and heartbeat overhead, but never a twelve-person roster per step.
        QVERIFY2(bytesPerMove < 1400, qPrintable(QString::number(bytesPerMove)));
        link.disconnectAll();
        QTRY_VERIFY(!phone.channel.remoteAllowed() && phone.channel.office().isEmpty());
        QVERIFY(move(5));
        QTRY_COMPARE_WITH_TIMEOUT(x(), 5, 12000);
        QCOMPARE(people(), target.channel.office().value("people").toMap());
    }

    void remoteSessionUsesTargetForWhispersAndProfile() {
        QTemporaryDir dir;
        Device target(dir.filePath("t"),"Target"), phone(dir.filePath("p"),"Phone"), guest(dir.filePath("g"),"Mira");
        QVERIFY(target.listenWithUdp());
        const auto room=target.channel.ownId(), id=guest.channel.ownId();
        QVERIFY(target.channel.decide(phone.channel.ownId(),true));
        QVERIFY(target.channel.decide(id,true));
        QVERIFY(target.join(target.channel));
        QVERIFY(phone.join(target.channel));
        QVERIFY(guest.join(target.channel));
        QTRY_VERIFY(phone.channel.chatReady());
        QVERIFY(target.channel.setRemotePermission(phone.channel.ownId(),true));
        QVERIFY(phone.channel.pairAddress("127.0.0.1:"+QString::number(target.channel.port())));
        QTRY_VERIFY(phone.channel.remoteAllowed());
        QTRY_VERIFY(target.channel.canPrivateChat(room,id));
        QTRY_VERIFY(phone.channel.remoteView().value("joined").toBool());
        QTRY_COMPARE(phone.channel.office().value("host").toString(),room);
        QVERIFY(phone.channel.officeAction(room,{{"op","move"},{"room",0},{"x",4},{"y",3}}));
        const auto position=[&](const Device& device){
            return device.channel.office().value("people").toMap().value(room).toMap().value("x").toInt();
        };
        QTRY_COMPARE(position(guest),4);
        QTRY_COMPARE(position(phone),4);
        QVERIFY(!phone.channel.manageRoom(room,"admin",id));
        QVERIFY(!phone.channel.manageRoom(id,"deny:games",id));
        QVERIFY(phone.channel.manageRoom(room,"deny:games",id));
        QTRY_VERIFY(!guest.channel.canStartGame());
        QVERIFY(phone.channel.manageRoom(room,"grant:games",id));
        QTRY_VERIFY(guest.channel.canStartGame());
        QVERIFY(phone.channel.remoteAction("profile",{{"name","River"}}));
        QTRY_COMPARE(target.session.userName(),"River");
        QCOMPARE(phone.session.userName(),"Phone");
        Device waiting(dir.filePath("waiting"),"Guest");
        QVERIFY(waiting.join(target.channel));
        QTRY_COMPARE(phone.channel.requests().size(),1);
        QCOMPARE(phone.channel.requests().first().toMap().value("id").toString(),waiting.channel.ownId());
        QVERIFY(phone.channel.manageRoom(room,"approve",waiting.channel.ownId()));
        QTRY_VERIFY(waiting.channel.joined());
        QTRY_VERIFY(phone.channel.requests().isEmpty());
        QVERIFY(phone.channel.sendScopedChat(id,"Only Mira"));
        QTRY_COMPARE(guest.channel.scopedMessages().size(),1);
        QTRY_COMPARE(phone.channel.scopedMessages().size(),1);
        QCOMPARE(memberMessages(guest.channel).size(),0);
        QVERIFY(!phone.channel.remoteAction("admin",{}));
        QVERIFY(target.channel.setRemotePermission(phone.channel.ownId(),false));
        QTRY_VERIFY(!phone.channel.remoteAllowed());
        QVERIFY(phone.channel.scopedMessages().isEmpty());
        QVERIFY(phone.channel.office().isEmpty());
        QVERIFY(!phone.channel.roomManagement(room).value("admin").toBool());
        QVERIFY(!phone.channel.remoteAction("profile",{{"name","Changed"}}));
        QCOMPARE(target.session.userName(),"River");
    }

    void delegatedRoomAdministrationUsesTheAuthenticatedDevice() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), owner(dir.filePath("owner"),"Owner"),
               admin(dir.filePath("admin"),"Admin"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.startService(QHostAddress::LocalHost,0));
        QVERIFY(host.channel.initialize(true));
        const auto room=host.channel.ownId(), peer=admin.channel.ownId();
        QVERIFY(!host.channel.setHeadlessOwner("invalid"));
        QVERIFY(host.channel.setHeadlessOwner(owner.channel.ownId()));
        QVERIFY(owner.join(host.channel));
        QVERIFY(admin.join(host.channel));
        QTRY_VERIFY(owner.channel.roomManagement(room).value("owner").toBool());
        QTRY_COMPARE(owner.channel.requests().size(),1);
        QVERIFY(!admin.channel.joined());
        QVERIFY(owner.channel.manageRoom(room,"approve",peer));
        QTRY_VERIFY(admin.channel.joined());
        QVERIFY(!admin.channel.manageRoom(room,"admin",peer));
        QVERIFY(owner.channel.manageRoom(room,"admin",peer));
        QTRY_VERIFY(!admin.channel.roomManagement(room).isEmpty());
        QVERIFY(!admin.channel.roomManagement(room).value("owner").toBool());
        QVERIFY(!admin.channel.manageRoom(room,"admin",guest.channel.ownId()));
        QVERIFY(!admin.channel.manageRoom(room,"delete",room));
        QVERIFY(admin.channel.manageRoom(room,"meeting"));
        QTRY_VERIFY(!admin.channel.roomManagement(room).value("token").toString().isEmpty());
        const auto address=QString("127.0.0.1:%1").arg(host.channel.port());
        QVERIFY(owner.channel.manageRoom(room,"dyndns","Office.example.org"));
        QTRY_COMPARE(admin.channel.roomManagement(room)["dyndns"].toString(),"office.example.org");
        const auto link=admin.channel.roomInvitation(room,{})["meeting"].toString();
        QCOMPARE(link,host.channel.roomInvitation(room,{address})["meeting"].toString());
        QVERIFY(!link.isEmpty());
        QVERIFY(guest.channel.joinAddress(link));
        QTRY_COMPARE(admin.channel.requests().size(),1);
        QVERIFY(!guest.channel.joined());
        QVERIFY(admin.channel.manageRoom(room,"approve",guest.channel.ownId()));
        QTRY_VERIFY(guest.channel.joined());
        QVERIFY(guest.channel.roomManagement(room).isEmpty());
        QVERIFY(guest.channel.channelInvitation(room,address)["meeting"].toString().isEmpty());
        QVERIFY(owner.channel.manageRoom(room,"demote",peer));
        QTRY_VERIFY(admin.channel.roomManagement(room).isEmpty());
        QVERIFY(!admin.channel.manageRoom(room,"kick",guest.channel.ownId()));
        QVERIFY(admin.channel.roomInvitation(room,{address})["meeting"].toString().isEmpty());
        QVERIFY(guest.channel.joined());
    }

    void meetingSurvivesTimeAndRevocationClosesWaitingRoom() {
        QTemporaryDir dir;
        qint64 now=QDateTime::currentMSecsSinceEpoch();
        Device host(dir.filePath("host"),"Host",TlsIdentity::create(),[&]{return now;});
        Device guest(dir.filePath("guest"),"Guest"), late(dir.filePath("late"),"Late");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto id=host.channel.ownId(), address=host.channel.channelAddresses(id).first();
        const auto link=[&]{return host.channel.channelInvitation(id,address)["meeting"].toString();};
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        const auto original=link();
        QVERIFY(!original.isEmpty());
        now+=400LL*86400000;
        QCOMPARE(link(),original);
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        QCOMPARE(link(),original);
        QVERIFY(guest.channel.joinAddress(original));
        QTRY_COMPARE(host.channel.requests().size(),1);
        QVERIFY(host.channel.manageRoom(id,"revoke"));
        QTRY_VERIFY(host.channel.requests().isEmpty());
        QVERIFY(link().isEmpty());
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        QVERIFY(!link().isEmpty() && original!=link());
        QVERIFY(late.channel.joinAddress(original));
        QTRY_VERIFY(late.channel.status().contains("rejected"));
        QVERIFY(!late.channel.joined() && !guest.channel.joined() && host.channel.requests().isEmpty());
    }

    void hostDnsIsSharedByItsRoomsAndSurvivesRestart() {
        QTemporaryDir dir;
        const auto identity=TlsIdentity::create();
        const auto id=identity.id();
        const auto path=dir.filePath("host");
        {
            Device host(path,"Host",identity);
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            QVERIFY(host.channel.manageRoom(id,"dyndns","Office.Example.org:51888"));
            const auto child=host.channel.addOwnedChannel("Kitchen");
            QVERIFY(!child.isEmpty());
            QCOMPARE(host.channel.roomManagement(child)["dyndns"].toString(),"office.example.org:51888");
            QVERIFY(!host.channel.manageRoom(child,"dyndns","https://wrong.example.org"));
            QVERIFY(!host.channel.manageRoom(id,"dyndns","office.example.org:65536"));
        }
        Device host(path,"Host",identity);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QCOMPARE(host.channel.roomManagement(id)["dyndns"].toString(),"office.example.org:51888");
        QVERIFY(host.channel.manageRoom(id,"dyndns",""));
        QVERIFY(host.channel.roomManagement(id)["dyndns"].toString().isEmpty());
    }

    void publicMeetingUsesLocalDiscoveryOnlyForTheInvitedDevice() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        bool listening=false;
        for (int port=48763; port<=48783 && !listening; ++port)
            listening=host.channel.listen(QHostAddress::LocalHost,quint16(port));
        QVERIFY(listening);
        QVERIFY(guest.channel.startService(QHostAddress::LocalHost,0));
        QVERIFY(guest.channel.setDiscoverySearch(true));
        const auto id=host.channel.ownId();
        QTRY_VERIFY_WITH_TIMEOUT(([&]{
            for (const auto& entry:guest.channel.hosts()) if (entry.toMap()["id"]==id) return true;
            return false;
        })(),10000);
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        const auto link=host.channel.channelInvitation(id,"office.invalid:12345")["meeting"].toString();
        QVERIFY(guest.channel.joinAddress(link));
        QTRY_COMPARE_WITH_TIMEOUT(host.channel.requests().size(),1,3000);
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QTRY_VERIFY(guest.channel.joined());
        QCOMPARE(guest.channel.joinedHostId(),id);
        QVERIFY(guest.channel.setDiscoverySearch(false));
    }

    void meetingCannotCrossRoomsOrOverrideABan() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto id=host.channel.ownId(), child=host.channel.addOwnedChannel("Child");
        QVERIFY(!child.isEmpty());
        const auto address=host.channel.channelAddresses(id).first();
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        const auto meeting=host.channel.channelInvitation(id,address)["meeting"].toString();
        QVERIFY(!meeting.isEmpty());
        const auto wrong=host.channel.channelInvitation(child,address)["link"].toString()+meeting.right(65);
        QVERIFY(guest.channel.joinAddress(wrong));
        QTRY_VERIFY(guest.channel.status().contains("rejected"));
        QVERIFY(!guest.channel.joined() && host.channel.requests().isEmpty());
        Device denied(dir.filePath("denied"),"Denied");
        QVERIFY(host.channel.setBlocked(denied.channel.ownId(),true));
        QVERIFY(denied.channel.joinAddress(meeting));
        QTRY_VERIFY(denied.channel.status().contains("blocked",Qt::CaseInsensitive));
        QVERIFY(!denied.channel.joined() && host.channel.requests().isEmpty());
    }

    void webRoomLinksUseThePinnedRoomAndKeepAdmissionChecks() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto id=host.channel.ownId();
        auto info=host.channel.channelInvitation(id,host.channel.channelAddresses(id).first());
        const auto link=info["link"].toString();
        QCOMPARE(link,QStringLiteral("https://yunabraska.github.io/SquadSpeak/join/#")+info["code"].toString());
        QVERIFY(!guest.channel.joinAddress(link+"?junk"));
        QVERIFY(!guest.channel.joinAddress(QString(link).replace("github.io","example.org")));
        QVERIFY(guest.channel.joinAddress(link));
        QTRY_COMPARE(host.channel.requests().size(),1);
        QVERIFY(!guest.channel.joined());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QTRY_VERIFY(guest.channel.joined());
    }

    void headlessMeetingWaitsForApprovalWithoutSharingThePassword() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.startService(QHostAddress::LocalHost,0));
        QVERIFY(host.channel.initialize(true));
        QVERIFY(host.channel.setHostPassword("no-plain-secret"));
        QTRY_VERIFY(!host.channel.passwordBusy());
        const auto id=host.channel.ownId();
        const auto address=QString("127.0.0.1:%1").arg(host.channel.port());
        QVERIFY(host.channel.manageRoom(id,"meeting"));
        const auto link=host.channel.channelInvitation(id,address)["meeting"].toString();
        QVERIFY(!link.isEmpty());
        QVERIFY(!link.contains("no-plain-secret"));
        QVERIFY(guest.channel.joinAddress(link));
        QTRY_COMPARE(host.channel.requests().size(),1);
        QVERIFY(!guest.channel.joined());
        QVERIFY(!guest.channel.passwordRequired());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        QTRY_VERIFY(guest.channel.joined());
    }

    void compactInvitationsKeepDeviceAndChannelSelection() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto primary=host.channel.ownId();
        const auto endpoint=host.channel.channelAddresses(primary).first();
        const auto code=host.channel.channelInvitation(primary,endpoint)["code"].toString();
        QVERIFY(code.startsWith("sq:"));
        QVERIFY(code.size()<=42);
        QVERIFY(!guest.channel.openAddress(code+"="));
        QVERIFY(!guest.channel.openAddress(code.left(code.size()-2)));
        QVERIFY(!guest.channel.approveAddress(code));
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(host.session.setSupporterEnabled(true));
        const auto child=host.channel.addOwnedChannel("Kitchen");
        const auto childCode=host.channel.channelInvitation(child,endpoint)["code"].toString();
        QVERIFY(childCode.startsWith("sq:"));
        QVERIFY(childCode!=code);
        auto* room=host.channel.ownChannel(child);
        QVERIFY(room);
        auto grouped=childCode;
        for(int i=9;i<grouped.size();i+=7) grouped.insert(i,' ');
        QVERIFY(guest.channel.joinAddress(grouped));
        QTRY_COMPARE(room->requests().size(),1);
        QVERIFY(!guest.channel.joined());
        QVERIFY(room->decide(guest.channel.ownId(),true));
        QTRY_COMPARE(guest.channel.joinedHostId(),child);
#else
        QVERIFY(guest.channel.joinAddress(code));
        QTRY_COMPARE(host.channel.requests().size(),1);
#endif
    }

    void invitationUsesTheSelectedChannelWithoutApprovingPeople() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        auto target=host.channel.ownId();
#if !SQUADSPEAK_STORE_BUILD
        QVERIFY(host.session.setSupporterEnabled(true));
        target=host.channel.addOwnedChannel("Kitchen");
#endif
        auto* room=host.channel.ownChannel(target);
        QVERIFY(room);
        const auto address=host.channel.channelAddresses(target).first();
        const auto code=host.channel.channelInvitation(target,address)["code"].toString();
        QVERIFY(code.startsWith("sq:"));
        QVERIFY(!code.contains("127.0.0.1"));
        QVERIFY(!guest.channel.approveAddress(code));
        QVERIFY(!guest.channel.pairAddress(code));
        QVERIFY(!guest.channel.openAddress(code+"="));
        QVERIFY(!guest.channel.openAddress(code.left(code.size()-2)));
        QVERIFY(guest.channel.joinAddress(code));
        QTRY_COMPARE(room->requests().size(),1);
        QVERIFY(!guest.channel.joined());
        QVERIFY(room->decide(guest.channel.ownId(),true));
        QTRY_COMPARE(guest.channel.joinedHostId(),target);
        QTRY_VERIFY(guest.channel.chatReady());
    }

    void invitationRejectsWrongDeviceBeforeOpeningChat() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), other(dir.filePath("other"),"Other"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(other.channel.listen(QHostAddress::LocalHost));
        const auto address=other.channel.channelAddresses(other.channel.ownId()).first();
        const auto wrong=host.channel.channelInvitation(host.channel.ownId(),address)["code"].toString();
        QVERIFY(guest.channel.openAddress(wrong));
        QTRY_VERIFY(!guest.channel.directBusy());
        QVERIFY(other.channel.requests().isEmpty());
        QVERIFY(!guest.channel.chatReady());
        QVERIFY(other.channel.decide(guest.channel.ownId(),true));
        QVERIFY(guest.channel.openAddress(other.channel.channelInvitation(other.channel.ownId(),address)["code"].toString()));
        QTRY_VERIFY(guest.channel.chatReady());
    }

    void officePhoneCodesRejectCredentialsCorruptionAndProviderChanges() {
        for (const auto& target : {QStringLiteral("mumble://[::1]:39111"),QStringLiteral("ts3://example.org"),
                                   QStringLiteral("mumble://localhost"),QStringLiteral("ts3://127.0.0.1:321")}) {
            const auto details=LocalChannel::phoneTarget(target);
            const auto code=details.value("code").toString();
            QVERIFY(!code.isEmpty());
            QCOMPARE(LocalChannel::phoneTarget(code),details);
            QVERIFY(LocalChannel::phoneTarget(code+"=").isEmpty());
            QVERIFY(LocalChannel::phoneTarget((code.startsWith("ts:")?"mu:":"ts:")+code.mid(3)).isEmpty());
            QVERIFY(LocalChannel::phoneTarget(code,code.startsWith("ts:")?"mumble":"teamspeak").isEmpty());
        }
        for(const auto* input:{"", "mumble://user:secret@host", "ts3://server?password=x", "mumble://localhost#pw",
                               "mumble://host/name", "mu:AA", "ts3://127.0.0.1:65536", "ts3://host:0"})
            QVERIFY2(LocalChannel::phoneTarget(QLatin1String(input)).isEmpty(),input);
    }

    void officeTeleporterFollowsTheRoomIdentityAndOnlyTheOwnerCanLinkIt() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        QVERIFY(host.channel.decide(peer,true));
        QVERIFY(host.join(host.channel)); QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(host.channel.office()["people"].toMap().contains(peer));
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
        auto rooms=[&]{return host.channel.office()["rooms"].toList();};
        auto devices=[&]{return guest.channel.office()["rooms"].toList().value(0).toMap()["items"].toList();};
        QVERIFY(host.channel.officeAction(id,{{"op","room"},{"room",0},{"name","Grove"},{"side",1},{"door",4},
            {"w",8},{"h",6},{"theme",17},{"furnish",true}}));
        QTRY_COMPARE(rooms().size(),2);
        const auto other=rooms().last().toMap();
        const auto destination=other["id"].toString();
        QVERIFY(other["items"].toList().size()>=6);
        const QVariantList pad{5,5,106,2,0,0,0,destination};
        auto place=[&](Device& d,const QVariantList& item){return d.channel.officeAction(id,{{"op","place"},{"room",0},{"item",item}});};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected), invalid(&host.channel,&LocalChannel::officeRejected);
        QVERIFY(place(guest,pad)); QTRY_COMPARE(denied.size(),1);
        QVERIFY(guest.channel.officeAction(id,{{"op","group"},{"room",0},{"items",QVariantList{QVariant(pad)}}}));
        QTRY_COMPARE(denied.size(),2);
        auto bad=pad; bad[7]=id;
        QVERIFY(place(host,bad)); QTRY_COMPARE(invalid.size(),1);
        bad[7]=peer;
        QVERIFY(place(host,bad)); QTRY_COMPARE(invalid.size(),2);
        QVERIFY(place(host,pad)); QTRY_VERIFY(devices().contains(pad));
        QVERIFY(!guest.channel.office()["rooms"].toList().last().toMap().contains("w"));
        QVERIFY(place(guest,QVariantList{5,5,1,1,0})); QTRY_COMPARE(denied.size(),3);
        QVERIFY(guest.channel.officeAction(id,{{"op","erase"},{"room",0},{"x",5},{"y",5}}));
        QTRY_COMPARE(denied.size(),4);
        QVERIFY(devices().contains(pad));
        QVERIFY(host.channel.removeOwnedChannel(destination));
        QTRY_VERIFY(!devices().contains(pad));
        QTRY_COMPARE(rooms().size(),1);
    }
    void officePhoneUsesTheCallersConnectionAndReturnsAfterFailure_data() {
        QTest::addColumn<int>("kind");
        QTest::newRow("booth")<<105;
        QTest::newRow("teleporter")<<106;
    }
    void officePhoneUsesTheCallersConnectionAndReturnsAfterFailure() {
        QFETCH(int,kind);
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.listenWithUdp());
        const auto id=host.channel.ownId(), peer=guest.channel.ownId();
        QVERIFY(host.channel.decide(peer,true));
        QVERIFY(host.join(host.channel)); QVERIFY(guest.join(host.channel));
        QTRY_VERIFY(guest.channel.office()["people"].toMap().contains(peer));
        QTRY_VERIFY(host.channel.office()["people"].toMap().contains(peer));
        const auto code=LocalChannel::phoneTarget("mumble://127.0.0.1:1").value("code").toString();
        const QVariantList phone{5,5,kind,4,0,0,0,code,"Lounge"};
        auto devices=[&]{return guest.channel.office()["rooms"].toList().value(0).toMap()["items"].toList();};
        auto place=[&](const QVariantList& item){return guest.channel.officeAction(id,{{"op","place"},{"room",0},{"item",item}});};
        QSignalSpy denied(&guest.channel,&LocalChannel::officeRejected);
        QVERIFY(place(phone)); QTRY_COMPARE(denied.size(),1);
        QVERIFY(host.channel.manageRoom(id,"grant:build",peer));
        QTRY_VERIFY(guest.channel.office()["people"].toMap()[peer].toMap()["edit"].toBool());
        auto bad=phone;
        bad[7]="mumble://user:pw@localhost";
        QVERIFY(place(bad)); QTRY_COMPARE(denied.size(),2);
        QVERIFY(place(phone)); QTRY_VERIFY(devices().contains(phone));
        QVERIFY(!guest.channel.callPhone(id,bad,"",""));
        auto changed=phone; changed[8]="Garden";
        QVERIFY(!guest.channel.callPhone(id,changed,"",""));
        QCOMPARE(guest.channel.joinedHostId(),id);
        QSignalSpy effects(&host.channel,&LocalChannel::officeTransit);
        QVERIFY(guest.channel.callPhone(id,phone,"Visitor","local-only"));
        QCOMPARE(guest.channel.phoneRoom(),id);
        QVERIFY(guest.channel.office().isEmpty());
        QCOMPARE(host.channel.joinedHostId(),id);
        QCOMPARE(host.channel.phoneName(code),QString{});
        QCOMPARE(guest.channel.phoneName(code),QString("Visitor"));
        QVERIFY(!guest.channel.callPhone(id,phone,"",""));
        QTRY_VERIFY_WITH_TIMEOUT(guest.channel.phoneRoom().isEmpty(),15000);
        QTRY_COMPARE(guest.channel.joinedHostId(),id);
        QTRY_VERIFY(devices().contains(phone));
        QTRY_COMPARE(effects.size(),2);
        QCOMPARE(effects[0][3].toBool(),false);
        QCOMPARE(effects[1][3].toBool(),true);
        QVERIFY(!guest.channel.hangUpPhone());
        QVERIFY(guest.channel.callPhone(id,phone,"",""));
        QVERIFY(guest.channel.hangUpPhone());
        QTRY_COMPARE(guest.channel.joinedHostId(),id);
        QTRY_VERIFY(devices().contains(phone));
        QVERIFY(guest.channel.phoneName(code).isEmpty());
        QVERIFY(!host.channel.savedChannels().isEmpty());
        for (const auto& entry:host.channel.savedChannels())
            QVERIFY(entry.toMap().value("protocol")!="mumble");
    }

    void externalInvitationsAreProviderBoundAndDoNotContainLoginData_data() {
        QTest::addColumn<QString>("provider");
        QTest::newRow("TeamSpeak") << QStringLiteral("teamspeak");
        QTest::newRow("Mumble") << QStringLiteral("mumble");
    }

    void externalInvitationsAreProviderBoundAndDoNotContainLoginData() {
        QFETCH(QString,provider);
        QTemporaryDir dir;
        Device client(dir.filePath("client"),"Client"), guest(dir.filePath("guest"),"Guest");
        const auto address=QStringLiteral("127.0.0.1:1");
        QVERIFY(provider=="teamspeak" ? client.channel.addTeamSpeak(address) : client.channel.addMumble(address));
        const auto id=client.channel.savedChannels().first().toMap()["id"].toString();
        const auto code=client.channel.channelInvitation(id,address)["code"].toString();
        QVERIFY(!code.isEmpty());
        QVERIFY(!code.contains("127.0.0.1"));
        QVERIFY(!guest.channel.openAddress(code,true));
        QVERIFY(!guest.channel.openAddress(code+"x"));
        QVERIFY(guest.channel.savedChannels().isEmpty());
        QVERIFY(guest.channel.openAddress(code));
        const auto saved=guest.channel.savedChannels().first().toMap();
        QCOMPARE(saved["id"].toString(),id);
        QCOMPARE(saved["protocol"].toString(),provider);
        QCOMPARE(saved["port"].toInt(),1);
        QVERIFY(!saved["name"].toString().contains("127.0.0.1"));
    }

    void invitationSelectsWorkingAddressBeforeOneAdmissionRequest_data() {
        QTest::addColumn<bool>("v6");
        QTest::newRow("IPv4 after IPv6 refusal")<<false;
        QTest::newRow("IPv6 after IPv4 refusal")<<true;
    }

    void invitationSelectsWorkingAddressBeforeOneAdmissionRequest() {
        QFETCH(bool,v6);
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(v6 ? QHostAddress::LocalHostIPv6 : QHostAddress::LocalHost));
        const auto room=host.channel.addOwnedChannel("Atelier");
        auto* child=host.channel.ownChannel(room);
        QVERIFY(child);
        QVERIFY(host.channel.manageRoom(room,"meeting"));
        const auto port=QString::number(host.channel.port());
        const auto bad=(v6 ? "127.0.0.1:" : "[::1]:")+port;
        const auto good=host.channel.channelAddresses(room).first();
        const auto bundle=host.channel.roomInvitation(room,{bad,good});
        QVERIFY(!bundle.isEmpty());
        const auto url=bundle["meeting"].toString();
        QVERIFY(url.startsWith("https://"));
        QVERIFY(url!=host.channel.channelInvitation(room,bad)["meeting"].toString());
        QVERIFY(url!=host.channel.channelInvitation(room,good)["meeting"].toString());
        QCOMPARE(bundle,host.channel.roomInvitation(room,{bad,good,good}));
        QVERIFY(!guest.channel.joinAddress(url.left(url.size()-1)));
        QVERIFY(!guest.channel.approveAddress(url));
        QVERIFY(guest.channel.joinAddress(url));
        QTRY_COMPARE_WITH_TIMEOUT(child->requests().size(),1,6500);
        QCOMPARE(host.channel.requests().size(),1);
        QCOMPARE(host.channel.requests().first().toMap()["hostId"].toString(),room);
        QVERIFY(!guest.channel.joined());
        QVERIFY(child->decide(guest.channel.ownId(),true));
        QTRY_COMPARE(guest.channel.joinedHostId(),room);
        QCOMPARE(guest.channel.channelAddresses(room).first(),good);
    }

    void invitationDoesNotTryMoreRoutesAfterWrongIdentity() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), other(dir.filePath("other"),"Other"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHostIPv6));
        QVERIFY(other.channel.listen(QHostAddress::LocalHost));
        const auto room=host.channel.ownId();
        QVERIFY(host.channel.manageRoom(room,"meeting"));
        const auto link=host.channel.roomInvitation(room,{other.channel.channelAddresses(other.channel.ownId()).first(),
                                                        host.channel.channelAddresses(room).first()})["meeting"].toString();
        QVERIFY(guest.channel.joinAddress(link));
        QTRY_VERIFY(!guest.channel.directBusy());
        QVERIFY(!guest.channel.joined());
        QVERIFY(other.channel.requests().isEmpty() && host.channel.requests().isEmpty());
        QVERIFY(guest.channel.savedChannels().isEmpty());
    }

    void invitationCombinesLocalAndPublicAddressesWithHostDns() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto id=host.channel.ownId();
        const QStringList routes{"192.168.3.15:48763","[fd12::5]:48763","203.0.113.1:51889","[2001:db8::1]:51889"};
        const auto original=host.channel.roomInvitation(id,routes);
        QVERIFY(original["public"].toBool());
        QVERIFY(host.channel.manageRoom(id,"dyndns","Office.example.org:51422"));
        const auto link=host.channel.roomInvitation(id,routes);
        QVERIFY(!link.isEmpty());
        QVERIFY(link["link"]!=original["link"]);
        for (const auto& address:routes) {
            auto fewer=routes;
            fewer.removeAll(address);
            QVERIFY(host.channel.roomInvitation(id,fewer)["link"]!=link["link"]);
        }
        QVERIFY(host.channel.roomInvitation(id,{"https://bad.example.org"}).isEmpty());
        QVERIFY(host.channel.manageRoom(id,"dyndns",""));
        QCOMPARE(host.channel.roomInvitation(id,routes),original);
    }

    void invitationSupportsBothAddressFamiliesAndDns() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"),"Host"), guest(dir.filePath("guest"),"Guest");
        QVERIFY(host.channel.listen(QHostAddress::LocalHostIPv6));
        const auto id=host.channel.ownId();
        auto invite=[&](const QString& address){return host.channel.channelInvitation(id,address);};
        QVERIFY(invite("foo.example.org:51234")["public"].toBool());
        QCOMPARE(invite("foo.example.org:51234"),invite("FOO.example.org:51234"));
        QVERIFY(!invite("[fd00::1]:51234")["public"].toBool());
        QVERIFY(!invite("10.2.3.4:51234")["public"].toBool());
        QVERIFY(invite("https://example.org").isEmpty());
        QVERIFY(invite("host:65536").isEmpty());
        QVERIFY(host.channel.decide(guest.channel.ownId(),true));
        const auto code=invite(host.channel.channelAddresses(id).first())["code"].toString();
        QVERIFY(guest.channel.joinAddress(code));
        QTRY_VERIFY(guest.channel.joined());
    }

    void shareAddressesUseTheListeningInterfaceAndPort() {
        QTemporaryDir dir;
        Device loopback(dir.filePath("loopback"), "Local");
        QVERIFY(loopback.channel.listen(QHostAddress::LocalHost));
        QCOMPARE(loopback.channel.channelAddresses(loopback.channel.ownId()),
            QStringList{"127.0.0.1:" + QString::number(loopback.channel.port())});
        QVERIFY(loopback.channel.channelAddresses(QString(64, 'f')).isEmpty());

        Device host(dir.filePath("host"), "Host");
        QVERIFY(host.channel.listen(QHostAddress::AnyIPv4));
        const auto endpoints = host.channel.channelAddresses(host.channel.ownId());
        QSet<QString> unique;
        for (const auto& endpoint : endpoints) {
            QVERIFY(!unique.contains(endpoint)); unique.insert(endpoint);
            const auto separator = endpoint.lastIndexOf(':');
            const QHostAddress address(endpoint.first(separator));
            QVERIFY(!address.isNull());
            QVERIFY(!address.isLoopback()); QVERIFY(!address.isLinkLocal());
            QCOMPARE(address.protocol(), QAbstractSocket::IPv4Protocol);
            QCOMPARE(endpoint.mid(separator + 1).toUShort(), host.channel.port());
        }
        Device client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.openChat(host.channel.ownId(), "localhost", host.channel.port()));
        QTRY_VERIFY(client.channel.chatReady());
        QCOMPARE(client.channel.channelAddresses(host.channel.ownId()),
            QStringList{"localhost:" + QString::number(host.channel.port())});
    }

    void identifyBeforeAdmissionReturnsOnlyPublicChannelName_data() {
        QTest::addColumn<bool>("blocked");
        QTest::newRow("unknown-device") << false;
        QTest::newRow("blocked-device") << true;
    }

    void identifyBeforeAdmissionReturnsOnlyPublicChannelName() {
        QFETCH(bool, blocked);
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Private owner profile");
        const auto visitor = TlsIdentity::create();
        QVERIFY(host.channel.setChannelName("Public channel"));
        QVERIFY(host.channel.setHostPassword("Channel password"));
        QTRY_VERIFY(host.channel.passwordProtected());
        if (blocked) QVERIFY(host.channel.setBlocked(visitor.id(), true));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QSslSocket socket;
        socket.setSslConfiguration(visitor.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray received;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] { received += socket.readAll(); });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        const auto request = wireFrame({{"type", "identify"}, {"version", 1}});
        QCOMPARE(socket.write(request), request.size());
        QTRY_VERIFY(received.size() >= 4);
        const auto size = qFromBigEndian<quint32>(received.constData());
        QTRY_VERIFY(received.size() >= size + 4);
        const auto reply = QJsonDocument::fromJson(received.mid(4, size)).object();
        QCOMPARE(reply.value("type").toString(), QString("identity"));
        QCOMPARE(reply.value("name").toString(), QString("Public channel"));
        QCOMPARE(reply.value("channel").toString(), QString("Public channel"));
        QVERIFY(!QJsonDocument(reply).toJson().contains("Private owner profile"));
        QVERIFY(host.channel.requests().isEmpty());
    }

    void hostOwnerNamesUpdateAcrossChannelsAndSurviveRestart() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Willow Otter");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const bool extraChannel = License::directDistribution();
        QString extra;
        LocalChannel* child = nullptr;
        if (extraChannel) {
            QVERIFY(host.session.setSupporterEnabled(true));
            extra = host.channel.addOwnedChannel("Quiet room");
            child = host.channel.ownChannel(extra); QVERIFY(child);
        }
        const auto expectedNames = [extraChannel](const QString& name) {
            return extraChannel ? QStringList{name, name} : QStringList{name};
        };
        const auto ownerNames = [](const LocalChannel& channel) {
            QStringList result;
            for (const auto& entry : channel.savedChannels()) result.append(entry.toMap().value("ownerName").toString());
            return result;
        };
        QCOMPARE(ownerNames(host.channel), expectedNames("Willow Otter"));
        auto client = std::make_unique<Device>(dir.filePath("client"), "Reader", identity);
        QVERIFY(client->channel.openAddress(QString("localhost:%1").arg(host.channel.port())));
        QTRY_VERIFY(!client->channel.directBusy());
        QCOMPARE(client->channel.hosts().size(), extraChannel ? 2 : 1);
        for (const auto& entry : client->channel.hosts()) QVERIFY(!entry.toMap().contains("ownerName"));
        QVERIFY(client->channel.openSavedChat(host.channel.ownId()));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        QCOMPARE(ownerNames(client->channel), QStringList({""}));
        QVERIFY(host.channel.decide(identity.id(), true));
        QTRY_VERIFY(client->channel.chatReady());
        QTRY_COMPARE(ownerNames(client->channel), QStringList({"Willow Otter"}));
        if (extraChannel) {
            QVERIFY(child->decide(identity.id(), true));
            QVERIFY(client->channel.openSavedChat(extra));
            QTRY_VERIFY(client->channel.chatReady());
            QTRY_COMPARE(ownerNames(client->channel), expectedNames("Willow Otter"));
            QVERIFY(client->channel.closeChat(extra));
        }
        QVERIFY(host.session.setUserName("Moonlit Fox"));
        QTRY_COMPARE(ownerNames(client->channel), expectedNames("Moonlit Fox"));
        QCOMPARE(ownerNames(host.channel), expectedNames("Moonlit Fox"));
        client.reset();
        client = std::make_unique<Device>(dir.filePath("client"), "Reader", identity);
        QCOMPARE(ownerNames(client->channel), expectedNames("Moonlit Fox"));
        QVERIFY(!client->channel.chatReady());
        // A headless restart keeps the same identity but publishes no personal profile.
        QVERIFY(host.channel.initialize(true));
        QVERIFY(client->channel.openSavedChat(host.channel.ownId()));
        QTRY_VERIFY(client->channel.chatReady());
        const auto headlessName = host.channel.hostConfiguration().value("hostName").toString();
        QVERIFY(!headlessName.isEmpty());
        QTRY_COMPARE(ownerNames(client->channel), expectedNames(headlessName));
        if (extraChannel) {
            QVERIFY(client->channel.openSavedChat(extra));
            QTRY_VERIFY(client->channel.chatReady());
        }
        QVERIFY(host.channel.configureHost({{"hostName", "Night Owl Station"}}));
        QTRY_COMPARE(ownerNames(client->channel), expectedNames("Night Owl Station"));
        QVERIFY(host.session.setUserName("Unused personal name"));
        QCOMPARE(ownerNames(host.channel), expectedNames("Night Owl Station"));
        if (extraChannel) {
            QVERIFY(!child->configureHost({{"hostName", "Different host"}}));
            QCOMPARE(child->hostConfiguration().value("hostName").toString(), QString("Night Owl Station"));
        }
    }

    void savedChannelsSurviveRestartAndAutoJoinFallsBack() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        qint64 now = 1700000000000;
        Device a(dir.filePath("a"), "Host A"), b(dir.filePath("b"), "Host B");
        QVERIFY(a.channel.setChannelName("First")); QVERIFY(b.channel.setChannelName("Second"));
        QVERIFY(a.channel.listen(QHostAddress::LocalHost)); QVERIFY(b.channel.listen(QHostAddress::LocalHost));
        QVERIFY(a.channel.decide(identity.id(), true)); QVERIFY(b.channel.decide(identity.id(), true));
        auto client = std::make_unique<Device>(dir.filePath("client"), "Member", identity, [&] { return now; });
        QVERIFY(client->join(b.channel)); QTRY_VERIFY(client->channel.chatReady());
        QVERIFY(client->channel.setAutoJoin(b.channel.ownId(), true));
        now += 1000;
        QVERIFY(client->join(a.channel)); QTRY_VERIFY(client->channel.chatReady());
        QVERIFY(client->channel.setAutoJoin(a.channel.ownId(), true));
        QTRY_COMPARE(client->channel.savedChannels().first().toMap().value("name").toString(), QString("First"));
        QCOMPARE(client->channel.savedChannels().size(), 2);
        client.reset(); QVERIFY(a.channel.stopHost());
        now += 1000;
        client = std::make_unique<Device>(dir.filePath("client"), "Member", identity, [&] { return now; });
        QTRY_VERIFY(client->channel.chatReady()); QCOMPARE(client->channel.joinedHostId(), b.channel.ownId());
        QCOMPARE(client->channel.savedChannels().size(), 2);
        QVERIFY(client->channel.leave());
        QVERIFY(client->channel.startService(QHostAddress::LocalHost, 0));
        QTest::qWait(100); QVERIFY(!client->channel.joined());
        client.reset();
        client = std::make_unique<Device>(dir.filePath("client"), "Member", identity, [&] { return now; });
        QTRY_VERIFY(client->channel.chatReady()); QCOMPARE(client->channel.joinedHostId(), b.channel.ownId());
        QVERIFY(client->channel.removeChannel(b.channel.ownId()));
        QVERIFY(!client->channel.joined()); QCOMPARE(client->channel.savedChannels().size(), 1);
        QVERIFY(client->channel.setAutoJoin(a.channel.ownId(), false));
        client.reset();
        client = std::make_unique<Device>(dir.filePath("client"), "Member", identity, [&] { return now; });
        QVERIFY(client->channel.startService(QHostAddress::LocalHost, 0));
        QTest::qWait(100); QVERIFY(!client->channel.joined()); QVERIFY(client->channel.joinedHostId().isEmpty());
        QCOMPARE(client->channel.savedChannels().size(), 1);
        QVERIFY(!client->channel.setAutoJoin(b.channel.ownId(), true));
        QVERIFY(!client->channel.joinSaved(b.channel.ownId()));
    }

    void removingASavedChannelIsAtomicAndBansRemoveIt() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Owner"), client(dir.filePath("client"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost)); QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.join(host.channel)); QTRY_VERIFY(client.channel.chatReady());
        QTRY_COMPARE(client.channel.savedChannels().size(), 1);
        QVERIFY(client.channel.setAutoJoin(host.channel.ownId(), true));
        const auto path = dir.filePath("client.channel"), backup = path + ".backup";
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(!client.channel.removeChannel(host.channel.ownId()));
        QCOMPARE(client.channel.savedChannels().size(), 1); QVERIFY(client.channel.joined());
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(host.channel.setBlocked(client.channel.ownId(), true));
        QTRY_VERIFY(!client.channel.joined()); QTRY_VERIFY(client.channel.savedChannels().isEmpty());
    }
    void passwordRetryNotifiesWhenCountdownExpires() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device client(dir.filePath("client"), "Member");
        auto configuration = identity.configuration();
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server; server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(identity.id(), "127.0.0.1", server.serverPort()));
        QVERIFY(waitForEvents(&server, &QTcpServer::pendingConnectionAvailable, [&] { return server.hasPendingConnections(); }));
        auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection()); QVERIFY(socket);
        QVERIFY(waitForEvents(socket, &QSslSocket::readyRead, [&] { return socket->bytesAvailable() > 4; }));
        socket->readAll();
        int displayedSeconds = -1;
        QObject observer;
        connect(&client.channel, &LocalChannel::stateChanged, &observer, [&] {
            displayedSeconds = client.channel.passwordRetrySeconds();
        });
        socket->write(wireFrame({{"type", "join"}, {"result", "password"}, {"retryMs", 1500}}));
        QTRY_VERIFY(client.channel.passwordRequired());
        QVERIFY(displayedSeconds > 0);
        QTRY_COMPARE_WITH_TIMEOUT(displayedSeconds, 0, 5000);
        QVERIFY(client.channel.submitPassword("retry after countdown", false));
    }

    void passwordsPreserveActiveMembersAndPersistPerHostSecrets() {
        QTemporaryDir dir;
        const auto hostIdentity = TlsIdentity::create();
        const auto clientIdentity = TlsIdentity::create();
        qint64 now = 1700000000000;
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", hostIdentity, [&] { return now; });
        auto client = std::make_unique<Device>(dir.filePath("client"), "Client", clientIdentity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        QVERIFY(host->channel.decide(clientIdentity.id(), true));
        QVERIFY(host->channel.setHostPassword("first secret ü"));
        QTRY_VERIFY(!host->channel.passwordBusy()); QVERIFY(host->channel.passwordProtected());
        QVERIFY(client->join(host->channel)); QTRY_VERIFY(client->channel.passwordRequired());
        QVERIFY(!client->channel.joined()); QVERIFY(!client->channel.chatReady());
        QVERIFY(host->channel.requests().isEmpty());
        QVERIFY(client->channel.submitPassword("first secret ü", true));
        QTRY_VERIFY(client->channel.chatReady()); QVERIFY(client->channel.passwordSaved());
        for (const auto& file : {dir.filePath("host.channel"), dir.filePath("client.channel")}) {
            QFile data(file); QVERIFY(data.open(QIODevice::ReadOnly)); QVERIFY(!data.readAll().contains("first secret"));
        }
        client.reset();
        client = std::make_unique<Device>(dir.filePath("client"), "Client", clientIdentity);
        QVERIFY(client->join(host->channel)); QTRY_VERIFY(client->channel.chatReady());
        QVERIFY(host->channel.setHostPassword("changed password"));
        QTRY_VERIFY(!host->channel.passwordBusy());
        QVERIFY(client->channel.joined()); QVERIFY(client->channel.sendChat("Still here after password change"));
        QTRY_VERIFY(!client->channel.chatPending());
        QVERIFY(client->channel.leave()); QVERIFY(client->join(host->channel));
        QTRY_VERIFY(client->channel.passwordRequired() && client->channel.passwordRetrySeconds() > 0);
        QVERIFY(!client->channel.joined()); QVERIFY(!client->channel.submitPassword("changed password", true));
        QVERIFY(client->channel.forgetPassword()); QVERIFY(!client->channel.passwordSaved());
        QVERIFY(client->channel.leave()); now += 30001;
        QVERIFY(client->join(host->channel)); QTRY_VERIFY(client->channel.passwordRequired());
        QVERIFY(client->channel.submitPassword("changed password", true)); QTRY_VERIFY(client->channel.chatReady());
        client.reset(); host.reset();
        host = std::make_unique<Device>(dir.filePath("host"), "Host", hostIdentity, [&] { return now; });
        client = std::make_unique<Device>(dir.filePath("client"), "Client", clientIdentity);
        QVERIFY(host->channel.passwordProtected()); QVERIFY(host->channel.listen(QHostAddress::LocalHost));
        QVERIFY(client->join(host->channel)); QTRY_VERIFY(client->channel.chatReady());
        QVERIFY(client->channel.forgetPassword()); QVERIFY(client->channel.joined());
        QVERIFY(host->channel.setHostPassword("")); QVERIFY(!host->channel.passwordProtected());
        QVERIFY(client->channel.leave()); QVERIFY(client->join(host->channel)); QTRY_VERIFY(client->channel.chatReady());
    }

    void passwordDoesNotReplaceAdmissionOrLeakToAnotherHost() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client"), other(dir.filePath("other"), "Other");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost)); QVERIFY(other.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setHostPassword("host one")); QTRY_VERIFY(!host.channel.passwordBusy());
        QVERIFY(other.channel.setHostPassword("host two")); QTRY_VERIFY(!other.channel.passwordBusy());
        QVERIFY(client.join(host.channel)); QTRY_VERIFY(client.channel.passwordRequired());
        QVERIFY(client.channel.submitPassword("host one", true));
        QTRY_COMPARE(host.channel.requests().size(), 1); QVERIFY(!client.channel.joined());
        QVERIFY(host.channel.setHostPassword("new host one")); QTRY_VERIFY(!host.channel.passwordBusy());
        QTRY_VERIFY(client.channel.passwordRequired()); QVERIFY(host.channel.requests().isEmpty());
        QVERIFY(host.channel.decide(client.channel.ownId(), true)); QVERIFY(!client.channel.joined());
        QVERIFY(client.channel.submitPassword("new host one", true)); QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(client.join(other.channel)); QTRY_VERIFY(client.channel.passwordRequired());
        QCOMPARE(client.channel.passwordRetrySeconds(), 0); QVERIFY(other.channel.requests().isEmpty());
        QVERIFY(!client.channel.passwordSaved());
        QVERIFY(other.channel.setRequestsAllowed(false));
        QVERIFY(client.channel.submitPassword("host two", false));
        QTRY_VERIFY(client.channel.status().contains("rejected")); QVERIFY(other.channel.requests().isEmpty());
        QVERIFY(other.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.join(other.channel)); QTRY_VERIFY(client.channel.passwordRequired());
        QVERIFY(client.channel.submitPassword("host two", false)); QTRY_VERIFY(client.channel.chatReady());
        QVERIFY(!client.channel.passwordSaved());
        QVERIFY(host.channel.join(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(host.channel.chatReady());
    }

    void concurrentPasswordChecksRetryCapacityWithoutRejectingCorrectSecrets() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setHostPassword("shared phrase")); QTRY_VERIFY(!host.channel.passwordBusy());
        std::vector<std::unique_ptr<Device>> clients;
        for (int i = 0; i < 5; ++i) {
            auto client = std::make_unique<Device>(dir.filePath(QString::number(i)), "Client " + QString::number(i));
            QVERIFY(host.channel.decide(client->channel.ownId(), true));
            QVERIFY(client->join(host.channel)); clients.push_back(std::move(client));
        }
        QTRY_VERIFY(std::all_of(clients.begin(), clients.end(), [](const auto& client) { return client->channel.passwordRequired(); }));
        for (const auto& client : clients) QVERIFY(client->channel.submitPassword("shared phrase", false));
        QTRY_VERIFY_WITH_TIMEOUT(std::all_of(clients.begin(), clients.end(), [](const auto& client) { return client->channel.chatReady(); }), 8000);
        QVERIFY(host.channel.requests().isEmpty());
    }

    void storedPasswordsRejectTamperingAndIdentityChanges() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.setHostPassword("private stored phrase")); QTRY_VERIFY(!host.channel.passwordBusy());
        QVERIFY(host.channel.decide(identity.id(), true));
        {
            Device client(dir.filePath("client"), "Client", identity);
            QVERIFY(client.join(host.channel)); QTRY_VERIFY(client.channel.passwordRequired());
            QVERIFY(client.channel.submitPassword("private stored phrase", true)); QTRY_VERIFY(client.channel.chatReady());
        }
        {
            Device wrongIdentity(dir.filePath("client"), "Client");
            QVERIFY(!wrongIdentity.join(host.channel)); QVERIFY(!wrongIdentity.channel.joined());
            QVERIFY(wrongIdentity.channel.status().contains("device identity"));
        }
        QFile file(dir.filePath("client.channel")); QVERIFY(file.open(QIODevice::ReadOnly));
        auto saved = QJsonDocument::fromJson(file.readAll()).object(); file.close();
        auto security = saved.value("security").toObject(); auto passwords = security.value("saved").toObject();
        auto value = QByteArray::fromBase64(passwords.value(host.channel.ownId()).toString().toLatin1());
        value[15] = char(value[15] ^ 1);
        passwords.insert(host.channel.ownId(), QString::fromLatin1(value.toBase64())); security.insert("saved", passwords); saved.insert("security", security);
        QVERIFY(file.open(QIODevice::WriteOnly)); const auto serialized = QJsonDocument(saved).toJson();
        QCOMPARE(file.write(serialized), serialized.size()); file.close();
        Device altered(dir.filePath("client"), "Client", identity);
        QVERIFY(!altered.join(host.channel)); QVERIFY(!altered.channel.joined());
        QVERIFY(altered.channel.status().contains("modified"));
    }

    void passwordRejectsInvalidInputAndDoesNotApplyFailedPersistence() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host");
        QVERIFY(!host.channel.setHostPassword(QString(1025, 'x')));
        QVERIFY(!host.channel.setHostPassword("line\nbreak"));
        QVERIFY(!host.channel.submitPassword("no connection", true));
        QVERIFY(!host.channel.forgetPassword());
        QVERIFY(host.channel.setHostPassword("saved password"));
        QVERIFY(!host.channel.setHostPassword("overlapping change"));
        QTRY_VERIFY(!host.channel.passwordBusy()); QVERIFY(host.channel.passwordProtected());
        QVERIFY(QFile::remove(dir.filePath("host.channel"))); QVERIFY(QDir().mkdir(dir.filePath("host.channel")));
        QVERIFY(!host.channel.setHostPassword("")); QVERIFY(host.channel.passwordProtected());
        QVERIFY(host.channel.setHostPassword("cannot be saved")); QTRY_VERIFY(!host.channel.passwordBusy());
        QVERIFY(host.channel.passwordProtected()); QVERIFY(host.channel.status().contains("could not be saved"));
        {
            Device destroyedWhileHashing(dir.filePath("short"), "Short");
            QVERIFY(destroyedWhileHashing.channel.setHostPassword("cancel with owner"));
        }
        QCoreApplication::processEvents();
    }

    void silentNetworkLossReconnectsAndDeliversPendingChatOnce() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QTcpServer relay;
        bool dropping = false;
        connect(&relay, &QTcpServer::newConnection, &relay, [&] {
            auto* incoming = relay.nextPendingConnection();
            auto* outgoing = new QTcpSocket(incoming);
            const auto queued = std::make_shared<QByteArray>();
            connect(incoming, &QTcpSocket::readyRead, outgoing, [&, incoming, outgoing, queued] {
                const auto bytes = incoming->readAll();
                if (dropping) return;
                if (outgoing->state() == QAbstractSocket::ConnectedState) outgoing->write(bytes);
                else queued->append(bytes);
            });
            connect(outgoing, &QTcpSocket::connected, incoming, [outgoing, queued] { outgoing->write(*queued); queued->clear(); });
            connect(outgoing, &QTcpSocket::readyRead, incoming, [&, incoming, outgoing] {
                const auto bytes = outgoing->readAll();
                if (!dropping) incoming->write(bytes);
            });
            connect(incoming, &QTcpSocket::disconnected, incoming, &QObject::deleteLater);
            connect(outgoing, &QTcpSocket::disconnected, incoming, &QTcpSocket::disconnectFromHost);
            outgoing->connectToHost(QHostAddress::LocalHost, host.channel.port());
        });
        QVERIFY(relay.listen(QHostAddress::LocalHost));
        QVERIFY(client.channel.join(host.channel.ownId(), "127.0.0.1", relay.serverPort()));
        QTRY_VERIFY(client.channel.chatReady());
        bool disconnectedWhileIdle = false;
        const auto idleWatch = connect(&client.channel, &LocalChannel::stateChanged, &client.channel,
            [&] { disconnectedWhileIdle |= !client.channel.joined(); });
        QTest::qWait(9500);
        disconnect(idleWatch);
        QVERIFY(!disconnectedWhileIdle);
        QVERIFY(client.session.setPushToTalk(true));
        QVERIFY(client.session.setMuted(false));
        QVERIFY(client.session.setPttButtonHeld(true));
        QSignalSpy receipts(&client.channel, &LocalChannel::chatSent);
        dropping = true;
        QVERIFY(client.channel.sendChat("Nach dem Netzausfall genau einmal"));
        QTRY_VERIFY_WITH_TIMEOUT(!client.channel.joined(), 12000);
        QVERIFY(client.channel.chatPending());
        QCOMPARE(receipts.size(), 0);
        QVERIFY(client.session.transmissionAllowed());
        dropping = false;
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.chatReady(), 12000);
        QTRY_VERIFY(!client.channel.chatPending());
        QCOMPARE(receipts.size(), 1);
        QCOMPARE(memberMessages(client.channel).size(), 1);
        QVERIFY(client.session.transmissionAllowed());
    }
    void extendedRetentionKeepsFreeAndLegacyReadersUsable_data() {
        QTest::addColumn<int>("capabilities");
        QTest::newRow("unadvertised") << 0;
        QTest::newRow("old-capabilities") << 1;
        QTest::newRow("extended-free-reader") << 2;
    }
    void extendedRetentionKeepsFreeAndLegacyReadersUsable() {
        QFETCH(int, capabilities);
        if (!License::directDistribution()) return;
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), [&] { return now; });
        const auto identity = TlsIdentity::create();
        QVERIFY(host.session.setSupporterEnabled(true));
        QVERIFY(host.channel.setMessageLifetimeDays(360));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(identity.id(), true));
        QSslSocket socket; socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket, [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QByteArray incoming;
        QJsonObject key;
        QList<QJsonObject> payloads;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            incoming += socket.readAll();
            while (incoming.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(incoming.constData());
                if (incoming.size() < size + 4) break;
                const auto message = QJsonDocument::fromJson(incoming.mid(4, size)).object(); incoming.remove(0, size + 4);
                if (message.value("type") == "chatKey") key = message;
                if (message.value("type") == "chat") {
                    const auto context = "SquadSpeak/chat/v1/" + host.channel.ownId().toUtf8() + '/' + key.value("epoch").toString().toUtf8() + "/host";
                    payloads.append(QJsonDocument::fromJson(TlsIdentity::open(QByteArray::fromBase64(message.value("data").toString().toLatin1()),
                        QByteArray::fromBase64(key.value("key").toString().toLatin1()), context)).object());
                }
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", host.channel.port()); QTRY_VERIFY(socket.isEncrypted());
        QJsonObject hello{{"type", "hello"}, {"version", 1}, {"name", "Reader"}, {"available", true}, {"muted", true}, {"observer", true}};
        if (capabilities) hello.insert("capabilities", capabilities == 2 ? QJsonArray{"extended-retention"} : QJsonArray{"adaptive-audio"});
        socket.write(wireFrame(hello)); QTRY_VERIFY(!key.isEmpty());
        QCOMPARE(key.value("lifetimeDays").toInt(), capabilities == 2 ? 360 : 30);
        QVERIFY(host.channel.sendSystemMessage("Retained announcement"));
        QTRY_VERIFY(!payloads.isEmpty());
        const auto receipt = payloads.last().value("record").toObject();
        QCOMPARE(receipt.value("expires").toInteger() - receipt.value("created").toInteger(),
            (capabilities == 2 ? 360 : 30) * ChatHistory::lifetime);
        const auto send = [&](QJsonObject payload) {
            const auto context = "SquadSpeak/chat/v1/" + host.channel.ownId().toUtf8() + '/' + key.value("epoch").toString().toUtf8() + '/' + identity.id().toUtf8();
            const auto sealed = TlsIdentity::seal(QJsonDocument(payload).toJson(QJsonDocument::Compact),
                QByteArray::fromBase64(key.value("key").toString().toLatin1()), context);
            socket.write(wireFrame({{"type", "chat"}, {"epoch", key.value("epoch")}, {"data", QString::fromLatin1(sealed.toBase64())}}));
        };
        now += 40 * ChatHistory::lifetime;
        payloads.clear();
        send({{"kind", "history"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)}, {"cursor", 0}, {"direction", "latest"}, {"extended", true}});
        QTRY_VERIFY(std::any_of(payloads.begin(), payloads.end(), [](const auto& p) { return p.value("kind") == "history"; }));
        for (const auto& page : payloads) if (page.value("kind") == "history") QCOMPARE(page.value("records").toArray().size(), capabilities == 2 ? 1 : 0);
        QCOMPARE(host.channel.hostHistory().value("records").toArray().size(), 1);
        payloads.clear();
        send({{"kind", "send"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)}, {"text", "Still works"}, {"issued", now}});
        QTRY_VERIFY(std::any_of(payloads.begin(), payloads.end(), [](const auto& p) { return p.value("record").toObject().value("text") == "Still works"; }));
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
    }
    void storedLifetimeValidationDoesNotUseEntitlementFallback() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        {
            Device host(dir.filePath("host"), "Host", identity);
            QVERIFY(host.channel.setMessageLifetimeDays(7));
        }
        QFile file(dir.filePath("host.channel"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        auto settings = QJsonDocument::fromJson(file.readAll()).object(); file.close();
        settings.insert("messageLifetimeDays", 31);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write(QJsonDocument(settings).toJson()); file.close();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, Device(dir.filePath("host"), "Host", identity));
    }
    void supporterExpiryChangesOnlyNewMessageLifetimes() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host", identity, [&] { return now; });
        QVERIFY(!host.channel.setMessageLifetimeDays(90));
        if (!License::directDistribution()) return;
        QVERIFY(host.session.setSupporterEnabled(true));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        for (const auto days : {90, 180, 360}) {
            QVERIFY(host.channel.setMessageLifetimeDays(days));
            QVERIFY(host.channel.sendSystemMessage(QString::number(days)));
        }
        QVERIFY(host.session.setSupporterEnabled(false));
        QCOMPARE(host.channel.messageLifetimeDays(), 30);
        QVERIFY(host.channel.sendSystemMessage("After expiry"));
        const auto records = host.channel.hostHistory().value("records").toArray();
        for (int i = 0; i < 4; ++i) QCOMPARE(records[i].toObject().value("expires").toInteger() - records[i].toObject().value("created").toInteger(),
            (std::array<int, 4>{90, 180, 360, 30}[i] * ChatHistory::lifetime));
        Device restored(dir.filePath("host"), "Host", identity, [&] { return now; });
        QCOMPARE(restored.channel.messageLifetimeDays(), 30);
        ChatHistory stored(dir.filePath("host.channel.chat"), identity, now);
        QCOMPARE(stored.page().value("records").toArray(), records);
    }
    void chatHistoryAuthenticatesStorageAndPreservesExpiry() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        const auto path = dir.filePath("history");
        const QString request = "8f7d5509-93bd-4765-aee3-35c3b40adba4";
        const qint64 now = 1700000000000;
        ChatHistory history(path, identity, now);
        const auto receipt = history.append(identity.id(), "Alice", request, "secret chat text", now);
        QCOMPARE(history.append(identity.id(), "New name", request, "secret chat text", now + 5000), receipt);
        QCOMPARE(history.page().value("records").toArray().size(), 1);
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, history.append(identity.id(), "Alice", request, "different text", now));
        ChatHistory restarted(path, identity, now + ChatHistory::lifetime - 1);
        QCOMPARE(restarted.page().value("records").toArray(), QJsonArray{receipt});
        QVERIFY(restarted.expire(now + ChatHistory::lifetime));
        QVERIFY(restarted.page().value("records").toArray().isEmpty());
        ChatHistory rewound(path, identity, now);
        QVERIFY(rewound.page().value("records").toArray().isEmpty());
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, ChatHistory(dir.filePath("missing/history"), identity, now));
        QVERIFY(!ChatHistory::validText(" \n\t")); QVERIFY(!ChatHistory::validText(QString(16385, 'a')));
        QVERIFY(!ChatHistory::validText(QString("a") + QChar(1))); QVERIFY(ChatHistory::validText("**Hallo**\n| a | b |"));
        const auto key = TlsIdentity::newKey();
        const auto box = TlsIdentity::seal("hello", key, "channel/a");
        QCOMPARE(TlsIdentity::open(box, key, "channel/a"), QByteArray("hello"));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)TlsIdentity::open(box, key, "channel/b"));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)TlsIdentity::open(box, TlsIdentity::newKey(), "channel/a"));
    }
    void imageChatStripsMetadataTransfersChunksAndExpires() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&now] { return now; };
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host", identity, clock);
        Device a(dir.filePath("a"), "Alice", TlsIdentity::create(), clock);
        Device b(dir.filePath("b"), "Bob", TlsIdentity::create(), clock);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(a.channel.ownId(), true)); QVERIFY(host.channel.decide(b.channel.ownId(), true));
        QVERIFY(a.join(host.channel)); QVERIFY(b.join(host.channel)); QTRY_VERIFY(a.channel.chatReady() && b.channel.chatReady());
        QImage pixels(300, 300, QImage::Format_ARGB32);
        quint32 random = 1234567;
        for (int y = 0; y < pixels.height(); ++y) for (int x = 0; x < pixels.width(); ++x) {
            random = random * 1664525U + 1013904223U;
            pixels.setPixel(x, y, (random & 0xffffff) | 0x80000000U);
        }
        pixels.setText("Author", "Private test metadata");
        QByteArray original; QBuffer buffer(&original); buffer.open(QIODevice::WriteOnly); QVERIFY(pixels.save(&buffer, "PNG"));
        QByteArray prepared; QString failure; bool finished = false;
        QVERIFY(ChatContent::prepare(original, this, [&](QByteArray png, QString error) { prepared = png; failure = error; finished = true; }));
        QTRY_VERIFY(finished); QVERIFY2(failure.isEmpty(), qPrintable(failure)); QVERIFY(prepared.size() > 65536);
        QVERIFY(!prepared.contains("Private test metadata"));
        QVERIFY(a.session.setMuted(false));
        QSignalSpy audio(&b.channel, &LocalChannel::audioReceived);
        QVERIFY(a.channel.sendChat("Bild mit Transparenz", original));
        QVERIFY(a.channel.sendAudio(voicePacket()));
        QTRY_COMPARE(audio.size(), 1);
        QTRY_COMPARE(memberMessages(b.channel).size(), 1); QTRY_VERIFY(!a.channel.chatPending());
        const auto message = memberMessages(b.channel).first().toMap();
        const auto image = message.value("image").toMap();
        const auto hash = image.value("hash").toString();
        QVERIFY(message.value("text").toString().contains("attachment:" + hash));
        QCOMPARE(image.value("width").toInt(), 300); QCOMPARE(image.value("height").toInt(), 300);
        QVERIFY(b.channel.requestImage(hash)); QVERIFY(b.channel.requestImage(hash));
        QTRY_VERIFY(!b.channel.imageSource(hash).isEmpty());
        const auto received = QByteArray::fromBase64(b.channel.imageSource(hash).mid(22).toLatin1());
        const auto decoded = QImage::fromData(received, "PNG");
        QCOMPARE(decoded.size(), pixels.size()); QVERIFY(decoded.textKeys().isEmpty()); QCOMPARE(decoded.pixelColor(10, 10).alpha(), 128);
        QVERIFY(!b.channel.requestImage(QString(64, 'a')));
        const auto blob = dir.filePath("host.channel.chat.images/" + hash + ".enc");
        QVERIFY(QFile::exists(blob));
        ChatHistory restarted(dir.filePath("host.channel.chat"), identity, now);
        QCOMPARE(restarted.image(hash, now), prepared);
        QCOMPARE(received, prepared);
        QVERIFY(a.channel.sendChat("invalid source", "<svg/>"));
        QTRY_VERIFY(!a.channel.chatPending()); QVERIFY(!a.channel.chatError().isEmpty());
        QCOMPARE(memberMessages(b.channel).size(), 1);
        now += ChatHistory::lifetime;
        QTRY_VERIFY(memberMessages(b.channel).isEmpty()); QTRY_VERIFY(!QFile::exists(blob));
        QVERIFY(b.channel.imageSource(hash).isEmpty()); QVERIFY(!b.channel.requestImage(hash));
    }
    void chatNotificationsFollowLiveSubscriptionsWithoutReplayingHistory() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "First"), second(dir.filePath("second"), "Second");
        Device reader(dir.filePath("reader"), "Reader"), writer(dir.filePath("writer"), "Writer");
        QSignalSpy notifications(&reader.channel, SIGNAL(chatNotification(QString,QVariantMap)));
        QVERIFY(notifications.isValid());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(second.channel.listen(QHostAddress::LocalHost));
        for (auto* server : {&host, &second}) {
            QVERIFY(server->channel.decide(reader.channel.ownId(), true));
            QVERIFY(server->channel.decide(writer.channel.ownId(), true));
        }
        QVERIFY(writer.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(writer.channel.chatReady());
        QVERIFY(writer.channel.sendChat("Before your arrival"));
        QTRY_VERIFY(!writer.channel.chatPending());
        QVERIFY(reader.join(host.channel));
        QTRY_VERIFY(reader.channel.chatReady());
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QCOMPARE(notifications.size(), 0);
        QVERIFY(writer.channel.sendChat("Visible chat"));
        QTRY_COMPARE(notifications.size(), 1);
        QCOMPARE(notifications.last().at(0).toString(), host.channel.ownId());
        QCOMPARE(notifications.last().at(1).toMap().value("text").toString(), QString("Visible chat"));
        QVERIFY(reader.channel.sendChat("My own message"));
        QTRY_VERIFY(!reader.channel.chatPending());
        QVERIFY(reader.channel.refreshChat());
        QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(notifications.size(), 1);
        QVERIFY(reader.channel.openChat(second.channel.ownId(), "127.0.0.1", second.channel.port()));
        QTRY_VERIFY(reader.channel.chatReady());
        QVERIFY(writer.channel.sendChat("Voice channel while another chat is selected"));
        QTRY_COMPARE(notifications.size(), 2);
        QVERIFY(writer.channel.openChat(second.channel.ownId(), "127.0.0.1", second.channel.port()));
        QTRY_VERIFY(writer.channel.chatReady());
        QVERIFY(writer.channel.sendChat("Text-only channel"));
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QCOMPARE(notifications.size(), 3);
        QVERIFY(writer.join(host.channel));
        QTRY_COMPARE(reader.channel.participants().size(), 2);
        QCOMPARE(notifications.size(), 3); // Joining is already covered by its own event sound.
        QVERIFY(reader.joinAndWait(second.channel));
        QVERIFY(writer.channel.sendChat("Previous voice channel"));
        QTRY_VERIFY(!writer.channel.chatPending());
        QTRY_COMPARE(notifications.size(), 4);
        QVERIFY(second.channel.sendSystemMessage("New channel announcement"));
        QTRY_COMPARE(notifications.size(), 5);
        QCOMPARE(notifications.last().at(0).toString(), second.channel.ownId());
        QCOMPARE(notifications.last().at(1).toMap().value("event").toMap().value("kind").toString(), QString("announcement"));
        QVERIFY(reader.channel.leave());
        QVERIFY(second.channel.sendSystemMessage("After leaving voice"));
        QTRY_VERIFY([&] {
            const auto records = reader.channel.messages();
            return std::any_of(records.cbegin(), records.cend(), [](const auto& value) {
                return value.toMap().value("text").toString() == "After leaving voice";
            });
        }());
        QCOMPARE(notifications.size(), 6);
    }
    void notificationTextSeparatesFreshChatFromVoiceMembershipEvents() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), reader(dir.filePath("reader"), "Reader"), member(dir.filePath("member"), "Member");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(reader.channel.ownId(), true));
        QVERIFY(host.channel.decide(member.channel.ownId(), true));
        QVERIFY(host.channel.sendSystemMessage("Historical announcement"));
        QSignalSpy events(&reader.channel, &LocalChannel::channelEvent);
        QSignalSpy chats(&reader.channel, &LocalChannel::chatNotification);
        QVERIFY(reader.join(host.channel));
        QTRY_VERIFY(reader.channel.chatReady() && !reader.channel.historyLoading() && !reader.channel.messages().isEmpty());
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(events.size(), 1);
        QCOMPARE(events.first().at(0).toString(), QString("join"));
        QCOMPARE(events.first().at(1).toString(), QString("Reader joined."));
        QVERIFY(chats.isEmpty());
        int count = 1;
        const auto check = [&](const QString& kind, const QString& text) {
            ++count;
            QTRY_COMPARE(events.size(), count);
            QCOMPARE(events.last().at(0).toString(), kind);
            QCOMPARE(events.last().at(1).toString(), text);
        };
        QVERIFY(member.join(host.channel)); check("memberJoin", "Member joined.");
        QTRY_VERIFY(member.channel.chatReady() && !member.channel.historyLoading());
        QVERIFY(member.channel.sendChat("A human message")); QTRY_VERIFY(!member.channel.chatPending());
        QTRY_COMPARE(chats.size(), 1);
        QVERIFY(chats.first().at(1).toMap().value("event").toMap().isEmpty());
        QCOMPARE(events.size(), count);
        QVERIFY(member.channel.leave()); check("memberLeave", "Member left.");
        QVERIFY(member.join(host.channel)); check("memberJoin", "Member joined.");
        QTRY_VERIFY(member.channel.chatReady() && !member.channel.historyLoading());
        QVERIFY(host.channel.kick(member.channel.ownId())); check("kick", "Member was kicked.");
        QTRY_VERIFY(!member.channel.joined());
        QVERIFY(member.join(host.channel)); check("memberJoin", "Member joined.");
        QTRY_VERIFY(member.channel.chatReady() && !member.channel.historyLoading());
        QVERIFY(host.channel.setBlocked(member.channel.ownId(), true)); check("ban", "Member was banned from the room.");
        QVERIFY(host.channel.sendSystemMessage("A new announcement"));
        QTRY_COMPARE(chats.size(), 2);
        QCOMPARE(chats.last().at(1).toMap().value("event").toMap().value("kind").toString(), QString("announcement"));
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(events.size(), count);
        QCOMPARE(chats.size(), 2);
        QVERIFY(reader.channel.leave()); check("leave", "Reader left.");
        QVERIFY(host.channel.sendSystemMessage("After leaving"));
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QCOMPARE(events.size(), count);
        QCOMPARE(chats.size(), 3);
    }

    void unreadTracksLiveMessagesAcrossHistoryExpiryAndRemoteReading() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&] { return now; };
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), clock);
        Device reader(dir.filePath("reader"), "Reader", TlsIdentity::create(), clock);
        Device writer(dir.filePath("writer"), "Writer", TlsIdentity::create(), clock);
        Device control(dir.filePath("control"), "Control");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(reader.channel.ownId(), true));
        QVERIFY(host.channel.decide(writer.channel.ownId(), true));
        QVERIFY(writer.join(host.channel)); QTRY_VERIFY(writer.channel.chatReady());
        QVERIFY(writer.channel.sendChat("History")); QTRY_VERIFY(!writer.channel.chatPending());
        QVERIFY(reader.channel.openChat(host.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY(reader.channel.chatReady() && !reader.channel.historyLoading());
        const auto unread = [&] {
            for (const auto& value : reader.channel.savedChannels())
                if (value.toMap().value("id") == host.channel.ownId()) return value.toMap().value("unread").toBool();
            return false;
        };
        QVERIFY(!unread());
        QVERIFY(!reader.channel.joined());
        QVERIFY(host.channel.sendSystemMessage("Announcement"));
        QTRY_VERIFY(reader.channel.messages().last().toMap().contains("event"));
        QVERIFY(!unread());
        QVERIFY(host.channel.setMessageLifetimeDays(7));
        QVERIFY(writer.channel.sendChat("Long lived")); QTRY_VERIFY(!writer.channel.chatPending());
        QTRY_VERIFY(unread());
        QVERIFY(host.channel.setMessageLifetimeDays(1));
        QVERIFY(writer.channel.sendChat("Short lived")); QTRY_VERIFY(!writer.channel.chatPending());
        QTRY_COMPARE(memberMessages(reader.channel).size(), 3);
        const auto last = reader.channel.messages().last().toMap().value("sequence").toLongLong();
        QVERIFY(!reader.channel.markChatRead(host.channel.ownId(), last - 1));
        QVERIFY(!reader.channel.markChatRead(host.channel.ownId(), last + 1));
        QVERIFY(reader.channel.refreshChat()); QTRY_VERIFY(!reader.channel.historyLoading());
        QVERIFY(unread());
        // A later, shorter-lived message cannot erase an older unread message.
        now += 2 * ChatHistory::lifetime;
        QTRY_COMPARE(memberMessages(reader.channel).size(), 1);
        QVERIFY(unread());
        QVERIFY(reader.channel.markChatRead(host.channel.ownId(), reader.channel.messages().last().toMap().value("sequence").toLongLong()));
        QVERIFY(!unread());
        QVERIFY(writer.channel.sendChat("Read from remote")); QTRY_VERIFY(!writer.channel.chatPending());
        QTRY_VERIFY(unread());
        QVERIFY(reader.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(control.channel.pairAddress("127.0.0.1:" + QString::number(reader.channel.port())));
        QTRY_COMPARE(reader.channel.controlRequests().size(), 1);
        QVERIFY(reader.channel.decideControl(control.channel.ownId(), true));
        QTRY_VERIFY(control.channel.controlConnected());
        QVERIFY(reader.channel.setRemotePermission(control.channel.ownId(), true));
        QTRY_VERIFY(control.channel.remoteAllowed());
        QVERIFY(control.channel.setRemoteMode(true));
        QTRY_COMPARE(control.channel.remoteView().value("chatHostId").toString(), host.channel.ownId());
        QTRY_VERIFY(!control.channel.remoteView().value("messages").toList().isEmpty());
        const auto visible = control.channel.remoteView().value("messages").toList().last().toMap().value("sequence").toLongLong();
        QVERIFY(!control.channel.markChatRead(reader.channel.ownId(), visible));
        QVERIFY(!control.channel.remoteAction("markChatRead", {{"lastVisibleSequence", 0.5}}));
        QVERIFY(control.channel.markChatRead(host.channel.ownId(), visible));
        QTRY_VERIFY(!unread());
        QVERIFY(control.channel.setRemoteMode(false));
        QVERIFY(reader.channel.sendChat("Own reply")); QTRY_VERIFY(!reader.channel.chatPending());
        QVERIFY(!unread());
        QVERIFY(writer.channel.sendChat("Expires unread")); QTRY_VERIFY(!writer.channel.chatPending());
        QTRY_VERIFY(unread());
        now += 8 * ChatHistory::lifetime;
        QTRY_VERIFY(!unread());
    }

    void chatSurvivesHostRestartAndReplaysToNewApprovedParticipants() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        const auto clock = [&now] { return now; };
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
        Device a(dir.filePath("a"), "Alice", TlsIdentity::create(), clock);
        Device b(dir.filePath("b"), "Bob", TlsIdentity::create(), clock);
        Device outsider(dir.filePath("outside"), "Outside", TlsIdentity::create(), clock);
        QSignalSpy notifications(&b.channel, &LocalChannel::chatNotification);
        QSignalSpy arriving(&outsider.channel, &LocalChannel::chatNotification);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost)); const auto port = host->channel.port();
        QVERIFY(host->channel.decide(a.channel.ownId(), true)); QVERIFY(host->channel.decide(b.channel.ownId(), true));
        QVERIFY(a.join(host->channel)); QVERIFY(b.join(host->channel)); QVERIFY(outsider.join(host->channel));
        QTRY_VERIFY(a.channel.chatReady() && b.channel.chatReady());
        QVERIFY(!host->channel.joined()); QVERIFY(!outsider.channel.sendChat("forbidden"));
        QVERIFY(a.channel.sendChat("**Hallo** https://example.org"));
        QTRY_COMPARE(memberMessages(b.channel).size(), 1); QTRY_VERIFY(!a.channel.chatPending());
        QCOMPARE(memberMessages(a.channel), memberMessages(b.channel));
        QCOMPARE(notifications.size(), 1);
        const auto first = memberMessages(a.channel).first().toMap();
        QCOMPARE(first.value("sender").toString(), a.channel.ownId()); QCOMPARE(first.value("name").toString(), QString("Alice"));
        QVERIFY(memberMessages(outsider.channel).isEmpty());
        host.reset(); QTRY_VERIFY(!a.channel.joined()); QTRY_VERIFY(!b.channel.joined());
        now += 10000;
        host = std::make_unique<Device>(dir.filePath("host"), "Host", identity, clock);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY(a.channel.chatReady() && b.channel.chatReady());
        QTRY_COMPARE(memberMessages(a.channel).size(), 1); QCOMPARE(memberMessages(a.channel).first().toMap(), first);
        QCOMPARE(notifications.size(), 1);
        QVERIFY(host->channel.decide(outsider.channel.ownId(), true));
        QVERIFY(outsider.join(host->channel)); QTRY_VERIFY(outsider.channel.chatReady());
        QTRY_COMPARE(memberMessages(outsider.channel), memberMessages(a.channel));
        QCOMPARE(arriving.size(), 0);
        QVERIFY(host->channel.decide(a.channel.ownId(), false)); QTRY_VERIFY(!a.channel.joined());
        QTRY_VERIFY(b.channel.chatReady()); QVERIFY(b.channel.sendChat("after revocation"));
        QTRY_COMPARE(memberMessages(outsider.channel).size(), 2); QTRY_VERIFY(!b.channel.chatPending());
        QCOMPARE(notifications.size(), 1);
        QCOMPARE(arriving.size(), 1);
        QVERIFY(memberMessages(a.channel).size() <= 1);
        now = first.value("expires").toLongLong();
        QTRY_COMPARE(memberMessages(b.channel).size(), 1);
        QCOMPARE(memberMessages(b.channel).first().toMap().value("text").toString(), QString("after revocation"));
        now += 10000;
        QTRY_VERIFY(memberMessages(b.channel).isEmpty()); QTRY_VERIFY(memberMessages(outsider.channel).isEmpty());
        QVERIFY(b.channel.leave()); QVERIFY(outsider.channel.leave()); host.reset();
        ChatHistory stored(dir.filePath("host.channel.chat"), identity, now);
        for (const auto value : stored.page().value("records").toArray()) {
            const auto record = value.toObject();
            QCOMPARE(record.value("event").toObject().value("kind").toString(), QString("left"));
            QCOMPARE(record.value("created").toInteger(), now);
        }
        stored.expire(now + ChatHistory::lifetime); QVERIFY(stored.page().value("records").toArray().isEmpty());
    }
    void pendingChatRetriesAfterDisconnectAndReleasesDraftAfterRevocation() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        auto host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        Device client(dir.filePath("client"), "Client");
        QVERIFY(host->channel.listen(QHostAddress::LocalHost)); const auto port = host->channel.port();
        QVERIFY(host->channel.decide(client.channel.ownId(), true)); QVERIFY(client.join(host->channel));
        QTRY_VERIFY(client.channel.chatReady());
        QSignalSpy sent(&client.channel, &LocalChannel::chatSent);
        QVERIFY(client.channel.sendChat("keep this draft"));
        host.reset(); QTRY_VERIFY(!client.channel.joined()); QVERIFY(client.channel.chatPending());
        host = std::make_unique<Device>(dir.filePath("host"), "Host", identity);
        QVERIFY(host->channel.listen(QHostAddress::LocalHost, port));
        QTRY_COMPARE(sent.size(), 1); QTRY_VERIFY(!client.channel.chatPending());
        QCOMPARE(memberMessages(client.channel).size(), 1);
        QVERIFY(client.channel.sendChat("revoked draft"));
        QVERIFY(host->channel.decide(client.channel.ownId(), false));
        QTRY_VERIFY(!client.channel.joined());
        QTRY_VERIFY(!client.channel.chatPending());
        QCOMPARE(sent.size(), 1);
    }
    void grantingRemotePermissionPreservesNegotiatedCapabilities() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target");
        const auto identity = TlsIdentity::create();
        QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0));
        QSslSocket socket;
        socket.setSslConfiguration(identity.configuration());
        connect(&socket, &QSslSocket::sslErrors, &socket,
            [&socket](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        QList<QJsonObject> replies;
        QByteArray input;
        connect(&socket, &QSslSocket::readyRead, &socket, [&] {
            input += socket.readAll();
            while (input.size() >= 4) {
                const auto size = qFromBigEndian<quint32>(input.constData());
                if (input.size() < 4 + size) return;
                replies.append(QJsonDocument::fromJson(input.mid(4, size)).object());
                input.remove(0, 4 + size);
            }
        });
        socket.connectToHostEncrypted("127.0.0.1", target.channel.port());
        QTRY_VERIFY(socket.isEncrypted());
        socket.write(wireFrame({{"type", "controlHello"}, {"version", 1}, {"name", "PTT only"},
            {"held", false}, {"revision", 1}, {"pairing", true}, {"capabilities", QJsonArray{"camera.v2"}}}));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(identity.id(), true));
        QTRY_VERIFY(std::any_of(replies.begin(), replies.end(), [](const auto& value) {
            return value.value("result") == "accepted";
        }));
        replies.clear();
        QVERIFY(target.channel.setRemotePermission(identity.id(), true));
        QTRY_VERIFY(!replies.isEmpty());
        QCOMPARE(replies.first().value("result").toString(), "accepted");
        QVERIFY(!replies.first().value("remoteAllowed").toBool());
        const auto further = wireFrame({{"type", "cameraOffer"}})
            + wireFrame({{"type", "pttState"}, {"held", true}, {"revision", 2}});
        socket.write(further);
        QTRY_VERIFY(target.session.pttHeld());
        QCOMPARE(socket.state(), QAbstractSocket::ConnectedState);
    }
    void remotePttNeedsSeparateApprovalAndCombinesControllers() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), a(dir.filePath("a"), "A"), b(dir.filePath("b"), "B");
        QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(target.session.setPushToTalk(true)); QVERIFY(target.session.setMuted(false));
        QVERIFY(target.channel.decide(a.channel.ownId(), true));
        QVERIFY(target.channel.setRequestsAllowed(false));
        const auto endpoint = "127.0.0.1:" + QString::number(target.channel.port());
        QVERIFY(a.channel.pairAddress(endpoint));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.requests().isEmpty()); QVERIFY(target.channel.controllers().isEmpty());
        QVERIFY(!a.channel.controlConnected()); QVERIFY(!target.session.transmissionAllowed());
        QSignalSpy requests(&target.channel, &LocalChannel::requestsChanged);
        QTest::qWait(6500);
        QCOMPARE(target.channel.controlRequests().size(), 1); QCOMPARE(requests.size(), 0);
        QVERIFY(target.channel.decideControl(a.channel.ownId(), true));
        QTRY_VERIFY(a.channel.controlConnected());
        QVERIFY(b.channel.pairAddress(endpoint));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(b.channel.ownId(), true));
        QTRY_VERIFY(b.channel.controlConnected());
        QCOMPARE(target.channel.controllers().size(), 2);
        QVERIFY(!target.channel.hosting()); QVERIFY(!a.channel.joined()); QVERIFY(!b.channel.joined());
        QVERIFY(a.session.setPushToTalk(true)); QVERIFY(a.session.setMuted(false));
        QVERIFY(a.session.setPttButtonHeld(true));
        QTRY_VERIFY(target.session.transmissionAllowed());
        QVERIFY(!a.session.transmissionAllowed());
        QVERIFY(b.session.setPttButtonHeld(true));
        QTRY_VERIFY(target.channel.controllers().at(1).toMap().value("held").toBool()
            && target.channel.controllers().at(0).toMap().value("held").toBool());
        QVERIFY(a.session.setPttButtonHeld(false));
        QTest::qWait(100); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(target.session.setPttButtonHeld(true));
        QVERIFY(b.session.setPttButtonHeld(false));
        QTest::qWait(100); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(target.session.setPttButtonHeld(false));
        QTRY_VERIFY(!target.session.transmissionAllowed());
        QVERIFY(a.session.setPttButtonHeld(true)); QTRY_VERIFY(target.session.transmissionAllowed());
        QVERIFY(target.session.setMuted(true)); QVERIFY(!target.session.transmissionAllowed());
        QVERIFY(target.session.setMuted(false)); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(target.session.setAudioTestActive(true)); QVERIFY(!target.session.transmissionAllowed());
        QVERIFY(target.session.setAudioTestActive(false)); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(target.channel.startHost()); QVERIFY(target.channel.stopHost());
        QVERIFY(a.channel.controlConnected()); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(target.channel.decideControl(a.channel.ownId(), false));
        QTRY_VERIFY(!a.channel.controlConnected()); QTRY_VERIFY(!target.session.transmissionAllowed());
        QCOMPARE(target.channel.controllers().size(), 1);
        QVERIFY(a.session.pttInputHeld());
    }

    void remoteChannelModeRequiresExplicitPermissionAndPersists() {
        QTemporaryDir dir;
        auto target = std::make_unique<Device>(dir.filePath("target"), "Target");
        Device controller(dir.filePath("controller"), "Controller");
        QVERIFY(target->channel.startService(QHostAddress::LocalHost, 0));
        const auto endpoint = "localhost:" + QString::number(target->channel.port());
        QVERIFY(controller.channel.pairAddress(endpoint));
        QTRY_COMPARE(target->channel.controlRequests().size(), 1);
        QVERIFY(target->channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(!controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QVERIFY(!controller.channel.remoteAction("chat", {{"text", "not yet allowed"}}));
        QVERIFY(target->channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QVERIFY(controller.channel.remoteMode());
        QVERIFY(!controller.channel.joined());
        QVERIFY(controller.session.setPttButtonHeld(true));
        QTRY_VERIFY(target->session.pttHeld());
        QVERIFY(!controller.channel.setRemoteMode(false));
        QVERIFY(controller.channel.remoteMode());
        QVERIFY(controller.session.setPttButtonHeld(false));
        QTRY_VERIFY(!target->session.pttHeld());
        QTRY_VERIFY(controller.channel.setRemoteMode(false));
        QCOMPARE(controller.channel.remoteView().size(), 0);
        target.reset();
        target = std::make_unique<Device>(dir.filePath("target"), "Target");
        QVERIFY(target->channel.startService(QHostAddress::LocalHost, 0));
        QCOMPARE(target->channel.controllers().size(), 1);
        QVERIFY(target->channel.controllers().first().toMap().value("remote").toBool());
    }

    void remoteViewUsesTargetJoinedChannelAndActionsAreAuthenticated() {
        QTemporaryDir dir;
        qint64 now = QDateTime::currentMSecsSinceEpoch();
        Device upstream(dir.filePath("upstream"), "Upstream", TlsIdentity::create(), [&] { return now; }), target(dir.filePath("target"), "Target"),
            controller(dir.filePath("controller"), "Controller");
        QVERIFY(upstream.channel.listen(QHostAddress::LocalHost));
        QVERIFY(upstream.channel.decide(target.channel.ownId(), true));
        QVERIFY(target.join(upstream.channel));
        QTRY_VERIFY(target.channel.chatReady());
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.join(target.channel)); QTRY_VERIFY(target.channel.chatReady());
        QVERIFY(target.join(upstream.channel)); QTRY_VERIFY(target.channel.chatReady());
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(target.channel.port())));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(target.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));

        const auto longText = QString(12000, QChar('x'));
        for (int i = 0; i < 30; ++i) {
            if (i % 10 == 0) now += 11000;
            QVERIFY(target.channel.sendChat(longText + QString::number(i)));
            QTRY_VERIFY(!target.channel.chatPending());
            QVERIFY2(target.channel.chatError().isEmpty(), qPrintable(target.channel.chatError()));
        }
        QTRY_VERIFY(controller.channel.remoteView().value("joined").toBool());
        QCOMPARE(controller.channel.remoteView().value("joinedHostId").toString(), upstream.channel.ownId());
        for (const auto& value : controller.channel.remoteView().value("channels").toList()) {
            const auto entry = value.toMap();
            QCOMPARE(entry.value("ownerName").toString(), entry.value("owned").toBool() ? QString("Target") : QString("Upstream"));
        }
        QTRY_VERIFY(controller.channel.remoteView().value("messages").toList().size() >= 30);
        QVERIFY(controller.channel.remoteView().value("messages").toList().size() * longText.size() > 300000);

        QVERIFY(target.channel.publishLevels({{target.channel.ownId(), 0.75}}));
        QTRY_COMPARE(controller.channel.remoteLevels().value(target.channel.ownId()).toDouble(), 0.75);
        QVERIFY(target.channel.publishLevels({})); QTRY_VERIFY(controller.channel.remoteLevels().isEmpty());
        QVERIFY(!target.channel.publishLevels({{target.channel.ownId(), 2.0}}));
        QImage pixels(300, 300, QImage::Format_ARGB32);
        quint32 random = 78416;
        for (int y = 0; y < pixels.height(); ++y) for (int x = 0; x < pixels.width(); ++x) {
            random = random * 1664525U + 1013904223U;
            pixels.setPixel(x, y, (random & 0xffffff) | 0x80000000U);
        }
        pixels.setText("Author", "Private test metadata");
        QByteArray original; QBuffer imageBuffer(&original); imageBuffer.open(QIODevice::WriteOnly); QVERIFY(pixels.save(&imageBuffer, "PNG"));
        now += 11000;
        QVERIFY(target.channel.sendChat("Remote image", original));
        QTRY_VERIFY(!target.channel.chatPending()); QVERIFY2(target.channel.chatError().isEmpty(), qPrintable(target.channel.chatError()));
        QTRY_COMPARE(controller.channel.remoteView().value("messages").toList(), target.channel.messages());
        const auto hash = memberMessages(target.channel).last().toMap().value("image").toMap().value("hash").toString();
        QVERIFY(controller.channel.requestImage(hash)); QVERIFY(controller.channel.requestImage(hash));
        QTRY_VERIFY(!controller.channel.imageSource(hash).isEmpty());
        QCOMPARE(controller.channel.imageSource(hash), target.channel.imageSource(hash));
        const auto png = QByteArray::fromBase64(controller.channel.imageSource(hash).mid(22).toLatin1());
        QVERIFY(png.size() > 65536); QVERIFY(!png.contains("Private test metadata"));
        QCOMPARE(QImage::fromData(png).pixelColor(10, 10).alpha(), 128);
        QVERIFY(!controller.channel.requestImage(QString(64, 'a')));

        now += 11000;
        QSignalSpy remoteSent(&controller.channel, &LocalChannel::remoteChatSent);
        QVERIFY(controller.channel.remoteAction("chat", {{"text", "sent as target"}}));
        QTRY_COMPARE(remoteSent.size(), 1);
        QCOMPARE(remoteSent.first().at(0).toString(), QString("sent as target"));
        QTRY_VERIFY(!memberMessages(target.channel).isEmpty()
            && memberMessages(target.channel).last().toMap().value("text").toString() == "sent as target");

        QCOMPARE(memberMessages(target.channel).last().toMap().value("sender").toString(), target.channel.ownId());
        QCOMPARE(memberMessages(target.channel).last().toMap().value("name").toString(), QString("Target"));
        QVERIFY(target.session.setMuted(false));
        QVERIFY(controller.channel.remoteAction("mute", {{"value", true}}));
        QTRY_VERIFY(target.session.muted());
        QVERIFY(controller.channel.remoteAction("deafen", {{"value", true}}));
        QTRY_VERIFY(target.session.deafened());
        QVERIFY(!controller.channel.remoteAction("ban", {{"id", upstream.channel.ownId()}}));
        QVERIFY(!controller.join(upstream.channel));
        QVERIFY(controller.channel.remoteAction("join", {{"hostId", target.channel.ownId()}}));
        QVERIFY(waitForVoiceJoin(target.channel, target.channel.ownId()));
        QTRY_VERIFY(target.channel.chatReady());
        QTRY_COMPARE(controller.channel.remoteView().value("joinedHostId").toString(), target.channel.ownId());
        QVERIFY(controller.channel.remoteAction("leave")); QTRY_VERIFY(!target.channel.joined());
        QVERIFY(target.channel.hosting());
        QTRY_VERIFY(!controller.channel.remoteView().value("joined").toBool());
        QVERIFY2(controller.channel.controlConnected(), qPrintable(controller.channel.controlStatus()));
        QCOMPARE(target.channel.office().value("host").toString(), target.channel.ownId());
        QVERIFY(controller.channel.office().isEmpty());
        QVERIFY(controller.channel.remoteAction("join", {{"hostId", upstream.channel.ownId()}}));
        QTRY_VERIFY(target.channel.chatReady());
        QTRY_COMPARE(controller.channel.remoteView().value("joinedHostId").toString(), upstream.channel.ownId());
        QTRY_VERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(upstream.channel.decide(controller.channel.ownId(), true));
        QVERIFY(controller.join(upstream.channel));
        QTRY_VERIFY(controller.channel.chatReady());
        QVERIFY(controller.channel.setRequestsAllowed(false));
        QTest::qWait(2200);
        QVERIFY(!controller.channel.controlConnected()); QVERIFY(controller.channel.joined());
        QVERIFY(controller.channel.setRemoteMode(true));
        QVERIFY(!controller.channel.joined());
        QTRY_VERIFY(controller.channel.controlConnected());
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QTRY_VERIFY(!controller.channel.remoteView().value("historyLoading").toBool() && !controller.channel.remoteView().value("messages").toList().isEmpty());
        QVERIFY(controller.channel.remoteView().value("messages").toList().size() <= 40);
        QVERIFY(controller.channel.remoteView().value("hasOlderMessages").toBool());
        QVERIFY(controller.channel.requestImage(hash));
        QVERIFY(controller.channel.remoteAction("mute", {{"value", false}}));
        QVERIFY(target.channel.setRemotePermission(controller.channel.ownId(), false));
        QTRY_VERIFY(!controller.channel.remoteAllowed());
        QVERIFY(target.session.muted());
        QVERIFY(!controller.channel.remoteAction("mute", {{"value", false}}));
        QVERIFY(!controller.channel.remoteAction("chat", {{"text", "after revocation"}}));
        QVERIFY(!controller.channel.remoteAction("leave"));
        QCOMPARE(target.channel.joinedHostId(), upstream.channel.ownId());
        QTRY_VERIFY(controller.channel.remoteView().isEmpty());
        QTest::qWait(100); QVERIFY(!controller.channel.controlConnected());
        QVERIFY(controller.channel.imageSource(hash).isEmpty());
        QVERIFY(!controller.channel.requestImage(hash));
        QVERIFY(controller.channel.remoteLevels().isEmpty());
    }

    void remoteViewValidatesHistoryAndLocalNotices_data() {
        QTest::addColumn<QJsonObject>("fields");
        QTest::addColumn<bool>("accepted");
        const QJsonObject notice{{"id", QUuid::createUuid().toString(QUuid::WithoutBraces)}, {"created", 1000},
            {"event", QJsonObject{{"kind", "left"}, {"member", QString(64, 'a')}, {"name", "Member"}}}};
        QTest::newRow("different-target-identity") << QJsonObject{{"ownId",QString(64,'f')}} << false;
        QTest::newRow("local-notice-after-disconnect") << QJsonObject{{"notices", QJsonArray{notice}}} << true;
        QTest::newRow("lifetime-overflow") << QJsonObject{{"chatLifetimeDays", QJsonValue(qint64(1) + (qint64(1) << 54))}} << false;
        ChannelGame activity;
        QVERIFY(activity.start(QString(64, 'a'), "Owner", 0, 1000));
        const auto game = activity.view(QString(64, 'a'));
        QTest::newRow("valid-game") << QJsonObject{{"games", QJsonArray{game}}, {"gameId", game.value("id")}, {"canStartGame", false}} << true;
        QTest::newRow("games-not-array") << QJsonObject{{"games", game}} << false;
        QTest::newRow("duplicate-game") << QJsonObject{{"games", QJsonArray{game, game}}} << false;
        QTest::newRow("invalid-game") << QJsonObject{{"games", QJsonArray{QJsonObject{{"phase", "choosing"}}}}} << false;
        auto brokenGame = game; brokenGame.insert("lastBattle", QJsonObject{{"number", 1}, {"from", 99}});
        QTest::newRow("incomplete-battle") << QJsonObject{{"games", QJsonArray{brokenGame}}} << false;
        QTest::newRow("game-permission-not-bool") << QJsonObject{{"canStartGame", "yes"}} << false;
        QTest::newRow("join-without-start") << QJsonObject{{"canStartGame",false},{"canJoinGame",true}} << true;
        QTest::newRow("join-permission-not-bool") << QJsonObject{{"canJoinGame","yes"}} << false;
        QTest::newRow("notice-not-array") << QJsonObject{{"notices", notice}} << false;
        QTest::newRow("duplicate-notice") << QJsonObject{{"notices", QJsonArray{notice, notice}}} << false;
        auto invalid = notice; invalid.insert("created", 1.5);
        QTest::newRow("fractional-timestamp") << QJsonObject{{"notices", QJsonArray{invalid}}} << false;
        invalid = notice; invalid.insert("event", QJsonObject{{"kind", "announcement"}, {"member", QString(64, 'a')}, {"name", "Member"}});
        QTest::newRow("unsupported-notice-kind") << QJsonObject{{"notices", QJsonArray{invalid}}} << false;
        QJsonArray many; for (int i = 0; i < 161; ++i) { auto item = notice; item.insert("id", QUuid::createUuid().toString(QUuid::WithoutBraces)); many.append(item); }
        QTest::newRow("too-many-notices") << QJsonObject{{"notices", many}} << false;
    }

    void remoteViewValidatesHistoryAndLocalNotices() {
        QFETCH(QJsonObject, fields);
        QFETCH(bool, accepted);
        QTemporaryDir dir;
        Device controller(dir.filePath("controller"), "Controller");
        const auto targetIdentity = TlsIdentity::create();
        auto configuration = targetIdentity.configuration();
        configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
        QSslServer server;
        server.setSslConfiguration(configuration);
        QVERIFY(server.listen(QHostAddress::LocalHost));

        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(server.serverPort())));
        QTRY_VERIFY(server.hasPendingConnections());
        auto* identitySocket = qobject_cast<QSslSocket*>(server.nextPendingConnection());
        QVERIFY(identitySocket);
        QTRY_VERIFY(identitySocket->bytesAvailable() > 4);
        identitySocket->readAll();
        identitySocket->write(wireFrame({{"type", "identity"}, {"version", 1}, {"name", "Target"},
            {"channel", "Target channel"}, {"hosting", true}}));

        QTRY_VERIFY(server.hasPendingConnections());
        auto* control = qobject_cast<QSslSocket*>(server.nextPendingConnection());
        QVERIFY(control);
        QTRY_VERIFY(control->bytesAvailable() > 4);
        control->readAll();
        control->write(wireFrame({{"type", "control"}, {"result", "accepted"}, {"remoteAllowed", true},
            {"capabilities", QJsonArray{"remote-control"}}}));
        QTRY_VERIFY(controller.channel.controlConnected());

        QJsonObject snapshot{
            {"ownId", targetIdentity.id()}, {"name", "Target"}, {"avatar", "mossling"},
            {"channels", QJsonArray{}}, {"participants", QJsonArray{}}, {"chatMembers", QJsonArray{}},
            {"messages", QJsonArray{}}, {"joined", false}, {"chatReady", false}, {"chatPending", false},
            {"historyLoading", false}, {"hasOlderMessages", false}, {"hasNewerMessages", false},
            {"muted", false}, {"deafened", false}, {"available", true}, {"pushToTalk", false},
            {"joinedHostId", ""}, {"chatHostId", ""},
            {"chatLifetimeDays", 1}
        };
        for (auto it = fields.constBegin(); it != fields.constEnd(); ++it) snapshot.insert(it.key(), it.value());
        if (fields.contains("games") && !fields.contains("gameId")) snapshot.insert("gameId", "");
        const auto bytes = QJsonDocument(snapshot).toJson(QJsonDocument::Compact);
        const auto id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        control->write(wireFrame({{"type", "remoteViewStart"}, {"id", id}, {"size", bytes.size()}})
            + wireFrame({{"type", "remoteViewChunk"}, {"id", id}, {"offset", 0},
                {"data", QString::fromLatin1(bytes.toBase64())}})
            + wireFrame({{"type", "remoteViewEnd"}, {"id", id}}));

        if (accepted) {
            QTRY_COMPARE(controller.channel.remoteView().value("notices").toList(), fields.value("notices").toArray().toVariantList());
            QVERIFY(controller.channel.controlConnected());
        } else {
            QTRY_VERIFY(!controller.channel.controlConnected());
            QVERIFY(controller.channel.remoteView().isEmpty());
        }
    }

    void savedPrivateLifetimeRejectsOverflowBeforeMultiplication() {
        QTemporaryDir dir;
        const auto path = dir.filePath("channel.json");
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        const QJsonObject settings{
            {"version", 1}, {"approved", QJsonArray{}}, {"attempts", QJsonObject{}},
            {"requestsAllowed", true}, {"security", QJsonObject{
                {"verifier", ""}, {"saved", QJsonObject{}},
                {"privateLifetimeDays", QJsonValue(qint64(1) + (qint64(1) << 54))}
            }}
        };
        QVERIFY(file.write(QJsonDocument(settings).toJson()) > 0);
        file.close();

        VoiceSession session;
        bool rejected = false;
        try {
            LocalChannel channel(session, path, TlsIdentity::create());
        } catch (const std::runtime_error&) {
            rejected = true;
        }
        QVERIFY(rejected);
    }

    void preapprovedConnectedParticipantGetsRemotePermissionOnlyAndModePersists() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.channel.decide(controller.channel.ownId(), true));
        QVERIFY(controller.join(target.channel));
        QTRY_VERIFY(controller.channel.chatReady());
        QVERIFY(target.channel.setRemotePermission(controller.channel.ownId(), true));
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(target.channel.port())));
        QTRY_VERIFY(controller.channel.controlConnected());
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(!controller.channel.joined());
        QVERIFY(controller.channel.setRemoteMode(true));
        QVERIFY(!controller.channel.remoteAction("admin", {}));
        QTRY_VERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(!controller.channel.remoteMode());
    }

    void remoteModeDoesNotCreatePhantomMembershipAndPresenceSurvivesControlledClock() {
        QTemporaryDir dir;
        qint64 now = 1700000000000;
        Device target(dir.filePath("target"), "Target", TlsIdentity::create(), [&] { return now; });
        Device controller(dir.filePath("controller"), "Controller");
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.channel.decide(controller.channel.ownId(), true));
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(target.channel.port())));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(target.channel.setRemotePermission(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.remoteAllowed());
        QVERIFY(controller.channel.setRemoteMode(true));
        QVERIFY(!target.channel.joined());
        QVERIFY(target.channel.hosting());
        QTRY_VERIFY(!controller.channel.remoteView().isEmpty());
        QVERIFY(!controller.channel.remoteView().value("joined").toBool());
        QVERIFY(!controller.join(target.channel));
        QTRY_VERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(controller.joinAndWait(target.channel));
        QSignalSpy events(&controller.channel, &LocalChannel::channelEvent);
        QVERIFY(controller.session.setAvatar("mechanic"));
        QVERIFY(controller.session.setDeafened(true));
        QTRY_VERIFY(participant(controller.channel, controller.channel.ownId()).value("avatar").toString() == "mechanic");
        QTRY_VERIFY(participant(controller.channel, controller.channel.ownId()).value("deafened").toBool());
        now += 3600000;
        QTRY_VERIFY(participant(controller.channel, controller.channel.ownId()).value("sleeping").toBool());
        QVERIFY(controller.session.setMuted(false));
        squad::VoiceMixer encoder;
        std::array<float, 960> samples;
        for (size_t i = 0; i < samples.size(); ++i) samples[i] = float(0.1 * std::sin(2 * std::numbers::pi * 220 * i / 48000));
        const auto packet = encoder.encode(samples, 48000).first();
        QVERIFY(controller.channel.sendAudio(packet));
        QTRY_VERIFY(!participant(controller.channel, controller.channel.ownId()).value("sleeping").toBool());
        QVERIFY(target.channel.kick(controller.channel.ownId()));
        QTRY_VERIFY(events.count() > 0);
        QCOMPARE(events.last().first().toString(), QString("kick"));
    }
    void remotePttPersistsHeldStateAndNewOfflineReleaseWinsAfterReconnect() {
        QTemporaryDir dir;
        const auto targetIdentity = TlsIdentity::create(), controllerIdentity = TlsIdentity::create();
        auto target = std::make_unique<Device>(dir.filePath("target"), "Target", targetIdentity);
        auto controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", controllerIdentity);
        QVERIFY(target->channel.startService(QHostAddress::LocalHost, 0));
        const auto port = target->channel.port();
        QVERIFY(target->session.setPushToTalk(true)); QVERIFY(target->session.setMuted(false));
        QVERIFY(controller->channel.pairAddress("127.0.0.1:" + QString::number(port)));
        QTRY_COMPARE(target->channel.controlRequests().size(), 1);
        QCOMPARE(controller->channel.controlTargetName(), target->channel.channelName());
        QVERIFY(target->channel.decideControl(controller->channel.ownId(), true));
        QTRY_VERIFY(controller->channel.controlConnected());
        QCOMPARE(controller->channel.controlTargetName(), QString("Target"));
        QVERIFY(controller->session.setPttButtonHeld(true)); QTRY_VERIFY(target->session.transmissionAllowed());
        controller.reset();
        QVERIFY(target->session.transmissionAllowed());
        controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", controllerIdentity);
        QVERIFY(controller->session.pttInputHeld()); QTRY_VERIFY(controller->channel.controlConnected());
        QVERIFY(target->session.transmissionAllowed()); QVERIFY(target->channel.controlRequests().isEmpty());
        target.reset();
        QTRY_VERIFY(!controller->channel.controlConnected());
        QVERIFY(controller->session.setPttButtonHeld(false));
        QVERIFY(!controller->channel.clearControlTarget());
        Device other(dir.filePath("other"), "Other");
        QVERIFY(other.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(controller->channel.pairAddress("127.0.0.1:" + QString::number(other.channel.port())));
        QTRY_VERIFY(controller->channel.controlStatus().contains("target"));
        QCOMPARE(controller->channel.controlTargetName(), QString("Target"));
        QVERIFY(other.channel.controlRequests().isEmpty());
        target = std::make_unique<Device>(dir.filePath("target"), "Target", targetIdentity);
        QVERIFY(target->session.transmissionAllowed());
        QVERIFY(target->channel.startService(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(controller->channel.controlConnected(), 6000);
        QTRY_VERIFY(!target->session.transmissionAllowed());
        QVERIFY(target->channel.controlRequests().isEmpty());
        QTRY_VERIFY(controller->channel.clearControlTarget());
        QVERIFY(controller->channel.controlTargetName().isEmpty());
        QVERIFY(controller->session.setPushToTalk(true)); QVERIFY(controller->session.setMuted(false));
        QVERIFY(controller->session.setPttButtonHeld(true));
        QVERIFY(controller->session.transmissionAllowed()); QVERIFY(!target->session.transmissionAllowed());
    }
    void audioReadinessPresenceDoesNotChangeStoredMuteIntent() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), source(dir.filePath("source"), "Source"), observer(dir.filePath("observer"), "Observer");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(source.channel.ownId(), true));
        QVERIFY(host.channel.decide(observer.channel.ownId(), true));
        QVERIFY(source.join(host.channel));
        QVERIFY(observer.join(host.channel));
        QTRY_VERIFY(!participant(observer.channel, source.channel.ownId()).isEmpty());
        QVERIFY(source.session.setMuted(false));
        QVERIFY(source.session.setAudioReadiness(false, true));
        QTRY_VERIFY(participant(observer.channel, source.channel.ownId()).value("muted").toBool());
        QVERIFY(!source.session.muted());
        QVERIFY(source.session.setAudioReadiness(true, false));
        QTRY_VERIFY(participant(observer.channel, source.channel.ownId()).value("deafened").toBool());
        QVERIFY(!source.session.deafened());
    }
    void remotePttControlsVoiceInTheTargetsCurrentChannelOnly() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), target(dir.filePath("target"), "Microphone"),
            controller(dir.filePath("controller"), "Keyboard"), receiver(dir.filePath("receiver"), "Listener");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(host.channel.decide(target.channel.ownId(), true));
        QVERIFY(host.channel.decide(receiver.channel.ownId(), true));
        QVERIFY(target.join(host.channel)); QVERIFY(receiver.join(host.channel));
        QTRY_COMPARE(receiver.channel.participants().size(), 2);
        QVERIFY(target.session.setPushToTalk(true)); QVERIFY(target.session.setMuted(false));
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(target.channel.port())));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        squad::VoiceMixer encoder, decoder;
        std::array<float, 960> signal;
        for (size_t i = 0; i < signal.size(); ++i) signal[i] = float(0.2 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
        const auto packet = encoder.encode(signal, 48000).first();
        QSignalSpy heard(&receiver.channel, &LocalChannel::audioReceived), controlAudio(&controller.channel, &LocalChannel::audioReceived);
        QVERIFY(!target.channel.sendAudio(packet));
        QVERIFY(controller.session.setPttKeyHeld(true));
        QVERIFY(controller.session.pttInputHeld());
        QVERIFY(!controller.session.transmissionAllowed());
        QVERIFY(waitForEvents(&target.session, &VoiceSession::presenceChanged,
            [&] { return target.session.transmissionAllowed(); }));
        QTRY_VERIFY(!participant(receiver.channel, target.channel.ownId()).value("muted").toBool());
        QVERIFY(target.channel.sendAudio(packet)); QTRY_COMPARE(heard.size(), 1);
        QVERIFY(decoder.receive(target.channel.ownId(), heard.first().at(1).toByteArray(), 0));
        const auto decoded = decoder.render(48000, 0);
        QVERIFY(std::any_of(decoded.begin(), decoded.end(), [](auto sample) { return std::abs(sample) > 0.01; }));
        QVERIFY(!controller.channel.joined()); QVERIFY(!target.channel.hosting()); QCOMPARE(controlAudio.size(), 0);
        QVERIFY(target.session.setAudioTestActive(true)); QVERIFY(!target.channel.sendAudio(packet));
        QVERIFY(target.session.setAudioTestActive(false));
        QTRY_VERIFY(participant(receiver.channel, target.channel.ownId()).value("available").toBool());
        QVERIFY(target.channel.sendAudio(packet)); QTRY_COMPARE(heard.size(), 2);
        QVERIFY(controller.session.setPttKeyHeld(false)); QTRY_VERIFY(!target.session.transmissionAllowed());
        QVERIFY(!target.channel.sendAudio(packet)); QCOMPARE(heard.size(), 2);
    }
    void remotePttRejectsRolledBackStateAndRevocationSurvivesRestart_data() {
        QTest::addColumn<bool>("conflictingEqualRevision");
        QTest::newRow("older-revision") << false;
        QTest::newRow("same-revision-different-state") << true;
    }
    void remotePttRejectsRolledBackStateAndRevocationSurvivesRestart() {
        QFETCH(bool, conflictingEqualRevision);
        QTemporaryDir dir;
        qint64 now = 1000000;
        Device target(dir.filePath("target"), "Target", TlsIdentity::create(), [&] { return now; });
        const auto identity = TlsIdentity::create();
        auto controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", identity);
        QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(target.session.setPushToTalk(true)); QVERIFY(target.session.setMuted(false));
        const auto endpoint = "127.0.0.1:" + QString::number(target.channel.port());
        QVERIFY(controller->channel.pairAddress(endpoint)); QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(identity.id(), true)); QTRY_VERIFY(controller->channel.controlConnected());
        QFile settings(dir.filePath("controller.session")); QVERIFY(settings.open(QIODevice::ReadOnly));
        auto oldSettings = settings.readAll(); settings.close();
        QVERIFY(controller->session.setPttButtonHeld(true)); QTRY_VERIFY(target.session.transmissionAllowed());
        QVERIFY(controller->session.setPttButtonHeld(false)); QTRY_VERIFY(!target.session.transmissionAllowed());
        controller.reset();
        if (conflictingEqualRevision) {
            auto object = QJsonDocument::fromJson(oldSettings).object();
            object.insert("pttRevision", 2); object.insert("pttButtonHeld", true);
            oldSettings = QJsonDocument(object).toJson();
        }
        QVERIFY(settings.open(QIODevice::WriteOnly)); QCOMPARE(settings.write(oldSettings), oldSettings.size()); settings.close();
        controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", identity);
        QTRY_VERIFY(controller->channel.controlStatus().contains("stale"));
        QVERIFY(!target.session.transmissionAllowed()); QVERIFY(target.channel.controlRequests().isEmpty());
        now += 60001;
        QVERIFY(controller->session.releasePttInput());
        QVERIFY(controller->channel.pairAddress(endpoint)); QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(identity.id(), true)); QTRY_VERIFY(controller->channel.controlConnected());
        QVERIFY(controller->session.setPttButtonHeld(true)); QTRY_VERIFY(target.session.transmissionAllowed());
        QVERIFY(target.channel.decideControl(identity.id(), false));
        QTRY_VERIFY(controller->channel.controlStatus().contains("removed"));
        QVERIFY(!target.session.transmissionAllowed());
        controller.reset();
        controller = std::make_unique<Device>(dir.filePath("controller"), "Controller", identity);
        QVERIFY(controller->session.pttInputHeld()); QVERIFY(!controller->channel.clearControlTarget());
        QVERIFY(controller->session.releasePttInput()); QVERIFY(controller->channel.clearControlTarget());
        QVERIFY(target.channel.controllers().isEmpty()); QVERIFY(!target.session.transmissionAllowed());
    }
    void remotePttReconnectRejectsAChangedTargetIdentity() {
        QTemporaryDir dir;
        auto target = std::make_unique<Device>(dir.filePath("target"), "Target");
        Device controller(dir.filePath("controller"), "Controller");
        QVERIFY(target->channel.startService(QHostAddress::LocalHost, 0));
        const auto port = target->channel.port();
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(port)));
        QTRY_COMPARE(target->channel.controlRequests().size(), 1);
        QVERIFY(target->channel.decideControl(controller.channel.ownId(), true));
        QTRY_VERIFY(controller.channel.controlConnected());
        target.reset(); QTRY_VERIFY(!controller.channel.controlConnected());
        Device replacement(dir.filePath("replacement"), "Target");
        QVERIFY(replacement.channel.startService(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(controller.channel.controlStatus().contains("different device identity"), 6000);
        QVERIFY(!controller.channel.controlConnected());
        QVERIFY(replacement.channel.controllers().isEmpty()); QVERIFY(replacement.channel.controlRequests().isEmpty());
        QVERIFY(!controller.channel.clearControlTarget());
    }
    void remotePttFailedPersistenceCannotApproveOrRevoke() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), controller(dir.filePath("controller"), "Controller");
        QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(target.session.setPushToTalk(true)); QVERIFY(target.session.setMuted(false));
        QVERIFY(controller.channel.pairAddress("127.0.0.1:" + QString::number(target.channel.port())));
        QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        const auto path = dir.filePath("target.channel"), backup = path + ".backup";
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(!target.channel.decideControl(controller.channel.ownId(), true));
        QVERIFY(target.channel.controllers().isEmpty()); QVERIFY(!controller.channel.controlConnected());
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), true)); QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(controller.session.setPttButtonHeld(true)); QTRY_VERIFY(target.session.transmissionAllowed());
        QVERIFY(QFile::rename(path, backup)); QVERIFY(QDir().mkdir(path));
        QVERIFY(!target.channel.decideControl(controller.channel.ownId(), false));
        QVERIFY(!target.channel.setRemotePermission(controller.channel.ownId(), true));
        QVERIFY(!controller.channel.remoteAllowed());
        QCOMPARE(target.channel.controllers().size(), 1); QVERIFY(target.session.transmissionAllowed());
        QVERIFY(QDir().rmdir(path)); QVERIFY(QFile::rename(backup, path));
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), false));
        QTRY_VERIFY(!controller.channel.controlConnected()); QVERIFY(!target.session.transmissionAllowed());
    }
    void remotePttRejectionBackoffAndChannelRightsAreIndependent() {
        QTemporaryDir dir;
        qint64 now = 1000000;
        Device target(dir.filePath("target"), "Target", TlsIdentity::create(), [&] { return now; });
        Device controller(dir.filePath("controller"), "Controller");
        QVERIFY(target.channel.listen(QHostAddress::LocalHost));
        QVERIFY(target.channel.setRequestsAllowed(false));
        const auto endpoint = "127.0.0.1:" + QString::number(target.channel.port());
        QVERIFY(controller.channel.pairAddress(endpoint)); QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), false));
        QTRY_VERIFY(controller.channel.controlStatus().contains("rejected"));
        QTRY_VERIFY(target.channel.controlRequests().isEmpty());
        QSignalSpy requests(&target.channel, &LocalChannel::requestsChanged);
        QVERIFY(controller.channel.pairAddress(endpoint));
        QTRY_VERIFY(controller.channel.controlStatus().contains("60 seconds"));
        QCOMPARE(requests.size(), 0); QVERIFY(target.channel.controlRequests().isEmpty());
        now += 60001;
        QVERIFY(controller.channel.pairAddress(endpoint)); QTRY_COMPARE(target.channel.controlRequests().size(), 1);
        QVERIFY(target.channel.decideControl(controller.channel.ownId(), true)); QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(!controller.join(target.channel));
        QTRY_VERIFY(controller.channel.setRemoteMode(false));
        QVERIFY(controller.join(target.channel)); QTRY_VERIFY(controller.channel.status().contains("rejected"));
        QVERIFY(!controller.channel.joined()); QVERIFY(!controller.channel.controlConnected());
        QVERIFY(target.channel.decide(controller.channel.ownId(), true));
        QVERIFY(controller.joinAndWait(target.channel));
        QVERIFY(!controller.channel.controlConnected()); QTRY_COMPARE(controller.channel.participants().size(), 1);
        QVERIFY(target.channel.decide(controller.channel.ownId(), false));
        QTRY_VERIFY(!controller.channel.joined());
        QVERIFY(controller.channel.setRemoteMode(true)); QTRY_VERIFY(controller.channel.controlConnected());
        QVERIFY(target.channel.controlRequests().isEmpty());
    }
    void directPreapprovalReachesClientsWithoutAChannelAndSurvivesRestart() {
        QTemporaryDir dir;
        Device client(dir.filePath("client"), "Client"), stranger(dir.filePath("stranger"), "Client");
        QVERIFY(client.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(!client.channel.hosting());
        QVERIFY(client.channel.hosts().isEmpty());
        const auto identity = TlsIdentity::create();
        {
            Device host(dir.filePath("host"), "Host", identity);
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            QVERIFY(host.channel.setRequestsAllowed(false));
            QVERIFY(host.channel.approveAddress("127.0.0.1:" + QString::number(client.channel.port())));
            QVERIFY(!host.channel.approveAddress("127.0.0.1:1"));
            QTRY_VERIFY(!host.channel.directBusy());
            QVERIFY2(host.channel.status().contains("permitted"), qPrintable(host.channel.status()));
            QVERIFY(host.channel.requests().isEmpty()); QVERIFY(client.channel.requests().isEmpty());
        }
        Device host(dir.filePath("host"), "Host", identity);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        const auto endpoint = "127.0.0.1:" + QString::number(host.channel.port());
        QVERIFY(client.channel.joinAddress(endpoint));
        QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
        QVERIFY(!client.channel.hosting());
        QCOMPARE(client.channel.joinedHostId(), host.channel.ownId());
        QVERIFY(host.channel.requests().isEmpty());
        QVERIFY(stranger.channel.joinAddress(endpoint));
        QTRY_VERIFY(stranger.channel.status().contains("rejected"));
        QVERIFY(!stranger.channel.joined());
        QVERIFY(client.channel.startHost());
        QVERIFY(client.channel.joined()); QVERIFY(client.channel.hosting());
        QVERIFY(client.channel.stopHost());
        QVERIFY(client.channel.port() > 0); QVERIFY(client.channel.joined());
    }
    void directJoinUsesDefaultPortAndTheSameAdmissionRules() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, LocalChannel::defaultPort));
        QVERIFY(client.channel.joinAddress(" 127.0.0.1 "));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        QCOMPARE(host.channel.requests().first().toMap().value("id").toString(), client.channel.ownId());
        QVERIFY(!client.channel.joined());
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
        QVERIFY(host.channel.stopHost());
        QTRY_VERIFY(!client.channel.joined());
        QVERIFY(host.channel.startHost());
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 5000);
        QVERIFY(client.channel.leave());
        QVERIFY(!client.channel.joined());
    }
    void directAddressAcceptsLocalhostHostnameAndRejectsMalformedName() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, 0));
        QVERIFY(client.channel.joinAddress("LOCALHOST.:" + QString::number(host.channel.port())));
        QTRY_COMPARE(host.channel.requests().size(), 1);
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
        const auto port = host.channel.port();
        QVERIFY(host.channel.stopHost());
        QTRY_VERIFY(!client.channel.joined());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 5000);
        QVERIFY(!client.channel.joinAddress("not a valid hostname:1234"));
        QVERIFY(!client.channel.joinAddress("999.999.999.999:1234"));
    }
    void directIpv6AndClosedChannelDoNotCreatePhantomMembership() {
        QTemporaryDir dir;
        Device target(dir.filePath("target"), "Target"), client(dir.filePath("client"), "Client");
        QVERIFY(target.channel.startService(QHostAddress::LocalHostIPv6, 0));
        const auto endpoint = "[::1]:" + QString::number(target.channel.port());
        QVERIFY(client.channel.joinAddress(endpoint));
        QTRY_VERIFY(!client.channel.directBusy());
        QVERIFY2(client.channel.status().contains("has not opened a room"), qPrintable(client.channel.status()));
        QVERIFY(!client.channel.joined()); QVERIFY(target.channel.requests().isEmpty());
        QVERIFY(target.channel.startHost());
        QVERIFY(target.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.joinAddress(endpoint));
        QVERIFY2(waitForVoiceJoin(client.channel, target.channel.ownId()), qPrintable(client.channel.status()));
        QCOMPARE(client.channel.joinedHostId(), target.channel.ownId());
    }
    void directAddressPinRejectsReplacementAfterRestart() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        quint16 port = 0;
        {
            Device target(dir.filePath("target"), "Target"), owner(dir.filePath("owner"), "Owner", identity);
            QVERIFY(target.channel.startService(QHostAddress::LocalHost, 0)); port = target.channel.port();
            QVERIFY(owner.channel.approveAddress("127.0.0.1:" + QString::number(port)));
            QTRY_VERIFY(!owner.channel.directBusy());
            QVERIFY(owner.channel.status().contains("permitted"));
        }
        Device replacement(dir.filePath("replacement"), "Target"), owner(dir.filePath("owner"), "Owner", identity);
        QVERIFY(replacement.channel.startService(QHostAddress::LocalHost, port));
        QVERIFY(owner.channel.approveAddress("127.0.0.1:" + QString::number(port)));
        QTRY_VERIFY(!owner.channel.directBusy());
        QVERIFY2(owner.channel.status().contains("device identity"), qPrintable(owner.channel.status()));
        QVERIFY(owner.channel.listen(QHostAddress::LocalHost));
        QVERIFY(owner.channel.setRequestsAllowed(false));
        QVERIFY(replacement.join(owner.channel));
        QTRY_VERIFY(replacement.channel.status().contains("rejected"));
        QVERIFY(owner.channel.requests().isEmpty());
    }
    void directInvalidInputFailureAndCancellationLeaveNoApproval() {
        QTemporaryDir dir;
        Device device(dir.filePath("device"), "Device"), client(dir.filePath("client"), "Client");
        for (const auto& text : {"", "example..org", "127.0.0.1:", "127.0.0.1:0", "127.0.0.1:65536", "127.0.0.1:+80",
                "[::1", "[::1]x", "[127.0.0.1]:42", "0.0.0.0", "::", "255.255.255.255", "239.1.1.1", "https://127.0.0.1"}) {
            QVERIFY2(!device.channel.approveAddress(QString::fromLatin1(text)), text);
            QVERIFY(!device.channel.directBusy());
        }
        QTcpServer unused;
        QVERIFY(unused.listen(QHostAddress::LocalHost, 0)); const auto port = unused.serverPort(); unused.close();
        QVERIFY(device.channel.approveAddress("127.0.0.1:" + QString::number(port)));
        QTRY_VERIFY(!device.channel.directBusy());
        QVERIFY(device.channel.status().contains("failed"));
        QVERIFY(client.channel.startService(QHostAddress::LocalHost, 0));
        QVERIFY(device.channel.approveAddress("127.0.0.1:" + QString::number(client.channel.port())));
        QVERIFY(device.channel.leave()); QVERIFY(!device.channel.directBusy());
        QVERIFY(device.channel.listen(QHostAddress::LocalHost));
        QVERIFY(device.channel.setRequestsAllowed(false));
        QVERIFY(client.join(device.channel));
        QTRY_VERIFY(client.channel.status().contains("rejected"));
    }
    void directTimeoutAndFailedPersistenceDoNotApprove() {
        QTemporaryDir dir;
        Device client(dir.filePath("client"), "Client");
        QVERIFY(client.channel.startService(QHostAddress::LocalHost, 0));
        VoiceSession session(dir.filePath("owner.session"));
        LocalChannel owner(session, dir.filePath("missing/owner.channel"), TlsIdentity::create());
        QVERIFY(owner.approveAddress("127.0.0.1:" + QString::number(client.channel.port())));
        QTRY_VERIFY(!owner.directBusy());
        QVERIFY2(owner.status().contains("could not be saved"), qPrintable(owner.status()));
        QVERIFY(QDir().mkdir(dir.filePath("missing")));
        QVERIFY(owner.listen(QHostAddress::LocalHost));
        QVERIFY(owner.setRequestsAllowed(false));
        QVERIFY(client.join(owner));
        QTRY_VERIFY(client.channel.status().contains("rejected"));
        QVERIFY(owner.requests().isEmpty());
        QTcpServer silent;
        QVERIFY(silent.listen(QHostAddress::LocalHost, 0));
        QVERIFY(owner.approveAddress("127.0.0.1:" + QString::number(silent.serverPort())));
        QTRY_VERIFY_WITH_TIMEOUT(!owner.directBusy(), 6500);
        QVERIFY2(owner.status().contains("not reachable in time"), qPrintable(owner.status()));
        QVERIFY(owner.requests().isEmpty());
    }
    void localHistoryFailureUsesSelectedLanguage_data() {
        QTest::addColumn<QString>("language");
        VoiceSession available;
        for (const auto& entry : available.languages()) {
            const auto language = entry.toMap().value("code").toString();
            QTest::newRow(qPrintable(language)) << language;
        }
    }
    void localHistoryFailureUsesSelectedLanguage() {
        QFETCH(QString, language);
        QTranslator catalog;
        if (language != "en") {
            QVERIFY(catalog.load(":/i18n/squadspeak_" + language + ".qm"));
            QVERIFY(QCoreApplication::installTranslator(&catalog));
        }
        const auto remove = qScopeGuard([&] { QCoreApplication::removeTranslator(&catalog); });
        QTemporaryDir directory;
        const auto path = directory.filePath("host");
        const auto identity = TlsIdentity::create();
        Device host(path, "Host", identity);
        QFile history(path + ".channel.chat");
        QVERIFY(history.open(QIODevice::WriteOnly));
        const auto context = "SquadSpeak/chat-store/v1/" + host.channel.ownId().toUtf8();
        const auto encrypted = TlsIdentity::seal("{}", identity.deriveKey(context, "history encryption"), context);
        QCOMPARE(history.write(encrypted), encrypted.size()); history.close();
        QVERIFY(!host.channel.listen(QHostAddress::LocalHost));
        const auto expected = LocalChannel::tr("Invalid chat history.");
        if (language != "en") QVERIFY(expected != "Invalid chat history.");
        QCOMPARE(host.channel.status(), expected);
        QVERIFY(!host.channel.hosting());
        QVERIFY(history.remove());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.hosting());
        QVERIFY(host.channel.sendSystemMessage("Recovered"));
    }
    void identityFailuresUseSelectedLanguage_data() {
        QTest::addColumn<QString>("language");
        QTest::addColumn<QString>("scenario");
        QTest::addColumn<QString>("message");
        const std::array cases{
            std::pair{"large-key", "Invalid device identity size."},
            std::pair{"invalid-key", "The stored device identity is invalid or expired."},
            std::pair{"seal", "Encryption failed."},
            std::pair{"open", "Invalid encrypted data."},
            std::pair{"tampered", "Data was modified or belongs to another device identity."},
            std::pair{"password", "Invalid password size."},
#ifdef Q_OS_WIN
            std::pair{"file", "Identity files require Linux or macOS. Use the Windows credential store."}
#else
            std::pair{"path", "Invalid identity file path."},
            std::pair{"parent", "Identity file needs an existing private parent directory."},
            std::pair{"missing", "The original identity file is missing. Restore it or use a new server storage prefix."},
            std::pair{"permissions", "Identity storage must belong to this account: file mode 0600 or 0400, parent not writable by others."},
            std::pair{"empty-file", "Invalid device identity size."},
            std::pair{"link", "Identity file could not be opened; symbolic links are not allowed."}
#endif
        };
        VoiceSession available;
        for (const auto& entry : available.languages()) {
            const auto language = entry.toMap().value("code").toString();
            for (const auto& [scenario, message] : cases)
                QTest::newRow(qPrintable(language + '/' + scenario)) << language << QString(scenario) << QString(message);
        }
    }
    void identityFailuresUseSelectedLanguage() {
        QFETCH(QString, language); QFETCH(QString, scenario); QFETCH(QString, message);
        QTemporaryDir directory;
        VoiceSession profile(directory.filePath("profile"));
        QTranslator catalog;
        if (language != "en") {
            QVERIFY(catalog.load(":/i18n/squadspeak_" + language + ".qm"));
            QVERIFY(QCoreApplication::installTranslator(&catalog));
        }
        const auto remove = qScopeGuard([&] { QCoreApplication::removeTranslator(&catalog); });
        const auto expected = QCoreApplication::translate("TlsIdentity", message.toUtf8().constData());
        if (language != "en") QVERIFY(expected != message);
        const auto key = TlsIdentity::newKey();
        const auto path = directory.filePath("identity");
        if (scenario == "permissions" || scenario == "empty-file" || scenario == "link") {
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            if (scenario != "empty-file") QCOMPARE(file.write("invalid"), 7);
            QVERIFY(file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner
                | (scenario == "permissions" ? QFileDevice::ReadGroup : QFileDevice::Permissions{})));
            file.close();
            if (scenario == "link") QVERIFY(QFile::link(path, directory.filePath("link")));
        }
        QString failure;
        try {
            if (scenario == "large-key") (void)TlsIdentity::fromPem(QByteArray(16385, 'x'));
            else if (scenario == "invalid-key") (void)TlsIdentity::fromPem("invalid");
            else if (scenario == "seal") (void)TlsIdentity::seal("test", {}, "context");
            else if (scenario == "open") (void)TlsIdentity::open("invalid", key, "context");
            else if (scenario == "tampered") (void)TlsIdentity::open(TlsIdentity::seal("test", key, "context"), key, "different context");
            else if (scenario == "password") (void)TlsIdentity::passwordHash({}, key);
            else if (scenario == "path") (void)TlsIdentity::loadFile({}, false);
            else if (scenario == "parent") (void)TlsIdentity::loadFile(directory.filePath("missing/identity"), false);
            else if (scenario == "link") (void)TlsIdentity::loadFile(directory.filePath("link"), false);
            else (void)TlsIdentity::loadFile(path, false);
        } catch (const std::exception& error) { failure = QString::fromUtf8(error.what()); }
        QCOMPARE(failure, expected);
        if (scenario == "missing" || scenario == "parent") QVERIFY(!QFile::exists(path));
        QCOMPARE(TlsIdentity::open(TlsIdentity::seal("still usable", key, "context"), key, "context"), QByteArray("still usable"));
    }
    void identityRequiresPeerCertificatesOnTheActiveBackend() {
        QTest::failOnWarning(QRegularExpression("Handling a missing certificate as a fatal error"));
        const auto config = TlsIdentity::create().configuration();
        QCOMPARE(config.peerVerifyMode(), QSslSocket::VerifyPeer);
        QCOMPARE(config.missingCertificateIsFatal(), QSslSocket::activeBackend() == "openssl");
    }
    void identityRoundTripAndInvalidSecrets() {
        const auto first = TlsIdentity::create();
        const auto second = TlsIdentity::create();
        QCOMPARE(first.id().size(), 64);
        QVERIFY(first.id() != second.id());
        QCOMPARE(first.id(), TlsIdentity::peerId(first.configuration().localCertificate()));
        auto copied = first;
        QCOMPARE(copied.id(), first.id());
        copied = second;
        QCOMPARE(copied.id(), second.id());
        QCOMPARE(first.id(), TlsIdentity::peerId(first.configuration().localCertificate()));
        QCOMPARE(TlsIdentity::fromPem(first.pem()).id(), first.id());
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)TlsIdentity::fromPem("invalid"));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)TlsIdentity::fromPem(first.configuration().localCertificate().toPem()
            + second.pem().mid(second.pem().indexOf("-----BEGIN PRIVATE KEY"))));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, (void)TlsIdentity::fromPem(QByteArray(16385, 'a')));
    }
    void twoHostsSeveralClientsAndTemporaryMute() {
        QTemporaryDir dir;
        Device a(dir.filePath("a"), "Anna"), b(dir.filePath("b"), "Bert"),
               c(dir.filePath("c"), "Chris"), d(dir.filePath("d"), "Dana");
        QVERIFY(a.channel.listen(QHostAddress::LocalHost));
        QVERIFY(b.channel.listen(QHostAddress::LocalHost));
        QVERIFY(a.channel.setChannelName("Wohnzimmer"));
        QVERIFY(b.channel.setChannelName("Küche"));
        QVERIFY(a.join(b.channel));
        QTRY_COMPARE_WITH_TIMEOUT(b.channel.requests().size(), 1, 5000);
        QVERIFY(b.channel.decide(a.channel.ownId(), true));
        QVERIFY2(waitForVoiceJoin(a.channel, b.channel.ownId()), qPrintable(a.channel.status()));
        QVERIFY(a.channel.hosting());
        QVERIFY(a.channel.decide(b.channel.ownId(), true));
        QVERIFY(a.channel.decide(c.channel.ownId(), true));
        QVERIFY(a.channel.decide(d.channel.ownId(), true));
        QVERIFY(a.channel.setRequestsAllowed(false));
        QVERIFY(b.join(a.channel)); QVERIFY(c.join(a.channel)); QVERIFY(d.join(a.channel));
        QTRY_COMPARE(c.channel.participants().size(), 3);
        QTRY_COMPARE(d.channel.participants().size(), 3);
        QCOMPARE(a.channel.participants().size(), 1);
        QVERIFY(a.channel.requests().isEmpty());
        QVERIFY(c.session.setUserName("Neuer Name"));
        QTRY_COMPARE(participant(b.channel, c.channel.ownId()).value("name").toString(), QString("Neuer Name"));
        QVERIFY(c.session.setMuted(false));
        QTRY_COMPARE(participant(d.channel, c.channel.ownId()).value("muted").toBool(), false);
        QSignalSpy receivedB(&b.channel, &LocalChannel::audioReceived);
        QSignalSpy receivedD(&d.channel, &LocalChannel::audioReceived);
        QSignalSpy receivedA(&a.channel, &LocalChannel::audioReceived);
        QSignalSpy receivedC(&c.channel, &LocalChannel::audioReceived);
        squad::VoiceMixer encoder, decoder;
        std::array<float, 960> signal;
        for (size_t i = 0; i < signal.size(); ++i) signal[i] = float(0.2 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
        const auto voice = encoder.encode(signal, 48000).first();
        QVERIFY(c.channel.sendAudio(voice));
        QTRY_COMPARE(receivedB.size(), 1); QTRY_COMPARE(receivedD.size(), 1);
        QCOMPARE(receivedD.first().at(0).toString(), c.channel.ownId());
        QCOMPARE(receivedD.first().at(1).toByteArray(), voice);
        QVERIFY(decoder.receive(c.channel.ownId(), receivedD.first().at(1).toByteArray(), 0));
        const auto rendered = decoder.render(48000, 0);
        QVERIFY(std::any_of(rendered.begin(), rendered.end(), [](auto sample) { return std::abs(sample) > 0.01; }));
        QCOMPARE(receivedC.size(), 0); QCOMPARE(receivedA.size(), 0);
        QVERIFY(c.session.setAudioTestActive(true));
        QTRY_COMPARE(participant(d.channel, c.channel.ownId()).value("available").toBool(), false);
        QVERIFY(!c.channel.sendAudio(voice));
        QVERIFY(c.session.setAudioTestActive(true));
        QVERIFY(!c.channel.sendAudio(voice));
        QVERIFY(c.session.setAudioTestActive(false));
        QTRY_COMPARE(participant(d.channel, c.channel.ownId()).value("available").toBool(), true);
        QVERIFY(c.channel.sendAudio(voice));
        QTRY_COMPARE(receivedD.size(), 2);
        QCOMPARE(receivedD.last().at(1).toByteArray(), voice);
        QVERIFY(c.session.setAudioTestActive(true));
        QVERIFY(c.session.setMuted(true));
        QVERIFY(c.session.setAudioTestActive(false));
        QVERIFY(!c.channel.sendAudio(voice));
        QVERIFY(c.session.setMuted(false));
        QVERIFY(!c.channel.sendAudio(QByteArray(8193, 'a')));
        QVERIFY(c.channel.leave());
        QTRY_COMPARE(d.channel.participants().size(), 2);
    }
    void admissionBackoffPersistenceAndPreapproval() {
        QTemporaryDir dir;
        qint64 now = 1000000;
        const auto identity = TlsIdentity::create();
        Device client(dir.filePath("client"), "Gleicher Name");
        Device stranger(dir.filePath("stranger"), "Gleicher Name");
        {
            Device host(dir.filePath("host"), "Host", identity, [&] { return now; });
            QVERIFY(host.channel.listen(QHostAddress::LocalHost));
            QVERIFY(client.join(host.channel));
            QTRY_COMPARE(host.channel.requests().size(), 1);
            QVERIFY(host.channel.decide(client.channel.ownId(), false));
            QTRY_VERIFY(client.channel.status().contains("rejected"));
            QTRY_VERIFY(host.channel.requests().isEmpty());
            QSignalSpy pendingChanges(&host.channel, &LocalChannel::requestsChanged);
            QVERIFY(client.join(host.channel));
            QTRY_VERIFY(client.channel.status().contains("60 seconds"));
            QTRY_VERIFY(host.channel.requests().isEmpty());
            QVERIFY(!client.channel.joined());
            QCOMPARE(pendingChanges.size(), 0);
            now += 60001;
            QVERIFY(client.join(host.channel));
            QTRY_COMPARE(host.channel.requests().size(), 1);
            QVERIFY(host.channel.decide(client.channel.ownId(), true));
            QVERIFY2(waitForVoiceJoin(client.channel, host.channel.ownId()), qPrintable(client.channel.status()));
            QVERIFY(host.channel.setRequestsAllowed(false));
        }
        Device host(dir.filePath("host"), "Host neu", identity, [&] { return now; });
        QVERIFY(!host.channel.requestsAllowed());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(client.joinAndWait(host.channel));
        QVERIFY(stranger.join(host.channel));
        QTRY_VERIFY(stranger.channel.status().contains("rejected"));
        QVERIFY(host.channel.requests().isEmpty());
        QVERIFY(!stranger.channel.joined());
        QVERIFY(host.channel.decide(stranger.channel.ownId(), true));
        QVERIFY(stranger.joinAndWait(host.channel));
        QVERIFY(host.channel.decide(client.channel.ownId(), false));
        QTRY_VERIFY(!client.channel.joined());
    }
    void pinningReconnectAndManualLeave() {
        QTemporaryDir dir;
        Device host(dir.filePath("host"), "Host"), client(dir.filePath("client"), "Client"), other(dir.filePath("other"), "Host");
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(client.channel.ownId(), true));
        QVERIFY(client.channel.join(other.channel.ownId(), "127.0.0.1", host.channel.port()));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.status().contains("failed"), 5000);
        QVERIFY(!client.channel.joined()); QVERIFY(host.channel.requests().isEmpty());
        QVERIFY(client.session.setMuted(false));
        QVERIFY(client.joinAndWait(host.channel));
        const auto port = host.channel.port();
        QVERIFY(host.channel.stopHost()); QTRY_VERIFY(!client.channel.joined());
        QVERIFY(host.channel.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 5000);
        QVERIFY(client.session.transmissionAllowed());
        QTRY_COMPARE(client.channel.participants().size(), 1);
        QVERIFY(client.channel.leave());
        QVERIFY(host.channel.stopHost()); QVERIFY(host.channel.listen(QHostAddress::LocalHost, port));
        QTest::qWait(2200);
        QVERIFY(!client.channel.joined());
        QVERIFY(client.channel.joinedHostId().isEmpty());
        QVERIFY(!client.channel.join(host.channel.ownId(), "0.0.0.0", port));
        // Public unicast addresses are accepted. Do not contact a real service.
        QVERIFY(client.channel.join(host.channel.ownId(), "192.0.2.1", port));
        QVERIFY(client.channel.leave());
        QVERIFY(!client.channel.join("bad", "127.0.0.1", port));
    }
    void duplicateDeviceConnectionDoesNotFightReconnect() {
        QTemporaryDir dir;
        const auto identity = TlsIdentity::create();
        Device host(dir.filePath("host"), "Host"), oldClient(dir.filePath("old"), "Alt", identity),
               newClient(dir.filePath("new"), "Neu", identity);
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QVERIFY(host.channel.decide(identity.id(), true));
        QVERIFY(oldClient.joinAndWait(host.channel));
        QVERIFY(newClient.joinAndWait(host.channel));
        QTRY_VERIFY(!oldClient.channel.joined());
        QTest::qWait(2300);
        QVERIFY(newClient.channel.joined());
        QVERIFY(!oldClient.channel.joined());
        QCOMPARE(newClient.channel.participants().size(), 1);
    }
#if QT_CONFIG(process)
    void sixtyFourClientsHaveOneConsistentRosterAndAudioFanout_data() {
        QTest::addColumn<int>("callbackDelayMs");
        QTest::addColumn<int>("sourceChannels");
        QTest::newRow("continuous-mono") << 0 << 1;
        QTest::newRow("continuous-stereo") << 0 << 2;
        QTest::newRow("delayed-audio-callbacks-mono") << 45 << 1;
        QTest::newRow("delayed-audio-callbacks-stereo") << 45 << 2;
    }
    void sixtyFourClientsHaveOneConsistentRosterAndAudioFanout() {
        // The hosted macOS network launcher intentionally resets environment
        // logging rules. Enable bounded diagnostics inside this test process.
        QLoggingCategory::setFilterRules(QStringLiteral("squadspeak.media.sender.debug=true"));
        const auto pacing = qEnvironmentVariable("SQUAD_SOAK_PACING", "realtime");
        QVERIFY2(pacing == "realtime" || pacing == "delivery",
            "SQUAD_SOAK_PACING must be realtime or delivery");
        const bool completeDelivery = pacing == "delivery";
        const bool deliveryPaced = instrumentedTiming || completeDelivery;
        // Keep the all-listener delivery assertion strict. The Intel macOS
        // runner needs bounded scheduler recovery when 64 processes fan out.
        const int deliveryDeadlineMs = deliveryPaced ? 30000 : 5000;
        QFETCH(int, callbackDelayMs);
        QFETCH(int, sourceChannels);
        QVERIFY(sourceChannels == 1 || sourceChannels == 2);
        const int participantCount = qEnvironmentVariableIsSet("SQUAD_SOAK_CLIENTS")
            ? qEnvironmentVariable("SQUAD_SOAK_CLIENTS").toInt() : 64;
        QVERIFY2(participantCount >= 8 && participantCount <= 256,
            "SQUAD_SOAK_CLIENTS must be between 8 and 256 for this local fixture");
        bool speakersOk = false;
        const int speakers = qEnvironmentVariableIsSet("SQUAD_SOAK_SPEAKERS")
            ? qEnvironmentVariable("SQUAD_SOAK_SPEAKERS").toInt(&speakersOk) : 4;
        QVERIFY2(!qEnvironmentVariableIsSet("SQUAD_SOAK_SPEAKERS") || speakersOk,
            "SQUAD_SOAK_SPEAKERS must be an integer");
        QVERIFY2(speakers >= 2 && speakers <= participantCount, "SQUAD_SOAK_SPEAKERS must be between 2 and the client count");
        QElapsedTimer elapsed; elapsed.start();
        QTemporaryDir dir;
        // Each process has its own native ICE poll loop and RTC worker pool.
        // Keep the relay separate and distribute simulated remote receivers.
        std::array<QProcess, 2> receivers;
        std::array<QByteArray, 2> receiverBuffers;
        std::array<QJsonObject, 2> receiverStates;
        std::array<int, 2> receiverFirst{}, receiverCount{};
        std::vector<int> audioCounts(participantCount), missingCounts(participantCount);
        bool receiverOutputValid = true;
        QObject receiverEvents;
        QProcess host;
        QByteArray readiness;
        QTimer receiverPoll;
        std::vector<std::unique_ptr<Device>> clients;
        const auto stopProcesses = qScopeGuard([&] {
            receiverPoll.stop();
            // Keep Qt servicing sockets while native media workers stop. Close
            // receivers before the relay, including when setup fails early.
            const QByteArray stop = "{\"operation\":\"stop\"}\n";
            for (auto& process : receivers) {
                if (process.state() == QProcess::NotRunning) continue;
                process.write(stop);
                process.closeWriteChannel();
            }
            bool allExited = waitForEvents([&] {
                return std::all_of(receivers.begin(), receivers.end(), [](const auto& process) {
                    return process.state() == QProcess::NotRunning;
                });
            }, 5000);
            for (size_t group = 0; group < receivers.size(); ++group) {
                if (!receiverCount[group]) continue;
                auto& process = receivers[group];
                if (process.state() != QProcess::NotRunning) { process.kill(); process.waitForFinished(5000); }
                qInfo().noquote() << "Receiver process" << group << "diagnostics:\n" << process.readAllStandardError();
                allExited &= process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
            }
            if (host.state() != QProcess::NotRunning) {
                host.write(stop);
                host.closeWriteChannel();
            }
            const bool hostStopped = waitForEvents(&host, &QProcess::stateChanged,
                [&] { return host.state() == QProcess::NotRunning; }, 5000);
            if (!hostStopped) { host.kill(); host.waitForFinished(5000); }
            qInfo().noquote() << "Host process diagnostics:\n" << host.readAllStandardError();
            QVERIFY2(allExited, "Receiver processes must exit successfully");
            QVERIFY(hostStopped); QCOMPARE(host.exitStatus(), QProcess::NormalExit); QCOMPARE(host.exitCode(), 0);
        });
        for (size_t group = 0; group < receivers.size(); ++group) {
            receiverFirst[group] = speakers + (participantCount - speakers) * int(group) / 2;
            receiverCount[group] = speakers + (participantCount - speakers) * int(group + 1) / 2 - receiverFirst[group];
            if (!receiverCount[group]) continue;
            connect(&receivers[group], &QProcess::readyReadStandardOutput, &receiverEvents, [&, group] {
                auto& buffer = receiverBuffers[group];
                buffer += receivers[group].readAllStandardOutput();
                while (buffer.contains('\n')) {
                    const auto end = buffer.indexOf('\n');
                    const auto document = QJsonDocument::fromJson(buffer.left(end));
                    buffer.remove(0, end + 1);
                    const auto report = document.object();
                    const bool audioReport = report.contains("audio");
                    const auto members = report.value(audioReport ? "audio" : "clients").toArray();
                    if (!document.isObject() || !report.value("ok").toBool() || members.size() != receiverCount[group]) {
                        receiverOutputValid = false; continue;
                    }
                    if (!audioReport) receiverStates[group] = report;
                    for (qsizetype i = 0; i < members.size(); ++i) {
                        const auto member = members[i].toObject();
                        const auto index = size_t(receiverFirst[group] + i);
                        audioCounts[index] = member.value("heard").toInt();
                        missingCounts[index] = member.value("missing").toInt();
                    }
                }
            });
            receivers[group].start(QCoreApplication::applicationFilePath(), {"--capacity-receivers", dir.path(),
                QString::number(receiverFirst[group]), QString::number(receiverCount[group])});
            QVERIFY(receivers[group].waitForStarted(5000));
        }
        QVERIFY(waitForEvents([&] {
            for (size_t group = 0; group < receivers.size(); ++group)
                if (receiverStates[group].value("clients").toArray().size() != receiverCount[group]) return false;
            return receiverOutputValid;
        }, 30000));
        int commandSerial = 0;
        const auto writeReceivers = [&](QJsonObject command) {
            command.insert("serial", ++commandSerial);
            const auto bytes = QJsonDocument(command).toJson(QJsonDocument::Compact) + '\n';
            for (size_t group = 0; group < receivers.size(); ++group)
                if (receiverCount[group] && receivers[group].write(bytes) != bytes.size()) return -1;
            return commandSerial;
        };
        const auto commandReceivers = [&](QJsonObject command, int timeoutMs = 10000) {
            const bool polling = receiverPoll.isActive();
            receiverPoll.stop();
            const auto resume = qScopeGuard([&] { if (polling) receiverPoll.start(); });
            const auto serial = writeReceivers(std::move(command));
            if (serial < 0) return false;
            return waitForEvents([&] {
                for (size_t group = 0; group < receivers.size(); ++group)
                    if (receiverCount[group] && receiverStates[group].value("serial").toInt() < serial) return false;
                return receiverOutputValid;
            }, timeoutMs);
        };
        const auto allReceivers = [&](auto matches) {
            for (const auto& report : receiverStates)
                for (const auto member : report.value("clients").toArray())
                    if (!matches(member.toObject())) return false;
            return receiverOutputValid;
        };
        int pendingPoll = 0;
        connect(&receiverPoll, &QTimer::timeout, &receiverEvents, [&] {
            for (size_t group = 0; group < receivers.size(); ++group)
                if (receiverCount[group] && receiverStates[group].value("serial").toInt() < pendingPoll) return;
            pendingPoll = writeReceivers({{"operation", "stats"}});
            receiverOutputValid &= pendingPoll >= 0;
        });
        receiverPoll.start(100);
        QJsonArray approved;
        const auto firstIdentity = TlsIdentity::create();
        for (int i = 0; i < speakers; ++i) {
            clients.push_back(std::make_unique<Device>(dir.filePath(QString::number(i)), QString("Member %1").arg(i),
                i == 0 ? firstIdentity : TlsIdentity::create()));
            QVERIFY(clients.back()->session.setMuted(false));
            approved.append(clients.back()->channel.ownId());
        }
        for (const auto& report : receiverStates)
            for (const auto member : report.value("clients").toArray()) approved.append(member.toObject().value("id"));
        Device overflow(dir.filePath("overflow"), "Text member");
        auto replacement = std::make_unique<Device>(dir.filePath("replacement"), "Member 0", firstIdentity);
        approved.append(overflow.channel.ownId());
        QFile configuration(dir.filePath("host.channel"));
        QVERIFY(configuration.open(QIODevice::WriteOnly));
        const auto settings = QJsonDocument(QJsonObject{{"version", 1}, {"approved", approved},
            {"attempts", QJsonObject{}}, {"requestsAllowed", true}}).toJson(QJsonDocument::Compact);
        QCOMPARE(configuration.write(settings), settings.size()); configuration.close();
        connect(&host, &QProcess::readyReadStandardOutput, &host, [&] { readiness += host.readAllStandardOutput(); });
        host.start(QCoreApplication::applicationFilePath(), {"--capacity-host", dir.filePath("host")});
        QVERIFY(host.waitForStarted(5000));
        QVERIFY(waitForEvents(&host, &QProcess::readyReadStandardOutput, [&] { return readiness.contains('\n'); }, 10000));
        const auto endpoint = QJsonDocument::fromJson(readiness.trimmed()).object();
        const auto hostId = endpoint.value("id").toString();
        const auto hostPort = quint16(endpoint.value("port").toInt());
        QCOMPARE(hostId.size(), 64); QVERIFY(hostPort != 0);
        const auto joinHost = [&](Device& client) {
            return client.channel.join(hostId, "127.0.0.1", hostPort);
        };
        // Real devices generate their identities on independent event loops.
        // Finish this process's CPU-bound setup before starting network timers.
        for (const auto& client : clients) QVERIFY(joinHost(*client));
        // This starts every receiver's TLS join. Use the same 30-second
        // convergence budget as the following participant assertions.
        QVERIFY(commandReceivers({{"operation", "join"}, {"host", hostId}, {"port", hostPort}}, 30000));
        for (const auto& client : clients) QTRY_COMPARE_WITH_TIMEOUT(
            client->channel.participants().size(), participantCount, 30000);
        QTRY_VERIFY(allReceivers([&](const QJsonObject& member) {
            return member.value("joined").toBool() && member.value("members").toInt() == participantCount;
        }));
        // Check admission before the load phase. Afterwards measured pressure
        // may correctly reject a new participant while existing speech works.
        QVERIFY(joinHost(overflow));
        // The host is already servicing 64 TLS peers. On a loaded native
        // runner, accept plus the new TLS handshake exceeds QtTest's 5 s
        // default although the participant is correctly admitted.
        QTRY_VERIFY_WITH_TIMEOUT(overflow.channel.joined(), 30000);
        QTRY_COMPARE(clients.back()->channel.participants().size(), participantCount + 1);
        QTRY_VERIFY(overflow.channel.chatReady());
        QVERIFY(overflow.channel.sendChat("Text and media remain available to a new participant."));
        QTRY_VERIFY(!memberMessages(clients.back()->channel).isEmpty());
        QTRY_VERIFY(overflow.channel.screenView().value("available").toBool());
        QVERIFY(overflow.channel.watchScreen(hostId, true));
        QTRY_COMPARE(overflow.channel.screenView().value("tier").toInt(), 1);
        QVERIFY(overflow.channel.leave());
        QVERIFY(overflow.channel.watchScreen(hostId, false));
        QTRY_COMPARE(clients.back()->channel.participants().size(), participantCount);
        // Use the same adaptive receive delay as the desktop audio path.
        std::array<squad::VoiceMixer, 2> playback{squad::VoiceMixer(2, 40), squad::VoiceMixer(2, 40)};
        std::array<int, 2> audibleFrames{};
        int renderedFrames = 0;
        qint64 lastInputMs = 0, lastOutputMs = 0, minInputGapMs = 0, maxInputGapMs = 0, maxOutputGapMs = 0;
        qint64 maxSendUs = 0, maxRenderUs = 0;
        bool validAudio = true;
        QElapsedTimer sustained;
        QObject reception; // Disconnect stack captures before their state is destroyed.
        for (size_t i = 0; i < clients.size(); ++i) {
            connect(&clients[i]->channel, &LocalChannel::audioReceived, &clients[i]->channel,
                [&, i](const QString&, const QByteArray&, int missing) {
                    ++audioCounts[i];
                    missingCounts[i] += missing;
                });
            if (i < playback.size()) connect(&clients[i]->channel, &LocalChannel::audioReceived, &reception,
                [&, i](const QString& id, const QByteArray& bytes, int missing) {
                    if (sustained.isValid()) validAudio &= playback[i].receive(id, bytes, sustained.elapsed(), missing);
                });
        }
        // Microphone state is part of admission. Build the load fixture with
        // that state already saved, without a second 64-way settings burst.
        QVERIFY(waitForEvents([&] {
            for (const auto& client : clients) {
                const auto members = client->channel.participants();
                if (members.size() != participantCount || !std::all_of(members.begin(), members.end(),
                    [](const auto& entry) { return !entry.toMap().value("muted").toBool(); })) return false;
            }
            return allReceivers([](const QJsonObject& member) { return member.value("unmuted").toBool(); });
        }, 5000));
        const auto packet = capacityVoicePacket(sourceChannels);
        QCOMPARE(opus_packet_get_nb_channels(reinterpret_cast<const unsigned char*>(packet.constData())), sourceChannels);
        QCOMPARE(opus_packet_get_nb_samples(reinterpret_cast<const unsigned char*>(packet.constData()), int(packet.size()), 48000), 960);
        qInfo() << "Capacity source packet" << (sourceChannels == 1 ? "mono-32" : "stereo-128")
                << "bytes" << packet.size();
        // Establish and verify every source binding before measuring steady
        // fanout. Admission work must not become an unmeasured all-to-all
        // startup burst that already changes the receivers' quality tiers.
        for (int source = 0; source < participantCount; ++source) {
            if (source < speakers) QVERIFY(clients[size_t(source)]->channel.sendAudio(packet));
            else QVERIFY(commandReceivers({{"operation", "send"}, {"source", source}}));
            const bool delivered = waitForEvents([&] {
                for (size_t i = 0; i < audioCounts.size(); ++i)
                    if (audioCounts[i] != source + 1 - (int(i) <= source ? 1 : 0)) return false;
                return true;
            }, 5000);
            if (!delivered) for (size_t i = 0; i < audioCounts.size(); ++i) {
                const auto expected = source + 1 - (int(i) <= source ? 1 : 0);
                if (audioCounts[i] != expected) qWarning() << "Source binding" << source << "listener" << i
                    << "received/expected" << audioCounts[i] << expected << "reported gaps" << missingCounts[i];
            }
            QVERIFY2(delivered, qPrintable(QString("Source %1 did not reach every other participant").arg(source)));
        }
        QMap<int, int> startingTiers;
        for (const auto& client : clients) ++startingTiers[client->channel.receiveAudioBitrate()];
        for (const auto& report : receiverStates)
            for (const auto member : report.value("clients").toArray()) ++startingTiers[member.toObject().value("bitrate").toInt()];
        qInfo() << "Audio bitrates after connection and source setup" << startingTiers;
        // Recover from TLS setup and all source bindings before
        // measuring steady traffic on the independent host/client loops.
        // Five recovery steps need ten healthy 750 ms samples each, plus
        // ten seconds for admission and scheduler contention across peers.
        QVERIFY(waitForEvents([&] { return std::all_of(clients.begin(), clients.end(),
            [&](const auto& client) { return client->channel.receiveAudioBitrate() == 128; })
            && allReceivers([](const QJsonObject& member) { return member.value("bitrate").toInt() == 128; }); }, 50000));
        const auto connectedMs = elapsed.elapsed();
        bool soakOk = false;
        const int soakSeconds = qEnvironmentVariableIsSet("SQUAD_SOAK_SECONDS")
            ? qEnvironmentVariable("SQUAD_SOAK_SECONDS").toInt(&soakOk) : 10;
        QVERIFY2(!qEnvironmentVariableIsSet("SQUAD_SOAK_SECONDS") || soakOk,
            "SQUAD_SOAK_SECONDS must be an integer");
        QVERIFY2(soakSeconds >= 2 && soakSeconds <= 1800,
            "SQUAD_SOAK_SECONDS must be between 2 and 1800");
        QVERIFY(commandReceivers({{"operation", "reset"}}));
        if (!deliveryPaced) receiverPoll.stop();
        for (auto& count : audioCounts) count = 0;
        for (auto& count : missingCounts) count = 0;
        const int sustainedFrames = soakSeconds * 50;
        const auto callbacksDelayed = [callbackDelayMs](qint64 now) {
            // Defer capture/playback without also suspending the host and all
            // clients. A sleeping event loop can overshoot on busy runners.
            return now >= 200 && now % 200 < callbackDelayMs;
        };
        const auto receivedThrough = [&](int frames) {
            for (size_t i = 0; i < audioCounts.size(); ++i) {
                const int expected = frames * (speakers - (i < size_t(speakers) ? 1 : 0));
                if (audioCounts[i] + (completeDelivery ? 0 : missingCounts[i]) < expected) return false;
            }
            return true;
        };
        QTimer output;
        output.setTimerType(Qt::PreciseTimer);
        qint64 queuedUntilMs = 0, playedMs = 0;
        const auto advancePlayback = [&](qint64 now) {
            playedMs += std::max<qint64>(0, std::min(now, queuedUntilMs) - lastOutputMs);
            maxOutputGapMs = std::max(maxOutputGapMs, now - lastOutputMs);
            lastOutputMs = now;
        };
        connect(&output, &QTimer::timeout, &reception, [&] {
            const auto now = sustained.elapsed();
            if (callbacksDelayed(now)) return;
            advancePlayback(now);
            // Charge underruns before replenishing the same 80 ms device
            // buffer as AudioEngine. Count only blocks actually rendered.
            const auto freeMs = 80 - std::max<qint64>(0, queuedUntilMs - now);
            const int blocks = squad::VoiceMixer::playbackBlocks(freeMs, 20);
            QElapsedTimer work; work.start();
            for (int block = 0; block < blocks; ++block) {
                for (size_t i = 0; i < playback.size(); ++i) {
                    const auto samples = playback[i].render(48000, sustained.elapsed());
                    if (std::any_of(samples.begin(), samples.end(), [](float sample) { return std::abs(sample) > 0.005f; }))
                        ++audibleFrames[i];
                }
                queuedUntilMs = std::max(queuedUntilMs, now) + 20;
                ++renderedFrames;
            }
            maxRenderUs = std::max(maxRenderUs, work.nsecsElapsed() / 1000);
        });
        QTimer input;
        input.setTimerType(Qt::PreciseTimer);
        int sentFrames = 0;
        bool validSend = true, deliveryTimedOut = false;
        qint64 sentAtMs = 0;
        connect(&input, &QTimer::timeout, &reception, [&] {
            const auto now = sustained.elapsed();
            if (callbacksDelayed(now)) return;
            // Delivery pacing bounds work in flight without reducing the
            // fanout or packet count. The default path measures realtime load.
            if (deliveryPaced && !receivedThrough(sentFrames)) {
                if (now - sentAtMs >= deliveryDeadlineMs) {
                    deliveryTimedOut = true; input.stop();
                    for (size_t i = 0; i < audioCounts.size(); ++i) {
                        const int expected = sentFrames * (speakers - (i < size_t(speakers) ? 1 : 0));
                        if (audioCounts[i] < expected) qWarning() << "Fanout listener" << i
                            << "received/expected" << audioCounts[i] << expected << "reported gaps" << missingCounts[i];
                    }
                }
                return;
            }
            // Delivery feedback can arrive before the next 20 ms of audio
            // exists. Preserve the source sample clock even on fast receivers.
            if (deliveryPaced && now - lastInputMs < 20) return;
            maxInputGapMs = std::max(maxInputGapMs, now - lastInputMs);
            minInputGapMs = sentFrames ? std::min(minInputGapMs, now - lastInputMs) : now - lastInputMs;
            lastInputMs = now;
            // Capture is sample-clocked, not callback-clocked. AudioModel
            // drains all available samples after a delayed wakeup. Keep this
            // fixture's catch-up bounded by the receiver's six-frame queue.
            const auto due = deliveryPaced ? sentFrames + 1
                : std::min<qint64>({now / 20, sentFrames + 6, sustainedFrames});
            QElapsedTimer work; work.start();
            while (sentFrames < due) {
                for (int speaker = 0; speaker < speakers; ++speaker)
                    validSend &= clients[size_t(speaker)]->channel.sendAudio(packet);
                ++sentFrames;
            }
            maxSendUs = std::max(maxSendUs, work.nsecsElapsed() / 1000);
            sentAtMs = now;
            if (sentFrames == sustainedFrames) input.stop();
        });
        qInfo() << "Starting audio soak; simultaneous speakers" << speakers
                << "delivery paced" << deliveryPaced << "requested seconds" << soakSeconds << "setup ms" << connectedMs;
#ifndef Q_OS_WIN
        // Microsoft clock() measures wall time, unlike the POSIX CPU clock.
        const auto cpuStarted = std::clock();
        const auto remoteCpu = [&] {
            return std::accumulate(receiverStates.begin(), receiverStates.end(), 0.0,
                [](double sum, const auto& report) { return sum + report.value("cpu").toDouble(); });
        };
        const auto remoteCpuStarted = remoteCpu();
#endif
        sustained.start(); output.start(10); input.start(10);
        QVERIFY(waitForEvents(&input, &QTimer::timeout, [&] { return !input.isActive(); },
            soakSeconds * (deliveryPaced ? deliveryDeadlineMs : 1500) + 5000));
        QVERIFY2(!deliveryTimedOut, qPrintable(QString("Delivery-paced fanout did not deliver a frame to every listener within %1 seconds")
            .arg(deliveryDeadlineMs / 1000)));
        QCOMPARE(sentFrames, sustainedFrames);
        QVERIFY(validSend);
        output.stop();
        const auto playbackMs = sustained.elapsed();
        advancePlayback(playbackMs);
        receiverPoll.start(10);
        // RTP can report a gap only when a later packet arrives. Losing the
        // final packet cannot produce a gap report. Controlled delivery must
        // receive it too, within the same per-frame deadline.
        const bool drained = waitForEvents([&] { return receivedThrough(sustainedFrames); },
            completeDelivery ? deliveryDeadlineMs : 500);
        QVERIFY2(!completeDelivery || drained, qPrintable(QString("Controlled fanout did not deliver every final packet within %1 seconds")
            .arg(deliveryDeadlineMs / 1000)));
        QVERIFY(receiverOutputValid);
#ifndef Q_OS_WIN
        qInfo() << "Audio soak client processes CPU ms"
                << (std::clock() - cpuStarted) * 1000.0 / CLOCKS_PER_SEC + remoteCpu() - remoteCpuStarted;
#endif
        const auto receivedFrames = std::accumulate(audioCounts.begin(), audioCounts.end(), 0);
        const auto missingFrames = std::accumulate(missingCounts.begin(), missingCounts.end(), 0);
        qInfo() << participantCount << "clients; verified all-to-all bindings plus" << sustainedFrames
                << "frames per speaker; simultaneous speakers" << speakers << "requested soak seconds" << soakSeconds
                << "received packets" << receivedFrames << "reported gaps" << missingFrames << "rendered frames" << renderedFrames
                << "non-silent frames at listeners 0/1" << audibleFrames[0] << audibleFrames[1]
                << "setup ms" << connectedMs << "sustained ms" << playbackMs
                << "sink played/underrun ms" << playedMs << playbackMs - playedMs
                << "last input/output ms" << lastInputMs << lastOutputMs
                << "maximum input/output gap ms" << maxInputGapMs << maxOutputGapMs
                << "maximum send/render work us" << maxSendUs << maxRenderUs
                << "total ms" << elapsed.elapsed();
        for (size_t i = 0; i < audioCounts.size(); ++i) {
            const int expected = sustainedFrames * (speakers - (i < size_t(speakers) ? 1 : 0));
            QVERIFY(audioCounts[i] + missingCounts[i] <= expected);
            QVERIFY2(audioCounts[i] >= expected * (completeDelivery ? 100 : 95) / 100,
                qPrintable(QString("listener %1 received %2 / %3 packets; reported gaps %4")
                    .arg(i).arg(audioCounts[i]).arg(expected).arg(missingCounts[i])));
        }
        QVERIFY(validAudio);
        for (const auto frames : audibleFrames) QVERIFY(frames > 0);
        if (deliveryPaced) {
            QVERIFY2(minInputGapMs >= 20,
                qPrintable(QString("Controlled source sent 20 ms frames only %1 ms apart").arg(minInputGapMs)));
            qInfo() << "Delivery-paced run, not a realtime capacity measurement";
        } else {
            const auto expectedFrames = playbackMs / 20;
            QVERIFY2(renderedFrames >= expectedFrames * 9 / 10,
                qPrintable(QString("rendered %1 / expected %2 over %3 ms")
                    .arg(renderedFrames).arg(expectedFrames).arg(playbackMs)));
            QVERIFY2(playedMs >= playbackMs * 9 / 10,
                qPrintable(QString("sink played %1 / %2 ms; underrun %3 ms")
                    .arg(playedMs).arg(playbackMs).arg(playbackMs - playedMs)));
            for (const auto frames : audibleFrames) QVERIFY2(frames >= renderedFrames * 9 / 10,
                qPrintable(QString("non-silent %1 / rendered %2 over %3 ms").arg(frames).arg(renderedFrames).arg(playbackMs)));
        }
        for (const auto& client : clients) QVERIFY(client->channel.joined());
        QVERIFY(allReceivers([](const QJsonObject& member) { return member.value("joined").toBool(); }));
        sustained.invalidate();
        // Replacing a connection keeps one logical participant.
        QVERIFY(joinHost(*replacement));
        QVERIFY2(waitForVoiceJoin(replacement->channel, hostId), qPrintable(replacement->channel.status()));
        QTRY_VERIFY(!clients.front()->channel.joined());
        clients.front() = std::move(replacement);
        QTRY_COMPARE(clients.back()->channel.participants().size(), participantCount);
        QVERIFY(!participant(clients.back()->channel, firstIdentity.id()).isEmpty());
        const auto remainingCount = participantCount / 2;
        for (int i = 0; i < std::min(speakers, remainingCount); ++i) QVERIFY(clients[size_t(i)]->channel.leave());
        QVERIFY(commandReceivers({{"operation", "leave"}, {"before", remainingCount}}));
        for (int i = remainingCount; i < speakers; ++i) QTRY_COMPARE(clients[size_t(i)]->channel.participants().size(), remainingCount);
        QTRY_VERIFY([&] {
            for (size_t group = 0; group < receivers.size(); ++group) {
                const auto members = receiverStates[group].value("clients").toArray();
                for (qsizetype i = 0; i < members.size(); ++i) {
                    const auto member = members[i].toObject();
                    const bool remaining = receiverFirst[group] + i >= remainingCount;
                    if (member.value("joined").toBool() != remaining
                        || (remaining && member.value("members").toInt() != remainingCount)) return false;
                }
            }
            return receiverOutputValid;
        }());
    }
#endif
    void pendingAdmissionBudgetReleasesAfterDisconnect() {
        QTemporaryDir dir;
        Device host(dir.filePath("password-host"), "Password host");
        QVERIFY(host.channel.setHostPassword("correct horse battery staple"));
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        QTRY_VERIFY_WITH_TIMEOUT(host.channel.passwordProtected() && !host.channel.passwordBusy(), 10000);

        struct RawPeer final {
            std::unique_ptr<QSslSocket> socket;
            QByteArray buffer;
            bool encrypted = false;
            int passwordChallenges = 0;
            int pongReplies = 0;
        };
        TlsIdentity identity = TlsIdentity::create();
        std::vector<RawPeer> peers;
        peers.reserve(41);
        QTimer heartbeat;
        heartbeat.setInterval(2000);
        QObject::connect(&heartbeat, &QTimer::timeout, &host.channel, [&] {
            const auto data = QJsonDocument(QJsonObject{{"type", "ping"}}).toJson(QJsonDocument::Compact);
            QByteArray frame(4, '\0');
            qToBigEndian<quint32>(quint32(data.size()), frame.data());
            frame.append(data);
            for (auto& peer : peers)
                if (peer.socket && peer.socket->isEncrypted() && peer.passwordChallenges == 1)
                    peer.socket->write(frame);
        });
        heartbeat.start();
        const auto startPeer = [&](int index) {
            auto& peer = peers[static_cast<size_t>(index)];
            peer.socket = std::make_unique<QSslSocket>();
            auto* socket = peer.socket.get();
            socket->setSslConfiguration(identity.configuration());
            QObject::connect(socket, &QSslSocket::sslErrors, socket,
                [socket](const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
            QObject::connect(socket, &QSslSocket::encrypted, socket, [&, socket, index] {
                peers[static_cast<size_t>(index)].encrypted = true;
                const QJsonObject hello{
                    {"type", "hello"}, {"version", 1}, {"name", "Pending"},
                    {"available", true}, {"muted", false}, {"deafened", false},
                    {"avatar", "mossling"}, {"avatarId", "mossling"},
                    {"observer", false}, {"adaptiveAudio", true}, {"remoteOffers", true}};
                const auto data = QJsonDocument(hello).toJson(QJsonDocument::Compact);
                QByteArray frame(4, '\0');
                qToBigEndian<quint32>(quint32(data.size()), frame.data());
                frame.append(data);
                socket->write(frame);
            });
            QObject::connect(socket, &QSslSocket::readyRead, socket, [&, socket, index] {
                auto& raw = peers[static_cast<size_t>(index)];
                raw.buffer += socket->readAll();
                while (raw.buffer.size() >= 4) {
                    const auto size = qFromBigEndian<quint32>(raw.buffer.constData());
                    if (!size || size > 65536 || raw.buffer.size() < 4 + qsizetype(size)) return;
                    const auto message = QJsonDocument::fromJson(raw.buffer.mid(4, size)).object();
                    raw.buffer.remove(0, 4 + size);
                    if (message.value("type").toString() == "join"
                        && message.value("result").toString() == "password") ++raw.passwordChallenges;
                    if (message.value("type").toString() == "pong") ++raw.pongReplies;
                }
            });
            socket->connectToHostEncrypted(QStringLiteral("127.0.0.1"), host.channel.port());
        };
        peers.resize(40);
        for (int i = 0; i < 32; ++i) startPeer(i);
        QTRY_COMPARE_WITH_TIMEOUT(std::count_if(peers.begin(), peers.begin() + 32, [](const auto& peer) {
            return peer.encrypted && peer.socket->state() == QAbstractSocket::ConnectedState;
        }), 32, 10000);
        QTRY_COMPARE_WITH_TIMEOUT(std::count_if(peers.begin(), peers.begin() + 32, [](const auto& peer) {
            return peer.passwordChallenges == 1;
        }), 32, 10000);
        // Pending clients send the same two-second heartbeat as real clients.
        // Five replies keep the budget occupied beyond the eight-second idle timeout.
        QTRY_VERIFY_WITH_TIMEOUT(std::all_of(peers.begin(), peers.begin() + 32, [](const auto& peer) {
            return peer.pongReplies >= 5;
        }), 15000);
        QCOMPARE(std::count_if(peers.begin(), peers.begin() + 32, [](const auto& peer) {
            return peer.encrypted && peer.socket->state() == QAbstractSocket::ConnectedState
                && peer.passwordChallenges == 1;
        }), 32);

        for (int i = 32; i < 40; ++i) startPeer(i);
        QTRY_VERIFY_WITH_TIMEOUT(std::all_of(peers.begin() + 32, peers.end(), [](const auto& peer) {
            return peer.socket->state() == QAbstractSocket::UnconnectedState;
        }), 10000);
        QCOMPARE(std::count_if(peers.begin() + 32, peers.end(), [](const auto& peer) {
            return peer.passwordChallenges > 0;
        }), 0);
        for (int i = 0; i < 32; ++i) {
            QVERIFY(peers[size_t(i)].socket->isEncrypted());
            QCOMPARE(peers[size_t(i)].socket->state(), QAbstractSocket::ConnectedState);
        }

        peers[0].socket->disconnectFromHost();
        QTRY_COMPARE(peers[0].socket->state(), QAbstractSocket::UnconnectedState);
        peers.push_back({});
        startPeer(40);
        QTRY_VERIFY_WITH_TIMEOUT(peers[40].encrypted && peers[40].passwordChallenges == 1
            && peers[40].socket->state() == QAbstractSocket::ConnectedState, 10000);
        for (int i = 1; i < 32; ++i)
            QCOMPARE(peers[size_t(i)].socket->state(), QAbstractSocket::ConnectedState);
        for (auto& peer : peers) if (peer.socket) peer.socket->disconnectFromHost();
    }
    void sharedAddressAdmitsDistinctGuestsAndBoundsNotifications() {
        QTemporaryDir dir;
        qint64 now = 1000000;
        Device host(dir.filePath("host"), "Host", TlsIdentity::create(), [&] { return now; });
        QVERIFY(host.channel.listen(QHostAddress::LocalHost));
        int requests = 0;
        connect(&host.channel, &LocalChannel::channelEvent, &host.channel, [&](const QString& kind) {
            if (kind == "request") ++requests;
        });
        std::vector<std::unique_ptr<Device>> clients;
        for (int i = 0; i < 16; ++i) {
            auto client = std::make_unique<Device>(dir.filePath(QString::number(i)), "Guest");
            QVERIFY(client->join(host.channel));
            clients.push_back(std::move(client));
            QTRY_COMPARE(host.channel.requests().size(), i + 1);
            QCOMPARE(requests, std::min(i + 1, 3));
            QVERIFY(!clients.back()->channel.joined());
        }
        Device extra(dir.filePath("extra"), "Guest");
        QVERIFY(extra.join(host.channel));
        QTRY_VERIFY(extra.channel.status().contains("rejected"));
        QCOMPARE(host.channel.requests().size(), 16);
        QCOMPARE(requests, 3);
        QVERIFY(host.channel.decide(clients.back()->channel.ownId(), true));
        QTRY_VERIFY(clients.back()->channel.joined());
        QVERIFY(!clients.front()->channel.joined());
        now += 30000;
        QVERIFY(extra.join(host.channel));
        QTRY_COMPARE(host.channel.requests().size(), 16);
        QCOMPARE(requests, 4);
    }
    void invalidStorageAndAtomicWriteFailure() {
        QTemporaryDir dir;
        VoiceSession session(dir.filePath("prefs"));
        LocalChannel channel(session, dir.filePath("missing/approvals"), TlsIdentity::create());
        QVERIFY(!channel.setRequestsAllowed(false));
        QVERIFY(channel.requestsAllowed());
        QVERIFY(!channel.decide("bad", true));
        QFile broken(dir.filePath("broken")); QVERIFY(broken.open(QIODevice::WriteOnly));
        broken.write("{\"version\":1}"); broken.close();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, LocalChannel(session, broken.fileName(), TlsIdentity::create()));
    }
};
int main(int argc, char** argv) {
    qputenv("QT_SSL_USE_TEMPORARY_KEYCHAIN", "1");
#if defined(Q_OS_IOS)
    QGuiApplication application(argc, argv);
#else
    QCoreApplication application(argc, argv);
#endif
#if QT_CONFIG(process)
    const auto arguments = application.arguments();
    if (arguments.size() == 5 && arguments[1] == "--capacity-receivers") {
        const auto first = arguments[3].toInt(), count = arguments[4].toInt();
        if (first < 2 || count < 1 || first + count > 256) return 2;
        std::vector<int> heard(size_t(first + count)), missing(size_t(first + count));
        std::vector<std::unique_ptr<Device>> clients;
        // Controlled senders wait for real reception, not a 100 Hz rebuild of
        // every simulated client's roster. Coalesce arrivals per event turn.
        QTimer audioReport;
        audioReport.setSingleShot(true);
        const bool reportAudio = instrumentedTiming || qEnvironmentVariable("SQUAD_SOAK_PACING") == "delivery";
        QObject::connect(&audioReport, &QTimer::timeout, &audioReport, [&] {
            QJsonArray counts;
            for (int index = first; index < first + count; ++index)
                counts.append(QJsonObject{{"heard", heard[size_t(index)]}, {"missing", missing[size_t(index)]}});
            const auto bytes = QJsonDocument(QJsonObject{{"ok", true}, {"audio", counts}}).toJson(QJsonDocument::Compact);
            std::puts(bytes.constData()); std::fflush(stdout);
        });
        for (int index = first; index < first + count; ++index) {
            clients.push_back(std::make_unique<Device>(arguments[2] + "/" + QString::number(index),
                QString("Member %1").arg(index)));
            if (!clients.back()->session.setMuted(false)) return 1;
            QObject::connect(&clients.back()->channel, &LocalChannel::audioReceived, &clients.back()->channel,
                [&, index](const QString&, const QByteArray&, int gaps) {
                    ++heard[size_t(index)]; missing[size_t(index)] += gaps;
                    if (reportAudio && !audioReport.isActive()) audioReport.start();
                });
        }
        const auto report = [&](int serial, bool ok) {
            QJsonArray members;
            for (size_t i = 0; i < clients.size(); ++i) {
                const auto& channel = clients[i]->channel;
                const auto roster = channel.participants();
                members.append(QJsonObject{{"id", channel.ownId()}, {"joined", channel.joined()},
                    {"members", roster.size()}, {"bitrate", channel.receiveAudioBitrate()},
                    {"unmuted", !roster.isEmpty() && std::all_of(roster.begin(), roster.end(), [](const auto& member) {
                        return !member.toMap().value("muted").toBool();
                    })}, {"heard", heard[size_t(first) + i]}, {"missing", missing[size_t(first) + i]}});
            }
            const auto bytes = QJsonDocument(QJsonObject{{"serial", serial}, {"ok", ok}, {"clients", members},
                {"cpu", double(std::clock()) * 1000.0 / CLOCKS_PER_SEC}}).toJson(QJsonDocument::Compact);
            std::puts(bytes.constData()); std::fflush(stdout);
        };
        report(0, true);
        const auto packet = voicePacket();
        const auto result = controlledProcess(application, [&](const QJsonObject& request) {
            const auto operation = request.value("operation").toString();
            bool ok = true;
            for (size_t i = 0; i < clients.size(); ++i) {
                auto& client = *clients[i];
                if (operation == "join") {
                    ok &= client.channel.join(request.value("host").toString(),
                        "127.0.0.1", quint16(request.value("port").toInt()));
                    // Measure established capacity separately from the bounded
                    // simultaneous admission budget covered by its own test.
                    ok &= waitForEvents(&client.channel, &LocalChannel::stateChanged,
                        [&] { return client.channel.joined(); }, 5000);
                }
                else if (operation == "send" && int(i) + first == request.value("source").toInt()) ok &= client.channel.sendAudio(packet);
                else if (operation == "leave" && int(i) + first < request.value("before").toInt()) ok &= client.channel.leave();
                else if (operation == "reset") { heard[size_t(first) + i] = 0; missing[size_t(first) + i] = 0; }
            }
            report(request.value("serial").toInt(), ok);
        });
        clients.clear();
        qInfo() << "Capacity receiver devices closed";
        return result;
    }
    if (arguments.size() == 3 && arguments[1] == "--capacity-host") {
        QLoggingCategory::setFilterRules(QStringLiteral("squadspeak.media.sender.debug=true"));
        Device host(arguments[2], "Host");
        if (!host.listenWithUdp() || !host.channel.setScreenSharing(true)) return 1;
        const auto endpoint = QJsonDocument(QJsonObject{{"id", host.channel.ownId()}, {"port", host.channel.port()}})
            .toJson(QJsonDocument::Compact);
        std::puts(endpoint.constData()); std::fflush(stdout);
        return controlledProcess(application);
    }
#endif
    // Qt's asynchronous DNS results rely on aboutToQuit and deferred deletion.
    // Run the fixture inside the application loop so it gets normal shutdown.
    QTimer::singleShot(0, &application, [&] {
        ChannelTests tests;
        application.exit(QTest::qExec(&tests, argc, argv));
    });
    return application.exec();
}
#include "channel_tests.moc"
