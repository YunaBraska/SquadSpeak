pragma ComponentBehavior: Bound
import QtQuick

ArcadeBoard {
    id: root
    readonly property alias camera: viewport
    readonly property alias effectRunning: board.effectRunning
    ArcadeViewport {
        id: viewport
        gameId: "elements"
        anchors.fill: parent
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
        onVisibleChanged: if(visible) frame(false)
        ArcadeLandscape { parent: viewport; z: -1; scene: "forest"; match: root.game.id || ""; visible: viewport.visible }
        Rectangle { anchors.fill: parent; color: "#4207132a" }
        Repeater {
            model: viewport.visible ? root.pane.players.length : 0
            ArcadeAvatar {
                required property int index
                pane: root.pane; seat: index
                z: 2
                // In the overview each pair fits the empty corner beside its two camps.
                readonly property bool byCamp: board.columnsCount===23 && !viewport.enlarged
                readonly property point corner: {
                    const horizontal=index%4<2
                    const dx=(horizontal ? 2.1 : .86)*board.tileSize
                    const dy=(horizontal ? .86 : 2.1)*board.tileSize
                    return Qt.point(index===0 || index>=5 ? board.width-dx : dx,
                                    index<3 || index===7 ? board.height-dy : dy)
                }
                width: Math.min(34,byCamp ? board.tileSize*1.6 : viewport.width/9); height: width
                x: byCamp ? board.x+corner.x-width/2 : viewport.contentX+(index%2 ? viewport.width-width-3 : 3)
                y: {
                    if (byCamp) return board.y+corner.y-height/2
                    const offset=Math.floor(index/2)*(height+2)+3
                    const below=board.columnsCount===23 && board.settingUp && viewport.home.y<.5
                    return viewport.contentY+(below ? viewport.height-offset-height : offset)
                }
                opacity: speaking || root.game.turn===identity ? 1 : .79
            }
        }
        GameBoard {
            id: board
            objectName: viewport.visible ? "board_elements":""
            readonly property real ratio: columnsCount===7 ? 6/7 : 1
            width: viewport.mapWidth*viewport.zoom; height: width*ratio
            x: viewport.insetX; y: viewport.insetY
            game: root.game; identity: root.pane.identity
            core: root.pane.core; trap: root.pane.trap
            settingUp: root.pane.settingUp; selected: root.pane.selected; myTurn: root.pane.myTurn; choosing: root.pane.choosing
            onCellPicked: cell=>root.pane.pick(cell,board)
            onElementPicked: kind=>root.pane.act("choose",{choice:kind})
            onPieceHeard: kind=>root.pane.feedbackRequested("piece-"+kind)
            onChoosingChanged: if (choosing && viewport.enlarged)
                Qt.callLater(function() { if (board.choosing) viewport.centerAt(viewport.tileCenter(board.fighter)) })
        }
    }
}
