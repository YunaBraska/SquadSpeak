pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    property var old: []
    property var current: []
    property real fraction: 1
    property real heading: 0
    property bool steering: false
    property int previousScore: -1
    property string delta: ""
    property real feedbackPhase: 1
    NumberAnimation { id: feedback; target: root; property: "feedbackPhase"; from: 0; to: 1; duration: 930 }
    readonly property var me: d.snakes?.[seat]||[]
    readonly property bool tall: height>width*1.35
    function aim(x,y) {
        const pos=me[0]?.[0]||0
        heading=Math.atan2(y-Math.floor(pos/1000),x-pos%1000)
        steering=true
    }
    Keys.onPressed: event=>{
        const i=[Qt.Key_Right,Qt.Key_Down,Qt.Key_Left,Qt.Key_Up,Qt.Key_D,Qt.Key_S,Qt.Key_A,Qt.Key_W].indexOf(event.key)
        if (i>=0 && !event.isAutoRepeat) {heading=(i%4-(tall?1:0))*Math.PI/2;steering=true;event.accepted=true}
    }
    Timer { interval: 100; repeat: true; running: root.visible && root.steering; onTriggered: {root.play({op:"steer",angle:root.heading});root.steering=false} }
    onDChanged: {
        if(!d.snakes) return
        old=current;current=d.snakes
        const score=game.players?.[seat]?.score || 0
        if(visible && old[seat] && current[seat]){
            if(old[seat][3]<current[seat][3]) {
                delta="✹ −"+Math.max(0,old[seat][1]-current[seat][1])
                feedback.restart(); cue("game-trap")
            } else if(previousScore>=0 && score>previousScore) {
                delta="+"+(score-previousScore)+" ★"
                feedback.restart(); cue("piece-core")
            }
        }
        previousScore=score
        if(visible) glide.restart()
    }
    NumberAnimation { id: glide; target: root; property:"fraction";from:0;to:1;duration:100 }
    onFractionChanged: field.requestPaint()
    ArcadeLandscape { scene: "forest"; match: root.game.id||"" }
    Rectangle { anchors.fill: parent; color: "#93082026" }
    Canvas {
        id: field
        width: Math.min(root.tall?root.height-36:root.width,(root.tall?root.width:root.height-36)*900/510)
        height: width*510/900; rotation: root.tall?90:0
        anchors.centerIn: parent; anchors.verticalCenterOffset: -16
        onPaint: {
            const c=getContext("2d");c.reset();c.scale(width/900,height/510)
            c.fillStyle="#37162536";c.fillRect(0,0,900,510)
            c.fillStyle="#267df1de"
            for(let x=0;x<900;x+=30)for(let y=0;y<510;y+=30)c.fillRect(x,y,3,3)
            function circle(x,y,r,color) { c.fillStyle=color;c.beginPath();c.arc(x,y,r,0,Math.PI*2);c.fill() }
            if(root.d.gold?.length)circle(root.d.gold[0],root.d.gold[1],95,"#4cb89720")
            c.font="bold 17px sans-serif";c.textAlign="center"
            for(const f of (root.d.fruit||[])) {
                const tint=Info.color([1,3,2,0,4][f[2]])
                c.globalAlpha=.16;circle(f[0],f[1],23,tint);circle(f[0],f[1],17,tint);c.globalAlpha=1
                circle(f[0],f[1],12,tint); circle(f[0]-4,f[1]-5,3,"white")
                c.fillStyle="#132639";c.fillText(["●","2","5","◈","∪"][f[2]],f[0],f[1]+6)
            }
            const list=root.current
            for(let i=0;i<list.length;i++){
                const s=list[i], body=s[0], prev=root.old[i]?.[0]||body
                if(s[6]>0)c.globalAlpha=.6
                let x,y
                for(let j=body.length-1;j>=0;--j) {
                    const v=body[j], last=prev[j]??v
                    x=v%1000;y=Math.floor(v/1000)
                    const dx=last%1000-x,dy=Math.floor(last/1000)-y
                    if(Math.abs(dx)<100&&Math.abs(dy)<100){x+=dx*(1-root.fraction);y+=dy*(1-root.fraction)}
                    if(!j || i===root.seat)circle(x,y,j?10:15,i===root.seat?"#fcfffc":"#051c2e")
                    circle(x,y,j?9:13,Info.playerColor(i));circle(x-3,y-3,3,"#90ffffff")
                }
                if(s[4]||s[5]){c.strokeStyle=s[4]?"#62ddff":s[5]?"#c998ed":"#ffba60";c.lineWidth=3;c.beginPath();c.arc(x,y,19,0,Math.PI*2);c.stroke()}
                c.globalAlpha=1
            }
        }
        Repeater {
            model: root.current.length
            ArcadeAvatar {
                id: head
                required property int index
                pane: root.pane; seat: index
                readonly property int pos: root.current[index]?.[0]?.[0] || 0
                readonly property int prev: root.old[index]?.[0]?.[0] ?? pos
                function blend(a,b) { return Math.abs(a-b)<100 ? a+(b-a)*root.fraction : b }
                width: Math.max(21,Math.min(39,field.width*.047)); height: width
                x: blend(prev%1000,pos%1000)*field.width/900-width/2
                y: blend(Math.floor(prev/1000),Math.floor(pos/1000))*field.height/510-height/2
                rotation: -field.rotation
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: head.index===root.seat && root.feedbackPhase<1
                    text: root.delta; font.bold: true; font.pixelSize: 16
                    style: Text.Outline; styleColor: "#160c25"
                    color: text.startsWith("+")?"#ffe275":"#ff8b89"
                    opacity: Math.min(1,(1-root.feedbackPhase)*2)
                    y: parent.height+4+(Theme.reducedMotion ? 0 : 19*root.feedbackPhase)
                }
                Rectangle {
                    visible: head.index===root.seat
                    anchors.fill: parent; anchors.margins: -3; border.width: 2; border.color: "#ffe279"
                    color: "transparent"; radius: width/2
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.top; anchors.bottomMargin: 4
                    radius: 7; width: Math.min(110,label.implicitWidth+10); height: 17
                    color: "#d60c1127"
                    Text { id: label; objectName: "snakeName_"+head.index; anchors.centerIn: parent; width: parent.width-6; text: (head.index===root.seat ? "▼ " : "")+head.name
                        textFormat: Text.PlainText; elide: Text.ElideRight; font.bold: true; font.pixelSize: 11; color: Info.playerColor(head.index) }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            onPressed: mouse=>{root.forceActiveFocus();root.aim(mouse.x*900/width,mouse.y*510/height)}
            onPositionChanged: mouse=>{if(pressed)root.aim(mouse.x*900/width,mouse.y*510/height)}
        }
    }
    RowLayout {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 8; width: parent.width-16; anchors.horizontalCenter: parent.horizontalCenter
        Text { text: "◷ "+Info.clock(root.d.seconds||0); color:"white";font.bold:true }
        Text { text: "★ "+(root.game.players?.[root.seat]?.score||0); color:"#ffe279";font.bold:true }
        Text { text:"↔ "+(root.me[1]||0)+"    × "+(root.me[3]||0); color:Info.playerColor(root.seat); Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter }
    }
}
