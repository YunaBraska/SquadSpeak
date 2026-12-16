pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

VoiceAvatar {
    id: root
    required property var pane
    required property int seat
    property bool confirmed: false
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
