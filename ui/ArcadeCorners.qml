import QtQuick

// A clipped parent shows only the four inner corners of the border.
// No offscreen texture or per-frame mask is needed on software or GPU.
Rectangle {
    anchors.fill: parent; anchors.margins: -border.width
    z: 10; color: "transparent"
    border.width: Theme.controlRadius; border.color: Theme.surface
    radius: 2*border.width
}
