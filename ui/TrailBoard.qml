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
    property var pickups: []
    readonly property var marks: d.traces || d.debris || []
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
    // The head and neck can be on opposite edges at a wrap.
    function bearing(body) {
        const first=body[0], neck=body[1] ?? first
        const dx=(first%arenaW-neck%arenaW+arenaW*1.5)%arenaW-arenaW*.5
        const dy=(Math.floor(first/arenaW)-Math.floor(neck/arenaW)+arenaH*1.5)%arenaH-arenaH*.5
        return dx||dy ? Math.atan2(dy,dx)*180/Math.PI : NaN
    }
    readonly property real course:current[seat] ? bearing(current[seat][0]) || 0 : 0
    readonly property bool fruitScores:Info.trailFruitScores(mode)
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
        // Only a magnet pull can move the same pickup (120 × .42 per tick).
        // A respawn or wrap starts in place, never across the whole arena.
        pickups=d.fruit.map((to,i)=>{
            const from=pickups[i]?.to
            const pulled=from && from[2]===to[2] && (from[0]!==to[0] || from[1]!==to[1]) &&
                         Math.hypot(from[0]-to[0],from[1]-to[1])<52
            return {to,from:pulled ? from : to}
        })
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
                const body=old[seat][0]
                fracture.pos=current[seat][0][0]
                fracture.source=current[seat][7]-1
                // The old neck is the last reliable approach, including a wrap at a seam.
                fracture.bearing=bearing(body)
                const w=arenaW, h=arenaH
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
                feedback.stop()
                feedbackPhase=1
                fracture.loss=lost ? "−"+lost : ""
                fracture.blocked=!lost && old[seat][1]>3 && !!old[seat][4] && !current[seat][4]
                fractureMark.restart()
                cueAt("game-trap",field,fracture.x,fracture.y)
            } else if(mode!=="territory" && previousScore>=0 && score>previousScore) {
                delta="+"+(score-previousScore)+" ★"
                feedback.restart()
                cue("piece-core")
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
        Qt.callLater(field.layoutTags)
        bodies.snapshot(current,old,trailInks,seat,
                        mode==="baton" ? (d.token?.[2] ?? -1) : -1)
    }
    Rectangle { anchors.fill:parent;color:"#0c1529" }
    ArcadeLandscape {
        id:scenery; scene:"trail"; match:root.game.id||""
        // Leave scheduling headroom for the third sample before the next 100 ms move.
        motionInterval:28
        // Keep the light and tilt. Only animate particles when there is a visible margin.
        ambience:field.width*field.height<width*height*.8
    }
    Item {
        id: field
        objectName:"trailArena"
        readonly property real hudHeight:root.mode==="shed" ? 50 : 36
        readonly property real pickupScale: Math.max(.41,Math.min(.9,width/root.arenaW))
        // The snake's centre can reach any edge. Reserve the portrait once,
        // outside the arena, including after rotating the board for a phone.
        readonly property real available:Math.max(1,root.height-hudHeight-5)
        readonly property real span:root.tall ? available : root.width
        readonly property real depth:root.tall ? root.width : available
        readonly property real headSize:Math.max(21,Math.min(39,42*span/root.arenaW,42*depth/root.arenaH))
        width:Math.max(1,Math.min(span-headSize,(depth-headSize)*root.arenaW/root.arenaH))
        height: width*root.arenaH/root.arenaW; rotation: root.tall?90:0
        anchors.centerIn: parent; anchors.verticalCenterOffset: (5-hudHeight)/2
        readonly property real tagLimit: Math.max(52,Math.min(96,(root.tall?height:width)/4))
        // Reserve the swept area of each name once per snapshot. Interpolated
        // positions are only used when drawing, never for a new layout pass.
        readonly property var slots:[{x:0,y:-1},{x:0,y:1},{x:-1,y:0},{x:1,y:0},
                                     {x:-.55,y:-1},{x:.55,y:-1},{x:-.55,y:1},{x:.55,y:1},
                                     {x:-1,y:-1},{x:1,y:-1},{x:-1,y:1},{x:1,y:1}]
        property var labelSide:[]
        onVisibleChanged:if(visible)Qt.callLater(layoutTags)
        onWidthChanged:Qt.callLater(layoutTags)
        onHeightChanged:Qt.callLater(layoutTags)
        onRotationChanged:Qt.callLater(layoutTags)
        function layoutTags() {
            const result=[], used=[], obstacles=[]
            const n=root.current.length, w=root.arenaW
            if(!visible || !n)return
            const span=root.tall?height:width, depth=root.tall?width:height, r=headSize/2
            function project(x,y) {
                const px=x*width/w, py=y*height/root.arenaH
                return root.tall ? {x:height-py,y:px} : {x:px,y:py}
            }
            function point(pos) { return project(pos%w,Math.floor(pos/w)) }
            function sweep(a,b,rx,ry) {
                return {x:(a.x+b.x)/2,y:(a.y+b.y)/2,
                        rx:rx+Math.abs(a.x-b.x)/2,ry:ry+Math.abs(a.y-b.y)/2}
            }
            const paths=root.current.map((snake,i)=>{
                const p=snake[0][0], prev=root.old[i]?.[0]?.[0]??p
                const a=point(p), b=project(Math.abs(p%w-prev%w)<100 ? prev%w : p%w,
                    Math.abs(Math.floor(p/w)-Math.floor(prev/w))<100 ? Math.floor(prev/w) : Math.floor(p/w))
                const face=sweep(a,b,r,r)
                face.player=i
                obstacles.push(face)
                if(i===root.seat) {
                    const ang=(root.course+rotation)*Math.PI/180
                    const tip=sweep(a,b,7,7)
                    tip.x+=(r+9)*Math.cos(ang)
                    tip.y+=(r+9)*Math.sin(ang)
                    tip.course=true
                    obstacles.push(tip)
                }
                return {a,b}
            })
            for(const {from,to} of root.pickups)if(to[2]>=3) {
                const pad=field.pickupScale*21
                obstacles.push(sweep(project(from[0],from[1]),project(to[0],to[1]),pad,pad))
            }
            for(const m of root.marks)if(m[2]!==root.seat) {
                const p=project(m[0],m[1])
                obstacles.push(sweep(p,p,6,6))
            }
            const options=slots
            const prior=labelSide
            let changed=prior.length!==n
            for(let k=0;k<n;++k) {
                const i=(k+Math.max(0,root.seat))%n, {a,b}=paths[i]
                const half=(heads.itemAt(i)?.tagWidth || 110)/2
                const neck=root.current[i][0].slice(1,6).map(point)
                // Keep a clear position rather than jumping back to the
                // default on every bend. Corners are the last resort.
                const important=i===root.seat || i===root.highlightedSeat
                let best=Infinity, chosen
                const last=prior[i]
                for(let j=-1;j<options.length;++j) {
                    const slot=j<0 ? last : options[j]
                    if(!slot || (j>=0 && slot===last))continue
                    const dx=slot.x*(r+half+6), dy=slot.y*(r+15)
                    const clamp=x=>Math.max(half+2,Math.min(span-half-2,x))
                    const x=clamp(a.x+dx), from=clamp(b.x+dx)
                    if(!dy && Math.min(Math.abs(a.x-x),Math.abs(b.x-from))<half+r+3)continue
                    const tag=sweep({x,y:a.y+dy},{x:from,y:b.y+dy},half+1,9)
                    if(tag.y<tag.ry || tag.y>depth-tag.ry)continue
                    const hit=p=>Math.abs(p.x-tag.x)<tag.rx+p.rx && Math.abs(p.y-tag.y)<tag.ry+p.ry
                    if(used.some(hit))continue
                    let cost=neck.some(p=>Math.abs(p.x-tag.x)<tag.rx+3 && Math.abs(p.y-tag.y)<tag.ry+3)?1:0
                    for(const p of obstacles) {
                        if(p.player!==i && hit(p)) {
                            const covered=Math.abs(p.x-tag.x)<tag.rx && Math.abs(p.y-tag.y)<tag.ry
                            cost+=covered ? (p.course ? 12 : 7) : 4
                            if(!important || cost>=best)break
                        }
                    }
                    if(cost>=best || (cost>=4 && !important))continue
                    best=cost; result[i]=slot; chosen=tag
                    if(!cost)break
                }
                if(chosen)used.push(chosen)
                if(result[i]!==last)changed=true
            }
            result.length=n
            if(changed)labelSide=result
        }
        component Layer: SceneCanvas {
            smooth:false
            // Rasterize once in screen orientation. Software rendering can then
            // composite the retained layers without rotating every pixel per frame.
            anchors.centerIn: parent
            width: root.tall ? field.height : field.width
            height: root.tall ? field.width : field.height
            rotation: -field.rotation
            function orient(c) {
                if(root.tall){c.translate(width,0);c.rotate(Math.PI/2)}
                c.scale(field.width/root.arenaW,field.height/root.arenaH)
            }
            onVisibleChanged: if(visible)requestPaint()
            onWidthChanged: if(visible)requestPaint()
            onHeightChanged: if(visible)requestPaint()
            function beginFrame() {
                const c=getContext("2d")
                c.reset()
                orient(c)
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
                c.globalAlpha=.55
                Scenery.facets(c,w,h,scenery.seed,true)
                c.globalAlpha=1
                // Paint the seams in arena coordinates. Swapping the Canvas
                // transform here also swaps the translation of a portrait board.
                for(const side of [0,1]) {
                    c.save();if(side){c.translate(w,h);c.rotate(Math.PI)}
                    const ink=side?"#cf90ff":"#56eedb"
                    Scenery.glow(c,w*.35,0,w*.5,h*.58,side?"#ae4cee":"#06f5c2",.22)
                    for(let x=0;x<w;x+=90)
                        Scenery.polygon(c,ink,[x+3,1,x+89,1,x+80,6,x+9,6])
                    for(let y=0;y<h;y+=90)
                        Scenery.polygon(c,ink,[1,y+3,1,y+89,6,y+80,6,y+9])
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
                orient(c)
                let last=-1
                for(let row=0; row<rows.length; ++row){
                    const line=rows[row], before=drawn[row] || ""
                    if(before===line)continue
                    for(let col=0; col<line.length; ++col){
                        if(line[col]===before[col])continue
                        if(before[col])c.clearRect(col*30,row*30,30,30)
                        const owner=line.charCodeAt(col)-65
                        if(owner<0)continue
                        if(owner!==last){
                            c.globalAlpha=owner===root.seat ? .55 : .21
                            c.fillStyle=Info.playerColor(owner);last=owner
                        }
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
            visible:!!links.length || root.d.token?.[2]<0 || (root.fruitScores && !!root.d.gold?.length)
            // Only fields actually drawn here may invalidate this texture.
            readonly property string snapshot:visible ? [links.join(";"),root.d.token?.[2]<0?root.d.token.join(","):"",
                (root.d.gold||[]).join(",")].join("|") : ""
            onSnapshotChanged:if(visible)requestPaint()
            onPaint: {
                if(!visible) return
                const c=terrain.beginFrame()
                if(root.mode==="baton" && root.d.token?.[2]<0) {
                    const t=root.d.token
                    terrain.dot(c,t[0],t[1],22,"#805c35"); terrain.dot(c,t[0],t[1],13,"#ffe384")
                    Info.mark(c,"baton",t[0],t[1],19,"#543a1c")
                }
                for(const [x,y,xx,yy] of terrain.links) {
                    c.strokeStyle="#b9f4dc";c.lineWidth=5;c.beginPath();c.moveTo(x,y);c.lineTo(xx,yy);c.stroke()
                }
                if(root.fruitScores && root.d.gold?.length)terrain.dot(c,root.d.gold[0],root.d.gold[1],95,"#4cb89720")
            }
        }
        // A fading marker should not repaint the whole field.
        Repeater {
            model:root.marks.length
            ArcadeToken.TrailMark {
                required property int index
                readonly property var point:root.marks[index] || []
                prize:root.mode==="bounty"
                own:point[2]===root.seat
                ink:Info.playerColor(point[2])
                width:Math.max(prize?14:10,(prize?34:22)*field.pickupScale)
                height:width
                x:(point[0]||0)*field.width/root.arenaW-width/2
                y:(point[1]||0)*field.height/root.arenaH-height/2
                opacity:(point[3]||0)/22*(own ? .64 : 1)
                Accessible.description:root.game.players?.[point[2]]?.name||""
            }
        }
        // Five reusable silhouettes. The glow belongs to the two power-ups only.
        Repeater {
            model:root.pickups.length
            ArcadeToken.Pickup {
                required property int index
                readonly property var item:root.pickups[index]
                kind:root.fruitScores || item.to[2]>=3 ? item.to[2] : 0
                width:field.pickupScale*[21,30,33,56,56][kind];height:width
                function coordinate(axis) {
                    const a=item.from[axis], b=item.to[axis]
                    return a===b ? b : a+(b-a)*root.fraction
                }
                x:coordinate(0)*field.width/root.arenaW-width/2
                y:coordinate(1)*field.height/root.arenaH-height/2
                rotation:-field.rotation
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
            property bool blocked:false
            readonly property real screenX:root.tall ? field.height-y : x
            readonly property real screenY:root.tall ? x : y
            readonly property real above:screenY>=46 ? -44 : 20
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
                    width:25;height:25;x:fracture.screenX>(root.tall?field.height:field.width)-44 ? -25:36;y:6
                    sourceComponent: ArcadeAvatar {
                        objectName:"trailCollisionOwner"
                        pane:root.pane;seat:fracture.source%16
                    }
                }
            }
            ArcadeToken.Pickup {
                visible:fracture.blocked; kind:3; width:30;height:30
                x:-width/2;y:fracture.above
            }
            Text {
                x:Math.max(-fracture.screenX,Math.min(-width/2,(root.tall?field.height:field.width)-fracture.screenX-width))
                y:fracture.above;text:fracture.loss;font.bold:true;font.pixelSize:17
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
            Glyph {anchors.fill:parent;symbol:"arcade-baton";color:"#ffdf65";rotation:-field.rotation}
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
                readonly property bool holder:root.d.token?.[2]===index
                readonly property real tagWidth:Math.min(root.game.capacity>8 && index!==root.seat ? field.tagLimit : 110,
                                                        label.implicitWidth+10+(holder?14:0))
                onTagWidthChanged:Qt.callLater(field.layoutTags)
                readonly property int pos: root.current[index]?.[0]?.[0] || 0
                readonly property int prev: root.old[index]?.[0]?.[0] ?? pos
                function blend(a,b) { return Math.abs(a-b)<100 ? a+(b-a)*root.fraction : b }
                width: field.headSize; height: width
                x: blend(prev%root.arenaW,pos%root.arenaW)*field.width/root.arenaW-width/2
                y: blend(Math.floor(prev/root.arenaW),Math.floor(pos/root.arenaW))*field.height/root.arenaH-height/2
                rotation: -field.rotation
                Loader {
                    active:head.index===root.seat
                    anchors.fill:parent
                    z:4
                    sourceComponent: Item {
                        objectName:"trailCourse"
                        rotation:root.course+field.rotation
                        SceneCanvas {
                            width:16;height:16
                            anchors.verticalCenter:parent.verticalCenter
                            x:parent.width-2
                            onPaint: {
                                const c=getContext("2d")
                                c.reset();c.beginPath()
                                c.moveTo(2,1);c.lineTo(15,8);c.lineTo(2,15);c.lineTo(5,8);c.closePath()
                                c.lineWidth=2;c.lineJoin="round";c.strokeStyle="#091327";c.fillStyle="#fff582"
                                c.fill();c.stroke()
                            }
                        }
                    }
                }
                // A shield on the left and magnetic poles on the right can
                // coexist. Keep them outside the avatar at every map scale.
                SceneFigure {
                    readonly property bool shield:!!root.current[head.index]?.[4]
                    readonly property bool magnet:!!root.current[head.index]?.[5]
                    visible:shield || magnet
                    anchors.fill:parent;anchors.margins:-9
                    pixels:96
                    design:visible ? "trail/status/"+Number(shield)+Number(magnet) : ""
                    onPaintPose:c=>{
                        if(shield) {
                            c.path([12,23,4,26,3,48,9,66,23,81,27,76,15,62,11,45],
                                   "#56edff","#101930",2)
                            c.path([6,30,7,48,12,62],"","#edffff",3)
                        }
                        if(magnet) {
                            const arc=[80,25,88,36,90,48,88,60,80,71]
                            c.path(arc,"","#101930",11)
                            c.path(arc,"","#d892ff",7)
                            c.path([80,25,84,31],"","#ffffff",7)
                            c.path([80,71,84,65],"","#ffffff",7)
                        }
                    }
                }
                Rectangle {
                    visible: root.mode==="baton"
                    anchors.fill: parent; anchors.margins: -3; border.width: 2
                    border.color: Info.color(root.game.sides[head.index])
                    color: "transparent"; radius: width/2
                }
                Rectangle {
                    readonly property real centerX:root.tall?field.height-head.y-head.height/2:head.x+head.width/2
                    readonly property real span:root.tall?field.height:field.width
                    readonly property var slot:field.labelSide[head.index]
                    readonly property real dx:(slot?.x||0)*(head.width/2+width/2+6)
                    x:head.width/2+Math.min(span-width-2,Math.max(2,centerX+dx-width/2))-centerX
                    visible:!!slot
                    y:(head.height-height)/2+(slot?.y||0)*(head.height/2+15)
                    border.color: head.index===root.seat ? "white" : "transparent"
                    border.width: head.index===root.seat ? 1 : 0
                    radius: 7; width:head.tagWidth; height: 17
                    color: "#d60c1127"
                    Glyph {
                        id:flag
                        x:3; y:2; height:13; width:head.holder?14:0; color:"#ffe279"
                        visible:head.holder; symbol:"arcade-baton"
                        description:Info.variantName("baton","trail")
                    }
                    Text { id: label; objectName: "snakeName_"+head.index; anchors.verticalCenter:parent.verticalCenter
                        x:flag.width+3; width:parent.width-6-flag.width; text:(head.index===root.seat ? "▼ " : "")+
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
        anchors.bottom:parent.bottom; anchors.horizontalCenter:parent.horizontalCenter
        width:parent.width-18; height:field.hudHeight
        spacing:width<400 ? 5 : 10
        ArcadeToken.Counter {
            objectName:"roundClock"; mark:"control"
            readonly property bool urgent:root.d.seconds<=15
            text:Info.clock(root.d.seconds||0)
            Accessible.name:qsTranslate("ArcadePane","Game time")+" "+text
            color:urgent ? "#ffac80" : "white";font.bold:true
            font.pixelSize:urgent ? 17 : 15
        }
        Text {
            id: points
            objectName:"trailScore"
            readonly property string title:root.mode==="classic" ? qsTranslate("ArcadePane","Points") : Info.variantName(root.mode,"trail")
            readonly property bool relay:root.mode==="baton" && root.arcade.teams
            readonly property var standings: {
                const players=root.game.players||[]
                if(!relay)return players.map(p=>p.score)
                const totals=Array(root.game.teams).fill(0)
                for(const p of players)totals[p.team]+=p.score
                return totals
            }
            readonly property int total:standings[relay?root.game.sides[root.seat]:root.seat]||0
            text:(implicitText.implicitWidth<=width-leftPadding ? title+" " : "")+total
            color:root.mode==="territory" ? Info.playerColor(root.seat) : "#ffe279"
            font.bold:true; font.pixelSize:14
            Layout.fillWidth:true
            Layout.minimumWidth:leftPadding+totalWidth.implicitWidth
            horizontalAlignment:Text.AlignHCenter
            Accessible.name:title+" "+total
            leftPadding:19
            Glyph {
                anchors.verticalCenter:parent.verticalCenter
                x:Math.max(0,(points.width-points.leftPadding-points.contentWidth)/2)
                width:16;height:16;color:points.color;symbol:"arcade-"+root.mode
            }
            Text {
                anchors.horizontalCenter:parent.horizontalCenter
                visible:root.feedbackPhase<1
                text:root.delta; font.bold:true; font.pixelSize:16
                style:Text.Outline; styleColor:"#160c25"; color:"#ffe275"
                opacity:Math.min(1,(1-root.feedbackPhase)*2)
                y:-height-(Theme.reducedMotion ? 0 : 5*root.feedbackPhase)
            }
            Text { id:totalWidth; visible:false; font:points.font; text:points.total }
            Text { id:implicitText; visible:false; font:points.font; text:points.title+" "+points.total }
        }
        Row {
            visible:!!root.stats[3] || !!root.stats[4]
            spacing:-2
            ArcadeToken.Pickup {
                objectName:"trailShield"; kind:3; width:26; height:26
                visible:!!root.stats[3]
                Accessible.role:Accessible.Graphic
                Accessible.name:qsTranslate("ConvoyBoard","Shield")
            }
            ArcadeToken.Pickup {
                objectName:"trailMagnet"; kind:4; width:26; height:26
                visible:!!root.stats[4]
                Accessible.role:Accessible.Graphic
                Accessible.name:qsTranslate("ArcadePane","Magnet")
            }
        }
        Text {
            objectName:"trailPlace"
            readonly property int rank:1+points.standings.filter(score=>score>points.total).length
            text:"#"+rank+"/"+points.standings.length
            color:rank===1?"#ffdf76":"#fafaff";font.bold:true; font.pixelSize:13
        }
        Glyph {
            visible:root.mode==="baton" && root.d.token?.[2]===root.seat
            symbol:"arcade-baton";color:"#ffe279";description:points.title
        }
        Text {
            visible:root.mode==="symbiosis" && root.ability[1]>=0
            text:root.ability[2]+"s";color:"#ffe279";font.bold:true
        }
        ArcadeToken.Counter {
            objectName:"trailLength"; mark:"length"
            text:(root.stats[0]||0)+(root.width>=420 && root.stats[1]>root.stats[0]?" / "+root.stats[1]:"")
            Accessible.name:text+" "+qsTranslate("ArcadePane","Longest")+" "+(root.stats[1]||0)
            color:Info.playerColor(root.seat)
        }
        ArcadeToken.Counter {
            objectName:"trailCrashes"; mark:"impact"
            text:root.stats[2]||0
            Accessible.name:qsTranslate("ArcadePane","Crashes")+" "+(root.stats[2]||0)
            color:"#ffab8b"
        }
        ActionButton {
            id:shed
            visible:root.mode==="shed"
            objectName:"trailShed"
            Layout.preferredWidth:60;Layout.preferredHeight:44
            padding:3;primary:enabled;hints:false
            opacity:1
            background:ArcadeKey {
                control:shed
                ink:shed.palette.highlight; surface:shed.palette.button
                filled:shed.enabled
            }
            enabled:root.ability[0]===0 && (root.stats[0]||0)>=6
            glyph:"arcade-shed";iconOnly:enabled
            text:root.ability[0] ? root.ability[0]+"s" : enabled ? "" : "≥6"
            Accessible.name:Info.variantName("shed","trail")+(text?" "+text:"")
            onClicked:{root.play({op:"shed"});root.cue("game-move");root.forceActiveFocus()}
        }
    }
}
