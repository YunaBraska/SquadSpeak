#include <QOperatingSystemVersion>
#ifdef Q_OS_IOS
#include "ios_accessibility.hpp"
#endif
#include "audio_processor.hpp"
#include "audio_model.hpp"
#include "app_feedback.hpp"
#include "desktop_notifications.hpp"
#include "voice_session.hpp"
#include "identity_fixture.hpp"
#include "local_channel.hpp"
#include "office_image.hpp"
#include "portrait_image.hpp"
#include "channel_game.hpp"
#include "voice_join.hpp"
#include "chat_content.hpp"
#include "ptt_key.hpp"
#include "license.hpp"
#include "radio_player.hpp"
#include "screen_share.hpp"
#include "radio_station.hpp"
#include "voice_mixer.hpp"
#include <QNetworkInterface>
#include <QSignalSpy>
#include <QSemaphore>
#include <QThread>
#include <QtQuickTest/quicktest.h>
#include <QQmlEngine>
#include <QQmlContext>
#include "system_appearance.hpp"
#include <QDir>
#include <QQuickWindow>
#include <QQuickStyle>
#include <QQuickItem>
#include <QWheelEvent>
#include <QPointingDevice>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QImage>
#include <QImageWriter>
#include <QRegularExpression>
#include <QPainter>
#include <QUrl>
#include <QTranslator>
#include <QAccessible>
#include <QDesktopServices>
#include <QClipboard>
#include <QUdpSocket>
#include <QJsonDocument>
#include <QSslSocket>
#include <QtEndian>
#include <QTextLayout>
#include <QGlyphRun>
#include <memory>
#include <vector>
#include <cmath>
#include <numbers>
#include <cstdio>
#include <cstdlib>
#if defined(Q_OS_MACOS)
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CFRunLoop.h>
#include <unistd.h>
#endif
#if defined(Q_OS_IOS)
#import <UIKit/UIKit.h>
#elif defined(Q_OS_ANDROID)
#include <QJniObject>
#include <QJniEnvironment>
#endif

namespace {
QtMessageHandler previousMessageHandler = nullptr;

void failOnQuickTestStartupWarning(QtMsgType type, const QMessageLogContext& context, const QString& message) {
    const bool exposureFailure = (type == QtWarningMsg || type == QtCriticalMsg)
        && message.contains(QStringLiteral("window was never exposed! If the test case was expecting windowShown, it will hang."));
    if (exposureFailure) {
        std::fprintf(stderr, "QtQuickTest startup failure: %s\n", qPrintable(message));
        std::fflush(stderr);
        std::_Exit(EXIT_FAILURE);
    }
    if (previousMessageHandler) {
        previousMessageHandler(type, context, message);
    } else {
        std::fprintf(stderr, "%s\n", qPrintable(qFormatLogMessage(type, context, message)));
    }
}
}

// Some Android backends return physical pixels without a device pixel ratio.
// Use the actual window extent for one pixel or a whole contrast measurement.
struct WindowPixels {
    Q_GADGET
public:
    QSize logical;
    QImage image;

    Q_INVOKABLE QColor pixel(qreal x, qreal y) const {
        if (logical.isEmpty() || image.isNull()) return {};
        const QPoint point(qFloor(x * image.width() / logical.width()),
                           qFloor(y * image.height() / logical.height()));
        return image.rect().contains(point) ? image.pixelColor(point) : QColor{};
    }
};

class AudioFixtures final : public QObject {
    Q_OBJECT
    QTemporaryDir folder_;
#ifdef Q_OS_ANDROID
    const QDir portraits_{QStringLiteral(":/ui/avatars")};
#else
    const QDir portraits_{QFileInfo(QString::fromUtf8(__FILE__)).dir().filePath("../ui/avatars")};
#endif
    qint64 now_ = 1700000000000;
    std::unique_ptr<VoiceSession> session_;
    std::unique_ptr<License> license_;
    std::unique_ptr<LocalChannel> channel_;
    std::unique_ptr<LocalChannel> unreadyChannel_;
    std::unique_ptr<ScreenShare> screen_;
    std::unique_ptr<PushToTalkKey> pttKey_;
    std::unique_ptr<VoiceSession> remoteSession_;
    std::unique_ptr<LocalChannel> remoteChannel_;
    struct Guest {
        VoiceSession session;
        LocalChannel channel;
        explicit Guest(const QString& path)
            : session(path+".ini"), channel(session, path+".channel", TlsIdentity::create()) {}
    };
    std::vector<std::unique_ptr<Guest>> officeGuests_;
    std::vector<std::unique_ptr<QSslSocket>> members_;
    QMetaObject::Connection memberAdmission_;
    ChatContent chatContent_;
    std::unique_ptr<AudioModel> audio_;
    std::unique_ptr<AppFeedback> feedback_;
    std::unique_ptr<DesktopNotifications> notifications_;
    DesktopNotifications::Permission notificationAccess_ = DesktopNotifications::Permission::Authorized;
    DesktopNotifications::Reply notificationReply_;
    bool deferNotificationPermission_ = false;
    int notificationRequests_ = 0, notificationSettingsOpened_ = 0;
    QVariantList desktopBanners_;
    QList<QMetaObject::Connection> audioChannelConnections_;
    QList<QMetaObject::Connection> showcaseAudioConnections_;
    squad::VoiceMixer audioTestEncoder_{2};
    bool audioTestParticipantReady_ = false;
    std::unique_ptr<RadioPlayer> radio_;
    std::unique_ptr<RadioStation> station_;
    std::array<VideoCodec, 4> videoEncoders_;
    QTranslator translation_;
    QString appliedLanguage_ = "en";
    SystemAppearance systemAppearance_;
public slots:
    bool bindFeedback() {
        if (feedback_) return false;
        feedback_ = std::make_unique<AppFeedback>(*audio_, *session_, *channel_);
        connect(feedback_.get(), &AppFeedback::notificationRequested, notifications_.get(), &DesktopNotifications::post);
        connect(feedback_.get(), &AppFeedback::shutdownReady, this, &AudioFixtures::feedbackStopped);
        return true;
    }
    void unbindFeedback() { feedback_.reset(); audio_->cancelNotifications(); }
    void deferNotificationPermission(bool enabled) { deferNotificationPermission_ = enabled; }
    bool completeNotificationPermission(bool allowed) {
        notificationAccess_ = allowed ? DesktopNotifications::Permission::Authorized : DesktopNotifications::Permission::Denied;
        if (notificationReply_) {
            auto reply = std::exchange(notificationReply_, {});
            reply({notificationAccess_, {}});
        } else notifications_->refresh();
        return true;
    }
    QVariantMap desktopNotificationState() const {
        return {{"requests", notificationRequests_}, {"settings", notificationSettingsOpened_}, {"banners", desktopBanners_}};
    }
    void resetDesktopNotifications() {
        notifications_->setEnabled(false);
        notificationReply_ = {}; deferNotificationPermission_ = false;
        notificationAccess_ = DesktopNotifications::Permission::Authorized;
        notificationRequests_ = notificationSettingsOpened_ = 0; desktopBanners_.clear();
    }

    bool startFeedback() { return feedback_ && feedback_->start(); }
    void shutdownFeedback() { if (feedback_) feedback_->shutdown(); }
    bool queueEvent(const QString& kind, const QString& text) { return audio_->playEvent(kind, text); }
    QUrl identityExportFile(bool valid) {
        const auto path = folder_.filePath("identity-export.ini");
        QFile file(path);
        if (!file.open(QIODevice::WriteOnly)) return {};
        const auto data = valid ? QByteArray(firstIdentityExport) : QByteArray("not an identity");
        if (file.write(data) != data.size()) return {};
        return QUrl::fromLocalFile(path);
    }
    void useOfficeMicrophone(bool on) {
        if (!on) { audio_->useTestDevice({}, {}, {}); return; }
        audio_->useTestDevice([](std::span<float> pcm) {
            for (size_t i=0; i<pcm.size(); ++i) pcm[i]=(i%192<96) ? .125f : -.125f;
        }, [](std::span<const float>) {}, {});
    }
    bool bindAudioToChannel() {
        if (!audio_ || !channel_ || !audioChannelConnections_.isEmpty()) return false;
        const auto updateVoice = [this] {
            audio_->setVoiceState(channel_->joined() || !channel_->audioSources().isEmpty(),
                channel_->microphoneMode(), session_->pushToTalk(), channel_->audioPacketLimit());
            audio_->setDeafened(session_->deafened());
        };
        audioChannelConnections_.append(connect(channel_.get(), &LocalChannel::stateChanged, audio_.get(), updateVoice));
        audioChannelConnections_.append(connect(session_.get(), &VoiceSession::presenceChanged, audio_.get(), updateVoice));
        audioChannelConnections_.append(connect(channel_.get(), &LocalChannel::participantsChanged, audio_.get(), updateVoice));
        updateVoice();
        return true;
    }
    void unbindAudioFromChannel() {
        for (const auto& connection : audioChannelConnections_) disconnect(connection);
        audioChannelConnections_.clear();
        if (audio_) {
            audio_->setVoiceState(false, squad::MicrophoneMode::Off);
            audio_->setParticipants({});
        }
        audioTestParticipantReady_ = false;
    }
    bool bindShowcaseAudioToChannel() {
        if (!audio_ || !channel_ || audioChannelConnections_.isEmpty() || !showcaseAudioConnections_.isEmpty()) return false;
        showcaseAudioConnections_.append(connect(channel_.get(), &LocalChannel::participantsChanged, audio_.get(), [this] {
            audio_->setParticipants(channel_->audioSources(), channel_->joinedHostId());
        }));
        showcaseAudioConnections_.append(connect(channel_.get(), &LocalChannel::audioReceived,
            audio_.get(), &AudioModel::receiveAudio));
        return audio_->setParticipants(channel_->audioSources(), channel_->joinedHostId());
    }
    void unbindShowcaseAudioFromChannel() {
        for (const auto& connection : showcaseAudioConnections_) disconnect(connection);
        showcaseAudioConnections_.clear();
    }
    bool sendShowcaseSpeechFrame() {
        if (!audio_ || !remoteChannel_ || !remoteChannel_->joined() || !remoteSession_->transmissionAllowed()) return false;
        std::array<float, 1920> samples{};
        for (size_t frame = 0; frame < 960; ++frame) {
            const auto sample = float(0.28 * std::sin(2 * std::numbers::pi * 440 * frame / 48000));
            samples[frame * 2] = sample;
            samples[frame * 2 + 1] = sample;
        }
        const auto packets = audioTestEncoder_.encode(samples, 48000, true);
        return packets.size() == 1 && remoteChannel_->sendAudio(packets.front());
    }
    bool queueTestSpeechFrame() {
        if (!audio_) return false;
        const QString peer = QStringLiteral("deafen-test-peer");
        if (!audioTestParticipantReady_) {
            const QVariantList participants{QVariantMap{{"id", peer}, {"available", true}, {"muted", false}}};
            if (!audio_->setParticipants(participants) || !audio_->setParticipantVolume(peer, 0)) return false;
            audioTestParticipantReady_ = true;
        }
        std::array<float, 1920> samples{};
        for (size_t frame = 0; frame < 960; ++frame) {
            const auto sample = float(0.35 * std::sin(2 * std::numbers::pi * 440 * frame / 48000));
            samples[frame * 2] = sample;
            samples[frame * 2 + 1] = sample;
        }
        const auto packets = audioTestEncoder_.encode(samples, 48000, true);
        return packets.size() == 1 && audio_->receiveAudio(peer, packets.front());
    }

    int nativeAudioOutputRunning() const {
#if defined(Q_OS_MACOS)
        if (QOperatingSystemVersion::current() < QOperatingSystemVersion(QOperatingSystemVersion::MacOS, 14, 2)) return -1;
        const pid_t processId = getpid();
        AudioObjectPropertyAddress address{
            kAudioHardwarePropertyTranslatePIDToProcessObject,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain};
        AudioObjectID process = kAudioObjectUnknown;
        UInt32 size = sizeof(process);
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, sizeof(processId), &processId,
                &size, &process) != noErr) return -2;
        if (process == kAudioObjectUnknown) return 0;
        address.mSelector = kAudioProcessPropertyIsRunningOutput;
        UInt32 running = 0;
        size = sizeof(running);
        if (AudioObjectGetPropertyData(process, &address, 0, nullptr, &size, &running) != noErr) return -2;
        return running != 0 ? 1 : 0;
#else
        return -1;
#endif
    }

    QString imageDraft(const QString& markdown) const {
        return ChatContent::embedImage(markdown, chatContent_.preparedImage());
    }
    QString reloadedBotVoice() {
        AudioModel restored(folder_.filePath("audio.ini"));
        return restored.botVoiceId();
    }
    QVariantMap participantsWithoutOutput() {
        const auto path = folder_.filePath("disconnected-output.ini");
        squad::AudioProfiles(path).select(false, "disconnected-test-output");
        AudioModel model(path);
        const QVariantList members{QVariantMap{{"id", "peer"}, {"available", true}},
                                   QVariantMap{{"id", "radio"}, {"available", true}, {"music", true}}};
        const auto accepted = model.setParticipants(members);
        const auto repeated = model.setParticipants(members);
        return {{"outputAvailable", model.outputAvailable()}, {"accepted", accepted},
            {"repeated", repeated}, {"automatic", model.participantAutomatic("peer")},
            {"radioAutomatic", model.participantAutomatic("radio")},
            {"editAccepted", model.setParticipantAutomatic("peer", false)},
            {"cleared", model.setParticipants({})}, {"status", model.outputStatus()}};
    }

    QVariantList officeGuests(int count) {
        officeGuests_.clear();
        QVariantList clients;
        for (int i=0; i<count; ++i) {
            auto& guest=*officeGuests_.emplace_back(std::make_unique<Guest>(folder_.filePath(QString("guest-%1").arg(i))));
            // These clients join directly without starting their own room.
            if (!guest.session.initializeAvatar(guest.channel.ownId()) ||
                !guest.session.setUserName(QString("Guest %1").arg(i+1))) return {};
            QQmlEngine::setObjectOwnership(&guest.channel, QQmlEngine::CppOwnership);
            clients.append(QVariant::fromValue(static_cast<QObject*>(&guest.channel)));
        }
        return clients;
    }
    bool populateMembers(int count) {
        if (count < 0 || count > 128) return false;
        disconnect(memberAdmission_);
        // The permission store outlives the sockets and the next GUI test.
        QStringList previous;
        for (const auto& member : members_)
            previous.append(TlsIdentity::peerId(member->localCertificate()));
        members_.clear();
        for (const auto& id : previous)
            if (!channel_->decide(id, false)) return false;
        const auto frame = [](const QJsonObject& object) {
            const auto data = QJsonDocument(object).toJson(QJsonDocument::Compact);
            QByteArray result(4, '\0');
            qToBigEndian<quint32>(quint32(data.size()), result.data());
            return result + data;
        };
        // This fixture exercises the real roster and UI, not media capacity.
        // Prepare identities before network timers and omit unused UDP media.
        for (int i = 0; i < count; ++i) {
            const auto identity = TlsIdentity::create();
            if (!channel_->decide(identity.id(), true)) return false;
            auto socket = std::make_unique<QSslSocket>();
            socket->setSslConfiguration(identity.configuration());
            socket->setPeerVerifyMode(QSslSocket::VerifyNone);
            connect(socket.get(), &QSslSocket::readyRead, socket.get(), [peer = socket.get()] { peer->readAll(); });
            members_.push_back(std::move(socket));
        }
        for (int i = 0; i < count; ++i) {
            auto& socket = *members_[size_t(i)];
            const auto hello = frame({{"type", "hello"}, {"version", 1},
                {"name", QString("Member %1").arg(i + 2, 2, 10, QChar('0'))},
                {"avatarId", session_->avatars().at(i % 10)}, {"muted", i % 3 == 0},
                {"available", true}, {"capabilities", QJsonArray{}}});
            auto* heartbeat = new QTimer(&socket);
            connect(heartbeat, &QTimer::timeout, &socket, [peer = &socket, ping = frame({{"type", "ping"}})] {
                if (peer->isEncrypted()) peer->write(ping);
            });
            connect(&socket, &QSslSocket::encrypted, &socket, [peer = &socket, hello, heartbeat] {
                peer->write(hello);
                heartbeat->start(2000);
            });
        }
        if (members_.empty()) return true;
        // Admit one client at a time without nesting waits inside the GUI event
        // loop. The QML test waits for the public participant count to settle.
        memberAdmission_ = connect(channel_.get(), &LocalChannel::participantsChanged, this, [this] {
            const auto next = channel_->participants().size() - 1;
            if (next < 0 || size_t(next) >= members_.size()) return;
            auto& socket = *members_[size_t(next)];
            if (socket.state() == QAbstractSocket::UnconnectedState)
                socket.connectToHostEncrypted("127.0.0.1", channel_->port());
        });
        members_.front()->connectToHostEncrypted("127.0.0.1", channel_->port());
        return true;
    }
    bool tapNativeInput(QObject* object) {
#ifdef Q_OS_ANDROID
        const auto* item = qobject_cast<QQuickItem*>(object);
        if (!item || !item->window()) return false;
        const auto point = item->mapToScene(QPointF(item->width() / 2, item->height() / 2))
            * item->window()->devicePixelRatio();
        const QJniObject view(reinterpret_cast<jobject>(item->window()->winId()));
        QNativeInterface::QAndroidApplication::runOnAndroidMainThread([point, view] {
            const QJniObject activity = QNativeInterface::QAndroidApplication::context();
            QJniEnvironment env;
            const auto location = env->NewIntArray(2);
            view.callMethod<void>("getLocationInWindow", "([I)V", location);
            jint origin[2]{};
            env->GetIntArrayRegion(location, 0, 2, origin);
            env->DeleteLocalRef(location);
            const auto time = QJniObject::callStaticMethod<jlong>("android/os/SystemClock", "uptimeMillis");
            for (jint action : {0, 1}) {
                const auto event = QJniObject::callStaticObjectMethod("android/view/MotionEvent", "obtain",
                    "(JJIFFI)Landroid/view/MotionEvent;", time, time, action, jfloat(point.x() + origin[0]), jfloat(point.y() + origin[1]), jint(0));
                activity.callMethod<jboolean>("dispatchTouchEvent", "(Landroid/view/MotionEvent;)Z", event.object());
                event.callMethod<void>("recycle");
            }
        });
        return true;
#else
        Q_UNUSED(object);
        return false;
#endif
    }
    bool commitNativeInput(const QString& text) {
#ifdef Q_OS_ANDROID
        QNativeInterface::QAndroidApplication::runOnAndroidMainThread([text] {
            const QJniObject activity = QNativeInterface::QAndroidApplication::context();
            const auto view = activity.callObjectMethod("getCurrentFocus", "()Landroid/view/View;");
            if (!view.isValid() || !view.callMethod<jboolean>("onCheckIsTextEditor")) return;
            const QJniObject info("android/view/inputmethod/EditorInfo");
            const auto connection = view.callObjectMethod("onCreateInputConnection",
                "(Landroid/view/inputmethod/EditorInfo;)Landroid/view/inputmethod/InputConnection;", info.object());
            if (connection.isValid()) connection.callMethod<jboolean>("commitText", "(Ljava/lang/CharSequence;I)Z",
                QJniObject::fromString(text).object(), jint(1));
        });
        return true;
#else
        Q_UNUSED(text);
        return false;
#endif
    }
    bool orientWindow(QObject* object, bool landscape) {
#if defined(Q_OS_IOS)
        auto* window = qobject_cast<QQuickWindow*>(object);
        if (!window) return false;
        if (@available(iOS 16.0, *)) {
            auto* view = reinterpret_cast<UIView*>(window->winId());
            auto* scene = view.window.windowScene;
            if (!scene) return false;
            auto* preferences = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:
                landscape ? UIInterfaceOrientationMaskLandscapeLeft : UIInterfaceOrientationMaskPortrait];
            [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError* error) {
                qWarning("Orientation request failed: %s", error.localizedDescription.UTF8String);
            }];
            [preferences release];
            return true;
        }
        return false;
#elif defined(Q_OS_ANDROID)
        Q_UNUSED(object);
        QNativeInterface::QAndroidApplication::runOnAndroidMainThread([landscape] {
            QNativeInterface::QAndroidApplication::context().callMethod<void>("setRequestedOrientation", jint(landscape ? 0 : 1));
        });
        return true;
#else
        Q_UNUSED(object);
        Q_UNUSED(landscape);
        return false;
#endif
    }
    bool playEvent(const QString& kind, bool deafened) {
        const auto previous = audio_->deafened();
        audio_->setDeafened(deafened);
        const bool accepted = audio_->playEvent(kind);
        audio_->setDeafened(previous);
        return accepted;
    }
    void cancelNotifications() { audio_->cancelNotifications(); }
    bool queueBotMessage(const QString& text) { return audio_->readBotMessage(text); }
    QVariantMap previewOutput(double volume, bool deafened, bool sessionAudio) {
        const auto previous = audio_->deafened();
        audio_->setDeafened(deafened);
        const bool accepted = audio_->previewOutput(volume, sessionAudio);
        const bool testing = audio_->testActive();
        audio_->setDeafened(previous);
        return {{"accepted", accepted}, {"testing", testing}, {"capturing", audio_->running()}};
    }
    bool setAudioVoiceState(bool joined, bool transmit) {
        return audio_->setVoiceState(joined, transmit ? squad::MicrophoneMode::Send : squad::MicrophoneMode::Off, true);
    }
    QVariantMap firstSpokenNotice(bool disableSpeech) {
        QTemporaryDir dir;
        std::atomic_bool reading{false}, heard{false};
        AudioModel model(dir.filePath("first-notice.ini"));
        model.useTestDevice([](std::span<float>) {}, [&](std::span<const float> pcm) {
            if (reading && std::any_of(pcm.begin(), pcm.end(), [](float v) { return std::abs(v) > .001f; }))
                heard = true;
        }, {});
        model.setAppLanguage("en");
        if (model.setReadBotMessages(true) != model.speechAvailable()) return {};
        QStringList phases;
        connect(&model, &AudioModel::notificationProgress, &model,
                [&](const QString&, const QString& phase, const QString&) {
            phases.append(phase);
            if (phase == "speech") reading = true;
        });
        // Do not process UI events between enabling speech and requesting it.
        // On a cold launch, the native inventory can still be outstanding.
        if (!model.playEvent("start", "Ready when you are.")) return {};
        if (disableSpeech && model.speechAvailable() && !model.setReadBotMessages(false)) return {};
        const bool finished = QTest::qWaitFor([&] {
#ifdef Q_OS_MACOS
            // Offscreen Qt does not dispatch AVSpeech's native callbacks.
            if (QGuiApplication::platformName() == "offscreen")
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
#endif
            return !model.notificationsActive();
        }, 12000);
        return {{"phases", phases}, {"heard", heard.load()}, {"finished", finished}, {"status", model.outputStatus()}};
    }
    bool cuesThroughSharedAudioOutput() {
        QTemporaryDir dir;
        QSemaphore heard;
        AudioModel model(dir.filePath("cues.ini"));
        model.useTestDevice([](std::span<float>){},[&](std::span<const float> pcm) {
            if (std::any_of(pcm.begin(),pcm.end(),[](float v){return std::abs(v)>.001;})) heard.release();
        },{});
        // No physical device and no UI dispatch. Room and stereo game effects
        // must use the same output as voice, even between conversations.
        if (!model.previewOutput(.55,false) || !heard.tryAcquire(2,700)) return false;
        if (!QTest::qWaitFor([&]{return !model.notificationsActive();},2200)) return false;
        if (!model.setVoiceState(true, squad::MicrophoneMode::Off)) return false;
        heard.tryAcquire(heard.available());
        if (!model.playEvent("game-tower",{},"game-tower-left") || !heard.tryAcquire(2,700)) return false;
        model.cancelNotifications();
        return true;
    }
    bool localRadioDuringBlockedUi(bool remote = false) {
        QTemporaryDir dir;
        QSemaphore audible;
        AudioModel model(dir.filePath("local-radio.ini"));
        RadioStation station;
        RadioPlayer radio(dir.filePath("radio.json"));
        model.useTestDevice([](std::span<float>) {}, [&](std::span<const float> pcm) {
            if (std::any_of(pcm.begin(), pcm.end(), [](float v) { return std::abs(v)>.002; }))
                audible.release();
        }, {});
        const QVariantList sources{QVariantMap{{"id","radio"},{"available",true},{"music",true}}};
        if (!model.setParticipants(sources) || !model.setVoiceState(true, squad::MicrophoneMode::Off)) return false;
        Guest host(dir.filePath("host")), listener(dir.filePath("visitor"));
        if (remote) {
            if (!listenTestChannel(host.channel) || !radio.bind(host.channel) ||
                !host.channel.decide(listener.channel.ownId(),true) ||
                !listener.channel.join(host.channel.ownId(),"127.0.0.1",host.channel.port()) ||
                !::waitForVoiceJoin(listener.channel,host.channel.ownId())) return false;
            model.bindTransport(listener.channel);
            connect(&listener.channel,&LocalChannel::participantsChanged,&model,[&]{
                model.setParticipants(listener.channel.audioSources(),listener.channel.joinedHostId());
            });
        } else model.monitorRadio(radio,"radio");
        int duplicates=0;
        connect(&radio,&RadioPlayer::audioPacket,&model,[&](const QByteArray& p) {
            if (!remote && model.receiveAudio("radio",p)) ++duplicates;
        });
        QSignalSpy saved(&radio,&RadioPlayer::stationSaved);
        if (!radio.setAvailable(true) || !radio.saveStation({},"Loopback",station.url()) ||
            !saved.wait(17000) || radio.stations().isEmpty() ||
            !radio.play(radio.stations().first().toMap().value("id").toString())) return false;
        if (!QTest::qWaitFor([&] { return audible.available()>=(remote ? 65 : 3); },10000)) return false;
        // The loopback server normally runs on this thread. Feed the HTTP
        // decoder another second of non-silent PCM before stopping UI events.
        QByteArray pcm(96000,0);
        for (int i=0; i<48000; ++i) qToLittleEndian<qint16>(i%96<48 ? 6000 : -6000,pcm.data()+2*i);
        for (auto* socket:station.sockets) if (socket->state()==QAbstractSocket::ConnectedState) {
            socket->write(pcm);
            socket->flush();
        }
        audible.tryAcquire(audible.available());
        const bool continuous = audible.tryAcquire(16, 850);
        if (remote) {
            radio.stop();
            if (!continuous) qWarning()<<"Radio frames during UI stall"<<audible.available();
            return continuous;
        }
        if (duplicates) return false;
        model.monitorRadio(radio,{});
        const bool resumed=QTest::qWaitFor([&] { return duplicates>0; },3000);
        radio.stop();
        return continuous && resumed;
    }
    bool handshakeDuringBlockedUi() {
        QTemporaryDir dir;
        Guest host(dir.filePath("host"));
        if (!listenTestChannel(host.channel)) return false;
        QSslSocket peer;
        peer.setSslConfiguration(TlsIdentity::create().configuration());
        connect(&peer, &QSslSocket::sslErrors, &peer, [&](const QList<QSslError>& errors) {
            if (TlsIdentity::peerId(peer.peerCertificate()) == host.channel.ownId()) peer.ignoreSslErrors(errors);
        });
        peer.connectToHostEncrypted("127.0.0.1", host.channel.port());
        // No event processing on the host's UI while the real peer negotiates.
        return peer.waitForEncrypted(1600) && TlsIdentity::peerId(peer.peerCertificate()) == host.channel.ownId();
    }
    bool conversationDuringBlockedUi(bool reserveUdp = false, bool firstWord = false) {
        QTemporaryDir dir;
        QSemaphore heard;
        AudioModel input(dir.filePath("input.ini")), output(dir.filePath("output.ini"));
        Guest host(dir.filePath("host")), source(dir.filePath("source")), listener(dir.filePath("listener"));
        QUdpSocket udp;
        if (reserveUdp) {
            if (!listenWithReservedUdp(host.channel, udp)) return false;
        } else if (!listenTestChannel(host.channel)) return false;
        for (auto* guest : {&source, &listener}) {
            if (!host.channel.decide(guest->channel.ownId(),true) ||
                !guest->channel.join(host.channel.ownId(),"127.0.0.1",host.channel.port()) ||
                !::waitForVoiceJoin(guest->channel,host.channel.ownId())) return false;
        }
        source.session.setMuted(false);
        if (!QTest::qWaitFor([&] {
            for (const auto& member : listener.channel.participants())
                if (member.toMap().value("id")==source.channel.ownId())
                    return !member.toMap().value("muted").toBool();
            return false;
        },5000)) return false;
        input.useTestDevice([](std::span<float> pcm) {
            for (size_t i=0; i<pcm.size(); ++i) pcm[i]=(i%96 < 48) ? .15f : -.15f;
        }, [](std::span<const float>) {}, {});
        output.useTestDevice([](std::span<float>) {}, [&](std::span<const float> pcm) {
            if (std::any_of(pcm.begin(),pcm.end(),[](float v){return std::abs(v)>.002;})) heard.release();
        }, {});
        input.bindTransport(source.channel);
        output.bindTransport(listener.channel);
        if (!output.setParticipants(listener.channel.audioSources(),listener.channel.joinedHostId()) ||
            !output.setVoiceState(true, squad::MicrophoneMode::Off)) return false;
        // Let membership settle before the first capture. There is no
        // microphone SSRC yet and the UI cannot negotiate it for us.
        if (firstWord) QTest::qWait(250);
        if (!input.setVoiceState(true, squad::MicrophoneMode::Send, true)) return false;
        // Allow both local ICE links to warm up. All three windows share the
        // blocked dispatcher. No timer or buffered tail can fake a conversation.
        if (!firstWord && !QTest::qWaitFor([&]{return heard.available()>=65;},7000)) {
            qWarning()<<"Voice warmup failed"<<heard.available(); return false;
        }
        heard.tryAcquire(heard.available());
        if (!heard.tryAcquire(30,1400)) {
            qWarning()<<"Decoded frames during UI stall"<<heard.available(); return false;
        }
        source.session.setMuted(true);
        QTest::qWait(350);
        heard.tryAcquire(heard.available());
        return !heard.tryAcquire(3,250);
    }
    bool duplexDuringBlockedUi() {
        // Only the external devices are substituted. Exercise the real 48 kHz
        // encoder, ingress, mix, output clock and shutdown with no system I/O.
        QSemaphore writes, captures;
        std::atomic_int serial{0};
        AudioModel model(folder_.filePath("duplex.ini"));
        QSignalSpy sent(&model, &AudioModel::audioPacket);
        model.useTestDevice([&](std::span<float> pcm) {
            for (float& sample : pcm) sample = (++serial % 96 < 48) ? .15f : -.15f;
        }, [&](std::span<const float> pcm) {
            if (std::any_of(pcm.begin(), pcm.end(), [](float v) { return std::abs(v) > .001; }))
                writes.release();
        }, [&](const QByteArray& p) {
            if (!p.isEmpty()) captures.release();
        });
        const QVariantList peers{QVariantMap{{"id", "peer"}, {"available", true}}};
        if (!model.setParticipants(peers) || !model.setVoiceState(true, squad::MicrophoneMode::Send, true)) return false;
        squad::VoiceMixer sender(2);
        std::array<float, 1920> data{};
        for (size_t i=0; i<data.size(); ++i) data[i] = i%96 < 48 ? .12f : -.12f;
        auto feed = [&] {
            for (int i=0; i<10; ++i)
                if (!model.receiveAudio("peer", sender.encode(data,48000).first())) return false;
            return true;
        };
        // Do not process a single GUI event while waiting for both directions.
        if (!feed() || !writes.tryAcquire(4, 800) || !captures.tryAcquire(10, 800)) return false;
        // A slow dispatcher must retain only fresh packets. Muting before it
        // catches up must invalidate even packets encoded in the same room.
        QCoreApplication::sendPostedEvents(&model, QEvent::MetaCall);
        if (sent.isEmpty() || sent.size()>6) return false;
        sent.clear();
        if (!captures.tryAcquire(3, 500) || !model.setVoiceState(true, squad::MicrophoneMode::Off, true)) return false;
        QCoreApplication::sendPostedEvents(&model, QEvent::MetaCall);
        if (!sent.isEmpty()) return false;
        if (!model.setDeafened(true) || model.receiveAudio("peer", sender.encode(data,48000).first())) return false;
        if (!model.setVoiceState(false, squad::MicrophoneMode::Off) || !model.setDeafened(false)) return false;
        if (!model.setVoiceState(true, squad::MicrophoneMode::Send, true)) return false;
        writes.tryAcquire(writes.available());
        captures.tryAcquire(captures.available());
        return feed() && writes.tryAcquire(4, 800) && captures.tryAcquire(3, 500);
    }
    bool captureSurvivesCallbackPauses() {
        QSignalSpy packets(audio_.get(), &AudioModel::audioPacket);
        QElapsedTimer elapsed;
        elapsed.start();
        // Fault injection, not readiness sleeps. Record across several
        // stalls so callback grouping cannot hide missing input samples.
        for (int pause = 0; pause < 6; ++pause) {
            QThread::msleep(80);
            QTest::qWait(80);
        }
        QTest::qWait(120);
        const auto expected = elapsed.elapsed() / 20;
        const auto minimum = (expected * 8 + 9) / 10;
        qInfo() << "Captured packets across callback pauses:" << packets.size()
                << "expected:" << expected << "minimum:" << minimum;
        // The runner can delay a queued signal while the test thread injects a
        // callback pause. Retain a clear loss-detection boundary without
        // coupling this behavioral check to the runner scheduler.
        return packets.size() >= minimum;
    }
    bool acceptsBotMessage(const QString& text, bool joined, bool deafened) {
        const auto previous = audio_->deafened();
        audio_->setVoiceState(joined, squad::MicrophoneMode::Off);
        audio_->setDeafened(deafened);
        const bool accepted = audio_->readBotMessage(text);
        audio_->cancelNotifications();
        audio_->setVoiceState(false, squad::MicrophoneMode::Off);
        audio_->setDeafened(previous);
        return accepted;
    }
    bool textHasGlyphs(const QString& text, const QFont& font) const {
        QTextLayout layout(text, font);
        layout.beginLayout();
        auto line = layout.createLine();
        if (!line.isValid()) { layout.endLayout(); return false; }
        line.setLineWidth(100000);
        layout.endLayout();
        const auto runs = layout.glyphRuns();
        if (runs.isEmpty()) return false;
        for (const auto& run : runs)
            if (run.glyphIndexes().contains(0)) return false;
        return true;
    }
    bool setTestMusic(bool active) { return remoteChannel_->setMusicState("Test station", "playing", active); }
    bool shareTestImage(bool active = true) {
        if (!remoteChannel_->setScreenSharing(active)) return false;
        if (!active) return true;
        QImage source(960, 540, QImage::Format_RGBA8888); source.fill(QColor(34, 47, 59));
        QPainter painter(&source);
        painter.fillRect(90, 80, 340, 300, QColor(82, 157, 147));
        painter.fillRect(480, 150, 340, 300, QColor(212, 164, 90));
        painter.end();
        for (int tier : remoteChannel_->screenTiers()) {
            const auto frame = videoEncoders_[size_t(tier)].encode(source, tier, true);
            if (!frame.second.isEmpty() && !remoteChannel_->sendScreenFrame(tier, frame.first, frame.second, true)) return false;
        }
        return true;
    }
    QString clipboardText() const { return QGuiApplication::clipboard()->text(); }
    void captureOpenedUrl(const QUrl& url) { emit externalUrlOpened(url.toString()); }
    QString stationUrl() const { return station_->url(); }
    bool advertiseNearbyChannels(int count, const QString& prefix = QStringLiteral("Nearby")) {
        if (!channel_->startDiscovery()) { qWarning() << "Fixture discovery could not start:" << channel_->status(); return false; }
        QUdpSocket sender;
        if (!sender.bind(QHostAddress(QHostAddress::AnyIPv4), 0)) return false;
        // Shared discovery sockets all receive multicast. TTL zero keeps these
        // synthetic announcements on this computer, even with other apps open.
        sender.setSocketOption(QAbstractSocket::MulticastTtlOption, 0);
        sender.setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
        QList<QNetworkInterface> interfaces, loopback;
        for (const auto& adapter : QNetworkInterface::allInterfaces()) {
            const auto flags = adapter.flags();
            if (!flags.testFlag(QNetworkInterface::IsUp) || !flags.testFlag(QNetworkInterface::IsRunning)) continue;
            if (!flags.testFlag(QNetworkInterface::CanMulticast) && !flags.testFlag(QNetworkInterface::IsLoopBack)) continue;
            for (const auto& entry : adapter.addressEntries())
                if (entry.ip().protocol() == QAbstractSocket::IPv4Protocol) {
                    (flags.testFlag(QNetworkInterface::IsLoopBack) ? loopback : interfaces).append(adapter);
                    break;
                }
        }
        if (interfaces.isEmpty()) interfaces = loopback;
        if (interfaces.isEmpty()) return false;
        for (int i = 0; i <= count; ++i) {
            const auto data = QJsonDocument(QJsonObject{{"protocol", "squadspeak/1"},
                {"id", QString::number(0x7000 + i, 16).rightJustified(64, '0')},
                {"name", QString("%1 %2").arg(prefix).arg(i, 2, 10, QChar('0'))},
                {"port", 40000 + (i == count ? 0 : i)}}).toJson(QJsonDocument::Compact);
            bool sent = false;
            for (const auto& adapter : interfaces) {
                sender.setMulticastInterface(adapter);
                if (sender.writeDatagram(data, QHostAddress("239.255.85.73"), 48762) == data.size()) sent = true;
                else qWarning() << "Fixture announcement:" << adapter.name() << sender.errorString();
            }
            if (!sent) return false;
        }
        return true;
    }
    bool activateAccessibility() {
        QAccessible::setActive(false);
        QAccessible::setActive(true);
        return QAccessible::isActive();
    }
    QVariantMap accessibleToggleState(QObject* object) {
        auto* accessible = QAccessible::queryAccessibleInterface(object);
        if (!accessible) return {};
        return {{"role", int(accessible->role())}, {"checked", bool(accessible->state().checked)},
            {"checkable", bool(accessible->state().checkable)}};
    }
    bool performAccessible(QObject* object, const QString& name) {
        auto* accessible = QAccessible::queryAccessibleInterface(object);
        auto* action = accessible ? accessible->actionInterface() : nullptr;
        if (!action || !action->actionNames().contains(name)) return false;
        action->doAction(name);
        return true;
    }
    bool pressAccessible(QObject* object) { return performAccessible(object, QAccessibleActionInterface::pressAction()); }
    bool toggleAccessible(QObject* object) { return performAccessible(object, QAccessibleActionInterface::toggleAction()); }
    bool scrollAccessible(QObject* object, int key) {
        switch (key) {
        case Qt::Key_Left: return performAccessible(object, QAccessibleActionInterface::scrollLeftAction());
        case Qt::Key_Right: return performAccessible(object, QAccessibleActionInterface::scrollRightAction());
        case Qt::Key_Up: return performAccessible(object, QAccessibleActionInterface::scrollUpAction());
        case Qt::Key_Down: return performAccessible(object, QAccessibleActionInterface::scrollDownAction());
        default: return false;
        }
    }
    bool advanceTime() { now_ += 600001; return true; }
    bool setSupporter(bool enabled, bool remote = false) {
        return (remote ? remoteSession_ : session_)->setSupporterEnabled(enabled);
    }
    bool expireChat(int days = 1) { now_ += days * ChatHistory::lifetime + 1; return true; }
    bool saveWindow(QObject* window, const QString& path) {
        auto* view = qobject_cast<QQuickWindow*>(window);
        if (!view) return false;
        const auto image = view->grabWindow().convertToFormat(QImage::Format_RGB32);
        QImageWriter writer(path);
        if (writer.write(image)) return true;
        qWarning() << "Screenshot failed" << path << writer.errorString()
                   << "image" << image.size() << "visible" << view->isVisible() << "exposed" << view->isExposed();
        return false;
    }
    bool wheelWithPixels(QObject* object, int delta) {
        auto* item=qobject_cast<QQuickItem*>(object);
        if (!item || !item->window()) return false;
        const auto pos=item->mapToScene(QPointF(item->width()/2,item->height()/2));
        QWheelEvent event(pos,item->window()->mapToGlobal(pos),QPoint(0,delta/3),QPoint(0,delta),
                          Qt::NoButton,Qt::NoModifier,Qt::NoScrollPhase,false);
        return QCoreApplication::sendEvent(item->window(),&event);
    }
    bool scrollPixels(QObject* object, int x, int y) {
        auto* item = qobject_cast<QQuickItem*>(object);
        if (!item || !item->window()) return false;
        static const QPointingDevice touchpad("Touchpad", 123, QInputDevice::DeviceType::TouchPad,
            QPointingDevice::PointerType::Finger, QInputDevice::Capability::Position | QInputDevice::Capability::PixelScroll, 2, 0);
        const auto position = item->mapToScene(QPointF(item->width() / 2, item->height() / 2));
        bool accepted = false;
        // Native Qt gestures include both deltas. An angle-free update can be
        // discarded as a compatibility duplicate of the previous event.
        for (const auto phase : {Qt::ScrollBegin, Qt::ScrollUpdate, Qt::ScrollEnd}) {
            QWheelEvent event(position, item->window()->mapToGlobal(position),
                phase == Qt::ScrollUpdate ? QPoint(x, y) : QPoint{},
                phase == Qt::ScrollUpdate ? QPoint(x * 3, y * 3) : QPoint{},
                Qt::NoButton, Qt::NoModifier, phase, false, Qt::MouseEventSynthesizedBySystem, &touchpad);
            accepted |= QCoreApplication::sendEvent(item->window(), &event);
        }
        return accepted;
    }
    WindowPixels windowPixels(QQuickWindow* window) {
        if (!window) return {};
        return {window->size(), window->grabWindow()};
    }
    QColor renderedColor(QObject* object, qreal x, qreal y) {
        return renderedColors(object, {QPointF(x, y)}).value(0);
    }
    // Sample one complete frame. QtTest's grabImage(item) can crop the
    // physical bitmap to the item's logical size on high-DPI displays.
    QList<QColor> renderedColors(QObject* object, const QList<QPointF>& positions) {
        auto* item = qobject_cast<QQuickItem*>(object);
        if (!item || !item->window()) return {};
        const auto frame = windowPixels(item->window());
        QList<QColor> colors;
        for (const auto& position : positions) {
            const auto mapped = item->mapToScene(position);
            colors.append(frame.pixel(mapped.x(), mapped.y()));
        }
        return colors;
    }
    bool portraitHasDetail(QObject* object, bool grayscale = false) {
        return portraitsHaveDetail({object}, grayscale);
    }
    QVariantMap avatarFrameDefects(const QUrl& source, const QVariantList& crops) {
        const QImage image(portraits_.filePath(source.fileName()));
        if (image.isNull() || crops.isEmpty()) return {{"valid", false}};
        int worstDetached = 0, worstBoundary = 0;
        for (const auto& crop : crops) {
            const auto rect = crop.toRectF().toRect();
            if (rect.isEmpty() || !image.rect().contains(rect)) return {{"valid", false}};
            auto frame = image.copy(rect).convertToFormat(QImage::Format_ARGB32);
            int boundary = 0;
            for (int y = 0; y < frame.height(); ++y) for (int x = 0; x < frame.width(); ++x)
                if ((x == 0 || y == 0 || x == frame.width() - 1 || y == frame.height() - 1)
                    && qAlpha(frame.pixel(x, y)) > 128) ++boundary;
            worstBoundary = std::max(worstBoundary, boundary);
            int total = 0, largest = 0;
            for (int y = 0; y < frame.height(); ++y) for (int x = 0; x < frame.width(); ++x) {
                if (qAlpha(frame.pixel(x, y)) <= 128) continue;
                QList<QPoint> pending{{x, y}};
                frame.setPixel(x, y, 0);
                int area = 0;
                while (!pending.isEmpty()) {
                    const auto point = pending.takeLast();
                    ++area;
                    for (const auto delta : {QPoint{-1, 0}, QPoint{1, 0}, QPoint{0, -1}, QPoint{0, 1}}) {
                        const auto next = point + delta;
                        if (!frame.rect().contains(next) || qAlpha(frame.pixel(next)) <= 128) continue;
                        frame.setPixel(next, 0);
                        pending.append(next);
                    }
                }
                total += area;
                largest = std::max(largest, area);
            }
            worstDetached = std::max(worstDetached, total - largest);
        }
        return {{"valid", true}, {"boundaryPixels", worstBoundary}, {"detachedPixels", worstDetached}};
    }
    bool portraitsHaveDetail(const QList<QObject*>& objects, bool grayscale = false) {
        // Initials also have strong contrast. Wait for the artwork before
        // evaluating its detail or saving a gallery of animation frames.
        for (auto* object : objects) {
            if (!object) return false;
            const auto* placeholder = object->findChild<QQuickItem*>("portraitFallback");
            if (placeholder && placeholder->isVisible()) return false;
        }
        return portraitRegionsHaveContrast(objects, grayscale);
    }
    bool portraitRegionsHaveContrast(const QList<QObject*>& objects, bool grayscale = false) {
        if (objects.isEmpty()) return false;
        QQuickWindow* window = nullptr;
        QList<QRectF> areas;
        for (auto* object : objects) {
            auto* item = qobject_cast<QQuickItem*>(object);
            if (!item || !item->window() || (window && item->window() != window)) return false;
            window = item->window();
            areas.append(item->mapRectToScene(QRectF(item->width() * 0.3, item->height() * 0.35,
                item->width() * 0.4, item->height() * 0.35)));
        }
        const auto logicalWidth = window->width();
        // Grabbing can process events and recycle a PathView delegate. Capture
        // its geometry first; the returned bitmap may have no DPR metadata.
        const auto image = window->grabWindow();
        const auto ratio = qreal(image.width()) / logicalWidth;
        const auto failure = [&](const QRect& area, int contrast) {
            const auto directory = qEnvironmentVariable("SQUAD_TEST_ARTIFACTS");
            if (!directory.isEmpty()) {
                auto name = QStringLiteral("portrait-probe-%1-%2.png")
                    .arg(QString::fromUtf8(QTest::currentTestFunction()), QString::fromUtf8(QTest::currentDataTag()));
                name.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_.-]")), QStringLiteral("_"));
                const auto path = QDir(directory).filePath(name);
                // Preserve the exact failed bitmap, not a second grab that could repaint it.
                if (!image.save(path)) qWarning() << "Portrait probe capture failed" << path;
            }
            qWarning() << "Portrait probe" << area << "image" << image.size() << "contrast" << contrast;
            return false;
        };
        for (const auto& area : areas) {
            const QRect sampledArea(QPoint(int(area.left() * ratio), int(area.top() * ratio)),
                                    QPoint(int(area.right() * ratio), int(area.bottom() * ratio)));
            if (sampledArea.isEmpty() || !image.rect().contains(sampledArea)) return failure(sampledArea, -1);
            int darkest = 255, lightest = 0;
            for (int y = int(area.top() * ratio); y < int(area.bottom() * ratio); ++y)
                for (int x = int(area.left() * ratio); x < int(area.right() * ratio); ++x) {
                    const auto pixel = image.pixelColor(x, y);
                    if (grayscale && (pixel.red() != pixel.green() || pixel.green() != pixel.blue())) return false;
                    const auto intensity = qGray(pixel.rgb());
                    darkest = std::min(darkest, intensity); lightest = std::max(lightest, intensity);
                }
            if (lightest - darkest <= 40) return failure(sampledArea, lightest - darkest);
        }
        return true;
    }
    double portraitGrayscaleMismatch(QObject* colored, QObject* grayscale) {
        auto* source = qobject_cast<QQuickItem*>(colored);
        auto* target = qobject_cast<QQuickItem*>(grayscale);
        if (!source || !target || !source->window() || source->window() != target->window()) return 1;
        const auto logicalWidth = source->window()->width();
        const auto sourcePosition = source->mapToScene(QPointF{});
        const auto targetPosition = target->mapToScene(QPointF{});
        const auto size = source->size();
        const auto image = source->window()->grabWindow();
        const auto ratio = qreal(image.width()) / logicalWidth;
        const auto left = sourcePosition * ratio;
        const auto right = targetPosition * ratio;
        int sampled = 0, mismatched = 0;
        for (int y = qCeil(4 * ratio); y < int((size.height() - 4) * ratio); ++y)
            for (int x = qCeil(4 * ratio); x < int((size.width() - 4) * ratio); ++x) {
                const auto a = image.pixelColor((left + QPointF(x, y)).toPoint());
                // Exclude neutral panel backgrounds and anti-aliased outer borders.
                if (std::max({a.red(), a.green(), a.blue()}) - std::min({a.red(), a.green(), a.blue()}) < 25) continue;
                const auto b = image.pixelColor((right + QPointF(x, y)).toPoint());
                const auto expected = qRound(0.2126 * a.red() + 0.7152 * a.green() + 0.0722 * a.blue());
                ++sampled;
                if (std::abs(b.red() - expected) > 12 || std::abs(b.green() - expected) > 12
                    || std::abs(b.blue() - expected) > 12) ++mismatched;
            }
        return sampled > 30 ? double(mismatched) / sampled : 1;
    }
    bool startRemoteHost() { return listenTestChannel(*remoteChannel_); }
    bool publishLevels(const QVariantMap& levels) { return channel_->publishLevels(levels); }
    bool publishSystem(const QString& text) { return channel_->sendSystemMessage(text); }
    bool setBotMusicState(const QString& name, const QString& state, bool active, const QString& host = {}) {
        auto* owner = channel_->ownChannel(host.isEmpty() ? channel_->ownId() : host);
        return owner && owner->setMusicState(name, state, active);
    }
    QString botId() const { return channel_ ? channel_->musicId() : QString{}; }
    // Run the real host to completion without waiting minutes for its wall clock.
    // A real five-seat match. Three players collect more points in total, but
    // the two-player team solves faster or misses less often in the first round.
    Q_INVOKABLE QVariantMap partyResult(bool drawing, bool tie) const {
        ChannelGame match(73);
        const auto host=channel_->ownId();
        const QStringList ids{host,QString(64,'b'),QString(64,'c'),QString(64,'d'),QString(64,'e')};
        if(!match.start(host,"Mira",0,500,{{"game",drawing?"draw":"word"},{"teams",2},{"capacity",ids.size()}})) return {};
        const auto id=match.view(host)["id"].toString();
        int now=0;
        auto act=[&](int i,const QString& action,QJsonObject input={}) {
            return match.act(id,match.view(ids[i])["round"].toInt(),ids[i],
                             QString("Fox %1").arg(i),action,input,++now).accepted;
        };
        auto advance=[&](int ticks) {
            for(int i=0;i<ticks;++i)
                if(!match.advanceComputer(now+=match.interval()).accepted) return false;
            return true;
        };
        for(int i=1;i<ids.size();++i) if(!act(i,"join")) return {};
        if(!act(0,"launch")) return {};
        for(int round=0;round<ids.size();++round) {
            const int author=match.view(host)["data"].toObject()["author"].toInt(-1);
            if(author<0 || author>=ids.size() || !act(author,"play",{{"op","select"},{"index",0}})) return {};
            const auto answer=match.view(ids[author])["data"].toObject()["mask"].toString();
            const QJsonObject solve{{"op","guess"},{"text",answer}};
            if(!drawing) {
                if(!tie && round==0 && !act(round,"play",{{"op","guess"},{"text","Unlikely"}})) return {};
                if(!act(round,"play",solve)) return {};
            } else {
                if(!act(author,"play",{{"op","ink"},{"points",QJsonArray{-1,5001}}})) return {};
                for(int team:{1,0}) {
                    if(!tie && round==0 && team==0 && !advance(20)) return {};
                    for(int i=team;i<ids.size();i+=2)
                        if(i!=author && !act(i,"play",solve)) return {};
                }
            }
            if(!advance(48)) return {};
        }
        return match.view(host).toVariantMap();
    }

    Q_INVOKABLE QVariantMap strategyResult(const QString& game) const {
        ChannelGame match(57);
        const auto host = channel_->ownId();
        if (!match.start(host,"Host",0,500,{{"game",game},{"capacity",12},{"teams",2}})) return {};
        const auto id = match.view(host)["id"].toString();
        const auto play = [&](QString action, QJsonObject data, int time) {
            return match.act(id,match.view(host)["round"].toInt(),host,"Host",action,data,time).accepted;
        };
        if (!play("launch",{},1)) return {};
        if (game=="storm" && !play("play",{{"op","deploy"},{"lane",1},{"kind",1}},2)) return {};
        for (int now=2; now<30*60*1000 && match.computerPending();)
            if (!match.advanceComputer(now+=match.interval()).accepted) return {};
        return match.view(host).toVariantMap();
    }

    Q_INVOKABLE QVariantMap neonConcourse(int ticks) const {
        // The west pad faces the full length of the central corridor.
        ChannelGame match(13);
        const auto host = channel_->ownId();
        if (!match.start(host,"Mira",0,500,{{"game","neon"},{"capacity",14},{"teams",14}})) return {};
        const auto id = match.view(host)["id"].toString();
        int now = 1;
        if (!match.act(id,1,host,"Mira","launch",{},now).accepted) return {};
        for (int i=0; i<ticks; ++i) {
            if (i%4==0 && !match.act(id,match.view(host)["round"].toInt(),host,"Mira","play",
                    {{"op","walk"},{"x",0},{"y",1},{"angle",0}},++now).accepted) return {};
            if (!match.advanceComputer(now+=match.interval()).accepted) return {};
        }
        return match.view(host).toVariantMap();
    }

    Q_INVOKABLE QVariantMap frontierCrossing(int seed, int ticks) const {
        ChannelGame match(seed);
        const auto host=channel_->ownId(), guest=remoteChannel_->ownId();
        if (!match.start(host,"Mira",0,500,{{"game","frontier"},{"capacity",2},{"teams",2}})) return {};
        const auto id=match.view(host)["id"].toString();
        int now=0;
        const auto act=[&](const QString& who,const QString& op,const QJsonObject& data={}) {
            return match.act(id,match.view(who)["round"].toInt(),who,who==host?"Mira":"Robin",op,data,++now).accepted;
        };
        if (!act(guest,"join") || !act(host,"launch")) return {};
        const auto data=match.view(host)["data"].toObject();
        for (const auto& who:{host,guest}) {
            const int goal=who==host ? data["monument"].toArray()[0].toInt() : data["home"].toInt();
            if (!act(who,"play",{{"op","move"},{"kind",0},{"id",0},{"cell",goal}})) return {};
        }
        for (int i=0;i<ticks;++i)
            if (!match.advanceComputer(now+=match.interval()).accepted) return {};
        return match.view(host).toVariantMap();
    }

    Q_INVOKABLE QVariantList forestBreakthrough() const {
        // Keep 300 ms of lead-in to a real runner crossing. A change to an
        // earlier wave must not invalidate an absolute recording timestamp.
        ChannelGame match(40);
        const auto host=channel_->ownId();
        if (!match.start(host,"Mira",0,500,{{"game","forest"},{"capacity",8},{"teams",4}})) return {};
        const auto id=match.view(host)["id"].toString();
        int now=1;
        if (!match.act(id,1,host,"Mira","launch",{},now).accepted) return {};
        std::array<QJsonObject,3> history;
        int next=0;
        while (match.active() && now<400000) {
            const auto view=match.view(host);
            const auto data=view["data"].toObject();
            const int w=data["width"].toInt();
            for(const auto& entry:data["mobs"].toArray()) {
                const auto mob=entry.toObject();
                if(mob["type"]==1 && mob["path"]==3 && mob["cell"]==w*w/2 && mob["part"]==0)
                    return {history[next].toVariantMap(),view.toVariantMap()};
            }
            history[next]=view;
            next=(next+1)%int(history.size());
            if (data["phase"]=="build" && data["ready"].toArray().first()==0) {
                if (!match.act(id,view["round"].toInt(),host,"Mira","play",{{"op","ready"}},++now).accepted) return {};
            } else if (!match.computerPending() || !match.advanceComputer(now+=match.interval()).accepted) return {};
        }
        return {};
    }

    Q_INVOKABLE QVariantMap trailFrame(int ticks, const QString& mode) const {
        // This seed includes a relay collision near the lower corner on a phone.
        ChannelGame match(128);
        const auto host=channel_->ownId();
        if (!match.start(host,"Host",0,500,{{"game","trail"},{"capacity",16},{"teams",16},
                                           {"duration",90},{"mode",mode}})) return {};
        const auto lobby=match.view(host);
        const auto id=lobby["id"].toString();
        if (!match.act(id,lobby["round"].toInt(),host,"Host","launch",{},1).accepted ||
            !match.act(id,match.view(host)["round"].toInt(),host,"Host","play",{{"op","steer"},{"angle",-.35}},2).accepted)
            return {};
        for (int tick=1;tick<=ticks && match.active();++tick)
            if (!match.advanceComputer(1+100*tick).accepted) return {};
        return match.view(host).toVariantMap();
    }

    QVariantList sketchRound() const {
        ChannelGame match(67);
        const auto host = channel_->ownId();
        if (!match.start(host,"Mira",0,500,{{"game","draw"},{"capacity",16},{"teams",4}})) return {};
        const auto id = match.view(host)["id"].toString();
        int now = 1;
        const auto act = [&](int seat, QString action, QJsonObject data = {}) {
            const auto player = seat ? QString::number(seat,16).repeated(64) : host;
            return match.act(id, match.view(player)["round"].toInt(), player, QString("Silver Fox %1").arg(seat),
                             action, data, now++).accepted;
        };
        for (int i=1; i<16; ++i)
            if (!act(i, "join")) return {};
        if (!act(0,"launch") || !act(0,"play",{{"op","select"},{"index",0}})) return {};
        const auto start = match.view(host);
        const auto word = start["data"].toObject()["mask"].toString();
        QVariantList snapshots{start.toVariantMap()};
        for (int i=1; i<16; ++i) {
            if (!act(i,"play",{{"op","guess"},{"text",word}})) return {};
            if (i==2 || i==15) snapshots.append(match.view(host).toVariantMap());
        }
        return snapshots;
    }

    Q_INVOKABLE QVariantList relaySnapshots() const {
        ChannelGame match(57);
        const auto host = channel_->ownId();
        if (!match.start(host,"Host",0,500,{{"game","trail"},{"capacity",9},{"teams",3},
                                            {"duration",90},{"mode","baton"}})) return {};
        const auto lobby = match.view(host);
        if (!match.act(lobby["id"].toString(),lobby["round"].toInt(),host,"Host","launch",{},1).accepted)
            return {};
        QVariantList snapshots;
        // Capture the real pickup, the first opportunity for a pass and the table.
        for (int tick=1;tick<=900 && match.active();++tick) {
            if (!match.advanceComputer(1+100*tick).accepted) return {};
            if (snapshots.size()>=2) continue;
            const auto view = match.view(host);
            const auto data = view["data"].toObject();
            if (data["token"].toArray()[2].toInt()>=0 && data["grip"].toInt()==(snapshots.isEmpty()?5:0))
                snapshots.append(view.toVariantMap());
        }
        snapshots.append(match.view(host).toVariantMap());
        return snapshots;
    }

    Q_INVOKABLE bool interruptGuestConnection() {
        // Drop the loopback transport. Both peers must recover through their normal socket handlers.
        for (auto* socket : remoteChannel_->findChildren<RoomSocket*>()) {
            if (socket->peerPort() != channel_->port() || !socket->peerAddress().isLoopback() || !socket->isEncrypted()) continue;
            socket->abort();
            return true;
        }
        return false;
    }
    Q_INVOKABLE bool startHost() { return listenTestChannel(*channel_); }
    bool waitForVoiceJoin(const QString& hostId) { return ::waitForVoiceJoin(*channel_, hostId); }
    bool joinSavedVoice(const QString& hostId) {
        return ::joinSavedVoice(*channel_, hostId);
    }
    void qmlEngineAvailable(QQmlEngine* engine) {
        engine->addImageProvider("office", new OfficeImageProvider);
        engine->addImageProvider("portraits", new PortraitImageProvider(portraits_));
        QDesktopServices::setUrlHandler("https", this, "captureOpenedUrl");
        QDesktopServices::setUrlHandler("x-apple.systempreferences", this, "captureOpenedUrl");
        QDesktopServices::setUrlHandler("app-settings", this, "captureOpenedUrl");
        QDesktopServices::setUrlHandler("ms-settings", this, "captureOpenedUrl");
        QCoreApplication::setApplicationVersion(QStringLiteral(SQUADSPEAK_VERSION));
        station_ = std::make_unique<RadioStation>();
        qputenv("QT_SSL_USE_TEMPORARY_KEYCHAIN", "1");
        engine->rootContext()->setContextProperty("fixtures", this);
        systemAppearance_.insert("reducedMotion", false);
        systemAppearance_.insert("textScale", 1.0);
        systemAppearance_.insert("arcadeTilt", QVariant::fromValue<QObject*>(nullptr));
        engine->rootContext()->setContextProperty("systemAppearance", &systemAppearance_);
        session_ = std::make_unique<VoiceSession>(folder_.filePath("session.json"));
        notifications_ = std::make_unique<DesktopNotifications>(*session_, DesktopNotifications::Platform{
            [this](bool request, DesktopNotifications::Reply reply) {
                if (request) ++notificationRequests_;
                if (request && deferNotificationPermission_) notificationReply_ = std::move(reply);
                else reply({notificationAccess_, {}});
            },
            [this] { ++notificationSettingsOpened_; return true; },
            [this](const QString& id, const QString& title, const QString& body) {
                desktopBanners_.append(QVariantMap{{"id", id}, {"title", title}, {"body", body}});
            }});
        engine->rootContext()->setContextProperty("desktopNotifications", notifications_.get());
        license_ = std::make_unique<License>(folder_.filePath("license"), QJsonObject{}, QUrl{});
        engine->rootContext()->setContextProperty("supporterLicense", license_.get());
        connect(session_.get(), &VoiceSession::preferencesChanged, engine, [this, engine] {
            if (appliedLanguage_ == session_->language()) return;
            appliedLanguage_ = session_->language();
            QCoreApplication::removeTranslator(&translation_);
            if (session_->language() != "en") {
                if (!translation_.load(":/i18n/squadspeak_" + session_->language() + ".qm")) qFatal("Translation unavailable");
                QCoreApplication::installTranslator(&translation_);
            }
            QLocale::setDefault(QLocale(appliedLanguage_ == "en" ? "en_GB" : appliedLanguage_));
            QGuiApplication::setLayoutDirection(QLocale(appliedLanguage_).textDirection());
            engine->setUiLanguage(appliedLanguage_);
            engine->retranslate();
            if (audio_) { audio_->setAppLanguage(session_->language()); audio_->devicesChanged(); }
        });
        engine->rootContext()->setContextProperty("voiceSession", session_.get());
        // Endpoints stay closed until a network UI scenario explicitly starts
        // one. No microphone or native global keyboard observer is started.
        channel_ = std::make_unique<LocalChannel>(*session_, folder_.filePath("channel.json"), TlsIdentity::create(), [this] { return now_; });
        unreadyChannel_ = std::make_unique<LocalChannel>(*session_, folder_.filePath("unready-channel.json"));
        QQmlEngine::setObjectOwnership(unreadyChannel_.get(), QQmlEngine::CppOwnership);
        engine->rootContext()->setContextProperty("unreadyChannel", unreadyChannel_.get());
        screen_ = std::make_unique<ScreenShare>(*channel_);
        engine->rootContext()->setContextProperty("screenShare", screen_.get());
        radio_ = std::make_unique<RadioPlayer>(folder_.filePath("radio.json"));
        QQmlEngine::setObjectOwnership(channel_.get(), QQmlEngine::CppOwnership);
        QQmlEngine::setObjectOwnership(radio_.get(), QQmlEngine::CppOwnership);
        if (!radio_->bind(*channel_)) throw std::runtime_error("Radio fixture could not bind channels.");
        engine->rootContext()->setContextProperty("radio", radio_.get());
        engine->rootContext()->setContextProperty("session", session_.get());
        engine->rootContext()->setContextProperty("channel", channel_.get());
        engine->rootContext()->setContextProperty("chatContent", &chatContent_);
        QImage chatImage(80, 50, QImage::Format_ARGB32);
        chatImage.fill(QColor(5, 150, 105, 128));
        if (!chatImage.save(folder_.filePath("chat.png"))) qFatal("Chat fixture could not be created");
        engine->rootContext()->setContextProperty("chatImageFile", QUrl::fromLocalFile(folder_.filePath("chat.png")));
        remoteSession_ = std::make_unique<VoiceSession>(folder_.filePath("remote-session.json"));
        remoteSession_->setUserName("Mira");
        remoteSession_->setAvatar("courier");
        remoteChannel_ = std::make_unique<LocalChannel>(*remoteSession_, folder_.filePath("remote-channel.json"), TlsIdentity::create(), [this] { return now_; });
        QQmlEngine::setObjectOwnership(remoteChannel_.get(), QQmlEngine::CppOwnership);
        engine->rootContext()->setContextProperty("remoteChannel", remoteChannel_.get());
        engine->rootContext()->setContextProperty("remoteSession", remoteSession_.get());
        pttKey_ = std::make_unique<PushToTalkKey>(*session_, false);
        engine->rootContext()->setContextProperty("pttKey", pttKey_.get());
        // Use the real settings API without starting capture, playback or
        // connecting it to the test channels.
        audio_ = std::make_unique<AudioModel>(folder_.filePath("audio.ini"));
        connect(session_.get(), &VoiceSession::presenceChanged, audio_.get(), [this] {
            audio_->setDeafened(session_->deafened());
        });
        const auto testInput = qEnvironmentVariable("SQUADSPEAK_TEST_INPUT_DEVICE");
        if (!testInput.isEmpty() && !audio_->selectInput(testInput))
            qFatal("The requested virtual test input is unavailable.");
        const auto testOutput = qEnvironmentVariable("SQUADSPEAK_TEST_OUTPUT_DEVICE");
        if (!testOutput.isEmpty() && !audio_->selectOutput(testOutput))
            qFatal("The requested virtual test output is unavailable.");
        audio_->setAppLanguage(session_->language());
        const auto expectedInput = qgetenv("SQUADSPEAK_TEST_INPUT");
        if ((expectedInput == "present" && !audio_->inputAvailable())
                || (expectedInput == "absent" && audio_->inputAvailable()))
            qFatal("The test input device does not match SQUADSPEAK_TEST_INPUT.");
        engine->rootContext()->setContextProperty("audio", audio_.get());
        engine->rootContext()->setContextProperty("deviceAudioTests", audio_->deviceAudioEnabled);
        engine->rootContext()->setContextProperty("nativeCaptureAcceptance",
            qEnvironmentVariable("SQUADSPEAK_TEST_INPUT") == "present");
        squad::AudioProcessor processor(48000, {0, 0, 300});
        squad::VoiceMixer preview;
        preview.setNoiseSuppression(0.5);
        for (int offset = 0; offset < 24000; offset += 960) {
            std::array<float, 960> samples{};
            for (size_t i = 0; i < samples.size(); ++i) {
                const auto phase = 2 * std::numbers::pi * 220 * (offset + i) / 48000;
                samples[i] = float(0.1 * std::sin(phase) + 0.25 * std::sin(2 * phase) + 0.08 * std::sin(3 * phase));
            }
            (void)preview.encode(samples, 48000, false,
                [&](std::span<float> frame) { for (auto& sample : frame) sample = processor.filter(sample); },
                [&](std::span<const float> raw, std::span<const float> filtered) {
                    for (size_t i = 0; i < raw.size(); ++i)
                        processor.observeInput(raw[i]).observeOutput(filtered[i]);
                });
        }
        const auto levels = processor.levels();
        QVariantList raw, filtered;
        for (const auto db : levels.inputSpectrum) raw.push_back(db);
        for (const auto db : levels.outputSpectrum) filtered.push_back(db);
        engine->rootContext()->setContextProperty("referenceTone", QVariantMap{
            {"running", true}, {"spectrumReady", levels.spectrumReady},
            {"inputDb", levels.inputDb}, {"outputDb", levels.outputDb},
            {"maximumFrequency", processor.maximumFrequency()},
            {"filterResponse", [&] { QVariantList values; for (const auto db : processor.filterResponse()) values.push_back(db); return values; }()},
            {"strongestHz", levels.strongestHz}, {"fundamentalHz", levels.fundamentalHz},
            {"inputSpectrum", raw}, {"outputSpectrum", filtered}});
        auto imageDirectory = qEnvironmentVariable("SQUAD_TEST_ARTIFACTS");
#ifdef Q_OS_ANDROID
        if (imageDirectory.isEmpty()) imageDirectory = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/artifacts";
#endif
        if (!imageDirectory.isEmpty()) QDir().mkpath(imageDirectory);
        engine->rootContext()->setContextProperty("imageDirectory", imageDirectory);
        engine->rootContext()->setContextProperty("officeOnline", qEnvironmentVariableIsSet("SQUAD_TEST_OFFICE_ONLINE"));
        engine->rootContext()->setContextProperty("providerShowcase", QVariantMap{
            {"teamspeak", qEnvironmentVariable("SQUAD_SHOWCASE_TEAMSPEAK_ENDPOINT")},
            {"teamspeakPassword", qEnvironmentVariable("SQUAD_SHOWCASE_TEAMSPEAK_PASSWORD")},
            {"mumble", qEnvironmentVariable("SQUAD_SHOWCASE_MUMBLE_ENDPOINT")},
            {"mumblePassword", qEnvironmentVariable("SQUAD_SHOWCASE_MUMBLE_PASSWORD")}});
        engine->rootContext()->setContextProperty("nativeTranslationExpected",
#if defined(Q_OS_IOS) && TARGET_OS_SIMULATOR
            false);
#else
            LocalLanguage::supported() && QGuiApplication::platformName() != "offscreen"
                && QOperatingSystemVersion::current().majorVersion() >= 26);
#endif
    }
signals:
    void feedbackStopped();
    void externalUrlOpened(const QString& url);
};

int main(int argc, char** argv) {
    QTEST_SET_MAIN_SOURCE_PATH
    QQuickStyle::setStyle("Basic");
    QGuiApplication app(argc, argv);
#ifdef Q_OS_IOS
    connectIosAccessibility();
#endif
    previousMessageHandler = qInstallMessageHandler(failOnQuickTestStartupWarning);
    // Audio and network fixtures must be destroyed before Qt's application services.
    AudioFixtures setup;
    const int result = quick_test_main_with_setup(argc, argv, "audio_controls", nullptr, &setup);
    // Qt Quick defers Canvas texture disposal beyond the lifetime of the engine.
    QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
    return result;
}
#include "controls_tests.moc"
