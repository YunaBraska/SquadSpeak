#pragma once

#include <QDir>
#include <QImage>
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
        std::atomic_bool cancelled_ = false;
        QImage sheet_;

    public:
        explicit Request(QString path) : path_(std::move(path)) { setAutoDelete(false); }

        void cancel() override { cancelled_ = true; }
        void run() override {
            if (!cancelled_ && !path_.isEmpty())
                sheet_ = QImage(path_, "PNG").convertToFormat(QImage::Format_ARGB32_Premultiplied);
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

    QQuickImageResponse* requestImageResponse(const QString& id, const QSize&) override {
        const bool valid = id.endsWith(".png") && !id.contains('/') && !id.contains('\\')
            && !id.contains(':') && !id.contains(QChar::Null);
        auto* job = new Request(valid ? folder_.filePath(id) : QString{});
        decoders_.start(job);
        return job;
    }
};
