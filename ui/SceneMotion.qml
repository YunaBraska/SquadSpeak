import QtQuick
import Squad.Scene 1.0
import "ArcadeScenery.js" as Scenery

Item {
    id: root
    anchors.fill: parent
    readonly property bool exposed: visible && width>0 && height>0
        && Theme.windowPresented(Window.visibility)
    property bool reduceAmbience: false
    readonly property bool activeScene: exposed && !reduceAmbience
    // The office can quiet the scenery without losing travel or action cues.
    readonly property int releaseTime: 185
    readonly property bool travelActive: exposed
    // Scene-local clocks. Sample elapsed time, never slow simulation or input.
    // Signed side of the light, with separate day, low sun, moon and overcast bands.
    property int figureLight: 0
    property bool ambience: false
    property bool petsWalking: false
    property double ambientTime: 0
    property double petTime: 0
    property double frameTime: 0
    property double effectsUntil: 0
    property double travelUntil: 0
    readonly property double movingUntil: Math.max(effectsUntil,travelUntil)
    // Hiding the scene finishes current travel immediately. Carry that
    // skipped distance in time forward so the next, shorter trip can start.
    property double skipped: 0
    // Reuse the scene clock to detect sustained late frames. One slow frame
    // (for example opening the board) must not change the visual quality.
    property int motionInterval: 33
    readonly property bool busy: ticker.busy
    readonly property int effectInterval: busy ? 67 : 50
    // One eight-pose cadence per scene. No per-unit timers.
    readonly property SceneFrames frames: SceneFrames {}
    onFrameTimeChanged: {
        frames.advanced(frameTime)
        if (travelUntil && !frames.hasTravellers()) travelUntil=0
    }
    readonly property int stepFrame: travelActive ? Math.floor(((ticker.moving ? frameTime : ambientTime)%920)/115) : 0
    function phase(period) { return activeScene ? (ambientTime%period)/period : 0 }
    function pulse(period) { return .5-.5*Math.cos(phase(period)*2*Math.PI) }
    function animateFor(ms, travel=false) {
        if(!travelActive)return 0
        const now=frames.now()+skipped
        if (travel) travelUntil=Math.max(travelUntil,now+ms)
        else effectsUntil=Math.max(effectsUntil,now+ms)
        return now
    }
    function fraction(start,ms) {
        return start && travelActive ? Math.min(1,Math.max(0,(frameTime-start)/ms)) : 1
    }
    // For effects created on demand. Share scene time with their actors and
    // retire them when the board is hidden, including during preparation.
    component Transient: Item {
        required property SceneMotion clock
        required property int duration
        property int windup: 0
        property double launched: 0
        readonly property real progress: launched ? clock.fraction(launched+windup,duration) : 0
        enabled: false
        Component.onCompleted: {
            launched=clock.animateFor(windup+duration)
            if (!launched) destroy()
        }
        onProgressChanged: if (progress>=1) destroy()
    }
    // Flames, sparks and downwind smoke use the existing ambient clock.
    component Blaze: Item {
        id:fire
        required property SceneMotion clock
        property bool severe:false
        required property int sourceIndex
        readonly property real offset: (sourceIndex*.618034)%1
        readonly property real flicker:visible ? .5-.5*Math.cos((clock.phase(570)+offset)*Math.PI*2) : 0
        height:width
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter; y:parent.height*.71
            width:parent.width*1.6;height:parent.height*.48;radius:height/2
            color:"#ff9135";opacity:.13+.18*fire.flicker
        }
        Rectangle {
            anchors.centerIn:parent;width:parent.width;height:width;radius:width/2
            color:"#ff6016";opacity:.18+.14*fire.flicker
        }
        Repeater {
            model:fire.visible?(fire.severe?9:5):0
            delegate:Rectangle {
                required property int index
                readonly property real t:(fire.clock.phase(index%2?980:1580)+index*.381+fire.offset)%1
                readonly property bool smoke:t>.49 && index%2===0
                x:fire.width*(.3+(index%3)*.17+.37*t*t+.07*Math.sin(index+t*7))-width/2
                y:fire.width*(.83-t*(index%2?.79:1.86))-height/2
                width:fire.width*(smoke?.22+t*.25:index%2?.18-.15*t:.32-.3*t)
                height:smoke?width:width*1.62
                radius:width*(smoke?.5:.23);rotation:smoke?0:30-45*t
                color:smoke?(index%4?"#605669":"#353144"):t<.22?"#fff4a8":t<.4?"#ffb733":"#ff4c1c"
                opacity:Math.min(1,(1-t)*(smoke?1.13:2.4))
            }
        }
    }
    // The animation rotates the cached drawing around the contact vector.
    component Sweep: SceneCanvas {
        property bool claws:false
        onPaint:{
            const c=getContext("2d");c.reset();c.scale(width,height)
            c.fillStyle="#fff6c2"
            for(let i=0;i<(claws?3:1);i++) {
                const u=i*.23
                c.beginPath()
                if(claws) {
                    c.moveTo(u+.32,.04)
                    c.quadraticCurveTo(u,.55,u+.20,.97)
                    c.quadraticCurveTo(u+.20,.55,u+.32,.04)
                } else {
                    c.moveTo(.18,.03)
                    c.quadraticCurveTo(1.45,.5,.18,.97)
                    c.quadraticCurveTo(1.06,.52,.18,.03)
                    c.strokeStyle="#853718";c.lineWidth=.082;c.stroke()
                    c.strokeStyle="#ffc366";c.lineWidth=.048;c.stroke()
                }
                c.fill()
            }
        }
    }
    component Entities: ListModel {
        id:entries
        // Keep each surviving delegate attached to its unit, even when a neighbour leaves sight.
        function reconcile(rows,fields) {
            for (let i=entries.count-1; i>=0; --i) {
                const item=entries.get(i), id=item.unitId
                if (!rows.has(id)) { entries.remove(i); continue }
                const values=fields ? fields(rows.get(id)) : null
                if (values) for (const key of Object.keys(values))
                    if (values[key]!==item[key]) entries.setProperty(i,key,values[key])
                rows.delete(id)
            }
            for (const [id,row] of rows) entries.append(fields ? Object.assign({unitId:id},fields(row)) : {unitId:id})
        }
    }
    // A numeric Repeater rebuilds every delegate when the count changes.
    // Append or trim just the affected slots. The scene keeps the actual data.
    component Slots: ListModel {
        required property int size
        onSizeChanged: {
            if(count>size) remove(size,count-size)
            for(let i=count;i<size;++i) append({})
        }
    }
    // A confirmed connection or a preview. Endpoints share the parent's coordinates.
    component Trace: Item {
        id: line
        required property point from
        required property point to
        required property color ink
        property int duration: 540
        property real zoom: 1
        property real progress: 0
        property bool preview: false
        readonly property bool running: flight.running
        function launch() { if (parent.visible) flight.restart() }
        x:from.x; y:from.y
        // Preserve the stroke and arrowhead size on zoomable maps.
        width:Math.hypot(to.x-from.x,to.y-from.y)*zoom; height:0
        scale:1/zoom
        transformOrigin:Item.Left
        rotation:Math.atan2(to.y-from.y,to.x-from.x)*180/Math.PI
        visible:width>1 && (flight.running || preview)
        onVisibleChanged:if(!visible)flight.stop()
        NumberAnimation {id:flight;target:line;property:"progress";from:0;to:1;duration:line.duration}
        Rectangle {
            // The stroke shows direction. Its tail clears the source as the head arrives.
            width:parent.width*(line.running ? 1-line.progress*.84 : 1)
            anchors.right:parent.right;y:-1;height:2;color:line.ink
            opacity:line.running?.38*(1-line.progress):.54
        }
        Rectangle {
            visible:line.running
            width:Math.min(line.width*.42,68); height:4;radius:2;y:-2
            x:(parent.width-width)*line.progress
            opacity:Math.min(1,(1-line.progress)*5)
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop {position:0;color:"transparent"}
                GradientStop {position:.6;color:line.ink}
                GradientStop {position:1;color:"#fff7d5"}
            }
            Rectangle {
                anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                width:9;height:9;rotation:45;radius:2;color:"#fffad5"
                border.color:line.ink
                Rectangle {
                    anchors.centerIn:parent;z:-1;width:19;height:width;radius:width/2
                    color:line.ink;opacity:.24
                }
            }
        }
    }

    // One short-lived change per objective. A burst of hits shares a single label.
    component Change: Text {
        id: change
        required property int value
        property int previous: -1
        property int amount: 0
        signal indicated()
        readonly property bool active: linger.running || fade.running
        Component.onCompleted: previous=value
        function display(delta, duration=1100) {
            amount=delta
            fade.stop()
            opacity=1
            linger.interval=duration
            linger.restart()
        }
        onValueChanged: {
            const delta=value-previous
            if (previous>=0 && value>=0 && delta && parent?.visible) {
                display(linger.running && amount*delta>0 ? amount+delta : delta)
                indicated()
            }
            previous=value
        }
        onVisibleChanged: if (!visible) { linger.stop(); fade.stop() }
        visible: active
        z: 8
        scale: !arrive.running ? 1 : 1+.17*Math.sin(arrive.value*Math.PI)
        onIndicated: arrive.restart()
        NumberAnimation {id:arrive;property real value:0;target:arrive;property:"value";from:0;to:1;duration:245}
        text: (amount<0 ? "−" : "+")+Math.abs(amount)
        font.pixelSize: 17; font.bold: true
        color: amount<0 ? "#ffac91" : "#ffdf80"
        style: Text.Outline; styleColor: "#20182e"
        Timer {
            id: linger
            onTriggered: if (change.parent.visible) fade.start()
        }
        NumberAnimation { id: fade; target: change; property:"opacity"; to:0; duration:320 }
    }

    // Keep decorative paint independent of the movement and lighting clock.
    component Trim: SceneCanvas {
        required property int seed
        required property string festival
        visible: !!festival
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        onFestivalChanged: if (visible) requestPaint()
        onSeedChanged: if (visible) requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const c=getContext("2d")
            c.reset()
            Scenery.festivalTrim(c,width,height,festival,seed)
        }
    }
    // One cached light per active target. Only the handover animates.
    component TurnLight: Loader {
        id: halo
        property bool portrait: false
        active: visible
        anchors.centerIn: parent
        width: 80; height: width
        scale: Math.max(parent.width,parent.height)*1.68/width
        z: -1
        sourceComponent: SceneCanvas {
            onPaint: {
                const c=getContext("2d"); c.reset()
                Scenery.glow(c,40,40,40,40,"#ffbf35",1)
                Scenery.glow(c,40,51,36,22,"#fff4aa",.95)
                // Broken sunburst behind the acting portrait. A distinct
                // silhouette also works without colour or a moving marker.
                if(!halo.portrait)return
                c.translate(40,40)
                for(let i=0;i<12;i++) {
                    c.rotate(Math.PI/6)
                    Scenery.polygon(c,i%2?"#a8ffe298":"#ffffedac",[-2.25,-23,0,i%2?-28:-34,2.25,-23])
                }
            }
            SequentialAnimation on scale {
                running: visible
                NumberAnimation { from:.72; to:1.28; duration:260; easing.type:Easing.OutCubic }
                NumberAnimation { to:1; duration:380; easing.type:Easing.InOutSine }
            }
        }
    }
    // One static outline for a tapped portrait or an office device. Keep the
    // corners equally thick on a square avatar and on a wide or tall fixture.
    component Focus: SceneCanvas {
        objectName:"focusBrackets"
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset()
            const arm=Math.min(11,Math.min(width,height)*.23)
            c.beginPath()
            for(const x of [2,width-2]) for(const y of [2,height-2]) {
                c.moveTo(x+(x===2?arm:-arm),y)
                c.lineTo(x,y)
                c.lineTo(x,y+(y===2?arm:-arm))
            }
            c.lineJoin="round";c.lineCap="round"
            c.lineWidth=4;c.strokeStyle="#151321";c.stroke()
            c.lineWidth=2;c.strokeStyle="#ffdf74";c.stroke()
        }
    }
    component TurnMarker: Rectangle {
        anchors.fill: parent; anchors.margins:-3
        border.color:"#ffdc76";border.width:3;radius:width/2;color:"transparent";z:10
        // Light stays outside the portrait, including speaking and mute badges.
        Rectangle {
            anchors.fill:parent;anchors.margins:-5
            color:"transparent";radius:width/2;border.color:"#4cffbf48";border.width:5
        }
        // A drawn pennant has the same outline on desktop and on phones,
        // independent of the installed symbol fonts.
        Loader {
            active:parent.visible
            anchors.right:parent.right;anchors.top:parent.top;anchors.topMargin:-3
            width:Math.min(23,Math.max(14,parent.width*.42));height:width
            sourceComponent: SceneCanvas {
                onPaint:{
                    const c=getContext("2d");c.reset();c.scale(width/20,height/20)
                    c.beginPath();c.moveTo(2,2);c.lineTo(10,4);c.lineTo(18,2);c.lineTo(10,18);c.closePath()
                    c.lineWidth=2;c.strokeStyle="#181730";c.fillStyle="#ffc64a";c.fill();c.stroke()
                    c.beginPath();c.moveTo(4,4);c.lineTo(10,6);c.lineTo(10,14);c.closePath()
                    c.fillStyle="#fff6b8";c.fill()
                }
                // Settle with the portrait handover. The static pennant stays visible
                // for the turn without redrawing the whole board during thinking time.
                NumberAnimation on scale {
                    running: visible
                    from: 1.26; to: 1; duration: 320; easing.type: Easing.OutCubic
                }
            }
        }
    }
    component GroundShadow: Rectangle {
        // Position at the projected contact point. Height is in scene units,
        // never pixels from an independently animated screen-space effect.
        required property real elevation
        readonly property real softness: Math.min(1,Math.max(0,elevation)/Math.max(1,width))
        height:width*.27; radius:height/2
        color:"#141627"; opacity:.48-.32*softness
        scale:1-.32*softness
        z:-1
    }
    // Interpolate only the displayed position. Retarget from the last displayed point.
    // Keep the endpoints in the caller's coordinate space so a zoom or resize
    // during a transfer cannot separate the artwork from its target.
    component Handoff: Item {
        id: flight
        required property point from
        required property point to
        property real lift: 28
        // A delivery aimed at a HUD icon fades before crossing the readable strip.
        property real clearAbove: -Infinity
        opacity: clearAbove===-Infinity ? 1 : Math.max(0,Math.min(1,(y-clearAbove)/Math.max(1,height)))
        property real progress: 0
        property alias duration: move.duration
        readonly property bool running: move.running
        signal landed()
        visible: running
        // Visibility depends on running. End the flight from its surroundings
        // instead, so completion cannot recursively change its own visibility.
        property bool inView: !!parent?.visible
        onInViewChanged: if (!inView && move.running) move.complete()
        x: from.x+(to.x-from.x)*progress-width/2
        readonly property real arc: 4*progress*(1-progress)
        y: from.y+(to.y-from.y)*progress-height/2-arc*lift
        scale: 1+.19*arc
        GroundShadow {
            visible:flight.lift>0 && flight.arc>0
            elevation:flight.arc*flight.lift
            anchors.horizontalCenter:parent.horizontalCenter
            width:flight.width*.78
            y:flight.height*.8+elevation/flight.scale
        }
        function launch() {
            if (!inView) { landed(); return }
            move.restart()
        }
        NumberAnimation {
            id: move
            target: flight; property: "progress"; from: 0; to: 1
            duration: 780; easing.type: Easing.InOutSine
            onFinished: flight.landed()
        }
    }

    component Travel: ScenePath {
        required property SceneMotion clock
        required property point destination
        property int duration: 0
        property real speed: 0
        property bool smooth:false
        property var routeTo:null
        property bool animate:true
        property bool ready:false
        function stopOutsideView() { if (!animate && moving) finish() }
        onAnimateChanged: if (!animate && moving) Qt.callLater(stopOutsideView)
        // An arrival starts just outside the walkable grid. Only its last
        // step is visible, so it needs no route through the destination room.
        function enterFrom(point) {
            travel(clock.frames,point,0,0,false)
            advanceToDestination(null)
        }
        onDestinationChanged: if (ready)
            advanceToDestination(animate && routeTo ? routeTo(Qt.point(cx,cy),destination) : null)
        function advanceToDestination(turns) {
            const direct=destination.x!==cx || destination.y!==cy
            if (!direct && !moving)return
            let distance=0
            if (speed>0 && turns?.length) {
                let x=cx,y=cy
                for(const point of turns) {
                    distance+=Math.hypot(point.x-x,point.y-y)
                    x=point.x;y=point.y
                }
            } else if (speed>0) distance=Math.hypot(destination.x-cx,destination.y-cy)
            const ms=speed>0 ? Math.ceil(1000*distance/speed)+120 : duration
            const start=animate && direct && ms>0 ? clock.animateFor(ms,true) : 0
            if(turns?.length)travel(clock.frames,destination,start,ms,smooth,turns)
            else travel(clock.frames,destination,start,ms,smooth)
        }
        Component.onCompleted: {
            travel(clock.frames,destination,0,0,false)
            ready=true
        }
    }
    onTravelActiveChanged: if(!travelActive && movingUntil>frameTime) {
        skipped=Math.max(skipped,movingUntil-frames.now())
        frameTime=movingUntil
    }
    Timer {
        id: ticker
        repeat:true
        property double due: 0
        property int pressure: 0
        property bool busy: false
        onRunningChanged: {
            due=0
            if(!root.activeScene){pressure=0;busy=false}
        }
        readonly property bool moving:root.frameTime<root.movingUntil
        // Foreground motion keeps priority. Slow decorative drift on an idle board.
        interval:moving ? (busy ? 50 : root.motionInterval) : root.petsWalking ? (busy?67:50) : (busy?125:83)
        running:(root.travelActive && moving) || (root.activeScene && (root.ambience || root.petsWalking))
        onTriggered:{
            const now=root.frames.now()
            if(due) {
                pressure=Math.min(24,Math.max(0,pressure+(now-due>14?4:-1)))
                if(pressure>=20)busy=true
                else if(!pressure)busy=false
            }
            due=now+interval
            if(moving)root.frameTime=now+root.skipped
            if(!root.activeScene)return
            // The animation driver can fire slightly early. Only skip ticks
            // when a faster source is already driving the scene.
            if(root.petsWalking && (interval>=50 || now-root.petTime>=48))root.petTime=now
            if(root.ambience && (interval>=67 || now-root.ambientTime>=64))root.ambientTime=now
        }
    }
    property bool followPointer:true
    readonly property bool tracking:enabled && activeScene && followPointer && Window.active
    HoverHandler {
        id: pointer
        parent: root.parent
        enabled: root.tracking
        blocking: false
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
    }
    PointHandler {
        id: touch
        parent: root.parent
        target: null
        enabled: root.tracking
        acceptedDevices: PointerDevice.TouchScreen
    }
    readonly property var tilt: Theme.arcadeTilt
    // Loader can destroy a board directly, without first hiding the scene.
    Component.onDestruction: motionBinding.when=false
    Binding {
        id: motionBinding
        target: root.tilt
        property: "active"
        when: !!root.tilt && root.tracking
        value: true
    }
    readonly property point drift: activeScene ? Qt.point(shiftX,shiftY) : Qt.point(0,0)
    property real shiftX: direction.x
    property real shiftY: direction.y
    Behavior on shiftX { enabled:root.activeScene; SmoothedAnimation { duration:220;velocity:-1 } }
    Behavior on shiftY { enabled:root.activeScene; SmoothedAnimation { duration:220;velocity:-1 } }
    readonly property point direction: {
        if(!tracking) return Qt.point(0,0)
        if(!touch.active && !pointer.hovered) return tilt ? tilt.offset : Qt.point(0,0)
        // Flickable delivers content coordinates to handlers on its viewport.
        // Anchor the light to the visible scene even when a large board is panned.
        const scenePoint=touch.active ? touch.point.scenePosition : pointer.point.scenePosition
        const p=root.mapFromItem(null,scenePoint.x,scenePoint.y)
        return Qt.point(Math.max(-1,Math.min(1,p.x*2/width-1)),Math.max(-1,Math.min(1,p.y*2/height-1)))
    }
}
