pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "StormScenery.js" as Field

ArcadeBoard {
    id: root
    signal hit(int lane, int side, bool fatal, int targetKind)
    readonly property int side: Math.max(0,seat)%2
    readonly property var colors: [Info.color(0),Info.color(1)]
    readonly property var names: [qsTranslate("CloudBoard","Sprout"),qsTranslate("CloudBoard","Fox"),qsTranslate("CloudBoard","Giant")]
    readonly property var rows: d.units || []
    // Host snapshots replace the array on each tick, even on unchanged terrain.
    readonly property string terrainKey: JSON.stringify(d.terrain || [0,0,0])
    readonly property var ground: JSON.parse(terrainKey)
    readonly property int crossing: d.crossing || 0
    readonly property int links: d.links || 0
    readonly property bool motion: scenery.activeScene
    readonly property bool compact: height<405
    readonly property bool effectRunning: blocked.running || effects.running
    readonly property var limits: pane.network.arcadeRules.storm
    function price(kind) { return kind+2-Number(d.supply===1 && !d.spent) }
    property int selected: 0
    property int targetLane: -1
    readonly property int aimedLane: {
        if (targetLane>=0 || dragging) return targetLane
        for (let lane=0;lane<destinations.count;++lane)
            if (destinations.itemAt(lane)?.visualFocus) return lane
        return -1
    }
    property bool dragging: false
    property point ghost
    property bool started: false
    property int occupied: 0
    property int full: 0
    readonly property bool affordable: d.power>=price(selected)*100
    function available(lane) { return lane>=0 && affordable && !(full & (1<<lane)) }
    readonly property bool shifting: d.seconds>0 && d.seconds<=3
    onShiftingChanged: if(shifting && started)cue("game-rigging",true)
    function sendUnit(lane) {
        if(lane<0 || lane>2) return
        if(!available(lane)) {
            blocked.restart()
            return
        }
        blocked.stop()
        choosing.stop()
        play({op:"deploy",kind:selected,lane:lane})
    }
    function dropLane(point) {
        if (!bridges.contains(bridges.mapFromItem(root,point))) return -1
        const local=field.mapFromItem(root,point)
        return field.contains(local) ? field.laneAt(local.x,local.y) : -1
    }
    function clearDrag() { dragging=false; targetLane=-1 }
    onVisibleChanged: if(!visible) clearDrag()
    Timer { id: blocked; interval: 800 }
    Timer { id: choosing; interval: 2500 }
    Timer { id: effects; interval: 700 }
    ListModel { id: pieces }
    property int approaching: 0
    // A unit keeps its delegate as neighbours leave. Only motion is interpolated locally.
    onRowsChanged: {
        let i=0, fronts=0, held=0, filled=0, marked=0
        const flank=[0,0,0,0,0,0], queued=[0,0,0], hits=[]
        function fallen() {
            const victim=pieces.get(i)
            const actor=fighters.itemAt(i)
            if (actor?.visible && scenery.travelActive && d.units && victim.distance>=141)
                defeat.createObject(field,{uid:victim.uid,kind:victim.kind,owner:victim.owner,
                    foot:Qt.point(actor.x/field.width,actor.y/field.height),width:actor.extent,z:actor.z,
                    course:Qt.point(actor.pos.dx,actor.pos.dy)})
            hits.push([victim.lane,1-victim.owner%2,true,victim.kind])
            pieces.remove(i)
        }
        for(const row of rows) {
            while(i<pieces.count && pieces.get(i).uid!==row[0]) fallen()
            const file=3*(row[1]%2)+row[2]
            if(row[4]>141) fronts|=1<<file
            if(row[4]===180) held|=1<<file
            if(row[1]%2===side && ++queued[row[2]]>=limits.laneLimit) filled|=1<<row[2]
            // The first local fighter on each lane carries the pointer.
            // Keep the ownership ring on every reserve, including behind allies.
            const pointer=row[1]===seat && !(marked & (1<<row[2]))
            if (pointer) marked|=1<<row[2]
            if(i===pieces.count) {
                effects.restart()
                pieces.append({uid:row[0],pointer:pointer,flank:flank[file],owner:row[1],lane:row[2],kind:row[3],distance:row[4],hp:row[5]})
                started=true
                if(row[1]===seat) cue("game-choose")
            } else {
                const unit=pieces.get(i)
                if(unit.pointer!==pointer) pieces.setProperty(i,"pointer",pointer)
                if(unit.distance!==row[4]) pieces.setProperty(i,"distance",row[4])
                if(unit.hp!==row[5]) {
                    hits.push([row[2],1-row[1]%2,false,row[3]])
                    pieces.setProperty(i,"hp",row[5])
                }
            }
            flank[file]=1-pieces.get(i).flank
            ++i
        }
        approaching=fronts
        occupied=held
        full=filled
        while(pieces.count>i) fallen()
        // The host resolves both lines together. Settle both health bars and
        // advance both front ranks before playing either side's response.
        if (hits.length) effects.restart()
        for (const [lane,team,fatal,kind] of hits) hit(lane,team,fatal,kind)
    }

    Rectangle { anchors.fill: parent; radius: 11; color: "#101e34" }
    Item {
        id: header; z: 9
        width: parent.width; height: root.compact?35:47
        Repeater {
            model: 2
            Item {
                id: score
                required property int index
                readonly property int team: index===0?root.side:1-root.side
                readonly property int value: root.d.points?.[team] || 0
                SceneMotion.Change {
                    objectName: "stormGain_"+score.team
                    value: score.value
                    // The host credits a team total. Anchor it to the island
                    // only when the scoring tick has one unambiguous source.
                    property int lane: -1
                    onIndicated: {
                        const held=root.d.control || []
                        const first=held.indexOf(score.team)
                        lane=first===held.lastIndexOf(score.team) ? first : -1
                    }
                    readonly property var island: active && lane>=0 && !bridges.enlarged ? destinations.itemAt(lane) : null
                    parent: island ? field : score
                    z: island ? field.height+3 : 8
                    color: root.colors[score.team]
                    x: island ? island.pos.x-island.width*.17-width/2 : score.index===0 ? score.width-width : 0
                    y: island ? island.pos.y+island.height*.43-height/2 : score.height
                }
                x: index===0?6:header.width-width-6
                width: (header.width-26)/2; height: header.height
                Row {
                    anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -3
                    x: score.index===0?0:parent.width-width; spacing: -2
                    Repeater {
                        model: (root.game.capacity||0)/2
                        ArcadeAvatar {
                            required property int index
                            focusBoard:root; pane: root.pane; seat: score.team+index*2
                            height: width; width: Math.min(header.height-12,(score.width-52)*2/root.game.capacity+1)
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -3
                    x: score.index===0?parent.width-width:0
                    color: root.colors[score.team]; font.bold:true; font.pixelSize:root.width<400?14:17
                    text:score.value+"/60"
                    Accessible.name: Info.teamName(root.game.id,score.team)+" "+text
                }
                SceneMotion.Travel {
                    id: tally
                    clock: scenery; duration: 160; destination: Qt.point(score.value,0)
                }
                Rectangle {
                    width: parent.width; height: 5; y: parent.height-8; radius: 3; color: "#33405a"
                    Rectangle {
                        width: parent.width*tally.cx/60; height: parent.height; radius: 3
                        x: score.index===0?0:parent.width-width; color: root.colors[score.team]
                    }
                }
            }
        }
    }
    readonly property alias camera: bridges
    ArcadeViewport {
        id: bridges
        gameId: "storm"
        y: header.height
        height: Math.max(1,bar.y-y)
        width: bar.width
        mapWidth: Math.min(width,height*1.78)
        home: Qt.point(.5,.45)
        onMovementStarted: root.clearDrag()
        onZoomChanged: root.clearDrag()
    }
    ArcadeViewport.Surface {
        id: field
        camera: bridges
        objectName: "stormField"
        readonly property real unit: Math.min(width/390,height/448)
        readonly property var paths: Field.routes(width,height,root.crossing,root.ground)
        function laneAt(x,y) {
            // Dragging onto a platform and tapping it accept the same target.
            for(let lane=0;lane<destinations.count;++lane) {
                const pad=destinations.itemAt(lane)
                if(pad && pad.contains(Qt.point(x-pad.x,y-pad.y))) return lane
            }
            // The projected ramp is about a tenth of the map wide. Leave
            // finger room on narrow screens, and a real cancel area in the sky.
            return Field.nearest(paths,x,y,root.crossing,Math.max(22/bridges.zoom,width*.062))
        }
        onPathsChanged: terrain.requestPaint()
        SceneCanvas {
            id: terrain
            // A single continuous sky fills wide windows. Routes retain their projected scale.
            // One detail step on small, low-density displays. The map is
            // never rasterised again for each movement of the pinch gesture.
            readonly property int density: bridges.enlarged && Screen.devicePixelRatio<1.5 &&
                bridges.width*field.height<400000 ? 2 : 1
            x: (field.width-bridges.width)/2
            width: bridges.width*density; height: field.height*density
            scale: 1/density; transformOrigin: Item.TopLeft
            readonly property int seed: scenery.seed
            readonly property int links: root.links
            onLinksChanged: requestPaint()
            readonly property int homeSide: root.side
            onHomeSideChanged: requestPaint()
            onSeedChanged: requestPaint()
            // Quantise the sky only. Movement and the shared scene clock never repaint the map.
            readonly property string skyKey:scenery.season+"/"+scenery.festival+"/"+
                Math.round(scenery.sunlight.direction*20)+
                "/"+Math.round(scenery.sunlight.light*20)
            onSkyKeyChanged:requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: if(visible && width>1 && height>1) Field.paint(getContext("2d"),field.width*density,height,seed,root.side,root.crossing,links,root.ground,scenery.season,scenery.sunlight,scenery.festival,width)
        }
        ArcadeLandscape {
            id: scenery; scene:"storm"; match:root.game.id || ""; created:root.game.created || 0
            anchors.leftMargin:terrain.x;anchors.rightMargin:terrain.x
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: mouse=>root.targetLane=field.laneAt(mouse.x,mouse.y)
            onExited: root.targetLane=-1
            onClicked: mouse=>{root.sendUnit(field.laneAt(mouse.x,mouse.y));root.clearDrag()}
        }
        // Only changed spans receive a warning. A dotted guide joins both
        // future heads while a closing bridge is still playable until the tick.
        Repeater {
            model:root.shifting?2:0
            Item {
                id:forecast
                required property int index
                readonly property bool opening:!!(root.d.nextLinks & (1<<index))
                visible:root.d.nextLinks!==undefined && opening!==!!(root.links & (1<<index))
                objectName:"stormForecast_"+index
                readonly property var a:field.paths[index][18]
                readonly property var b:field.paths[index+1][18]
                x:(a.x+b.x)/2; y:(a.y+b.y)/2
                width:0;height:0
                rotation:Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI
                readonly property real length:Math.hypot(b.x-a.x,b.y-a.y)
                readonly property color ink:opening?"#78ffcb":"#ff9165"
                z:field.height+.5
                Repeater {
                    model:forecast.visible?9:0
                    Rectangle {
                        required property int index
                        readonly property bool head:index===0 || index===8
                        width:head?Math.max(14,field.unit*18):Math.max(4,forecast.length*.046); height:head?width:4
                        radius:height/2
                        x:(index-4)*forecast.length*.081-width/2;y:-height/2
                        color:head?"#162438":forecast.ink
                        border.color:forecast.ink;border.width:head?2:0
                        opacity:root.motion&&!head ? .6+.4*scenery.pulse(550):1
                        Text { visible:parent.head;anchors.centerIn:parent;color:forecast.ink;text:forecast.opening ? "+" : "×";font.bold:true;font.pixelSize:parent.width*.8 }
                    }
                }
            }
        }
        Repeater {
            model: 2
            Item {
                id: span
                required property int index
                objectName: "stormLink_"+index
                visible: !!(root.links & (1<<index))
                readonly property var a: field.paths[index][18]
                readonly property var b: field.paths[index+1][18]
                x: (a.x+b.x)/2; y: (a.y+b.y)/2
                rotation: Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI
                property int direction: 1
                Connections {
                    target: root
                    function onHit(lane: int, side: int, fatal: bool) {
                        if (!span.visible || lane<span.index || lane>span.index+1) return
                        const from=lane===span.index ? span.index+1 : span.index
                        if (root.d.control[from]!==side) return
                        span.direction=from===span.index ? 1 : -1
                        spark.color=root.colors[side]
                        support.launch()
                        pulse.restart()
                        root.cueAt("game-rigging",span,0,0,true)
                    }
                }
                SceneMotion.Trace {
                    id:support
                    readonly property real half:Math.hypot(span.b.y-span.a.y,span.b.x-span.a.x)/2
                    from:Qt.point(-half*span.direction,0);to:Qt.point(half*span.direction,0)
                    duration:196;ink:running ? spark.color : root.colors[root.side]
                    preview:root.dragging && span.visible && (root.targetLane===span.index || root.targetLane===span.index+1) &&
                        root.d.control?.[root.targetLane===span.index ? span.index+1 : span.index]===root.side
                }
                Rectangle {
                    id: spark
                    opacity: 0; width:24; height:18; radius:9; y:-height/2
                    border.color:"#142239"
                    Text { anchors.centerIn:parent; text:"+1"; font.pixelSize:12; font.bold:true; color:"#132334" }
                }
                ParallelAnimation {
                    id: pulse
                    NumberAnimation { target:spark; property:"opacity"; from:1; to:0; duration:680; easing.type:Easing.InCubic }
                    NumberAnimation { target:spark; property:"x"; from:-12-(root.motion?span.direction*15:0); to:-12+(root.motion?span.direction*15:0); duration:560 }
                }
            }
        }
        Repeater {
            id: destinations
            model: 3
            Button {
                id: beacon
                required property int index
                objectName:"stormLane_"+index
                readonly property var pos: Field.point(field.width,field.height,Field.pathX(index,0),0,.28)
                readonly property bool gold: root.d.wind===index
                readonly property bool matching: root.ground[index]===root.selected
                readonly property bool focusLane: root.aimedLane===index
                readonly property bool planning: !root.started || root.dragging || choosing.running
                readonly property bool route: focusLane || (matching && planning && root.aimedLane<0)
                readonly property bool clear: root.available(index)
                readonly property color guide: !clear ? "#ff846f" : matching ? "#93ffcf" : "#fcfaff"
                readonly property int rivals: control<0 ? 0 : (root.occupied>>((1-control)*3))&7
                readonly property bool flanked: !gold && ((index>0 && (root.links & (1<<(index-1))) && (rivals & (1<<(index-1)))) ||
                    (index<2 && (root.links & (1<<index)) && (rivals & (1<<(index+1)))))
                // One route at a time, following the same projected deck as the fighter.
                Repeater {
                    parent:field
                    model: beacon.route ? 12 : 0
                    Rectangle {
                        required property int index
                        readonly property var p: field.paths[beacon.index][21+index]
                        readonly property var ahead: field.paths[beacon.index][20+index]
                        z: field.height+.25
                        x:p.x-width/2; y:p.y-height/2
                        width: Math.max(5,7*field.unit); height:width; radius:width/2
                        color:beacon.guide; border.color:"#192d43"
                        rotation: Math.atan2(ahead.y-p.y,ahead.x-p.x)*180/Math.PI
                        Text {
                            visible: index===1 || index===7
                            anchors.centerIn:parent; text:"❯"
                            font.bold:true; font.pixelSize:parent.width*2
                            color:beacon.guide; style:Text.Outline; styleColor:"#192d43"
                        }
                    }
                }
                readonly property int control: root.d.control?.[index] ?? -1
                readonly property color ink: control<0?"#ffe3a3":root.colors[control]
                width: Math.max(40,field.width*.185); height: Math.max(40,field.height*.115)
                x:pos.x-width/2; y:pos.y-height/2
                Accessible.name: qsTranslate("CloudBoard","Guard lane %1").arg(index+1)+" · "+root.names[root.selected]+
                    (gold?" ×2":flanked?" ×½":"")+(matching ? " · "+qsTranslate("ForestBoard","Speed")+" +"+root.limits.terrainStride+
                    " · "+qsTranslate("ArcadePane","Damage")+" +"+root.limits.terrainAttack : "")+
                    (root.full & (1<<index) ? " · "+qsTranslate("Channels","Full") : "")
                onVisualFocusChanged: if (visualFocus) {
                    root.targetLane=-1
                    bridges.revealControl(beacon)
                }
                onClicked: {root.sendUnit(index);root.clearDrag()}
                onHoveredChanged: if(!root.dragging) root.targetLane=hovered?index:-1
                padding:0
                function burst(fallen, personal) {
                    if(!visible) return
                    flare.ink=fallen?"#ff855f":ink
                    flare.restart()
                    if(personal) root.cueAt(fallen?"game-trap":"piece-core",beacon,beacon.width/2,beacon.height/2)
                }
                Connections {
                    target: root
                    function onHit(lane: int, side: int, fatal: bool) {
                        if (lane!==beacon.index) return
                        // The hit carries the attacking side. Both teams see
                        // the fall, only the defending team hears a loss.
                        if (fatal) beacon.burst(true,side!==root.side)
                        // Both strikes are resolved together. Light the contact once.
                        if (contact.progress>=1) contact.start=scenery.animateFor(440)
                    }
                }
                ArcadeBurst {
                    id: contact
                    objectName: "stormContact_"+beacon.index
                    // Use the fighters' clock even when all three lanes clash.
                    property double start: 0
                    progress: scenery.fraction(start,440)
                    parent: field
                    z: field.height+2
                    width: Math.max(34,Math.min(96,field.unit*54)); height: width
                    x: beacon.pos.x-width/2
                    y: beacon.pos.y-height*.9
                    ink: "#ffcc67"
                }
                onControlChanged: if(control>=0 && root.started) burst(false,control===root.side)
                onGoldChanged: if(gold && root.started) burst(false,control===root.side)
                background: Item {
                    Rectangle {
                        width: parent.width*.91; height: width; radius: width/2
                        anchors.centerIn: parent
                        transform: [
                            Scale { origin.x: beacon.width*.455; origin.y: beacon.width*.455
                                    yScale: Math.min(.95,field.height*.099/Math.max(1,beacon.width*.91)) },
                            Rotation { origin.x: beacon.width*.455; origin.y: beacon.width*.455
                                       angle: Math.atan2(field.height*.046,field.width*.267)*180/Math.PI }
                        ]
                        border.width: beacon.route?6:beacon.gold?4:2
                        border.color: beacon.route?beacon.guide:beacon.gold?"#ffdb68":beacon.ink
                        color: beacon.gold ? "#48ffcb50" : Qt.alpha(beacon.ink,beacon.focusLane?.4:.13)
                        Rectangle {
                            anchors.fill:parent;anchors.margins:5;radius:width/2
                            visible:root.d.nextGold===beacon.index
                            color:"transparent";border.width:2;border.color:"#ffe598"
                        }
                    }
                    ArcadeBurst {
                        id:flare
                        anchors.centerIn:parent
                        width:Math.max(46,Math.min(132,beacon.width*1.35));height:width
                    }
                }
                // Put the matching card symbol on the rim, clear of the duel.
                Rectangle {
                    id: terrainSeal
                    objectName:"stormTerrain_"+beacon.index
                    parent:field; z:field.height+1
                    width:Math.max(20,Math.min(beacon.width*.31,33*field.unit))
                    height:width; radius:width*.34
                    x:beacon.pos.x+beacon.width*.37-width/2
                    y:beacon.pos.y+beacon.height*.23-height/2
                    color:"#10263b"; border.color:beacon.gold ? "#ffdb68" : beacon.ink; border.width:2
                    SceneCanvas {
                        anchors.fill:parent; anchors.margins:3
                        readonly property int kind:root.ground[beacon.index]
                        onKindChanged:requestPaint()
                        onPaint:{const c=getContext("2d"); c.reset(); Field.seal(c,width/2,height/2,width,kind)}
                    }
                    Text {
                        visible:beacon.gold || root.d.nextGold===beacon.index
                        x:parent.width-width*.33; y:-height*.5
                        font.pixelSize:Math.max(14,parent.height*.72); font.bold:true
                        text:beacon.gold ? "★" : "◇"; color:beacon.gold?"#ffdb68":"#fff7c0"
                        style:Text.Outline; styleColor:"#483546"
                    }
                }
                Rectangle {
                    id: bonusSeal
                    parent:field; z:field.height+2
                    objectName:"stormBonus_"+beacon.index
                    visible:beacon.matching && (beacon.planning || beacon.focusLane)
                    x:Math.min(field.width-width-2,terrainSeal.x+terrainSeal.width-width)
                    y:terrainSeal.y+terrainSeal.height-2
                    width:buff.implicitWidth+10; height:buff.implicitHeight+4; radius:height/2
                    color:"#10263b"; border.color:"#93ffcf"
                    Text {
                        id:buff; anchors.centerIn:parent; color:"#93ffcf"
                        font.bold:true; font.pixelSize:Math.max(11,Math.min(15,field.unit*13))
                        text:"»+"+root.limits.terrainStride+"  ⚔+"+root.limits.terrainAttack
                    }
                }
                Text {
                    parent:field; z:field.height+1
                    objectName:"stormFlank_"+beacon.index
                    visible:beacon.flanked || (beacon.route && !beacon.clear)
                    text:beacon.route && !beacon.clear ? "×" : "½"
                    x:beacon.pos.x-beacon.width*.4-width/2; y:beacon.pos.y-height/2
                    color:"#ffad8d"; style:Text.Outline;styleColor:"#1f1326"
                    font.bold:true; font.pixelSize:Math.min(28,Math.max(18,field.unit*23))
                }
                contentItem: Item {
                    Text {
                        objectName: "stormGate_"+beacon.index
                        readonly property var gate: field.paths[beacon.index][33]
                        readonly property var ahead: field.paths[beacon.index][31]
                        x:gate.x-beacon.x-width/2; y:gate.y-beacon.y-height/2
                        visible: beacon.planning || beacon.route
                        text:"❯❯"; rotation:Math.atan2(ahead.y-gate.y,ahead.x-gate.x)*180/Math.PI
                        font.bold:true; color:beacon.route ? beacon.guide : "#17374a"; font.pixelSize:Math.max(12,field.unit*17)
                        style: Text.Outline; styleColor:beacon.route?"#192d43":"#efdfad"
                        scale: visible && root.motion ? .87+.25*scenery.pulse(880) : 1
                    }
                }
            }
        }
        // Keep only the defeated fighter's pose. Let it fall off its side
        // of the deck while the next rank advances through the middle.
        Component {
            id: defeat
            SceneMotion.Transient {
                id: casualty
                required property int uid
                required property int kind
                required property int owner
                required property point foot
                required property point course
                objectName: "stormFall_"+uid
                clock: scenery; duration: 540
                height: width
                readonly property real outward: owner%2===root.side ? -1 : 1
                readonly property real fall: 1-(1-progress)*(1-progress)
                x: foot.x*field.width-width/2+outward*width*fall*.58
                y: foot.y*field.height-height+height*progress*(progress-.52)
                transformOrigin: Item.Bottom
                rotation: outward*62*fall
                scale: 1-.32*fall*fall
                opacity: root.emphasis(owner)*Math.min(1,(1-progress)*2)
                ArcadeFigure {
                    anchors.fill: parent
                    kind: casualty.kind; ink: root.colors[casualty.owner%2]
                    styleName: "storm"; course: casualty.course; zoom: bridges.zoom
                    clock: scenery; frame: 9
                }
            }
        }
        Repeater {
            id: fighters
            model: pieces
            Item {
                id: actor
                required property int lane
                required property int uid
                required property int flank
                required property bool pointer
                required property int kind
                required property int distance
                required property int hp
                required property int owner
                readonly property bool own: owner%2===root.side
                readonly property color ink: root.colors[owner%2]
                SceneMotion.Travel {
                    id:advance
                    clock:scenery; stride:44; duration:195; animate:actor.visible; destination:Qt.point(actor.distance,0)
                }
                readonly property real progress: advance.cx
                readonly property var pos: Field.walk(field.paths[lane],progress,own)
                // Offset the ranks across the deck without changing progress along it.
                readonly property real lead: Math.max(0,(progress-141)/39)
                readonly property real offset: flank ? -.029+.056*lead : .027
                x:pos.x+(own?-1:1)*field.width*offset; y:pos.y
                // The raised deck is painted last. Keep the same depth order
                // for both armies and sort by foot position on each deck.
                z:(y+(lane===root.crossing ? field.height : 0))*.5
                readonly property real extent: Math.max(24,(kind===2?61:54)*field.unit*pos.k*(root.game.capacity>4?.86:1))
                visible: bridges.inView(x-extent,y-extent*1.35,extent*2)
                readonly property int life: [14,13,25][kind]
                property double counter:0
                readonly property real parry:counter ? 1-scenery.fraction(counter,410) : 0
                Connections {
                    target: actor.visible && actor.distance===180 ? root : null
                    function onHit(lane: int, side: int, fatal: bool, targetKind: int) {
                        if (lane!==actor.lane || side!==actor.owner%2) return
                        const contact=field.paths[lane][18]
                        fighter.strike(Qt.point(contact.x-actor.x,contact.y-actor.y))
                        if (targetKind===(actor.kind+1)%3) actor.counter=scenery.animateFor(410)
                        if (!fatal) root.cueAt(actor.kind===2?"piece-core":"game-wind",actor,0,0,true)
                    }
                }
                StrategyUnit {
                    id: fighter
                    opacity: root.emphasis(actor.owner)
                    width: actor.extent; height: width
                    // Let the front rank stand out. Scale around the feet so
                    // the sprite strip and the position on the deck stay fixed.
                    scale: .76+.24*actor.lead
                    x: -width/2; y: -height
                    kind: actor.kind; owner: actor.owner; ink: actor.ink; styleName:"storm"; clock:scenery; moving:advance.moving; strideFrame:advance.strideFrame
                    actorId: actor.uid; zoom: bridges.zoom; course: Qt.point(actor.pos.dx,actor.pos.dy)
                    preparation: actor.progress>141 && actor.progress<180 &&
                        (root.approaching & (1<<(actor.lane+3*(1-actor.owner%2))))
                        ? (actor.progress-141)/39 : 0
                    health: actor.hp / actor.life
                    selected: actor.owner === root.seat
                    showMarker: actor.pointer
                    Text {
                        visible: actor.hp>actor.life
                        text: "⬡"; color: "#a4f5ff"; style: Text.Outline; styleColor: "#23566b"
                        font.bold: true; font.pixelSize: fighter.width*.37
                        x: actor.own ? -width*.2 : fighter.width-width*.8
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    transformOrigin:Item.Bottom
                    rotation:(mirrored?-1:1)*9*actor.parry
                }
            }
        }
    }
    Item {
        x:bridges.x; y:bridges.y; width:bridges.width; height:bridges.height
        Rectangle {
            z:1000; x:7; y:7; height:25; width:bonus.implicitWidth+16; radius:11; color:"#ffde86"
            Text {
                id:bonus; anchors.centerIn:parent; color:"#41231c"; font.bold:true; font.pixelSize:13
                text: ["↖","↑","↗"][root.d.wind||0]+"  ×2  "+root.d.seconds+"s  →  "+["↖","↑","↗"][root.d.nextGold||0]
            }
        }
        Rectangle {
            z:1001; anchors.bottom:parent.bottom; anchors.horizontalCenter:parent.horizontalCenter
            anchors.bottomMargin:4; radius:10; color:"#e8112037"; width:Math.min(field.width-12,hint.implicitWidth+26); height:25
            visible:!root.started || blocked.running
            Text {
                id:hint
                objectName:"stormOrder"
                anchors.fill:parent; anchors.margins:3
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                font.bold:true; font.pixelSize:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                color:blocked.running?"#ff9b88":"#ffedbd"
                text: blocked.running ? (!root.affordable ? "◆ "+root.price(root.selected)+"   ↻" :
                       "✕  ♟ "+root.limits.laneLimit+"/"+root.limits.laneLimit) :
                       root.aimedLane<0 ? qsTr("Drag a unit onto a bridge") :
                       root.names[root.selected]+"  ›  "+qsTranslate("CloudBoard","Guard lane %1").arg(root.aimedLane+1)
            }
        }
    }
    Item {
        id:bar
        SceneMotion.Travel {
            id: charge
            clock: scenery; duration: 150; destination: Qt.point(root.d.power||0,0)
        }
        width:root.lowLandscape ? cards.x-4 : parent.width
        // Keep the map still when the first controlled island unlocks supply.
        height:44; y:(root.lowLandscape ? parent.height : cards.y)-height
        Text {
            id:energy; x:8; anchors.verticalCenter:parent.verticalCenter; color:"#ffe190"; font.bold:true
            text:"◆ "+Math.floor((root.d.power||0)/100)+"/8"
        }
        Row {
            x:energy.width+18; width:Math.max(28,(supplies.visible ? supplies.x : parent.width)-x-7)
            spacing:4; anchors.verticalCenter:parent.verticalCenter
            Repeater {
                model:8
                Rectangle {
                    id:cell
                    required property int index
                    width: (parent.width-28)/8; height:8; radius:3; color:"#344569"
                    Rectangle {
                        width: parent.width*Math.max(0,Math.min(1,charge.cx/100-cell.index))
                        height: parent.height; radius:3; color:"#ffdc84"
                    }
                }
            }
        }
    }
    Row {
        id: supplies
        anchors.right: bar.right; anchors.verticalCenter: bar.verticalCenter
        anchors.rightMargin: 7
        spacing: 3
        visible: root.d.control?.includes(root.side) || !!root.d.supply
        Repeater {
            model: 2
            Button {
                id: supplyButton
                required property int index
                objectName: "stormSupply_"+index
                width: 46; height: 44; padding: 2; topInset:5; bottomInset:5
                enabled: !root.d.supply && !!root.d.control?.includes(root.side)
                Accessible.name: index ? qsTranslate("ForestBoard","Health")+" +4" : "◆ −1"
                Accessible.checked: root.d.supply===index+1
                onClicked: root.play({op:"supply",kind:index+1})
                background: ArcadeKey {
                    control:supplyButton; selected:root.d.supply===supplyButton.index+1
                    surface:"#263c56"; ink:"#f5d287"
                }
                contentItem: Text {
                    text: root.d.spent && root.d.supply===supplyButton.index+1 ? "✓" : supplyButton.index ? "⬡+4" : "◆−1"
                    color: "#ffe59d"; font.bold: true; font.pixelSize: 12
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }
    Grid {
        id:cards
        columns: root.lowLandscape ? 1 : 3
        anchors.bottom:parent.bottom
        x:root.lowLandscape ? root.width-width-3 : (root.width-width)/2
        width:root.lowLandscape ? Math.min(115,root.width*.29) : Math.min(root.width-8,520)
        height:root.lowLandscape ? root.height-header.height : Math.min(100,Math.max(58,root.height*.17))
        spacing:5
        Repeater {
            model:3
            Button {
                id:card
                required property int index
                objectName:"stormCard_"+index
                width:root.lowLandscape ? cards.width : (cards.width-2*cards.spacing)/3
                height:root.lowLandscape ? (cards.height-2*cards.spacing)/3 : cards.height-3
                enabled:root.d.power>=root.price(index)*100
                opacity:enabled?1:.53
                readonly property bool chosen: root.selected===index
                padding:3
                Accessible.name:root.names[index]+" ◆ "+root.price(index)+" › "+root.names[(index+1)%3]
                Accessible.checked:chosen
                onClicked: { root.selected=index; choosing.restart() }
                background:ArcadeKey {
                    control:card; selected:card.chosen; cornerFree:false
                    surface:"#203853"; ink:card.chosen?"#ffdc84":"#99c9e6"
                }
                contentItem:Item {
                    SceneCanvas {
                        width: 36; height: width; scale: .5; transformOrigin: Item.TopLeft
                        onPaint: Field.seal(getContext("2d"),18,18,31,card.index)
                    }
                    ArcadeFigure {
                        height:parent.height-16; width:height; anchors.horizontalCenter:parent.horizontalCenter
                        kind:card.index; ink:root.colors[root.side]; styleName:"storm"
                    }
                    Text {
                        anchors.right:parent.right; anchors.rightMargin:3; color:"#ffe097"
                        font.bold:true; font.pixelSize:12; text:"◆"+root.price(card.index)
                    }
                    Text {
                        anchors.bottom:parent.bottom; width:parent.width; horizontalAlignment: Text.AlignHCenter
                        font.bold:true; font.pixelSize:12; fontSizeMode:Text.Fit; color:"white"; text:root.names[card.index]
                    }
                    ArcadeToken.Advantage {
                        anchors.bottom:parent.bottom; anchors.bottomMargin:16; anchors.right:parent.right
                        kind:card.index; rival:root.colors[1-root.side]; styleName:"storm"
                    }
                }
                MouseArea {
                    anchors.fill:parent
                    preventStealing:true
                    cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                    onPressed: { root.selected=card.index; root.clearDrag(); choosing.restart() }
                    onPositionChanged: mouse=>{
                        if(!pressed) return
                        root.dragging=true
                        root.ghost=mapToItem(root,mouse.x,mouse.y)
                        root.targetLane=root.dropLane(root.ghost)
                    }
                    onReleased: mouse=>{
                        if (!root.dragging) return
                        const lane=root.dropLane(mapToItem(root,mouse.x,mouse.y))
                        root.clearDrag()
                        root.sendUnit(lane)
                    }
                    onCanceled: root.clearDrag()
                }
            }
        }
    }
    ArcadeFigure {
        visible:root.dragging; kind:root.selected; ink:root.colors[root.side]; styleName:"storm"
        opacity:root.available(root.targetLane) ? 1 : .53
        Text {
            visible:!root.available(root.targetLane)
            anchors.centerIn:parent; font.bold:true; font.pixelSize:36; text:"×"
            color:"#ff826c"; style:Text.Outline; styleColor:"#191d31"
        }
        width:64; height:64; x:root.ghost.x-width/2; y:root.ghost.y-height
    }
}
