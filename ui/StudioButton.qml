import QtQuick

ActionButton {
    hints: false
    property alias picked: button.checked
    property alias quiet: button.flat
    id: button
    iconOnly: !!glyph
    implicitWidth: Math.max(39, contentItem.implicitWidth + 16)
    implicitHeight: 38
    padding: 3
    font.pixelSize: 16
    Accessible.checked: checked
}
