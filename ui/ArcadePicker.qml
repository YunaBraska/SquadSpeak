pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

Popup {
    id: root
    objectName: "arcadePicker"
    required property var available
    required property string language
    readonly property var choices: Info.games.filter(id => available.includes(id))
    signal selected(var config)
    function invite(id) {
        const sizes = Info.sizes(id)
        const n = Math.min(4, sizes[sizes.length-1])
        selected({game:id, capacity:n, teams:id==="echo"?1:["storm","cloud","elements","relic","neon","forest","draw","word"].includes(id)?2:n,
                  duration:150, language:root.language})
        close()
    }
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(650,parent.width-18)
    height: Math.min(parent.height-24, cards.implicitHeight+header.implicitHeight+padding*2+8)
    modal: true
    padding: 14
    background: Rectangle { color: Theme.surface; border.color: Theme.border; radius: 18 }
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            id: header
            Label { text: qsTranslate("ArcadeInfo", "Arcade"); color: Theme.text; font.bold: true; font.pixelSize: Theme.fontSize(22); Layout.fillWidth: true }
            ActionButton { text: qsTranslate("Channels","Close"); iconOnly: true; glyph: "close"; flat: true; onClicked: root.close() }
        }
        Flickable {
            id: scroll
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentHeight: cards.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            Grid {
                id: cards
                width: scroll.width - 8; spacing: 8; columns: width < 470 ? 2 : 3
                Repeater {
                    model: root.choices
                    Button {
                        id: option
                        required property string modelData
                        objectName: "pick_"+modelData
                        width: (cards.width-(cards.columns-1)*cards.spacing)/cards.columns; height: Math.min(118, Math.max(92, Math.floor((root.parent.height-150)/Math.ceil(root.choices.length/cards.columns))))
                        padding: 3; text: Info.title(modelData)
                        onClicked: root.invite(modelData)
                        background: Rectangle {
                            color: Theme.raised; radius: 10
                            border.width: 2
                            border.color: option.activeFocus ? Theme.accent : option.hovered ? Theme.border : "transparent"
                        }
                        contentItem: ColumnLayout {
                            spacing: 2
                            ArcadeBanner { gameId: option.modelData; Layout.fillWidth: true; Layout.fillHeight: true }
                            Label {
                                text: option.text; font.bold: true; color: Theme.text
                                Layout.fillWidth: true; Layout.bottomMargin: 3
                                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                                maximumLineCount: 2; elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
