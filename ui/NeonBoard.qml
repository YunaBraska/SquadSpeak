pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property var objective: d.objective || []
    readonly property bool effectRunning: confirmHit.running || hurt.running || flash.running
    property real angle: 0
    property int watch: -1
    property var pressed: ({})
    property bool dirty: false
    property int refreshMove: 0
    property real strafe: 0
    property real forward: 0
    property int turnAxis: 0
    property double turnStamp: 0
    property int previousHits: 0
    property int previousScore: 0
    property int awarded: 0
    property int previousLives: 0
    property real hitBearing: 0
    property real flankBearing: 0
    readonly property real hitDirection: hitBearing-(lifeLost ? 0 : angle)
    property bool hasBearing: false
    property bool lifeLost: false
    readonly property var wards:d.wards||[]
    property int previousCharge: 8
    property int previousShield: 0
    property var visiblePilots: []
    property int previousSaves:0
    property int recovery:0
    property bool fireHeld:false
    property double lastPulse:0
    // Aim and firing stay immediate. Sample only translation between host updates.
    SceneMotion {
        id:motion; enabled:false
        onExposedChanged:if(!exposed)root.releaseControls()
        onFrameTimeChanged: {
            const amount=root.turnAxis
            if(!amount || !root.alive || !exposed)return
            const elapsed=Math.max(0,Math.min(80,frameTime-root.turnStamp))
            root.turnStamp=frameTime
            if(elapsed)root.rotate(amount*elapsed*.0021)
        }
    }
    SceneMotion.Travel {
        id:camera
        clock:motion; duration:96; stride:1.04
        destination:Qt.point(root.eye[0]||0,root.eye[1]||0)
        animate:Math.abs(cx-destination.x)<.6 && Math.abs(cy-destination.y)<.6
        onCxChanged:if(motion.exposed)field.requestPaint()
        onCyChanged:if(motion.exposed)field.requestPaint()
    }
    readonly property var pilots: d.pilots||[]
    readonly property var me: pilots[seat]||[]
    readonly property bool alive: me[4]>0
    readonly property int viewer: alive || watch<0?seat:watch
    readonly property var eye: pilots[viewer]||[]
    readonly property var tint: [["#092342","#053742","#39f4d0"],["#37234d","#251133","#fa71eb"],["#266390","#173b60","#ffbc78"],["#311f29","#100e21","#ff8067"]][d.theme]||[]
    function ally(i) {return game.sides?.[i]===game.sides?.[seat]}
    function spectate() {
        for(let i=1;i<=pilots.length;++i){
            const next=(viewer+i)%pilots.length
            if (ally(next)&&pilots[next][4]>0){watch=next;return}
        }
        watch=-1
    }
    function rotate(dx) {
        if(!alive || !dx)return
        angle=(angle+dx+Math.PI*4)%(2*Math.PI)
        dirty=true
    }
    function pulse() {
        const now=Date.now()
        if(!alive || me[6] || !me[5] || now-lastPulse<450)return
        if(play({op:"pulse",angle:angle})) {
            lastPulse=now
            cue("piece-ice");flash.restart()
        }
    }
    function sendWalk() {
        if(!alive)return
        const k=pressed
        const x=strafe+(k[Qt.Key_D]||0)-(k[Qt.Key_A]||0)
        const y=forward+(k[Qt.Key_W]||k[Qt.Key_Up]||0)-(k[Qt.Key_S]||k[Qt.Key_Down]||0)
        if(play({op:"walk",angle:angle,x:Math.max(-1,Math.min(1,x)),y:Math.max(-1,Math.min(1,y))})) {
            refreshMove=3;dirty=false
        }
    }
    function releaseControls() {
        const wasMoving=strafe||forward||Object.values(pressed).some(Boolean)
        pressed={};turnAxis=0;strafe=0;forward=0;fireHeld=false
        if(wasMoving && alive)sendWalk()
    }
    function key(k,down) {
        if(![Qt.Key_W,Qt.Key_A,Qt.Key_S,Qt.Key_D,Qt.Key_Up,Qt.Key_Down,Qt.Key_Left,Qt.Key_Right,Qt.Key_Space].includes(k))return false
        const keys=Object.assign({},pressed)
        keys[k]=down?1:0;pressed=keys;dirty=true
        if(down && k===Qt.Key_Space)pulse()
        else if(k===Qt.Key_Left||k===Qt.Key_Right) {
            turnAxis=(pressed[Qt.Key_Right]||0)-(pressed[Qt.Key_Left]||0)
            if(turnAxis && alive) {
                turnStamp=motion.animateFor(160)
                if(down)rotate(turnAxis*.05)
            }
        }
        else if(k!==Qt.Key_Space)sendWalk()
        return true
    }
    Keys.onPressed: event=>{
        if(event.isAutoRepeat)return
        if(event.key===Qt.Key_Escape) { focus=false; event.accepted=true; return }
        if(event.key===Qt.Key_E && !alive){spectate();event.accepted=true}
        else event.accepted=key(event.key,true)
    }
    Keys.onReleased: event=>{ if(!event.isAutoRepeat)event.accepted=key(event.key,false) }
    onActiveFocusChanged: if(!activeFocus)releaseControls()
    Timer {
        interval:100;repeat:true
        running:motion.exposed && root.alive && (root.dirty || root.fireHeld || root.strafe!==0 ||
            root.forward!==0 || Object.values(root.pressed).some(Boolean))
        onTriggered: {
            const k=root.pressed
            if(root.turnAxis)motion.animateFor(160)
            const moving=root.strafe||root.forward||k[Qt.Key_W]||k[Qt.Key_A]||k[Qt.Key_S]||k[Qt.Key_D]||k[Qt.Key_Up]||k[Qt.Key_Down]
            // The host expires movement after four ticks. Renew a held direction
            // every third tick; pointer changes are coalesced to this same cadence.
            if(root.dirty || (moving && --root.refreshMove<=0))root.sendWalk()
            if(root.fireHeld || k[Qt.Key_Space])root.pulse()
        }
    }
    ArcadeBurst {
        id:sparks; anchors.centerIn:parent; width:Math.min(124,root.width*.34); height:width
        z:5; ink:"#5effea"
    }
    Component.onCompleted: angle=me[2]||0
    onDChanged: {
        const p=d.pilots?.[seat]
        if(!p)return
        // Suppress duplicate presses only until the host acknowledges the shot.
        // Thereafter the five simulation ticks drive both the sight and input.
        if(p[6])lastPulse=0
        if(!p[4] && (watch<0||!d.pilots[watch]?.[4]))spectate()
        if(previousShield>p[3] || previousLives>p[4]) {
            // The sector is in world space. Keep tracking a turn, but freeze the
            // fatal direction before the camera switches to a teammate.
            // Retain a single previous sector on crossfire. Don't stack repeated
            // hits from one shooter, or carry a bearing into the next life.
            if (previousLives>p[4] || d.incoming===undefined) flankFade.stop()
            else if (hurt.running && hasBearing && !lifeLost &&
                     Math.cos(hitBearing-d.incoming*Math.PI/4)<.9) {
                flankBearing=hitBearing
                flankFade.restart()
            }
            hasBearing=d.incoming!==undefined
            lifeLost=previousLives>p[4]
            hitBearing=(d.incoming||0)*Math.PI/4-(lifeLost ? angle : 0)
            hurt.restart()
        }
        if(previousLives && p[4]===previousLives && (p[3]>previousShield || p[13]>previousSaves)) {
            recovery=p[13]>previousSaves?2:1
            recovered.restart()
        }
        const helped=p[13]>previousSaves
        previousSaves=p[13]
        const score=game.players?.[seat]?.score||0
        if(p[10]>previousHits && previousLives) {
            awarded=Math.max(0,score-previousScore)
            confirmHit.restart()
            sparks.restart()
        }
        previousScore=score
        if(p[4] && !previousLives) {watch=-1;angle=p[2];lastPulse=0}
        if(previousLives && p[4]<previousLives) {
            cue("game-trap",false,hasBearing ? Math.sin(hitDirection) : 0);angle=p[2];lastPulse=0
            if(!p[4])releaseControls()
        }
        else if(previousShield>p[3])cue("game-mist",false,hasBearing ? Math.sin(hitDirection) : 0)
        else if(p[10]>previousHits)cue("game-bolt")
        else if(previousLives && (p[5]>previousCharge || p[3]>previousShield || helped))cue("piece-core")
        previousShield=p[3]
        previousHits=p[10];previousLives=p[4];previousCharge=p[5]
    }
    readonly property var nearestEnergy: {
        if(!alive || me[5]>2)return null
        let nearest=null,best=Infinity
        for(const cell of d.gems||[]) {
            if(cell[2]!==0)continue
            const distance=(cell[0]-me[0])**2+(cell[1]-me[1])**2
            if(distance<best){best=distance;nearest=cell}
        }
        return nearest
    }
    // The maze never moves. Repaint contacts on a report or turn, independently of camera interpolation.
    readonly property real radarSize: Math.min(142, width*.34, height*.30)
    readonly property real objectiveHeight: objective.length ? 25 : 0
    Button {
        id: radar
        objectName: "neonRadar"
        x: 8; y: 8
        z: 2; checkable: true; focusPolicy: Qt.TabFocus
        // Keep the map and its objective strip above the thumb and clear of the sight.
        readonly property real abovePad: root.height-movePad.width-26-root.objectiveHeight
        readonly property real aboveSight: root.height*.51-42-root.objectiveHeight
        width: Math.min(root.radarSize*(checked ? 1.72 : 1), Math.max(44,vitals.x-16),
                        Math.max(44,abovePad),Math.max(44,root.width*.5-34,aboveSight))
        height: width; padding: 0
        Accessible.name: checked ? qsTranslate("GamePane","Fit to screen") : qsTranslate("GamePane","Zoom in")
        background: SceneCanvas {
            readonly property string arena: (root.d.map || []).join("")
            onArenaChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"), rows=root.d.map||[]
                c.reset()
                c.fillStyle="#ce061126";c.fillRect(0,0,width,height)
                c.fillStyle="#796699"
                const unit=width/rows.length
                for(let y=0;y<rows.length;y++) {
                    const row=rows[y]
                    for(let x=0;x<row.length;) {
                        if(row[x]==="."){++x;continue}
                        const start=x
                        while(x<row.length && row[x]!==".") ++x
                        c.fillRect(start*unit,y*unit,(x-start)*unit,unit)
                    }
                }
            }
        }
        Rectangle {
            anchors.fill:parent;color:"transparent"
            border.color:radar.checked || radar.visualFocus ? "#b3fcff" : "#7768dfe8"
        }
        SceneCanvas {
            width:parent.width; height:width+root.objectiveHeight
            readonly property var blips:root.d.radar||[]
            readonly property var pickups:root.d.gems||[]
            readonly property string contactsKey:blips.join(";")+"/"+pickups.join(";")+"/"+root.objective.join(",")
            readonly property real heading:root.alive?root.angle:(root.eye[2]||0)
            onContactsKeyChanged:if(motion.exposed)requestPaint()
            onHeadingChanged:if(motion.exposed)requestPaint()
            readonly property string chargeKey:[root.me[5],root.nearestEnergy].join("/")
            onChargeKeyChanged:if(motion.exposed)requestPaint()
            onVisibleChanged:if(visible)requestPaint()
            onPaint: {
                const c=getContext("2d"), m=width, markGoal=root.objective
                c.reset()
                if (!root.d.map?.length) return
                const scale=m/root.d.map.length
                // Pickups are already public arena data. Show the resources on the map
                // so a depleted pilot can deliberately find a refill.
                for(const pickup of pickups) {
                    const x=pickup[0]*scale,y=pickup[1]*scale
                    const radius=Math.max(2,scale*.34)
                    c.fillStyle=["#63f2ff","#88ff94","#ffba69"][pickup[2]]
                    if(pickup[2]===0) {
                        c.beginPath();c.moveTo(x,y-radius);c.lineTo(x+radius,y)
                        c.lineTo(x,y+radius);c.lineTo(x-radius,y);c.closePath();c.fill()
                    } else {c.fillRect(x-radius*.65,y-radius*.65,radius*1.3,radius*1.3)}
                }
                const target=root.nearestEnergy
                if(root.alive && root.me[5]<=2 && target) {
                    c.strokeStyle="#a8ffff";c.lineWidth=1.5;c.beginPath()
                    c.arc(target[0]*scale,target[1]*scale,Math.max(4,scale*.8),0,Math.PI*2);c.stroke()
                }
                for(let i=0;i<blips.length;++i) {
                    const mark=blips[i]
                    if(!mark.length)continue
                    c.globalAlpha=mark[3]?1:Math.max(.22,1-mark[2]/50)
                    c.save()
                    c.translate(mark[0]*scale,mark[1]*scale)
                    c.fillStyle=Info.color(root.game.sides[i])
                    c.strokeStyle="#071124";c.lineWidth=2
                    if (i===root.viewer && !mark[3]) {
                        c.rotate(heading); c.beginPath(); c.moveTo(8,0);c.lineTo(-5,5);c.lineTo(-3,0);c.lineTo(-5,-5);c.closePath()
                        c.fillStyle="white";c.stroke();c.fill()
                    } else {
                        c.font="bold "+(radar.checked?18:14)+"px sans-serif";c.textAlign="center"
                        c.strokeText(mark[3]?"×":"●",0,4);c.fillText(mark[3]?"×":"●",0,4)
                    }
                    c.restore()
                }
                c.globalAlpha=1
                if(markGoal.length) {
                    const team=markGoal[2]>=0?Info.color(root.game.sides[markGoal[2]]):"#ffda78"
                    if(markGoal[0]>=0) {
                        c.lineWidth=2;c.strokeStyle=team;c.beginPath()
                        c.arc(markGoal[0]*scale,markGoal[1]*scale,Math.max(4,scale*1.4),0,Math.PI*2);c.stroke()
                    }
                    c.fillStyle="#de061126";c.fillRect(0,m,m,25)
                    c.fillStyle=team;c.font="bold 14px sans-serif"
                    Info.mark(c,root.game.mode,12,m+12,16,team)
                    c.fillText(markGoal[2]===root.seat?"✓":"★ "+(root.game.players[root.seat]?.score||0),24,m+17)
                    c.fillRect(0,m+22,m*Math.max(0,markGoal[3])/(root.game.mode==="core"?35:30),3)
                }
            }
        }
    }
    SceneCanvas {
        id: field; objectName: "neonField"
        readonly property bool exposed:motion.exposed
        // A match has one immutable maze. Only a different viewpoint, maze
        // or viewport can invalidate its walls. Contacts use these same rays.
        property var projection: null
        readonly property string visualKey:[root.game.id,root.viewer,root.d.theme,
            root.alive ? root.angle : root.eye[2]].join("/")
        onVisualKeyChanged:if(exposed)requestPaint()
        onExposedChanged:if(exposed)requestPaint()
        anchors.fill: parent
        onPaint: {
            const c=getContext("2d");c.reset()
            const p=[camera.cx,camera.cy,root.eye[2]],map=root.d.map||[], n=map.length
            if(!root.eye.length||!n||width<1||height<1 || p[0]<=0 || p[1]<=0) {
                projection=null
                return
            }
            const a=root.alive?root.angle:p[2],cos=Math.cos(a),sin=Math.sin(a)
            const horizon=height*.51,focal=Math.min(width*.88,Math.max(height*.65,width*.62))
            const grad=c.createLinearGradient(0,0,0,height)
            grad.addColorStop(0,root.tint[0]);grad.addColorStop(.48,root.tint[2]);grad.addColorStop(.51,"#14102c");grad.addColorStop(1,root.tint[1])
            c.fillStyle=grad;c.fillRect(0,0,width,height)
            const sunX=width*(.5+.29*Math.sin(a)), sunY=height*.31, r=Math.min(width,height)*.13
            Scenery.glow(c,sunX,sunY,r*2.7,r*2.7,"#ffca97",.56)
            // Faceted ridges scroll more slowly than the buildings in front.
            for(let k=0;k<11;k++) {
                const x=width*((k/9-a/(Math.PI*5)+6)%1.21-.11)
                const peak=height*(.237+(k*37%13)*.009)
                Scenery.polygon(c,"#62524981",[x-width*.23,horizon,x,peak,x+width*.21,horizon])
                Scenery.polygon(c,"#624a3159",[x,peak,x+.026*width,horizon,x+.21*width,horizon])
            }
            c.fillStyle="#fff4cf"
            for(let y=-r;y<=r;y+=4) {
                const b=Math.sqrt(Math.max(0,r*r-y*y))
                c.fillRect(sunX-b,sunY+y,2*b,y>0?2:3.5)
            }
            c.fillStyle="#e0f9ff"
            for(let k=0;k<62;++k)c.fillRect(((k*137+Math.round(a*14)+width)%width),((k*89)%(height*.31)),1.6,1.6)
            for(let k=0;k<38;++k) {
                const left=((k*width/36-a*width/Math.PI/2+width*2)%width)-2
                const h=height*(.075+.13*((k*41)%17)/17)
                c.fillStyle=k%2?"#252542":"#191b36";c.fillRect(left,horizon-h,width*.033,h)
                c.fillStyle="#363558";c.fillRect(left,horizon-h,width*.009,h)
                c.fillStyle=root.tint[2]
                if(k%3===0) {
                    c.fillRect(left+width*.012,horizon-h-12,1.3,12)
                    c.fillRect(left+width*.012-1,horizon-h-16,3,3)
                }
                for(let row=0;row<5;row++) if((k+row)%3)c.fillRect(left+3,horizon-h+4+row*6,width*.013,2)
            }
            c.strokeStyle=root.tint[2]; c.fillStyle=root.tint[2]; c.globalAlpha=.27; c.lineWidth=1
            c.beginPath()
            for(let i=0;i<14;++i){c.moveTo(width*.5,horizon);c.lineTo(width*(i/6-0.6),height)}
            c.stroke()
            for(let i=1;i<13;++i)c.fillRect(0,horizon+horizon/(i+((p[0]+p[1])%1)),width,1)
            // Reduce only wall samples under sustained load. Aim, hit testing,
            // players and the HUD stay in the original coordinate system.
            const step=Math.max(2,Math.ceil(width/(motion.busy?210:370))),depth=[]
            // Coalesce consecutive rays that see one face. A continuous panel
            // costs the same number of paths at 20 or 500 pixels on screen.
            // Retain every depth sample for the original visibility test below.
            c.globalAlpha=1
            let sx0=0,prevX=0,h0=0,h1=0,u0=0,u1=0,face=-1,accent="",shaded=false,sector=0
            function facade(end) {
                const span=end-sx0
                const far=Math.max(h0,h1)<42 || span<8
                const x0=sx0-.45,x1=end+.45
                const slope=(h1-h0)/Math.max(1,prevX-sx0)
                const right=Math.max(1,h1+slope*(end-prevX))
                function band(v,z,ink) {
                    c.beginPath();c.moveTo(x0,horizon+h0*v);c.lineTo(x1,horizon+right*v)
                    c.lineTo(x1,horizon+right*z);c.lineTo(x0,horizon+h0*z)
                    c.closePath();c.fillStyle=ink;c.fill()
                }
                band(-.5,.5,shaded?"#111d36":"#293461")
                band(-.496,-.473,accent)
                band(.441,.462,accent)
                if(far)return
                band(.466,.499,"#10152c")
                band(-.467,-.375,"#3a72adfa")
                band(-.37,-.35,"#c0081023")
                band(.23,.395,"#85060823")
                band(.37,.383,"#596399f5")
                c.globalAlpha=.13;band(.51,.81,accent);c.globalAlpha=1
                const du=u1-u0
                if(Math.abs(du)<.00001)return
                // Clip markings to the visible part of the panel. Perspective
                // correct interpolation keeps stripes fixed while strafing.
                function stripe(lo,hi,v,z,colour) {
                    const t0=Math.max(0,Math.min(1,(lo-u0)/du)),t1=Math.max(0,Math.min(1,(hi-u0)/du))
                    if(t0===t1)return
                    const x=(prevX-sx0)*t0*h0/((1-t0)*h1+t0*h0)
                    const y=(prevX-sx0)*t1*h0/((1-t1)*h1+t1*h0)
                    const left=h0+slope*x,right=h0+slope*y
                    if(colour)c.beginPath()
                    c.moveTo(sx0+x,horizon+left*v);c.lineTo(sx0+y,horizon+right*v)
                    c.lineTo(sx0+y,horizon+right*z);c.lineTo(sx0+x,horizon+left*z)
                    c.closePath()
                    if(colour){c.fillStyle=colour;c.fill()}
                }
                stripe(0,.075,-.48,.46,"#10132a")
                stripe(.081,.099,-.298,.122,"#7469aefd")
                stripe(.832,.962,-.345,.215,"#6b081126")
                stripe(.694,.93,.236,.34,"#6b172535")
                // One fill per facade for all the illuminated sector markings.
                c.beginPath()
                stripe(.012,.036,-.465,.425)
                stripe(.72,.91,.26,.282)
                for(let i=0;i<=sector;i++) {
                    const u=.125+i*.117
                    stripe(u,u+.064,.165,.33)
                }
                c.fillStyle=accent;c.fill()
                // Light chevrons stop short of the sight line. Wall markings
                // never stand in for players, pick-ups or hit markers.
                if(Math.abs(du)>.1) {
                    const dir=face%2===0 ? 1 : -1
                    for(let i=0;i<2;i++) {
                        const t=(.46+dir*i*.14-u0)/du, b=(.36+dir*i*.14-u0)/du
                        if(t<0||t>1||b<0||b>1)continue
                        const xx=(prevX-sx0)*t*h0/((1-t)*h1+t*h0)
                        const xb=(prevX-sx0)*b*h0/((1-b)*h1+b*h0)
                        const ext=(h0+slope*xb)*.112
                        c.strokeStyle=accent;c.lineWidth=Math.min(12,Math.max(1,ext*.24))
                        c.beginPath();c.moveTo(sx0+xb,horizon-ext);c.lineTo(sx0+xx,horizon)
                        c.lineTo(sx0+xb,horizon+ext);c.stroke()
                    }
                }
            }
            for(let x=0;x<width;x+=step) {
                const f=(x-width*.5)/focal,dx=cos-f*sin,dy=sin+f*cos
                let ix=Math.floor(p[0]),iy=Math.floor(p[1])
                const sx=dx<0?-1:1,sy=dy<0?-1:1
                const tx=1/Math.max(.00001,Math.abs(dx)),ty=1/Math.max(.00001,Math.abs(dy))
                let rx=(sx>0?ix+1-p[0]:p[0]-ix)*tx,ry=(sy>0?iy+1-p[1]:p[1]-iy)*ty
                let dist=40, side=false, wall
                for(let j=0;j<90;++j) {
                    // Same closed corner as the host. Hit the solid face first.
                    side=Math.abs(rx-ry)<1e-10 ? map[iy]?.[ix+sx]==="." : rx>ry
                    if(side){iy+=sy;dist=ry;ry+=ty}else{ix+=sx;dist=rx;rx+=tx}
                    wall=map[iy]?.[ix]
                    if(wall!==".")break
                }
                depth.push(dist)
                const h=Math.min(height*4,focal/Math.max(.1,dist))
                const u=side?p[0]+dist*dx-ix:p[1]+dist*dy-iy
                const next=((iy+1)*(n+2)+ix+1)*2+Number(side)
                if(next!==face) {
                    if(face>=0)facade(x)
                    sx0=x;h0=h;u0=u;face=next;shaded=side
                    sector=(ix>=n/2?1:0)+(iy>=n/2?2:0)
                    accent=sector===0?"#56f4ec":sector===1?"#ffbb6c":sector===2?"#f985cf":"#a698ff"
                }
                prevX=x;h1=h;u1=u
            }
            if(face>=0)facade(width)
            projection={p,a,cos,sin,step,depth,focal}
        }
        MouseArea {
            id:mouseAim;anchors.fill: parent
            cursorShape: root.alive && root.activeFocus ? Qt.BlankCursor : Qt.ArrowCursor
            property point previous: Qt.point(0,0)
            property real dragged: 0
            onPressed: mouse=>{root.forceActiveFocus();previous=Qt.point(mouse.x,mouse.y);dragged=0}
            onPositionChanged: mouse=>{
                if(pressed){
                    const dx=mouse.x-previous.x,dy=mouse.y-previous.y
                    if(root.activeFocus)root.rotate(dx*.0053)
                    // Vertical movement does not turn the pilot, but is still a drag.
                    dragged+=Math.hypot(dx,dy)
                }
                previous=Qt.point(mouse.x,mouse.y)
            }
            onReleased: mouse=>{
                if(dragged+Math.hypot(mouse.x-previous.x,mouse.y-previous.y)<7)root.pulse()
            }
        }
        MultiPointTouchArea {
            anchors.fill:parent;mouseEnabled:false;maximumTouchPoints:1
            property point previous:Qt.point(0,0)
            property real travel:0
            onPressed: points=>{
                root.forceActiveFocus();previous=Qt.point(points[0].x,points[0].y);travel=0
            }
            onUpdated: points=>{
                const dx=points[0].x-previous.x,dy=points[0].y-previous.y
                root.rotate(dx*Math.PI*1.6/Math.max(220,field.width))
                travel+=Math.hypot(dx,dy);previous=Qt.point(points[0].x,points[0].y)
            }
            onReleased: points=>{
                if(points.length && travel+Math.hypot(points[0].x-previous.x,points[0].y-previous.y)<7)root.pulse()
            }
        }
        HoverHandler {
            acceptedDevices:PointerDevice.Mouse | PointerDevice.TouchPad
            blocking:false
            cursorShape:root.alive && root.activeFocus ? Qt.BlankCursor : Qt.ArrowCursor
            property real last: -1
            onHoveredChanged: last=hovered?point.position.x:-1
            onPointChanged: {
                const x=point.position.x
                if(hovered && last>=0 && root.activeFocus && !mouseAim.pressed)root.rotate((x-last)*.0053)
                last=hovered?x:-1
            }
        }
    }
    // Actors occupy just the central band of the frustum. Never recast
    // walls for a shot, a pickup or a change in a teammate’s pose.
    SceneCanvas {
        id: cast
        objectName:"neonContacts"
        // Only retain poses which passed the frustum and wall tests last paint.
        property var steps: []
        width:root.width
        // A nearby pickup casts light farther below the horizon than a player.
        y:Math.max(0,Math.floor(root.height*.27)-24)
        height:Math.min(root.height-y,Math.ceil(root.height*.85)-y+2)
        readonly property var view:field.projection
        onViewChanged:if(motion.exposed)requestPaint()
        // Ignore the match clock, our own reload and positions already hidden
        // by the host. A hidden contact becomes an empty slot immediately.
        readonly property string contactsKey: [
            root.pilots.map((v,i)=>i===root.viewer || v[0]<0 || !v[4] ? "" :
                [v[0],v[1],v[2],v[3],!!v[5],v[6]>=4?2:v[6]?1:0,!!v[9],root.wards.includes(i)].join(",")).join(";"),
            (root.d.gems||[]).join(";"),root.objective.slice(0,2).join(",")
        ].join("/")
        onContactsKeyChanged:if(motion.exposed)requestPaint()
        onPaint: {
            const c=getContext("2d");c.reset()
            if(!view){root.visiblePilots=[];steps=[];return}
            const {p,a,cos,sin,step,depth,focal}=view
            const horizon=root.height*.51-y
            const sprites=[], badges=[], nextSteps=[]
            function project(v,i) {
                const dx=v[0]-p[0],dy=v[1]-p[1],z=dx*cos+dy*sin
                if(z<.15)return
                const x=width/2+(dy*cos-dx*sin)*focal/z
                if(x<0||x>=width||z>depth[Math.floor(x/step)])return
                sprites.push({x:x,z:z,idx:i,v:v})
            }
            root.pilots.forEach((v,i)=>{if(i!==root.viewer&&v[4]&&v[0]>=0)project(v,i)})
            const markGoal=root.objective
            for(const gem of root.d.gems||[])project(gem,-1)
            if(markGoal[0]>=0)project([markGoal[0],markGoal[1],3],-1)
            sprites.sort((a,b)=>b.z-a.z)
            // Reserve nameplates from near to far. Portraits are QML items above
            // the canvas, so the painter's order alone cannot hide a distant one.
            for(let i=sprites.length-1;i>=0;--i) {
                const t=sprites[i]
                t.size=Math.min(root.height*.48,focal/t.z*.69)
                if(t.idx<0)continue
                t.size=Math.max(26,t.size)
                t.label=true
                for(let j=i+1;j<sprites.length;++j) {
                    const nearer=sprites[j]
                    if(nearer.idx<0)continue
                    const gap=Math.abs(t.x-nearer.x)
                    if(gap<nearer.size*.39+15 || (nearer.label && gap<116 && (nearer.size-t.size)*.46<46)) {
                        t.label=false
                        break
                    }
                }
            }
            for(const t of sprites){
                const s=t.size
                c.save();c.translate(t.x,horizon);c.textAlign="center"
                if(t.idx<0){
                    // Put pickups on the floor, outside the silhouette of a distant pilot.
                    const kind=t.v[2], ink=["#63f2ff","#88ff94","#ffba69","#ffdf7b"][kind]
                    const h=Math.max(13,Math.min(76,s*.42)), w=h*.78
                    const floor=Math.min(height-horizon-h*.72-2,Math.max(26,s*.6))
                    // Control points can share a cell with an energy pickup.
                    const shared=kind===3 && root.d.gems?.some(g=>g[0]===t.v[0] && g[1]===t.v[1])
                    c.translate(shared ? (t.x>width*.5?-1:1)*w*1.52 : 0,floor)
                    c.fillStyle="#a0060c22"; c.beginPath(); c.ellipse(-w*.86,h*.31,1.72*w,h*.41); c.fill()
                    c.lineWidth=1.5; c.strokeStyle=ink; c.stroke()
                    c.fillStyle=ink; c.globalAlpha=.22; c.beginPath(); c.ellipse(-w*.6,h*.32,w*1.2,h*.26); c.fill(); c.globalAlpha=1
                    if(kind===3) Info.mark(c,root.game.mode,0,0,h,ink)
                    else {
                        c.scale(w/24,h/30)
                        Scenery.polygon(c,ink,[-12,-8,0,-15,12,-8,12,8,0,15,-12,8])
                        Scenery.polygon(c,"#063057",[-10,-7,0,-12,10,-7,10,7,0,12,-10,7])
                        Scenery.polygon(c,"#784790a5",[-10,-7,0,-12,10,-7,0,-2])
                        c.fillStyle=ink
                        if(kind===0)Scenery.polygon(c,ink,[2,-9,-6,1,-1,1,-2,9,6,-2,1,-2])
                        else if(kind===1) { c.fillRect(-6,-2,12,4); c.fillRect(-2,-6,4,12) }
                        else for(const dy of [-3,4]) Scenery.polygon(c,ink,[-6,dy,-6,dy+4,0,dy,6,dy+4,6,dy,0,dy-5])
                    }
                }else {
                    const color=Info.color(root.game.sides[t.idx])
                    // A loaded opponent looking straight at the viewer. Use only visible poses.
                    if (root.game.sides[t.idx]!==root.game.sides[root.viewer] && t.v[5] && !t.v[6]
                            && Math.cos(t.v[2]-Math.atan2(p[1]-t.v[1],p[0]-t.v[0]))>.973) {
                        c.strokeStyle="#ffab61"; c.lineWidth=2
                        c.beginPath(); c.arc(0,0,s*.41,-.8,.8); c.stroke()
                        c.beginPath(); c.arc(0,0,s*.41,Math.PI-.8,Math.PI+.8); c.stroke()
                    }
                    // Faceted visor, shoulder plates and directed thruster pods.
                    // Pose comes from visible heading and reload, never hidden input.
                    const turn=t.v[2]-a, front=Math.cos(turn)<0, yaw=Math.sin(turn)
                    const lit=t.v[9]?"#fff6ca":color, fire=t.v[6]>=4
                    c.save();c.scale(s/100,s/100)
                    c.fillStyle="#77061120";c.beginPath();c.ellipse(-31,36,62,12);c.fill()
                    if(root.wards.includes(t.idx)) {
                        c.strokeStyle="#affaff";c.fillStyle="#365ce9ff";c.lineWidth=3
                        c.beginPath();c.moveTo(0,-54);c.lineTo(48,-29);c.lineTo(48,20)
                        c.lineTo(0,51);c.lineTo(-48,20);c.lineTo(-48,-29);c.closePath();c.fill();c.stroke()
                    }
                    // Distance, not x+y: a north-east run must still take steps.
                    const last=steps[t.idx]
                    const distance=last ? Math.hypot(t.v[0]-last.x,t.v[1]-last.y) : 0
                    const phase=last && distance<.8 ? last.phase+distance*6 : 0
                    nextSteps[t.idx]={x:t.v[0],y:t.v[1],phase}
                    const stride=Math.sin(phase)
                    for(const side of [-1,1]) {
                        const swing=side*stride
                        const x=side*17, toe=x+swing*yaw*13, lift=9*Math.max(0,swing)
                        c.strokeStyle="#131d39";c.lineWidth=13
                        c.beginPath();c.moveTo(side*13,9);c.lineTo(x+yaw*6,22-lift*.7)
                        c.lineTo(toe,37-lift);c.stroke()
                        c.fillStyle=lit;c.fillRect(toe-7,27-lift,14,7)
                        c.fillStyle="#ddffff";c.fillRect(toe-5,34-lift,10,3)
                        const shoulder=x*1.6-swing*3
                        c.fillStyle="#101329";c.fillRect(shoulder-9,-16+swing*3,18,29)
                        c.fillStyle=lit;c.fillRect(shoulder-7,-14+swing*3,14,12)
                    }
                    c.fillStyle="#131831";c.beginPath();c.moveTo(-26,-14);c.lineTo(26,-14)
                    c.lineTo(16,18);c.lineTo(0,24);c.lineTo(-16,18);c.closePath();c.fill()
                    c.fillStyle=lit;c.beginPath();c.moveTo(-19,0);c.lineTo(0,6);c.lineTo(19,0)
                    c.lineTo(11,11);c.lineTo(0,16);c.lineTo(-11,11);c.closePath();c.fill()
                    c.translate(yaw*8,fire?-4:0)
                    c.fillStyle=lit;c.strokeStyle="#141936";c.lineWidth=3
                    c.beginPath();c.moveTo(-24,-27);c.lineTo(-15,-39);c.lineTo(12,-39)
                    c.lineTo(24,-28);c.lineTo(21,-10);c.lineTo(0,-2);c.lineTo(-21,-10)
                    c.closePath();c.fill();c.stroke()
                    c.fillStyle="#ffffff";c.fillRect(-13,-36,23,3)
                    c.fillStyle="#142241";c.fillRect(-19+yaw*5,-28,38,13)
                    c.fillStyle=front?"#dbffff":"#536289"
                    c.fillRect(-12+yaw*11,-25,front?22:14,6)
                    if(front || Math.abs(yaw)>.42) {
                        const hand=yaw<0?-1:1, muzzle=hand*19+yaw*(fire?9:15)
                        c.fillStyle="#181e38";c.fillRect(muzzle-7,-5,14,16)
                        c.fillStyle=fire?"#fff6ac":lit;c.fillRect(muzzle-5,-3,10,4)
                        if(fire) {
                            c.fillStyle="#ffefa4";c.beginPath();c.arc(muzzle,0,8,0,Math.PI*2);c.fill()
                        }
                    }
                    c.restore()
                    if(t.v[3]<3) {
                        const bar=Math.max(26,s*.6)
                        c.fillStyle="#14233c";c.fillRect(-bar*.5,-s*.46-3,bar,5)
                        c.fillStyle=color;c.fillRect(1-bar*.5,-s*.46-2,(bar-2)*t.v[3]/3,3)
                    }
                    if(t.label && t.x>=14 && t.x<=width-14)
                        badges[t.idx]=[Math.round(t.x),Math.round(root.height*.51-s*.46-27)]
                }
                c.restore()
            }
            steps=nextSteps
            const prior=root.visiblePilots
            if(badges.length!==prior.length || badges.some((b,i)=>prior[i]?.[0]!==b[0] || prior[i]?.[1]!==b[1])
                || prior.some((b,i)=>!badges[i])) root.visiblePilots=badges
        }
    }
    SceneCanvas {
        id:reticle;objectName:"neonReticle"
        visible:root.alive
        width:40;height:40;x:Math.round(root.width*.5-20);y:Math.round(root.height*.51-20)
        readonly property int cooldown:root.eye[6]||0
        readonly property int charge:!root.eye[5]?0:cooldown?2:1
        onChargeChanged:requestPaint()
        onCooldownChanged:if(charge===2)requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset()
            const empty=charge===0, ready=charge===1
            c.save();c.translate(width*.5,height*.5)
            c.strokeStyle=empty?"#ff8b89":ready?"white":"#ffcb71";c.lineWidth=2
            c.beginPath()
            for(let i=0;i<4;i++){
                c.rotate(Math.PI*.5)
                if(empty){c.moveTo(4,4);c.lineTo(10,10)}
                else {const r=ready?9:13;c.moveTo(r*Math.cos(.28),r*Math.sin(.28));c.arc(0,0,r,.28,1.29)}
            }
            c.stroke()
            if(!empty && !ready) {
                c.beginPath();c.arc(0,0,16,-Math.PI*.5,Math.PI*(1.5-.4*cooldown))
                c.strokeStyle="#fff6ca";c.lineWidth=2;c.stroke()
            }
            if(!empty){c.fillStyle="white";c.fillRect(-1.5,-1.5,3,3)}
            c.restore()
        }
    }
    Repeater {
        model: root.game.capacity||0
        ArcadeAvatar {
            required property int index
            id: portrait
            readonly property var badge: root.visiblePilots[index]
            pane: root.pane; seat: index
            visible: !!badge && badge[1]>height && (root.pilots[index]?.[0]??-1)>=0
            x: (badge?.[0]||0)-width/2; y: (badge?.[1]||0)-height
            width: 25; height: width
            // Elide long names using the available space at either edge.
            Text {
                anchors.horizontalCenter:parent.horizontalCenter
                anchors.top:parent.bottom
                width:Math.max(0,Math.min(112,root.width-Math.abs(2*portrait.x+portrait.width-root.width)-6))
                visible:width>=36
                text:portrait.name; textFormat:Text.PlainText
                elide:Text.ElideRight; horizontalAlignment:Text.AlignHCenter
                color:Info.playerColor(portrait.index);font.pixelSize:13;font.bold:true
                style:Text.Outline;styleColor:"#14162e";Accessible.ignored:true
            }
        }
    }
    // Independent of the ray caster: the flash and kick do not redraw the world.
    Item {
        id:weapon
        visible:root.alive
        width:Math.min(180,root.width*.34,root.height*.43);height:width*.56
        // Move only the weapon, keeping the crosshair and projection stable.
        readonly property real pace:camera.moving && motion.activeScene ? camera.strideFrame*Math.PI/4 : 0
        x:(root.width-width)*.5+Math.sin(pace)*width*.029
        y:root.height-height+(Theme.reducedMotion?0:discharge.opacity*height*.11+Math.abs(Math.sin(pace))*height*.05)
        SceneCanvas {
            anchors.fill:parent
            property color ink:!root.me[5]?"#ff7768":root.me[8]?"#ffbe61":root.tint[2]||"cyan"
            onInkChanged:requestPaint()
            onPaint:{
                const c=getContext("2d"); c.reset();c.scale(width/160,height/90)
                c.fillStyle="#0d1225";c.beginPath();c.moveTo(6,90);c.lineTo(32,44);c.lineTo(51,32)
                c.lineTo(64,5);c.lineTo(96,5);c.lineTo(109,32);c.lineTo(128,44);c.lineTo(154,90);c.closePath();c.fill()
                for(let i=0;i<2;i++) {
                    c.save();if(i){c.translate(160,0);c.scale(-1,1)}
                    Scenery.polygon(c,"#727ebb",[9,89,32,46,49,38,19,89])
                    Scenery.polygon(c,"#161a3c",[1,90,18,72,26,73,21,90])
                    c.fillStyle="#454b75";c.beginPath();c.moveTo(17,89);c.lineTo(37,49);c.lineTo(51,40)
                    c.lineTo(39,87);c.closePath();c.fill()
                    c.fillStyle=ink;c.beginPath();c.moveTo(21,83);c.lineTo(39,48);c.lineTo(48,43)
                    c.lineTo(30,83);c.fill()
                    c.fillStyle="#212b49";c.fillRect(53,32,27,58)
                    Scenery.polygon(c,"#8793bb",[45,89,52,36,55,33,51,89])
                    Scenery.polygon(c,"#0a1427",[58,89,60,44,74,45,75,89])
                    c.fillStyle="#7085a8";c.fillRect(61,23,19,12)
                    c.fillStyle=ink;c.fillRect(65,13,15,6)
                    for(let n=0;n<3;n++)c.fillRect(61,53+n*11,9,4)
                    c.restore()
                }
                c.fillStyle="#121734";c.fillRect(72,38,16,52)
                c.fillStyle=ink;c.fillRect(77,42,6,36)
                c.fillStyle="white";c.fillRect(79,44,2,27)
            }
        }
    }
    Item {
        id:discharge;objectName:"neonDischarge"
        visible:opacity>0 && root.alive
        opacity:0
        width:weapon.width
        x:weapon.x; y:root.height*.51+12
        height:Math.max(1,weapon.y-y+weapon.height*.14)
        Rectangle {
            visible:!Theme.reducedMotion
            anchors.centerIn:parent
            width:9;height:parent.height;radius:5;color:"#6a56faff"
            Rectangle {anchors.centerIn:parent;width:3;height:parent.height;color:"#e9ffff"}
        }
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter
            y:parent.height-height*.5
            width:weapon.width*.36;height:width
            scale:Theme.reducedMotion?1:.6+discharge.opacity*.55
            radius:width*.5;color:"#7355fffe";border.color:"#ccaeffff";border.width:2
            Rectangle {anchors.centerIn:parent;width:parent.width*.46;height:width;radius:width*.5;color:"white"}
        }
        NumberAnimation on opacity {id:flash;running:false;from:1;to:0;duration:310;easing.type:Easing.OutQuad}
    }
    Text {
        anchors.centerIn:parent;anchors.verticalCenterOffset:48
        text:root.recovery===2?"✚  ➜":"✚  +1"
        color:"#a8ffc5";style:Text.Outline;styleColor:"#122436";font.pixelSize:20;font.bold:true
        opacity:0
        NumberAnimation on opacity {id:recovered;running:false;from:1;to:0;duration:940;easing.type:Easing.InQuad}
    }
    // Keep the bearing on a circle around the sight. Scaling the axes separately
    // distorted diagonals and pushed one half of the cue under the radar.
    component Sector: SceneCanvas {
        required property real bearing
        z:4
        property bool fractured: false
        property bool secondary: false
        readonly property real distance:Math.min(116,root.width*.245,root.height*.235)
        width:secondary?49:78;height:secondary?19:31
        x:reticle.x+reticle.width/2+distance*Math.sin(bearing)-width/2
        y:reticle.y+reticle.height/2-distance*Math.cos(bearing)-height/2
        rotation:bearing*180/Math.PI
        onFracturedChanged:requestPaint()
        onVisibleChanged:if(visible)requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset();c.scale(width/78,height/31)
            c.beginPath()
            c.moveTo(3,27);c.quadraticCurveTo(13,15,28,12);c.lineTo(39,2)
            c.lineTo(50,12);c.quadraticCurveTo(65,15,75,27)
            c.lineTo(49,20);c.lineTo(39,24);c.lineTo(29,20);c.closePath()
            c.lineJoin="round";c.strokeStyle="#13142e";c.lineWidth=4;c.stroke()
            c.fillStyle=fractured?"#8aefff":secondary?"#ffcd72":"#ff7856";c.fill()
            c.lineWidth=2;c.strokeStyle="#fff4e1";c.beginPath()
            c.moveTo(27,14);c.lineTo(39,4);c.lineTo(51,14);c.stroke()
            if(fractured) {
                c.beginPath();c.moveTo(42,1);c.lineTo(35,12);c.lineTo(43,14);c.lineTo(35,26)
                c.lineWidth=4;c.strokeStyle="#101329";c.stroke()
            }
        }
    }
    Sector {
        objectName:"neonCrossfire"
        visible:flankFade.running && root.alive && Math.cos(root.flankBearing-root.hitBearing)<.9
        bearing:root.flankBearing-root.angle
        secondary:true
        NumberAnimation on opacity { id:flankFade;running:false;from:.82;to:0;duration:750;easing.type:Easing.InQuad }
    }
    Item {
        anchors.fill:parent
        visible:hurt.running; z:4
        NumberAnimation on opacity { id:hurt; running:false; from:1; to:0; duration:1050; easing.type:Easing.InQuad }
        Sector {
            objectName:"neonIncoming"
            visible:root.hasBearing
            bearing:root.hitDirection
            fractured:root.lifeLost
        }
        Text {
            visible:root.lifeLost
            anchors.centerIn:parent; anchors.verticalCenterOffset:-39
            text:"♥ −1"; color:"#ff9ba7"; font.bold:true; font.pixelSize:22
            style:Text.Outline; styleColor:"#4c1223"
        }
    }
    Text {
        visible:root.alive && root.me[5]<=1; anchors.centerIn:parent;anchors.verticalCenterOffset:26
        text:root.me[5] ? "ϟ 1" : "ϟ ×";color:root.me[5]?"#ffda79":"#ff8b89"
        style:Text.Outline;styleColor:"#161430";font.pixelSize:17;font.bold:true
    }
    Text {
        x:parent.width*.5+24; y:parent.height*.51-height*.5
        text:root.awarded ? "✧ +"+root.awarded : "✧"
        color:"#baffbc"; style:Text.Outline; styleColor:"#0b2936"
        font.pixelSize:24; font.bold:true; opacity:0
        NumberAnimation on opacity { id: confirmHit; running: false; from: 1; to: 0; duration: 820 }
    }
    Rectangle {
        id: vitals; objectName: "neonVitals"
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
        radius: 11; color: "#dc0f1026"; border.color: root.tint[2]||"white"
        width: Math.min(186,root.width*.51); height: 86
        Column {
            anchors.fill: parent; anchors.margins: 7; spacing: 3
            Row {
                width: parent.width; spacing: 5
                ArcadeAvatar { pane: root.pane; seat: root.viewer; width: 30; height: width }
                Text { text: Info.clock(root.d.seconds||0); color: "white"; font.bold: true; y: 6; font.pixelSize: 14 }
                Text { text: "♥".repeat(Math.max(0,root.eye[4]||0)); color: "#ff7d98"; y: 5; font.pixelSize: 15 }
                SceneCanvas {
                    objectName:"neonSpawnGuard"
                    visible:root.wards.includes(root.viewer)
                    width:22;height:24;y:3
                    onVisibleChanged:if(visible)requestPaint()
                    onPaint:{
                        const c=getContext("2d");c.reset()
                        c.beginPath();c.moveTo(11,2);c.lineTo(20,6);c.lineTo(20,13)
                        c.lineTo(11,22);c.lineTo(2,13);c.lineTo(2,6);c.closePath()
                        c.fillStyle="#41547f";c.fill();c.lineWidth=2;c.strokeStyle="#a5ffff";c.stroke()
                        c.beginPath();c.moveTo(11,5);c.lineTo(11,18);c.stroke()
                    }
                }
            }
            Repeater {
                model: 2
                Row {
                    id: meter
                    required property int index
                    width: parent.width; spacing: 3
                    readonly property int cells: index ? 8 : 3
                    readonly property int count: root.eye[index?5:3]||0
                    Glyph { visible:!meter.index; symbol:"shield"; color:"#61ecff"; width:17; height:18 }
                    Text { visible:!!meter.index; text:"ϟ"; horizontalAlignment:Text.AlignHCenter; color:"#ffda79"; font.pixelSize:16; width:17 }
                    Repeater {
                        model: meter.cells
                        Rectangle {
                            required property int index
                            width:Math.max(2,(meter.width-39)/meter.cells-3);height:11; y:4; radius:2
                            transform:Shear { xFactor:-.17 }
                            color:index>=meter.count ? "#46445f" : meter.index ? "#ffda79" : "#61ecff"
                            Rectangle {
                                width:parent.width; height:2; radius:1
                                color:"#55ffffff"; visible:index<meter.count
                            }
                        }
                    }
                    Text { text: meter.count; color: "white"; font.bold: true; font.pixelSize: 15 }
                }
            }
        }
    }
    Row {
        readonly property real below: radar.y+radar.height+root.objectiveHeight+4
        readonly property bool alongside: below+height+6>movePad.y
        x:alongside ? radar.x+radar.width+6 : radar.x
        y:alongside ? radar.y : below
        spacing: 3
        Repeater {
            model: root.game.capacity||0
            ArcadeAvatar {
                required property int index
                visible: root.ally(index) && index!==root.viewer
                pane: root.pane; seat: index; width: Math.min(29,root.width*.09); height: width
                opacity: root.pilots[index]?.[4] ? 1 : .45
                Rectangle {
                    visible:root.d.repair===index
                    anchors.right:parent.right; anchors.bottom:parent.bottom
                    width:14; height:14; radius:7; color:"#92ffd0"
                    Glyph { anchors.fill:parent; anchors.margins:1; symbol:"plus"; color:"#072333" }
                }
            }
        }
    }
    Rectangle {
        id:movePad;objectName:"neonMovePad"
        visible: root.alive; anchors.left: parent.left;anchors.bottom:parent.bottom;anchors.margins:10
        z:3;width: Math.max(60,Math.min(104,root.width*.27,root.height*.34));height:width;radius:width/2
        color:"#b0162747";border.color:"#d2dffc"
        Accessible.name:qsTranslate("Channels","Move")
        function steer(x,y,immediate) {
            const dx=x*2/width-1,dy=1-y*2/height
            const length=Math.hypot(dx,dy),factor=length<.12?0:Math.min(1,length)/length
            const sx=dx*factor,sy=dy*factor
            if(root.strafe===sx && root.forward===sy)return
            root.strafe=sx;root.forward=sy;root.dirty=true
            if(immediate)root.sendWalk()
        }
        function stop(){root.strafe=0;root.forward=0;root.dirty=true;root.sendWalk()}
        Repeater {
            model:["▲","▶","▼","◀"]
            Text {
                required property int index
                required property string modelData
                color:"#d9faff";text:modelData;font.pixelSize:13
                x:movePad.width*(.5+.34*Math.sin(index*Math.PI/2))-width/2
                y:movePad.height*(.5-.34*Math.cos(index*Math.PI/2))-height/2
            }
        }
        Rectangle {
            width:parent.width*.32;height:width;radius:width/2
            x:(parent.width-width)/2+root.strafe*(parent.width-width)/2
            y:(parent.height-height)/2-root.forward*(parent.height-height)/2
            color:root.strafe||root.forward?"#a0f4ff":"#62748e";border.color:"white"
            opacity:.84
        }
        MouseArea {
            anchors.fill:parent
            onPressed: mouse=>{root.forceActiveFocus();movePad.steer(mouse.x,mouse.y,true)}
            onPositionChanged: mouse=>{if(pressed)movePad.steer(mouse.x,mouse.y,false)}
            onReleased: movePad.stop()
            onCanceled: movePad.stop()
        }
        MultiPointTouchArea {
            anchors.fill:parent;mouseEnabled:false;maximumTouchPoints:1
            onPressed: points=>{root.forceActiveFocus();movePad.steer(points[0].x,points[0].y,true)}
            onUpdated: points=>movePad.steer(points[0].x,points[0].y,false)
            onReleased: movePad.stop()
            onCanceled: movePad.stop()
        }
    }
    component PadButton: Button {
        id:pad
        // Pointer actions must not steal focus and cancel walking on Linux.
        focusPolicy:Qt.TabFocus
        required property color ink
        padding:0
        implicitWidth:50;implicitHeight:implicitWidth
        property string symbol: ""
        property real remaining: 0
        readonly property color accent: enabled ? ink : "#adbbcf"
        background: ArcadeKey {
            control:pad; surface:"#101933"; ink:pad.accent; radius:height/2
            border.color:pad.visualFocus ? "white" : pad.enabled ? pad.ink : "#8093b6"
            border.width:pad.visualFocus || pad.down ? 3 : 1
        }
        contentItem:SceneCanvas {
            readonly property color ink:pad.accent
            readonly property real progress:pad.remaining
            readonly property string icon:pad.symbol
            readonly property int cells:icon==="fire" ? root.me[5]||0 : 4
            onCellsChanged:requestPaint()
            onInkChanged:requestPaint()
            onProgressChanged:requestPaint()
            onIconChanged:requestPaint()
            onVisibleChanged:if(visible)requestPaint()
            onPaint:{
                const c=getContext("2d"); c.reset()
                const r=width*.5
                c.translate(r,r)
                c.lineWidth=3
                const count=icon==="fire"?8:4
                for(let i=0;i<count;++i) {
                    c.strokeStyle=pad.enabled && i<cells ? ink : "#435671"
                    const start=2*Math.PI*i/count-Math.PI/2
                    c.beginPath()
                    c.arc(0,0,r-5,start+.075,start+2*Math.PI/count-.075)
                    c.stroke()
                }
                if(progress>0) {
                    c.beginPath(); c.arc(0,0,r-9,-Math.PI/2,Math.PI*(1.5-2*progress))
                    c.strokeStyle=pad.ink; c.stroke()
                }
                if(icon==="rescue" && progress>0) {
                    c.font="bold 16px sans-serif"; c.textAlign="center"; c.fillStyle="white"
                    c.fillText(Math.ceil(progress*8).toString(),0,6)
                } else if(icon==="fire" && !cells) {
                    c.strokeStyle="#ff8b89"
                    c.beginPath(); c.arc(0,0,r*.5,0,Math.PI*2); c.stroke()
                    c.beginPath(); c.moveTo(-10,10); c.lineTo(10,-10); c.stroke()
                } else Info.mark(c,icon,0,0,r,ink)
            }
        }
    }
    Row {
        anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:10;spacing:9;z:3
        // Disabled controls still own their touch area. A tap during recharge
        // must not fall through to the arena and expend a shot.
        Item {
            visible:root.alive
            width:52; height:width; anchors.bottom:parent.bottom
            MouseArea { anchors.fill:parent; enabled:!repair.enabled }
            PadButton {
                id:repair; objectName:"neonRepair"
                anchors.fill:parent
                ink:"#92ffd0"; symbol:"rescue"
                enabled:root.alive && root.d.repair!==undefined
                remaining:(root.me[7]||0)/80
                Accessible.name:qsTranslate("EchoBoard","Repairs")+(enabled ? " · "+(root.game.players?.[root.d.repair]?.name||"") : "")
                onClicked:{root.play({op:"repair"});root.forceActiveFocus()}
            }
        }
        PadButton {
            id:fire;objectName:"neonFire";ink:root.me[5]?(root.me[8]?"#ffba69":"#8aefff"):"#ffd875";visible:root.alive
            symbol:"fire"
            remaining:(root.me[6]||0)/5
            implicitWidth:58;implicitHeight:58
            Accessible.name:qsTranslate("ArcadePane","Pulses")
            enabled:root.alive
            opacity:root.me[5]?1:.64
            onPressed:{root.fireHeld=true;root.pulse()}
            onReleased:root.fireHeld=false
            onCanceled:root.fireHeld=false
            onClicked:{root.pulse();root.forceActiveFocus()}
        }
        PadButton {
            id:spectator
            objectName:"neonSpectate"
            visible:!root.alive
            ink:"#acf6ff"
            text:root.game.players?.[root.viewer]?.name||""
            enabled:visible && root.pilots.some((p,i)=>p[4]>0 && i!==root.viewer && root.ally(i))
            implicitWidth:Math.min(root.width-20,Math.max(108,caption.implicitWidth+78))
            implicitHeight:44
            contentItem:Item {
                Glyph {
                    id:eyeIcon
                    symbol:root.watch<0 ? "eyeOff" : "eye"
                    color:spectator.ink; width:20; height:width; x:14; anchors.verticalCenter:parent.verticalCenter
                }
                Text {
                    id:caption
                    anchors.left:eyeIcon.right; anchors.leftMargin:8
                    anchors.right:parent.right; anchors.rightMargin:spectator.enabled?36:14
                    anchors.verticalCenter:parent.verticalCenter
                    text:spectator.text; textFormat:Text.PlainText
                    color:"white"; font.bold:true; elide:Text.ElideRight
                }
                Text {
                    visible:spectator.enabled
                    anchors.right:parent.right; anchors.rightMargin:14; anchors.verticalCenter:parent.verticalCenter
                    text:"›"; color:spectator.ink; font.pixelSize:26
                }
            }
            onClicked:{root.spectate();root.forceActiveFocus()}
        }
    }
}
