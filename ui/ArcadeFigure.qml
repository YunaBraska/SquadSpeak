pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import "ArcadeFigures.js" as Figures

SceneFigure {
    id: root
    required property int kind
    property color ink: styleName==="forest"
        ? ["#7bb73c","#dc6143","#6cd4df","#9869bb","#ad4657"][kind] : "#70c6e8"
    property string styleName: "frontier"
    property bool moving: false
    property int strideFrame: -1
    property real preparation: 0
    // Use the board's projected direction. Only a change of viewing angle
    // selects a different strip. Left/right counterparts share their poses.
    property point course: Qt.point(1,0)
    property point aim: Qt.point(0,0)
    readonly property int bearing: {
        const d=thrust && (aim.x || aim.y) ? aim : course
        return Math.round(Math.atan2(d.y,d.x)*4/Math.PI)
    }
    property bool mirrored: Math.abs(bearing)>2
    readonly property int aspect: bearing>2 ? 4-bearing : bearing< -2 ? -4-bearing : bearing
    property bool upgraded: false
    property SceneMotion clock
    property int actorId: 0
    property real zoom: 1
    property double hitAt: 0
    property double swingAt: 0
    readonly property int hitDuration: 340
    // Timing changes after contact only. A pounce rebounds earlier than a
    // heavy impact, while bow and staff users hold their casting hand.
    readonly property bool pouncing: (styleName==="cloud" || styleName==="storm") && kind===1
    readonly property bool heavy: styleName==="forest" ? kind===4 :
        styleName==="frontier" ? kind===6 : kind===2
    readonly property int swingDuration: heavy ? 630 : pouncing ? 425 : 510
    // Close combat has already wound up on approach. Ranged actions start
    // here and release their projectile at the contact pose.
    readonly property int releaseTime: clock ? clock.releaseTime : 0
    property bool contactOnly: false
    // When the same exchange deals and receives damage, finish the contact
    // pose before recoil. A later hit still interrupts an earlier swing.
    readonly property int contactEnd: releaseTime+(heavy ? 137 : pouncing ? 84 : 110)
    readonly property real recoil: hitAt && visible && clock && !(contactOnly && swingMs<contactEnd)
        ? 1-clock.fraction(hitAt,hitDuration) : 0
    readonly property real swingMs: !swingAt || !clock?.travelActive ? swingDuration :
        Math.min(swingDuration,Math.max(0,clock.frameTime-swingAt)+(contactOnly ? releaseTime : 0))
    readonly property real thrust: 1-swingMs/swingDuration
    readonly property bool effectRunning: recoil>0 || thrust>0
    // A hit interrupts the swing. Hold the contact pose briefly, then ease back
    // to the planted foot. The simulation and player input keep running.
    impulse: {
        if (Math.abs(aspect)===2) return 0
        if (recoil>0) return -Math.min(.7,1.25*recoil*recoil)
        if (!thrust) return clock?.travelActive ? -.6*preparation : 0
        const planted=styleName==="frontier" ? kind>=3 : styleName==="cloud" && !kind
        const weight=planted ? .2 : heavy ? .55 : pouncing ? .85 : .66
        if (swingMs<releaseTime) {
            const windup=swingMs/releaseTime
            if (planted) return -.22*windup
            const lunge=Math.max(0,(windup-.64)/.36)
            return weight*(1.4*lunge*lunge-.4*windup)
        }
        const settle=Math.min(1,thrust*swingDuration/(swingDuration-releaseTime-(heavy ? 105 : 55)))
        return weight*settle*settle*(3-2*settle)
    }
    opacity: 1-.28*recoil
    readonly property real extent: Math.min(width,height)*zoom*Screen.devicePixelRatio
    // Choose a resolution bucket only when the projected size changes enough.
    // Mirroring, travel, damage and personal phase never duplicate the strip.
    pixels: extent<=48 ? (GraphicsInfo.api===GraphicsInfo.Software
                          ? Math.max(32,Math.ceil(extent/4)*4) : 48)
                       // The separately rendered portrait covers most of the suit.
                       : extent<=80 || styleName==="expedition" ? 80 : extent<=112 ? 112 : 144
    design: styleName==="skiff" ? "skiff/"+ink+"/"+aspect : styleName+"/"+kind+"/"+ink+"/"+Number(upgraded)+"/"+aspect
    // 0 idle, 1..8 walk, 9 recoil, 10..12 wind-up, contact and recovery.
    poses: clock ? 13 : 1
    lighting: !clock ? 0 : mirrored && clock.figureLight!==4 ? -clock.figureLight : clock.figureLight
    reflected: mirrored
    frame: {
        if (!visible || !clock?.travelActive) return 0
        if (recoil>.18) return 9
        if (swingMs<releaseTime || (!thrust && preparation>.72)) return 10
        if (swingMs<contactEnd) return 11
        if (thrust>.06) return 12
        return moving ? 1+(((strideFrame>=0 ? strideFrame : clock.stepFrame)+actorId*3)&7) : 0
    }
    onPaintPose: (brush,index)=>{
        if(styleName==="skiff") {
            const gust=index<=8 ? Math.sin(index*Math.PI/4) : index===11 ? 1 : -1
            brush.sailboat(ink,45*aspect, gust)
        } else Figures.paint(brush,kind,ink,styleName,index>0 && index<9,upgraded,
                            index<9 && index ? (index-1)*Math.PI/4 : 0,true,index,lighting,aspect)
    }

    function hit() {
        if (visible && clock) {
            hitAt=clock.animateFor(hitDuration)
            swingAt=0
        }
    }
    function strike(prepared=false,direction=Qt.point(0,0)) {
        if (!visible || !clock) return
        aim=direction
        contactOnly=prepared
        swingAt=clock.animateFor(prepared ? swingDuration-releaseTime : swingDuration)
    }
    function settle() {
        if (!effectRunning) { hitAt=0; swingAt=0 }
    }
    onEffectRunningChanged: if (!effectRunning) Qt.callLater(settle)
}
