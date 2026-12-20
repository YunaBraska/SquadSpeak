import QtQuick
import QtQuick.Controls.Basic

Button {
    id: root
    property bool iconOnly: false
    property bool hints: true
    property bool primary: false
    property bool destructive: false
    property string glyph: ""
    property int horizontalAlignment: Text.AlignHCenter
    implicitHeight: Math.max(36, contentItem.implicitHeight + 16)
    implicitWidth: iconOnly ? 36 : Math.max(36, label.implicitWidth + (glyph.length > 0 ? 24 : 0) + 24)
    padding: 10
    spacing: 8
    hoverEnabled: true
    Accessible.name: text
    TextToolTip {
        objectName: "actionTooltip"
        parent: root; text: root.Accessible.name
        visible: root.hints && root.iconOnly && (root.hovered || root.visualFocus) && !!text
    }
    opacity: enabled ? 1 : 0.45
    contentItem: Item {
        implicitWidth: root.iconOnly ? 18 : label.implicitWidth + (root.glyph.length > 0 ? 24 : 0)
        implicitHeight: root.iconOnly ? 20 : Math.max(20, label.implicitHeight)
        Glyph {
            visible: root.glyph.length > 0
            symbol: root.glyph
            x: root.mirrored && !root.iconOnly ? parent.width - width : 0
            anchors.horizontalCenter: root.iconOnly ? parent.horizontalCenter : undefined
            anchors.verticalCenter: parent.verticalCenter
            color: root.primary ? Theme.accentText : root.destructive ? Theme.danger : Theme.text
        }
        Text {
            id: label
            visible: !root.iconOnly
            anchors.fill: parent
            anchors.leftMargin: root.glyph.length > 0 ? 24 : 0
            text: root.text
            textFormat: Text.PlainText
            font: root.font
            color: root.primary ? Theme.accentText : root.destructive ? Theme.danger : Theme.text
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: root.horizontalAlignment
            elide: Text.ElideRight
        }
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: root.primary ? (root.down ? Qt.darker(Theme.accent, 1.12) : Theme.accent)
            : root.down || root.checked ? Theme.raised : root.hovered ? Theme.input : root.flat ? "transparent" : Theme.surface
        border.width: root.visualFocus || root.checked ? 2 : root.flat || root.primary ? 0 : 1
        border.color: root.visualFocus || root.checked ? Theme.accent : root.destructive ? Theme.danger : Theme.border
    }
}
