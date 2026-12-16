pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    property var picks: []
    property int card: -1
    property int preview: -1
    readonly property int focusIndex: preview>=0 ? preview : drafting ? (picks[picks.length-1] ?? -1) : card
    readonly property string explanation: hints[hand[focusIndex]] || ""
    readonly property bool readingCard: rack.visible && moving && !d.used && !!explanation
    onDraftingChanged: preview=-1
    readonly property bool drafting: d.stage==="draft"
    readonly property bool moving: !d.busy && d.stage==="open" && d.turn===seat
    readonly property bool placing: d.stage==="place" && !d.ready?.[seat]
    readonly property var hand: (drafting ? d.offer : d.hand) || []
    readonly property var labels: Info.lootLabels()
    readonly property var hints: Info.lootHints()
    readonly property bool offering: drafting && hand.length>0 && !!d.life?.[seat]
    component ActionCard: LootCard {
        required property int index
        objectName: "lootCard_"+index
        code: root.hand[index] ?? 0
        text: root.labels[code]
        hint: root.hints[code]
        marked: root.drafting ? root.picks.includes(index) : root.card===index
        enabled: root.offering || (root.moving && !root.d.used)
        readonly property bool inspecting: visible && (hovered || visualFocus || pressed)
        onInspectingChanged: {
            if(inspecting) root.preview=index
            else if(root.preview===index) root.preview=-1
        }
        onClicked: root.choose(index)
    }
    readonly property string effect: d.effect || ""
    readonly property bool busy: !!d.busy
    onDChanged: if (d.busy && d.effect && d.victim>=0) {
        sparkle.restart()
        flight.restart()
        cue(d.effect==="gold"?"piece-core":d.effect.startsWith("card")?"game-choose":"game-trap")
    }
    function choose(i) {
        if (drafting) {
            if(picks.includes(i)) picks=picks.filter(k=>k!==i)
            else if(picks.length<3) {
                picks=picks.concat([i])
                if(picks.length===3) { play({op:"draft",picks:picks}); picks=[] }
            }
        } else if (moving && !d.used) card=card===i?-1:i
    }
    function use(box) { play({op:"card",index:card,box:box}); card=-1 }
    readonly property bool hit: busy && ["fire","water","ice"].includes(effect)
    readonly property bool gold: busy && effect==="gold"
    readonly property string blast: effect==="fire"?"#ff7848":effect==="ice"?"#affcff":"#60b9ff"
    property real progress: 0
    NumberAnimation { id: flight; target: root; property: "progress"; from: 0; to: 1; duration: Theme.reducedMotion ? 1 : 1160 }
    ArcadeLandscape { scene:"loot"; match:root.game.id || "" }
    Rectangle { visible: !root.offering; width: parent.width; height: 36; color: "#e3160f25" }
    ColumnLayout {
        anchors.fill: parent; spacing: 0
        RowLayout {
            visible: !root.offering && !root.readingCard
            Layout.fillWidth: true; Layout.preferredHeight: 36
            Layout.leftMargin: 8; Layout.rightMargin: 8
            Text {
                color:"#ffd579"; font.bold: true; font.pixelSize: 15
                text: (root.d.reverse?"↺ ":"↻ ")+(root.d.round||1)
            }
            Text {
                color: "#fff1cc"; font.bold: true; font.pixelSize: 14; textFormat: Text.PlainText
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                readonly property bool waiting: root.drafting || (root.d.stage==="place" && !root.placing)
                text: waiting ? "✓ "+(root.d.ready||[]).filter((v,i)=>v && root.d.life?.[i]).length+"/"+
                                (root.d.life||[]).filter(v=>v>0).length :
                      root.placing ? qsTr("Place a trap") : Info.turnLabel(root.game.players,root.seat,root.d.turn)
                Accessible.name: waiting ? qsTranslate("GamePane","Waiting for the other player")+" "+text : text
            }
            Image { visible: !root.drafting; source: Info.art(14); Layout.preferredWidth:22; Layout.preferredHeight:22 }
            Text {
                visible: !root.drafting; color:"#ffda84"; font.bold:true
                text: (root.d.boxes||[]).filter(code=>code>=0).length+(root.d.left>1?" ×2":"")+(root.d.next===2?" → ×2":"")
            }
        }
        RowLayout {
            visible: root.readingCard
            Layout.fillWidth: true; Layout.preferredHeight: 36
            Layout.leftMargin: 6; Layout.rightMargin: 6
            Label {
                objectName: "lootHandHint"
                Layout.fillWidth: true; Layout.preferredHeight: 36; Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap; fontSizeMode: Text.Fit; minimumPixelSize: 10
                color: "#fff1cc"; font.bold: true
                text: root.card>=0 ? root.hints[root.hand[root.card]] : root.explanation
            }
            ActionButton {
                primary: true; visible: root.hand[root.card]>=2
                glyph: "check"; iconOnly: true
                text: root.labels[root.hand[root.card]]||""
                onClicked: root.use(-1)
            }
        }
        Item {
            id: table
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
            clip: true
            readonly property real size: Math.max(19,Math.min(51,width*.122,height*.14))
            TreasureTable {
                id: felt
                anchors.centerIn: parent
                width: Math.min(parent.width*.94,parent.height*1.49)
                height: Math.min(parent.height*.94,width)
            }
            Repeater {
                id: guests
                model: (root.game.players||[]).length
                Item {
                    id: guest
                    required property int index
                    readonly property real angle: (index-root.seat)*Math.PI*2/root.game.capacity+Math.PI/2
                    readonly property int life: root.d.life?.[index]||0
                    readonly property bool activeTurn: root.d.stage==="open" && root.d.turn===index
                    width: Math.min(114,table.width*(Math.abs(Math.cos(angle))>.7 ? .193 : .34)); height:table.size+28
                    x: (table.width-width)/2+Math.min((table.width-width-4)/2,felt.width*.48)*Math.cos(angle)
                    y: (table.height-height)/2+Math.min((table.height-height-8)/2,felt.height*.5)*Math.sin(angle)
                    z: 2
                    opacity: life || (root.busy && root.d.victim===index) ? 1 : .35
                    scale: activeTurn ? 1.06 : 1
                    Behavior on scale { NumberAnimation { duration: 230 } }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                        width: Math.min(parent.width,Math.max(58,playerName.implicitWidth+12)); height:31; radius:9
                        color: guest.activeTurn ? "#46233a" : "#eb1a102a"
                        border.color: guest.activeTurn ? "#ffe39b" : "#7c505f"
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: table.size; height: width; radius: width/2
                        color: "#422844"; border.width: 3
                        border.color: root.busy && root.d.victim===guest.index && ["fire","water","ice"].includes(root.effect) ? "#fc5230" :
                            root.d.stage==="open" && root.d.turn===guest.index ? "#ffdf85" : Info.playerColor(guest.index)
                        ArcadeAvatar {
                            anchors.fill: parent; anchors.margins: 3; pane: root.pane; seat: guest.index
                            confirmed: root.d.stage!=="open" && guest.life>0 && !!root.d.ready?.[seat]
                        }
                        Text { visible: root.d.turn===guest.index && root.d.stage==="open"; text:"▼"; color:"#ffe694"; font.bold:true; x: -9; y:height/2 }
                    }
                    Text {
                        id: playerName
                        y: table.size; width: parent.width-6; anchors.horizontalCenter: parent.horizontalCenter; color: guest.activeTurn ? "#ffdf85" : "white"; textFormat: Text.PlainText; elide: Text.ElideRight
                        font.bold: true; font.pixelSize: 11; horizontalAlignment: Text.AlignHCenter; text: root.game.players?.[guest.index]?.name||""
                    }
                    Row {
                        y:table.size+13; anchors.horizontalCenter: parent.horizontalCenter; spacing:3
                        Text { color:"#ff8290"; font.pixelSize:11; text:"♥".repeat(Math.min(5,guest.life)) }
                        Image { width:13; height:13; source:Info.art(14) }
                        Text { color:"#ffda7a"; font.bold:true; font.pixelSize:11; text:root.game.players?.[guest.index]?.score||0 }
                    }
                }
            }
            Image {
                anchors.centerIn: parent; source: Info.art(root.hit?13:12)
                width: Math.min(felt.width,felt.height)*(root.hit ? .41 : root.drafting ? .42 : .236)
                height: width; fillMode: Image.PreserveAspectFit
                z: root.hit ? 4 : 0
                scale: root.hit ? Math.min(1,root.progress*7) : 1
            }
            Item {
                id: chests
                visible: !root.drafting; anchors.centerIn: parent
                Accessible.description: qsTr("Open a chest or play one card first.")
                width: felt.width*(table.width<420 ? .5 : .59); height: felt.height*.59
                readonly property int count: root.d.boxes?.length || 1
                readonly property real edge: Math.max(21,Math.min(59,Math.PI*Math.min(width,height)/count*.98))
                function angle(i) { return (i+.5)*Math.PI*2/count }
                function px(i) { return width*(1+Math.sin(angle(i)))/2 }
                function py(i) { return height*(1-Math.cos(angle(i)))/2 }
                Repeater {
                    model: root.d.boxes?.length||0
                    Button {
                        id: chest
                        required property int index
                        readonly property int stateCode: root.d.boxes?.[index] ?? -1
                        objectName: "chest_"+index
                        width: chests.edge; height: width; padding: 0
                        x: chests.px(index)-width/2; y: chests.py(index)-height/2
                        opacity: stateCode<0?0:1
                        enabled: stateCode>=0 && (root.placing || root.moving) && (root.card<0 || (root.hand[root.card]<2 && stateCode!==2 && !(root.hand[root.card]===0 && stateCode===1)))
                        Accessible.name: qsTr("Chest %1").arg(index+1)
                        Accessible.description: stateCode===2 ? qsTr("Trap") : stateCode===1 ? qsTr("Safe") : ""
                        background: Rectangle { radius: 6; color: chest.hovered?"#91623f":"transparent"; border.color: chest.stateCode===2?"#ff516f":chest.stateCode===1?"#67f7c4":"transparent"; border.width: 2 }
                        contentItem: Image {
                            source: Info.art(14); fillMode: Image.PreserveAspectFit
                            Rectangle {
                                visible: chest.stateCode>0
                                anchors.top:parent.top; anchors.right:parent.right
                                width:16; height:width; radius:8; color:chest.stateCode===2 ? "#c12747" : "#1d9765"
                                border.color:"white"
                                Text { anchors.centerIn:parent; color:"white"; font.bold:true; text:chest.stateCode===2?"!":"✓" }
                            }
                        }
                        onClicked: {
                            if (root.card>=0) root.use(index)
                            else root.play({op:root.placing?"place":"open",box:index})
                        }
                    }
                }
            }
            Item {
                id: effectLayer; anchors.fill: parent; z: 5
                visible: root.busy && !!root.effect
                readonly property var receiver: guests.itemAt(root.d.victim??-1)
                readonly property real tx: receiver ? receiver.x+receiver.width/2 : width/2
                readonly property real ty: receiver ? receiver.y+table.size/2 : height/2
                readonly property real sx: root.gold ? chests.x+chests.px(root.d.target) : width/2
                readonly property real sy: root.gold ? chests.y+chests.py(root.d.target) : height/2
                readonly property real t: Math.min(1,root.progress*1.57)
                Repeater {
                    model: effectLayer.visible && (root.gold||root.hit) && !Theme.reducedMotion ? 15 : 0
                    Rectangle {
                        required property int index
                        readonly property real p: Math.max(0,Math.min(1,(root.progress-.5)*2))
                        readonly property real r: p*(32+(index%3)*15)
                        x: effectLayer.tx+Math.cos(index*2.4)*r-width/2
                        y: effectLayer.ty+Math.sin(index*2.4)*r-height/2
                        width: 4+index%4; height: width; radius: width/2; opacity: p>0?1-p:0
                        color: index%3===0?"white":root.gold?"#ffe68b":root.blast
                    }
                }
                Item {
                    width: 47; height: width
                    opacity: Math.min(1,(1-root.progress)*3)
                    x: effectLayer.sx+(effectLayer.tx-effectLayer.sx)*effectLayer.t-width/2
                    y: effectLayer.sy+(effectLayer.ty-effectLayer.sy)*effectLayer.t-height/2-Math.sin(effectLayer.t*Math.PI)*32
                    Image { anchors.fill: parent; source: Info.art(7); visible: root.gold }
                    Rectangle { anchors.fill: parent; radius: width/2; visible: root.hit; color: root.blast; opacity: .8 }
                    Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 28; visible: root.hit
                        text: root.effect==="ice"?"❄":root.effect==="water"?"≋":"✸" }
                }
                Text {
                    id: impact
                    readonly property bool isCard: root.effect.startsWith("card")
                    x: Math.max(0,Math.min(parent.width-width,(isCard ? parent.width/2 : effectLayer.tx)-width/2))
                    y: Math.max(0,(isCard ? parent.height/2 : effectLayer.ty)-height/2)
                    color: root.hit?"#ff9b83":"#ffed92"; style: Text.Outline; styleColor: "#380f24"; font.pixelSize: 26; font.bold: true
                    text: root.gold?"+1 ✦":isCard ? root.labels[Number(root.effect.slice(4))]||"" : "−1 ♥"
                    opacity: 0
                    SequentialAnimation {
                        id: sparkle
                        PauseAnimation { duration: impact.isCard || Theme.reducedMotion ? 0 : 490 }
                        NumberAnimation { target: impact; property:"opacity"; from: 1; to: 0; duration: 880 }
                    }
                }
            }
        }
        Flickable {
            id: rack
            visible: !root.drafting && root.hand.length>0 && root.d.stage!=="place" && !!root.d.life?.[root.seat]
            Layout.fillWidth: true; Layout.preferredHeight: Math.min(128,root.height*.31)
            contentWidth: cards.width; clip: true; boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if(visible) contentX=0
            ScrollIndicator.horizontal: ScrollIndicator {}
            Row {
                id: cards
                x: Math.max(0,(rack.width-width)/2); spacing: 6; y: 6
                Repeater {
                    model: rack.visible ? root.hand.length : 0
                    ActionCard {
                        width: Math.min((rack.width-12)/3,(rack.height-10)*.72)
                        height: rack.height-10
                    }
                }
            }
        }
    }
    Rectangle {
        id: draft
        objectName: "lootDraft"
        visible: root.offering
        anchors.fill: parent; radius: 12
        color: "#ba100921"
        Flickable {
            id: deal
            anchors.fill: parent; clip: true
            contentHeight: stack.height+16
            boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if (visible) contentY=0
            ScrollIndicator.vertical: ScrollIndicator {}
            Column {
                id: stack
                width: deal.width; spacing: 13
                y: Math.max(8,(deal.height-height)/2)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width-18,Math.max(235,heading.implicitWidth+52))
                    height: heading.height+30; radius: 11
                    color: "#f71f102d"; border.color: "#b4925a"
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
                                width: 10; height: width; rotation: 45; radius: 1
                                color: index<root.picks.length ? "#ffe676" : "#462142"
                                border.color: "#ffcf74"; border.width: 1.5
                            }
                        }
                    }
                }
                Grid {
                    id: offer
                    anchors.horizontalCenter: parent.horizontalCenter
                    columns: deal.width>deal.height*1.65 && deal.width>552 ? 6 : 3
                    spacing: Math.min(14,deal.width*.024)
                    readonly property real edge: Math.floor(Math.min(169,
                        (deal.width-spacing*(columns+1))/columns,
                        Math.max(76,(deal.height-150)/(columns===6 ? 1 : 2)/1.52)))
                    Repeater {
                        model: draft.visible ? root.hand.length : 0
                        ActionCard {
                            width: offer.edge; height: Math.round(width*1.52)
                        }
                    }
                }
                Text {
                    objectName: "lootDraftHint"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width-20; height: 40
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap; fontSizeMode: Text.Fit; minimumPixelSize: 10
                    text: root.explanation; font.pixelSize: Theme.fontSize(15); font.bold: true; color: "#ffedba"
                    style: Text.Outline; styleColor: "#191729"
                }
            }
        }
    }
}
