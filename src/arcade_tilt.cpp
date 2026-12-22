#include "arcade_tilt.hpp"
#include <QGuiApplication>
#include <QQmlPropertyMap>
#include <QScreen>
#include <QTimer>
#include <algorithm>
#include <optional>

#ifdef Q_OS_IOS
#import <CoreMotion/CoreMotion.h>
#elif defined(Q_OS_ANDROID)
#include <QJniObject>
#endif

// The visible scene temporarily enables sampling. No reading leaves this object.
class ArcadeTilt final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool active READ active WRITE setActive)
    Q_PROPERTY(QPointF offset READ offset NOTIFY offsetChanged)
public:
    explicit ArcadeTilt(QObject* parent) : QObject(parent) {
        timer_.setInterval(50);
        connect(&timer_, &QTimer::timeout, this, &ArcadeTilt::sample);
        connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this] { update(); });
    }
    ~ArcadeTilt() override { stop(); }

    bool active() const { return active_; }
    void setActive(bool active) {
        if (active_ == active) return;
        active_ = active;
        update();
    }
    QPointF offset() const { return offset_; }

signals:
    void offsetChanged();

private:
    void update() {
        if (!active_ || QGuiApplication::applicationState() != Qt::ApplicationActive) {
            stop();
            return;
        }
        if (timer_.isActive()) return;
#ifdef Q_OS_IOS
        if (!manager_.accelerometerAvailable) return;
        manager_.accelerometerUpdateInterval = timer_.interval() / 1000.;
        [manager_ startAccelerometerUpdates];
#else
        const auto context = QNativeInterface::QAndroidApplication::context();
        if (!context.isValid()) return;
        listener_ = QJniObject("app/squadspeak/ArcadeGravity", "(Landroid/content/Context;)V", context.object());
        if (!listener_.isValid() || !listener_.callMethod<jboolean>("start")) return;
#endif
        timer_.start();
    }
    void stop() {
        timer_.stop();
#ifdef Q_OS_IOS
        [manager_ stopAccelerometerUpdates];
#else
        if (listener_.isValid()) listener_.callMethod<void>("stop");
        listener_ = QJniObject();
#endif
        baseline_.reset();
        if (offset_.isNull()) return;
        offset_ = {};
        emit offsetChanged();
    }
    void sample() {
        QPointF gravity;
        const auto* screen = QGuiApplication::primaryScreen();
        if (!screen) return;
#ifdef Q_OS_IOS
        CMAccelerometerData* data = manager_.accelerometerData;
        if (!data) return;
        const CMAcceleration a = data.acceleration;
        switch (screen->orientation()) {
        case Qt::LandscapeOrientation: gravity = {a.y, a.x}; break;
        case Qt::InvertedLandscapeOrientation: gravity = {-a.y, -a.x}; break;
        case Qt::InvertedPortraitOrientation: gravity = {-a.x, a.y}; break;
        default: gravity = {a.x, -a.y}; break;
        }
#else
        const auto point = listener_.callObjectMethod("gravity", "()Landroid/graphics/PointF;");
        if (!point.isValid()) return;
        gravity = {point.getField<jfloat>("x"), point.getField<jfloat>("y")};
#endif
        if (!baseline_ || orientation_ != screen->orientation()) {
            orientation_ = screen->orientation();
            baseline_ = gravity;
        }
        const auto delta = (gravity - *baseline_) * 3.;
        const QPointF target(std::clamp(delta.x(), -1., 1.), std::clamp(delta.y(), -1., 1.));
        if ((target - offset_).manhattanLength() < .045) return;
        offset_ += (target - offset_) * .32;
        emit offsetChanged();
    }

    QTimer timer_;
    bool active_ = false;
    QPointF offset_;
    std::optional<QPointF> baseline_;
    Qt::ScreenOrientation orientation_ = Qt::PrimaryOrientation;
#ifdef Q_OS_IOS
    CMMotionManager* manager_ = [[CMMotionManager alloc] init];
#else
    QJniObject listener_;
#endif
};

void installArcadeTilt(QQmlPropertyMap& appearance) {
    appearance.insert("arcadeTilt", QVariant::fromValue<QObject*>(new ArcadeTilt(&appearance)));
}

#include "arcade_tilt.moc"
