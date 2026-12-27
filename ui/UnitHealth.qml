pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

// A short trail keeps recent damage visible while the solid bar shows current health.
Item {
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
    readonly property real level: Math.max(0, Math.min(1, fraction))
    // Armour can absorb a blow while the health strip still reads 100%.
    onFractionChanged: {
        if (previous>fraction && parent.visible) hit()
        previous=fraction
    }
    // At village zoom the whole strip can be less than one map pixel tall.
    // Rasterise at display size so rounding a map pixel cannot hide the next rank.
    Rectangle {
        id: strip
        readonly property real inset: Math.min(1,height*.18)
        readonly property real span: Math.max(0,width-2*inset)
        visible:bar.damaged
        transformOrigin:Item.TopLeft
        scale:1/Math.max(.01,bar.zoom)
        width:bar.width/scale;height:bar.height/scale
        radius: height/2
        color: "#22263c"
        Rectangle {
            x:strip.inset; y:strip.inset
            width:strip.span*bar.level; height:strip.height-2*strip.inset
            radius:height/2
            color:bar.tint
        }
        Rectangle {
            x:strip.inset+strip.span*bar.level; y:strip.inset
            height:strip.height-2*strip.inset
            SceneMotion.Travel {
                id:damage
                clock:bar.clock; duration:360; smooth:true; animate:bar.visible
                destination:Qt.point(bar.level,0)
            }
            visible:damage.cx>bar.level
            width:strip.span*Math.max(0,damage.cx-bar.level)
            color:"#ffedac"
        }
    }
    Rectangle {
        objectName:"playerDot"
        visible: bar.player>=0 && (bar.markLocal || bar.width*bar.zoom>=20)
        // One player-colour dot. At full health the local dot sits under the unit.
        x:(bar.markLocal && !bar.damaged ? parent.width/2 : 0)-width/2
        anchors.verticalCenter:parent.verticalCenter; z:1
        width:Math.max(6,Math.min(11,bar.height*bar.zoom*1.6));height:width;radius:width/2
        scale:1/Math.max(.01,bar.zoom)
        border.color:bar.local ? "#ffdf80" : "#101c2f"; border.width:bar.markLocal ? 1.5 : 1
        color:visible ? Info.playerColor(bar.player) : "transparent"
    }
}
