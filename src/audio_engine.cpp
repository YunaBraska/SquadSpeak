#include "audio_engine.hpp"
#ifdef Q_OS_IOS
#include "ios_audio_session.hpp"
#endif
#include <QCoreApplication>
#include <QPointer>
#include <QFile>
#include <QtEndian>
#include <cmath>
#include <cstring>
#include <numbers>
#include <utility>

namespace {
bool transitCue(const QString& kind) {
    return kind == "office-door" || kind == "office-jump";
}

}

QAudioFormat AudioEngine::preferredFormat(const QAudioDevice& device) {
    QAudioFormat preferred;
    preferred.setSampleRate(48000);
    preferred.setChannelCount(2);
    preferred.setSampleFormat(QAudioFormat::Float);
    return device.isFormatSupported(preferred) ? preferred : device.preferredFormat();
}

AudioEngine::AudioEngine() {
    clock_.start();
    playbackTimer_.setInterval(10);
    playbackTimer_.setTimerType(Qt::PreciseTimer);
    connect(&playbackTimer_, &QTimer::timeout, this, [this] {
#ifdef QT_TESTLIB_LIB
        if (inputDevice && (state_.joined || phase_ != Phase::Idle) && clock_.elapsed() >= nextTestFrame_) {
            nextTestFrame_ = clock_.elapsed() + 20;
            if (state_.recording()) {
                std::array<float,1920> pcm{};
                inputDevice(pcm);
                process(pcm);
            }
            if (!state_.deafened || phase_ != Phase::Idle) outputDevice(render(48000));
        }
#endif
        sendCapture();
        advanceNotifications();
        playVoice();
        const auto now = clock_.elapsed();
        if (state_.recording() && inputRecovery_.due(now)) {
            if (capture_ && capture_->bytesAvailable() > 0) consume();
            if (inputRecovery_.due(now)) {
                stopCapture();
                if (state_.permitted && !state_.input.isNull()) beginCapture();
                else inputRecovery_.reset();
            }
        }
        if (state_.joined && !state_.deafened && outputRecovery_.due(now)) {
            closePlayback();
            beginPlayback();
        }
        if ((!state_.joined || (state_.deafened && !state_.recording())) && !state_.preview && phase_ == Phase::Idle && !voiceSink_) playbackTimer_.stop();
        if (now - activityPublishedAt_ >= 50) publish();
    });
}

AudioEngine::~AudioEngine() {
    playbackTimer_.stop();
    stopTest();
    closePlayback();
    stopCapture();
}

void AudioEngine::configure(const State& next) try {
    const auto changed = [](const QAudioDevice& a, const QAudioDevice& b) {
        return a.id()!=b.id() || (!a.isNull() && preferredFormat(a)!=preferredFormat(b));
    };
    const bool input = changed(next.input,state_.input);
    const bool output = changed(next.output,state_.output);
    const bool route = next.route != state_.route;
    const bool loop = next.joined && !next.deafened;
    const bool record = next.permitted && (next.preview || next.recording());
    const bool echo = input || output || next.metering() != state_.metering() || next.echo != state_.echo || next.profile.echoEnabled != state_.profile.echoEnabled;
    if (input || !record) {
        inputRecovery_.reset();
        if (source_) stopCapture();
        if (input) inputFailed_ = false;
    }
    if (output || next.deafened != state_.deafened || next.joined != state_.joined || route) {
        if (output || next.deafened) stopTest();
        if (output) { cancel(false); outputFailed_ = false; }
        outputRecovery_.reset();
        echo_.reset();
        mixer_.resetPlayback();
        if (output || next.deafened || phase_ == Phase::Idle) closePlayback();
    }
    if (next.volume != state_.volume) {
        echo_.reset();
        if (sink_) sink_->setVolume(next.volume);
    }
    if (next.notification != state_.notification && !cuePcm_.isEmpty()) {
        if (!notice_.kind.isEmpty()) notice_.volume = next.notification;
        cueGain_ = next.notification;
    }
    if (next.profile != state_.profile && processor_) processor_->configure(next.profile);
    if (echo) echo_.setSuppression(next.profile.echoEnabled ? next.echo : std::optional(0.));
    if (route || echo || next.transmission != state_.transmission) {
        mixer_.resetCapture();
        localPeak_ = 0;
        lastPacketAt_ = -1;
    }
    if (next.activation != state_.activation) mixer_.setVoiceActivation(next.activation);
    if (next.packetLimit != state_.packetLimit) mixer_.setPacketLimit(next.packetLimit);
    if (next.profile.noiseEnabled != state_.profile.noiseEnabled || next.noise != state_.noise)
        mixer_.setNoiseSuppression(next.profile.noiseEnabled ? next.noise : 0);
    state_ = next;
    if ((state_.joined || state_.preview) && !playbackTimer_.isActive()) playbackTimer_.start();
#ifdef QT_TESTLIB_LIB
    if (inputDevice) {
        if (!processor_) processor_ = std::make_unique<squad::AudioProcessor>(48000,state_.profile);
        format_.setSampleRate(48000);
        return;
    }
#endif
    if (record && !source_ && (!inputFailed_ || input || route)) beginCapture();
    else if (echo && source_) monitorOutput();
    // A route reset discards every queued voice frame. Independent cues and
    // announcements must then resume on a fresh sink, even while deafened.
    if ((loop || phase_ != Phase::Idle) && !voiceSink_ && (!outputFailed_ || output || route)) beginPlayback();
} catch (const std::exception& error) {
    // Never let an exception escape the event dispatcher or keep recording
    // with an earlier session's transmit permission.
    state_.microphone = squad::MicrophoneMode::Off;
    stopCapture();
    setStatus(QCoreApplication::translate("AudioModel", error.what()));
}

void AudioEngine::setPeers(QHash<QString, Peer> peers) {
    if (peers_ == peers) return;
    for (auto it=peers_.cbegin(); it!=peers_.cend(); ++it)
        if (!peers.contains(it.key())) mixer_.remove(it.key());
    peers_ = std::move(peers);
    for (auto it=peers_.cbegin(); it!=peers_.cend(); ++it) {
        mixer_.setGain(it.key(),it->gain);
        mixer_.setAutomatic(it->automatic,it.key());
    }
}

bool AudioEngine::enqueue(QString peer, QByteArray packet, int missing, int quantum, bool last) {
    // Limit pending decoder work, even if a driver blocks during a device change.
    if (queued_.fetch_add(1) >= 512) { --queued_; return false; }
    const auto arrival = clock_.elapsed();
    return QMetaObject::invokeMethod(this,[this, peer=std::move(peer), packet=std::move(packet), missing, quantum, last, arrival] {
        --queued_;
        if (!state_.joined || state_.deafened || !peers_.contains(peer) || clock_.elapsed()-arrival>120) return;
        try { (void)mixer_.receive(peer,packet,arrival,missing,quantum,last); }
        catch (const std::exception& error) { setStatus(QCoreApplication::translate("AudioModel",error.what()),false); }
    },Qt::QueuedConnection);
}

void AudioEngine::setStatus(const QString& message, bool input) {
    emit deviceStatus(message,input,input ? inputFailed_ : outputFailed_);
}

bool AudioEngine::voiceSending() const {
    return state_.sending() && !testingOutput_ && (mixer_.voiceActive() || mixer_.capturePending());
}

bool AudioEngine::talking() const {
    if (!state_.joined) return false;
    const auto now = clock_.elapsed();
    if (voiceSending() && now-lastPacketAt_<=120 && mixer_.transmitLevel()>.001) return true;
    for (auto it=peers_.cbegin(); it!=peers_.cend(); ++it)
        if (!it->music && mixer_.playbackLevel(it.key(), now)>.001) return true;
    return false;
}

void AudioEngine::publish() {
    activityPublishedAt_ = clock_.elapsed();
    if (publishing_.exchange(true)) return;
    Activity values;
    values.sending = voiceSending();
    if (values.sending && lastPacketAt_ >= 0 && activityPublishedAt_ - lastPacketAt_ <= 120)
        values.transmit = mixer_.transmitLevel();
    values.threshold = mixer_.activationThresholdDb();
    if (state_.metering() && !testingOutput_ && localPeak_ > 0 &&
            20 * std::log10(localPeak_) >= values.threshold) values.local = localPeak_;
    localPeak_ = 0;
    values.input = mixer_.activationLevelDb();
    values.speaking = mixer_.voiceActive();
    values.deviceReference = deviceReference_;
    values.retry = source_ && echoCancellation() && outputMonitor_.retryNeeded();
    if (state_.joined && !testingOutput_)
        for (auto it=peers_.cbegin(); it!=peers_.cend(); ++it)
            values.levels.insert(it.key(),mixer_.playbackLevel(it.key(),activityPublishedAt_));
    if (processor_ && state_.preview)
        emit spectrum(processor_->levels(),processor_->filterResponse(),processor_->gainDb(),processor_->highPassHz());
    emit activity(state_.route,values);
}

void AudioEngine::beginCapture() {
    if (state_.input.isNull() || source_ || (!state_.preview && !state_.recording())) return;
    try {
        format_ = preferredFormat(state_.input);
        if (!format_.isValid()) throw std::runtime_error(QT_TRANSLATE_NOOP("AudioModel", "The microphone has no supported audio format"));
#ifdef Q_OS_IOS
        QString sessionError;
        if (!activateIosAudioSession(sessionError))
            throw std::runtime_error(sessionError.isEmpty()
                ? QT_TRANSLATE_NOOP("AudioModel", "Microphone could not be opened") : sessionError.toUtf8().constData());
#endif
        processor_ = std::make_unique<squad::AudioProcessor>(48000, state_.profile);
        source_ = std::make_unique<QAudioSource>(state_.input, format_);
        // Capacity, not a fill target. Keep short callback stalls from
        // discarding microphone samples before the paced sender sees them.
        source_->setBufferSize(format_.bytesForDuration(120000));
        connect(source_.get(), &QAudioSource::stateChanged, this, [this](QtAudio::State state) {
            if (source_ && state == QtAudio::StoppedState && source_->error() != QtAudio::NoError) {
                const QPointer<QAudioSource> failed = source_.get();
                QTimer::singleShot(0, this, [this, failed] {
                    if (!failed || failed != source_.get()) return;
                    inputFailed_ = true;
                    stopCapture();
                    inputRecovery_.failed(clock_.elapsed());
                    setStatus(QCoreApplication::translate("AudioModel", "Microphone capture was stopped by the audio device."));
                });
            }
        });
        capture_ = source_->start();
        if (!capture_ || source_->error() != QtAudio::NoError)
            throw std::runtime_error(QT_TRANSLATE_NOOP("AudioModel", "Microphone could not be opened"));
        connect(capture_, &QIODevice::readyRead, this, &AudioEngine::consume);
        inputFailed_ = false;
        inputRecovery_.opened(clock_.elapsed());
        monitorOutput();
        setStatus({});
        emit captureChanged(source_ != nullptr);
    } catch (const std::exception& error) {
        inputFailed_ = true;
        stopCapture();
        inputRecovery_.failed(clock_.elapsed());
        setStatus(QCoreApplication::translate("AudioModel", error.what()));
    }
}

void AudioEngine::consume() {
    if (!capture_ || !processor_) return;
    pending_.append(capture_->readAll());
    const auto frameBytes = format_.bytesPerFrame();
    const auto usable = (pending_.size() / frameBytes) * frameBytes;
    if (!usable) return;
    inputRecovery_.progress(clock_.elapsed());
    const auto sampleBytes = format_.bytesPerSample();
    std::vector<float> processed;
    processed.reserve(size_t(usable / frameBytes) * 2);
    for (qsizetype offset = 0; offset < usable; offset += frameBytes) {
        std::array<float, 2> frame{};
        for (int channel = 0; channel < 2; ++channel) {
            if (channel == 1 && format_.channelCount() == 1) { frame[1] = frame[0]; break; }
            const auto value = format_.normalizedSampleValue(pending_.constData() + offset + channel * sampleBytes);
            frame[channel] = std::isfinite(value) ? std::clamp(value, -1.0f, 1.0f) : 0.0f;
        }
        processed.insert(processed.end(), frame.begin(), frame.end());
    }
    pending_.remove(0, usable);
    process(processed);
}

void AudioEngine::process(std::span<const float> processed) {
    // A lone speaker only needs a local envelope. Never enqueue their samples
    // for filtering, echo cancellation or encoding, even for a future listener.
    if (state_.metering()) {
        if (processed.empty() || testingOutput_) return;
        double energy = 0;
        for (const float v : processed) energy += double(v) * v;
        localPeak_ = std::max(localPeak_, std::sqrt(energy / processed.size()));
        return;
    }
    try {
        auto reference = outputMonitor_.take();
        const auto now = clock_.elapsed();
        if (!reference.samples.empty()) {
            if (!deviceReference_ || reference.discontinuity) echo_.reset();
            deviceReference_ = true; outputReferenceAt_ = now;
            echo_.render(reference.samples, reference.sampleRate, now, 0);
        } else if (deviceReference_ && now - outputReferenceAt_ > 250) {
            deviceReference_ = false; echo_.reset();
        }
        // Qt provides no capture timestamp. The callback size is not a
        // hardware latency measurement; AEC estimates the remaining delay.
        const bool wasSending = voiceSending();
        const auto packets = mixer_.encode(processed, format_.sampleRate(), state_.sending() && !testingOutput_,
            [this, now](std::span<float> frame) {
                const auto clean = echo_.capture(frame, 48000, now, 0);
                for (size_t i = 0; i < frame.size(); i += 2) {
                    const auto filtered = processor_->filter({clean[i], clean[i + 1]});
                    frame[i] = filtered[0]; frame[i + 1] = filtered[1];
                }
            },
            [this](std::span<const float> raw, std::span<const float> filtered) {
                if (!state_.preview) return; // Spectrum and pitch belong to the microphone preview.
                for (size_t i = 0; i < raw.size(); i += 2) {
                    processor_->observeInput({raw[i], raw[i + 1]});
                    processor_->observeOutput({filtered[i], filtered[i + 1]});
                }
            });
        sendCapture(packets);
        // Packet timing stays independent of the UI. Publish start/stop immediately
        // and share the playback meter's 20 Hz cadence for continuous activity.
        if (voiceSending() != wasSending || now - activityPublishedAt_ >= 50) {
            activityPublishedAt_ = now;
            publish();
        }
    } catch (const std::exception& error) {
        echo_.reset();
        mixer_.resetCapture();
        setStatus(QCoreApplication::translate("AudioModel", error.what()));
        publish();
    }
}

void AudioEngine::sendCapture(QList<QByteArray> packets) {
    if (!state_.sending() || testingOutput_) return;
    const auto now = clock_.elapsed();
    for (const auto& packet : mixer_.pace(std::move(packets), now)) {
        lastPacketAt_ = now;
#ifdef QT_TESTLIB_LIB
        if (encoded) encoded(packet);
#endif
        if (port) {
            const std::lock_guard lock(port->lock);
            // The input device can still be draining a previous room.
            if (port->transmission!=state_.transmission) continue;
            if (port->capture) {
                port->capture(packet);
                continue;
            }
        }
        bool wake;
        {
            // At most six 20 ms frames, even if the transport is stalled.
            // Wake it once and release the lock before dispatching anything.
            const std::lock_guard lock(packetLock_);
            wake = outgoing_.isEmpty();
            if (outgoing_.size() == 6) outgoing_.removeFirst();
            outgoing_.append(Packet{state_.transmission, packet, now});
        }
        if (wake) emit packetsReady();
    }
}

QList<AudioEngine::Packet> AudioEngine::takePackets() {
    const std::lock_guard lock(packetLock_);
    return std::exchange(outgoing_, {});
}

void AudioEngine::monitorOutput(bool retry) {
    outputMonitor_.stop();
    outputReferenceAt_ = -1; deviceReference_ = false;
    echo_.reset();
    if (source_ && echoCancellation() && !state_.output.isNull())
        outputMonitor_.start(state_.output.id(), retry);
    publish();
}

void AudioEngine::stopCapture() {
    outputMonitor_.stop();
    outputReferenceAt_ = -1; deviceReference_ = false;
    echo_.reset();
    capture_ = nullptr;
    localPeak_ = 0;
    if (source_) {
        source_->disconnect(this);
        source_->stop();
        source_.reset();
    }
    processor_.reset();
    pending_.clear();
    mixer_.resetCapture();
    setStatus(QCoreApplication::translate("AudioModel", "Microphone preview is off."));
    emit captureChanged(source_ != nullptr);
    publish();
}

bool AudioEngine::testOutput() {
    if (state_.deafened || state_.output.isNull()) return false;
    cancel(false);
    if (sink_) sink_->reset();
    sink_.reset();
    tone_.close();
    const auto format = state_.output.preferredFormat();
    if (!format.isValid()) { setStatus(QCoreApplication::translate("AudioModel", "The output provides no usable audio format."), false); return false; }
    const auto frames = format.sampleRate() / 3;
    QByteArray data(frames * format.bytesPerFrame(), '\0');
    for (int frame = 0; frame < frames; ++frame) {
        const auto edge = std::min({1.0, double(frame) / (format.sampleRate() * 0.02), double(frames - frame - 1) / (format.sampleRate() * 0.02)});
        const auto value = 0.15 * edge * std::sin(2 * std::numbers::pi * 440 * frame / format.sampleRate());
        for (int channel = 0; channel < format.channelCount(); ++channel) {
            auto* dest = data.data() + frame * format.bytesPerFrame() + channel * format.bytesPerSample();
            switch (format.sampleFormat()) {
            case QAudioFormat::Float: { const float v = value; std::memcpy(dest, &v, sizeof(v)); break; }
            case QAudioFormat::Int16: { const qint16 v = qRound(value * 32767); std::memcpy(dest, &v, sizeof(v)); break; }
            case QAudioFormat::Int32: { const qint32 v = qRound64(value * 2147483647); std::memcpy(dest, &v, sizeof(v)); break; }
            case QAudioFormat::UInt8: *dest = char(qRound((value + 1) * 127.5)); break;
            default: setStatus(QCoreApplication::translate("AudioModel", "The output format is not supported."), false); return false;
            }
        }
    }
    tone_.setData(data);
    tone_.open(QIODevice::ReadOnly);
    sink_ = std::make_unique<QAudioSink>(state_.output, format);
    sink_->setVolume(state_.deafened ? 0 : state_.volume);
    connect(sink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (sink_ && state == QtAudio::StoppedState && sink_->error() != QtAudio::NoError)
            setStatus(QCoreApplication::translate("AudioModel", "The test tone could not be played."), false);
    });
    testingOutput_ = true;
    emit testingChanged(testingOutput_);
    sink_->start(&tone_);
    connect(sink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (state == QtAudio::IdleState || state == QtAudio::StoppedState) {
            testingOutput_ = false;
            emit testingChanged(testingOutput_);
        }
    });
    return true;
}

void AudioEngine::stopTest() {
    if (sink_) sink_->reset();
    sink_.reset();
    tone_.close();
    if (testingOutput_) {
        testingOutput_ = false;
        emit testingChanged(false);
    }
}

void AudioEngine::notify(quint64 token, const Notice& notice, const QString& voice) {
    noticeToken_ = token;
    notice_ = notice;
    urgent_ = false;
    voice_ = voice;
    phase_ = Phase::Tone;
    started_ = clock_.elapsed();
    // All bundled cues are canonical PCM16 WAVs. Feed them through the
    // voice sink so a second multimedia event dispatcher is never needed.
    QFile file(":/qt/qml/SquadSpeak/ui/sounds/" + notice.sound + ".wav");
    cuePcm_ = file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray{};
    const auto* wav = cuePcm_.constData();
    cueChannels_ = cuePcm_.size() > 44 ? qFromLittleEndian<quint16>(wav + 22) : 0;
    if ((cueChannels_ != 1 && cueChannels_ != 2) ||
        std::memcmp(wav, "RIFF", 4) || std::memcmp(wav + 8, "WAVEfmt ", 8) ||
        qFromLittleEndian<quint16>(wav + 20) != 1 || qFromLittleEndian<quint32>(wav + 24) != 24000 ||
        qFromLittleEndian<quint16>(wav + 34) != 16 || std::memcmp(wav + 36, "data", 4) ||
        qFromLittleEndian<quint32>(wav + 40) != cuePcm_.size() - 44 || (cuePcm_.size() - 44) % (2 * cueChannels_)) {
        cuePcm_.clear();
        setStatus(QCoreApplication::translate("AudioModel","The test tone could not be played."), false);
    }
    cueGain_ = notice.speechVolume < notice.volume && talking() ? notice.speechVolume : notice.volume;
    cueFrame_ = 0;
#ifdef QT_TESTLIB_LIB
    if (!outputDevice) cueGain_ = 0;
#endif
    if (!cuePcm_.isEmpty()) beginPlayback();
    if (phase_ == Phase::Idle) return;
    if (!playbackTimer_.isActive()) playbackTimer_.start();
}

void AudioEngine::stopCue() {
    if (phase_ == Phase::Tone && notice_.kind.startsWith("office-")) cuePcm_.clear();
}

void AudioEngine::cancel(bool speechOnly) {
    if (!speechOnly) {
        cuePcm_.clear();
        phase_ = Phase::Idle;
    }
    speech_.stop();
    notice_.text.clear();
    if (phase_ != Phase::Tone && (state_.deafened || !state_.joined)) closePlayback();
}

void AudioEngine::advanceNotifications() {
    if (phase_ == Phase::Idle) return;
    if (phase_ == Phase::Tone) {
        if (notice_.kind.startsWith("office-") &&
            (state_.deafened || testingOutput_ || (!transitCue(notice_.kind) && talking()))) stopCue();
        if (notice_.speechVolume < notice_.volume && !cuePcm_.isEmpty()) {
            const auto level = cueGain_;
            if (state_.deafened || testingOutput_ || urgent_) {
                if (level <= notice_.volume*.18) cuePcm_.clear();
                else cueGain_ = level-notice_.volume*.18;
            } else if (level > notice_.speechVolume + 1e-6 && talking()) {
                cueGain_ = std::max(notice_.speechVolume, level - notice_.volume * .14);
            }
        }
        // Play the cue immediately. Only its speech waits for the initial
        // voice inventory, within the existing cue deadline.
        const bool pendingVoice = !notice_.text.isEmpty() && voice_.isEmpty() && !testingOutput_;
        if (!cuePcm_.isEmpty() || pendingVoice) {
            if (clock_.elapsed() - started_ <= 5000) return;
            setStatus(cuePcm_.isEmpty() ? QCoreApplication::translate("AudioModel","Speech output is unavailable.")
                : QCoreApplication::translate("AudioModel","The test tone could not be played."), false);
            cuePcm_.clear();
        }
        if (!notice_.text.isEmpty() && !voice_.isEmpty() && !testingOutput_) {
            beginPlayback();
            if (phase_ == Phase::Idle) return;
            auto rate = playback_ ? playbackFormat_.sampleRate() : 0;
#ifdef QT_TESTLIB_LIB
            if (outputDevice) rate = 48000;
#endif
            if (rate && speech_.start(notice_.text, rate, voice_)) {
                phase_ = Phase::Speech;
                emit cueProgress(noticeToken_, "speech");
                return;
            }
            setStatus(QCoreApplication::translate("AudioModel","Speech output is unavailable."), false);
        }
    } else if (phase_ == Phase::Speech) {
        if (speech_.active()) return;
        if (speech_.failed()) setStatus(QCoreApplication::translate("AudioModel","Speech output is unavailable."), false);
        speech_.stop();
        drain_ = voiceSink_ ? voiceSink_->processedUSecs() + playbackFormat_.durationForBytes(
            voiceSink_->bufferSize() - voiceSink_->bytesFree()) : 0;
        phase_ = Phase::Drain;
    }
    if (phase_ == Phase::Drain && voiceSink_ && voiceSink_->state() != QtAudio::IdleState &&
            voiceSink_->processedUSecs() < drain_) return;
    phase_ = Phase::Idle;
    emit cueProgress(noticeToken_, "finished");
}

void AudioEngine::beginPlayback() {
#ifdef QT_TESTLIB_LIB
    if (outputDevice) return;
#endif
    if (voiceSink_ || state_.output.isNull() || ((!state_.joined || state_.deafened) && phase_ == Phase::Idle)) return;
    playbackFormat_ = preferredFormat(state_.output);
    if (!playbackFormat_.isValid()) {
        outputRecovery_.reset();
        outputFailed_ = true;
        setStatus(QCoreApplication::translate("AudioModel", "No usable format for voice playback."), false);
        return;
    }
    voiceSink_ = std::make_unique<QAudioSink>(state_.output, playbackFormat_);
    voiceSink_->setBufferSize(playbackFormat_.bytesForDuration(80000));
    voiceSink_->setVolume(1);
    connect(voiceSink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (voiceSink_ && state == QtAudio::StoppedState && voiceSink_->error() != QtAudio::NoError) {
            const QPointer<QAudioSink> failed = voiceSink_.get();
            QTimer::singleShot(0, this, [this, failed] {
                if (!failed || failed != voiceSink_.get()) return;
                outputFailed_ = true;
                if (phase_ != Phase::Idle) { cancel(false); emit cueProgress(noticeToken_,"finished"); }
                echo_.reset();
                closePlayback();
                outputRecovery_.failed(clock_.elapsed());
                setStatus(QCoreApplication::translate("AudioModel", "Voice playback could not be opened."), false);
            });
        }
    });
    playback_ = voiceSink_->start();
    const bool recovering = outputFailed_;
    outputFailed_ = !playback_ || voiceSink_->error() != QtAudio::NoError;
    if (outputFailed_) {
        if (phase_ != Phase::Idle) { cancel(false); emit cueProgress(noticeToken_,"finished"); }
        closePlayback();
        outputRecovery_.failed(clock_.elapsed());
        setStatus(QCoreApplication::translate("AudioModel", "Voice playback could not be opened."), false);
        return;
    }
    outputRecovery_.opened(clock_.elapsed());
    if (recovering) setStatus({}, false);
}

void AudioEngine::closePlayback() {
    // Destruction drains queued audio. Muting, cancelling and disconnecting
    // must stop it immediately, including the native stream.
    if (voiceSink_) voiceSink_->reset();
    voiceSink_.reset();
    playback_ = nullptr;
}

std::vector<float> AudioEngine::render(int sampleRate) {
    auto samples = mixer_.render(sampleRate, clock_.elapsed(), filter_);
    if (state_.deafened || !state_.joined) std::fill(samples.begin(), samples.end(), 0);
    if (!cuePcm_.isEmpty()) {
        const auto frames = (cuePcm_.size() - 44) / (2 * cueChannels_);
        const auto* pcm = cuePcm_.constData() + 44;
        const double step = 24000. / sampleRate;
        for (size_t i = 0; i + 1 < samples.size() && cueFrame_ < frames; i += 2, cueFrame_ += step) {
            const auto first = qsizetype(cueFrame_);
            const auto next = std::min(first + 1, frames - 1);
            for (int c = 0; c < 2; ++c) {
                const auto* base = pcm + (cueChannels_ == 2 ? c * 2 : 0);
                const auto a = qFromLittleEndian<qint16>(base + 2 * first * cueChannels_);
                const auto b = qFromLittleEndian<qint16>(base + 2 * next * cueChannels_);
                samples[i+c] += float((a + (b - a) * (cueFrame_ - first)) * (cueGain_ / 32768.));
            }
        }
        if (cueFrame_ >= frames) cuePcm_.clear();
    }
    speech_.mix(samples, state_.notification, 2);
    if (testingOutput_) std::fill(samples.begin(), samples.end(), 0);
    return samples;
}

void AudioEngine::playVoice() {
    if (!voiceSink_ || !playback_) return;
    if ((!state_.joined || state_.deafened) && !speech_.active() && cuePcm_.isEmpty()) {
        // Drain the last announcement block, then release native output. Do not
        // keep feeding silence while the conversation is muted.
        if (voiceSink_->state() == QtAudio::IdleState) { closePlayback(); }
        return;
    }
    const auto required = playbackFormat_.bytesForDuration(20000);
    const auto blocks = squad::VoiceMixer::playbackBlocks(voiceSink_->bytesFree(), required);
    for (int i = 0; i < blocks; ++i) {
        if (!writePlaybackBlock()) break;
    }
}

bool AudioEngine::writePlaybackBlock() {
    try {
        auto samples = render(playbackFormat_.sampleRate());
        QByteArray data(qsizetype(samples.size() / 2) * playbackFormat_.bytesPerFrame(), '\0');
        for (size_t frame = 0; frame < samples.size() / 2; ++frame) {
            for (int channel = 0; channel < playbackFormat_.channelCount(); ++channel) {
                const auto value = std::clamp(playbackFormat_.channelCount() == 1
                    ? (samples[frame * 2] + samples[frame * 2 + 1]) * 0.5f
                    : channel < 2 ? samples[frame * 2 + channel] : 0.0f, -1.0f, 1.0f);
                auto* dest = data.data() + frame * playbackFormat_.bytesPerFrame() + channel * playbackFormat_.bytesPerSample();
                switch (playbackFormat_.sampleFormat()) {
                case QAudioFormat::Float: std::memcpy(dest, &value, sizeof(value)); break;
                case QAudioFormat::Int16: { const qint16 v = qRound(value * 32767); std::memcpy(dest, &v, sizeof(v)); break; }
                case QAudioFormat::Int32: { const qint32 v = qRound64(double(value) * 2147483647); std::memcpy(dest, &v, sizeof(v)); break; }
                case QAudioFormat::UInt8: *dest = char(qRound((value + 1) * 127.5)); break;
                default: throw std::runtime_error(QT_TRANSLATE_NOOP("AudioModel", "Unsupported voice output sample format"));
                }
            }
        }
        const auto queuedMs = int(std::clamp<qint64>(playbackFormat_.durationForBytes(
            voiceSink_->bufferSize() - voiceSink_->bytesFree()) / 1000, 0, 500));
        const auto written = playback_->write(data);
        if (written != data.size()) {
            echo_.reset();
            setStatus(QCoreApplication::translate("AudioModel", "Voice playback could not play the audio block completely."), false);
            return false;
        }
        outputRecovery_.progress(clock_.elapsed());
        if (source_ && echoCancellation() && !deviceReference_) {
            // Read back quantized PCM, then apply the same linear volume as
            // QAudioSink. Unplayed/partial blocks never become a reference.
            for (size_t frame = 0; frame < samples.size() / 2; ++frame)
                for (int channel = 0; channel < 2; ++channel)
                    samples[frame * 2 + channel] = playbackFormat_.normalizedSampleValue(data.constData()
                        + frame * playbackFormat_.bytesPerFrame()
                        + (playbackFormat_.channelCount() == 1 ? 0 : channel) * playbackFormat_.bytesPerSample());
            echo_.render(samples, playbackFormat_.sampleRate(), clock_.elapsed(), queuedMs, 2);
        }
        return true;
    } catch (const std::exception& error) {
        echo_.reset();
        outputFailed_ = true;
        if (phase_ != Phase::Idle) { cancel(false); emit cueProgress(noticeToken_,"finished"); }
        closePlayback();
        outputRecovery_.failed(clock_.elapsed());
        setStatus(QCoreApplication::translate("AudioModel", error.what()), false);
        return false;
    }
}
