#include "audio_model.hpp"
#include "local_channel.hpp"
#include "radio_player.hpp"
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
    auto engine = std::make_unique<AudioEngine>();
    engine_ = engine.get();
    connect(engine_, &AudioEngine::activity, this, [this](quint64 route, const AudioEngine::Activity& meter) {
        engine_->acknowledge();
        if (route != route_ || meter == activity_) return;
        activity_ = meter;
        emit activityChanged();
    });
    connect(engine_, &AudioEngine::spectrum, this, [this](const squad::AudioLevels& levels,
            const std::array<double, squad::AudioLevels::spectrumSize>& response, double gain, double highPass) {
        if (!wantsCapture_) return;
        levels_ = levels; filterResponse_ = response;
        effectiveGain_ = gain; effectiveHighPass_ = highPass;
        emit levelsChanged();
    });
    connect(engine_, &AudioEngine::captureChanged, this, [this](bool open) {
        capturing_ = open;
        if (!open) resetMeter();
        emit runningChanged();
    });
    connect(engine_, &AudioEngine::testingChanged, this, [this](bool testing) {
        testingOutput_ = testing;
        language_.suspend(!voiceActive_ || deafened_ || testing);
        emit runningChanged();
    });
    connect(engine_, &AudioEngine::deviceStatus, this, [this](const QString& message, bool input, bool failed) {
        (input ? inputFailed_ : outputFailed_) = failed;
        setStatus(message,input);
    });
    connect(engine_, &AudioEngine::packetsReady, this, [this] {
        for (const auto& packet : engine_->takePackets()) {
            if (packet.transmission == transmission_ && voiceActive_ && microphone_ == squad::MicrophoneMode::Send &&
                    !testingOutput_ && engine_->now() - packet.time <= 120)
                emit audioPacket(packet.bytes);
        }
    });
    connect(engine_, &AudioEngine::cueProgress, this, [this](quint64 token, const QString& phase) {
        if (token != noticeToken_ || notifications_.empty()) return;
        const auto notice = notifications_.front();
        if (phase == "finished") {
            notifications_.pop_front();
            noticePlaying_ = false;
        }
        emit notificationProgress(notice.kind,phase,notice.text);
        if (phase == "finished") {
            if (notifications_.empty()) emit notificationsFinished();
            else advanceNotifications();
        }
    });
    connect(&language_, &LocalLanguage::changed, this, &AudioModel::syncLanguage);
    connect(&language_, &LocalLanguage::capabilitiesChanged, this, [this] {
        const bool unresolved = botVoice_.isEmpty();
        setAppLanguage(botLanguage_);
        if (!unresolved || !language_.hasVoiceInventory() || notifications_.empty()) return;
        if (!canRequestSpeech()) { cancelBotMessages(); return; }
        if (notifications_.front().text.isEmpty()) return;
        const auto voice = botVoice_.value("id").toString();
        QMetaObject::invokeMethod(engine_, [engine=engine_, token=noticeToken_, voice] {
            engine->resolveVoice(token, voice);
        }, Qt::QueuedConnection);
    });
    setAppLanguage("en");
    connect(&devices_, &QMediaDevices::audioInputsChanged, this, &AudioModel::refreshDevices);
    connect(&devices_, &QMediaDevices::audioOutputsChanged, this, &AudioModel::refreshDevices);
    connect(this, &AudioModel::statusChanged, this, &AudioModel::readinessChanged);
    connect(this, &AudioModel::devicesChanged, this, &AudioModel::readinessChanged);
    clock_.start();
    resetMeter();
    refreshDevices();
    audioThread_.setObjectName("SquadSpeak audio");
    audioThread_.setServiceLevel(QThread::QualityOfService::High);
    connect(&audioThread_,&QThread::finished,engine_,&QObject::deleteLater);
    engine_->moveToThread(&audioThread_);
    engine.release();
    audioThread_.start();
} catch (const std::exception& error) {
    throw std::runtime_error(tr(error.what()).toUtf8().constData());
}

void AudioModel::bindTransport(LocalChannel& channel) {
    Q_ASSERT(!port_);
    port_ = channel.voicePort();
    {
        const std::lock_guard lock(port_->lock);
        port_->transmission=transmission_;
        port_->playback = [engine=engine_](const QString& id,const QByteArray& packet,int missing,int quantum,bool last) {
            engine->enqueue(id,packet,missing,quantum,last);
        };
    }
    QMetaObject::invokeMethod(engine_,[engine=engine_,port=port_]{engine->port=port;},Qt::QueuedConnection);
    // Handshakes, older peers and non-voice sources can still arrive through
    // the channel. The transport delivers a packet on exactly one path.
    connect(&channel,&LocalChannel::audioReceived,this,&AudioModel::receiveAudio);
    connect(this,&AudioModel::audioPacket,&channel,&LocalChannel::sendAudio);
}

AudioModel::~AudioModel() {
    if (port_) {
        const std::lock_guard lock(port_->lock);
        ++port_->transmission;
        port_->playback = {};
    }
    disconnect(radioMonitor_);
    engine_->disconnect(this);
    audioThread_.quit();
    audioThread_.wait();
}

#ifdef QT_TESTLIB_LIB
void AudioModel::useTestDevice(std::function<void(std::span<float>)> input,
        std::function<void(std::span<const float>)> output, std::function<void(const QByteArray&)> encoded) {
    testDevice_ = bool(input);
    QMetaObject::invokeMethod(engine_, [engine=engine_,input,output,encoded] {
        engine->inputDevice = input;
        engine->outputDevice = output;
        engine->encoded = encoded;
    }, Qt::QueuedConnection);
}
#endif

void AudioModel::resetMeter() {
    levels_ = {};
    levels_.inputSpectrum.fill(-96);
    levels_.outputSpectrum.fill(-96);
    if (!input_.isNull()) filterResponse_ = squad::AudioProcessor(48000,profile_).filterResponse();
    emit levelsChanged();
}

void AudioModel::syncLanguage() {
    QMetaObject::invokeMethod(engine_, [engine=engine_,filter=language_.playbackFilter()] {
        engine->setFilter(filter);
    }, Qt::QueuedConnection);
}

void AudioModel::syncEngine(bool newRoute) {
    if (newRoute) {
        ++route_;
        ++transmission_;
        activity_ = {};
    }
    if (port_) {
        const std::lock_guard lock(port_->lock);
        port_->transmission=transmission_;
    }
    auto activation = activation_;
    activation.enabled = !pushToTalk_;
    if (newRoute || !capturing_) activity_.threshold = activation.automatic && activation.minimumEnabled ?
        std::max(activation.thresholdDb,activation.minimumDb) : activation.thresholdDb;
    const AudioEngine::State state{input_,output_,profile_,activation,echoSuppression_,noiseSuppression_,
        outputVolume_,notificationVolume_,voiceActive_,microphone_,wantsCapture_,permitted_,deafened_,packetLimit_,route_,transmission_};
    QMetaObject::invokeMethod(engine_,[engine=engine_,state] { engine->configure(state); },Qt::QueuedConnection);
}

QVariantList AudioModel::inputs() const { return deviceList(inputs_); }
bool AudioModel::observeContacts(const QStringList& ids) {
    try {
        profiles_.observeContacts(ids);
        return language_.observeContacts(ids);
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}
QVariantList AudioModel::outputs() const { return deviceList(outputs_); }
int AudioModel::inputIndex() const { return selectedIndex(inputs_, profiles_.selection(true)); }
int AudioModel::outputIndex() const { return selectedIndex(outputs_, profiles_.selection(false)); }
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

void AudioModel::setStatus(QString status, bool input) {
    (input ? inputStatus_ : outputStatus_) = std::move(status);
    emit statusChanged();
}

void AudioModel::refreshDevices() {
    inputs_ = QMediaDevices::audioInputs();
    outputs_ = QMediaDevices::audioOutputs();
    const auto input = resolve(inputs_, profiles_.selection(true), true);
    const auto output = resolve(outputs_, profiles_.selection(false), false);
    const bool inputChanged = input.id() != input_.id()
        || (!input.isNull() && AudioEngine::preferredFormat(input) != AudioEngine::preferredFormat(input_));
    const bool outputChanged = output.id() != output_.id()
        || (!output.isNull() && AudioEngine::preferredFormat(output) != AudioEngine::preferredFormat(output_));
    if (inputChanged) {
        capturing_ = false;
        input_ = input;
        inputFailed_ = false;
        profile_ = {};
        noiseSuppression_ = 0;
        echoSuppression_.reset();
        activation_ = {};
        filterResponse_.fill(0.0);
    }
    if (outputChanged) {
        testingOutput_ = false;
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
            echoSuppression_ = profiles_.echoSuppression(input_.id());
            activation_ = profiles_.voiceActivation(input_.id());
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
            setParticipants(participants_, language_.channel());
        }
    } catch (const std::exception& error) {
        setStatus(tr(error.what()), false);
    }
    if (inputChanged || outputChanged) syncEngine(true);
    if (outputChanged) setAppLanguage(botLanguage_);
    if (inputChanged && needsInput()) {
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
    const auto devices = input ? inputs_ : outputs_;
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
        noiseSuppression_ = value;
        syncEngine();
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
    next.thresholdDb = activationThresholdDb();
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
        syncEngine();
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
        profile_ = profile;
        filterResponse_ = validated.filterResponse();
        syncEngine();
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
    if (deafened_ && testingOutput_) {
        testingOutput_ = false;
        emit runningChanged();
    }
    language_.suspend(!voiceActive_ || deafened_ || testActive());
    syncEngine(true);
    emit activityChanged();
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
        echoSuppression_ = strength;
        syncEngine();
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what())); return false; }
}

bool AudioModel::talking() const {
    if (!voiceActive_) return false;
    if (transmitLevel() > .001) return true;
    for (const auto& entry : participants_) {
        const auto peer=entry.toMap();
        if (!peer.value("music").toBool() && !peer.value("muted").toBool() &&
            activity_.levels.value(peer.value("id").toString()).toDouble()>.001) return true;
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
    QMetaObject::invokeMethod(engine_,&AudioEngine::stopCue,Qt::QueuedConnection);
    return true;
}

bool AudioModel::playEvent(const QString& kind, const QString& text, const QString& material) {
    if (!eventAudioEnabled()) return false;
    // The visible room owns transit cues. Preserve explicitly enabled spoken
    // announcements and all membership events outside a room transition.
    if (!canRequestSpeech() && ((roomVisible_ && (kind=="memberJoin" || kind=="memberLeave")) ||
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
#ifdef QT_TESTLIB_LIB
    if (!deviceAudioEnabled && !testDevice_) return false;
#endif
    if (!outputReady() || volume == 0) return false;
    // Keep chat and its speech in order. Only short-lived game and room
    // effects can yield early. Slider previews replace pending previews.
    if (kind.isEmpty()) for (auto it = notifications_.begin(); it != notifications_.end();) {
        if (it->kind.isEmpty() && (it != notifications_.begin() || !noticePlaying_)) it = notifications_.erase(it);
        else ++it;
    }
    if (notifications_.size() >= 64) return false;
    auto plain = canRequestSpeech() && !testActive() ? text.simplified() : QString{};
    if (plain.size() > 400) {
        plain.truncate(397);
        if (plain.back().isHighSurrogate()) plain.chop(1);
        plain += "...";
    }
    const auto speechVolume = volume * (transitCue(kind) ? .35 : gameCue(kind) ? .32 : 1.);
    notifications_.push_back({kind, sound, plain, volume, speechVolume});
    if (noticePlaying_) QMetaObject::invokeMethod(engine_,&AudioEngine::interruptCue,Qt::QueuedConnection);
    else advanceNotifications();
    return true;
}

void AudioModel::advanceNotifications() {
    if (notifications_.empty() || noticePlaying_) return;
    noticePlaying_ = true;
    const auto notice = notifications_.front();
    const auto voice = botVoiceId_ == "system" ? botVoiceId_ : botVoice_.value("id").toString();
    QMetaObject::invokeMethod(engine_,[engine=engine_,token=++noticeToken_,notice,voice] {
        engine->notify(token,notice,voice);
    },Qt::QueuedConnection);
    emit notificationProgress(notice.kind,"tone",notice.text);
}

bool AudioModel::setOutputVolume(double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveOutput(output_.id(), value);
        outputVolume_ = value;
        syncEngine();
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
    const bool pending = notificationsActive();
    ++noticeToken_;
    notifications_.clear();
    noticePlaying_ = false;
    QMetaObject::invokeMethod(engine_,[engine=engine_] { engine->cancel(false); },Qt::QueuedConnection);
    if (pending) emit notificationsFinished();
}

void AudioModel::cancelBotMessages() {
    QMetaObject::invokeMethod(engine_,[engine=engine_] { engine->cancel(true); },Qt::QueuedConnection);
    for (auto& notice : notifications_) notice.text.clear();
}

bool AudioModel::setNotificationVolume(double value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveNotificationVolume(output_.id(), value);
        stopOfficeCue();
        notificationVolume_ = value;
        for (auto& notice : notifications_) if (!notice.kind.isEmpty()) notice.volume = value;
        syncEngine();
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
        if (enabled) language_.refresh();
        cancelBotMessages();
        emit profileChanged();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}

void AudioModel::setAppLanguage(const QString& language) {
    language_.setAppLanguage(language);
    const auto voice = SpeechOutput::preferredVoice(language_.voices(), language == "en" ? "en-GB" : language, botVoiceId_);
    if (botLanguage_ == language && botVoice_ == voice) return;
    // Resolving the first voice must not cancel the announcement that needs it.
    if (botLanguage_ != language || !botVoice_.isEmpty()) cancelBotMessages();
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
    if (!canRequestSpeech() || !eventAudioEnabled() || testActive()
            || text.trimmed().isEmpty()) return false;
    return playEvent("announcement", text);
}

bool AudioModel::ensureCapture() {
    if (!needsInput()) {
        permitted_ = false;
        syncEngine();
        return true;
    }
#ifdef QT_TESTLIB_LIB
    if (testDevice_) { permitted_ = true; syncEngine(); return true; }
#endif
    if (capturing_ && permitted_) { syncEngine(); return true; }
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
            } else if (needsInput()) ensureCapture();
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
        permitted_ = true;
        syncEngine();
        return true;
    }
    return false;
}

bool AudioModel::retryEchoReference() {
    if (!echoRetryAvailable()) return false;
    QMetaObject::invokeMethod(engine_,[engine=engine_] { engine->monitorOutput(true); },Qt::QueuedConnection);
    return true;
}

QString AudioModel::echoReference() const {
    if (!capturing_ || !echoCancellation() || (!wantsCapture_ && microphone_ == squad::MicrophoneMode::LocalLevel)) return {};
    return activity_.deviceReference ? tr("Speaker audio") : tr("App audio only");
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
    QMetaObject::invokeMethod(engine_,&AudioEngine::stopTest,Qt::QueuedConnection);
    language_.suspend(!voiceActive_ || deafened_);
    resetMeter();
    emit runningChanged();
    return ensureCapture();
}

bool AudioModel::testOutput() {
    if (!deviceAudioEnabled || deafened_ || output_.isNull()) return false;
    cancelNotifications();
    testingOutput_ = true;
    language_.suspend(true);
    emit runningChanged();
    QMetaObject::invokeMethod(engine_,[engine=engine_] {
        if (!engine->testOutput()) emit engine->testingChanged(false);
    }, Qt::QueuedConnection);
    return true;
}

bool AudioModel::setVoiceState(bool joined, squad::MicrophoneMode microphone, bool pushToTalk, int packetLimit) {
    if (packetLimit < 1 || packetLimit > 4000) return false;
#ifdef QT_TESTLIB_LIB
    if (!deviceAudioEnabled && joined && !testDevice_) return false;
#endif
    if (!joined) microphone = squad::MicrophoneMode::Off;
    if (voiceActive_ == joined && microphone_ == microphone && pushToTalk_ == pushToTalk &&
        packetLimit_ == packetLimit) return true;
    ++transmission_;
    if (voiceActive_ != joined) { ++route_; activity_ = {}; }
    voiceActive_ = joined;
    microphone_ = microphone;
    activity_.local = activity_.transmit = 0;
    activity_.sending = false;
    packetLimit_ = packetLimit;
    pushToTalk_ = pushToTalk;
    language_.suspend(!joined || deafened_ || testActive());
    emit activityChanged();
    if (needsInput() && !capturing_ && !permitted_) syncEngine();
    return ensureCapture();
}

bool AudioModel::setParticipants(const QVariantList& participants, const QString& channel) {
    if (language_.channel() != channel) syncEngine(true);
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

void AudioModel::monitorRadio(RadioPlayer& radio, const QString& id) {
    if (monitoredId_ == id && (id.isEmpty() || radioMonitor_)) return;
    disconnect(radioMonitor_);
    monitoredId_ = id;
    if (id.isEmpty()) return;
    // Do not touch the model or the channel on the decoder thread. The engine
    // checks membership and mute again when it actually consumes the packet.
    radioMonitor_ = connect(&radio, &RadioPlayer::decodedPacket, engine_,
        [engine=engine_,id](const QByteArray& packet) { engine->enqueue(id,packet,0,960,false); },
        Qt::DirectConnection);
}

bool AudioModel::receiveAudio(const QString& peer, const QByteArray& packet, int missing, int missingFrameSamples, bool last) {
    if (!voiceActive_ || deafened_ || (radioMonitor_ && peer == monitoredId_)) return false;
    if (!peers_.contains(peer) || packet.size()>4000 || (packet.isEmpty() && !last)) return false;
    return engine_->enqueue(peer,packet,missing,missingFrameSamples,last);
}

QVariantMap AudioModel::playbackLevels() const {
    QVariantMap levels;
    if (!voiceActive_ || testingOutput_) return levels;
    for (auto it=peers_.cbegin(); it!=peers_.cend(); ++it)
        levels.insert(it.key(),activity_.levels.value(it.key(),0.));
    return levels;
}

double AudioModel::transmitLevel() const {
    return voiceSending() ? activity_.transmit : 0.;
}

double AudioModel::participantVolume(const QString& peer) const {
    return participantVolumes_.value(peer, 1.0);
}

bool AudioModel::participantAutomatic(const QString& peer) {
    if (peers_.contains(peer)) return peers_.value(peer).automatic;
    if (output_.isNull()) return automaticVolume_;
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
    QHash<QString,AudioEngine::Peer> peers;
    for (const auto& value : participants_) {
        const auto member = value.toMap();
        if (member.value("muted").toBool() || !member.value("available").toBool()) continue;
        const auto id = member.value("id").toString();
        if (id.isEmpty()) continue;
        const bool media = member.value("music").toBool();
        const auto gain = participantVolumes_.value(id,1.) * (media ? channelMusicVolume(id) : outputVolume_);
        const bool automatic = !media && (output_.isNull() ? automaticVolume_ : profiles_.automaticVolume(output_.id(),id));
        peers.insert(id,{gain,automatic,media});
    }
    if (peers_ != peers) {
        peers_ = peers;
        QMetaObject::invokeMethod(engine_,[engine=engine_,peers] { engine->setPeers(peers); },Qt::QueuedConnection);
    }
    emit profileChanged();
}

bool AudioModel::setAutomaticVolume(bool value) {
    if (output_.isNull()) return false;
    try {
        profiles_.saveAutomaticVolume(output_.id(), value);
        automaticVolume_ = value;
        applyOutputVolumes();
        return true;
    } catch (const std::exception& error) { setStatus(tr(error.what()), false); return false; }
}
