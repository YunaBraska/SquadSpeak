pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery
import "BlackoutArt.js" as Blackout
import "ArenaArt.js" as Arena

ArcadeBoard {
    id: root
    readonly property bool extraction: game.game==="evac"
    readonly property bool rescue: extraction && objective[2]>=0
    readonly property bool homebound: extraction && d.cargo===d.goal && !rescue
    readonly property var stations: d.stations || []
    readonly property var objective: d.objective || []
    readonly property real shotRange: pane.network.arcadeRules.neon.shotRange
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
    property int previousLives: 0
    property real hitBearing: 0
    property real flankBearing: 0
    readonly property real hitDirection: hitBearing-(lifeLost ? 0 : angle)
    property bool hasBearing: false
    property bool lifeLost: false
    readonly property var wards:d.wards||[]
    readonly property bool guarded: wards.includes(viewer)
    // The status badge, the pilot in the arena and the aiming point share a silhouette.
    function shieldPath(c,x,y,r) {
        c.beginPath()
        c.moveTo(x,y-r*1.1);c.lineTo(x+r,y-r*.6);c.lineTo(x+r,y+r*.35)
        c.lineTo(x,y+r*1.1);c.lineTo(x-r,y+r*.35);c.lineTo(x-r,y-r*.6);c.closePath()
    }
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
    readonly property bool alive: me[4]>0 && (!extraction || me[3]>0)
    readonly property int viewer: alive || watch<0?seat:watch
    readonly property var eye: pilots[viewer]||[]
    readonly property var tint: extraction ? ["#102a32","#101823","#fbc56c"] : [["#092342","#053742","#39f4d0"],["#37234d","#251133","#fa71eb"],["#266390","#173b60","#ffbc78"],["#311f29","#100e21","#ff8067"]][d.theme]||[]
    // The radar and the first-person view share one layout per match. Earlier
    // maps have no gallery walls and stay flat.
    readonly property string arena: (d.map||[]).join("/")
    readonly property var decks: {
        const rows=arena ? arena.split("/") : [], n=rows.length
        const wing=rows.findIndex(row=>row.includes("4"))
        const gates=[]
        if(wing>=0)for(const y of [wing,n-1-wing]) {
            for(let x=1;x<n-1;) {
                if(rows[y][x]!=="."){++x;continue}
                const start=x
                while(rows[y][x]===".")++x
                gates.push({left:start,right:x,top:y+.5,sign:y===wing?1:-1})
            }
        }
        return {wing,n,gates,rows,scenery:Arena.build(n,wing,gates,extraction,rows)}
    }
    function elevation(y) {
        if(decks.wing<0)return 0
        return .34*Math.max(0,Math.min(1,(decks.wing+2.5-Math.min(y,decks.n-y))/2))
    }
    function ally(i) {return game.sides?.[i]===game.sides?.[seat]}
    function spectate() {
        for(let i=1;i<=pilots.length;++i){
            const next=(viewer+i)%pilots.length
            if (ally(next)&&pilots[next][4]>0){watch=next;return}
        }
        watch=-1
    }
    readonly property real turnStep: .05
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
    readonly property bool quietStep: extraction && (sneak.checked || !!pressed[Qt.Key_Shift])
    function sendWalk() {
        if(!alive)return
        const k=pressed
        const x=strafe+(k[Qt.Key_D]||0)-(k[Qt.Key_A]||0)
        const y=forward+(k[Qt.Key_W]||k[Qt.Key_Up]||0)-(k[Qt.Key_S]||k[Qt.Key_Down]||0)
        // Preserve the inner stick's precision. Diagonal steps must stay quiet, too.
        const factor=quietStep ? Math.min(1,.499/Math.max(.001,Math.hypot(x,y))) : 1
        if(play({op:"walk",angle:angle,x:Math.max(-1,Math.min(1,x*factor)),y:Math.max(-1,Math.min(1,y*factor))})) {
            refreshMove=3;dirty=false
        }
    }
    function releaseControls(notify=true) {
        const wasMoving=strafe||forward||Object.values(pressed).some(Boolean)
        pressed={};turnAxis=0;strafe=0;forward=0;fireHeld=false;dirty=false
        field.aimSource=null
        movePad.steering=false
        if(notify && wasMoving && alive)sendWalk()
    }
    function key(k,down) {
        if(!(extraction && k===Qt.Key_Shift) && ![Qt.Key_W,Qt.Key_A,Qt.Key_S,Qt.Key_D,Qt.Key_Up,Qt.Key_Down,Qt.Key_Left,Qt.Key_Right,Qt.Key_Space].includes(k))return false
        if(!down && !pressed[k])return true
        const keys=Object.assign({},pressed)
        keys[k]=down?1:0;pressed=keys;dirty=true
        if(down && k===Qt.Key_Space)pulse()
        else if(k===Qt.Key_Left||k===Qt.Key_Right) {
            turnAxis=(pressed[Qt.Key_Right]||0)-(pressed[Qt.Key_Left]||0)
            if(turnAxis && alive) {
                turnStamp=motion.animateFor(160)
                if(down)rotate(turnAxis*turnStep)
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
            if(root.dirty || (moving && --root.refreshMove<=0)) {
                // Only a held stick can renew a direction. A new look or a
                // timed refresh must never repeat an accessibility step.
                if (!movePad.steering) root.strafe=root.forward=0
                root.sendWalk()
            }
            if(root.fireHeld || k[Qt.Key_Space])root.pulse()
        }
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
        if(p[10]>previousHits && previousLives)confirmHit.restart()
        if(p[4] && !previousLives) {watch=-1;angle=p[2];lastPulse=0}
        if(extraction && !p[3] && previousShield)releaseControls(false)
        if(previousLives && p[4]<previousLives) {
            cue("game-trap",false,hasBearing ? Math.sin(hitDirection) : 0);angle=p[2];lastPulse=0
            // The host already stopped movement. Cancel the gesture, not a tap
            // or a new direction at the next spawn.
            releaseControls(false)
        }
        else if(previousShield>p[3])cue("game-mist",false,hasBearing ? Math.sin(hitDirection) : 0)
        else if(p[10]>previousHits)cue("game-bolt")
        else if(previousLives && ((!extraction && p[5]>previousCharge) || p[3]>previousShield || helped))cue("piece-core")
        previousShield=p[3]
        previousHits=p[10];previousLives=p[4];previousCharge=p[5]
    }
    // Follow the same pilot as the camera, including spectating. Keep north up
    // in both views so turning only rotates the arrow, never the maze texture.
    readonly property real radarSize: Math.min(142, width*.34, height*(width>height ? .41 : .30))
    readonly property color squadInk: Info.color(game.sides?.[seat])
    function squadChevron(c,r) {
        Scenery.polygon(c,squadInk,[0,-r,-r,r*.7,0,r*.3,r,r*.7])
        c.lineWidth=1.5;c.strokeStyle="#071124";c.stroke()
    }
    component SquadMark: SceneCanvas {
        width:14;height:14
        anchors.left:parent.left;anchors.bottom:parent.bottom
        onPaint:{
            const c=getContext("2d");c.reset();c.translate(width/2,height/2)
            root.squadChevron(c,6)
        }
    }
    Rectangle {
        id:routeHint; objectName:"blackoutMission"
        visible:root.extraction; z:2
        anchors.horizontalCenter:parent.horizontalCenter
        readonly property bool inHeader:root.width*.5-width*.5>Math.max(vitals.width,radar.width)+14
        y:inHeader ? 10 : Math.min(reticle.y-height-6,Math.max(vitals.height+16,radar.height+12))
        width:hint.implicitWidth+20;height:30;radius:15
        color:"#e1101b23";border.color:hint.color
        Accessible.role:Accessible.StaticText
        Accessible.name:hint.text
        Text {
            id:hint;anchors.centerIn:parent;font.pixelSize:15;font.bold:true
            color:!root.alive || root.rescue?"#ff8975":root.homebound?"#62ffcb":"#ffe1a1"
            text: !root.extraction ? "" : !root.alive ? "✚  SOS" : root.homebound && root.d.returned>0 &&
                Math.hypot(root.me[0]-root.objective[0],root.me[1]-root.objective[1])<3 ?
                "⌂  ✓  "+root.d.returned+"/"+root.pilots.length :
                (root.rescue?"✚":root.homebound?"⌂":"◆")+"  "+Math.ceil(Math.hypot(root.me[0]-root.objective[0],root.me[1]-root.objective[1]))+"     "
        }
        Text {
            visible:root.alive && !hint.text.includes("✓")
            anchors.right:parent.right;anchors.rightMargin:8;anchors.verticalCenter:parent.verticalCenter
            text:"↑";font.pixelSize:19;color:hint.color;font.bold:true
            rotation:((root.d.heading||0)/100-root.angle)*180/Math.PI
        }
    }
    readonly property real objectiveHeight: objective.length ? 25 : 0
    Button {
        id: radar
        objectName: "neonRadar"
        anchors.left:parent.left; anchors.top:parent.top; anchors.margins:8
        z: 2; checkable: true; focusPolicy: Qt.TabFocus
        // Keep the map and its objective strip above the thumb and clear of the sight.
        readonly property real abovePad: root.height-movePad.width-26-root.objectiveHeight
        readonly property real aboveSight: root.height*.51-42-root.objectiveHeight
        readonly property real availableSize: Math.max(44,Math.min(root.width-vitals.width-3*anchors.margins,abovePad,
                                                         Math.max(root.width*.5-34,aboveSight)))
        // Even with the objective strip in landscape, tapping must visibly enlarge the map.
        width: checked ? Math.min(root.radarSize*1.72,availableSize)
                       : Math.max(44,Math.min(root.radarSize,availableSize)*.8)
        height: width+root.objectiveHeight; padding: 0
        Accessible.name: checked ? qsTranslate("GamePane","Fit to screen") : qsTranslate("GamePane","Zoom in")
        background: null
        Accessible.description: !mission.visible ? "" : root.extraction ? mission.text : Info.variantName(root.game.mode,"neon")+" · "+mission.text
        readonly property real radius: width/2
        readonly property real span: checked ? root.d.map?.length || 1 : 24
        readonly property real unit: width/span
        readonly property real heading: (root.alive ? root.angle : (root.eye[2]||0))*180/Math.PI
        // Turn the cached layers, keeping the overview north up and the objective strip still.
        readonly property real bearing: checked ? 0 : -90-heading
        readonly property color goalColor: root.objective[2]>=0 ? Info.color(root.game.sides[root.objective[2]]) : "#ffda78"
        readonly property real leftCell: checked ? 0 : (root.eye[0]||0)-span/2
        readonly property real topCell: checked ? 0 : (root.eye[1]||0)-span/2
        Text {
            id: mission
            objectName: "neonMissionStatus"
            visible: root.objective.length>0
            x: 21; y: radar.width; width: radar.width-x-2; height: 22; z: 1
            color: "#ecfbff"; font.pixelSize: 14; font.bold: true
            verticalAlignment: Text.AlignVCenter
            minimumPixelSize: 9; fontSizeMode: Text.Fit
            readonly property int hold: Info.neonHoldTicks(root.game.mode)
            text: {
                if(!visible)return ""
                if(root.extraction) return root.homebound ? "⌂  "+root.d.returned+"/"+root.pilots.length
                    : root.d.cargo+"/"+root.d.goal
                const [, ,owner,ticks]=root.objective
                if(root.game.mode==="rescue")
                    return root.pilots.some((p,i)=>root.ally(i) && p[4]===0) ? "+2" : "+1"
                const sign=owner<0 ? "" : root.ally(owner) ? "✓ " : "! "
                return sign+Info.neonSeconds(ticks<0 ? -ticks : hold-ticks)
            }
        }
        function refresh() {
            if (!motion.exposed) return
            maze.requestPaint()
            contacts.requestPaint()
        }
        onLeftCellChanged: refresh()
        onTopCellChanged: refresh()
        onCheckedChanged: refresh()
        readonly property bool exposed: motion.exposed
        onExposedChanged: if(exposed) refresh()
        SceneCanvas {
            id: maze; objectName: "neonRadarMap"
            rotation: radar.bearing
            width: parent.width; height: width
            readonly property string arena: root.arena
            onArenaChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"), rows=root.decks.rows
                const r=radar.radius, unit=radar.unit, left=radar.leftCell, top=radar.topCell
                c.reset()
                c.save()
                if (!radar.checked) {
                    c.beginPath();c.arc(r,r,r,0,Math.PI*2);c.clip()
                }
                c.fillStyle=root.extraction?"#eb081c1d":"#e6091228";c.fillRect(0,0,width,height)
                const wing=root.decks.wing
                if(wing>=0) {
                    if(!root.extraction) {
                        c.fillStyle="#4a2446";c.fillRect(0,0,(wing+1-left)*unit,height)
                        c.fillStyle="#163858";c.fillRect((rows.length-wing-1-left)*unit,0,width,height)
                    }
                    c.fillStyle=root.extraction?"#214545":"#273c5a";c.fillRect(0,-top*unit,width,(wing+1)*unit)
                    c.fillStyle=root.extraction?"#513829":"#422c47";c.fillRect(0,(rows.length-wing-1-top)*unit,width,(wing+1)*unit)
                    for(const gate of root.decks.gates) {
                        c.fillStyle=gate.sign>0?"#84eee5":"#ffbe74"
                        for(let i=0;i<3;i++)
                            c.fillRect((gate.left-left)*unit,(gate.top-top+gate.sign*i*.65)*unit,
                                       (gate.right-gate.left)*unit,Math.max(1,unit*.22))
                    }
                }
                c.fillStyle=root.extraction?"#83a098":"#716f98"
                const bottom=Math.min(rows.length,Math.ceil(top+radar.span))
                const right=Math.min(rows.length,Math.ceil(left+radar.span))
                for(let y=Math.max(0,Math.floor(top));y<bottom;y++) {
                    const row=rows[y]
                    for(let x=Math.max(0,Math.floor(left));x<right;) {
                        if(row[x]==="."){++x;continue}
                        const start=x
                        while(x<right && row[x]!==".") ++x
                        c.fillRect((start-left)*unit,(y-top)*unit,(x-start)*unit,unit)
                    }
                }
                if (!radar.checked) {
                    c.strokeStyle="#444fdaec";c.lineWidth=1
                    c.beginPath();c.arc(r,r,r/2,0,2*Math.PI);c.stroke()
                }
                c.restore()
            }
        }
        Rectangle {
            width: parent.width; height: width; color:"transparent"
            radius: radar.checked ? 0 : radar.radius
            border.color:radar.checked || radar.visualFocus ? "#b3fcff" : "#aa68dfe8"
        }
        SceneCanvas {
            id: contacts
            width: parent.width; height: width
            rotation: radar.bearing
            readonly property var blips:root.extraction ? root.pilots.map(p=>[p[0],p[1],0,!p[3]]) : root.d.radar||[]
            readonly property var pickups:radar.checked || root.eye[5]<=2 || root.eye[3]<3 ? root.d.gems||[] : []
            readonly property string contactsKey:[root.viewer,root.eye[3],root.eye[5],blips.join(";"),
                                                  pickups.join(";"),root.objective.join(","),root.stations.map(s=>s[2]).join(",")].join("/")
            onContactsKeyChanged:if(motion.exposed)requestPaint()
            onPaint: {
                const c=getContext("2d"), r=radar.radius, markGoal=root.objective
                c.reset()
                if (!root.d.map?.length) return
                // The overview shows all supplies. During play only guide the pilot
                // to the nearest useful refill, even when it is outside the circle.
                const ammo=root.eye[5]<=2, hurt=root.eye[3]<3
                let energy=null,health=null,bestEnergy=Infinity,bestHealth=Infinity
                for(const pickup of pickups) {
                    const [x,y,kind]=pickup
                    const needed=kind===0 ? ammo : kind===1 && hurt
                    if(needed) {
                        const distance=(x-root.eye[0])**2+(y-root.eye[1])**2
                        if(kind===0 && distance<bestEnergy){energy=pickup;bestEnergy=distance}
                        if(kind===1 && distance<bestHealth){health=pickup;bestHealth=distance}
                    }
                    if(radar.checked) {
                        c.fillStyle=["#63f2ff","#88ff94","#ffba69"][kind]
                        c.fillRect(x*radar.unit-2,y*radar.unit-2,4,4)
                    }
                }
                // Clamp live contacts to the rim. A stale report gives no
                // off-screen tracking and never reads a hidden pilot's position.
                function locate(point,allowEdge,arrow=false) {
                    const x=(point[0]-radar.leftCell)*radar.unit-r
                    const y=(point[1]-radar.topCell)*radar.unit-r
                    const distance=Math.hypot(x,y)
                    if(!radar.checked && distance>r && !allowEdge)return false
                    const scale=radar.checked ? 1 : Math.min(1,Math.max(8,r-14)/Math.max(1,distance))
                    c.save();c.translate(r+x*scale,r+y*scale)
                    if(arrow && !radar.checked && distance>r) c.rotate(Math.atan2(y,x)+Math.PI/2)
                    return true
                }
                for(const supply of [energy,health]) {
                    if(!supply || !locate(supply,true))continue
                    c.fillStyle=supply===energy ? "#63f2ff" : "#88ff94"
                    c.strokeStyle="#071124";c.lineWidth=2
                    c.beginPath();c.arc(0,0,5,0,2*Math.PI);c.fill();c.stroke()
                    if(supply===health) {
                        c.fillStyle="#071124";c.fillRect(-3,-1,6,2);c.fillRect(-1,-3,2,6)
                    } else Scenery.polygon(c,"#071124",[1,-4,-3,1,0,1,-1,4,3,-1,0,-1])
                    c.restore()
                }
                for(const st of root.stations) {
                    if(st[2]<0 || !locate(st,false))continue
                    Info.mark(c,"core",0,0,11,st[2]?"#ff8466":"#66ffcd")
                    c.restore()
                }
                if(markGoal.length) {
                    if(markGoal[0]>=0 && locate(markGoal,true)) {
                        c.lineWidth=2;c.strokeStyle=radar.goalColor;c.beginPath()
                        c.arc(0,0,Math.max(5,radar.unit*1.4),0,Math.PI*2);c.stroke()
                        c.restore()
                    }
                }
                for(let i=0;i<blips.length;++i) {
                    const mark=blips[i]
                    if(!mark.length || (i===root.viewer && !mark[3]))continue
                    const friend=root.ally(i)
                    if(!radar.checked && !friend && mark[3])continue
                    if(!locate(mark,friend || mark[2]===0,friend && !mark[3]))continue
                    c.fillStyle=friend || radar.checked ? Info.color(root.game.sides[i]) : "#ff617b"
                    c.strokeStyle="#071124";c.lineWidth=2
                    if(mark[3]) {
                        c.font="bold "+(radar.checked?18:14)+"px sans-serif";c.textAlign="center"
                        c.strokeText("×",0,4);c.fillText("×",0,4)
                    } else if(friend) {
                        root.squadChevron(c,radar.checked?6:5)
                    } else {
                        c.globalAlpha=Math.max(0,1-mark[2]/50)
                        c.beginPath();c.arc(0,0,radar.checked?4.5:3.5,0,2*Math.PI)
                        c.stroke()
                        if(mark[2]===0)c.fill()
                        else {c.strokeStyle=c.fillStyle;c.lineWidth=1.5;c.stroke()}
                    }
                    c.restore()
                }
            }
        }
        SceneCanvas {
            visible: mission.visible
            width: radar.width; y: width; height: 25
            readonly property int progress: root.objective[3] || 0
            readonly property color team: radar.goalColor
            onProgressChanged: if (visible) requestPaint()
            onTeamChanged: if (visible) requestPaint()
            onPaint: {
                const c=getContext("2d")
                c.reset()
                c.fillStyle="#de061126";c.fillRect(0,0,width,height)
                Info.mark(c,root.extraction?"core":root.game.mode,12,12,16,team)
                c.fillStyle=team
                if(progress>0)c.fillRect(0,22,width*progress/mission.hold,3)
            }
        }
        Repeater {
            model: ["N","E","S","W"]
            delegate: Text {
                required property string modelData
                required property int index
                objectName: "neonCompass_"+modelData
                visible: !radar.checked
                readonly property real direction: (radar.bearing+index*90)*Math.PI/180
                x: radar.radius+Math.sin(direction)*(radar.radius-6)-width/2
                y: radar.radius-Math.cos(direction)*(radar.radius-6)-height/2
                text: modelData; color: index===0 ? "#ffdc78" : "#f2fbff"
                font.bold: true; font.pixelSize: radar.width<64 ? 9 : 11
                style: Text.Outline; styleColor: "#071124"
            }
        }
        SceneCanvas {
            objectName:"neonHeading"
            visible:root.eye[4]>0
            width:20;height:width
            x:(radar.checked ? root.eye[0]*radar.unit : radar.radius)-width/2
            y:(radar.checked ? root.eye[1]*radar.unit : radar.radius)-height/2
            rotation:radar.checked ? radar.heading : -90
            onPaint:{
                const c=getContext("2d");c.reset()
                Scenery.polygon(c,"white",[18,10,5,15,7,10,5,5])
                c.strokeStyle="#071124";c.lineWidth=1.5;c.stroke()
            }
        }
    }
    SceneCanvas {
        id: field; objectName: "neonField"
        Accessible.role: Accessible.Pane
        Accessible.name: qsTranslate("GameHelp","Rotate")
        Accessible.onScrollLeftAction: if(exposed)root.rotate(-root.turnStep)
        Accessible.onScrollRightAction: if(exposed)root.rotate(root.turnStep)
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
            // Use plain cached rows for every ray. Reading the network's variant
            // list here pays the Qt-to-JS conversion inside the innermost loop.
            const p=[camera.cx,camera.cy,root.eye[2]],map=root.decks.rows, n=map.length
            if(!root.eye.length||!n||width<1||height<1 || p[0]<=0 || p[1]<=0) {
                projection=null
                return
            }
            const elevation=root.elevation(p[1])
            const a=root.alive?root.angle:p[2],cos=Math.cos(a),sin=Math.sin(a)
            const horizon=height*.51,focal=Math.min(width*.88,Math.max(height*.65,width*.62))
            const grad=c.createLinearGradient(0,0,0,height)
            if(root.extraction) {
                grad.addColorStop(0,"#0b171c");grad.addColorStop(.41,"#426061")
                grad.addColorStop(.52,"#182c31");grad.addColorStop(.71,"#385053");grad.addColorStop(1,"#112028")
            } else {
                grad.addColorStop(0,root.tint[0]);grad.addColorStop(.48,root.tint[2]);grad.addColorStop(.51,"#14102c");grad.addColorStop(1,root.tint[1])
            }
            c.fillStyle=grad;c.fillRect(0,0,width,height)
            if(!root.extraction) {
                const sunX=width*(.5+.29*Math.sin(a)), sunY=height*.31, r=Math.min(width,height)*.13
                Scenery.glow(c,sunX,sunY,r*2.7,r*2.7,"#ffca97",.56)
                // Faceted ridges scroll more slowly than the buildings in front.
                for(let k=0;k<11;k++) {
                    const x=width*((k/9-Math.sin(a)*.12+6)%1.21-.11)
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
                for(let k=0;k<62;++k)c.fillRect(((k*137+Math.round(Math.sin(a)*14)+width)%width),((k*89)%(height*.31)),1.6,1.6)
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
            }
            // Project the paving, light strips and ceilings in world space. A
            // near-plane clip lets the pilot walk right across a panel edge.
            const eye=.5+elevation, deck=root.decks, half=width*.5
            const cone=half/focal
            function inFrustum(x0,x1,y0,y1) {
                const rx=x0-p[0], ry=y0-p[1], dx=x1-x0, dy=y1-y0
                const z=rx*cos+ry*sin+Math.max(0,dx*cos)+Math.max(0,dy*sin)
                if(z<=.08)return false
                const u=ry*cos-rx*sin
                return u+Math.min(0,-dx*sin)+Math.min(0,dy*cos)<z*cone &&
                       u+Math.max(0,-dx*sin)+Math.max(0,dy*cos)>-z*cone
            }
            function panel(x0,x1,y0,y1,base,top,ink) {
                if(!inFrustum(x0,x1,y0,y1))return
                const rx=x0-p[0], ry=y0-p[1], dx=x1-x0, dy=y1-y0
                const z0=rx*cos+ry*sin, u0=ry*cos-rx*sin
                const dz=dx*cos, du=-dx*sin, ez=dy*sin, eu=dy*cos
                let z=z0+ez,u=u0+eu,v=eye-top
                c.beginPath()
                for(let k=0;k<4;++k) {
                    const right=k===1||k===2, back=k>=2
                    const b=z0+(right?dz:0)+(back?ez:0)
                    const a=u0+(right?du:0)+(back?eu:0)
                    const y=eye-(back?top:base)
                    if((z>.08)!==(b>.08)) {
                        const t=(.08-z)/(b-z)
                        c.lineTo(half+(u+(a-u)*t)*focal/.08,horizon+(v+(y-v)*t)*focal/.08)
                    }
                    if(b>.08)c.lineTo(half+a*focal/b,horizon+y*focal/b)
                    z=b;u=a;v=y
                }
                c.closePath();c.fillStyle=ink;c.fill()
            }
            const wing=deck.wing, ceiling=1.68
            if(root.extraction) Blackout.serviceDeck(panel,p[0],p[1],n,wing,ceiling)
            else if(wing>=0)for(const sign of [1,-1]) {
                const back=sign>0 ? 0 : n, edge=back+sign*(wing+.5)
                if(!inFrustum(0,n,back,edge))continue
                // A glass-roofed observatory and a warm maintenance hangar.
                const cool=sign>0, light=cool?"#8bfbff":"#ffc274"
                panel(0,n,back,edge,ceiling,ceiling,cool?"#da1a3156":"#ed351f42")
                panel(0,n,edge,edge-.16*sign,ceiling,ceiling,light)
                for(let i=2;i<wing;i+=3) {
                    const y=back+sign*i
                    panel(0,n,y,y+.39*sign,ceiling,ceiling,"#0f142d")
                    panel(0,n,y,y+.064*sign,ceiling,ceiling,light)
                }
                for(let x=3;x<n-1;x+=5)
                    panel(x,x+.18,back,edge,ceiling,ceiling,"#89091332")
            }
            // Break the lattice at the changes in grade so lines continue up
            // the steps instead of sliding underneath them as the camera moves.
            const lo=Math.max(0,Math.floor(p[0])-10),hi=Math.min(n,Math.ceil(p[0])+10)
            const near=Math.max(0,Math.floor(p[1])-10),far=Math.min(n,Math.ceil(p[1])+10)
            const seams=wing<0?[0,n]:[0,wing+.5,wing+2.5,n-wing-2.5,n-wing-.5,n]
            function seam(x0,y0,base,x1,y1,top) {
                if(!inFrustum(x0,x1,y0,y1))return
                const z0=(x0-p[0])*cos+(y0-p[1])*sin,z1=(x1-p[0])*cos+(y1-p[1])*sin
                const u0=(y0-p[1])*cos-(x0-p[0])*sin,u1=(y1-p[1])*cos-(x1-p[0])*sin
                const s=z0<.08?(.08-z0)/(z1-z0):0,t=z1<.08?(.08-z0)/(z1-z0):1
                const a=focal/Math.max(.08,z0),b=focal/Math.max(.08,z1)
                c.moveTo(half+(u0+s*(u1-u0))*a,horizon+(eye-base+s*(base-top))*a)
                c.lineTo(half+(u0+t*(u1-u0))*b,horizon+(eye-base+t*(base-top))*b)
            }
            if(wing>=0) {
                panel(lo,hi,0,wing+.5,.34,.34,root.extraction?"#aa164849":"#a115375c")
                panel(lo,hi,n-wing-.5,n,.34,.34,root.extraction?"#aa583326":"#a13a213c")
            }
            // Broken reflections disappear toward the viewer. Keep them
            // under the projected paving and walls, out of the pickup pass.
            if(!root.extraction) {
                const neon=c.createLinearGradient(0,horizon,0,height)
                neon.addColorStop(0,"#084067cd")
                neon.addColorStop(.24,"#30637ce1")
                neon.addColorStop(1,"#00092565")
                Scenery.polygon(c,neon,[half*.84,horizon,half*1.16,horizon,width,height,0,height])
            }
            c.beginPath()
            for(let i=1;i<seams.length;++i) {
                const y0=Math.max(near,seams[i-1]),y1=Math.min(far,seams[i])
                if(y1<=y0 || !inFrustum(lo,hi,y0,y1))continue
                const low=root.elevation(y0),high=root.elevation(y1)
                for(let x=lo;x<=hi;x++)seam(x,y0,low,x,y1,high)
            }
            for(let y=near;y<=far;y++) {
                const h=root.elevation(y)
                seam(lo,y,h,hi,y,h)
            }
            c.strokeStyle=root.extraction?"#97051017":"#526197ba";c.lineWidth=1;c.stroke()
            // Flush guidance studs catch light along the world seams. They
            // remain on the same deck while the view turns or climbs a ramp.
            c.beginPath()
            for(let y=near+(near%2);y<=far;y+=2) {
                const z=root.elevation(y)
                for(let x=lo+(lo%2);x<=hi;x+=2) {
                    seam(x-.065,y,z,x+.065,y,z)
                }
            }
            c.strokeStyle=root.extraction?"#a9ffce7e":"#9478e7ff";c.lineWidth=1.6;c.stroke()
            for(const gate of deck.gates) {
                const {left,right,top,sign}=gate
                if(!inFrustum(left,right,top,top+sign*2))continue
                const light=root.extraction ? (sign===1?"#61e4cf":"#ff8e52") : sign===1?"#55fff2":"#ffc269"
                for(let j=0;j<5;++j) {
                    const y=top+sign*.4*j, level=.34-j*.068
                    panel(left,right,y,y+sign*.4,level,level-.068,root.extraction?"#28383b":j%2?"#263858":"#324569")
                    panel(left,right,y+sign*.34,y+sign*.4,level-.058,level-.068,"#090e28")
                    panel(left+.15,right-.15,y+sign*.29,y+sign*.32,level-.049,level-.054,light)
                }
                for(const x of [left+.035,right-.1])
                    panel(x,x+.065,top,top+sign*2,.34,0,light)
            }
            Arena.draw(c,deck.scenery,p[0],p[1],eye,cos,sin,focal,half,horizon,motion.busy)
            // Reduce only wall samples under sustained load. Aim, hit testing,
            // players and the HUD stay in the original coordinate system.
            const step=Math.max(2,Math.ceil(width/(motion.busy?210:370))),depth=[]
            // Coalesce consecutive rays that see one face. A continuous panel
            // costs the same number of paths at 20 or 500 pixels on screen.
            // Retain every depth sample for the original visibility test below.
            c.globalAlpha=1
            const indoor=root.extraction
            let tileX=0,tileY=0
            let sx0=0,prevX=0,h0=0,h1=0,u0=0,u1=0,face=-1,accent="",shaded=false,material='',lift=0
            function facade(end) {
                const span=end-sx0
                const far=Math.max(h0,h1)<52 || span<16
                const x0=sx0-.45,x1=end+.45
                const slope=(h1-h0)/Math.max(1,prevX-sx0)
                const right=Math.max(1,h1+slope*(end-prevX))
                function band(v,z,ink) {
                    v+=lift;z+=lift
                    c.beginPath();c.moveTo(x0,horizon+h0*v);c.lineTo(x1,horizon+right*v)
                    c.lineTo(x1,horizon+right*z);c.lineTo(x0,horizon+h0*z)
                    c.closePath();c.fillStyle=ink;c.fill()
                }
                const du=u1-u0
                const bulkhead=material==="4", glazed=material==="3"
                const roof=bulkhead ? eye-ceiling-lift : glazed ? -.76 : indoor && material==="1" ? -.66 : -.5
                // Project arbitrary wall decals through the same reciprocal-depth
                // mapping as the strips. Clip in face space at occluded edges.
                function poly(ink,path) {
                    const low=Math.min(u0,u1),high=Math.max(u0,u1)
                    let a=path[path.length-2], b=path[path.length-1]
                    c.beginPath()
                    for(let i=0;i<path.length;i+=2) {
                        const u=path[i],v=path[i+1],start=u>a?low:high,finish=u>a?high:low
                        for(let j=0;j<3;j++) {
                            const k=j===0?start:j===1?finish:u
                            if(j<2 ? k<=Math.min(u,a)||k>=Math.max(u,a) : k<low||k>high)continue
                            const t=(k-u0)/du, x=(prevX-sx0)*t*h0/((1-t)*h1+t*h0)
                            const level=j<2 ? b+(v-b)*(k-a)/(u-a) : v
                            c.lineTo(sx0+x,horizon+(h0+slope*x)*(level+lift))
                        }
                        a=u;b=v
                    }
                    c.closePath();c.fillStyle=ink;c.fill()
                }
                const large=!far && span>32 && Math.abs(du)>.00001
                const middle=tileY>wing && tileY<n-wing-1
                const bay=shaded?tileX:tileY
                const exposed=!bulkhead
                function contact() {
                    if(far)return
                    band(.5,.57,"#63030b16")
                    if(!large || motion.busy)return
                    band(.5,.672,"#41081820")
                    if(exposed && (bay%3===1 || indoor && !middle)) {
                        const t=(.5-u0)/du
                        if(t<=0 || t>=1)return
                        const x=(prevX-sx0)*t*h0/((1-t)*h1+t*h0), h=h0+slope*x
                        const hue=indoor?accent:tileX<n/2?"#ff427f":"#539cff"
                        Scenery.glow(c,sx0+x,horizon+(lift+.57)*h,Math.min(span,h*.61),h*.17,hue,.34)
                    }
                }
                if(indoor) {
                    const rotor=middle && bay===Math.floor(n/2) && (glazed || tileY<n/2)
                    const rack=large && exposed && (rotor || (middle ? bay%3===1 : bay%2===0))
                    Blackout.bay(c,band,stripe,material,roof,far,shaded,accent,face,rack)
                    if(rack)Blackout.machinery(poly,stripe,accent,tileY<n/2,rotor)
                    contact()
                    // Project a lamp onto its actual mounting point. A clipped
                    // light stays fixed on its wall as the player turns.
                    if(large && !motion.busy && (rack || ((face>>1)%5)===0)) {
                        const t=(.53-u0)/du
                        if(t>0 && t<1) {
                            const u=(prevX-sx0)*t*h0/((1-t)*h1+t*h0)
                            const h=h0+slope*u
                            const y=horizon+h*(roof+lift+.11)
                            const light=((face>>1)%5)===0?"#ffa161":"#97fbea"
                            Scenery.glow(c,sx0+u,y,h*.57,h*.41,rack ? accent : light,.47)
                        }
                    }
                    return
                }
                band(roof,.5,shaded?"#111d36":"#293461")
                band(roof,roof+.023,accent)
                band(.441,.462,accent)
                if(far)return
                band(.466,.499,"#10152c")
                band(roof+.035,roof+.103,"#5476bdf8")
                band(roof+.103,roof+.124,"#c0081023")
                band(.23,.395,"#85060823")
                band(.37,.383,"#596399f5")
                contact()
                // Clip markings to the visible part of the panel. Perspective
                // correct interpolation keeps stripes fixed while strafing.
                function stripe(lo,hi,v,z,colour) {
                    if(Math.abs(du)<.00001)return
                    v+=lift;z+=lift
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
                // Use the physical material as a landmark. Group identical
                // lights into a single path, even on a face that fills the view.
                stripe(0,.075,roof,.46,"#10132a")
                if(large && middle && !bulkhead && bay%3===1) {
                    const west=tileX<n/2
                    const signal=west?"#fe75ac":"#81f1ff"
                    poly("#070e23",[.06,-.39,.94,-.39,.94,.18,.72,.34,.06,.34])
                    poly(west?"#58234d":"#12426a",[.095,-.36,.91,-.36,.91,.16,.68,.31,.095,.31])
                    Arena.emblem(poly,west,signal)
                    stripe(.19,.62,.247,.257,signal)
                    return
                }
                if(large && !middle && !bulkhead && tileY>=n-wing-1 && bay%3===0) {
                    poly("#431f39",[.08,-.386,.95,-.386,.95,.31,.8,.42,.12,.42])
                    for(const side of [-1,1]) {
                        const x=.5+side*.36
                        poly("#ff804c",[.5,.04,x,-.23,x-side*.1,-.04,.5,.08])
                        poly("#ffe099",[.5,.04,x,.013,.5+side*.18,.12])
                    }
                    poly("#fff0aa",[.446,-.124,.554,-.124,.5,.084])
                    return
                }
                if(bulkhead) {
                    band(-.68,-.44,"#090e25")
                    stripe(.11,.9,-.35,.19,"#5011244c")
                    stripe(.19,.82,-.26,.17,"#b50c1335")
                    c.beginPath()
                    stripe(.08,.118,-.69,.44)
                    stripe(.86,.9,-.69,.44)
                    for(let i=0;i<5;i++)stripe(.13+i*.16,.23+i*.16,-.6,-.49)
                    for(let i=0;i<4;i++)stripe(.27+i*.061,.73-i*.061,.07-i*.069,.104-i*.069)
                } else if(glazed) {
                    band(-.48,.08,"#090f27")
                    stripe(.105,.95,-.43,.028,"#385383")
                    stripe(.105,.95,-.17,.028,"#173059")
                    stripe(.16,.88,-.11,.028,"#091633")
                    c.beginPath()
                    stripe(.08,.12,-.49,.11)
                    stripe(.44,.48,-.41,.03)
                    stripe(.105,.95,-.43,-.395)
                    stripe(.19,.41,-.09,-.063)
                    stripe(.54,.91,.26,.282)
                } else if(material==="2") {
                    band(-.36,.34,"#070d26")
                    stripe(.1,.9,-.32,.27,"#34507a")
                    stripe(.19,.81,-.32,.27,"#122248")
                    c.beginPath()
                    for(const u of [.15,.28,.66,.79])stripe(u,u+.06,-.31,.27)
                    for(let i=0;i<5;i++)stripe(.39,.61,i*.097-.23,i*.097-.178)
                } else {
                    stripe(.12,.91,-.298,.122,"#33141b37")
                    stripe(.16,.86,-.24,.083,"#ac0b102b")
                    stripe(.09,.15,-.35,.364,"#7f486288")
                    c.beginPath()
                    stripe(.22,.78,-.202,-.176)
                    stripe(.22,.49,-.13,-.11)
                    for(let i=0;i<3;i++)stripe(.68+i*.061,.71+i*.061,.23,.31)
                }
                c.fillStyle=accent;c.fill()
            }
            const ox=p[0],oy=p[1],cellX=Math.floor(ox),cellY=Math.floor(oy)
            const range=root.shotRange, minDepth=range*focal/Math.hypot(focal,half)
            let firstFar=-1
            for(let x=0;x<width;x+=step) {
                const f=(x-half)/focal,dx=cos-f*sin,dy=sin+f*cos
                let ix=cellX,iy=cellY
                const sx=dx<0?-1:1,sy=dy<0?-1:1
                const tx=1/Math.max(.00001,Math.abs(dx)),ty=1/Math.max(.00001,Math.abs(dy))
                let rx=(sx>0?ix+1-ox:ox-ix)*tx,ry=(sy>0?iy+1-oy:oy-iy)*ty
                let dist=40, side=false, wall
                for(let j=0;j<90;++j) {
                    // Same closed corner as the host. Hit the solid face first.
                    side=Math.abs(rx-ry)<1e-10 ? map[iy]?.[ix+sx]==="." : rx>ry
                    if(side){iy+=sy;dist=ry;ry+=ty}else{ix+=sx;dist=rx;rx+=tx}
                    wall=map[iy]?.[ix]
                    if(wall!==".")break
                }
                if(firstFar<0 && dist>=minDepth)firstFar=depth.length
                depth.push(dist)
                const h=Math.min(height*4,focal/Math.max(.1,dist))
                const u=side?ox+dist*dx-ix:oy+dist*dy-iy
                const next=((iy+1)*(n+2)+ix+1)*2+Number(side)
                if(next!==face) {
                    if(face>=0)facade(x)
                    sx0=x;h0=h;u0=u;face=next;shaded=side
                    material=wall;tileX=ix;tileY=iy
                    lift=elevation-root.elevation(iy+.5)
                    accent=root.extraction ? (iy<=wing?"#a8e8d2":iy>=n-wing-1?"#ff8561":"#ffcb71") : iy<=wing?"#62ece8":iy>=n-wing-1?"#ffbb6c":
                           ix<=wing?"#94aaff":ix>=n-wing-1?"#f985cf":root.tint[2]
                }
                prevX=x;h1=h;u1=u
            }
            if(face>=0)facade(width)
            // Wall depth is perpendicular to the camera. Shots travel along
            // the ray, including at the edges of a wide screen.
            // One soft bank of mist per open sightline, before pilots and HUD.
            if(firstFar>=0) {
                const unit=focal/range
                let rays=0, haze=0
                for(let i=firstFar;i<=depth.length;++i) {
                    const x=i*step, z=depth[i]
                    const distance=z>=minDepth ? z*Math.hypot(1,(x-half)/focal) : 0
                    if(distance>range) {
                        haze+=Math.min(1,(distance-range)/6)
                        ++rays
                    } else if(rays) {
                        const span=rays*step
                        Scenery.glow(c,x-span/2,horizon,span*.7+unit*2.35,unit*2.1,
                                     "#b9deff",.80*haze/rays*Math.min(1,span/unit))
                        rays=0;haze=0
                    }
                }
            }
            projection={p,a,cos,sin,step,depth,focal,elevation}
        }
        property Item aimSource: null
        property point previous: Qt.point(0,0)
        property real travel: 0
        function beginAim(source,point) {
            root.forceActiveFocus()
            aimSource=source;previous=Qt.point(point.x,point.y);travel=0
        }
        function dragAim(source,point,scale) {
            if(aimSource!==source)return
            const dx=point.x-previous.x,dy=point.y-previous.y
            root.rotate(dx*scale)
            // A vertical swipe is still a drag, even though it doesn't turn the camera.
            travel+=Math.hypot(dx,dy);previous=Qt.point(point.x,point.y)
        }
        function finishAim(source,point) {
            if(aimSource!==source)return
            aimSource=null
            if(point && travel+Math.hypot(point.x-previous.x,point.y-previous.y)<7)root.pulse()
        }
        MouseArea {
            id:mouseAim;anchors.fill: parent
            cursorShape: root.alive && root.activeFocus ? Qt.BlankCursor : Qt.ArrowCursor
            onPressed: mouse=>field.beginAim(mouseAim,mouse)
            onPositionChanged: mouse=>{if(pressed)field.dragAim(mouseAim,mouse,.0053)}
            onReleased: mouse=>field.finishAim(mouseAim,mouse)
            onCanceled: field.finishAim(mouseAim,null)
        }
        MultiPointTouchArea {
            id:touchAim;anchors.fill:parent;mouseEnabled:false;maximumTouchPoints:1
            onPressed: points=>field.beginAim(touchAim,points[0])
            onUpdated: points=>field.dragAim(touchAim,points[0],Math.PI*1.6/Math.max(220,field.width))
            onReleased: points=>field.finishAim(touchAim,points[0])
            onCanceled: field.finishAim(touchAim,null)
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
    // The visor is fixed to the display. Keep its soft falloff in a small
    // texture instead of evaluating a full-screen radial gradient for every ray pass.
    SceneCanvas {
        visible:root.extraction
        width:128;height:128
        transform:Scale{xScale:root.width/128;yScale:root.height/128}
        onPaint:{
            const c=getContext("2d");c.reset()
            const visor=c.createRadialGradient(64,65,0,64,65,96)
            visor.addColorStop(0,"#29f8f3c8")
            visor.addColorStop(.31,"#0aa8e7d0")
            visor.addColorStop(.68,"#49031116")
            visor.addColorStop(1,"#d301070d")
            c.fillStyle=visor;c.fillRect(0,0,width,height)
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
            (root.d.gems||[]).join(";"),root.objective.slice(0,2).join(","),root.stations.join(";")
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
                if(i<0) {
                    // Anchor the ring to the same ground plane as the floor grid.
                    // Only the icon is size-limited. Never clamp the world point.
                    const offset=(.5+view.elevation-root.elevation(v[1]))*focal/z
                    const size=Math.max(13,Math.min(76,focal/z*.69*.42))
                    if(horizon+offset+size*.22>=0 && horizon+offset-2*size<=height)
                        sprites.push({x,z,idx:i,v,size,offset})
                    return
                }
                // Keep the eye line on the silhouette at close range. The pilot
                // size is capped, so cap the elevation shift with the same scale.
                const size=Math.min(root.height*.48,focal/z*.69)
                const shift=(view.elevation-root.elevation(v[1]))*size/.69
                const offset=Math.max(-horizon+size*.55,Math.min(height-horizon-size*.49,shift))
                // A teammate may see an opponent beyond our own firing range.
                const distant=!root.ally(i) && Math.hypot(dx,dy)>=root.shotRange
                sprites.push({x,z,idx:i,v,size,offset,distant})
            }
            root.pilots.forEach((v,i)=>{if(i!==root.viewer&&v[4]&&v[0]>=0)project(v,i)})
            const markGoal=root.objective
            for(const gem of root.d.gems||[])project(gem,-1)
            for(const st of root.stations)if(st[2]>=0)project([st[0],st[1],4,st[2],st[3]],-1)
            if(markGoal[0]>=0 && (!root.extraction || root.homebound))project([markGoal[0],markGoal[1],3],-1)
            sprites.sort((a,b)=>b.z-a.z)
            // Reserve nameplates from near to far. Portraits are QML items above
            // the canvas, so the painter's order alone cannot hide a distant one.
            for(let i=sprites.length-1;i>=0;--i) {
                const t=sprites[i]
                if(t.idx<0)continue
                t.size=Math.max(26,t.size)
                if(t.distant)continue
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
                c.save()
                // Reuse the wall pass. Centre visibility alone lets shoulders and drone
                // lights bleed through cover. Clip only when a nearby face intersects.
                const range=t.idx>=0 ? s*.55 : t.v[2]===4 ? Math.max(16,Math.min(focal*.47/t.z,root.height*.3)) : s*1.6
                const first=Math.max(0,Math.floor((t.x-range)/step))
                const last=Math.min(depth.length-1,Math.floor((t.x+range)/step))
                let l=Math.floor(t.x/step),r=l
                while(l>first && depth[l-1]>=t.z)--l
                while(r<last && depth[r+1]>=t.z)++r
                if(l>first || r<last) {
                    c.beginPath();c.rect(l*step,0,(r-l+1)*step,height);c.clip()
                }
                c.translate(t.x,horizon+t.offset);c.textAlign="center"
                if(t.idx<0){
                    if(t.v[2]===4) {
                        // Suspended sentry, charge arc and a recoverable core share one footprint.
                        const armour=t.v[3], charge=t.v[4], ink=armour?"#ff795f":"#5affd6"
                        const unit=Math.max(14,Math.min(focal*.42/t.z,root.height*.26))
                        c.fillStyle="#9607101b";c.beginPath();c.ellipse(-unit*.76,-unit*.09,unit*1.52,unit*.31);c.fill()
                        c.translate(0,-.5*focal/t.z)
                        c.scale(unit/24,unit/24)
                        const glow=c.createRadialGradient(0,0,1,0,0,26)
                        glow.addColorStop(0,ink);glow.addColorStop(1,"transparent")
                        c.globalAlpha=armour ? .28+charge*.02:.55;c.fillStyle=glow;c.fillRect(-26,-26,52,52);c.globalAlpha=1
                        if(armour) {
                            const opening=charge/20
                            if(charge) {
                                Scenery.polygon(c,"#42ff6944",[-3,0,3,0,14+opening*9,24,-14-opening*9,24])
                                c.strokeStyle="#ff9570";c.lineWidth=.65
                                c.beginPath();c.moveTo(0,0);c.lineTo(16*Math.sin(opening*6.28),24);c.stroke()
                            }
                            for(const side of [-1,1]) {
                                c.save();c.scale(side,1);c.rotate(-opening*.48)
                                Scenery.polygon(c,"#172831",[2,-5,18,-10,14,4,6,9,2,6])
                                Scenery.polygon(c,"#72909a",[4,-5,18,-10,13,-4,4,0])
                                c.fillStyle=ink;c.fillRect(10,-2,4,2);c.restore()
                            }
                            Scenery.polygon(c,"#0a161c",[-9,-4,0,-12,9,-4,7,6,0,11,-7,6])
                            c.strokeStyle=ink;c.lineWidth=2;c.stroke()
                            c.fillStyle=ink;c.beginPath();c.arc(0,0,3+charge*.12,0,Math.PI*2);c.fill()
                            c.fillStyle="#ffedd0";c.fillRect(-2,-1,4,2)
                            for(let j=0;j<armour;++j)c.fillRect(j*5-armour*2.5,-15,4,2)
                            if(charge) {
                                c.beginPath();c.arc(0,0,20,-Math.PI/2,Math.PI*(charge/10-.5));c.stroke()
                            }
                        } else Info.mark(c,"core",0,0,26,ink)
                        c.restore()
                        continue
                    }
                    // Put pickups on the floor, outside the silhouette of a distant pilot.
                    const kind=t.v[2], ink=["#63f2ff","#88ff94","#ffba69","#ffdf7b"][kind]
                    const h=s, w=h*.78
                    // The marker shares the pickup's footprint and leaves the reticle clear.
                    const shared=kind===3 && root.d.gems?.some(g=>g[0]===t.v[0] && g[1]===t.v[1])
                    if(shared) {
                        c.lineWidth=2; c.strokeStyle=ink
                        c.beginPath(); c.ellipse(-w*1.13,-h*.28,w*2.26,h*.56); c.stroke()
                        Info.mark(c,root.game.mode,w*1.14,-h*.28,h*.58,ink)
                        c.restore()
                        continue
                    }
                    c.translate(0,-h*.515)
                    c.fillStyle="#a0060c22"; c.beginPath(); c.ellipse(-w*.86,h*.31,1.72*w,h*.41); c.fill()
                    c.lineWidth=1.5; c.strokeStyle=ink; c.stroke()
                    c.fillStyle=ink; c.globalAlpha=.22; c.beginPath(); c.ellipse(-w*.6,h*.32,w*1.2,h*.26); c.fill(); c.globalAlpha=1
                    if(kind===3) Info.mark(c,root.extraction?"control":root.game.mode,0,0,h,ink)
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
                    if(root.extraction && !t.v[3]) {
                        c.translate(0,s*.27)
                        c.fillStyle="#e2192431";c.beginPath();c.ellipse(-s*.36,-s*.13,s*.72,s*.26);c.fill()
                        c.fillStyle="#ff927b";c.fillRect(-s*.13,-s*.044,s*.26,s*.088);c.fillRect(-s*.044,-s*.13,s*.088,s*.26)
                        c.restore()
                        continue
                    }
                    // A loaded opponent looking straight at the viewer. Use only visible poses.
                    if(t.distant)c.globalAlpha=.42
                    else if (!root.ally(t.idx) && t.v[5] && !t.v[6]
                            && Math.cos(t.v[2]-Math.atan2(p[1]-t.v[1],p[0]-t.v[0]))>.973) {
                        c.strokeStyle="#ffab61"; c.lineWidth=2
                        c.beginPath(); c.arc(0,0,s*.41,-.8,.8); c.stroke()
                        c.beginPath(); c.arc(0,0,s*.41,Math.PI-.8,Math.PI+.8); c.stroke()
                    }
                    // Faceted visor, shoulder plates and directed thruster pods.
                    // Pose comes from visible heading and reload, never hidden input.
                    const turn=t.v[2]-a, front=Math.cos(turn)<0, yaw=Math.sin(turn)
                    const lit=t.v[9]?"#fff6ca":root.extraction?Info.playerColor(t.idx):color, fire=t.v[6]>=4
                    c.save();c.scale(s/100,s/100)
                    if(!root.extraction) {
                        c.fillStyle="#77061120";c.beginPath();c.ellipse(-31,36,62,12);c.fill()
                    }
                    if(root.wards.includes(t.idx)) {
                        c.strokeStyle="#affaff";c.fillStyle="#365ce9ff";c.lineWidth=3
                        root.shieldPath(c,0,0,48);c.fill();c.stroke()
                    }
                    // Distance, not x+y: a north-east run must still take steps.
                    const last=steps[t.idx]
                    const distance=last ? Math.hypot(t.v[0]-last.x,t.v[1]-last.y) : 0
                    const phase=last && distance<.8 ? last.phase+distance*6 : 0
                    nextSteps[t.idx]={x:t.v[0],y:t.v[1],phase}
                    const stride=Math.sin(phase)
                    if(root.extraction) {
                        Blackout.scout(c,yaw,front,stride,fire,lit,root.wards.includes(t.idx))
                    } else {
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
                    }
                    c.restore()
                    if(t.v[3]<3) {
                        const bar=Math.max(26,s*.6)
                        c.fillStyle="#14233c";c.fillRect(-bar*.5,-s*.46-3,bar,5)
                        c.fillStyle=color;c.fillRect(1-bar*.5,-s*.46-2,(bar-2)*t.v[3]/3,3)
                    }
                    if(t.label && t.x>=14 && t.x<=width-14)
                        badges[t.idx]=[Math.round(t.x),Math.round(root.height*.51+t.offset-s*.46-27)]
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
        readonly property bool protectedAim: root.guarded && charge===1
        onProtectedAimChanged:requestPaint()
        onChargeChanged:requestPaint()
        onCooldownChanged:if(charge===2)requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset()
            const empty=charge===0, ready=charge===1
            const outline="#091027"
            function trace(ink) {
                c.strokeStyle=outline;c.lineWidth=4;c.stroke()
                c.strokeStyle=ink;c.lineWidth=2;c.stroke()
            }
            c.save();c.translate(width*.5,height*.5)
            if(root.extraction && !empty) {
                c.beginPath()
                for(let i=0;i<4;i++) {
                    c.moveTo(-6,-11);c.lineTo(-11,-11);c.lineTo(-11,-6);c.rotate(Math.PI*.5)
                }
                trace(ready?"#caffee":"#ffca78")
            } else if (protectedAim) {
                root.shieldPath(c,0,0,12)
                trace("#77f6ff")
            } else {
                c.beginPath()
                for(let i=0;i<4;i++){
                    c.rotate(Math.PI*.5)
                    if(empty){c.moveTo(4,4);c.lineTo(10,10)}
                    else {
                        // Leave the helmet and both incoming-fire arcs clear at long range.
                        const r=ready ? 16 : 13, gap=ready ? .51 : .28
                        c.moveTo(r*Math.cos(gap),r*Math.sin(gap))
                        c.arc(0,0,r,gap,Math.PI*.5-gap)
                    }
                }
                trace(empty?"#ff8b89":ready?"white":"#ffcb71")
            }
            if(!empty && !ready) {
                c.beginPath();c.arc(0,0,16,-Math.PI*.5,Math.PI*(1.5-.4*cooldown))
                trace("#fff6ca")
            }
            if(!empty) {
                c.beginPath();c.arc(0,0,3.2,0,Math.PI*2);c.fillStyle=outline;c.fill()
                c.beginPath();c.arc(0,0,1.6,0,Math.PI*2);c.fillStyle="white";c.fill()
            }
            c.restore()
        }
    }
    component LifeMeter: Row {
        id: meter
        required property int remaining
        required property int size
        readonly property int limit: root.d.maxLives || 2
        spacing: 2
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTranslate("ArcadePane","Lives")+" "+remaining+"/"+limit
        ArcadeToken.Hearts {
            size: meter.size; tint: "#ff879c"
            slots: meter.limit > 2 ? 1 : 2
            remaining: meter.remaining
            Accessible.ignored: true
        }
        Text {
            visible: meter.limit > 2
            text: meter.remaining
            font.pixelSize: meter.size
            font.bold: true
            color: "white"
            anchors.verticalCenter: parent.verticalCenter
            Accessible.ignored: true
        }
    }
    // Mark only contacts in the last rendered view. A life can be lost to a
    // teammate, so personal hit credit stays on the confirmed reticle alone.
    Component {
        id: contactLoss
        SceneMotion.Transient {
            id: loss
            clock:motion; duration:880
            required property int pilot
            required property int remaining
            required property point at
            objectName:"neonContactLoss_"+pilot
            readonly property var current: root.visiblePilots[pilot]
            readonly property bool showPortrait: !current || Math.hypot(current[0]-at.x,current[1]-at.y)>48
            width:showPortrait?72:46; height:showPortrait?30:24; z:4
            x:Math.min(root.width-width-3,Math.max(3,at.x-width/2))
            y:Math.max(3,Math.min(reticle.y-height-9,at.y-height-29)-progress*16)
            opacity:Math.min(1,(1-progress)*3)
            Rectangle { anchors.fill:parent; radius:height/2; color:"#ee14162e"; border.color:"#ff8d97" }
            ArcadeAvatar {
                visible:loss.showPortrait
                pane:root.pane; seat:loss.pilot; width:24; height:24; x:3; y:3
                objectName:"neonLostPortrait_"+seat
            }
            LifeMeter {
                anchors.right:parent.right; anchors.rightMargin:5; anchors.verticalCenter:parent.verticalCenter
                size:18; remaining:loss.remaining
            }
        }
    }
    Repeater {
        model: root.game.capacity||0
        ArcadeAvatar {
            required property int index
            id: portrait
            readonly property var badge: root.visiblePilots[index]
            property int lastLives: -1
            readonly property int lives: root.pilots[index]?.[4] ?? -1
            onLivesChanged: {
                if (badge && lives>=0 && lives<lastLives && motion.exposed && root.alive && !root.ally(index))
                    contactLoss.createObject(root,{pilot:index,remaining:lives,at:Qt.point(badge[0],badge[1])})
                lastLives=lives
            }
            pane: root.pane; seat: index
            visible: !!badge && badge[1]>height && (root.pilots[index]?.[0]??-1)>=0 &&
                     !(routeHint.visible && badge[0]>routeHint.x-44 && badge[0]<routeHint.x+routeHint.width+44 &&
                       badge[1]+20>routeHint.y && badge[1]-height<routeHint.y+routeHint.height)
            x: (badge?.[0]||0)-width/2; y: (badge?.[1]||0)-height
            width: 25; height: width
            SquadMark { visible:root.ally(portrait.index) }
            // Share the horizontal gap with the next nameplate and clip at the screen edges.
            Text {
                anchors.horizontalCenter:parent.horizontalCenter
                anchors.top:parent.bottom
                width:{
                    if(!portrait.badge)return 0
                    const [x,y]=portrait.badge
                    let space=Math.min(176,2*Math.min(x,root.width-x)-6)
                    for(const other of root.visiblePilots) {
                        if(other && other!==portrait.badge && Math.abs(other[1]-y)<46)
                            space=Math.min(space,Math.abs(other[0]-x)-4)
                    }
                    return Math.max(0,space)
                }
                visible:width>=36
                text:portrait.name; textFormat:Text.PlainText
                elide:Text.ElideRight; horizontalAlignment:Text.AlignHCenter
                color:root.extraction ? "#dcfff6" : Info.playerColor(portrait.index);font.pixelSize:13;font.bold:true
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
        y:root.height-height+(discharge.opacity*height*.11+Math.abs(Math.sin(pace))*height*.05)
        SceneCanvas {
            anchors.fill:parent
            property color ink:!root.me[5]?"#ff7768":root.me[8]?"#ffbe61":root.tint[2]||"cyan"
            onInkChanged:requestPaint()
            onPaint:{
                const c=getContext("2d"); c.reset();c.scale(width/160,height/90)
                if(root.extraction) {Blackout.tool(c,ink);return}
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
            anchors.centerIn:parent
            width:9;height:parent.height;radius:5;color:"#6a56faff"
            Rectangle {anchors.centerIn:parent;width:3;height:parent.height;color:"#e9ffff"}
        }
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter
            y:parent.height-height*.5
            width:weapon.width*.36;height:width
            scale:.6+discharge.opacity*.55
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
        id:warning
        objectName:"blackoutWarning"
        readonly property var sentry:root.extraction ? root.stations[root.d.alarm] : null
        visible:root.alive && !!sentry && sentry[3]>0
        secondary:true
        bearing:visible ? Math.atan2(sentry[1]-root.eye[1],sentry[0]-root.eye[0])-root.angle : 0
        Row {
            anchors.horizontalCenter:parent.horizontalCenter; y:-4; spacing:2
            Repeater {
                model:warning.visible ? 5 : 0
                Rectangle {
                    required property int index
                    width:7; height:4
                    color:index*4<(warning.sentry?.[3]||0) ? "#ffae50" : "#722e2a"
                }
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
        id:damage
        anchors.fill:parent
        visible:hurt.running; z:4
        NumberAnimation on opacity { id:hurt; running:false; from:1; to:0; duration:1050; easing.type:Easing.InQuad }
        Sector {
            objectName:"neonIncoming"
            visible:root.hasBearing
            bearing:root.hitDirection
            fractured:root.lifeLost
        }
    }
    Text {
        visible:root.alive && root.me[5]<=1; anchors.centerIn:parent;anchors.verticalCenterOffset:26
        text:root.me[5] ? "ϟ 1" : "ϟ ×";color:root.me[5]?"#ffda79":"#ff8b89"
        style:Text.Outline;styleColor:"#161430";font.pixelSize:17;font.bold:true
    }
    // Distinguish a confirmed hit from the muzzle flash and the match score.
    Item {
        id:impact
        anchors.centerIn:reticle; z:5
        visible:confirmHit.running && root.alive
        NumberAnimation on opacity {
            id:confirmHit;running:false;from:1;to:0;duration:420;easing.type:Easing.InQuad
        }
        Repeater {
            model:4
            Item {
                required property int index
                rotation:45+index*90
                Rectangle {
                    objectName:"neonHit_"+parent.index
                    width:5;height:12;radius:2
                    x:-width/2;y:-height-21-((1-impact.opacity)*9)
                    border.color:"#072735";color:"#77ffdd"
                }
            }
        }
    }
    component HudGuard: MouseArea {
        anchors.fill: parent
        MultiPointTouchArea { anchors.fill: parent; mouseEnabled: false }
    }
    Rectangle {
        id: vitals; objectName: "neonVitals"
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
        radius:root.extraction ? 4 : 11; color:root.extraction ? "#dc0b191b" : "#dc0f1026"; border.color: root.tint[2]||"white"
        width: Math.min(186,root.width*.51); height: 86
        // Absorb touches here before they reach the aim-and-fire surface.
        HudGuard {}
        Column {
            anchors.fill: parent; anchors.margins: 7; spacing: 3
            Row {
                width: parent.width; spacing: 5
                ArcadeAvatar { pane: root.pane; seat: root.viewer; width: 30; height: width }
                Text { text: Info.clock(root.d.seconds||0); color: "white"; font.bold: true; y: 6; font.pixelSize: 14 }
                LifeMeter {
                    objectName: "neonHearts"
                    visible: !root.extraction; y: 8; size: 14; remaining: Math.max(0,root.eye[4]||0)
                }
                Text {
                    objectName:"neonLifeLoss"
                    visible:hurt.running && root.lifeLost && root.viewer===root.seat
                    text:"−1";color:"#ff9ba7";font.bold:true;font.pixelSize:15;y:5
                    opacity:damage.opacity
                }
                SceneCanvas {
                    objectName:"neonSpawnGuard"
                    Accessible.role: Accessible.StaticText
                    Accessible.name: Info.neonProtection()
                    visible:root.guarded
                    width:22;height:24;y:3
                    onVisibleChanged:if(visible)requestPaint()
                    onPaint:{
                        const c=getContext("2d");c.reset()
                        root.shieldPath(c,11,12,9)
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
                            color:index>=meter.count ? "#46445f" : meter.index ? "#ffda79" : root.extraction ? "#79e9c5" : "#61ecff"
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
        readonly property real below: radar.y+radar.height+4
        readonly property bool alongside: below+height+6>movePad.y
        anchors.left: alongside ? radar.right : radar.left
        anchors.leftMargin: alongside ? 6 : 0
        y:alongside ? radar.y : below
        spacing: 3
        Repeater {
            model: root.game.capacity||0
            ArcadeAvatar {
                required property int index
                visible: root.ally(index) && index!==root.viewer && (!root.extraction || root.d.repair===index || !root.pilots[index]?.[3])
                pane: root.pane; seat: index; width: Math.min(29,root.width*.09); height: width
                opacity: root.pilots[index]?.[4] ? 1 : .45
                HudGuard {}
                SquadMark { objectName:"neonSquadMark_"+parent.index }
                Rectangle {
                    visible:root.d.repair===index
                    anchors.right:parent.right; anchors.bottom:parent.bottom
                    width:14; height:14; radius:7; color:"#92ffd0"
                    Glyph { anchors.fill:parent; anchors.margins:1; symbol:"plus"; color:"#072333" }
                }
            }
        }
    }
    ArcadeBoard.DirectionSurface {
        id:movePad;objectName:"neonMovePad"
        visible: root.alive; anchors.left: parent.left;anchors.bottom:parent.bottom;anchors.margins:10
        z:3;width: Math.max(60,Math.min(104,root.width*.27,root.height*.34));height:width
        Rectangle { anchors.fill:parent;radius:width/2;color:"#b0162747";border.color:"#d2dffc" }
        Accessible.role:Accessible.Pane
        Accessible.name:qsTranslate("Channels","Move")
        onStep:(dx,dy)=>{
            if (!visible || !motion.exposed || steering) return
            root.forceActiveFocus()
            root.strafe=dx
            root.forward=-dy
            root.sendWalk()
        }
        property bool steering:false
        function steer(x,y,immediate) {
            if(immediate)steering=true
            else if(!steering)return
            const dx=x*2/width-1,dy=1-y*2/height
            const length=Math.hypot(dx,dy),factor=length<.12?0:Math.min(1,length)/length
            const sx=dx*factor,sy=dy*factor
            if(root.strafe===sx && root.forward===sy)return
            root.strafe=sx;root.forward=sy;root.dirty=true
            if(immediate)root.sendWalk()
        }
        function stop() {
            if(!steering)return
            steering=false;root.strafe=0;root.forward=0;root.dirty=true;root.sendWalk()
        }
        Repeater {
            model:4
            Text {
                required property int index
                color:"#d9faff";text:"▲";rotation:90*index;font.pixelSize:13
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
    PadButton {
        id:sneak
        objectName:"blackoutSneak"
        visible:root.extraction && root.alive
        // In landscape leave the strip between map and movement stick free.
        x:root.height<400 ? movePad.x+movePad.width+6 : movePad.x
        y:root.height<400 ? root.height-height-10 : movePad.y-height-6
        z:3;checkable:true
        implicitWidth:44; implicitHeight:44
        ink:root.quietStep?"#78ffcb":"#d4e2e0"
        Accessible.name:qsTranslate("ForestBoard","Speed")+" ×½ (⇧)"
        onClicked:{root.forceActiveFocus();root.sendWalk()}
        contentItem:SceneCanvas {
            readonly property bool slow:root.quietStep
            onSlowChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                c.save();c.translate(width/2,height/2)
                if(slow){c.fillStyle="#174f42";c.beginPath();c.arc(0,0,20,0,Math.PI*2);c.fill()}
                c.fillStyle=slow?"#8afed2":"#d4e2e0"
                for(let i=0;i<2;++i){
                    c.save();c.translate(i?5:-5,i?-3:3);c.rotate(i?.2:-.2)
                    c.beginPath();c.ellipse(-3.5,-8,7,11);c.fill()
                    c.fillRect(-2.5,4,5,4);c.restore()
                }
                c.restore()
            }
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
            Accessible.description:[root.wards.includes(root.seat) ? Info.neonProtection() : "",
                                    boost.visible ? qsTranslate("ArcadePane","Damage")+" "+boost.text : ""].filter(Boolean).join(" · ")
            Text {
                id:boost; objectName:"neonDamagePickup"
                anchors.right:parent.right; anchors.bottom:parent.top; anchors.bottomMargin:4
                visible:root.me[8]>0
                text:visible ? "×2  "+Info.clock(Math.ceil(root.me[8]/10)) : ""
                font.bold:true;font.pixelSize:15;color:"#ffcf89"
                style:Text.Outline;styleColor:"#1b1430";Accessible.ignored:true
            }
            enabled:root.alive
            opacity:root.me[5]?1:.64
            onPressed:{root.forceActiveFocus();root.fireHeld=true;root.pulse()}
            onReleased:root.fireHeld=false
            onCanceled:root.fireHeld=false
        }
        PadButton {
            id:spectator
            objectName:"neonSpectate"
            visible:!root.alive && !root.extraction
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
