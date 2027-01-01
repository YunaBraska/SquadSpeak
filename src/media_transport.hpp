#pragma once

#include <QObject>
#include <QHostAddress>
#include <QJsonObject>
#include <QTimer>
#include <memory>
#include <atomic>
#include <functional>
#include <mutex>

namespace squad {
enum class MicrophoneMode { Off, LocalLevel, Send };

// A binding only posts bounded work. Detach under the same lock before either
// endpoint stops so neither worker ever dereferences a destroyed receiver.
struct VoicePort final {
    std::mutex lock;
    quint64 transmission = 0;
    std::function<void(const QByteArray&)> capture;
    std::function<void(const QByteArray&)> station;
    std::function<void(const QString&,const QByteArray&,int,int,bool)> playback;
};
// The admitted room owns the connection. For audio the protocol state, timers
// and RTC callbacks run on its media thread. Control messages cross by value.
class MediaTransport final : public QObject {
    Q_OBJECT
public:
    enum class Medium { Audio, Data };
    enum class Delivery { Normal, Ordered, RelayBurst };
    MediaTransport(bool offerer, quint16 localPort, QHostAddress remoteAddress,
                   quint16 remotePort, Medium medium = Medium::Audio, QObject* parent = nullptr);
    ~MediaTransport() override;
    bool receive(const QJsonObject& message);
    bool send(const QString& source, const QByteArray& opus, int missing = 0, Delivery delivery = Delivery::Normal);
    bool sendDatagram(const QByteArray& bytes);
    using Route=std::function<bool(const QString&,const QByteArray&,int,bool)>;
    void setRoute(Route fn) {
        auto updated=std::make_shared<Route>(std::move(fn));
        const std::lock_guard lock(routeLock_);
        route_.swap(updated);
    }
    void retainSources(const QStringList& sources);
    [[nodiscard]] bool udpActive() const;
    [[nodiscard]] static bool overloaded();
signals:
    void signaling(const QJsonObject& message);
    void audio(const QString& source, const QByteArray& opus, int missing, bool reliable);
    void spoke();
    void invalidMessage();
    void quality(int condition);
    void writable();
    void datagramReceived(const QByteArray& bytes);
private:
    struct State;
    std::shared_ptr<State> state_;
    QTimer timer_{this};
    std::mutex routeLock_;
    std::shared_ptr<Route> route_;
    std::atomic_bool connected_{false};
    std::atomic_int posted_{0};
    void start();
    void tick();
    void packet(const QByteArray& bytes, qint64 arrived);
    void accept(quint32 ssrc, quint16 sequence, const QByteArray& opus, bool datagram, qint64 arrived);
    void stopUdp();
    void restartUdp();
};
}
