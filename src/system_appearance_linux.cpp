#include "system_appearance.hpp"
#include <QAccessibilityHints>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QGuiApplication>
#include <QQmlPropertyMap>
#include <QStyleHints>

namespace {
class PortalMotionObserver final : public QObject {
    Q_OBJECT
public:
    explicit PortalMotionObserver(QQmlPropertyMap& appearance)
        : QObject(&appearance), appearance_(appearance), hints_(QGuiApplication::styleHints()->accessibility()) {
        connect(hints_, &QAccessibilityHints::motionPreferenceChanged, this, [this] { publish(); });
        publish();

        // Ordinary archives do not necessarily select Qt's portal platform
        // theme. Read the same standardized desktop setting directly.
        auto bus = QDBusConnection::sessionBus();
        if (!bus.isConnected()) return;
        bus.connect("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
            "org.freedesktop.portal.Settings", "SettingChanged", this,
            SLOT(settingChanged(QString,QString,QDBusVariant)));
        auto call = QDBusMessage::createMethodCall("org.freedesktop.portal.Desktop",
            "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings", "ReadOne");
        call.setArguments({QStringLiteral("org.freedesktop.appearance"), QStringLiteral("reduced-motion")});
        auto* pending = new QDBusPendingCallWatcher(bus.asyncCall(call, 3000), this);
        connect(pending, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* finished) {
            const QDBusPendingReply<QDBusVariant> reply = *finished;
            finished->deleteLater();
            // A live change takes precedence over the earlier initial read.
            if (!changed_ && !reply.isError()) applyPortal(reply.value());
        });
    }
private slots:
    void settingChanged(const QString& nameSpace, const QString& key, const QDBusVariant& value) {
        if (nameSpace != "org.freedesktop.appearance" || key != "reduced-motion") return;
        changed_ = true;
        applyPortal(value);
    }
private:
    void applyPortal(const QDBusVariant& value) {
        const auto setting = value.variant();
        // The Settings portal specifies a uint32. Unknown values mean no preference.
        portalReduced_ = setting.metaType().id() == QMetaType::UInt && setting.toUInt() == 1;
        publish();
    }
    void publish() {
        const bool reduced = portalReduced_ || hints_->motionPreference() == Qt::MotionPreference::ReducedMotion;
        if (appearance_.value("reducedMotion") != QVariant(reduced))
            appearance_.insert("reducedMotion", reduced);
    }

    QQmlPropertyMap& appearance_;
    const QAccessibilityHints* hints_;
    bool portalReduced_ = false;
    bool changed_ = false;
};
}

void observeSystemAppearance(QQmlPropertyMap& appearance, bool followSystemMotion) {
    appearance.insert("textScale", 1.0);
    appearance.insert("reducedMotion", false);
    if (followSystemMotion) new PortalMotionObserver(appearance);
}

#include "system_appearance_linux.moc"
