pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

StudioButton {
    id: picker
    required property Component preview
    property int value: -1
    property string previewName: ""
    quiet: true
    implicitHeight: Math.max(Theme.touchTarget, caption.implicitHeight+12)
    implicitWidth: 160
    background: Rectangle {
        color: picker.down || picker.hovered ? Theme.raised : "transparent"
        radius: Theme.controlRadius
        border.width: picker.visualFocus ? 1 : 0
        border.color: Theme.accent
        Rectangle { width: parent.width; height: 1; color: Theme.border; opacity: .46 }
    }
    contentItem: RowLayout {
        spacing: 7
        Glyph {
            visible: !!picker.glyph
            symbol: picker.glyph
            color: picker.picked ? Theme.accent : Theme.muted
        }
        Label {
            id: caption
            text: picker.text
            color: picker.picked ? Theme.accent : Theme.text
            font.weight: picker.picked ? Font.DemiBold : Font.Normal
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        Loader {
            objectName: picker.previewName
            readonly property int value: picker.value
            Layout.preferredWidth: 50
            Layout.preferredHeight: Math.min(42, picker.height-4)
            active: picker.visible
            sourceComponent: picker.preview
        }
        Text {
            text: "›"
            rotation: picker.picked ? 90 : picker.mirrored ? 180 : 0
            font.pixelSize: 24
            color: picker.picked ? Theme.accent : Theme.muted
            horizontalAlignment: Text.AlignHCenter
            Layout.preferredWidth: 19
        }
    }
}
