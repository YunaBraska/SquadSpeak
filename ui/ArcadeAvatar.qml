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
    property bool turnMarker: false
    Rectangle {
        anchors.fill: parent; anchors.margins:-3;visible:root.turnMarker
        border.color:"#ffdc76";border.width:3;radius:width/2;color:"transparent";z:10
        // A drawn pennant has the same outline on desktop and on phones,
        // independent of the installed symbol fonts.
        Loader {
            active:root.turnMarker && root.visible
            anchors.right:parent.right;anchors.top:parent.top;anchors.topMargin:-3
            width:Math.min(23,Math.max(14,parent.width*.42));height:width
            sourceComponent: Canvas {
                onPaint:{
                    const c=getContext("2d");c.reset();c.scale(width/20,height/20)
                    c.beginPath();c.moveTo(2,2);c.lineTo(10,4);c.lineTo(18,2);c.lineTo(10,18);c.closePath()
                    c.lineWidth=2;c.strokeStyle="#181730";c.fillStyle="#ffc64a";c.fill();c.stroke()
                    c.beginPath();c.moveTo(4,4);c.lineTo(10,6);c.lineTo(10,14);c.closePath()
                    c.fillStyle="#fff6b8";c.fill()
                }
                SequentialAnimation on scale {
                    running:!Theme.reducedMotion
                    loops:2
                    NumberAnimation{to:1.26;duration:540;easing.type:Easing.InOutSine}
                    NumberAnimation{to:1;duration:540;easing.type:Easing.InOutSine}
                }
            }
        }
    }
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
        visible:root.mine || root.highlighted
        anchors.fill:parent; anchors.margins:root.highlighted ? -3 : -1
        z:2; radius:width/2; color:"transparent"
        border.color:root.highlighted ? "#ffdf74" : "white"; border.width:2
    }
    // Only the local portrait needs a score observer. A reconnect establishes
    // the starting value, so a snapshot never replays past contributions.
    Loader {
        active:root.visible && root.mine && root.showGain
        anchors.horizontalCenter:parent.horizontalCenter; y:root.height*.63; z:6
        sourceComponent: SceneMotion.Change {
            value:root.player.score ?? 0
            font.pixelSize:Math.min(16,Math.max(11,root.width*.48))
        }
    }
    readonly property var player: pane.players[seat] || ({})
    readonly property var profile: player.computer ? ({}) : pane.member(identity)
    objectName: "arcadeAvatar_" + seat
    identity: player.id || ""
    name: player.name || ""
    avatar: player.computer ? pane.voice.avatars[(seat * 7 + 2) % pane.voice.avatars.length] : pane.avatar(identity)
    circular: true
    animated: pane.animatedAvatars && visible
    // The speech indicator must expire even when the portrait uses a still frame.
    animationTime: visible ? pane.animationTime : 0
    level: player.computer || !visible ? 0 : pane.memberLevel(identity)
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
