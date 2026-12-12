#include "speech_output.hpp"

#include <QByteArray>
#include <QElapsedTimer>
#include <QtEndian>
#include <algorithm>
#include <cmath>
#include <memory>
#include <mutex>
#include <samplerate.h>
#include <functional>
#include <vector>

#include <roapi.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Media.SpeechSynthesis.h>
#include <winrt/Windows.Storage.Streams.h>

using winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Media::SpeechSynthesis::SpeechSynthesisStream;
using winrt::Windows::Media::SpeechSynthesis::SpeechSynthesizer;
using winrt::Windows::Storage::Streams::DataReader;

namespace {
struct Apartment {
    const HRESULT result = RoInitialize(RO_INIT_SINGLETHREADED);
    ~Apartment() { if (SUCCEEDED(result)) RoUninitialize(); }
    [[nodiscard]] bool usable() const { return SUCCEEDED(result) || result == RPC_E_CHANGED_MODE; }
};
}

struct SpeechOutput::Impl {
    Apartment apartment;
    struct State {
        std::mutex mutex;
        std::vector<float> samples;
        size_t offset = 0;
        int rate = 0;
        bool done = false;
        bool stopped = false;
        bool failed = false;
        QElapsedTimer deadline;
        std::function<void()> cancel;
    };
    SpeechSynthesizer synthesizer{nullptr};
    std::shared_ptr<State> state;
};

namespace {
constexpr qsizetype maxEncodedBytes = 8 * 1024 * 1024;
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
    return state->stopped || state->deadline.elapsed() >= 35000;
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

template <typename State>
void readStream(const SpeechSynthesisStream& stream, const std::shared_ptr<State>& state) {
    if (cancelled(state)) return;
    const auto size = stream.Size();
    if (!size || size > maxEncodedBytes) { fail(state); return; }
    DataReader reader(stream.GetInputStreamAt(0));
    auto operation = reader.LoadAsync(uint32_t(size));
    {
        std::lock_guard lock(state->mutex);
        if (state->stopped) { operation.Cancel(); return; }
        state->cancel = [operation] { operation.Cancel(); };
    }
    operation.Completed([reader, size, state](auto completed, AsyncStatus status) {
        {
            std::lock_guard lock(state->mutex);
            state->cancel = {};
        }
        if (cancelled(state)) return;
        try {
            if (status != AsyncStatus::Completed || completed.GetResults() != size) {
                fail(state); return;
            }
            QByteArray encoded(qsizetype(size), Qt::Uninitialized);
            auto* bytes = reinterpret_cast<uint8_t*>(encoded.data());
            reader.ReadBytes(winrt::array_view<uint8_t>(bytes, bytes + size));
            reader.Close();
            if (!decode(encoded, state)) fail(state);
        } catch (const winrt::hresult_error&) { fail(state); }
    });
}
}

SpeechOutput::SpeechOutput() : impl_(std::make_unique<Impl>()) {}
SpeechOutput::~SpeechOutput() { stop(); }

void SpeechOutput::stop() {
    if (!impl_->state) return;
    std::function<void()> cancel;
    {
        std::lock_guard lock(impl_->state->mutex);
        impl_->state->stopped = true;
        impl_->state->samples.clear();
        cancel = std::move(impl_->state->cancel);
    }
    // Cancellation and cleanup may race a completed native operation.
    try { if (cancel) cancel(); } catch (const winrt::hresult_error&) {}
    try { if (impl_->synthesizer) impl_->synthesizer.Close(); } catch (const winrt::hresult_error&) {}
    impl_->synthesizer = nullptr;
    impl_->state.reset();
}

QVariantList SpeechOutput::voices() {
    QVariantList result;
    Apartment apartment;
    if (!apartment.usable()) return result;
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
    if (!impl_->apartment.usable()) return false;
    try {
        auto selected = SpeechSynthesizer::DefaultVoice();
        if (!voice.isEmpty() && voice != "system") {
            selected = nullptr;
            for (const auto& candidate : SpeechSynthesizer::AllVoices())
                if (candidate.Id() == voice.toStdWString()) { selected = candidate; break; }
            if (!selected) return false;
        }
        stop();
        auto state = std::make_shared<Impl::State>();
        state->rate = sampleRate; state->deadline.start();
        impl_->state = state;
        impl_->synthesizer = SpeechSynthesizer();
        impl_->synthesizer.Voice(selected);
        auto operation = impl_->synthesizer.SynthesizeTextToStreamAsync(text.toStdWString());
        {
            std::lock_guard lock(state->mutex);
            state->cancel = [operation]() mutable { operation.Cancel(); };
        }
        operation.Completed(
            [state](auto operation, AsyncStatus status) {
                {
                    std::lock_guard lock(state->mutex);
                    state->cancel = {};
                }
                if (cancelled(state)) return;
                if (status != AsyncStatus::Completed) { fail(state); return; }
                try {
                    auto stream = operation.GetResults();
                    readStream(stream, state);
                } catch (const winrt::hresult_error&) { fail(state); }
            });
        return true;
    } catch (const winrt::hresult_error&) { stop(); return false; }
}

bool SpeechOutput::active() const {
    if (!impl_->state) return false;
    std::lock_guard lock(impl_->state->mutex);
    return !impl_->state->stopped && impl_->state->deadline.elapsed() < 35000
        && (!impl_->state->done || impl_->state->offset < impl_->state->samples.size());
}

bool SpeechOutput::failed() const {
    if (!impl_->state) return false;
    std::lock_guard lock(impl_->state->mutex);
    return impl_->state->failed || (!impl_->state->done && impl_->state->deadline.elapsed() >= 35000);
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
