#pragma once

class QQmlPropertyMap;

// Always track text size. Smoke tests disable reduced motion for the lifetime of the map.
void observeSystemAppearance(QQmlPropertyMap& appearance, bool followSystemMotion);
