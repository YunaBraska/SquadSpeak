pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property var ports: d.ports || []
    readonly property alias camera: ocean
    property int selected: seat*2
    readonly property var origin: ports[selected]
    readonly property real size: Math.max(29,Math.min(width*.157,height*.159,90))
    readonly property bool tall: height>width
    function px(i) { const p=ports[i] || [0,0]; return size*.6+(width-size*1.2)*(tall?p[1]/580:p[0]/1000) }
    function py(i) { const p=ports[i] || [0,0]; return size*.6+(height-size*1.2)*(tall?p[0]/1000:p[1]/580) }
    function route(from,to) {
        const p=ports[from]
        if (p && p[2]===seat && p[5].includes(to) && (p[4].length<3 || p[4].includes(to))) {
            play({op:"route",from:from,to:to}); cue("game-move")
        } else if (ports[to][2]===seat) selected=to
    }
    onPortsChanged: {
        if (selected>=0 && ports[selected]?.[2]!==seat) selected=ports.findIndex(p=>p[2]===seat)
        routes.requestPaint()
    }
    onSelectedChanged: routes.requestPaint()
    ArcadeViewport {
        id: ocean
        gameId: "islands"
        anchors.fill: parent
        home: root.origin ? Qt.point(root.px(root.selected)/Math.max(1,width),root.py(root.selected)/Math.max(1,height)) : Qt.point(.5,.5)
        Accessible.description: qsTr("Tap + for a route or drag between islands.") + " " +
                                qsTranslate("GameHelp","Hold every island and defeat the last fleet")
    }
    ArcadeViewport.Surface {
        id: sea
        camera: ocean
        ArcadeLandscape { scene: "islands"; match: root.game.id || "" }
        Canvas {
            id: routes
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"); c.reset()
                for(let i=0;i<root.ports.length;i++) {
                    const p=root.ports[i], active=i===root.selected
                    for(const j of (active?p[5]:p[4])) {
                        const x=root.px(i),y=root.py(i),dx=root.px(j)-x,dy=root.py(j)-y, c1=p[4].includes(j)
                        c.strokeStyle=active?"#ffdc62":Info.playerColor(p[2]); c.lineWidth=c1?3.5:2.4
                        c.setLineDash(c1 ? [] : [3,5])
                        c.beginPath();c.moveTo(x,y);c.lineTo(x+dx,y+dy);c.stroke()
                        c.setLineDash([])
                        if(!c1) continue
                        c.save();c.translate(x+dx*.53,y+dy*.53);c.rotate(Math.atan2(dy,dx))
                        c.beginPath();c.moveTo(-5,-6);c.lineTo(3,0);c.lineTo(-5,6);c.stroke();c.restore()
                    }
                }
                for(const boat of (root.d.ships||[])){
                    const t=boat[3]/100,u=boat[0],v=boat[1]
                    const x=root.px(u)*(1-t)+root.px(v)*t, y=root.py(u)*(1-t)+root.py(v)*t
                    c.save(); c.translate(x,y)
                    c.rotate(Math.atan2(root.py(v)-root.py(u),root.px(v)-root.px(u)))
                    c.lineWidth=1.5; c.strokeStyle="#69d3ffff"
                    c.beginPath(); c.moveTo(-14,-6); c.lineTo(-2,0); c.lineTo(-14,6); c.stroke()
                    c.fillStyle=Info.playerColor(boat[2]); c.strokeStyle="#112944"
                    c.beginPath(); c.moveTo(9,0); c.lineTo(-6,-5); c.lineTo(-4,0); c.lineTo(-6,5)
                    c.closePath(); c.fill(); c.stroke()
                    c.fillStyle="#fff"; c.fillRect(-2,-1,4,2); c.restore()
                }
            }
        }
        Repeater {
            model: root.ports.length
            Item {
                id: port; objectName: "port_"+index
                required property int index
                readonly property var row: root.ports[index] || []
                readonly property int owner: row[2] ?? -1
                readonly property bool target: !!root.origin?.[5].includes(index)
                readonly property bool connected: !!root.origin?.[4].includes(index)
                width: root.size; height: width; x: root.px(index)-width/2; y: root.py(index)-height/2
                Rectangle {
                    anchors.fill: parent; anchors.margins: -3; radius: width/2
                    id: selectionRing
                    visible: root.selected===port.index
                    border.width: 3; border.color: "#ffea7e"; color: "#64ffa427"
                    SequentialAnimation on scale {
                        running: selectionRing.visible && !Theme.reducedMotion; loops: Animation.Infinite
                        NumberAnimation { to: 1.16; duration: 620 }
                        NumberAnimation { to: 1; duration: 620 }
                    }
                }
                onOwnerChanged: if (owner>=0 && root.d.started) { if (!Theme.reducedMotion) burst.restart(); root.cue(owner===root.seat?"piece-core":"game-extinguish") }
                Rectangle {
                    anchors.fill: parent; radius: width/2; color: "#48104258"
                    border.color: root.selected===port.index ? "#fff191" : port.owner>=0 ? Info.playerColor(port.owner) : port.target ? "#ffdc62" : "transparent"
                    border.width: root.selected===port.index ? 3 : 1.8
                    SequentialAnimation on scale {
                        id: burst; running: false
                        NumberAnimation { to: 1.6; duration: 160 }
                        NumberAnimation { to: 1; duration: 530; easing.type: Easing.OutBack }
                    }
                }
                Canvas {
                    anchors.centerIn:parent
                    width:160; height:160; scale:(port.width-2)/160
                    onPaint: {
                        const c=getContext("2d"); c.reset(); c.scale(width/80,height/80)
                        let seed = (port.row[0] || 1) * 317 + (port.row[1] || 0)
                        const radii=[]
                        for(let i=0;i<18;i++) {
                            seed = (seed*16807)%2147483647
                            radii.push(25+seed%14)
                        }
                        function coast(scale,dy,color) {
                            c.fillStyle=color; c.beginPath()
                            for(let i=0;i<radii.length;i++) {
                                const angle=Math.PI*i/9, r=radii[i]*scale
                                c.lineTo(40+Math.cos(angle)*r,40+dy+Math.sin(angle)*r*.9)
                            }
                            c.closePath(); c.fill()
                        }
                        c.translate(0,17); c.scale(1,.70)
                        coast(1.12,12,"#99e7ff"); coast(1.08,9,"#137d91"); coast(1,7,"#75493b")
                        coast(1,1,"#fbd08d"); coast(.86,-2,"#427341"); coast(.72,-4,"#9bc746")
                        for(let k=0;k<5;k++) {
                            const x=22+k*9, y=18+(radii[k]-22)*.66
                            c.fillStyle="#17484a"; c.beginPath(); c.arc(x,y,7,0,Math.PI*2); c.fill()
                            c.fillStyle="#479767"; c.beginPath(); c.arc(x-1,y-2,5,0,Math.PI*2); c.fill()
                        }
                    }
                }
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter; y: -parent.height*.17
                    width: parent.width*.82; height: width; source: Info.art(port.owner<0 ? 6 : port.owner===root.seat ? 4 : 5)
                    fillMode: Image.PreserveAspectFit
                }
                Loader {
                    active: port.owner>=0 && root.ports.findIndex(p=>p[2]===port.owner)===port.index
                    x: -width*.24; y: -height*.18; width: Math.max(20,root.size*.56); height: width
                    sourceComponent: ArcadeAvatar { pane: root.pane; seat: port.owner }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                    width: Math.max(21,port.width*.49); height: Math.max(17,port.height*.36); radius:height/2
                    color:"#f0101c38"; border.color: port.owner>=0 ? Info.playerColor(port.owner) : "#b69e73"
                    Text {
                        anchors.centerIn:parent; text:port.row[3] || 0; color:"#fff7d9"
                        font.bold:true; font.pixelSize:Math.min(18,parent.height*.79)
                    }
                }
                Rectangle {
                    visible: port.target
                    anchors.right: parent.right; anchors.top:parent.top
                    width:Math.max(17,port.width*.34); height:width; radius:width/2
                    color:port.connected ? "#ff946c" : "#ffda65"; border.color:"#ffefb9"
                    Text {
                        anchors.centerIn:parent; text:port.connected?"×":"+"; color:"#231834"
                        font.bold:true; font.pixelSize:Math.min(20,parent.height*.9)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: port.owner===root.seat
                    property int start: -1
                    onPressed: start=root.selected
                    onReleased: mouse=>{
                        const pos=mapToItem(sea,mouse.x,mouse.y)
                        const goal=root.ports.findIndex((p,i)=>Math.hypot(pos.x-root.px(i),pos.y-root.py(i))<root.size*.62)
                        if(goal<0) return
                        if(goal!==port.index && port.owner===root.seat) {root.selected=port.index; root.route(port.index,goal)}
                        else if(goal===start) root.selected=-1
                        else root.route(start,goal)
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.centerIn: parent; color: "#ed231936"; radius: 15; width: Math.min(280,root.width); height: 64
        visible: !!root.d.started && !root.ports.some(p=>p[2]===root.seat) && !(root.d.ships||[]).some(s=>s[2]===root.seat)
        Text { anchors.centerIn: parent; text: qsTranslate("GamePane","Defeat"); font.bold: true; font.pixelSize: 22; color: "#ff9990" }
    }
}
