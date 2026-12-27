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
        // Full rosters flank both gates. Leave room for the back rank, its
        // marker and the staggered start. The two sides still meet at 50%.
        const stagger=trackStep<figureSize*.5
        const margin=tall && game.capacity>8 ? Math.min(.25,portraitBand+.03+(figureSize/2+12)/Math.max(1,height)) : .07
        for(const file of files) {
            if(!file)continue
            const enemy=file[0][0]%2
            if(stagger)file.sort((a,b)=>enemy ? a[3]-b[3] : b[3]-a[3])
            let limit=1
            for(const u of file) {
                const f=(enemy?1000-u[3]:u[3])/1000
                const spawn=Math.max(0,1-2*f)*3*gap
                const p=Math.min(limit,margin+(1-2*margin)*f+spawn)
                positions[u[5]]=enemy?1-p:p
                if(stagger)limit=p-gap
            }
        }
        return {slots,fronts,blocking,sheltered,targets,positions}
    }
    readonly property int count: line.filter(k=>k>=0).length
    readonly property alias camera: field
    readonly property bool tall: height>width
    onTallChanged: field.rotateFocus(tall)
    // The first slot is 17% from the gate and extends half a token back.
    readonly property real portraitBand: .17-.084/2
    readonly property int team: seat%2
    readonly property real token: Math.min(60, Math.max(26,Math.max(width,height)*.084))
    // Offset alternating files along the lane so small fighters can stand
    // shoulder to shoulder. Both armies keep the same contact line.
    readonly property real figureSize: Math.min(token*.9, Math.min(height,width)*.92/Math.max(2,game.capacity))
    readonly property real fileWidth: Math.min(figureSize*2.8,Math.min(width,height)*Scenery.cloudBand/Math.max(1,game.capacity/2))
    readonly property real trackStep: Math.max(0,fileWidth-figureSize*.8)/3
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
    property Button editing: null
    readonly property int slot: editing?.number ?? -1
    // Keep both lanes readable until the last rank has reached the gate.
    readonly property bool planning: !d.fighting
    readonly property real deploymentOpacity: reveal.running ? reveal.amount : 1
    readonly property bool canDeploy: planning && deploymentOpacity>.3
    onPlanningChanged: {
        if (planning && visible && d.wave>1) { reveal.amount=0; reveal.restart() }
        else reveal.stop()
    }
    SequentialAnimation {
        id: reveal
        property real amount: 0
        PauseAnimation { duration: 280 }
        NumberAnimation { target:reveal; property:"amount"; from:0; to:1; duration:260; easing.type:Easing.OutCubic }
    }
    onDChanged: if((d.duels || d.scorers) && !d.fighting && d.wave!==debrief.wave) {
        debrief.wave=d.wave
        debrief.restart()
    }
    Timer { id:debrief; property int wave:-1; interval:4200 }
    readonly property bool effectRunning: effects.running || breach.running
    Timer { id: effects; interval: 450 }
    Timer { id: breach; interval: 1420 }
    component WaveChange: SceneMotion.Change {
        property int opening: -1
        readonly property bool planning: root.planning
        onPlanningChanged: {
            if (!planning) opening=value
            else if (opening>=0) Qt.callLater(summarize)
        }
        // The last hit and the planning phase can arrive in the same snapshot.
        // Reuse the label without firing the impact animation or sound again.
        function summarize() {
            if (planning && parent?.visible && value>=0 && value!==opening) display(value-opening,debrief.interval)
        }
    }
    // Keep both teams outside the pan area. The world itself keeps its size.
    readonly property real bandHeight: Math.min(50,Math.max(32,height*.09))
    readonly property real teamBand: field.enlarged ? bandHeight : 0
    ArcadeViewport {
        id: field
        gameId: "cloud"
        readonly property point first: root.deployment(0,0,root.team)
        readonly property point last: root.deployment(1,3,root.team)
        // The zoom button frames the whole formation. Pinching can go closer.
        readonly property real fit: Math.min(width/(Math.abs(first.x-last.x)+root.token),
            (root.height-2*root.bandHeight)/(Math.abs(first.y-last.y)+root.token))
        detailZoom: Math.max(1.2,Math.min(2,fit))
        width: root.width; y:root.teamBand
        height: Math.max(1,root.height-2*y)
        mapHeight:root.height
        home: Qt.point((first.x+last.x)/(2*Math.max(1,width)),(first.y+last.y)/(2*Math.max(1,mapHeight)))
        onMovementStarted: root.editing=null
        onZoomChanged: root.editing=null
    }
    ArcadeViewport.Surface {
        id: roads
        camera: field
        ArcadeLandscape { id:scenery; scene:"cloud"; match:root.game.id || ""; created:root.game.created || 0 }
        Repeater {
            model: 2
            Item {
                id: road
                opacity:root.deploymentOpacity
                enabled:root.canDeploy
                required property int index
                anchors.fill: parent
                // Match the host's previous wave, including hits outside the camera.
                readonly property var scorers: root.planning ? (root.d.scorers || []).filter(code=>Math.floor(code/3)===index) : []
                readonly property bool recap: debrief.running && root.planning && root.slot<0
                readonly property point bridge: root.spot(index,.5)
                Loader {
                    active:road.recap && road.scorers.length>0
                    x:road.bridge.x-width/2; y:road.bridge.y-height/2
                    sourceComponent:Rectangle {
                        id:crossing
                        readonly property real size:Math.min(34,Math.max(root.width,root.height)*.052,
                                                              Math.min(root.width,root.height)*.36/(road.scorers.length+1))
                        width:row.implicitWidth+8; height:row.implicitHeight+8
                        color:"#ee14263b"; border.color:"#ffdb72"; radius:Math.min(14,height/2)
                        Grid {
                            id:row
                            anchors.centerIn:parent
                            columns:root.tall ? road.scorers.length+1 : 1
                            Text {
                                width:crossing.size; height:width; horizontalAlignment:Text.AlignHCenter
                                verticalAlignment:Text.AlignVCenter
                                text:"♜";color:"#ffdb72";font.pixelSize:height*.8
                            }
                            Repeater {
                                model:road.scorers
                                ArcadeFigure {
                                    required property int index
                                    required property int modelData
                                    objectName:"cloudScorer_"+road.index+"_"+index
                                    width:crossing.size; height:width
                                    styleName:"cloud"; kind:modelData%3; ink:Info.color(root.team)
                                }
                            }
                        }
                    }
                }
                Loader {
                    active:road.recap && !road.scorers.length && (root.d.duels?.[road.index] ?? -1)>=0
                    x:road.bridge.x-width/2;y:road.bridge.y-height/2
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
                        Accessible.name: qsTr("Lane %1, slot %2").arg(road.index+1).arg(index+1)+
                                         (kind>=0 ? " · "+chooser.names[kind] : "")
                        Accessible.expanded: root.slot===number
                        background: Rectangle {
                            width:cell.width*.83; height:width; anchors.centerIn:parent
                            radius:width/2; color:cell.kind>=0 ? "#8c18374a" : "#c31c344b"
                            border.width:cell.visualFocus || root.editing===cell ? 3 : 2
                            border.color:root.editing===cell ? "#ffde7a" : cell.visualFocus || cell.hovered ? "white" :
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
                                styleName: "cloud"; zoom: field.zoom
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
                        onClicked: {
                            root.editing=root.editing===cell ? null : cell
                            if(root.editing && activeFocus && focusReason!==Qt.MouseFocusReason)
                                choices.itemAt(kind===0 ? 1 : 0).forceActiveFocus(Qt.TabFocusReason)
                        }
                    }
                }
                // One veil per approach. Keep the eight actionable slots on our side.
                Glyph {
                    readonly property point pos:root.deployment(road.index,1.5,1-root.team)
                    visible:root.planning
                    x:pos.x-width/2; y:pos.y-height/2
                    width:Math.max(18,root.token*.49); height:width
                    symbol:"eyeOff"
                    color:"#fff8dc"
                    Accessible.ignored:true
                    SceneCanvas {
                        anchors.centerIn:parent; z:-1
                        width:120; height:80; scale:parent.width/26
                        onPaint:{
                            const c=getContext("2d")
                            c.reset()
                            Scenery.glow(c,60,40,60,40,"#26374b",.95)
                            Scenery.cloudStrip(c,120,80,road.index+17)
                            Scenery.glow(c,60,40,34,30,"#101931",1)
                        }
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
                        // Passing changes the order in a file. Leave the slower
                        // fighter in place until the gap opens behind the leader.
                        const next=root.formation.positions[index]
                        progress=spawning ? next : current[0]%2 ? Math.min(progress,next) : Math.max(progress,next)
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
                    readonly property real lean:t>=1 ? 0 :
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
                        scale:.65+.6*melee.t
                    }
                    Loader {
                        active:melee.visible && !melee.heavy
                        x:melee.distance+soldier.width*.4-width/2; y:-height/2
                        width:soldier.width*.78; height:soldier.height
                        rotation:-38+melee.t*46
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
                    const track=index%4<2 ? .5 : 1.5
                    return (fileIndex-(files-1)/2)*root.fileWidth + (index%2 ? track : -track)*root.trackStep
                }
                readonly property point pos: {
                    if (!through) return root.spot(u[1]||0,progress,offset)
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
                    rotation: soldier.through ? 0 : (mirrored ? 1 : -1)*soldier.exitProgress*32
                    scale: soldier.through ?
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
                        if (!soldier.through) return root.advance(owner%2)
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
        Item {
            id: side
            required property int index
            readonly property bool lower: (root.tall || field.enlarged) && !index
            x: index ? root.width-width-6 : 6
            width: field.enlarged ? root.width-22-(index ? conditions.width : filled.width) : Math.min(214,root.width*.36)
            readonly property int barSpace: root.tall && root.game.capacity>8 ? 26 : 19
            height: field.enlarged ? root.teamBand : roster.height+barSpace
            y: (lower ? root.height-height : 0) + (field.enlarged ? 0 : lower ? -8 : 7)
            Item {
                id: roster
                // In portrait, spill the second row across the keep, never down the lane.
                readonly property int count: root.game.capacity/2
                readonly property real limit: root.tall ? root.height*root.portraitBand-side.barSpace-8 :
                                              root.height*(count>4?.059:.074)
                readonly property real size: field.enlarged ? Math.min(root.teamBand-6,(width+2)/count-2) :
                                             Math.max(12,Math.min(43,limit,(side.width+2)/Math.min(count,4)-2))
                width: field.enlarged ? side.width-castleHealth.width-9 : side.width
                height: !field.enlarged && !root.tall && count>4 ? size*2+2 : size
                x: field.enlarged && !side.index ? side.width-width : 0
                y: field.enlarged ? (side.height-height)/2 : root.tall && side.index ? side.barSpace : 0
                Repeater {
                    model: roster.count
                    ArcadeAvatar {
                        required property int index
                        focusBoard:root; pane: root.pane; seat: index*2+side.index
                        readonly property real offset: field.enlarged ? index*(width+2) : root.tall && index>=4 ?
                            root.width-12-(roster.count-index)*(width+2)+2 : index%4*(width+2)
                        x: side.index ? roster.width-offset-width : offset
                        y: !field.enlarged && !root.tall && index>=4 ? height+2 : 0
                        width: roster.size
                        height: width
                        planning: root.canDeploy
                        confirmed: !!root.d.ready?.[seat] && root.planning
                    }
                }
            }
            Rectangle {
                id: castleHealth
                objectName: "cloudHealth_"+side.index
                x: field.enlarged && side.index ? side.width-width : 0
                y: field.enlarged ? (side.height-height)/2 : root.tall && side.index ? 0 : side.height-height
                WaveChange {
                    objectName: side.index===root.team ? "arcadeGain_"+root.seat : ""
                    value: side.index===root.team ? (root.game.players?.[root.seat]?.score ?? -1) : -1
                    x: side.index ? parent.width-width-4 : 4
                    y: side.lower ? -castleHealth.y-height-6 : side.height-castleHealth.y+6
                }
                WaveChange {
                    objectName: "cloudLoss_"+side.index
                    value: root.d.lives?.[side.index] ?? -1
                    x: side.index ? -width-6 : parent.width+6
                    y: (parent.height-height)/2
                    onIndicated: if (amount<0) {
                        const keep=keeps.itemAt(side.index)
                        if (keep && !keep.running) keep.restart()
                        if (keep && !breach.running) root.cueAt("game-melt",keep,keep.width/2,keep.height/2)
                        breach.restart()
                    }
                }
                width: field.enlarged ? Math.min(160,side.width*.25) : parent.width
                height: 14; radius: 7; color: "#dc10182b"; border.color: "#99ffffff"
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
                    Behavior on width { enabled: !field.enlarged; NumberAnimation { duration: 350 } }
                }
            }
        }
    }
    Rectangle {
        id:conditions
        x: root.tall || field.enlarged ? 8 : (parent.width-width)/2
        y: field.enlarged ? (root.teamBand-height)/2 : 5
        color: "#dc151d34"; radius: height/2; width: weather.implicitWidth+24; height: 24
        Text { id:weather; anchors.centerIn: parent; font.bold: true; color: "#ffeea4"; text: [root.tall?"⇐":"⇑",root.tall?"⇒":"⇓","❄","☀","☁"][root.d.wind]+"  "+root.d.wave }
    }
    Repeater {
        model:field.enlarged ? 2 : 0
        ArcadeViewport.Contact {
            required property int index
            objectName:"cloudLane_"+index
            camera:field
            // Pan across lanes without losing the point along the route.
            readonly property point bridge:root.spot(index,.5)
            destination:root.tall ? Qt.point(bridge.x,field.area.y+field.area.height/2)
                                  : Qt.point(field.area.x+field.area.width/2,bridge.y)
            edge:field.outsideEdge(destination.x,destination.y)
            count:index+1
            visible:edge>=0 && root.slot<0
            y:edge===3 ? field.y : edge===1 ? field.y+field.height-height : (parent.height-height)/2
            Accessible.name:qsTr("Lane %1, slot %2").arg(index+1).arg("1–4")
        }
    }
    Rectangle {
        id: chooser
        function close(keyboard) {
            if(keyboard)root.editing?.forceActiveFocus(Qt.TabFocusReason)
            root.editing=null
        }
        Keys.onEscapePressed:close(true)
        visible: root.slot>=0 && !root.d.fighting
        readonly property int current: root.line[root.slot] ?? -1
        readonly property var names: [qsTr("Sprout"),qsTr("Fox"),qsTr("Giant")]
        // Keep every editable position clear. An accidental fourth choice
        // would launch the wave immediately. At high zoom use the lane gap.
        readonly property var layout: {
            if(!visible)return {x:0,y:0,columns:4,w:44,h:44}
            const point=i=>{
                const p=root.deployment(Math.floor(i/4),i%4,root.team)
                return Qt.point(p.x*field.zoom-field.contentX,field.y+p.y*field.zoom-field.contentY)
            }
            const a=point(0),b=point(7),selection=point(root.slot)
            const gap=root.token*.5*field.zoom+3, count=current>=0?4:3
            const w=root.width,h=root.height
            function fit(left,top,right,bottom) {
                left=Math.max(2,left); top=Math.max(field.y+2,top)
                right=Math.min(w-2,right); bottom=Math.min(field.y+field.height-2,bottom)
                const available=right-left-4
                const columns=available>=48*count ? count : available>=96 ? 2 : 1
                const rows=Math.ceil(count/columns)
                const sw=Math.min(88,Math.floor(available/columns)-4)
                const sh=Math.min(68,Math.floor((bottom-top-4)/rows)-4)
                if(sw<44 || sh<44)return null
                const width=(sw+4)*columns+4, height=(sh+4)*rows+4
                return {columns,w:sw,h:sh,
                        x:Math.max(left,Math.min(right-width,selection.x-width/2)),
                        y:Math.max(top,Math.min(bottom-height,selection.y-height/2))}
            }
            const left=Math.min(a.x,b.x),right=Math.max(a.x,b.x)
            const top=Math.min(a.y,b.y),bottom=Math.max(a.y,b.y)
            const above=()=>fit(0,0,w,top-gap),below=()=>fit(0,bottom+gap,w,h)
            const before=()=>fit(0,0,left-gap,h),after=()=>fit(right+gap,0,w,h)
            const space=root.tall
                ? (root.team ? below()||above() : above()||below()) || fit(left+gap,0,right-gap,h) || before() || after()
                : (root.team ? before()||after() : after()||before()) || fit(0,top+gap,w,bottom-gap) || above() || below()
            return space || fit(0,0,w,h) || {x:0,y:0,columns:count,w:44,h:44}
        }
        x:layout.x; y:layout.y
        width: kinds.width+8; height:kinds.height+8; radius: Theme.controlRadius+3
        z: 3
        color: "#ef0e1e32"
        Grid {
            id: kinds
            columns:chooser.layout.columns
            spacing: 4
            anchors.centerIn: parent
            Repeater {
                id:choices
                model: 4
                Button {
                    id: pick
                    required property int index
                    objectName: "cloudKind_"+index
                    visible:index!==3 || chooser.current>=0
                    width:chooser.layout.w; height:chooser.layout.h; padding:2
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
                        root.cue(["piece-water","piece-fire","piece-ice","game-move"][index])
                        chooser.close(activeFocus && focusReason!==Qt.MouseFocusReason)
                    }
                }
            }
        }
    }
    Rectangle {
        id:filled
        anchors.bottom: parent.bottom; anchors.bottomMargin: field.enlarged ? (root.teamBand-height)/2 : 5
        x: root.tall || field.enlarged ? root.width-width-8 : (root.width-width)/2
        visible: !root.d.fighting; color: "#dc182033"; radius: 12; width: field.enlarged ? 72 : 100; height: 24
        Row {
            anchors.centerIn: parent; spacing: field.enlarged ? 3 : 8
            Repeater {
                model: 4
                Rectangle { required property int index; width: 13; height: 13; radius: 7; color: index<root.count?"#ffdb72":"#43557a"; border.color: "#e5e9f8" }
            }
        }
    }
}
