#pragma once

#include "event_wait.hpp"
#include "local_channel.hpp"

#include <QTcpServer>
#include <QUdpSocket>
#include <algorithm>

inline bool listenWithReservedUdp(QTcpServer& server, QUdpSocket& udp, QString* error = nullptr, quint16 firstPort = 0,
                                  QHostAddress::SpecialAddress address = QHostAddress::Any) {
    udp.close(); server.close();
    if (!firstPort) {
        if (!server.listen(QHostAddress::LocalHost, 0)) {
            if (error) *error = server.errorString();
            return false;
        }
        firstPort = server.serverPort();
    }
    firstPort = std::max<quint16>(1024, firstPort);
    QString lastError;
    auto port = firstPort;
    do {
        // TCP and UDP availability differ. Visit each candidate once instead
        // of repeatedly accepting an OS-selected port blocked for UDP.
        if (server.isListening() || server.listen(QHostAddress::LocalHost, port)) {
            // The media socket listens on both address families, even for a loopback call.
            if (udp.bind(address, port, QUdpSocket::DontShareAddress)) {
                if (error) error->clear();
                return true;
            }
            lastError = udp.errorString();
        } else lastError = server.errorString();
        udp.close(); server.close();
        port = port == 65535 ? 1024 : quint16(port + 1);
    } while (port != firstPort);
    if (error) *error = QString("No shared TCP/UDP test port is available: %1").arg(lastError);
    return false;
}

// Keep the reservation alive for a real TLS-only link, or release it
// before joining to allow UDP on the same port.
inline bool listenWithReservedUdp(LocalChannel& channel, QUdpSocket& udp, quint16 firstPort = 0) {
    QTcpServer tcp;
    QString error;
    if (!listenWithReservedUdp(tcp, udp, &error, firstPort)) {
        qWarning() << error;
        return false;
    }
    const auto port = tcp.serverPort();
    tcp.close();
    return channel.listen(QHostAddress::LocalHost, port);
}

inline bool listenTestChannel(LocalChannel& channel, quint16 firstPort = 0) {
    if (channel.port()) return channel.listen(QHostAddress::LocalHost);
    QUdpSocket udp;
    return listenWithReservedUdp(channel, udp, firstPort);
}

// A previous room can leave the process-wide sender in its five-second
// cooldown. A join refused as busy does not turn into a pending admission.
inline bool waitForMediaAdmission() {
    return waitForEvents([] { return !squad::MediaTransport::overloaded(); }, 6000);
}

// The target ID is set when the request starts, before the host accepts voice.
inline bool waitForVoiceJoin(LocalChannel& channel, const QString& hostId) {
    return waitForEvents(&channel, &LocalChannel::stateChanged, [&] {
        return channel.joined() && channel.joinedHostId() == hostId;
    });
}

inline bool joinSavedVoice(LocalChannel& channel, const QString& hostId) {
    return waitForMediaAdmission() && channel.joinSaved(hostId) && waitForVoiceJoin(channel, hostId);
}
