pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import "ArcadeFigures.js" as Figures

SceneFigure {
    id: root
    required property int kind
    property color ink: "#70c6e8"
    property string styleName: "frontier"
    property bool moving: false
    property int strideFrame: -1
    property real preparation: 0
    property bool mirrored: false
    property bool upgraded: false
    property SceneMotion clock
    property int actorId: 0
    property real zoom: 1
    property double hitAt: 0
    property double swingAt: 0
    readonly property int hitDuration: 340
    readonly property int swingDuration: 510
    // Close combat has already wound up on approach. Ranged actions start
    // here and release their projectile at the contact pose.
    readonly property int releaseTime: clock ? clock.releaseTime : 0
    property bool contactOnly: false
    readonly property real recoil: hitAt && visible && clock ? 1-clock.fraction(hitAt,hitDuration) : 0
    readonly property real thrust: swingAt && visible && clock ?
        (1-clock.fraction(swingAt,contactOnly ? swingDuration-releaseTime : swingDuration)) *
        (contactOnly ? 1-releaseTime/swingDuration : 1) : 0
    readonly property bool effectRunning: recoil>0 || thrust>0
    // A hit interrupts the swing. Hold the contact pose briefly, then ease back
    // to the planted foot. The simulation and player input keep running.
    impulse: {
        if (Theme.reducedMotion) return 0
        if (recoil>0) return -Math.min(.7,1.25*recoil*recoil)
        if (!thrust) return clock?.travelActive ? -.6*preparation : 0
        const weight=styleName==="frontier" && kind===6 ? .18 : styleName==="cloud" && !kind ? .42 : .73
        if (thrust>.8) return -.42*weight
        if (thrust>.64) return weight*(-.42+1.42*(.8-thrust)/.16)
        return weight*Math.min(1,4*thrust*thrust)
    }
    opacity: 1-.28*recoil
    readonly property real extent: Math.min(width,height)*zoom*Screen.devicePixelRatio
    // Choose a resolution bucket only when the projected size changes enough.
    // Mirroring, travel, damage and personal phase never duplicate the strip.
    pixels: extent<=48 ? (GraphicsInfo.api===GraphicsInfo.Software
                          ? Math.max(32,Math.ceil(extent/4)*4) : 48)
                       : extent<=80 ? 80 : extent<=112 ? 112 : 144
    design: styleName+"/"+kind+"/"+ink+"/"+Number(upgraded)
    // 0 idle, 1..8 walk, 9 recoil, 10..12 wind-up, contact and recovery.
    poses: !clock ? 1 : styleName==="forest" ? 10 : 13
    lighting: !clock ? 0 : mirrored && clock.figureLight!==4 ? -clock.figureLight : clock.figureLight
    reflected: mirrored
    frame: {
        if (!visible || !clock?.travelActive) return 0
        if (recoil>.18) return 9
        if (thrust>.74 || (!thrust && preparation>.72)) return 10
        if (thrust>.42) return 11
        if (thrust>.1) return 12
        return moving ? 1+(((strideFrame>=0 ? strideFrame : clock.stepFrame)+actorId*3)&7) : 0
    }
    onPaintPose: (brush,index)=>Figures.paint(brush,kind,ink,styleName,index>0 && index<9,upgraded,
                                              index<9 && index ? (index-1)*Math.PI/4 : 0,true,index,lighting)

    function hit() {
        if (visible && clock) {
            hitAt=clock.animateFor(hitDuration)
            swingAt=0
        }
    }
    function strike(prepared=false) {
        if (!visible || !clock) return
        contactOnly=prepared
        swingAt=clock.animateFor(prepared ? swingDuration-releaseTime : swingDuration)
    }
    function settle() {
        if (!effectRunning) { hitAt=0; swingAt=0 }
    }
    onEffectRunningChanged: if (!effectRunning) Qt.callLater(settle)
}
