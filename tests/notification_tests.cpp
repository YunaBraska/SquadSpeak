#include "desktop_notifications.hpp"
#include <QTemporaryDir>
#include <QtTest>
#include <memory>

class NotificationTests final : public QObject {
    Q_OBJECT
    using N = DesktopNotifications;
    struct System {
        QList<bool> requests;
        QList<N::Reply> callbacks;
        QList<QStringList> banners;
        int settings = 0;
        bool settingsAvailable = true;
        N::Platform platform() {
            return {[this](bool request, N::Reply reply) { requests.append(request); callbacks.append(std::move(reply)); },
                    [this] { ++settings; return settingsAvailable; },
                    [this](const QString& id, const QString& title, const QString& body) { banners.append({id, title, body}); }};
        }
        void answer(N::Permission permission, const QString& error = {}) { callbacks.takeFirst()({permission, error}); }
    };
private slots:
    void permissionIsRequestedOnlyAfterExplicitEnableAndSurvivesRestart() {
        QTemporaryDir directory;
        const auto path = directory.filePath("session.json");
        System system;
        {
            VoiceSession session(path);
            N notifications(session, system.platform());
            QVERIFY(!notifications.enabled()); QVERIFY(!session.desktopNotifications());
            notifications.refresh(); QCOMPARE(system.requests, QList<bool>{false});
            system.answer(N::Permission::NotDetermined);
            QVERIFY(notifications.setEnabled(true)); QVERIFY(notifications.busy());
            QVERIFY(!notifications.enabled()); QCOMPARE(system.requests, (QList<bool>{false, true}));
            QVERIFY(!notifications.setEnabled(true)); QCOMPARE(system.requests.size(), 2);
            system.answer(N::Permission::Authorized);
            QVERIFY(notifications.enabled()); QVERIFY(!notifications.busy());
        }
        VoiceSession restored(path);
        N notifications(restored, system.platform());
        QVERIFY(restored.desktopNotifications()); QVERIFY(!notifications.enabled());
        notifications.refresh(); QVERIFY(!system.requests.last());
        system.answer(N::Permission::Authorized); QVERIFY(notifications.enabled());
        QVERIFY(notifications.setEnabled(false)); QVERIFY(!notifications.enabled());
        VoiceSession disabled(path); QVERIFY(!disabled.desktopNotifications());
    }

    void denialOpensSettingsOnlyOnExplicitActionAndReturnRechecksPermission() {
        VoiceSession session;
        System system;
        N notifications(session, system.platform());
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Denied);
        QVERIFY(!notifications.enabled()); QCOMPARE(system.settings, 1);
        QVERIFY(!notifications.error().isEmpty());
        notifications.refresh(); system.answer(N::Permission::Denied);
        QCOMPARE(system.settings, 1); QVERIFY(!notifications.enabled());
        notifications.refresh(); system.answer(N::Permission::Authorized);
        QVERIFY(notifications.enabled()); QVERIFY(notifications.error().isEmpty());
        notifications.refresh(); system.answer(N::Permission::Denied);
        QVERIFY(!notifications.enabled()); QCOMPARE(system.settings, 1);
    }

    void deniedPreferenceSurvivesRestartWithoutReopeningSettings() {
        QTemporaryDir directory;
        const auto path = directory.filePath("session.json");
        System system;
        {
            VoiceSession session(path);
            N notifications(session, system.platform());
            QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Denied);
            QVERIFY(!notifications.enabled()); QCOMPARE(system.settings, 1);
        }
        VoiceSession session(path);
        N notifications(session, system.platform());
        QVERIFY(!notifications.enabled()); notifications.refresh();
        QVERIFY(!system.requests.last()); system.answer(N::Permission::Denied);
        QVERIFY(!notifications.enabled()); QCOMPARE(system.settings, 1);
        notifications.refresh(); system.answer(N::Permission::Authorized);
        QVERIFY(notifications.enabled()); QCOMPARE(system.settings, 1);
    }

    void disablingCancelsACompletionWithoutReopeningSettings() {
        VoiceSession session;
        System system;
        N notifications(session, system.platform());
        QVERIFY(notifications.setEnabled(true)); QVERIFY(notifications.setEnabled(false));
        system.answer(N::Permission::Denied);
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.busy()); QCOMPARE(system.settings, 0);
        QVERIFY(notifications.setEnabled(true)); QVERIFY(notifications.setEnabled(false));
        system.answer(N::Permission::Authorized); QVERIFY(!notifications.enabled());
    }

    void shutdownDiscardsPendingAuthorization() {
        VoiceSession session;
        System system;
        {
            N notifications(session, system.platform());
            QVERIFY(notifications.setEnabled(true));
        }
        system.answer(N::Permission::Denied); QCOMPARE(system.settings, 0);
    }

    void unsupportedSystemsAndStorageFailuresDoNotRequestPermission() {
        VoiceSession session;
        N unsupported(session, {});
        QVERIFY(!unsupported.supported()); QVERIFY(!unsupported.setEnabled(true));
        QVERIFY(!session.desktopNotifications()); QVERIFY(!unsupported.error().isEmpty());
        QTemporaryDir directory;
        VoiceSession broken(directory.filePath("absent/session.json"));
        System system;
        N notifications(broken, system.platform());
        QVERIFY(!notifications.setEnabled(true)); QVERIFY(system.requests.isEmpty());
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.error().isEmpty());
    }

    void platformFailureAllowsRetryAndKeepsTheSwitchOff() {
        VoiceSession session;
        System system;
        N notifications(session, system.platform());
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Unavailable, "Service unavailable");
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.busy()); QCOMPARE(notifications.error(), QString("Service unavailable"));
        system.settingsAvailable = false;
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Denied);
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.error().isEmpty()); QCOMPARE(system.settings, 1);
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Authorized);
        QVERIFY(notifications.enabled()); QVERIFY(notifications.error().isEmpty());
        notifications.refresh(); system.answer(N::Permission::Unknown);
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.error().isEmpty());
    }

    void systemWithoutPermissionPromptRequiresAnAvailableService() {
        VoiceSession session;
        System system;
        N notifications(session, system.platform());
        notifications.refresh(); system.answer(N::Permission::NotRequired);
        QVERIFY(!notifications.enabled());
        QVERIFY(!notifications.post("1", "Title", "Body"));
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::NotRequired);
        QVERIFY(notifications.enabled()); QCOMPARE(system.settings, 0);
        QVERIFY(notifications.post("2", "Title", "Body"));
        notifications.refresh(); system.answer(N::Permission::Unavailable);
        QVERIFY(!notifications.enabled()); QVERIFY(!notifications.post("3", "Title", "Body"));
        notifications.refresh(); system.answer(N::Permission::NotRequired);
        QVERIFY(notifications.enabled()); QCOMPARE(system.banners.size(), 1);
    }

    void onlyEnabledNotificationsReachTheSystemWithBoundedPlainText() {
        VoiceSession session;
        System system;
        N notifications(session, system.platform());
        QVERIFY(!notifications.post("1", "Title", "Body"));
        QVERIFY(notifications.setEnabled(true)); system.answer(N::Permission::Authorized);
        QVERIFY(notifications.post("3", " New  message ", " Body\ntext "));
        QVERIFY(notifications.post("4", "Request", "Someone wants to join"));
        QCOMPARE(system.banners.size(), 2);
        QCOMPARE(system.banners.first(), (QStringList{"3", "New message", "Body text"}));
        QVERIFY(notifications.post("long", QString(1000, 't'), QString(1000, 'b')));
        QCOMPARE(system.banners.last().at(1).size(), 160);
        QCOMPARE(system.banners.last().at(2).size(), 400);
        QVERIFY(!notifications.post({}, "Title", "Body"));
        QVERIFY(notifications.setEnabled(false)); QVERIFY(!notifications.post("5", "Title", "Body"));
        QCOMPARE(system.banners.size(), 3);
    }
};
QTEST_GUILESS_MAIN(NotificationTests)
#include "notification_tests.moc"
