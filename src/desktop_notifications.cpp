#include "desktop_notifications.hpp"

#include <QPointer>
#include <utility>

DesktopNotifications::DesktopNotifications(VoiceSession& session, Platform platform, QObject* parent)
    : QObject(parent), session_(session), platform_(std::move(platform)) {
    connect(&session, &VoiceSession::preferencesChanged, this, &DesktopNotifications::changed);
}

bool DesktopNotifications::setEnabled(bool enabled) {
    if (enabled && busy_) return false;
    if (enabled && !supported()) {
        error_ = tr("Desktop notifications are unavailable."); emit changed(); return false;
    }
    if (!session_.setDesktopNotifications(enabled)) {
        error_ = session_.error(); emit changed(); return false;
    }
    if (enabled) { permission_ = Permission::Unknown; refresh(true); }
    else {
        ++revision_; busy_ = false; error_.clear(); emit changed();
    }
    return true;
}

void DesktopNotifications::refresh(bool request) {
    if (!supported() || busy_) return;
    busy_ = true;
    const auto revision = ++revision_;
    const bool interactive = request && session_.desktopNotifications();
    emit changed();
    platform_.query(interactive, [guard = QPointer<DesktopNotifications>(this), revision, interactive](Access access) {
        if (!guard || guard->revision_ != revision) return;
        guard->busy_ = false;
        guard->permission_ = access.permission;
        guard->error_ = access.error;
        if (guard->error_.isEmpty() && access.permission == Permission::Unknown)
            guard->error_ = tr("Notification permission could not be checked.");
        if (access.permission == Permission::Denied && guard->session_.desktopNotifications()) {
            if (guard->error_.isEmpty()) guard->error_ = tr("Allow notifications in system settings.");
            if (interactive && (!guard->platform_.openSettings || !guard->platform_.openSettings()))
                guard->error_ = tr("System settings could not be opened.");
        }
        emit guard->changed();
    });
}

bool DesktopNotifications::post(const QString& identifier, const QString& title, const QString& body) {
    if (!enabled() || identifier.isEmpty()) return false;
    platform_.show(identifier, title.simplified().left(160), body.simplified().left(400));
    return true;
}
