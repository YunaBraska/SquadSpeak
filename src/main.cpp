#include "audio_model.hpp"
#include "app_feedback.hpp"
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
#include "arcade_tilt.hpp"
#endif
#include "native_notifications.hpp"
#include "tray_menu.hpp"
#include "voice_session.hpp"
#include "local_channel.hpp"
#include "office_image.hpp"
#include "portrait_image.hpp"
#include "chat_content.hpp"
#include "ptt_key.hpp"
#include "radio_player.hpp"
#include "headless.hpp"
#include "server_runtime.hpp"
#include "license.hpp"
#include "screen_share.hpp"
#ifdef SQUADSPEAK_UPDATES
#include "app_updates.hpp"
#endif
#if defined(Q_OS_MACOS) || defined(Q_OS_IOS) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
#include "system_appearance.hpp"
#endif

#include <QAccessibilityHints>
#include <QApplication>
#include <QCommandLineParser>
#include <QFileOpenEvent>
#include <QDesktopServices>
#include <QPointer>
#include <utility>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#if !defined(Q_OS_IOS) && !defined(Q_OS_ANDROID)
#include "desktop_window_state.hpp"
#include <QMenu>
#include <QSystemTrayIcon>
#endif
#ifdef Q_OS_IOS
#include <QImageReader>
#endif
#include <QPainter>
#include <QPainterPath>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlPropertyMap>
#include <QScopeGuard>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStyleHints>
#include <QTranslator>
#include <QLocale>

#include <cstdio>
#ifdef Q_OS_MACOS
#include <QKeySequence>
#include <QMenuBar>
#import <AppKit/AppKit.h>
#endif

// Finder and mobile platforms may deliver an invitation before QML is loaded.
// Never connect from a URL handler. The existing Add room sheet confirms it.
class RoomLinks final : public QObject {
    Q_OBJECT
public:
    explicit RoomLinks(QApplication& app) {
        app.installEventFilter(this);
        QDesktopServices::setUrlHandler("squadspeak",this,"open");
    }
    ~RoomLinks() override { QDesktopServices::unsetUrlHandler("squadspeak"); }
    void attach(QQuickWindow* window) {
        target_=window;
        if (!pending_.isEmpty()) open(std::exchange(pending_,{}));
    }
    bool eventFilter(QObject*,QEvent* event) override {
        if (event->type()!=QEvent::FileOpen) return false;
        const auto url=static_cast<QFileOpenEvent*>(event)->url();
        if (url.scheme()!="squadspeak") return false;
        open(url);return true;
    }
public slots:
    void open(const QUrl& url) {
        const auto link=url.toString(QUrl::FullyEncoded);
        if (link.size()>600 || !(link.startsWith("squadspeak://join/#sq:") ||
            link.startsWith("https://yunabraska.github.io/SquadSpeak/join/#sq:"))) return;
        if (!target_) { pending_=url;return; }
        target_->show();target_->raise();target_->requestActivate();
        QMetaObject::invokeMethod(target_,"openInvitation",Q_ARG(QVariant,link));
    }
private:
    QUrl pending_;
    QPointer<QQuickWindow> target_;
};

#include "main.moc"

int main(int argc, char** argv) {
#ifdef Q_OS_ANDROID
    qputenv("QT_ANDROID_NO_FULLSCREEN_KEYBOARD", "1");
#endif
#ifdef Q_OS_MACOS
    // SecureTransport needs a temporary import for TLS. Durable device secrets
    // remain owned by QtKeychain; handshake imports do not enter the login keychain.
    qputenv("QT_SSL_USE_TEMPORARY_KEYCHAIN", "1");
#endif
    for (int i = 1; i < argc; ++i)
        if (QString::fromLocal8Bit(argv[i]) == "--headless") return Headless::run(argc, argv);
    QApplication app(argc, argv);
    RoomLinks roomLinks(app);
#ifdef Q_OS_IOS
    QImageReader::setAllocationLimit(128);
#endif
    app.setApplicationName("SquadSpeak");
    app.setOrganizationName("SquadSpeak");
    app.setApplicationVersion(QStringLiteral(SQUADSPEAK_VERSION));
#ifndef Q_OS_MACOS
    app.setWindowIcon(QIcon(":/qt/qml/SquadSpeak/ui/icons/app.png"));
#endif
    app.setDesktopFileName("app.squadspeak");
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle("Basic");
    const auto addOptions = [](QCommandLineParser& parser) {
        parser.setApplicationDescription("SquadSpeak - " + QCoreApplication::translate("Tray", "Rooms"));
        parser.addHelpOption();
        parser.addVersionOption();
        parser.addOption({"headless", QCoreApplication::translate("Headless", "Run without GUI, microphone capture, or local audio output.") + " (--headless --help)"});
        parser.addOption({"settings", QCoreApplication::translate("Desktop", "Open settings at startup.")});
        parser.addOption({"settings-file", QCoreApplication::translate("Desktop", "Alternative file for audio profiles."), "path"});
        parser.addOption({"identity-file", QCoreApplication::translate("Headless", "Optional private identity file instead of the OS credential store (Linux/macOS). Parent directory must exist and belong to this account."), "path"});
        parser.addOption({"smoke-test", QCoreApplication::translate("Desktop", "Load the interface without microphone capture and exit after one second.")});
        parser.addOption({"screenshot", QCoreApplication::translate("Desktop", "Save an image of the app window during the UI test."), "path"});
    };
    QCommandLineParser bootstrap;
    addOptions(bootstrap);
    const bool parsed = bootstrap.parse(app.arguments());
    auto settingsFile = bootstrap.value("settings-file");
    if (settingsFile.isEmpty()) settingsFile = qEnvironmentVariable("SQUADSPEAK_SETTINGS_FILE");
    ServerProfile profile(settingsFile);
    settingsFile = profile.clientPath();

    // Take the profile lock before reading preferences for a normal start.
    // Informational CLI calls do not create a directory or acquire that lock.
    const bool profileRequired = parsed && !bootstrap.isSet("help")
        && !bootstrap.isSet("help-all") && !bootstrap.isSet("version");
    const bool locked = profileRequired && profile.acquire();
    QTranslator translation, baseTranslation, controlsTranslation;
    try {
        VoiceSession session(settingsFile + ".session.json");
        DesktopNotifications notifications(session, NativeNotifications::platform());
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, &notifications, [&](Qt::ApplicationState state) {
            if (state == Qt::ApplicationActive && !bootstrap.isSet("smoke-test")) notifications.refresh();
        });
        QString appliedLanguage;
        const auto applyLanguage = [&] {
            if (appliedLanguage == session.language()) return false;
            for (auto* catalog : {&translation, &baseTranslation, &controlsTranslation}) app.removeTranslator(catalog);
            appliedLanguage = session.language();
            if (appliedLanguage != "en") {
                for (const auto& entry : {std::pair{&translation, "squadspeak"}, std::pair{&baseTranslation, "qtbase"}, std::pair{&controlsTranslation, "qtdeclarative"}}) {
                    const auto path = ":/i18n/" + QString::fromLatin1(entry.second) + "_" + appliedLanguage + ".qm";
                    if (entry.first != &translation && !QFile::exists(path)) continue;
                    if (!entry.first->load(path))
                        throw std::runtime_error(qUtf8Printable(QCoreApplication::translate("Headless", "Could not load language: %1").arg(path)));
                    app.installTranslator(entry.first);
                }
            }
            QLocale::setDefault(QLocale(appliedLanguage == "en" ? "en_GB" : appliedLanguage));
            app.setLayoutDirection(QLocale(appliedLanguage).textDirection());
            return true;
        };
        applyLanguage();
        QCommandLineParser arguments;
        addOptions(arguments);
        arguments.process(app);
        if (!locked) {
            qCritical("%s", qUtf8Printable(profile.diagnostic()));
            return 1;
        }
        const auto identityPath = arguments.isSet("identity-file") ? arguments.value("identity-file")
            : qEnvironmentVariable("SQUADSPEAK_IDENTITY_FILE");
        if ((arguments.isSet("identity-file") || qEnvironmentVariableIsSet("SQUADSPEAK_IDENTITY_FILE")) && identityPath.isEmpty()) {
            qCritical("%s", qUtf8Printable(QCoreApplication::translate("Headless", "identityFile must be a non-empty path.")));
            return 2;
        }
        QElapsedTimer startup;
        startup.start();
        const auto startupPhase = [&](const char* phase) {
            if (arguments.isSet("smoke-test")) qInfo("UI smoke: %s (%lld ms)", phase, startup.elapsed());
        };
        startupPhase("initializing audio");
        AudioModel audio(settingsFile);
        audio.setAppLanguage(session.language());
        startupPhase("initializing server");
        ServerRuntime server(session, profile, identityPath, false);
        auto& license = server.license;
        auto& channel = server.channel;
        auto& radio = server.radio;
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, &license, [&](Qt::ApplicationState state) {
            if (state == Qt::ApplicationActive && !arguments.isSet("smoke-test")) license.refreshIfDue();
        });
        const auto applyAppearance = [&session] {
            QGuiApplication::styleHints()->setColorScheme(session.theme() == "dark" ? Qt::ColorScheme::Dark
                : session.theme() == "light" ? Qt::ColorScheme::Light : Qt::ColorScheme::Unknown);
        };
        QObject::connect(&session, &VoiceSession::preferencesChanged, &app, applyAppearance);
        applyAppearance();
        startupPhase("initializing screen capture");
        ScreenShare screenShare(channel);
        ChatContent chatContent;
        // Channel/radio accessors lend these objects to QML; C++ owns their lifetime.
        QQmlEngine::setObjectOwnership(&channel, QQmlEngine::CppOwnership);
        QQmlEngine::setObjectOwnership(&radio, QQmlEngine::CppOwnership);
        // Persist the first suggested name only after startup settings validate.
        if (!session.setUserName(session.userName())) throw std::runtime_error(qUtf8Printable(session.error()));
        startupPhase("initializing shortcuts and updates");
        PushToTalkKey pttKey(session, !arguments.isSet("smoke-test"));
#ifdef SQUADSPEAK_UPDATES
        AppUpdates updates(!arguments.isSet("smoke-test"));
#endif
        QQmlPropertyMap systemAppearance;
#if defined(Q_OS_MACOS) || defined(Q_OS_IOS) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
        observeSystemAppearance(systemAppearance, !arguments.isSet("smoke-test"));
#else
        // Qt relays the Windows animation setting and Android animator scale.
        // A smoke run always uses the same scene.
        const auto* hints = QGuiApplication::styleHints()->accessibility();
        const bool followMotion = !arguments.isSet("smoke-test");
        const auto applyMotion = [&systemAppearance, followMotion](Qt::MotionPreference preference) {
            systemAppearance.insert("reducedMotion", followMotion && preference == Qt::MotionPreference::ReducedMotion);
        };
        applyMotion(hints->motionPreference());
        QObject::connect(hints, &QAccessibilityHints::motionPreferenceChanged, &systemAppearance, applyMotion);
        systemAppearance.insert("textScale", 1.0);
#endif
        // Canvas contexts defer texture disposal when their engine is destroyed,
        // after the main event loop has already stopped.
        const auto disposeTextures = qScopeGuard([] {
            QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
        });
        QQmlApplicationEngine engine;
        engine.addImageProvider("office", new OfficeImageProvider);
        engine.addImageProvider("portraits",
            new PortraitImageProvider(QDir(QStringLiteral(":/qt/qml/SquadSpeak/ui/avatars"))));
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
        installArcadeTilt(systemAppearance);
#endif
        engine.rootContext()->setContextProperty("systemAppearance", &systemAppearance);
        engine.setUiLanguage(session.language());
        QObject::connect(&session, &VoiceSession::preferencesChanged, &engine, [&] {
            if (applyLanguage()) {
                engine.setUiLanguage(session.language());
                audio.setAppLanguage(session.language());
                audio.devicesChanged();
                engine.retranslate();
            }
        });
        engine.rootContext()->setContextProperty("screenShare", &screenShare);
        engine.rootContext()->setContextProperty("radio", &radio);
        engine.rootContext()->setContextProperty("supporterLicense", &license);
#ifdef SQUADSPEAK_UPDATES
        engine.rootContext()->setContextProperty("appUpdates", &updates);
#endif
        engine.rootContext()->setContextProperty("audio", &audio);
        engine.rootContext()->setContextProperty("session", &session);
        engine.rootContext()->setContextProperty("desktopNotifications", &notifications);
        engine.rootContext()->setContextProperty("channel", &channel);
        engine.rootContext()->setContextProperty("chatContent", &chatContent);
        engine.rootContext()->setContextProperty("pttKey", &pttKey);
        startupPhase("loading interface");
        engine.loadFromModule("SquadSpeak", "Channels");
        startupPhase("interface loaded");
        if (engine.rootObjects().size() != 1) return 1;
        auto* channels = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
        if (!channels) return 1;
#if !defined(Q_OS_IOS) && !defined(Q_OS_ANDROID)
        DesktopWindowState windowState(*channels, settingsFile);
        QObject::connect(&app, &QCoreApplication::aboutToQuit, &windowState, [&] {
            if (!windowState.save()) qWarning("Could not save the desktop window size");
        });
#endif
        if (license.configured() && !arguments.isSet("smoke-test")) license.refresh();
        if (!arguments.isSet("smoke-test") && !QObject::connect(channels, SIGNAL(previewRequested(bool)),
                &audio, SLOT(setPreviewActive(bool)))) return 1;
        QObject::connect(&audio, &AudioModel::runningChanged, &session, [&session, &audio] {
            session.setAudioTestActive(audio.testActive());
        });
        const auto updateReadiness = [&] { session.setAudioReadiness(audio.inputReady(), audio.outputReady()); };
        QObject::connect(&audio, &AudioModel::readinessChanged, &session, updateReadiness);
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, &session, updateReadiness);
        updateReadiness();
        const auto updateVoice = [&audio, &channel, &session] {
            audio.setVoiceState(channel.joined() || !channel.audioSources().isEmpty(),
                channel.needsVoiceCapture(), session.pushToTalk(), channel.audioPacketLimit());
            audio.setDeafened(session.deafened());
        };
        QObject::connect(&channel, &LocalChannel::stateChanged, &audio, updateVoice);
        QObject::connect(&session, &VoiceSession::presenceChanged, &audio, updateVoice);
        QObject::connect(&channel, &LocalChannel::participantsChanged, &audio, [&audio, &channel, updateVoice] {
            updateVoice(); audio.setParticipants(channel.audioSources(), channel.joinedHostId());
        });
        // The local station can play independently of a busy window. While
        // sharing a screen the channel still decides which source takes priority.
        const auto updateMonitor = [&] {
            audio.monitorRadio(radio, channel.listeningAtHome() && !channel.screenSharing()
                ? channel.musicId() : QString{});
        };
        QObject::connect(&channel, &LocalChannel::participantsChanged, &audio, updateMonitor);
        QObject::connect(&channel, &LocalChannel::stateChanged, &audio, updateMonitor);
        QObject::connect(&channel, &LocalChannel::screenChanged, &audio, updateMonitor);
        updateMonitor();
        QObject::connect(&channel, &LocalChannel::audioReceived, &audio, &AudioModel::receiveAudio);
        QObject::connect(&channel, &LocalChannel::contactsObserved, &audio, &AudioModel::observeContacts);
        QObject::connect(&audio, &AudioModel::audioPacket, &channel, &LocalChannel::sendAudio);
        QObject::connect(&audio, &AudioModel::activityChanged, &channel, [&] {
            if (!audio.voiceSending()) channel.sendAudio({});
        });
        AppFeedback feedback(audio, session, channel);
        QObject::connect(&feedback, &AppFeedback::quitRequested, channels, [channels] {
            QMetaObject::invokeMethod(channels, "confirmQuit");
        });
        QObject::connect(channels, SIGNAL(quitConfirmed()), &feedback, SLOT(shutdown()));
        QObject::connect(&feedback, &AppFeedback::notificationRequested, &notifications, &DesktopNotifications::post);
        if (!arguments.isSet("smoke-test")) notifications.refresh();
        QObject::connect(&audio, &AudioModel::activityChanged, &channel, [&] {
            auto levels = audio.playbackLevels(); levels.insert(channel.ownId(), audio.transmitLevel());
            channel.publishLevels(levels);
        });
        updateVoice();
        const auto showChannels = [channels] {
            channels->show();
            channels->raise();
            channels->requestActivate();
        };
        const auto showSettings = [channels, showChannels] {
            showChannels();
            QMetaObject::invokeMethod(channels, "openSettings", Q_ARG(QVariant, 0));
        };
#ifdef Q_OS_MACOS
        const auto applyDock = [&session] {
            const auto policy = session.showInDock() ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory;
            if (NSApp.activationPolicy != policy && ![NSApp setActivationPolicy:policy])
                qWarning("Could not change the application activation policy");
        };
        applyDock();
        QObject::connect(&session, &VoiceSession::preferencesChanged, &app, applyDock);
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, channels, [&, showChannels](Qt::ApplicationState state) {
            if (state == Qt::ApplicationActive && session.showInDock() && !channels->isVisible()) showChannels();
        });
        if (session.showInDock() && !arguments.isSet("smoke-test")) showChannels();
#endif

#if !defined(Q_OS_IOS) && !defined(Q_OS_ANDROID)
        const auto speechIcon = [&app](bool active) {
            QPixmap mark(64, 64);
            mark.fill(Qt::transparent);
            {
                QPainter painter(&mark);
                painter.setRenderHint(QPainter::Antialiasing);
                painter.scale(64.0 / 18, 64.0 / 18);
                const auto color = app.palette().color(QPalette::WindowText);
                painter.setPen(QPen(color, 1.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
                painter.setBrush(active ? QBrush(color) : QBrush(Qt::NoBrush));
                QPainterPath bubble;
                bubble.moveTo(5, 3); bubble.lineTo(13, 3); bubble.quadTo(16, 3, 16, 6);
                bubble.lineTo(16, 10); bubble.quadTo(16, 13, 13, 13);
                bubble.lineTo(8, 13); bubble.lineTo(4, 16); bubble.lineTo(4, 12.8);
                bubble.quadTo(2, 12, 2, 10); bubble.lineTo(2, 6); bubble.quadTo(2, 3, 5, 3);
                bubble.closeSubpath();
                painter.drawPath(bubble);
            }
            QIcon icon(mark);
#ifdef Q_OS_MACOS
            icon.setIsMask(true);
#endif
            return icon;
        };
        const auto idleIcon = speechIcon(false), speakingIcon = speechIcon(true);
        TrayMenu menu;
        addTrayQuickActions(menu, session, channel, radio, [channels] {
            QMetaObject::invokeMethod(channels, "leaveHost");
        }, [channels, showChannels](const QString& id) {
            showChannels();
            QMetaObject::invokeMethod(channels, "joinHost", Q_ARG(QVariant, id));
        }, [channels, showChannels](const QString& id) {
            showChannels();
            QMetaObject::invokeMethod(channels, "showStations", Q_ARG(QVariant, id));
        });
        menu.addSeparator();
        auto* settingsAction = menu.addAction(QCoreApplication::translate("Tray", "Settings"), &app, showSettings);
        menu.addSeparator();
        auto* quitAction = menu.addAction(QCoreApplication::translate("Tray", "Quit"), &app, &QCoreApplication::quit);
        quitAction->setProperty("destructive", true);
#ifdef Q_OS_MACOS
        // A parentless menu bar supplies the native app menu to Qt Quick windows.
        QMenuBar applicationMenuBar;
        auto* applicationMenu = applicationMenuBar.addMenu(app.applicationName());
        auto* aboutAction = applicationMenu->addAction(QCoreApplication::translate("Channels", "About"), channels,
            [channels, showChannels] {
                showChannels();
                QMetaObject::invokeMethod(channels, "openSettings", Q_ARG(QVariant, 3));
            });
        aboutAction->setMenuRole(QAction::AboutRole);
        settingsAction->setMenuRole(QAction::PreferencesRole);
        settingsAction->setShortcut(QKeySequence::Preferences);
        settingsAction->setShortcutContext(Qt::ApplicationShortcut);
        quitAction->setMenuRole(QAction::QuitRole);
        applicationMenu->addAction(settingsAction);
        applicationMenu->addSeparator();
        applicationMenu->addAction(quitAction);
        const auto updateLocalMenu = [&channel, settingsAction, aboutAction] {
            settingsAction->setEnabled(!channel.remoteMode());
            aboutAction->setEnabled(!channel.remoteMode());
        };
        QObject::connect(&channel, &LocalChannel::remoteChanged, &applicationMenuBar, updateLocalMenu);
        updateLocalMenu();
        QObject::connect(&session, &VoiceSession::preferencesChanged, &applicationMenuBar, [aboutAction] {
            aboutAction->setText(QCoreApplication::translate("Channels", "About"));
        });
#endif
        QObject::connect(&session, &VoiceSession::preferencesChanged, &menu, [&] {
            settingsAction->setText(QCoreApplication::translate("Tray", "Settings"));
            quitAction->setText(QCoreApplication::translate("Tray", "Quit"));
        });
        QSystemTrayIcon tray(idleIcon, &app);
        bool speaking = false;
        QObject::connect(&audio, &AudioModel::activityChanged, &tray, [&] {
            const bool active = audio.transmitLevel() > 0.001;
            if (active == speaking) return;
            speaking = active;
            tray.setIcon(active ? speakingIcon : idleIcon);
            tray.setToolTip(active ? QCoreApplication::translate("Tray", "SquadSpeak - speaking") : "SquadSpeak");
        });
        tray.setToolTip("SquadSpeak");
#ifndef Q_OS_MACOS
        tray.setContextMenu(&menu);
#endif
        QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](QSystemTrayIcon::ActivationReason reason) {
            // Qt 6.9 queries clickCount on a non-mouse AppKit event when a
            // status-item menu opens on macOS 27. Keep activation on the button;
            // the separate context menu does not install that tracking observer.
            if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::DoubleClick) showChannels();
#ifdef Q_OS_MACOS
            else if (reason == QSystemTrayIcon::Context) menu.popup(QCursor::pos());
#endif
        });
        if (QSystemTrayIcon::isSystemTrayAvailable()) tray.show();
        else if (!arguments.isSet("smoke-test")) {
            qWarning("%s", qUtf8Printable(QCoreApplication::translate("Desktop", "The system tray is unavailable; SquadSpeak remains accessible as a window.")));
            app.setQuitOnLastWindowClosed(true);
            showChannels();
        }
#else
        channels->showMaximized();
#endif
        if (!arguments.isSet("smoke-test") && arguments.isSet("settings")) showSettings();
        if (!arguments.isSet("smoke-test")) {
            app.installEventFilter(&feedback);
            QObject::connect(&feedback, &AppFeedback::shutdownReady, &app, &QCoreApplication::quit, Qt::QueuedConnection);
            feedback.start();
            channel.initialize();
            roomLinks.attach(channels);
            const auto links=arguments.positionalArguments();
            if (links.size()==1) roomLinks.open(QUrl(links.first(),QUrl::StrictMode));
        }
        if (arguments.isSet("smoke-test")) {
            qInfo("UI smoke: checking profile and settings");
#ifdef Q_OS_MACOS
            if (![[NSImage imageNamed:@"AppIcon"] isValid]
                    || (QGuiApplication::platformName() == "cocoa" && !NSApp.applicationIconImage.isValid)) return 1;
#else
            if (app.windowIcon().isNull() || app.windowIcon().pixmap(32, 32).isNull()) return 1;
#endif
            // Exercise settings persistence while the application instance lock
            // is held, even on test hosts without an audio input device.
            if (!audio.selectInput("")) return 1;
            showChannels();
            if (!session.available()) return 1;
#ifdef Q_OS_MACOS
            qInfo("UI smoke: checking native Settings and About actions");
            auto* settingsDialog = channels->findChild<QObject*>("settingsDialog");
            settingsAction->trigger();
            if ((QGuiApplication::platformName() == "cocoa" && !applicationMenuBar.isNativeMenuBar())
                    || settingsAction->shortcut() != QKeySequence(QKeySequence::Preferences)
                    || !settingsDialog || !settingsDialog->property("visible").toBool()
                    || channels->property("settingsPage").toInt() != 0 || !session.available()) {
                qCritical("UI smoke: native Settings must open the profile settings (platform=%s native=%d shortcut=%d dialog=%d visible=%d page=%d voice=%d)",
                    qPrintable(QGuiApplication::platformName()), applicationMenuBar.isNativeMenuBar(),
                    settingsAction->shortcut() == QKeySequence(QKeySequence::Preferences), bool(settingsDialog),
                    settingsDialog && settingsDialog->property("visible").toBool(),
                    channels->property("settingsPage").toInt(), session.available());
                return 1;
            }
            aboutAction->trigger();
            if (!settingsDialog->property("visible").toBool() || channels->property("settingsPage").toInt() != 3
                    || !session.available()) {
                qCritical("UI smoke: native About must open the About settings");
                return 1;
            }
#endif
            if (!QMetaObject::invokeMethod(channels, "openSettings", Q_ARG(QVariant, 1)) || !session.available()) {
                qCritical("UI smoke: audio settings must preserve voice availability");
                return 1;
            }
            QTimer::singleShot(1000, &app, [&app, &arguments, &session, channels] {
                qInfo("UI smoke: capturing settings");
                const auto output = arguments.value("screenshot");
                if (!output.isEmpty()) {
                    const auto directory = QFileInfo(output).absolutePath();
                    if (!QDir().mkpath(directory) || !channels->grabWindow().save(output)) {
                        qCritical("%s", qUtf8Printable(QCoreApplication::translate("Desktop", "The window image could not be saved.")));
                        app.exit(1);
                        return;
                    }
                }
                QMetaObject::invokeMethod(channels, "closeSettings");
                if (!session.available()) { app.exit(1); return; }
                QTimer::singleShot(100, &app, [&app, channels, output] {
                    qInfo("UI smoke: capturing channels");
                    if (!output.isEmpty() && !channels->grabWindow().save(QFileInfo(output).absolutePath() + "/channels.png")) { app.exit(1); return; }
                    qInfo("UI smoke: complete");
                    app.quit();
                });
            });
        }
        QObject::connect(&app, &QCoreApplication::aboutToQuit, &audio, [&] {
            for (auto* window : QGuiApplication::allWindows()) {
                if (auto* quick = qobject_cast<QQuickWindow*>(window)) {
                    quick->close();
                    quick->releaseResources();
                }
            }
            channel.leave(); audio.stop();
            // Drain render-thread notifications while their QML targets still
            // exist. After aboutToQuit, Qt only processes deferred deletions.
            QCoreApplication::sendPostedEvents(nullptr, QEvent::MetaCall);
            channels->deleteLater();
        });
        return app.exec();
    } catch (const std::exception& error) {
        QFile stderrFile;
        if (stderrFile.open(stderr, QIODevice::WriteOnly)) {
            stderrFile.write((QStringLiteral("SquadSpeak: ")
                + QString::fromUtf8(error.what()) + QLatin1Char('\n')).toUtf8());
            stderrFile.flush();
        }
        return 1;
    }
}
