pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    property real angle: 0
    property int watch: -1
    property var pressed: ({})
    property bool dirty: false
    property int refreshMove: 0
    property real strafe: 0
    property real forward: 0
    property int previousHits: 0
    property int previousLives: 0
    property int previousCharge: 8
    property int previousShield: 0
    property var visiblePilots: []
    property real cameraX: 0
    property real cameraY: 0
    onCameraXChanged: field.requestPaint()
    onCameraYChanged: field.requestPaint()
    Behavior on cameraX { enabled: root.visible && !Theme.reducedMotion && Math.abs(root.cameraX-(root.eye[0]||0))<.6; NumberAnimation { duration: 96 } }
    Behavior on cameraY { enabled: root.visible && !Theme.reducedMotion && Math.abs(root.cameraY-(root.eye[1]||0))<.6; NumberAnimation { duration: 96 } }
    onEyeChanged: { cameraX=eye[0]||0; cameraY=eye[1]||0 }
    readonly property var pilots: d.pilots||[]
    readonly property var me: pilots[seat]||[]
    readonly property bool alive: me[4]>0
    readonly property int viewer: alive || watch<0?seat:watch
    readonly property var eye: pilots[viewer]||[]
    readonly property var tint: [["#092342","#053742","#39f4d0"],["#37234d","#251133","#fa71eb"],["#266390","#173b60","#ffbc78"],["#311f29","#100e21","#ff8067"]][d.theme]||[]
    function ally(i) {return game.sides?.[i]===game.sides?.[seat]}
    function spectate() {
        for(let i=1;i<=pilots.length;++i){
            const next=(viewer+i)%pilots.length
            if (ally(next)&&pilots[next][4]>0){watch=next;return}
        }
        watch=-1
    }
    function rotate(dx) {
        if(!alive)return
        angle=(angle+dx+Math.PI*4)%(2*Math.PI)
        dirty=true
        field.requestPaint()
    }
    function pulse() {
        if(!alive || me[6] || !me[5])return
        play({op:"pulse",angle:angle});cue("piece-ice");flash.restart()
    }
    function key(k,down){
        pressed[k]=down?1:0;dirty=true
    }
    Keys.onPressed: event=>{
        if(event.isAutoRepeat)return
        if(event.key===Qt.Key_Escape) { focus=false; event.accepted=true; return }
        if(event.key===Qt.Key_Space) pulse()
        else if(event.key===Qt.Key_E && !alive)spectate()
        else key(event.key,true)
        event.accepted=true
    }
    Keys.onReleased: event=>{ if(!event.isAutoRepeat)key(event.key,false) }
    onActiveFocusChanged: if(!activeFocus){pressed={};dirty=true}
    Timer {
        interval:100;repeat:true;running:root.visible&&root.alive
        onTriggered: {
            const k=root.pressed
            if(k[Qt.Key_Left]||k[Qt.Key_Right])root.rotate(k[Qt.Key_Left]?-.115:.115)
            const x=root.strafe+(k[Qt.Key_D]||0)-(k[Qt.Key_A]||0)
            const y=root.forward+(k[Qt.Key_W]||k[Qt.Key_Up]||0)-(k[Qt.Key_S]||k[Qt.Key_Down]||0)
            // The host expires movement after four ticks. Renew a held direction
            // every third tick, sending changes and releases immediately.
            if (root.dirty || ((x || y) && --root.refreshMove <= 0)) {
                root.play({op:"walk",angle:root.angle,x:Math.max(-1,Math.min(1,x)),y:Math.max(-1,Math.min(1,y))})
                root.refreshMove=3; root.dirty=false
            }
        }
    }
    Component.onCompleted: angle=me[2]||0
    onDChanged: {
        const p=d.pilots?.[seat]
        if(!p)return
        if(!p[4] && (watch<0||!d.pilots[watch]?.[4]))spectate()
        if(previousShield>p[3] || previousLives>p[4]) hurt.restart()
        if(p[10]>previousHits) confirmHit.restart()
        previousShield=p[3]
        if(previousLives && p[4]<previousLives) {cue("game-trap");angle=p[2]}
        else if(p[10]>previousHits)cue("game-melt")
        else if(p[5]>previousCharge)cue("piece-core")
        previousHits=p[10];previousLives=p[4];previousCharge=p[5]
        if(visible)field.requestPaint()
    }
    Canvas {
        id: field; objectName: "neonField"
        anchors.fill: parent
        onPaint: {
            const c=getContext("2d");c.reset()
            const p=[root.cameraX,root.cameraY,root.eye[2]],map=root.d.map||[], n=map.length
            if(!root.eye.length||!n||width<1||height<1 || p[0]<=0 || p[1]<=0)return
            const a=root.alive?root.angle:p[2],cos=Math.cos(a),sin=Math.sin(a)
            const horizon=height*.51,focal=Math.min(width*.88,Math.max(height*.65,width*.62))
            const grad=c.createLinearGradient(0,0,0,height)
            grad.addColorStop(0,root.tint[0]);grad.addColorStop(.48,root.tint[2]);grad.addColorStop(.51,"#14102c");grad.addColorStop(1,root.tint[1])
            c.fillStyle=grad;c.fillRect(0,0,width,height)
            const sunX=width*(.5+.29*Math.sin(a)), sunY=height*.31, r=Math.min(width,height)*.13
            c.fillStyle="#fff4cf"
            for(let y=-r;y<=r;y+=4) {
                const b=Math.sqrt(Math.max(0,r*r-y*y))
                c.fillRect(sunX-b,sunY+y,2*b,y>0?2:3.5)
            }
            c.fillStyle="#e0f9ff"
            for(let k=0;k<62;++k)c.fillRect(((k*137+Math.round(a*14)+width)%width),((k*89)%(height*.31)),1.6,1.6)
            for(let k=0;k<38;++k) {
                const left=((k*width/36-a*width/Math.PI/2+width*2)%width)-2
                const h=height*(.075+.13*((k*41)%17)/17)
                c.fillStyle=k%2?"#252542":"#191b36";c.fillRect(left,horizon-h,width*.033,h)
                c.fillStyle=root.tint[2]
                for(let row=0;row<5;row++) if((k+row)%3)c.fillRect(left+3,horizon-h+4+row*6,width*.013,2)
            }
            c.strokeStyle=root.tint[2]; c.fillStyle=root.tint[2]; c.globalAlpha=.27; c.lineWidth=1
            for(let i=0;i<14;++i){c.beginPath();c.moveTo(width*.5,horizon);c.lineTo(width*(i/6-0.6),height);c.stroke()}
            for(let i=1;i<13;++i)c.fillRect(0,horizon+horizon/(i+((p[0]+p[1])%1)),width,1)
            const step=Math.max(2,Math.ceil(width/370)),depth=[]
            for(let x=0;x<width;x+=step) {
                const f=(x-width*.5)/focal,dx=cos-f*sin,dy=sin+f*cos
                let ix=Math.floor(p[0]),iy=Math.floor(p[1])
                const sx=dx<0?-1:1,sy=dy<0?-1:1
                const tx=1/Math.max(.00001,Math.abs(dx)),ty=1/Math.max(.00001,Math.abs(dy))
                let rx=(sx>0?ix+1-p[0]:p[0]-ix)*tx,ry=(sy>0?iy+1-p[1]:p[1]-iy)*ty
                let dist=40, side=false, wall
                for(let j=0;j<90;++j) {
                    side=rx>ry
                    if(side){iy+=sy;dist=ry;ry+=ty}else{ix+=sx;dist=rx;rx+=tx}
                    wall=map[iy]?.[ix]
                    if(wall!==".")break
                }
                depth.push(dist)
                const h=Math.min(height*4,focal/Math.max(.1,dist)),top=horizon-h/2,edge=Math.max(1,h*.018)
                c.globalAlpha=1;c.fillStyle=side?"#142038":"#263057";c.fillRect(x,top,step+1,h)
                c.fillStyle=wall==="3"?"#fe81be":wall==="2"?"#81aeff":root.tint[2]
                c.globalAlpha=Math.max(.12,.95-dist*.057);c.fillRect(x,top,step,edge);c.fillRect(x,top+h-edge,step,edge)
                const tex=side?p[0]+dist*dx:p[1]+dist*dy
                const offset=tex%1
                if(offset<.024)c.fillRect(x,top,step,h)
                c.fillRect(x,top+h*.065,step,edge*.65)
                c.fillRect(x,top+h*.865,step,edge*.65)
                if(h>26 && offset>.24 && offset<.78) {
                    const d=Math.abs(((offset-.24)*2/.54)%1-.5)
                    c.fillRect(x,top+h*(.37+d*.23),step,h*.05)
                    c.fillRect(x,top+h*(.61-d*.23),step,h*.05)
                }
                c.globalAlpha=.22;c.fillRect(x,top+h*.18,step,h*.09)
                if(offset>.07 && offset<.7 && (offset*10)%1<.67)c.fillRect(x,top+h*.72,step,h*.055)
                c.globalAlpha=.09;c.fillRect(x,top+h,step,h*.3)
            }
            c.globalAlpha=1
            const sprites=[], badges=[]
            function project(v,i) {
                const dx=v[0]-p[0],dy=v[1]-p[1],z=dx*cos+dy*sin
                if(z<.15)return
                const x=width/2+(dy*cos-dx*sin)*focal/z
                if(x<0||x>=width||z>depth[Math.floor(x/step)])return
                sprites.push({x:x,z:z,idx:i,v:v})
            }
            root.pilots.forEach((v,i)=>{if(i!==root.viewer&&v[4]&&v[0]>=0)project(v,i)})
            for(const gem of root.d.gems||[])project(gem,-1)
            sprites.sort((b,a)=>a.z-b.z)
            for(const t of sprites){
                const s=Math.min(height*.48,focal/t.z*.69)
                c.save();c.translate(t.x,horizon);c.textAlign="center"
                if(t.idx<0){
                    c.fillStyle=["#63f2ff","#88ff94","#ffba69"][t.v[2]]
                    c.globalAlpha=.27;c.beginPath();c.arc(0,s*.32,Math.max(8,s*.37),0,Math.PI*2);c.fill();c.globalAlpha=1
                    c.font="bold "+Math.max(14,s*.48)+"px sans-serif";c.fillText(["◆","+","⚡"][t.v[2]],0,s*.47)
                }else {
                    const color=Info.color(root.game.sides[t.idx])
                    c.fillStyle=t.v[9]?"white":color
                    c.beginPath();c.arc(0,0,s*.34,0,Math.PI*2);c.fill()
                    const turn=t.v[2]-a
                    c.fillStyle="#10172c";c.fillRect(-s*.27,-s*.10,s*.54,s*.2)
                    c.fillStyle=Math.cos(turn)<0?"#ffffff":"#73859a";c.fillRect(-s*.13+Math.sin(turn)*s*.13,-s*.06,s*.26,s*.12)
                    c.fillStyle=color;c.fillRect(-s*.3,-s*.46,s*.6*t.v[3]/3,4)
                    c.fillStyle=Info.playerColor(t.idx);c.font="bold 13px sans-serif";c.fillText(root.game.players[t.idx].name,0,-s*.46-5)
                    badges[t.idx]=[Math.round(t.x),Math.round(horizon-s*.46-21)]
                }
                c.restore()
            }
            root.visiblePilots=badges
            const m=Math.min(118,width*.31,height*.32),scale=m/n
            c.fillStyle="#ce061126";c.fillRect(8,8,m,m)
            c.fillStyle="#796699"
            for(let y=0;y<n;y++) for(let x=0;x<n;x++) if(map[y][x]!==".")c.fillRect(8+x*scale,8+y*scale,scale,scale)
            for(let i=0;i<(root.d.radar||[]).length;++i) {
                const mark=root.d.radar[i]
                if(!mark.length)continue
                c.globalAlpha=mark[3]?1:Math.max(.22,1-mark[2]/50)
                c.fillStyle=Info.color(root.game.sides[i]);c.font="bold 14px sans-serif"
                c.fillText(mark[3]?"×":i===root.viewer?"▲":"●",8+mark[0]*scale-5,8+mark[1]*scale+4)
            }
            c.globalAlpha=1
            c.strokeStyle="white";c.lineWidth=2;c.beginPath();c.arc(width/2,horizon,7,0,Math.PI*2);c.stroke()
        }
        MouseArea {
            anchors.fill: parent; hoverEnabled: true
            cursorShape: root.alive && root.activeFocus ? Qt.BlankCursor : Qt.ArrowCursor
            property real last: -1
            property real dragged: 0
            onExited: last=-1
            onPressed: mouse=>{root.forceActiveFocus();last=mouse.x;dragged=0}
            onPositionChanged: mouse=>{
                if(last>=0 && root.activeFocus){root.rotate((mouse.x-last)*.0053);dragged+=Math.abs(mouse.x-last)}
                last=mouse.x
            }
            onReleased: if(dragged<7)root.pulse()
        }
    }
    Repeater {
        model: root.game.capacity||0
        ArcadeAvatar {
            required property int index
            readonly property var badge: root.visiblePilots[index]
            pane: root.pane; seat: index
            visible: !!badge && badge[1]>height && (root.pilots[index]?.[0]??-1)>=0
            x: (badge?.[0]||0)-width/2; y: (badge?.[1]||0)-height
            width: 25; height: width
        }
    }
    Rectangle {
        anchors.fill: parent; color:"transparent"; border.width: root.me[9]?10:0; border.color:"#fa587b"
        Rectangle { anchors.fill: parent; color:"#78e7ffff"; opacity:0; NumberAnimation on opacity { id:flash;running:false;from:.34;to:0;duration:365 } }
    }
    Rectangle {
        anchors.fill: parent; color: "#50d61642"; border.width: 9; border.color: "#ff8089"; opacity: 0
        NumberAnimation on opacity { id: hurt; running: false; from: .8; to: 0; duration: 745 }
    }
    Text {
        anchors.centerIn: parent; anchors.verticalCenterOffset: -27; color: "#baffbc"; text: "✧ +1"; font.pixelSize: 24; font.bold: true; opacity: 0
        NumberAnimation on opacity { id: confirmHit; running: false; from: 1; to: 0; duration: 820 }
    }
    Rectangle {
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
        radius: 11; color: "#dc0f1026"; border.color: root.tint[2]||"white"
        width: Math.min(196,root.width*.57); height: 96
        Column {
            anchors.fill: parent; anchors.margins: 8; spacing: 5
            Row {
                width: parent.width; spacing: 7
                ArcadeAvatar { pane: root.pane; seat: root.viewer; width: 30; height: width }
                Text { text: Info.clock(root.d.seconds||0); color: "white"; font.bold: true; y: 6; font.pixelSize: 14 }
                Text { text: "♥".repeat(Math.max(0,root.eye[4]||0)); color: "#ff7d98"; y: 5; font.pixelSize: 15 }
            }
            Repeater {
                model: 2
                Row {
                    id: meter
                    required property int index
                    width: parent.width; spacing: 3
                    readonly property int cells: index ? 8 : 3
                    readonly property int count: root.eye[index?5:3]||0
                    Text { text: meter.index?"ϟ":"◆"; color: meter.index ? "#ffda79":"#61ecff"; font.pixelSize: 16; width: 15 }
                    Repeater {
                        model: meter.cells
                        Rectangle {
                            required property int index
                            width: Math.max(2,(meter.width-39)/meter.cells-3); height: 13; y: 3; radius: 2
                            color: index>=meter.count ? "#504264" : meter.index ? "#ffda79" : "#61ecff"
                        }
                    }
                    Text { text: meter.count; color: "white"; font.bold: true; font.pixelSize: 15 }
                }
            }
        }
    }
    Row {
        x: 8; y: Math.min(118,root.width*.31,root.height*.32)+12; spacing: 2
        Repeater {
            model: root.game.capacity||0
            ArcadeAvatar {
                required property int index
                visible: root.ally(index) && index!==root.viewer
                pane: root.pane; seat: index; width: Math.min(29,root.width*.09); height: width
                opacity: root.pilots[index]?.[4] ? 1 : .45
            }
        }
    }
    Rectangle {
        visible: root.alive; anchors.left: parent.left;anchors.bottom:parent.bottom;anchors.margins:10
        width: Math.min(96,root.width*.25);height:width;radius:width/2;color:"#80162747";border.color:"#d2dffc"
        Text {anchors.centerIn:parent;color:"white";text:"▲\n◀    ▶\n▼";horizontalAlignment:Text.AlignHCenter}
        MouseArea {
            anchors.fill:parent
            function steer(x,y){root.strafe=x*2/width-1;root.forward=1-y*2/height;root.dirty=true}
            onPressed: mouse=>steer(mouse.x,mouse.y)
            onPositionChanged: mouse=>{if(pressed)steer(mouse.x,mouse.y)}
            onReleased: {root.strafe=0;root.forward=0;root.dirty=true}
            onCanceled: {root.strafe=0;root.forward=0;root.dirty=true}
        }
    }
    Row {
        anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:10;spacing:5
        ActionButton { visible:root.alive;text:root.me[7]?Math.ceil(root.me[7]/10)+" s":"♥ +";enabled:root.me[7]===0;onClicked:{root.play({op:"repair"});root.forceActiveFocus()} }
        ActionButton { visible:root.alive;primary:true;text:"◎";enabled:root.me[6]===0&&root.me[5]>0;onClicked:{root.pulse();root.forceActiveFocus()} }
        ActionButton { visible:!root.alive;text:"▶ "+(root.game.players?.[root.viewer]?.name||"");onClicked:root.spectate() }
    }
}
