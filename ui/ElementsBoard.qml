pragma ComponentBehavior: Bound
import QtQuick

ArcadeBoard {
    id: root
    readonly property alias camera: viewport
    readonly property alias effectRunning: board.effectRunning
    // Reserve the excess space around a square map independently of zoom.
    // Zooming must not resize the viewport and reset a manual camera.
    readonly property real portraitSize: Math.min(56,height/8,width/10)
    readonly property bool sideRanks: width>=height*.95
    readonly property real gutter: board.columnsCount===23 ? portraitSize+8 : 0
    ArcadeLandscape { scene:"elements"; match:root.game.id || ""; visible:viewport.visible }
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
        home: {
            if (board.choosing) return tileCenter(board.fighter)
            if (board.selected>=0) return tileCenter(board.selected)
            let left=1, top=1, right=0, bottom=0
            const pieces=board.game.board||[]
            for(let i=0;i<pieces.length;++i) {
                if(pieces[i].owner!==board.identity) continue
                const p=tileCenter(i)
                left=Math.min(left,p.x); right=Math.max(right,p.x)
                top=Math.min(top,p.y); bottom=Math.max(bottom,p.y)
            }
            return Qt.point((left+right)/2,(top+bottom)/2)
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
            game: root.game; identity: root.pane.identity
            core: root.pane.core; trap: root.pane.trap
            settingUp: root.pane.settingUp; selected: root.pane.selected; myTurn: root.pane.myTurn; choosing: root.pane.choosing
            onCellPicked: cell=>root.pane.pick(cell,board)
            onElementPicked: kind=>root.pane.act("choose",{choice:kind})
            onPieceHeard: kind=>root.pane.feedback("piece-"+kind)
            onImpactCue: (kind, point) => root.pane.elementContact(board, kind, point)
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
        model: viewport.visible ? root.pane.players.length : 0
        ArcadeAvatar {
            required property int index
            focusBoard:root; pane: root.pane; seat: index
            z:2
            readonly property bool inMargin:root.gutter>0 && !byCamp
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
                if(inMargin) return root.sideRanks ? (index%2 ? root.width-width-4 : 4) : root.width/2+slot
                return index%2 ? root.width-width-3 : 3
            }
            y: {
                if (byCamp) return viewport.y+board.y-viewport.contentY+corner.y-height/2
                if(inMargin) return root.sideRanks ? root.height/2+slot : (index%2 ? root.height-height-4 : 4)
                return Math.floor(index/2)*(height+2)+3
            }
            opacity: mine || highlighted || speaking || turnMarker ? 1 : .79
        }
    }
}
