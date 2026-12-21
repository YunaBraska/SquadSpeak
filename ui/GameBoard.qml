pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

Item {
    id: root
    property int highlightedSeat: -1
    required property var game
    required property string identity
    readonly property bool inArcade: !!game.arcade
    readonly property color selfColor: "#348ddb"
    readonly property color opponentColor: "#df5c65"
    property int core: -1
    property int trap: -1
    property bool settingUp: false
    property int selected: -1
    property bool myTurn: false
    property bool choosing: false
    property var previous: ({})
    property var motion: ({})
    property real progress: 1
    readonly property bool effectRunning: travel.running
    readonly property bool flipped: (game.players || []).length === 2 && game.players[1].id === identity
    readonly property int columnsCount: game.width || 7
    readonly property int cellCount: columnsCount === 7 ? 42 : columnsCount*columnsCount
    readonly property real tileSize: width / columnsCount
    function ally(id) {
        if (!id) return false
        if (id===identity) return true
        const players=game.players || []
        return !!game.arcade && (players.find(p=>p.id===identity)||{}).team === (players.find(p=>p.id===id)||{}).team
    }
    readonly property var duel: game.duel || ({})
    readonly property var fighter: ((game.board || [])[duel.from] || {}).owner === identity ? duel.from : duel.to
    signal cellPicked(int cell)
    signal elementPicked(string kind)
    signal pieceHeard(string kind)
    signal impactCue(string kind, point position)
    readonly property rect duelBounds: {
        if (!choosing) return Qt.rect(0,0,0,0)
        const left = Math.min(choices.x, choices.anchor.x, choices.other.x)
        const top = Math.min(choices.y, choices.anchor.y, choices.other.y)
        return Qt.rect(left, top,
                       Math.max(choices.x+choices.width, Math.max(choices.anchor.x, choices.other.x)+tileSize)-left,
                       Math.max(choices.y+choices.height, Math.max(choices.anchor.y, choices.other.y)+tileSize)-top)
    }
    implicitWidth: 560; implicitHeight: width * cellCount / (columnsCount * columnsCount)
    LayoutMirroring.enabled: false; LayoutMirroring.childrenInherit: true
    function tile(cell) { return flipped ? cellCount - 1 - cell : cell }
    function point(cell) { const t = tile(cell); return Qt.point(t % columnsCount * tileSize, Math.floor(t / columnsCount) * tileSize) }
    function art(kind) { return Qt.resolvedUrl("games/elements/" + (["fire", "water", "ice", "core", "trap"].includes(kind) ? kind : "hidden") + ".png") }
    function label(kind) {
        return kind === "fire" ? qsTranslate("GamePane", "Fire") : kind === "water" ? qsTranslate("GamePane", "Water")
            : kind === "ice" ? qsTranslate("GamePane", "Ice") : kind === "core" ? qsTranslate("GamePane", "Core")
            : kind === "trap" ? qsTranslate("GamePane", "Trap") : kind === "neutral" ? qsTranslate("GamePane", "Neutral") : qsTranslate("GamePane", "Unknown")
    }
    function legal(cell) {
        return selected >= 0 && myTurn && !ally(((game.board || [])[cell] || {}).owner) && !((game.board || [])[cell] || {}).void
            && Math.abs(cell % columnsCount - selected % columnsCount) + Math.abs(Math.floor(cell / columnsCount) - Math.floor(selected / columnsCount)) === 1
    }
    onGameChanged: {
        const before = previous
        previous = game
        if (!visible || before.id !== game.id || !before.board || !game.board) { travel.stop(); motion = ({}); return }
        const battle = game.lastBattle || ({})
        let next = ({})
        if (battle.number && (battle.number !== before.lastBattle?.number || battle.effect !== before.lastBattle?.effect)) {
            next = Object.assign({battle: true, pending: ["choose", "tie"].includes(battle.effect)}, battle)
        } else if (game.round !== before.round && game.phase === "playing") {
            const from = before.board.findIndex((p, i) => p.owner === before.turn && !(game.board[i] || {}).owner)
            const to = game.board.findIndex((p, i) => p.owner && !(before.board[i] || {}).owner)
            if (from >= 0 && to >= 0) next = {from: from, to: to, attack: game.board[to].kind, attacker: game.board[to].owner, winner: game.board[to].owner, battle: false}
        }
        if (next.from === undefined) return
        travel.stop(); motion = next; progress = 0; travel.start()
    }
    onVisibleChanged: if (!visible) { travel.stop(); motion = ({}) }
    NumberAnimation {
        id: travel
        target: root; property: "progress"; from: 0; to: 1
        duration: root.motion.battle ? (root.motion.pending ? 650 : 1450) : (root.motion.attacker===root.identity ? 490 : 780)
        easing.type: Easing.Linear
    }
    Rectangle {
        visible: root.columnsCount===7
        anchors.fill: parent; anchors.margins: -5
        radius: 10; color: root.inArcade ? "#90122332" : Theme.dark ? "#243b39" : "#ae9870"
        border.color: Theme.dark ? "#a39265" : "#8f7951"; border.width: 2
    }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        visible: root.columnsCount>7 || root.inArcade
        radius: 6
        Canvas {
            anchors.fill: parent
            readonly property string matchId: root.game.id || ""
            onMatchIdChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"); c.reset()
                const n=root.columnsCount, t=root.tileSize
                if(root.inArcade && t>0) {
                    c.save();c.scale(t,t)
                    Scenery.paving(c,n,root.cellCount/n,false,false,root.game.board)
                    c.restore()
                }
                if(n===7)return
                c.fillStyle="#24142634"
                c.beginPath()
                if (n===23) {
                    // Trace the host's playable squares, including the gaps between camps.
                    const board=root.game.board || []
                    for (let i=0;i<board.length;++i) {
                        if (board[i].void) continue
                        const x=i%n*t, y=Math.floor(i/n)*t
                        c.fillRect(x,y,t,t)
                        if (i<n || board[i-n].void) { c.moveTo(x,y); c.lineTo(x+t,y) }
                        if (i+n>=board.length || board[i+n].void) { c.moveTo(x,y+t); c.lineTo(x+t,y+t) }
                        if (i%n===0 || board[i-1].void) { c.moveTo(x,y); c.lineTo(x,y+t) }
                        if (i%n===n-1 || board[i+1].void) { c.moveTo(x+t,y); c.lineTo(x+t,y+t) }
                    }
                    c.lineCap="round"
                } else {
                    const d=t*2
                    c.moveTo(d,0); c.lineTo(width-d,0); c.lineTo(width,d); c.lineTo(width,height-d)
                    c.lineTo(width-d,height); c.lineTo(d,height); c.lineTo(0,height-d); c.lineTo(0,d); c.closePath()
                    c.fill()
                }
                c.lineWidth=Math.max(3,t*.20); c.strokeStyle="#e8c884"; c.stroke()
                // Inlaid compass, fixed beneath the playable squares.
                c.translate(width/2,height/2)
                c.scale(width/400,height/400)
                c.globalAlpha=.52;c.strokeStyle="#ffdc84"; c.lineWidth=1.6
                for(const r of [36,42,66,71]) {
                    c.beginPath(); c.arc(0,0,r,0,Math.PI*2); c.stroke()
                }
                for(let n=0;n<16;n++) {
                    c.rotate(Math.PI/8)
                    c.fillStyle=n%2 ? "#79e5c4" : "#ffd27a"
                    c.beginPath(); c.moveTo(-2,69); c.lineTo(0,75); c.lineTo(2,69); c.lineTo(0,63)
                    c.closePath(); c.fill()
                    const tip=n%2 ? 31 : n%4 ? 47 : 60
                    c.beginPath(); c.moveTo(0,tip); c.lineTo(-5,12); c.lineTo(0,7); c.lineTo(5,12)
                    c.closePath(); c.lineWidth=1; c.stroke()
                    c.lineTo(0,7); c.fill()
                }
            }
        }
    }
    Grid {
        anchors.fill: parent; columns: root.columnsCount
        Repeater {
            id: cells
            model: root.game.id ? root.cellCount : 0
            Button {
                id: cellButton
                required property int index
                readonly property int cell: root.tile(index)
                readonly property var piece: (root.game.board || [])[cell] || ({})
                readonly property bool own: piece.owner === root.identity
                readonly property int seat: piece.owner ? (root.game.players||[]).findIndex(p=>p.id===piece.owner) : -1
                readonly property color ink: Info.playerColor(seat)
                readonly property bool candidate: root.settingUp && own && root.core < 0 && (root.trap < 0 || cell !== root.trap)
                readonly property string placement: root.trap < 0 ? "trap" : "core"
                readonly property string kind: root.settingUp && own ? (cell === root.trap ? "trap" : cell === root.core ? "core"
                    : candidate && (hovered || activeFocus) ? placement : "neutral") : piece.kind || ""
                readonly property bool fighting: root.game.phase === "duel" && (cell === root.duel.from || cell === root.duel.to)
                readonly property bool hiddenForMotion: root.effectRunning && (cell === root.motion.from || cell === root.motion.to)
                objectName: "gameCell_" + cell
                z: root.selected===cell ? 2 : 0
                width: root.tileSize; height: width; padding: root.inArcade ? 0 : 2; hoverEnabled: true
                enabled: !piece.void && !!root.game.connected && !root.effectRunning && (root.settingUp ? candidate : root.myTurn)
                opacity: piece.void ? 0 : root.game.phase==="duel" && !fighting ? 0.46 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.reducedMotion ? 0 : 140 } }
                Accessible.name: String.fromCharCode(65 + cell % root.columnsCount) + (Math.floor(cell / root.columnsCount) + 1) + ": "
                    + (piece.owner ? ((root.game.players || []).find(p => p.id === piece.owner) || {}).name + ", " + root.label(kind) : qsTranslate("GamePane", "Empty"))
                onClicked: root.cellPicked(cell)
                Keys.onLeftPressed: if (index % root.columnsCount > 0) { const next = cells.itemAt(index - 1); if (next && next.enabled) next.forceActiveFocus() }
                Keys.onRightPressed: if (index % root.columnsCount < root.columnsCount - 1) { const next = cells.itemAt(index + 1); if (next && next.enabled) next.forceActiveFocus() }
                Keys.onUpPressed: { const next = cells.itemAt(index - root.columnsCount); if (next && next.enabled) next.forceActiveFocus() }
                Keys.onDownPressed: { const next = cells.itemAt(index + root.columnsCount); if (next && next.enabled) next.forceActiveFocus() }
                background: Rectangle {
                    readonly property bool darkTile: (Math.floor(cellButton.cell / root.columnsCount) + cellButton.cell % root.columnsCount) % 2 === 1
                    radius: root.inArcade ? Math.min(8,width*.12) : 0
                    color: root.inArcade ? (cellButton.piece.owner ?
                        Qt.alpha(Info.color(root.game.sides?.[cellButton.seat]??0),.48) : "transparent") :
                        darkTile ? (Theme.dark ? "#253e3e" : "#d8cfb4") : (Theme.dark ? "#34514b" : "#eee4c9")
                    border.color: cellButton.fighting ? (cellButton.cell===root.duel.to ? "#ff8e52" : "#fcdb63") :
                        root.selected === cellButton.cell || cellButton.activeFocus || (cellButton.candidate && cellButton.hovered) ?
                        (root.inArcade ? "#ffd872" : Theme.accent) : root.inArcade ? "transparent" : Qt.rgba(0,0,0,.13)
                    border.width: root.selected === cellButton.cell || cellButton.fighting || (cellButton.candidate && cellButton.hovered) ? 3 : 1
                    Rectangle {
                        visible: root.inArcade && !root.effectRunning && !cellButton.fighting &&
                                 (root.motion.from===cellButton.cell || root.motion.to===cellButton.cell)
                        anchors.fill: parent; anchors.margins: 1; radius: parent.radius
                        color: root.motion.to===cellButton.cell ? "#3dffdc80" : "#1cffdc80"
                        border.color:"#e1ffdc80"; border.width:1.5
                    }
                    Text {
                        visible: root.legal(cellButton.cell) && !!cellButton.piece.owner
                        anchors.right: parent.right; anchors.top: parent.top
                        color:"#ffae58"; text:"⚔"; style: Text.Outline; styleColor:"#4c1721"
                        font.bold:true; font.pixelSize:Math.max(11,root.tileSize*.44)
                        z: 5
                    }
                    Rectangle { anchors.centerIn: parent; width: Math.max(8,root.tileSize*.27); height: width; radius: width/2; visible: root.legal(cellButton.cell) && !cellButton.piece.owner; color: root.inArcade ? "#ffe39b" : Theme.accent; border.color:"#683922" }
                }
                contentItem: Item {
                    opacity: cellButton.hiddenForMotion ? 0 : root.highlightedSeat>=0 && cellButton.seat!==root.highlightedSeat ? .30 : 1
                    Rectangle {
                        objectName: "gameTeam_" + cellButton.cell
                        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.80
                        width: parent.width * (root.inArcade ? .94 : .76); height: parent.height * (root.inArcade ? .20 : .17)
                        radius: cellButton.own ? height / 2 : 2
                        color: root.inArcade ? cellButton.ink : cellButton.own ? root.selfColor : root.opponentColor
                        border.color: root.inArcade ? Info.color(root.game.sides?.[cellButton.seat] ?? 0) : Qt.darker(color, 1.4)
                        border.width: root.inArcade ? Math.min(1.6,height*.24) : 1
                        visible: !!cellButton.kind
                    }
                    Rectangle {
                        objectName:"ownPiece_"+cellButton.cell
                        visible:root.inArcade && cellButton.own
                        anchors.left:parent.left; anchors.bottom:parent.bottom; anchors.margins:width*.25
                        z:1; width:Math.max(4,parent.width*.19); height:width; rotation:45
                        color:"white"; border.color:"#142138"; border.width:1
                    }
                    Image {
                        objectName: "gamePiece_" + cellButton.cell
                        anchors.fill: parent; anchors.bottomMargin: root.inArcade ? parent.height*.1 : 0
                        source: cellButton.kind ? root.art(cellButton.kind) : ""
                        rotation: {
                            if(!cellButton.fighting)return 0
                            const dir=cellButton.cell===root.duel.from ? 1 : -1
                            const dx=duelPath.to.x-duelPath.from.x
                            return dir*(dx===0 ? (duelPath.to.y>duelPath.from.y?1:-1) : Math.sign(dx))*12
                        }
                        Behavior on rotation { NumberAnimation {duration: Theme.reducedMotion ? 0 : 195} }
                        sourceSize: Qt.size(256, 256); fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                        scale: root.selected===cellButton.cell ? 1.32 : cellButton.candidate && cellButton.hovered ? 1.12 : 1
                        Behavior on scale { NumberAnimation { duration: Theme.reducedMotion ? 0 : 100 } }
                    }
                }
            }
        }
    }
    SceneMotion.Trace {
        id: duelPath
        function center(cell) {
            const p=root.point(cell??0)
            return Qt.point(p.x+root.tileSize*.5,p.y+root.tileSize*.5)
        }
        from: center(root.duel.from)
        to: center(root.duel.to)
        preview: root.game.phase==="duel"
        onPreviewChanged: if(preview) launch()
        ink: "#ffcd76"
        opacity: .8
    }
    Item {
        objectName:"lastMoveDirection"
        visible: !root.effectRunning && !duelPath.preview && root.motion.from>=0 && root.motion.to>=0
                 && root.motion.from!==root.motion.to
        readonly property point start:duelPath.center(root.motion.from)
        readonly property point end:duelPath.center(root.motion.to)
        width:Math.hypot(end.x-start.x,end.y-start.y)*.49; height:Math.max(3,Math.min(5,root.tileSize*.09))
        x:start.x+(end.x-start.x)*.27-width/2; y:start.y+(end.y-start.y)*.27-height/2
        rotation:Math.atan2(end.y-start.y,end.x-start.x)*180/Math.PI
        Rectangle { anchors.fill:parent; color:"#ffe6a1"; radius:height/2; border.color:"#493529" }
        Rectangle { anchors.left:parent.left; anchors.verticalCenter:parent.verticalCenter
            width:parent.height*1.65; height:width; radius:width/2; color:"#ffe6a1"; border.color:"#493529" }
        Repeater {
            model:2
            Rectangle {
                required property int index
                anchors.right:parent.right; anchors.verticalCenter:parent.verticalCenter
                width:Math.min(14,root.tileSize*.21); height:parent.height; color:"#ffe6a1"; radius:height/2
                border.color:"#493529"; transformOrigin:Item.Right; rotation:index ? 38 : -38
            }
        }
    }
    Rectangle {
        objectName:"battleSurvivor"
        visible: !root.effectRunning && !!root.motion.winner && !!root.motion.battle && !root.motion.pending
        x:encounter.end.x+1; y:encounter.end.y+1
        width:Math.max(0,root.tileSize-2); height:width; radius:width*.15
        color:"transparent"; border.width:Math.max(1.5,Math.min(3,width*.045)); border.color:encounter.ink
        Rectangle {
            anchors.right:parent.right; anchors.bottom:parent.bottom; anchors.margins:width*.3
            width:Math.max(5,Math.min(12,parent.width*.22)); height:width; rotation:45
            color:encounter.ink; border.color:"#322733"
        }
    }
    Item {
        id: encounter
        objectName: "battleEffect"
        anchors.fill: parent; visible: root.effectRunning
        readonly property point start: root.point(root.motion.from || 0)
        readonly property point end: root.point(root.motion.to || 0)
        readonly property bool attackerWins: root.motion.winner === root.motion.attacker
        // Reveal both identities on their original tiles. Reach contact
        // together, then let only the surviving attacker occupy the square.
        readonly property bool fight:!!root.motion.battle && !root.motion.pending
        readonly property color ink: root.motion.effect === "freeze" ? "#b8eeff" : root.motion.effect === "melt" ? "#ff983a"
            : root.motion.effect === "extinguish" ? "#69ccff" : root.motion.effect === "trap" ? "#b0dc5b" : "#ffe298"
        readonly property real dx:end.x-start.x
        readonly property real dy:end.y-start.y
        readonly property point contact:Qt.point((start.x+end.x+root.tileSize)/2,(start.y+end.y+root.tileSize)/2)
        readonly property real impact:Math.max(0,(root.progress-.45)/.55)
        readonly property bool struck:visible && fight && impact>0
        onStruckChanged: if (struck)
            root.impactCue(root.motion.effect==="capture" ? "piece-core" : "game-"+root.motion.effect, contact)

        // Keep the silhouettes on opposite sides of the contact. Recover on
        // the winning square only when the losing figure has cleared it.
        function smooth(t) {
            const p=Math.max(0,Math.min(1,t))
            return p*p*(3-2*p)
        }
        readonly property real brace: fight && !Theme.reducedMotion ? Math.sin(Math.PI*Math.min(1,root.progress/.34)) : 0
        readonly property real strike: fight && !Theme.reducedMotion ? smooth((root.progress-.27)/.18)*(1-smooth(impact*2.35)) : 0
        readonly property real fall: smooth(impact*1.75)
        readonly property real advance: Theme.reducedMotion ? (root.progress>.76 ? 1 : 0)
            : !root.motion.battle ? smooth(root.progress)
            : fight && attackerWins ? smooth((impact-.32)/.64) : 0
        readonly property real emphasis: Theme.reducedMotion || !fight ? 0 : smooth(root.progress*5)*(1-smooth(impact))
        Rectangle {
            anchors.fill:parent; color:"#0c0c25"
            opacity:encounter.fight ? (Theme.reducedMotion ? .24 : .48*encounter.emphasis) : 0
        }
        component Combatant: Item {
            id: actor
            required property bool attacking
            readonly property bool falls: encounter.fight && attacking!==encounter.attackerWins
            readonly property real shove: Theme.reducedMotion ? 0 :
                (attacking ? .115 : -.065)*encounter.strike + (attacking ? -.11 : .065)*encounter.brace +
                (falls ? (attacking ? -.24 : .24)*encounter.fall : 0)
            readonly property real at: (attacking ? encounter.advance : 1) + shove
            readonly property real lift: Theme.reducedMotion ? 0 : root.tileSize*(attacking ?
                .17*Math.sin(Math.PI*encounter.advance) + .075*encounter.strike : .065*encounter.brace)
            readonly property real lean: encounter.dx ? Math.sign(encounter.dx) : (encounter.start.x<root.width/2 ? 1 : -1)
            width:root.tileSize; height:width
            x:encounter.start.x+encounter.dx*at
                + (encounter.dy && attacking ? lean*width*.24*encounter.emphasis : 0)
            y:encounter.start.y+encounter.dy*at
            opacity:falls ? 1-encounter.fall : 1
            z:falls ? 1 : 2
            SceneMotion.GroundShadow {
                width:actor.width*.82; elevation:actor.lift
                anchors.horizontalCenter:parent.horizontalCenter; y:actor.height*.77
            }
            Image {
                width:actor.width; height:width; y:-actor.lift
                source:visible ? root.art(actor.attacking ? root.motion.attack : root.motion.defence) : ""
                sourceSize:Qt.size(256,256); fillMode:Image.PreserveAspectFit; smooth:true; mipmap:true
                scale:1+.1*encounter.emphasis-.15*encounter.strike-(actor.falls && !Theme.reducedMotion ? .32*encounter.fall : 0)
                rotation:Theme.reducedMotion ? 0 : actor.lean*(actor.attacking ? 1 : -1)*
                    (13*encounter.strike-10*encounter.brace+(actor.falls ? -34*encounter.fall : 6*Math.sin(Math.PI*encounter.advance)))
                transform: Scale {
                    origin.x:actor.width/2; origin.y:actor.height
                    yScale:Theme.reducedMotion ? 1 : 1-.10*encounter.brace -
                        (actor.falls && root.motion.effect==="melt" ? .75*encounter.fall : 0)
                }
            }
        }
        Combatant { attacking:true }
        Combatant { attacking:false; visible:!!root.motion.battle }
        ArcadeBurst {
            visible:encounter.struck && !Theme.reducedMotion
            width:root.tileSize*1.72; height:width; z:3
            x:encounter.contact.x-width/2; y:encounter.contact.y-height/2
            progress:encounter.impact; ink:encounter.ink
        }
        Canvas {
            // The halo and the longest droplet fit inside 1.2 tiles of the hit.
            width:Math.ceil(root.tileSize*2.4);height:width
            x:encounter.contact.x-width/2; y:encounter.contact.y-height/2; z:4
            visible: parent.visible && (root.motion.pending || encounter.struck) && !Theme.reducedMotion
            property real frame: visible ? root.progress : 0
            onFrameChanged: if(visible) requestPaint()
            onWidthChanged: if(visible) requestPaint()
            onPaint: {
                const c = getContext("2d"); c.reset()
                const m = root.motion, p = root.progress, s = root.tileSize
                const x = width/2, y = height/2
                const ink = encounter.ink.toString()
                const strength = Math.sin((m.pending?p:Math.sqrt(encounter.impact)) * Math.PI)
                c.globalAlpha = strength; c.fillStyle = ink; c.strokeStyle = ink; c.lineWidth = 2
                const halo = c.createRadialGradient(x, y, 0, x, y, s * 0.95)
                halo.addColorStop(0, ink); halo.addColorStop(1, "transparent")
                c.globalAlpha = strength * 0.3; c.fillStyle = halo; c.fillRect(x-s, y-s, s*2, s*2)
                c.globalAlpha = strength; c.fillStyle = ink
                for (let i=0; i<14; ++i) {
                    const a = i * Math.PI * 2 / 14
                    const distance = s * (.22 + (m.pending?p:encounter.impact) * (i%2?.54:.75))
                    const px = x + Math.cos(a) * distance * (encounter.dx ? .52 : 1)
                    const py = y + Math.sin(a) * distance * (encounter.dy ? .52 : 1)
                    c.beginPath()
                    if (m.effect === "freeze") {
                        c.moveTo(px, py-s*0.08); c.lineTo(px+s*0.035, py); c.lineTo(px, py+s*0.08); c.lineTo(px-s*0.035, py); c.closePath(); c.fill()
                    } else if (m.effect === "extinguish" || m.pending) {
                        c.arc(px, py - p*s*0.12, s*(0.025+p*0.04), 0, Math.PI*2); c.fill()
                    } else {
                        c.moveTo(px-s*0.04, py); c.lineTo(px+s*0.04, py); c.moveTo(px, py-s*0.04); c.lineTo(px, py+s*0.04); c.stroke()
                    }
                }
            }
        }
    }
    Rectangle {
        id: choices
        objectName: "elementChoices"
        visible: root.choosing
        readonly property point anchor: root.point(root.fighter || 0)
        width: Math.min(root.width, 174); height: 62; radius: 24
        x: Math.max(0, Math.min(root.width - width, anchor.x + root.tileSize / 2 - width / 2))
        readonly property point other: root.point(root.fighter===root.duel.from ? root.duel.to||0 : root.duel.from||0)
        y: {
            const above = Math.min(anchor.y,other.y)-height-6
            const below = Math.max(anchor.y,other.y)+root.tileSize+6
            if (above>=0 && (anchor.y<=other.y || below+height>root.height)) return above
            return Math.max(0,Math.min(root.height-height,below))
        }
        color: Theme.surface; border.color: Theme.accent; border.width: 2
        onVisibleChanged: if (visible && !Theme.reducedMotion) appear.restart()
        NumberAnimation on opacity { id: appear; from: .2; to: 1; duration: 280; running: false }
        Row {
            anchors.centerIn: parent; spacing: 4
            Repeater {
                model: ["water", "fire", "ice"]
                Button {
                    id: choiceButton
                    required property string modelData
                    objectName: "gameChoice_" + modelData
                    width: 50; height: 50; padding: 2; hoverEnabled: true
                    enabled: root.choosing && !!root.game.connected && !root.game.choice && !root.effectRunning
                    Accessible.name: root.label(modelData)
                    opacity: root.game.choice && root.game.choice !== modelData ? 0.35 : 1
                    onClicked: { root.pieceHeard(modelData); root.elementPicked(modelData) }
                    background: Rectangle { radius: 24; color: choiceButton.hovered || choiceButton.activeFocus || root.game.choice === choiceButton.modelData ? Theme.raised : "transparent"; border.color: choiceButton.activeFocus ? Theme.accent : "transparent" }
                    contentItem: Image { source: root.art(choiceButton.modelData); sourceSize: Qt.size(128,128); fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true }
                }
            }
        }
    }
}
