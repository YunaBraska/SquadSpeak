pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "StormScenery.js" as Field

ArcadeBoard {
    id: root
    signal hit(int lane, int side, bool fatal)
    readonly property int side: Math.max(0,seat)%2
    readonly property var colors: ["#6affdd","#ff8c80"]
    readonly property var names: [qsTranslate("CloudBoard","Sprout"),qsTranslate("CloudBoard","Fox"),qsTranslate("CloudBoard","Giant")]
    readonly property var rows: d.units || []
    readonly property int crossing: d.crossing || 0
    readonly property int links: d.links || 0
    readonly property bool motion: scenery.activeScene
    readonly property bool compact: height<405
    property int selected: 0
    property int targetLane: -1
    property bool dragging: false
    property point ghost
    property bool started: false
    function sendUnit(lane) {
        if(lane<0 || lane>2) return
        if(d.power<(selected+2)*100 || rows.filter(u=>u[2]===lane && u[1]%2===side).length>=5) {
            blocked.restart()
            return
        }
        play({op:"deploy",kind:selected,lane:lane})
    }
    function dropLane(point) {
        if (!bridges.contains(bridges.mapFromItem(root,point))) return -1
        const local=field.mapFromItem(root,point)
        return field.laneAt(local.x,local.y)
    }
    function clearDrag() { dragging=false; targetLane=-1 }
    onVisibleChanged: if(!visible) clearDrag()
    Timer { id: blocked; interval: 800 }
    ListModel { id: pieces }
    // A unit keeps its delegate as neighbours leave. Only motion is interpolated locally.
    onRowsChanged: {
        let i=0
        for(const row of rows) {
            while(i<pieces.count && pieces.get(i).uid!==row[0]) {
                hit(pieces.get(i).lane,1-pieces.get(i).owner%2,true)
                pieces.remove(i)
            }
            if(i===pieces.count) {
                pieces.append({uid:row[0],owner:row[1],lane:row[2],kind:row[3],distance:row[4],hp:row[5]})
                started=true
                if(row[1]===seat) cue("game-choose")
            } else {
                const unit=pieces.get(i)
                if(unit.distance!==row[4]) pieces.setProperty(i,"distance",row[4])
                if(unit.hp!==row[5]) {
                    hit(row[2],1-row[1]%2,false)
                    pieces.setProperty(i,"hp",row[5])
                }
            }
            ++i
        }
        while(pieces.count>i) {
            hit(pieces.get(i).lane,1-pieces.get(i).owner%2,true)
            pieces.remove(i)
        }
    }

    Rectangle { anchors.fill: parent; radius: 11; color: "#101e34" }
    Item {
        id: header
        width: parent.width; height: root.compact?35:47
        Repeater {
            model: 2
            Item {
                id: score
                required property int index
                readonly property int team: index===0?root.side:1-root.side
                readonly property int value: root.d.points?.[team] || 0
                x: index===0?6:header.width-width-6
                width: (header.width-26)/2; height: header.height
                Row {
                    anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -3
                    x: score.index===0?0:parent.width-width; spacing: -2
                    Repeater {
                        model: (root.game.capacity||0)/2
                        ArcadeAvatar {
                            required property int index
                            pane: root.pane; seat: score.team+index*2
                            height: width; width: Math.min(header.height-12,(score.width-52)*2/root.game.capacity+1)
                            Rectangle {
                                anchors.fill: parent; radius: width/2; color:"transparent"
                                border.width: 2; border.color: parent.seat===root.seat?"#ffe990":root.colors[score.team]
                            }
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -3
                    x: score.index===0?parent.width-width:0
                    color: root.colors[score.team]; font.bold:true; font.pixelSize:root.width<400?14:17
                    text:score.value+"/60"
                    Accessible.name: Info.teamName(root.game.id,score.team)+" "+text
                }
                Rectangle {
                    width: parent.width; height: 5; y: parent.height-8; radius: 3; color: "#33405a"
                    Rectangle {
                        width: parent.width*score.value/60; height: parent.height; radius: 3
                        x: score.index===0?0:parent.width-width; color: root.colors[score.team]
                        Behavior on width { enabled: root.motion; NumberAnimation { duration:160 } }
                    }
                }
            }
        }
    }
    readonly property alias camera: bridges
    ArcadeViewport {
        id: bridges
        gameId: "storm"
        anchors.horizontalCenter: parent.horizontalCenter
        y: header.height
        height: Math.max(1,bar.y-y)
        width: Math.min(root.width,height*1.78)
        home: Qt.point(.5,.45)
        onMovementStarted: root.clearDrag()
        onZoomChanged: root.clearDrag()
    }
    ArcadeViewport.Surface {
        id: field
        camera: bridges
        objectName: "stormField"
        readonly property real unit: Math.min(width/390,height/448)
        readonly property var paths: Field.routes(width,height,root.crossing)
        function laneAt(x,y) { return Field.nearest(paths,x,y,root.crossing) }
        onPathsChanged: terrain.requestPaint()
        Canvas {
            id: terrain
            anchors.fill: parent
            readonly property int seed: scenery.seed
            readonly property int links: root.links
            onLinksChanged: requestPaint()
            onSeedChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: if(visible && width>1 && height>1) Field.paint(getContext("2d"),width,height,seed,root.side,root.crossing,links)
        }
        ArcadeLandscape { id: scenery; scene:"storm"; match:root.game.id || "" }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: mouse=>root.targetLane=field.laneAt(mouse.x,mouse.y)
            onExited: root.targetLane=-1
            onClicked: mouse=>{root.sendUnit(field.laneAt(mouse.x,mouse.y));root.clearDrag()}
        }
        Repeater {
            model: 2
            Item {
                id: span
                required property int index
                objectName: "stormLink_"+index
                visible: !!(root.links & (1<<index))
                readonly property var a: field.paths[index][18]
                readonly property var b: field.paths[index+1][18]
                x: (a.x+b.x)/2; y: (a.y+b.y)/2
                rotation: Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI
                property int direction: 1
                Connections {
                    target: root
                    function onHit(lane: int, side: int, fatal: bool) {
                        if (!span.visible || lane<span.index || lane>span.index+1) return
                        const from=lane===span.index ? span.index+1 : span.index
                        if (root.d.control[from]!==side) return
                        span.direction=from===span.index ? 1 : -1
                        spark.color=root.colors[side]
                        pulse.restart()
                    }
                }
                Text {
                    anchors.centerIn: parent
                    text:"↔"; color:"#4e3448"; font.bold:true
                    font.pixelSize:Math.max(13,field.unit*19)
                }
                Rectangle {
                    id: spark
                    opacity: 0; width:24; height:18; radius:9; y:-height/2
                    border.color:"#142239"
                    Text { anchors.centerIn:parent; text:"+1"; font.pixelSize:12; font.bold:true; color:"#132334" }
                }
                ParallelAnimation {
                    id: pulse
                    NumberAnimation { target:spark; property:"opacity"; from:1; to:0; duration:680; easing.type:Easing.InCubic }
                    NumberAnimation { target:spark; property:"x"; from:-12-(root.motion?span.direction*15:0); to:-12+(root.motion?span.direction*15:0); duration:560 }
                }
            }
        }
        Repeater {
            model: 3
            Button {
                id: beacon
                required property int index
                objectName:"stormLane_"+index
                readonly property var pos: Field.point(field.width,field.height,Field.pathX(index,0),0,.28)
                readonly property bool gold: root.d.wind===index
                readonly property bool focusLane: visualFocus || root.targetLane===index
                Repeater {
                    model: beacon.focusLane ? 12 : 0
                    Rectangle {
                        required property int index
                        readonly property var p: field.paths[beacon.index][22+index]
                        x:p.x-beacon.x-width/2; y:p.y-beacon.y-height/2
                        width: Math.max(4,6*field.unit); height:width; radius:width/2
                        color:"#ffffff"; border.color:"#353345"
                    }
                }
                readonly property int control: root.d.control?.[index] ?? -1
                readonly property color ink: control<0?"#ffe3a3":root.colors[control]
                width: Math.max(40,field.width*.185); height: Math.max(40,field.height*.115)
                x:pos.x-width/2; y:pos.y-height/2
                Accessible.name: qsTranslate("CloudBoard","Guard lane %1").arg(index+1)+" · "+root.names[root.selected]+(gold?" ×2":"")
                onClicked: {root.sendUnit(index);root.clearDrag()}
                onHoveredChanged: if(!root.dragging) root.targetLane=hovered?index:-1
                padding:0
                function burst(fallen) {
                    if(!visible) return
                    flare.color=fallen?"#ff855f":ink
                    flash.restart()
                    root.cue(fallen?"game-trap":"piece-core")
                }
                Connections {
                    target: root
                    function onHit(lane: int, side: int, fatal: bool) { if(fatal && lane===beacon.index) beacon.burst(true) }
                }
                onControlChanged: if(control>=0 && root.started) burst(false)
                onGoldChanged: if(gold && root.started) burst(false)
                background: Item {
                    Rectangle {
                        id: halo
                        width: parent.width; height: Math.min(parent.height,width*.7)
                        anchors.centerIn: parent; radius: height/2
                        rotation: 9
                        border.width: beacon.focusLane?4:2; border.color: beacon.focusLane?"white":beacon.ink
                        color: Qt.alpha(beacon.ink,beacon.focusLane ? 0.44:.13)
                        Rectangle {
                            anchors.fill: parent; anchors.margins:-5; radius: height/2
                            visible: beacon.gold; border.color:"#ffdc53"; border.width:3; color:"transparent"
                            SequentialAnimation on opacity {
                                running: root.motion && beacon.gold; loops: Animation.Infinite
                                NumberAnimation { from:.42; to:1; duration:520 }
                                NumberAnimation { from:1; to:.42; duration:520 }
                            }
                        }
                    }
                    Item {
                        id: flare
                        property color color
                        anchors.centerIn: parent; opacity:0
                        Repeater {
                            model: 12
                            Rectangle {
                                required property int index
                                width: 4; height: 10; radius: 2; color:flare.color
                                x: Math.sin(index*Math.PI/6)*beacon.width*.68
                                y: Math.cos(index*Math.PI/6)*beacon.height*.85
                                rotation: -index*30
                            }
                        }
                        ParallelAnimation {
                            id:flash
                            NumberAnimation { target:flare; property:"opacity"; from:1; to:0; duration:650 }
                            NumberAnimation { target:flare; property:"scale"; from:root.motion ? 0.24:1; to:root.motion?1.65:1; duration:650 }
                        }
                    }
                }
                contentItem: Item {
                    Text {
                        anchors.centerIn: parent; font.pixelSize:Math.min(34,parent.height*.7); font.bold:true
                        text: "✦"; color: beacon.gold?"#ffe160":beacon.ink
                    }
                    Text {
                        objectName: "stormGate_"+beacon.index
                        readonly property var gate: field.paths[beacon.index][33]
                        readonly property var ahead: field.paths[beacon.index][31]
                        x:gate.x-beacon.x-width/2; y:gate.y-beacon.y-height/2
                        visible: !root.started || beacon.focusLane
                        text:"❯❯"; rotation:Math.atan2(ahead.y-gate.y,ahead.x-gate.x)*180/Math.PI
                        font.bold:true; color:"#17374a"; font.pixelSize:Math.max(12,field.unit*17)
                        style: Text.Outline; styleColor:"#efdfad"
                        SequentialAnimation on scale {
                            running: root.motion && (!root.started || beacon.focusLane); loops:Animation.Infinite
                            NumberAnimation { from:.87;to:1.12;duration:440 }
                            NumberAnimation { from:1.12;to:.87;duration:440 }
                        }
                    }
                }
            }
        }
        Repeater {
            model: pieces
            Item {
                id: actor
                required property int lane
                required property int kind
                required property int distance
                required property int hp
                required property int owner
                readonly property bool own: owner%2===root.side
                readonly property color ink: root.colors[owner%2]
                property real progress: distance
                Behavior on progress { enabled:root.motion; NumberAnimation { duration:195 } }
                readonly property var pos: Field.walk(field.width,field.height,lane,progress,own,root.crossing)
                x:pos.x+(own?-1:1)*field.unit*5; y:pos.y; z:y
                readonly property real extent: Math.max(19,(kind===2?52:45)*field.unit*pos.k)
                readonly property int life: [14,13,25][kind]
                onHpChanged: if(hp>0 && hp<life) strike.restart()
                Rectangle {
                    width: actor.extent*.84; height: width*.32; radius: height/2
                    anchors.centerIn: parent; color:"#70142536"; border.color:actor.ink; border.width:2
                }
                Image {
                    id: hero
                    width:actor.extent; height:width; x:-width/2; y:-height
                    source:Info.art(8+actor.kind); sourceSize.width: 120; mirror:!actor.own
                    fillMode: Image.PreserveAspectFit
                    transform: Translate {
                        y:root.motion && actor.progress<180?-3*Math.abs(Math.sin(actor.progress*.126)):0
                    }
                    SequentialAnimation {
                        id:strike
                        NumberAnimation { target:hero;property:"scale";from:1;to:root.motion ? 0.79:1;duration:90 }
                        NumberAnimation { target:hero;property:"scale";to:1;duration:220;easing.type:Easing.OutBack }
                    }
                    Text {
                        anchors.centerIn: parent; text:"✦"; color:"#fff7bf"; font.pixelSize:parent.width*.8
                        visible: strike.running
                    }
                }
                Rectangle {
                    x:-width/2; y:-actor.extent-height; height:5; width:actor.extent*.8; color:"#101a2d"
                    Rectangle {
                        x:1; y:1; height:3; width:(parent.width-2)*actor.hp/actor.life; color:actor.ink
                    }
                    Rectangle {
                        x:-4; y:-1; width:7; height:7; radius:4; color:Info.playerColor(actor.owner)
                        border.color:"#14213b"
                    }
                }
            }
        }
    }
    Item {
        x:bridges.x; y:bridges.y; width:bridges.width; height:bridges.height
        Rectangle {
            z:1000; x:7; y:7; height:25; width:bonus.implicitWidth+16; radius:11; color:"#ffde86"
            Text {
                id:bonus; anchors.centerIn:parent; color:"#41231c"; font.bold:true; font.pixelSize:13
                text: ["↖","↑","↗"][root.d.wind||0]+"  ×2  "+root.d.seconds+"s"
            }
        }
        Rectangle {
            z:1001; anchors.bottom:parent.bottom; anchors.horizontalCenter:parent.horizontalCenter
            anchors.bottomMargin:4; radius:10; color:"#e8112037"; width:Math.min(field.width-12,hint.implicitWidth+26); height:25
            visible:!root.started || blocked.running
            Text {
                id:hint
                anchors.fill:parent; anchors.margins:3
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                font.bold:true; font.pixelSize:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                color:blocked.running?"#ff9b88":"#ffedbd"
                text:blocked.running?(root.d.power<(root.selected+2)*100?"◆ "+(root.selected+2)+"   ↻":"✕   5/5"):qsTr("Drag a unit onto a bridge")
            }
        }
    }
    Item {
        id:bar
        width:parent.width; height:root.compact?20:27; y:cards.y-height
        Text {
            id:energy; x:8; anchors.verticalCenter:parent.verticalCenter; color:"#ffe190"; font.bold:true
            text:"◆ "+Math.floor((root.d.power||0)/100)+"/8"
        }
        Row {
            x:energy.width+18; width:parent.width-x-7; spacing:4; anchors.verticalCenter:parent.verticalCenter
            Repeater {
                model:8
                Rectangle {
                    id:cell
                    required property int index
                    width: (parent.width-28)/8; height:8; radius:3; color:"#344569"
                    Rectangle {
                        width: parent.width*Math.max(0,Math.min(1,(root.d.power||0)/100-cell.index))
                        height: parent.height; radius:3; color:"#ffdc84"
                        Behavior on width { enabled:root.motion; NumberAnimation { duration:150 } }
                    }
                }
            }
        }
    }
    Row {
        id:cards
        anchors.bottom:parent.bottom; anchors.horizontalCenter:parent.horizontalCenter
        width:Math.min(root.width-8,520); height:Math.min(100,Math.max(58,root.height*.17)); spacing:6
        Repeater {
            model:3
            Button {
                id:card
                required property int index
                objectName:"stormCard_"+index
                width:(cards.width-12)/3; height:cards.height-3
                enabled:root.d.power>=(index+2)*100
                opacity:enabled?1:.53
                readonly property bool chosen: root.selected===index
                padding:3
                Accessible.name:root.names[index]+" ◆ "+(index+2)+" › "+root.names[(index+1)%3]
                Accessible.checked:chosen
                onClicked:root.selected=index
                background:Rectangle {
                    radius:12; border.width:card.chosen?2:1; border.color:card.chosen?"#ffdc84":"#526785"
                    gradient:Gradient {
                        GradientStop{position:0;color:card.chosen?"#54533e":"#2e4666"}
                        GradientStop{position:1;color:"#192740"}
                    }
                }
                contentItem:Item {
                    Image {
                        height:parent.height-16; width:height; anchors.horizontalCenter:parent.horizontalCenter
                        source:Info.art(8+card.index); fillMode:Image.PreserveAspectFit; sourceSize.width:150
                    }
                    Text {
                        anchors.right:parent.right; anchors.rightMargin:3; color:"#ffe097"
                        font.bold:true; font.pixelSize:12; text:"◆"+(card.index+2)
                    }
                    Text {
                        anchors.bottom:parent.bottom; width:parent.width; horizontalAlignment: Text.AlignHCenter
                        font.bold:true; font.pixelSize:12; fontSizeMode:Text.Fit; color:"white"; text:root.names[card.index]
                    }
                    Row {
                        anchors.bottom:parent.bottom; anchors.bottomMargin:16; anchors.right:parent.right
                        Text { text:"›"; color:"#80ffe1"; font.bold:true }
                        Image { width:18; height:18; source:Info.art(8+(card.index+1)%3); sourceSize.width:48 }
                    }
                }
                MouseArea {
                    anchors.fill:parent
                    preventStealing:true
                    cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                    onPressed: { root.selected=card.index; root.clearDrag() }
                    onPositionChanged: mouse=>{
                        if(!pressed) return
                        root.dragging=true
                        root.ghost=mapToItem(root,mouse.x,mouse.y)
                        root.targetLane=root.dropLane(root.ghost)
                    }
                    onReleased: mouse=>{
                        const lane=root.dropLane(mapToItem(root,mouse.x,mouse.y))
                        root.clearDrag()
                        root.sendUnit(lane)
                    }
                    onCanceled: root.clearDrag()
                }
            }
        }
    }
    Image {
        visible:root.dragging; source:Info.art(8+root.selected); sourceSize.width:130
        width:64; height:64; x:root.ghost.x-width/2; y:root.ghost.y-height
    }
}
