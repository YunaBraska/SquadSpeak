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
    readonly property real swingMs: !swingAt || !clock?.travelActive ? swingDuration :
        Math.min(swingDuration,Math.max(0,clock.frameTime-swingAt)+(contactOnly ? releaseTime : 0))
    readonly property real thrust: 1-swingMs/swingDuration
    readonly property bool effectRunning: recoil>0 || thrust>0
    // A hit interrupts the swing. Hold the contact pose briefly, then ease back
    // to the planted foot. The simulation and player input keep running.
    impulse: {
        if (Theme.reducedMotion) return 0
        if (recoil>0) return -Math.min(.7,1.25*recoil*recoil)
        if (!thrust) return clock?.travelActive ? -.6*preparation : 0
        const planted=styleName==="frontier" ? kind>=3 : styleName==="cloud" && !kind
        const heavy=kind===2
        const weight=planted ? .2 : heavy ? .92 : .66
        if (swingMs<releaseTime) {
            const windup=swingMs/releaseTime
            if (planted) return -.22*windup
            const lunge=Math.max(0,(windup-.64)/.36)
            return weight*(1.4*lunge*lunge-.4*windup)
        }
        const settle=Math.min(1,thrust*swingDuration/(swingDuration-releaseTime-65))
        return weight*settle*settle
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
        if (swingMs<releaseTime || (!thrust && preparation>.72)) return 10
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
