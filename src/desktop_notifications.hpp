#pragma once

#include "voice_session.hpp"
#include <QObject>
#include <functional>

// Owns the user's banner preference and the last observed OS authorization.
// Platform callbacks run on this object's thread. Headless never creates it.
class DesktopNotifications final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool supported READ supported CONSTANT)
    Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    enum class Permission { Unknown, NotDetermined, Denied, Authorized, NotRequired, Unavailable };
    struct Access { Permission permission; QString error; };
    using Reply = std::function<void(Access)>;
    struct Platform {
        std::function<void(bool request, Reply)> query;
        std::function<bool()> openSettings;
        std::function<void(const QString&, const QString&, const QString&)> show;
    };

    DesktopNotifications(VoiceSession& session, Platform platform, QObject* parent = nullptr);
    [[nodiscard]] bool supported() const { return bool(platform_.query) && bool(platform_.show); }
    [[nodiscard]] bool enabled() const {
        return supported() && session_.desktopNotifications()
            && (permission_ == Permission::Authorized || permission_ == Permission::NotRequired);
    }
    [[nodiscard]] bool busy() const { return busy_; }
    [[nodiscard]] QString error() const { return error_; }
    Q_INVOKABLE bool setEnabled(bool enabled);
    // Passive refresh never displays a permission prompt or opens settings.
    Q_INVOKABLE void refresh(bool request = false);
    // True means submitted to the OS, not necessarily presented (for example during Focus).
    bool post(const QString& identifier, const QString& title, const QString& body);

signals:
    void changed();

private:
    VoiceSession& session_;
    Platform platform_;
    Permission permission_ = Permission::Unknown;
    QString error_;
    quint64 revision_ = 0;
    bool busy_ = false;
};
