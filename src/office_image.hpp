#pragma once

#include <QImage>
#include <QQuickImageProvider>

// Qt 6.12.1's data: loader can orphan a texture when a room disappears mid-decode.
// The provider path checks cancellation before creating the texture.
class OfficeImageProvider final : public QQuickImageProvider {
public:
    OfficeImageProvider() : QQuickImageProvider(Image, ForceAsynchronousImageLoading) {}

    QImage requestImage(const QString& id, QSize* size, const QSize&) override {
        constexpr auto prefix = QLatin1StringView("data:image/png;base64,");
        if (!id.startsWith(prefix)) return {};
        const auto png = QByteArray::fromBase64(QStringView(id).sliced(prefix.size()).toLatin1(),
                                                QByteArray::AbortOnBase64DecodingErrors);
        const auto image = QImage::fromData(png, "PNG");
        if (size) *size = image.size();
        return image;
    }
};
