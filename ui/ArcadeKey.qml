import QtQuick
import QtQuick.Templates as T

// Background for a command, never a board tile. A selected tool stays
// depressed after release. Focus remains distinct from selection.
Rectangle {
    id: face
    required property T.AbstractButton control
    property color surface: "#193444"
    property color ink: "#92e5de"
    property bool selected: false
    property bool filled: false
    readonly property bool lit: control.enabled && (selected || control.hovered)
    // Submitted orders keep their dark label while input is locked.
    readonly property color pigment: filled ? (control.enabled ? ink : Qt.tint(ink, "#40101d2a"))
        : !control.enabled ? Qt.tint(surface, "#32101d2a")
        : Qt.tint(surface, Qt.alpha(ink, selected ? .21 : lit ? .13 : 0))
    // Keep the hit area fixed while the cap moves into the board.
    scale: control.down ? .95 : 1
    Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutQuad } }
    radius: Math.min(Theme.controlRadius, height / 4)
    border.width: control.visualFocus || (selected && !filled) ? 2 : 1
    border.color: control.visualFocus ? (filled ? "#172b40" : "#ffffff") :
                  lit || (control.enabled && filled) ? ink : Qt.tint(surface,Qt.alpha(ink,.3))
    gradient: Gradient {
        // The narrow lit lip and foot give a key a direction of travel.
        // Keep the label area flat, including on short landscape buttons.
        GradientStop { position: 0; color: face.control.down ? Qt.darker(face.pigment,1.45)
            : Qt.tint(face.pigment,face.control.enabled ? "#3dffffff" : "#10ffffff") }
        GradientStop { position: .1; color: Qt.lighter(face.pigment,face.control.down ? .9 : 1.15) }
        GradientStop { position: .82; color: face.pigment }
        GradientStop { position: .94; color: Qt.darker(face.pigment,face.control.down ? 1 : 1.24) }
        GradientStop { position: 1; color: Qt.darker(face.pigment,face.control.down ? 1 : 1.62) }
    }
    Rectangle {
        visible: face.control.enabled && face.selected && !face.filled
        anchors.horizontalCenter: parent.horizontalCenter
        y: 1
        radius: 2; width: Math.min(28,parent.width*.42); height: 3
        color: face.ink
    }
}
