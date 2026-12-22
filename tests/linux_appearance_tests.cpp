#include "../src/system_appearance.hpp"
#include <QAccessibilityHints>
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QGuiApplication>
#include <QQmlPropertyMap>
#include <QStyleHints>
#include <QtTest>

// Stand-in for the external desktop Settings portal, on its own D-Bus connection.
class SettingsPortal final : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.portal.Settings")
public:
    QVariant value = quint32(0);
    bool denied = false;
    bool delay = false;
    int reads = 0;
    QDBusMessage pending;
public slots:
    QDBusVariant ReadOne(const QString& nameSpace, const QString& key) {
        ++reads;
        if (denied || nameSpace != "org.freedesktop.appearance" || key != "reduced-motion") {
            sendErrorReply(QDBusError::InvalidArgs, "Setting unavailable");
            return {};
        }
        if (delay) {
            setDelayedReply(true);
            pending = message();
            return {};
        }
        return QDBusVariant(value);
    }
signals:
    void SettingChanged(const QString& nameSpace, const QString& key, const QDBusVariant& value);
};

class LinuxAppearanceTests final : public QObject {
    Q_OBJECT
    SettingsPortal portal;
    QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "squadspeak-appearance-test");

    bool nativeReducedMotion() const {
        return QGuiApplication::styleHints()->accessibility()->motionPreference() == Qt::MotionPreference::ReducedMotion;
    }
private slots:
    void initTestCase() {
        QVERIFY2(bus.registerService("org.freedesktop.portal.Desktop"), "Run under isolated dbus-run-session");
        QVERIFY(bus.registerObject("/org/freedesktop/portal/desktop", &portal,
            QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals));
    }
    void init() {
        portal.value = quint32(0);
        portal.denied = false;
        portal.delay = false;
        portal.reads = 0;
        portal.pending = {};
    }
    void readsAndTracksPortalPreference() {
        portal.value = quint32(1);
        QQmlPropertyMap appearance;
        observeSystemAppearance(appearance, true);
        QTRY_COMPARE_WITH_TIMEOUT(portal.reads, 1, 2000);
        QTRY_VERIFY_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), 2000);
        emit portal.SettingChanged("org.freedesktop.appearance", "reduced-motion", QDBusVariant(quint32(0)));
        QTRY_COMPARE_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), nativeReducedMotion(), 2000);
        emit portal.SettingChanged("org.freedesktop.appearance", "reduced-motion", QDBusVariant(quint32(1)));
        QTRY_VERIFY_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), 2000);
        QCOMPARE(portal.reads, 1);
    }
    void missingOrInvalidSettingUsesNativePreference() {
        portal.denied = true;
        QQmlPropertyMap appearance;
        observeSystemAppearance(appearance, true);
        QTRY_COMPARE_WITH_TIMEOUT(portal.reads, 1, 2000);
        QCOMPARE(appearance.value("reducedMotion").toBool(), nativeReducedMotion());
        emit portal.SettingChanged("org.freedesktop.appearance", "reduced-motion", QDBusVariant(quint32(1)));
        QTRY_VERIFY_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), 2000);
        emit portal.SettingChanged("org.freedesktop.appearance", "reduced-motion", QDBusVariant(QString("1")));
        QTRY_COMPARE_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), nativeReducedMotion(), 2000);
        QCOMPARE(portal.reads, 1);
    }
    void liveChangeWinsOverDelayedInitialValue() {
        portal.delay = true;
        QQmlPropertyMap appearance;
        observeSystemAppearance(appearance, true);
        QTRY_COMPARE_WITH_TIMEOUT(portal.reads, 1, 2000);
        emit portal.SettingChanged("org.freedesktop.appearance", "reduced-motion", QDBusVariant(quint32(1)));
        QTRY_VERIFY_WITH_TIMEOUT(appearance.value("reducedMotion").toBool(), 2000);
        QVERIFY(bus.send(portal.pending.createReply(QVariant::fromValue(QDBusVariant(quint32(0))))));
        // Give the delivered D-Bus reply a chance to update the observer.
        // It must not replace the live value already received by the client.
        QTest::qWait(50);
        QVERIFY(appearance.value("reducedMotion").toBool());
        QCOMPARE(portal.reads, 1);
    }
    void smokeSceneDoesNotReadPortal() {
        portal.value = quint32(1);
        QQmlPropertyMap appearance;
        observeSystemAppearance(appearance, false);
        QCOMPARE(appearance.value("reducedMotion"), QVariant(false));
        QCOMPARE(appearance.value("textScale").toDouble(), 1.0);
        QCOMPARE(portal.reads, 0);
    }
    void cleanupTestCase() {
        bus.unregisterObject("/org/freedesktop/portal/desktop");
        QVERIFY(bus.unregisterService("org.freedesktop.portal.Desktop"));
        QDBusConnection::disconnectFromBus("squadspeak-appearance-test");
    }
};
QTEST_MAIN(LinuxAppearanceTests)
#include "linux_appearance_tests.moc"
