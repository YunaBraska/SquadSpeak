pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property var line: d.line || []
    readonly property int count: line.filter(k=>k>=0).length
    readonly property var icons: [8,9,10]
    readonly property alias camera: field
    readonly property bool tall: height>width
    readonly property int team: seat%2
    readonly property real token: Math.min(60, Math.max(26,Math.max(width,height)*.084))
    function spot(lane,progress,offset=0) {
        const across=Scenery.laneFraction(tall,lane)*Math.min(width,height)+offset
        return tall ? Qt.point(across,height*(1-progress)) : Qt.point(width*progress,across)
    }
    function deployment(lane,i,side) {
        const distance=.17+i*.086
        return spot(lane,side ? 1-distance : distance)
    }
    property int slot: -1
    readonly property int health: (d.lives?.[0]||0) + (d.lives?.[1]||0)
    property int priorHealth: 0
    onHealthChanged: {
        if(priorHealth>health && d.fighting){hit.restart();cue("game-melt")}
        priorHealth=health
    }
    ArcadeViewport {
        id: field
        gameId: "cloud"
        anchors.fill: parent
        home: root.tall ? Qt.point(.5,root.team ? .31 : .69) : Qt.point(root.team ? .69 : .31,.5)
        onMovementStarted: root.slot=-1
        onZoomChanged: root.slot=-1
    }
    ArcadeViewport.Surface {
        id: roads
        camera: field
        ArcadeLandscape { scene:"cloud"; match:root.game.id || "" }
        Repeater {
            model: 2
            Item {
                id: road
                required property int index
                anchors.fill: parent
                Repeater {
                    model: root.d.fighting ? 0 : 4
                    Button {
                        id: cell
                        required property int index
                        readonly property int number: road.index*4+index
                        readonly property int kind: root.line[number] ?? -1
                        readonly property point pos: root.deployment(road.index,index,root.team)
                        objectName: "cloudSlot_"+number
                        width:root.token; height:width; x:pos.x-width/2; y:pos.y-height/2
                        padding: 0
                        enabled: !root.d.ready?.[root.seat] && (kind>=0 || root.count<4)
                        Accessible.name: qsTr("Lane %1, slot %2").arg(road.index+1).arg(index+1)
                        background: Rectangle {
                            width:cell.width*.83; height:width; anchors.centerIn:parent
                            radius:width/2; color:cell.kind>=0 ? "#8c18374a" : "#c31c344b"
                            border.width:2
                            border.color:root.slot===cell.number ? "#ffde7a" : cell.hovered ? "white" : Info.color(root.team)
                            Rectangle {
                                anchors.fill:parent; anchors.margins:4; radius:width/2
                                color:"transparent"; border.color:"#84d9edff"
                            }
                        }
                        contentItem: Image {
                            source:cell.kind>=0 ? Info.art(root.icons[cell.kind]) : ""
                            fillMode:Image.PreserveAspectFit
                            Text {
                                anchors.centerIn:parent
                                visible:cell.kind<0; text:"+"; color:"#fff4c9"
                                font.pixelSize:Math.min(26,root.token*.58); font.bold:true
                            }
                        }
                        onClicked:root.slot=root.slot===number?-1:number
                    }
                }
                Repeater {
                    model: root.d.fighting ? 0 : 4
                    Rectangle {
                        required property int index
                        readonly property point pos:root.deployment(road.index,index,1-root.team)
                        width:root.token*.68; height:width
                        x:pos.x-width/2; y:pos.y-height/2
                        radius:width/2; color:"#cf211936"; border.color:Info.color(1-root.team); border.width:2
                        Text { anchors.centerIn:parent; text:"?"; color:parent.border.color; font.bold:true; font.pixelSize:parent.width*.55 }
                    }
                }
            }
        }
        Repeater {
            model: root.d.fighting ? root.game.capacity*4 : 0
            Item {
                id: soldier
                required property int index
                readonly property var u: root.d.units?.find(unit=>unit[5]===index) || []
                readonly property int hp: u[4]||0
                property int lastHp: 0
                visible: u.length>0
                onHpChanged: {
                    if(lastHp && hp<lastHp && hp>0) impact.restart()
                    lastHp=hp
                }
                // Give each player a file within their lane, leaving a gap between health bars.
                width: Math.min(root.token*.66,Math.min(roads.height,roads.width)*.61/root.game.capacity)
                height: width
                readonly property real offset: (Math.floor((u[0]||0)/2)-(root.game.capacity/2-1)/2)*width
                readonly property point pos: root.spot(u[1]||0,.07+.86*(u[3]||0)/1000,offset)
                x: Math.max(0,Math.min(roads.width-width,pos.x-width/2))
                y: Math.max(0,Math.min(roads.height-height,pos.y-height/2))
                Behavior on x { NumberAnimation { duration: Theme.reducedMotion ? 0 : 100 } }
                Behavior on y { NumberAnimation { duration: Theme.reducedMotion ? 0 : 100 } }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width*.84; height: width*.32; radius: height/2
                    y: parent.height*.73; color: "#770f2121"; border.color: Info.color((soldier.u[0]||0)%2); border.width: 1
                }
                Rectangle {
                    id: ring; anchors.fill: parent; radius: width/2; color: "#baffc66b"; border.color: "#fff5db"; opacity: 0
                    ParallelAnimation {
                        id: impact
                        NumberAnimation { target: ring; property:"opacity"; from: 1; to:0; duration:340 }
                        NumberAnimation { target: ring; property:"scale"; from: .7; to: Theme.reducedMotion ? 1 : 1.65; duration:340 }
                    }
                }
                Image { anchors.fill: parent; source: Info.art(root.icons[soldier.u[2]]||8); fillMode: Image.PreserveAspectFit; mirror: !!(soldier.u[0]%2) }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width:parent.width*.85; height:5; radius:2.5; color:"#302332"
                    Rectangle {
                        x:1; y:1
                        width:(parent.width-2)*soldier.hp/((soldier.u[2]===2 ? 13 : 8)+(root.d.wind===2 ? 2 : 0))
                        height:3; radius:1.5; color:Info.playerColor(soldier.u[0])
                    }
                }
                Text { text: soldier.u[0]===root.seat?"▼":""; color: "white"; anchors.bottom: parent.top; anchors.horizontalCenter: parent.horizontalCenter }
            }
        }
    }
    Repeater {
        model: 2
        Column {
            id: side
            required property int index
            x: index ? root.width-width-6 : 6
            width: Math.min(214,root.width*.36)
            y: root.tall && !index ? root.height-height-8 : 7
            spacing: 4
            Grid {
                columns: Math.min(4,root.game.capacity/2)
                layoutDirection: side.index ? Qt.RightToLeft : Qt.LeftToRight
                anchors.right: side.index ? parent.right : undefined
                spacing: 2
                Repeater {
                    model: root.game.capacity/2
                    ArcadeAvatar {
                        required property int index
                        pane: root.pane; seat: index*2+side.index
                        width: Math.min(43,(side.width-8)/Math.min(root.game.capacity/2,4),root.height*(root.game.capacity>8?.059:.074))
                        height: width
                        confirmed: !!root.d.ready?.[seat] && !root.d.fighting
                    }
                }
            }
            Rectangle {
                objectName: "cloudHealth_"+side.index
                width: parent.width; height: 14; radius: 7; color: "#dc10182b"; border.color: "#99ffffff"
                readonly property real fraction: Math.max(0,(root.d.lives?.[side.index]||0)/(20+3*root.game.capacity))
                Accessible.role: Accessible.ProgressBar
                Accessible.name: Math.round(fraction*100)+"%"
                Rectangle {
                    height: 10; y: 2; radius: 5; width: (parent.width-4)*parent.fraction
                    x: side.index ? parent.width-2-width : 2
                    color: Info.color(side.index)
                    Behavior on width { NumberAnimation { duration: Theme.reducedMotion ? 0 : 350 } }
                }
            }
        }
    }
    Rectangle {
        x: root.tall ? 8 : (parent.width-width)/2; y: 9
        color: "#dc151d34"; radius: 14; width: root.width*.21; height: 30
        Text { anchors.centerIn: parent; font.bold: true; color: "#ffeea4"; text: [root.tall?"⇦":"⇧",root.tall?"⇨":"⇩","❄","☀","☁"][root.d.wind]+"  "+root.d.wave }
    }
    Rectangle {
        visible: root.slot>=0 && !root.d.fighting
        readonly property point center:root.deployment(Math.floor(root.slot/4),root.slot%4,root.team)
        readonly property real cy:center.y*field.zoom-field.contentY
        x: Math.max(2,Math.min(root.width-width-2,center.x*field.zoom-field.contentX-width/2))
        y: Math.max(2,Math.min(root.height-height-2,cy+(cy>root.height/2 ? -height-root.token*.62*field.zoom : root.token*.62*field.zoom)))
        width: kinds.width+12; height: root.token+12; radius: 16
        z: 3
        color: "#f509213a"; border.color: "#ffe2a5"
        Row {
            id: kinds
            anchors.centerIn: parent
            Repeater {
                model: 4
                Button {
                    id: pick
                    required property int index
                    objectName: "cloudKind_"+index; width: root.token; height: width; padding: 1
                    Accessible.name: [qsTr("Sprout"),qsTr("Fox"),qsTr("Giant"),qsTr("Remove")][index]
                    enabled: index===3 ? root.line[root.slot]>=0 : root.line[root.slot]!==index
                    background: Rectangle { color: pick.hovered ? "#546177":"transparent"; radius: 10 }
                    contentItem: Image {
                        source: pick.index===3 ? "" : Info.art(root.icons[pick.index]); fillMode: Image.PreserveAspectFit
                        Text { anchors.centerIn: parent; text: pick.index===3 ? "×":""; color: "white"; font.pixelSize: 26 }
                    }
                    onClicked: {
                        root.play({op:"place",lane:Math.floor(root.slot/4),slot:root.slot%4,kind:index===3?-1:index})
                        root.cue(["piece-water","piece-fire","piece-ice","game-move"][index]); root.slot=-1
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 7
        x: root.tall ? root.width-width-8 : (root.width-width)/2
        visible: !root.d.fighting; color: "#dc182033"; radius: 15; width: 120; height: 30
        Row {
            anchors.centerIn: parent; spacing: 8
            Repeater {
                model: 4
                Rectangle { required property int index; width: 13; height: 13; radius: 7; color: index<root.count?"#ffdb72":"#43557a"; border.color: "#e5e9f8" }
            }
        }
    }
    Rectangle {
        anchors.fill: parent; color: "transparent"; border.width: 7; border.color: "#ff8669"; opacity: 0
        NumberAnimation on opacity { id: hit; from: 1; to: 0; duration: 540; running: false }
    }
}
