pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property alias camera: viewport

    readonly property var defenseState: d
    readonly property var towers: defenseState.towers || []
    property var roads: []
    readonly property var lives: defenseState.lives || []
    readonly property var gold: defenseState.gold || []
    readonly property var ready: defenseState.ready || []
    readonly property int teams: Math.max(1, defenseState.teams || 1)
    readonly property int team: Math.max(0, seat) % teams
    readonly property bool building: defenseState.phase === "build"
    readonly property bool fighting: defenseState.phase === "fight"
    readonly property var builders: building ? (game.players||[]).map((p,i)=>i).filter(i=>{
        const player=game.players[i]
        return !player.computer && lives[player.team]>0
    }) : []
    readonly property int confirmations: builders.filter(i=>ready[i]).length
    readonly property bool canAct: (building || fighting) && (lives[team] || 0) > 0 && (!building || !ready[seat])
    readonly property int cooldown: (defenseState.skill || [])[seat] || 0
    readonly property var kinds: ["frost", "fire", "bolt", "wind"]
    readonly property var offer: defenseState.offers?.[team] || []
    readonly property var boosts: defenseState.boosts || []
    readonly property int built: towers.filter(t=>t.owner%teams===team).length
    readonly property var tints: ["#92e8ff","#ffac72","#d8afff","#80ecc5"]
    readonly property var bonusIcons: ["✦","ϟ","◎","✷","☠","♥"]
    readonly property var bonusValues: ["+1","+15%","+½","+0.2s","+1/s","+2"]
    readonly property var bonusNames: [qsTranslate("ArcadePane","Damage"),qsTr("Speed"),qsTr("Range"),qsTr("Stun"),qsTr("Poison"),qsTr("Health")]
    property real lastWarning: 0
    function perks(t) {
        if (!t?.kind) return []
        const start = kinds.indexOf(t.kind)*6
        return (boosts[t.owner%teams] || []).slice(start,start+6)
    }
    property int selectedCell: -1
    property int cursorCell: -1
    property string routeKey: ""
    property int effectTick: -1
    property int seenEvents: 0
    property var effects: []
    readonly property int flightTime: 185
    readonly property int hitDuration: 1050
    property var impacts: []
    readonly property bool effectRunning: defenseState.phase==="finished" && impacts.length>0
    property real effectTime: 0
    property bool modelsReady: false

    ListModel { id: towerModel }
    ListModel { id: mobModel }
    function syncModel(model, values) {
        for (let i = model.count - 1; i >= 0; --i)
            if (!values.some(v => v.id === model.get(i).unitId)) model.remove(i)
        for (const value of values) {
            const row = Object.assign({}, value, {unitId: value.id})
            delete row.id
            if (model===mobModel) row.fx = value.fx || 0
            if (row.kind !== undefined && row.owner !== undefined) { row.towerKind = row.kind; delete row.kind }
            let index = -1
            for (let i = 0; i < model.count; ++i) if (model.get(i).unitId === value.id) { index = i; break }
            if (index < 0) model.append(row)
            else for (const key of Object.keys(row))
                if (model.get(index)[key] !== row[key]) model.setProperty(index, key, row[key])
        }
    }
    function pose(m) { return {id:m.id, cell:m.cell, next:m.next, part:m.part, type:m.type} }
    function updateBoard() {
        if (!modelsReady) return
        syncModel(towerModel, defenseState.towers || [])
        const mobs = defenseState.mobs || []
        // The host fixes the map at launch. Combat updates never repaint the roads.
        if (defenseState.paths?.length && routeKey !== game.id) {
            routeKey = game.id
            const occupied = new Array(defenseState.width*defenseState.width).fill(false)
            for (const path of defenseState.paths) for (const cell of path) occupied[cell]=true
            roads = occupied
            terrain.routes = defenseState.paths
        }
        // A skill can append to the current tick. Never play its earlier hits twice.
        const events = defenseState.events || []
        const incoming = events.slice(effectTick === defenseState.tick ? seenEvents : 0)
        effectTick = defenseState.tick ?? -1
        seenEvents = events.length
        const now = Date.now()
        // Follow a running target through the short flight, then leave the burst where it landed.
        for (const e of effects) {
            if (!e.target || e.fallen || now-e.born>e.arrival) continue
            const target = mobs.find(m=>m.id===e.target.id)
            if (target) e.target = pose(target)
        }
        if (incoming.length && visible) {
            effectTime = now
            // Combat resolves before movement. Match the old cell to the unit, then aim at
            // its new position. A lethal hit keeps the last pose only until impact.
            const batch = incoming.map(e=>{
                // Chain and splash hits start on roads in the same tick as the primary hit.
                const secondary = (e.kind===1 || e.kind===2) && roads[e.from]
                const delay = secondary ? 135 : 0
                return {from:e.from, to:e.to, kind:e.kind, team:e.team, damage:e.damage ?? 1, born:now,
                        cast:(e.kind<=2 || e.kind===7) && !secondary, delay:delay,
                        arrival:delay+(e.from===e.to ? 0 : secondary ? 105 : flightTime)}
            })
            for (let i=0; i<mobModel.count; ++i) {
                const previous = mobModel.get(i)
                const hit = batch.find(e=>e.to===previous.cell && !e.target && (e.kind<=2 || e.kind===7)
                    && (e.kind!==7 || previous.type===3) && (e.kind!==1 || previous.type!==3))
                if (!hit) continue
                const current = mobs.find(m=>m.id===previous.unitId)
                hit.target = pose(current || previous)
                hit.fallen = !current
            }
            for (const e of batch) {
                if (!e.cast) continue
                const tower = towerAt(e.from)
                e.owner = tower.owner
                e.strength = Math.min(1, perks(tower).reduce((a,b)=>a+b,0)/5)
            }
            effects = effects.concat(batch).slice(-72)
            // Damage labels outlive the sparks, even in a full volley.
            const hits = batch.filter(e=>e.kind===3)
            if (hits.length) {
                impacts = impacts.concat(hits).slice(-24)
                if (hits.some(e=>e.team===team) && now-lastWarning>1000) {
                    lastWarning = now
                    cue("game-mist")
                }
            } else if (batch.some(e=>e.kind===6)) cue("game-freeze")
            else if (batch.some(e=>e.kind===4)) cue("game-spark")
            else {
                // Prefer a local tower when several fire at once.
                const shot = batch.find(e=>e.cast && e.owner===seat)
                if (shot) cue("game-"+kinds[shot.kind===7 ? 3 : shot.kind], true)
            }
        }
        syncModel(mobModel, mobs)
        if (selectedCell >= 0 && defenseState.phase === "finished") selectedCell = -1
    }
    Component.onCompleted: { modelsReady = true; updateBoard() }
    onDefenseStateChanged: updateBoard()
    onVisibleChanged: if (!visible) { effects = []; impacts = []; selectedCell = -1 }
    Timer {
        interval: Theme.reducedMotion ? 150 : 32
        running: root.visible && (root.effects.length > 0 || root.impacts.length > 0)
        repeat: true
        onTriggered: {
            const now = Date.now()
            root.effectTime = now
            if (root.effects.length && now-root.effects[0].born>=620)
                root.effects = root.effects.filter(e => now-e.born<620)
            if (root.impacts.length && now-root.impacts[0].born>=root.hitDuration)
                root.impacts = root.impacts.filter(e => now-e.born<root.hitDuration)
        }
    }
    readonly property int side: Math.max(1, defenseState.width || 1)
    // Put the two opposing gates at the ends of the long axis in portrait.
    readonly property bool rotate: teams <= 2 && viewport.height > viewport.width
    function gateAngle(index) { return (teams<=2 ? 180 : 90)*index - (rotate ? 90 : 0) }
    function cellX(cell) { return rotate ? Math.floor(cell / side) : cell % side }
    function cellY(cell) { return rotate ? side - 1 - cell % side : Math.floor(cell / side) }
    function cellAt(x,y) { return rotate ? x * side + side - 1 - y : y * side + x }
    function mobX(m) { return cellX(m.cell)+(cellX(m.next)-cellX(m.cell))*m.part/10 }
    function mobY(m) { return cellY(m.cell)+(cellY(m.next)-cellY(m.cell))*m.part/10 }
    function mobArt(type) { return Info.art([8,9,10,11,13][type]) }
    function towerAt(cell) { return towers.find(t => t.cell === cell) || ({}) }
    function towerArt(kind) { return kind === "fire" ? 5 : kind === "bolt" ? 6 : 4 }
    function targets(kind) { return kind === "wind" ? qsTr("Air") : kind === "fire" ? qsTr("Ground") : qsTr("Air and ground") }
    function towerName(kind) { return kind === "wind" ? qsTr("Wind") : kind === "fire" ? qsTr("Fire") : kind === "bolt" ? qsTr("Lightning") : qsTr("Frost") }
    function cost(kind) { return kind === "fire" ? 14 : kind === "bolt" ? 16 : 12 }
    function send(input) {
        if (!canAct) return
        play(input)
        if (input.op !== "ice") cue(input.op==="card" ? "game-fold" : "game-tower")
    }
    function selectCell(cell) {
        if (cell < 0 || cell >= roads.length || roads[cell]) { selectedCell = -1; return }
        selectedCell = selectedCell === cell ? -1 : cell
    }
    function build(kind) {
        if (selectedCell < 0 || !canAct || (gold[seat] || 0) < cost(kind)) return
        send({op: "build", cell: selectedCell, kind: kind})
        selectedCell = -1
    }

    // Use the frost spire as the base for a winged wind tower at every zoom level.
    component Spire: Image {
        id: spire
        required property string kind
        source: Info.art(root.towerArt(kind))
        fillMode: Image.PreserveAspectFit
        sourceSize.width: 100
        Repeater {
            model: spire.kind === "wind" ? 2 : 0
            Item {
                id: wing
                required property int index
                width: spire.paintedWidth*.49; height: width
                x: spire.width/2+(index ? 0 : -width)
                y: (spire.height-spire.paintedHeight)/2
                transform: Scale { origin.x: wing.width/2; xScale: wing.index ? 1 : -1 }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        width: wing.width*(1-.18*index); height: wing.height*.26
                        x: 0; y: wing.height*(.39+index*.17)
                        transformOrigin: Item.Left
                        rotation: -25+index*6
                        color: index ? "#84ffd7" : "#f2fff8"
                        border.color: "#236e62"; radius: height/2
                    }
                }
            }
        }
    }

    Rectangle { anchors.fill: parent; color: "#10272a"; radius: Theme.panelRadius }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            id: hud
            Layout.fillWidth: true
            Layout.preferredHeight: 43
            color: "#182b30"
            border.color: "#466665"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8; anchors.rightMargin: 8
                spacing: root.width < 550 ? 5 : 10
                ColumnLayout {
                    spacing: 0
                    Label {
                        text: qsTr("Wave %1").arg((root.defenseState.wave || 0) + (root.building ? 1 : 0))
                        color: "#fff1bd"; font.bold: true; font.pixelSize: Theme.fontSize(14)
                    }
                    Label {
                        text: root.defenseState.storm ? qsTr("Storm") : root.building ? qsTr("Build phase")
                            : String(root.defenseState.remaining || 0) + " / " + String(root.defenseState.total || 0)
                        color: root.defenseState.storm ? "#9ce5ff" : "#c2d4cb"
                        font.pixelSize: Theme.fontSize(10)
                        Accessible.name: root.building || root.defenseState.storm ? text :
                                         qsTranslate("GamePane","Remaining") + " " + String(root.defenseState.remaining || 0)
                    }
                }
                Repeater {
                    model: [
                        {mark: "●", value: root.gold[root.seat] ?? 0, tint: "#ffd86c"},
                        {mark: "★", value: (root.defenseState.scores || [])[root.seat] ?? 0, tint: "#c5e8b3"}
                    ]
                    Row {
                        required property var modelData
                        spacing: 3
                        Accessible.name: modelData.mark === "●" ? qsTr("Crystal %1 · Gold %2 · Score %3").arg(root.lives[root.team] ?? 0).arg(modelData.value).arg((root.defenseState.scores || [])[root.seat] ?? 0) : String(modelData.value)
                        Label { text: parent.modelData.mark; color: parent.modelData.tint; font.pixelSize: Theme.fontSize(15) }
                        Label { text: String(parent.modelData.value); color: "#fff8e4"; font.bold: true; font.pixelSize: Theme.fontSize(14) }
                    }
                }
                Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
                Row {
                    objectName: "forestAirPreview"
                    visible: root.building && root.defenseState.air > 0
                    spacing: 2
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("Air")+" "+(root.defenseState.air || 0)
                    Image { width: 25; height: 24; source: Info.art(11); sourceSize.width: 56; fillMode: Image.PreserveAspectFit }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "×"+(root.defenseState.air || 0); color: "#ebc7ff"; font.bold: true; font.pixelSize: Theme.fontSize(12) }
                }
                Button {
                    id: ice
                    objectName: "forestIce"
                    visible: !root.building
                    implicitWidth: root.cooldown ? 60 : 42
                    implicitHeight: 32
                    enabled: root.canAct && root.fighting && root.cooldown === 0
                    text: root.cooldown > 0 ? "❄ " + Math.ceil(root.cooldown / 10) + "s" : "❄"
                    Accessible.name: qsTr("Ice storm")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Ice storm")
                    onClicked: root.send({op: "ice"})
                    contentItem: Label { text: ice.text; color: ice.enabled ? "#d6f8ff" : "#9cbabf"; font.bold: true; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    background: Rectangle { radius: 8; color: ice.enabled ? "#275b71" : "#243a40"; border.color: "#5592a5" }
                }
                Button {
                    id: readyButton
                    objectName: "forestReady"
                    visible: root.building
                    readonly property bool shared: root.builders.length>1
                    readonly property string progress: shared ? " "+root.confirmations+"/"+root.builders.length : ""
                    implicitWidth: shared ? (root.width < 450 ? 92 : 142) : (root.width < 450 ? 48 : 120)
                    implicitHeight: 32
                    enabled: root.canAct
                    Accessible.name: (shared || root.ready[root.seat] ? qsTr("Ready") : qsTr("Start wave")) + progress
                    text: shared ? (root.ready[root.seat] ? "✓" + progress : Accessible.name) :
                          (root.ready[root.seat] ? "✓" : "▶") + (root.width < 450 ? "" : " "+Accessible.name)
                    Accessible.description: shared ? root.builders.filter(i=>!root.ready[i]).map(i=>root.game.players[i].name).join(", ") : ""
                    HoverHandler { id: readyHover }
                    TextToolTip {
                        parent: readyButton
                        text: readyButton.Accessible.description || readyButton.Accessible.name
                        visible: readyButton.visible && (readyHover.hovered || readyButton.visualFocus)
                    }
                    onClicked: root.send({op: "ready"})
                    contentItem: Label { text: readyButton.text; color: "#fff5d5"; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9; font.bold: true; font.pixelSize: Theme.fontSize(root.width < 450 ? 17 : 13); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
                    background: Rectangle { radius: 8; color: readyButton.enabled ? "#487641" : "#35483a"; border.color: "#82a965" }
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
            Layout.fillWidth: true
            Layout.maximumWidth: root.teams*240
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
                    readonly property bool alive: root.lives[index] > 0
                    readonly property var hit: root.impacts.find(e=>e.team===index)
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    implicitHeight: 34
                    color: hit ? "#652d3d" : "#182b30"
                    opacity: alive || hit ? 1 : .55
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 3
                        spacing: 3
                        Text {
                            text: root.teams===1 ? "↔" : "➜"; color: side.tint; font.bold: true; font.pixelSize: 13
                            rotation: root.gateAngle(side.index)
                        }
                        Row {
                            spacing: -5
                            Repeater {
                                model: Math.max(0,side.count)
                                ArcadeAvatar {
                                    required property int index
                                    pane: root.pane; seat: side.index+index*root.teams
                                    confirmed: root.builders.length>1 && root.builders.includes(seat) && !!root.ready[seat]
                                    width: Math.max(14,Math.min(25,(side.width-57)/Math.max(1,side.count)+4))
                                    height: width
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: side.alive ? "♥ "+root.lives[side.index] : "×"
                                color: side.hit ? "#ffb2a1" : side.tint
                                font.bold: true; font.pixelSize: 11
                            }
                            CrystalHealth {
                                objectName: "crystalHealth_"+side.index
                                Layout.fillWidth: true; Layout.minimumWidth: 16; Layout.preferredWidth: 1
                                value: root.lives[side.index] ?? 0
                                Accessible.name: Info.teamName(root.game.id || "",side.index)+" · "+qsTranslate("CrystalHealth","Crystal")
                            }
                        }
                    }
                }
            }
        }
        Item {
            id: mapFrame
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.minimumWidth: 0; Layout.minimumHeight: 0
            clip: true
            ArcadeViewport {
                id: viewport
                gameId: "forest"
                anchors.fill: parent
                mapWidth: Math.min(width,height)
                mapHeight: mapWidth
                startClose: true
                detailZoom: Math.max(1.4,36*root.side/Math.max(1,mapWidth))
                onMovementStarted: { root.selectedCell = -1; root.cursorCell = -1 }
                onZoomChanged: root.selectedCell = -1
                ArcadeLandscape { parent: viewport; z: -1; scene: "forest"; match: root.game.id || "" }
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
                        gradient: Gradient {
                            orientation: board.x>0 ? Gradient.Horizontal : Gradient.Vertical
                            GradientStop { position: 0; color: margin.index ? "#6710212a" : "#b4081825" }
                            GradientStop { position: 1; color: margin.index ? "#b4081825" : "#6710212a" }
                        }
                    }
                }
            }
            Item {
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
                Keys.onPressed: event => {
                    const cell = root.cursorCell < 0 ? Math.floor(root.roads.length / 2) : root.cursorCell
                    let x = root.cellX(cell), y = root.cellY(cell)
                    if (event.key === Qt.Key_Left && x > 0) --x
                    else if (event.key === Qt.Key_Right && x < root.side-1) ++x
                    else if (event.key === Qt.Key_Up && y > 0) --y
                    else if (event.key === Qt.Key_Down && y < root.side-1) ++y
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Space) {
                        root.selectCell(cell); event.accepted = true; return
                    } else if (event.key === Qt.Key_Escape) {
                        root.selectedCell = -1; root.cursorCell = -1; event.accepted = true; return
                    } else return
                    root.selectedCell = -1
                    root.cursorCell = root.cellAt(x,y)
                    const px = x*board.tile-viewport.contentX, py = y*board.tile-viewport.contentY
                    if (px<0 || px+board.tile>viewport.width || py<0 || py+board.tile>viewport.height)
                        viewport.centerAt(Qt.point((x+.5)/root.side,(y+.5)/root.side))
                    event.accepted = true
                }
                Canvas {
                    id: terrain
                    anchors.fill: parent
                    property var routes: []
                    readonly property bool rotated: root.rotate
                    onRotatedChanged: requestPaint()
                    onRoutesChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d"), t = board.tile
                        if (t <= 0) return
                        ctx.reset()
                        if (rotated) ctx.transform(0,-1,1,0,0,height)
                        ctx.lineCap = "round"; ctx.lineJoin = "round"
                        for (let layer = 0; layer < 4; ++layer) {
                            ctx.strokeStyle = ["#493328", "#98603b", "#d9a163", "#edbc79"][layer]
                            ctx.lineWidth = t * [.99, .90, .78, .54][layer]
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
                                    // Round the whole corner inside the road. Short switchbacks
                                    // share a single tile, so neither curve may use more than half.
                                    const before = i>1 && cells[i-1]-cells[i-2]===incoming ? .96 : .48
                                    const after = i+2<cells.length && cells[i+2]-cells[i+1]===outgoing ? .96 : .48
                                    ctx.lineTo(bx+(ax-bx)*before,by+(ay-by)*before)
                                    ctx.quadraticCurveTo(bx,by,bx+(cx-bx)*after,by+(cy-by)*after)
                                }
                                const last = cells[cells.length - 1]
                                ctx.lineTo((last % root.side + .5) * t, (Math.floor(last / root.side) + .5) * t)
                                ctx.stroke()
                            }
                        }
                        // Small clumps of grass break up the road edge without marking build slots.
                        for (let cell=0;cell<root.roads.length;++cell) {
                            if (root.roads[cell] || (cell*31)%13>4) continue
                            const x=(cell%root.side+.23+(cell*17%51)/100)*t
                            const y=(Math.floor(cell/root.side)+.27+(cell*23%49)/100)*t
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
                        // Scatter grit along the trail only once per road cell, including shared sections.
                        for (let cell=0;cell<root.roads.length;++cell) {
                            if (!root.roads[cell]) continue
                            const x = (cell%root.side+.5)*t, y = (Math.floor(cell/root.side)+.5)*t
                            ctx.fillStyle="#fff0b0"
                            ctx.beginPath(); ctx.arc(x,y,t*.048,0,Math.PI*2); ctx.fill()
                            for (let i=0;i<6;++i) {
                                const a=cell*2.39+i*2.62, r=t*(.09+((cell*7+i*19)%28)/100)
                                const w=t*(.028+((cell+i*3)%4)*.009)
                                ctx.fillStyle = i%2 ? "#86502e60" : "#ffefa799"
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
                Canvas {
                    objectName: "forestStar"
                    x: (parent.width-width)/2; y: (parent.height-height)/2
                    width: Math.max(30,board.tile*2.35); height: width
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx=getContext("2d")
                        ctx.reset()
                        Scenery.forestStar(ctx,width/2,height/2,width*.30)
                    }
                }
                Repeater {
                    model: towerModel
                    Item {
                        id: tower
                        objectName: "forestTower_"+cell
                        required property int unitId
                        required property int cell
                        required property int owner
                        required property string towerKind
                        required property int level
                        required property int hp
                        required property int maxHp
                        required property int range
                        width: board.tile*1.35; height: width
                        x: Math.max(0,Math.min(board.width-width,(root.cellX(cell)+.5)*board.tile-width/2))
                        y: Math.max(0,Math.min(board.height-height,(root.cellY(cell)+.5)*board.tile-height*.60))
                        z: 3
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: parent.width*.87; height: parent.height*.35; radius: height/2
                            color: Info.color(tower.owner % root.teams)
                            border.color: Info.playerColor(tower.owner); border.width: Math.max(2,height*.24)
                        }
                        Rectangle {
                            visible: root.selectedCell===tower.cell
                            x: width*-.5+tower.width/2; y: height*-.5+tower.height*.6
                            width: board.tile*tower.range/5; height: width; radius: width/2
                            color: "#18e5ffbd"; border.color: "#c5ffdda0"; border.width: 1.5
                        }
                        Spire { anchors.fill: parent; kind: tower.towerKind }
                        Label {
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            visible: board.tile>=18
                            text: "★"+tower.level; color: "#ffe38a"; style: Text.Outline; styleColor: "#32241c"
                            font.bold: true; font.pixelSize: Math.max(8, board.tile*.30)
                        }
                        Rectangle {
                            anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width*.72; height: Math.max(3,board.tile*.105); radius: 2; color: "#391d28"
                            Rectangle {
                                width: parent.width*tower.hp/tower.maxHp; height: parent.height; radius: 2
                                color: tower.hp < 5 ? "#ff937d" : "#8df6bd"
                            }
                        }
                    }
                }
                Repeater {
                    model: mobModel
                    Item {
                        id: mob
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
                        readonly property bool flying: type===3
                        width: board.tile*(type === 4 ? 1.48 : .95); height: width
                        x: (root.mobX(mob)+.5)*board.tile-width/2; y: (root.mobY(mob)+.5)*board.tile-height/2
                        z: 4
                        Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 100; easing.type: Easing.Linear } }
                        Behavior on y { enabled: !Theme.reducedMotion; NumberAnimation { duration: 100; easing.type: Easing.Linear } }
                        Rectangle {
                            // The halo follows the threatened team as a survivor changes lanes.
                            anchors.horizontalCenter: parent.horizontalCenter; y: mob.height*.65
                            width: parent.width*.93; height: width*.4; radius: height/2; color: "#79182735"
                            border.color: Info.color(Math.floor(mob.path/2)); border.width: Math.max(1,board.tile*.065)
                        }
                        Label {
                            visible: mob.fx!==0
                            z: 2; anchors.bottom: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                            text: (mob.fx&1 ? "☠" : "")+(mob.fx&2 ? "✷" : "")
                            color: mob.fx&1 ? "#b1ff60" : "#ffe170"
                            style: Text.Outline; styleColor: "#142431"; font.pixelSize: Math.max(11,board.tile*.46)
                        }
                        Rectangle {
                            visible: mob.slow > 0 || mob.type === 4
                            anchors.centerIn: parent; width: parent.width*.94; height: width; radius: width/2
                            color: mob.slow ? "#458aeaff" : "#66e15a6a"
                            border.color: mob.slow ? "#adf3ff" : "#ffbc78"; border.width: 1
                        }
                        Image {
                            width: parent.width; height: width
                            y: mob.flying ? -height*.27 : 0
                            source: root.mobArt(mob.type)
                            SequentialAnimation on scale {
                                running: mob.visible && mob.flying && !Theme.reducedMotion
                                loops: Animation.Infinite
                                NumberAnimation { from: 1; to: 1.15; duration: 300 }
                                NumberAnimation { from: 1.15; to: 1; duration: 300 }
                            }
                            fillMode: Image.PreserveAspectFit; sourceSize.width: 80
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: parent.width*.78; height: Math.max(3, board.tile*.085); radius: 2
                            color: "#46272a"; border.color: "#382820"
                            Rectangle { width: Math.max(0, (parent.width-2)*mob.hp/Math.max(1,mob.maxHp)); height: Math.max(1,parent.height-2); x: 1; y: 1; radius: 2; color: mob.slow ? "#79e6ff" : mob.flying ? "#e5a2ff" : "#fb7769" }
                        }
                    }
                }
                Rectangle {
                    visible: cell >= 0
                    readonly property int cell: root.selectedCell>=0 ? root.selectedCell : root.cursorCell
                    x: root.cellX(cell)*board.tile
                    y: root.cellY(cell)*board.tile
                    width: board.tile; height: width; z: 5
                    radius: width*.27
                    color: "#55ffe28b"; border.color: "#ffe995"; border.width: 2
                }
                Repeater {
                    model: Theme.reducedMotion ? [] : root.effects.filter(e=>e.fallen)
                    Image {
                        objectName: "forestLastHit"
                        required property var modelData
                        readonly property var target: modelData.target
                        source: root.mobArt(target.type)
                        fillMode: Image.PreserveAspectFit; sourceSize.width: 80
                        width: board.tile*(target.type===4 ? 1.48 : .95); height: width
                        x: (root.mobX(target)+.5)*board.tile-width/2
                        y: (root.mobY(target)+.5)*board.tile-height*(target.type===3 ? .77 : .5)
                        z: 4
                        opacity: Math.min(1,Math.max(0,1-(root.effectTime-modelData.born-modelData.arrival)/100))
                        visible: opacity>0
                    }
                }
                Canvas {
                    id: projectiles
                    objectName: "forestProjectiles"
                    anchors.fill: parent; z: 6
                    visible: root.effects.length > 0
                    property real frame: root.effectTime
                    onFrameChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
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
                        const c = getContext("2d"), t = board.tile
                        c.reset()
                        if (t <= 0) return
                        c.lineCap = "round"; c.lineJoin = "round"
                        const palette = ["#8cecff","#ff9141","#dc9cff","#ff6f80","#acddff","#f6a17b","#b1f5ff","#78ffd1"]
                        for (const e of root.effects) {
                            const age = Math.max(0, frame-e.born), still = Theme.reducedMotion
                            if (still && e.kind===3) continue
                            const col = palette[e.kind] || "#ffffff"
                            const power = e.strength || 0
                            const ax = (root.cellX(e.from)+.5)*t, ay = (root.cellY(e.from)+(e.cast ? .11 : .5))*t
                            const bx = ((e.target ? root.mobX(e.target) : root.cellX(e.to))+.5)*t
                            const by = ((e.target ? root.mobY(e.target) : root.cellY(e.to))+(e.target?.type===3 ? .24 : .5))*t
                            if (e.kind === 6) {
                                c.globalAlpha = Math.max(0,1-age/620)
                                c.strokeStyle = col; c.lineWidth = Math.max(2,t*.12)
                                c.beginPath(); c.arc(ax,ay,t*(still ? .8 : .6+age/65),0,Math.PI*2); c.stroke()
                                continue
                            }
                            if (!still && age<e.delay) continue
                            const p = still || age>=e.arrival ? 1 : (age-e.delay)/(e.arrival-e.delay)
                            if (p<1) {
                                c.globalAlpha = 1
                                if (e.cast) {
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
                            const q = still ? .45 : Math.min(1,(age-e.arrival)/(620-e.arrival))
                            const r = t*(.32+q*.72)*(1+.40*power)
                            c.globalAlpha = still ? .74 : 1-q*q
                            halo(c,bx,by,r,col)
                            if (power>0) {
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
                            const rays = e.kind===1 ? 10 : e.kind===2 ? 5 : 6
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
                        readonly property real angle: ((root.teams===2 ? team*2 : team) - (root.rotate ? 1 : 0))*Math.PI/2
                        readonly property real progress: Math.max(0, (root.effectTime-modelData.born)/root.hitDuration)
                        readonly property real lift: Theme.reducedMotion ? 0 : 20 * (1-Math.pow(1-Math.min(1,progress),3))
                        readonly property int stack: root.impacts.slice(index+1).filter(e=>e.team===team).length
                        z: 8
                        width: Math.max(24,board.tile*1.5); height: width
                        anchors.centerIn: parent
                        opacity: Theme.reducedMotion ? 1 : Math.min(1,Math.max(0,(1-progress)*4))
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width*(Theme.reducedMotion ? 1 : .9+impact.progress*.75)
                            height: width; radius: width/2
                            color: "#55ff465d"; border.color: "#ffff9e93"; border.width: 2
                            opacity: Theme.reducedMotion ? .6 : Math.max(0,1-impact.progress*1.8)
                        }
                        Rectangle {
                            width: number.implicitWidth+16; height: number.implicitHeight+4; radius: height/2
                            color: "#841d39"; border.color: Info.color(impact.team); border.width: 2
                            readonly property real offset: impact.width*.55+24+impact.lift+impact.stack*(height+2)
                            x: (impact.width-width)/2-Math.cos(impact.angle)*offset
                            y: (impact.height-height)/2-Math.sin(impact.angle)*offset
                            Text {
                                id: number
                                objectName: "crystalHit_"+impact.team
                                anchors.centerIn: parent
                                text: "−"+impact.modelData.damage
                                font.bold: true; font.pixelSize: Theme.fontSize(17)
                                color: "#fff8de"; textFormat: Text.PlainText
                            }
                        }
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
                    parent: mapFrame
                    visible: root.selectedCell >= 0
                    readonly property var tower: root.towerAt(root.selectedCell)
                    readonly property real px: board.x-viewport.contentX+(root.cellX(root.selectedCell)+.5)*board.tile
                    readonly property real py: board.y-viewport.contentY+(root.cellY(root.selectedCell)+.5)*board.tile
                    readonly property int rowHeight: Math.max(28, Math.min(43, Math.floor((mapFrame.height-60)/3)))
                    width: Math.min(menu.tower.id ? 224 : 324, mapFrame.width-8)
                    height: menuContent.implicitHeight+12
                    x: Math.max(4,Math.min(mapFrame.width-width-4,px-width/2))
                    y: Math.max(4,Math.min(mapFrame.height-height-4,
                        py + (py<mapFrame.height/2 ? board.tile*.7 : -height-board.tile*.7)))
                    z: 9
                    radius: 10; color: "#203538"; border.color: "#b3c998"; border.width: 1
                    MouseArea { anchors.fill: parent }
                    ColumnLayout {
                        id: menuContent
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 6; spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: menu.tower.id ? root.towerName(menu.tower.kind) + "  ↑ "+menu.tower.level+"   ♥ "+menu.tower.hp : qsTr("Build tower")
                                Accessible.name: menu.tower.id ? root.towerName(menu.tower.kind) + " · " + qsTr("Level %1 · HP %2").arg(menu.tower.level).arg(menu.tower.hp) : text
                                color: "#fff0bc"; font.bold: true; font.pixelSize: Theme.fontSize(12); elide: Text.ElideRight
                            }
                            ToolButton {
                                id: closeMenu
                                text: "×"; implicitWidth: 34; implicitHeight: 30
                                background: Rectangle { radius: 5; color: closeMenu.hovered ? "#466362" : "transparent" }
                                Accessible.name: qsTranslate("Channels","Close")
                                onClicked: root.selectedCell = -1
                                contentItem: Label { text: "×"; color: "#f7e6bf"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            }
                        }
                        RowLayout {
                            visible: !menu.tower.id
                            Layout.fillWidth: true; spacing: 5
                            Repeater {
                                model: menu.tower.id ? [] : root.kinds
                                Button {
                                    id: option
                                    required property string modelData
                                    objectName: "forestBuild_" + modelData
                                    Layout.fillWidth: true; Layout.preferredWidth: 1
                                    implicitHeight: Math.min(103,menu.rowHeight*2.5)
                                    padding: 3
                                    enabled: root.canAct && root.built<root.defenseState.limit && (root.gold[root.seat] || 0) >= root.cost(modelData)
                                    Accessible.name: root.towerName(modelData)+" · "+root.targets(modelData)+" · "+root.cost(modelData)
                                    ToolTip.visible: hovered || visualFocus
                                    ToolTip.text: Accessible.name
                                    onClicked: root.build(modelData)
                                    contentItem: ColumnLayout {
                                        spacing: 1
                                        Spire {
                                            kind: option.modelData
                                            Layout.fillHeight: true; Layout.minimumHeight: 20; Layout.fillWidth: true
                                            sourceSize.width: 96; fillMode: Image.PreserveAspectFit
                                        }
                                        Label {
                                            Layout.fillWidth: true; text: root.towerName(option.modelData)
                                            color: "#f8f2d9"; font.pixelSize: Theme.fontSize(12)
                                            horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
                                        }
                                        Row {
                                            Layout.alignment: Qt.AlignHCenter
                                            Repeater {
                                                model: option.modelData === "wind" ? [11] : option.modelData === "fire" ? [8] : [8,11]
                                                Image {
                                                    required property int modelData
                                                    width: 21; height: 18; source: Info.art(modelData)
                                                    sourceSize.width: 48; fillMode: Image.PreserveAspectFit
                                                }
                                            }
                                        }
                                        Label {
                                            Layout.alignment: Qt.AlignHCenter; text: "● " + root.cost(option.modelData)
                                            color: option.enabled ? "#ffda79" : "#ffada1"; font.bold: true; font.pixelSize: Theme.fontSize(12)
                                        }
                                    }
                                    background: Rectangle {
                                        radius: 7; color: option.pressed ? "#49614e" : "#304849"
                                        border.color: option.visualFocus || option.hovered ? "#fff0bc" : "#49645c"
                                    }
                                }
                            }
                        }
                        Row {
                            visible: !!menu.tower.id
                            Layout.alignment: Qt.AlignHCenter; spacing: 6
                            Repeater {
                                model: root.perks(menu.tower)
                                Label {
                                    required property int index
                                    required property int modelData
                                    visible: modelData>0
                                    text: root.bonusIcons[index]+modelData; color: "#ffdf89"; font.bold: true
                                    Accessible.name: root.bonusNames[index]+" ×"+modelData
                                }
                            }
                        }
                        Button {
                            id: upgrade
                            objectName: "forestUpgrade"
                            visible: !!menu.tower.id && menu.tower.owner === root.seat
                            Layout.fillWidth: true; implicitHeight: menu.rowHeight
                            readonly property int price: root.defenseState.upgrades?.[menu.tower.level-1] || 0
                            enabled: root.canAct && price>0 && (root.gold[root.seat] || 0) >= price
                            text: price ? qsTr("Upgrade · %1").arg(price) : "★ "+menu.tower.level
                            onClicked: root.send({op: "upgrade", id: menu.tower.id})
                            contentItem: Label { text: upgrade.text; color: upgrade.enabled ? "#fff0bc" : "#91a096"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            background: Rectangle { radius: 5; color: "#34504a" }
                        }
                        Button {
                            id: sell
                            objectName: "forestSell"
                            visible: !!menu.tower.id && menu.tower.owner === root.seat
                            Layout.fillWidth: true; implicitHeight: menu.rowHeight
                            enabled: root.canAct
                            text: qsTr("Sell")
                            onClicked: { root.send({op: "sell", id: menu.tower.id}); root.selectedCell = -1 }
                            contentItem: Label { text: sell.text; color: "#ffbcac"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            background: Rectangle { radius: 5; color: "#493d3a" }
                        }
                    }
                }
            }
        }
        Rectangle {
            visible: root.building && root.offer.length===4 && root.lives[root.team]>0
            Layout.fillWidth: true
            implicitHeight: root.height<340 ? 54 : 74
            color: "#15282d"
            RowLayout {
                anchors.centerIn: parent
                height: parent.height-8; width: Math.min(484,parent.width-8)
                spacing: 6
                Column {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 38; spacing: 1
                    ArcadeAvatar {
                        pane: root.pane; seat: Math.max(0,root.offer[0] ?? 0)
                        width: parent.width-4; height: width; anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Label {
                        visible: root.height>=340
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "♜"+root.built+"/"+root.defenseState.limit
                        color: "#d0e8d4"; font.bold: true; font.pixelSize: 10
                    }
                }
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
                        readonly property string title: root.bonusNames[bonus]+" "+root.bonusValues[bonus]
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        padding: 5
                        enabled: root.canAct && root.offer[0]===root.seat
                        checked: root.offer[3]===card
                        Accessible.name: root.towerName(root.kinds[kind])+" · "+title+" · ×"+(count+1)
                        Accessible.description: qsTranslate("GamePane","%1's turn").arg(root.game.players[root.offer[0]]?.name || "")
                        ToolTip.visible: hovered || visualFocus
                        ToolTip.text: Accessible.name+"\n"+Accessible.description
                        onClicked: if (!checked) root.send({op:"card",wave:root.defenseState.wave+1,card:card})
                        scale: pressed && !Theme.reducedMotion ? .96 : 1
                        Behavior on scale { NumberAnimation { duration: 100 } }
                        background: Rectangle {
                            radius: 9
                            border.width: bonusCard.checked || bonusCard.visualFocus ? 2 : 1
                            border.color: bonusCard.checked || bonusCard.visualFocus ? "#ffe39b" : bonusCard.ink
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.darker(bonusCard.ink,2.4) }
                                GradientStop { position: 1; color: bonusCard.checked ? "#58462d" : bonusCard.hovered ? "#29444b" : "#1d3039" }
                            }
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 3
                                radius: 6; color: "transparent"; border.color: "#35f4f3cd"
                            }
                        }
                        contentItem: RowLayout {
                            spacing: 3
                            Spire {
                                kind: root.kinds[bonusCard.kind]
                                Layout.preferredWidth: Math.min(46,bonusCard.width*.28)
                                Layout.fillHeight: true
                            }
                            ColumnLayout {
                                spacing: 1; Layout.fillWidth: true; Layout.minimumWidth: 0
                                Label {
                                    visible: root.height>=340
                                    text: root.towerName(root.kinds[bonusCard.kind])
                                    color: bonusCard.ink; font.pixelSize: 11; font.bold: true
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                }
                                Label {
                                    text: root.bonusNames[bonusCard.bonus]; color: "#fff8e4"
                                    Layout.fillWidth: true; fontSizeMode: Text.HorizontalFit
                                    font.bold: true; font.pixelSize: Theme.fontSize(13); minimumPixelSize: 9
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: root.bonusIcons[bonusCard.bonus]+" "+root.bonusValues[bonusCard.bonus]+
                                          (bonusCard.count ? "  ×"+(bonusCard.count+1) : "")
                                    font.bold: true; font.pixelSize: 12; color: "#ffe39b"
                                    Layout.fillWidth: true; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
                                }
                            }
                        }
                        Label {
                            anchors.right: parent.right; anchors.top: parent.top
                            anchors.rightMargin: 7; anchors.topMargin: 4
                            visible: bonusCard.checked; text: "✓"; color: "#ffe39b"; font.bold: true
                        }
                    }
                }
            }
        }
    }
}
