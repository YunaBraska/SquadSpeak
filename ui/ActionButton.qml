import QtQuick
import QtQuick.Controls.Basic

Button {
    id: root
    property bool iconOnly: false
    property bool hints: true
    property bool primary: false
    property bool destructive: false
    readonly property color dangerInk: palette.window.hslLightness < .5 ? "#ffacac" : Theme.danger
    property string glyph: ""
    property int horizontalAlignment: Text.AlignHCenter
    property int wrapMode: Text.NoWrap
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
            id: buttonGlyph
            visible: root.glyph.length > 0
            symbol: root.glyph
            readonly property real inset: root.iconOnly ? (parent.width-width)/2
                : root.horizontalAlignment===Text.AlignHCenter ? Math.max(0,Math.floor((parent.width-parent.implicitWidth)/2)) : 0
            x: root.mirrored ? parent.width - width - inset : inset
            anchors.verticalCenter: parent.verticalCenter
            color: root.primary ? root.palette.highlightedText : root.destructive ? root.dangerInk : root.palette.windowText
        }
        Text {
            id: label
            visible: !root.iconOnly
            anchors.fill: parent
            readonly property bool withIcon: !root.iconOnly && root.glyph.length>0
            anchors.leftMargin: withIcon ? 24 + buttonGlyph.inset : 0
            anchors.rightMargin: withIcon ? buttonGlyph.inset : 0
            text: root.text
            textFormat: Text.PlainText
            font: root.font
            color: root.primary ? root.palette.highlightedText : root.destructive ? root.dangerInk : root.palette.windowText
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: root.horizontalAlignment
            wrapMode: root.wrapMode
            elide: root.wrapMode===Text.NoWrap ? Text.ElideRight : Text.ElideNone
        }
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: root.primary ? (root.down ? Qt.darker(root.palette.highlight, 1.12) : root.palette.highlight)
            : root.down || root.checked ? root.palette.button : root.hovered ? root.palette.base : root.flat ? "transparent" : root.palette.alternateBase
        border.width: root.visualFocus || root.checked ? 2 : root.flat || root.primary ? 0 : 1
        border.color: root.visualFocus || root.checked ? root.palette.highlight : root.destructive ? root.dangerInk : root.palette.mid
    }
}
