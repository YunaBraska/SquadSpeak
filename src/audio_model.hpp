#pragma once

#include "audio_profiles.hpp"
#include "audio_engine.hpp"
#include <QThread>
#include "local_language.hpp"
#include <QElapsedTimer>
#include <QAudioDevice>
#include <QOperatingSystemVersion>
#include <QMediaDevices>
#include <QObject>
#include <QVariantList>
#include <array>
#include <deque>

class RadioPlayer;
class LocalChannel;

class AudioModel final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QObject* language READ language CONSTANT)
    Q_PROPERTY(QVariantList inputs READ inputs NOTIFY devicesChanged)
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY devicesChanged)
    Q_PROPERTY(int inputIndex READ inputIndex NOTIFY devicesChanged)
    Q_PROPERTY(int outputIndex READ outputIndex NOTIFY devicesChanged)
    Q_PROPERTY(QString inputName READ inputName NOTIFY devicesChanged)
    Q_PROPERTY(QString outputName READ outputName NOTIFY devicesChanged)
    Q_PROPERTY(bool inputAvailable READ inputAvailable NOTIFY devicesChanged)
    Q_PROPERTY(bool outputAvailable READ outputAvailable NOTIFY devicesChanged)
    Q_PROPERTY(QVariantMap filtersEnabled READ filtersEnabled NOTIFY profileChanged)
    Q_PROPERTY(double gainDb READ gainDb NOTIFY profileChanged)
    Q_PROPERTY(double highPassHz READ highPassHz NOTIFY profileChanged)
    Q_PROPERTY(double lowPassHz READ lowPassHz NOTIFY profileChanged)
    Q_PROPERTY(bool gainAutomatic READ gainAutomatic NOTIFY profileChanged)
    Q_PROPERTY(bool highPassAutomatic READ highPassAutomatic NOTIFY profileChanged)
    Q_PROPERTY(double effectiveGainDb READ effectiveGainDb NOTIFY levelsChanged)
    Q_PROPERTY(double effectiveHighPassHz READ effectiveHighPassHz NOTIFY levelsChanged)
    Q_PROPERTY(QVariantList filterResponse READ filterResponse NOTIFY levelsChanged)
    Q_PROPERTY(double noiseSuppression READ noiseSuppression NOTIFY profileChanged)
    Q_PROPERTY(bool echoCancellation READ echoCancellation NOTIFY profileChanged)
    Q_PROPERTY(bool echoAutomatic READ echoAutomatic NOTIFY profileChanged)
    Q_PROPERTY(double echoStrength READ echoStrength NOTIFY profileChanged)
    Q_PROPERTY(QString echoReference READ echoReference NOTIFY activityChanged)
    Q_PROPERTY(bool echoRetryAvailable READ echoRetryAvailable NOTIFY activityChanged)
    Q_PROPERTY(bool activationAutomatic READ activationAutomatic NOTIFY profileChanged)
    Q_PROPERTY(bool activationMinimumEnabled READ activationMinimumEnabled NOTIFY profileChanged)
    Q_PROPERTY(double activationMinimumDb READ activationMinimumDb NOTIFY profileChanged)
    Q_PROPERTY(double activationThresholdDb READ activationThresholdDb NOTIFY activityChanged)
    Q_PROPERTY(double activationLevelDb READ activationLevelDb NOTIFY activityChanged)
    Q_PROPERTY(bool activationOpen READ activationOpen NOTIFY activityChanged)
    Q_PROPERTY(bool voiceSending READ voiceSending NOTIFY activityChanged)
    Q_PROPERTY(QVariantMap playbackLevels READ playbackLevels NOTIFY activityChanged)
    Q_PROPERTY(double localVoiceLevel READ localVoiceLevel NOTIFY activityChanged)
    Q_PROPERTY(double transmitLevel READ transmitLevel NOTIFY activityChanged)
    Q_PROPERTY(double musicVolume READ musicVolume NOTIFY profileChanged)
    Q_PROPERTY(double outputVolume READ outputVolume NOTIFY profileChanged)
    Q_PROPERTY(double maxParticipantGain READ maxParticipantGain CONSTANT)
    Q_PROPERTY(double notificationVolume READ notificationVolume NOTIFY profileChanged)
    Q_PROPERTY(bool roomVisible MEMBER roomVisible_)
    Q_PROPERTY(bool roomTransfer MEMBER roomTransfer_)
    Q_PROPERTY(bool readBotMessages READ readBotMessages NOTIFY profileChanged)
    Q_PROPERTY(bool speechAvailable READ speechAvailable CONSTANT)
    Q_PROPERTY(QVariantMap botVoice READ botVoice NOTIFY profileChanged)
    Q_PROPERTY(QString botVoiceId READ botVoiceId NOTIFY profileChanged)
    Q_PROPERTY(bool deafened READ deafened NOTIFY profileChanged)
    Q_PROPERTY(bool automaticVolume READ automaticVolume NOTIFY profileChanged)
    Q_PROPERTY(double maximumFrequency READ maximumFrequency NOTIFY devicesChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(QString inputStatus READ inputStatus NOTIFY statusChanged)
    Q_PROPERTY(QString outputStatus READ outputStatus NOTIFY statusChanged)
    Q_PROPERTY(bool microphonePermissionDenied READ microphonePermissionDenied NOTIFY statusChanged)
    Q_PROPERTY(double inputDb READ inputDb NOTIFY levelsChanged)
    Q_PROPERTY(double outputDb READ outputDb NOTIFY levelsChanged)
    Q_PROPERTY(bool clipped READ clipped NOTIFY levelsChanged)
    Q_PROPERTY(double strongestHz READ strongestHz NOTIFY levelsChanged)
    Q_PROPERTY(double fundamentalHz READ fundamentalHz NOTIFY levelsChanged)
    Q_PROPERTY(bool spectrumReady READ spectrumReady NOTIFY levelsChanged)
    Q_PROPERTY(QVariantList inputSpectrum READ inputSpectrum NOTIFY levelsChanged)
    Q_PROPERTY(QVariantList outputSpectrum READ outputSpectrum NOTIFY levelsChanged)
public:
    ~AudioModel() override;
#ifdef QT_TESTLIB_LIB
    void useTestDevice(std::function<void(std::span<float>)> input,
        std::function<void(std::span<const float>)> output, std::function<void(const QByteArray&)> encoded);
#endif
    void bindTransport(LocalChannel& channel);
    explicit AudioModel(const QString& settingsFile, QObject* parent = nullptr);
#if defined(QT_TESTLIB_LIB)
    // Muting a stream still wakes Core Audio. Only device tests should open it.
    const bool deviceAudioEnabled = qEnvironmentVariable("SQUADSPEAK_TEST_AUDIO_IO") == "1"
        || (!qEnvironmentVariableIsSet("SQUADSPEAK_TEST_AUDIO_IO") &&
            QOperatingSystemVersion::currentType() != QOperatingSystemVersion::MacOS &&
            QOperatingSystemVersion::currentType() != QOperatingSystemVersion::IOS)
        || (QOperatingSystemVersion::currentType() == QOperatingSystemVersion::IOS
            && qEnvironmentVariable("SQUADSPEAK_TEST_INPUT") == "present");
#else
    static constexpr bool deviceAudioEnabled = true;
#endif
    bool observeContacts(const QStringList& ids);
public slots:
    bool setPreviewActive(bool enabled) { return enabled ? start() : stop(); }
public:
    [[nodiscard]] QObject* language() { return &language_; }
    [[nodiscard]] QVariantList inputs() const;
    [[nodiscard]] QVariantList outputs() const;
    [[nodiscard]] int inputIndex() const;
    [[nodiscard]] int outputIndex() const;
    [[nodiscard]] QString inputName() const;
    [[nodiscard]] QString outputName() const;
    [[nodiscard]] bool inputAvailable() const { return !input_.isNull(); }
    [[nodiscard]] bool outputAvailable() const { return !output_.isNull(); }
    [[nodiscard]] bool inputReady() const;
    [[nodiscard]] bool outputReady() const {
#ifdef QT_TESTLIB_LIB
        if (testDevice_) return true;
#endif
        return outputAvailable() && !outputFailed_;
    }
    [[nodiscard]] QVariantMap filtersEnabled() const;
    Q_INVOKABLE bool setFilterEnabled(const QString& filter, bool enabled);
    [[nodiscard]] double gainDb() const { return profile_.gainDb; }
    [[nodiscard]] double highPassHz() const { return profile_.highPassHz; }
    [[nodiscard]] double lowPassHz() const { return profile_.lowPassHz; }
    [[nodiscard]] bool gainAutomatic() const { return profile_.gainAutomatic; }
    [[nodiscard]] bool highPassAutomatic() const { return profile_.highPassAutomatic; }
    [[nodiscard]] double effectiveGainDb() const { return capturing_ ? effectiveGain_ : !profile_.gainEnabled || gainAutomatic() ? 0 : gainDb(); }
    [[nodiscard]] double effectiveHighPassHz() const { return capturing_ ? effectiveHighPass_ : profile_.initialHighPassHz(); }
    Q_INVOKABLE bool setGainAutomatic(bool automatic);
    Q_INVOKABLE bool setHighPassAutomatic(bool automatic);
    [[nodiscard]] QVariantList filterResponse() const;
    [[nodiscard]] double noiseSuppression() const { return noiseSuppression_; }
    [[nodiscard]] bool echoCancellation() const { return profile_.echoEnabled && echoStrength() > 0; }
    [[nodiscard]] bool echoAutomatic() const { return !echoSuppression_; }
    [[nodiscard]] double echoStrength() const { return echoSuppression_.value_or(0.5); }
    [[nodiscard]] QString echoReference() const;
    [[nodiscard]] bool echoRetryAvailable() const { return capturing_ && echoCancellation() && activity_.retry; }
    Q_INVOKABLE bool retryEchoReference();
    [[nodiscard]] bool activationAutomatic() const { return activation_.automatic; }
    [[nodiscard]] bool activationMinimumEnabled() const { return activation_.minimumEnabled; }
    [[nodiscard]] double activationMinimumDb() const { return activation_.minimumDb; }
    [[nodiscard]] double activationThresholdDb() const { return activity_.threshold; }
    [[nodiscard]] double activationLevelDb() const { return activity_.input; }
    [[nodiscard]] bool activationOpen() const { return activity_.speaking; }
    [[nodiscard]] bool voiceSending() const { return voiceActive_ && microphone_ == squad::MicrophoneMode::Send && !testActive() && activity_.sending; }
    [[nodiscard]] QVariantMap playbackLevels() const;
    [[nodiscard]] double transmitLevel() const;
    [[nodiscard]] double localVoiceLevel() const {
        return microphone_ == squad::MicrophoneMode::LocalLevel && !testActive() ? activity_.local : transmitLevel();
    }
    [[nodiscard]] double musicVolume() const { return musicVolume_; }
    Q_INVOKABLE bool setMusicVolume(double value);
    Q_INVOKABLE double channelMusicVolume(const QString& source);
    Q_INVOKABLE bool setChannelMusicVolume(const QString& source, double value);
    Q_INVOKABLE bool resetChannelMusicVolume(const QString& source);
    [[nodiscard]] double outputVolume() const { return outputVolume_; }
    [[nodiscard]] double maxParticipantGain() const { return squad::VoiceMixer::maxParticipantGain; }
    [[nodiscard]] bool deafened() const { return deafened_; }
    bool setDeafened(bool deafened);
    [[nodiscard]] bool eventAudioEnabled() const { return outputReady() && notificationVolume_ > 0; }
    [[nodiscard]] double notificationVolume() const { return notificationVolume_; }
    [[nodiscard]] bool readBotMessages() const { return SpeechOutput::supported && readBotMessages_; }
    [[nodiscard]] bool speechAvailable() const { return SpeechOutput::supported; }
    [[nodiscard]] QVariantMap botVoice() const { return botVoice_; }
    [[nodiscard]] QString botVoiceId() const { return botVoiceId_; }
    Q_INVOKABLE bool setBotVoice(const QString& id);
    [[nodiscard]] bool canRequestSpeech() const {
        return readBotMessages() && (!language_.hasVoiceInventory() || !botVoice_.isEmpty());
    }
    void setAppLanguage(const QString& language);
    Q_INVOKABLE bool setNotificationVolume(double value);
    Q_INVOKABLE bool setReadBotMessages(bool enabled);
    bool readBotMessage(const QString& text);
    void cancelBotMessages();
    void cancelNotifications();
    Q_INVOKABLE bool playOfficeCue(const QString& kind, double gain);
    Q_INVOKABLE bool stopOfficeCue();
    Q_INVOKABLE bool playEvent(const QString& kind, const QString& text = {}, const QString& material = {});
    [[nodiscard]] bool notificationsActive() const { return !notifications_.empty(); }
    Q_INVOKABLE bool previewOutput(double volume, bool sessionAudio = true);
    [[nodiscard]] double maximumFrequency() const;
    [[nodiscard]] bool running() const { return capturing_ && wantsCapture_; }
    [[nodiscard]] bool testActive() const { return testingOutput_; }
    [[nodiscard]] bool automaticVolume() const { return automaticVolume_; }
    [[nodiscard]] QString inputStatus() const { return inputStatus_; }
    [[nodiscard]] QString outputStatus() const { return outputStatus_; }
    [[nodiscard]] bool microphonePermissionDenied() const;
    Q_INVOKABLE bool openMicrophoneSettings();
    [[nodiscard]] double inputDb() const { return levels_.inputDb; }
    [[nodiscard]] double outputDb() const { return levels_.outputDb; }
    [[nodiscard]] bool clipped() const { return levels_.clipped; }
    [[nodiscard]] double strongestHz() const { return levels_.strongestHz; }
    [[nodiscard]] double fundamentalHz() const { return levels_.fundamentalHz; }
    [[nodiscard]] bool spectrumReady() const { return levels_.spectrumReady; }
    [[nodiscard]] QVariantList inputSpectrum() const;
    [[nodiscard]] QVariantList outputSpectrum() const;
    Q_INVOKABLE bool selectInput(const QString& deviceId);
    Q_INVOKABLE bool selectOutput(const QString& deviceId);
    Q_INVOKABLE bool setGainDb(double value);
    Q_INVOKABLE bool setHighPassHz(double value);
    Q_INVOKABLE bool setLowPassHz(double value);
    Q_INVOKABLE bool setNoiseSuppression(double value);
    Q_INVOKABLE bool setEchoAutomatic(bool automatic);
    Q_INVOKABLE bool setEchoStrength(double strength);
    Q_INVOKABLE bool setActivationAutomatic(bool automatic);
    Q_INVOKABLE bool setActivationThresholdDb(double value);
    Q_INVOKABLE bool setActivationMinimum(bool enabled, double value);
    Q_INVOKABLE bool setOutputVolume(double value);
    Q_INVOKABLE bool setAutomaticVolume(bool value);
    Q_INVOKABLE double participantVolume(const QString& peer) const;
    Q_INVOKABLE bool participantAutomatic(const QString& peer);
    Q_INVOKABLE bool setParticipantAutomatic(const QString& peer, bool enabled);
    Q_INVOKABLE bool setParticipantVolume(const QString& peer, double value);
    bool setVoiceState(bool joined, squad::MicrophoneMode microphone, bool pushToTalk = false, int packetLimit = 4000);
    bool setParticipants(const QVariantList& participants, const QString& channel = {});
    // The local decoder is stopped before its audio engine. The empty ID
    // returns playback to the regular authorized channel stream.
    void monitorRadio(RadioPlayer& radio, const QString& id);
    bool receiveAudio(const QString& peer, const QByteArray& packet, int missing = 0, int missingFrameSamples = 960, bool last = false);
    Q_INVOKABLE bool start();
    Q_INVOKABLE bool stop();
    Q_INVOKABLE bool testOutput();

signals:
    void readinessChanged();
    void devicesChanged();
    void profileChanged();
    void runningChanged();
    void statusChanged();
    void microphoneAccessDenied();
    void levelsChanged();
    void audioPacket(const QByteArray& packet);
    void activityChanged();
    void notificationProgress(const QString& kind, const QString& phase, const QString& text);
    void notificationsFinished();

private:
    std::shared_ptr<squad::VoicePort> port_;
    bool playSound(const QString& sound, double volume, const QString& kind = {}, const QString& text = {});
    void advanceNotifications();
    void refreshDevices();
    bool ensureCapture();
    void syncEngine(bool newRoute = false);
    void syncLanguage();
    void resetMeter();
    bool updateProfile(squad::InputProfile profile);
    bool updateActivation(squad::VoiceActivation activation);
    bool updateEcho(std::optional<double> strength);
    void applyOutputVolumes();
    bool saveChannelMusicVolume(const QString& source, std::optional<double> value);
    bool select(bool input, const QString& deviceId);
    void setStatus(QString status, bool input = true);
    static QAudioDevice resolve(const QList<QAudioDevice>& devices, const QByteArray& selected, bool input);
    squad::AudioProfiles profiles_;
    QMediaDevices devices_;
    QAudioDevice input_;
    QAudioDevice output_;
    squad::InputProfile profile_;
    std::array<double, squad::AudioLevels::spectrumSize> filterResponse_{};
    double noiseSuppression_ = 0;
    std::optional<double> echoSuppression_;
    squad::VoiceActivation activation_;
    double outputVolume_ = 0.5;
    double musicVolume_ = 0.175;
    double notificationVolume_ = 0.5;
    bool roomVisible_ = false, roomTransfer_ = false;
    bool readBotMessages_ = false;
    QString botLanguage_;
    QString botVoiceId_;
    QVariantMap botVoice_;
    LocalLanguage language_;
    QList<QAudioDevice> inputs_, outputs_;
    QMetaObject::Connection radioMonitor_;
    QString monitoredId_;
    QThread audioThread_;
    AudioEngine* engine_ = nullptr;
    AudioEngine::Activity activity_;
    QHash<QString,AudioEngine::Peer> peers_;
    quint64 route_ = 0, transmission_ = 0, noticeToken_ = 0;
    std::deque<AudioEngine::Notice> notifications_;
    bool noticePlaying_ = false, capturing_ = false;
    qint64 nextOfficeCue_ = 0;
    bool talking() const;
    bool deafened_ = false;
    squad::AudioLevels levels_;
    double effectiveGain_ = 0, effectiveHighPass_ = 0;
    QString inputStatus_ = tr("Microphone preview is off.");
    QString outputStatus_;
    QElapsedTimer clock_;
    QVariantList participants_;
    QHash<QString,double> participantVolumes_;
    bool wantsCapture_ = false, voiceActive_ = false;
    squad::MicrophoneMode microphone_ = squad::MicrophoneMode::Off;
    bool needsInput() const { return wantsCapture_ || microphone_ != squad::MicrophoneMode::Off; }
    bool pushToTalk_ = false, testingOutput_ = false, permitted_ = false;
    int packetLimit_ = 4000;
#ifdef QT_TESTLIB_LIB
    bool testDevice_ = false;
#endif
    bool automaticVolume_ = true;
    bool permissionPending_ = false;
    bool inputFailed_ = false;
    bool outputFailed_ = false;
};
