#include "native_notifications.hpp"

#include <QCoreApplication>
#include <QJniObject>
#include <QFuture>
#include <QtCore/private/qandroidextras_p.h>

DesktopNotifications::Platform NativeNotifications::platform() {
    using N = DesktopNotifications;
    using Android = QNativeInterface::QAndroidApplication;
    return {
        [](bool request, N::Reply reply) {
            const auto context = Android::context();
            if (!context.isValid()) { reply({N::Permission::Unknown, {}}); return; }
            const auto label = QJniObject::fromString(QCoreApplication::translate("Channels", "Notifications"));
            const auto status = QJniObject::callStaticMethod<jint>("app/squadspeak/Notifications", "access",
                "(Landroid/content/Context;ZLjava/lang/String;)I", context.object(), jboolean(request), label.object());
            const auto finish = [reply](int value) {
                reply({value == 1 ? N::Permission::Authorized : value == 0 ? N::Permission::Denied
                    : value == 2 ? N::Permission::NotDetermined : N::Permission::Unknown, {}});
            };
            if (request && status == 0 && Android::sdkVersion() >= 33) {
                QtAndroidPrivate::requestPermission("android.permission.POST_NOTIFICATIONS").then(qApp,
                    [context, label, finish](QtAndroidPrivate::PermissionResult) {
                        finish(QJniObject::callStaticMethod<jint>("app/squadspeak/Notifications", "access",
                            "(Landroid/content/Context;ZLjava/lang/String;)I", context.object(), jboolean(false), label.object()));
                    });
            } else finish(status);
        },
        [] {
            return QJniObject::callStaticMethod<jboolean>("app/squadspeak/Notifications", "openSettings",
                "(Landroid/content/Context;)Z", Android::context().object());
        },
        [](const QString& id, const QString& title, const QString& body) {
            QJniObject::callStaticMethod<void>("app/squadspeak/Notifications", "show",
                "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",
                Android::context().object(), QJniObject::fromString(id).object(),
                QJniObject::fromString(title).object(), QJniObject::fromString(body).object());
        }
    };
}
