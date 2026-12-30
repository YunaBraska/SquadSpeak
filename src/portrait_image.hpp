#pragma once

#include <QCache>
#include <QDir>
#include <QImage>
#include <QImageReader>
#include <QMutex>
#include <QQuickAsyncImageProvider>
#include <QRunnable>
#include <QThreadPool>
#include <atomic>
#include <utility>

// A full portrait contains every motion and state. Keep a crowded lobby from
// serializing these large decodes on Qt's shared image loader.
class PortraitImageProvider final : public QQuickAsyncImageProvider {
    // The bundled atlases are immutable for the life of this engine. Retain
    // only small grids across view switches, never the full-resolution sheets.
    struct Thumbnails {
        QMutex mutex;
        QCache<QString, QImage> images{12 * 1024 * 1024};
    } thumbnails_;

    class Request final : public QQuickImageResponse, public QRunnable {
        const QString path_;
        const QSize requested_;
        Thumbnails* const cache_;
        std::atomic_bool cancelled_ = false;
        QImage sheet_;

    public:
        Request(QString path, QSize requested, Thumbnails* cache)
            : path_(std::move(path)), requested_(requested), cache_(cache) { setAutoDelete(false); }

        void cancel() override { cancelled_ = true; }
        void run() override {
            if (cache_ && !cancelled_) {
                QMutexLocker lock(&cache_->mutex);
                if (auto* hit = cache_->images.object(path_); hit && hit->size() == requested_) sheet_ = *hit;
            }
            if (sheet_.isNull() && !cancelled_ && !path_.isEmpty()) {
                QImageReader reader(path_, "PNG");
                if (!requested_.isEmpty()) reader.setScaledSize(requested_.boundedTo(reader.size()));
                sheet_ = reader.read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
                if (cache_ && !cancelled_ && !sheet_.isNull()) {
                    QMutexLocker lock(&cache_->mutex);
                    cache_->images.insert(path_, new QImage(sheet_), sheet_.sizeInBytes());
                }
            }
            // A thumbnail cache hit can finish before Qt has registered the
            // response. Notify on the requesting thread after registration.
            QMetaObject::invokeMethod(this, &QQuickImageResponse::finished, Qt::QueuedConnection);
        }
        QString errorString() const override {
            return sheet_.isNull() && !cancelled_ ? QStringLiteral("Portrait unavailable") : QString{};
        }
        QQuickTextureFactory* textureFactory() const override {
            return QQuickTextureFactory::textureFactoryForImage(sheet_);
        }
    };

    const QDir folder_;
    QThreadPool decoders_;

public:
    explicit PortraitImageProvider(QDir folder) : folder_(std::move(folder)) {
        decoders_.setMaxThreadCount(2);
    }

    QQuickImageResponse* requestImageResponse(const QString& id, const QSize& requested) override {
        // A Canvas keeps its previous image by URL during a size change.
        const bool thumbnail = id.startsWith("thumb/");
        const auto name = thumbnail ? id.mid(6) : id;
        const bool valid = name.endsWith(".png") && !name.contains('/') && !name.contains('\\')
            && !name.contains(':') && !name.contains(QChar::Null);
        auto* job = new Request(valid ? folder_.filePath(name) : QString{}, requested,
                                valid && thumbnail && !requested.isEmpty() ? &thumbnails_ : nullptr);
        decoders_.start(job);
        return job;
    }
};
