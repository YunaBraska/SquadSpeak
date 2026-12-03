#include "native_notifications.hpp"
#include <QCoreApplication>
#include <QJniObject>
#include <QJniEnvironment>
#include <QtTest>

// Runs in its own installed test package. The runner grants POST_NOTIFICATIONS
// before launch, without changing permissions of the user's SquadSpeak app.
class AndroidNotificationTests final : public QObject {
    Q_OBJECT
    QJniObject manager;
private slots:
    void initTestCase() {
        const QJniObject context = QNativeInterface::QAndroidApplication::context();
        manager = context.callObjectMethod("getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;",
            QJniObject::fromString("notification").object());
        QVERIFY(manager.isValid());
        manager.callMethod<void>("cancelAll");
        manager.callMethod<void>("deleteNotificationChannel", "(Ljava/lang/String;)V", QJniObject::fromString("events").object());
    }
    void nativePermissionChannelAndSilentPayload() {
        using P = DesktopNotifications::Permission;
        auto platform = NativeNotifications::platform();
        P permission = P::Unknown;
        platform.query(false, [&](auto access) { permission = access.permission; });
        QTRY_COMPARE(permission, P::NotDetermined);
        platform.query(true, [&](auto access) { permission = access.permission; });
        QTRY_COMPARE(permission, P::Authorized);
        const auto category = manager.callObjectMethod("getNotificationChannel", "(Ljava/lang/String;)Landroid/app/NotificationChannel;",
            QJniObject::fromString("events").object());
        QVERIFY(category.isValid());
        QVERIFY(!category.callObjectMethod("getSound", "()Landroid/net/Uri;").isValid());
        platform.show("native-test", "SquadSpeak test", "<b>Literal & silent</b>");
        QJniObject delivered;
        QTRY_VERIFY(([&] {
            const auto notifications = manager.callObjectMethod("getActiveNotifications", "()[Landroid/service/notification/StatusBarNotification;");
            QJniEnvironment env;
            const auto array = notifications.object<jobjectArray>();
            if (!array || env->GetArrayLength(array) != 1) return false;
            delivered = QJniObject::fromLocalRef(env->GetObjectArrayElement(array, 0));
            return delivered.isValid();
        })());
        QCOMPARE(delivered.callObjectMethod("getTag", "()Ljava/lang/String;").toString(), QString("native-test"));
        const auto notification = delivered.callObjectMethod("getNotification", "()Landroid/app/Notification;");
        const auto extras = notification.getObjectField("extras", "Landroid/os/Bundle;");
        QCOMPARE(extras.callObjectMethod("getCharSequence", "(Ljava/lang/String;)Ljava/lang/CharSequence;",
            QJniObject::fromString("android.text").object()).toString(), QString("<b>Literal & silent</b>"));
        manager.callMethod<void>("cancelAll");
        category.callMethod<void>("setImportance", "(I)V", jint(0));
        manager.callMethod<void>("createNotificationChannel", "(Landroid/app/NotificationChannel;)V", category.object());
        platform.query(false, [&](auto access) { permission = access.permission; });
        QTRY_COMPARE(permission, P::Denied);
        platform.show("blocked", "Suppressed", "Must not bypass a disabled channel");
        const auto notifications = manager.callObjectMethod("getActiveNotifications", "()[Landroid/service/notification/StatusBarNotification;");
        QJniEnvironment env;
        QCOMPARE(env->GetArrayLength(notifications.object<jobjectArray>()), 0);
    }
    void cleanupTestCase() {
        manager.callMethod<void>("cancelAll");
        manager.callMethod<void>("deleteNotificationChannel", "(Ljava/lang/String;)V", QJniObject::fromString("events").object());
    }
};
QTEST_MAIN(AndroidNotificationTests)
#include "android_notification_tests.moc"
