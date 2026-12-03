#include "native_notifications.hpp"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDebug>
#include <QGuiApplication>
#include <memory>

DesktopNotifications::Platform NativeNotifications::platform() {
    using N = DesktopNotifications;
    const auto capabilities = std::make_shared<QStringList>();
    return {
        [capabilities](bool, N::Reply reply) {
            // The desktop specification has no permission prompt or per-app
            // authorization query. Availability is distinct from presentation/DND.
            const auto call = QDBusMessage::createMethodCall("org.freedesktop.Notifications",
                "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "GetCapabilities");
            auto* pending = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 3000), qApp);
            QObject::connect(pending, &QDBusPendingCallWatcher::finished, pending,
                [capabilities, reply = std::move(reply)](QDBusPendingCallWatcher* finished) {
                    const QDBusPendingReply<QStringList> result = *finished;
                    finished->deleteLater();
                    if (result.isError()) {
                        capabilities->clear();
                        qWarning() << "Notification service:" << result.error().name();
                        reply({N::Permission::Unavailable, QCoreApplication::translate("DesktopNotifications", "Desktop notifications are unavailable.")});
                    } else {
                        *capabilities = result.value();
                        reply({N::Permission::NotRequired, {}});
                    }
                });
        },
        {},
        [capabilities](const QString&, const QString& title, const QString& body) {
            auto call = QDBusMessage::createMethodCall("org.freedesktop.Notifications",
                "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify");
            const QVariantMap hints{{"desktop-entry", QGuiApplication::desktopFileName()}, {"suppress-sound", true}};
            call.setArguments({QCoreApplication::applicationName(), quint32(0), QGuiApplication::desktopFileName(),
                title, capabilities->contains("body-markup") ? body.toHtmlEscaped() : body, QStringList{}, hints, -1});
            auto* pending = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 3000), qApp);
            QObject::connect(pending, &QDBusPendingCallWatcher::finished, pending, [](QDBusPendingCallWatcher* finished) {
                const QDBusPendingReply<quint32> result = *finished;
                if (result.isError()) qWarning() << "Desktop notification:" << result.error().name();
                finished->deleteLater();
            });
        }
    };
}
