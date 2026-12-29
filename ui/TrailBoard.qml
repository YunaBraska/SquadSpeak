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
    // Seat colours are fixed for the match. A fresh game object arrives every tick.
    readonly property int runnerCount: game.capacity || 0
    readonly property var trailInks: Info.inks.slice(0,runnerCount)
    property var pickups: []
    readonly property var marks: d.traces || d.debris || []
    property var old: []
    property var current: []
    property double stepStart:0
    readonly property real fraction:scenery.fraction(stepStart,100)
    property real heading: 0
    property int previousScore: -1
    property int previousHolder: -1
    property string delta: ""
    property real feedbackPhase: 1
    NumberAnimation { id: feedback; target: root; property: "feedbackPhase"; from: 0; to: 1; duration: 930 }
    readonly property string mode: game.mode || "classic"
    readonly property int squad:mode==="baton" && arcade.grouped ? (game.sides?.[seat] ?? -1) : -1
    readonly property var ability: d.abilities?.[seat] || [0,-1,0]
    readonly property var stats: d.stats?.[seat] || []
    // The drawer can shrink the arena, but must never rotate its steering axes.
    readonly property bool tall: Window.height>Window.width*1.35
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
        const head=heads.itemAt(seat)
        if(!head)return
        // The finger targets the displayed head, including while crossing an edge.
        const dx=x-head.x-head.width/2, dy=y-head.y-head.height/2
        if(dx*dx+dy*dy>=4)steer(Math.atan2(dy,dx))
    }
    function steer(angle) {
        heading=angle
        steerHint.restart()
        steerGate.pending=true
        if(!steerGate.running)Qt.callLater(sendTurn)
    }
    function sendTurn() {
        if(!steerGate.pending)return
        steerGate.pending=false
        if(play({op:"steer",angle:heading}))steerGate.start()
    }
    Keys.onPressed: event=>{
        if(event.isAutoRepeat)return
        const i=[Qt.Key_D,Qt.Key_S,Qt.Key_A,Qt.Key_W].indexOf(event.key)
        event.accepted=field.arrow(i<0?event.key:[Qt.Key_Right,Qt.Key_Down,Qt.Key_Left,Qt.Key_Up][i])
    }
    // Merge events from the same input frame, then keep the last direction
    // in each host step. A result arriving in that frame supersedes the turn.
    Timer {
        id:steerGate
        property bool pending:false
        interval:100
        onTriggered:root.sendTurn()
    }
    Timer { id:steerHint; interval:420 }
    onVisibleChanged:if(!visible) {
        steerGate.pending=false
        steerGate.stop()
        steerHint.stop()
        feedback.complete()
        fractureMark.complete()
    } else present(false)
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
    onDChanged: if(visible)present(true)
    function present(animate) {
        if(!d.snakes || !bodies) return
        // Resume from the latest complete frame. Hidden contacts and pickups
        // have already happened and cannot be interpolated across the gap.
        old=animate ? current : []
        current=d.snakes.map(unpack)
        // Only a magnet pull can move the same pickup (120 × .42 per tick).
        // A respawn or wrap starts in place, never across the whole arena.
        // Most ticks only move snakes. Keep the pickup delegates and their
        // position bindings idle until a fruit changes or a pull settles.
        const previous=animate ? pickups : [], scores=fruitScores
        let changed=pickups.length!==d.fruit.length
        const nextPickups=d.fruit.map((to,i)=>{
            const last=previous[i], from=last?.to
            const kind=scores || to[2]>=3 ? to[2] : 0
            if(from && last.from===from && from[0]===to[0] && from[1]===to[1] &&
               from[2]===to[2] && last.kind===kind)return last
            changed=true
            const pulled=from && from[2]===to[2] && (from[0]!==to[0] || from[1]!==to[1]) &&
                         Math.hypot(from[0]-to[0],from[1]-to[1])<52
            return {to,from:pulled ? from : to,kind}
        })
        if(changed)pickups=nextPickups
        const next=mode==="baton" ? (d.token?.[2]??-1) : -1
        if(old.length && next>=0 && previousHolder!==next) {
            const a=heads.itemAt(previousHolder),b=heads.itemAt(next)
            if(a && b) {
                baton.from=Qt.point(a.x+a.width/2,a.y+a.height/2)
                baton.to=Qt.point(b.x+b.width/2,b.y+b.height/2)
                // Never fly across the arena when the neighbours meet at a wrap.
                if(Math.abs(a.x-b.x)<field.width/2 && Math.abs(a.y-b.y)<field.height/2)baton.launch()
            }
            if(b && (previousHolder===seat || next===seat))
                cueAt("game-spark",field,b.x+b.width/2,b.y+b.height/2)
        }
        previousHolder=next
        const score=game.players?.[seat]?.score || 0
        if(old[seat] && current[seat]){
            if(old[seat][3]<current[seat][3]) {
                const body=old[seat][0]
                fracture.pos=current[seat][0][0]
                fracture.source=current[seat][7]-1
                // The old neck is the last reliable approach, including a wrap at a seam.
                fracture.bearing=bearing(body)
                const w=arenaW, h=arenaH
                const lost=Math.min(body.length,Math.max(0,old[seat][1]-current[seat][1]))
                fracture.remnants=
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
                if(mode!=="baton")cue("piece-core")
            }
        }
        previousScore=score
        stepStart=animate && old.length ? scenery.animateFor(100) : 0
        Qt.callLater(field.layoutTags)
        bodies.snapshot(current,old,trailInks,seat,
                        mode==="baton" ? (d.token?.[2] ?? -1) : -1)
    }
    Rectangle { anchors.fill:parent;color:"#0c1529" }
    ArcadeLandscape {
        id:scenery; scene:"trail"; match:root.game.id || ""; created:root.game.created || 0
        // Leave scheduling headroom for the third sample before the next 100 ms move.
        motionInterval:28
        // Keep the light and tilt. Only animate particles when there is a visible margin.
        ambience:field.width*field.height<width*height*.8
        solidArea: Qt.rect((width-field.across)*.5+12,field.y+(field.height-field.acrossY)*.5+16,
                           Math.max(0,field.across-24),Math.max(0,field.acrossY-32))
    }
    ArcadeBoard.DirectionSurface {
        id: field
        objectName:"trailArena"
        Accessible.role:Accessible.Pane
        Accessible.name:qsTranslate("Channels","Move")
        onStep:(dx,dy)=>{if(visible)root.steer(Math.atan2(dy,dx)-(root.tall?Math.PI/2:0))}
        readonly property real hudHeight:root.mode==="shed" ? 50 : 36
        readonly property real pickupScale: Math.max(.41,Math.min(.9,width/root.arenaW))
        readonly property var pickupSizes: [21,30,33,56,56].map(size=>size*pickupScale)
        // The snake's centre can reach any edge. Reserve the portrait once,
        // outside the arena, including after rotating the board for a phone.
        readonly property real available:Math.max(1,root.height-hudHeight-5)
        readonly property real span:root.tall ? available : root.width
        readonly property real depth:root.tall ? root.width : available
        readonly property real headSize:Math.max(21,Math.min(39,42*span/root.arenaW,42*depth/root.arenaH))
        width:Math.max(1,Math.min(span-headSize,(depth-headSize)*root.arenaW/root.arenaH))
        height: width*root.arenaH/root.arenaW; rotation: root.tall?90:0
        anchors.centerIn: parent; anchors.verticalCenterOffset: (5-hudHeight)/2
        // Use the quiet margins beside a letterboxed arena for nearby names.
        readonly property real across: root.tall ? height : width
        readonly property real acrossY: root.tall ? width : height
        readonly property real gutter: Math.max(0,(root.width-across)/2-4)
        readonly property real tagLimit: Math.max(52,Math.min(96,root.width/4))
        function labelX(x,half) {return Math.max(half+2-gutter,Math.min(across+gutter-half-2,x))}
        onGutterChanged:Qt.callLater(layoutTags)
        // Reserve the swept area of each name once per snapshot. Interpolated
        // positions are only used when drawing, never for a new layout pass.
        readonly property var slots:[{x:0,y:-1},{x:0,y:1},{x:-1,y:0},{x:1,y:0},
                                     {x:-.55,y:-1},{x:.55,y:-1},{x:-.55,y:1},{x:.55,y:1},
                                     {x:-1,y:-1},{x:1,y:-1},{x:-1,y:1},{x:1,y:1}]
        // A corner can leave just one row. Slide essential names beside
        // their portrait before moving a full extra row away from it.
        readonly property var prioritySlots:slots.concat([{x:-1,y:-.5},{x:1,y:-.5},{x:-1,y:.5},{x:1,y:.5},
                                                        {x:0,y:-2},{x:0,y:2}])
        property var labelSide:[]
        readonly property int contact:fractureMark.running && fracture.source<16 ? fracture.source : -1
        onContactChanged:Qt.callLater(layoutTags)
        onVisibleChanged:if(visible)Qt.callLater(layoutTags)
        onWidthChanged:Qt.callLater(layoutTags)
        onHeightChanged:Qt.callLater(layoutTags)
        onRotationChanged:Qt.callLater(layoutTags)
        function layoutTags() {
            const result=[], used=[], obstacles=[]
            const n=root.current.length, w=root.arenaW
            if(!visible || !n)return
            const tall=root.tall, span=tall?height:width, depth=tall?width:height, r=headSize/2
            const scaleX=width/w, scaleY=height/root.arenaH
            function project(x,y) {
                const px=x*scaleX, py=y*scaleY
                return tall ? {x:span-py,y:px} : {x:px,y:py}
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
            // Protect the displayed disc and its path during a magnet pull.
            // In relay and territory the same fruit is drawn as a plain dot.
            for(const {from,to,kind} of root.pickups) {
                const pad=pickupSizes[kind]/2
                const end=project(to[0],to[1])
                const item=sweep(from===to ? end : project(from[0],from[1]),end,pad,pad)
                item.fruit=kind<3
                obstacles.push(item)
            }
            for(const m of root.marks)if(m[2]!==root.seat) {
                const p=project(m[0],m[1])
                obstacles.push(sweep(p,p,6,6))
            }
            if(root.d.token?.[2]<0) {
                const p=project(root.d.token[0],root.d.token[1])
                obstacles.push(sweep(p,p,13,13))
            }
            const prior=labelSide
            let changed=prior.length!==n
            // A collision promotes the other runner until the recap clears.
            const carrier=root.d.token?.[2] ?? -1
            const order=[]
            for(const i of [carrier,root.seat,contact])
                if(i>=0 && i<n && !order.includes(i))order.push(i)
            // Give teammates first choice of the space left by the play.
            const squad=root.squad, sides=squad>=0 ? root.game.sides : null
            if(sides)for(let i=0;i<n;++i)
                if(sides[i]===squad && !order.includes(i))order.push(i)
            for(let i=0;i<n;++i) {
                if(i===carrier || i===root.seat || i===contact)continue
                if(!sides || sides[i]!==squad)order.push(i)
            }
            // At phone scale retain people and nearby bots. Measure across
            // seams and favour visible tags so a tie does not flicker.
            const local=paths[root.seat]?.a
            if(local && !sides && n>8 && Math.min(span,depth)<450) {
                const distance=paths.map(({a},i)=>{
                    if(i===root.seat || i===contact || !root.pane.players[i]?.computer)return -1
                    const x=Math.abs(a.x-local.x), y=Math.abs(a.y-local.y)
                    return Math.hypot(Math.min(x,span-x),Math.min(y,depth-y))-(prior[i]?r*2:0)
                })
                order.sort((i,j)=>distance[i]-distance[j])
                while(order.length>8 && distance[order[order.length-1]]>=0) {
                    if(prior[order.pop()])changed=true
                }
            }
            for(const i of order) {
                const {a,b}=paths[i]
                const half=(heads.itemAt(i)?.tagWidth || 110)/2
                const clamp=x=>labelX(x,half)
                const neck=root.current[i][0]
                // Keep a clear position rather than jumping back to the
                // default on every bend. Corners are the last resort.
                const important=i===root.seat || i===carrier || i===contact
                const extended=important || squad>=0
                const options=extended ? prioritySlots : slots
                // Discard obstacles outside the swept range of all candidates.
                // The furthest side slot starts six pixels beyond the head.
                const reach=(extended?2:1)*(r+15)+9
                const low=Math.min(a.y,b.y)-reach, high=Math.max(a.y,b.y)+reach
                const side=r+2*half+7
                const left=Math.min(a.x,b.x)-side, right=Math.max(a.x,b.x)+side
                const nearby=obstacles.filter(p=>p.y+p.ry>low && p.y-p.ry<high &&
                    p.x+p.rx>left && p.x-p.rx<right && p.player!==i)
                let best=Infinity, chosen
                const last=prior[i]
                for(let j=-1;j<options.length;++j) {
                    const slot=j<0 ? last : options[j]
                    if(!slot || (j>=0 && slot===last))continue
                    if(!extended && Math.abs(slot.y)>1)continue
                    const dx=slot.x*(r+half+6), dy=slot.y*(r+15)
                    const x=clamp(a.x+dx), from=clamp(b.x+dx)
                    if(Math.abs(dy)<r+9 && Math.min(Math.abs(a.x-x),Math.abs(b.x-from))<half+r+3)continue
                    const tag=sweep({x,y:a.y+dy},{x:from,y:b.y+dy},half+1,9)
                    if(tag.y<tag.ry || tag.y>depth-tag.ry)continue
                    const hit=p=>Math.abs(p.x-tag.x)<tag.rx+p.rx && Math.abs(p.y-tag.y)<tag.ry+p.ry
                    if(used.some(hit))continue
                    let cost=0
                    for(let k=1;k<neck.length && k<6;++k) {
                        const px=(neck[k]%w)*scaleX, py=Math.floor(neck[k]/w)*scaleY
                        if(Math.abs((tall?span-py:px)-tag.x)<tag.rx+3 &&
                           Math.abs((tall?px:py)-tag.y)<tag.ry+3) {cost=1;break}
                    }
                    if(Math.abs(slot.y)>1)cost+=2
                    // Prefer a plate directly above or below my head, even across a thin tail.
                    if(i===root.seat && Math.abs(x-a.x)>r)cost+=2
                    for(const p of nearby) {
                        if(hit(p)) {
                            const covered=Math.abs(p.x-tag.x)<tag.rx && Math.abs(p.y-tag.y)<tag.ry
                            cost+=p.fruit ? 4 : covered ? (p.course ? 12 : 7) : 4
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
                    // Paint the rail and its reflection together once. No
                    // luminous dots in the field that could pass for food.
                    for(const vertical of [false,true]) {
                        c.save()
                        if(vertical){c.translate(0,h);c.rotate(-Math.PI/2)}
                        const span=vertical?h:w
                        const rim=c.createLinearGradient(0,0,0,54)
                        rim.addColorStop(0,side?"#836d45bd":"#8030c9d8")
                        rim.addColorStop(1,"#00132441")
                        c.fillStyle=rim;c.fillRect(0,0,span,54)
                        for(let i=0;i<span;i+=90) {
                            Scenery.polygon(c,"#142039",[i,0,i+90,0,i+81,10,i+9,10])
                            Scenery.polygon(c,ink,[i+3,1,i+88,1,i+80,6,i+10,6])
                            Scenery.line(c,i+20,2,i+69,2,1.8,"#a4ffffff")
                            Scenery.line(c,i+11,13,i+79,13,1,"#6282b2cf")
                        }
                        c.restore()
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
            readonly property bool bonus:root.fruitScores && !!root.d.gold?.length
            visible:!!links.length || bonus
            // Only fields actually drawn here may invalidate this texture.
            readonly property string snapshot:visible ? [links.join(";"),(root.d.gold||[]).join(",")].join("|") : ""
            onSnapshotChanged:if(visible)requestPaint()
            onPaint: {
                if(!visible) return
                const c=terrain.beginFrame()
                for(const [x,y,xx,yy] of terrain.links) {
                    c.strokeStyle="#b9f4dc";c.lineWidth=5;c.beginPath();c.moveTo(x,y);c.lineTo(xx,yy);c.stroke()
                }
                if(!bonus)return
                const [cx,cy]=root.d.gold,w=root.arenaW,h=root.arenaH
                // The arena wraps on both axes, including the scoring radius.
                for(let x=cx-w;x<=cx+w;x+=w) {
                    if(x+95<0 || x-95>w)continue
                    for(let y=cy-h;y<=cy+h;y+=h) {
                        if(y+95<0 || y-95>h)continue
                        terrain.dot(c,x,y,95,"#42ffb02c")
                        c.lineWidth=2.5*root.arenaW/field.width
                        c.strokeStyle="#ffe080"
                        c.stroke()
                    }
                }
            }
            // The retained layer already faces the screen on a rotated phone.
            Text {
                objectName:"trailDouble"
                visible:terrain.bonus
                readonly property real unit:field.width/root.arenaW
                readonly property real cx:(root.tall?root.arenaH-(root.d.gold?.[1]||0):root.d.gold?.[0]||0)*unit
                readonly property real cy:(root.d.gold?.[root.tall?0:1]||0)*unit
                x:Math.max(1,Math.min(parent.width-width-1,cx-width/2))
                y:cy+(cy>parent.height/2?-95:95)*unit-height/2
                text:"×2";color:"#30200d";font.bold:true;font.pixelSize:14
                width:30;height:18
                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                Rectangle { anchors.fill:parent;radius:height/2;color:"#ffe080";z:-1 }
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
                kind:item.kind
                width:field.pickupSizes[kind];height:width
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
                height:width;radius:width/2;z:.75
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
            property int source:0
            property real bearing: NaN
            Item {
                // The approach is board-space decoration. Keep it below
                // portraits and readable names, even on a rotated arena.
                parent:field; x:fracture.x; y:fracture.y; z:.9
                visible: fractureMark.running && isFinite(fracture.bearing)
                opacity:fracture.opacity
                rotation: visible ? fracture.bearing : 0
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
            }
        }
        SceneTrails {
            id: bodies
            width: root.arenaW; height: root.arenaH
            transformOrigin: Item.TopLeft
            scale: field.width/root.arenaW
            time: root.fraction
        }
        Loader {
            active:root.mode==="baton" && root.d.token?.[2]<0
            x:(root.d.token?.[0]||0)*field.width/root.arenaW-width/2
            y:(root.d.token?.[1]||0)*field.height/root.arenaH-height/2
            rotation:-field.rotation
            sourceComponent: ArcadeToken.RelayMark { remaining:0 }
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
                onCrashesChanged:if(crashes>0 && root.old[index] && crashes>root.old[index][3]) {
                    crash.at=root.current[index][0][0]
                    crash.restart()
                }
                ArcadeBurst {
                    id:crash
                    // Leave the impact behind as both runners move on.
                    property int at:0
                    parent:field; z:.8
                    x:at%root.arenaW*field.width/root.arenaW-width/2
                    y:Math.floor(at/root.arenaW)*field.height/root.arenaH-height/2
                    width:field.headSize*4.8;height:width;ink:"#ff764d"
                }
                Rectangle {
                    visible:head.index===root.seat
                    z:-1;anchors.fill:parent;anchors.margins:-6;radius:width/2
                    color:"#50fff193";border.color:"#fffcca";border.width:2
                }
                required property int index
                // This entire field steers, including the moving portraits.
                // Crossing the pointer must not select a player or dim a tail.
                pane: root.pane; seat: index
                readonly property int side:player.team ?? -1
                readonly property bool ally:root.squad>=0 && side===root.squad
                Accessible.description:root.squad>=0 && side>=0 ? root.arcade.teamName(side) : ""
                z:index===root.seat ? 3 : holder || field.contact===index ? 2 : 1
                readonly property bool holder:root.d.token?.[2]===index
                readonly property real tagWidth:Math.min(root.runnerCount>8 && index!==root.seat ? field.tagLimit : 110,
                                                        label.implicitWidth+10+(holder?22:0))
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
                        // The rim acknowledges input locally. The arrow remains
                        // the actual course, including turns shared by a pair.
                        SceneCanvas {
                            objectName:"trailSteer"
                            width:parent.width+18; height:width; anchors.centerIn:parent
                            rotation:root.heading*180/Math.PI-root.course
                            opacity:steerHint.running ? 1 : 0
                            visible:opacity>0
                            Behavior on opacity {
                                enabled:targetValue===0
                                NumberAnimation { duration:140 }
                            }
                            onPaint: {
                                const c=getContext("2d"), r=width/2
                                c.reset();c.beginPath();c.arc(r,r,r-3,-.74,.74)
                                c.lineCap="round";c.lineWidth=6;c.strokeStyle="#091327";c.stroke()
                                c.lineWidth=3.5;c.strokeStyle="#fff582";c.stroke()
                            }
                        }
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
                    border.color: Info.color(head.side)
                    color: "transparent"; radius: width/2
                }
                Loader {
                    active: head.index===root.seat && plate.visible
                    z: -2
                    sourceComponent: Rectangle {
                        objectName: "trailNameLink"
                        readonly property real dx: Math.max(plate.x+5,Math.min(plate.x+plate.width-5,head.width/2))-head.width/2
                        readonly property real dy: Math.max(plate.y+4,Math.min(plate.y+plate.height-4,head.height/2))-head.height/2
                        x: head.width/2; y: head.height/2-height/2
                        width: Math.hypot(dx,dy); height: 4
                        transformOrigin: Item.Left
                        rotation: Math.atan2(dy,dx)*180/Math.PI
                        color: "#fff582"; border.color: "#30213d"
                    }
                }
                Rectangle {
                    id: plate
                    readonly property real centerX:!visible ? 0 : root.tall?field.height-head.y-head.height/2:head.x+head.width/2
                    readonly property var slot:field.labelSide[head.index]
                    readonly property real dx:(slot?.x||0)*(head.width/2+width/2+6)
                    x:(head.width-width)/2+field.labelX(centerX+dx,width/2)-centerX
                    visible:!!slot || head.holder
                    readonly property real centerY:!visible || slot ? 0 : root.tall?head.x+head.width/2:head.y+head.height/2
                    y:(head.height-height)/2+(slot?.y ?? (centerY<40?1:-1))*(head.height/2+15)
                    border.color: head.index===root.seat ? "#fffcca" : "#ffb79b"
                    border.width: head.index===root.seat ? 2 : field.contact===head.index ? 1 : 0
                    radius: 7; width:head.tagWidth; height: 17
                    // A light nameplate distinguishes a teammate even when
                    // the player colours are hard to tell apart.
                    color: head.ally ? points.color : head.index===root.seat ? "#fff582" : "#d60c1127"
                    Loader {
                        id:flag
                        active:head.holder
                        x:-1; anchors.verticalCenter:parent.verticalCenter
                        width:active ? 22 : 0; height:width
                        sourceComponent:ArcadeToken.RelayMark {
                            objectName:"relayGrip"
                            carrier:head.name
                            remaining:root.d.grip || 0
                        }
                    }
                    Text { id: label; objectName: "snakeName_"+head.index; anchors.verticalCenter:parent.verticalCenter
                        x:flag.width+3; width:parent.width-6-flag.width
                        text:Info.fieldName(head.player,root.pane.players)
                        Accessible.name:head.name
                        textFormat: Text.PlainText; elide: Text.ElideMiddle; font.bold: true; font.pixelSize: 11
                        color: head.ally || head.index===root.seat ? "#0c1127" : Info.playerColor(head.index) }
                }
            }
        }
        MouseArea {
            // Extend steering into the margins. The score row keeps its own controls.
            anchors.centerIn: parent
            width:field.span; height:field.depth
            onPressed: mouse=>{root.forceActiveFocus();root.aim(x+mouse.x,y+mouse.y)}
            onPositionChanged: mouse=>{if(pressed)root.aim(x+mouse.x,y+mouse.y)}
        }
    }
    Rectangle {
        anchors.top:parent.top;anchors.horizontalCenter:parent.horizontalCenter
        width:parent.width*.95;height:5;radius:3;color:"#6114273b"
        Rectangle {
            height:parent.height;radius:3
            width:parent.width*Math.min(1,(root.d.seconds||0)/Math.max(1,root.game.duration||120))
            color:root.d.seconds<=15?"#ff704c":"#ffc953"
            Behavior on width {NumberAnimation{duration:500}}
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
            visible:!fractureMark.running
            objectName:"trailScore"
            readonly property string rule:root.mode==="classic" ? qsTranslate("ArcadePane","Points") : Info.variantName(root.mode,"trail")
            readonly property string title:root.squad>=0 ? root.arcade.teamName(root.squad) : rule
            readonly property var standings:root.arcade.teamScores || (root.game.players||[]).map(p=>p.score)
            readonly property int total:standings[root.arcade.teamScores?root.game.sides[root.seat]:root.seat]||0
            text:(implicitText.implicitWidth<=width-leftPadding ? title+" " : "")+total
            color:root.squad>=0 ? Info.color(root.squad) : root.mode==="territory" ? Info.playerColor(root.seat) : "#ffe279"
            font.bold:true; font.pixelSize:14
            Layout.fillWidth:true
            Layout.minimumWidth:leftPadding+totalWidth.implicitWidth
            horizontalAlignment:Text.AlignHCenter
            Accessible.name:(root.squad>=0 ? rule+" · " : "")+title+" "+total
            leftPadding:19
            Glyph {
                anchors.verticalCenter:parent.verticalCenter
                x:Math.max(0,(points.width-points.leftPadding-points.contentWidth)/2)
                width:16;height:16;color:points.color;symbol:root.squad>=0 ? "flag" : "arcade-"+root.mode
            }
            Text {
                anchors.horizontalCenter:parent.horizontalCenter
                visible:root.feedbackPhase<1
                text:root.delta; font.bold:true; font.pixelSize:16
                style:Text.Outline; styleColor:"#160c25"; color:"#ffe275"
                opacity:Math.min(1,(1-root.feedbackPhase)*2)
                y:-height-(5*root.feedbackPhase)
            }
            Text { id:totalWidth; visible:false; font:points.font; text:points.total }
            Text { id:implicitText; visible:false; font:points.font; text:points.title+" "+points.total }
        }
        // Keep the contact on the board, but give its cause the score slot.
        // A tight pack can cover both a floating portrait and the length loss.
        Item {
            Layout.fillWidth:true
            Layout.preferredHeight:28
            visible:fractureMark.running
            RowLayout {
                anchors.centerIn:parent
                width:Math.min(parent.width,implicitWidth)
                spacing:4
                Loader {
                    active:fractureMark.running && fracture.source%16!==root.seat
                    visible:active
                    Layout.preferredWidth:25;Layout.preferredHeight:25
                    sourceComponent:ArcadeAvatar {
                        objectName:"trailCollisionOwner"
                        pane:root.pane;seat:fracture.source%16
                    }
                }
                Text {
                    objectName:"trailCause"
                    readonly property var runner:root.pane.players[fracture.source%16]
                    text:fracture.source===root.seat ? "↻" : Info.fieldName(runner,root.pane.players)
                    Accessible.name:runner?.name || ""
                    textFormat:Text.PlainText
                    Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight
                    color:Info.playerColor(fracture.source%16);font.bold:true;font.pixelSize:13
                }
                ArcadeToken.Pickup {
                    visible:fracture.blocked;kind:3
                    Layout.preferredWidth:25;Layout.preferredHeight:25
                }
                Text {
                    objectName:"trailLoss"
                    visible:!!text
                    text:fracture.loss;color:"#ffb79b";font.bold:true;font.pixelSize:17
                }
            }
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
            visible:!fractureMark.running || root.width>=440
            readonly property int rank:Info.rank(points.standings,points.total)
            text:"#"+rank+"/"+points.standings.length
            color:rank===1?"#ffdf76":"#fafaff";font.bold:true; font.pixelSize:13
        }
        Glyph {
            visible:root.mode==="baton" && root.d.token?.[2]===root.seat
            symbol:"arcade-baton";color:"#ffe279";description:points.rule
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
