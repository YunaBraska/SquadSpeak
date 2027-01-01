#include "ios_accessibility.hpp"

#include <QAccessible>
#include <QWindow>
#include <private/qguiapplication_p.h>
#include <qpa/qplatformaccessibility.h>
#include <qpa/qplatformintegration.h>

namespace {
void dispatch(QAccessibleEvent* event) {
    auto* integration = QGuiApplicationPrivate::platformIntegration();
    auto* bridge = integration ? integration->accessibility() : nullptr;
    if (!bridge || !bridge->isActive()) return;

    // Qt Quick announces delegates during construction and destruction. UIKit
    // needs a live interface and a native view to host a VoiceOver element.
    auto* item = event->accessibleInterface();
    if (!item || !item->isValid()) return;
    switch (event->type()) {
    case QAccessible::NameChanged:
    case QAccessible::DescriptionChanged:
    case QAccessible::ValueChanged:
    case QAccessible::StateChanged:
    case QAccessible::Focus:
        while (item && !item->window()) item = item->parent();
        if (!item || !item->window()->handle()) return;
        break;
    default:
        break;
    }
    bridge->notifyAccessibilityUpdate(event);
}
}

void connectIosAccessibility() {
    // Preserve other accessibility clients if the embedding app has one.
    if (const auto previous = QAccessible::installUpdateHandler(dispatch))
        QAccessible::installUpdateHandler(previous);
}
