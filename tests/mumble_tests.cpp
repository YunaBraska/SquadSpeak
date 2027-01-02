#include "local_channel.hpp"
#include "voice_mixer.hpp"
#include "teamspeak_bridge/teamspeak_bridge.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonDocument>
#include <QSignalSpy>
#include <QSslSocket>
#include <QSslServer>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>
#include <QUrl>
#include <QtEndian>
#include <algorithm>
#include <cmath>
#include <memory>
#include <numbers>
#include <optional>
#include <vector>
#include <opus.h>

namespace {
// Minimal independent protocol peer for configuring and observing the real
// server. The application adapter is never substituted by the test fixture.
QByteArray varint(quint64 value) {
    QByteArray bytes;
    do { const auto part = quint8(value & 127); value >>= 7; bytes.append(char(part | (value ? 128 : 0))); } while (value);
    return bytes;
}
QByteArray number(int field, quint64 value) { return varint(quint64(field) << 3) + varint(value); }
QByteArray bytes(int field, const QByteArray& value) { return varint((quint64(field) << 3) | 2) + varint(value.size()) + value; }
QMap<int, QVariant> fields(const QByteArray& data) {
    QMap<int, QVariant> result;
    qsizetype cursor = 0;
    const auto read = [&]() {
        quint64 value = 0;
        for (int shift = 0; shift < 64 && cursor < data.size(); shift += 7) {
            const auto byte = quint8(data[cursor++]); value |= quint64(byte & 127) << shift;
            if (!(byte & 128)) return value;
        }
        cursor = data.size(); return quint64(0);
    };
    while (cursor < data.size()) {
        const auto tag = read();
        if (!tag) break;
        if ((tag & 7) == 0) result[int(tag >> 3)] = qulonglong(read());
        else if ((tag & 7) == 2) {
            const auto length = read();
            if (length > quint64(data.size() - cursor)) break;
            result[int(tag >> 3)] = data.mid(cursor, qsizetype(length)); cursor += qsizetype(length);
        } else if ((tag & 7) == 1) cursor += 8;
        else if ((tag & 7) == 5) cursor += 4;
        else break;
    }
    return result;
}
QByteArray voiceNumber(quint32 value) {
    if (value < 128) return QByteArray(1, char(value));
    if (value < 16384) return QByteArray(1, char(0x80 | (value >> 8))) + char(value);
    if (value < 2097152) return QByteArray(1, char(0xc0 | (value >> 16))) + char(value >> 8) + char(value);
    return QByteArray(1, char(0xe0 | (value >> 24))) + char(value >> 16) + char(value >> 8) + char(value);
}
std::optional<QPair<quint32, qsizetype>> readVoiceNumber(const QByteArray& packet, qsizetype offset) {
    if (offset >= packet.size()) return {};
    const auto first = quint8(packet[offset++]);
    int count = 1;
    quint32 value = first;
    if (first & 0x80) {
        if ((first & 0xc0) == 0x80) { value = first & 0x3f; count = 2; }
        else if ((first & 0xe0) == 0xc0) { value = first & 0x1f; count = 3; }
        else if ((first & 0xf0) == 0xe0) { value = first & 0x0f; count = 4; }
        else return {};
    }
    for (int i = 1; i < count; ++i) {
        if (offset >= packet.size()) return {};
        value = (value << 8) | quint8(packet[offset++]);
    }
    return qMakePair(value, offset);
}
QByteArray voicePacket(quint32 sequence, const QByteArray& opus, bool final = false) {
    const auto size = quint32(opus.size()) | (final ? 0x2000 : 0);
    return QByteArray(1, char(4 << 5)) + voiceNumber(sequence) + voiceNumber(size) + opus;
}
QByteArray opusFrame(int samples, int tone = 440) {
    int error = OPUS_OK;
    auto* encoder = opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &error);
    if (!encoder || error != OPUS_OK) return {};
    std::vector<float> pcm(static_cast<size_t>(samples), 0.0f);
    for (int i = 0; i < samples; ++i)
        pcm[size_t(i)] = float(0.1 * std::sin(2 * std::numbers::pi * tone * i / 48000));
    QByteArray encoded(1275, Qt::Uninitialized);
    const auto length = opus_encode_float(encoder, pcm.data(), samples,
        reinterpret_cast<unsigned char*>(encoded.data()), opus_int32(encoded.size()));
    opus_encoder_destroy(encoder);
    if (length <= 0) return {};
    encoded.resize(length);
    return encoded;
}
struct DecodedVoice final { quint32 session = 0; quint32 sequence = 0; QByteArray opus; bool final = false; };
std::optional<DecodedVoice> decodeVoice(const QByteArray& packet, bool serverToClient) {
    if (packet.isEmpty() || (quint8(packet[0]) >> 5) != 4) return {};
    qsizetype offset = 1;
    quint32 session = 0;
    if (serverToClient) {
        const auto read = readVoiceNumber(packet, offset);
        if (!read) return {};
        session = read->first; offset = read->second;
    }
    const auto sequence = readVoiceNumber(packet, offset);
    if (!sequence) return {};
    offset = sequence->second;
    const auto length = readVoiceNumber(packet, offset);
    if (!length) return {};
    offset = length->second;
    const auto size = length->first & 0x1fff;
    if (size > quint32(packet.size() - offset) || offset + size != packet.size()) return {};
    return DecodedVoice{session, sequence->first, packet.mid(offset, size), bool(length->first & 0x2000)};
}
class ProtocolPeer final : public QObject {
public:
    QSslSocket socket;
    QByteArray pending;
    QList<QPair<int, QByteArray>> received;
    QMap<quint32, QMap<int, QVariant>> users;
    QMap<QString, quint32> channels;
    quint32 own = 0;
    bool synced = false;
    ProtocolPeer() {
        connect(&socket, &QSslSocket::sslErrors, &socket, [this](const QList<QSslError>& errors) { socket.ignoreSslErrors(errors); });
        connect(&socket, &QSslSocket::readyRead, this, [this] {
            pending += socket.readAll();
            while (pending.size() >= 6) {
                const auto type = qFromBigEndian<quint16>(pending.constData());
                const auto length = qFromBigEndian<quint32>(pending.constData() + 2);
                if (length > 1024 * 1024) { socket.abort(); return; }
                if (pending.size() < length + 6) return;
                const auto message = pending.mid(6, length); pending.remove(0, length + 6);
                received.append({type, message}); if (received.size() > 512) received.removeFirst();
                const auto data = fields(message);
                if (type == 5) { own = data.value(1).toUInt(); synced = true; }
                if (type == 7 && data.contains(1) && data.contains(3)) channels[QString::fromUtf8(data.value(3).toByteArray())] = data.value(1).toUInt();
                if (type == 9 && data.contains(1)) for (auto it = data.cbegin(); it != data.cend(); ++it) users[data.value(1).toUInt()][it.key()] = it.value();
                if (type == 8) users.remove(data.value(1).toUInt());
            }
        });
    }
    bool open(const QString& address, const QString& user, const QString& password) {
        const QUrl endpoint("mumble://" + address);
        QTimer retry;
        connect(&retry, &QTimer::timeout, &socket, [&] {
            if (socket.state() == QAbstractSocket::UnconnectedState) socket.connectToHostEncrypted(endpoint.host(), quint16(endpoint.port()));
        });
        socket.connectToHostEncrypted(endpoint.host(), quint16(endpoint.port()));
        retry.start(100);
        const auto connected = QTest::qWaitFor([&] { return socket.isEncrypted(); }, 15000);
        retry.stop();
        if (!connected) return false;
        send(0, number(1, 0x010400) + bytes(2, "Independent Mumble test peer"));
        send(2, bytes(1, user.toUtf8()) + bytes(2, password.toUtf8()) + number(5, 1));
        return QTest::qWaitFor([&] { return synced; }, 10000);
    }
    bool send(quint16 type, const QByteArray& payload) {
        if (!socket.isEncrypted() || payload.size() > 1024 * 1024) return false;
        QByteArray packet(6, Qt::Uninitialized);
        qToBigEndian(type, packet.data()); qToBigEndian(quint32(payload.size()), packet.data() + 2);
        packet += payload;
        return socket.write(packet) == packet.size();
    }
    bool createChannel(const QString& name, quint32 parent) {
        send(7, number(2, parent) + bytes(3, name.toUtf8()));
        return QTest::qWaitFor([&] { return channels.contains(name); }, 5000);
    }
    bool move(quint32 channel) {
        send(9, number(5, channel));
        return QTest::qWaitFor([&] { return users.value(own).value(5).toUInt() == channel; }, 5000);
    }
    quint32 sessionNamed(const QString& name) const {
        for (auto it = users.cbegin(); it != users.cend(); ++it)
            if (QString::fromUtf8(it.value().value(3).toByteArray()) == name) return it.key();
        return 0;
    }
    QString certificateHash(quint32 session) const {
        return QString::fromUtf8(users.value(session).value(15).toByteArray());
    }
    bool hasText(const QString& text) const {
        return std::any_of(received.cbegin(), received.cend(), [&](const auto& item) {
            return item.first == 11 && QString::fromUtf8(fields(item.second).value(5).toByteArray()) == text;
        });
    }
    bool sendChannelText(quint32 channel, const QString& text) {
        return send(11, number(3, channel) + bytes(5, text.toUtf8()));
    }
    bool sendPrivateText(quint32 session, const QString& text) {
        return send(11, number(2, session) + bytes(5, text.toUtf8()));
    }
    bool sendVoice(quint32 sequence, const QByteArray& opus, bool final = false) {
        return send(1, voicePacket(sequence, opus, final));
    }
    quint32 goodPacketsFrom(quint32 session) const {
        for (auto it = received.crbegin(); it != received.crend(); ++it) {
            if (it->first != 22) continue;
            const auto stats = fields(it->second);
            if (stats.value(1).toUInt() == session && stats.contains(4))
                return fields(stats.value(4).toByteArray()).value(1).toUInt();
        }
        return 0;
    }
    bool waitForGoodPackets(quint32 session, quint32 minimum, int timeoutMs = 10000) {
        QTimer polling;
        polling.setInterval(500);
        connect(&polling, &QTimer::timeout, this, [this, session] {
            send(22, number(1, session) + number(2, 1));
        });
        polling.start();
        send(22, number(1, session) + number(2, 1));
        const auto okay = QTest::qWaitFor([&] { return goodPacketsFrom(session) >= minimum; }, timeoutMs);
        polling.stop();
        return okay;
    }
    QList<DecodedVoice> voiceFrom(quint32 session) const {
        QList<DecodedVoice> result;
        for (const auto& item : received) if (item.first == 1) {
            const auto decoded = decodeVoice(item.second, true);
            if (decoded && decoded->session == session) result.append(*decoded);
        }
        return result;
    }
    bool acl(quint32 channel, const QByteArray& token = {}, quint32 denied = 4, quint32 granted = 0) {
        QByteArray list = bytes(4, bytes(5, "all") + number(7, denied) + number(6, granted));
        if (!token.isEmpty()) list += bytes(4, bytes(5, "#" + token) + number(6, 4));
        send(13, number(1, channel) + number(2, 1) + list);
        const auto before = received.size();
        send(13, number(1, channel) + number(5, 1));
        const auto accepted = QTest::qWaitFor([&] {
            for (int i = before; i < received.size(); ++i) if (received[i].first == 13 && fields(received[i].second).value(1).toUInt() == channel) return true;
            return false;
        }, 5000);
        if (!accepted) for (int i = before; i < received.size(); ++i) qWarning() << received[i].first << fields(received[i].second);
        return accepted;
    }
};
struct Peer final {
    VoiceSession session;
    LocalChannel channel;
    Peer(const QString& path, const QString& name, const TlsIdentity& identity)
        : session(path + ".ini"), channel(session, path + ".json", identity) {
        session.setUserName(name); session.setPushToTalk(false);
        session.setAudioReadiness(true, true); session.setMuted(false); session.setDeafened(false);
    }
};
QVariantMap channelNamed(const LocalChannel& client, const QString& name) {
    for (const auto& value : client.savedChannels()) if (value.toMap().value("protocol") == "mumble" && value.toMap().value("name") == name) return value.toMap();
    return {};
}
QString memberNamed(const LocalChannel& client, const QString& name) {
    for (const auto& value : client.participants()) if (value.toMap().value("name") == name) return value.toMap().value("id").toString();
    return {};
}
}

class MumbleTests final : public QObject {
    Q_OBJECT
    QString endpoint = qEnvironmentVariable("SQUAD_MUMBLE_ENDPOINT");
    QString password = qEnvironmentVariable("SQUAD_MUMBLE_PASSWORD");
    ProtocolPeer admin;
private slots:
    void initTestCase() {
        QVERIFY2(!endpoint.isEmpty() && !password.isEmpty(), "Run this suite through tests/mumble_server.py.");
        QVERIFY2(admin.open(endpoint, "SuperUser", password), qPrintable(admin.socket.errorString()));
        QVERIFY(admin.createChannel("Lounge", 0));
        QVERIFY(admin.acl(0, {}, 8));
        QVERIFY(admin.acl(admin.channels.value("Lounge"), {}, 0, 8));
        QVERIFY(admin.createChannel("Studio", admin.channels.value("Lounge")));
        QVERIFY(admin.createChannel("Token", 0)); QVERIFY(admin.acl(admin.channels.value("Token"), "open-sesame"));
        QVERIFY(admin.createChannel("Private", 0)); QVERIFY(admin.acl(admin.channels.value("Private")));
    }
    void externalPresenceSoundsTrackOnlyTheJoinedChannel() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        const auto identity = TlsIdentity::create();
        Peer a(directory.filePath("presence-a"), "Presence A", identity);
        Peer b(directory.filePath("presence-b"), "Presence B", TlsIdentity::create());
        Peer nativeHost(directory.filePath("presence-native-host"), "Native chat host", TlsIdentity::create());
        QVERIFY(nativeHost.channel.listen(QHostAddress::LocalHost));
        QVERIFY(nativeHost.channel.decide(a.channel.ownId(), true));
        QSignalSpy eventsA(&a.channel, &LocalChannel::channelEvent);
        QSignalSpy eventsB(&b.channel, &LocalChannel::channelEvent);

        QVERIFY(a.channel.addMumble(endpoint, password));
        QTRY_VERIFY_WITH_TIMEOUT(a.channel.joined(), 10000);
        const auto lounge = a.channel.joinedHostId();
        QVERIFY(!lounge.isEmpty());
        QVERIFY(a.channel.joinedExternalVoice());
        QVERIFY(a.channel.openChat(nativeHost.channel.ownId(), "127.0.0.1", nativeHost.channel.port()));
        QTRY_VERIFY_WITH_TIMEOUT(a.channel.chatReady(), 5000);
        QVERIFY(a.channel.joinedExternalVoice());
        QVERIFY(a.channel.joined());
        QVERIFY(b.channel.addMumble(endpoint, password));
        QTRY_VERIFY_WITH_TIMEOUT(b.channel.joined(), 10000);
        QCOMPARE(b.channel.joinedHostId(), lounge);
        QCOMPARE(eventsB.count(), 1);
        QCOMPARE(eventsB.at(0).at(0).toString(), QString("join"));
        QTRY_VERIFY_WITH_TIMEOUT(!memberNamed(a.channel, "Presence B").isEmpty(), 5000);
        QCOMPARE(eventsA.count(), 2);
        QCOMPARE(eventsA.at(0).at(0).toString(), QString("join"));
        QCOMPARE(eventsA.at(1).at(0).toString(), QString("memberJoin"));
        QCOMPARE(eventsA.at(1).at(1).toString(), QString("Presence B joined."));
        QVERIFY(b.channel.messages().isEmpty());
        QCOMPARE(b.channel.notices().size(), 1);
        QVERIFY(a.channel.messages().isEmpty());
        QVERIFY(a.channel.notices().isEmpty()); // The selected native chat has no voice changes.

        const auto beforePresence = eventsA.count();
        quint32 bSession = 0;
        QTRY_VERIFY((bSession = admin.sessionNamed("Presence B")) != 0);
        QVERIFY(admin.send(9, number(1, bSession) + number(6, 1)));
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            for (const auto& participant : a.channel.participants())
                if (participant.toMap().value("name") == "Presence B") return participant.toMap().value("muted").toBool();
            return false;
        }(), 5000);
        QCOMPARE(eventsA.count(), beforePresence);
        QVERIFY(admin.send(9, number(1, bSession) + number(6, 0)));

        const auto beforeNoOpA = eventsA.count();
        const auto beforeNoOpB = eventsB.count();
        QVERIFY(a.channel.joinSaved(lounge));
        QVERIFY(b.channel.joinSaved(lounge));
        QCOMPARE(eventsA.count(), beforeNoOpA);
        QCOMPARE(eventsB.count(), beforeNoOpB);

        const auto studio = channelNamed(a.channel, "Studio").value("id").toString();
        QVERIFY(!studio.isEmpty());
        const auto privateChannel = channelNamed(a.channel, "Private").value("id").toString();
        QVERIFY(!privateChannel.isEmpty());
        const auto beforeFailedMove = eventsB.count();
        QVERIFY(b.channel.joinSaved(privateChannel));
        QTRY_VERIFY_WITH_TIMEOUT(b.channel.passwordRequired(), 5000);
        QCOMPARE(b.channel.joinedHostId(), lounge);
        QCOMPARE(eventsB.count(), beforeFailedMove);
        QVERIFY(b.channel.joinSaved(studio));
        QTRY_COMPARE_WITH_TIMEOUT(b.channel.joinedHostId(), studio, 10000);
        QCOMPARE(eventsB.count(), 3);
        QCOMPARE(eventsB.at(1).at(0).toString(), QString("leave"));
        QCOMPARE(eventsB.at(1).at(1).toString(), QString("Presence B left."));
        QCOMPARE(eventsB.at(2).at(0).toString(), QString("join"));
        QTRY_COMPARE_WITH_TIMEOUT(eventsA.count(), 3, 5000);
        QCOMPARE(eventsA.at(2).at(0).toString(), QString("memberLeave"));

        QVERIFY(admin.createChannel("Presence side", 0));
        const auto side = admin.channels.value("Presence side");
        QVERIFY(side != 0);
        QVERIFY(admin.acl(side, {}, 0, 8));
        QString sideId;
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            sideId = channelNamed(a.channel, "Presence side").value("id").toString();
            return !sideId.isEmpty();
        }(), 5000);
        QVERIFY(b.channel.joinSaved(sideId));
        QTRY_COMPARE_WITH_TIMEOUT(b.channel.joinedHostId(), sideId, 10000);
        QCOMPARE(eventsB.count(), 5);
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            const auto members = channelNamed(a.channel, "Presence side").value("members").toList();
            for (const auto& member : members)
                if (member.toMap().value("name") == "Presence B") return true;
            return false;
        }(), 5000);
        QCOMPARE(eventsA.count(), 3);
        QVERIFY(a.channel.openSavedChat(sideId));
        QVERIFY(a.channel.notices().isEmpty());

        QVERIFY(b.channel.joinSaved(lounge));
        QTRY_COMPARE_WITH_TIMEOUT(b.channel.joinedHostId(), lounge, 10000);
        QCOMPARE(eventsB.count(), 7);
        QTRY_COMPARE_WITH_TIMEOUT(eventsA.count(), 4, 5000);
        QCOMPARE(eventsA.at(3).at(0).toString(), QString("memberJoin"));
        QCOMPARE(a.channel.notices().size(), 1);
        QCOMPARE(a.channel.notices().first().toMap().value("event").toMap().value("kind").toString(), QString("left"));
        QVERIFY(a.channel.openSavedChat(lounge));
        QVERIFY(a.channel.messages().isEmpty());
        QCOMPARE(a.channel.notices().size(), 4);
        const auto beforeLeave = eventsA.count();
        QVERIFY(b.channel.leave());
        QCOMPARE(eventsB.count(), 8);
        QCOMPARE(eventsB.at(7).at(0).toString(), QString("leave"));
        QTRY_COMPARE_WITH_TIMEOUT(eventsA.count(), beforeLeave + 1, 5000);
        QCOMPARE(eventsA.at(4).at(0).toString(), QString("memberLeave"));
        QCOMPARE(a.channel.notices().size(), 5);
        QVERIFY(a.channel.leave());
        QCOMPARE(eventsA.count(), 6);
        QCOMPARE(eventsA.at(5).at(0).toString(), QString("leave"));
        QCOMPARE(a.channel.notices().size(), 6);
        QVERIFY(a.channel.messages().isEmpty());
        QVERIFY(b.channel.messages().isEmpty());
    }
    void passwordDirectoryIdentityAndRepeatJoin() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        const auto identity = TlsIdentity::create();
        QString saved, remoteId, certificateHash;
        quint32 remoteSession = 0;
        {
            Peer client(directory.filePath("a"), "Mumble A", identity);
            QVERIFY(client.channel.openAddress(endpoint));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.passwordRequired(), 10000);
            QVERIFY(client.channel.submitPassword("incorrect-server-password", false));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.passwordRequired(), 10000);
            QVERIFY(client.channel.submitPassword(password, true));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.joined(), 10000);
            // ServerSync reports root permissions, not those of the default
            // channel. Root is moderated, but the initial Lounge allows speech.
            QCOMPARE(client.channel.joinedHostId(), channelNamed(client.channel, "Lounge").value("id").toString());
            QCOMPARE(channelNamed(client.channel, "Lounge").value("ownerName").toString(), QString("SquadSpeak E2E"));
            QTRY_VERIFY_WITH_TIMEOUT(client.channel.sendAudio(opusFrame(960, 440)), 3000);
            QVERIFY(client.channel.sendAudio({}));
            QTRY_VERIFY_WITH_TIMEOUT((remoteSession = admin.sessionNamed("Mumble A")) != 0, 5000);
            certificateHash = admin.certificateHash(remoteSession);
            QVERIFY(!certificateHash.isEmpty());
            QTRY_VERIFY(!channelNamed(client.channel, "Studio").isEmpty());
            const auto studio = channelNamed(client.channel, "Studio");
            QCOMPARE(studio.value("parent"), channelNamed(client.channel, "Lounge").value("id"));
            saved = studio.value("id").toString();
            QVERIFY(client.channel.joinSaved(saved)); QTRY_COMPARE(client.channel.joinedHostId(), saved);
            remoteId = client.channel.ownId();
            const auto count = admin.users.size();
            QVERIFY(client.channel.joinSaved(saved));
            QCOMPARE(admin.users.size(), count);
            QVERIFY(client.channel.leave()); QTRY_VERIFY(!client.channel.joined());
            QTRY_VERIFY_WITH_TIMEOUT(!admin.users.contains(remoteSession), 5000);
        }
        Peer restored(directory.filePath("a"), "Mumble A", identity);
        QVERIFY(restored.channel.joinSaved(saved));
        QTRY_COMPARE_WITH_TIMEOUT(restored.channel.joinedHostId(), saved, 10000);
        QTRY_VERIFY(restored.channel.joined());
        QCOMPARE(restored.channel.ownId(), remoteId);
        quint32 restoredSession = 0;
        QTRY_VERIFY_WITH_TIMEOUT((restoredSession = admin.sessionNamed("Mumble A")) != 0, 5000);
        QCOMPARE(admin.certificateHash(restoredSession), certificateHash);
        QVERIFY(restored.channel.leave());
        QTRY_VERIFY_WITH_TIMEOUT(!admin.users.contains(restoredSession), 5000);
        QFile state(directory.filePath("a.json")); QVERIFY(state.open(QIODevice::ReadOnly));
        const auto savedState = state.readAll(); QVERIFY(!savedState.contains(password.toUtf8()));
        QVERIFY(savedState.contains("mumblePins"));
    }
    void localMuteIsDistinctFromServerSpeakingRestriction() {
        QTemporaryDir directory;
        bool deniedDuringJoin = false;
        Peer client(directory.filePath("mute"), "Muted client", TlsIdentity::create());
        const auto watchJoin = connect(&client.channel, &LocalChannel::stateChanged, &client.channel, [&] {
            deniedDuringJoin |= client.channel.status().contains("Speaking is not allowed");
        });
        QVERIFY(client.session.setMuted(true));
        QVERIFY(client.channel.addMumble(endpoint, password));
        QTRY_VERIFY(client.channel.joined());
        quint32 session = 0;
        QTRY_VERIFY((session = admin.sessionNamed("Muted client")) != 0);
        QTRY_VERIFY(admin.users.value(session).value(9).toBool());
        disconnect(watchJoin);
        QVERIFY(!deniedDuringJoin);
        QVERIFY2(client.channel.status().isEmpty(), qPrintable(client.channel.status()));
        QVERIFY(admin.send(9, number(1, session) + number(6, 1)));
        QTRY_VERIFY(client.channel.status().contains("Speaking is not allowed"));
        // The server must see local unmute even while its own restriction still applies.
        QVERIFY(client.session.setMuted(false));
        QTRY_VERIFY(!admin.users.value(session).value(9, true).toBool());
        QVERIFY(admin.users.value(session).value(6).toBool());
        QVERIFY(client.channel.status().contains("Speaking is not allowed"));
        QVERIFY(!client.channel.sendAudio(opusFrame(960, 440)));
        QVERIFY(client.session.setMuted(true));
        QTRY_VERIFY(admin.users.value(session).value(9).toBool());
        QVERIFY(admin.send(9, number(1, session) + number(6, 0)));
        QTRY_VERIFY(client.channel.status().isEmpty());
        QVERIFY(client.session.muted());
        QVERIFY(!client.channel.sendAudio(opusFrame(960, 440)));
        QVERIFY(client.channel.leave());
    }
    void localMuteDoesNotEditARegisteredMumbleProfile() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        Peer client(directory.filePath("account"), "Account", TlsIdentity::create());
        QVERIFY(client.session.setAvatar("courier"));
        QVERIFY(client.channel.addMumble(endpoint, password));
        QTRY_VERIFY(client.channel.joined());
        quint32 session = 0;
        QTRY_VERIFY((session = admin.sessionNamed("Account")) != 0);
        // An unregistered guest advertises an avatar in a session-only comment.
        QTRY_VERIFY(admin.users.value(session).value(14).toByteArray().contains("courier"));
        QVERIFY(admin.send(9, number(1, session) + number(4, 0)));
        QTRY_VERIFY(admin.users.value(session).value(4).toUInt() > 0);
        QVERIFY(admin.send(9, number(1, session) + bytes(14, "")));
        QTRY_VERIFY(admin.users.value(session).value(14).toByteArray().isEmpty());
        // Wait for the client to receive the account and comment changes in wire order.
        QVERIFY(admin.sendChannelText(admin.channels.value("Lounge"), "Registered"));
        QTRY_VERIFY(!client.channel.messages().isEmpty());
        QVERIFY(client.session.setAvatar("coral-diver"));
        QVERIFY(client.session.setMuted(true));
        QTRY_VERIFY(admin.users.value(session).value(9).toBool());
        QVERIFY(admin.users.value(session).value(14).toByteArray().isEmpty());
        QVERIFY(client.channel.leave());
    }
    void changedServerKeyFailsBeforeAuthentication() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        const auto identity = TlsIdentity::create();
        const auto path = directory.filePath("pinned");
        QString saved, server;
        {
            Peer first(path, "Pin original", identity);
            QVERIFY(first.channel.addMumble(endpoint, password));
            QTRY_VERIFY(first.channel.joined());
            saved = first.channel.joinedHostId();
            for (const auto& entry : first.channel.savedChannels())
                if (entry.toMap().value("id") == saved) server = entry.toMap().value("deviceId").toString();
            QVERIFY(!server.isEmpty());
            QVERIFY(first.channel.leave());
            QTRY_COMPARE(admin.sessionNamed("Pin original"), quint32(0));
        }
        QFile file(path + ".json"); QVERIFY(file.open(QIODevice::ReadOnly));
        auto state = QJsonDocument::fromJson(file.readAll()).object(); file.close();
        auto security = state.value("security").toObject();
        auto pins = security.value("mumblePins").toObject();
        QVERIFY(pins.contains(server)); pins.insert(server, QString(64, '0'));
        security.insert("mumblePins", pins); state.insert("security", security);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        QVERIFY(file.write(QJsonDocument(state).toJson()) > 0); file.close();
        Peer rejected(path, "Must not authenticate", identity);
        QVERIFY(rejected.channel.joinSaved(saved));
        QTRY_VERIFY_WITH_TIMEOUT(rejected.channel.status().contains("key changed"), 10000);
        QVERIFY(!rejected.channel.joined());
        QCOMPARE(admin.sessionNamed("Must not authenticate"), quint32(0));
    }
    void changedServerKeyDoesNotReceiveClientCertificate_data() {
        QTest::addColumn<int>("protocol");
        QTest::addColumn<bool>("addressEntry");
        QTest::newRow("TLS1.2-adapter") << int(QSsl::TlsV1_2) << false;
        QTest::newRow("TLS1.3-adapter") << int(QSsl::TlsV1_3) << false;
        QTest::newRow("TLS1.2-address") << int(QSsl::TlsV1_2) << true;
        QTest::newRow("TLS1.3-address") << int(QSsl::TlsV1_3) << true;
    }
    void changedServerKeyDoesNotReceiveClientCertificate() {
        QFETCH(int, protocol);
        QFETCH(bool, addressEntry);
        const auto serverIdentity = TlsIdentity::create();
        auto configuration = serverIdentity.configuration();
        configuration.setProtocol(QSsl::SslProtocol(protocol));
        configuration.setPeerVerifyMode(QSslSocket::QueryPeer);
        QSslServer server;
        server.setSslConfiguration(configuration);
        bool handshakeFinished = false;
        bool certificateReceived = false;
        connect(&server, &QSslServer::peerVerifyError, &server,
            [&](QSslSocket* socket, const QSslError&) {
                certificateReceived |= !socket->peerCertificate().isNull();
            });
        connect(&server, &QSslServer::sslErrors, &server,
            [](QSslSocket* socket, const QList<QSslError>& errors) { socket->ignoreSslErrors(errors); });
        connect(&server, &QSslServer::errorOccurred, &server,
            [&](QSslSocket* socket, QAbstractSocket::SocketError) {
                certificateReceived |= !socket->peerCertificate().isNull();
                handshakeFinished = true;
            });
        connect(&server, &QSslServer::pendingConnectionAvailable, &server, [&] {
            auto* socket = qobject_cast<QSslSocket*>(server.nextPendingConnection());
            certificateReceived |= socket && !socket->peerCertificate().isNull();
            handshakeFinished = true;
        });
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const auto address = QString("127.0.0.1:%1").arg(server.serverPort());
        if (addressEntry) {
            QTemporaryDir directory;
            const auto path = directory.filePath("known-server");
            const auto identity = TlsIdentity::create();
            QString serverId;
            {
                Peer first(path, "First use", identity);
                QVERIFY(first.channel.addMumble(address));
                QTRY_VERIFY_WITH_TIMEOUT(handshakeFinished, 5000);
                QVERIFY(certificateReceived);
                for (const auto& row : first.channel.savedChannels())
                    if (row.toMap().value("protocol") == "mumble") serverId = row.toMap().value("deviceId").toString();
                QVERIFY(!serverId.isEmpty());
            }
            QFile file(path + ".json"); QVERIFY(file.open(QIODevice::ReadOnly));
            auto state = QJsonDocument::fromJson(file.readAll()).object(); file.close();
            auto security = state.value("security").toObject();
            security.insert("mumblePins", QJsonObject{{serverId, QString(64, '0')}});
            state.insert("security", security);
            QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
            QVERIFY(file.write(QJsonDocument(state).toJson()) > 0); file.close();
            handshakeFinished = false; certificateReceived = false;
            Peer rejected(path, "Known server", identity);
            QVERIFY(rejected.channel.openAddress(address));
            QTRY_VERIFY_WITH_TIMEOUT(handshakeFinished, 5000);
            QVERIFY(!certificateReceived);
            QTRY_VERIFY_WITH_TIMEOUT(rejected.channel.status().contains("key changed"), 5000);
            return;
        }
        const auto options = QJsonDocument(QJsonObject{
            {"address", address},
            {"name", "Private identity"}, {"password", "must-not-be-sent"},
            {"identityPem", QString::fromUtf8(TlsIdentity::create().pem())},
            {"serverKey", QString(64, '0')}
        }).toJson(QJsonDocument::Compact);
        std::unique_ptr<void, decltype(&ss_ts_close)> handle(
            ss_mumble_open(reinterpret_cast<const uint8_t*>(options.constData()), size_t(options.size())), ss_ts_close);
        QVERIFY(handle);
        QJsonObject failure;
        QTRY_VERIFY_WITH_TIMEOUT(([&] {
            QByteArray packet(4096, Qt::Uninitialized);
            const auto size = ss_ts_next(handle.get(), reinterpret_cast<uint8_t*>(packet.data()), size_t(packet.size()));
            if (size > 1 && packet.front() == 1)
                failure = QJsonDocument::fromJson(packet.mid(1, size - 1)).object();
            return failure.value("type") == "closed";
        })(), 10000);
        QVERIFY(failure.value("message").toString().contains("key changed"));
        QTRY_VERIFY_WITH_TIMEOUT(handshakeFinished, 5000);
        QVERIFY(!certificateReceived);
    }
    void hostnameUsesAReachableResolvedAddress() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        Peer client(directory.filePath("dns"), "DNS client", TlsIdentity::create());
        QVERIFY(client.channel.addMumble("localhost:" + endpoint.section(':', -1), password));
        QTRY_VERIFY2_WITH_TIMEOUT(client.channel.joined(), qPrintable(client.channel.status()), 10000);
        QVERIFY(client.channel.leave());
    }
    void channelPermissionsAndSavedAccessToken() {
        QTemporaryDir directory; const auto identity = TlsIdentity::create();
        QString tokenChannel;
        {
            Peer client(directory.filePath("a"), "Mumble token", identity);
            QVERIFY(client.channel.addMumble(endpoint, password)); QTRY_VERIFY(client.channel.joined());
            const auto current = client.channel.joinedHostId();
            const auto blocked = channelNamed(client.channel, "Private").value("id").toString();
            QVERIFY(!blocked.isEmpty()); QVERIFY(client.channel.joinSaved(blocked));
            QTRY_VERIFY(client.channel.passwordRequired()); QCOMPARE(client.channel.joinedHostId(), current);
            tokenChannel = channelNamed(client.channel, "Token").value("id").toString();
            QVERIFY(client.channel.joinSaved(tokenChannel)); QTRY_VERIFY(client.channel.passwordRequired());
            QVERIFY(client.channel.submitPassword("wrong-token", false)); QTRY_VERIFY(client.channel.passwordRequired());
            QCOMPARE(client.channel.joinedHostId(), current);
            QVERIFY(client.channel.submitPassword("open-sesame", true));
            QTRY_COMPARE(client.channel.joinedHostId(), tokenChannel); QVERIFY(client.channel.leave());
        }
        Peer restored(directory.filePath("a"), "Mumble token", identity);
        QVERIFY(restored.channel.joinSaved(tokenChannel));
        QTRY_COMPARE_WITH_TIMEOUT(restored.channel.joinedHostId(), tokenChannel, 10000);
        QTRY_VERIFY(restored.channel.joined());
    }
    void channelTextFromAnotherChannelUsesTheRecipientConversation() {
        QTemporaryDir directory;
        ProtocolPeer peer;
        QVERIFY(peer.open(endpoint, "Remote channel sender", password));
        Peer app(directory.filePath("app"), "Channel recipient", TlsIdentity::create());
        QVERIFY(app.channel.addMumble(endpoint, password));
        QTRY_VERIFY_WITH_TIMEOUT(app.channel.joined(), 10000);
        const auto savedStudio = channelNamed(app.channel, "Studio").value("id").toString();
        const auto savedLounge = channelNamed(app.channel, "Lounge").value("id").toString();
        QVERIFY(app.channel.joinSaved(savedStudio));
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.joinedHostId(), savedStudio, 10000);
        QVERIFY(peer.sendChannelText(admin.channels.value("Studio"), "Message from another channel"));
        QTRY_VERIFY_WITH_TIMEOUT(!app.channel.messages().isEmpty(), 5000);
        QCOMPARE(app.channel.messages().last().toMap().value("text").toString(),
            QString("Message from another channel"));
        QVERIFY(app.channel.openSavedChat(savedLounge));
        QVERIFY(app.channel.messages().isEmpty());
    }
    void channelAndPrivateMessagesReuseTheSharedChat() {
        QTemporaryDir directory;
        Peer a(directory.filePath("a"), "Chat A", TlsIdentity::create());
        Peer b(directory.filePath("b"), "Chat B", TlsIdentity::create());
        QVERIFY(a.channel.addMumble(endpoint, password)); QVERIFY(b.channel.addMumble(endpoint, password));
        QTRY_VERIFY(a.channel.joined() && b.channel.joined());
        const auto studio = channelNamed(a.channel, "Studio").value("id").toString();
        QVERIFY(a.channel.joinSaved(studio)); QVERIFY(b.channel.joinSaved(studio));
        QTRY_COMPARE(a.channel.joinedHostId(), studio); QTRY_COMPARE(b.channel.joinedHostId(), studio);
        QTRY_VERIFY(!memberNamed(a.channel, "Chat B").isEmpty());
        const auto bId = memberNamed(a.channel, "Chat B");
        QSignalSpy received(&b.channel, &LocalChannel::chatNotification), own(&a.channel, &LocalChannel::chatNotification);
        QVERIFY(a.channel.sendChat("Channel hello"));
        QTRY_VERIFY(!b.channel.messages().isEmpty());
        QCOMPARE(b.channel.messages().last().toMap().value("text").toString(), QString("Channel hello"));
        QCOMPARE(received.size(), 1); QCOMPARE(received.last().at(0).toString(), studio);
        QCOMPARE(own.size(), 0);
        QVERIFY(a.channel.canPrivateChat(studio, bId)); QVERIFY(a.channel.openPrivateChat(studio, bId));
        QVERIFY(a.channel.sendChat("Private hello"));
        QTRY_COMPARE(b.channel.privateChats().size(), 1);
        const auto conversation = b.channel.privateChats().first().toMap();
        QVERIFY(b.channel.openSavedChat(conversation.value("id").toString()));
        QTRY_VERIFY(!b.channel.messages().isEmpty());
        QCOMPARE(b.channel.messages().last().toMap().value("text").toString(), QString("Private hello"));
        QCOMPARE(received.size(), 2); QCOMPARE(received.last().at(0).toString(), conversation.value("id").toString());
        QCOMPARE(own.size(), 0);
        QVERIFY(b.channel.sendChat("Private reply"));
        QTRY_COMPARE(a.channel.messages().last().toMap().value("text").toString(), QString("Private reply"));
        QCOMPARE(own.size(), 1); QCOMPARE(received.size(), 2);
        QVERIFY(a.channel.leave());
        QTRY_VERIFY(!b.channel.privateChats().first().toMap().value("peerOnline").toBool());
        QVERIFY(!b.channel.sendChat("Offline must fail"));
    }
    void opusAudioIsDeliveredWithoutEchoOrTranscoding() {
        QTemporaryDir directory;
        ProtocolPeer observer;
        QVERIFY(observer.open(endpoint, "Audio observer", password));
        QVERIFY(observer.move(admin.channels.value("Studio")));
        Peer a(directory.filePath("a"), "Audio A", TlsIdentity::create());
        Peer b(directory.filePath("b"), "Audio B", TlsIdentity::create());
        QVERIFY(a.channel.addMumble(endpoint, password)); QVERIFY(b.channel.addMumble(endpoint, password));
        QTRY_VERIFY(a.channel.joined() && b.channel.joined());
        const auto studio = channelNamed(a.channel, "Studio").value("id").toString();
        QVERIFY(a.channel.joinSaved(studio)); QVERIFY(b.channel.joinSaved(studio));
        QTRY_COMPARE(a.channel.joinedHostId(), studio); QTRY_COMPARE(b.channel.joinedHostId(), studio);
        QTRY_VERIFY(!memberNamed(b.channel, "Audio A").isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(admin.sessionNamed("Audio A") != 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(admin.sessionNamed("Audio B") != 0, 5000);
        const auto aSession = admin.sessionNamed("Audio A");
        const auto bSession = admin.sessionNamed("Audio B");
        QVERIFY(admin.waitForGoodPackets(aSession, 1));
        QVERIFY(admin.waitForGoodPackets(bSession, 1));
        const auto udpBaseline = admin.goodPacketsFrom(aSession);
        // The server bandwidth setting must never permit packets larger than
        // the Mumble wire maximum, including encryption and voice headers.
        QVERIFY(a.channel.audioPacketLimit() <= 1024 - 32);
        squad::VoiceMixer encoder(2), receiver(2); receiver.setAutomatic(false);
        constexpr int frames = 300; // Cross a complete UDP nonce-byte cycle.
        QList<QByteArray> sent, received;
        QList<int> receivedSamples;
        QList<bool> receivedFinal;
        int missing = 0;
        connect(&b.channel, &LocalChannel::audioReceived, &b.channel,
            [&](const QString& id, const QByteArray& packet, int lost, int quantum, bool last) {
                if (!packet.isEmpty()) {
                    received.append(packet);
                    receivedSamples.append(opus_packet_get_nb_samples(
                        reinterpret_cast<const unsigned char*>(packet.constData()), int(packet.size()), 48000));
                }
                receivedFinal.append(last);
                missing += lost;
                QVERIFY(receiver.receive(id, packet, 0, lost, quantum, last));
            });
        QSignalSpy echo(&a.channel, &LocalChannel::audioReceived);
        QTimer sender; sender.setTimerType(Qt::PreciseTimer);
        connect(&sender, &QTimer::timeout, &a.channel, [&] {
            std::vector<float> input(1920);
            for (int i = 0; i < 960; ++i) {
                input[i * 2] = float(0.1 * std::sin(2 * std::numbers::pi * 440 * (sent.size() * 960 + i) / 48000));
                input[i * 2 + 1] = float(0.07 * std::sin(2 * std::numbers::pi * 997 * (sent.size() * 960 + i) / 48000));
            }
            const auto packet = encoder.encode(input, 48000).first(); sent.append(packet);
            QVERIFY(a.channel.sendAudio(packet));
            if (sent.size() == frames) { sender.stop(); QVERIFY(a.channel.sendAudio({})); }
        });
        sender.start(20);
        const auto complete = QTest::qWaitFor([&] { return receivedFinal.contains(true); }, frames * 20 + 10000);
        if (!complete) {
            admin.waitForGoodPackets(aSession, udpBaseline + sent.size(), 1000);
            for (auto it = admin.received.crbegin(); it != admin.received.crend(); ++it) {
                if (it->first == 22 && fields(it->second).value(1).toUInt() == aSession) {
                    qWarning() << "Server client UDP counters" << fields(fields(it->second).value(4).toByteArray());
                    break;
                }
            }
            qWarning() << "Received frames" << received.size() << "expected speech frames" << frames << "missing ticks" << missing
                << "independent peer packets" << observer.voiceFrom(aSession).size()
                << "server UDP packets" << admin.goodPacketsFrom(aSession) << "baseline" << udpBaseline;
        }
        QVERIFY(complete);
        QVERIFY(admin.waitForGoodPackets(aSession, udpBaseline + frames));
        // Modern servers need a nonempty Opus terminator. The additional
        // packet is silence, while every captured frame remains unchanged.
        const auto silence = QByteArray::fromHex("f8fffe");
        int opusError = OPUS_OK;
        auto* decoder = opus_decoder_create(48000, 2, &opusError);
        QVERIFY(decoder && opusError == OPUS_OK);
        std::array<float, 1920> tail{};
        const auto samples = opus_decode_float(decoder,
            reinterpret_cast<const unsigned char*>(silence.constData()), int(silence.size()), tail.data(), 960, 0);
        opus_decoder_destroy(decoder);
        QCOMPARE(samples, 960);
        QVERIFY(std::all_of(tail.begin(), tail.end(), [](float sample) { return std::abs(sample) < 0.00001f; }));
        auto expected = sent;
        if (received.size() == frames + 1) expected.append(silence);
        QCOMPARE(received, expected); QCOMPARE(missing, 0); QCOMPARE(echo.size(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(observer.voiceFrom(aSession).size() >= frames + 1, 5000);
        const auto observed = observer.voiceFrom(aSession);
        for (int i = 0; i < frames; ++i) QCOMPARE(observed[i].opus, sent[i]);
        QVERIFY(observed.last().final);
        const auto beforeShort = received.size();
        QVERIFY(a.channel.sendAudio(opusFrame(480, 659)));
        QTRY_COMPARE_WITH_TIMEOUT(received.size(), beforeShort + 1, 5000);
        QCOMPARE(receivedSamples.last(), 480);
        auto padded = opusFrame(960, 659);
        const auto originalSize = padded.size();
        padded.resize(a.channel.audioPacketLimit());
        QCOMPARE(opus_packet_pad(reinterpret_cast<unsigned char*>(padded.data()),
            int(originalSize), int(padded.size())), OPUS_OK);
        const auto beforePadded = received.size();
        QVERIFY(a.channel.sendAudio(padded));
        QTRY_COMPARE_WITH_TIMEOUT(received.size(), beforePadded + 1, 5000);
        QVERIFY(!a.channel.sendAudio(padded + '\0'));
        auto unpadded = received.last();
        QCOMPARE(unpadded.size(), padded.size());
        // Mumble's upstream cipher may change an unused padding bit. The
        // encoded audio itself must still arrive exactly as sent.
        for (auto* packet : {&unpadded, &padded}) {
            const auto size = opus_packet_unpad(reinterpret_cast<unsigned char*>(packet->data()), int(packet->size()));
            QVERIFY(size > 0);
            packet->resize(size);
        }
        QCOMPARE(unpadded, padded);
        const auto completedBursts = receivedFinal.count(true);
        QVERIFY(a.channel.sendAudio({}));
        QTRY_COMPARE_WITH_TIMEOUT(receivedFinal.count(true), completedBursts + 1, 5000);
        QVERIFY(a.session.setMuted(true)); QVERIFY(!a.channel.sendAudio(sent.first()));
    }
    void htmlMessagesRemainReadableWithoutLoadingResources() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        QTcpServer resources;
        QVERIFY(resources.listen(QHostAddress::LocalHost, 0));
        ProtocolPeer peer;
        QVERIFY(peer.open(endpoint, "HTML peer", password));
        Peer app(directory.filePath("app"), "HTML app", TlsIdentity::create());
        QVERIFY(app.channel.addMumble(endpoint, password));
        QTRY_VERIFY_WITH_TIMEOUT(app.channel.joined(), 10000);
        const auto html = QString("<b>Hello &amp; welcome</b><br/>Second line<img src=\"http://127.0.0.1:%1/image.png\"/>")
            .arg(resources.serverPort());
        QVERIFY(peer.sendChannelText(peer.users.value(peer.own).value(5).toUInt(), html));
        QTRY_VERIFY_WITH_TIMEOUT(!app.channel.messages().isEmpty(), 5000);
        QCOMPARE(app.channel.messages().last().toMap().value("text").toString(),
            QString("Hello & welcome\nSecond line"));
        QVERIFY(!resources.hasPendingConnections());
        const QString literal = "<tag> & \"quoted\"\nNext line";
        QVERIFY(app.channel.sendChat(literal));
        QTRY_VERIFY_WITH_TIMEOUT(peer.hasText("&lt;tag&gt; &amp; &quot;quoted&quot;<br/>Next line"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.messages().last().toMap().value("text").toString(), literal, 5000);
    }
    void independentPeerChatVoiceAndPushToTalk() {
        QTemporaryDir directory; QVERIFY(directory.isValid());
        const auto studio = admin.channels.value("Studio");
        ProtocolPeer peer;
        QVERIFY(peer.open(endpoint, "Independent peer", password));
        QVERIFY(peer.move(studio));
        Peer app(directory.filePath("app"), "SquadSpeak app", TlsIdentity::create());
        QVERIFY(app.channel.addMumble(endpoint, password));
        QTRY_VERIFY_WITH_TIMEOUT(app.channel.joined(), 10000);
        const auto savedStudio = channelNamed(app.channel, "Studio").value("id").toString();
        QVERIFY(!savedStudio.isEmpty());
        QVERIFY(app.channel.joinSaved(savedStudio));
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.joinedHostId(), savedStudio, 10000);
        const auto peerId = memberNamed(app.channel, "Independent peer");
        QVERIFY(!peerId.isEmpty());
        const auto peerSession = peer.sessionNamed("Independent peer");
        QTRY_VERIFY_WITH_TIMEOUT(peer.sessionNamed("SquadSpeak app") != 0, 5000);
        const auto appSession = peer.sessionNamed("SquadSpeak app");

        QVERIFY(peer.sendChannelText(studio, "Peer to app channel"));
        QTRY_VERIFY_WITH_TIMEOUT(!app.channel.messages().isEmpty(), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.messages().last().toMap().value("text").toString(),
            QString("Peer to app channel"), 5000);
        QVERIFY(app.channel.sendChat("App to peer channel"));
        QTRY_VERIFY_WITH_TIMEOUT(peer.hasText("App to peer channel"), 5000);

        QVERIFY(app.channel.canPrivateChat(savedStudio, peerId));
        QVERIFY(app.channel.openPrivateChat(savedStudio, peerId));
        QVERIFY(app.channel.sendChat("App to peer private"));
        QTRY_VERIFY_WITH_TIMEOUT(peer.hasText("App to peer private"), 5000);
        QVERIFY(peer.sendPrivateText(appSession, "Peer to app private"));
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.privateChats().size(), 1, 5000);
        const auto conversation = app.channel.privateChats().first().toMap();
        QVERIFY(app.channel.openSavedChat(conversation.value("id").toString()));
        QTRY_COMPARE_WITH_TIMEOUT(app.channel.messages().last().toMap().value("text").toString(),
            QString("Peer to app private"), 5000);

        QList<QByteArray> fromPeer;
        QList<int> durations;
        QList<bool> finals;
        connect(&app.channel, &LocalChannel::audioReceived, &app.channel,
            [&](const QString& id, const QByteArray& packet, int, int, bool last) {
                if (!packet.isEmpty()) {
                    fromPeer.append(packet);
                    durations.append(opus_packet_get_nb_samples(
                        reinterpret_cast<const unsigned char*>(packet.constData()), int(packet.size()), 48000));
                }
                finals.append(last);
                QVERIFY(id == peerId);
            });
        QVERIFY(peer.sendVoice(0, opusFrame(960, 330)));
        QVERIFY(peer.sendVoice(2, opusFrame(480, 550)));
        QVERIFY(peer.sendVoice(3, QByteArray{}, true));
        // Mumble's empty end marker consumes no sequence ticks. A new talk
        // burst can arrive in the same socket read at exactly that sequence.
        QVERIFY(peer.sendVoice(3, opusFrame(960, 770)));
        QVERIFY(peer.sendVoice(5, QByteArray{}, true));
        QTRY_COMPARE_WITH_TIMEOUT(fromPeer.size(), 3, 5000);
        QCOMPARE(durations, QList<int>({960, 480, 960}));
        QVERIFY(finals.contains(true));

        QVERIFY(app.session.setPushToTalk(true));
        QVERIFY(!app.session.pttHeld());
        const auto outgoingLong = opusFrame(960, 880);
        const auto outgoingShort = opusFrame(480, 990);
        QVERIFY(!app.channel.sendAudio(outgoingLong));
        QVERIFY(app.session.setPttButtonHeld(true));
        QVERIFY(app.channel.sendAudio(outgoingLong));
        QVERIFY(app.channel.sendAudio(outgoingShort));
        QVERIFY(app.channel.sendAudio({}));
        QVERIFY(app.session.setPttButtonHeld(false));
        QTRY_VERIFY_WITH_TIMEOUT(peer.voiceFrom(appSession).size() >= 3, 5000);
        const auto appVoice = peer.voiceFrom(appSession);
        QCOMPARE(appVoice[appVoice.size() - 3].opus, outgoingLong);
        QCOMPARE(appVoice[appVoice.size() - 2].opus, outgoingShort);
        QVERIFY(appVoice.last().opus.isEmpty() || appVoice.last().opus == QByteArray::fromHex("f8fffe"));
        QVERIFY(appVoice.last().final);
        QVERIFY(app.session.setMuted(true));
        QVERIFY(!app.channel.sendAudio(outgoingLong));
        QVERIFY(app.channel.leave());
        QTRY_VERIFY_WITH_TIMEOUT(!peer.users.contains(appSession), 5000);
    }
};
QTEST_GUILESS_MAIN(MumbleTests)
#include "mumble_tests.moc"
