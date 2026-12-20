pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

// A short trail keeps recent damage visible while the solid bar shows current health.
Rectangle {
    id: bar
    required property real fraction
    required property color tint
    // A player's identity remains visible even on an almost empty health bar.
    property int player: -1
    property real zoom: 1
    property bool local: false
    property bool markLocal: local
    required property SceneMotion clock
    signal hit()
    readonly property bool damaged: level < 1
    property real previous: -1
    readonly property real inset: Math.min(1, height*.18)
    readonly property real span: Math.max(0, width-2*inset)
    readonly property real level: Math.max(0, Math.min(1, fraction))
    onLevelChanged: {
        if (previous>level && parent.visible) hit()
        previous=level
    }
    radius: height/2
    color: damaged ? "#22263c" : "transparent"
    Rectangle {
        x: bar.inset; y: bar.inset
        height: bar.height-2*bar.inset
        visible:bar.damaged
        width: bar.span*bar.level
        radius: height/2
        color: bar.tint
    }
    Rectangle {
        objectName:"playerDot"
        visible: bar.player>=0 && bar.width*bar.zoom>=20 && (bar.damaged || !bar.markLocal)
        // Draw at display resolution like the local diamond. A one-unit
        // outline in map space can cover the entire player colour on zoom.
        x:-width/2; anchors.verticalCenter:parent.verticalCenter; z:1
        width:Math.max(6,Math.min(11,bar.height*bar.zoom*1.6));height:width;radius:width/2
        scale:1/Math.max(.01,bar.zoom)
        border.color:bar.local ? "#ffffff" : "#101c2f"; border.width:1
        color:visible ? Info.playerColor(bar.player) : "transparent"
    }
    Rectangle {
        objectName:"selfMark"
        visible:bar.markLocal
        anchors.verticalCenter:parent.verticalCenter
        x:(bar.damaged ? parent.width : parent.width/2)-width/2
        // At full health a single inset diamond carries the player colour.
        width:Math.max(5,Math.min(8,bar.height*bar.zoom*1.5)); height:width; rotation:45
        scale:1/Math.max(.01,bar.zoom)
        color:bar.damaged || bar.player<0 ? "white" : Info.playerColor(bar.player)
        border.color:"#18263b"; border.width:1
    }
    Rectangle {
        id: trail
        x: bar.inset+bar.span*bar.level; y: bar.inset
        height: bar.height-2*bar.inset
        SceneMotion.Travel {
            id: damage
            clock:bar.clock; duration:360; smooth:true; animate:bar.visible
            destination:Qt.point(bar.level,0)
        }
        visible:bar.damaged && damage.cx>bar.level
        width:bar.span*Math.max(0,damage.cx-bar.level)
        color: "#ffedac"
    }
}
