#pragma once

#include "audio_stream_recovery.hpp"
#include "echo_canceller.hpp"
#include "output_monitor.hpp"
#include "speech_output.hpp"
#include "voice_mixer.hpp"
#include "audio_processor.hpp"
#include <QAudioDevice>
#include <QAudioSink>
#include <QAudioSource>
#include <QBuffer>
#include <QElapsedTimer>
#include <QTimer>
#include <QVariantMap>
#include <atomic>
#include <mutex>
#include "media_transport.hpp"

// Sole owner of the hardware, DSP state and playback clock. Only the two
// bounded packet handoffs and meter acknowledgement cross thread boundaries.
class AudioEngine final : public QObject {
    Q_OBJECT
public:
    struct State {
        QAudioDevice input, output;
        squad::InputProfile profile;
        squad::VoiceActivation activation;
        std::optional<double> echo;
        double noise = 0, volume = .5, notification = .5;
        bool joined = false;
        squad::MicrophoneMode microphone = squad::MicrophoneMode::Off;
        bool preview = false, permitted = false, deafened = false;
        bool recording() const { return joined && microphone != squad::MicrophoneMode::Off; }
        bool sending() const { return joined && microphone == squad::MicrophoneMode::Send; }
        bool metering() const { return !preview && microphone == squad::MicrophoneMode::LocalLevel; }
        int packetLimit = 4000;
        quint64 route = 0, transmission = 0;
    };
    struct Peer {
        double gain = 1;
        bool automatic = false, music = false;
        bool operator==(const Peer&) const = default;
    };
    struct Activity {
        bool operator==(const Activity&) const = default;
        QVariantMap levels;
        double transmit = 0, local = 0, threshold = -45, input = -96;
        bool speaking = false, sending = false, deviceReference = false, retry = false;
    };
    struct Notice { QString kind, sound, text; double volume, speechVolume; };
    struct Packet { quint64 transmission; QByteArray bytes; qint64 time; };
    static QAudioFormat preferredFormat(const QAudioDevice& device);
    AudioEngine();
    ~AudioEngine() override;
    void configure(const State& next);
    void setPeers(QHash<QString,Peer> peers);
    void setFilter(squad::VoiceMixer::PlaybackFilter filter) { filter_ = std::move(filter); }
    void monitorOutput(bool retry = false);
    void notify(quint64 token, const Notice& notice, const QString& voice);
    void resolveVoice(quint64 token, const QString& voice) {
        if (token == noticeToken_ && phase_ == Phase::Tone && voice_.isEmpty()) voice_ = voice;
    }
    void stopCue();
    void interruptCue() { urgent_ = true; stopCue(); }
    void cancel(bool speechOnly);
    bool testOutput();
    void stopTest();
    bool enqueue(QString peer, QByteArray packet, int missing, int quantum, bool last);
    QList<Packet> takePackets();
    qint64 now() const { return clock_.elapsed(); }
    std::shared_ptr<squad::VoicePort> port;
    void acknowledge() { publishing_.store(false); }
#ifdef QT_TESTLIB_LIB
    std::function<void(std::span<float>)> inputDevice;
    std::function<void(std::span<const float>)> outputDevice;
    std::function<void(const QByteArray&)> encoded;
#endif
signals:
    void activity(quint64 route, const Activity& meter);
    void spectrum(const squad::AudioLevels& levels, const std::array<double, squad::AudioLevels::spectrumSize>& response, double gain, double highPass);
    void deviceStatus(const QString& message, bool input, bool failed);
    void captureChanged(bool open);
    void testingChanged(bool testing);
    void cueProgress(quint64 token, const QString& phase);
    void packetsReady();
private:
    void beginCapture();
    void stopCapture();
    void beginPlayback();
    void closePlayback();
    std::vector<float> render(int sampleRate);
    void playVoice();
    bool writePlaybackBlock();
    void consume();
    void process(std::span<const float> processed);
    void sendCapture(QList<QByteArray> packets = {});
    void publish();
    void advanceNotifications();
    bool talking() const;
    bool voiceSending() const;
    void setStatus(const QString& message, bool input = true);
    bool echoCancellation() const { return !state_.metering() && state_.profile.echoEnabled && state_.echo.value_or(.5) > 0; }
    State state_;
    QHash<QString,Peer> peers_;
    QElapsedTimer clock_;
    QTimer playbackTimer_{this};
    QBuffer tone_{this};
    std::unique_ptr<QAudioSink> sink_, voiceSink_;
    std::unique_ptr<QAudioSource> source_;
    QIODevice *capture_ = nullptr, *playback_ = nullptr;
    QAudioFormat format_, playbackFormat_;
    QByteArray pending_;
    std::unique_ptr<squad::AudioProcessor> processor_;
    squad::VoiceMixer mixer_{2,40};
    squad::VoiceMixer::PlaybackFilter filter_;
    squad::EchoCanceller echo_{2};
    OutputMonitor outputMonitor_;
    squad::AudioStreamRecovery inputRecovery_, outputRecovery_;
    double localPeak_ = 0;
    qint64 outputReferenceAt_ = -1, lastPacketAt_ = -1, activityPublishedAt_ = -50;
    bool deviceReference_ = false, testingOutput_ = false, inputFailed_ = false, outputFailed_ = false;
    std::atomic_bool publishing_{false};
    std::atomic_int queued_{0};
    std::mutex packetLock_;
    QList<Packet> outgoing_;
    QByteArray cuePcm_;
    int cueChannels_ = 1;
    double cueFrame_ = 0;
    double cueGain_ = 0;
    SpeechOutput speech_;
    bool urgent_ = false;
    quint64 noticeToken_ = 0;
    Notice notice_;
    QString voice_;
    enum class Phase { Idle, Tone, Speech, Drain };
    Phase phase_ = Phase::Idle;
    qint64 started_ = 0, drain_ = 0;
#ifdef QT_TESTLIB_LIB
    qint64 nextTestFrame_ = 0;
#endif
};
