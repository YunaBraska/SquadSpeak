#pragma once

#include <QByteArray>
#include <QHash>
#include <QList>
#include <QString>
#include <array>
#include <functional>
#include <deque>
#include <memory>
#include <map>
#include <span>
#include <vector>
#include <opus.h>
#include <samplerate.h>
#include <rnnoise.h>
#include <cstdlib>
#ifdef SQUADSPEAK_DENOISE_CANDIDATE
#include "teamspeak_bridge/denoise_bridge.h"
#endif

namespace squad {

struct VoiceActivation final {
    bool enabled = false;
    bool automatic = true;
    double thresholdDb = -45;
    bool minimumEnabled = false;
    double minimumDb = -45;
    bool operator==(const VoiceActivation&) const = default;
    [[nodiscard]] bool valid() const noexcept;
};

// One capture stream and independent receive streams. PCM is interleaved mono
// or stereo, packets are 20 ms Opus frames at 48 kHz.
class VoiceMixer final {
public:
    // Optional minimum receive delay adapts up to 160 ms for arrival jitter.
    // Up to fourteen frames cover that delay and output callbacks. Zero disables it.
    explicit VoiceMixer(int channels = 1, int playbackDelayMs = 0);
    [[nodiscard]] int channelCount() const { return channels_; }
    // Denied capture still updates the preview, but produces no packets. A
    // permission transition discards buffered audio before examining new input.
    using CaptureFilter = std::function<void(std::span<float>)>;
    using CaptureObserver = std::function<void(std::span<const float>, std::span<const float>)>;
    // Filter receives complete 48 kHz frames before noise reduction. Observer
    // receives the original and final PCM, aligned for suppressionDelaySamples(),
    // before gating/encoding, even while muted. Borrowed spans cannot escape.
    [[nodiscard]] QList<QByteArray> encode(std::span<const float> samples, int sampleRate,
        bool transmissionAllowed = true, const CaptureFilter& filter = {}, const CaptureObserver& observer = {});
    // Pace encoded capture on a monotonic millisecond clock. Empty input drains
    // pending frames. Retain at most 240 ms pre-roll plus a 120 ms capture batch,
    // and release at most six frames after a late callback. resetCapture clears it.
    [[nodiscard]] QList<QByteArray> pace(QList<QByteArray> packets, qint64 now);
    [[nodiscard]] bool capturePending() const { return !outgoing_.isEmpty(); }
    [[nodiscard]] bool receive(const QString& peer, const QByteArray& packet, qint64 now, int missing = 0, int missingFrameSamples = 960, bool last = false);
    using PlaybackFilter = std::function<void(const QString&, std::span<float>, qint64)>;
    // Processes each decoded 48 kHz peer frame before normalization and mixing.
    // The borrowed frame cannot escape the callback. Empty queues provide silence.
    [[nodiscard]] std::vector<float> render(int sampleRate, qint64 now, const PlaybackFilter& filter = {});
    // Each render consumes one 20 ms block. Never write a partial block.
    static constexpr int playbackBlocks(qint64 available, qint64 blockSize) {
        // One catch-up block after a late wakeup, bounded even when the
        // device reports a much larger buffer than requested.
        if (blockSize <= 0 || available < blockSize) return 0;
        return available - blockSize >= blockSize ? 2 : 1;
    }
    static constexpr double maxParticipantGain = 5.0;
    [[nodiscard]] static constexpr bool validGain(double gain) noexcept {
        return gain >= 0 && gain <= maxParticipantGain;
    }
    VoiceMixer& setGain(const QString& peer, double gain);
    // A peer override survives playback resets. An empty peer sets the default.
    VoiceMixer& setAutomatic(bool enabled, const QString& peer = {});
    [[nodiscard]] bool automaticLevel(const QString& peer) const { return automaticPeers_.value(peer, automatic_); }
    // Zero bypasses suppression. Positive values blend aligned original and
    // denoised capture, preserving more original sound during detected speech.
    // Delay is reported at 48 kHz, per channel. Bypass has no filter delay.
    [[nodiscard]] static constexpr int suppressionDelaySamples() {
#ifdef SQUADSPEAK_DENOISE_CANDIDATE
        return 1440;
#else
        return 960;
#endif
    }
    VoiceMixer& setNoiseSuppression(double strength);
    VoiceMixer& setVoiceActivation(VoiceActivation activation);
    // Bound each encoded frame to the transport's payload budget. The target
    // bitrate and PCM processing are unchanged. Valid range: 1 to 4000 bytes.
    VoiceMixer& setPacketLimit(int bytes);
    [[nodiscard]] double activationThresholdDb() const { return activationThresholdDb_; }
    [[nodiscard]] double activationLevelDb() const { return activationLevelDb_; }
    [[nodiscard]] bool voiceActive() const { return voiceActive_; }
    // RMS of audio admitted to the encoder, and of the last played peer frame.
    // These are audio activity measurements, not speech or emotion detection.
    [[nodiscard]] double transmitLevel() const { return transmitLevel_; }
    [[nodiscard]] double playbackLevel(const QString& peer, qint64 now) const;
    VoiceMixer& remove(const QString& peer);
    VoiceMixer& resetCapture();
    // Discard queued sound and decoder history while preserving local volume
    // settings. remove() also forgets that peer's configuration.
    VoiceMixer& resetPlayback();
private:
    struct Frame final { std::array<float, 1920> samples{}; qint64 received = 0; };
    struct Stream final {
        std::unique_ptr<OpusDecoder, decltype(&opus_decoder_destroy)> decoder{nullptr, opus_decoder_destroy};
        std::deque<Frame> frames;
        Frame partial;
        size_t partialSamples = 0;
        int packetDurationMs = 20;
        double gain = 1;
        double automaticGain = 1;
        std::array<double, 20> recentLevels{};
        size_t levelCursor = 0;
        double level = 0;
        qint64 played = -1;
        qint64 readyAt = -1;
        qint64 nextFrameAt = -1;
        qint64 receivedAt = -1;
        qint64 lastJitterAt = -1;
        int playbackDelay = 0;
    };
    void resampleInto(SRC_STATE* state, std::span<const float> samples, double ratio,
        std::vector<float>& output) const;
    using Denoiser = std::unique_ptr<DenoiseState, decltype(&std::free)>;
    int channels_ = 1;
    int playbackDelayMs_ = 0;
    int packetLimit_ = 4000;
    std::unique_ptr<OpusEncoder, decltype(&opus_encoder_destroy)> encoder_{nullptr, opus_encoder_destroy};
    std::array<Denoiser, 2> denoisers_{{Denoiser{nullptr, std::free}, Denoiser{nullptr, std::free}}};
    bool independentDenoisers_ = false;
    std::array<float, 2880> delayedCapture_{};
    std::array<float, 2880> delayedPreview_{};
    size_t delayPosition_ = 0;
#ifdef SQUADSPEAK_DENOISE_CANDIDATE
    std::unique_ptr<void, decltype(&squad_denoise_destroy)> neuralDenoiser_{nullptr, squad_denoise_destroy};
    std::array<float, 960> delayedNoise_{};
#endif
    double noiseSuppression_ = 0;
    double speechProtection_ = 0;
    VoiceActivation activation_;
    double activationThresholdDb_ = -45;
    double activationLevelDb_ = -96;
    double transmitLevel_ = 0;
    int trailingFrames_ = 0;
    int silenceFrames_ = 0;
    bool voiceActive_ = false;
    bool captureTransmissionAllowed_ = true;
    std::deque<std::array<float, 1920>> preRoll_;
    QList<QByteArray> outgoing_;
    qint64 nextPacketAt_ = -1;
    std::unique_ptr<SRC_STATE, decltype(&src_delete)> inputConverter_{nullptr, src_delete};
    std::unique_ptr<SRC_STATE, decltype(&src_delete)> outputConverter_{nullptr, src_delete};
    std::map<QString, Stream> streams_;
    QHash<QString, double> gains_;
    QHash<QString, bool> automaticPeers_;
    std::vector<float> capture_;
    int inputRate_ = 0;
    int outputRate_ = 0;
    bool automatic_ = true;
    double limiter_ = 1;
    qint64 lastRender_ = -1;
};
}
