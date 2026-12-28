pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

VoiceAvatar {
    id: root
    required property var pane
    required property int seat
    property bool confirmed: false
    property var focusBoard: null
    property bool showGain: false
    property int displayedScore: showGain && mine ? (player.score ?? 0) : 0
    property bool turnMarker: false
    // Simultaneous planning highlights only our outstanding choice. A
    // pennant is reserved for the one player acting on behalf of everyone.
    property bool planning: false
    SceneMotion.TurnLight {
        objectName:"decisionLight_"+root.seat
        portrait:true
        visible:root.turnMarker || (root.planning && root.mine && !root.confirmed && root.pane.game.phase==="playing")
    }
    SceneMotion.TurnMarker { objectName:"turnRing_"+root.objectName; visible:root.turnMarker }
    readonly property bool mine: !!identity && identity===pane.identity && pane.playing && pane.game.phase!=="waiting"
    readonly property bool highlighted: !!focusBoard && focusBoard.highlightedSeat===seat
    HoverHandler {
        enabled: !!root.focusBoard
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
        blocking: false
        onHoveredChanged: {
            if (!root.focusBoard) return
            if (hovered) root.focusBoard.hoveredPortrait=root
            else if (root.focusBoard.hoveredPortrait===root) root.focusBoard.hoveredPortrait=null
        }
    }
    TapHandler {
        enabled: !!root.focusBoard
        onTapped: root.focusBoard.highlight(root.seat)
    }
    Rectangle {
        objectName:"selfRing"
        visible:root.mine
        anchors.fill:parent; anchors.margins:-1
        z:2; radius:width/2; color:"transparent"
        border.color:"white"; border.width:2
    }
    // Inspection is independent of ownership and the active turn.
    Loader {
        active:root.highlighted && root.visible
        anchors.fill:parent; anchors.margins:-3; z:3
        sourceComponent: SceneMotion.Focus {}
    }
    // Only the local portrait needs a score observer. A reconnect establishes
    // the starting value, so a snapshot never replays past contributions.
    Loader {
        active:root.visible && root.mine && root.showGain
        anchors.horizontalCenter:parent.horizontalCenter; y:root.height*.63; z:6
        sourceComponent: SceneMotion.Change {
            objectName: "arcadeGain_"+root.seat
            value:root.displayedScore
            font.pixelSize:Math.min(16,Math.max(11,root.width*.48))
        }
    }
    readonly property var player: pane.players[seat] || ({})
    // A score update replaces the player row, not the speaker. Only a
    // change of control or identity needs a new profile and level binding.
    readonly property bool automated: !!player.computer
    readonly property var profile: automated ? ({}) : pane.member(identity)
    objectName: "arcadeAvatar_" + seat
    identity: player.id || ""
    name: player.name || ""
    avatar: automated ? (pane.botPortraits[seat] || "mossling") : pane.avatar(identity)
    circular: true
    animated: pane.animatedAvatars && visible
    // The speech indicator must expire even when the portrait uses a still frame.
    animationTime: visible ? pane.animationTime : 0
    level: automated || !visible ? 0 : pane.memberLevel(identity)
    available: profile.available !== false
    online: profile.online !== false
    muted: !!profile.muted; deafened: !!profile.deafened; sleeping: !!profile.sleeping
    music: !!profile.music; provider: profile.provider || ""
    Rectangle {
        objectName: "readyMark_"+root.seat
        visible: root.confirmed
        anchors.right: parent.right; anchors.bottom: parent.bottom; z: 5
        width: Math.max(11,root.width*.4); height: width; radius: width/2
        color: "#99ffca"; border.color: "#103638"
        Accessible.role: Accessible.StaticText
        Accessible.name: root.name+" · "+qsTranslate("ForestBoard","Ready")
        Glyph { anchors.fill: parent; anchors.margins: 1; symbol: "check"; color: "#103638" }
    }
    Rectangle {
        objectName: "playerRing_"+root.seat
        anchors.fill: parent; radius: width/2; z: -1
        color: "#182036"
        border.width: Math.max(2,width*.073)
        border.color: Info.playerColor(root.seat)
        Rectangle {
            visible: root.speaking
            anchors.fill: parent; anchors.margins: -2
            color: "transparent"; radius: width/2
            border.width: 2; border.color: "#92ffbc"
        }
    }
}
