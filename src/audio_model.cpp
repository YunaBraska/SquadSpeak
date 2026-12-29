#include "audio_model.hpp"
#ifdef Q_OS_IOS
#include "ios_audio_session.hpp"
#endif

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QUrl>
#include <QPermission>
#include <QPointer>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <numbers>
#include <stdexcept>
#include <utility>

namespace {
bool transitCue(const QString& kind) {
    return kind == "office-door" || kind == "office-jump";
}

bool finale(const QString& kind) {
    return kind=="game-win" || kind=="game-triumph" || kind=="game-end" || kind=="game-draw";
}

// Only accept complete names from the embedded resource collection, never paths from callers.
bool gameCue(const QString& kind) {
    static const auto names = [] {
        QSet<QString> result;
        const QDir sounds(":/qt/qml/SquadSpeak/ui/sounds");
        for (const auto& file : sounds.entryList({"game-*.wav","piece-*.wav"}, QDir::Files))
            result.insert(file.chopped(4));
        return result;
    }();
    return names.contains(kind);
}

QVariantList deviceList(const QList<QAudioDevice>& devices) {
    QVariantList result{QVariantMap{{"label", QCoreApplication::translate("AudioModel", "System default")}, {"deviceId", ""}}};
    for (const auto& device : devices)
        result.push_back(QVariantMap{{"label", device.description()}, {"deviceId", QString::fromLatin1(device.id().toHex())}});
    return result;
}
int selectedIndex(const QList<QAudioDevice>& devices, const QByteArray& selected) {
    if (selected.isEmpty()) return 0;
    const auto match = std::find_if(devices.begin(), devices.end(), [&](const auto& device) { return device.id() == selected; });
    return match == devices.end() ? -1 : int(std::distance(devices.begin(), match)) + 1;
}
QVariantList spectrum(const std::array<double, squad::AudioLevels::spectrumSize>& values) {
    QVariantList result;
    result.reserve(values.size());
    for (const auto value : values) result.push_back(value);
    return result;
}
}

AudioModel::AudioModel(const QString& settingsFile, QObject* parent) try
    : QObject(parent), profiles_(settingsFile),
      language_(settingsFile.isEmpty() ? QString{} : settingsFile + ".languages.json", this) {
#ifdef QT_TESTLIB_LIB
    // Exercise actual decoding and completion in the test runner without audible output.
    eventSound_.setMuted(true);
#endif
    connect(&language_, &LocalLanguage::capabilitiesChanged, this, [this] { setAppLanguage(botLanguage_); });
    setAppLanguage("en");
    connect(&devices_, &QMediaDevices::audioInputsChanged, this, &AudioModel::refreshDevices);
    connect(&devices_, &QMediaDevices::audioOutputsChanged, this, &AudioModel::refreshDevices);
    connect(this, &AudioModel::statusChanged, this, &AudioModel::readinessChanged);
    connect(this, &AudioModel::devicesChanged, this, &AudioModel::readinessChanged);
    meter_.setInterval(50);
    connect(&meter_, &QTimer::timeout, this, [this] {
        if (!processor_ || !wantsCapture_) return;
        levels_ = processor_->levels();
        filterResponse_ = processor_->filterResponse();
        emit levelsChanged();
    });
    levels_.inputSpectrum.fill(-96);
    levels_.outputSpectrum.fill(-96);
    clock_.start();
    playbackTimer_.setInterval(10);
    playbackTimer_.setTimerType(Qt::PreciseTimer);
    connect(&playbackTimer_, &QTimer::timeout, this, [this] {
        sendCapture();
        advanceNotifications();
        playVoice();
        const auto now = clock_.elapsed();
        if (voiceActive_ && transmitEnabled_ && inputRecovery_.due(now)) {
            // A busy event loop can delay readyRead even while the device works.
            if (capture_ && capture_->bytesAvailable() > 0) consume();
            if (inputRecovery_.due(now)) {
                stopCapture();
                if (qApp->checkPermission(QMicrophonePermission{}) == Qt::PermissionStatus::Granted && !input_.isNull())
                    beginCapture();
                else inputRecovery_.reset();
            }
        }
        if (voiceActive_ && !deafened_ && outputRecovery_.due(now)) {
            closePlayback();
            beginPlayback();
        }
        if (!voiceActive_ && !notificationsActive() && !voiceSink_) playbackTimer_.stop();
        if (clock_.elapsed() - activityPublishedAt_ >= 50) {
            activityPublishedAt_ = clock_.elapsed(); emit activityChanged();
        }
    });
    refreshDevices();
} catch (const std::exception& error) {
    throw std::runtime_error(tr(error.what()).toUtf8().constData());
}

QVariantList AudioModel::inputs() const { return deviceList(QMediaDevices::audioInputs()); }
bool AudioModel::observeContacts(const QStringList& ids) {
    try {
        profiles_.observeContacts(ids);
        return language_.observeContacts(ids);
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}
QVariantList AudioModel::outputs() const { return deviceList(QMediaDevices::audioOutputs()); }
int AudioModel::inputIndex() const { return selectedIndex(QMediaDevices::audioInputs(), profiles_.selection(true)); }
int AudioModel::outputIndex() const { return selectedIndex(QMediaDevices::audioOutputs(), profiles_.selection(false)); }
QString AudioModel::inputName() const { return input_.isNull() ? tr("No selected microphone is available") : input_.description(); }
QString AudioModel::outputName() const { return output_.isNull() ? tr("No selected output is available") : output_.description(); }
QVariantList AudioModel::inputSpectrum() const { return spectrum(levels_.inputSpectrum); }
QVariantList AudioModel::outputSpectrum() const { return spectrum(levels_.outputSpectrum); }
QVariantList AudioModel::filterResponse() const { return spectrum(filterResponse_); }
double AudioModel::maximumFrequency() const { return 20000; }
bool AudioModel::inputReady() const {
    return inputAvailable() && !inputFailed_ && qApp->checkPermission(QMicrophonePermission{}) == Qt::PermissionStatus::Granted;
}

QAudioDevice AudioModel::resolve(const QList<QAudioDevice>& devices, const QByteArray& selected, bool input) {
    if (selected.isEmpty()) return input ? QMediaDevices::defaultAudioInput() : QMediaDevices::defaultAudioOutput();
    const auto match = std::find_if(devices.begin(), devices.end(), [&](const auto& device) { return device.id() == selected; });
    return match == devices.end() ? QAudioDevice{} : *match;
}

QAudioFormat AudioModel::captureFormat(const QAudioDevice& device) {
    QAudioFormat preferred;
    preferred.setSampleRate(48000);
    preferred.setChannelCount(2);
    preferred.setSampleFormat(QAudioFormat::Float);
    return device.isFormatSupported(preferred) ? preferred : device.preferredFormat();
}

void AudioModel::setStatus(QString status, bool input) {
    (input ? inputStatus_ : outputStatus_) = std::move(status);
    emit statusChanged();
}

void AudioModel::refreshDevices() {
    const auto input = resolve(QMediaDevices::audioInputs(), profiles_.selection(true), true);
    const auto output = resolve(QMediaDevices::audioOutputs(), profiles_.selection(false), false);
    const bool inputChanged = input.id() != input_.id()
        || (!input.isNull() && captureFormat(input) != captureFormat(input_));
    const bool outputChanged = output.id() != output_.id()
        || (!output.isNull() && captureFormat(output) != captureFormat(output_));
    const bool resume = wantsCapture_;
    if (inputChanged) {
        inputRecovery_.reset();
        stopCapture();
        wantsCapture_ = resume;
        input_ = input;
        inputFailed_ = false;
        profile_ = {};
        noiseSuppression_ = 0;
        echoSuppression_.reset();
        echo_.setSuppression(echoSuppression_).reset();
        mixer_.setNoiseSuppression(0);
        activation_ = {};
        applyActivation();
        filterResponse_.fill(0.0);
    }
    if (outputChanged) {
        outputRecovery_.reset();
        outputMonitor_.stop();
        outputReferenceAt_ = -1; deviceReference_ = false;
        echo_.reset();
        if (sink_) sink_->reset();
        sink_.reset();
        tone_.close();
        testingOutput_ = false;
        closePlayback();
        mixer_.resetPlayback();
        participantVolumes_.clear();
        cancelNotifications();
        output_ = output;
        outputFailed_ = false;
        outputVolume_ = 0.5;
        musicVolume_ = 0.175;
        notificationVolume_ = 0.5;
        readBotMessages_ = false;
        botVoiceId_.clear();
    }
    try {
        if (inputChanged && !input_.isNull()) {
            profile_ = profiles_.input(input_.id());
            filterResponse_ = squad::AudioProcessor(48000, profile_).filterResponse();
            noiseSuppression_ = profiles_.noiseSuppression(input_.id());
            mixer_.setNoiseSuppression(profile_.noiseEnabled ? noiseSuppression_ : 0);
            echoSuppression_ = profiles_.echoSuppression(input_.id());
            echo_.setSuppression(profile_.echoEnabled ? echoSuppression_ : std::optional(0.0));
            activation_ = profiles_.voiceActivation(input_.id());
            applyActivation();
        }
    } catch (const std::exception& error) {
        setStatus(tr(error.what()));
    }
    try {
        if (outputChanged && !output_.isNull()) {
            setStatus({}, false);
            outputVolume_ = profiles_.output(output_.id());
            musicVolume_ = profiles_.musicVolume(output_.id());
            notificationVolume_ = profiles_.notificationVolume(output_.id());
            readBotMessages_ = profiles_.readBotMessages(output_.id());
            botVoiceId_ = profiles_.botVoice(output_.id());
            automaticVolume_ = profiles_.automaticVolume(output_.id());
            mixer_.setAutomatic(automaticVolume_);
            setParticipants(participants_, language_.channel());
            beginPlayback();
            monitorOutput();
        }
    } catch (const std::exception& error) {
        setStatus(tr(error.what()), false);
    }
    if (outputChanged) setAppLanguage(botLanguage_);
    if (inputChanged && (wantsCapture_ || (voiceActive_ && transmitEnabled_))) {
        if (input_.isNull()) setStatus(tr("Microphone disconnected. Recording paused until the device returns."));
        else ensureCapture();
    }
    emit runningChanged();
    emit devicesChanged();
    emit profileChanged();
    emit levelsChanged();
    emit activityChanged();
}

bool AudioModel::select(bool input, const QString& deviceId) {
    const auto devices = input ? QMediaDevices::audioInputs() : QMediaDevices::audioOutputs();
    const auto match = std::find_if(devices.begin(), devices.end(), [&](const auto& device) {
        return QString::fromLatin1(device.id().toHex()) == deviceId;
    });
    if (!deviceId.isEmpty() && match == devices.end()) {
        setStatus(tr("The selected audio device is no longer available."), input);
        return false;
    }
    try {
        profiles_.select(input, deviceId.isEmpty() ? QByteArray{} : match->id());
        setStatus({}, input);
        refreshDevices();
        return true;
    } catch (const std::exception& error) {
        setStatus(tr(error.what()), input);
        return false;
    }
}

bool AudioModel::selectInput(const QString& deviceId) { return select(true, deviceId); }
bool AudioModel::selectOutput(const QString& deviceId) { return select(false, deviceId); }
QVariantMap AudioModel::filtersEnabled() const {
    return {{"gain", profile_.gainEnabled}, {"highPass", profile_.highPassEnabled}, {"lowPass", profile_.lowPassEnabled}, {"noise", profile_.noiseEnabled}, {"echo", profile_.echoEnabled}};
}

bool AudioModel::setFilterEnabled(const QString& filter, bool enabled) {
    auto next = profile_;
    if (filter == "gain") next.gainEnabled = enabled;
    else if (filter == "highPass") next.highPassEnabled = enabled;
    else if (filter == "lowPass") next.lowPassEnabled = enabled;
    else if (filter == "noise") next.noiseEnabled = enabled;
    else if (filter == "echo") next.echoEnabled = enabled;
    else return false;
    if (next == profile_) return true;
    return updateProfile(next);
}

bool AudioModel::setGainDb(double value) { auto next = profile_; next.gainDb = value; next.gainAutomatic = false; return updateProfile(next); }
bool AudioModel::setHighPassHz(double value) { auto next = profile_; next.highPassHz = value; next.highPassAutomatic = false; return updateProfile(next); }
bool AudioModel::setLowPassHz(double value) { auto next = profile_; next.lowPassHz = value; return updateProfile(next); }
bool AudioModel::setGainAutomatic(bool value) { auto next = profile_; next.gainDb = effectiveGainDb(); next.gainAutomatic = value; return updateProfile(next); }
bool AudioModel::setHighPassAutomatic(bool value) { auto next = profile_; next.highPassHz = effectiveHighPassHz(); next.highPassAutomatic = value; return updateProfile(next); }

bool AudioModel::setNoiseSuppression(double value) {
    if (input_.isNull()) return false;
    try {
        profiles_.saveNoiseSuppression(input_.id(), value);
        mixer_.setNoiseSuppression(profile_.noiseEnabled ? value : 0);
        noiseSuppression_ = value;
        emit profileChanged();
        emit activityChanged();
        return true;
    } catch (const std::exception& error) {
        setStatus(tr(error.what()));
        emit profileChanged();
        return false;
    }
}

bool AudioModel::setActivationAutomatic(bool automatic) {
    auto next = activation_;
    next.automatic = automatic;
    next.thresholdDb = mixer_.activationThresholdDb();
    return updateActivation(next);
}

bool AudioModel::setActivationThresholdDb(double value) {
    auto next = activation_;
    next.thresholdDb = value;
    next.automatic = false;
    return updateActivation(next);
}

bool AudioModel::setActivationMinimum(bool enabled, double value) {
    auto next = activation_;
    next.minimumEnabled = enabled;
    next.minimumDb = value;
    return updateActivation(next);
}

bool AudioModel::updateActivation(squad::VoiceActivation activation) {
    if (input_.isNull()) return false;
    try {
        profiles_.saveVoiceActivation(input_.id(), activation);
        activation_ = activation;
        applyActivation();
        emit profileChanged();
        emit activityChanged();
        return true;
    } catch (const std::exception& error) {
        setStatus(tr(error.what()));
        emit profileChanged();
        emit activityChanged();
        return false;
    }
}

bool AudioModel::updateProfile(squad::InputProfile profile) {
    if (input_.isNull()) return false;
    try {
        // Validate at the boundary before persistence or changing the live path.
        const squad::AudioProcessor validated(48000, profile);
        profiles_.saveInput(input_.id(), profile);
        const bool echoChanged = profile_.echoEnabled != profile.echoEnabled;
        profile_ = profile;
        mixer_.setNoiseSuppression(profile_.noiseEnabled ? noiseSuppression_ : 0);
        if (echoChanged) {
            echo_.setSuppression(profile_.echoEnabled ? echoSuppression_ : std::optional(0.0));
            mixer_.resetCapture();
            monitorOutput();
        }
        filterResponse_ = validated.filterResponse();
        if (processor_) processor_->configure(profile);
        emit profileChanged();
        emit levelsChanged();
        return true;
    } catch (const std::exception& error) {
        setStatus(tr(error.what()));
        emit profileChanged();
        return false;
    }
}

bool AudioModel::setDeafened(bool deafened) {
    if (deafened_ == deafened) return true;
    deafened_ = deafened;
    outputRecovery_.reset();
    echo_.reset();
    if (deafened_) {
        language_.suspend(true);
        if (sink_) sink_->reset();
        sink_.reset();
        tone_.close();
        if (testingOutput_) {
            testingOutput_ = false;
            emit runningChanged();
        }
        closePlayback();
        mixer_.resetPlayback();
        beginPlayback();
    } else if (voiceActive_) {
        mixer_.resetPlayback();
        beginPlayback();
        if (voiceSink_ && !playbackTimer_.isActive()) playbackTimer_.start();
    }
    emit profileChanged();
    return true;
}

bool AudioModel::setEchoAutomatic(bool automatic) {
    return updateEcho(automatic ? std::nullopt : std::optional(echoStrength()));
}

bool AudioModel::setEchoStrength(double strength) { return updateEcho(strength); }

bool AudioModel::updateEcho(std::optional<double> strength) {
    if (input_.isNull()) return false;
    if (strength == echoSuppression_) return true;
    try {
        profiles_.saveEchoSuppression(input_.id(), strength);
        const bool wasEnabled = echoCancellation();
        echoSuppression_ = strength;
        echo_.setSuppression(profile_.echoEnabled ? strength : std::optional(0.0));
        if (wasEnabled != echoCancellation()) monitorOutput();
        mixer_.resetCapture();
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what())); return false; }
}

bool AudioModel::talking() const {
    if (!voiceActive_) return false;
    if (transmitLevel() > .001) return true;
    const auto now=clock_.elapsed();
    for (const auto& entry : participants_) {
        const auto peer=entry.toMap();
        if (!peer.value("music").toBool() && !peer.value("muted").toBool() &&
            mixer_.playbackLevel(peer.value("id").toString(),now)>.001) return true;
    }
    return false;
}

bool AudioModel::playOfficeCue(const QString& kind, double gain) {
    static const QSet<QString> cues{"office-door","office-jump","office-coffee","office-purr",
                                    "office-chirp","office-cloth","office-rain","office-clap"};
    const bool transit = transitCue(kind);
    if (!cues.contains(kind) || !std::isfinite(gain) || gain<=0 || gain>1 ||
        !eventAudioEnabled() || deafened_ || testActive() || notificationsActive() ||
        (!transit && (clock_.elapsed()<nextOfficeCue_ || talking()))) return false;
    nextOfficeCue_=clock_.elapsed()+1800;
    return playSound(kind,notificationVolume_*gain*(transit ? 1. : kind=="office-rain"?.22:.78),kind,{});
}

bool AudioModel::stopOfficeCue() {
    if (notifications_.empty() || !notifications_.front().kind.startsWith("office-")) return false;
    eventSound_.stop();
    return true;
}

bool AudioModel::playEvent(const QString& kind, const QString& text, const QString& material) {
    if (!eventAudioEnabled()) return false;
    // The visible room owns transit cues. Preserve explicitly enabled spoken
    // announcements and all membership events outside a room transition.
    if (!botSpeechReady() && ((roomVisible_ && (kind=="memberJoin" || kind=="memberLeave")) ||
        (roomTransfer_ && (kind=="join" || kind=="leave")))) return false;
    QString sound;
    if (kind == "join" || kind == "memberJoin" || kind == "start" || kind == "accepted") sound = "office-door";
    else if (kind == "leave" || kind == "memberLeave" || kind == "quit") sound = "office-jump";
    else if (kind == "rejected") sound = "kick";
    else if (kind == "request") sound = "message";
    else if (kind == "kick" || kind == "ban" || kind == "message" || kind == "announcement") sound = kind;
    else if (gameCue(kind)) {
        if (deafened_ || testActive()) return false;
        if (!notifications_.empty()) {
            // Never queue shots behind chat. A local ice storm can interrupt
            // a card or volley, but still yields to damage warnings.
            const auto& current=notifications_.front().kind;
            if (notifications_.size()!=1 || !gameCue(current)) return false;
            const auto warning = [](const QString& cue) {
                if (cue == "game-crystal" || cue == "game-trap" || cue == "game-neon-damage") return 2;
                return (cue == "game-neon-hit" || cue == "game-neon-shield") ? 1 : 0;
            };
            if (!finale(kind) && kind != "game-start") {
                if (finale(current) || (warning(current) && warning(kind) <= warning(current))) return false;
                if (!warning(kind) && (kind != "game-freeze" || current == kind || current == "game-start")) return false;
            }
        }
        // The event owns priority even when a board substitutes a different sound.
        if (!material.isEmpty() && !gameCue(material)) return false;
        return playSound(material.isEmpty() ? kind : material,notificationVolume_,kind,{});
    } else return false;
    return playSound(sound, notificationVolume_, kind, text);
}

bool AudioModel::previewOutput(double volume, bool sessionAudio) {
    if ((sessionAudio && deafened_) || !std::isfinite(volume) || volume < 0 || volume > 1) return false;
    return playSound("message", volume);
}

bool AudioModel::playSound(const QString& sound, double volume, const QString& kind, const QString& text) {
    if (!deviceAudioEnabled || !outputReady() || volume == 0) return false;
    // Keep chat and its speech in order. Only short-lived game and room
    // effects can yield early. Slider previews replace pending previews.
    if (kind.isEmpty()) for (auto it = notifications_.begin(); it != notifications_.end();) {
        if (it->kind.isEmpty() && (it != notifications_.begin() || notificationPhase_ == NotificationPhase::Idle)) it = notifications_.erase(it);
        else ++it;
    }
    if (notifications_.size() >= 64) return false;
    auto plain = botSpeechReady() && !testActive() ? text.simplified() : QString{};
    if (plain.size() > 400) {
        plain.truncate(397);
        if (plain.back().isHighSurrogate()) plain.chop(1);
        plain += "...";
    }
    const auto speechVolume = volume * (transitCue(kind) ? .35 : gameCue(kind) ? .32 : 1.);
    notifications_.push_back({kind, sound, plain, volume, speechVolume});
    playbackTimer_.start();
    advanceNotifications();
    return true;
}

void AudioModel::advanceNotifications() {
    if (notifications_.empty()) return;
    const auto notice = notifications_.front();
    if (notificationPhase_ == NotificationPhase::Idle) {
        notificationPhase_ = NotificationPhase::Tone;
        notificationStartedAt_ = clock_.elapsed();
        eventSound_.setAudioDevice(output_);
        const bool quiet = notice.speechVolume < notice.volume && talking();
        eventSound_.setVolume(quiet ? notice.speechVolume : notice.volume);
        eventSound_.setSource(QUrl("qrc:/qt/qml/SquadSpeak/ui/sounds/" + notice.sound + ".wav"));
        eventSound_.play();
        emit notificationProgress(notice.kind, "tone", notice.text);
        return;
    }
    if (notificationPhase_ == NotificationPhase::Tone) {
        // An office cue never delays speech or higher priority notifications.
        if (notice.kind.startsWith("office-") &&
            (notifications_.size()>1 || deafened_ || testActive() ||
             (!transitCue(notice.kind) && talking()))) stopOfficeCue();
        if (notice.speechVolume < notice.volume && eventSound_.isPlaying()) {
            const bool interrupted = deafened_ || testActive() || notifications_.size()>1;
            // Reach the speech level in five 10 ms ticks, even for short hits.
            // Never bring the effect back up between words.
            const auto level = eventSound_.volume();
            if (interrupted) {
                if (level <= notice.volume*.18) eventSound_.stop();
                else eventSound_.setVolume(level-notice.volume*.18);
            } else if (level > notice.speechVolume + 1e-6 && talking()) {
                eventSound_.setVolume(std::max(notice.speechVolume, level - notice.volume * .14));
            }
        }
        if (eventSound_.status() == QSoundEffect::Error || clock_.elapsed() - notificationStartedAt_ > 5000) {
            eventSound_.stop();
            setStatus(tr("The test tone could not be played."), false);
        } else if (eventSound_.isPlaying() || eventSound_.status() == QSoundEffect::Loading) return;
        if (!notice.text.isEmpty() && botSpeechReady() && !testActive()) {
            beginPlayback();
            if (notifications_.empty()) return;
            if (playback_ && speech_.start(notice.text, playbackFormat_.sampleRate(),
                    botVoiceId_ == "system" ? botVoiceId_ : botVoice_.value("id").toString())) {
                notificationPhase_ = NotificationPhase::Speech;
                emit notificationProgress(notice.kind, "speech", notice.text);
                return;
            }
            setStatus(tr("Speech output is unavailable."), false);
        }
    } else if (notificationPhase_ == NotificationPhase::Speech) {
        if (speech_.active()) return;
        if (speech_.failed()) setStatus(tr("Speech output is unavailable."), false);
        speech_.stop();
        notificationPlaybackEnd_ = voiceSink_ ? voiceSink_->processedUSecs() + playbackFormat_.durationForBytes(
            voiceSink_->bufferSize() - voiceSink_->bytesFree()) : 0;
        notificationPhase_ = NotificationPhase::Drain;
    }
    if (notificationPhase_ == NotificationPhase::Drain && voiceSink_
        && voiceSink_->state() != QtAudio::IdleState && voiceSink_->processedUSecs() < notificationPlaybackEnd_) return;
    notifications_.pop_front();
    notificationPhase_ = NotificationPhase::Idle;
    emit notificationProgress(notice.kind, "finished", notice.text);
    if (notifications_.empty()) emit notificationsFinished();
}

bool AudioModel::setOutputVolume(double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveOutput(output_.id(), value);
        echo_.reset();
        outputVolume_ = value;
        if (sink_) sink_->setVolume(deafened_ ? 0 : value);
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) {
        setStatus(tr(error.what()), false);
        return false;
    }
}

bool AudioModel::start() {
    if (!deviceAudioEnabled) return false;
    cancelNotifications();
    wantsCapture_ = true;
    emit runningChanged();
    return ensureCapture();
}

void AudioModel::cancelNotifications() {
    nextOfficeCue_=0;
    eventSound_.stop();
    const bool pending = notificationsActive();
    notifications_.clear();
    notificationPhase_ = NotificationPhase::Idle;
    cancelBotMessages();
    if (pending) emit notificationsFinished();
}

void AudioModel::cancelBotMessages() {
    speech_.stop();
    for (auto& notice : notifications_) notice.text.clear();
    if (deafened_ || !voiceActive_) { closePlayback(); }
}

bool AudioModel::setNotificationVolume(double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveNotificationVolume(output_.id(), value);
        stopOfficeCue();
        notificationVolume_ = value;
        for (auto& notice : notifications_) if (!notice.kind.isEmpty()) notice.volume = value;
        eventSound_.setVolume(value);
        if (value == 0) cancelNotifications();
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::setReadBotMessages(bool enabled) {
    if (!speechAvailable() || output_.isNull()) return false;
    try {
        profiles_.saveReadBotMessages(output_.id(), enabled);
        readBotMessages_ = enabled;
        if (enabled) language_.refreshVoices();
        cancelBotMessages();
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

void AudioModel::setAppLanguage(const QString& language) {
    language_.setAppLanguage(language);
    const auto voice = SpeechOutput::preferredVoice(language_.voices(), language == "en" ? "en-GB" : language, botVoiceId_);
    if (botLanguage_ == language && botVoice_ == voice) return;
    cancelBotMessages();
    botLanguage_ = language;
    botVoice_ = voice;
    emit profileChanged();
}

bool AudioModel::setBotVoice(const QString& id) {
    if (!speechAvailable() || output_.isNull()) return false;
    if (!id.isEmpty() && id != "system"
            && SpeechOutput::preferredVoice(language_.voices(), botLanguage_, id).isEmpty()) return false;
    if (botVoiceId_ == id) return true;
    try {
        profiles_.saveBotVoice(output_.id(), id);
        botVoiceId_ = id;
        cancelBotMessages();
        setAppLanguage(botLanguage_);
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::readBotMessage(const QString& text) {
    if (!botSpeechReady() || !eventAudioEnabled() || testActive()
            || text.trimmed().isEmpty()) return false;
    return playEvent("announcement", text);
}

bool AudioModel::ensureCapture() {
    if (!wantsCapture_ && !(voiceActive_ && transmitEnabled_)) { stopCapture(); return true; }
    if (source_) return true;
    QMicrophonePermission permission;
    switch (qApp->checkPermission(permission)) {
    case Qt::PermissionStatus::Undetermined:
        if (permissionPending_) return true;
        permissionPending_ = true;
        setStatus(tr("Allow microphone access in the system dialog."));
        qApp->requestPermission(permission, this, [this](const QPermission& granted) {
            permissionPending_ = false;
            if (granted.status() != Qt::PermissionStatus::Granted) {
                wantsCapture_ = false; emit runningChanged(); setStatus(tr("Microphone access was denied."));
                emit microphoneAccessDenied();
            } else if (wantsCapture_ || (voiceActive_ && transmitEnabled_)) ensureCapture();
        });
        return true;
    case Qt::PermissionStatus::Denied:
        wantsCapture_ = false;
        emit runningChanged();
        setStatus(tr("Microphone access is missing. Allow it in System Settings."));
        emit microphoneAccessDenied();
        return false;
    case Qt::PermissionStatus::Granted:
        if (input_.isNull()) {
            wantsCapture_ = false; emit runningChanged();
            setStatus(tr("No microphone available.")); return false;
        }
        beginCapture();
        return source_ != nullptr;
    }
    return false;
}

void AudioModel::beginCapture() {
    if (input_.isNull() || source_ || (!wantsCapture_ && !(voiceActive_ && transmitEnabled_))) return;
    try {
        format_ = captureFormat(input_);
        if (!format_.isValid()) throw std::runtime_error(QT_TRANSLATE_NOOP("AudioModel", "The microphone has no supported audio format"));
#ifdef Q_OS_IOS
        QString sessionError;
        if (!activateIosAudioSession(sessionError))
            throw std::runtime_error(sessionError.isEmpty()
                ? QT_TRANSLATE_NOOP("AudioModel", "Microphone could not be opened") : sessionError.toUtf8().constData());
#endif
        processor_ = std::make_unique<squad::AudioProcessor>(48000, profile_);
        source_ = std::make_unique<QAudioSource>(input_, format_);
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
                    setStatus(tr("Microphone capture was stopped by the audio device."));
                });
            }
        });
        capture_ = source_->start();
        if (!capture_ || source_->error() != QtAudio::NoError)
            throw std::runtime_error(QT_TRANSLATE_NOOP("AudioModel", "Microphone could not be opened"));
        connect(capture_, &QIODevice::readyRead, this, &AudioModel::consume);
        inputFailed_ = false;
        inputRecovery_.opened(clock_.elapsed());
        monitorOutput();
        meter_.start();
        setStatus({});
        emit runningChanged();
    } catch (const std::exception& error) {
        inputFailed_ = true;
        stopCapture();
        inputRecovery_.failed(clock_.elapsed());
        setStatus(tr(error.what()));
    }
}

void AudioModel::consume() {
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
        const auto packets = mixer_.encode(processed, format_.sampleRate(), voiceActive_ && transmitEnabled_ && !testActive(),
            [this, now](std::span<float> frame) {
                const auto clean = echo_.capture(frame, 48000, now, 0);
                for (size_t i = 0; i < frame.size(); i += 2) {
                    const auto filtered = processor_->filter({clean[i], clean[i + 1]});
                    frame[i] = filtered[0]; frame[i + 1] = filtered[1];
                }
            },
            [this](std::span<const float> raw, std::span<const float> filtered) {
                if (!wantsCapture_) return; // Spectrum and pitch belong to the microphone preview.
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
            emit activityChanged();
        }
    } catch (const std::exception& error) {
        echo_.reset();
        mixer_.resetCapture();
        setStatus(tr(error.what()));
        emit activityChanged();
    }
}

void AudioModel::sendCapture(QList<QByteArray> packets) {
    if (!voiceActive_ || !transmitEnabled_ || testActive()) return;
    const auto now = clock_.elapsed();
    for (const auto& packet : mixer_.pace(std::move(packets), now)) {
        lastPacketAt_ = now;
        emit audioPacket(packet);
    }
}

void AudioModel::monitorOutput(bool retry) {
    outputMonitor_.stop();
    outputReferenceAt_ = -1; deviceReference_ = false;
    echo_.reset();
    if (source_ && echoCancellation() && !output_.isNull())
        outputMonitor_.start(output_.id(), retry);
    emit activityChanged();
}

bool AudioModel::retryEchoReference() {
    if (!echoRetryAvailable()) return false;
    monitorOutput(true);
    return true;
}

QString AudioModel::echoReference() const {
    if (!source_ || !echoCancellation()) return {};
    return deviceReference_ ? tr("Speaker audio") : tr("App audio only");
}

bool AudioModel::microphonePermissionDenied() const {
    return qApp->checkPermission(QMicrophonePermission{}) == Qt::PermissionStatus::Denied;
}

bool AudioModel::openMicrophoneSettings() {
#if defined(Q_OS_MACOS)
    const QUrl url("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone");
#elif defined(Q_OS_IOS)
    const QUrl url("app-settings:");
#elif defined(Q_OS_WIN)
    const QUrl url("ms-settings:privacy-microphone");
#else
    setStatus(tr("Allow microphone access in your system's privacy or app settings."));
    return false;
#endif
#if defined(Q_OS_MACOS) || defined(Q_OS_IOS) || defined(Q_OS_WIN)
    if (QDesktopServices::openUrl(url)) return true;
    setStatus(tr("Open your system's privacy settings and allow microphone access for SquadSpeak."));
    return false;
#endif
}

bool AudioModel::stop() {
    wantsCapture_ = false;
    testingOutput_ = false;
    if (sink_) sink_->reset();
    sink_.reset(); tone_.close();
    emit runningChanged();
    return ensureCapture();
}

void AudioModel::stopCapture() {
    outputMonitor_.stop();
    outputReferenceAt_ = -1; deviceReference_ = false;
    echo_.reset();
    meter_.stop();
    capture_ = nullptr;
    if (source_) {
        source_->disconnect(this);
        source_->stop();
        source_.reset();
    }
    processor_.reset();
    if (!input_.isNull()) filterResponse_ = squad::AudioProcessor(48000, profile_).filterResponse();
    pending_.clear();
    mixer_.resetCapture();
    levels_ = {};
    levels_.inputSpectrum.fill(-96);
    levels_.outputSpectrum.fill(-96);
    setStatus(tr("Microphone preview is off."));
    emit runningChanged();
    emit levelsChanged();
    emit activityChanged();
}

bool AudioModel::testOutput() {
    if (!deviceAudioEnabled || deafened_ || output_.isNull()) return false;
    cancelNotifications();
    if (sink_) sink_->reset();
    sink_.reset();
    tone_.close();
    const auto format = output_.preferredFormat();
    if (!format.isValid()) { setStatus(tr("The output provides no usable audio format."), false); return false; }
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
            default: setStatus(tr("The output format is not supported."), false); return false;
            }
        }
    }
    tone_.setData(data);
    tone_.open(QIODevice::ReadOnly);
    sink_ = std::make_unique<QAudioSink>(output_, format);
    sink_->setVolume(deafened_ ? 0 : outputVolume_);
    connect(sink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (sink_ && state == QtAudio::StoppedState && sink_->error() != QtAudio::NoError)
            setStatus(tr("The test tone could not be played."), false);
    });
    testingOutput_ = true;
    emit runningChanged();
    sink_->start(&tone_);
    connect(sink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (state == QtAudio::IdleState || state == QtAudio::StoppedState) {
            testingOutput_ = false;
            emit runningChanged();
        }
    });
    return true;
}

void AudioModel::applyActivation() {
    auto effective = activation_;
    effective.enabled = !pushToTalk_;
    mixer_.setVoiceActivation(effective);
}

bool AudioModel::setVoiceState(bool joined, bool transmit, bool pushToTalk, int packetLimit) {
    if (!deviceAudioEnabled && joined) return false;
    mixer_.setPacketLimit(packetLimit);
    if (voiceActive_ == joined && transmitEnabled_ == transmit && pushToTalk_ == pushToTalk) return true;
    const bool changedChannelState = voiceActive_ != joined;
    voiceActive_ = joined;
    transmitEnabled_ = transmit;
    if (!joined || !transmit) inputRecovery_.reset();
    if (!joined) outputRecovery_.reset();
    pushToTalk_ = pushToTalk;
    applyActivation();
    mixer_.resetCapture();
    if (changedChannelState) {
        language_.suspend(!joined || deafened_ || testActive());
        echo_.reset();
        mixer_.resetPlayback();
        if (!notificationsActive()) { closePlayback(); }
        if (joined) { beginPlayback(); playbackTimer_.start(); }
        else if (!notificationsActive()) playbackTimer_.stop();
    }
    emit activityChanged();
    return ensureCapture();
}

bool AudioModel::setParticipants(const QVariantList& participants, const QString& channel) {
    if (language_.channel() != channel) mixer_.resetCapture();
    for (const auto& previous : participants_) {
        const auto id = previous.toMap().value("id").toString();
        const auto current = std::find_if(participants.begin(), participants.end(), [&](const auto& value) {
            return value.toMap().value("id").toString() == id;
        });
        if (current == participants.end() || current->toMap().value("muted").toBool()
            || !current->toMap().value("available").toBool()) mixer_.remove(id);
    }
    participants_ = participants;
    QVariantList translatedMembers;
    for (const auto& entry : participants) {
        const auto member = entry.toMap();
        if (!member.value("music").toBool() && member.value("available").toBool() && !member.value("muted").toBool())
            translatedMembers.append(member);
    }
    language_.setMembers(translatedMembers, channel);
    emit activityChanged();
    try {
        QHash<QString, double> volumes;
        if (!output_.isNull()) for (const auto& value : participants_) {
            const auto id = value.toMap().value("id").toString();
            volumes.insert(id, profiles_.participant(output_.id(), id));
        }
        participantVolumes_ = volumes;
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::receiveAudio(const QString& peer, const QByteArray& packet, int missing, int missingFrameSamples, bool last) {
    if (!voiceActive_ || deafened_) return false;
    const bool permitted = std::any_of(participants_.begin(), participants_.end(), [&](const auto& value) {
        const auto member = value.toMap();
        return member.value("id").toString() == peer && member.value("available").toBool() && !member.value("muted").toBool();
    });
    if (!permitted) return false;
    try { return mixer_.receive(peer, packet, clock_.elapsed(), missing, missingFrameSamples, last); }
    catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

QVariantMap AudioModel::playbackLevels() const {
    QVariantMap levels;
    if (!voiceActive_ || testingOutput_) return levels;
    for (const auto& entry : participants_) {
        const auto peer = entry.toMap();
        if (peer.value("muted").toBool() || !peer.value("available").toBool()) continue;
        const auto id = peer.value("id").toString();
        levels.insert(id, mixer_.playbackLevel(id, clock_.elapsed()));
    }
    return levels;
}

double AudioModel::transmitLevel() const {
    return voiceSending() && lastPacketAt_ >= 0 && clock_.elapsed() - lastPacketAt_ <= 120 ? mixer_.transmitLevel() : 0;
}

double AudioModel::participantVolume(const QString& peer) const {
    return participantVolumes_.value(peer, 1.0);
}

bool AudioModel::participantAutomatic(const QString& peer) {
    if (output_.isNull() || participantVolumes_.contains(peer)) return mixer_.automaticLevel(peer);
    try { return profiles_.automaticVolume(output_.id(), peer); }
    catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::setParticipantAutomatic(const QString& peer, bool enabled) {
    if (output_.isNull() || peer.isEmpty()) return false;
    try {
        profiles_.saveAutomaticVolume(output_.id(), enabled, peer);
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::setParticipantVolume(const QString& peer, double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveParticipant(output_.id(), peer, value);
        participantVolumes_.insert(peer, value);
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

bool AudioModel::setMusicVolume(double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveMusicVolume(output_.id(), value);
        musicVolume_ = value;
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

double AudioModel::channelMusicVolume(const QString& source) {
    if (output_.isNull() || source.isEmpty()) return musicVolume_;
    try { return profiles_.musicVolume(output_.id(), source); }
    catch (const std::exception& error) { setStatus(tr(error.what()), false); return 0; }
}

bool AudioModel::setChannelMusicVolume(const QString& source, double value) {
    return saveChannelMusicVolume(source, value);
}

bool AudioModel::resetChannelMusicVolume(const QString& source) {
    return saveChannelMusicVolume(source, std::nullopt);
}

bool AudioModel::saveChannelMusicVolume(const QString& source, std::optional<double> value) {
    if (output_.isNull() || source.isEmpty()) return false;
    try {
        profiles_.saveChannelMusicVolume(output_.id(), source, value);
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

void AudioModel::applyOutputVolumes() {
    for (const auto& value : participants_) {
        const auto member = value.toMap();
        const auto id = member.value("id").toString();
        // Speech levelling makes sustained radio and shared audio pump after peaks.
        const bool media = member.value("music").toBool();
        mixer_.setGain(id, participantVolumes_.value(id, 1.0) * (media ? channelMusicVolume(id) : outputVolume_));
        mixer_.setAutomatic(!media && (output_.isNull() ? automaticVolume_ : profiles_.automaticVolume(output_.id(), id)), id);
    }
    emit profileChanged();
}

bool AudioModel::setAutomaticVolume(bool value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveAutomaticVolume(output_.id(), value);
        automaticVolume_ = value;
        mixer_.setAutomatic(value);
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

void AudioModel::beginPlayback() {
    if (voiceSink_ || output_.isNull() || ((!voiceActive_ || deafened_) && !notificationsActive())) return;
    playbackFormat_ = captureFormat(output_);
    if (!playbackFormat_.isValid()) {
        outputRecovery_.reset();
        outputFailed_ = true;
        setStatus(tr("No usable format for voice playback."), false);
        return;
    }
    voiceSink_ = std::make_unique<QAudioSink>(output_, playbackFormat_);
    voiceSink_->setBufferSize(playbackFormat_.bytesForDuration(80000));
    voiceSink_->setVolume(1);
    connect(voiceSink_.get(), &QAudioSink::stateChanged, this, [this](QtAudio::State state) {
        if (voiceSink_ && state == QtAudio::StoppedState && voiceSink_->error() != QtAudio::NoError) {
            const QPointer<QAudioSink> failed = voiceSink_.get();
            QTimer::singleShot(0, this, [this, failed] {
                if (!failed || failed != voiceSink_.get()) return;
                outputFailed_ = true;
                cancelNotifications();
                echo_.reset();
                closePlayback();
                outputRecovery_.failed(clock_.elapsed());
                setStatus(tr("Voice playback could not be opened."), false);
            });
        }
    });
    playback_ = voiceSink_->start();
    const bool recovering = outputFailed_;
    outputFailed_ = !playback_ || voiceSink_->error() != QtAudio::NoError;
    if (outputFailed_) {
        cancelNotifications();
        closePlayback();
        outputRecovery_.failed(clock_.elapsed());
        setStatus(tr("Voice playback could not be opened."), false);
        return;
    }
    outputRecovery_.opened(clock_.elapsed());
    if (recovering) setStatus({}, false);
    else emit readinessChanged();
}

void AudioModel::closePlayback() {
    // Destruction drains queued audio. Muting, cancelling and disconnecting
    // must stop it immediately, including the native stream.
    if (voiceSink_) voiceSink_->reset();
    voiceSink_.reset();
    playback_ = nullptr;
}

void AudioModel::playVoice() {
    if (!voiceSink_ || !playback_) return;
    if ((!voiceActive_ || deafened_) && !speech_.active()) {
        // Drain the last announcement block, then release native output. Do not
        // keep feeding silence while the conversation is muted.
        if (voiceSink_->state() == QtAudio::IdleState) { closePlayback(); }
        return;
    }
    const auto required = playbackFormat_.bytesForDuration(20000);
    if (voiceSink_->bytesFree() < required) return;
    try {
        language_.suspend(deafened_ || testActive() || !voiceActive_);
        squad::VoiceMixer::PlaybackFilter filter;
        if (language_.voiceProcessing()) filter = [this](const QString& peer, std::span<float> frame, qint64 now) {
            language_.processVoice(peer, frame, now, 2);
        };
        auto samples = mixer_.render(playbackFormat_.sampleRate(), clock_.elapsed(), filter);
        if (deafened_ || !voiceActive_) std::fill(samples.begin(), samples.end(), 0);
        speech_.mix(samples, notificationVolume_, 2);
        if (testingOutput_) std::fill(samples.begin(), samples.end(), 0);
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
            setStatus(tr("Voice playback could not play the audio block completely."), false);
        } else {
            outputRecovery_.progress(clock_.elapsed());
            // Read back quantized PCM, then apply the same linear volume as
            // QAudioSink. Unplayed/partial blocks never become a reference.
            for (size_t frame = 0; frame < samples.size() / 2; ++frame)
                for (int channel = 0; channel < 2; ++channel)
                    samples[frame * 2 + channel] = playbackFormat_.normalizedSampleValue(data.constData()
                        + frame * playbackFormat_.bytesPerFrame()
                        + (playbackFormat_.channelCount() == 1 ? 0 : channel) * playbackFormat_.bytesPerSample());
            if (source_ && !deviceReference_) echo_.render(samples, playbackFormat_.sampleRate(), clock_.elapsed(), queuedMs, 2);
            else if (!source_) echo_.reset();
        }
    } catch (const std::exception& error) {
        echo_.reset();
        outputFailed_ = true;
        cancelNotifications();
        closePlayback();
        outputRecovery_.failed(clock_.elapsed());
        setStatus(tr(error.what()), false);
    }
}
