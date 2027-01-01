pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property var camera: offering ? null : lootZoom
    readonly property real speakerTop: lootZoom.y + lootZoom.parent.y
    property var picks: []
    property int card: -1
    property int preview: -1
    readonly property int selectedKind: hand[card] ?? -1
    readonly property bool targetsChest: card>=0 && targetsBox(selectedKind)
    function targetsBox(code) { return [0,1,6,8,9].includes(code) }
    function playable(code) {
        if(code===7)return hand.length>1 && !d.tradeBlocked
        if(code===10)return (game.players?.[seat]?.score || 0)>0
        if(code===11)return d.life.includes(0)
        if(!targetsBox(code))return true
        let available=0
        for(let i=0;i<d.boxes.length;++i)
            if(eligible(i,code) && ++available>=(code===9?2:1))return true
        return false
    }
    function eligible(i,code) {
        const state=d.boxes[i]
        if(state<0 || d.seals?.[i])return false
        if(code===0)return !state
        if(code===1)return state!==2
        return code!==6 || !d.flags?.[i]
    }
    readonly property real beacon: lootAtmosphere.activeScene && (moving || placing || suggesting) ?
                                   lootAtmosphere.pulse(1830) : .6
    readonly property bool refilling: d.stage==="refill"
    readonly property bool suggesting: d.ghost===seat && d.whisper===undefined && !d.busy
    readonly property bool canTrade: moving && d.merchant!==undefined
    readonly property int lamp: d.lantern?.[0] ?? -1
    onMovingChanged: if (!moving) { card=-1; preview=-1 }
    // Give touch players a first example. Previewing a card never changes the three picks.
    readonly property int focusIndex: preview>=0 ? preview : drafting ? (picks[picks.length-1] ?? 0) : card
    readonly property string explanation: hints[hand[focusIndex]] || ""
    readonly property bool readingCard: rack.visible && moving && !d.used && !!explanation
    onDraftingChanged: preview=-1
    readonly property bool drafting: d.stage==="draft"
    readonly property int actor: Info.lootActor(d)
    readonly property bool moving: !d.busy && d.stage==="open" && d.turn===seat
    readonly property bool placing: d.stage==="place" && !d.ready?.[seat]
    readonly property var hand: (drafting ? d.offer : d.hand) || []
    readonly property var labels: Info.lootLabels()
    readonly property var hints: Info.lootHints()
    readonly property bool offering: drafting && hand.length>0 && !!d.life?.[seat]
    // Bots set their traps only after every human has chosen. Never wait on them in the UI.
    readonly property var planningSeats: (drafting ? !offering : d.stage==="place" && !placing) ?
        (game.players||[]).map((_,i)=>i).filter(i=>d.life?.[i] && !game.players[i].computer) : []
    component ChestMark: Rectangle {
        required property bool trap
        anchors.top:parent.top; anchors.right:parent.right
        width:16; height:width; radius:width/2
        color:trap ? "#c12747" : "#1d9765"; border.color:"white"
        Text {
            anchors.centerIn:parent; color:"white"; font.bold:true
            font.pixelSize:parent.width*.86; text:parent.trap ? "!" : "✓"
        }
    }
    Component { id: choosing; CardPair {} }
    Component {
        id: laying
        ArcadeToken {
            kind:"chest"
            ChestMark { trap:true; width: Math.min(15,parent.height*.64) }
        }
    }
    component CardPair: Item {
        id: pair
        Repeater {
            model: pair.visible ? 2 : 0
            TradeBack {
                width: pair.width*.45; x: index*width+1
                anchors.verticalCenter: pair.verticalCenter
                rotation:index?10:-10
            }
        }
    }
    // No face is public during the draft or while trading.
    component TradeBack: Rectangle {
        required property int index
        height:width*1.4
        radius:width*.15
        color:index ? "#365467" : "#643768"
        border.width:width<15 ? 1 : 2
        border.color:"#ffde95"
        Accessible.ignored:true
        Text {
            anchors.centerIn:parent
            text:"?";font.bold:true;font.pixelSize:parent.width
            color:"#fff1cc";Accessible.ignored:true
        }
    }
    component ActionCard: LootCard {
        required property int index
        objectName: "lootCard_"+index
        code: root.hand[index] ?? 0
        text: root.labels[code]
        hint: root.hints[code]
        marked: root.drafting ? root.picks.includes(index) : root.card===index
        enabled: root.offering || (root.moving && !root.d.used && root.playable(code))
        opacity: !root.drafting && !enabled ? .48 : 1
        Rectangle {
            visible:!root.drafting && parent.enabled && (root.card<0 || parent.marked)
            anchors.fill:parent;radius:8;color:"transparent";z:2
            border.width:2;border.color:"#ffde86"
            opacity:parent.marked?1:.38+.55*root.beacon
        }
        readonly property bool inspecting: visible && (hovered || visualFocus || pressed)
        onInspectingChanged: {
            if(inspecting) root.preview=index
            else if(root.preview===index) root.preview=-1
        }
        // Consuming a hold lets touch users read the hint and release without spending the card.
        onPressAndHold: root.preview=index
        onClicked: root.choose(index)
    }
    readonly property string effect: d.effect || ""
    readonly property bool busy: !!d.busy
    readonly property bool effectRunning: flight.running
    property string lastEffect: ""
    property bool resultCuePlayed: false
    onDChanged: {
        const key=d.busy && d.effect && d.victim>=0 ? [d.round,d.effect,d.victim,d.target].join("/") : ""
        if (key && key!==lastEffect && visible) {
            resultCuePlayed=false
            flight.restart()
            if (!["fire","water","ice","gold"].includes(d.effect)) cue(d.effect==="refill" ? "piece-core" :
                d.effect==="card9" ? "game-ward" : d.effect.startsWith("card") ? "game-choose" : "game-trap")
        }
        lastEffect=key
    }
    onVisibleChanged: if(!visible){flight.stop();progress=1}
    Keys.onEscapePressed: event=>{
        if(!targetsChest) { event.accepted=false;return }
        const selected=handCards.itemAt(card)
        card=-1
        selected?.forceActiveFocus(Qt.TabFocusReason)
    }
    function choose(i) {
        if (drafting) {
            if(picks.includes(i)) picks=picks.filter(k=>k!==i)
            else if(picks.length<3) {
                picks=picks.concat([i])
                if(picks.length===3) { play({op:"draft",picks:picks}); picks=[] }
            }
        } else if (moving && !d.used && playable(hand[i])) {
            if(targetsBox(hand[i])) card=card===i?-1:i
            else { card=-1; play({op:"card",index:i,box:-1}) }
        }
    }
    function use(box) { play({op:"card",index:card,box:box}); card=-1 }
    readonly property bool hit: busy && ["fire","water","ice"].includes(effect)
    readonly property bool gold: busy && effect==="gold"
    readonly property string blast: effect==="fire"?"#ff7848":effect==="ice"?"#affcff":"#60b9ff"
    // The host resolves immediately. Present the result only when the breath lands.
    readonly property real wakeAt: .19
    readonly property real launchAt: .34
    readonly property real impactAt: .72
    property real progress: 0
    readonly property bool breathing: hit && progress>=wakeAt
    readonly property bool landed: hit && progress>=impactAt
    readonly property real arrival: gold ? .64 : impactAt
    readonly property bool delivered: gold && progress>=arrival
    onProgressChanged: if (visible && (gold || hit) && progress>=arrival && !resultCuePlayed) {
        resultCuePlayed=true
        cueAt(gold ? "piece-core" : "game-trap",effectLayer,effectLayer.tx,effectLayer.ty)
    }
    NumberAnimation { id: flight; target: root; property: "progress"; from: 0; to: 1; duration: 1650 }
    // Reserve the same two lines for a status or a card, including on hover.
    FontMetrics { id: hintFont; font: hintText.font }
    readonly property int statusHeight: Math.max(36,Math.ceil(hintFont.height*2))
    ArcadeLandscape { id:lootAtmosphere; scene:"loot"; match:root.game.id || ""; created:root.game.created || 0 }
    readonly property real candleWave:Math.sin(lootAtmosphere.phase(4900)*2*Math.PI)
    Rectangle { visible: !root.offering; width: parent.width; height: 36; color: "#e3160f25" }
    GridLayout {
        anchors.fill: parent; rowSpacing: 0; columnSpacing: 0
        columns: root.lowLandscape ? 2 : 1
        RowLayout {
            visible: !root.offering && !root.readingCard
            Layout.columnSpan: parent.columns
            Layout.fillWidth: true; Layout.preferredHeight: root.statusHeight
            Layout.leftMargin: 8; Layout.rightMargin: 8
            ArcadeToken.Counter {
                objectName:"treasureRound"
                color:"#ffd579"; font.pixelSize:15
                mark:root.d.reverse ? "counterclockwise" : "clockwise"
                text:root.d.round||1
            }
            Text {
                objectName: "lootOpening"
                visible: !root.canTrade
                readonly property bool offscreen: effectLayer.pinned
                color: offscreen && impact.arrived ? impact.color : "#fff1cc"
                font.bold: true; font.pixelSize: 14; textFormat: Text.PlainText
                Layout.fillWidth: true; Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter; elide: offscreen ? Text.ElideLeft : Text.ElideRight
                text: offscreen ? root.game.players[root.d.victim].name+(impact.arrived ? "  "+impact.text : "") :
                      root.planningSeats.length ? "✓ "+root.planningSeats.filter(i=>root.d.ready?.[i]).length+
                                "/"+root.planningSeats.length :
                      root.placing ? qsTr("Place a trap") : root.refilling ? "" :
                      root.suggesting ? root.labels[11]+" → ?" :
                      root.d.briber!==undefined && root.d.briber!==root.d.turn ? root.labels[10]+" · "+(root.game.players[root.d.turn]?.name||"") :
                      ""
                Accessible.name: root.planningSeats.length ? qsTranslate("GamePane","Waiting for the other player")+" "+text :
                    text || (root.actor<0 ? "" : Info.turnLabel(root.game.players,root.seat,root.actor))
            }
            Row {
                visible: !!root.d.compass
                spacing: 4
                Loader {
                    active: parent.visible
                    width: 26; height: 29
                    sourceComponent: LootCard {
                        code:5; marked:false; hint:""; symbolOnly:true; enabled:false; Accessible.ignored:true
                    }
                }
                Text {
                    objectName: "lootCompass"
                    text: root.d.compass===2 ? "↔" : chests.grid ? (root.d.compass===1 ? "↑" : "↓") :
                          root.d.compass===1 ? "➜" : "←"
                    color:"#82edff"; font.bold:true; font.pixelSize:24
                    Accessible.name: root.labels[5]+" "+text
                }
            }
            Item {
                visible: root.canTrade
                Layout.fillWidth: true; Layout.minimumWidth: 0
                implicitHeight: root.statusHeight
                ActionButton {
                    objectName:"acceptLootTrade"
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth,parent.width); height:parent.height
                    text: root.canTrade ? root.labels[7]+"  ⇄  "+root.game.players[root.d.merchant].name : ""
                    Accessible.description: qsTr("Each player swaps one random card.")
                    primary: true; hints:false
                    onClicked: root.play({op:"trade"})
                }
            }
            ArcadeToken { visible: !root.drafting; kind:"chest"; Layout.preferredWidth:22; Layout.preferredHeight:22 }
            Text {
                visible: !root.drafting; color:"#ffda84"; font.bold:true
                text: (root.d.boxes||[]).filter(code=>code>=0).length+(root.d.left>1?" ×2":"")+(root.d.next===2?" → ×2":"")
            }
        }
        RowLayout {
            visible: root.readingCard
            Layout.columnSpan: parent.columns
            Layout.fillWidth: true; Layout.preferredHeight: root.statusHeight
            Layout.leftMargin: 6; Layout.rightMargin: 6
            Label {
                id: hintText
                objectName: "lootHandHint"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                Layout.minimumHeight: 0; Layout.preferredHeight: root.statusHeight
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap; fontSizeMode: Text.Fit; minimumPixelSize: 10
                color: "#fff1cc"; font.bold: true
                text: root.card>=0 ? root.hints[root.hand[root.card]] : root.explanation
            }
            ArcadeToken {
                objectName: "lootTargetChest"
                visible: root.targetsChest; kind: "chest"
                Layout.preferredWidth: 32; Layout.preferredHeight: 32
                Accessible.name: root.explanation
            }
        }
        ArcadeViewport {
            id: lootZoom
            enabled: !root.offering
            gameId: "loot"
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
            detailZoom: Math.max(2,46/Math.max(12,chests.edge))
            home: Qt.point(.5,.5)
        ArcadeViewport.Surface {
            camera: lootZoom
            id: table
            objectName: "lootTable"
            clip: true
            // Reserve two banks before fitting the felt. A change of shape never
            // changes the seat order or the indices targeted by trade and traps.
            readonly property int bankSize: Math.ceil(root.game.capacity/2)
            readonly property bool sides: width>height*1.12
            // A narrow seat has room for a portrait above the name, never beside it.
            readonly property bool stacked: sides && seatW<94 && height>=bankSize*54
            readonly property bool compact: sides ? !stacked && (bankSize>3 || height/bankSize<78) : height<360 && seatW>=86
            readonly property real size: Math.min(!sides && height<360 ? 24 : 52, width*.125, height*.14,
                                                  stacked ? height/bankSize-30 : 52)
            readonly property bool crowded: !sides && !compact && seatW<112
            readonly property bool wrapNames: sides && compact && height>=bankSize*43 && seatW>=94
            readonly property real seatH: compact ? Math.min(wrapNames?43:36, height/bankSize) : size+30
            readonly property real seatW: sides ? Math.min(116,Math.max(66,width*.19)) : Math.min(134,width/bankSize)
            readonly property real freeW: Math.max(1,width-(sides ? 2*seatW : 0)-6)
            readonly property real freeH: Math.max(1,height-(sides ? 0 : 2*seatH)-6)
            TreasureTable {
                id: felt
                grid: chests.grid
                anchors.centerIn: parent
                width: Math.min(parent.width*.98,table.freeW*1.21,table.freeH*1.7)
                height: Math.min(parent.height*.98,table.freeH*1.22,width)
            }
            // Candlelight and shadows are separate cached sprites. Only their
            // transforms change, so the felt and the board never repaint per frame.
            Repeater {
                model:4
                Item {
                    id:candle
                    visible: !chests.grid
                    required property int index
                    readonly property real flicker:root.candleWave*Math.cos(index*1.7)
                    width:Math.max(28,Math.min(54,table.size*1.12));height:width
                    x:table.width/2+(index%2?1:-1)*felt.width*.365-width/2
                    y:table.height/2+(index<2?-1:1)*felt.height*.34-height/2
                    z:1
                    SceneCanvas {
                        width:candle.width*2.35;height:width
                        anchors.centerIn:parent
                        opacity:.88+candle.flicker*.1
                        rotation:(candle.index%2?1:-1)*(8+4*candle.flicker)
                        onWidthChanged:requestPaint()
                        onHeightChanged:requestPaint()
                        onPaint:{const c=getContext("2d");c.reset();Scenery.candleGlow(c,width,height)}
                    }
                    SceneCanvas {
                        width:candle.width*1.65;height:width
                        anchors.centerIn:parent
                        onWidthChanged:requestPaint()
                        onHeightChanged:requestPaint()
                        onPaint:{const c=getContext("2d");c.reset();Scenery.candle(c,width,height)}
                    }
                }
            }
            SceneMotion.Trace {
                readonly property var targetSeat: root.canTrade ? guests.itemAt(root.d.merchant) : null
                readonly property var sourceSeat: root.canTrade ? guests.itemAt(root.seat) : null
                from: sourceSeat ? sourceSeat.portrait : Qt.point(table.width*.5,table.height)
                to: targetSeat ? targetSeat.portrait : from
                preview: !!targetSeat
                ink: "#ffd166"
                onPreviewChanged: if(preview) launch()
            }
            readonly property real bankOffset: Math.min((height-seatH)/2,felt.height*.47+seatH*.4)
            Repeater {
                model: table.crowded && !root.offering ? 2 : 0
                Rectangle {
                    required property int index
                    y: (table.height-table.seatH)/2+(index ? 1 : -1)*table.bankOffset+table.size-3
                    width: table.width; height: table.seatH-table.size+3
                    color: "#e51a102a"
                }
            }
            Repeater {
                id: guests
                model: (root.game.players||[]).length
                Item {
                    id: guest
                    visible: !root.offering
                    objectName: "lootGuest_"+index
                    required property int index
                    readonly property int place: (index-root.seat+root.game.capacity+Math.floor((table.bankSize-1)/2))%root.game.capacity
                    readonly property bool near: place<table.bankSize
                    readonly property int count: near ? table.bankSize : root.game.capacity-table.bankSize
                    readonly property int slot: near ? place : root.game.capacity-1-place
                    readonly property real position: slot-(count-1)/2
                    readonly property int life: root.d.life?.[index]||0
                    readonly property int displayLife: life + (root.hit && root.d.victim===index && !root.landed ? 1 : 0)
                    readonly property point portrait: Qt.point(x+(table.compact ? 14 : width/2),y+(table.compact ? height : table.size)/2)
                    readonly property bool activeTurn: root.actor===index
                    readonly property bool merchant: root.canTrade && root.d.merchant===index
                    width: table.seatW; height: table.seatH
                    x: (table.width-width)/2+(table.sides ?
                        (near ? -1 : 1)*Math.min((table.width-width)/2,felt.width*.48+width*.44) :
                        position*Math.min(table.width/count,width+12))
                    y: (table.height-height)/2+(table.sides ?
                        position*Math.min(table.height/count,Math.max(height,felt.height/count)) :
                        (near ? 1 : -1)*table.bankOffset)
                    readonly property bool pinned: index===root.d.victim && effectLayer.pinned
                    z: pinned ? 6 : merchant ? 3 : 2
                    opacity: !life && !(root.busy && root.d.victim===index) ? .35 :
                        root.canTrade && !merchant && index!==root.seat ? .55 : 1
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !table.crowded || guest.activeTurn || guest.merchant || (root.busy && root.d.victim===guest.index)
                        y: table.compact ? 1 : table.crowded ? table.size-3 : table.size-1
                        width: table.compact || table.wrapNames ? parent.width-2 : Math.min(parent.width,Math.max(58,playerName.implicitWidth+12))
                        height: table.compact ? parent.height-2 : parent.height-y; radius: 8
                        color: root.busy && root.d.victim===guest.index && root.effect.startsWith("card") ? "#6d347c" :
                            guest.activeTurn ? "#46233a" : "#eb1a102a"
                        border.color: guest.activeTurn || guest.merchant ? "#ffe39b" : table.compact ? Info.playerColor(guest.index) : "#7c505f"
                    }
                    Rectangle {
                        id: portraitFrame
                        // Move the existing portrait, including speaking and mute state.
                        x: guest.pinned ? effectLayer.tx-guest.x-width/2 : table.compact ? 1 : (parent.width-width)/2
                        y: guest.pinned ? effectLayer.ty-guest.y-height/2 : table.compact ? (parent.height-height)/2 : 0
                        scale: guest.pinned ? effectLayer.diameter/width : 1
                        width: table.compact ? Math.min(28,parent.height-2) : table.size
                        height: width; radius: width/2
                        color: "#422844"; border.width: table.compact ? 2 : 3
                        border.color: root.busy && root.d.victim===guest.index && ["fire","water","ice"].includes(root.effect) ? "#fc5230" :
                            guest.activeTurn || guest.merchant ? "#ffdf85" : Info.playerColor(guest.index)
                        ArcadeAvatar {
                            anchors.fill: parent; anchors.margins: parent.border.width
                            pane: root.pane; seat: guest.index; turnMarker: guest.activeTurn
                            planning: root.placing
                            confirmed: guest.life>0 && !player.computer &&
                                       (root.drafting || root.d.stage==="place") && !!root.d.ready?.[guest.index]
                        }
                    }
                    Loader {
                        id: pending
                        objectName: "lootPending_"+guest.index
                        active: root.planningSeats.includes(guest.index) && !root.d.ready?.[guest.index]
                        visible: active
                        width: table.compact ? 22 : Math.min(34,table.size*.77)
                        height: table.compact ? 17 : width*.82
                        x: table.compact ? playerName.x+(playerName.width-width)/2 :
                           Math.min(guest.width-width-1,portraitFrame.x+portraitFrame.width-5)
                        y: table.compact ? playerName.y+playerName.height : table.size-height
                        Accessible.role: Accessible.StaticText
                        Accessible.name: active ? playerName.fullName+" · "+(root.drafting ? qsTr("Choose three cards") : qsTr("Place a trap")) : ""
                        sourceComponent: root.drafting ? choosing : laying
                    }
                    Text {
                        id: playerName
                        objectName: "lootName_"+guest.index
                        x: table.compact ? 29 : 3
                        readonly property real detailHeight: table.compact && pending.active ? pending.height : stats.height
                        y: table.compact ? (parent.height-height-detailHeight)/2 : table.size
                        width: parent.width-x-3; elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        height: Math.min(table.wrapNames ? 28 : 13,parent.height-detailHeight-(table.compact ? 4 : table.size+1))
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: table.wrapNames ? Text.WordWrap : Text.NoWrap
                        maximumLineCount: table.wrapNames ? 2 : 1
                        minimumPixelSize: 10; fontSizeMode: Text.Fit
                        color: guest.activeTurn ? "#ffdf85" : "white"; textFormat: Text.PlainText
                        readonly property string fullName: root.game.players?.[guest.index]?.name||""
                        font.bold: true; font.pixelSize: 11
                        text: table.crowded || table.stacked || (table.compact && !table.wrapNames) ?
                              Info.fieldName(root.game.players?.[guest.index],root.pane.players) : fullName
                        Accessible.name: fullName
                    }
                    Row {
                        id: stats
                        visible: !table.compact || !pending.active
                        scale: Math.min(1,playerName.width/Math.max(1,width))
                        y: playerName.y+playerName.height; anchors.horizontalCenter: playerName.horizontalCenter; spacing: table.compact ? 1 : 3
                        ArcadeToken.Hearts {
                            objectName: "lootHearts_"+guest.index
                            size: table.compact ? 9 : 11; tint: "#ff8290"
                            slots: 2; remaining: guest.displayLife
                        }
                        ArcadeToken { width:table.compact ? 11 : 13; height:width; kind:"chest" }
                        Text {
                            objectName: "lootScore_"+guest.index
                            color:"#ffda7a"; font.bold:true; font.pixelSize:11
                            readonly property int total: root.game.players?.[guest.index]?.score||0
                            text: root.gold && !root.delivered && root.d.victim===guest.index ? Math.max(0,total-1) : total
                        }
                        CardPair {
                            objectName:"lootOffer_"+guest.index
                            visible:guest.merchant
                            width:22;height:13
                        }
                    }
                    TapHandler {
                        enabled: guest.merchant
                        onTapped: root.play({op:"trade"})
                    }
                }
            }
            Image {
                id: dragon
                objectName: "lootDragonAim"
                anchors.centerIn: parent; source: Info.art(root.breathing ? 13 : 12)
                width: !root.breathing && !root.drafting && chests.grid ?
                    1.65*Math.min(chests.width/chests.columns,chests.height/chests.rows) :
                    Math.min(felt.width,felt.height)*(root.breathing ? .41 : root.drafting ? .42 : .281)
                height:width;fillMode:Image.PreserveAspectFit
                // Crouch before the breath, push towards the victim, then recoil.
                readonly property real reach: !root.breathing ? 0 :
                    root.progress<root.launchAt ? -.07*Math.sin(Math.PI*(root.progress-root.wakeAt)/(root.launchAt-root.wakeAt))
                    : -.065*Math.sin(Math.PI*effectLayer.t)
                anchors.horizontalCenterOffset:width*reach*(effectLayer.tx-effectLayer.width/2)/effectLayer.aimLength
                anchors.verticalCenterOffset: !root.breathing ? width*.027*root.candleWave :
                    height*reach*(effectLayer.ty-effectLayer.height/2)/effectLayer.aimLength
                z: root.breathing ? 4 : 0
                // The head wakes before the projectile. A small lean points toward the target.
                mirror: root.breathing && effectLayer.tx<effectLayer.width/2
                rotation: !root.breathing ? 0 :
                          (mirror?-1:1)*Math.max(-18,Math.min(18,(effectLayer.ty-effectLayer.height/2)*.12))
                scale: !root.breathing ? (1+.036*root.candleWave) :
                       .88+.12*Math.min(1,(root.progress-root.wakeAt)/.12)
            }
            Item {
                id: chests
                visible: !root.drafting; anchors.centerIn: parent
                rotation: root.refilling ? root.progress*90 : 0
                scale: root.refilling ? 1-.85*Math.pow(root.progress,2) : 1
                opacity: root.refilling ? Math.max(0,1-root.progress) : 1
                Accessible.description: qsTr("Open a chest or play one card first.")
                readonly property real ringW: Math.min(table.freeW,felt.width*.67)
                readonly property real ringH: Math.min(table.freeH,felt.height*.68)
                width: grid ? Math.min(table.freeW,felt.width*.88) : ringW
                height: grid ? Math.min(table.freeH,Math.max(165,felt.height*.78)) : ringH
                readonly property int count: root.d.boxes?.length || 1
                // Preview only the pair of indices. The count comes from the
                // host's private reply after the player commits the lantern.
                property int previewLamp: -1
                readonly property int light: root.lamp>=0 ? root.lamp : previewLamp
                readonly property bool grid: count>18 || ringEdge<30
                // Mirror two banks around the nest. The compass still points to
                // the same half and the three central rows leave the dragon clear.
                readonly property int rows: 5
                readonly property int columns: Math.max(4,Math.ceil((count+9)/rows))
                function cell(i) {
                    if(i>=count/2) return rows*columns-1-cell(count-1-i)
                    if(i<columns) return i
                    const flank=Math.min(Math.floor(columns/2)-1,Math.floor((count/2-columns)/2))
                    const slot=i-columns
                    if(slot<flank) return columns+slot
                    if(slot<2*flank) return 2*columns-2*flank+slot
                    return 2*columns+slot-2*flank
                }
                readonly property real edge: {
                    if(!grid) return ringEdge
                    const slot=Math.min(width/columns,height/rows)
                    // Spend the gutter before shrinking a target below 30 px.
                    return Math.max(1,Math.min(64,slot-1,Math.max(30,slot*.93)))
                }
                readonly property real ringEdge: {
                    // Trunks are square. At a diagonal, arc length overestimates clearance.
                    let gap=Math.min(68,table.freeW-ringW,table.freeH-ringH)
                    for(let i=0;i<count;++i)
                        gap=Math.min(gap,Math.max(Math.abs(ringX(i+1)-ringX(i)),Math.abs(ringY(i+1)-ringY(i))))
                    return Math.max(1,gap*.92)
                }
                function angle(i) { return (i+.5)*Math.PI*2/count }
                function ringX(i) { return ringW*(1+Math.sin(angle(i)))/2 }
                function ringY(i) { return ringH*(1-Math.cos(angle(i)))/2 }
                function px(i) { return grid ? (cell(i)%columns+.5)*width/columns : ringX(i) }
                function py(i) { return grid ? (Math.floor(cell(i)/columns)+.5)*height/rows : ringY(i) }
                Repeater {
                    model: root.d.boxes?.length||0
                    Button {
                        id: chest
                        required property int index
                        readonly property int stateCode: root.d.boxes?.[index] ?? -1
                        objectName: "chest_"+index
                        width: chests.edge; height: width; padding: 0
                        x: chests.px(index)-width/2; y: chests.py(index)-height/2
                        onVisualFocusChanged: if (visualFocus) lootZoom.revealControl(chest)
                        readonly property bool sealedBox: (root.d.seals?.[index]||0)>0
                        readonly property int author: (root.d.flags?.[index]||0)-1
                        readonly property bool markedBox: stateCode>=0 && author>=0
                        readonly property bool inspecting: root.selectedKind===8 && enabled && (pressed || hovered || visualFocus)
                        onInspectingChanged: {
                            if(inspecting) chests.previewLamp=index
                            else if(chests.previewLamp===index) chests.previewLamp=-1
                        }
                        readonly property int distanceToLamp: Math.abs(index-chests.light)
                        readonly property bool neighbour: chests.light>=0 && (distanceToLamp===1 || distanceToLamp===chests.count-1)
                        readonly property bool guided: stateCode===0 && !sealedBox &&
                            root.d.compass=== (index<chests.count/2 ? 1 : -1)
                        readonly property bool advised: root.d.whisper===index
                        readonly property bool sprung: root.hit && root.d.target===index
                        opacity: sprung || neighbour ? 1 : chests.previewLamp>=0 && !inspecting ? .45 :
                                 (root.targetsChest || root.suggesting) && !enabled ? .35 : stateCode<0 ? .62 : 1
                        Rectangle {
                            objectName: "trapOrigin_"+chest.index
                            anchors.fill: parent; anchors.margins: -3; z: 5
                            visible: chest.sprung
                            radius: 8; color: "transparent"; border.width: 2; border.color: root.blast
                            Glyph {
                                objectName:"trapImpact"
                                anchors.centerIn:parent
                                width:Math.max(16,chest.height*.64); height:width
                                symbol:"arcade-impact"; color:root.blast
                                description:qsTr("Trap")
                            }
                        }
                        rotation: sprung && root.progress<root.wakeAt ?
                            Math.sin(root.progress/root.wakeAt*Math.PI*4)*9*(1-root.progress/root.wakeAt) : 0
                        Behavior on opacity { NumberAnimation {duration: 370} }
                        enabled: stateCode>=0 && !sealedBox && (root.placing || root.suggesting ||
                                 (root.moving && (root.card<0 || root.eligible(index,root.selectedKind))))
                        Accessible.name: (enabled && root.targetsChest ? root.labels[root.selectedKind]+" · " : "")+
                                         qsTr("Chest %1").arg(index+1)
                        Accessible.description: [stateCode<0 ? "✓" : stateCode===2 ? qsTr("Trap") : stateCode===1 ? qsTr("Safe") : "",
                            sealedBox ? root.labels[9] : "", markedBox ? root.labels[6]+" · "+root.game.players[author].name : "",
                            advised ? root.labels[11] : "", neighbour ? root.labels[8] : "",
                            root.lamp===index ? root.labels[1]+" × "+root.d.lantern[1] : ""].join(" ").trim()
                        background: Rectangle {
                            radius:width*.34; color: chest.hovered?"#91623f":"transparent"
                            readonly property bool aiming: chest.enabled && (root.targetsChest || root.suggesting || root.placing)
                            readonly property bool indicated: chest.guided || chest.neighbour || chest.advised
                            border.color: chest.neighbour ? "#ffe897" : chest.stateCode===2 ? "#ff516f" : chest.stateCode===1 ? "#67f7c4" :
                                          chest.advised ? "#e0c3ff" : chest.guided ? "#82edff" :
                                          aiming ? "#ffdc62" : "transparent"
                            border.width: chest.neighbour ? 3 : indicated || aiming || chest.stateCode>0 ? 2 : 0
                            Rectangle {
                                anchors.fill: parent; radius: parent.radius
                                visible: chest.neighbour || (chest.enabled && (parent.indicated || parent.aiming || (root.moving && !root.d.used)))
                                color: chest.guided ? "#82edff" : "#ffd46c"
                                opacity: !visible ? 0 : chest.neighbour ? .34 : parent.aiming || parent.indicated ? .10+.15*root.beacon : .09
                            }
                        }
                        z: down || visualFocus ? 3 : 1
                        contentItem: ArcadeToken {
                            kind: "chest"; opened: chest.stateCode<0
                            scale: (chest.down || chest.visualFocus) ? Math.max(1.15,44/chest.width) : 1
                            Behavior on scale { NumberAnimation { duration: 95 } }
                            Rectangle {
                                visible: root.lamp===chest.index || (chest.stateCode>=0 && (chest.sealedBox || chest.advised))
                                anchors.left: chest.markedBox ? undefined : parent.left
                                anchors.right: chest.markedBox ? parent.right : undefined
                                anchors.bottom: parent.bottom
                                readonly property bool count: root.lamp===chest.index
                                width:count ? 21 : 16; height:width; radius:width/2
                                color: count ? "#ffe897" : chest.sealedBox?"#514a99":chest.advised?"#9354ad":"#ac365e"
                                border.color:count ? "#602b15" : "white"
                                Text {
                                    anchors.centerIn:parent; color:parent.count ? "#412218" : "white"; font.bold:true
                                    text: parent.count ? String(root.d.lantern?.[1]??0) : chest.sealedBox?"▣":chest.advised?"★":"?"
                                }
                            }
                            Loader {
                                active: chest.markedBox
                                anchors.left: parent.left; anchors.bottom: parent.bottom
                                width:Math.max(17,Math.min(26,chest.width*.49)); height:width
                                sourceComponent: ArcadeAvatar { pane:root.pane; seat:chest.author }
                            }
                            ChestMark { visible: chest.stateCode>0; trap: chest.stateCode===2 }
                        }
                        onClicked: {
                            if (root.suggesting) root.play({op:"whisper",box:index})
                            else if (root.card>=0) root.use(index)
                            else root.play({op:root.placing?"place":"open",box:index})
                        }
                    }
                }
            }
            ArcadeBurst {
                width: Math.min(felt.width,felt.height); height:width; anchors.centerIn:parent
                visible: root.refilling; progress: root.progress; ink:"#ffce63"
            }
            Glyph {
                anchors.centerIn:parent; visible:root.refilling
                symbol:root.d.reverse ? "arcade-counterclockwise" : "arcade-clockwise"
                width:36; height:36; color:"#ffed92"
            }
            Item {
                id: effectLayer; anchors.fill: parent; z: 5
                visible: (root.busy || root.effectRunning) && !!root.effect
                readonly property var receiver: guests.itemAt(root.d.victim??-1)
                // Keep one endpoint for the portrait, projectile and impact. Never
                // move the camera or change the seat during a close-up.
                readonly property point seatCentre: receiver ? receiver.portrait : Qt.point(width/2,height/2)
                readonly property bool pinned: (root.hit || root.gold) && receiver &&
                    lootZoom.outsideEdge(seatCentre.x,seatCentre.y)>=0
                readonly property real diameter: 42/lootZoom.zoom
                readonly property real inset: diameter*.72
                readonly property real tx: !pinned ? seatCentre.x :
                    Math.max(lootZoom.area.left+inset,Math.min(lootZoom.area.right-inset,seatCentre.x))
                readonly property real ty: !pinned ? seatCentre.y :
                    Math.max(lootZoom.area.top+inset,Math.min(lootZoom.area.bottom-inset,seatCentre.y))
                readonly property real aimLength: Math.max(1,Math.hypot(tx-width/2,ty-height/2))
                // The mouth is at (74%, 59%) in the awake portrait. Project it at
                // release so the dragon's subsequent recoil never drags the shot.
                readonly property real angle:dragon.rotation*Math.PI/180
                readonly property real tip:dragon.mirror ? -.24 : .24
                readonly property real sx: root.gold ? chests.x+chests.px(root.d.target) :
                    width/2+dragon.width*(tip*Math.cos(angle)-.09*Math.sin(angle))
                readonly property real sy: root.gold ? chests.y+chests.py(root.d.target) :
                    height/2+dragon.height*(tip*Math.sin(angle)+.09*Math.cos(angle))
                readonly property real t: root.hit ?
                    Math.max(0,Math.min(1,(root.progress-root.launchAt)/(root.impactAt-root.launchAt))) :
                    Math.min(1,root.progress/root.arrival)
                // Move the public card face to the affected seat. Never use a
                // chest index to animate a private peek or a newly laid trap.
                Loader {
                    active:root.busy && root.effect.startsWith("card") && !exchange.giver
                    z:8
                    readonly property int code:active ? Number(root.effect.slice(4)) : 0
                    readonly property var recipient: {
                        if(code===3 || (code===7 && root.d.target<0) || code===10) {
                            const life=root.d.life
                            let i=root.d.victim
                            for(let n=0;n<life.length;n++) {
                                i=(i+(root.d.reverse?-1:1)+life.length)%life.length
                                if(life[i])return guests.itemAt(i)
                            }
                        }
                        return effectLayer.receiver
                    }
                    readonly property real t:Math.min(1,root.progress*1.8)
                    readonly property real dx:recipient?recipient.portrait.x:table.width/2
                    readonly property real dy:recipient?recipient.portrait.y:table.height/2
                    width:Math.max(29,Math.min(46,table.width*.096));height:width*1.14
                    x:Math.max(0,Math.min(parent.width-width,(parent.width/2)*(1-t)+dx*t-width/2))
                    y:Math.max(0,Math.min(parent.height-height,parent.height*.62*(1-t)+(dy+(dy<parent.height/2?height*.62:-height*1.52))*t))
                    rotation:(1-t)*-17
                    sourceComponent:LootCard {
                        objectName:"playedCardFace"
                        code:parent.code;marked:false;hint:"";symbolOnly:true;enabled:false;Accessible.ignored:true
                    }
                }
                Item {
                    id: exchange
                    objectName:"lootExchange"
                    anchors.fill:parent
                    readonly property var giver: root.effect==="card7" && root.d.target>=0 ? guests.itemAt(root.d.target) : null
                    visible: !!giver && !!effectLayer.receiver
                    readonly property real t: Math.min(1,root.progress*1.35)
                    readonly property real sx: giver ? giver.portrait.x : width/2
                    readonly property real sy: giver ? giver.portrait.y : height/2
                    Repeater {
                        model:exchange.visible ? 2 : 0
                        TradeBack {
                            readonly property real u:index ? 1-exchange.t : exchange.t
                            readonly property real arc:(index ? -1 : 1)*Math.sin(Math.PI*u)*.13
                            readonly property real dx:effectLayer.tx-exchange.sx
                            readonly property real dy:effectLayer.ty-exchange.sy
                            width:Math.min(32,table.size*.85)
                            x:exchange.sx+dx*u-dy*arc-width/2
                            y:exchange.sy+dy*u+dx*arc-height/2
                            rotation:arc*120
                        }
                    }
                }
                Rectangle {
                    id: aim
                    objectName: "lootAimRing"
                    visible: root.breathing && !root.landed
                    x:effectLayer.tx-width/2; y:effectLayer.ty-height/2
                    width: effectLayer.pinned ? effectLayer.diameter+10/lootZoom.zoom : Math.min(58,table.width*.15)
                    height:width; radius:width/2
                    color:"transparent"; border.width:2; border.color:root.blast
                    opacity:.72
                    Text { anchors.centerIn:parent; text:root.effect==="ice"?"❄":root.effect==="water"?"≋":"✸"
                        color:root.blast; font.bold:true; font.pixelSize:15 }
                }
                ArcadeBurst {
                    visible: root.delivered || root.landed
                    width: effectLayer.pinned ? 2*effectLayer.diameter : Math.min(142,table.width*.47)
                    height: width
                    x:effectLayer.tx-width/2; y:effectLayer.ty-height/2
                    progress:Math.max(0,(root.progress-root.arrival)/(1-root.arrival))
                    ink:root.gold?"#ffe68b":root.blast
                }
                Item {
                    width: 47; height: width
                    scale: Math.min(1,1.15/lootZoom.zoom)
                    visible: root.hit ? root.progress>=root.launchAt && !root.landed : root.gold && !root.delivered
                    opacity: Math.min(1,(1-root.progress)*3)
                    x: effectLayer.sx+(effectLayer.tx-effectLayer.sx)*effectLayer.t-width/2
                    y: effectLayer.sy+(effectLayer.ty-effectLayer.sy)*effectLayer.t-height/2-shadow.elevation
                    SceneMotion.GroundShadow {
                        id:shadow
                        visible:root.gold
                        anchors.horizontalCenter:parent.horizontalCenter
                        width:parent.width*.68; y:parent.height*.76+elevation
                        readonly property real peak: !visible ? 0 : Info.flightArc(Qt.point(effectLayer.sx,effectLayer.sy),
                            Qt.point(effectLayer.tx,effectLayer.ty),32,
                            Math.abs(effectLayer.tx-effectLayer.sx)>Math.abs(effectLayer.ty-effectLayer.sy))
                        elevation:Math.sin(effectLayer.t*Math.PI)*peak
                    }
                    Repeater {
                        model: root.hit ? 5 : 0
                        Rectangle {
                            required property int index
                            x: 17-(effectLayer.tx-effectLayer.sx)*.018*(index+1)
                            y: 17-(effectLayer.ty-effectLayer.sy)*.018*(index+1)
                            width: 15-index*2; height: width; radius: width/2
                            color: root.blast; opacity: .8-index*.13
                        }
                    }
                    ArcadeToken.Coin { anchors.fill: parent; visible: root.gold; rotation: effectLayer.t*360 }
                    SceneCanvas {
                        id: breath
                        anchors.fill:parent; visible:root.hit
                        readonly property string element:root.effect
                        rotation: Math.atan2(effectLayer.ty-effectLayer.sy,effectLayer.tx-effectLayer.sx)*180/Math.PI
                        onElementChanged:requestPaint()
                        onWidthChanged:requestPaint()
                        onHeightChanged:requestPaint()
                        onPaint: {
                            const c=getContext("2d"); c.reset()
                            if(width<=0 || height<=0)return
                            c.scale(width/47,height/47)
                            const g=c.createLinearGradient(4,23,42,23)
                            g.addColorStop(0,"transparent");g.addColorStop(.38,root.blast);g.addColorStop(1,"#fffce2")
                            c.fillStyle=g; c.strokeStyle=root.blast; c.lineWidth=2
                            c.beginPath()
                            if(element==="ice") {
                                c.moveTo(3,25);c.lineTo(23,10);c.lineTo(44,23);c.lineTo(23,36);c.closePath()
                                c.fill();c.stroke()
                                c.beginPath();c.moveTo(3,25);c.lineTo(28,22);c.lineTo(44,23)
                                c.lineTo(23,36);c.strokeStyle="#d6ffff";c.stroke()
                            } else if(element==="water") {
                                c.moveTo(2,27);c.bezierCurveTo(16,25,22,10,35,13)
                                c.bezierCurveTo(48,17,45,33,32,35);c.bezierCurveTo(21,38,12,28,2,27)
                                c.fill();c.stroke()
                            } else {
                                c.moveTo(2,30);c.bezierCurveTo(14,26,13,16,24,10)
                                c.quadraticCurveTo(20,19,30,17);c.quadraticCurveTo(34,12,40,17)
                                c.bezierCurveTo(49,24,42,34,32,36);c.quadraticCurveTo(18,37,2,30)
                                c.fill();c.stroke()
                            }
                            c.fillStyle="#fffce2";c.beginPath();c.arc(34,23,4,0,Math.PI*2);c.fill()
                        }
                    }
                }
                Text {
                    id: impact
                    objectName:"lootImpactHeart"
                    readonly property int displayLife: effectLayer.receiver?.displayLife ?? 0
                    readonly property bool reward: root.hit || root.gold
                    readonly property real showAt: reward ? root.arrival : 0
                    readonly property real rise: 9*Math.max(0,root.progress-showAt)/(1-showAt)
                    readonly property var seat: reward ? effectLayer.receiver : null
                    // A reward floats just inside the player's edge, clear of their portrait.
                    x: !seat ? (parent.width-width)/2 : table.sides ?
                       (effectLayer.tx<parent.width/2 ? seat.x+seat.width+rise : seat.x-width-rise) :
                       Math.max(0,Math.min(parent.width-width,effectLayer.tx-width/2))
                    y: !seat ? (parent.height-height)/2 : table.sides ? effectLayer.ty-height/2 :
                       effectLayer.ty<parent.height/2 ? seat.y+seat.height+rise : seat.y-height-rise
                    text: root.gold ? "+1" : root.hit ? "−1 ♥" :
                          root.effect.startsWith("card") && !exchange.giver ? root.labels[Number(root.effect.slice(4))]||"" : ""
                    color: root.hit ? "#ff8f87" : "#ffed92"
                    style: Text.Outline; styleColor: "#380f24"; font.pixelSize: 24; font.bold: true
                    width: Math.min(implicitWidth,table.width-10)
                    fontSizeMode:Text.HorizontalFit; minimumPixelSize:13
                    readonly property bool arrived: root.progress>=showAt
                    visible: arrived && !effectLayer.pinned
                    opacity: Math.max(0,Math.min(1,(1-root.progress)/.18,1.35-(root.progress-showAt)*1.8))
                }
            }
        }
        }
        Flickable {
            id: rack
            // Removing the hand while the last strike is in flight moves its target.
            visible: (root.d.stage==="open" || root.refilling) && root.hand.length>0 &&
                     (!!root.d.life?.[root.seat] || (root.hit && root.d.victim===root.seat))
            Layout.fillWidth: !root.lowLandscape; Layout.fillHeight: root.lowLandscape
            Layout.preferredWidth: root.lowLandscape ? Math.min(85,root.width*.2) : 0
            Layout.preferredHeight: root.lowLandscape ? 0 : Math.min(148,root.height*.26)
            contentWidth: cards.width; contentHeight: cards.height+8; clip: true; boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if(visible) { contentX=0; contentY=0 }
            ScrollIndicator.horizontal: ScrollIndicator {}
            ScrollIndicator.vertical: ScrollIndicator {}
            Grid {
                id: cards
                columns: root.lowLandscape ? 1 : Math.max(1,root.hand.length)
                x: Math.max(0,(rack.width-width)/2); spacing: 5; y: 6
                Repeater {
                    id: handCards
                    model: rack.visible ? root.hand.length : 0
                    ActionCard {
                        width: root.lowLandscape ? rack.width-4 : Math.min((rack.width-12)/3,Math.max(96,height*.76))
                        height: root.lowLandscape ? Math.max(45,(rack.height-20)/3) : rack.height-10
                    }
                }
            }
        }
    }
    Rectangle {
        id: draft
        objectName: "lootDraft"
        visible: root.offering
        anchors.fill: parent
        color: "#ba100921"
        Flickable {
            id: deal
            anchors.fill: parent; clip: true
            // Compare both deals with the heading and the explanation already reserved.
            readonly property real cardSpace: height-16-headingBox.height-draftHint.height-2*stack.spacing
            contentHeight: stack.height+16
            boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if (visible) contentY=0
            ScrollIndicator.vertical: ScrollIndicator {}
            Column {
                id: stack
                width: deal.width; spacing: deal.height<390 ? 8 : 13
                y: Math.max(8,(deal.height-height)/2)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    id: headingBox
                    width: parent.width-18
                    height: heading.height+32
                    Text {
                        id: heading
                        y: 5; anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width-16; horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Choose three cards")
                        color: "#ffedba"; font.bold: true; font.pixelSize: Math.min(24,deal.width*.06)
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; y: heading.height+11; spacing: 13
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                readonly property bool chosen: index<root.picks.length
                                width: 13; height: 18; radius: 3
                                color: chosen ? "#ffe676" : "#321933"
                                border.color: "#ffcf74"
                                Text {
                                    visible: parent.chosen
                                    anchors.centerIn: parent
                                    text: "✓"; font.pixelSize: 11; font.bold: true; color: "#321933"
                                }
                            }
                        }
                    }
                }
                Grid {
                    id: offer
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property real aspect: 1.52
                    readonly property real rowGap: Math.max(0,Math.min(6,(deal.width-6*44)/7))
                    readonly property real gridGap: Math.min(14,deal.width*.024)
                    readonly property real oneRow: Math.min((deal.width-rowGap*7)/6,deal.cardSpace/aspect)
                    readonly property real twoRows: Math.min((deal.width-gridGap*4)/3,(deal.cardSpace-gridGap)/(2*aspect))
                    columns: deal.width>=300 && (twoRows<44 || oneRow>=twoRows) ? 6 : 3
                    spacing: columns===6 ? rowGap : gridGap
                    readonly property bool icons: edge<68
                    readonly property int edge: Math.max(44,Math.min(169,Math.floor(columns===6 ? oneRow : twoRows)))
                    Repeater {
                        model: draft.visible ? root.hand.length : 0
                        ActionCard {
                            symbolOnly: offer.icons
                            width: offer.edge; height: Math.round(width*offer.aspect)
                        }
                    }
                }
                Text {
                    id: draftHint
                    objectName: "lootDraftHint"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width-20; height: 40
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap; fontSizeMode: Text.Fit; minimumPixelSize: 10
                    text: {
                        const name=root.labels[root.hand[root.focusIndex]]
                        if(!name || !root.explanation || root.explanation.startsWith(name+" "))return root.explanation
                        return name+" · "+root.explanation
                    }
                    font.pixelSize: Theme.fontSize(15); font.bold: true; color: "#ffedba"
                    style: Text.Outline; styleColor: "#191729"
                }
            }
        }
    }
}
