#pragma once

#include <QDir>
#include <QImage>
#include <QImageReader>
#include <QQuickAsyncImageProvider>
#include <QRunnable>
#include <QThreadPool>
#include <atomic>
#include <utility>

// A full portrait contains every motion and state. Keep a crowded lobby from
// serializing these large decodes on Qt's shared image loader.
class PortraitImageProvider final : public QQuickAsyncImageProvider {
    class Request final : public QQuickImageResponse, public QRunnable {
        const QString path_;
        const QSize requested_;
        std::atomic_bool cancelled_ = false;
        QImage sheet_;

    public:
        Request(QString path, QSize requested) : path_(std::move(path)), requested_(requested) { setAutoDelete(false); }

        void cancel() override { cancelled_ = true; }
        void run() override {
            if (!cancelled_ && !path_.isEmpty()) {
                QImageReader reader(path_, "PNG");
                if (!requested_.isEmpty()) reader.setScaledSize(requested_.boundedTo(reader.size()));
                sheet_ = reader.read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
            }
            emit finished();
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
        const auto name = id.startsWith("thumb/") ? id.mid(6) : id;
        const bool valid = name.endsWith(".png") && !name.contains('/') && !name.contains('\\')
            && !name.contains(':') && !name.contains(QChar::Null);
        auto* job = new Request(valid ? folder_.filePath(name) : QString{}, requested);
        decoders_.start(job);
        return job;
    }
};
