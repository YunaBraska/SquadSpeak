pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property var units: d.units || []
    readonly property bool paired: game.capacity>2
    readonly property bool hex: game.teams===3
    readonly property int columns: paired ? 9 : 7
    readonly property int rows: paired ? 9 : 6
    readonly property int perSeat: paired ? 3 : 6
    readonly property int side: game.sides?.[seat] ?? 0
    readonly property int moves: d.moves || 0
    readonly property bool myTurn: d.turn===seat
    readonly property real edge: field.width/columns
    readonly property var camera: map
    property int picked: -1
    property int element: -1
    onMovesChanged: {
        picked=-1; element=-1
        if(moves>0) { cue(d.carrier>=0?"piece-core":"game-move");flash.restart() }
    }

    // Orient every seat with its own team's camp at the bottom.
    function center(pos) {
        if(!paired) return Qt.point(seat===1 ? 6-pos%7 : pos%7,seat===1 ? 5-Math.floor(pos/7) : Math.floor(pos/7))
        let x=pos%9-4,y=Math.floor(pos/9)-4
        const steps=side*(game.teams===2 ? 2 : 1)
        for(let i=0;i<steps;++i) {
            const next=y
            y=hex ? -x-y : -x
            x=next
        }
        return Qt.point(4+x+(hex ? y/2 : 0),4+y*(hex ? .8660254 : 1))
    }
    function camp(pos) {
        if(!paired) return pos<7 ? 1 : pos>=35 ? 0 : -1
        const x=pos%9-4,y=Math.floor(pos/9)-4
        if(hex) return y===4 ? 0 : x+y===-4 ? 1 : x===4 ? 2 : -1
        if(Math.abs(x)<=2 && Math.abs(y)===4) return y>0 ? 0 : game.teams===2 ? 1 : 2
        if(game.teams===4 && Math.abs(y)<=2 && Math.abs(x)===4) return x<0 ? 1 : 3
        return -1
    }
    function distance(dst) {
        if(picked<0 || !units[picked])return 0
        const pos=units[picked][0], x=pos%columns-dst%columns, y=Math.floor(pos/columns)-Math.floor(dst/columns)
        if(x && y && !(hex && x+y===0))return 0
        return Math.max(Math.abs(x),Math.abs(y))
    }
    function allowed(dst,steps,target) {
        if(!myTurn || steps<1 || steps>2)return false
        const u=units[picked],cost=steps-1+(element>=0?2:0)
        if(cost>d.mana[seat] || (cost && d.carrier===picked))return false
        if(steps===2 && units.some(v=>v[0]===(u[0]+dst)/2))return false
        return target<0 || (game.sides[Math.floor(target/perSeat)]!==side &&
                             ((element<0?u[1]:element)+1)%3===units[target][1])
    }
    ArcadeLandscape { scene: "forest"; match: root.game.id||"" }
    Rectangle { anchors.fill: parent; color: "#63111026" }
    Rectangle {
        id: status
        width: parent.width; height: root.height<340 ? 26 : 40
        color: "#b5101b31"
        Text {
            anchors.left: parent.left; anchors.leftMargin: 9; anchors.verticalCenter: parent.verticalCenter
            text: "◆ "+(root.d.mana?.[root.seat]||0)
            color: "#68e5ff"; font.bold: true
        }
        Text {
            width: parent.width-130; anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter
            text: Info.turnLabel(root.pane.players,root.seat,root.d.turn)
            color: root.myTurn ? "#ffe49a" : "#f2f7ff"; font.bold: true; textFormat: Text.PlainText
            elide: Text.ElideRight; font.pixelSize: Theme.fontSize(15)
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 9; anchors.verticalCenter: parent.verticalCenter
            text: root.moves+"/"+Math.max(120,root.game.capacity*30)
            color: "#c5d5e9"; font.bold: true; font.pixelSize: Theme.fontSize(12)
        }
    }
    Row {
        id: goal
        objectName: "relicGoal"
        visible: root.height>385
        anchors.horizontalCenter: parent.horizontalCenter; y: status.height+3; spacing: 5
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Bring two relics home")
        ToolTip.visible: goalHover.hovered
        ToolTip.text: Accessible.name
        HoverHandler { id: goalHover }
        Image { source: Info.art(15); width: 23; height: width; fillMode: Image.PreserveAspectFit }
        Text { anchors.verticalCenter: parent.verticalCenter; text: "×2  →"; color: "#ffedb9"; font.bold: true }
        Glyph { anchors.verticalCenter: parent.verticalCenter; symbol: "home"; color: Info.color(root.side); description: goal.Accessible.name }
    }
    ArcadeViewport {
        id: map
        gameId: "relic"
        anchors.fill: parent
        anchors.topMargin: goal.visible ? goal.y+goal.height+3 : status.height
        anchors.bottomMargin: 45
        readonly property real across: root.game.teams===4 ? 11.4 : root.columns
        readonly property real down: root.rows+(root.hex ? 1.1 : 2.7)
        mapWidth: Math.max(0,Math.min(width,height*across/down))
        mapHeight: mapWidth*down/across
        detailZoom: Math.max(1.6,across*52/Math.max(1,mapWidth))
        home: {
            const pos=root.units[root.picked>=0 ? root.picked : root.seat*root.perSeat]?.[0]
            if(pos===undefined)return Qt.point(.5,.5)
            const c=root.center(pos)
            return Qt.point(.5+(c.x-(root.columns-1)/2)/across,.5+(c.y-(root.rows-1)/2)/down)
        }
        Item {
            id: field
            width: map.mapWidth*map.zoom*root.columns/map.across; height: root.edge*root.rows
            x: (map.contentWidth-width)/2; y: (map.contentHeight-height)/2
            function cx(pos) {return root.center(pos).x*root.edge}
            function cy(pos) {return root.center(pos).y*root.edge}
            Repeater {
                model: root.columns*root.rows
                Button {
                    id: tile
                    objectName: "relicTile_"+index
                    required property int index
                    readonly property int unit: root.units.findIndex(p=>p[0]===index)
                    readonly property int base: root.camp(index)
                    readonly property color ink: Info.color(base)
                    readonly property int steps: root.distance(index)
                    readonly property bool moveHere: visible && root.allowed(index,steps,unit)
                    readonly property bool mine: unit>=0 && Math.floor(unit/root.perSeat)===root.seat
                    visible: !root.hex || Math.abs(index%9+Math.floor(index/9)-8)<=4
                    x: field.cx(index); y: field.cy(index); width: root.edge; height: width
                    enabled: root.myTurn && (moveHere || mine)
                    padding: 0
                    background: Rectangle {
                        radius: root.hex ? width/2 : width*.16
                        color: tile.moveHere ? "#866d5328" : tile.base>=0 ? Qt.tint("#dd142238",Qt.alpha(tile.ink,.38)) :
                               tile.index%2 ? "#c1234052" : "#c4315962"
                        border.color: tile.activeFocus || (tile.mine && tile.unit===root.picked) ? "white" :
                                      tile.moveHere ? "#ffdb76" : tile.base>=0 ? Qt.alpha(tile.ink,.8) : "#aa102436"
                        border.width: tile.moveHere || (tile.mine && tile.unit===root.picked) ? 2 : 1
                        Image { anchors.fill: parent; source: tile.index===root.d.stone?Info.art(15):""; fillMode: Image.PreserveAspectFit }
                        Text {
                            anchors.centerIn: parent; font.bold: true; color: "#ffe672"; style: Text.Outline; styleColor: "#111527"
                            visible: tile.moveHere && tile.unit<0 && tile.index!==root.d.stone
                            text: tile.steps===2 ? "2 ◆" : "1"
                            font.pixelSize: Math.min(16,root.edge*.36)
                        }
                    }
                    onClicked: {
                        if(moveHere) {root.play({op:"move",unit:root.picked,to:index,kind:root.element});root.picked=-1}
                        else {root.picked=root.picked===unit ? -1 : unit;root.cue("game-choose")}
                        root.element=-1
                    }
                }
            }
            Repeater {
                model: root.units.length
                Item {
                    id: token
                    required property int index
                    readonly property int player: Math.floor(index/root.perSeat)
                    readonly property var row: root.units[index]||[0,0]
                    readonly property bool own: player===root.seat
                    readonly property int side: root.game.sides?.[player] ?? 0
                    // Animate moves in board coordinates. Pinching must move the piece and its cell together.
                    readonly property point cell: root.center(row[0])
                    property real column: cell.x
                    property real rank: cell.y
                    objectName: "relicPiece_"+index
                    width: root.edge; height: width; x: column*width; y: rank*height
                    Behavior on column { NumberAnimation { duration: Theme.reducedMotion ? 0 : 360 } }
                    Behavior on rank { NumberAnimation { duration: Theme.reducedMotion ? 0 : 360 } }
                    Image {
                        anchors.fill: parent; anchors.margins: Math.max(2,width*.07)
                        source: "games/elements/"+["water","fire","ice"][token.index===root.picked&&root.element>=0?root.element:token.row[1]]+".png"
                        fillMode: Image.PreserveAspectFit
                    }
                    Image { visible: token.index===root.d.carrier; width: parent.width*.6; height: width; source: Info.art(15) }
                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width*.76; height: Math.max(5,root.edge*.14); radius: height/2
                        color: Info.playerColor(token.player)
                        border.width: token.own ? 1 : 0; border.color: "white"
                        Rectangle {
                            visible: root.paired
                            anchors.centerIn: parent; rotation: 45
                            width: parent.height*1.25; height: width; radius: 1
                            color: Info.color(token.side); border.color: "#162035"
                        }
                    }
                    Text {
                        visible: token.own && root.myTurn && root.picked<0
                        color: "#ffffff"; style: Text.Outline; styleColor: "#102434"; font.pixelSize: Math.max(9,root.edge*.29)
                        anchors.horizontalCenter: parent.horizontalCenter; y: -height*.52
                        text: "▼"
                    }
                }
            }
            Rectangle {
                width: root.edge; height: width; x: field.cx(root.d.to||0); y: field.cy(root.d.to||0)
                color: "#fff299"; opacity: 0; radius: root.hex ? width/2 : width*.16
                NumberAnimation on opacity { id: flash; from:.65;to:0;running:false;duration:Theme.reducedMotion ? 0 : 680 }
            }
            Repeater {
                model: root.game.teams||0
                Rectangle {
                    id: team
                    required property int index
                    readonly property int side: (index-root.side+root.game.teams)%root.game.teams
                    readonly property bool vertical: root.game.teams===4 && side%2===1
                    readonly property real size: Math.min(46,root.edge*.98)
                    readonly property int score: root.pane.players.reduce((sum,p)=>sum+(p.team===index?p.score:0),0)
                    readonly property real length: size*(root.paired ? 3.2 : 2.2)
                    color: "#ec121c31"; border.color: Info.color(index); radius: size/2
                    width: vertical ? size : length; height: vertical ? length : size
                    x: vertical ? (side===1 ? -1.12*root.edge : field.width+.14*root.edge) :
                       root.hex && side ? (side===1 ? 0 : field.width-width) : (field.width-width)/2
                    y: vertical ? (field.height-height)/2 : side ? (root.hex ? -.43 : -1.19)*root.edge :
                       field.height+(root.hex ? -.38 : .17)*root.edge
                    Repeater {
                        model: root.paired ? 2 : 1
                        ArcadeAvatar {
                            required property int index
                            readonly property bool reversePair: root.game.teams===4 ? team.side>=2 : team.side!==0
                            pane: root.pane
                            seat: team.index+(root.paired && reversePair ? 1-index : index)*root.game.teams
                            width: team.size*.94; height: width
                            x: (team.vertical || !index ? .03*team.size : team.width-width-.03*team.size)
                            y: (!team.vertical || !index ? .03*team.size : team.height-height-.03*team.size)
                            Rectangle {
                                visible: root.d.turn===parent.seat
                                anchors.fill: parent; anchors.margins: -2
                                color: "transparent"; border.width: 2; border.color: "#ffe283"; radius: width/2
                            }
                        }
                    }
                    Text {
                        x: (root.paired ? (parent.width-width)/2 : parent.width-width-4)
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#ffe4a0"; font.bold: true; font.pixelSize: Math.min(15,team.size*.43)
                        text: "✦"+team.score
                        ToolTip.visible: teamHover.hovered
                        ToolTip.text: Info.teamName(root.game.id,team.index)
                        HoverHandler { id: teamHover }
                    }
                }
            }
        }
    }
    Row {
        id: legend
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: (45-height)/2
        spacing: 6
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "↻  2 ◆"
            visible: choices.visible; color: "#68e5ff"; font.bold: true
        }
        Row {
            visible: !choices.visible; spacing: 5
            Accessible.role: Accessible.Graphic
            Accessible.name: qsTranslate("GamePane","Water beats Fire. Fire beats Ice. Ice beats Water.")
            Repeater {
                model: ["water","fire","ice","water"]
                Row {
                    required property string modelData
                    required property int index
                    spacing: 5
                    Text { visible: parent.index>0; anchors.verticalCenter: parent.verticalCenter; text: "›"; color: "#ffe59d"; font.bold: true; font.pixelSize: 20 }
                    Image { source: "games/elements/"+parent.modelData+".png"; width: 29; height: width; fillMode: Image.PreserveAspectFit }
                }
            }
        }
        Row {
            id: choices
            visible: root.picked>=0 && root.d.carrier!==root.picked && root.d.mana?.[root.seat]>=2
            spacing: 5
            Repeater {
                model:["water","fire","ice"]
                Button {
                    id: elementButton
                    required property int index
                    required property string modelData
                    Accessible.name: [qsTranslate("GamePane","Water"),qsTranslate("GamePane","Fire"),qsTranslate("GamePane","Ice")][index]
                    width: Math.min(58,root.width/5); height: 40; padding: 2
                    background: Rectangle { radius: 8; color: "#e71c2e45"; border.color: root.element===elementButton.index?"#ffe283":"#608698" }
                    contentItem: Image { source: "games/elements/"+elementButton.modelData+".png"; fillMode: Image.PreserveAspectFit }
                    onClicked: {root.element=root.element===index?-1:index;root.cue("piece-"+modelData)}
                }
            }
        }
    }
}
