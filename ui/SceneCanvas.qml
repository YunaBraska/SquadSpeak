import QtQuick

Canvas {
    // Detach while Canvas can still release its scene graph texture.
    // QQuickItem's base destructor cannot dispatch back to Canvas.
    Component.onDestruction: if (Window.window && parent) parent = Theme.detached
}
