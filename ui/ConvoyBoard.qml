pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ConvoyArt.js" as Art
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    objectName: "convoyBoard"
    readonly property alias camera: ocean
    readonly property bool setup: d.wave===0
    readonly property bool flank: setup && lowLandscape
    readonly property bool narrowDock: flank && width<440
    readonly property bool locked: !!(d.ready & (1<<seat)) || !d.stats?.[seat]?.[0] || !!d.resolving
    readonly property var fleet: d.fleets?.[seat] || []
    readonly property var names: [qsTranslate("GamePane","Fire"),qsTr("Sonar"),qsTr("Shield"),qsTr("Decoy")]
    readonly property var signs: ["fire","sonar","defense","decoy"]
    readonly property var hues: ["#ffd285","#70f7dc","#8fc5ff","#f9a1cd"]
    readonly property int count: game.capacity || 2
    readonly property int side: game.sides?.[seat] ?? 0
    property int slot: 0
    property bool vertical: false
    property int kind: 0
    property int target: -1
    property int cell: -1
    readonly property bool aiming: cell>=0 && !locked && target>=0 && target<count
    readonly property bool legalAim: aiming && canOrder(target,cell)
    readonly property bool portrait: ocean.width<ocean.height
    // A single chart. Wide duels and narrow 3v3s turn the strait by 90 degrees.
    readonly property bool sideways: !setup && (count===2 && !portrait || (count===6 || count===10) && portrait)
    readonly property int across: setup ? 1 : sideways ? 2 : portrait && count>=8 && count%4===0 ? count/4 : count/2
    readonly property int down: setup ? 1 : count/across
    readonly property int offset: count===4 && !setup && !portrait ? Math.min(9,Math.floor(ocean.width/Math.max(1,ocean.height)*7-6)) : 0
    readonly property int cols: 9*across+(sideways?3:offset)
    readonly property int rows: 11*down+(setup || sideways ? 0 : 3)
    readonly property real u: Math.max(1,Math.min((ocean.width-10)/cols,(ocean.height-4)/rows))
    // Use the same detail tier at berth and during recoil.
    readonly property int hullUnit: u*ocean.zoom>56 ? 80 : 40
    readonly property real box: 9*u
    readonly property real header: Math.min(31,u*1.94)
    readonly property real leftEdge: (ocean.width-cols*u)/2
    readonly property real topEdge: (ocean.height-rows*u)/2
    readonly property bool pingBusy: !!d.echoes?.length || !!d.orders?.some(o=>o[1]===1)
    function tile(i) {
        if (setup) return Qt.point(0,2)
        const rank=Math.floor(i/2)
        if (sideways) return Qt.point(friendly(i)?0:12,rank*11+2)
        const band=Math.floor(rank/across)
        return Qt.point(9*(rank%across)+(friendly(i)?0:offset),friendly(i) ? rows-11*(band+1) : 11*band+2)
    }
    readonly property bool effectRunning: volleyAnimation.running
    property real time: 1
    property int seen: -1
    property bool wasResolving: false
    property var oldMarks: []
    // Resolve locally from a single host snapshot. Only the flight is exclusive.
    // The smoke and splash may trail into the next launch.
    property int shots:0
    readonly property int spacing:600
    readonly property int travel:shots>1?540:790
    readonly property int wake:710
    readonly property int duration:travel+wake+spacing*Math.max(0,shots-1)
    readonly property int flightSlots: Math.ceil((travel+wake)/spacing)
    readonly property real elapsed:time*duration
    // The animation, sound and score use the same moment of contact.
    readonly property real interception: .78
    readonly property int arrived: {
        if(!effectRunning || shots===0)return shots
        const i=Math.min(shots-1,Math.floor(elapsed/spacing))
        const distance=d.volley?.[i]?.[3]===3 ? interception : 1
        return elapsed-i*spacing>=travel*distance ? i+1 : i
    }
    readonly property int activeShot:effectRunning ? Math.min(shots-1,Math.floor(elapsed/spacing)) : -1
    readonly property var launch:d.volley?.[activeShot] || []
    onArrivedChanged: if(effectRunning && d.resolving && arrived>0 && arrived<=d.volley.length) {
        const shot=d.volley[arrived-1],hit=shot[3]
        const local=shot[0]===seat || shot[1]===seat || d.covers?.some(c=>c[0]===arrived-1 && c[1]===seat)
        if(local || hit===2 || shot[5]===seat) {
            const dest=point(shot[1],shot[2])
            cueAt(hit===3?"game-ward":hit===4?"game-melt":
                hit===2?"game-rigging":hit===1?(shot[1]===seat?"game-trap":"game-fire"):"game-reef",
                waterSurface,dest.x,dest.y,!local && shot[5]!==seat)
        }
    }
    // This is a contact density, not a hit guarantee. A decoy returns a signal too.
    readonly property string density: {
        if(!legalAim || setup || kind!==0)return ""
        const scan=d.echoes.find(v=>v[1]===target && cells(v[2],1).includes(cell))
        if(!scan)return ""
        if(scan[4] && scan[0]!==seat && scan[3])return "   ◎ → "+names[0]
        const open=cells(scan[2],1).filter(q=>sea(target,q) && d.marks[target][q]==="0").length
        return open ? "   ◎ "+scan[3]+"/"+open : ""
    }
    readonly property var marks: {
        const volley=d.volley||[]
        if(!d.resolving || arrived>=volley.length || oldMarks.length!==count)return d.marks||[]
        const shown=oldMarks.slice()
        for(let i=0;i<arrived;++i) {
            const [,who,p,hit]=volley[i]
            if(hit>2)continue
            const row=shown[who]
            shown[who]=row.slice(0,p)+d.marks[who][p]+row.slice(p+1)
        }
        return shown
    }
    // Reconstruct every hull in one pass. A new volley can have fewer shots
    // than the previous one, so only index the current snapshot.
    readonly property var health: {
        const hp=(d.stats||[]).map(s=>s[0]), volley=d.volley||[]
        if(d.resolving) for(let i=arrived;i<volley.length;++i) {
            const shot=volley[i]
            if(shot[3]===1 || shot[3]===2) ++hp[shot[1]]
        }
        return hp
    }
    function afloat(i,ship) {
        const trail=marks[i] || ""
        for(let j=0;j<(ship[0]===0?3:2);++j)
            if(trail[ship[1]+j*ship[2]]!=="2")return true
        return false
    }
    // Spending happens at launch. Loss of a module is only visible at hull impact.
    readonly property var charges: {
        if(!d.resolving || arrived>=shots)return d.charges || []
        const available=[0,0,0,0]
        for(const ship of fleet)if(afloat(seat,ship))available[ship[3]]+=ship[4]
        return available
    }
    function friendly(i) { return game.sides?.[i]===side }
    function plateBelow(i) { return !setup && !sideways && friendly(i) }
    function plateHeight(zoom) { return Math.min(27,u*zoom*1.86) }
    function ink(i) { return Info.color(game.sides?.[i] ?? 0) }
    function sea(i,p) { return p>=0 && p<81 && !!(d.water?.[i]?.[Math.floor(p/9)] & (1<<(p%9))) }
    function hull(i,p) {
        return d.fleets[i].findIndex(s=>p>=s[1] && (p-s[1])%s[2]===0 && (p-s[1])/s[2]<(s[0]===0?3:2))
    }
    function pos(i) {
        const a=tile(i)
        return Qt.point(leftEdge+a.x*u,topEdge+a.y*u)
    }
    function point(i,p) {
        const a=pos(i)
        return Qt.point(a.x+(p%9+.5)*u,a.y+(Math.floor(p/9)+.5)*u)
    }
    function pick(s) { slot=s; vertical=fleet[s][2]===9; cell=-1 }
    function frameBasin(i) {
        ocean.manualView=false
        ocean.captain=i
        ocean.frame(true)
    }
    function fits(p) {
        const length=slot===0?3:2
        if(!vertical && p%9+length>9)return false
        for(let i=0;i<length;i++){
            const q=p+i*(vertical?9:1)
            if(!sea(seat,q) || (hull(seat,q)>=0 && hull(seat,q)!==slot))return false
        }
        return true
    }
    function canOrder(i,p) {
        if (locked || !sea(i,p)) return false
        if (setup) {
            const s=hull(i,p)
            return s>=0 && s!==slot || fits(p)
        }
        if (!d.stats[i][0] || friendly(i)!==(kind>=2)) return false
        if (kind===3 && (hull(i,p)>=0 || d.marks[i][p]!=="0")) return false
        if (d.orders.concat(d.buoys).some(b=>b[1]===kind && b[2]===i && b[3]===p))return false
        return kind>=2 || cells(p,kind).some(q=>sea(i,q) && d.marks[i][q]==="0")
    }
    function locate(i,p) {
        if (!canOrder(i,p)) return
        if (setup) {
            const s=hull(i,p)
            if(s>=0 && s!==slot)pick(s)
            else play({op:"place",slot:slot,cell:p,vertical:vertical})
        } else play({op:"order",kind:kind,target:i,cell:p,wave:d.wave})
    }
    function cells(p,k) {
        if(k===0)return [p]
        const r=k===3?2:1, out=[]
        for(let y=-r;y<=r;y++)for(let x=-r;x<=r;x++){
            const col=p%9+x,row=Math.floor(p/9)+y
            if(col>=0 && col<9 && row>=0 && row<9 && (k!==1 || !x || !y))out.push(row*9+col)
        }
        return out
    }
    function dispatch() {
        if(locked)return
        if(setup)play({op:"ready"})
    }
    onDChanged: {
        if(!d.fleets || seat<0 || !ocean)return
        // Resolve timing from the incoming snapshot before starting the animation.
        // Dependent bindings can still reflect the previous volley in this handler.
        shots=d.volley.length
        if(seen<0 && setup && fleet.length)pick(0)
        if(seen!==d.wave) {cell=-1;kind=0;ocean.frame(false)}
        if(kind===1 && pingBusy && !locked){kind=0;cell=-1}
        if(locked)cell=-1
        // A chat refresh can repeat the settled snapshot after the wake fades.
        // Only a transition out of aiming is a new salvo.
        if(d.resolving && !wasResolving && seen===d.wave) {
            ocean.frame(false)
            if(visible) {
                time=0
                volleyAnimation.restart()
                cue(shots?"game-tower":"game-phase")
            }
        }
        if(!d.resolving) { volleyAnimation.stop();time=1;oldMarks=d.marks }
        seen=d.wave
        wasResolving=d.resolving
    }
    onVisibleChanged: if(!visible){volleyAnimation.stop();time=1}
    NumberAnimation {id:volleyAnimation;target:root;property:"time";from:0;to:1;duration:root.duration}
    Rectangle { anchors.fill: parent; color:"#081e30" }
    ArcadeViewport {
        id: ocean
        gameId: "convoy"
        anchors {
            top:status.bottom; left:parent.left; right:parent.right
            leftMargin: root.flank ? modules.width+4 : 0
            rightMargin: root.flank ? dock.width : 0
            bottom: root.flank ? parent.bottom : root.setup ? modules.top : dock.top
            topMargin: root.setup && root.count>2 ? 36 : 0
        }
        detailZoom: Math.max(1.15,Math.min(width/(root.box+6),height/(root.box+root.header+6)))
        // A basin can move to another row when the strait rotates.
        property int captain: -1
        startClose: captain>=0
        onEnlargedChanged: if (!enlarged) captain=-1
        onManualViewChanged: if (manualView) captain=-1
        home: {
            const a=root.pos(startClose ? captain : root.seat)
            // The plate stays at screen scale. Include it on the same side as the tap target.
            const label=startClose ? (root.plateHeight(detailZoom)+1)/detailZoom : 0
            const middle=a.y+(root.box+(root.plateBelow(captain) ? label : -label))/2
            return Qt.point((a.x+root.box/2)/Math.max(1,width),middle/Math.max(1,height))
        }
    }
    ArcadeViewport.Surface {
        id:waterSurface
        camera: ocean
        // Bake one continuous shoreline only on layout, deployment or season changes.
        SceneCanvas {
            id: terrain
            readonly property real resolution: Math.max(.1,Math.min(2,1550/Math.max(1,parent.width,parent.height)))
            width:Math.ceil(parent.width*resolution); height:Math.ceil(parent.height*resolution)
            scale:1/resolution;transformOrigin: Item.TopLeft
            readonly property string key: JSON.stringify([root.d.water,root.setup,root.sideways,root.across,root.seat,sky.seed,sky.season])
            onKeyChanged:requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                if(width<2 || height<2 || !root.d.water?.length)return
                const c=getContext("2d"); c.reset();c.scale(resolution,resolution)
                Art.sea(c,parent.width,parent.height,sky.seed,sky.season)
                const sectors=[]
                for (let i=0;i<root.count;i++) {
                    if(root.setup && i!==root.seat)continue
                    const a=root.tile(i)
                    sectors.push({x:a.x,y:a.y,rows:root.d.water[i],ally:root.friendly(i)})
                }
                Art.chart(c,root.leftEdge,root.topEdge,root.u,root.cols,root.rows,
                          sectors,root.sideways,sky.seed,sky.season)
            }
        }
        // A single movable hull sits under the chart's damage marks. All other
        // vessels remain baked into their own sector, including during a volley.
        Item {
            id: battery
            visible:salvo.slot>=0
            readonly property var hull:visible ? root.d.fleets?.[salvo.captain]?.[salvo.slot] : null
            readonly property bool vertical:hull?.[2]===9
            readonly property real offset:hull?.[0]===0 ? 0 : root.u/2
            x:salvo.x-(vertical?0:offset)
            y:salvo.y-(vertical?offset:0)
            SceneCanvas {
                objectName:"convoyHull_"+salvo.captain+"_"+salvo.slot
                readonly property int kind:battery.hull?.[0]??0
                readonly property string tint:root.ink(salvo.captain)
                width:3*root.hullUnit;height:1.1*root.hullUnit;scale:root.u/root.hullUnit
                x:-width/2-salvo.kick*salvo.dx
                y:-height/2-salvo.kick*salvo.dy
                rotation:battery.vertical?90:0
                onKindChanged:requestPaint()
                onTintChanged:requestPaint()
                onVisibleChanged:if(visible)requestPaint()
                onPaint: {
                    const c=getContext("2d");c.reset()
                    Art.ship(c,width/2,height/2,root.hullUnit,kind,false,tint)
                }
            }
        }
        Repeater {
            model: root.setup ? 1 : root.count
            ArcadeBoard.DirectionSurface {
                id: zone
                required property int index
                readonly property int who: root.setup ? root.seat : index
                readonly property point start: root.pos(who)
                readonly property bool ally: root.friendly(who)
                readonly property string tint: root.ink(who)
                readonly property int hp: root.health[who] ?? 0
                readonly property var hulls: root.d.fleets?.[who] || []
                readonly property string trail: root.marks[who] || ""
                readonly property bool inRange: !root.locked && hp>0 && (root.setup || (root.kind>=2)===ally)
                objectName:"convoySea_"+who
                x:start.x; y:start.y; width:root.box; height:width
                opacity: root.emphasis(who)*(hp || root.effectRunning ? 1 : .45)
                SceneCanvas {
                    id: chart
                    // Fixed resolution tiers keep a pinch from repainting all
                    // twelve sectors on every change of scale.
                    width:zone.width*ocean.zoom<150 ? 216
                        : root.hullUnit>40 && zone.hulls.length && ocean.inView(zone.x,zone.y,zone.width)
                          ? 9*root.hullUnit : 360
                    height:width;scale:zone.width/width;transformOrigin: Item.TopLeft
                    // A change on a different coast must not repaint this sector.
                    readonly property var plans: (root.d.orders||[]).filter(o=>o[2]===zone.who)
                    readonly property var guards: root.arrived===root.shots ? (root.d.buoys||[]).filter(b=>b[2]===zone.who) : []
                    readonly property var echoes: root.arrived===root.shots ? (root.d.echoes||[]).filter(e=>e[1]===zone.who) : []
                    readonly property int firing:zone.who===salvo.captain ? salvo.slot : -1
                    readonly property string key: JSON.stringify([zone.hulls,zone.trail,zone.tint,firing,
                            root.setup ? root.slot : -1,plans,guards,echoes])
                    onKeyChanged:requestPaint()
                    onPaint: {
                        const c=getContext("2d"); c.reset();c.scale(width/360,width/360)
                        function ring(p,span,ink,fill) {
                            c.beginPath(); c.arc(p%9*40+20,Math.floor(p/9)*40+20,span,0,2*Math.PI)
                            if(fill){c.fillStyle=fill;c.fill()}
                            c.lineWidth=2;c.strokeStyle=ink;c.stroke()
                        }
                        function block(p,ink,fill) {
                            const x=p%9*40,y=Math.floor(p/9)*40
                            c.fillStyle=fill;c.fillRect(x+1,y+1,38,38)
                            c.strokeStyle=ink;c.lineWidth=1.6;c.strokeRect(x+1,y+1,38,38)
                        }
                        for (let j=0;j<zone.hulls.length;++j) {
                            if(j===chart.firing)continue
                            const [k,p,step]=zone.hulls[j],v=step===9,offset=k===0?40:20
                            let alive=false
                            for(let t=0;t<(k===0?3:2);t++){
                                const q=p+t*step
                                if(zone.trail[q]!=="2")alive=true
                                if(root.setup && j===root.slot)block(q,"#ffe2a1","rgba(255,221,115,.20)")
                            }
                            c.globalAlpha=alive ? 1 : .32
                            Art.ship(c,p%9*40+20+(v?0:offset),Math.floor(p/9)*40+20+(v?offset:0),40,k,v,zone.tint)
                            c.globalAlpha=1
                        }
                        for(let p=0;p<zone.trail.length;++p) {
                            if(zone.trail[p]==="1")ring(p,4,"#9fbacb","#184065")
                            if(zone.trail[p]==="3") {
                                ring(p,10,"#ffc879","#704632")
                                ring(p,3,"#ffe8b3","#ffe8b3")
                            }
                            if(zone.trail[p]!=="2")continue
                            const x=p%9*40+20,y=Math.floor(p/9)*40+20
                            ring(p,14,"#ffab75","#ac3a34")
                            c.strokeStyle="#fff0b0";c.lineWidth=4;c.beginPath()
                            c.moveTo(x-6,y-6);c.lineTo(x+6,y+6);c.moveTo(x-6,y+6);c.lineTo(x+6,y-6);c.stroke()
                        }
                        if(root.arrived===root.shots) {
                            for (const [s,t,p,hits] of chart.echoes) {
                                const x=p%9*40+20, y=Math.floor(p/9)*40+20
                                const ink=hits?"#6ffde1":"#b3c8d6"
                                for(const q of root.cells(p,1)) if(root.sea(t,q))
                                    block(q,ink,"rgba(98,249,230,.16)")
                                ring(p,16,ink,"#103046");c.fillStyle=ink;c.textAlign="center";c.font="bold 22px sans-serif"
                                c.fillText(String(hits),x,y+8)
                            }
                            for (const [s,k,t,p] of chart.guards) {
                                for(const q of root.cells(p,k)) if(root.sea(t,q))
                                    block(q,k===2?"rgba(144,193,245,.38)":"rgba(244,158,198,.32)",
                                            k===2?"rgba(126,182,251,.12)":"rgba(241,147,198,.08)")
                                ring(p,13,root.hues[k],"#143352")
                                Info.mark(c,root.signs[k],p%9*40+20,Math.floor(p/9)*40+20,21,root.hues[k])
                                c.textAlign="center"
                                // One interception remains, regardless of the wave.
                                c.fillStyle="#fff6ca";c.font="bold 16px sans-serif"
                                c.fillText("1",p%9*40+34,Math.floor(p/9)*40+38)
                            }
                        }
                        for(const [s,k,t,p] of chart.plans) {
                            if(k===1) for(const q of root.cells(p,1)) if(root.sea(t,q))
                                block(q,root.hues[1],"rgba(89,241,207,.30)")
                            ring(p,16,Info.playerColor(s),"#113549")
                            Info.mark(c,root.signs[k],p%9*40+20,Math.floor(p/9)*40+20,24,root.hues[k])
                        }
                    }
                }
                Repeater {
                    model: zone.hulls.length
                    Item {
                        id: damage
                        required property int index
                        readonly property var hull:zone.hulls[index]
                        readonly property int length:hull?.[0]===0 ? 3 : 2
                        readonly property int hits:Array.from({length:length},(_,i)=>(hull?.[1]??0)+i*(hull?.[2]??1))
                            .filter(p=>zone.trail[p]==="2").length
                        readonly property bool down:hits===length
                        visible:hits>0
                        width:root.u*1.1; height:width
                        x:((hull?.[1]??0)%9+.5+(hull?.[2]===1 ? (length-1)/2 : 0))*root.u-width/2
                        y:(Math.floor((hull?.[1]??0)/9)+.5+(hull?.[2]===9 ? (length-1)/2 : 0))*root.u-height/2
                        z:1
                        SceneMotion.Blaze {
                            objectName:"convoyBlaze_"+zone.who+"_"+damage.index
                            sourceIndex:zone.who*3+damage.index;anchors.centerIn:parent;clock:sky
                            width:Math.max(15,damage.width);visible:damage.visible && !damage.down
                            severe:damage.hits>1
                        }
                        Rectangle {
                            anchors.centerIn:parent;visible:damage.down
                            width:damage.width*(visible ? .7+sky.phase(2300)*.7 : 0);height:width*.56
                            radius:height/2;opacity:visible ? .5*(1-sky.phase(2300)) : 0
                            color:"transparent";border.color:"#d7eeff"
                        }
                    }
                }
                activeFocusOnTab:inRange || activeFocus
                Accessible.role:Accessible.Table
                Accessible.name:root.pane.players[who]?.name || ""
                Accessible.description:root.aiming && root.target===who ? statusText.text : ""
                function aimAt(p) {
                    root.target=who
                    root.cell=p
                    ocean.reveal(root.point(who,p),root.u)
                }
                onActiveFocusChanged: {
                    if(activeFocus && inRange)aimAt(40)
                    else if(root.target===who)root.cell=-1
                }
                onStep:(dx,dy)=>{
                    if(!inRange || !visible)return
                    const p=root.target===who && root.aiming ? root.cell : 40
                    const x=p%9+dx, y=Math.floor(p/9)+dy
                    if(x>=0 && x<9 && y>=0 && y<9)aimAt(y*9+x)
                }
                function confirm() {
                    if(!inRange || !visible)return
                    if(root.target!==who || !root.aiming)aimAt(40)
                    else root.locate(who,root.cell)
                }
                Accessible.onPressAction: confirm()
                Keys.onPressed: event=>{
                    if(!inRange)return
                    if(event.key===Qt.Key_Home)aimAt(40)
                    else if(event.key===Qt.Key_Escape)root.cell=-1
                    else if(event.key===Qt.Key_Return || event.key===Qt.Key_Enter || event.key===Qt.Key_Space) {
                        if(!event.isAutoRepeat)confirm()
                    } else if(!arrow(event.key))return
                    event.accepted=true
                }
                function cellAt(pos) {
                    const x=Math.floor(pos.x/root.u), y=Math.floor(pos.y/root.u)
                    return x>=0 && x<9 && y>=0 && y<9 ? y*9+x : -1
                }
                function preview(pos) {
                    if(root.locked || ocean.moving)return
                    root.target=who
                    root.cell=cellAt(pos)
                }
                HoverHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
                    readonly property point pos: point.position
                    onPosChanged: if(hovered && !tap.pressed)zone.preview(pos)
                    onHoveredChanged: if(!hovered && !tap.pressed && root.target===zone.who)root.cell=-1
                }
                TapHandler {
                    id: tap
                    // A drag, long press or a changed team order must never fire a different weapon.
                    property int wave: -1
                    property int action: -1
                    onPressedChanged: {
                        if(pressed) {
                            wave=root.locked || ocean.moving ? -1 : root.d.wave
                            action=root.kind
                            zone.preview(point.position)
                        } else if(root.target===zone.who)root.cell=-1
                    }
                    onLongPressed: {
                        wave=-1
                        root.cell=-1
                        if (!root.setup && !root.locked)root.frameBasin(zone.who)
                    }
                    onTapped: {
                        // Commit the previewed cell. Finger drift can cross a small cell before release.
                        if(wave===root.d.wave && action===root.kind)
                            root.locate(zone.who,zone.cellAt(point.pressPosition))
                    }
                }
                Rectangle {
                    id: nameplate
                    anchors.horizontalCenter:parent.horizontalCenter
                    readonly property bool below: root.plateBelow(zone.who)
                    // Spread the row into unused coast, keeping each badge over its own basin.
                    readonly property real pitch:zone.width*ocean.zoom
                    readonly property real extra:root.setup ? 0 : Math.max(0,Math.min(
                        120-pitch,(2*root.leftEdge-8)/root.across,pitch*.65/Math.max(1,root.across-1)))
                    readonly property int column:root.sideways ? (zone.ally ? 0 : 1) : Math.floor(zone.who/2)%root.across
                    anchors.horizontalCenterOffset:(column-(root.across-1)/2)*extra/ocean.zoom
                    width:Math.min(pitch+extra-4,192); height:root.plateHeight(ocean.zoom)
                    scale:1/ocean.zoom;transformOrigin: below ? Item.Top : Item.Bottom
                    y:below ? zone.height+1/ocean.zoom : -height-1/ocean.zoom; radius:height/2; color:"#dc091e2e"
                    border.width:root.aiming && root.target===zone.who ? 2 : 1
                    border.color:root.aiming && root.target===zone.who ? reticle.ink : zone.inRange ? zone.tint : "#426678"
                    TapHandler { onTapped: ocean.enlarged ? ocean.frame(false) : root.frameBasin(zone.who) }
                    ArcadeAvatar {
                        pane:root.pane; seat:zone.who; focusBoard:root
                        planning: !root.locked
                        width:parent.height; height:width; confirmed: !!(root.d.ready & (1<<zone.who))
                    }
                    Text {
                        objectName:"convoyCaptain_"+zone.who
                        x:parent.height+4; width:parent.width-x-4; height:parent.height*.74
                        horizontalAlignment:Text.AlignLeft;verticalAlignment:Text.AlignVCenter
                        readonly property var captain:root.pane.players[zone.who]
                        text:ocean.enlarged || root.setup ? captain?.name || "" : Info.fieldName(captain,root.pane.players)
                        Accessible.name:captain?.name || ""
                        textFormat:Text.PlainText
                        font.bold:true;font.pixelSize:Math.min(12,parent.height*.64)
                        fontSizeMode:Text.HorizontalFit
                        minimumPixelSize:10
                        color:zone.who===root.seat?"#ffe6a4":"#e6f4f6"; elide:Text.ElideMiddle
                    }
                    Row {
                        x:parent.height+6;y:parent.height*.73;spacing:2
                        Repeater {
                            model:7
                            Rectangle {
                                required property int index
                                width:Math.max(2,(nameplate.width-nameplate.height-28)/7)
                                height:3;radius:1.5; color:index<zone.hp ? zone.tint : "#3e505c"
                            }
                        }
                    }
                }
            }
        }
        // One pointer overlay for the entire sea. Moving it never repaints the chart.
        Item {
            id:reticle
            objectName:"convoyReticle"
            visible:root.aiming
            readonly property color ink:root.legalAim ? root.hues[root.kind] : "#ff8176"
            readonly property point center:visible ? root.point(root.target,root.cell) : Qt.point(0,0)
            // Keep strokes in screen points. A subpixel border can round down to zero before scaling.
            readonly property real pitch:root.u*ocean.zoom
            x:center.x; y:center.y; scale:1/ocean.zoom
            readonly property var area: {
                if(!visible || !root.legalAim)return []
                if(!root.setup)return root.cells(root.cell,root.kind).filter(q=>root.sea(root.target,q))
                const s=root.hull(root.target,root.cell)
                const selecting=s>=0 && s!==root.slot
                const first=selecting ? root.fleet[s][1] : root.cell
                const step=selecting ? root.fleet[s][2] : root.vertical ? 9 : 1
                return Array.from({length:(selecting?s:root.slot)===0?3:2},(_,j)=>first+j*step)
            }
            Repeater {
                model:reticle.area.length
                Rectangle {
                    required property int index
                    readonly property int modelData:reticle.area[index] ?? 0
                    x:(modelData%9-root.cell%9-.5)*reticle.pitch
                    y:(Math.floor(modelData/9)-Math.floor(root.cell/9)-.5)*reticle.pitch
                    width:reticle.pitch;height:width
                    color:Qt.alpha(reticle.ink,.22)
                    border.width:1; border.color:reticle.ink
                }
            }
            Rectangle {
                anchors.centerIn:parent
                width:Math.max(14,reticle.pitch*.85);height:width;radius:width/2
                color:"transparent";border.width:2;border.color:reticle.ink
                Rectangle {
                    anchors.centerIn:parent
                    rotation:root.legalAim ? 0 : -45
                    width:root.legalAim ? 4 : parent.width
                    height:4;radius:height/2;color:reticle.ink
                    visible:!root.legalAim || !root.d.echoes.some(v=>v[1]===root.target && v[2]===root.cell)
                }
            }
        }
        // A single broadside fits between launches. Hidden attacks carry no firing
        // cell, so no hull motion, flash or smoke can identify an enemy.
        Item {
            id: salvo
            readonly property int captain:root.launch[0] ?? -1
            readonly property int slot:captain>=0 && root.d.fleets?.[captain] ? root.hull(captain,root.launch[4]) : -1
            readonly property real age:slot>=0 ? root.elapsed-root.spacing*root.activeShot : root.spacing
            visible:age>=0 && age<root.spacing
            readonly property point start:slot>=0 ? root.point(captain,root.launch[4]) : Qt.point(0,0)
            readonly property point target:slot>=0 ? root.point(root.launch[1],root.launch[2]) : start
            readonly property real bearing:Math.atan2(target.y-start.y,target.x-start.x)
            readonly property real dx:Math.cos(bearing)
            readonly property real dy:Math.sin(bearing)
            readonly property real unit:Math.max(14,Math.min(34,root.u))
            readonly property real kick:age>=360 ? 0 :
                unit*.24*Math.min(1,age/64)*Math.pow(1-Math.max(0,age-64)/296,2)
            x:start.x;y:start.y
            SceneCanvas {
                objectName:"convoyMuzzle"
                width:90;height:56;x:0;y:-height/2;transformOrigin:Item.Left
                visible:salvo.age<270
                rotation:salvo.bearing*180/Math.PI
                opacity:visible ? Math.min(1,(270-salvo.age)/155) : 0
                scale:salvo.unit/40*(1.2-.45*salvo.age/270)
                onPaint: {
                    const c=getContext("2d");c.reset()
                    Art.oval(c,"rgba(255,156,42,.35)",23,28,30,25)
                    Art.poly(c,"#ff9637",[0,28,21,19,17,3,41,20,81,12,53,27,86,33,40,36,23,53,24,36])
                    Art.poly(c,"#fff4af",[0,28,35,21,60,27,36,34])
                    Art.oval(c,"#fffdf2",14,28,13,6)
                }
            }
            Item {
                id: plume
                objectName:"convoySmoke"
                visible:salvo.age>60
                readonly property real t:Math.max(0,(salvo.age-60)/(root.spacing-60))
                opacity:Math.min(1,t*5)*(1-t)
                Repeater {
                    model:4
                    Rectangle {
                        required property int index
                        readonly property real size:salvo.unit
                        width:size*(.3+plume.t*.6-index*.035);height:width*.87;radius:height/2
                        x:size*(salvo.dx*(.28+index*.17)+plume.t*(.15+index*.12))-width/2
                        y:size*(salvo.dy*(.28+index*.17)-plume.t*(.68+index*.21))-height/2
                        color:index%2 ? "#d0e7e5" : "#6f8796"
                        border.color:"#7dffedc9"
                    }
                }
            }
        }
        Repeater {
            // Reuse a flight only after its wake has faded. An entire team volley
            // needs at most three sets of trails, shadows and impact particles.
            model: {
                if(!root.effectRunning)return []
                const volley=root.d.volley
                const lanes=Array.from({length:Math.min(volley.length,root.flightSlots)},()=>[])
                volley.forEach((shot,i)=>lanes[i%lanes.length].push(shot))
                return lanes
            }
            Item {
                id: shell
                required property int index
                required property var modelData
                // Each delegate owns its shots until it retires, even when the next volley is shorter.
                readonly property int turn:Math.max(0,Math.floor((root.activeShot-index)/root.flightSlots))
                readonly property int sequence:index + root.flightSlots*turn
                readonly property var shot:modelData[turn]
                readonly property bool incoming:shot[0]===-1
                readonly property bool mine:shot[0]===root.seat
                // Incoming shells emerge from the mist over the strait. Only the
                // destination and round influence this local cosmetic offset.
                readonly property real drift:((shot[2]*37+root.d.wave*13)%65-32)*root.u*.1
                readonly property point from:!incoming ? root.point(shot[0],shot[4]) :
                    root.sideways ? Qt.point(ocean.width/2,Math.max(3,Math.min(ocean.height-3,to.y+drift))) :
                    Qt.point(Math.max(3,Math.min(ocean.width-3,to.x+drift)),ocean.height/2)
                readonly property point to:root.point(shot[1],shot[2])
                readonly property real age:Math.max(-1,Math.min(root.travel+root.wake,root.elapsed-sequence*root.spacing))
                readonly property real f:Math.max(0,Math.min(1,age/root.travel))
                readonly property real phase:age<root.travel ? f*.53 : .53+.47*Math.min(1,(age-root.travel)/root.wake)
                visible:age>=0 && phase<1
                readonly property real arc:Info.flightArc(from,to,84,root.sideways)
                readonly property real dx:to.x-from.x
                readonly property real dy:to.y-from.y
                readonly property color tint:root.hues[0]
                readonly property bool defended:shot[3]===3
                readonly property var cover:incoming && (defended || shot[3]===4)
                    ? root.d.covers?.find(row=>row[0]===sequence) : undefined
                // Interception happens outside the hull, before the shell reaches the cell.
                readonly property real meet:root.interception
                readonly property point collision:Qt.point(from.x+dx*meet,from.y+dy*meet-4*meet*(1-meet)*arc)
                readonly property real flight:Math.min(f,defended ? meet : 1)
                objectName:"convoyShot_"+sequence
                // The sixth field accompanies a confirmed assisted hit only on
                // our crew's view. Incoming shots carry no origin or spotter.
                Loader {
                    active:!shell.incoming && shell.shot.length===6 && shell.phase>=.53 && shell.visible
                    x:-width/2;y:-height-root.u*(.4+shell.phase)
                    sourceComponent:Row {
                        objectName:"convoySpotter_"+shell.sequence
                        spacing:2
                        ArcadeAvatar { pane:root.pane;seat:shell.shot[5]??0;width:Math.max(18,Math.min(31,root.u*1.35));height:width }
                        Text { anchors.verticalCenter:parent.verticalCenter;color:root.hues[1];font.bold:true
                            font.pixelSize:15;text:"◎ +1";style:Text.Outline;styleColor:"#071e30" }
                    }
                }
                x:from.x+shell.flight*dx; y:from.y+shell.flight*dy-4*shell.flight*(1-shell.flight)*arc
                SceneMotion.GroundShadow {
                    visible:shell.f<(shell.defended?shell.meet:1)
                    elevation:4*shell.flight*(1-shell.flight)*shell.arc
                    width:Math.max(13,root.u*.66)
                    x:-width/2;y:elevation-height/2
                }
                Repeater {
                    model:8
                    Rectangle {
                        required property int index
                        readonly property real t:shell.flight-.019*(index+1)
                        visible:t>0 && shell.f<(shell.defended ? shell.meet : 1)
                        x:(t-shell.flight)*shell.dx-width/2
                        y:(t-shell.flight)*shell.dy-4*shell.arc*(t*(1-t)-shell.flight*(1-shell.flight))-height/2
                        width:6-index*.45;height:width;radius:width/2;color:shell.tint
                        opacity:.78-index*.09
                    }
                }
                Item {
                    objectName:"convoyFlight_"+shell.sequence
                    visible:shell.f<(shell.defended ? shell.meet : 1)
                    rotation:Math.atan2(shell.dy-4*shell.arc*(1-2*shell.flight),shell.dx)*180/Math.PI
                    Rectangle {
                        x:-38;y:-2.5;width:39;height:5;radius:2.5
                        gradient:Gradient {orientation:Gradient.Horizontal;GradientStop {position:0;color:"transparent"} GradientStop {position:1;color:shell.tint}}
                    }
                    Rectangle {width:shell.mine?28:20;height:width;x:-width/2;y:x;radius:width/2;color:Qt.alpha(shell.tint,.22)
                        border.color:shell.mine?"#ffe09a":shell.incoming?"transparent":root.ink(shell.shot[0])}
                    Rectangle {
                        x:-7;y:-4;width:14;height:8;radius:4
                        color:"#ffefb5";border.color:shell.tint;border.width:2
                        Rectangle { x:3;y:1;width:7;height:2;radius:1;color:"white" }
                    }
                }
                // An escort intercepts in flight. A decoy instead blooms at the
                // diversion point. Enemy launches begin in mist, never at a hidden hull.
                Loader {
                    active:shell.defended
                    sourceComponent:Item {
                        id: interceptorShot
                        objectName:"convoyIntercept_"+shell.sequence
                        visible:shell.phase>=.18 && shell.phase<.9
                        readonly property real collisionTime:.53*shell.meet
                        readonly property real t:Math.max(0,Math.min(1,(shell.phase-.18)/(collisionTime-.18)))
                        readonly property point launch:shell.cover ? root.point(shell.shot[1],shell.cover[2])
                            : Qt.point(shell.to.x+root.u*1.5,shell.to.y+root.u*1.5)
                        readonly property real arc:Info.flightArc(launch,shell.collision,22,root.sideways)
                        readonly property real startX:launch.x
                        readonly property real startY:launch.y
                        Rectangle {
                            objectName:"convoyEscortWindow_"+shell.sequence
                            visible:interceptorShot.t<1
                            // Keep the countdown beside the flight path, towards open screen space.
                            x:shell.collision.x-shell.x-interceptorShot.x
                                +(root.sideways ? -width/2 : shell.collision.x<ocean.width/2 ? 13 : -width-13)
                            y:shell.collision.y-shell.y-interceptorShot.y
                                +(!root.sideways ? -height/2 : shell.collision.y<ocean.height/2 ? 13 : -height-13)
                            width: Math.min(44,Math.max(20,root.u*1.25)); height:5; radius:2.5
                            color:"#dc0c2136"
                            Rectangle {
                                width:parent.width*(1-interceptorShot.t)
                                height:parent.height; radius:parent.radius
                                color:"#91eaff"
                            }
                        }
                        x:startX+(shell.collision.x-startX)*t-shell.x
                        y:startY+(shell.collision.y-startY)*t-4*t*(1-t)*arc-shell.y
                        Repeater {
                            model:5
                            Rectangle {
                                required property int index
                                x:-5+(interceptorShot.startX-shell.collision.x)*.025*(index+1)
                                visible:interceptorShot.t<1
                                y:-5+(interceptorShot.startY-shell.collision.y)*.025*(index+1)
                                width:9-index; height:width; radius:width/2
                                color:"#91eaff"
                                opacity:.7-index*.12
                            }
                        }
                        Rectangle {
                            x:-6;y:-6;width:12;height:12;radius:6
                            visible:interceptorShot.t<1
                            color:"#0c2136"
                            border.color:"#91eaff";border.width:3
                        }
                        ArcadeBurst {
                            width:root.u*3;height:width
                            anchors.centerIn:parent
                            progress:Math.max(0,(shell.phase-interceptorShot.collisionTime)/.4)
                            ink:"#91eaff"
                        }
                    }
                }
                Text {
                    objectName:"convoyAward_"+shell.sequence
                    visible:shell.mine && (shell.shot[3]===1 || shell.shot[3]===2) && shell.phase>=.53
                    text:"★ +" + (shell.shot[3]===2 ? 3 : 2)
                    font.bold:true;font.pixelSize:Math.min(23,Math.max(16,root.u*.85))
                    color:"#ffdf72";style:Text.Outline;styleColor:"#071e30"
                    x:-width/2; y:-height-5-((shell.phase-.53)*53)
                    z:4;opacity:Math.min(1,(1-shell.phase)*7)
                }
                Loader {
                    active:shell.defended || shell.shot[3]===4
                    x:Math.max(2-shell.x,Math.min(-width/2,ocean.width-width-2-shell.x))
                    y: {
                        if(!active)return 0
                        const top=root.pos(shell.shot[1]).y-shell.y
                        return Math.max(top+2,Math.min(top+root.box-height-2,top> -height-7 ? 5 : -height-5))
                    }
                    z:4
                    sourceComponent:Row {
                        objectName:"convoySpent_"+shell.sequence
                        visible:shell.phase>=.53
                        opacity:Math.min(1,(1-shell.phase)*5)
                        spacing:2
                        Loader {
                            active:!!shell.cover && visible
                            sourceComponent:ArcadeAvatar {
                                objectName:"convoyDefender_"+shell.sequence
                                pane:root.pane;seat:shell.cover?.[1]??0
                                width:Math.max(20,Math.min(31,root.u*1.35));height:width
                            }
                        }
                        Glyph {
                            anchors.verticalCenter:parent.verticalCenter
                            height:loss.height; width:height
                            symbol:"arcade-"+root.signs[shell.defended?2:3]
                            color:loss.color
                        }
                        Text {
                            id:loss
                            anchors.verticalCenter:parent.verticalCenter
                            color:root.hues[shell.defended?2:3]
                            style:Text.Outline;styleColor:"#12283a";font.bold:true
                            font.pixelSize:Math.max(14,Math.min(22,root.u))
                            text:shell.cover ? "★ +2" : "−1"
                        }
                    }
                }
                Loader {
                    active:shell.shot[3]===4
                    sourceComponent:Item {
                        // A spent decoy draws the incoming contact away from the hull.
                        id:decoyPulse
                        objectName:"convoyDecoy_"+shell.sequence
                        visible:shell.phase>=.42
                        x:shell.to.x-shell.x; y:shell.to.y-shell.y
                        readonly property real p:Math.max(0,Math.min(1,(shell.phase-.42)/.58))
                        Repeater {
                            model:3
                            Rectangle {
                                required property int index
                                readonly property real q:Math.max(0,Math.min(1,decoyPulse.p-index*.13))
                                width:root.u*(.4+q*2.7); height:width; radius:width/2
                                x:-width/2; y:-height/2; color:"transparent"
                                border.width:Math.max(1,3-q*2); border.color:"#ff9dda"
                                opacity:1-q
                            }
                        }
                        ArcadeBurst {
                            width:root.u*2;height:width;x:-width/2;y:-height/2
                            ink:"#ff9dda";progress:decoyPulse.p
                        }
                    }
                }
                // Amber means nearby, never a bearing. Match the mark left in the water.
                readonly property bool warm:shot[3]===0 && root.marks[shot[1]]?.[shot[2]]==="3"
                Rectangle {
                    visible:shell.warm && shell.phase>=.53
                    anchors.centerIn:parent
                    width:root.u*(.6+4*(shell.phase-.53))
                    height:width;radius:width/2;color:"transparent"
                    border.color:"#ffca70";border.width:2
                    opacity:Math.min(1,(1-shell.phase)*4)
                }
                ArcadeBurst {
                    visible:!shell.defended && shell.shot[3]!==4 && shell.phase>=.53
                    anchors.centerIn:parent;width:Math.max(58,root.u*3.1);height:width
                    ink:shell.warm ? "#ffca70" : ["#9edfff","#ffb65f","#ff7458","#93caff","#ffa5ce"][shell.shot[3]]
                    progress:Math.max(0,(shell.phase-.53)/.47)
                }
            }
        }
    }
    ArcadeLandscape {id:sky;scene:"convoy";match:root.game.id || ""; created:root.game.created || 0;opacity:.78}
    // Only the crew receives the spotter seat. Keep the two portraits clear of the impact.
    Loader {
        id: assist
        readonly property var shot: root.launch
        active: shot.length===6 && root.activeShot>=root.arrived
        anchors.horizontalCenter: parent.horizontalCenter; y: status.height+4
        z: 7
        sourceComponent: Rectangle {
            objectName: "convoyAssist"
            color: "#ec0c2136"; radius: 21; border.color: "#76ebdf"
            width: pair.implicitWidth+16; height: 42
            Row {
                id: pair; anchors.centerIn:parent; spacing: 7
                Text { text:"◎"; color:"#71ffed";font.pixelSize:20;anchors.verticalCenter:parent.verticalCenter }
                ArcadeAvatar { pane:root.pane; seat:assist.shot?.[5]??0; width:32; height:width }
                Text { text:"➜"; color:"white";anchors.verticalCenter:parent.verticalCenter }
                ArcadeAvatar { pane:root.pane; seat:assist.shot?.[0]??0; width:32; height:width }
                Glyph {symbol:"arcade-fire";color:"#ffcc81";anchors.verticalCenter:parent.verticalCenter}
            }
        }
    }
    // The deployment view also shows which two specialists each team-mate has selected.
    Row {
        id:allies
        visible:root.setup && root.count>2 && !ocean.enlarged
        x:root.narrowDock ? (root.width-width)/2 : ocean.x+(ocean.width-width)/2
        y:status.height+6;spacing:5
        Repeater {
            model:allies.visible ? root.pane.players.map((_,i)=>i).filter(i=>root.friendly(i) && i!==root.seat):[]
            Rectangle {
                id:partner
                required property int modelData
                radius:14;color:"#d60b2438";width:Math.min(79,((root.narrowDock ? root.width : ocean.width)+5)/Math.max(1,root.count/2-1)-5);height:28
                ArcadeAvatar {
                    pane:root.pane;seat:partner.modelData;confirmed:!!(root.d.ready & (1<<seat))
                    width:28;height:width
                }
                Row {
                    x:29;anchors.verticalCenter:parent.verticalCenter
                    Repeater {
                        model:root.d.fleets?.[partner.modelData] || []
                        Glyph {
                            required property int index
                            required property var modelData
                            objectName:"convoyAlly_"+partner.modelData+"_"+index
                            width:Math.min(17,(partner.width-31)/3);height:width
                            symbol:"arcade-"+root.signs[modelData[3]]
                            description:root.names[modelData[3]]
                            color:root.hues[modelData[3]]
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id:status
        width:parent.width;height:32;color:"#102d40"
        Glyph {
            objectName:"convoyWave"
            anchors.left:parent.left;anchors.leftMargin:8;anchors.verticalCenter:parent.verticalCenter
            visible:!root.setup
            symbol:"arcade-clockwise";color:"#ffda92"
            description:qsTranslate("ForestBoard","Wave %1").arg(root.d.wave)
        }
        Text {
            objectName:"convoyFleetCount"
            anchors.left:parent.left;anchors.leftMargin:root.setup ? 10 : 30;anchors.verticalCenter:parent.verticalCenter
            color:"#ffda92";font.pixelSize:15;font.bold:true
            text:root.setup ? "⚓  3" : root.d.wave
            Accessible.ignored:!root.setup
        }
        Text {
            id:statusText
            objectName:"convoyStatus"
            x:58;width:parent.width-116;height:parent.height
            horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
            font.pixelSize:13; font.bold:true;fontSizeMode:Text.Fit;minimumPixelSize:9;elide:Text.ElideRight
            color:!impact ? "#def6f1" : shot[3]>=3 ? root.hues[shot[3]-1] :
                  hit && shot[1]===root.seat ? "#ffac96" : hit ? "#ffda92" : "#b9e8ff"
            textFormat:Text.PlainText
            // The score at the impact point can linger, but the next projectile
            // immediately takes precedence here. Never expose a hidden origin.
            readonly property bool airborne:root.activeShot>=root.arrived
            readonly property var shot:!root.d.resolving ? [] : airborne ? root.launch :
                                       root.d.volley?.[root.arrived-1] || []
            readonly property bool impact:!airborne && shot.length>0
            readonly property bool hit:shot[3]===1 || shot[3]===2
            readonly property string origin:shot[0]===-1 ? "?" : root.pane.players[shot[0]]?.name || ""
            readonly property string target:root.pane.players[shot[1]]?.name || ""
            readonly property string summary: {
                if(!shot.length)return root.names[root.kind]
                if(airborne)return origin+"  →  "+target+"    "+(root.activeShot+1)+"/"+root.shots
                if(shot[0]===root.seat && hit)return "★ +"+(shot[3]===2?3:2)
                if(hit)return target+(shot[3]===2 ? "   −1  ⚓ ↓" : "   −1")
                if(shot[3]>=3)return target+"   ·   "+root.names[shot[3]-1]
                return target+"   ·   "+(root.marks[shot[1]]?.[shot[2]]==="3" ? "≈" : "○")
            }
            text:root.locked ? (root.d.resolving ? summary : root.d.stats?.[root.seat]?.[0]?"✓   · · ·":"⚓ ↓") :
                 root.setup ? qsTr("Position your ships") :
                 root.names[root.kind]+"   ·   "+(root.aiming ? (root.legalAim?"":"⊘  ")+String.fromCharCode(65+root.cell%9)+(Math.floor(root.cell/9)+1)+root.density+"   ·   "+(root.pane.players[root.target]?.name || "") :
                     root.kind>=2 ? root.pane.players[root.seat]?.name || "" : root.kind===0 && (root.d.orders.some(o=>o[1]===1) || root.d.echoes.some(e=>e[3] && e[4] && e[0]!==root.seat)) ? "◎ → "+root.names[0] : qsTranslate("GameExample","Enemy"))
        }
        Text {
            objectName:"convoyTime"
            visible:root.d.left>0
            anchors.right:parent.right;anchors.rightMargin:8;anchors.verticalCenter:parent.verticalCenter
            text:Info.clock(root.d.left);color:root.d.left<=10?"#ff9b88":"#a2cde2";font.bold:true
        }
    }
    Rectangle {
        id:dock
        width:root.flank ? Math.min(215,root.width*.34) : parent.width
        height:root.flank ? root.height-status.height-(root.narrowDock ? ocean.anchors.topMargin : 0) : root.height<420 ? 55 : 65
        anchors.right:parent.right;anchors.bottom:parent.bottom;color:"#0c2536"
        component OrderKey: Button {
            id:key
            property bool selected:false
            property bool choice:false
            Accessible.role:choice ? Accessible.RadioButton : Accessible.Button
            Accessible.checkable:choice
            Accessible.checked:choice && selected
            property string ink:"#8ae1df"
            property string glyph:""
            property string shipLabel:""
            property string countLabel:""
            property string label:""
            width:keys.unit;height:root.flank ? (keys.height-keys.spacing*(keys.lineCount-1))/keys.lineCount : keys.height;padding:0
            Accessible.name:[shipLabel,text,countLabel].filter(Boolean).join(" ")
            checked:selected
            opacity:enabled || selected ? 1:.54
            background: ArcadeKey {
                control:key
                ink:key.ink
                selected:key.choice && key.selected
                cornerFree:!key.shipLabel
                filled:key.selected
            }
            contentItem:Item {
                Row {
                    anchors.horizontalCenter:parent.horizontalCenter
                    y:key.shipLabel ? parent.height*.61 : (parent.height-height-caption.height-2)/2
                    spacing:2
                    Text {
                        visible:!!text;text:key.shipLabel;color:icon.color
                        font.bold:true;font.pixelSize:12
                    }
                    Glyph {
                        id:icon
                        width:key.shipLabel?14:20;height:width
                        symbol:key.glyph;color:key.selected?"#092433":key.ink
                    }
                    Text {
                        visible:!!text;text:key.countLabel;color:icon.color
                        font.bold:true;font.pixelSize:key.shipLabel?12:16
                    }
                }
                Text {
                    id:caption
                    width:parent.width-4;x:2;text:key.label;color:key.selected?"#092433":"#dcebf0"
                    y:(parent.height-height+22)/2
                    font.pixelSize:Theme.fontSize(12);font.bold:key.selected
                    fontSizeMode:Text.Fit;minimumPixelSize:9;elide:Text.ElideRight
                    horizontalAlignment:Text.AlignHCenter
                }
            }
        }
        Grid {
            id:keys
            columns:root.narrowDock ? 2 : root.flank ? 3 : 5
            readonly property int lineCount:Math.ceil(5/columns)
            readonly property real unit:root.flank ? Math.floor((dock.width-8-(columns-1)*spacing)/columns) : Math.floor((Math.min(root.width,626)-12)/(root.setup?5:4))-spacing
            anchors.centerIn:parent;height:root.flank ? Math.min(150,dock.height-8) : parent.height-10;spacing:4
            Repeater {
                model:root.setup?3:4
                OrderKey {
                    id:option
                    required property int index
                    readonly property int type: root.setup ? root.fleet[index]?.[0] ?? 0 : index
                    objectName:"convoyKind_"+index
                    choice:true
                    readonly property int ability: root.setup ? root.fleet[index]?.[3] ?? 0 : type
                    text:root.names[ability];ink:root.setup ? "#ffe1a0" : root.hues[ability]
                    width:keys.unit
                    selected:root.setup?root.slot===index:root.kind===index
                    enabled:!root.locked && (root.setup || !type || root.charges[type]>0 && !(type===1 && root.pingBusy))
                    shipLabel:root.setup ? String.fromCharCode(65+index) : ""
                    countLabel:root.setup ? "×"+(root.fleet[index]?.[4] ?? 0) : type ? String(root.charges[type]||0) : ""
                    glyph:"arcade-"+root.signs[ability]
                    label:root.setup?"":text
                    onClicked: {
                        if(root.setup)root.pick(index)
                        else {
                            if((type>=2)!==(root.kind>=2))ocean.frame(false)
                            root.kind=type;root.cell=-1
                            if(type)root.cue("game-choose")
                        }
                    }
                    SceneCanvas {
                        visible:root.setup;width:parent.width;height:parent.height*.62
                        readonly property int type:option.type
                        onTypeChanged:requestPaint()
                        onWidthChanged:requestPaint()
                        onPaint:{
                            if(!visible)return
                            const c=getContext("2d");c.reset()
                            Art.ship(c,width/2,height*.54,Math.min(height*.82,width*.32),type,false,root.ink(root.seat))
                        }
                    }
                }
            }
            OrderKey {
                visible:root.setup;enabled:!root.locked
                objectName:"convoyRotate";glyph:"reset";text:qsTranslate("GameHelp","Rotate");label:text
                onClicked: {
                    root.vertical=!root.vertical
                    const p=root.fleet[root.slot][1]
                    if(root.fits(p))root.locate(root.seat,p)
                    else {
                        const step=root.vertical?9:1
                        for(let offset=1;offset<=(root.slot===0?2:1);offset++) {
                            const base=p-offset*step
                            if(base>=0 && root.fits(base) && (step===9 || Math.floor(base/9)===Math.floor(p/9))) {
                                root.locate(root.seat,base);break
                            }
                        }
                    }
                }
            }
            OrderKey {
                visible:root.setup
                objectName:"convoyCommit";enabled:!root.locked
                selected:enabled;glyph:"check";ink:"#8af5c2"
                text:root.setup?qsTranslate("ForestBoard","Ready"):qsTranslate("Channels","Confirm")
                label:root.setup?text:"";onClicked:root.dispatch()
            }
        }
    }
    Grid {
        id:modules
        visible:root.setup; columns:root.flank ? 1 : 3
        x:root.flank ? 4 : (parent.width-width)/2
        y:root.flank ? root.height-(dock.height+height)/2 : dock.y-height
        spacing:4; height:root.flank ? Math.min(146,dock.height-2) : 46
        Repeater {
            model:3
            OrderKey {
                required property int index
                readonly property int module:index+1
                objectName:"convoyModule_"+module
                width:root.flank ? Math.min(97,root.width*.17) : Math.min(110,(root.width-12)/3)
                height:root.flank ? (modules.height-2*modules.spacing)/3 : modules.height
                selected:root.fleet[root.slot]?.[3]===module
                enabled:!root.locked
                choice:true
                ink:root.hues[module];glyph:"arcade-"+root.signs[module]
                text:root.names[module]
                label:selected?String.fromCharCode(65+root.slot)+" · "+text:text
                onClicked:root.play({op:"module",slot:root.slot,kind:module})
            }
        }
    }
}
