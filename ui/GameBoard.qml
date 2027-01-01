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
    property string placementHint
    property int selected: -1
    property bool myTurn: false
    property real lightPulse: 1
    property bool choosing: false
    property var previous: ({})
    property var motion: ({})
    property real progress: 1
    readonly property bool effectRunning: travel.running
    readonly property bool flipped: (game.players || []).length === 2 && game.players[1].id === identity
    readonly property int columnsCount: game.width || 7
    readonly property int cellCount: columnsCount === 7 ? 42 : columnsCount*columnsCount
    readonly property real tileSize: width / columnsCount
    function reachable(owner,from,to) {
        const target=game.board?.[to]
        if(!target || target.void || target.owner===owner ||
           Math.abs(to%columnsCount-from%columnsCount)+Math.abs(Math.floor(to/columnsCount)-Math.floor(from/columnsCount))!==1) return false
        if(!target.owner || !game.arcade) return true
        const players=game.players || []
        return players.find(p=>p.id===owner)?.team!==players.find(p=>p.id===target.owner)?.team
    }
    function canStep(owner,from) {
        return reachable(owner,from,from-columnsCount) || reachable(owner,from,from+columnsCount) ||
               reachable(owner,from,from-1) || reachable(owner,from,from+1)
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
    function focusNeighbor(index,dx,dy) {
        const col=index%columnsCount, row=Math.floor(index/columnsCount)
        for(let x=col+dx,y=row+dy; x>=0 && x<columnsCount && y>=0 && y*columnsCount<cellCount; x+=dx,y+=dy) {
            const next=cells.itemAt(y*columnsCount+x)
            if(!next)return false
            if(next.enabled) {
                next.forceActiveFocus(Qt.TabFocusReason)
                return true
            }
            // Only our placed trap can be skipped. Never wrap rows or jump gaps.
            if(!settingUp || next.cell!==trap)return false
        }
        return false
    }
    function tile(cell) { return flipped ? cellCount - 1 - cell : cell }
    function point(cell) { const t = tile(cell); return Qt.point(t % columnsCount * tileSize, Math.floor(t / columnsCount) * tileSize) }
    component PieceArt: Image {
        sourceSize: Qt.size(256,256)
        fillMode: Image.PreserveAspectFit
        // Scaled, mipmapped portraits can render as transparent on Android GLES.
        mipmap: Qt.platform.os !== "android"
    }
    function art(kind) { return Qt.resolvedUrl("games/elements/" + (["fire", "water", "ice", "core", "trap"].includes(kind) ? kind : "hidden") + ".png") }
    function label(kind) {
        return kind === "fire" ? qsTranslate("GamePane", "Fire") : kind === "water" ? qsTranslate("GamePane", "Water")
            : kind === "ice" ? qsTranslate("GamePane", "Ice") : kind === "core" ? qsTranslate("GamePane", "Core")
            : kind === "trap" ? qsTranslate("GamePane", "Trap") : kind === "neutral" ? qsTranslate("GamePane", "Neutral") : qsTranslate("GamePane", "Unknown")
    }
    function legal(cell) {
        return selected>=0 && myTurn && reachable(identity,selected,cell)
    }
    onGameChanged: {
        const before = previous
        previous = game
        if (!visible || before.id !== game.id || !before.board || !game.board || game.round < before.round) {
            travel.stop(); motion = ({}); return
        }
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
        SceneCanvas {
            // Zoom the static stonework as a single texture. Keep hit targets
            // and fighters at screen resolution, even at maximum zoom.
            width: root.columnsCount>7 ? root.columnsCount*40 : root.width
            height: root.columnsCount>7 ? width : root.height
            scale: width>0 ? root.width/width : 1
            transformOrigin: Item.TopLeft
            readonly property string matchId: root.game.id || ""
            onMatchIdChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"); c.reset()
                const n=root.columnsCount, t=width/n
                if(root.inArcade && t>0) {
                    c.save();c.scale(t,t)
                    Scenery.paving(c,n,root.cellCount/n,false,false,root.game.board)
                    c.restore()
                }
                if(n<=7)return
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
    readonly property Item focusedTile: {
        const item=Window.window?.activeFocusItem
        return item?.parent===grid && item.visualFocus ? item : null
    }
    Grid {
        id:grid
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
                readonly property bool preview: candidate && (hovered || activeFocus)
                readonly property string placement: root.trap < 0 ? "trap" : "core"
                readonly property string kind: root.settingUp && own ? (cell === root.trap ? "trap" : cell === root.core ? "core"
                    : preview ? placement : "neutral")
                    : fighting && own && root.game.choice ? root.game.choice : piece.kind || ""
                readonly property bool fighting: root.game.phase === "duel" && (cell === root.duel.from || cell === root.duel.to)
                // Only use what this client can see. A hidden enemy never gives
                // away a trap or core through the absence of a highlight.
                readonly property bool lit: {
                    if(!root.inArcade || !piece.owner || root.effectRunning || !root.game.connected) return false
                    if(root.settingUp) {
                        if(!candidate) return false
                        // Only the square boards have camps on the sides.
                        // Suggest a forward trap and a sheltered core. Both ranks stay playable.
                        const w=root.columnsCount
                        const rear=cell<w || cell>=root.cellCount-w || (w>7 && (cell%w===0 || cell%w===w-1))
                        return preview || rear===(root.trap>=0)
                    }
                    if(root.game.phase==="duel") return root.choosing && root.fighter===cell
                    return root.game.phase==="playing" && piece.owner===root.game.turn &&
                        kind!=="trap" && kind!=="core" && (root.selected<0 || root.selected===cell) &&
                        root.canStep(piece.owner,cell)
                }
                readonly property bool hiddenForMotion: root.effectRunning && (cell === root.motion.from || cell === root.motion.to)
                objectName: "gameCell_" + cell
                z: root.selected===cell ? 2 : 0
                width: root.tileSize; height: width; padding: root.inArcade ? 0 : 2; hoverEnabled: true
                enabled: !piece.void && !!root.game.connected && !root.effectRunning && (root.settingUp ? candidate : root.myTurn)
                opacity: piece.void ? 0 : root.game.phase==="duel" && !fighting ? 0.46 : 1
                Behavior on opacity { NumberAnimation { duration: 140 } }
                Accessible.name: String.fromCharCode(65 + cell % root.columnsCount) + (Math.floor(cell / root.columnsCount) + 1) + ": "
                    + (piece.owner ? ((root.game.players || []).find(p => p.id === piece.owner) || {}).name + ", " + root.label(kind) : qsTranslate("GamePane", "Empty"))
                // Tab follows actionable pieces and destinations. Arrows still
                // traverse the board one square at a time for inspection.
                readonly property bool destination: root.legal(cell)
                activeFocusOnTab: activeFocus || !root.inArcade || candidate || lit || destination
                Accessible.ignored: !!piece.void
                Accessible.selected: root.selected === cell
                Accessible.description: candidate ? root.placementHint : destination
                    ? (piece.owner ? qsTranslate("GameExample", "Enemy") : qsTranslate("Channels", "Move")) : ""
                onClicked: {
                    const placingTrap=visualFocus && candidate && root.trap<0
                    root.cellPicked(cell)
                    if(placingTrap && root.trap===cell) {
                        // The trap has just disabled its button. Keep keyboard play on the board.
                        if(root.focusNeighbor(index,1,0) || root.focusNeighbor(index,-1,0))return
                        if(!root.focusNeighbor(index,0,1))root.focusNeighbor(index,0,-1)
                    }
                }
                Keys.onEscapePressed: event => {
                    event.accepted = root.selected >= 0
                    if (event.accepted) {
                        const source=root.selected
                        root.cellPicked(source)
                        cells.itemAt(root.tile(source))?.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        event.accepted = true
                        if (!event.isAutoRepeat) cellButton.click()
                    }
                }
                Keys.onLeftPressed: root.focusNeighbor(index,-1,0)
                Keys.onRightPressed: root.focusNeighbor(index,1,0)
                Keys.onUpPressed: root.focusNeighbor(index,0,-1)
                Keys.onDownPressed: root.focusNeighbor(index,0,1)
                background: Rectangle {
                    // Both ranks accept a tap. Only the suggested rank carries the gold glow.
                    readonly property bool placeable: root.inArcade && cellButton.candidate && cellButton.enabled
                    readonly property bool darkTile: (Math.floor(cellButton.cell / root.columnsCount) + cellButton.cell % root.columnsCount) % 2 === 1
                    radius: root.inArcade ? Math.min(8,width*.12) : 0
                    color: root.inArcade ? (cellButton.piece.owner ?
                        Qt.alpha(Info.color(root.game.sides?.[cellButton.seat]??0),.48) : "transparent") :
                        darkTile ? (Theme.dark ? "#253e3e" : "#d8cfb4") : (Theme.dark ? "#34514b" : "#eee4c9")
                    border.color: cellButton.fighting ? (cellButton.cell===root.duel.to ? "#ff8e52" : "#fcdb63") :
                        root.selected === cellButton.cell || cellButton.activeFocus || cellButton.preview ?
                        (root.inArcade ? "#ffd872" : Theme.accent) :
                        placeable ? (cellButton.lit ? "#ffd872" : Qt.lighter(cellButton.ink,1.35)) :
                        root.inArcade ? "transparent" : Qt.rgba(0,0,0,.13)
                    border.width: root.selected === cellButton.cell || cellButton.fighting || cellButton.preview ? 3 :
                                  placeable ? Math.min(2,Math.max(1,width*.06)) : 1
                }
                contentItem: Loader {
                    active: !!cellButton.kind
                    sourceComponent: Item {
                        opacity: cellButton.hiddenForMotion ? 0 : root.highlightedSeat>=0 && cellButton.seat!==root.highlightedSeat ? .30 : 1
                        ArcadeToken.PieceBase {
                            objectName: "gameTeam_" + cellButton.cell
                            own: cellButton.own
                            side: root.inArcade ? root.game.sides?.[cellButton.seat] ?? 0 : -1
                            color: root.inArcade ? cellButton.ink : own ? root.selfColor : root.opponentColor
                        }
                        Loader {
                            active:cellButton.lit
                            anchors.centerIn:fighter
                            width:96;height:width
                            scale:fighter.scale*parent.width*1.35/width
                            z:-1
                            sourceComponent:SceneCanvas {
                                objectName:"fighterGlow_"+cellButton.cell
                                opacity:root.lightPulse
                                readonly property bool ready:fighter.status===Image.Ready
                                onReadyChanged:if(ready)requestPaint()
                                onPaint:{
                                    const c=getContext("2d");c.reset()
                                    // Reuse the visible sprite as a mask. Only opacity pulses.
                                    if(ready) {
                                        c.drawImage(fighter,10,10,76,76)
                                        c.globalCompositeOperation="source-in"
                                        c.fillStyle="#ffed97";c.fillRect(0,0,96,96)
                                        c.globalCompositeOperation="source-over"
                                    }
                                    Scenery.glow(c,48,48,48,47,"#ffbf35",1)
                                    Scenery.glow(c,48,65,47,24,"#fff4aa",1)
                                }
                            }
                        }
                        PieceArt {
                            id:fighter
                            objectName: "gamePiece_" + cellButton.cell
                            anchors.fill: parent; anchors.bottomMargin: root.inArcade ? parent.height*.1 : 0
                            source: root.art(cellButton.kind)
                            rotation: {
                                if(!cellButton.fighting)return 0
                                const dir=cellButton.cell===root.duel.from ? 1 : -1
                                const dx=duelPath.to.x-duelPath.from.x
                                return dir*(dx===0 ? (duelPath.to.y>duelPath.from.y?1:-1) : Math.sign(dx))*12
                            }
                            Behavior on rotation { NumberAnimation {duration: 195} }
                            scale: root.selected===cellButton.cell ? 1.32 : cellButton.preview ? 1.12 : 1
                            Behavior on scale { NumberAnimation { duration: 100 } }
                        }
                    }
                }
            }
        }
    }
    // One foreground focus frame, including on the largest board.
    Rectangle {
        objectName:"gameKeyboardFocus"
        readonly property Item tile:root.focusedTile
        visible:!!tile
        x:tile ? tile.x : 0
        y:tile ? tile.y : 0
        width:root.tileSize;height:width
        color:"transparent"
        radius:root.inArcade ? Math.min(8,width*.12) : 0
        border.color:"#231d35";border.width:1
        Rectangle {
            anchors.fill:parent;anchors.margins:1
            color:"transparent";radius:parent.radius
            border.color:"#fff3a7";border.width:Math.max(1,Math.min(3,width*.06))
        }
    }
    // At most four destinations, even on the 23-by-23 board. Keep the
    // markers above the piece art and use the same squares as input.
    Repeater {
        model: root.selected>=0 ? 4 : 0
        Rectangle {
            id: marker
            required property int index
            readonly property int cell: root.selected + [-1,1,-root.columnsCount,root.columnsCount][index]
            readonly property bool attack: !!root.game.board?.[cell]?.owner
            readonly property point pos: root.point(cell)
            visible: root.legal(cell)
            objectName: visible ? (attack ? "elementsAttack_" : "elementsStep_")+cell : ""
            width: attack ? Math.min(root.tileSize,Math.max(18,root.tileSize*.45)) : Math.max(7,root.tileSize*.27)
            height: width; radius: width/2
            x: pos.x+(root.tileSize-width)*(attack ? 1 : .5)
            y: pos.y+(attack ? 0 : (root.tileSize-height)/2)
            color: attack ? "#8f222e" : root.inArcade ? "#ffe39b" : Theme.accent
            border.color: attack ? "#ffdc8c" : "#683922"; border.width: attack ? 1.5 : 1
            Text {
                anchors.centerIn: parent
                visible: marker.attack; text: "⚔"; color:"#fff4d8"
                font.bold:true; font.pixelSize:Math.round(marker.width*.78)
                Accessible.ignored:true
            }
        }
    }
    Repeater {
        model: root.inArcade && direction.visible ? 2 : 0
        Rectangle {
            required property int index
            readonly property point pos: root.point(index ? root.motion.to : root.motion.from)
            x: pos.x+1; y: pos.y+1
            width: Math.max(0,root.tileSize-2); height:width; radius:Math.min(8,width*.12)
            color: index ? "#3dffdc80" : "#1cffdc80"
            border.color:"#e1ffdc80"; border.width:1.5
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
        id: direction
        objectName:"lastMoveDirection"
        visible: root.selected<0 && !root.effectRunning && !duelPath.preview && root.motion.from>=0 && root.motion.to>=0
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
    // Both outcomes vacate the attacker's starting square. Keep the fallen
    // piece there as a crossed-out token without covering the survivor.
    Rectangle {
        id: loss
        objectName:"battleLoss"
        visible: root.inArcade && encounter.fight && !!root.motion.winner &&
                 (direction.visible || (encounter.struck && encounter.impact>.5))
        readonly property string kind: visible ? (encounter.attackerWins ? root.motion.defence : root.motion.attack) : ""
        readonly property int seat: visible ? root.game.players.findIndex(p=>
            p.id===(encounter.attackerWins ? root.motion.defender : root.motion.attacker)) : -1
        width:Math.min(46,root.tileSize*.67); height:width; radius:width/2
        x:encounter.start.x+(root.tileSize-width)/2-encounter.dx*.13
        y:encounter.start.y+(root.tileSize-width)/2-encounter.dy*.13
        color:"#152034"; border.width:Math.max(1,width*.08); border.color:Info.playerColor(seat)
        z:5
        opacity:Math.min(1,Math.max(0,(encounter.impact-.5)*5))
        Accessible.role:Accessible.Graphic
        Accessible.name:visible ? [root.game.players[seat]?.name,root.label(kind),qsTranslate("ArcadePane","Defeated")].join(" · ") : ""
        PieceArt {
            anchors.centerIn:parent; width:parent.width*.8; height:width
            source:loss.visible ? root.art(loss.kind) : ""
        }
        Rectangle {
            anchors.centerIn:parent; width:parent.width; height:Math.max(3,width*.14)
            radius:height/2; rotation:-45; color:"#ff6a6d"; border.color:"#511327"
        }
    }
    Rectangle {
        objectName:"battleSurvivor"
        visible: direction.visible && !!root.motion.winner && !!root.motion.battle && !root.motion.pending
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
        readonly property real brace: fight ? Math.sin(Math.PI*Math.min(1,root.progress/.34)) : 0
        readonly property real strike: fight ? smooth((root.progress-.27)/.18)*(1-smooth(impact*2.35)) : 0
        readonly property real fall: smooth(impact*1.75)
        readonly property real advance: !root.motion.battle ? smooth(root.progress)
            : fight && attackerWins ? smooth((impact-.32)/.64) : 0
        readonly property real emphasis: !fight ? 0 : smooth(root.progress*5)*(1-smooth(impact))
        Rectangle {
            anchors.fill:parent; color:"#0c0c25"
            opacity:encounter.fight ? .48*encounter.emphasis : 0
        }
        component Combatant: Item {
            id: actor
            required property bool attacking
            readonly property bool falls: encounter.fight && attacking!==encounter.attackerWins
            readonly property real shove:
                (attacking ? .115 : -.065)*encounter.strike + (attacking ? -.11 : .065)*encounter.brace +
                (falls ? (attacking ? -.24 : .24)*encounter.fall : 0)
            readonly property real at: (attacking ? encounter.advance : 1) + shove
            readonly property real lift: root.tileSize*(attacking ?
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
            PieceArt {
                width:actor.width; height:width; y:-actor.lift
                source:visible ? root.art(actor.attacking ? root.motion.attack : root.motion.defence) : ""
                scale:1+.1*encounter.emphasis-.15*encounter.strike-(actor.falls ? .32*encounter.fall : 0)
                rotation:actor.lean*(actor.attacking ? 1 : -1)*
                    (13*encounter.strike-10*encounter.brace+(actor.falls ? -34*encounter.fall : 6*Math.sin(Math.PI*encounter.advance)))
                transform: Scale {
                    origin.x:actor.width/2; origin.y:actor.height
                    yScale:1-.10*encounter.brace -
                        (actor.falls && root.motion.effect==="melt" ? .75*encounter.fall : 0)
                }
            }
        }
        Combatant { attacking:true }
        Combatant { attacking:false; visible:!!root.motion.battle }
        ArcadeBurst {
            visible:encounter.struck
            width:root.tileSize*1.72; height:width; z:3
            x:encounter.contact.x-width/2; y:encounter.contact.y-height/2
            progress:encounter.impact; ink:encounter.ink
        }
        SceneCanvas {
            // The halo and the longest droplet fit inside 1.2 tiles of the hit.
            width:Math.ceil(root.tileSize*2.4);height:width
            x:encounter.contact.x-width/2; y:encounter.contact.y-height/2; z:4
            visible: parent.visible && (root.motion.pending || encounter.struck)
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
        onVisibleChanged: if (visible) appear.restart()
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
                    enabled: root.choosing && !!root.game.connected && !root.effectRunning
                    Accessible.name: root.label(modelData)
                    onClicked: { root.pieceHeard(modelData); root.elementPicked(modelData) }
                    background: Rectangle { radius: 24; color: choiceButton.hovered || choiceButton.activeFocus ? Theme.raised : "transparent"; border.color: choiceButton.activeFocus ? Theme.accent : "transparent" }
                    contentItem: PieceArt { source: root.art(choiceButton.modelData); sourceSize: Qt.size(128,128) }
                }
            }
        }
    }
}
