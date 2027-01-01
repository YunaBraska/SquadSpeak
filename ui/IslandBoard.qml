pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import "IslandScenery.js" as Harbour
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property var ports: d.ports || []
    readonly property int routeLimit: pane.network.arcadeRules.islands.routeLimit
    readonly property alias camera: ocean
    property int selected: seat*2
    readonly property var origin: ports[selected]
    // Keep the chart stable when garrisons and routes change. A separate transform
    // for the two axes fills wide and portrait boards with the same navigable map.
    property var coastline: []
    readonly property bool duel: coastline.length===9
    readonly property var chart: {
        // Spread the tight ends of an ellipse. This only changes display
        // positions. Fleets, hit targets and paths use this same chart.
        const w=width,h=height,vertical=tall
        const stretch=.5*(w-h)/Math.max(1,w+h)
        const tilt=duel ? Math.atan2(.5-coastline[0].y,.5-coastline[0].x)/3 : 0
        return coastline.map((p,i)=>{
            // In a duel, leave a shipping lane along each edge. Stagger the
            // inner ports between the outer ones, retaining the map's tilt.
            if(duel && i<8) {
                const angle=tilt+i*Math.PI/2+(i<4?Math.PI/4:0)
                const radius=i<4 ? .48 : .18
                const u=.5-radius*Math.cos(angle),v=.5-radius*Math.sin(angle)
                return Qt.point((vertical?v:u)*w,(vertical?u:v)*h)
            }
            const x=(vertical?p.y:p.x)-.5,y=(vertical?p.x:p.y)-.5
            const angle=stretch*Math.sin(2*Math.atan2(y,x))
            const c=Math.cos(angle),s=Math.sin(angle)
            return Qt.point((.5+x*c-y*s)*w,(.5+y*c+x*s)*h)
        })
    }
    // The tightest pair should only constrain its two harbours. Compute the
    // disjoint areas once per layout, independent of the passing fleet.
    readonly property var spans: {
        const points=chart
        const sizes=points.map(()=>Math.min(width*.21,height*.21,124))
        for(let i=1;i<points.length;++i) {
            for(let j=0;j<i;++j) {
                const gap=Math.hypot(points[i].x-points[j].x,points[i].y-points[j].y)*.88
                sizes[i]=Math.min(sizes[i],gap)
                sizes[j]=Math.min(sizes[j],gap)
            }
        }
        return sizes
    }
    readonly property real size: Math.max(1,Math.min(124,...spans))
    // Score updates replace the roster without changing the fleet palette.
    readonly property int seatCount: pane.players.length
    readonly property var inks: Array.from({length:seatCount},(_,i)=>Info.playerColor(i))
    readonly property bool tall: height>width
    onTallChanged: if (ocean.manualView && ocean.enlarged)
        ocean.centerAt(Qt.point(ocean.manualCenter.y,ocean.manualCenter.x))
    readonly property bool compactChart: size<44 && chart.length>0
    readonly property bool effectRunning: effects.running || wake.running
    Timer { id: effects; interval: 750 }
    property int oldTide: -1
    property var ships: []
    property double departure: 0
    readonly property real fraction: scenery.fraction(departure,100)
    function updateFleet() { if(visible)fleet.snapshot(ships,chart,inks,selected) }
    Timer {
        id:reframe;interval:0
        onTriggered:if(root.visible && ocean.startClose && !ocean.manualView && root.chart.length)ocean.frame(true)
    }
    readonly property var arrivals: {
        const first=[]
        if (selected>=0) for(const ship of ships) {
            if(ship[1]===selected) first.push(ship[2])
            if(first.length===2)break
        }
        return first
    }
    onChartChanged: {
        if(routes && routes.visible) routes.requestPaint()
        if(fleet && ships.length) updateFleet()
        if(compactChart && visible && chart.length)reframe.restart()
    }
    onInksChanged: if(fleet && ships.length) updateFleet()
    onVisibleChanged:if(!visible) {
        effects.stop()
        bearingTime.stop()
    } else present(false)
    onDChanged:if(visible)present(true)
    function present(animate) {
        if(animate && oldTide>=0 && oldTide!==d.tide) effects.restart()
        oldTide=d.tide ?? -1
        // Pair in travel order on each route. Arrivals leave from the front of the queue.
        const prev=new Map()
        if(animate)for (const boat of ships) {
            const key=(boat[0]*root.ports.length+boat[1])*root.game.capacity+boat[2]
            if (!prev.has(key)) prev.set(key,[])
            prev.get(key).push(boat[3])
        }
        ships=(d.ships||[]).map(boat=>{
            const queue=prev.get((boat[0]*root.ports.length+boat[1])*root.game.capacity+boat[2])
            while(queue?.length && queue[0]>boat[3])queue.shift()
            return [boat[0],boat[1],boat[2],boat[3],queue?.shift() ?? boat[3]]
        })
        departure=ships.length && animate ? scenery.animateFor(100) : 0
        updateFleet()
    }
    function px(i) { return chart[i]?.x ?? 0 }
    function py(i) { return chart[i]?.y ?? 0 }
    function closest(x,y) {
        let result=-1, radius=Infinity
        for(let i=0;i<chart.length;++i) {
            const distance=Math.hypot(x-px(i),y-py(i))
            if(distance<radius && distance<spans[i]*.71){result=i; radius=distance}
        }
        return result
    }
    function canRoute(from,to) {
        const p=ports[from]
        if(!p || p[2]!==seat || from===to || !p[5].includes(to) || p[4].includes(to) || p[4].length>=routeLimit) return false
        // The host rejects cycles through the player's own routes, including
        // routes temporarily closed by the tide. Mirror that rule in the chart.
        const todo=[to], seen=new Set()
        while(todo.length) {
            const i=todo.pop()
            if(i===from)return false
            if(seen.has(i))continue
            seen.add(i)
            if(ports[i]?.[2]===seat) for(const j of ports[i][4]) todo.push(j)
        }
        return true
    }
    // Fleet positions and garrison counts cannot affect route legality.
    readonly property string networkKey: JSON.stringify(ports.map(p=>[p[2],p[4],p[5]]))
    property var targets:[]
    property var flagships:[]
    function updateTargets() {
        targets=(ports[selected]?.[5]||[]).filter(i=>canRoute(selected,i))
    }
    onNetworkKeyChanged: {
        updateTargets()
        const first=[]
        for(let i=0;i<ports.length;i++) {
            const owner=ports[i][2]
            if(owner>=0 && first[owner]===undefined)first[owner]=i
        }
        flagships=first
    }
    onSelectedChanged: { if(ports)updateTargets(); if(fleet && ships.length)updateFleet() }
    function removeRoute(from,to) {
        if(ports[from]?.[2]!==seat || !ports[from][4].includes(to))return
        if(!play({op:"route",from:from,to:to}))return
        removed.startPort=from
        removed.goalPort=to
        if(from===wake.startPort && to===wake.goalPort)bearingTime.stop()
        removed.launch()
        selected=-1
        cue("game-choose")
    }
    function choose(to) {
        const from=selected
        if(to===from)selected=-1
        else if(origin?.[4].includes(to))removeRoute(from,to)
        else if(targets.includes(to)) {
            if(!play({op:"route",from:from,to:to}))return
            selected=-1
            cue("game-move")
            wake.startPort=from
            wake.goalPort=to
            bearingTime.restart()
            wake.launch()
        } else if(ports[to]?.[2]===seat)selected=to
        if(from>=0 && selected<0 && harbours.itemAt(to)?.activeFocus)
            harbours.itemAt(from)?.forceActiveFocus(Qt.TabFocusReason)
    }
    function routeAt(x,y) {
        let best=13/ocean.zoom, result=null
        for(let i=0;i<ports.length;++i) {
            if(ports[i][2]!==seat) continue
            for(const j of ports[i][4]) {
                const dx=px(j)-px(i),dy=py(j)-py(i),len=dx*dx+dy*dy
                if(!len) continue
                const shift=fleet.laneShift(Qt.point(dx,dy))
                const ax=x-px(i)-shift.x,ay=y-py(i)-shift.y
                const t=(ax*dx+ay*dy)/len
                if(t<.18 || t>.82) continue
                const d=Math.hypot(ax-t*dx,ay-t*dy)
                if(d<best) {best=d;result=[i,j]}
            }
        }
        return result
    }
    onPortsChanged: {
        if(ports.length!==coastline.length || ports.some((p,i)=>p[0]!==coastline[i].u || p[1]!==coastline[i].v))
            coastline=ports.map(p=>({u:p[0],v:p[1],x:.5+(p[0]-500)/1040,y:.5+(p[1]-290)/566}))
        if (selected>=0 && ports[selected]?.[2]!==seat) selected=ports.findIndex(p=>p[2]===seat)
    }
    ArcadeViewport {
        id: ocean
        gameId: "islands"
        // A maximum match contains 33 ports. Start within the navigable
        // neighborhood of our own harbour on compact screens; the overview
        // remains a single tap away and the full chart is unchanged.
        startClose:root.compactChart
        detailZoom:root.compactChart ? Math.max(1.2,Math.min(3,44.5/root.size)) : Math.max(2,Math.min(3.6,64/root.size))
        anchors.fill: parent
        home: root.origin ? Qt.point(root.px(root.selected)/Math.max(1,width),root.py(root.selected)/Math.max(1,height)) : Qt.point(.5,.5)
        Accessible.description: qsTr("Tap + for a route or drag between islands.") + " " +
                                qsTranslate("GameHelp","Hold every island and defeat the last fleet")
    }
    ArcadeViewport.Surface {
        id: sea
        camera: ocean
        ArcadeLandscape { id:scenery; scene: "islands"; match:root.game.id || ""; created:root.game.created || 0 }
        SceneCanvas {
            id: routes
            anchors.fill: parent
            // Garrison changes do not change the route drawing.
            readonly property string plan:root.selected+"/"+root.networkKey
            onPlanChanged: if(visible)requestPaint()
            onVisibleChanged: if(visible)requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            MouseArea {
                id: lane
                anchors.fill: parent
                property var route: null
                property point down
                onRouteChanged: if(routes.visible)routes.requestPaint()
                function sameRoute(mouse) {
                    if(!route)return false
                    const pos=mapToItem(ocean,mouse.x,mouse.y)
                    if(Math.hypot(pos.x-down.x,pos.y-down.y)>=Qt.styleHints.startDragDistance)return false
                    const hit=root.routeAt(mouse.x,mouse.y)
                    return hit && hit[0]===route[0] && hit[1]===route[1]
                }
                onPressed: mouse=>{
                    down=mapToItem(ocean,mouse.x,mouse.y)
                    route=root.routeAt(mouse.x,mouse.y)
                    mouse.accepted=!!route
                }
                onPositionChanged: mouse=>{if(route && !sameRoute(mouse))route=null}
                onCanceled: route=null
                onReleased: mouse=>{
                    const remove=sameRoute(mouse)
                    const pair=route
                    route=null
                    if(remove)root.removeRoute(pair[0],pair[1])
                }
            }
            onPaint: {
                const c=getContext("2d"); c.reset()
                for(let i=0;i<root.ports.length;i++) {
                    const p=root.ports[i], active=i===root.selected
                    const shown=active ? p[4].concat(root.targets) : p[4]
                    for(const j of shown) {
                        const dx=root.px(j)-root.px(i),dy=root.py(j)-root.py(i)
                        const established=p[4].includes(j),own=p[2]===root.seat
                        const shift=fleet.laneShift(Qt.point(dx,dy))
                        const x=root.px(i)+shift.x,y=root.py(i)+shift.y
                        const open=p[5].includes(j)
                        const held=lane.route && lane.route[0]===i && lane.route[1]===j
                        const focus=lane.route ? held : root.selected<0 || active || j===root.selected
                        c.globalAlpha=focus ? 1 : .24
                        const ink=held?removed.ink:!open?"#b8c5d5":!established?"#ffdc62":root.inks[p[2]]
                        const weight=held?5:established && own?3.5:2.4
                        const dash=!established?8:open?0:4
                        c.beginPath();c.moveTo(x,y);c.lineTo(x+dx,y+dy)
                        // Qt measures dash lengths in pen widths. Keep the two
                        // strokes in register on the shoals and in deep water.
                        if(own && focus) {
                            const outline=weight+2.6
                            if(dash)c.setLineDash([dash/outline,8/outline])
                            c.strokeStyle="#102b46";c.lineWidth=outline;c.stroke()
                        }
                        if(dash)c.setLineDash([dash/weight,8/weight])
                        c.strokeStyle=ink;c.lineWidth=weight;c.stroke()
                        if(dash)c.setLineDash([])
                        // The target already has a remove badge while selected.
                        if (held) {
                            c.save(); c.translate(x+dx*.5,y+dy*.5)
                            c.beginPath(); c.arc(0,0,9,0,Math.PI*2); c.fillStyle="#192e44"; c.fill()
                            c.strokeStyle="#ffb797"; c.lineWidth=2; c.stroke()
                            c.beginPath(); c.moveTo(-3,-3); c.lineTo(3,3); c.moveTo(-3,3); c.lineTo(3,-3); c.stroke()
                            c.restore()
                        } else if (established && open) {
                            c.save(); c.translate(x+dx*.5,y+dy*.5); c.rotate(Math.atan2(dy,dx))
                            c.fillStyle="#fff6cb"; c.strokeStyle="#183452"; c.lineWidth=1.2
                            c.beginPath(); c.moveTo(-5,-5); c.lineTo(6,0); c.lineTo(-5,5)
                            c.lineTo(-2,0); c.closePath(); c.fill(); c.stroke(); c.restore()
                        }
                    }
                }
            }
        }
        // A gesture is only a local preview. The host sees one order on release.
        Rectangle {
            id:dragLine;objectName:"islandDragLine"
            property int source:-1
            property point pointer
            readonly property int candidate:source<0 ? -1 : root.closest(pointer.x,pointer.y)
            readonly property int destination:candidate>=0 && root.canRoute(source,candidate) ? candidate : -1
            readonly property point end:destination>=0 ? root.chart[destination] : pointer
            visible:source>=0
            x:root.px(source);y:root.py(source)-height/2
            width:Math.hypot(end.x-x,end.y-root.py(source))
            height:5/ocean.zoom;radius:height/2
            transformOrigin:Item.Left
            rotation:Math.atan2(end.y-root.py(source),end.x-x)*180/Math.PI
            color:destination>=0?root.inks[root.seat]:"#ffe68f"
            border.width:1/ocean.zoom;border.color:"#163856"
        }
        Rectangle {
            readonly property int port:dragLine.destination
            objectName:"islandDrop_"+port
            visible:port>=0
            width:1.04*(root.spans[port]||0);height:width;radius:width/2
            x:root.px(port)-width/2;y:root.py(port)-height/2
            color:"#4063ffe3";border.width:3/ocean.zoom;border.color:"#adfff2"
        }
        // The midpoint stays tappable to cancel a route. The marker is only a bearing.
        SceneMotion.Trace {
            id:removed
            property int startPort:0
            property int goalPort:0
            readonly property point shift:fleet.laneShift(Qt.point(root.px(goalPort)-root.px(startPort),root.py(goalPort)-root.py(startPort)))
            from:Qt.point(root.px(goalPort)+shift.x,root.py(goalPort)+shift.y)
            to:Qt.point(root.px(startPort)+shift.x,root.py(startPort)+shift.y)
            ink:"#ffac91";duration:820;z:3
        }
        Timer { id: bearingTime; interval: 2350 }
        Text {
            objectName: "islandBearing"
            readonly property int destination: wake.goalPort
            visible: bearingTime.running && !lane.route && root.selected<0 && !!root.ports[wake.startPort]?.[4].includes(destination)
            x: (wake.from.x+wake.to.x-width)/2
            y: (wake.from.y+wake.to.y-height)/2
            z: 3; rotation: wake.rotation
            text: "➤"; color: "#fff2a1"; font.pixelSize: Math.min(20,root.size*.39)
            style: Text.Outline; styleColor: "#25304a"
        }
        SceneMotion.Handoff {
            id: wake
            objectName: "islandRouteWake"
            property int startPort: 0
            property int goalPort: 0
            readonly property point shift:fleet.laneShift(Qt.point(root.px(goalPort)-root.px(startPort),root.py(goalPort)-root.py(startPort)))
            from: Qt.point(root.px(startPort)+shift.x,root.py(startPort)+shift.y)
            to: Qt.point(root.px(goalPort)+shift.x,root.py(goalPort)+shift.y)
            lift: 0; duration: 950; z: 4
            rotation: Math.atan2(to.y-from.y,to.x-from.x)*180/Math.PI
            width: 36; height: 28
            inView: !!parent?.visible && bearingTime.running
            opacity: Math.min(1,progress*6,(1-progress)*5)
            Rectangle {
                height: 5; radius: 2.5; width: 26
                x:-16; y:11; color:"#c2faffff"
            }
            // Draw the route preview with the same atlas as live fleets.
            SceneFleet {
                anchors.fill: parent
                Component.onCompleted: snapshot([[0,1,0,0,0]],[Qt.point(18,14),Qt.point(38,14)],["#ffd778"])
            }
        }
        SceneFleet {
            id: fleet
            anchors.fill: parent
            visible: root.ships.length>0
            time: root.fraction
        }
        Repeater {
            id: harbours
            model: root.ports.length
            Item {
                id: port; objectName: "port_"+index
                required property int index
                readonly property var row: root.ports[index] || []
                readonly property int owner: row[2] ?? -1
                opacity:root.emphasis(owner)*(root.origin && !chosen && !target && !connected ? .76 : 1)
                Behavior on opacity {NumberAnimation{duration:160}}
                readonly property bool target: root.targets.includes(index)
                readonly property bool linked: !!root.origin?.[5].includes(index)
                readonly property bool connected: !!root.origin?.[4].includes(index)
                width: root.spans[index] || 1; height: width; x: root.px(index)-width/2; y: root.py(index)-height/2
                readonly property bool chosen: root.selected===index
                readonly property color ink: owner>=0 ? Info.playerColor(owner) : "#ffda85"
                readonly property int kind: row[6] || 0
                readonly property int armour: row[7] || 0
                Rectangle {
                    objectName:"islandEndpoint_"+port.index
                    readonly property bool held:!!lane.route?.includes(port.index)
                    readonly property bool retiring:removed.running && (port.index===removed.startPort || port.index===removed.goalPort)
                    visible: lane.route ? held : retiring || (wake.visible && (port.index===wake.startPort || port.index===wake.goalPort))
                    opacity: held ? 1 : visible ? Math.min(1,3*(1-(retiring ? removed.progress : wake.progress))) : 0
                    anchors.horizontalCenter:parent.horizontalCenter
                    width:parent.width*1.14; height:width; radius:width/2; y:width*.04
                    transform:Scale { origin.y:port.height*.57; yScale:.67 }
                    color:"transparent"; border.width:3; border.color:held || retiring ? removed.ink : "#88ffea"
                }
                readonly property real levelScale: Math.min(1,.89+(row[8]||0)*.045)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width; height: width; radius: width/2; y: width*.11
                    transform: Scale { origin.y: port.height/2; yScale: .66 }
                    visible: port.owner>=0 || port.chosen
                    border.width: port.chosen?3:2
                    border.color: port.chosen?"#fff1a1":port.owner===root.seat ? "#ffffff" : port.ink
                    color: Qt.alpha(border.color,port.chosen?.32:.12)
                    scale: port.chosen && scenery.activeScene ? 1+.08*scenery.pulse(1240) : 1
                }
                Row {
                    objectName: port.chosen ? "islandRouteSlots" : ""
                    visible: port.chosen
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.top
                    spacing: Math.min(3,port.width*.06)
                    Repeater {
                        model: port.chosen ? root.routeLimit : 0
                        Rectangle {
                            required property int index
                            width: Math.max(4,Math.min(8,port.width*.16)); height: width; radius:width/2
                            color: index<(port.row[4]?.length || 0) ? "#ffdc62" : "#172e44"
                            border.color: "#fff1bd"
                        }
                    }
                }
                property bool initialized:false
                Component.onCompleted:{initialized=true;previousOwner=owner}
                Timer {id:flag;interval:350}
                Text {
                    anchors.centerIn:parent;visible:flag.running;z:6;text:"⚑";color:port.ink
                    style:Text.Outline;styleColor:"#122138";font.bold:true;font.pixelSize:Math.max(18,port.width*.58)
                }
                property int previousOwner:-1
                onOwnerChanged: {
                    if (root.visible && owner>=0 && root.d.started) {
                        if(port.initialized){effects.restart();capture.restart();flag.restart()}
                        if (initialized && (owner===root.seat || previousOwner===root.seat))
                            root.cueAt(owner===root.seat?"piece-core":"game-extinguish",port,width/2,height/2)
                    }
                    previousOwner=owner
                }
                SceneCanvas {
                    anchors.centerIn: parent
                    width: 200; height: 200; scale: port.width/200*port.levelScale
                    anchors.verticalCenterOffset:-port.width*(port.target ? .12 : .055)
                    Behavior on anchors.verticalCenterOffset {NumberAnimation{duration:180}}
                    Behavior on scale { NumberAnimation { duration:350 } }
                    readonly property int key: (port.row[0]||0)*317+(port.row[1]||0)
                    readonly property int kind: port.kind
                    readonly property color flag: port.ink
                    onKeyChanged: requestPaint()
                    onKindChanged: requestPaint()
                    onFlagChanged: requestPaint()
                    onPaint: Harbour.paint(getContext("2d"),key,kind,String(flag))
                }
                ArcadeBurst {
                    id: capture; anchors.centerIn:parent; width:port.width*2; height:width
                    ink:port.ink
                }
                // The captain, garrison and route symbol stay legible in front of the focus ring.
                Rectangle {
                    anchors.fill:parent;radius:width/2;color:"transparent";visible:port.activeFocus
                    border.color:"#fffbc9";border.width:2
                }
                Loader {
                    active: port.owner>=0 && root.flagships[port.owner]===port.index
                    x: -width*.13; y: 0; width: Math.min(port.width*.4,Math.max(14,port.width*.30)); height: width
                    sourceComponent: ArcadeAvatar { focusBoard:root; pane: root.pane; seat: port.owner }
                }
                // Flank the harbour instead of covering its garrison count.
                Repeater {
                    model:port.chosen?root.arrivals:[]
                    Rectangle {
                        required property int modelData
                        required property int index
                        objectName:"arrival_"+index
                        width:Math.min(21,port.width*.29);height:width;radius:width/2
                        x:index ? port.width-width*.86 : -width*.14
                        y:port.height*.45-height/2
                        z:7
                        color:Info.playerColor(modelData);border.color:"#152339";border.width:1.5
                        Text { anchors.centerIn:parent;text:index+1;color:"#101826";font.bold:true;font.pixelSize:parent.width*.7 }
                    }
                }
                Rectangle {
                    objectName:"islandStock_"+port.index
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                    width: Math.min(port.width,Math.max(19,port.width*.44,figures.width+8))
                    height: Math.max(14,port.height*.25); radius:height/2
                    color:"#f0101c38"; border.color: port.chosen?"#ffed82":port.owner>=0 ? port.ink : "#7397a3"
                    Row {
                        id:figures
                        anchors.centerIn:parent
                        readonly property int size: Math.max(7,Math.min(18,parent.height*.79,port.armour ? (port.width-6)/3.2 : 18))
                        Text {
                            text:port.row[3] || 0; color:"#fff7d9"
                            font.bold:true; font.pixelSize:figures.size
                        }
                        Loader {
                            active:port.armour>0
                            sourceComponent:Row {
                                Glyph {
                                    symbol:"shield";color:"#9ce8ff"
                                    width:figures.size*1.14;height:width
                                    anchors.verticalCenter:parent.verticalCenter
                                    Accessible.ignored:true
                                }
                                Text {
                                    objectName:"islandShield_"+port.index
                                    text:port.armour; color:"#9ce8ff"
                                    font.bold:true; font.pixelSize:figures.size
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: port.target || port.connected
                    anchors.right: parent.right; anchors.top:parent.top
                    width:Math.min(port.width*.48,Math.max(14,port.width*.28)); height:width; radius:width/2
                    color:port.connected && !port.linked ? "#a2b3c9" : port.connected ? "#ff946c" : "#ffda65"; border.color:"#ffefb9"
                    Text {
                        anchors.centerIn:parent; text:port.connected?"×":"+"; color:"#231834"
                        font.bold:true; font.pixelSize:Math.min(20,parent.height*.9)
                    }
                }
                readonly property bool actionable:target || connected || owner===root.seat
                activeFocusOnTab:actionable || activeFocus
                Accessible.role:Accessible.Button
                Accessible.ignored:!actionable
                Accessible.name:qsTranslate("ArcadePane","Islands")+" "+(index+1)
                    +" · "+(owner>=0?(root.game.players?.[owner]?.name||"")+" · ":"")+(row[3]||0)
                    +(armour?" · "+qsTranslate("ConvoyBoard","Shield")+" "+armour:"")
                    +(connected?" · "+qsTranslate("Channels","Remove"):target?" · "+qsTranslate("Channels","Add"):"")
                Accessible.selected:chosen
                Accessible.onPressAction:if(actionable)root.choose(index)
                Keys.onPressed: event=>{
                    if(!actionable || (event.key!==Qt.Key_Space && event.key!==Qt.Key_Return && event.key!==Qt.Key_Enter))return
                    event.accepted=true
                    if(!event.isAutoRepeat)root.choose(index)
                }
                onActiveFocusChanged:if(activeFocus)ocean.revealControl(port)
                MouseArea {
                    anchors.fill: parent
                    enabled:port.actionable
                    preventStealing:port.owner===root.seat
                    property point down
                    onPressed: mouse=>{
                        down=mapToItem(sea,mouse.x,mouse.y)
                        mouse.accepted=root.closest(down.x,down.y)===port.index
                    }
                    onPositionChanged: mouse=>{
                        if(!pressed || port.owner!==root.seat)return
                        const pos=mapToItem(sea,mouse.x,mouse.y)
                        if(!dragLine.visible && Math.hypot(pos.x-down.x,pos.y-down.y)*ocean.zoom<6)return
                        dragLine.source=port.index
                        dragLine.pointer=pos
                    }
                    onCanceled:dragLine.source=-1
                    onReleased: mouse=>{
                        const pos=mapToItem(sea,mouse.x,mouse.y)
                        const goal=root.closest(pos.x,pos.y)
                        const dragged=dragLine.visible
                        dragLine.source=-1
                        if(goal===port.index && !dragged)root.choose(goal)
                        else if(goal>=0 && root.canRoute(port.index,goal)) {
                            root.selected=port.index
                            root.choose(goal)
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        objectName:"islandTide"
        anchors.top:parent.top; anchors.topMargin:7
        x:root.duel ? (parent.width-width)/2 : 7
        width:96; height:28; radius:11
        color: "#dc18364b"; border.color: "#8bcdd9"
        Accessible.role:Accessible.Graphic
        Accessible.name:qsTranslate("GamePane","Water")+" "+(water.level+1)+"/4 · "+countdown.text+" · "+(water.forecast+1)+"/4"
        // The water and the forecast only change at the turn of the tide.
        // Android fonts do not reliably include the wave and block symbols.
        SceneCanvas {
            id:water
            anchors.fill:parent
            readonly property int level:root.d.tide || 0
            readonly property int forecast:root.d.nextTide || 0
            onLevelChanged: requestPaint()
            onForecastChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"); c.reset()
                for(const [x,n] of [[7,level],[71,forecast]]) {
                    const y=18-3*n
                    c.fillStyle="#132f44";c.fillRect(x,6,18,16)
                    c.beginPath();c.moveTo(x,y)
                    c.bezierCurveTo(x+6,y-5,x+12,y+5,x+18,y)
                    c.lineTo(x+18,22);c.lineTo(x,22);c.closePath()
                    c.fillStyle="#8cecff";c.fill()
                    c.strokeStyle="#c5f7ff";c.lineWidth=1;c.strokeRect(x,6,18,16)
                }
                c.beginPath();c.moveTo(59,10);c.lineTo(63,14);c.lineTo(59,18)
                c.lineWidth=2;c.stroke()
            }
        }
        Text {
            id:countdown; anchors.centerIn: parent; anchors.horizontalCenterOffset:-6
            text: (root.d.tideSeconds||0)+"s"
            Accessible.ignored:true
            color: "#c5f7ff"; font.bold: true; font.pixelSize: 14
        }
    }
    Rectangle {
        anchors.centerIn: parent; color: "#ed231936"; radius: 15; width: Math.min(280,root.width); height: 64
        visible: !!root.d.started && !root.ports.some(p=>p[2]===root.seat) && !(root.d.ships||[]).some(s=>s[2]===root.seat)
        Text { anchors.centerIn: parent; text: qsTranslate("GamePane","Defeat"); font.bold: true; font.pixelSize: 22; color: "#ff9990" }
    }
}
