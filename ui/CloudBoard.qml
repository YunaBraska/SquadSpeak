pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeScenery.js" as Scenery
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property var line: d.line || []
    readonly property var formation: {
        const slots=[], fronts=[-1000,2000,-1000,2000], files=[], positions=[]
        for (const unit of d.units||[]) {
            slots[unit[5]]=unit
            const file=2*unit[0]+unit[1]
            if(!files[file])files[file]=[]
            files[file].push(unit)
            const side=unit[0]%2, i=unit[1]*2+side
            fronts[i]=side ? Math.min(fronts[i],unit[3]) : Math.max(fronts[i],unit[3])
        }
        const blocking=[], sheltered=[], targets=[]
        for(const link of d.strikes||[]) targets[link>>6]=link%64
        for(const link of d.blocks||[]) {
            blocking[link>>6]=true
            sheltered[link%64]=true
        }
        // Each owner can deploy up to four fighters on a single lane.
        // Leave room behind the leading rank at spawn, tapering to the true
        // contact line. Sort at snapshot time so a faster fox can overtake.
        const gap=Math.min(.066,figureSize*(game.capacity<=2 ? .46 : .84)/Math.max(1,width,height))
        for(const file of files) {
            if(!file)continue
            const enemy=file[0][0]%2
            file.sort((a,b)=>enemy ? a[3]-b[3] : b[3]-a[3])
            let limit=1
            for(const u of file) {
                const f=(enemy?1000-u[3]:u[3])/1000
                const spawn=Math.max(0,1-2*f)*3*gap
                const p=Math.min(limit,.07+.86*f+spawn)
                positions[u[5]]=enemy?1-p:p
                limit=p-gap
            }
        }
        return {slots,fronts,blocking,sheltered,targets,positions}
    }
    readonly property int count: line.filter(k=>k>=0).length
    readonly property alias camera: field
    readonly property bool tall: height>width
    readonly property int team: seat%2
    readonly property real token: Math.min(60, Math.max(26,Math.max(width,height)*.084))
    // Offset alternating files along the lane so small fighters can stand
    // shoulder to shoulder. Both armies keep the same contact line.
    readonly property real figureSize: Math.min(token*.9, Math.min(height,width)*.92/Math.max(2,game.capacity))
    function lifeFraction(side) {
        return Math.max(0,(d.lives?.[side] ?? 0)/(24+4*game.capacity))
    }
    function spot(lane,progress,offset=0) {
        const fraction=Scenery.cloudLane(tall,lane)
        const across=fraction*Math.min(width,height)+offset
        return tall ? Qt.point(across,height*(1-progress)) : Qt.point(width*progress,across)
    }
    function advance(side) {
        const sign=side ? -1 : 1
        return tall ? Qt.point(0,-sign) : Qt.point(sign,0)
    }
    function deployment(lane,i,side) {
        const distance=.17+i*.086
        return spot(lane,side ? 1-distance : distance)
    }
    property int slot: -1
    // Keep both lanes readable until the last rank has reached the gate.
    readonly property bool planning: !d.fighting
    onPlanningChanged: {
        if (planning && visible && !Theme.reducedMotion && d.wave>1) { reveal.amount=0; reveal.restart() }
        else reveal.stop()
    }
    SequentialAnimation {
        id: reveal
        property real amount: 0
        PauseAnimation { duration: 280 }
        NumberAnimation { target:reveal; property:"amount"; from:0; to:1; duration:260; easing.type:Easing.OutCubic }
    }
    onDChanged: if(d.duels && !d.fighting && d.wave!==debrief.wave) {
        debrief.wave=d.wave
        debrief.restart()
    }
    Timer { id:debrief; property int wave:-1; interval:4200 }
    readonly property bool effectRunning: effects.running || breach.running
    Timer { id: effects; interval: 450 }
    Timer { id: breach; interval: 1420 }
    ArcadeViewport {
        id: field
        gameId: "cloud"
        detailZoom: Math.max(2,Math.min(3.2,36/Math.max(1,root.figureSize)))
        anchors.fill: parent
        home: root.tall ? Qt.point(.5,root.team ? .31 : .69) : Qt.point(root.team ? .69 : .31,.5)
        onMovementStarted: root.slot=-1
        onZoomChanged: root.slot=-1
    }
    ArcadeViewport.Surface {
        id: roads
        camera: field
        ArcadeLandscape { id:scenery; scene:"cloud"; match:root.game.id || "" }
        Repeater {
            model: 2
            Item {
                id: road
                opacity:reveal.running ? reveal.amount : 1
                enabled:opacity>.3
                required property int index
                anchors.fill: parent
                Loader {
                    active:debrief.running && (root.d.duels?.[road.index] ?? -1)>=0 && !root.d.fighting && root.slot<0
                    readonly property point pos:root.spot(road.index,.5)
                    x:pos.x-width/2;y:pos.y-height/2
                    width:Math.min(96,root.token*1.72);height:width*.46
                    sourceComponent:Row {
                        id:pair
                        objectName:"cloudClash_"+road.index
                        readonly property int result:root.d.duels?.[road.index] ?? 0
                        readonly property int victor:Math.floor(result/9)
                        ArcadeFigure { width:pair.height;height:width;styleName:"cloud";kind:Math.floor(pair.result%9/3);ink:Info.color(pair.victor) }
                        Text { text:"›"; color:"#ffe29c";font.bold:true;font.pixelSize:pair.height*.75;style:Text.Outline;styleColor:"#161637" }
                        ArcadeFigure { width:pair.height*.84;height:width;styleName:"cloud";kind:pair.result%3;ink:Info.color(1-pair.victor);mirrored:true;opacity:.72;rotation:18 }
                    }
                }
                Repeater {
                    model: root.d.fighting ? 0 : 4
                    Button {
                        id: cell
                        required property int index
                        readonly property int number: road.index*4+index
                        readonly property int kind: root.line[number] ?? -1
                        readonly property bool covered: kind>=0 && root.line.slice(road.index*4,number).includes(2)
                        readonly property bool swarm: kind===0 && root.line.slice(road.index*4,road.index*4+4).filter(k=>k===0).length>=3
                        readonly property point pos: root.deployment(road.index,index,root.team)
                        objectName: "cloudSlot_"+number
                        width:root.token; height:width; x:pos.x-width/2; y:pos.y-height/2
                        padding: 0
                        enabled: !root.d.ready?.[root.seat] && (kind>=0 || root.count<4)
                        Accessible.name: qsTr("Lane %1, slot %2").arg(road.index+1).arg(index+1)
                        background: Rectangle {
                            width:cell.width*.83; height:width; anchors.centerIn:parent
                            radius:width/2; color:cell.kind>=0 ? "#8c18374a" : "#c31c344b"
                            border.width:2
                            border.color:root.slot===cell.number ? "#ffde7a" : cell.hovered ? "white" :
                                root.d.breach & (1<<road.index) ? "#ff9676" : Info.color(root.team)
                            Text {
                                visible:cell.index===0 && !!(root.d.breach & (1<<road.index))
                                anchors.right:parent.right; anchors.top:parent.top; anchors.margins:-3
                                text:"!"; font.pixelSize:Math.max(14,parent.width*.42); font.bold:true
                                color:"#ffd392";style:Text.Outline;styleColor:"#951b12"
                            }
                            Rectangle {
                                anchors.fill:parent; anchors.margins:4; radius:width/2
                                color:"transparent"; border.color:"#84d9edff"
                            }
                        }
                        contentItem: Item {
                            ArcadeFigure {
                                anchors.fill: parent; visible: cell.kind>=0
                                kind: Math.max(0,cell.kind); ink: Info.color(root.team); course:root.advance(root.team)
                                styleName: "cloud"
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: cell.kind<0; text:"+"; color:"#fff4c9"
                                font.pixelSize:Math.min(26,root.token*.58); font.bold:true
                            }
                        }
                        Rectangle {
                            id: coverMark
                            objectName: "cloudCover_"+cell.number
                            visible: cell.covered || cell.swarm
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            width: Math.min(24,Math.max(17,cell.width*.39)); height: width; radius: width/2
                            color: "#10273e"; border.color: cell.swarm ? "#aff589" : "#b8ecff"
                            Glyph {
                                visible: !cell.swarm; symbol: "shield"; color: coverMark.border.color
                                anchors.fill: parent; anchors.margins: 3
                            }
                            Text { visible: cell.swarm; anchors.centerIn: parent; text: "»"; color: parent.border.color; font.bold: true }
                        }
                        onClicked:root.slot=root.slot===number?-1:number
                    }
                }
                Repeater {
                    model: root.d.fighting ? 0 : 4
                    Rectangle {
                        required property int index
                        readonly property point pos:root.deployment(road.index,index,1-root.team)
                        width:root.token*.68; height:width
                        x:pos.x-width/2; y:pos.y-height/2
                        radius:width/2; color:"#cf211936"; border.color:Info.color(1-root.team); border.width:2
                        Text { anchors.centerIn:parent; text:"?"; color:parent.border.color; font.bold:true; font.pixelSize:parent.width*.55 }
                    }
                }
            }
        }
        Repeater {
            id: keeps
            model: 2
            ArcadeBurst {
                id: keep
                required property int index
                readonly property var gate: Scenery.cloudKeep(root.width,root.height,index===1)
                x:gate[0]-width/2; y:gate[1]-height/2
                width:Math.min(root.width,root.height)*.34; height:width; z:2
                ink:"#ffcd74"
                readonly property real life:root.lifeFraction(index)
                Loader {
                    // Show lasting damage on the building itself, with no off-camera work.
                    active:keep.life<.75 && keep.visible &&
                           (!field.enlarged || field.inView(keep.x,keep.y,keep.width))
                    x:keep.width*(keep.index ? .18 : .55);y:keep.height*.19
                    width:keep.width*.28;height:width
                    sourceComponent:SceneMotion.Blaze { sourceIndex:keep.index;clock:scenery;severe:keep.life<.38 }
                }
            }
        }
        Repeater {
            id:ranks
            // Slots survive the planning transition so the last contact can finish.
            model: root.game.capacity*4
            Item {
                id: soldier
                // Sort by foot position in bands, including the vertical phone layout.
                z: .1+Math.floor((y+height*.84)/depthStep)*depthStep/Math.max(1,roads.height)
                readonly property real depthStep: Math.max(4,height*.32)
                required property int index
                readonly property var current: root.formation.slots[index]
                // Slots are stable until the next wave. Keep the last pose in place
                // for the exit, never move a removed unit back to its spawn.
                property var u: []
                property int hp: 0
                property int distance: 0
                property real progress: 0
                property double departed: 0
                property int fullHealth: 1
                property int credit: -1
                property bool through: false
                readonly property int exitDuration: !through ? 420 : u[0]===root.seat ? 1120 : 660
                readonly property real exitProgress: departed ? scenery.fraction(departed,exitDuration) : 0
                onCurrentChanged: {
                    if (current) {
                        const spawning=!u.length || departed!==0
                        if (departed) { departed=0; through=false }
                        if (spawning) {
                            fullHealth=(current[2]===2 ? 13 : 8)+(root.d.wind===2 ? 2 : 0)
                            credit=-1
                        }
                        // Only the last approach needs the previous public score.
                        if (current[0]%2 ? current[3]<100 : current[3]>900)
                            credit=root.pane.game.players[current[0]].score
                        progress=root.formation.positions[index]
                        // Only the two live values change. Replacing the complete
                        // tuple also invalidates the file, colour, size and facing.
                        hp=current[4]
                        distance=current[3]
                        if (spawning) u=current
                        if(spawning)march.finish()
                    } else if (u.length && !departed && visible && scenery.travelActive) {
                        // Only the scorer at the enemy gate advances. A kill elsewhere
                        // in the same wave cannot claim another player's hit.
                        through=credit>=0 && root.pane.game.players?.[u[0]]?.score>credit
                        departed=scenery.animateFor(exitDuration)
                        if (!through) impact.restart()
                        effects.restart()
                    } else if (!departed) u=[]
                }
                function retire() {
                    if (!current && exitProgress>=1) { u=[]; departed=0; through=false }
                }
                onExitProgressChanged: if (exitProgress>=1) Qt.callLater(retire)
                objectName: !departed ? "" : through ? "cloudBreakthrough" : "cloudDeparture"
                readonly property int targetSlot: root.formation.targets[index] ?? -1
                onTargetSlotChanged: {
                    if(targetSlot<0 || !visible || !u.length)return
                    const other=ranks.itemAt(targetSlot)
                    if(!other?.visible){fighter.strike();return}
                    const dx=other.x-x,dy=other.y-y
                    fighter.strike(Qt.point(dx,dy))
                    if(fighter.kind===0) {
                        // Only the leafling has reach. Keep the impact point even
                        // when the next snapshot has already removed its target.
                        slash.from=Qt.point(width/2,height/2)
                        slash.to=Qt.point(dx+width/2,dy+height/2)
                        slash.launch()
                    } else {
                        melee.direction=Math.atan2(dy,dx)
                        melee.distance=Math.max(0,Math.hypot(dx,dy)-width*.72)
                        melee.started=scenery.animateFor(425)
                    }
                    if(!root.formation.blocking[targetSlot])root.cueAt(["game-wind","game-wind","piece-core"][fighter.kind],other,other.width/2,other.height/2,true)
                }
                SceneMotion.Trace {
                    id:slash;from:Qt.point(0,0);to:Qt.point(0,0)
                    objectName:running ? "cloudProjectile" : ""
                    duration:320;ink:fighter.ink
                }
                // Follow the actual contact vector, including portrait battles.
                // The fox swipes, the giant drives a shock ring into the ground.
                Item {
                    id:melee
                    property double started:0
                    property real direction:0
                    property real distance:0
                    readonly property real t:started ? scenery.fraction(started,425) : 1
                    function settle() { if(t>=1)started=0 }
                    onTChanged: if(t>=1 && started)Qt.callLater(settle)
                    readonly property bool heavy:fighter.kind===2
                    readonly property real lean:Theme.reducedMotion || t>=1 ? 0 :
                        Math.min(1,t*5)*Math.min(1,(1-t)*1.6)*Math.min(distance,soldier.width*1.35)
                    objectName:visible ? "cloudMelee" : ""
                    visible:t<1 && t>=.16
                    x:soldier.width/2; y:soldier.height/2
                    rotation:direction*180/Math.PI
                    opacity:Math.min(1,(1-t)*2.2)
                    z:3
                    Rectangle {
                        x:melee.distance+soldier.width*.4-width/2;y:-height/2
                        visible:melee.heavy
                        width:soldier.width*1.18
                        height:soldier.height*.75
                        color:"transparent";radius:width/2
                        border.color:"#ffcd76"
                        border.width:Math.max(1.6,soldier.width*.062)
                        scale:Theme.reducedMotion ? 1 : .65+.6*melee.t
                    }
                    Loader {
                        active:melee.visible && !melee.heavy
                        x:melee.distance+soldier.width*.4-width/2; y:-height/2
                        width:soldier.width*.78; height:soldier.height
                        rotation:Theme.reducedMotion ? -20 : -38+melee.t*46
                        sourceComponent:SceneMotion.Sweep {claws:true}
                    }
                }
                property double protectedAt:0
                readonly property bool guarding: !!root.formation.blocking[index]
                readonly property bool covered: !!root.formation.sheltered[index]
                onGuardingChanged: if(guarding && visible && u.length) {
                    brace.restart();root.cueAt("game-ward",soldier,width/2,height/2,true)
                }
                onCoveredChanged: if(covered && visible && u.length)protectedAt=scenery.animateFor(480)
                readonly property real coverProgress: protectedAt ? scenery.fraction(protectedAt,480) : 1
                function settleCover() { if(coverProgress>=1)protectedAt=0 }
                onCoverProgressChanged: if(coverProgress>=1 && protectedAt)Qt.callLater(settleCover)
                readonly property real duck: protectedAt ? Math.sin(Math.PI*coverProgress) : 0
                visible: u.length>0 && (!field.enlarged || field.inView(x,y,width))
                width: root.figureSize
                height: width
                readonly property int fileIndex: Math.floor((u[0]||0)/2)
                readonly property real offset: {
                    // Fan out successive ranks only within their player's file.
                    // Dense formations spend the available width on distinct owners first.
                    const files=root.game.capacity/2
                    const gap=Math.min(width*1.82,Math.min(root.width,root.height)*.35/files)
                    const spread=Math.max(0,gap-width*.8)*.46
                    return (fileIndex-(files-1)/2)*gap + (index%2 ? spread : -spread)
                }
                readonly property point pos: {
                    if (!through || Theme.reducedMotion) return root.spot(u[1]||0,progress,offset)
                    const gate=Scenery.cloudKeep(root.width,root.height,u[0]%2===0)
                    // Keep the scoring file visible against the battlements.
                    const spread=((index%4)-1.5)*Math.min(width*.62,Math.min(root.width,root.height)*.053)
                    return root.tall ? Qt.point(gate[0]+spread,gate[1]) : Qt.point(gate[0],gate[1]+spread)
                }
                SceneMotion.Travel {
                    id:march; stride:Math.max(1,soldier.width*1.35)
                    clock:scenery; duration:soldier.through ? 440 : 120; animate:soldier.visible
                    destination:soldier.pos
                }
                x: Math.max(0,Math.min(roads.width-width,march.cx-width/2))
                y: Math.max(0,Math.min(roads.height-height,march.cy-height/2))
                StrategyUnit {
                    id:fighter
                    anchors.fill: parent
                    clock:scenery; styleName: "cloud"; moving: march.moving
                    // A small rear rank only needs four of the cached walk poses.
                    // Melee, wind-up and impact always keep their full sequence.
                    strideFrame: {
                        const u=soldier.u
                        if (!u.length || width*zoom>=28 || preparation>0) return march.strideFrame
                        const front=root.formation.fronts[u[1]*2+u[0]%2]
                        return Math.abs(front-soldier.distance)>45 ? march.strideFrame & 6 : march.strideFrame
                    }
                    actorId: soldier.index; zoom: field.zoom
                    preparation: {
                        if (!soldier.visible || !march.moving) return 0
                        const u=soldier.u, x=root.formation.fronts[u[1]*2+1-u[0]%2]
                        const gap=Math.abs(x-soldier.distance)-(kind===0 ? 123 : 62)
                        return Math.max(0,Math.min(1,1-gap/90))
                    }
                    kind: soldier.u[2] || 0
                    owner: soldier.u[0] ?? -1
                    ink: Info.color(owner%2)
                    opacity: root.emphasis(owner)*(1-soldier.exitProgress*soldier.exitProgress)
                    transformOrigin: Item.Bottom
                    rotation: Theme.reducedMotion || soldier.through ? 0 : (mirrored ? 1 : -1)*soldier.exitProgress*32
                    scale: Theme.reducedMotion ? 1 : soldier.through ?
                        1+(selected ? Math.min(.72,16/width) : .15)*Math.sin(Math.PI*soldier.exitProgress) :
                        1-.48*soldier.exitProgress-.18*soldier.duck
                    transform: Translate {
                        readonly property real push:scenery.activeScene && brace.running ?
                            soldier.width*.19*guardPlate.opacity : 0
                        x:melee.lean*Math.cos(melee.direction)+fighter.course.x*push
                        y:melee.lean*Math.sin(melee.direction)+fighter.course.y*push
                    }
                    health: soldier.through ? 1 : soldier.hp / soldier.fullHealth
                    course: {
                        if (!soldier.through || Theme.reducedMotion) return root.advance(owner%2)
                        const from=root.spot(soldier.u[1],soldier.progress,soldier.offset)
                        return Qt.point(soldier.pos.x-from.x,soldier.pos.y-from.y)
                    }
                    selected: soldier.u[0] === root.seat
                    onEffectRunningChanged: if (effectRunning) effects.restart()
                    onDamaged:impact.restart()
                    Rectangle {
                        id:guardPlate
                        rotation:(root.tall?90:0)+(scenery.activeScene ? (fighter.owner%2?-1:1)*18*(1-opacity) : 0)
                        width:parent.width*.28;height:parent.height*1.16;radius:width/2
                        x:(1+fighter.course.x)*parent.width/2-width/2
                        y:(1+fighter.course.y)*parent.height/2-height/2
                        color:"#b37df9fc";border.color:"#fffcca";border.width:2
                        opacity:0
                        NumberAnimation on opacity { id:brace;running:false;from:1;to:0;duration:730;easing.type:Easing.InQuad }
                    }
                    ArcadeBurst {id:impact;width:parent.width*2.35;height:width;anchors.centerIn:parent;ink:"#ffb249"}
                }
            }
        }
    }
    Repeater {
        model: 2
        Column {
            id: side
            required property int index
            x: index ? root.width-width-6 : 6
            width: Math.min(214,root.width*.36)
            y: root.tall && !index ? root.height-height-8 : 7
            spacing: 4
            Grid {
                columns: Math.min(4,root.game.capacity/2)
                layoutDirection: side.index ? Qt.RightToLeft : Qt.LeftToRight
                anchors.right: side.index ? parent.right : undefined
                spacing: 2
                Repeater {
                    model: root.game.capacity/2
                    ArcadeAvatar {
                        required property int index
                        focusBoard:root; pane: root.pane; seat: index*2+side.index; showGain:true
                        width: Math.min(43,(side.width-8)/Math.min(root.game.capacity/2,4),root.height*(root.game.capacity>8?.059:.074))
                        height: width
                        confirmed: !!root.d.ready?.[seat] && !root.d.fighting
                    }
                }
            }
            Rectangle {
                id: castleHealth
                objectName: "cloudHealth_"+side.index
                SceneMotion.Change {
                    objectName: "cloudLoss_"+side.index
                    value: root.d.lives?.[side.index] ?? -1
                    x: side.index ? 2 : parent.width-width-2
                    y: root.tall && !side.index ? -height : parent.height+2
                    onIndicated: if (amount<0) {
                        const keep=keeps.itemAt(side.index)
                        if (keep && !keep.running) keep.restart()
                        if (keep && !breach.running) root.cueAt("game-melt",keep,keep.width/2,keep.height/2)
                        breach.restart()
                    }
                }
                width: parent.width; height: 14; radius: 7; color: "#dc10182b"; border.color: "#99ffffff"
                readonly property real fraction: root.lifeFraction(side.index)
                Accessible.role: Accessible.ProgressBar
                Accessible.name: Math.round(fraction*100)+"%"
                SceneCanvas {
                    id: castle
                    z: 2
                    anchors.verticalCenter: parent.verticalCenter
                    x: side.index ? parent.width-width : 0
                    width: 30; height: 24
                    property real life: castleHealth.fraction
                    onLifeChanged: requestPaint()
                    onPaint: {
                        const c=getContext("2d"); c.reset()
                        c.fillStyle="#ecd59d"; c.strokeStyle="#493b56"; c.lineWidth=1.5
                        c.beginPath()
                        const pts=[2,23,2,7,5,7,5,3,9,3,9,7,12,7,12,1,16,1,16,7,19,7,19,3,23,3,23,7,27,7,27,23]
                        for(let i=0;i<pts.length;i+=2) c.lineTo(pts[i],pts[i+1])
                        c.closePath(); c.fill(); c.stroke()
                        c.fillStyle="#574567"; c.fillRect(12,15,5,8)
                        if(life<.7) {
                            c.strokeStyle="#8b454a"; c.lineWidth=1.5; c.beginPath()
                            c.moveTo(20,7); c.lineTo(17,11); c.lineTo(20,13); c.lineTo(18,16)
                            c.stroke()
                        }
                        if(life<.35) {
                            c.beginPath(); c.moveTo(6,7); c.lineTo(9,12); c.lineTo(6,16); c.lineTo(8,21); c.stroke()
                        }
                    }
                }
                Rectangle {
                    height: 10; y: 2; radius: 5; width: (parent.width-4)*parent.fraction
                    x: side.index ? parent.width-2-width : 2
                    color: Info.color(side.index)
                    Behavior on width { NumberAnimation { duration: Theme.reducedMotion ? 0 : 350 } }
                }
            }
        }
    }
    Rectangle {
        x: root.tall ? 8 : (parent.width-width)/2; y: 9
        color: "#dc151d34"; radius: 14; width: root.width*.21; height: 30
        Text { anchors.centerIn: parent; font.bold: true; color: "#ffeea4"; text: [root.tall?"⇐":"⇑",root.tall?"⇒":"⇓","❄","☀","☁"][root.d.wind]+"  "+root.d.wave }
    }
    Rectangle {
        id: chooser
        visible: root.slot>=0 && !root.d.fighting
        readonly property int current: root.line[root.slot] ?? -1
        readonly property var names: [qsTr("Sprout"),qsTr("Fox"),qsTr("Giant")]
        readonly property real side: Math.min(96,(root.width-24)/4)
        readonly property point center:root.deployment(Math.floor(root.slot/4),root.slot%4,root.team)
        readonly property real cy:center.y*field.zoom-field.contentY
        x: Math.max(2,Math.min(root.width-width-2,center.x*field.zoom-field.contentX-width/2))
        y: Math.max(2,Math.min(root.height-height-2,cy+(cy>root.height/2 ? -height-root.token*.62*field.zoom : root.token*.62*field.zoom)))
        width: kinds.width+8; height: Math.max(52,side*.77)+8; radius: Theme.controlRadius+3
        z: 3
        color: "#ef0e1e32"
        Row {
            id: kinds
            spacing: 4
            anchors.centerIn: parent
            Repeater {
                model: 4
                Button {
                    id: pick
                    required property int index
                    objectName: "cloudKind_"+index
                    visible:index!==3 || chooser.current>=0
                    width: index===3 ? 46 : chooser.side; height: chooser.height-8; padding: 2
                    Accessible.name: index===3 ? qsTr("Remove") :
                        chooser.names[index]+" › "+chooser.names[(index+1)%3]
                    Accessible.checked: index===chooser.current
                    enabled: index!==chooser.current
                    background: ArcadeKey {
                        control:pick; selected:!pick.enabled
                        surface:pick.index===3 ? "#502e36" : "#1d384d"
                        ink:pick.index===3 ? "#ffac96" : selected ? "#ffdf88" : Info.color(root.team)
                    }
                    contentItem: Item {
                        ArcadeFigure {
                            visible:pick.index!==3; anchors.verticalCenter:parent.verticalCenter
                            width:Math.min(parent.height,parent.width*.69); height:width
                            kind:Math.min(2,pick.index); ink:Info.color(root.team); styleName:"cloud"
                        }
                        ArcadeToken.Advantage {
                            visible:pick.index!==3
                            anchors.right:parent.right; anchors.bottom:parent.bottom
                            kind:pick.index; rival:Info.color(1-root.team); styleName:"cloud"
                        }
                        Glyph {
                            visible:pick.index===3; anchors.centerIn:parent
                            width:24; height:24; symbol:"remove"; color:"#ffbfac"
                        }
                    }
                    onClicked: {
                        root.play({op:"place",lane:Math.floor(root.slot/4),slot:root.slot%4,kind:index===3?-1:index})
                        root.cue(["piece-water","piece-fire","piece-ice","game-move"][index]); root.slot=-1
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 7
        x: root.tall ? root.width-width-8 : (root.width-width)/2
        visible: !root.d.fighting; color: "#dc182033"; radius: 15; width: 120; height: 30
        Row {
            anchors.centerIn: parent; spacing: 8
            Repeater {
                model: 4
                Rectangle { required property int index; width: 13; height: 13; radius: 7; color: index<root.count?"#ffdb72":"#43557a"; border.color: "#e5e9f8" }
            }
        }
    }
}
