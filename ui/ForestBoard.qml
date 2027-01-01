pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property real speakerTop: mapFrame.y + mapFrame.parent.y
    readonly property alias camera: viewport

    readonly property var defenseState: d
    readonly property var rules: pane.network.arcadeRules.forest.costs
    readonly property int acceleration: Math.min(rules.maxAcceleration,Math.floor((defenseState.wave||0)/rules.paceStep))
    readonly property var towers: defenseState.towers || []
    property var roads: []
    property var approaches: []
    property int danger: 0
    property int vanguard: -1
    readonly property var lives: defenseState.lives || []
    component TowerPortrait: Item {
        id:portrait
        required property string kind
        ArcadeToken {
            anchors.centerIn:parent
            width:Math.min(portrait.width,portrait.height); height:width
            kind:portrait.kind
        }
    }
    // A gate keeps its shape when several teams share a screen edge.
    component GateMark: Text {
        required property int lane
        objectName:"forestBanner_"+lane
        readonly property string shape:["◆","●","▲","■"][lane]
        text:shape
        color:Info.color(lane)
        font.pixelSize:13
        style:Text.Outline; styleColor:"#0b1c28"
        Accessible.ignored:true
    }
    readonly property var ready: defenseState.ready || []
    readonly property int teams: Math.max(1, defenseState.teams || 1)
    readonly property int team: Math.max(0, seat) % teams
    readonly property bool building: defenseState.phase === "build"
    readonly property int shownWave: (defenseState.wave || 0)+(building?1:0)
    readonly property bool fighting: defenseState.phase === "fight"
    readonly property var builders: building ? (game.players||[]).map((p,i)=>i).filter(i=>{
        const player=game.players[i]
        return !player.computer && lives[player.team]>0
    }) : []
    readonly property int confirmations: builders.filter(i=>ready[i]).length
    readonly property bool canAct: (building || fighting) && (lives[team] || 0) > 0
    readonly property int cooldown: (defenseState.skill || [])[seat] || 0
    readonly property var kinds: ["frost", "fire", "bolt", "wind"]
    readonly property var offer: defenseState.offers?.[team] || []
    readonly property var boosts: defenseState.boosts || []
    readonly property int built: towers.filter(t=>t.owner===seat).length
    readonly property var tints: ["#92e8ff","#ffac72","#d8afff","#80ecc5"]
    readonly property var elements: ["❄","✹","ϟ","≋"]
    readonly property var counters: [1,0,2,3,0]
    readonly property var threatNames: [qsTranslate("GameExample","Enemy"), qsTr("Speed"),
                                        qsTranslate("ArcadeInfo","Escort"), qsTr("Air"), qsTranslate("GameExample","Boss")]
    readonly property var bonusIcons: ["★","ϟ","◎","✷","☠","♥"]
    readonly property var bonusValues: ["+1","+15%","+½","+0.2s","+1/s","+2"]
    readonly property var bonusNames: [qsTranslate("ArcadePane","Damage"),qsTr("Speed"),qsTr("Range"),qsTr("Stun"),qsTr("Poison"),qsTr("Health")]
    function perks(t) {
        if (!t?.kind) return []
        const start = kinds.indexOf(t.kind)*6
        return (boosts[t.owner%teams] || []).slice(start,start+6)
    }
    property int selectedCell: -1
    property int cursorCell: -1
    property int invalidCell: -1
    Timer {id:invalidMark;interval:750;onTriggered:root.invalidCell=-1}
    property string routeKey: ""
    property int effectTick: -1
    property int seenEvents: 0
    property var effects: []
    readonly property int flightTime: 440
    readonly property int jumpTime: 115
    readonly property int hitDuration: 1650
    readonly property int effectLifetime: 960
    property int previousGold: -1
    property int previousScore: -1
    // The host simulates ahead of the visible projectiles. Only withhold
    // confirmed rewards during their flight, never income at wave start.
    // Read the same snapshot as the queue. An intermediate binding can still
    // point at the previous tick when the arrival list changes.
    readonly property int shownGold: Math.max(0,arriving.reduce((sum,h)=>sum-(h.gold||0),defenseState.gold?.[seat] ?? 0))
    readonly property int shownScore: Math.max(0,arriving.reduce((sum,h)=>sum-(h.points||0),defenseState.scores?.[seat] ?? 0))
    property var impacts: []
    property var nextContact: null
    readonly property var formation: defenseState.formation || []
    // One identical group starts at each living team's gate. Survivors
    // approaching from other teams are not part of this initial count.
    readonly property int perGate: building ? defenseState.total/Math.max(1,lives.filter(n=>n>0).length) : 0
    property var arriving: []
    // Both the team bar and its spoken summary wait for the same impact.
    function shownLife(index) {
        return arriving.reduce((hp,e)=>e.team===index ? hp+e.damage : hp,defenseState.lives?.[index] ?? 0)
    }
    // Rebuild on launch and contact, never once per unit per frame.
    readonly property var inFlight: {
        const byUnit=new Map()
        for(const h of arriving) {
            if(h.unit===undefined)continue
            const first=byUnit.get(h.unit)
            if(first) {
                first.hp=Math.max(first.hp,h.hp)
                first.fx|=h.fx
                first.chill=first.chill || h.chill
                first.tracked=first.tracked || h.tracked
            } else byUnit.set(h.unit,{hp:h.hp,fx:h.fx,chill:h.chill,tracked:h.tracked})
        }
        return byUnit
    }
    readonly property bool effectRunning: impacts.length>0 || arriving.length>0 || effects.length>0 || coinModel.count>0
    Timer {id:gainTime;interval:1200}
    property real effectTime: 0
    property bool modelsReady: false
    property bool wasBuilding: false
    property real gatePhase: 1
    NumberAnimation {
        id: opening
        target:root;property:"gatePhase";from:0;to:1;duration:1100
    }
    readonly property real lightBreath: !forestAtmosphere.activeScene || !towers.length ?
        .88 : .84+.12*Math.sin(forestAtmosphere.phase(5100)*2*Math.PI)

    SceneMotion.Entities { id: towerModel }
    SceneMotion.Entities { id: mobModel }
    ListModel { id: coinModel }
    Repeater {
        model: coinModel
        SceneMotion.Handoff {
            id: flyingCoin
            objectName: "forestReward"
            required property int index
            required property int cell
            required property int amount
            from: board.mapToItem(root,(root.cellX(cell)+.5)*board.tile,(root.cellY(cell)+.5)*board.tile)
            to: purse.mapToItem(root,purse.width/2,purse.height/2)
            clearAbove: teamsBar.y+teamsBar.height+16
            z: 20; width: 23; height: width
            duration: 1100
            Component.onCompleted: launch()
            onLanded: if (index>=0 && index<coinModel.count) coinModel.remove(index)
            ArcadeToken.Coin { anchors.fill: parent }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter; y:-14
                text:"+"+amount; color:"#ffe18a"; style:Text.Outline; styleColor:"#4c2c14"
                font.bold:true; font.pixelSize:15
            }
        }
    }
    function mobCourse(m) { return Qt.point(cellX(m.next)-cellX(m.cell),cellY(m.next)-cellY(m.cell)) }
    function mobScale(type) { return type===4 ? 2.08 : type===2 ? 1.38 : 1.09 }
    function pose(m) { return {id:m.id, cell:m.cell, next:m.next, part:m.part, type:m.type} }
    function reward(cell,amount) {
        if(!amount)return
        if(cell>=0) {
            if(coinModel.count>=9)coinModel.remove(0)
            coinModel.append({cell,amount})
        } else {
            totalGain.amount=(gainTime.running ? totalGain.amount : 0)+amount
            gainTime.restart()
        }
    }
    function updateBoard() {
        if (!modelsReady) return
        if(wasBuilding && defenseState.phase==="fight" && visible)opening.restart()
        wasBuilding=defenseState.phase==="build"
        // Cache only the last directed edges. A survivor leaving the star
        // traverses them in reverse and must not set off a second warning.
        if (defenseState.paths?.length && routeKey !== game.id) {
            routeKey = game.id
            const occupied = new Array(defenseState.width*defenseState.width).fill(false)
            approaches = defenseState.paths.map(path=>{
                const edges=new Map()
                for (let i=0;i<path.length;++i) {
                    occupied[path[i]]=true
                    // Give the opening wave two seconds of warning, including camera travel.
                    if(i>0 && i>=path.length-8)edges.set(path[i-1],{next:path[i],steps:path.length-i})
                }
                return edges
            })
            roads = occupied
            terrain.routes = defenseState.paths
        }
        let dangerMask=0, lead=-1, soonest=Infinity
        const mobs = new Map()
        for (const m of defenseState.mobs||[]) {
            mobs.set(m.id,m)
            const edge=approaches[m.path]?.get(m.cell)
            if (edge?.next!==m.next) continue
            const laneTeam=Math.floor(m.path/2)
            if (!defenseState.lives[laneTeam]) continue
            dangerMask |= 1<<laneTeam
            if(laneTeam!==team)continue
            // A fast runner can pass a frozen scout. Count the slow steps
            // first, then resume normal speed. The snapshot only guarantees
            // one stopped tick for a stunned unit. Reassess on the next tick.
            const left=edge.steps*10-m.part, speed=rules.pace[m.type]+acceleration
            const chilled=Math.floor(speed/2)
            const slow=Math.min(m.slow,Math.ceil(left/chilled))
            const arrival=slow+Math.ceil(Math.max(0,left-slow*chilled)/speed)+((m.fx&2) ? 1 : 0)
            if (arrival<soonest) { soonest=arrival; lead=m.id }
        }
        vanguard = fighting ? lead : -1
        danger = fighting ? dangerMask : 0
        // Read rewards from the very snapshot that produced the volley.
        const money=defenseState.gold?.[seat] ?? 0, points=defenseState.scores?.[seat] ?? 0
        let gain=visible && previousGold>=0 ? Math.max(0,money-previousGold) : 0
        const scored=previousScore>=0 ? Math.max(0,points-previousScore) : 0
        previousGold=money
        previousScore=points
        // A single pass indexes the visible structures for both silhouettes and shots.
        const byId=new Map(), byCell=new Map(), stride=side
        for(const t of defenseState.towers || []) {
            byId.set(t.id,t)
            byCell.set(t.cell,t)
        }
        towerModel.reconcile(byId,t=>{
            const c=t.cell, x=c%stride
            const packed=byCell.has(c-stride) || byCell.has(c+stride) ||
                (x>0 && (byCell.has(c-1) || byCell.has(c-1-stride) || byCell.has(c-1+stride))) ||
                (x+1<stride && (byCell.has(c+1) || byCell.has(c+1-stride) || byCell.has(c+1+stride)))
            return {owner:t.owner, cell:c, towerKind:t.kind, level:t.level, range:t.range,
                    hp:t.hp, maxHp:t.maxHp, packed}
        })
        // A skill can append to the current tick. Never play its earlier hits twice.
        const events = defenseState.events || []
        const incoming = events.slice(effectTick === defenseState.tick ? seenEvents : 0)
        effectTick = defenseState.tick ?? -1
        seenEvents = events.length
        const now = forestAtmosphere.frames.now()
        // Follow a running target through the short flight, then leave the burst where it landed.
        for (const e of effects) {
            if (!e.target || e.fallen || now-e.born>e.arrival) continue
            const target = mobs.get(e.target.id)
            if (target) e.target = pose(target)
        }
        if (incoming.length && visible) {
            if(!effectRunning)effectTime = now
            // Combat resolves before movement. Match the old cell to the unit, then aim at
            // its new position. A lethal hit keeps the last pose only until impact.
            const batch=[]
            for(const e of incoming) {
                // The host emits a tower's secondary hits in order, then its shot.
                // Fire fans out from one impact. Lightning travels from hit to hit.
                const secondary=(e.kind===1 || e.kind===2) && roads[e.from]
                const cast=(e.kind<=2 || e.kind===7) && !secondary
                const prior=batch[batch.length-1]
                const source=secondary && e.kind===2 && prior?.secondary && prior.to===e.from ? prior : null
                const delay=secondary ? (source?.arrival ?? flightTime) : 0
                const hit={from:e.from, to:e.to, kind:e.kind, team:e.team, damage:e.damage ?? 1,
                           born:now, cast, secondary, source, delay,
                           arrival:delay+(secondary ? jumpTime : e.from===e.to || e.kind===5 ? 0 : flightTime)}
                if(cast) {
                    hit.owner=byCell.get(e.from)?.owner
                    for(let i=batch.length-1;i>=0 && batch[i].secondary;--i) {
                        const jump=batch[i]
                        jump.owner=hit.owner
                        if(!jump.source && jump.from===hit.to)jump.source=hit
                    }
                }
                batch.push(hit)
            }
            // Raids report the adjacent cells before the attackers move.
            // Match each contact once, even when scouts share a cell.
            const raids=batch.filter(e=>e.kind===5)
            for (let i=0; i<mobModel.count; ++i) {
                const previous = mobModel.get(i)
                if(raids.length && mobs.has(previous.unitId)) {
                    const j=raids.findIndex(e=>e.from===previous.cell)
                    if(j>=0) {
                        const attack=raids.splice(j,1)[0]
                        raiders.itemAt(i)?.attack(attack.to)
                    }
                }
                // A scout can share a tile with the real victim.
                const current = mobs.get(previous.unitId)
                if (current && current.hp>=previous.hp) continue
                const hit = batch.find(e=>e.to===previous.cell && !e.target && (e.kind<=2 || e.kind===7)
                    && (e.kind!==7 || previous.type===3) && (e.kind!==1 || previous.type!==3))
                if (!hit) continue
                hit.target = pose(current || previous)
                hit.fallen = !current
                // Net loss is derived from the accepted health report, even when
                // several towers hit this target together.
                hit.loss = current ? previous.hp-current.hp : 0
                if(hit.loss) {
                    // A poison tick can follow before this projectile lands.
                    // Hold the pre-hit value, then reveal the latest health.
                    hit.before=previous.hp
                    hit.fx=(current.fx||0)&~previous.fx
                    hit.chill=!previous.slow && current.slow>0
                }
            }
            for (const e of batch) {
                if (!e.cast) continue
                const tower = byCell.get(e.from) || {}
                e.strength = Math.min(1, perks(tower).reduce((a,b)=>a+b,0)/5 + ((tower.level||1)-1)*.23)
            }
            effects = effects.concat(batch).slice(-72)
            // Use one queue and the existing effects clock. Several hits can
            // overlap on a scout, but its health only changes once per volley.
            const pending=[]
            let crystal=false, fallen=0, cell=-1, last=0
            for(const e of batch) {
                if(e.kind===3) {
                    crystal=true
                    if(forestAtmosphere.exposed)pending.push({team:e.team,damage:e.damage,born:now+flightTime})
                }
                if(e.loss>0)pending.push({unit:e.target.id,hp:e.before,fx:e.fx,chill:e.chill,born:now+e.arrival,
                                         tracked:e.owner===seat || e.owner===highlightedSeat})
                if(e.fallen){++fallen;cell=e.to;last=Math.max(last,e.arrival)}
            }
            if(last && (gain || scored)) {
                pending.push({cell:fallen===1 ? cell : -1,gold:gain,points:scored,born:now+last})
                gain=0
            }
            if(pending.length)arriving=arriving.concat(pending).sort((a,b)=>a.born-b.born)
            if (!crystal) {
                // Storms are anchored at the first gate of the defended pair.
                // Keep every ring on the map, but only sound the local team's.
                if (batch.some(e=>e.kind===6 && e.from===defenseState.paths?.[2*team]?.[0])) cue("game-freeze")
                else if (batch.some(e=>e.kind===4)) cue("game-spark")
                // Prefer a local tower when several fire at once.
                else if(!nextContact)nextContact=batch.find(e=>e.cast && e.owner===seat) || null
            }
        }
        if(gain && defenseState.phase==="fight")reward(-1,gain)
        mobModel.reconcile(mobs, m=>({
            path:m.path, cell:m.cell, next:m.next, part:m.part, hp:m.hp, maxHp:m.maxHp, slow:m.slow, type:m.type, fx:m.fx||0, warn:m.warn||0
        }))
        if (selectedCell >= 0 && (defenseState.phase === "finished" || (!building && !towerAt(selectedCell).id))) selectedCell = -1
    }
    Component.onCompleted: { modelsReady = true; updateBoard() }
    onDefenseStateChanged: updateBoard()
    // A chain cannot skip its first visible impact if the scene graph stalls.
    property bool contactPending: false
    Connections {
        target: root.contactPending ? root.Window.window : null
        function onFrameSwapped() { root.contactPending = false }
    }
    onVisibleChanged: if (!visible) { contactPending=false; opening.stop(); effects = []; impacts = []; arriving=[]; nextContact=null; coinModel.clear(); invalidMark.stop(); invalidCell=-1 }
    Timer {
        interval: forestAtmosphere.effectInterval
        running: forestAtmosphere.exposed && root.effectRunning
        repeat: true
        onTriggered: {
            let now = forestAtmosphere.frames.now()
            // After a missed frame, show the first contact before the bolt
            // jumps. Keep the beam and health on one clock. Discard old
            // effects normally after a long suspension.
            const elapsed=now-root.effectTime
            if(root.contactPending && elapsed<root.effectLifetime)return
            root.contactPending=false
            if(elapsed>root.jumpTime && elapsed<root.effectLifetime) {
                for(const e of root.effects) {
                    if(e.kind!==2 || !e.secondary)continue
                    const start=e.born+e.delay
                    if(start>root.effectTime && e.born+e.arrival<=now) {
                        now=start
                        root.contactPending=true
                    }
                }
            }
            root.effectTime = now
            // Coalesce a volley at contact, keeping at most one label per team.
            if(root.arriving.length && root.arriving[0].born<=now) {
                const due=new Map()
                for(const hit of root.arriving) {
                    if(hit.born>now)break
                    if(hit.team===undefined) {
                        if(hit.gold && now-hit.born<root.hitDuration)root.reward(hit.cell,hit.gold)
                        continue
                    }
                    // Start the damage label when the life bar actually changes. A delayed
                    // frame can miss the whole flight, but must not consume the label too.
                    const previous=due.get(hit.team) || root.impacts.find(e=>e.team===hit.team)
                    const prior=previous && now-previous.born<root.hitDuration ? previous.damage : 0
                    due.set(hit.team,{team:hit.team,damage:prior+hit.damage,born:now})
                }
                root.arriving=root.arriving.filter(e=>e.born>now)
                if(due.size)root.impacts=root.impacts.filter(e=>!due.has(e.team)).concat(Array.from(due.values()))
                if(due.has(root.team)) root.cue("game-crystal")
            }
            const shot=root.nextContact
            if(shot && now>=shot.born+shot.arrival) {
                root.nextContact=null
                if(now-shot.born<root.effectLifetime)
                    root.cueAt("game-"+root.kinds[shot.kind===7 ? 3 : shot.kind],board,
                               (root.cellX(shot.to)+.5)*board.tile,(root.cellY(shot.to)+.5)*board.tile,true)
            }
            if (root.effects.length && now-root.effects[0].born>=root.effectLifetime)
                root.effects = root.effects.filter(e => now-e.born<root.effectLifetime)
            if (root.impacts.length && now-root.impacts[0].born>=root.hitDuration)
                root.impacts = root.impacts.filter(e => now-e.born<root.hitDuration)
        }
    }
    readonly property int side: Math.max(1, defenseState.width || 1)
    // Put the two opposing gates at the ends of the long axis in portrait.
    readonly property bool rotate: teams <= 2 && viewport.height > viewport.width
    onRotateChanged: viewport.rotateFocus(rotate)
    function gateAngle(index) { return (teams<=2 ? 180 : 90)*index - (rotate ? 90 : 0) }
    function cellX(cell) { return rotate ? Math.floor(cell / side) : cell % side }
    function cellY(cell) { return rotate ? side - 1 - cell % side : Math.floor(cell / side) }
    function cellAt(x,y) { return rotate ? x * side + side - 1 - y : y * side + x }
    function mobX(m) { return cellX(m.cell)+(cellX(m.next)-cellX(m.cell))*m.part/10 }
    function mobY(m) { return cellY(m.cell)+(cellY(m.next)-cellY(m.cell))*m.part/10 }
    function towerAt(cell) { return cell<0 ? ({}) : towers.find(t => t.cell === cell) || ({}) }
    function buildable(cell) {
        if(roads[cell] || cell<0 || cell>=roads.length) return false
        if(teams===1) return true
        let closest=-1, distance=Infinity
        for(let t=0;t<teams;++t) {
            const gate=defenseState.paths?.[2*t]?.[0]
            if(gate===undefined) return false
            const dx=cell%side-gate%side, dy=Math.floor(cell/side)-Math.floor(gate/side)
            const d=dx*dx+dy*dy
            if(d<distance) {distance=d;closest=t}
            else if(d===distance) closest=-1
        }
        return closest<0 || closest===team || !lives[closest]
    }
    function targets(kind) { return kind === "wind" ? qsTr("Air") : kind === "fire" ? qsTr("Ground") : qsTr("Air and ground") }
    function targetKinds(kind) { return kind==="wind" ? [3] : kind==="fire" ? [0] : [0,3] }
    function towerName(kind) { return kind === "wind" ? qsTr("Wind") : kind === "fire" ? qsTr("Fire") : kind === "bolt" ? qsTr("Lightning") : qsTr("Frost") }
    function cost(kind) { return rules[kind] }
    function canPlace(cell) {
        return building && canAct && built<(defenseState.limit||0) && buildable(cell) && !towerAt(cell).id
    }
    function send(input) {
        if (!canAct || !play(input)) return false
        if (input.op !== "ice") cue(input.op==="card" ? "game-fold" : "game-tower")
        return true
    }
    function rejectCell(cell) {
        selectedCell=-1;invalidCell=cell;invalidMark.restart()
    }
    function selectCell(cell) {
        invalidMark.stop();invalidCell=-1
        if (cell < 0 || cell >= roads.length) {selectedCell=-1;return}
        if (!towerAt(cell).id && !canPlace(cell)) {rejectCell(cell);return}
        selectedCell = selectedCell === cell ? -1 : cell
        // Inspecting a tower fixes the current view across a change of wave.
        if (selectedCell>=0 && towerAt(cell).id) viewport.manualView=true
    }
    function build(kind) {
        if (selectedCell<0 || !canPlace(selectedCell) || shownGold<cost(kind))return
        if(send({op:"build",cell:selectedCell,kind:kind}))selectedCell=-1
        else rejectCell(selectedCell)
    }

    Rectangle { anchors.fill: parent; color: "#10272a" }
    GridLayout {
        anchors.fill: parent
        columns: root.lowLandscape ? 2 : 1
        rowSpacing: 0; columnSpacing: 0
        Rectangle {
            id: hud
            Layout.columnSpan: parent.columns
            Layout.fillWidth: true
            // Reserve the earnings label even while it is blank. Gaining gold must not move the map.
            readonly property bool wideForecast: stats.implicitWidth + forecast.implicitWidth + 64 <= width
            Layout.preferredHeight: stats.height+(root.building && !wideForecast ? 28 : 0)
            color: Theme.gameBar
            RowLayout {
                id: stats
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: Math.max(44,wave.implicitHeight+4)
                anchors.leftMargin: 8; anchors.rightMargin: 8
                spacing: root.width < 550 ? 5 : 10
                ColumnLayout {
                    id:wave; objectName:"forestWave"
                    Layout.minimumWidth:0; Layout.fillWidth:true; Layout.maximumWidth:implicitWidth
                    spacing: 0
                    Label {
                        Layout.fillWidth:true; Layout.minimumWidth:0
                        fontSizeMode:Text.HorizontalFit; minimumPixelSize:11
                        text: qsTr("Wave %1").arg(root.shownWave)+(root.shownWave%5===0 ? "  ♢ +5" :
                            root.shownWave%4===0 ? " ϟ" : root.shownWave%6===0 ? " ❄" : root.shownWave%3===0 ? " ♛" : "")
                        color: "#fff1bd"; font.bold: true; font.pixelSize: Theme.fontSize(14)
                    }
                    Label {
                        Layout.fillWidth:true; Layout.minimumWidth:0
                        fontSizeMode:Text.HorizontalFit; minimumPixelSize:10
                        text: root.defenseState.storm ? qsTr("Lightning")+" −4" : root.building ? qsTr("Build phase")
                            : String(root.defenseState.remaining || 0) + " / " + String(root.defenseState.total || 0)
                        color: root.defenseState.storm ? "#9ce5ff" : "#c2d4cb"
                        font.pixelSize: Theme.fontSize(10)
                        Accessible.name: root.building || root.defenseState.storm ? text :
                                         qsTranslate("GamePane","Remaining") + " " + String(root.defenseState.remaining || 0)
                    }
                }
                Row {
                    spacing: 3
                    Label { text: "★"; color: "#c5e8b3"; font.pixelSize: Theme.fontSize(15) }
                    Label { id: score; objectName:"forestScore"; text: String(root.shownScore); color: "#fff8e4"; font.bold: true; font.pixelSize: Theme.fontSize(14) }
                }
                // Place the gold delta beside its balance, away from the star.
                Row {
                    spacing: 3
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("Crystal %1 · Gold %2 · Score %3").arg(root.shownLife(root.team)).arg(coins.text).arg(score.text)
                    ArcadeToken.Coin { id:purse; anchors.verticalCenter: parent.verticalCenter }
                    Label { id: coins; objectName:"forestGold"; text: String(root.shownGold); color: "#fff8e4"; font.bold: true; font.pixelSize: Theme.fontSize(14) }
                }
                Text {
                    id:totalGain
                    Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredWidth:0
                    clip:true; property int amount:0
                    text:gainTime.running ? "+"+amount : ""
                    color:"#ffe18a"; font.bold:true; font.pixelSize:15
                    fontSizeMode:Text.HorizontalFit; minimumPixelSize:9
                }
                Button {
                    id: ice
                    objectName: "forestIce"
                    visible: !root.building
                    implicitWidth:60; implicitHeight:44
                    topInset:5; bottomInset:5
                    readonly property bool urgent:enabled && root.vanguard>=0
                    enabled: root.canAct && root.fighting && root.cooldown === 0
                    text: "❄\ufe0e" + (root.cooldown>0 ? " "+Math.ceil(root.cooldown/10)+"s" : "")
                    Accessible.name: qsTr("Ice storm")+(root.cooldown>0?" · "+Math.ceil(root.cooldown/10)+"s":"")
                    Rectangle {
                        objectName:"forestIceRecharge"
                        visible:root.cooldown>0
                        x:5;y:parent.height-11;height:3;radius:2
                        width:(parent.width-10)*Math.max(0,1-root.cooldown/root.rules.iceRecharge)
                        color:"#9aeaff"
                    }
                    onClicked: root.send({op: "ice"})
                    contentItem: Label {
                        text: ice.text
                        color: ice.enabled ? "#ecfbff" : "#9cbabf"
                        font.bold:true; font.pixelSize:ice.enabled ? 22 : 13
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                    background: ArcadeKey {
                        control: ice
                        surface: ice.urgent ? "#071529" : ice.enabled ? "#24556b" : "#243a40"
                        ink:"#a9eeff"; selected:ice.urgent
                    }
                }
                Label {
                    id: preparation
                    objectName:"forestPreparation"
                    visible:root.building
                    readonly property bool shared:root.builders.length>1
                    text:shared ? "✓ "+root.confirmations+"/"+root.builders.length : "♜ "+root.built+"/"+root.defenseState.limit
                    color:root.ready[root.seat] ? "#b3ffb2" : "#d8e6cc"
                    font.bold:true;font.pixelSize:Theme.fontSize(13)
                    Accessible.role:Accessible.StaticText
                    Accessible.name:shared ? qsTr("Ready")+" "+root.confirmations+"/"+root.builders.length : text
                    Accessible.description:shared ? root.builders.filter(i=>!root.ready[i]).map(i=>root.game.players[i].name).join(", ") : ""
                }
            }
            // The seeded wave composition stays readable even when the map is narrow.
            Row {
                id: forecast
                x: hud.wideForecast ? stats.x+preparation.x-width-8 : (hud.width-width)/2
                y: hud.wideForecast ? (hud.height-height)/2 : hud.height-height-3
                spacing: 3; visible: root.building
                Repeater {
                    model: [0,1,2,3,4]
                    Rectangle {
                        id: threat
                        required property int modelData
                        objectName: threat.modelData===3 ? "forestAirPreview" : "forestPreview_"+threat.modelData
                        visible: root.formation[modelData]>0
                        readonly property int counter: root.counters[modelData]
                        readonly property color accent: root.tints[counter]
                        width: Math.min(74, (hud.width-20)/5); height: 25
                        radius: 5; color: "#263c3c"; border.color: accent
                        Accessible.role: Accessible.StaticText
                        Accessible.name: root.threatNames[modelData]+" "+(root.formation[modelData]||0)+
                            (modelData===3 ? "" : " · "+root.towerName(root.kinds[counter]))
                        ArcadeFigure {
                            width: 23; height: width; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            kind: threat.modelData; styleName: "forest"
                        }
                        Label {
                            anchors.centerIn: parent; anchors.horizontalCenterOffset: 3
                            text: String(root.formation[threat.modelData]||0)
                            color: "#fff4d2"; font.pixelSize: Theme.fontSize(12); font.bold: true
                        }
                        Label {
                            anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter
                            text: root.elements[threat.counter]; color: threat.accent
                            font.bold: true; font.pixelSize: Theme.fontSize(13)
                        }
                    }
                }
            }
            Rectangle {
                anchors.left: parent.left; anchors.bottom: parent.bottom
                width: parent.width * (root.fighting && root.defenseState.total ? Math.max(0, Math.min(1, 1 - root.defenseState.remaining / root.defenseState.total)) : 0)
                height: 2; color: root.defenseState.storm ? "#8de9ff" : "#edcd75"
            }
        }
        // Health remains visible while panning. Each arrow matches a gate on the board.
        RowLayout {
            id: teamsBar
            readonly property int largest: Math.ceil((root.game.capacity || 0)/root.teams)
            // Keep the gate and health readable even when the map has little height.
            readonly property int statusWidth: 6 + 16 + 2*3 + 46 // margins, arrow, gaps, health
            readonly property real teamWidth: (root.width-spacing*(root.teams-1))/root.teams
            readonly property bool stacked: teamWidth<statusWidth+(root.height>=410 ? 26 : 15)*largest
            z: 9
            Layout.fillWidth: true
            Layout.columnSpan: parent.columns
            Layout.maximumWidth: root.teams*Math.max(240,statusWidth+29*largest)
            Layout.alignment: Qt.AlignHCenter
            spacing: 2
            Repeater {
                model: root.teams
                Rectangle {
                    id: side
                    required property int index
                    objectName: "forestTeam_"+index
                    readonly property int count: Math.ceil(((root.game.capacity||0)-index)/root.teams)
                    readonly property color tint: Info.color(index)
                    readonly property int life: root.shownLife(index)
                    readonly property bool alive: life>0
                    readonly property bool urgent: !!(root.danger & (1<<index))
                    readonly property var hit: root.impacts.find(e=>e.team===index)
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    implicitHeight: teamsBar.stacked ? 60 : 34
                    color: hit ? "#652d3d" : urgent ? "#532939" : Theme.gameBar
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: side.index===root.team?3:1
                        color: side.tint; opacity: side.index===root.team?1:.45
                    }
                    opacity: alive || hit ? 1 : .55
                    GridLayout {
                        anchors.fill: parent; anchors.margins: 3
                        columns: teamsBar.stacked ? 2 : 3
                        columnSpacing: 3; rowSpacing: 1
                        Text {
                            Layout.row: teamsBar.stacked ? 1 : 0; Layout.column: 0
                            Layout.preferredWidth:16; horizontalAlignment:Text.AlignHCenter
                            text: root.teams===1 ? "↔" : "➜"
                            color:side.tint; font.bold:true; font.pixelSize:13
                            rotation:root.gateAngle(side.index)
                        }
                        Row {
                            id: portraits
                            Layout.row: 0; Layout.column: teamsBar.stacked ? 0 : 1
                            Layout.columnSpan: teamsBar.stacked ? 2 : 1
                            Layout.alignment: Qt.AlignCenter
                            readonly property real available: side.width-(teamsBar.stacked ? 6 : teamsBar.statusWidth)
                            spacing: !teamsBar.stacked && available<24*side.count ? -5 : root.width<=360 ? 0 : 1
                            Repeater {
                                model: Math.max(0,side.count)
                                ArcadeAvatar {
                                    required property int index
                                    focusBoard:root; pane: root.pane; seat: side.index+index*root.teams; showGain:true
                                    displayedScore: mine ? root.shownScore : 0
                                    turnMarker: root.building && root.offer[0]===seat && root.offer[3]<0
                                    confirmed: root.builders.length>1 && root.builders.includes(seat) && !!root.ready[seat]
                                    width: Math.max(8,Math.min(28,Math.floor((portraits.available+portraits.spacing)/Math.max(1,side.count))-portraits.spacing))
                                    height: width
                                }
                            }
                        }
                        ColumnLayout {
                            id:lifeColumn
                            Layout.row: teamsBar.stacked ? 1 : 0; Layout.column: teamsBar.stacked ? 1 : 2
                            Layout.fillWidth: true
                            spacing: 0
                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 3
                                GateMark { lane:side.index; visible:root.teams>1 }
                                Text {
                                    objectName:"forestLife_"+side.index
                                    visible: !side.hit || lifeColumn.width>=72
                                    text: side.alive ? (side.urgent && !side.hit ? "! " : "♥\ufe0e ")+side.life : "×"
                                    color: side.hit ? "#ffb2a1" : side.tint
                                    font.bold: true; font.pixelSize: 11
                                }
                                Text {
                                    objectName: "forestLoss_"+side.index
                                    visible: !!side.hit
                                    text: side.hit ? "−"+side.hit.damage : ""
                                    color: "#ffb2a1"; font.bold: true; font.pixelSize: 12
                                }
                            }
                            CrystalHealth {
                                objectName: "crystalHealth_"+side.index
                                Layout.fillWidth: true; Layout.minimumWidth: 16; Layout.preferredWidth: 1
                                value: side.life
                                Accessible.name: Info.teamName(root.game.id || "",side.index)+" · "+qsTranslate("CrystalHealth","Crystal")
                            }
                        }
                    }
                }
            }
        }
        Item {
            id: mapFrame
            // One target per edge. A runner about to hit our crystal takes
            // precedence over a larger group on the same side of the screen.
            readonly property var outside: {
                const groups=[null,null,null,null]
                if(!visible || !root.fighting || !viewport.enlarged || !viewport.width || !viewport.height)return groups
                const tile=viewport.mapWidth/root.side
                for(const m of root.d.mobs||[]) {
                    const x=(root.mobX(m)+.5)*tile,y=(root.mobY(m)+.5)*tile
                    const edge=viewport.outsideEdge(x,y)
                    if(edge<0)continue
                    const lane=Math.floor(m.path/2)
                    if(!groups[edge])groups[edge]={count:0,lanes:0,priority:0}
                    const group=groups[edge]
                    ++group.count
                    group.lanes |= 1<<lane
                    const priority=m.id===root.vanguard ? 3 : lane===root.team ? 2 : 1
                    if(priority>group.priority) {
                        group.priority=priority
                        group.x=x; group.y=y
                    }
                }
                return groups
            }
            Repeater {
                model: 4
                ArcadeViewport.Contact {
                    id:notice
                    required property int index
                    objectName:"forestContact_"+index
                    readonly property var group: mapFrame.outside[index]
                    camera: viewport
                    edge: index
                    count: group?.count ?? 0
                    urgent: group?.priority===3
                    text:urgent ? "! ★" : String(count)
                    readonly property int lanes: urgent ? 1<<root.team : group?.lanes ?? 0
                    aim: Qt.point(group?.x ?? 0,group?.y ?? 0)
                    destination: {
                        if(!urgent)return aim
                        // Keep the star central, shifting just enough to see the
                        // incoming scout as well. Never change the user's zoom.
                        const mid=viewport.mapWidth/2
                        const shift=(pos,span)=>Math.sign(pos-mid)*Math.min(span*.3,
                            Math.max(0,Math.abs(pos-mid)+1.4*viewport.mapWidth/root.side-span*.5))
                        return Qt.point(mid+shift(aim.x,viewport.area.width),mid+shift(aim.y,viewport.area.height))
                    }
                    Accessible.name: {
                        const names=[]
                        for(let i=0;i<root.teams;++i)
                            if(lanes & (1<<i))names.push(Info.teamName(root.game.id,i))
                        return names.join(", ")+" · "+(urgent ? qsTranslate("CrystalHealth","Crystal")+" !" :
                            qsTranslate("GameExample","Enemy")+" × "+count)
                    }
                    Row {
                        anchors.horizontalCenter:parent.horizontalCenter
                        y:parent.height-17
                        Repeater {
                            model:root.teams>1 ? root.teams : 0
                            GateMark {
                                required property int index
                                lane:index
                                visible:!!(notice.lanes & (1<<index))
                            }
                        }
                    }
                }
            }
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.minimumWidth: 0; Layout.minimumHeight: 0
            clip: true
            ArcadeViewport {
                id: viewport
                gameId: "forest"
                anchors.fill: parent
                mapWidth: Math.min(width,height)
                mapHeight: mapWidth
                // Keep the entire route in view when individual cells are still legible.
                startClose: width<640 || mapWidth<16*root.side
                home: {
                    // Rotation also turns the board. Follow the cell, not its old screen position.
                    const cell=root.selectedCell>=0 ? root.selectedCell : root.defenseState.paths?.[2*root.team]?.[0]
                    if (cell===undefined) return Qt.point(.5,.5)
                    return Qt.point((root.cellX(cell)+.5)/root.side,(root.cellY(cell)+.5)/root.side)
                }
                // The path starts at the outermost tile. Leave room for a
                // blast and a full touch target, crediting any existing inset.
                readonly property real verge: enlarged ? mapWidth*zoom/root.side : 0
                leftMargin: Math.max(0,verge-insetX)
                rightMargin: leftMargin
                topMargin: Math.max(0,verge-insetY)
                bottomMargin: topMargin
                readonly property real crystalTiles: 2.35
                detailZoom: {
                    // Frame the gate and the far edge of the crystal together
                    // when they fit without shrinking build targets below 27 px.
                    const span = Math.abs(home.x-.5)>Math.abs(home.y-.5) ? width : height
                    const fit = (span-4)*2/(root.side+crystalTiles+2)
                    const tile = width>=640 ? 27 : Math.max(27,Math.min(36,fit))
                    return Math.max(1.4,tile*root.side/Math.max(1,mapWidth))
                }
                onMovementStarted: { root.selectedCell = -1; root.cursorCell = -1; root.invalidCell=-1;invalidMark.stop() }
                onZoomChanged: if (manualView) root.selectedCell = -1
                ArcadeLandscape { id:forestAtmosphere; parent: viewport; z: -1; scene: "forest"; match:root.game.id || ""; created:root.game.created || 0
                    // A hidden board must not replay old damage on return.
                    onExposedChanged: if(!exposed && root.arriving.length)root.arriving=[]
                }
                // Dim only the part of the landscape beyond the playable square.
                Repeater {
                    model: board.x>0 || board.y>0 ? 2 : 0
                    Rectangle {
                        id: margin
                        required property int index
                        x: index && board.x>0 ? board.x+board.width : 0
                        y: index && board.y>0 ? board.y+board.height : 0
                        width: board.x>0 ? board.x : viewport.contentWidth
                        height: board.y>0 ? board.y : viewport.contentHeight
                        // A cached treeline separates the playable meadow from wide margins.
                        // Zoom changes the crop without regenerating the forest.
                        clip:true
                        Loader {
                            active:margin.width>48 && board.x>0
                            anchors.verticalCenter:parent.verticalCenter
                            x:margin.index ? 0 : margin.width-width
                            transformOrigin:margin.index ? Item.Left : Item.Right
                            scale:Math.max(margin.width/288,margin.height/400)
                            sourceComponent:SceneCanvas {
                                id:woods
                                readonly property int season:forestAtmosphere.season
                                readonly property int seed:forestAtmosphere.seed+margin.index*73
                                onSeasonChanged:requestPaint()
                                onSeedChanged:requestPaint()
                                width:288;height:400
                                opacity:.63
                                onPaint:{
                                    const c=getContext("2d"),r=Scenery.randomFor(seed)
                                    c.reset()
                                    const leaves=Scenery.foliage[season]
                                    for(let row=0;row<14;row++)for(let col=0;col<9;col++) {
                                        const edge=(col+.45+r()*1.08)/9
                                        const x=288*(margin.index?edge:1-edge), y=(row+r()*.95)*33
                                        const h=(33+edge*56)*(.65+.45*r())
                                        c.globalAlpha=.4+edge*.54
                                        if(r()<.22)Scenery.broadleaf(c,x,y,h*.71,leaves)
                                        else Scenery.pine(c,x,y,h,leaves)
                                    }
                                }
                            }
                        }
                        gradient: Gradient {
                            orientation: board.x>0 ? Gradient.Horizontal : Gradient.Vertical
                            GradientStop { position: 0; color: margin.index ? "#6710212a" : "#b4081825" }
                            GradientStop { position: 1; color: margin.index ? "#b4081825" : "#6710212a" }
                        }
                    }
                }
            }
            ArcadeBoard.DirectionSurface {
                id: board
                parent: viewport.contentItem
                objectName: "forestMap"
                readonly property real tile: viewport.mapWidth*viewport.zoom/root.side
                width: tile*root.side; height: width
                x: viewport.insetX; y: viewport.insetY
                clip: true
                focus: true
                Accessible.role: Accessible.Table
                Accessible.name: qsTr("Forest defense map")
                readonly property int focusCell: cursor.visible ? cursor.cell :
                    openingSpot.visible ? openingSpot.cell : Math.floor(root.roads.length / 2)
                Accessible.description: cursor.visible ?
                    (root.cellX(cursor.cell)+1)+" · "+(root.cellY(cursor.cell)+1) : ""
                Accessible.onPressAction: if(visible)root.selectCell(focusCell)
                onStep: (dx,dy)=>{
                    if(!visible)return
                    const x=root.cellX(focusCell)+dx, y=root.cellY(focusCell)+dy
                    if(x<0 || y<0 || x>=root.side || y>=root.side)return
                    root.selectedCell=-1
                    root.cursorCell=root.cellAt(x,y)
                    viewport.revealControl(cursor)
                }
                Keys.onPressed: event => {
                    if (arrow(event.key)) event.accepted=true
                    else if ([Qt.Key_Return,Qt.Key_Enter,Qt.Key_Space].includes(event.key)) {
                        if(!event.isAutoRepeat)root.selectCell(focusCell)
                        event.accepted=true
                    } else if (event.key===Qt.Key_Escape) {
                        root.selectedCell=-1; root.cursorCell=-1; event.accepted=true
                    }
                }
                SceneCanvas {
                    id: terrain
                    objectName:"forestTerrain"
                    // Draw the immutable scenery once at a tile resolution that
                    // fits the inspection zoom. Resizes scale the cached texture.
                    readonly property real paintTile:32
                    width:root.side*paintTile;height:width
                    transformOrigin:Item.TopLeft;scale:board.width/width
                    property var routes: []
                    readonly property int season: forestAtmosphere.season
                    onSeasonChanged: requestPaint()
                    readonly property bool rotated: root.rotate
                    onRotatedChanged: requestPaint()
                    onRoutesChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d"), t = terrain.paintTile
                        if (t <= 0) return
                        ctx.reset()
                        // Draw in screen coordinates so the trees stand upright in portrait.
                        // A seeded scatter avoids bands on maps whose width divides a pattern.
                        const leaves=Scenery.foliage[season]
                        const floorSeed=Scenery.seedFor(root.game.id || "", "forest-floor")
                        const scatter=Scenery.randomFor(floorSeed)
                        // A cool forest floor with pools of light. This texture stays
                        // fixed through combat, including the route and gate masonry.
                        const floor=ctx.createLinearGradient(0,0,width,height)
                        floor.addColorStop(0,"#99452454");floor.addColorStop(.38,"#78287c74")
                        floor.addColorStop(.73,"#87144358");floor.addColorStop(1,"#8817284b")
                        ctx.fillStyle=floor;ctx.fillRect(0,0,width,height)
                        Scenery.dapple(ctx,width,height,floorSeed,season===3)
                        for(let i=0;i<7;i++) {
                            Scenery.glow(ctx,width*scatter(),height*scatter(),t*5,t*4,
                                         season===3 ? "#91edff" : "#b9ed74",.27)
                        }
                        for (let cell=0;cell<root.roads.length;++cell) {
                            const col=cell%root.side, row=Math.floor(cell/root.side)
                            if (col<1 || col>=root.side-1 || row<1 || row>=root.side-1 || scatter()>.41) continue
                            if (root.roads[cell] || root.roads[cell-1] || root.roads[cell+1] ||
                                root.roads[cell-root.side] || root.roads[cell+root.side]) continue
                            const x=(root.cellX(cell)+.3+scatter()*.4)*t, y=(root.cellY(cell)+.65+scatter()*.22)*t
                            const size=t*(.82+scatter()*.73)
                            Scenery.oval(ctx,"#34132922",x+size*.12,y+size*.11,size*.61,size*.2)
                            Scenery.oval(ctx,"#38173c39",x,y+size*.022,size*.55,size*.18)
                            if(scatter()<.29) {
                                Scenery.stone(ctx,x+size*.14,y,size*.28)
                                Scenery.stone(ctx,x-size*.25,y+size*.06,size*.14)
                            } else {
                                ctx.globalAlpha=.89
                                if(scatter()<.38)Scenery.broadleaf(ctx,x-size*.15,y,size*.9,leaves)
                                else Scenery.pine(ctx,x-size*.16,y,size,leaves)
                                if(scatter()>.25)Scenery.pine(ctx,x+size*.19,y+size*.11,size*.64,leaves)
                                if(scatter()>.7) {
                                    Scenery.glow(ctx,x,y,t*.91,t*.56,"#c7ff60",.3)
                                    for(let k=0;k<4;k++)Scenery.oval(ctx,"#ffffab",x+(scatter()-.5)*t,y-scatter()*t*.63,t*.025,t*.04)
                                }
                                ctx.globalAlpha=1
                            }
                        }
                        if (rotated) ctx.transform(0,-1,1,0,0,height)
                        // Give the winding trail recessed shoulders. A shadow offset in
                        // screen space stays consistent with the lighting as seats rotate.
                        for(let i=0;i<root.roads.length;++i) {
                            if(!root.roads[i]) continue
                            const x=(i%root.side+.5)*t, y=(Math.floor(i/root.side)+.5)*t
                            for(let j=0;j<2;j++) {
                                const a=i*2.39+j*2.04, r=t*(.57+(i*j%5)*.036)
                                const xx=x+r*Math.cos(a), yy=y+r*Math.sin(a)
                                Scenery.oval(ctx,leaves[1],xx,yy,t*.090,t*.065)
                                Scenery.oval(ctx,leaves[3],xx-t*.02,yy-t*.025,t*.068,t*.048)
                            }
                        }
                        ctx.lineCap = "round"; ctx.lineJoin = "round"
                        const shadowX=rotated ? -.11 : .04, shadowY=rotated ? .04 : .11
                        for (let layer = 0; layer < 5; ++layer) {
                            ctx.save()
                            if (layer===0) ctx.translate(shadowX*t,shadowY*t)
                            ctx.strokeStyle = ["#90152637", "#47364a", "#94625b", "#d1966a", "#ecc38b"][layer]
                            ctx.lineWidth = t * [.91, .86, .76, .64, .37][layer]
                            for (const cells of routes) {
                                if (!cells.length) continue
                                ctx.beginPath()
                                ctx.moveTo((cells[0] % root.side + .5) * t, (Math.floor(cells[0] / root.side) + .5) * t)
                                for (let i = 1; i < cells.length - 1; ++i) {
                                    const ax = (cells[i-1] % root.side + .5) * t, ay = (Math.floor(cells[i-1] / root.side) + .5) * t
                                    const bx = (cells[i] % root.side + .5) * t, by = (Math.floor(cells[i] / root.side) + .5) * t
                                    const cx = (cells[i+1] % root.side + .5) * t, cy = (Math.floor(cells[i+1] / root.side) + .5) * t
                                    const incoming = cells[i]-cells[i-1], outgoing = cells[i+1]-cells[i]
                                    if (incoming===outgoing) continue
                                    // Round inside the corner cell. The visible road still
                                    // follows the same squares and turns as the enemy route.
                                    ctx.lineTo(bx+(ax-bx)*.44,by+(ay-by)*.44)
                                    ctx.quadraticCurveTo(bx,by,bx+(cx-bx)*.44,by+(cy-by)*.44)
                                }
                                const last = cells[cells.length - 1]
                                ctx.lineTo((last % root.side + .5) * t, (Math.floor(last / root.side) + .5) * t)
                                ctx.stroke()
                            }
                            ctx.restore()
                        }
                        // Neighbouring road tiles can belong to parallel paths.
                        // Only actual forks get lamps, never a row of false junctions.
                        const links=new Map()
                        for(const cells of routes) for(let j=1;j<cells.length;j++) {
                            const a=cells[j-1], b=cells[j]
                            if(!links.has(a))links.set(a,new Set())
                            if(!links.has(b))links.set(b,new Set())
                            links.get(a).add(b);links.get(b).add(a)
                        }
                        for(const [cell,exits] of links) {
                            if(exits.size<3 || cell===Math.floor(root.roads.length/2))continue
                            const x=(cell%root.side+.5)*t,y=(Math.floor(cell/root.side)+.5)*t
                            for(const side of [-1,1]) {
                                const px=x+side*t*.38,py=y+t*.36
                                Scenery.oval(ctx,"#684b38",px,py,t*.085,t*.085)
                                Scenery.glow(ctx,px,py,t*.32,t*.32,"#ffab3d",.75)
                                Scenery.oval(ctx,"#fff8bd",px,py,t*.045,t*.045)
                            }
                        }
                        // Small clumps of grass break up the road edge without marking build slots.
                        for (let cell=0;cell<root.roads.length;++cell) {
                            if (root.roads[cell] || scatter()>.2) continue
                            const x=(cell%root.side+.23+scatter()*.54)*t
                            const y=(Math.floor(cell/root.side)+.27+scatter()*.49)*t
                            for(let leaf=-1;leaf<=1;leaf++) {
                                const dx=leaf*t*.15, dy=(leaf===0 ? .21 : .14)*t
                                ctx.beginPath(); ctx.moveTo(x,y)
                                ctx.quadraticCurveTo(x+dx*.6-t*.09,y-dy*.48,x+dx,y-dy)
                                ctx.quadraticCurveTo(x+dx*.7+t*.09,y-dy*.41,x,y)
                                ctx.fillStyle=leaf===0 ? "#869ac956" : "#99286347"; ctx.fill()
                            }
                            if (cell%4===0) {
                                ctx.fillStyle=cell%3 ? "#ebffde8a" : "#f599eaff"
                                ctx.beginPath(); ctx.arc(x,y-t*.2,t*.06,0,Math.PI*2); ctx.fill()
                            }
                        }
                        // Mark actual intersections. Neighbouring road cells do not
                        // necessarily connect, and enemies can traverse the path both ways.
                        const directions=new Array(root.roads.length).fill(0)
                        const directionBit=new Map([[1,1],[-1,2],[root.side,4],[-root.side,8]])
                        for (const route of routes) {
                            for (let i=1;i<route.length;++i) {
                                const delta=route[i]-route[i-1]
                                directions[route[i-1]] |= directionBit.get(delta)
                                directions[route[i]] |= directionBit.get(-delta)
                            }
                        }
                        // Small worn stones distinguish trail material from grass, with
                        // inlaid junction stones only where three or four legs connect.
                        for (let cell=0;cell<root.roads.length;++cell) {
                            if (!root.roads[cell]) continue
                            const x = (cell%root.side+.5)*t, y = (Math.floor(cell/root.side)+.5)*t
                            const exits=[1,2,4,8].filter(bit=>directions[cell]&bit)
                            if (exits.length===2 && (directions[cell]===3 || directions[cell]===12)) {
                                ctx.save();ctx.translate(x,y)
                                if (directions[cell]===12) ctx.rotate(Math.PI/2)
                                ctx.scale(t,t)
                                // Worn flagstones along straight sections. Warm light
                                // on a broken edge separates bends from cross junctions.
                                for (let j=-1;j<=1;++j) {
                                    const u=j*.315,v=(cell+j)%2 ? .015 : -.025
                                    Scenery.polygon(ctx,"#92643733",[u-.145,v-.27,u+.13,-.25,u+.157,.25,u-.087,.29,u-.15,.19])
                                    Scenery.polygon(ctx,(cell+j)%3 ? "#e5b888" : "#efca95",
                                                    [u-.145,v-.28,u+.124,-.27,u+.148,.214,u-.08,.246,u-.146,.174])
                                    Scenery.polygon(ctx,"#a4ffe2a8",[u-.14,v-.28,u+.124,-.27,u+.04,-.212,u-.11,v-.211])
                                }
                                ctx.restore()
                            }
                            if (exits.length>=3 && cell!==Math.floor(root.roads.length/2)) {
                                const offsets=[[.23,0],[-.23,0],[0,.23],[0,-.23]]
                                ctx.fillStyle="#ab916e"
                                ctx.strokeStyle="#826347"; ctx.lineWidth=t*.035
                                ctx.beginPath(); ctx.moveTo(x,y-t*.19); ctx.lineTo(x+t*.19,y)
                                ctx.lineTo(x,y+t*.19); ctx.lineTo(x-t*.19,y); ctx.closePath(); ctx.fill(); ctx.stroke()
                                for (let i=0;i<offsets.length;++i) {
                                    if (!(directions[cell] & (1<<i))) continue
                                    const [dx,dy]=offsets[i]
                                    Scenery.oval(ctx,"#f1d4a0",x+dx*t,y+dy*t,t*.065,t*.042)
                                }
                            }
                            for (let i=0;i<3;++i) {
                                const a=cell*2.39+i*2.62, r=t*(.09+((cell*7+i*19)%28)/100)
                                const w=t*(.028+((cell+i*3)%4)*.009)
                                ctx.fillStyle = i%2 ? "#4d86502e" : "#99fff2cc"
                                ctx.beginPath()
                                ctx.ellipse(x+r*Math.cos(a)-w, y+r*Math.sin(a)-w*.6, w*2, w*1.2)
                                ctx.fill()
                            }
                        }
                        const stride = root.teams===1 ? 1 : 2
                        for(let i=0;i<routes.length;i+=stride) {
                            const gate=routes[i][0]
                            ctx.save()
                            ctx.translate((gate%root.side+.5)*t,(Math.floor(gate/root.side)+.5)*t)
                            ctx.rotate((root.teams===1 ? i*2 : root.teams===2 ? i : i/2)*Math.PI/2)
                            ctx.beginPath(); ctx.arc(0,0,t*.49,0,Math.PI*2)
                            ctx.fillStyle="#132936"; ctx.fill()
                            ctx.strokeStyle=Info.color(Math.floor(i/2)); ctx.lineWidth=Math.max(1,t*.07); ctx.stroke()
                            ctx.beginPath(); ctx.moveTo(-t*.16,-t*.26); ctx.lineTo(t*.14,0); ctx.lineTo(-t*.16,t*.26)
                            ctx.lineWidth=Math.max(2,t*.14); ctx.stroke()
                            ctx.restore()
                        }
                    }
                }
                Repeater {
                    model:opening.running ? Math.max(2,root.teams) : 0
                    Rectangle {
                        required property int index
                        readonly property int gate:root.defenseState.paths?.[root.teams===1 ? index : index*2]?.[0] ?? -1
                        readonly property real t:Math.max(0,Math.min(1,root.gatePhase*1.6-index*.18))
                        visible:gate>=0 && root.lives[index%root.teams]>0
                        width:board.tile*(1+t*1.9);height:width;radius:width/2
                        x:(root.cellX(gate)+.5)*board.tile-width/2
                        y:(root.cellY(gate)+.5)*board.tile-height/2
                        color:"transparent";border.width:3;border.color:Info.color(index%root.teams)
                        opacity:Math.sin(Math.PI*t)
                    }
                }
                Repeater {
                    model:root.building && root.teams>1 ? root.teams : 0
                    Label {
                        required property int index
                        objectName:"forestGateCount_"+index
                        readonly property int gate:root.defenseState.paths?.[index*2]?.[0] ?? -1
                        readonly property real angle:root.gateAngle(index)*Math.PI/180
                        readonly property real step:Math.max(board.tile,18)
                        visible:gate>=0 && root.lives[index]>0
                        x:Math.round((root.cellX(gate)+.5)*board.tile-width/2+step*Math.cos(angle))
                        y:Math.round((root.cellY(gate)+.5)*board.tile-height/2+step*Math.sin(angle))
                        color:Info.color(index);font.bold:true;font.pixelSize:Math.min(16,Math.max(12,board.tile*.58))
                        text:"×"+root.perGate
                        z:7
                        leftPadding:3;rightPadding:3
                        background: Rectangle { radius:5; color:"#12232f" }
                        Accessible.name:Info.teamName(root.game.id,index)+" · "+root.threatNames[0]+" "+root.perGate
                    }
                }
                // The gates are offscreen at the initial zoom. Show the incoming
                // directions at the star while placing towers, then clear the road.
                Repeater {
                    model: root.building ? Math.max(2,root.teams) : 0
                    Text {
                        required property int index
                        objectName: "forestApproach_"+index
                        readonly property int team: index%root.teams
                        readonly property real distance: Math.max(21,board.tile*1.72)
                        visible: root.lives[team]>0
                        rotation: root.gateAngle(index)
                        x: (board.width-width)/2-distance*Math.cos(rotation*Math.PI/180)
                        y: (board.height-height)/2-distance*Math.sin(rotation*Math.PI/180)
                        text: "➜"; color: Info.color(team)
                        style: Text.Outline; styleColor: "#142431"
                        font.bold: true; font.pixelSize: Math.max(11,board.tile*.77)
                        Accessible.ignored: true
                    }
                }
                Repeater {
                    model:root.teams
                    Rectangle {
                        required property int index
                        objectName:index===root.team ? "" : "forestDanger_"+index
                        visible:index!==root.team && !!(root.danger & (1<<index)) && root.lives[index]>0 &&
                                !root.impacts.some(hit=>hit.team===index)
                        readonly property real angle:root.gateAngle(index)*Math.PI/180
                        width:Math.max(18,Math.min(32,board.tile*.98));height:width;radius:width/2
                        readonly property real distance:Math.max(21,board.tile*1.32)
                        x:(board.width-width)/2-distance*Math.cos(angle)
                        y:(board.height-height)/2-distance*Math.sin(angle)
                        z:9; color:"#321717"; border.color:Info.color(index); border.width:2
                        Text { anchors.centerIn:parent; text:"!";color:"#ffdf9a";font.bold:true;font.pixelSize:parent.width*.76 }
                    }
                }
                SceneCanvas {
                    objectName: "forestStar"
                    x: (parent.width-width)/2; y: (parent.height-height)/2
                    width: Math.max(30,board.tile*viewport.crystalTiles); height: width
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx=getContext("2d")
                        ctx.reset()
                        Scenery.forestStar(ctx,width/2,height/2,width*.30)
                    }
                }
                Rectangle {
                    id:coverage
                    objectName: "forestRange"
                    readonly property real range: menu.tower.id ? menu.tower.range : menu.previewRange
                    visible: menu.visible && range>0
                    width: board.tile*range/5; height: width; radius: width/2
                    x: (root.cellX(root.selectedCell)+.5)*board.tile-width/2
                    y: (root.cellY(root.selectedCell)+.5)*board.tile-height/2
                    z: 2
                    border.color: root.tints[root.kinds.indexOf(menu.tower.kind || menu.previewKind)] || "#ffdda0"
                    border.width: 1.5
                    color: Qt.alpha(border.color,.08)
                    // Only the selection owns this overlay. The map and its road
                    // cache do not change as a tower is inspected or upgraded.
                    Loader {
                        anchors.fill:parent
                        active:coverage.visible
                        sourceComponent: SceneCanvas {
                            objectName:"forestCoveredPath"
                            readonly property int focusCell:root.selectedCell
                            readonly property color ink:coverage.border.color
                            onFocusCellChanged:requestPaint()
                            onWidthChanged:requestPaint()
                            onInkChanged:requestPaint()
                            onPaint: {
                                const ctx=getContext("2d"), t=board.tile
                                ctx.reset()
                                ctx.translate(width/2,height/2)
                                ctx.beginPath();ctx.arc(0,0,width/2,0,Math.PI*2);ctx.clip()
                                ctx.beginPath()
                                const ox=root.cellX(focusCell),oy=root.cellY(focusCell)
                                for(const path of terrain.routes) {
                                    let start=true
                                    for(const cell of path) {
                                        const x=(root.cellX(cell)-ox)*t,y=(root.cellY(cell)-oy)*t
                                        if(start)ctx.moveTo(x,y)
                                        else ctx.lineTo(x,y)
                                        start=false
                                    }
                                }
                                ctx.lineJoin="round";ctx.lineCap="round"
                                ctx.lineWidth=t*.48;ctx.strokeStyle=Qt.alpha(ink,.62);ctx.stroke()
                                ctx.lineWidth=Math.max(1,t*.10);ctx.strokeStyle="#fff6c1";ctx.stroke()
                            }
                        }
                    }
                    Loader {
                        active: parent.visible && !menu.tower.id
                        anchors.centerIn: parent
                        width: board.tile; height: width
                        sourceComponent: ArcadeToken {
                            kind: menu.previewKind
                            opacity: .8
                        }
                    }
                }
                Repeater {
                    model: towerModel
                    Item {
                        id: tower
                        opacity:root.emphasis(owner)
                        visible:viewport.inView((x-width*.3)/viewport.zoom,(y-height*.3)/viewport.zoom,width*1.6/viewport.zoom)
                        objectName: "forestTower_"+cell
                        required property int unitId
                        required property int cell
                        required property int owner
                        required property string towerKind
                        required property int level
                        required property int hp
                        required property int maxHp
                        required property int range
                        required property bool packed
                        readonly property bool overview: root.teams>1 && board.tile<13
                        width: board.tile*(packed ? .96 : 1.35); height: width
                        x: Math.max(0,Math.min(board.width-width,(root.cellX(cell)+.5)*board.tile-width/2))
                        y: Math.max(0,Math.min(board.height-height,(root.cellY(cell)+.5)*board.tile-height*(packed ? .5 : .6)))
                        z: 3
                        Rectangle {
                            objectName: "forestOwner_"+tower.cell
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            visible:!tower.overview || tower.owner===root.seat
                            width: tower.overview ? parent.width : parent.width*.87
                            height: tower.overview ? width : parent.height*.35; radius: height/2
                            color: Info.color(tower.owner % root.teams)
                            border.color: tower.owner===root.seat ? "#fff0ae" : "#162d42"
                            border.width: Math.max(tower.owner===root.seat?2:1.25,height*.20)
                        }
                        // The light texture is static. A single shared phase gently
                        // varies the illumination without repainting tower canvases.
                        SceneCanvas {
                            id:towerLight
                            visible:!tower.overview
                            anchors.centerIn:parent
                            width:56;height:width;scale:tower.width*1.42/width
                            opacity:visible ? root.lightBreath : 0
                            readonly property string element:tower.towerKind
                            onElementChanged:requestPaint()
                            onPaint: {
                                const c=getContext("2d");c.reset()
                                Scenery.elementLight(c,element,width,height)
                            }
                        }
                        Rectangle {
                            visible: tower.level===4
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: parent.width*(tower.packed ? 1 : 1.14); height: width*.39; radius: height/2
                            color: "#29ffe789"; border.color: "#ffe789"; border.width: Math.max(1.5,board.tile*.085)
                            opacity: root.lightBreath
                            Rectangle {
                                anchors.centerIn: parent; width: parent.width*.84; height: parent.height*.78
                                radius: height/2; color: "transparent"; border.color: "#fff2bb"
                            }
                        }
                        ArcadeToken {
                            visible:!tower.overview
                            anchors.centerIn:parent; anchors.alignWhenCentered:false
                            width:80;height:width;scale:tower.width/width
                            kind: tower.towerKind; level: tower.level
                            readonly property var cards: root.boosts[tower.owner%root.teams] || []
                            readonly property int first: root.kinds.indexOf(kind)*6
                            poisoned: cards[first+4]>0
                            enhanced: tower.level===4 || cards[first+2]>0 || cards[first+1]>0 || root.defenseState.charged?.[tower.owner%root.teams]===first/6
                            damaged: tower.hp*2<=tower.maxHp
                        }
                        Loader {
                            active:tower.visible && tower.hp*3<tower.maxHp
                            x:tower.width*.16;y:tower.height*.15
                            width:tower.width*.48;height:width
                            sourceComponent:SceneMotion.Blaze {sourceIndex:tower.unitId;clock:forestAtmosphere}
                        }
                        GateMark {
                            objectName:"forestTowerMark_"+tower.cell
                            lane:tower.owner%root.teams
                            visible:root.teams>1 || board.tile>=18
                            color:root.teams>1 ? Info.color(lane) : "#ffe38a"
                            text:(root.teams>1 ? shape : "★")+(board.tile>=18 ? tower.level : "")
                            // Keep the text raster stable while pinching or using the wheel.
                            font.pixelSize:16; font.bold:true
                            scale:Math.min(tower.width/width, (tower.overview ? Math.min(14,tower.width) : Math.max(10,board.tile*.34))/16)
                            anchors.centerIn:parent
                            anchors.horizontalCenterOffset:tower.overview ? 0 : (tower.width-width*scale)/2
                            anchors.verticalCenterOffset:tower.overview ? 0 : (tower.height-height*scale)/2
                        }
                        UnitHealth {
                            objectName: "forestHealth_"+tower.cell
                            visible: tower.hp<tower.maxHp
                            clock:forestAtmosphere
                            anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width*.72; height: Math.max(3,board.tile*.105)
                            fraction: tower.hp/tower.maxHp
                            tint: Info.color(tower.owner%root.teams)
                            player:tower.owner; local:tower.owner===root.seat
                        }
                    }
                }
                Repeater {
                    id: raiders
                    model: mobModel
                    Item {
                        id: mob
                        function attack(target) {
                            if(!visible || warn)return
                            creature.strike(true,Qt.point(root.cellX(target)-root.cellX(cell),
                                                         root.cellY(target)-root.cellY(cell)))
                        }
                        required property int unitId
                        required property int path
                        required property int cell
                        required property int next
                        required property int part
                        required property int hp
                        required property int maxHp
                        required property int fx
                        required property int slow
                        required property int type
                        required property int warn
                        readonly property bool flying: type===3
                        readonly property var pending: hp<maxHp ? root.inFlight.get(unitId) : undefined
                        readonly property int shownHp: pending?.hp ?? hp
                        onPendingChanged: if(pending) wound.active=visible && pending.tracked
                        readonly property bool chilled: slow>0 && !pending?.chill
                        readonly property int shownFx: fx & ~(pending?.fx||0)
                        width: board.tile*root.mobScale(type); height: width
                        visible:viewport.inView((x-width*.3-(warn?3*board.tile:0))/viewport.zoom,
                            (y-height*.3-(warn?3*board.tile:0))/viewport.zoom,(width*1.6+(warn?6*board.tile:0))/viewport.zoom)
                        SceneMotion.Travel {
                            id:step; stride:mob.flying ? 0 : mob.type===4 ? 1.8 : 1.15
                            animate:mob.visible
                            clock:forestAtmosphere; duration:100
                            destination:Qt.point(root.mobX(mob),root.mobY(mob))
                        }
                        x: (step.cx+.5)*board.tile-width/2; y: (step.cy+.5)*board.tile-height/2
                        // Keep fliers above ground troops, and both under the salvo.
                        z: 4+(flying?.5:0)+Math.floor(step.cy*2)*.001
                        // This ring follows the charging enemy instead of expiring with an FX event.
                        Rectangle {
                            id: warningRing
                            objectName: "forestWarning_"+mob.unitId
                            visible: mob.warn>0
                            readonly property real progress: mob.warn/(mob.type===4 ? 10 : 5)
                            readonly property color ink: mob.type===4 ? "#ff9861" : "#95ffb6"
                            anchors.centerIn: parent
                            width: board.tile*(mob.type===4 ? 4 : 2.4); height: width; radius: width/2
                            color: mob.type===4 ? "#20ff6837" : "#1695ffb6"
                            border.color: ink; border.width: Math.max(1.2,board.tile*.055)
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width*(.22+.68*warningRing.progress)
                                height: width; radius: width/2; color: "transparent"
                                border.color: warningRing.ink; border.width: warningRing.border.width
                                opacity: .8
                            }
                            Repeater {
                                model: warningRing.visible ? 4 : 0
                                Rectangle {
                                    required property int index
                                    width: Math.max(3,board.tile*.22); height: width
                                    x: warningRing.width/2+Math.cos(index*Math.PI/2)*(warningRing.width/2-width/2)-width/2
                                    y: warningRing.height/2+Math.sin(index*Math.PI/2)*(warningRing.height/2-height/2)-height/2
                                    color: warningRing.ink; rotation:45
                                }
                            }
                        }
                        Rectangle {
                            // The halo follows the threatened team as a survivor changes lanes.
                            anchors.horizontalCenter: parent.horizontalCenter; y: mob.height*(mob.flying?.79:.65)
                            anchors.horizontalCenterOffset:mob.flying?mob.width*.16:0
                            width: parent.width*(mob.flying?.72:.93); height: width*.4; radius: height/2; color: "#79182735"
                            border.color: Info.color(Math.floor(mob.path/2)); border.width: Math.max(1,board.tile*.065)
                        }
                        Loader {
                            active:mob.visible && root.vanguard===mob.unitId && !root.impacts.some(hit=>hit.team===root.team)
                            anchors.horizontalCenter:parent.horizontalCenter
                            y:-height-(mob.shownFx || mob.warn ? 15 : 2)
                            z:12
                            sourceComponent:Rectangle {
                                objectName:"forestDanger_"+root.team
                                width:Math.max(33,Math.min(49,board.tile*2));height:width*.56;radius:height*.42
                                readonly property int counter:root.counters[mob.type]
                                color:"#ef20192d";border.color:root.tints[counter];border.width:1.6
                                Accessible.role:Accessible.AlertMessage
                                Accessible.name:qsTranslate("CrystalHealth","Crystal")+" ! "+root.threatNames[mob.type]+
                                    " · "+root.towerName(root.kinds[counter])
                                Text {
                                    anchors.centerIn:parent;font.bold:true;font.pixelSize:parent.height*.78
                                    color:parent.border.color;text:"! "+root.elements[parent.counter]
                                }
                                Text { anchors.horizontalCenter:parent.horizontalCenter;y:parent.height-5
                                    text:"▾";font.pixelSize:12;color:parent.border.color }
                            }
                        }
                        Label {
                            visible: mob.shownFx!==0 || mob.warn>0
                            z: 2; anchors.bottom: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                            text: (mob.warn ? mob.type===4 ? "!" : "+" : "")+(mob.shownFx&1 ? "☠" : "")+(mob.shownFx&2 ? "✷" : "")
                            color: mob.warn ? warningRing.ink : mob.shownFx&1 ? "#b1ff60" : "#ffe170"
                            style: Text.Outline; styleColor: "#142431"; font.pixelSize: Math.max(11,board.tile*.46)
                        }
                        Rectangle {
                            objectName: "forestChill"
                            visible: mob.chilled || mob.type === 4
                            rotation:mob.chilled ? 45 : 0
                            anchors.centerIn: parent; width: parent.width*.94; height: width; radius: mob.chilled ? width*.19 : width/2
                            color: mob.chilled ? "#458aeaff" : "#66e15a6a"
                            border.color: mob.chilled ? "#adf3ff" : "#ffbc78"; border.width: 1
                        }
                        ArcadeFigure {
                            id: creature
                            width: parent.width; height: width
                            // Use the same rotated path as the board, including
                            // the first frame after a spawn or a pan.
                            course: {
                                // Face halfway around a bend during the step that crosses it.
                                // A new or previously hidden actor has no incoming step.
                                const out=root.mobCourse(mob)
                                if(!step.moving)return out
                                const leg=step.heading
                                const lead=out.x ? leg.y : leg.x
                                return Math.abs(lead)<.05 ? out : Qt.point(out.x || Math.sign(leg.x),out.y || Math.sign(leg.y))
                            }
                            preparation: warningRing.progress
                            onPreparationChanged: {
                                if (preparation>0) braced=true
                                else if (braced) {
                                    braced=false
                                    if (!(mob.fx&2)) strike(true)
                                }
                            }
                            property bool braced: false
                            kind: mob.type; styleName:"forest"
                            strideFrame:mob.flying ? -1 : step.strideFrame
                            actorId: mob.unitId; clock:forestAtmosphere; moving:step.moving || (mob.flying && mob.slow===0)
                        }
                        UnitHealth {
                            visible: damaged
                            clock:forestAtmosphere
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: parent.width*.78; height: Math.max(3, board.tile*.085)
                            fraction: mob.shownHp/Math.max(1,mob.maxHp)
                            tint: mob.chilled ? "#79e6ff" : mob.flying ? "#e5a2ff" : "#fb7769"
                            onHit: creature.hit()
                        }
                        // Only create a counter for a watched shot. It travels with
                        // the victim, even after the explosion has stopped moving.
                        Loader {
                            id: wound
                            active:false
                            parent:board
                            visible:active && mob.visible
                            x:visible ? mob.x+(mob.width-width)/2 : 0
                            y:visible ? mob.y+(mob.warn || mob.shownFx || mob.unitId===root.vanguard ||
                              mob.y-height-4<viewport.contentY-board.y ? mob.height+3 : -height-3) : 0
                            z:7
                            sourceComponent:SceneMotion.Change {
                                objectName:"forestDamage_"+mob.unitId
                                value:mob.shownHp
                                font.pixelSize:Math.max(12,Math.min(19,board.tile*.46))
                                color:"#fff2bd"
                            }
                        }
                    }
                }
                Rectangle {
                    id:cursor
                    objectName:"forestCursor"
                    visible: cell >= 0
                    readonly property int cell: root.selectedCell>=0 ? root.selectedCell : root.cursorCell
                    x: root.cellX(cell)*board.tile
                    y: root.cellY(cell)*board.tile
                    width: board.tile; height: width; z: 5
                    radius: width*.27
                    color: "#55ffe28b"; border.color: "#ffe995"; border.width: 2
                }
                Rectangle {
                    id:invalidSelection
                    objectName:"forestInvalidCell"
                    readonly property int cell:root.invalidCell
                    visible:cell>=0
                    x:root.cellX(cell)*board.tile;y:root.cellY(cell)*board.tile
                    width:board.tile;height:width;z:6;radius:width*.22
                    color:"#99a93137";border.color:"#ff8176";border.width:Math.max(2,width*.07)
                    Text {
                        anchors.centerIn:parent;text:"×";font.bold:true
                        font.pixelSize:Math.max(12,parent.width*.67);color:"#fff2e4"
                        style:Text.Outline;styleColor:"#68292d"
                    }
                }
                Item {
                    objectName:"forestSalvo"; anchors.fill:parent; z:5
                    visible:root.effects.some(e=>e.cast && root.effectTime-e.born<e.arrival)
                    Repeater {
                        // Limit source markers when a whole row fires together.
                        model: {
                            const shots=root.effects.filter(e=>e.cast && e.owner===root.seat && e.from!==root.selectedCell).slice(-6)
                            const focus=projectiles.focusShot
                            return focus?shots.slice(-5).concat(focus):shots
                        }
                        Item {
                            required property var modelData
                            objectName:modelData.from===root.selectedCell?"forestAim_"+modelData.from:""
                            readonly property real age:Math.max(0,root.effectTime-modelData.born)
                            readonly property real p:Math.min(1,age/Math.max(1,modelData.arrival))
                            readonly property real dx:root.cellX(modelData.to)-root.cellX(modelData.from)
                            readonly property real dy:root.cellY(modelData.to)-root.cellY(modelData.from)
                            visible:p<1
                            width:board.tile*.65; height:width
                            x:(root.cellX(modelData.from)+.5)*board.tile-width/2
                            y:(root.cellY(modelData.from)+.28)*board.tile-height/2
                            Rectangle {
                                anchors.centerIn:parent; width:parent.width*(.35+parent.p*.65)
                                height:width; radius:width/2; color:"transparent"
                                border.color:"#fff5c3"; border.width:Math.max(1,board.tile*.065)
                                opacity:1-parent.p*.6
                            }
                            Text {
                                anchors.centerIn:parent; text:"▸"; color:"#fff4bd"
                                font.pixelSize:Math.max(10,board.tile*.43)
                                rotation:Math.atan2(parent.dy,parent.dx)*180/Math.PI
                            }
                        }
                    }
                }
                Repeater {
                    model: root.effects.filter(e=>e.fallen)
                    ArcadeFigure {
                        objectName: "forestLastHit"
                        required property var modelData
                        readonly property var target: modelData.target
                        kind: target.type; styleName:"forest"
                        course:root.mobCourse(target)
                        width: board.tile*root.mobScale(target.type); height: width
                        x: (root.mobX(target)+.5)*board.tile-width/2
                        y: (root.mobY(target)+.5)*board.tile-height/2
                        z: 4
                        opacity: Math.min(1,Math.max(0,1-(root.effectTime-modelData.born-modelData.arrival)/100))
                        visible: opacity>0
                    }
                }
                ArcadeViewport.Overlay {
                    id: projectiles
                    objectName: "forestProjectiles"
                    camera: viewport
                    scaledParent: false
                    z: 6
                    visible: shots.length>0
                    property real frame: root.effectTime
                    // Project once for both the canvas and its visibility. Keep
                    // crossing shots even when both ends are outside the view.
                    readonly property var shots: {
                        const result=[]
                        const t=board.tile
                        if(t<=0 || !root.effects.length)return result
                        const left=x-t*2.7, top=y-t*2.7, right=x+width+t*2.7, bottom=y+height+t*2.7
                        for(let i=root.effects.length-1;i>=0;--i) {
                            const e=root.effects[i]
                            if(Math.max(0,frame-e.born)<e.delay)continue
                            const source=e.source?.target
                            const ax=((source ? root.mobX(source) : root.cellX(e.from))+.5)*t
                            const bx=((e.target ? root.mobX(e.target) : root.cellX(e.to))+.5)*t
                            if(e.kind!==6 && ((ax<left && bx<left) || (ax>right && bx>right)))continue
                            const ay=((source ? root.mobY(source) : root.cellY(e.from))+
                                      (e.cast ? .11 : source?.type===3 ? .24 : .5))*t
                            const by=((e.target ? root.mobY(e.target) : root.cellY(e.to))+(e.target?.type===3 ? .24 : .5))*t
                            if(e.kind!==6 && ((ay<top && by<top) || (ay>bottom && by>bottom)))continue
                            result.push({e,ax,ay,bx,by,impact:bx>=left && bx<=right && by>=top && by<=bottom})
                        }
                        return result
                    }
                    // Track the last real attack of the selected tower, never a predicted hit.
                    readonly property var focusShot:{
                        if(root.selectedCell<0)return null
                        for(let i=root.effects.length-1;i>=0;--i) {
                            const e=root.effects[i]
                            if(e.cast && e.from===root.selectedCell)return e
                        }
                        return null
                    }
                    onFocusShotChanged:if(visible)requestPaint()
                    onShotsChanged: if (visible) requestPaint()
                    function halo(c,x,y,r,color) {
                        const light = c.createRadialGradient(x,y,0,x,y,r)
                        light.addColorStop(0,"#fffeef"); light.addColorStop(.28,color)
                        light.addColorStop(1,"transparent")
                        c.fillStyle = light; c.fillRect(x-r,y-r,2*r,2*r)
                    }
                    function gust(c,x,y,r,turn) {
                        // Three curling blades, with a bright leading edge.
                        for (let j=0;j<3;++j) {
                            const a = turn+j*Math.PI*2/3
                            c.beginPath()
                            c.arc(x,y,r,a,a+1.75)
                            c.quadraticCurveTo(x+Math.cos(a+2.55)*r*.9,y+Math.sin(a+2.55)*r*.9,
                                               x+Math.cos(a+3)*r*.28,y+Math.sin(a+3)*r*.28)
                            c.strokeStyle = "#18796f"; c.lineWidth = Math.max(3,r*.28); c.stroke()
                            c.strokeStyle = j===0 ? "#ffffff" : "#91ffdf"
                            c.lineWidth = Math.max(1.5,r*.17); c.stroke()
                        }
                    }
                    onPaint: {
                        const c = projectiles.beginFrame(), t = board.tile
                        if (t <= 0) return
                        c.lineCap = "round"; c.lineJoin = "round"
                        const palette = ["#8cecff","#ff9141","#dc9cff","#ff6f80","#acddff","#f6a17b","#b1f5ff","#78ffd1"]
                        // Keep paths crossing the viewport. Merge only overlapping impact
                        // decoration, never missile flights, crystal hits or status changes.
                        const crowded=root.effects.length>8
                        const lit=crowded ? new Set() : null
                        let aim=null
                        for(const {e,ax,ay,bx,by,impact} of shots) {
                            const age = Math.max(0, frame-e.born)
                            const col = palette[e.kind] || "#ffffff"
                            const power = e.strength || 0
                            if(e===focusShot)aim={x:bx,y:by,p:age/root.effectLifetime}
                            if(e.kind>=8) {
                                const f=Math.min(1,age/610), r=t*(.3+f*2.15)
                                const ink=["#9aefff","#aeff56","#6fefbd","#68ff99","#ffac46","#ff6135"][e.kind-8]
                                c.globalAlpha=1-f
                                c.strokeStyle=ink; c.lineWidth=Math.max(2,t*.115)
                                c.beginPath(); c.arc(ax,ay,r,0,Math.PI*2); c.stroke()
                                if(e.kind===10) gust(c,ax,ay,r,f*4)
                                if(e.kind===9 || e.kind===13) {
                                    c.globalAlpha=.46*(1-f); c.fillStyle=ink; c.fill()
                                }
                                if(e.kind===13 || e.kind===11) {
                                    // Expanding radial fragments distinguish destructive and healing pulses.
                                    c.globalAlpha=1-f; c.strokeStyle=ink; c.lineWidth=Math.max(2,t*.10)
                                    for(let j=0;j<8;++j) {
                                        const a=j*Math.PI/4
                                        const q=t*(.45+f*1.55)
                                        const d=t*(e.kind===13 ? .45 : .18)
                                        c.beginPath(); c.moveTo(ax+Math.cos(a)*q,ay+Math.sin(a)*q)
                                        c.lineTo(ax+Math.cos(a)*(q+d),ay+Math.sin(a)*(q+d)); c.stroke()
                                    }
                                    c.beginPath(); c.arc(ax,ay,r*.62,0,Math.PI*2); c.stroke()
                                }
                                c.font="bold "+Math.max(14,t)+"px sans-serif"; c.fillStyle=ink; c.textAlign="center"
                                c.fillText(["❄","☠","≋","+","!","✹"][e.kind-8],ax,ay+t*.25)
                                c.globalAlpha=1
                                continue
                            }
                            if (e.kind === 6) {
                                c.globalAlpha = Math.max(0,1-age/root.effectLifetime)
                                c.strokeStyle = col; c.lineWidth = Math.max(2,t*.12)
                                c.beginPath(); c.arc(ax,ay,t*(.6+age/65),0,Math.PI*2); c.stroke()
                                continue
                            }
                            const p = age>=e.arrival ? 1 : (age-e.delay)/(e.arrival-e.delay)
                            if (p<1) {
                                c.globalAlpha = focusShot && e.cast && e!==focusShot ? .46 : 1
                                if (e.cast) {
                                    if(e.owner===root.seat || e.owner===root.highlightedSeat) {
                                        c.strokeStyle="#eeffffff";c.lineWidth=Math.max(1.4,t*.08)
                                        c.beginPath();c.arc(ax,ay,t*(.35+.30*p),0,Math.PI*2);c.stroke()
                                    }
                                    halo(c,ax,ay,t*(.55-.24*p+power*.33),col)
                                    c.strokeStyle = col; c.lineWidth = Math.max(1.5,t*.05)
                                    c.beginPath(); c.arc(ax,ay,t*(.18+p*.31),0,Math.PI*2); c.stroke()
                                }
                                const dx = bx-ax, dy = by-ay
                                const x = ax+dx*p, y = ay+dy*p - (e.kind===1 ? Math.sin(p*Math.PI)*t*.65 : 0)
                                c.strokeStyle = col
                                if (e.kind===2) {
                                    c.lineWidth = Math.max(4,t*.18)
                                    c.beginPath(); c.moveTo(ax,ay)
                                    const bend = Math.min(t*.16/Math.max(1,Math.hypot(dx,dy)),p*.18)
                                    for (let j=1;j<=6;++j) {
                                        const u=p*j/6, jitter=j===6 ? 0 : (j%2 ? bend : -bend)
                                        c.lineTo(ax+dx*u-dy*jitter,ay+dy*u+dx*jitter)
                                    }
                                    c.stroke()
                                    c.strokeStyle = "#fff4ff"; c.lineWidth = Math.max(1.5,t*.06); c.stroke()
                                } else {
                                    const tail = Math.max(0,p-.52)
                                    c.beginPath(); c.moveTo(ax+dx*tail,ay+dy*tail-(e.kind===1 ? Math.sin(tail*Math.PI)*t*.65 : 0))
                                    const mid = (tail+p)/2
                                    const lift = e.kind===1 ? t*.65*(2*Math.sin(mid*Math.PI)-.5*(Math.sin(tail*Math.PI)+Math.sin(p*Math.PI))) : 0
                                    c.quadraticCurveTo(ax+dx*mid,ay+dy*mid-lift,x,y)
                                    c.lineWidth = Math.max(3,t*.15); c.stroke()
                                    c.strokeStyle = "#fff9dc"; c.lineWidth = Math.max(1,t*.05); c.stroke()
                                }
                                halo(c,x,y,t*(.42+.26*power),col)
                                if (e.kind===7) gust(c,x,y,t*.30,p*4)
                                else if (e.kind===0) {
                                    c.fillStyle = "#e6ffff"; c.strokeStyle = "#409ada"
                                    c.beginPath(); c.moveTo(x,y-t*.27); c.lineTo(x+t*.18,y)
                                    c.lineTo(x,y+t*.27); c.lineTo(x-t*.18,y); c.closePath(); c.fill(); c.stroke()
                                }
                                continue
                            }
                            if (!impact) continue
                            if(crowded && e.kind!==3) {
                                const key=e.to*8+e.kind
                                if(lit.has(key))continue
                                lit.add(key)
                            }
                            const q = Math.min(1,(age-e.arrival)/(root.effectLifetime-e.arrival))
                            const r = t*(.32+q*.72)*(1+.40*power)
                            c.globalAlpha = 1-q*q
                            if(e.kind===5) {
                                // A short cut across the near face of the tower, never a missile.
                                if(age>340)continue
                                const toward=Math.atan2(ay-by,ax-bx)
                                const angle=toward+(1.6*age/340-.8)
                                c.globalAlpha=1-age/340
                                c.beginPath();c.arc(bx,by,t*.56,angle-1,angle+1)
                                c.strokeStyle="#b03d20";c.lineWidth=Math.max(4,t*.18);c.stroke()
                                c.strokeStyle="#ffe9a8";c.lineWidth=Math.max(2,t*.075);c.stroke()
                                continue
                            }
                            halo(c,bx,by,r,col)
                            if (power>0 && (!crowded || e.owner===root.seat)) {
                                c.strokeStyle = "#fff4b1"; c.lineWidth = Math.max(1,t*.052)
                                for (let j=0;j<2+power*7;++j) {
                                    const a=j*2.4+q, radius=r*(1.12+.32*(j%2))
                                    c.beginPath(); c.moveTo(bx+Math.cos(a)*radius,by+Math.sin(a)*radius)
                                    c.lineTo(bx+Math.cos(a)*radius*1.2,by+Math.sin(a)*radius*1.2); c.stroke()
                                }
                            }
                            if (e.kind===7) {
                                gust(c,bx,by,r,q*5)
                                continue
                            }
                            if (e.kind===1) {
                                c.strokeStyle = "#f35427"; c.lineWidth = t*(.04+.11*(1-q))
                                c.beginPath(); c.arc(bx,by,r,0,Math.PI*2); c.stroke()
                            }
                            const rays = crowded && e.owner!==root.seat ? 4 : e.kind===1 ? 10 : e.kind===2 ? 5 : 6
                            c.lineWidth = Math.max(1.5,t*.065)
                            for (let j=0;j<rays;++j) {
                                const a = j*Math.PI*2/rays + e.kind*.27, dx = Math.cos(a)*r, dy = Math.sin(a)*r
                                const x = bx+dx, y = by+dy
                                c.beginPath()
                                if (e.kind===1) {
                                    c.fillStyle = j%2 ? "#ffe58d" : "#ff672b"
                                    c.arc(bx+dx*1.25,by+dy*1.25-q*q*t*.45,t*(.12-q*.075),0,Math.PI*2); c.fill()
                                } else if (e.kind===0) {
                                    c.fillStyle = "#d5ffff"; c.strokeStyle = "#4cb9ee"
                                    c.moveTo(bx+dx*.32,by+dy*.32)
                                    c.lineTo(x-dy*.16,y+dx*.16); c.lineTo(x+dx*.33,y+dy*.33)
                                    c.lineTo(x+dy*.16,y-dx*.16); c.closePath(); c.stroke(); c.fill()
                                } else {
                                    c.strokeStyle = col
                                    c.moveTo(bx+dx*.28,by+dy*.28)
                                    if (e.kind===2) {
                                        c.lineTo(x-dx*.17-dy*.23,y-dy*.17+dx*.23)
                                        c.lineTo(x-dx*.28+dy*.09,y-dy*.28-dx*.09)
                                    }
                                    c.lineTo(x+dx*.26,y+dy*.26); c.stroke()
                                }
                            }
                        }
                        if(aim && aim.p<1) {
                            const a=aim
                            c.globalAlpha=Math.min(1,(1-a.p)*4)
                            const r=Math.max(9,t*(.84-.23*Math.min(1,a.p*2)))
                            // A dark keyline keeps the focus readable against snow and explosions.
                            c.beginPath()
                            for(let i=0;i<4;++i) {
                                const dx=i&1?r:-r,dy=i&2?r:-r
                                c.moveTo(a.x+dx*.42,a.y+dy)
                                c.lineTo(a.x+dx,a.y+dy);c.lineTo(a.x+dx,a.y+dy*.42)
                            }
                            c.strokeStyle="#372639";c.lineWidth=4;c.stroke()
                            c.strokeStyle="#fff19b";c.lineWidth=2;c.stroke()
                        }
                        c.globalAlpha = 1
                    }
                }
                Repeater {
                    model: root.impacts
                    delegate: Item {
                        id: impact
                        required property int index
                        required property var modelData
                        readonly property int team: modelData.team
                        // Each team gets one free quadrant beside the crossing.
                        readonly property real angle: (root.gateAngle(team)+45)*Math.PI/180
                        visible:root.effectTime>=modelData.born
                        readonly property real progress: Math.max(0, (root.effectTime-modelData.born)/root.hitDuration)
                        readonly property real lift: 9 * (1-Math.pow(1-Math.min(1,progress),3))
                        z: 8
                        width: Math.max(24,board.tile*1.5); height: width
                        anchors.centerIn: parent
                        opacity: Math.min(1,Math.max(0,(1-progress)*4))
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width*(.9+impact.progress*.75)
                            height: width; radius: width/2
                            color: "#55ff465d"; border.color: "#ffff9e93"; border.width: 2
                            opacity: Math.max(0,1-impact.progress*1.8)
                        }
                        Rectangle {
                            width: number.implicitWidth+heart.implicitWidth+16; height: number.implicitHeight+4; radius: height/2
                            color: "#841d39"; border.color: Info.color(impact.team); border.width: 2
                            readonly property real gap:impact.width*.45+impact.lift
                            x: (impact.width-width)/2-Math.sign(Math.cos(impact.angle))*(gap+width/2)
                            y: (impact.height-height)/2-Math.sign(Math.sin(impact.angle))*(gap+height/2)
                            Text {
                                id:heart;objectName:"crystalHeart"
                                x:6;anchors.verticalCenter:parent.verticalCenter
                                text:"♥";color:"#ffc4c4";font.pixelSize:14
                                Accessible.ignored:true
                            }
                            Text {
                                id: number
                                objectName: "crystalHit_"+impact.team
                                anchors.right:parent.right;anchors.rightMargin:6
                                anchors.verticalCenter:parent.verticalCenter
                                Accessible.name:Info.teamName(root.game.id,impact.team)+" · "+qsTranslate("CrystalHealth","Crystal")+" "+text
                                text: "−"+impact.modelData.damage
                                font.bold: true; font.pixelSize: Theme.fontSize(17)
                                color: "#fff8de"; textFormat: Text.PlainText
                            }
                        }
                    }
                }
                // One optional opening move on the first bend. Keep it anchored to
                // the route while the camera moves. Every other legal tile still works.
                Item {
                    id: openingSpot
                    objectName: "forestFirstTower"
                    readonly property int cell: {
                        if(!root.building || root.built || !root.canAct || root.seat<0 ||
                           root.defenseState.wave || root.shownGold<root.cost("frost"))return -1
                        // Wait for the opening layout and allied bot placements.
                        // Otherwise the hint can move a row during the first tap.
                        if(root.opacity<1 || root.game.players.some((p,i)=>p.computer && !root.ready[i]))return -1
                        const path=root.defenseState.paths?.[2*root.team]
                        if(!path || !root.roads.length)return -1
                        const n=root.side, gate=path[0]
                        const gateX=root.cellX(gate), gateY=root.cellY(gate)
                        // A landscape phone can show fewer than six rows. Keep
                        // the hint in the initial crop, independent of later pans.
                        const span=(size,axis)=>size/board.tile*(axis===0 || axis===n-1 ? 1 : .5)
                        const across=span(viewport.width,gateX), down=span(viewport.height,gateY)
                        let best=-1, score=-Infinity
                        for(let i=1;i<Math.min(9,path.length);++i) {
                            for(const shift of [1,-1,n,-n]) {
                                const at=path[i]+shift, x=at%n, y=Math.floor(at/n)
                                if(x<1 || y<1 || x>=n-1 || y>=n-1 ||
                                   Math.abs(x-path[i]%n)>1 || !root.canPlace(at))continue
                                const distance=Math.hypot(x-gate%n,y-Math.floor(gate/n))
                                if(distance<1.4 || distance>6 || Math.abs(root.cellX(at)-gateX)+1>across ||
                                   Math.abs(root.cellY(at)-gateY)+1>down)continue
                                const reach=[1,-1,n,-n,n+1,n-1,1-n,-1-n].filter(d=>root.roads[at+d]).length
                                const value=reach-Math.abs(distance-4)*.25-(distance<2.8?8:0)
                                if(value>score) { score=value;best=at }
                            }
                        }
                        return best
                    }
                    x: (root.cellX(cell)+.5)*board.tile-width/2
                    y: (root.cellY(cell)+.5)*board.tile-height/2
                    width: Math.min(42,board.tile);height:width
                    visible: cell>=0 && root.selectedCell<0 && root.cursorCell<0 &&
                             x>=viewport.contentX-board.x && x+width<=viewport.contentX-board.x+viewport.width &&
                             y>=viewport.contentY-board.y && y+height<=viewport.contentY-board.y+viewport.height
                    z: 6
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Build tower")
                    Accessible.onPressAction: if(visible)root.selectCell(cell)
                    Rectangle {
                        anchors.centerIn:parent
                        width:parent.width*(visible ? 1.3+.22*forestAtmosphere.pulse(1500) : 1)
                        height:width;radius:width/2
                        color:"#44ffe088";border.width:1.5;border.color:"#b0fff4c0"
                    }
                    Rectangle {
                        anchors.fill:parent;radius:width/2
                        border.color:"#ffde86";border.width:2;color:"#112c30"
                        Glyph { anchors.centerIn:parent;width:parent.width*.65;height:width
                            symbol:"hammer";color:"#ffdf95";Accessible.ignored:true }
                    }
                }
                MouseArea {
                    id: picker
                    objectName: "forestCellPicker"
                    anchors.fill: parent; z: 7
                    onClicked: mouse => {
                        board.forceActiveFocus()
                        const x = Math.floor(mouse.x/board.tile), y = Math.floor(mouse.y/board.tile)
                        if (x<0 || x>=root.side || y<0 || y>=root.side) return
                        root.cursorCell = -1
                        root.selectCell(root.cellAt(x,y))
                    }
                }
                Rectangle {
                    id: menu
                    objectName:"forestTowerDetails"
                    parent: root
                    visible: root.selectedCell >= 0
                    readonly property var tower: root.towerAt(root.selectedCell)
                    property string previewKind: ""
                    onVisibleChanged: if (!visible) previewKind=""
                    function reachOf(kind) {
                        const c=root.rules
                        const reach=(root.boosts[root.team] || [])[root.kinds.indexOf(kind)*6+2] || 0
                        return Math.min(root.side*c.maxRangePerCell,c.range[kind]+c.reachBonus*reach)
                    }
                    readonly property real previewRange: previewKind && visible && !tower.id ? reachOf(previewKind) : 0
                    readonly property real px: board.x-viewport.contentX+(root.cellX(root.selectedCell)+.5)*board.tile
                    readonly property real py: board.y-viewport.contentY+(root.cellY(root.selectedCell)+.5)*board.tile
                    // Reserve the largest preview before the press. Changing the
                    // highlighted tower must never move its button under a finger.
                    readonly property real gap: !visible ? 0 : (tower.id ? tower.range :
                        Math.max(...root.kinds.map(kind=>reachOf(kind))))*board.tile/10+4
                    readonly property bool rail: root.lowLandscape && draft.visible
                    readonly property bool compact: rail || mapFrame.height<220
                    readonly property int rowHeight: compact ? 38 : 44
                    width: rail ? draft.width-4 : Math.min(tower.id ? 264 : 324, mapFrame.width-8)
                    height: menuContent.implicitHeight+padding*2
                    readonly property int padding: compact ? 3 : 6
                    readonly property real above: py-height-4
                    readonly property real below: mapFrame.height-py-height-4
                    readonly property bool beside: Math.max(above,below)<gap &&
                        Math.max(px,mapFrame.width-px)>=gap+width+4
                    // Borrow the card strip only when the map cannot fit both.
                    // The battlefield and camera keep their original dimensions.
                    readonly property bool usesDraft: visible && draft.visible &&
                        (rail || (!beside && Math.max(above,below)<gap && below+draft.height>above))
                    x: rail ? draft.x+2 : beside ? (px<mapFrame.width/2 ? px+gap : px-gap-width) :
                        Math.max(4,Math.min(mapFrame.width-width-4,px-width/2))
                    y: rail ? Math.min(root.height-height, draft.y+(draft.height-height)/2) :
                        mapFrame.y+Math.max(4,Math.min(mapFrame.height+(usesDraft ? draft.height : 0)-height-4,
                        beside ? py-height/2 : usesDraft || below>=gap || below>=above ? py+gap : py-height-gap))
                    z: 9
                    radius: 10; color: "#203538"; border.color: "#b3c998"; border.width: 1
                    MouseArea { anchors.fill: parent }
                    ColumnLayout {
                        id: menuContent
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: menu.padding; spacing: menu.compact ? 1 : 3
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: menu.tower.id ? root.elements[root.kinds.indexOf(menu.tower.kind)]+" "+root.towerName(menu.tower.kind) + "  ↑ "+menu.tower.level : root.buildable(root.selectedCell) ? qsTr("Build tower") : "🔒"
                                Accessible.name: menu.tower.id ? root.towerName(menu.tower.kind) + " · " + qsTr("Level %1 · HP %2").arg(menu.tower.level).arg(menu.tower.hp) : text
                                color: "#fff0bc"; font.bold: true; font.pixelSize: Theme.fontSize(12); elide: Text.ElideRight
                            }
                            Label {
                                objectName:"forestStat_3"
                                visible:!!menu.tower.id
                                text:"♥\ufe0e "+(menu.tower.hp||0)+"/"+(menu.tower.maxHp||0)
                                color:menu.tower.hp<menu.tower.maxHp ? "#ffb099" : "#b9ead1"
                                font.bold:true;font.pixelSize:Theme.fontSize(12)
                                Accessible.name:root.bonusNames[5]+" "+text
                            }
                            ToolButton {
                                id: closeMenu
                                objectName:"forestCloseSelection"
                                text: "×"; implicitWidth: 34; implicitHeight: 30
                                background: Rectangle { radius: 5; color: closeMenu.hovered ? "#466362" : "transparent" }
                                Accessible.name: qsTranslate("Channels","Close")
                                onClicked: root.selectedCell = -1
                                contentItem: Label { text: "×"; color: "#f7e6bf"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            }
                        }
                        GridLayout {
                            visible: !menu.tower.id
                            columns:menu.rail ? 2 : 4
                            Layout.fillWidth: true; columnSpacing:4; rowSpacing:2
                            Repeater {
                                model: menu.tower.id ? [] : root.kinds
                                Button {
                                    id: option
                                    required property string modelData
                                    objectName: "forestBuild_" + modelData
                                    hoverEnabled: true
                                    readonly property bool aiming: enabled && visible && (pressed || hovered || visualFocus)
                                    onAimingChanged: {
                                        if (aiming) menu.previewKind=modelData
                                        else if (menu.previewKind===modelData) menu.previewKind=""
                                    }
                                    Layout.fillWidth: true; Layout.preferredWidth: 1
                                    implicitHeight: menu.rail ? Math.max(44,Math.min(68,(draft.height-42)/2)) : 103
                                    padding: 3
                                    enabled: root.canPlace(root.selectedCell) && root.shownGold>=root.cost(modelData)
                                    Accessible.name: root.towerName(modelData)+" · "+root.targets(modelData)+" · "+root.cost(modelData)
                                    onClicked: root.build(modelData)
                                    contentItem: GridLayout {
                                        columns:menu.rail ? 2 : 1
                                        columnSpacing:1; rowSpacing:0
                                        TowerPortrait {
                                            kind: option.modelData
                                            Layout.fillHeight:true; Layout.fillWidth:true
                                            Layout.maximumWidth:menu.rail ? 40 : 76
                                            Layout.minimumWidth:menu.rail ? 28 : 0
                                            Layout.rowSpan:menu.rail ? 3 : 1
                                            Layout.alignment:Qt.AlignHCenter
                                        }
                                        Label {
                                            Layout.fillWidth:true; Layout.minimumWidth:0
                                            text: (menu.rail ? "" : root.elements[root.kinds.indexOf(option.modelData)]+" ")+root.towerName(option.modelData)
                                            color: root.tints[root.kinds.indexOf(option.modelData)]; font.pixelSize: Theme.fontSize(12)
                                            horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
                                        }
                                        Row {
                                            Layout.alignment: Qt.AlignHCenter
                                            Repeater {
                                                model: root.targetKinds(option.modelData)
                                                ArcadeFigure {
                                                    required property int modelData
                                                    width: menu.rail ? 16 : 21; height: menu.rail ? 14 : 18
                                                    kind: modelData
                                                    styleName:"forest"
                                                }
                                            }
                                        }
                                        Row {
                                            Layout.alignment: Qt.AlignHCenter; spacing: 2
                                            ArcadeToken.Coin { implicitWidth: 13; anchors.verticalCenter: parent.verticalCenter }
                                            Label {
                                                text: root.cost(option.modelData)
                                                color: option.enabled ? "#ffda79" : "#ffada1"; font.bold: true; font.pixelSize: Theme.fontSize(12)
                                            }
                                        }
                                    }
                                    background: ArcadeKey { control: option; surface: "#243e40"; ink: "#ffde93" }
                                }
                            }
                        }
                        RowLayout {
                            visible:!!menu.tower.id
                            Layout.fillWidth:true;spacing:4
                            Rectangle {
                                width:8;height:8;radius:4
                                color:Info.color((menu.tower.owner||0)%root.teams)
                                border.color:menu.tower.owner===root.seat?"#fff4b7":"#182330"
                                border.width:1.5
                            }
                            Label {
                                objectName:"forestTowerOwner"
                                Layout.fillWidth:true
                                text:root.game.players?.[menu.tower.owner]?.name||""
                                color:menu.tower.owner===root.seat?"#fff0ae":"#d3e2d3"
                                font.bold:true;font.pixelSize:Theme.fontSize(11);elide:Text.ElideRight
                            }
                        }
                        GridLayout {
                            id:towerStats
                            objectName:"forestTowerStats"
                            visible:!!menu.tower.id
                            Layout.fillWidth:true;columns:2;rowSpacing:1;columnSpacing:4
                            readonly property var rules:root.rules
                            readonly property var cards:root.perks(menu.tower)
                            readonly property string kind:menu.tower.kind||""
                            readonly property int level:menu.tower.level||1
                            readonly property int training:(level-1)*rules.damagePerLevel
                            readonly property int baseDamage:(rules.damage[kind]||0)+training
                            readonly property int siege:(rules.siege[kind]||0)+training
                            readonly property int power:cards[0]||0
                            readonly property bool charged:root.fighting && !!kind &&
                                root.defenseState.charged?.[menu.tower.owner%root.teams]===root.kinds.indexOf(kind)
                            readonly property bool rallied:power>0 && cards[5]>0 && menu.tower.hp*2<=menu.tower.maxHp
                            readonly property int baseRange:Math.min(root.side*rules.maxRangePerCell,(rules.range?.[kind]||0)+(level-1)*(rules.rangePerLevel||0))
                            readonly property int rangeGain:Math.max(0,(menu.tower.range||0)-baseRange)
                            readonly property int haste:(cards[1]||0)*(rules.hastePercent||0)
                            // Recovery carries into the next shot. Display the average
                            // firing interval with haste, capped at one shot per tick.
                            readonly property real interval:Math.max(1,((rules.interval[kind]||1)-(level-1))/(1+haste/100))/10
                            function value(base,bonus) {return String(base)+(bonus ? " +"+bonus : "")}
                            Repeater {
                                model:[
                                    ["",towerStats.value(towerStats.baseDamage,towerStats.power)+
                                        (towerStats.charged ? " ϟ+"+towerStats.rules.charge : "")+
                                        (towerStats.rallied ? " ♥+"+towerStats.rules.rally : ""),
                                        root.bonusNames[0]+" · "+root.targets(towerStats.kind)],
                                    ["♜",towerStats.value(towerStats.siege,towerStats.power),
                                        root.bonusNames[0]+" · "+qsTranslate("FrontierBoard","Tower")],
                                    ["◎",towerStats.value((towerStats.baseRange/10).toFixed(1),towerStats.rangeGain ? (towerStats.rangeGain/10).toFixed(1):0),root.bonusNames[2]],
                                    ["ϟ",towerStats.interval.toFixed(towerStats.haste ? 2 : 1)+"s"+(towerStats.haste ? " +"+towerStats.haste+"%":""),root.bonusNames[1]]
                                ]
                                Label {
                                    id:stat
                                    required property int index
                                    required property var modelData
                                    objectName:"forestStat_"+[0,4,1,2][index]
                                    Layout.fillWidth:true;Layout.preferredWidth:1
                                    leftPadding:index===0 ? targetIcons.width+2 : 0
                                    text:(modelData[0] ? modelData[0]+" " : "")+modelData[1]
                                    color:"#f2e7c7";font.pixelSize:Theme.fontSize(12);font.bold:true
                                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;elide:Text.ElideRight
                                    Accessible.name:modelData[2]+" "+modelData[1]
                                    Row {
                                        id:targetIcons
                                        anchors.verticalCenter:parent.verticalCenter
                                        Repeater {
                                            model:stat.index===0 ? root.targetKinds(towerStats.kind) : []
                                            ArcadeFigure {
                                                required property int modelData
                                                width:17; height:16; kind:modelData; styleName:"forest"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Flow {
                            visible: !!menu.tower.id && root.perks(menu.tower).some(n=>n>0)
                            Layout.fillWidth:true;spacing:5
                            Repeater {
                                model: root.perks(menu.tower)
                                Label {
                                    required property int index
                                    required property int modelData
                                    objectName:"forestTowerBonus_"+index
                                    visible: modelData>0
                                    text: root.bonusIcons[index]+" ×"+modelData; color: "#ffdf89"; font.bold: true
                                    font.pixelSize:Theme.fontSize(10)
                                    Accessible.name: root.bonusNames[index]+" ×"+modelData
                                }
                            }
                        }
                        RowLayout {
                            visible:!!menu.tower.id && menu.tower.owner===root.seat
                            Layout.fillWidth:true;spacing:4
                            Button {
                                id: upgrade
                                objectName: "forestUpgrade"
                                Layout.fillWidth: true;Layout.preferredWidth:1;implicitHeight: menu.rowHeight
                                readonly property int price: root.defenseState.upgrades?.[menu.tower.level-1] || 0
                                enabled: root.canAct && price>0 && root.shownGold >= price
                                text: price ? (menu.tower.level===3 ? "★ " : "")+qsTr("Upgrade · %1").arg(price) : "★ "+menu.tower.level+"  "+root.elements[root.kinds.indexOf(menu.tower.kind)]
                                onClicked: root.send({op: "upgrade", id: menu.tower.id})
                                contentItem: Label { text: upgrade.text; color: upgrade.enabled ? "#fff0bc" : "#91a096"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter;fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;elide:Text.ElideRight }
                                background: ArcadeKey { control: upgrade; surface: "#29483e"; ink: "#ffe599" }
                            }
                            Button {
                                id: sell
                                objectName: "forestSell"
                                Layout.fillWidth: true;Layout.preferredWidth:1;implicitHeight: menu.rowHeight
                                enabled: root.canAct
                                text: qsTr("Sell")+"  +"+(root.rules.refund[menu.tower.kind]?.[menu.tower.level-1] || 0)
                                onClicked: { if(root.send({op: "sell", id: menu.tower.id}))root.selectedCell=-1 }
                                contentItem: Label { text: sell.text; color: "#ffbcac"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter;fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;elide:Text.ElideRight }
                                background: ArcadeKey { control: sell; surface: "#422f31"; ink: "#ffac95" }
                            }
                        }
                    }
                }
            }
        }
        Rectangle {
            id:draft
            visible: root.building && root.offer.length===4 && root.lives[root.team]>0
            Layout.fillWidth: !root.lowLandscape
            Layout.fillHeight: root.lowLandscape
            Layout.preferredWidth: root.lowLandscape ? Math.min(210,root.width*.46) : root.width
            implicitHeight: root.height<340 ? 54 : 74
            color: "#15282d"
            GridLayout {
                visible: !menu.usesDraft
                anchors.centerIn: parent
                height: root.lowLandscape ? Math.min(150,parent.height-8) : parent.height-8
                width: Math.min(484,parent.width-8)
                columns: root.lowLandscape ? 1 : 2
                rowSpacing: 5; columnSpacing: 6
                Repeater {
                    model: root.offer.length===4 ? 2 : 0
                    Button {
                        id: bonusCard
                        required property int index
                        objectName: "forestCard_"+index
                        readonly property int card: root.offer[1+index] ?? 0
                        readonly property int bonus: card%6
                        readonly property int kind: Math.floor(card/6)
                        readonly property color ink: root.tints[kind]
                        readonly property int count: root.boosts[root.team]?.[card] || 0
                        readonly property bool risky: card===root.defenseState.risk
                        readonly property string trade: risky ? "  ★+"+root.rules.charge+" ♥−4" : ""
                        readonly property string title: root.bonusNames[bonus]+" "+root.bonusValues[bonus]+trade
                        readonly property bool tall: height>=62
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        padding: 5
                        enabled: root.canAct && root.offer[0]===root.seat && !root.ready[root.seat] && root.offer[3]<0
                        checked: root.offer[3]===card
                        Accessible.name: root.towerName(root.kinds[kind])+" · "+title+" · ×"+(count+1)
                        Accessible.description: qsTranslate("GamePane","%1's turn").arg(root.game.players[root.offer[0]]?.name || "")+" · "+qsTr("Start wave")
                        onClicked: if (!checked) root.send({op:"card",wave:root.defenseState.wave+1,card:card})
                        background: CardFrame {
                            marked: bonusCard.checked; lit: bonusCard.hovered || bonusCard.visualFocus; down: bonusCard.down
                            ink: Qt.darker(bonusCard.ink,2.7); rim: bonusCard.ink
                        }
                        contentItem: RowLayout {
                            spacing: 3
                            TowerPortrait {
                                kind: root.kinds[bonusCard.kind]
                                Layout.preferredWidth: Math.min(46,bonusCard.width*.28)
                                Layout.fillHeight: true
                            }
                            Item {
                                Layout.fillWidth:true; Layout.fillHeight:true
                                Label {
                                    id: school
                                    visible: bonusCard.tall
                                    text: root.towerName(root.kinds[bonusCard.kind])
                                    width:Math.max(0,parent.width-startIcon.width-4)
                                    height:visible ? Math.floor(parent.height*.28) : 0
                                    color: bonusCard.ink; font.pixelSize: Math.min(13,Theme.fontSize(11)); font.bold: true
                                    verticalAlignment:Text.AlignVCenter; fontSizeMode:Text.Fit; minimumPixelSize:9
                                }
                                Label {
                                    anchors.top:school.bottom; anchors.bottom:gain.top
                                    width:Math.max(0,parent.width-(bonusCard.tall ? 0 : startIcon.width+4))
                                    text: root.bonusNames[bonusCard.bonus]; color: "#fff8e4"
                                    verticalAlignment:Text.AlignVCenter; fontSizeMode:Text.Fit
                                    font.bold: true; font.pixelSize: Theme.fontSize(13); minimumPixelSize: 9
                                    elide: Text.ElideRight
                                }
                                Label {
                                    id:gain
                                    anchors.bottom:parent.bottom; width:parent.width
                                    height:Math.floor(parent.height*(bonusCard.tall ? .31 : .45))
                                    text: root.bonusIcons[bonusCard.bonus]+" "+root.bonusValues[bonusCard.bonus]+
                                          (bonusCard.count ? "  ×"+(bonusCard.count+1) : "")+bonusCard.trade
                                    font.bold: true; font.pixelSize: Math.min(14,Theme.fontSize(12)); color: "#ffe39b"
                                    verticalAlignment:Text.AlignVCenter; fontSizeMode:Text.Fit; minimumPixelSize:9
                                }
                            }
                        }
                        Glyph {
                            id:startIcon
                            anchors.right:parent.right;anchors.top:parent.top
                            width:16; height:16; anchors.rightMargin:6;anchors.topMargin:3
                            visible:bonusCard.checked || bonusCard.enabled
                            symbol:bonusCard.checked ? "check" : "play"
                            color:bonusCard.checked ? "#ffe39b" : "#b9f4ab"
                            Accessible.ignored:true
                        }
                    }
                }
            }
        }
    }
}
