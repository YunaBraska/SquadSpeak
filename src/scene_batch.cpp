#include <QtCore/QCache>
#include <QtCore/QDateTime>
#include <QtCore/QElapsedTimer>
#include <QtCore/QMetaMethod>
#include <QtQml/QQmlEngine>
#include <algorithm>
#include <QtCore/QCoreApplication>
#include <QtGui/QPainter>
#include <QtQml/qqml.h>
#include <QtQuick/QQuickItem>
#include <QtQuick/QQuickWindow>
#include <QtQuick/QSGImageNode>
#include <QtQuick/QSGRenderNode>
#include <QtQuick/QSGRendererInterface>

#include <cmath>
#include <memory>
#include <numbers>

namespace {
// Qt can batch adjacent image nodes using the same texture. Keep one sheet
// per layer on the render thread, including on the software scene graph.
class Sheet final : public QSGTransformNode {
    QQuickWindow* window;
    std::shared_ptr<QSGTexture> texture;
    QSGNode* next = nullptr;

public:
    const qint64 key;
    Sheet(QQuickWindow* window, const QImage& image)
        : Sheet(window, image, std::shared_ptr<QSGTexture>(window->createTextureFromImage(image))) {}
    Sheet(QQuickWindow* window, const QImage& image, std::shared_ptr<QSGTexture> shared)
        : window(window), texture(std::move(shared)), key(image.cacheKey()) {}
    ~Sheet() override {
        next = firstChild();
        trim();
    }
    void begin() { next = firstChild(); }
    void put(const QRectF& tile, const QRectF& area) {
        if (!texture)
            return;
        auto* node = static_cast<QSGImageNode*>(next);
        if (node) {
            next = node->nextSibling();
        } else {
            node = window->createImageNode();
            node->setTexture(texture.get());
            node->setFiltering(QSGTexture::Linear);
            appendChildNode(node);
            // Software nodes added after the initial frame need the existing board transform.
            markDirty(DirtyMatrix);
        }
        // Motion changes geometry much more often than the atlas frame.
        if (node->sourceRect()!=tile) {
            node->setSourceRect(tile);
            // Qt's software image node stores the new source rect without
            // invalidating a stationary figure. Redraw only on a pose change.
            node->markDirty(QSGNode::DirtyMaterial);
        }
        if (node->rect()!=area) node->setRect(area);
    }
    void trim() {
        while (next) {
            auto* unused = next;
            next = next->nextSibling();
            removeChildNode(unused);
            delete unused;
        }
    }
};

void drawSailboat(QPainter& p,const QColor& tint,double gust) {
    // A wake, deep hull, deck and two sails remain legible at chart scale.
    p.setBrush(Qt::NoBrush);
    p.setPen(QPen(QColor(160,226,235,165), 1.5, Qt::SolidLine, Qt::RoundCap));
    p.drawPolyline(QPolygonF{{-21+gust,-10-2*gust},{-16,-8},{-11,-5}});
    p.drawPolyline(QPolygonF{{-21-gust,9-2*gust},{-17,7},{-11,5}});
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(7, 42, 59, 115));
    p.drawEllipse(QRectF(-15, -3, 32, 16));
    p.setPen(QPen(QColor("#142d42"), 2, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    p.setBrush(QColor("#704735"));
    p.drawPolygon(QPolygonF{{-14,-6},{8,-7},{21,-1},{10,6},{-12,9},{-16,3}});
    p.setBrush(QColor("#d49a58"));
    p.drawPolygon(QPolygonF{{-14,-7},{7,-8},{20,-2},{8,4},{-13,6}});
    p.setPen(QPen(QColor("#f8ce83"), 1.2));
    p.drawLine(QPointF(-11,3),QPointF(8,1));
    p.setPen(QPen(QColor("#533d31"), 1.8));
    p.drawLine(QPointF(-2,-12),QPointF(-2,6));
    p.setPen(QPen(QColor("#183147"), 1.3, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    p.setBrush(tint);
    p.drawPolygon(QPolygonF{{-3,-14},{9+gust*2,-10},{13+gust,-4},{-3,-1}});
    p.setBrush(QColor("#fff0cf"));
    p.drawPolygon(QPolygonF{{-5,-13},{-5,1},{-16,-2},{-14+gust*2,-7}});
    p.setPen(Qt::NoPen);
    p.setBrush(tint);
    p.drawPolygon(QPolygonF{{-2,-15},{5,-13},{-2,-11}});
}

// The same artwork also paints static Canvas badges. Only the small set of
// primitives used by the figures crosses into QPainter, once per pose.
class FigureBrush final : public QObject {
    Q_OBJECT
    QPainter& painter;
public:
    explicit FigureBrush(QPainter& p) : painter(p) { QQmlEngine::setObjectOwnership(this, QQmlEngine::CppOwnership); }
    Q_INVOKABLE void sailboat(const QColor& tint, double angle, double gust) {
        painter.save();
        painter.translate(48,48);
        painter.scale(1.94,1.94);
        painter.rotate(angle);
        drawSailboat(painter,tint,gust);
        painter.restore();
    }
    Q_INVOKABLE void save() { painter.save(); }
    Q_INVOKABLE void restore() { painter.restore(); }
    Q_INVOKABLE void translate(double x, double y) { painter.translate(x, y); }
    Q_INVOKABLE void scale(double x, double y) { painter.scale(x, y); }
    Q_INVOKABLE void rotate(double radians) { painter.rotate(radians * 180 / std::numbers::pi); }
    Q_INVOKABLE void path(const QVariantList& points, const QString& fill, const QString& stroke, double weight) {
        QPolygonF shape;
        shape.reserve(points.size() / 2);
        for (qsizetype i = 1; i < points.size(); i += 2)
            shape.append(QPointF(points[i - 1].toDouble(), points[i].toDouble()));
        style(fill, stroke, weight);
        if (fill.isEmpty()) painter.drawPolyline(shape);
        else painter.drawPolygon(shape, Qt::WindingFill);
    }
    Q_INVOKABLE void oval(double x, double y, double rx, double ry, const QString& fill, const QString& stroke) {
        style(fill, stroke, 1.6);
        painter.drawEllipse(QPointF(x, y), rx, ry);
    }
private:
    void style(const QString& fill, const QString& stroke, double weight) {
        painter.setBrush(fill.isEmpty() ? QBrush(Qt::NoBrush) : QBrush(QColor(fill)));
        painter.setPen(stroke.isEmpty() ? QPen(Qt::NoPen)
            : QPen(QColor(stroke), weight, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    }
};

struct PoseStrip {
    QImage pixels;
    // The scene graph nodes own the texture, exclusively on the render thread.
    std::weak_ptr<QSGTexture> texture;
};

// Boards and their clocks are short-lived. Keep recent artwork in the owning
// window, so textures cannot cross scene graphs. Active nodes survive eviction.
class FigureCache final : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    QCache<QString, std::shared_ptr<PoseStrip>> rows{4 * 1024 * 1024};
};

class SceneFrames : public QObject {
    Q_OBJECT
    // Keep the millisecond epoch used by existing cues. Durations must not
    // depend on a wall clock adjusted during a match or a room visit.
    const qint64 origin = QDateTime::currentMSecsSinceEpoch();
    QElapsedTimer elapsed;
public:
    SceneFrames() { elapsed.start(); }
    Q_INVOKABLE double now() const { return double(origin + elapsed.elapsed()); }
    Q_INVOKABLE bool hasTravellers() const {
        // Only active ScenePaths listen. Destruction also disconnects them.
        static const auto tick = QMetaMethod::fromSignal(&SceneFrames::advanced);
        return isSignalConnected(tick);
    }
signals:
    void advanced(double time);
};

// Only moving paths subscribe to the scene tick. Setting a new target mid-trip
// starts at the last presented point. No animation clock lives on a unit.
class ScenePath : public QObject {
    Q_OBJECT
    Q_PROPERTY(double cx READ cx NOTIFY cxChanged)
    Q_PROPERTY(double cy READ cy NOTIFY cyChanged)
    Q_PROPERTY(bool moving READ moving NOTIFY movingChanged)
    Q_PROPERTY(QPointF heading READ heading NOTIFY headingChanged)
    Q_PROPERTY(double walked READ walked NOTIFY walkedChanged)
    Q_PROPERTY(double stride MEMBER stride)
    Q_PROPERTY(int strideFrame READ strideFrame NOTIFY strideFrameChanged)
    QMetaObject::Connection ticks;
    QPointF origin, target, position;
    QList<QPointF> turns;
    int leg = 0;
    double covered = 0;
    void face(QPointF direction) {
        if (facing == direction) return;
        facing = direction;
        emit headingChanged();
    }
    double start = 0, distance = 0, originDistance = 0, length = 0, stride = 0;
    int frame = 0;
    int duration = 0;
    QPointF facing;
    bool smooth = false;

    void present(const QPointF& point, double progress) {
        const auto old = position;
        position = point;
        // Walkers use continuous positions, game units use eight cached poses.
        // Skip interpolation-only paths and jumps outside the viewport.
        if (progress > 0 && (smooth || stride > 0)) {
            // Derive every pose from the segment origin. Adding fractional
            // advances per frame rounded identical turns to different poses.
            distance = originDistance + length * progress;
            if (smooth) emit walkedChanged();
            if (stride > 0) {
                const int next = int(std::fmod(distance / stride, 1.) * 8);
                if (frame != next) { frame = next; emit strideFrameChanged(); }
            }
        }
        if (point.x() != old.x()) emit cxChanged();
        if (point.y() != old.y()) emit cyChanged();
    }
    void advance(double now) {
        const double t = (now - start) / duration;
        if (t >= 1) { complete(1); return; }
        if (t <= 0) return;
        // Short ramps either side of a constant-speed walk. A long crossing
        // should not spend half its time accelerating through the middle.
        const double ramp = std::min(.5, 120. / duration);
        const double f = !smooth ? t : t < ramp ? .5*t*t/(ramp*(1-ramp)) :
                         t > 1-ramp ? 1-.5*(1-t)*(1-t)/(ramp*(1-ramp)) :
                         (t-.5*ramp)/(1-ramp);
        if (turns.isEmpty()) {
            present(origin + (target - origin) * f, f);
            return;
        }
        // Keep one continuous stride and one arrival notification, even at corners.
        while (leg < turns.size()) {
            const auto v = turns.at(leg) - origin;
            const double span = std::hypot(v.x(), v.y());
            if (span > 0 && length*f < covered + span) {
                face(v);
                present(origin + v*((length*f-covered)/span), f);
                return;
            }
            covered += span;
            origin = turns.at(leg++);
        }
        present(target, f);
    }
public:
    QPointF heading() const { return facing; }
    double walked() const { return distance; }
    int strideFrame() const { return frame; }
    double cx() const { return position.x(); }
    double cy() const { return position.y(); }
    bool moving() const { return bool(ticks); }

    Q_INVOKABLE void finish() { complete(0); }
    void complete(double progress) {
        const bool active = moving();
        if (active) {
            disconnect(ticks);
            ticks = {};
        }
        present(target, progress);
        if (active) emit movingChanged();
    }
    Q_INVOKABLE void travel(SceneFrames* scene, const QPointF& to, double at, int ms, bool ease,
                            const QList<QPointF>& route = {}) {
        target = to;
        turns = route;
        covered = 0;
        leg = 0;
        if (!scene || ms <= 0 || target == position) { finish(); return; }
        // An off-camera step still changes facing. Initial placement has
        // zero duration, so it never supplies a direction from the origin.
        face((turns.isEmpty() ? target : turns.first()) - position);
        if (!at) { finish(); return; }
        origin = position;
        start = at;
        duration = ms;
        smooth = ease;
        if (!turns.isEmpty() || smooth || stride > 0) {
            originDistance = smooth && !moving() ? 0 : distance;
            length = 0;
            auto last = origin;
            for (const auto& turn : turns) {
                length += std::hypot(turn.x() - last.x(), turn.y() - last.y());
                last = turn;
            }
            length += std::hypot(to.x() - last.x(), to.y() - last.y());
        }
        if (!moving()) {
            ticks = connect(scene, &SceneFrames::advanced, this, &ScenePath::advance);
            emit movingChanged();
        }
    }
signals:
    void cxChanged();
    void cyChanged();
    void movingChanged();
    void headingChanged();
    void walkedChanged();
    void strideFrameChanged();
};

class SceneFigure : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(int poses MEMBER poses NOTIFY designChanged)
    Q_PROPERTY(int lighting MEMBER lighting NOTIFY designChanged)
    Q_PROPERTY(QString design MEMBER design NOTIFY designChanged)
    Q_PROPERTY(int pixels MEMBER pixels NOTIFY designChanged)
    Q_PROPERTY(int frame MEMBER frame NOTIFY frameChanged)
    Q_PROPERTY(bool reflected MEMBER reflected NOTIFY frameChanged)
    Q_PROPERTY(double impulse MEMBER impulse NOTIFY frameChanged)
    int poses = 1, lighting = 0;
    std::shared_ptr<PoseStrip> strip;
    QString design;
    int pixels = 64, frame = 0;
    bool reflected = false;
    double impulse = 0;

    void updatePolish() override {
        if (!window() || !isVisible() || design.isEmpty()) {
            strip.reset();
            update();
            return;
        }
        const int size = std::clamp(pixels, 32, 144);
        auto* cache = window()->findChild<FigureCache*>(Qt::FindDirectChildrenOnly);
        if (!cache) cache = new FigureCache(window());
        const int count = std::clamp(poses, 1, 13);
        const QString key = design + "/" + QString::number(size) + "/" + QString::number(lighting);
        const auto* row = cache->rows.object(key);
        // An animated strip includes its standing pose. A still cannot supply a walk.
        if (row && (*row)->pixels.width() >= size * count) {
            strip = *row;
            update();
            return;
        }
        strip = std::make_shared<PoseStrip>();
        auto& image = strip->pixels;
        image = QImage(size * count, size, QImage::Format_ARGB32_Premultiplied);
        if (image.isNull()) { update(); return; }
        image.fill(Qt::transparent);
        QPainter p(&image);
        p.setRenderHint(QPainter::Antialiasing);
        FigureBrush brush(p);
        for (int i = 0; i < count; ++i) {
            p.save();
            p.translate(i * size, 0);
            p.setClipRect(1, 1, size-2, size-2);
            p.translate(size * .5, size * .5);
            p.scale((size-2) / 100., (size-2) / 100.);
            p.translate(-48, -48);
            emit paintPose(&brush, i);
            p.restore();
        }
        // The entire strip shares one directional light. Apply it only when the
        // lighting band changes, never during an animation or a camera move.
        p.end();
        if (lighting) {
            const bool moon = std::abs(lighting) == 3;
            const bool low = std::abs(lighting) == 2;
            const bool diffuse = std::abs(lighting) == 4;
            const auto sun = diffuse ? 0 : (lighting > 0 ? 1 : -1);
            const auto offset = std::max(1, size / 55);
            // The alpha above and toward the light separates exposed contours
            // from interior lines. Preserve alpha and the team-colour midtones.
            for (int y = 0; y < size; ++y) {
                auto* line = reinterpret_cast<QRgb*>(image.scanLine(y));
                const auto* above = y >= offset
                    ? reinterpret_cast<const QRgb*>(image.constScanLine(y - offset)) : nullptr;
                for (int x = 0; x < image.width(); ++x) {
                    const auto pixel = line[x];
                    const int a = qAlpha(pixel);
                    if (a == 0) continue;
                    const int near = x % size + sun * offset;
                    const bool rim = !above || near < 0 || near >= size || qAlpha(above[x + sun * offset]) < 96;
                    const int glow = rim && a > 130 ? (diffuse ? 30 : low ? 111 : 76) : 0;
                    const int shade = (moon ? 41 : diffuse ? 17 : 0) + (y * 41 / size);
                    const int mix = 255 - shade - glow;
                    auto lit = [=](int value, int edge, int ambient) {
                        return (value * mix + (edge * glow + ambient * shade) * a / 255 + 127) / 255;
                    };
                    line[x] = qRgba(lit(qRed(pixel), moon ? 146 : 255, 24),
                                    lit(qGreen(pixel), moon ? 224 : low ? 204 : 245, 41),
                                    lit(qBlue(pixel), moon ? 255 : low ? 110 : 201, moon ? 114 : 78), a);
                }
            }
        }
        cache->rows.insert(key, new std::shared_ptr<PoseStrip>(strip), int(image.sizeInBytes()));
        update();
    }

    QSGNode* updatePaintNode(QSGNode* previous, UpdatePaintNodeData*) override {
        auto* sheet = static_cast<Sheet*>(previous);
        if (!strip || strip->pixels.isNull() || width() <= 0 || height() <= 0) {
            delete sheet;
            return nullptr;
        }
        const auto& image = strip->pixels;
        if (!sheet || sheet->key != image.cacheKey()) {
            delete sheet;
            auto texture = strip->texture.lock();
            if (!texture) {
                texture.reset(window()->createTextureFromImage(image));
                strip->texture = texture;
            }
            sheet = new Sheet(window(), image, std::move(texture));
        }
        const int size = image.height();
        const int pose = std::clamp(frame, 0, image.width()/size - 1);
        sheet->begin();
        // The Metal image node can retain its UVs for an unchanged source rect.
        // Flip the already existing transform, including on an idle frame.
        QMatrix4x4 mirror;
        if (reflected) {
            mirror.translate(float(width()), 0);
            mirror.scale(-1, 1);
        }
        if (impulse) {
            // Lean progressively from the sole up. Translating or rotating the
            // strip also drags the baked contact shadow away from the floor.
            QMatrix4x4 lean;
            lean(0, 1) = float(-.24 * impulse * width() / height());
            lean(0, 3) = float(.84 * .24 * impulse * width());
            mirror *= lean;
        }
        if (sheet->matrix() != mirror) sheet->setMatrix(mirror);
        sheet->put(QRectF(pose*size, 0, size, size), boundingRect());
        sheet->trim();
        return sheet;
    }

public:
    SceneFigure() {
        setFlag(ItemHasContents);
        connect(this, &SceneFigure::designChanged, this, &QQuickItem::polish);
        connect(this, &QQuickItem::windowChanged, this, &QQuickItem::polish);
        connect(this, &QQuickItem::visibleChanged, this, &QQuickItem::polish);
        connect(this, &SceneFigure::frameChanged, this, &QQuickItem::update);
    }
signals:
    void designChanged();
    void frameChanged();
    void paintPose(QObject* brush, int index);
};

class SceneBatch : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(double time MEMBER time NOTIFY timeChanged)
protected:
    QImage atlas;
    double time = 0;
    virtual void layout(Sheet& sheet) const = 0;
    QSGNode* updatePaintNode(QSGNode* previous, UpdatePaintNodeData*) override {
        auto* sheet = static_cast<Sheet*>(previous);
        if (atlas.isNull() || width() <= 0 || height() <= 0) {
            delete sheet;
            return nullptr;
        }
        if (!sheet || sheet->key != atlas.cacheKey()) {
            delete sheet;
            sheet = new Sheet(window(), atlas);
        }
        sheet->begin();
        layout(*sheet);
        sheet->trim();
        return sheet;
    }

public:
    SceneBatch() {
        setFlag(ItemHasContents);
        connect(this, &SceneBatch::timeChanged, this, &QQuickItem::update);
    }
signals:
    void timeChanged();
};

// Each sprite is generated once. A tick changes only its position and
// brightness. Room windows, the outdoor view and boards use the scene clock.
class SceneWeather : public SceneBatch {
    Q_OBJECT
    Q_PROPERTY(int count MEMBER count NOTIFY layoutChanged)
    Q_PROPERTY(int seed MEMBER seed NOTIFY layoutChanged)
    Q_PROPERTY(double drift MEMBER drift NOTIFY layoutChanged)
    Q_PROPERTY(bool room MEMBER room NOTIFY styleChanged)
    Q_PROPERTY(QRectF covered MEMBER covered NOTIFY layoutChanged)
    QRectF covered;
    Q_PROPERTY(bool rain MEMBER rain NOTIFY styleChanged)
    Q_PROPERTY(bool snow MEMBER snow NOTIFY layoutChanged)
    Q_PROPERTY(QColor tint MEMBER tint NOTIFY styleChanged)
    int count = 0, seed = 0;
    double drift = 0;
    bool room = false, rain = false, snow = false;
    QColor tint;
    static constexpr int levels = 24;
    void rebuild() {
        if (!isComponentComplete() || !tint.isValid())
            return;
        atlas = QImage(16 * levels, 32, QImage::Format_ARGB32_Premultiplied);
        atlas.fill(Qt::transparent);
        QPainter p(&atlas);
        p.setRenderHint(QPainter::Antialiasing);
        p.setBrush(tint);
        p.setPen(Qt::NoPen);
        for (int i = 0; i < levels; ++i) {
            p.save();
            p.setOpacity(double(i) / (levels - 1));
            p.translate(i * 16 + 8, 16);
            if (rain) {
                p.rotate(room ? 14 : 11);
                p.drawRoundedRect(QRectF(-1, -11, 2, 22), 1, 1);
            } else
                p.drawEllipse(QPointF(), 7, 7);
            p.restore();
        }
        update();
    }
    void componentComplete() override {
        SceneBatch::componentComplete();
        rebuild();
    }
    void layout(Sheet& sheet) const override {
        for (int i = 0; i < count; ++i) {
            const int period = room ? (snow ? 2100 : 650) + i * 47
                                    : (rain   ? 780
                                       : snow ? 6400
                                              : 5100) +
                                          (i * 137) % (rain ? 410 : 2900);
            const double offset =
                room ? double(i * 337) / period : ((seed % 1009 + i * 337 + i * i * 53) % 1009) / 1009.;
            const double t = std::fmod(time / period + offset, 1.);
            const double x = room ? (i * 23 % 79) * width() / 79
                                  : (seed % 541 + i * 151) % 541 * width() / 541 + drift * (i % 3) * .65 +
                                        (rain ? (1 - t) * 42 : std::sin(t * 6.28) * 9);
            const double y = room ? (time < 0 ? (i * 31 % 47) * height() / 47 : -8 + t * (height() + 13))
                                  : (rain || snow ? t : 1 - t) * height();
            // The opaque part of the room hides the whole drop, including its tail.
            if (covered.contains(x,y)) continue;
            const double alpha = room ? 1 : (rain ? .42 : .82) * std::sin(t * std::numbers::pi);
            const int frame = qRound(alpha * (levels - 1));
            const double diameter = room ? 2 : 2 + i % 3;
            const double length = room ? 7 : 11;
            sheet.put(
                {frame * 16., 0, 16, 32},
                rain ? QRectF(x - 3.5, y - length * 5 / 22, 8, length * 16 / 11)
                     : QRectF(x - diameter / 14, y - diameter * 9 / 14, diameter * 8 / 7, diameter * 16 / 7));
        }
    }

public:
    SceneWeather() {
        connect(this, &SceneWeather::layoutChanged, this, &QQuickItem::update);
        connect(this, &SceneWeather::styleChanged, this, &SceneWeather::rebuild);
    }
signals:
    void layoutChanged();
    void styleChanged();
};

// A snapshot describes straight movement on the board. Only time changes between ticks.
class SceneStamps : public SceneBatch {
protected:
    struct Stamp {
        QRectF tile;
        QPointF origin, delta;
        QRectF at(double t, double extent) const {
            const auto center = origin + delta * t;
            const auto side = extent * (tile.width() / cell);
            return {center.x() - side / 2, center.y() - side / 2, side, side};
        }
    };
    QList<Stamp> stamps;
    QStringList palette;
    static constexpr int cell = 48;
    const double extent;
    explicit SceneStamps(double extent) : extent(extent) {}
    virtual QRectF softwareBounds() const { return boundingRect(); }
    // Qt's software renderer already owns a painter. Keep just the immutable
    // atlas and one snapshot instead of uploading a full transparent layer per frame.
    struct DirectLayer final : QSGRenderNode {
        QQuickWindow* window = nullptr;
        QImage sheet;
        QList<Stamp> entries;
        QRectF bounds;
        double time = 0, extent = 0;
        RenderingFlags flags() const override { return BoundedRectRendering; }
        QRectF rect() const override { return bounds; }
        void render(const RenderState* state) override {
            auto* painter = static_cast<QPainter*>(window->rendererInterface()->getResource(
                window,QSGRendererInterface::PainterResource));
            if (!painter) return;
            if (const auto* region=state->clipRegion()) painter->setClipRegion(*region,Qt::IntersectClip);
            painter->setTransform(matrix()->toTransform());
            painter->setClipRect(bounds,Qt::IntersectClip);
            painter->setOpacity(inheritedOpacity());
            painter->setRenderHint(QPainter::SmoothPixmapTransform);
            for (const auto& stamp:entries)
                painter->drawImage(stamp.at(time,extent),sheet,stamp.tile);
        }
    };
    QSGNode* updatePaintNode(QSGNode* previous, UpdatePaintNodeData* data) override {
        if (window()->rendererInterface()->graphicsApi() != QSGRendererInterface::Software)
            return SceneBatch::updatePaintNode(previous,data);
        if (stamps.isEmpty() || boundingRect().isEmpty()) {
            delete previous;
            return nullptr;
        }
        auto* node=previous ? static_cast<DirectLayer*>(previous) : new DirectLayer;
        node->window=window();
        node->bounds=softwareBounds();
        node->sheet=atlas;
        node->entries=stamps;
        node->extent=extent;
        node->time=time;
        node->markDirty(QSGNode::DirtyForceUpdate);
        return node;
    }
    void layout(Sheet& sheet) const override {
        for (const auto& s : stamps)
            sheet.put(s.tile, s.at(time, extent));
    }
};

class SceneFleet : public SceneStamps {
    Q_OBJECT
    static constexpr int headings = 16;
    static constexpr int sailFrames = 3;
    // 24 scene units per ship. Three short poses share approximately the
    // footprint of the old 48 px still, including the dimmed row.
    static constexpr int sprite = 28;
    static constexpr double turn = 2 * std::numbers::pi;
    // Fleets often occupy a small part of the map. Qt invalidates both the old
    // and new bounds. Dense trails instead keep the board bounds to avoid a scan.
    QRectF softwareBounds() const override {
        QRectF active;
        for (const auto& stamp : stamps) active |= stamp.at(time, extent);
        return boundingRect().intersected(active.toAlignedRect());
    }
    void rebuild() {
        atlas = QImage(sprite * headings * sailFrames, 2 * sprite * int(palette.size()), QImage::Format_ARGB32_Premultiplied);
        atlas.fill(Qt::transparent);
        if (atlas.isNull()) return;
        QPainter p(&atlas);
        p.setRenderHint(QPainter::Antialiasing);
        for (int i = 0; i < palette.size(); ++i) {
            for (int j = 0; j < headings * sailFrames; ++j) {
                const double gust = j / headings - 1;
                p.save();
                p.translate((j + .5) * sprite, (i + .5) * sprite);
                p.scale(double(sprite) / cell, double(sprite) / cell);
                p.rotate(360. * (j % headings) / headings);
                drawSailboat(p,QColor(palette[i]),gust);
                p.restore();
            }
        }
        // One translucent row set shares the texture and draw call. Changing
        // the selected port just changes UVs, not the fleet geometry or atlas.
        const auto fleet = atlas.copy(0,0,atlas.width(),atlas.height()/2);
        p.setOpacity(.3);
        p.drawImage(0,atlas.height()/2,fleet);
    }
public:
    SceneFleet() : SceneStamps(24. * cell / sprite) {}
    // Starboard traffic. The chart and pointer picking use the same offset as
    // the batch, so ships need no extra per-frame state or network coordinates.
    Q_INVOKABLE QPointF laneShift(QPointF leg) const {
        return QPointF(-leg.y(), leg.x()) * (8. / std::max(80., std::hypot(leg.x(), leg.y())));
    }
    Q_INVOKABLE void snapshot(const QVariantList& ships, const QList<QPointF>& ports, const QStringList& colors, int selected = -1) {
        if (colors != palette) {
            palette = colors;
            rebuild();
        }
        stamps.clear();
        for (const auto& ship : ships) {
            const auto row = ship.toList();
            if (row.size() < 5) continue;
            const int from = row[0].toInt(), to = row[1].toInt(), owner = row[2].toInt();
            if (from < 0 || from >= ports.size() || to < 0 || to >= ports.size() ||
                owner < 0 || owner >= palette.size()) continue;
            const auto route = ports[to] - ports[from];
            const int heading = (headings + qRound(headings * std::atan2(route.y(), route.x()) / turn)) % headings;
            const double start = row[4].toDouble() / 100;
            const double end = row[3].toDouble() / 100;
            const bool dim = selected>=0 && from!=selected && to!=selected;
            const int tile = owner + (dim ? int(palette.size()) : 0);
            // Four beats per gust, with a different wind phase along each route.
            constexpr int phases[]{1, 2, 1, 0};
            const int beat = phases[(from + owner + row[3].toInt() / 5) & 3];
            stamps.append({QRectF((heading + beat * headings) * sprite, tile * sprite, sprite, sprite),
                           ports[from] + laneShift(route) + route * start, route * (end - start)});
        }
        update();
    }
};

class SceneTrails : public SceneStamps {
    Q_OBJECT
    int selected = -1;
    // The front of a scale overlaps its neighbour. Quantise only the artwork,
    // keeping sub-pixel travel and the authoritative collision path unchanged.
    static constexpr int link = 28;
    static constexpr int band = link * 2;
    static QRectF scaleTile(int seat, int sector, bool dim) {
        return {double(2*cell+sector*link), double(seat*band+dim*link), link, link};
    }
    void rebuild() {
        atlas = QImage(cell*2 + 8*link, band*int(palette.size())+cell, QImage::Format_ARGB32_Premultiplied);
        atlas.fill(Qt::transparent);
        QPainter p(&atlas);
        p.setRenderHint(QPainter::Antialiasing);
        for (int i = 0; i < palette.size(); ++i) {
            const bool own = i == selected;
            const QColor tint(palette[i]);
            for (int dim = 0; dim < 2; ++dim) {
                const QPointF center((dim + .5)*cell, (i + .5)*band);
                p.setOpacity(dim ? .6 : 1);
                p.setPen(Qt::NoPen);
                p.setBrush(own ? QColor("#fcfffc") : QColor("#051c2e"));
                p.drawEllipse(center,15,15);
                p.setBrush(tint);
                p.drawEllipse(center,13,13);
                for (int sector = 0; sector < 8; ++sector) {
                    p.save();
                    p.translate(scaleTile(i,sector,dim).center());
                    p.rotate(sector*45.);
                    // Bevels catch the same light along straight runs and through turns.
                    QLinearGradient cross(0,-9,0,9);
                    cross.setColorAt(0,tint.lighter(145));
                    cross.setColorAt(.42,tint);
                    cross.setColorAt(1,tint.darker(165));
                    p.setPen(QPen(own ? QColor("#e6feff") : tint.darker(172),1.25));
                    p.setBrush(cross);
                    p.drawPolygon(QPolygonF{{-11,0},{-7,-7},{-2,-9},{8,-8},{10,0},
                                             {8,8},{-2,9},{-7,7}});
                    p.setPen(Qt::NoPen);
                    p.setBrush(QColor("#80ffffff"));
                    p.drawPolygon(QPolygonF{{-7,0},{0,-4},{6,0},{0,2}});
                    p.setBrush(QColor("#430a2038"));
                    p.drawPolygon(QPolygonF{{-7,0},{0,2},{6,0},{0,5}});
                    p.restore();
                }
            }
        }
        p.setOpacity(1);
        p.setBrush(QColor("#e7b54b"));
        p.drawEllipse(QPointF(cell/2.,palette.size()*band + cell/2.),23.5,23.5);
    }

public:
    SceneTrails() : SceneStamps(cell) {
        connect(this, &QQuickItem::scaleChanged, this, &QQuickItem::update);
    }
    // The board already expands the packed path for targeting and labels.
    // Reuse it once per snapshot. Never interpolate across a map wrap.
    Q_INVOKABLE void snapshot(const QVariantList& rows, const QVariantList& old, const QStringList& colors,
                              int seat, int carrier) {
        if (colors != palette || seat != selected) {
            palette = colors;
            selected = seat;
            rebuild();
        }
        stamps.clear();
        const int columns = std::max(1, int(width()));
        auto point = [columns](int v) { return QPointF(v % columns, v / columns); };
        for (int i = 0; i < rows.size() && i < palette.size(); ++i) {
            const auto row = rows[i].toList();
            const auto path = row.value(0).toList();
            const auto last = old.value(i).toList().value(0).toList();
            const bool dim = row.value(6).toBool();
            const int y = i * band;
            for (int j = int(path.size())-1; j >= 0; --j) {
                const auto end = point(path[j].toInt());
                auto start = j < last.size() ? point(last[j].toInt()) : end;
                if (std::abs(start.x() - end.x()) >= 100 || std::abs(start.y() - end.y()) >= 100)
                    start = end;
                if (j == 0) {
                    if (i == carrier)
                        stamps.append({QRectF(0,palette.size()*band,cell,cell),start,end-start});
                    stamps.append({QRectF(dim*cell + 7,y+(band-34)/2,34,34),start,end-start});
                } else {
                    auto d = point(path[j-1].toInt())-end;
                    if (std::abs(d.x()) > columns/2.) d.rx() += d.x()<0 ? columns : -columns;
                    if (std::abs(d.y()) > height()/2.) d.ry() += d.y()<0 ? height() : -height();
                    const int sector = qRound(std::atan2(d.y(),d.x()) * 4/std::numbers::pi) & 7;
                    stamps.append({scaleTile(i,sector,dim),start,end-start});
                }
            }
        }
        update();
    }
};
void registerSceneItems() {
    qmlRegisterType<ScenePath>("Squad.Scene", 1, 0, "ScenePath");
    qmlRegisterType<SceneFrames>("Squad.Scene", 1, 0, "SceneFrames");
    qmlRegisterType<SceneFigure>("Squad.Scene", 1, 0, "SceneFigure");
    qmlRegisterType<SceneFleet>("Squad.Scene", 1, 0, "SceneFleet");
    qmlRegisterType<SceneTrails>("Squad.Scene", 1, 0, "SceneTrails");
    qmlRegisterType<SceneWeather>("Squad.Scene", 1, 0, "SceneWeather");
}
Q_COREAPP_STARTUP_FUNCTION(registerSceneItems)
} // namespace
#include "scene_batch.moc"
