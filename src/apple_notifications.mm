#include "native_notifications.hpp"

#include <QDebug>
#include <QDesktopServices>
#include <QUrl>
#import <UserNotifications/UserNotifications.h>
#if defined(Q_OS_MACOS)
#import <AppKit/AppKit.h>
#else
#import <UIKit/UIKit.h>
#endif

@interface ChatNotificationDelegate : NSObject <UNUserNotificationCenterDelegate>
@end

@implementation ChatNotificationDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter*)center
      willPresentNotification:(UNNotification*)notification
        withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    (void)center;
    (void)notification;
    completion(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList);
}
@end

namespace {
UNUserNotificationCenter* center() {
    static ChatNotificationDelegate* delegate = [[ChatNotificationDelegate alloc] init];
    auto* result = [UNUserNotificationCenter currentNotificationCenter];
    result.delegate = delegate;
    return result;
}
}

DesktopNotifications::Platform NativeNotifications::platform() {
    using N = DesktopNotifications;
    return {
        [](bool request, N::Reply reply) {
            auto* notifications = center();
            const auto finish = [reply](UNNotificationSettings* settings, NSError* error) {
                N::Access access{N::Permission::Unknown, {}};
                if (error) {
                    qWarning() << "Notification authorization:" << QString::fromNSString(error.localizedDescription);
                } else if (settings.authorizationStatus == UNAuthorizationStatusAuthorized) access.permission = N::Permission::Authorized;
                else if (settings.authorizationStatus == UNAuthorizationStatusNotDetermined) access.permission = N::Permission::NotDetermined;
                else access.permission = N::Permission::Denied;
                dispatch_async(dispatch_get_main_queue(), ^{ reply(access); });
            };
            [notifications getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings* settings) {
                if (!request || (settings.authorizationStatus != UNAuthorizationStatusNotDetermined
                                 && settings.authorizationStatus != UNAuthorizationStatusProvisional)) {
                    finish(settings, nil); return;
                }
                [notifications requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted, NSError* error) {
                    (void)granted;
                    if (error) { finish(nil, error); return; }
                    [notifications getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings* current) { finish(current, nil); }];
                }];
            }];
        },
        [] {
#if defined(Q_OS_MACOS)
            if (QDesktopServices::openUrl(QUrl("x-apple.systempreferences:com.apple.Notifications-Settings"))) return true;
            return [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@"/System/Applications/System Settings.app"]] == YES;
#else
            if (@available(iOS 15.4, *))
                return QDesktopServices::openUrl(QUrl(QString::fromNSString(UIApplicationOpenNotificationSettingsURLString)));
            return QDesktopServices::openUrl(QUrl(QString::fromNSString(UIApplicationOpenSettingsURLString)));
#endif
        },
        [](const QString& identifier, const QString& title, const QString& body) {
            auto* content = [[UNMutableNotificationContent alloc] init];
            content.title = title.toNSString();
            content.body = body.toNSString();
            auto* request = [UNNotificationRequest requestWithIdentifier:identifier.toNSString() content:content trigger:nil];
            [center() addNotificationRequest:request withCompletionHandler:^(NSError* error) {
                if (error) qWarning() << "Desktop notification:" << QString::fromNSString(error.localizedDescription);
            }];
        }
    };
}
