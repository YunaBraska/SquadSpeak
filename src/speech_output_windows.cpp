#include "speech_output.hpp"

#include <QApplicationStatic>
#include <QByteArray>
#include <QElapsedTimer>
#include <QThreadPool>
#include <QtEndian>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <memory>
#include <mutex>
#include <samplerate.h>
#include <vector>

#include <roapi.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Media.SpeechSynthesis.h>
#include <winrt/Windows.Storage.Streams.h>

using winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Media::SpeechSynthesis::VoiceInformation;
using winrt::Windows::Media::SpeechSynthesis::SpeechSynthesizer;
using winrt::Windows::Storage::Streams::DataReader;

namespace {
// One queue for the app. A slow voice must not occupy the general Qt pool
// or block playback, and native teardown must finish before the next notice.
class SpeechQueue final : public QThreadPool {
public:
    SpeechQueue() {
        setMaxThreadCount(1);
        moveToThread(nullptr); // First use may be on the audio thread.
    }
};
Q_APPLICATION_STATIC(SpeechQueue, speechQueue)

// AudioEngine moves from the GUI thread to the playback worker. Initialize
// WinRT on the thread that actually uses it, once for that thread's lifetime.
bool speechRuntimeReady() {
    struct Apartment {
        HRESULT result = RoInitialize(RO_INIT_MULTITHREADED);
        Apartment() {
            if (result == RPC_E_CHANGED_MODE) result = RoInitialize(RO_INIT_SINGLETHREADED);
        }
        ~Apartment() { if (SUCCEEDED(result)) RoUninitialize(); }
    };
    thread_local const Apartment apartment;
    return SUCCEEDED(apartment.result);
}
}

struct SpeechOutput::Impl {
    struct State {
        VoiceInformation voice{nullptr};
        QString text;
        std::mutex mutex;
        std::vector<float> samples;
        size_t offset = 0;
        int rate = 0;
        bool done = false;
        bool stopped = false;
        bool failed = false;
        QElapsedTimer deadline;
    };
    std::shared_ptr<State> state;
};

namespace {
constexpr qsizetype maxEncodedBytes = 8 * 1024 * 1024;
constexpr qint64 speechTimeoutMs = 35000;
constexpr size_t maxOutputSeconds = 30;

template <typename State>
void fail(const std::shared_ptr<State>& state) {
    std::lock_guard lock(state->mutex);
    if (state->stopped) return;
    state->failed = state->done = true;
}

template <typename State>
bool cancelled(const std::shared_ptr<State>& state) {
    std::lock_guard lock(state->mutex);
    return state->stopped || state->deadline.elapsed() >= speechTimeoutMs;
}

template <typename State>
bool decode(const QByteArray& encoded, const std::shared_ptr<State>& state) {
    if (encoded.size() < 12 || encoded.left(4) != "RIFF" || encoded.mid(8, 4) != "WAVE") return false;
    const auto* bytes = reinterpret_cast<const uchar*>(encoded.constData());
    qsizetype position = 12, formatPosition = -1, formatSize = 0, dataPosition = -1, dataSize = 0;
    while (position + 8 <= encoded.size()) {
        const auto size = qsizetype(qFromLittleEndian<quint32>(bytes + position + 4));
        const auto end = position + 8 + size;
        if (end < position || end > encoded.size()) return false;
        if (encoded.mid(position, 4) == "fmt ") { formatPosition = position + 8; formatSize = size; }
        if (encoded.mid(position, 4) == "data") { dataPosition = position + 8; dataSize = size; }
        position = end + (size & 1);
    }
    if (formatPosition < 0 || dataPosition < 0 || formatSize < 16 || dataSize <= 0) return false;
    const auto* format = bytes + formatPosition;
    const auto codec = qFromLittleEndian<quint16>(format);
    const auto channels = qFromLittleEndian<quint16>(format + 2);
    const auto rate = qFromLittleEndian<quint32>(format + 4);
    const auto bits = qFromLittleEndian<quint16>(format + 14);
    if (codec != 1 || channels == 0 || channels > 8 || rate < 8000 || rate > 192000 || bits != 16) return false;
    if (dataSize % (qsizetype(channels) * 2)) return false;
    const auto frames = size_t(dataSize / (qsizetype(channels) * 2));
    const auto targetRate = state->rate;
    const auto ratio = double(targetRate) / rate;
    const auto outputFrames = size_t(std::ceil(frames * ratio)) + 256;
    if (outputFrames > size_t(targetRate) * maxOutputSeconds) return false;
    std::vector<float> mono(frames);
    const auto* samples = bytes + dataPosition;
    for (size_t frame = 0; frame < frames; ++frame) {
        double value = 0;
        for (quint16 channel = 0; channel < channels; ++channel) {
            const auto sample = qint16(qFromLittleEndian<quint16>(samples + (frame * channels + channel) * 2));
            value += double(sample) / 32768.0 / channels;
        }
        mono[frame] = float(std::clamp(value, -1.0, 1.0));
    }
    std::vector<float> converted(outputFrames);
    SRC_DATA conversion{};
    conversion.data_in = mono.data(); conversion.input_frames = long(mono.size());
    conversion.data_out = converted.data(); conversion.output_frames = long(converted.size()); conversion.src_ratio = ratio;
    conversion.end_of_input = 1;
    if (src_simple(&conversion, SRC_SINC_FASTEST, 1) || conversion.input_frames_used != long(mono.size())) return false;
    converted.resize(size_t(conversion.output_frames_gen));
    {
        std::lock_guard lock(state->mutex);
        if (state->stopped) return true;
        state->samples = std::move(converted);
        state->done = true;
    }
    return true;
}

template <typename State, typename Operation>
bool finishedBeforeDeadline(const std::shared_ptr<State>& state, const Operation& operation) {
    const auto remaining = speechTimeoutMs - state->deadline.elapsed();
    return remaining > 0 && operation.wait_for(std::chrono::milliseconds(remaining)) == AsyncStatus::Completed;
}

template <typename State>
void synthesize(const std::shared_ptr<State>& state) {
    // The synthesizer and reader are created, read and released on the same MTA worker.
    // No application callback can become the last owner of a running synthesizer.
    if (!speechRuntimeReady()) { fail(state); return; }
    try {
        SpeechSynthesizer synthesizer;
        if (state->voice) synthesizer.Voice(state->voice);
        const auto synthesis = synthesizer.SynthesizeTextToStreamAsync(state->text.toStdWString());
        if (!finishedBeforeDeadline(state, synthesis)) { fail(state); return; }
        const auto stream = synthesis.GetResults();
        if (cancelled(state)) return;
        const auto size = stream.Size();
        if (!size || size > maxEncodedBytes) { fail(state); return; }
        DataReader reader(stream.GetInputStreamAt(0));
        const auto read = reader.LoadAsync(uint32_t(size));
        if (!finishedBeforeDeadline(state, read) || read.GetResults() != size) { fail(state); return; }
        if (cancelled(state)) return;
        QByteArray encoded(qsizetype(size), Qt::Uninitialized);
        auto* bytes = reinterpret_cast<uint8_t*>(encoded.data());
        reader.ReadBytes(winrt::array_view<uint8_t>(bytes, bytes + size));
        if (!decode(encoded, state)) fail(state);
    } catch (const winrt::hresult_error&) { fail(state); }
}
}

SpeechOutput::SpeechOutput() : impl_(std::make_unique<Impl>()) {}
SpeechOutput::~SpeechOutput() { stop(); }

void SpeechOutput::stop() {
    const auto state = std::move(impl_->state);
    if (!state) return;
    // Detach immediately. WinRT can finish asynchronously, but neither a
    // pending read nor a late PCM block may reach the next notice.
    std::lock_guard lock(state->mutex);
    state->stopped = true;
    state->samples.clear();
}

QVariantList SpeechOutput::voices() {
    QVariantList result;
    if (!speechRuntimeReady()) return result;
    try {
        const auto defaultId = SpeechSynthesizer::DefaultVoice().Id();
        for (const auto& voice : SpeechSynthesizer::AllVoices())
            result.append(QVariantMap{{"id", QString::fromWCharArray(voice.Id().c_str(), int(voice.Id().size()))},
                {"name", QString::fromWCharArray(voice.DisplayName().c_str(), int(voice.DisplayName().size()))},
                {"language", QString::fromWCharArray(voice.Language().c_str(), int(voice.Language().size()))},
                {"quality", 1}, {"novelty", false}, {"personal", false},
                {"systemDefault", voice.Id() == defaultId}});
    } catch (const winrt::hresult_error&) { return {}; }
    return result;
}

bool SpeechOutput::start(const QString& text, int sampleRate, const QString& voice) {
    if (text.trimmed().isEmpty() || text.size() > 400 || sampleRate < 8000 || sampleRate > 192000) return false;
    if (!speechRuntimeReady()) return false;
    try {
        VoiceInformation selected{nullptr};
        if (!voice.isEmpty() && voice != "system") {
            for (const auto& candidate : SpeechSynthesizer::AllVoices())
                if (candidate.Id() == voice.toStdWString()) { selected = candidate; break; }
            if (!selected) return false;
        }
        stop();
        auto state = std::make_shared<Impl::State>();
        state->voice = std::move(selected);
        state->text = text;
        state->rate = sampleRate; state->deadline.start();
        impl_->state = state;
        // Replacing a queued notice releases its text and voice immediately.
        speechQueue->start([pending = std::weak_ptr(state)] {
            if (const auto current = pending.lock(); current && !cancelled(current))
                synthesize(current);
        });
        return true;
    } catch (const winrt::hresult_error&) { stop(); return false; }
}

bool SpeechOutput::active() const {
    if (!impl_->state) return false;
    std::lock_guard lock(impl_->state->mutex);
    return !impl_->state->stopped && impl_->state->deadline.elapsed() < speechTimeoutMs
        && (!impl_->state->done || impl_->state->offset < impl_->state->samples.size());
}

bool SpeechOutput::failed() const {
    if (!impl_->state) return false;
    std::lock_guard lock(impl_->state->mutex);
    return impl_->state->failed || (!impl_->state->done && impl_->state->deadline.elapsed() >= speechTimeoutMs);
}

bool SpeechOutput::mix(std::span<float> output, double gain, int channels) {
    if ((channels != 1 && channels != 2) || output.size() % size_t(channels)
        || !std::isfinite(gain) || gain <= 0 || gain > 1 || !active()) return false;
    std::lock_guard lock(impl_->state->mutex);
    auto& state = *impl_->state;
    const auto count = std::min(output.size() / channels, state.samples.size() - state.offset);
    for (size_t i = 0; i < count; ++i) {
        const auto sample = float(state.samples[state.offset++] * gain);
        for (int channel = 0; channel < channels; ++channel) output[i * channels + channel] += sample;
    }
    return count > 0;
}
