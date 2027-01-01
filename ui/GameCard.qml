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
    property bool overlay: false
    property bool folded: false
    readonly property bool artwork: !!game.arcade && !folded
    property bool inlineActions: false
    readonly property string inviter: qsTr("Invited by %1").arg((players[0] || {}).name || "")
    readonly property int inset: inlineActions ? 4 : 10
    signal actionRequested(string action, var selection)
    signal openRequested()
    signal dismissRequested()
    readonly property var players: game.players || []
    readonly property bool participant: players.some(p => p.id === identity)
    color: root.inlineActions && !root.overlay ? "transparent" : root.palette.button
    radius: Theme.panelRadius
    implicitHeight: content.implicitHeight + 2 * inset

    GridLayout {
        id: content
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.inset }
        columns: root.inlineActions ? 2 : 1
        columnSpacing: 4; rowSpacing: 8

        Item {
            id: banner
            readonly property bool narrow: root.inlineActions && width<180
            Layout.fillWidth: true
            Layout.preferredHeight: root.inlineActions ? Math.max(52,caption.implicitHeight+8) : root.game.arcade ? 78 : 52

            ArcadeBanner {
                surround: root.inlineActions ? root.palette.alternateBase : root.color
                anchors.fill: parent
                visible: root.artwork
                gameId: root.artwork ? root.game.game : ""
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#e0161d30" }
                        GradientStop { position: .57; color: banner.narrow ? "#b0161d30" : "#78161d30" }
                        GradientStop { position: 1; color: banner.narrow ? "#90161d30" : "#26161d30" }
                    }
                }
            }
            ElementsIcon {
                visible: !root.game.arcade && !root.folded && !banner.narrow
                width: 52; height: 52
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            }
            Column {
                id: caption
                anchors.left: parent.left
                anchors.leftMargin: banner.narrow || root.folded ? 6 : root.game.arcade ? 10 : 60
                anchors.right: banner.narrow ? parent.right : seats.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    id: gameTitle
                    objectName: "gameInvitationTitle"
                    width: parent.width
                    text: root.game.arcade ? Info.title(root.game.game) : qsTr("Elements")
                    textFormat: Text.PlainText
                    color: root.artwork ? "#fff6dc" : root.palette.windowText
                    font.bold: true
                    font.pixelSize: Theme.fontSize(root.inlineActions ? 15 : 17)
                    fontSizeMode: banner.narrow ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: Theme.fontSize(12)
                    elide: Text.ElideRight
                }
                Label {
                    id: hostName
                    visible: root.inlineActions
                    width: Math.max(0,parent.width - (banner.narrow ? seats.width+3 : 0))
                    text: root.players[0]?.name || ""
                    Accessible.name: root.inviter
                    textFormat: Text.PlainText
                    color: root.artwork ? "white" : root.palette.windowText
                    font.pixelSize: Theme.fontSize(12)
                    elide: Text.ElideRight
                }
            }
            Rectangle {
                id: seats
                anchors.right: parent.right
                anchors.rightMargin: 5
                y: (banner.narrow ? caption.y+hostName.y+hostName.height/2 : parent.height/2)-height/2
                width: seatLabel.implicitWidth + (banner.narrow ? 6 : 14)
                height: seatLabel.implicitHeight + (banner.narrow ? 2 : 8)
                radius: height / 2
                color: root.artwork ? "#d024283c" : root.palette.alternateBase
                border.color: root.artwork ? "#8cdbb885" : root.palette.mid
                Label {
                    id: seatLabel
                    anchors.centerIn: parent
                    text: root.players.length + "/" + root.game.capacity
                    color: root.artwork ? "#fff0c1" : root.palette.placeholderText
                    font.bold: true
                    font.pixelSize: Theme.fontSize(12)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: !root.inlineActions
            spacing: 4
            Label {
                visible: !root.inlineActions
                text: root.inviter
                textFormat: Text.PlainText
                color: root.palette.placeholderText
                wrapMode: Text.Wrap
                maximumLineCount: 2; elide: Text.ElideRight
                Layout.minimumWidth: 0; Layout.fillWidth: true
            }
            ActionButton {
                objectName: "gameJoin"
                Layout.minimumHeight: 44; Layout.minimumWidth: 44
                iconOnly: root.inlineActions && root.width < 330
                glyph: iconOnly ? "play" : ""
                text: qsTr("Join")
                Accessible.description: gameTitle.text + " · " + root.inviter
                primary: true
                visible: !root.participant && root.game.phase === "waiting" && root.players.length < root.game.capacity
                enabled: root.canJoin
                onClicked: root.actionRequested("join", {id: root.game.id, round: root.game.round})
            }
            ActionButton {
                objectName: "gameDismiss"
                Layout.minimumHeight: 44; Layout.minimumWidth: 44
                text: qsTranslate("Channels","Close")
                glyph: "close"; iconOnly: true; flat: true
                visible: !root.folded && !root.participant && root.game.phase === "waiting"
                onClicked: root.dismissRequested()
            }
            ActionButton {
                objectName: "gameOpen"
                Layout.minimumHeight: 44; Layout.minimumWidth: 44
                iconOnly: root.inlineActions && root.width < 330
                glyph: iconOnly ? "play" : ""
                text: qsTr("Open")
                primary: true
                visible: root.participant && root.game.phase === "waiting"
                onClicked: root.openRequested()
            }
        }
    }
}
