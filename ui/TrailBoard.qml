pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property int arenaW:d.w||900
    readonly property int arenaH:d.h||510
    property var old: []
    property var current: []
    property double stepStart:0
    readonly property real fraction:scenery.fraction(stepStart,100)
    property real heading: 0
    property bool steering: false
    property int previousScore: -1
    property int previousHolder: -1
    property string delta: ""
    property real feedbackPhase: 1
    NumberAnimation { id: feedback; target: root; property: "feedbackPhase"; from: 0; to: 1; duration: 930 }
    readonly property string mode: game.mode || "classic"
    readonly property var ability: d.abilities?.[seat] || [0,-1,0]
    readonly property var me: d.snakes?.[seat]||[]
    readonly property var stats: d.stats?.[seat] || []
    readonly property bool tall: height>width*1.35
    function aim(x,y) {
        const pos=me[0]||0
        heading=Math.atan2(y-Math.floor(pos/root.arenaW),x-pos%root.arenaW)
        steering=true
    }
    Keys.onPressed: event=>{
        const i=[Qt.Key_Right,Qt.Key_Down,Qt.Key_Left,Qt.Key_Up,Qt.Key_D,Qt.Key_S,Qt.Key_A,Qt.Key_W].indexOf(event.key)
        if (i>=0 && !event.isAutoRepeat) {heading=(i%4-(tall?1:0))*Math.PI/2;steering=true;event.accepted=true}
    }
    Timer { interval: 100; repeat: true; running: root.visible && root.steering; onTriggered: {root.play({op:"steer",angle:root.heading});root.steering=false} }
    // Expand once on receipt. Paint only interpolates the last two complete frames.
    function unpack(row,index) {
        const stats=d.stats[index], first=row[0], path=row[1], points=[first]
        const bias=48+14*Math.ceil((stats[0]+1)/150)
        const w=d.w,h=d.h
        let x=first%w, y=Math.floor(first/w)
        for(let i=0;i<path.length;i+=2) {
            x=(x+path.charCodeAt(i)-bias+w)%w
            y=(y+path.charCodeAt(i+1)-bias+h)%h
            points.push(x+w*y)
        }
        return [points,...stats]
    }
    readonly property bool effectRunning: feedback.running || fractureMark.running || fraction<1
    onDChanged: {
        if(!d.snakes) return
        old=current;current=d.snakes.map(unpack)
        const next=mode==="baton" ? (d.token?.[2]??-1) : -1
        if(visible && previousHolder>=0 && next>=0 && previousHolder!==next) {
            const a=heads.itemAt(previousHolder),b=heads.itemAt(next)
            if(a && b) {
                baton.from=Qt.point(a.x+a.width/2,a.y+a.height/2)
                baton.to=Qt.point(b.x+b.width/2,b.y+b.height/2)
                // Never fly across the arena when the neighbours meet at a wrap.
                if(Math.abs(a.x-b.x)<field.width/2 && Math.abs(a.y-b.y)<field.height/2)baton.launch()
                if(previousHolder===seat || next===seat)cue("game-bell")
            }
        }
        previousHolder=next
        const score=game.players?.[seat]?.score || 0
        if(visible && old[seat] && current[seat]){
            if(old[seat][3]<current[seat][3]) {
                delta=old[seat][1]===current[seat][1] ? "◈" : "✹ −"+(old[seat][1]-current[seat][1])
                const body=old[seat][0]
                fracture.pos=current[seat][0][0]
                fracture.source=current[seat][7]-1
                // The old neck is the last reliable approach, including a wrap at a seam.
                const neck=body[1] ?? body[0], w=arenaW, h=arenaH
                const dx=((body[0]%w-neck%w+w*1.5)%w)-w*.5
                const dy=((Math.floor(body[0]/w)-Math.floor(neck/w)+h*1.5)%h)-h*.5
                fracture.bearing=dx||dy ? Math.atan2(dy,dx)*180/Math.PI : NaN
                const lost=Math.min(body.length,Math.max(0,old[seat][1]-current[seat][1]))
                fracture.remnants=Theme.reducedMotion ? [] :
                    Array.from({length:Math.min(16,lost)},(_,j)=>body[body.length-lost+Math.floor(j*lost/Math.min(16,lost))])
                // Keep the approach and the actual contact together. Resolve
                // only on a crash, never scan the other tails per frame.
                const marks=body.slice(0,5).map((pos,i)=>({pos,ours:true,i}))
                const source=fracture.source
                if(source>=0 && source<16) {
                    const path=source===seat ? body : current[source]?.[0] || []
                    let nearest=-1, distance=29*29
                    for(let k=source===seat?6:1;k<path.length;k++) {
                        const x=((path[k]%w-fracture.pos%w+w*1.5)%w)-w*.5
                        const y=((Math.floor(path[k]/w)-Math.floor(fracture.pos/w)+h*1.5)%h)-h*.5
                        const dd=x*x+y*y
                        if(dd<distance) { nearest=k;distance=dd }
                    }
                    if(nearest>=0)for(let k=Math.max(0,nearest-2);k<=Math.min(path.length-1,nearest+2);k++)
                        marks.push({pos:path[k],ours:false,i:Math.abs(nearest-k)})
                }
                fracture.trace=marks
                fracture.loss=delta
                fractureMark.restart()
                feedback.restart(); cueAt("game-trap",field,fracture.x,fracture.y)
            } else if(previousScore>=0 && score>previousScore) {
                delta="+"+(score-previousScore)+" ★"
                if (mode!=="territory" || !feedback.running) {
                    feedback.restart()
                    if(mode!=="territory") cue("piece-core")
                }
            }
        }
        previousScore=score
        stepStart=scenery.animateFor(100)
        refreshTrails()
    }
    readonly property var trailInks:Array.from({length:game.capacity||0},(_,i)=>
        highlightedSeat<0 || highlightedSeat===i ? Info.playerColor(i) : "#65"+Info.playerColor(i).slice(1))
    onTrailInksChanged: if(current.length && bodies) refreshTrails()
    function refreshTrails() {
        bodies.snapshot(current,old,trailInks,seat,
                        mode==="baton" ? (d.token?.[2] ?? -1) : -1)
    }
    Rectangle { anchors.fill:parent;color:"#0c1529" }
    ArcadeLandscape { id:scenery; scene: "trail"; match: root.game.id||"" }
    Item {
        id: field
        readonly property real pickupScale: Math.max(.41,Math.min(.9,width/root.arenaW))
        width: Math.min(root.tall?root.height-36:root.width,(root.tall?root.width:root.height-36)*root.arenaW/root.arenaH)
        height: width*root.arenaH/root.arenaW; rotation: root.tall?90:0
        anchors.centerIn: parent; anchors.verticalCenterOffset: -16
        readonly property real headSize: Math.max(21,Math.min(39,width*42/root.arenaW))
        readonly property real tagLimit: Math.max(52,Math.min(90,(root.tall?height:width)/5.5))
        // Decide once per snapshot, in screen coordinates. Reserve the local name first.
        readonly property var labelSide: {
            const result=[], used=[]
            if(root.game.capacity<=8 || !root.current.length)return result
            const span=root.tall?height:width, depth=root.tall?width:height, gap=headSize/2+13
            const heads=root.current.map(snake=>{
                const p=snake[0][0]
                const px=p%root.arenaW*width/root.arenaW, py=Math.floor(p/root.arenaW)*height/root.arenaH
                return root.tall ? {x:height-py,y:px} : {x:px,y:py}
            })
            for(let k=0;k<heads.length;++k) {
                const i=(k+Math.max(0,root.seat))%heads.length, y=heads[i].y
                const half=i===root.seat ? 55 : tagLimit/2
                const x=Math.max(half+2,Math.min(span-half-2,heads[i].x))
                const fits=pos=>pos>=10 && pos<depth-10 &&
                    !used.some(tag=>Math.abs(x-tag.x)<half+tag.half+2 && Math.abs(pos-tag.y)<20) &&
                    !heads.some(h=>Math.abs(x-h.x)<half+headSize/2 && Math.abs(pos-h.y)<headSize/2+10)
                // Never cover a neighbour just to squeeze in a name. Tap or hover
                // still reveals any crowded player without moving their hit area.
                result[i]=fits(y-gap) ? -1 : fits(y+gap) ? 1 :
                    (i===root.seat || i===root.highlightedSeat) ? (y-gap<10 ? 1 : -1) : 0
                if(result[i]) used.push({x,y:y+result[i]*gap,half})
            }
            return result
        }
        component Layer: Canvas {
            anchors.fill: parent
            onVisibleChanged: if(visible)requestPaint()
            onWidthChanged: if(visible)requestPaint()
            onHeightChanged: if(visible)requestPaint()
            function beginFrame() {
                const c=getContext("2d")
                c.reset()
                c.scale(width/root.arenaW,height/root.arenaH)
                return c
            }
            function dot(c,x,y,r,color) {
                c.fillStyle=color;c.beginPath();c.arc(x,y,r,0,Math.PI*2);c.fill()
            }
        }
        // Keep the grid static. Only the modes with area effects need a second canvas.
        Layer {
            id: ground
            readonly property string grid: [root.arenaW,root.arenaH,scenery.seed].join(",")
            onGridChanged: requestPaint()
            onPaint: {
                const c=ground.beginFrame()
                const w=root.arenaW,h=root.arenaH
                const pool=c.createRadialGradient(w*.56,h*.45,30,w*.56,h*.45,w*.65)
                pool.addColorStop(0,"#253958");pool.addColorStop(.62,"#142441");pool.addColorStop(1,"#0b1329")
                c.fillStyle=pool;c.fillRect(0,0,w,h)
                Scenery.facets(c,w,h,scenery.seed,true)
                for(const side of [0,1]) {
                    c.save();c.translate(side?w:0,side?h:0);if(side)c.rotate(Math.PI)
                    Scenery.glow(c,w*.35,0,w*.5,h*.58,side?"#ae4cee":"#06f5c2",.22)
                    for(let i=0;i<2;i++) {
                        const edge=i?h:w
                        for(let x=0;x<edge;x+=90){
                            const ink=side?"#cf90ff":"#56eedb"
                            Scenery.polygon(c,ink,[x+3,1,x+89,1,x+80,6,x+9,6])
                            Scenery.polygon(c,"#83556bab",[x+13,11,x+78,11,x+72,14,x+19,14])
                        }
                        if(!i)c.transform(0,1,1,0,0,0)
                    }
                    c.restore()
                }
                c.fillStyle="#397df1de"
                for(let x=30;x<w;x+=30)for(let y=30;y<h;y+=30)c.fillRect(x-1,y-1,2.4,2.4)
            }
        }
        // Territory is sent as rows. One retained canvas is sufficient even
        // on the largest field. A move usually repaints just the head cell.
        Layer {
            id: territory
            visible:root.mode==="territory"
            readonly property var rows:visible ? root.d.marks || [] : []
            property var drawn:[]
            onRowsChanged:if(visible)requestPaint()
            onCanvasSizeChanged:drawn=[]
            onAvailableChanged:drawn=[]
            onPaint:{
                if(!visible)return
                const c=getContext("2d")
                if(!drawn.length)c.reset()
                c.save()
                c.scale(width/root.arenaW,height/root.arenaH)
                c.globalAlpha=.30
                let last=-1
                for(let row=0; row<rows.length; ++row){
                    const line=rows[row], before=drawn[row] || ""
                    if(before===line)continue
                    for(let col=0; col<line.length; ++col){
                        if(line[col]===before[col])continue
                        if(before[col])c.clearRect(col*30,row*30,30,30)
                        const owner=line.charCodeAt(col)-65
                        if(owner<0)continue
                        if(owner!==last){c.fillStyle=Info.playerColor(owner);last=owner}
                        c.fillRect(col*30,row*30,29,29)
                    }
                }
                c.restore()
                drawn=rows
            }
        }
        Layer {
            id: terrain
            readonly property var links: {
                const pairs=[]
                if(root.mode!=="symbiosis")return pairs
                const abilities=root.d.abilities || [], snakes=root.d.snakes || []
                for(let i=0;i<abilities.length;i++) {
                    const partner=abilities[i][1]
                    if(partner<=i)continue
                    const a=snakes[i]?.[0], b=snakes[partner]?.[0]
                    if(a===undefined || b===undefined)continue
                    const x=a%root.arenaW,y=Math.floor(a/root.arenaW),xx=b%root.arenaW,yy=Math.floor(b/root.arenaW)
                    if(Math.abs(x-xx)<=root.arenaW/2 && Math.abs(y-yy)<=root.arenaH/2)pairs.push([x,y,xx,yy])
                }
                return pairs
            }
            visible:!!links.length || root.d.token?.[2]<0 || !!root.d.debris?.length
                    || !!root.d.traces?.length || !!root.d.gold?.length
            // Only fields actually drawn here may invalidate this texture.
            readonly property string snapshot:visible ? [links.join(";"),root.d.token?.[2]<0?root.d.token.join(","):"",
                (root.d.debris||[]).join(";"),(root.d.traces||[]).join(";"),(root.d.gold||[]).join(",")].join("|") : ""
            onSnapshotChanged:if(visible)requestPaint()
            onPaint: {
                if(!visible) return
                const c=terrain.beginFrame()
                if(root.mode==="baton" && root.d.token?.[2]<0) {
                    const t=root.d.token
                    terrain.dot(c,t[0],t[1],22,"#805c35"); terrain.dot(c,t[0],t[1],13,"#ffe384")
                    c.fillStyle="#543a1c"; c.fillText("⚑",t[0],t[1]+6)
                }
                for(const t of (root.d.debris||[])) {
                    c.globalAlpha=Math.min(1,t[3]/22)
                    terrain.dot(c,t[0],t[1],9,Info.playerColor(t[2])); terrain.dot(c,t[0],t[1],4,"#343949")
                    c.globalAlpha=1
                }
                for(const t of (root.d.traces||[])) {
                    c.globalAlpha=Math.min(1,t[3]/22)
                    terrain.dot(c,t[0],t[1],10,"#805c35"); terrain.dot(c,t[0],t[1],6,"#ffe384"); c.globalAlpha=1
                }
                for(const [x,y,xx,yy] of terrain.links) {
                    c.strokeStyle="#b9f4dc";c.lineWidth=5;c.beginPath();c.moveTo(x,y);c.lineTo(xx,yy);c.stroke()
                }
                if(root.d.gold?.length)terrain.dot(c,root.d.gold[0],root.d.gold[1],95,"#4cb89720")
            }
        }
        // Five reusable silhouettes. The glow belongs to the two power-ups only.
        Repeater {
            model:root.d.fruit?.length || 0
            ArcadeToken.Pickup {
                required property int index
                readonly property var item: root.d.fruit?.[index]
                kind: item?.[2] ?? 0
                width: field.pickupScale*[21,30,33,56,56][kind]; height:width
                x:(item?.[0] || 0)*field.width/root.arenaW-width/2
                y:(item?.[1] || 0)*field.height/root.arenaH-height/2
                rotation:-field.rotation
                Behavior on x {enabled:!!root.stats[4];NumberAnimation {duration:88}}
                Behavior on y {enabled:!!root.stats[4];NumberAnimation {duration:88}}
            }
        }
        Repeater {
            model:fractureMark.running ? fracture.remnants : []
            Rectangle {
                required property int index
                required property int modelData
                readonly property real fade:Math.max(0,Math.min(1,(1-fracture.opacity)*5-index*.055))
                x:modelData%root.arenaW*field.width/root.arenaW-width/2
                y:Math.floor(modelData/root.arenaW)*field.height/root.arenaH-height/2
                width:field.headSize*.52;height:width;radius:width/2;color:Info.playerColor(root.seat)
                border.color:"#ffefb0";opacity:.8*(1-fade);scale:1-fade
            }
        }
        Repeater {
            model:fractureMark.running ? fracture.trace : []
            Rectangle {
                required property var modelData
                x:modelData.pos%root.arenaW*field.width/root.arenaW-width/2
                y:Math.floor(modelData.pos/root.arenaW)*field.height/root.arenaH-height/2
                width:field.headSize*(modelData.ours?.52:.74)
                height:width;radius:width/2;z:3
                opacity:fracture.opacity*(1-modelData.i*.14)
                color:Info.playerColor(modelData.ours?root.seat:fracture.source)
                border.color:modelData.ours?"#fff1c8":"#ff7357";border.width:2
            }
        }
        Item {
            id: fracture
            property var trace:[]
            property var remnants:[]
            property int pos: 0
            property string loss
            property int source:0
            property real bearing: NaN
            Item {
                visible: isFinite(fracture.bearing)
                rotation: visible ? fracture.bearing+field.rotation : 0
                Repeater {
                    model:3
                    Text {
                        required property int index
                        x:-24-width-index*10;y:-height/2
                        text:"❯"; color:"#ffe399";opacity:1-index*.25
                        font.bold:true;font.pixelSize:15
                        style:Text.Outline;styleColor:"#4c283c"
                    }
                }
            }
            x: (pos%root.arenaW)*field.width/root.arenaW
            y: Math.floor(pos/root.arenaW)*field.height/root.arenaH
            z: 4; rotation: -field.rotation; opacity: 0
            NumberAnimation on opacity { id: fractureMark; running:false; from:1; to:0; duration:1400; easing.type:Easing.InCubic }
            Rectangle {
                width:36;height:36;x:-18;y:-18;radius:18
                color:"#6c300f21";border.width:2;border.color:Info.playerColor(fracture.source%16)
                Text {
                    anchors.centerIn:parent
                    text:fracture.source>=16 ? "◆" : fracture.source===root.seat ? "↻" : "✕"
                    color:"#fff5d5";font.bold:true;font.pixelSize:20
                }
                Loader {
                    active:fractureMark.running && fracture.source%16!==root.seat
                    width:25;height:25;x:fracture.x>field.width-55 ? -23:34;y:6
                    sourceComponent: ArcadeAvatar {
                        objectName:"trailCollisionOwner"
                        pane:root.pane;seat:fracture.source%16
                    }
                }
            }
            Text {
                x:-width/2;y:-43;text:fracture.loss;font.bold:true;font.pixelSize:17
                style:Text.Outline;styleColor:"#160c25";color:"#ffb79b"
            }
        }
        SceneTrails {
            id: bodies
            width: root.arenaW; height: root.arenaH
            transformOrigin: Item.TopLeft
            scale: field.width/root.arenaW
            time: root.fraction
        }
        SceneMotion.Handoff {
            id:baton
            from:Qt.point(0,0);to:Qt.point(0,0)
            z:6;width:18;height:18;duration:510;lift:field.headSize*1.6
            Text {anchors.centerIn:parent;text:"⚑";color:"#ffdf65";font.pixelSize:21;rotation:-field.rotation
                style:Text.Outline;styleColor:"#122332"}
        }
        Repeater {
            id:heads
            model: root.current.length
            ArcadeAvatar {
                id: head
                property int crashes: root.current[index]?.[3] || 0
                onCrashesChanged:if(crashes>0 && root.old[index] && crashes>root.old[index][3]) crash.restart()
                ArcadeBurst {id:crash;anchors.centerIn:parent;width:parent.width*4.8;height:width;ink:"#ff764d"}
                Rectangle {
                    visible:head.index===root.seat
                    z:-1;anchors.fill:parent;anchors.margins:-6;radius:width/2
                    color:"#50fff193";border.color:"#fffcca";border.width:2
                }
                required property int index
                focusBoard:root; pane: root.pane; seat: index
                opacity:root.emphasis(index)
                z:index===root.highlightedSeat ? 3 : index===root.seat ? 2 : 1
                readonly property int pos: root.current[index]?.[0]?.[0] || 0
                readonly property int prev: root.old[index]?.[0]?.[0] ?? pos
                function blend(a,b) { return Math.abs(a-b)<100 ? a+(b-a)*root.fraction : b }
                width: field.headSize; height: width
                x: blend(prev%root.arenaW,pos%root.arenaW)*field.width/root.arenaW-width/2
                y: blend(Math.floor(prev/root.arenaW),Math.floor(pos/root.arenaW))*field.height/root.arenaH-height/2
                rotation: -field.rotation
                Rectangle {
                    visible:head.index===root.seat
                    width:Math.max(7,parent.width*.28);height:width;rotation:45
                    x:-width*.45;y:parent.height*.5-height*.5;z:4
                    color:"white"; border.color:"#162339"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: head.index===root.seat && root.feedbackPhase<1 && root.delta.startsWith("+")
                    text: root.delta; font.bold: true; font.pixelSize: 16
                    style: Text.Outline; styleColor: "#160c25"
                    color: "#ffe275"
                    opacity: Math.min(1,(1-root.feedbackPhase)*2)
                    y: parent.height+4+(Theme.reducedMotion ? 0 : 19*root.feedbackPhase)
                }
                Rectangle {
                    visible: root.mode==="baton"
                    anchors.fill: parent; anchors.margins: -3; border.width: 2
                    border.color: Info.color(root.game.sides[head.index])
                    color: "transparent"; radius: width/2
                }
                Rectangle {
                    readonly property real centerX:root.tall?field.height-head.y-head.height/2:head.x+head.width/2
                    readonly property real headTop:root.tall?head.x:head.y
                    readonly property real span:root.tall?field.height:field.width
                    x:head.width/2+Math.min(span-width-2,Math.max(2,centerX-width/2))-centerX
                    visible:root.game.capacity<=8 || !!field.labelSide[head.index]
                    y:(root.game.capacity>8 ? field.labelSide[head.index]>0 : headTop<height+4)
                      ?head.height+4:-height-4
                    border.color: head.index===root.seat ? "white" : "transparent"
                    border.width: head.index===root.seat ? 1 : 0
                    radius: 7; width: Math.min(root.game.capacity>8 && head.index!==root.seat?field.tagLimit:110,label.implicitWidth+10); height: 17
                    color: "#d60c1127"
                    Text { id: label; objectName: "snakeName_"+head.index; anchors.centerIn: parent; width: parent.width-6; text: (head.index===root.seat ? "▼ " : "")+(root.d.token?.[2]===head.index?"⚑ ":"")+
                            (root.game.capacity>8 && head.index!==root.seat && head.name.startsWith("#")
                                ? "#"+head.name.split(" ").pop():head.name)
                        textFormat: Text.PlainText; elide: Text.ElideRight; font.bold: true; font.pixelSize: 11; color: Info.playerColor(head.index) }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            onPressed: mouse=>{root.forceActiveFocus();root.aim(mouse.x*root.arenaW/width,mouse.y*root.arenaH/height)}
            onPositionChanged: mouse=>{if(pressed)root.aim(mouse.x*root.arenaW/width,mouse.y*root.arenaH/height)}
        }
    }
    Rectangle {
        anchors.top:parent.top;anchors.horizontalCenter:parent.horizontalCenter
        width:parent.width*.95;height:5;radius:3;color:"#6114273b"
        Rectangle {
            height:parent.height;radius:3
            width:parent.width*Math.min(1,(root.d.seconds||0)/Math.max(1,root.game.duration||120))
            color:root.d.seconds<=15?"#ff704c":"#ffc953"
            Behavior on width {NumberAnimation{duration:Theme.reducedMotion?0:500}}
        }
    }
    RowLayout {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 8; width: parent.width-16; anchors.horizontalCenter: parent.horizontalCenter
        Text {
            readonly property bool urgent:root.d.seconds<=15
            text:"◷ "+Info.clock(root.d.seconds||0)
            color:urgent ? "#ffac80" : "white";font.bold:true
            font.pixelSize:urgent ? 17 : 14
            style:Text.Outline;styleColor:"#111828"
        }
        Text { text: "★ "+(root.game.players?.[root.seat]?.score||0); color:"#ffe279";font.bold:true }
        Rectangle {
            visible: root.mode==="shed"
            objectName: "trailShed"
            implicitWidth: 52; implicitHeight: 28; radius: 9
            color: root.ability[0] || (root.stats[0]||0)<6 ? "#647283" : "#b58b3d"
            Accessible.name: Info.variantName("shed","trail")
            Accessible.role: Accessible.Button
            MouseArea {
                anchors.fill: parent; enabled: root.ability[0]===0 && (root.stats[0]||0)>=6
                onClicked: {root.play({op:"shed"});root.cue("game-move")}
            }
            Text { anchors.centerIn: parent; color:"white"; font.bold:true
                text: root.ability[0] ? root.ability[0]+"s" : "✂ 〰" }
        }
        Text {
            visible: root.mode==="symbiosis" || root.mode==="baton"
            text: root.mode==="symbiosis" ? (root.ability[1]>=0 ? "∞ "+root.ability[2]+"s" : "∞") : (root.d.token?.[2]===root.seat?"⚑":"⚐")
            color:"#ffe279"; font.bold:true
        }
        Text { text:"↔ "+(root.stats[0]||0)+((root.stats[1]||0)>root.stats[0]?" / "+root.stats[1]:"")+"   × "+(root.stats[2]||0);fontSizeMode:Text.HorizontalFit;minimumPixelSize:9; color:Info.playerColor(root.seat); Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter }
    }
}
