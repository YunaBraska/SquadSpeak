#include "native_notifications.hpp"
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusError>
#include <QGuiApplication>
#include <QtTest>

// External desktop service only. The production adapter and D-Bus framing are real.
class NotificationService final : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
public:
    QStringList capabilities{"body", "body-markup", "sound"};
    QStringList text;
    QVariantMap hints;
    bool denied = false;
    int delivered = 0;
public slots:
    QStringList GetCapabilities() {
        if (denied) { sendErrorReply(QDBusError::AccessDenied, "Disabled by desktop"); return {}; }
        return capabilities;
    }
    uint Notify(const QString& app, uint replaces, const QString& icon, const QString& title,
                const QString& body, const QStringList& actions, const QVariantMap& options, int timeout) {
        Q_UNUSED(replaces); Q_UNUSED(actions); Q_UNUSED(timeout);
        text = {app, icon, title, body}; hints = options;
        return ++delivered;
    }
};

class LinuxNotificationTests final : public QObject {
    Q_OBJECT
    NotificationService service;
private slots:
    void initTestCase() {
        QCoreApplication::setApplicationName("SquadSpeak notification tests");
        QGuiApplication::setDesktopFileName("app.squadspeak.notification-tests");
        auto bus = QDBusConnection::sessionBus();
        QVERIFY2(bus.registerService("org.freedesktop.Notifications"), "Run under an isolated dbus-run-session");
        QVERIFY(bus.registerObject("/org/freedesktop/Notifications", &service, QDBusConnection::ExportAllSlots));
    }
    void init() { service.denied = false; service.delivered = 0; service.text.clear(); service.hints.clear(); }
    void deliversSilentLiteralText_data() {
        QTest::addColumn<bool>("markup");
        QTest::newRow("markup") << true;
        QTest::newRow("plain") << false;
    }
    void deliversSilentLiteralText() {
        QFETCH(bool, markup);
        service.capabilities = markup ? QStringList{"body", "body-markup", "sound"} : QStringList{"body"};
        auto platform = NativeNotifications::platform();
        using P = DesktopNotifications::Permission;
        P permission = P::Unknown;
        platform.query(true, [&](auto access) { permission = access.permission; });
        QTRY_COMPARE(permission, P::NotRequired);
        QCOMPARE(service.delivered, 0); // Authorization checking never posts a probe banner.
        platform.show("event", "<Request>", "<b>A & B</b>");
        QTRY_COMPARE(service.delivered, 1);
        QCOMPARE(service.text, (QStringList{"SquadSpeak notification tests", "app.squadspeak.notification-tests",
            "<Request>", markup ? "&lt;b&gt;A &amp; B&lt;/b&gt;" : "<b>A & B</b>"}));
        QCOMPARE(service.hints.value("suppress-sound"), QVariant(true));
        QCOMPARE(service.hints.value("desktop-entry").toString(), QString("app.squadspeak.notification-tests"));
    }
    void unavailableServiceNeverGrantsAccessAndRecovers() {
        auto platform = NativeNotifications::platform();
        using P = DesktopNotifications::Permission;
        P permission = P::Unknown;
        service.denied = true;
        QString error;
        platform.query(false, [&](auto access) { permission = access.permission; error = access.error; });
        QTRY_COMPARE(permission, P::Unavailable); QVERIFY(!error.isEmpty());
        QCOMPARE(service.delivered, 0);
        service.denied = false;
        platform.query(false, [&](auto access) { permission = access.permission; error = access.error; });
        QTRY_COMPARE(permission, P::NotRequired); QVERIFY(error.isEmpty());
    }
    void cleanupTestCase() {
        auto bus = QDBusConnection::sessionBus();
        bus.unregisterObject("/org/freedesktop/Notifications");
        QVERIFY(bus.unregisterService("org.freedesktop.Notifications"));
    }
};
QTEST_MAIN(LinuxNotificationTests)
#include "linux_notification_tests.moc"
