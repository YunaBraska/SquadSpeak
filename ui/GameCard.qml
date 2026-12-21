import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

Rectangle {
    id: root
    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true
    required property var game
    required property string identity
    property bool canJoin: false
    property bool compact: false
    signal actionRequested(string action, var selection)
    signal openRequested()
    signal dismissRequested()
    readonly property var players: game.players || []
    readonly property bool participant: players.some(p => p.id === identity)
    color: root.palette.button
    radius: Theme.panelRadius
    implicitHeight: content.implicitHeight + 20

    ColumnLayout {
        id: content
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        spacing: 8

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 50 : root.game.arcade ? 78 : 52

            ArcadeBanner {
                surround: root.color
                anchors.fill: parent
                visible: !!root.game.arcade
                gameId: root.game.game || ""
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#e0161d30" }
                        GradientStop { position: .57; color: "#78161d30" }
                        GradientStop { position: 1; color: "#26161d30" }
                    }
                }
            }
            ElementsIcon {
                visible: !root.game.arcade
                width: 52; height: 52
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                anchors.left: parent.left
                anchors.leftMargin: root.game.arcade ? 10 : 60
                anchors.right: seats.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: root.game.arcade ? Info.title(root.game.game) : qsTr("Elements")
                textFormat: Text.PlainText
                color: root.game.arcade ? "#fff6dc" : root.palette.windowText
                font.bold: true
                font.pixelSize: Theme.fontSize(17)
                elide: Text.ElideRight
            }
            Rectangle {
                id: seats
                anchors.right: parent.right
                anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                width: seatLabel.implicitWidth + 14
                height: seatLabel.implicitHeight + 8
                radius: height / 2
                color: root.game.arcade ? "#d024283c" : root.palette.alternateBase
                border.color: root.game.arcade ? "#8cdbb885" : root.palette.mid
                Label {
                    id: seatLabel
                    anchors.centerIn: parent
                    text: root.players.length + "/" + root.game.capacity
                    color: root.game.arcade ? "#fff0c1" : root.palette.placeholderText
                    font.bold: true
                    font.pixelSize: Theme.fontSize(12)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Invited by %1").arg((root.players[0] || {}).name || "")
                textFormat: Text.PlainText
                color: root.palette.placeholderText
                wrapMode: Text.Wrap
                maximumLineCount: 2; elide: Text.ElideRight
                Layout.minimumWidth: 0; Layout.fillWidth: true
            }
            ActionButton {
                objectName: "gameJoin"
                text: qsTr("Join")
                primary: true
                visible: !root.participant && root.game.phase === "waiting" && root.players.length < root.game.capacity
                enabled: root.canJoin
                onClicked: root.actionRequested("join", {id: root.game.id, round: root.game.round})
            }
            ActionButton {
                objectName: "gameDismiss"
                text: qsTranslate("Channels","Close")
                glyph: "close"; iconOnly: true; flat: true
                visible: !root.participant && root.game.phase === "waiting"
                onClicked: root.dismissRequested()
            }
            ActionButton {
                objectName: "gameOpen"
                text: qsTr("Open")
                primary: true
                visible: root.participant && root.game.phase === "waiting"
                onClicked: root.openRequested()
            }
        }
    }
}
