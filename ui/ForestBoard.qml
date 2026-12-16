pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property alias camera: viewport

    readonly property var defenseState: d
    readonly property var towers: defenseState.towers || []
    readonly property var roads: defenseState.roads || []
    readonly property var cores: defenseState.cores || []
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
    readonly property var kinds: ["frost", "fire", "bolt"]
    property int selectedCell: -1
    property int cursorCell: -1
    property string routeKey: ""
    property int effectTick: -1
    property int seenEvents: 0
    property var effects: []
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
            if (row.kind !== undefined && row.owner !== undefined) { row.towerKind = row.kind; delete row.kind }
            let index = -1
            for (let i = 0; i < model.count; ++i) if (model.get(i).unitId === value.id) { index = i; break }
            if (index < 0) model.append(row)
            else for (const key of Object.keys(row))
                if (model.get(index)[key] !== row[key]) model.setProperty(index, key, row[key])
        }
    }
    function updateBoard() {
        if (!modelsReady) return
        syncModel(towerModel, defenseState.towers || [])
        syncModel(mobModel, defenseState.mobs || [])
        // The host fixes the map at launch. Combat updates never repaint the roads.
        if (defenseState.paths?.length && routeKey !== game.id) {
            routeKey = game.id
            terrain.routes = defenseState.paths
        }
        // A skill can append to the current tick. Never play its earlier hits twice.
        const events = defenseState.events || []
        const incoming = events.slice(effectTick === defenseState.tick ? seenEvents : 0)
        effectTick = defenseState.tick ?? -1
        seenEvents = events.length
        if (incoming.length && visible) {
            const now = Date.now()
            effectTime = now
            const batch = incoming.map(e => ({from:e.from, to:e.to, kind:e.kind, damage:e.damage ?? 1, born:now}))
            effects = effects.concat(batch).slice(-72)
            // Damage labels outlive the sparks, even in a full volley.
            const hits = batch.filter(e=>e.kind===3)
            if (hits.length) impacts = impacts.concat(hits).slice(-24)
            if (incoming.some(e => e.kind === 3 || e.kind === 4 || e.kind === 6)) cue("game-melt")
        }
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
    function cellX(cell) { return rotate ? Math.floor(cell / side) : cell % side }
    function cellY(cell) { return rotate ? side - 1 - cell % side : Math.floor(cell / side) }
    function cellAt(x,y) { return rotate ? x * side + side - 1 - y : y * side + x }
    function towerAt(cell) { return towers.find(t => t.cell === cell) || ({}) }
    function towerArt(kind) { return kind === "fire" ? 5 : kind === "bolt" ? 6 : 4 }
    function towerName(kind) { return kind === "fire" ? qsTr("Fire") : kind === "bolt" ? qsTr("Lightning") : qsTr("Frost") }
    function cost(kind) { return kind === "fire" ? 14 : kind === "bolt" ? 16 : 12 }
    function send(input) {
        if (!canAct) return
        play(input)
        cue("game-move")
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
                        {mark: "♥", value: root.lives[root.team] ?? 0, tint: "#ff8992", label: qsTr("Crystal %1 · Gold %2 · Score %3").arg(root.lives[root.team] ?? 0).arg(root.gold[root.seat] ?? 0).arg((root.defenseState.scores || [])[root.seat] ?? 0)},
                        {mark: "●", value: root.gold[root.seat] ?? 0, tint: "#ffd86c"},
                        {mark: "★", value: (root.defenseState.scores || [])[root.seat] ?? 0, tint: "#c5e8b3"}
                    ]
                    Row {
                        required property var modelData
                        spacing: 3
                        Accessible.name: modelData.label || String(modelData.value)
                        Label { text: parent.modelData.mark; color: parent.modelData.tint; font.pixelSize: Theme.fontSize(15) }
                        Label { text: String(parent.modelData.value); color: "#fff8e4"; font.bold: true; font.pixelSize: Theme.fontSize(14) }
                    }
                }
                Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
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
                home: {
                    const cell=root.cores[root.team] ?? Math.floor(root.roads.length/2)
                    return Qt.point((root.cellX(cell)+.5)/root.side,(root.cellY(cell)+.5)/root.side)
                }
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
                            for (const route of routes) {
                                const cells = route.cells || []
                                if (!cells.length) continue
                                ctx.beginPath()
                                ctx.moveTo((cells[0] % root.side + .5) * t, (Math.floor(cells[0] / root.side) + .5) * t)
                                for (let i = 1; i < cells.length - 1; ++i) {
                                    const ax = (cells[i-1] % root.side + .5) * t, ay = (Math.floor(cells[i-1] / root.side) + .5) * t
                                    const bx = (cells[i] % root.side + .5) * t, by = (Math.floor(cells[i] / root.side) + .5) * t
                                    const cx = (cells[i+1] % root.side + .5) * t, cy = (Math.floor(cells[i+1] / root.side) + .5) * t
                                    ctx.lineTo(bx + (ax-bx)*.28, by + (ay-by)*.28)
                                    ctx.quadraticCurveTo(bx, by, bx + (cx-bx)*.28, by + (cy-by)*.28)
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
                        // A single landmark for the common junction, drawn beneath moving enemies.
                        const mid = width/2
                        ctx.translate(mid,mid)
                        ctx.beginPath(); ctx.arc(0,0,t*.53,0,Math.PI*2)
                        ctx.fillStyle = "#5b412c"; ctx.fill()
                        ctx.lineWidth = t*.07; ctx.strokeStyle = "#ffda8a"; ctx.stroke()
                        ctx.beginPath()
                        for (let i=0;i<16;++i) {
                            const angle=i*Math.PI/8, r=t*(i%2 ? .18 : i%4 ? .28 : .42)
                            ctx.lineTo(Math.cos(angle)*r,Math.sin(angle)*r)
                        }
                        ctx.closePath(); ctx.fillStyle="#fff1b7"; ctx.fill()
                    }
                }
                Repeater {
                    id: crystals
                    model: root.cores.length
                    Item {
                        id: core
                        required property int index
                        objectName: "crystal_"+index
                        readonly property int modelData: root.cores[index]
                        readonly property bool alongX: root.cellY(modelData) === 0 || root.cellY(modelData) === root.side-1
                        width: board.tile * 1.65; height: width
                        x: Math.max(0, Math.min(board.width-width, (root.cellX(modelData)+.5)*board.tile-width/2))
                        y: Math.max(health.height+3, Math.min(board.height-height, (root.cellY(modelData)+.5)*board.tile-height/2))
                        z: 4
                        CrystalHealth {
                            id: health
                            objectName: "crystalHealth_"+core.index
                            value: root.lives[core.index] ?? 0
                            width: Math.max(32,Math.min(82,core.width*1.15))
                            height: core.width<35 ? 7 : 10
                            x: Math.max(1,Math.min(board.width-width-1,core.x+(core.width-width)/2))-core.x
                            y: -height-1
                        }
                        Rectangle {
                            anchors.centerIn: parent; width: parent.width*.86; height: width; radius: width/2
                            color: "#283529"; border.color: Info.color(core.index); border.width: 2
                        }
                        Image {
                            anchors.fill: parent; anchors.margins: 2; source: Info.art(15)
                            fillMode: Image.PreserveAspectFit; sourceSize.width: 100
                            opacity: health.value > 0 ? 1 : .32
                        }
                        Repeater {
                            model: Math.ceil(((root.game.capacity||0)-core.index)/root.teams)
                            ArcadeAvatar {
                                required property int index
                                pane: root.pane; seat: core.index+index*root.teams
                                confirmed: root.builders.length>1 && root.builders.includes(seat) && !!root.ready[seat]
                                width: Math.max(16, board.tile*.76); height: width
                                readonly property real offset: (index%2 ? 1 : -1) *
                                    (core.width*.4 + (.5+Math.floor(index/2))*width)
                                x: (core.width-width)/2 + (core.alongX ? offset : 0)
                                y: (core.height-height)/2 + (core.alongX ? 0 : offset-(offset<0 ? health.height+6 : 0))
                            }
                        }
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
                        Image { anchors.fill: parent; source: "games/arcade/" + root.towerArt(tower.towerKind) + ".png"; fillMode: Image.PreserveAspectFit; sourceSize.width: 100 }
                        Label {
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            text: "★".repeat(tower.level); color: "#ffe38a"; style: Text.Outline; styleColor: "#32241c"
                            font.bold: true; font.pixelSize: Math.max(8, board.tile*.30)
                        }
                        Rectangle {
                            visible: tower.hp < 8
                            anchors.bottom: parent.bottom; width: parent.width*.7; height: 3; color: "#542b2e"
                            Rectangle { width: parent.width*Math.max(0,tower.hp)/16; height: parent.height; color: "#ff937d" }
                        }
                    }
                }
                Repeater {
                    model: mobModel
                    Item {
                        id: mob
                        required property int unitId
                        required property int team
                        required property int cell
                        required property int next
                        required property int part
                        required property int hp
                        required property int maxHp
                        required property int slow
                        required property int type
                        readonly property real px: root.cellX(cell)+(root.cellX(next)-root.cellX(cell))*part/10
                        readonly property real py: root.cellY(cell)+(root.cellY(next)-root.cellY(cell))*part/10
                        width: board.tile*(type === 4 ? 1.48 : .95); height: width
                        x: (px+.5)*board.tile-width/2; y: (py+.5)*board.tile-height/2
                        z: 4
                        Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 100; easing.type: Easing.Linear } }
                        Behavior on y { enabled: !Theme.reducedMotion; NumberAnimation { duration: 100; easing.type: Easing.Linear } }
                        Rectangle {
                            visible: mob.slow > 0 || mob.type === 4
                            anchors.centerIn: parent; width: parent.width*.94; height: width; radius: width/2
                            color: mob.slow ? "#458aeaff" : "#66e15a6a"
                            border.color: mob.slow ? "#adf3ff" : "#ffbc78"; border.width: 1
                        }
                        Image {
                            anchors.fill: parent
                            source: "games/arcade/" + (mob.type === 4 ? 13 : [11,9,10,8][mob.type]) + ".png"
                            fillMode: Image.PreserveAspectFit; sourceSize.width: 80
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: parent.width*.78; height: Math.max(3, board.tile*.085); radius: 2
                            color: "#46272a"; border.color: "#382820"
                            Rectangle { width: Math.max(0, (parent.width-2)*mob.hp/Math.max(1,mob.maxHp)); height: Math.max(1,parent.height-2); x: 1; y: 1; radius: 2; color: mob.slow ? "#79e6ff" : "#fb7769" }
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
                Canvas {
                    id: projectiles
                    anchors.fill: parent; z: 6
                    visible: root.effects.length > 0
                    property real frame: root.effectTime
                    onFrameChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const c = getContext("2d"), t = board.tile
                        c.reset()
                        if (t <= 0) return
                        const palette = ["#8cecff","#ff9141","#dc9cff","#ff6f80","#acddff","#f6a17b","#b1f5ff"]
                        for (const e of root.effects) {
                            const age = Math.max(0, frame-e.born), p = Theme.reducedMotion ? 1 : Math.min(1, age/200)
                            if (e.kind===3 && Theme.reducedMotion) continue
                            const coreItem = e.kind===3 ? crystals.itemAt(root.cores.indexOf(e.to)) : null
                            const ax = (root.cellX(e.from)+.5)*t, ay = (root.cellY(e.from)+.5)*t
                            const bx = coreItem ? coreItem.x+coreItem.width/2 : (root.cellX(e.to)+.5)*t
                            const by = coreItem ? coreItem.y+coreItem.height/2 : (root.cellY(e.to)+.5)*t
                            const col = palette[e.kind] || "#ffffff"
                            c.globalAlpha = Math.max(0, 1-age/620)
                            if (e.kind === 6) {
                                c.strokeStyle = col; c.lineWidth = Math.max(2,t*.12)
                                c.beginPath(); c.arc(ax,ay,t*(.6+age/65),0,Math.PI*2); c.stroke()
                                continue
                            }
                            if (p < 1 && e.from !== e.to) {
                                const dx = bx-ax, dy = by-ay
                                const x = ax+dx*p, y = ay+dy*p - (e.kind === 1 ? Math.sin(p*Math.PI)*t*.55 : 0)
                                c.lineCap = "round"; c.strokeStyle = col
                                if (e.kind === 2) {
                                    c.lineWidth = Math.max(3,t*.13)
                                    c.beginPath(); c.moveTo(ax,ay-t*.22)
                                    for (let j=1;j<=6;++j) {
                                        const u=p*j/6, jitter=j===6 ? 0 : (j%2 ? 1 : -1)*t*.13
                                        c.lineTo(ax+dx*u+jitter,ay+dy*u-jitter)
                                    }
                                    c.stroke()
                                    c.strokeStyle = "#fff4d8"; c.lineWidth = Math.max(1,t*.035); c.stroke()
                                } else {
                                    const tail = Math.max(0,p-.34)
                                    c.lineWidth = Math.max(3,t*.16)
                                    c.beginPath(); c.moveTo(ax+dx*tail,ay+dy*tail-t*.22)
                                    c.lineTo(x,y); c.stroke()
                                    c.fillStyle = col; c.beginPath()
                                    if (e.kind === 0) {
                                        c.moveTo(x,y-t*.24); c.lineTo(x+t*.16,y)
                                        c.lineTo(x,y+t*.20); c.lineTo(x-t*.16,y); c.closePath()
                                    } else c.arc(x,y,t*.20,0,Math.PI*2)
                                    c.fill()
                                    c.fillStyle = "#fff5de"; c.beginPath(); c.arc(x,y,t*.075,0,Math.PI*2); c.fill()
                                }
                            }
                            const q = Math.max(0, (age-110)/510), r = t*(.15+q*.85)
                            const glow = c.createRadialGradient(bx,by,0,bx,by,r)
                            glow.addColorStop(0,"#fff8dc"); glow.addColorStop(.28,col); glow.addColorStop(1,"transparent")
                            c.fillStyle = glow; c.fillRect(bx-r,by-r,r*2,r*2)
                            c.strokeStyle = col; c.fillStyle = col; c.lineWidth = Math.max(1,t*.055)
                            const rays = e.kind === 1 ? 10 : e.kind === 2 ? 5 : 6
                            for (let j=0;j<rays;++j) {
                                const a = j*Math.PI*2/rays + e.kind*.27
                                const x = bx+Math.cos(a)*r, y = by+Math.sin(a)*r
                                c.beginPath()
                                c.moveTo(bx+Math.cos(a)*r*.50,by+Math.sin(a)*r*.50)
                                if (e.kind === 0) {
                                    c.lineTo(x-Math.sin(a)*r*.13,y+Math.cos(a)*r*.13)
                                    c.lineTo(bx+Math.cos(a)*r*1.35,by+Math.sin(a)*r*1.35)
                                    c.lineTo(x+Math.sin(a)*r*.13,y-Math.cos(a)*r*.13)
                                    c.closePath(); c.fill()
                                } else {
                                    c.lineTo(x,y)
                                    c.lineTo(bx+Math.cos(a)*r*1.2,by+Math.sin(a)*r*1.2); c.stroke()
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
                        readonly property int team: root.cores.indexOf(modelData.to)
                        readonly property Item anchorCore: crystals.itemAt(team)
                        readonly property real progress: Math.max(0, (root.effectTime-modelData.born)/root.hitDuration)
                        readonly property real lift: Theme.reducedMotion ? 0 : 20 * (1-Math.pow(1-Math.min(1,progress),3))
                        // Keep two close arrivals readable, including on the top and side gates.
                        readonly property int stack: root.impacts.slice(index+1).filter(e=>e.to===modelData.to).length
                        visible: !!anchorCore
                        z: 8
                        x: anchorCore?.x ?? 0; y: anchorCore?.y ?? 0
                        width: anchorCore?.width ?? 0; height: width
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
                            color: "#841d39"; border.color: "#ffbea0"
                            readonly property real offset: 10+impact.lift+impact.stack*(height+2)
                            // At the left and right gates the avatars sit above the crystal.
                            x: impact.x<1 ? impact.width+5 : impact.x+impact.width>=board.width-1 ? -width-5 : (impact.width-width)/2
                            y: impact.y < height+40 ? impact.height+offset : -height-offset-4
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
                    width: Math.min(224, mapFrame.width-8)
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
                                    implicitHeight: Math.min(86,menu.rowHeight*2)
                                    padding: 3
                                    enabled: root.canAct && (root.gold[root.seat] || 0) >= root.cost(modelData)
                                    Accessible.name: root.towerName(modelData)+" · "+root.cost(modelData)
                                    onClicked: root.build(modelData)
                                    contentItem: ColumnLayout {
                                        spacing: 1
                                        Image {
                                            source: Info.art(root.towerArt(option.modelData))
                                            Layout.fillHeight: true; Layout.minimumHeight: 20; Layout.fillWidth: true
                                            sourceSize.width: 96; fillMode: Image.PreserveAspectFit
                                        }
                                        Label {
                                            Layout.fillWidth: true; text: root.towerName(option.modelData)
                                            color: "#f8f2d9"; font.pixelSize: Theme.fontSize(12)
                                            horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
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
                        Button {
                            id: upgrade
                            objectName: "forestUpgrade"
                            visible: !!menu.tower.id && menu.tower.owner === root.seat
                            Layout.fillWidth: true; implicitHeight: menu.rowHeight
                            enabled: root.canAct && menu.tower.level < 3 && (root.gold[root.seat] || 0) >= 9
                            text: qsTr("Upgrade · 9")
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
    }
}
