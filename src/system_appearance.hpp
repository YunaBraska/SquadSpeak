#pragma once

#include <QQmlPropertyMap>

class SystemAppearance final : public QQmlPropertyMap {
public:
    SystemAppearance() : QQmlPropertyMap(this, nullptr) {}
};

// Always track text size. Smoke tests disable reduced motion for the lifetime of the map.
void observeSystemAppearance(QQmlPropertyMap& appearance, bool followSystemMotion);
