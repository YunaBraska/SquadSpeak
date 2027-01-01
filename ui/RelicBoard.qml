pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property var units: d.units || []
    readonly property var elements: ["water","fire","ice"]
    readonly property bool paired: game.capacity>2
    // New game snapshots should not invalidate the projection of every tile.
    readonly property int teamCount: game.teams||0
    readonly property bool hex: teamCount===3
    readonly property int columns: paired ? 9 : 7
    readonly property int rows: paired ? 9 : 6
    readonly property int perSeat: paired ? 3 : 6
    readonly property int side: game.sides?.[seat] ?? 0
    readonly property int bonus: d.cards?.[side] ?? -1
    readonly property int price: bonus===1 ? 1 : 2
    readonly property int moves: d.moves || 0
    readonly property int presentedTurn: flight.running ? Math.floor(move.actor/perSeat) : d.turn??-1
    readonly property bool myTurn: !flight.running && game.phase==="playing" && d.turn===seat
    readonly property real edge: field.width/columns
    // Predict the full-height board before allocating a bottom legend. Using
    // the already shortened viewport would make this decision oscillate.
    readonly property bool flanks: height>300 && !map.enlarged &&
        width-(height-status.height)*map.across/map.down>=2*192
    readonly property real flank: Math.max(0,(width-map.mapWidth)/2)
    // Keep ownership on the original cell or fighter until contact.
    readonly property int carrying: flight.running ? (move.passing ? -1 : move.holder) : d.carrier??-1
    readonly property int carrierSeat: carrying>=0 ? Math.floor(carrying/perSeat) : -1
    readonly property var camera: map
    readonly property bool effectRunning: flash.running || flight.running
    property int picked: -1
    property int element: -1
    // Compare consecutive board snapshots only. A reconnect is not a new attack.
    property var previous: ({})
    property var move: ({})
    onDChanged: {
        const before=previous
        previous=d
        if (!visible || !before.units || !d.units || d.moves!==before.moves+1) return
        const actor=before.units.findIndex(u=>u[0]===d.from)
        if (actor<0 || !d.units[actor]) return
        const handoff=d.units[actor][0]===d.from
        const victim=handoff ? -1 : before.units.findIndex(u=>u[0]===d.to)
        const source=center(d.from), target=center(d.to)
        move={longStep:Math.hypot(target.x-source.x,target.y-source.y)>1.5,
              actor:actor, victim:victim, passing:handoff, from:d.from, to:d.to,
              kind:d.units[actor][1], pickup:before.carrier!==d.carrier,
              delivered:before.carrier>=0 && d.carrier===-1 ? game.sides[Math.floor(actor/perSeat)] : -1,
              holder:before.carrier, stone:before.stone,
              portal:before.gates?.includes(d.from) && before.gates.includes(d.to)}
        flight.launch()
    }
    onMovesChanged: { picked=-1; element=-1 }

    // Orient every seat with its own team's camp at the bottom.
    function center(pos) {
        if(!paired) return Qt.point(seat===1 ? 6-pos%7 : pos%7,seat===1 ? 5-Math.floor(pos/7) : Math.floor(pos/7))
        let x=pos%9-4,y=Math.floor(pos/9)-4
        const steps=side*(teamCount===2 ? 2 : 1)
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
        if(Math.abs(x)<=2 && Math.abs(y)===4) return y>0 ? 0 : teamCount===2 ? 1 : 2
        if(teamCount===4 && Math.abs(y)<=2 && Math.abs(x)===4) return x<0 ? 1 : 3
        return -1
    }
    readonly property var occupant: {
        const slots = new Array(columns*rows).fill(-1)
        for (let i=0; i<units.length; ++i) slots[units[i][0]]=i
        return slots
    }
    // A single, sparse set of choices drives hit testing, prices and the
    // accessible names. Camera and animation changes never recompute it.
    readonly property var actions: {
        const destinations = new Map()
        if (picked<0 || !myTurn || !units[picked]) return destinations
        const u=units[picked], start=u[0], loaded=picked===d.carrier
        const kind=element<0 ? u[1] : element
        const gates=d.gates?.includes(start) ? d.gates : []
        if (!loaded && element<0) {
            for (const cell of gates)
                if (occupant[cell]===-1) destinations.set(cell,{steps:0,cost:0,gate:true})
        }
        const directions = hex ? [-columns,1-columns,-1,1,columns-1,columns] : [-columns,-1,1,columns]
        for (const direction of directions) {
            for (let steps=1; steps<=(loaded?1:2); ++steps) {
                const cell=start+direction*steps
                if (cell<0 || cell>=occupant.length || Math.abs(start%columns-cell%columns)>steps ||
                    (hex && Math.abs(cell%9+Math.floor(cell/9)-8)>4)) break
                const cost=(element>=0 ? price : 0)+(steps===2 && bonus!==0 ? 1 : 0)
                if (cost>d.mana[seat]) break
                const target=occupant[cell]
                if (target>=0) {
                    const player=Math.floor(target/perSeat), ally=game.sides[player]===side
                    if (!gates.includes(cell) && (ally ? loaded && player!==seat : (kind+1)%3===units[target][1]))
                        destinations.set(cell,{steps:steps,cost:cost,pass:ally})
                    break
                }
                if (!gates.includes(cell)) destinations.set(cell,{steps:steps,cost:cost})
            }
        }
        return destinations
    }
    function kindLabel(kind) {
        return [qsTranslate("GamePane","Water"),qsTranslate("GamePane","Fire"),qsTranslate("GamePane","Ice")][kind]
    }
    function cardSymbol(card) {
        return ["2⇢","↻1◆","1+◆","⚔3◆"][card] || ""
    }
    // Both score displays follow the physical arrival, including passes into camp.
    readonly property var scores: {
        const totals=Array(teamCount).fill(0)
        for(const p of pane.players)totals[p.team]+=p.score
        if(flight.running && move.delivered>=0)totals[move.delivered]--
        return totals
    }
    ArcadeLandscape { scene: "relic"; match:root.game.id || ""; created:root.game.created || 0 }
    Rectangle { anchors.fill: parent; color: "#24111026" }
    Rectangle {
        id: status
        width: parent.width; height: root.height<340 ? 26 : 40
        color: "#b5101b31"
        Row {
            id: energy
            anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    readonly property int available: root.d.mana?.[root.seat]||0
                    readonly property bool reserved: root.element>=0 && index>=available-root.price && index<available
                    width: 10; height: width; rotation:45; radius:1
                    color:reserved ? "#664b23" : index<available ? "#5febff" : "#182c46"
                    border.color:reserved ? "#ffe283" : index<available ? "#cfedff" : "#7192a6"
                }
            }
        }
        SceneMotion.Change {
            value:root.d.mana?.[root.seat]??-1
            anchors.left:energy.right; anchors.leftMargin:4; anchors.verticalCenter:parent.verticalCenter
            font.pixelSize:13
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
        anchors.horizontalCenter:status.horizontalCenter
        anchors.horizontalCenterOffset:forecast.visible ? (forecast.width+6)/2 : 0
        anchors.verticalCenter:status.verticalCenter
        spacing:3
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Bring two relics home")
        ArcadeToken { kind:"relic"; width:23; height:width }
        Text {
            objectName:"relicProgress"
            anchors.verticalCenter: parent.verticalCenter
            text: (root.scores[root.side]||0)+(goal.effectiveLayoutDirection===Qt.RightToLeft ? "/2 ←" : "/2 →")
            color: "#ffedb9"; font.bold: true; font.pixelSize: 13
        }
        Glyph { anchors.verticalCenter: parent.verticalCenter; symbol: "home"; color: Info.color(root.side); description: goal.Accessible.name }
    }
    Row {
        id: forecast
        visible: root.paired
        anchors.right:goal.left; anchors.rightMargin:6; anchors.verticalCenter:status.verticalCenter
        spacing: 4
        Repeater {
            model:root.paired ? 2 : 0
            Row {
                id: cardSlot
                required property int index
                spacing:4
                Text {
                    anchors.verticalCenter:parent.verticalCenter
                    text:forecast.effectiveLayoutDirection===Qt.RightToLeft ? "‹" : "›"
                    color:"#ffe0a2"; visible:cardSlot.index>0; font.bold:true
                }
                Rectangle {
                    id: cardFace
                    objectName:cardSlot.index ? "relicNextCard" : "relicCurrentCard"
                    readonly property int card:root.d.cards?.[(root.side+cardSlot.index)%root.teamCount]??-1
                    width:Math.min(42,root.width*.105); height:Math.min(29,status.height-4)
                    radius:5
                    color:cardSlot.index ? "#262a43" : "#4e4329"
                    border.color:cardSlot.index ? "#93aaba" : "#ffda8b"
                    Text {
                        anchors.fill:parent; anchors.margins:2
                        text:root.cardSymbol(cardFace.card)
                        font.pixelSize:14; minimumPixelSize:8; fontSizeMode:Text.Fit; font.bold:true
                        horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                        color:cardSlot.index ? "#c3d6e4" : "#ffebae"
                    }
                    transform:Scale {
                        origin.x:cardFace.width/2
                        xScale:deal.value
                    }
                    NumberAnimation {
                        id:deal; property real value:1
                        target:deal;property:"value";from:.35;to:1;duration:350;easing.type:Easing.OutCubic
                    }
                    onCardChanged:if (root.moves && visible) deal.restart()
                }
            }
        }
    }
    ArcadeViewport {
        id: map
        gameId: "relic"
        anchors.fill: parent
        anchors.topMargin:status.height
        anchors.bottomMargin: root.flanks ? 2 : 45
        readonly property real across: root.teamCount===4 ? 11.4 : root.columns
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
            SceneCanvas {
                // Transform the texture when zooming. Keep it independent of turn data.
                // The stone ledge projects below the last playable row.
                width:root.columns*80;height:(root.rows+.5)*80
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
                id: flight
                // One clock keeps the fighter, the defeated piece, the relic
                // and the contact sound together, even during a camera pan.
                from: Qt.point(field.cx(root.move.from??0)+root.edge/2,field.cy(root.move.from??0)+root.edge/2)
                to: Qt.point(field.cx(root.move.to??0)+root.edge/2,field.cy(root.move.to??0)+root.edge/2)
                opacity:root.move.passing ? 1 : 0
                duration: (root.move.passing ? 620 : root.move.victim>=0 ? 490 : 420)
                          + (root.move.longStep && !root.move.portal ? 200 : 0)
                lift: Info.flightArc(from,to,root.edge*.58,from.y===to.y)
                width:root.edge*.6; height:width; z:8
                onLanded: {
                    if (!root.visible) return
                    const m=root.move
                    const sound=m.delivered>=0 ? "game-bell" :
                                m.victim>=0 ? ["game-reef","game-fire","game-frost"][m.kind] :
                                m.portal ? "game-phase" : m.pickup ? "piece-core" : ""
                    root.turnContact(Math.floor(m.actor/root.perSeat),sound,field,to.x,to.y)
                    if (m.victim>=0 || m.portal || m.pickup) {
                        flash.impact=m
                        flash.restart()
                    }
                }
                Rectangle { anchors.fill:parent; radius:width/2; color:"#64ffdf6f"; scale:1+flight.arc }
                ArcadeToken { anchors.fill:parent; kind:"relic" }
            }
            Repeater {
                model: root.columns*root.rows
                Button {
                    id: tile
                    objectName: "relicTile_"+index
                    required property int index
                    readonly property int unit: root.occupant[index]??-1
                    readonly property int base: root.camp(index)
                    readonly property color ink: Info.color(base)
                    readonly property var route: root.picked<0 ? undefined : root.actions.get(index)
                    readonly property int steps: route?.steps??0
                    readonly property bool objective: index===(flight.running ? root.move.stone : root.d.stone)
                    readonly property bool moveHere: visible && !!route
                    readonly property bool passing: !!route?.pass
                    readonly property bool delivers: moveHere && base===root.side && root.d.carrier>=0 &&
                        (root.picked===root.d.carrier || unit===root.d.carrier)
                    readonly property bool mine: unit>=0 && Math.floor(unit/root.perSeat)===root.seat
                    visible: !root.hex || Math.abs(index%9+Math.floor(index/9)-8)<=4
                    x: field.cx(index); y: field.cy(index); width: root.edge; height: width
                    enabled: root.myTurn && (moveHere || mine)
                    onVisualFocusChanged: if (visualFocus) map.revealControl(tile)
                    Accessible.ignored: !visible || (unit<0 && !objective && !moveHere)
                    Accessible.name: {
                        const at=String.fromCharCode(65+index%root.columns)+(Math.floor(index/root.columns)+1)
                        const player=unit>=0 ? root.pane.players[Math.floor(unit/root.perSeat)] : null
                        const figure=player ? player.name+" · "+root.kindLabel(root.units[unit][1]) : ""
                        const stone=objective || (unit>=0 && unit===root.d.carrier) ? qsTranslate("ArcadePane","Relics") : ""
                        const action=delivers ? goal.Accessible.name : unit>=0 && !passing ?
                            qsTranslate("ArcadePane","Duels") : qsTranslate("Channels","Move")
                        const move=moveHere ? action+" "+(route.gate?"↯":steps)
                            +(route.cost ? " · −"+route.cost+" ◆" : "") : ""
                        return [at,figure,stone,move].filter(Boolean).join(" · ")
                    }
                    padding: 0
                    background: Rectangle {
                        radius: root.hex ? width/2 : width*.16
                        color: tile.delivers ? "#123c4e" : tile.moveHere ? (tile.passing ? "#7756efca" : "#ae75451a") : tile.base>=0 ? Qt.alpha(tile.ink,.65) : "transparent"
                        border.color: tile.activeFocus || (tile.mine && tile.unit===root.picked) ? "white" :
                                      tile.moveHere ? (tile.unit<0 ? "#ffdb76" : tile.passing ? "#61ffd5" : "#ff746e") : tile.base>=0 ? Qt.alpha(tile.ink,.8) : "transparent"
                        border.width: tile.visualFocus ? 4 : tile.moveHere || (tile.mine && tile.unit===root.picked) ? 2 : 1
                        Rectangle {
                            anchors.centerIn:parent; width:parent.width*.87;height:width;radius:width/2
                            visible: !!root.d.gates?.includes(tile.index)
                            readonly property bool paired:visible && root.picked>=0 && !!root.d.gates?.includes(root.units[root.picked]?.[0])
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
                            active: tile.base===root.side && tile.unit<0 &&
                                (tile.delivers || (root.picked<0 && root.center(tile.index).x===(root.columns-1)/2))
                            width:tile.width*(tile.delivers ? .68 : .51);height:width
                            anchors.centerIn:parent
                            sourceComponent: Glyph {
                                objectName:"relicHome";symbol:"home"
                                color:tile.delivers ? "#ffedb9" : "#132e48"
                                Accessible.ignored:true
                            }
                        }
                        Loader {
                            active: tile.moveHere && tile.unit<0 && !tile.delivers
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: tile.objective ? tile.height*.28 : tile.route?.cost>0 ? tile.height*.15 : 0
                            scale: tile.objective ? Math.min(1,tile.height*.32/Math.max(1,height)) : 1
                            sourceComponent: Row {
                                objectName:"relicStep_"+tile.steps
                                readonly property bool jump:!!tile.route?.gate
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
                                    visible:parent.jump
                                    text:"↯"; color:"#ffe672";font.bold:true
                                    font.pixelSize: Math.min(16,root.edge*.32)
                                }
                            }
                        }
                    }
                    onClicked: {
                        if (moveHere) {
                            if (!root.play({op:"move",unit:root.picked,to:index,kind:root.element})) return
                            root.picked=-1
                        }
                        else {root.picked=root.picked===unit ? -1 : unit;root.cue("game-choose")}
                        root.element=-1
                    }
                }
            }
            Repeater {
                model: root.units.length
                Item {
                    id: token
                    // Return to camp on the same clock as the impact. A new move
                    // or a hidden board must never bring back an old reaction.
                    readonly property real regroup: index===root.move.victim && !flight.running &&
                        flash.running && flash.impact===root.move ? Math.max(0,1-flash.progress*1.7) : 0
                    opacity:root.emphasis(player)*(defeated ? 1-recoil : jumping && root.move.portal ? 1-flight.arc : 1-.65*regroup)
                    scale:defeated ? 1-.7*recoil : 1-.38*regroup*regroup
                    required property int index
                    readonly property int player: Math.floor(index/root.perSeat)
                    readonly property var row: root.units[index]||[0,0]
                    readonly property bool own: player===root.seat
                    readonly property int side: root.game.sides?.[player] ?? 0
                    readonly property var target: !own && root.picked>=0 ? root.actions.get(row[0]) : undefined
                    readonly property bool jumping: flight.running && index===root.move.actor && !root.move.passing
                    readonly property bool defeated: flight.running && index===root.move.victim
                    readonly property real recoil: defeated ? Math.max(0,(flight.progress-.68)/.32) : 0
                    readonly property point cell: root.center(defeated ? root.move.to : row[0])
                    readonly property real stride: jumping ? (root.move.portal ? Math.round(flight.progress) : flight.progress) : 1
                    objectName: "relicPiece_"+index
                    width:root.edge; height:width
                    x:jumping ? flight.from.x+(flight.to.x-flight.from.x)*stride-width/2 : cell.x*width
                    y:jumping ? flight.from.y+(flight.to.y-flight.from.y)*stride-height/2 : (cell.y-.28*recoil)*height
                    z:jumping ? 3 : defeated ? 2 : 1
                    SceneMotion.TurnLight {
                        objectName: "relicLight_"+token.index
                        visible: root.game.phase==="playing" && token.player===root.presentedTurn &&
                            (flight.running ? token.index===root.move.actor : root.picked<0 || root.picked===token.index)
                    }
                    SceneMotion.GroundShadow {
                        id:sole
                        anchors.horizontalCenter:parent.horizontalCenter
                        width:token.width*.67;y:token.height*.77
                        elevation:token.jumping ? Math.min(flight.lift,token.height*(token.index===root.carrying?.15:.31))*flight.arc
                                                 : token.height*.24*token.regroup
                    }
                    Image {
                        anchors.fill: parent; anchors.margins: Math.max(2,width*.07)
                        transform: [
                            Translate {y:-sole.elevation},
                            Rotation {
                                origin.x:token.width/2; origin.y:token.height*.72
                                angle:token.defeated ? 35*token.recoil : token.jumping ?
                                    ((flight.to.x<flight.from.x?-1:1)*flight.arc*(flight.progress*38-14)) : 0
                            }
                        ]
                        rotation:token.index===root.carrying ? -9 : 0
                        Behavior on rotation {NumberAnimation{duration:180}}
                        sourceSize: Qt.size(128,128); source: "games/elements/"+root.elements[token.index===root.picked&&root.element>=0?root.element:token.row[1]]+".png"
                        fillMode: Image.PreserveAspectFit
                    }
                    Loader {
                        active: !!token.target?.pass
                        anchors.right:parent.right;anchors.bottom:parent.bottom
                        width:Math.max(21,root.edge*.5);height:width
                        sourceComponent:Rectangle {
                            objectName:"relicReceiver_"+token.index
                            radius:height/2;color:"#092c3c";border.color:"#80ffcc";border.width:2
                            ArcadeToken { anchors.fill:parent; anchors.margins:2; kind:"receive" }
                        }
                    }
                    Row {
                        anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;spacing:3;z:4
                        Repeater {
                            model:root.picked===token.index ? (root.d.carrier!==token.index && (root.bonus===0 || root.d.mana[root.seat]>(root.element>=0?root.price:0))?2:1):0
                            Rectangle {width:parent.parent.width*.17;height:width*.56;radius:2;color:"#fff7af";border.color:"#372847"}
                        }
                    }
                    Loader {
                        active: token.index===root.carrying
                        y:-sole.elevation; x:parent.width*.59; width:parent.width*.46; height:width
                        sourceComponent: ArcadeToken {kind:"relic"}
                    }
                    ArcadeToken.PieceBase {
                        objectName: "relicBase"
                        own: token.own
                        side: token.side
                        color: Info.playerColor(token.player)
                    }
                    Loader {
                        active: !!token.target && !token.target.pass
                        width:Math.min(30,token.width*.48);height:width
                        anchors.left:parent.left;anchors.bottom:parent.bottom
                        sourceComponent: Rectangle {
                            color:"#4d1927";radius:width/2;border.color:"#ff9a79"
                            Text {
                                anchors.centerIn:parent;text:"⚔";color:"#ffe0ac"
                                font.bold:true;font.pixelSize:parent.width*.73
                            }
                        }
                    }
                }
            }
            // A capture can cost just as much as walking to an empty cell.
            Repeater {
                model:Array.from(root.actions.keys()).filter(pos=>root.actions.get(pos).cost>0)
                Rectangle {
                    required property int modelData
                    readonly property int amount: root.actions.get(modelData)?.cost??0
                    objectName:"relicPrice_"+modelData
                    width:Math.min(root.edge*.82,32); height:Math.min(root.edge*.45,17)
                    x:field.cx(modelData)+root.edge-width; y:field.cy(modelData)
                    radius:height*.4; z:5
                    color:"#102b48"; border.color:"#66efff"
                    Text {
                        anchors.centerIn:parent
                        text:"◆"+parent.amount; color:"#88f6ff"; font.pixelSize:parent.height*.83; font.bold:true
                    }
                }
            }
            // Keep the footprint of the preceding move until the next one.
            Item {
                visible: root.moves>0 && root.d.from>=0 && root.d.to>=0 && root.d.from!==root.d.to &&
                         !(flash.running && root.move.delivered>=0)
                readonly property real dx:field.cx(root.d.to??0)-field.cx(root.d.from??0)
                readonly property real dy:field.cy(root.d.to??0)-field.cy(root.d.from??0)
                x:field.cx(root.d.from??0)+root.edge/2
                y:field.cy(root.d.from??0)+root.edge/2
                rotation:Math.atan2(dy,dx)*180/Math.PI
                opacity:flash.running ? 1 : .72
                Text {
                    x:Math.hypot(parent.dx,parent.dy)*.5-width/2; y:-height/2
                    text:root.move.portal ? "★" : "➤"
                    font.pixelSize:Math.min(24,root.edge*.32)
                    color:"#ffecac";style:Text.Outline;styleColor:"#172846"
                }
            }
            ArcadeBurst {
                id:flash; width:root.edge*1.95; height:width
                property var impact: ({})
                x:field.cx(impact.to??0)+(root.edge-width)/2; y:field.cy(impact.to??0)+(root.edge-height)/2
                z:4
                ink:impact.victim>=0 ? ["#5fe5ff","#ff8b45","#b6a4ff"][impact.kind] :
                    impact.portal ? "#c39aff" : "#ffdb80"
                Text {
                    objectName:"relicDelivered"
                    visible:flash.running && flash.impact.delivered>=0
                    anchors.horizontalCenter:parent.horizontalCenter
                    y:(parent.height-height)/2+(flash.y<0 ? 1 : -1)*root.edge*(.32+.45*flash.progress)
                    text:"+1";font.bold:true;font.pixelSize:Math.min(25,Math.max(14,root.edge*.44))
                    color:"#ffeb9e";style:Text.Outline;styleColor:"#20182e"
                }
            }
            Repeater {
                model: root.teamCount
                Rectangle {
                    id: team
                    required property int index
                    readonly property int side: (index-root.side+root.teamCount)%root.teamCount
                    readonly property bool vertical: root.teamCount===4 && side%2===1
                    readonly property real size: Math.min(46,root.edge*.98)
                    readonly property int score: root.scores[index]||0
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
                            readonly property bool reversePair: root.teamCount===4 ? team.side>=2 : team.side!==0
                            focusBoard:root; pane: root.pane
                            seat: team.index+(root.paired && reversePair ? 1-index : index)*root.teamCount
                            width: team.size*.94; height: width
                            x: (team.vertical || !index ? .03*team.size : team.width-width-.03*team.size)
                            y: (!team.vertical || !index ? .03*team.size : team.height-height-.03*team.size)
                            turnMarker: root.presentedTurn===seat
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
                        text: "★"+team.score+(root.paired ? "\n"+root.cardSymbol(card) : "")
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
                source: !visible ? "" : "games/elements/"+root.elements[root.element>=0 ? root.element : root.units[root.picked]?.[1]??0]+".png"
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
                    // Its measured width decides whether the whole row fits.
                    // Hiding the row must not shorten the text and show it again.
                    if (root.picked<0) return ""
                    let steps=0, passes=0
                    for(const target of root.actions.values()) {
                        if(target.pass)passes++;else steps++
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
                model: root.elements.concat(root.elements[0])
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
                model:root.elements
                Button {
                    id: elementButton
                    required property int index
                    required property string modelData
                    objectName:"relicElement_"+index
                    readonly property bool original:root.units[root.picked]?.[1]===index
                    enabled:!original
                    Accessible.name: root.kindLabel(index)
                    Accessible.checkable:true
                    Accessible.checked: root.element===index || (original && root.element<0)
                    opacity:original ? .74 : 1
                    width: Math.min(58,root.flanks ? (root.flank-86)/3 : root.width/5); height: 40; padding: 2
                    background: ArcadeKey { control: elementButton; ink: "#ffe283"; selected: root.element===elementButton.index }
                    contentItem: Item {
                        Image {
                            anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                            width:parent.width*.54;height:parent.height
                            sourceSize:Qt.size(128,128);source:"games/elements/"+elementButton.modelData+".png"
                            fillMode:Image.PreserveAspectFit
                        }
                        Text {
                            anchors.centerIn:parent;anchors.horizontalCenterOffset:parent.width*.1
                            text:"›";font.bold:true;font.pixelSize:Math.min(17,parent.width*.32);color:"#ffe59d"
                        }
                        Image {
                            objectName:"relicDefeats"
                            anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                            width:parent.width*.33;height:parent.height
                            sourceSize:Qt.size(128,128);source:"games/elements/"+root.elements[(elementButton.index+1)%3]+".png"
                            fillMode:Image.PreserveAspectFit
                        }
                    }
                    onClicked: {root.element=root.element===index?-1:index;root.cue("piece-"+modelData)}
                }
            }
        }
    }
}
