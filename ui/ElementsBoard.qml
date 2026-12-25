pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property alias camera: viewport
    readonly property alias effectRunning: board.effectRunning
    readonly property int presentedTurn: pane.players.findIndex(player=>pane.marksTurn(player,board))
    // Reserve the excess space around a square map independently of zoom.
    // Zooming must not resize the viewport and reset a manual camera.
    readonly property real portraitSize: Math.min(56,height/8,width/10)
    readonly property bool sideRanks: width>=height*.95
    readonly property real gutter: board.columnsCount===23 ? portraitSize+8 : 0
    onTappedSeatChanged: {
        if (tappedSeat<0 || !viewport.enlarged) return
        const target=viewport.formationCenter(pane.players[tappedSeat]?.id,true)
        if (target) viewport.reveal(Qt.point(target.x*viewport.mapWidth,target.y*viewport.mapHeight))
    }
    ArcadeLandscape { id:sky; scene:"elements"; match:root.game.id || ""; created:root.game.created || 0; visible:viewport.visible }
    Rectangle { anchors.fill:parent; color:"#2407132a" }
    ArcadeViewport {
        id: viewport
        gameId: "elements"
        anchors.fill: parent
        anchors.leftMargin:root.sideRanks ? root.gutter : 0
        anchors.rightMargin:anchors.leftMargin
        anchors.topMargin:root.sideRanks ? 0 : root.gutter
        anchors.bottomMargin:anchors.topMargin
        mapWidth: Math.max(0,Math.min(width,height/board.ratio))
        mapHeight: mapWidth*board.ratio
        detailZoom: board.columnsCount===7 ? 1.65 : Math.min(board.columnsCount/8,
            Math.max(1.35,board.columnsCount*44/Math.max(1,mapWidth)))
        function tileCenter(cell) {
            const index=board.tile(cell)
            return Qt.point((index%board.columnsCount+.5)/board.columnsCount,
                (Math.floor(index/board.columnsCount)+.5)/(board.columnsCount*board.ratio))
        }
        function formationCenter(owner,inspect=false) {
            if (!owner) return null
            let left=1, top=1, right=0, bottom=0
            const pieces=board.game.board||[]
            for(let i=0;i<pieces.length;++i) {
                if(pieces[i].owner!==owner) continue
                const p=tileCenter(i)
                left=Math.min(left,p.x); right=Math.max(right,p.x)
                top=Math.min(top,p.y); bottom=Math.max(bottom,p.y)
            }
            if (!right) return null
            const center=Qt.point((left+right)/2,(top+bottom)/2)
            // A split force can surround an empty centre. A portrait tap
            // must still reveal one of that player's surviving pieces.
            if (!inspect || ((right-left)*mapWidth*zoom<=width && (bottom-top)*mapHeight*zoom<=height))
                return center
            let nearest=center, distance=Infinity
            for(let i=0;i<pieces.length;++i) {
                if (pieces[i].owner!==owner) continue
                const p=tileCenter(i), d=Math.hypot(center.x-p.x,center.y-p.y)
                if(d<distance) { nearest=p; distance=d }
            }
            return nearest
        }
        home: {
            if (board.choosing) return tileCenter(board.fighter)
            if (board.selected>=0) return tileCenter(board.selected)
            return formationCenter(board.identity) || Qt.point(.5,.5)
        }
        startClose: board.settingUp && board.columnsCount>7 && mapWidth/board.columnsCount<32
        onStartCloseChanged: if (visible && !manualView) frame(startClose)
        onVisibleChanged: if (visible && !manualView) frame(startClose)
        GameBoard {
            id: board
            objectName: viewport.visible ? "board_elements":""
            readonly property real ratio: columnsCount===7 ? 6/7 : 1
            width: viewport.mapWidth*viewport.zoom; height: width*ratio
            x: viewport.insetX; y: viewport.insetY
            highlightedSeat:root.highlightedSeat
            lightPulse:.84+.16*Math.sin(sky.phase(1900)*2*Math.PI)
            game: root.game; identity: root.pane.identity
            core: root.pane.core; trap: root.pane.trap
            placementHint: settingUp ? root.pane.statusText : ""
            settingUp: root.pane.settingUp; selected: root.pane.selected; myTurn: root.pane.myTurn; choosing: root.pane.choosing
            onFocusedTileChanged: {
                if(!focusedTile || !viewport.enlarged)return
                const p=focusedTile.mapToItem(viewport,0,0)
                if(p.x<0 || p.y<0 || p.x+tileSize>viewport.width || p.y+tileSize>viewport.height)
                    viewport.centerAt(viewport.tileCenter(focusedTile.cell))
            }
            onCellPicked: cell=>root.pane.pick(cell,board)
            onElementPicked: kind=>root.pane.act("choose",{choice:kind})
            onPieceHeard: kind=>root.pane.feedback("piece-"+kind)
            onImpactCue: (kind, point) => root.pane.elementContact(board, kind, point)
            // Return to the whole table once, after the last local fight.
            // Later turns must not steer a spectator's camera.
            onEffectRunningChanged: {
                if (!effectRunning && viewport.enlarged && game.phase==="playing" &&
                    root.pane.me.score===0 && (motion.attacker===identity || motion.defender===identity))
                    viewport.frame(false)
            }
            onChoosingChanged: if (choosing) Qt.callLater(function() {
                if (!board.choosing || !board.visible) return
                if (!viewport.enlarged && !viewport.manualView && board.tileSize<31) viewport.frame(true)
                if (!viewport.enlarged) return
                const area = board.duelBounds
                const p = board.mapToItem(viewport, area.x, area.y)
                if (p.x < 0 || p.y < 0 || p.x + area.width > viewport.width || p.y + area.height > viewport.height)
                    viewport.positionAt(board.x+area.x+(area.width-viewport.width)/2,
                                        board.y+area.y+(area.height-viewport.height)/2, true)
            })
            onSelectedChanged: if (selected>=0 && tileSize<26 && !viewport.manualView)
                Qt.callLater(function() { if (board.selected>=0 && board.visible) viewport.frame(true) })
        }
    }
    Repeater {
        model: root.gutter>0 && viewport.enlarged ? 2 : 0
        Rectangle {
            required property int index
            readonly property bool local:index===root.pane.me.team
            readonly property real length:4*(root.portraitSize+6)
            width: root.sideRanks ? 3 : length
            height: root.sideRanks ? length : 3
            x: root.sideRanks ? (local ? root.gutter-width : root.width-root.gutter) : (root.width-width)/2
            y: root.sideRanks ? (root.height-height)/2 : (local ? root.height-root.gutter : root.gutter-height)
            radius:1.5; color:Info.color(index)
        }
    }
    Repeater {
        model: viewport.visible ? root.pane.players.length : 0
        ArcadeAvatar {
            required property int index
            focusBoard:root; pane: root.pane; seat: index
            z:2
            readonly property bool inMargin:root.gutter>0 && !byCamp
            readonly property bool localTeam:player.team===root.pane.me.team
            // In the overview each pair fits the empty corner beside its two camps.
            readonly property bool byCamp: board.columnsCount===23 && !viewport.enlarged
            readonly property point corner: {
                const horizontal=index%4<2
                const dx=(horizontal ? 2.1 : .86)*board.tileSize
                const dy=(horizontal ? .86 : 2.1)*board.tileSize
                return Qt.point(index===0 || index>=5 ? board.width-dx : dx,
                                index<3 || index===7 ? board.height-dy : dy)
            }
            // The host can already have advanced the turn while a move is still travelling.
            turnMarker:root.pane.marksTurn(root.pane.players[index],board)
            width:byCamp ? Math.min(66,board.tileSize*1.6) : root.portraitSize
            height:width
            readonly property real slot: (Math.floor(index/2)-1.5)*(width+6)-width/2
            x: {
                if(byCamp) return viewport.x+board.x-viewport.contentX+corner.x-width/2
                if(inMargin) return root.sideRanks ? (localTeam ? 4 : root.width-width-4) : root.width/2+slot
                return index%2 ? root.width-width-3 : 3
            }
            y: {
                if (byCamp) return viewport.y+board.y-viewport.contentY+corner.y-height/2
                if(inMargin) return root.sideRanks ? root.height/2+slot : (localTeam ? root.height-height-4 : 4)
                return Math.floor(index/2)*(height+2)+3
            }
            opacity: highlighted || speaking || turnMarker ? 1 :
                player.score===0 && (root.game.phase==="playing" || root.game.phase==="duel") ? .44 : mine ? 1 : .79
        }
    }
}
