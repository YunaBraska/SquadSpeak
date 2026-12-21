pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property var units: d.units || []
    readonly property bool paired: game.capacity>2
    readonly property bool hex: game.teams===3
    readonly property int columns: paired ? 9 : 7
    readonly property int rows: paired ? 9 : 6
    readonly property int perSeat: paired ? 3 : 6
    readonly property int side: game.sides?.[seat] ?? 0
    readonly property int bonus: d.cards?.[side] ?? -1
    readonly property int price: bonus===1 ? 1 : 2
    readonly property int moves: d.moves || 0
    readonly property bool myTurn: d.turn===seat
    readonly property real edge: field.width/columns
    // Predict the full-height board before allocating a bottom legend. Using
    // the already shortened viewport would make this decision oscillate.
    readonly property bool flanks: height>300 && !map.enlarged &&
        width-(height-status.height)*map.across/map.down>=2*192
    readonly property real flank: Math.max(0,(width-map.mapWidth)/2)
    readonly property int carrierSeat: d.carrier>=0 ? Math.floor(d.carrier/perSeat) : -1
    readonly property var camera: map
    readonly property bool effectRunning: flash.running || pass.running
    property int picked: -1
    property int element: -1
    property int previousCarrier: -1
    property int observedMoves: -1
    property var lastPositions: []
    onDChanged: {
        const next=d.carrier ?? -1, prev=previousCarrier
        if(observedMoves>=0 && observedMoves!==d.moves) {
            const portalUsed=(d.units||[]).some((u,i)=>u[0]!==lastPositions[i] &&
                d.gates?.includes(u[0]) && d.gates.includes(lastPositions[i]))
            cue(portalUsed?"game-phase":prev!==next?"piece-core":"game-move")
            flash.restart()
        }
        observedMoves=d.moves??-1
        lastPositions=(d.units||[]).map(u=>u[0])
        previousCarrier=next
        if (prev<0 || next<0 || prev===next || !d.units?.[prev] || !d.units[next]) return
        const a=Math.floor(prev/perSeat), b=Math.floor(next/perSeat)
        if (a===b || game.sides[a]!==game.sides[b] || d.units[prev][0]<0) return
        pass.sourceCell=d.units[prev][0]
        pass.goalCell=d.units[next][0]
        pass.launch()
    }
    onMovesChanged: {
        picked=-1; element=-1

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
    function portal(dst) {
        const pos=units[picked]?.[0]
        return dst!==pos && d.gates?.includes(pos) && d.gates.includes(dst)
    }
    function allowed(dst,steps,target) {
        if(!myTurn || picked<0)return false
        if(portal(dst))return target<0 && element<0 && picked!==d.carrier
        if(steps<1 || steps>2)return false
        const u=units[picked],cost=(bonus===0?0:steps-1)+(element>=0?price:0)
        if(cost>d.mana[seat] || (d.carrier===picked && (steps>1 || element>=0)))return false
        if(steps===2 && units.some(v=>v[0]===(u[0]+dst)/2))return false
        if(target>=0 && picked===d.carrier && Math.floor(target/perSeat)!==seat &&
           game.sides[Math.floor(target/perSeat)]===side)return true
        return target<0 || (game.sides[Math.floor(target/perSeat)]!==side &&
                             ((element<0?u[1]:element)+1)%3===units[target][1])
    }
    ArcadeLandscape { id:landscape; scene: "relic"; match: root.game.id||"" }
    Rectangle { anchors.fill: parent; color: "#24111026" }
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
            anchors.right: parent.right; anchors.rightMargin: 9; anchors.verticalCenter: parent.verticalCenter
            text: root.moves+"/"+Math.max(120,root.game.capacity*30)
            color: "#c5d5e9"; font.bold: true; font.pixelSize: Theme.fontSize(12)
        }
    }
    Row {
        id: goal
        objectName: "relicGoal"
        anchors.horizontalCenter:status.horizontalCenter;anchors.verticalCenter:status.verticalCenter
        spacing:5
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Bring two relics home")
        ArcadeToken { kind:"relic"; width:23; height:width }
        Text { anchors.verticalCenter: parent.verticalCenter; text: "×2  →"; color: "#ffedb9"; font.bold: true }
        Glyph { anchors.verticalCenter: parent.verticalCenter; symbol: "home"; color: Info.color(root.side); description: goal.Accessible.name }
    }
    ArcadeViewport {
        id: map
        gameId: "relic"
        anchors.fill: parent
        anchors.topMargin:status.height
        anchors.bottomMargin: root.flanks ? 2 : 45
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
            Canvas {
                // Transform the texture when zooming. Keep it independent of turn data.
                width:root.columns*80;height:root.rows*80
                scale:field.width/width;transformOrigin:Item.TopLeft
                readonly property bool hex:root.hex
                onHexChanged:requestPaint()
                onWidthChanged:requestPaint()
                onPaint:{
                    const c=getContext("2d");c.reset();c.scale(80,80)
                    Scenery.paving(c,root.columns,root.rows,hex,true)
                }
            }
            SceneMotion.Handoff {
                id: pass
                property int sourceCell: 0
                property int goalCell: 0
                from: Qt.point(field.cx(sourceCell)+width/2,field.cy(sourceCell)+height/2)
                to: Qt.point(field.cx(goalCell)+width/2,field.cy(goalCell)+height/2)
                lift: root.edge*.58; width:root.edge*.6; height:width; z:8
                Rectangle { anchors.fill:parent; radius:width/2; color:"#64ffdf6f"; scale:1+pass.arc }
                ArcadeToken { anchors.fill:parent; kind:"relic" }
            }
            Repeater {
                id: squares
                model: root.columns*root.rows
                Button {
                    id: tile
                    objectName: "relicTile_"+index
                    required property int index
                    readonly property int unit: root.units.findIndex(p=>p[0]===index)
                    readonly property int base: root.camp(index)
                    readonly property color ink: Info.color(base)
                    readonly property int steps: root.distance(index)
                    readonly property bool objective: index===root.d.stone
                    readonly property bool moveHere: visible && root.allowed(index,steps,unit)
                    readonly property bool passing: unit>=0 && root.game.sides?.[Math.floor(unit/root.perSeat)]===root.side
                    readonly property bool mine: unit>=0 && Math.floor(unit/root.perSeat)===root.seat
                    visible: !root.hex || Math.abs(index%9+Math.floor(index/9)-8)<=4
                    x: field.cx(index); y: field.cy(index); width: root.edge; height: width
                    enabled: root.myTurn && (moveHere || mine)
                    padding: 0
                    background: Rectangle {
                        radius: root.hex ? width/2 : width*.16
                        color: tile.moveHere ? (tile.passing ? "#7756efca" : "#ae75451a") : tile.base>=0 ? Qt.alpha(tile.ink,.65) : "transparent"
                        border.color: tile.activeFocus || (tile.mine && tile.unit===root.picked) ? "white" :
                                      tile.moveHere ? (tile.unit<0 ? "#ffdb76" : tile.passing ? "#61ffd5" : "#ff746e") : tile.base>=0 ? Qt.alpha(tile.ink,.8) : "transparent"
                        border.width: tile.moveHere || (tile.mine && tile.unit===root.picked) ? 2 : 1
                        Rectangle {
                            anchors.centerIn:parent; width:parent.width*.87;height:width;radius:width/2
                            visible: !!root.d.gates?.includes(tile.index)
                            readonly property bool paired:!!root.d.gates?.includes(root.units[root.picked]?.[0])
                            color:paired?"#a07650da":"#664e2397";border.color:paired?"#fbefac":"#d2adff";border.width:paired?3:2
                            Rectangle { anchors.centerIn:parent;width:parent.width*.68;height:width;radius:width/2
                                color:"#533d4a9e";border.color:"#91f9ff";border.width:2 }
                        }
                        Loader {
                            active: tile.objective
                            anchors.centerIn: parent
                            width: tile.width*(tile.moveHere ? .56 : 1); height: width
                            anchors.verticalCenterOffset: tile.moveHere ? -tile.height*.20 : 0
                            sourceComponent: ArcadeToken { objectName:"relicGem"; kind:"relic" }
                        }
                        Loader {
                            active: tile.moveHere && tile.unit<0
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: tile.objective ? tile.height*.28 : 0
                            scale: tile.objective ? Math.min(1,tile.height*.32/Math.max(1,height)) : 1
                            sourceComponent: Row {
                                objectName:"relicStep_"+tile.steps
                                readonly property bool jump:root.portal(tile.index)
                                spacing:2
                                Repeater {
                                    model:parent.jump ? 0 : tile.steps
                                    Item {
                                        required property int index
                                        width:Math.min(9,root.edge*.19); height:width*1.9
                                        y:index?-2:2; rotation:index?-15:15
                                        Rectangle { width:parent.width;height:width*1.18;radius:width*.48;color:"#ffefb6" }
                                        Rectangle { width:parent.width*.76;height:width*.72;radius:width*.27;color:"#ffefb6";anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter }
                                    }
                                }
                                Text {
                                    visible:parent.jump || (tile.steps===2 && root.bonus!==0)
                                    text:parent.jump ? "↯" : "◆"; color:"#ffe672";font.bold:true
                                    font.pixelSize: Math.min(16,root.edge*.32)
                                }
                            }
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
                    opacity:root.emphasis(player)
                    required property int index
                    readonly property int player: Math.floor(index/root.perSeat)
                    readonly property var row: root.units[index]||[0,0]
                    readonly property bool own: player===root.seat
                    readonly property int side: root.game.sides?.[player] ?? 0
                    // Animate moves in board coordinates. Pinching must move the piece and its cell together.
                    readonly property point cell: root.center(row[0])
                    SceneMotion.Travel {
                        id:jump;clock:landscape;destination:token.cell
                        duration:token.index===root.d.carrier ? 465 : 380
                        smooth:true;animate:token.visible
                        readonly property real fraction: moving && landscape.activeScene ?
                            walked/Math.max(.001,walked+Math.hypot(destination.x-cx,destination.y-cy)) : 0
                    }
                    objectName: "relicPiece_"+index
                    width:root.edge; height:width; x:jump.cx*width; y:jump.cy*height
                    z:jump.moving ? 2 : 1
                    SceneMotion.GroundShadow {
                        id:sole
                        anchors.horizontalCenter:parent.horizontalCenter
                        width:token.width*.67;y:token.height*.77
                        elevation:token.height*(token.index===root.d.carrier?.15:.31)*4*jump.fraction*(1-jump.fraction)
                    }
                    Image {
                        anchors.fill: parent; anchors.margins: Math.max(2,width*.07)
                        transform:Translate {y:-sole.elevation}
                        rotation:token.index===root.d.carrier ? -9 : 0
                        Behavior on rotation {NumberAnimation{duration:Theme.reducedMotion?0:180}}
                        sourceSize: Qt.size(128,128); source: "games/elements/"+["water","fire","ice"][token.index===root.picked&&root.element>=0?root.element:token.row[1]]+".png"
                        fillMode: Image.PreserveAspectFit
                    }
                    Loader {
                        active:root.picked===root.d.carrier && root.picked>=0 && token.side===root.side &&
                            !token.own && !!squares.itemAt(token.row[0])?.moveHere
                        anchors.right:parent.right;anchors.bottom:parent.bottom
                        width:Math.max(21,root.edge*.5);height:width
                        sourceComponent:Rectangle {
                            objectName:"relicReceiver_"+token.index
                            radius:height/2;color:"#092c3c";border.color:"#80ffcc";border.width:2
                            Text { anchors.centerIn:parent;text:"⇄";font.pixelSize:parent.height*.73;font.bold:true;color:"#88ffdd" }
                        }
                    }
                    Row {
                        anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;spacing:3;z:4
                        Repeater {
                            model:root.picked===token.index ? (root.d.carrier!==token.index && (root.bonus===0 || root.d.mana[root.seat]>(root.element>=0?root.price:0))?2:1):0
                            Rectangle {width:parent.parent.width*.17;height:width*.56;radius:2;color:"#fff7af";border.color:"#372847"}
                        }
                    }
                    Loader { y:-sole.elevation;active: token.index===root.d.carrier && !pass.running; width: parent.width*.6; height: width; sourceComponent: ArcadeToken {kind:"relic"} }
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
                        visible: token.side!==root.side && !!squares.itemAt(token.row[0])?.moveHere
                        anchors.centerIn:parent
                        text:"⚔"
                        color:"#ff746e"; style:Text.Outline;styleColor:"#07112e"
                        font.bold:true;font.pixelSize:Math.min(26,root.edge*.5)
                    }
                    Text {
                        visible: token.own && root.myTurn && root.picked<0
                        color: "#ffffff"; style: Text.Outline; styleColor: "#102434"; font.pixelSize: Math.max(9,root.edge*.29)
                        anchors.horizontalCenter: parent.horizontalCenter; y: -height*.52
                        text: "▼"
                    }
                }
            }
            // Keep the footprint of the preceding move until the next one.
            Item {
                visible: root.moves>0 && root.d.from>=0 && root.d.to>=0 && root.d.from!==root.d.to
                readonly property real dx:field.cx(root.d.to??0)-field.cx(root.d.from??0)
                readonly property real dy:field.cy(root.d.to??0)-field.cy(root.d.from??0)
                x:field.cx(root.d.from??0)+root.edge/2
                y:field.cy(root.d.from??0)+root.edge/2
                rotation:Math.atan2(dy,dx)*180/Math.PI
                opacity:flash.running ? 1 : .72
                Text {
                    x:Math.hypot(parent.dx,parent.dy)*.5-width/2; y:-height/2
                    text:root.d.gates?.includes(root.d.to) ? "✦" : "➤"
                    font.pixelSize:Math.min(24,root.edge*.32)
                    color:"#ffecac";style:Text.Outline;styleColor:"#172846"
                }
            }
            ArcadeBurst {
                id:flash; width:root.edge*1.95; height:width
                x:field.cx(root.d.to??0)+(root.edge-width)/2; y:field.cy(root.d.to??0)+(root.edge-height)/2
                ink:root.d.gates?.includes(root.d.to) ? "#c39aff" : "#ffdb80"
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
                            focusBoard:root; pane: root.pane
                            seat: team.index+(root.paired && reversePair ? 1-index : index)*root.game.teams
                            width: team.size*.94; height: width
                            x: (team.vertical || !index ? .03*team.size : team.width-width-.03*team.size)
                            y: (!team.vertical || !index ? .03*team.size : team.height-height-.03*team.size)
                            turnMarker: root.d.turn===seat
                        }
                    }
                    Text {
                        objectName: "relicTeamScore_"+team.index
                        width: root.paired ? team.size-3 : implicitWidth
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 7
                        x: (root.paired ? (parent.width-width)/2 : parent.width-width-4)
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int card:root.d.cards?.[team.index]??-1
                        property bool dealt:false
                        Component.onCompleted:dealt=true
                        onCardChanged:if(dealt && root.paired)changedCard.restart()
                        Timer { id:changedCard;interval:1200 }
                        color: changedCard.running ? "#80ffdb" : "#ffe4a0"; font.bold: true
                        font.underline:changedCard.running
                        text: "✦"+team.score+(root.paired ? "\n"+(["2⇢","↻1◆","1+◆","⚔3◆"][card]||"") : "")
                        horizontalAlignment:Text.AlignHCenter; font.pixelSize:Math.min(13,team.size*.38)
                    }
                }
            }
        }
    }
    Column {
        id: options
        objectName: "relicOptions"
        // Portrait tablets have room next to the legend, but no side gutters.
        readonly property bool inlineSummary: !root.flanks && root.picked>=0 &&
            root.width>=width+legend.width+32
        visible: (root.flanks || inlineSummary) && root.d.turn>=0
        x: root.flanks ? (root.flank-width)/2 : (root.width-width-legend.width-16)/2
        y: root.flanks ? (root.height-height)/2 : parent.height-(45+height)/2
        spacing: 10
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
            visible: root.picked>=0 || root.carrierSeat>=0
            Image {
                visible: root.picked>=0
                width: root.flanks ? 44 : 32; height: width; sourceSize: Qt.size(96,96)
                source: !visible ? "" : "games/elements/"+["water","fire","ice"][root.element>=0 ? root.element : root.units[root.picked]?.[1]??0]+".png"
            }
            ArcadeToken { visible: root.carrierSeat>=0 && root.picked<0; kind:"relic"; width:38; height:width }
            ArcadeAvatar {
                visible: root.carrierSeat>=0 && root.picked<0
                pane:root.pane; seat:Math.max(0,root.carrierSeat); width:38; height:width
            }
            Text {
                visible: root.picked>=0
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if(!visible)return ""
                    let steps=0, passes=0
                    for(let i=0;i<squares.count;i++) {
                        const t=squares.itemAt(i)
                        if(!t?.moveHere)continue
                        if(t.passing)passes++;else steps++
                    }
                    return "➜ "+steps+(passes ? "   ⇄ "+passes : "")
                }
                font.bold:true; color:"#ffde83"; style:Text.Outline;styleColor:"#122230"
            }
        }
    }
    Row {
        id: legend
        x: root.flanks ? root.width-(root.flank+width)/2 :
            options.visible ? options.x+options.width+16 : (root.width-width)/2
        y: root.flanks ? root.height*.5 : parent.height-(45+height)/2
        spacing: 6
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "↻  "+root.price+" ◆"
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
                    Image { sourceSize: Qt.size(128,128); source: "games/elements/"+parent.modelData+".png"; width: 29; height: width; fillMode: Image.PreserveAspectFit }
                }
            }
        }
        Row {
            id: choices
            visible: root.picked>=0 && root.d.carrier!==root.picked && root.d.mana?.[root.seat]>=root.price
            spacing: 5
            Repeater {
                model:["water","fire","ice"]
                Button {
                    id: elementButton
                    required property int index
                    required property string modelData
                    Accessible.name: [qsTranslate("GamePane","Water"),qsTranslate("GamePane","Fire"),qsTranslate("GamePane","Ice")][index]
                    width: Math.min(58,root.flanks ? (root.flank-86)/3 : root.width/5); height: 40; padding: 2
                    background: Rectangle { radius: 8; color: "#e71c2e45"; border.color: root.element===elementButton.index?"#ffe283":"#608698" }
                    contentItem: Image { sourceSize: Qt.size(128,128); source: "games/elements/"+elementButton.modelData+".png"; fillMode: Image.PreserveAspectFit }
                    onClicked: {root.element=root.element===index?-1:index;root.cue("piece-"+modelData)}
                }
            }
        }
    }
}
