pragma ComponentBehavior: Bound
import QtQuick

// Shared rim, focus and press feedback. Content and input stay with each game.
Rectangle {
    id: face
    required property bool marked
    required property bool lit
    required property bool down
    required property color ink
    property color rim: "#d8aa6d"
    radius: Math.min(10,width*.09)
    color: marked ? "#ffe594" : lit ? "#fff8d3" : rim
    scale: down && !Theme.reducedMotion ? .965 : 1
    Behavior on scale { NumberAnimation { duration: 95 } }
    Rectangle {
        anchors.fill: parent; anchors.margins: face.lit || face.marked ? 2.5 : 1
        radius: Math.max(0,face.radius-1)
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(face.ink,face.lit ? 1.65 : 1.28) }
            GradientStop { position: 1; color: Qt.darker(face.ink,1.22) }
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: 3
            radius: Math.max(0,face.radius-3); color:"transparent"; border.color: "#56ffe5ad"
        }
    }
}
