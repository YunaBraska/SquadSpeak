import QtQuick
import QtQuick.Controls.Basic

ComboBox {
    id: root
    implicitHeight: Math.max(38, contentItem.implicitHeight + 16)
    implicitWidth: 180
    leftPadding: 12
    rightPadding: 34
    hoverEnabled: true
    opacity: enabled ? 1 : 0.45
    contentItem: Text {
        text: root.displayText
        textFormat: Text.PlainText
        font: root.font
        color: root.palette.windowText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    indicator: Glyph {
        x: root.width - width - 10
        y: (root.height - height) / 2
        symbol: "down"
        color: root.palette.placeholderText
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: root.down ? root.palette.button : root.palette.base
        border.color: root.activeFocus ? root.palette.highlight : root.palette.mid
    }
    delegate: ItemDelegate {
        required property int index
        width: root.width - 2
        text: root.textAt(index)
        highlighted: root.highlightedIndex === index
        contentItem: Text { text: parent.text; textFormat: Text.PlainText; font: root.font; color: root.palette.windowText; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: Theme.smallRadius; color: parent.highlighted ? root.palette.button : "transparent" }
    }
    popup: Popup {
        popupType: Popup.Item
        y: root.height + 4
        width: root.width
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 280)
        padding: 4
        background: Rectangle { radius: Theme.controlRadius; color: root.palette.alternateBase; border.color: root.palette.mid }
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: root.popup.visible ? root.delegateModel : null
            currentIndex: root.highlightedIndex
            ScrollIndicator.vertical: ScrollIndicator { }
        }
    }
}
