pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Squad.Scene 1.0
import "ArcadeInfo.js" as Info
import "FrontierArt.js" as Art
import "FrontierTerrain.js" as World

ArcadeBoard {
    id: root
    readonly property alias camera: viewport
    readonly property var costs: pane.network.arcadeRules.frontier.costs
    readonly property var sites: d.sites || []
    readonly property var units: d.units || []
    readonly property var homes: d.homes || []
    readonly property bool alive: !!d.alive?.[seat]
    readonly property int cols: d.w || 31
    readonly property int rows: d.map?.length || 13
    readonly property int home: d.home || 0
    readonly property real tile: viewport.mapWidth/cols
    readonly property real rowHeight: viewport.mapHeight/rows
    readonly property int direction: seat%2 ? -1 : 1
    readonly property string terrain: (d.map||[]).join("")
    readonly property int mineBase: d.haul?.[0] ?? home
    readonly property int depot: d.haul?.[2] ?? home
    readonly property var mine: World.supply(d.haul?.[1],mineBase,cols,direction,true)
    readonly property var wood: World.supply(d.haul?.[3],depot,cols,direction,false)
    readonly property var buildings: [qsTr("Castle"),qsTr("Barracks"),qsTr("Stable"),qsTr("Mill"),qsTr("Tower"),
        qsTr("Sawmill"),qsTr("Forge"),qsTr("Mage tower"),qsTr("Workshop"),qsTr("Castle")+" II",qsTranslate("StudioBuilder","Wall")]
    readonly property var people: [qsTr("Worker"),qsTr("Soldier"),qsTr("Knight"),qsTr("Archer"),qsTr("Mage"),qsTr("Healer"),qsTr("Catapult")]
    readonly property var monument: d.monument || [-1,-1,0]
    readonly property int statue: monument[0]
    readonly property color banner: monument[1]===-1?"#ffdb85":color(monument[1])
    readonly property bool statueActive: !!d.statueActive
    readonly property string control: (monument[1]>=0 ? "⚑ "+arcade.teamName(monument[1]) :
        "⚑ "+Math.round(Math.abs(monument[2])*100/costs.capture)+"%") +
        (d.pressure ? "   ⚔ "+d.pressure+" ∶ "+(100-d.pressure) : "")
    readonly property string tribute: qsTr("Statue")+" · "+control+(statueActive ?
        " · +1 "+qsTranslate("ArcadePane","Gold")+" +1 "+qsTr("Wood") : "")
    component Emblem: Item {
        id: emblem
        required property string icon
        property string ink: "#5ce1ff"
        implicitWidth: 18; implicitHeight: implicitWidth
        Loader {
            width:96;height:96
            anchors.centerIn:parent
            scale:Math.min(emblem.width,emblem.height)/width
            sourceComponent:emblem.icon==="gold" ? coin : drawing
        }
        Component { id:coin; ArcadeToken.Coin {} }
        Component {
            id:drawing
            SceneCanvas {
                readonly property string symbol:emblem.icon
                readonly property string tint:emblem.ink
                onSymbolChanged:requestPaint()
                onTintChanged:requestPaint()
                onVisibleChanged:if(visible) requestPaint()
                onPaint:if(symbol) Art.emblem(getContext("2d"),symbol,tint)
            }
        }
    }
    readonly property var commands: actions()
    readonly property string upgrade: qsTranslate("ForestBoard","Upgrade · %1").arg("★")
    readonly property var selected: sites.find(b=>b[0]===cell && b[1]===seat)
    readonly property int kind: selected?.[2] ?? 0
    readonly property int rally: selected?.[6]?.[0] ?? -1
    readonly property string nextShipment: {
        const k=d.nextLoad
        if(!selected || k===undefined)return ""
        const risky=(d.blocked & (1<<k)) || d.haul?.[2*k+1]<0
        return "    "+(risky ? "⚠ " : "↦ ")+(k?"▤":"◆")
    }
    function production(k,staff) {
        const name=k ? qsTr("Wood") : qsTranslate("ArcadePane","Gold")
        if(!d.supply)return name+" "+staff
        const gross=staff*d.supply[2+k]+(statueActive ? d.workers : 0)
        return name+"  "+staff+" → +"+gross
    }
    readonly property var recruits: selected?.[6]?.slice(1) || []
    readonly property bool directing: mode==="move" || mode==="rally" || mode==="wall"
    property string tactic: ""
    property int waypoint: -1
    property int wallEnd: -1
    readonly property int wallStep: cell%cols===wallEnd%cols ? cols : 1
    readonly property int span: mode==="wall" && wallEnd>=0 ? Math.abs(wallEnd-cell)/wallStep+1 : 0
    readonly property bool fits: {
        if(!span || sites.filter(b=>b[1]===seat && b[2]===10).length+span>costs.build[10].max) return false
        for(let i=0;i<span;i++) {
            const at=Math.min(cell,wallEnd)+i*wallStep
            if(!nearBase(at) || !canBuild(at))return false
        }
        return d.gold>=span*costs.build[10].cost[0] && d.wood>=span*costs.build[10].cost[1]
    }
    function wallAt(i) {
        const dx=i%cols-cell%cols,dy=Math.floor(i/cols)-Math.floor(cell/cols)
        wallEnd=cell+(Math.abs(dy)>Math.abs(dx)?dy*cols:dx)
    }
    function placeWall() {
        if(fits) order({op:"build",kind:10,cell:cell,to:wallEnd})
        else cue("game-trap")
    }
    property double animationStart: 0
    readonly property int tick: scenery.travelActive && game.phase==="playing"
        ? Math.max(0,Math.floor((pane.animationTime-animationStart)/200)) : 0
    readonly property bool effectRunning: ending.running || lumber.running
    property int cell: -1
    property int individual: 0
    property int group: -1
    property int marker: -1
    property int marchLead: -1
    property string mode: "main"
    SceneMotion.Entities { id: siteModel }
    SceneMotion.Entities { id: fighters }
    // Only group healthy neighbours at overview scale. Commands, injuries
    // and fog of war retain individual targets. Positions are tenths of a tile.
    readonly property bool villageDetail: tile*viewport.zoom>=14
    readonly property bool distant: !directing && !villageDetail
    onDistantChanged: if(scenery?.exposed && fighters) syncFighters()
    // The host never discloses enemies in fog. Mark only a previously seen position
    // and forget it when it becomes visible again, even if the soldier is gone.
    ListModel { id:contacts }
    function forgetContacts() {
        for(let i=contacts.count-1;i>=0;--i) {
            const mark=contacts.get(i), tile=terrain[mark.at]
            if(!tile || tile===tile.toUpperCase() || scenery.frames.now()>=mark.until || game.phase!=="playing")
                contacts.remove(i)
        }
    }
    Timer { interval:500;repeat:true;running:scenery.exposed && contacts.count>0;onTriggered:root.forgetContacts() }
    onTerrainChanged:if(contacts && contacts.count)forgetContacts()
    function syncFighters(blows) {
        const rows=new Map(), leaders=[], guards=new Set(d.guard||[]), stacks=new Map()
        // Project tenths of a tile onto the same plane as the fixed-size counters.
        const sx=tile*viewport.zoom/10, sy=rowHeight*viewport.zoom/10
        // Follow the leading soldier of the last order using the host's actual
        // positions. A straight line would misrepresent detours around rivers.
        let leadCell=-1, nearest=Infinity
        for (const [id,owner,kind,posX,posY,hp,target] of d.units || []) {
            const cell=Math.round(posX/10)+cols*Math.round(posY/10)
            if(owner===seat && marker>=0 && target===marker) {
                const dx=posX-10*(marker%cols), dy=posY-10*Math.floor(marker/cols)
                const remaining=dx*dx+dy*dy
                if(remaining<nearest) { nearest=remaining; leadCell=cell }
            }
            const row={owner,kind,cell,posX,posY,hp,size:1,guarded:guards.has(id),crowd:1,dx:0,dy:0}
            const pile=stacks.get(cell)
            if(pile) pile.push(row)
            else stacks.set(cell,[row])
            if (distant && hp>=costs.troopHp[kind]) {
                const groups=leaders[owner] || (leaders[owner]=[])
                const gap=owner===seat ? 24 : 20
                for(const lead of groups) {
                    const x=(posX-lead.posX)*sx, y=(posY-lead.posY)*sy
                    if(x*x+y*y>=gap*gap)continue
                    ++lead.size
                    row.size=0
                    break
                }
                if(row.size)groups.push(row)
            }
            rows.set(id,row)
        }
        // Keep spacing independent of camera scale. Changing rank or losing a
        // neighbour must not count as a step or rotate a stationary soldier.
        for(const [cell,pile] of stacks) {
            // Keep the hull on the wet side of a shore. These offsets are
            // purely visual, like the spacing of a marching formation.
            const afloat=terrain[cell]==="W"
            if(pile.length===1 && !afloat) continue
            // Follow fractional progress even while a squad shares a cell.
            let x=0, y=0
            for(const member of pile) { x+=member.posX; y+=member.posY }
            x/=pile.length; y/=pile.length
            if (afloat) {
                const water=i=>terrain[i]==="W" || terrain[i]==="w"
                x+=2*(Number(cell%cols<cols-1 && water(cell+1))-Number(cell%cols>0 && water(cell-1)))
                y+=2*(Number(water(cell+cols))-Number(water(cell-cols)))
            }
            const across=Math.ceil(Math.sqrt(pile.length)), deep=Math.ceil(pile.length/across)
            for(let i=0;i<pile.length;++i) {
                const row=pile[i], rank=Math.floor(i/across)
                const n=Math.min(across,pile.length-rank*across)
                row.crowd=pile.length
                row.dx=Math.round(x+(i%across-(n-1)/2)*Math.min(afloat?5:7,18/across))-row.posX
                row.dy=Math.round(y+(rank-(deep-1)/2)*Math.min(afloat?5:7,18/deep))-row.posY
            }
        }
        for(let j=contacts.count-1;j>=0;--j) if(rows.has(contacts.get(j).who))contacts.remove(j)
        for(let i=0;i<fighters.count;++i) {
            const old=fighters.get(i)
            const next=rows.get(old.unitId)
            if(next) {
                // A fighter may move after being hit during the same host tick.
                // Bind the reaction to that actor, never the next occupant of its tile.
                if(next.hp>=old.hp)continue
                const victim=army.itemAt(i)?.figure
                if(!victim?.visible)continue
                const blow=blows?.get(old.cell) || blows?.get(next.cell)
                if(blow)blow.victims.push(victim)
                else {
                    victim.hit()
                    impact(next.cell,false,old.owner===seat)
                }
                continue
            }
            if(old.owner%2===seat%2)continue
            const at=old.cell
            const ground=(d.map||[])[Math.floor(at/cols)]?.[at%cols]
            if(!ground || ground===ground.toUpperCase() || game.phase!=="playing") continue
            for(let j=contacts.count-1;j>=0;--j) if(distance(contacts.get(j).at,at)<2)contacts.remove(j)
            if(contacts.count>=8)contacts.remove(0)
            contacts.append({at,who:old.unitId,until:scenery.frames.now()+8000})
        }
        marchLead=leadCell
        fighters.reconcile(rows,row=>row)
    }
    Component.onCompleted: animationStart=pane.animationTime
    property int impactIndex: 0
    property int threatened: -1
    Timer { id: alarm; interval: 1900 }
    property int gainGold: 0
    property int gainWood: 0
    property bool lumberShown: false
    property int priorHolder: -1
    property int lastGold: -1
    property int lastWood: -1
    function px(n) { return (n%cols+.5)*tile }
    function py(n) { return (Math.floor(n/cols)+.5)*rowHeight }
    function color(s) { return Info.color(s%2) }
    function goHome() { viewport.landmark=Qt.point(-1,-1); viewport.frame(true); reset() }
    function reset() { mode="main"; cell=-1; individual=0; group=-1; tactic=""; waypoint=-1; wallEnd=-1 }
    function order(input) {
        if(!play(input)) { cue("game-trap");return }
        cue("game-move")
        if(input.op==="move") {
            if(marker!==input.cell) marchLead=-1
            marker=input.cell
            if(input.via!==undefined) march.from=Qt.point(px(input.via),py(input.via))
            else {
                // Use the squad centre for this direction cue. No extra network coordinates.
                let x=0,y=0,n=0
                for(const u of units) {
                    if(u[1]!==seat || (individual ? u[0]!==individual : group && u[2]!==group))continue
                    x+=u[3];y+=u[4];++n
                }
                if(n) march.from=Qt.point((x/(10*n)+.5)*tile,(y/(10*n)+.5)*rowHeight)
                else march.from=march.to
            }
            march.launch()
            ping.restart()
        }
        if(input.op==="rally")mode="site"
        else if(input.op!=="train" && input.op!=="cancel")reset()
    }
    function distance(i,j) {return Math.hypot(i%cols-j%cols,Math.floor(i/cols)-Math.floor(j/cols))}
    function nearBase(i) {
        return sites.some(b=>b[1]===seat && (b[2]===0 || b[2]===9) && b[4]!==1 && distance(i,b[0])<=5)
    }
    function canBuild(i) {
        if(terrain[i]!=="G" || distance(i,statue)<=costs.radius || sites.some(b=>b[0]===i))return false
        if(nearBase(i))return true
        return (d.tech&1) && distance(i,statue)>3.5 && !homes.some(h=>distance(i,h)<=5)
            && !sites.some(b=>b[2]===9 && distance(i,b[0])<=5)
            && units.some(u=>u[1]===seat && Math.hypot(u[3]/10-i%cols,u[4]/10-Math.floor(i/cols))<=3)
    }
    function isSupplyCell(i) {
        return i>=0 && (i===d.haul?.[1] || i===d.haul?.[3])
    }
    function pick(i) {
        if(!alive || i<0 || i>=terrain.length) return
        if(mode==="work" && isSupplyCell(i)) {
            run(i===d.haul[1]?"gold":"wood")
            return
        }
        if(mode==="wall") {
            wallAt(i)
            placeWall()
        } else if(mode==="rally") {
            if(terrain[i]==="?" || "WR".includes(terrain[i].toUpperCase()))return
            order({op:"rally",cell:cell,to:i===cell || i===rally ? -1 : i})
        } else if(mode==="move") {
            const tile=terrain[i].toUpperCase()
            if(tile==="R" || (tile==="W" && !d.boats)) return
            if(tactic==="via" && waypoint<0) { waypoint=i;cue("game-move");return }
            const input={op:"move",id:individual,kind:individual ? 0 : group,cell:i}
            if(tactic==="guard")input.guard=true
            if(waypoint>=0 && waypoint!==i)input.via=waypoint
            order(input)
        } else {
            reset()
            if(sites.some(b=>b[0]===i && b[1]===seat)) { cell=i; mode="site" }
            else if(isSupplyCell(i)) {cell=i; mode="supply"}
            else if(canBuild(i)) { cell=i; mode="build" }
        }
    }
    function aim(id,k) { reset();individual=id;group=k;mode="move" }
    function impact(c,good,personal,kind=-1) {
        if(!scenery.exposed || !viewport.inView(px(c),py(c),tile))return
        const local=impacts.itemAt(impactIndex)
        if(!local)return
        impactIndex=(impactIndex+1)%impacts.count
        local.at=c
        local.ink=good?"#96ffad":kind===4?"#c78dff":kind===3?"#ffedab":"#ff8b38"
        local.heavy=kind===6
        local.restart()
        cueAt(good?"piece-core":kind===6?"game-fire":kind===3?"game-wind":"game-trap",field,px(c),py(c),!personal)
    }
    function syncSites(rows) {
        // Reconciliation consumes current. Neighbours must remain queryable
        // in either build order until every connecting fence is drawn.
        const current=new Map(), walls=new Map()
        for(const b of rows) {
            current.set(b[0],b)
            if(b[2]===10) walls.set(b[0],b[1]%2)
        }
        for(let i=0;i<siteModel.count;++i) {
            const b=siteModel.get(i), at=b.unitId, next=current.get(at)
            // A sale or a retreat into fog is not a hit. Only the owner
            // knows a lookout fell once its line of sight has disappeared.
            if(!next && (b.owner===seat ? d.lost!==at : !d.shots?.some(s=>s[1]===at))) continue
            if(!next || next[3]<b.hp) {
                // Keep an attack on our castle visible even during a simultaneous skirmish.
                if(b.owner===seat && (!alarm.running || threatened!==home || at===home)) {
                    threatened=at
                    alarm.restart()
                }
                if(!d.shots?.some(s=>s[1]===at))impact(at,false,b.owner===seat)
            }
            else if(b.job && !next[4] && b.owner===seat) impact(at,true,false)
        }
        // Each cell keeps its building and avatar when other sites change.
        function links(at,side) {
            const col=at%cols
            return (col<cols-1 && walls.get(at+1)===side ? 1:0) |
                   (walls.get(at+cols)===side ? 2:0) |
                   (col>0 && walls.get(at-1)===side ? 4:0) |
                   (walls.get(at-cols)===side ? 8:0)
        }
        siteModel.reconcile(current,b=>({
            links:b[2]===10 ? links(b[0],b[1]%2) : 0,
            owner:b[1], kind:b[2], hp:b[3], job:b[4], remaining:b[5], queued:(b[6]?.length || 1)-1
        }))
    }
    onDChanged: {
        if(!d.sites) return
        if(scenery?.exposed && siteModel) syncSites(d.sites)
        if(mode==="supply" && !isSupplyCell(cell))reset()
        // In the overview the HUD already shows the totals. Keep the squad count clear.
        if(scenery?.exposed && villageDetail && lastGold>=0 && (d.gold>lastGold || d.wood>lastWood)) {
            gainGold=Math.max(0,d.gold-lastGold)
            gainWood=Math.max(0,d.wood-lastWood)
            if (gainWood && !lumberShown && d.workers>d.miners) {
                lumberShown=true
                lumber.launch()
                cue("game-tower",true)
            }
            // Later trips keep the visual tally without repeating the lesson sound.
            delivery.restart()
        }
        if(d.monument && d.monument[1]!==priorHolder) {
            priorHolder=d.monument[1]
            if(scenery?.exposed && priorHolder>=0) {
                relay.restart()
                impact(d.monument[0],priorHolder===seat%2,true)
            }
        }
        let blows, attacks
        if(d.shots?.length && scenery?.travelActive && missiles) {
            blows=new Map()
            attacks=new Map()
            // Coincident projectiles obscure the same pixels. Count all hits
            // in the simulation but draw each trajectory once per volley.
            const paths=new Set()
            for(const shot of d.shots) {
                const key=(shot[0]*cols*rows+shot[1])*people.length+shot[2]
                if(paths.has(key))continue
                paths.add(key)
                if(shot[2]>0) attacks.set(shot[0]*people.length+shot[2],shot[1])
                const bolt=missiles.fire(shot)
                if(bolt && bolt.kind!==5 && !blows.has(bolt.end))blows.set(bolt.end,bolt)
            }
        }
        if(scenery?.exposed && fighters)syncFighters(blows)
        if(attacks?.size)missiles.volley(attacks)
        lastGold=d.gold;lastWood=d.wood
        if(((mode==="site" || mode==="rally") && !d.sites.some(b=>b[0]===cell && b[1]===seat)) ||
           (individual && !d.units.some(u=>u[0]===individual)) || !d.alive[seat]) reset()
        if(game?.phase==="finished") ending.restart()
    }
    Timer { id: ending; interval: 1050 }
    Timer { id: relay; interval: 1800 }
    Timer { id: delivery; interval: 950 }
    Timer { id: ping; interval: 1350 }
    Rectangle { anchors.fill: parent; color:"#0d282d" }
    ArcadeViewport {
        id: viewport
        gameId:"frontier"
        interactive:root.mode!=="wall"
        anchors.left:parent.left;anchors.right:root.lowLandscape?tray.left:parent.right
        anchors.top:hud.bottom;anchors.bottom:root.lowLandscape?parent.bottom:tray.top
        readonly property real aspect: root.rows*.8/root.cols
        mapWidth: Math.max(1,Math.min(width,height/aspect))
        mapHeight: mapWidth*aspect
        // Keep the mines and woods around the village in frame, even when
        // the command strip leaves a short landscape viewport.
        detailZoom: Math.max(1.3,Math.min(92,width/7.8,Math.max(25,height/6.4))*root.cols/mapWidth)
        startClose:true
        // This map keeps its axes when the device rotates. Reframe on the last
        // chosen landmark instead of pulling the camera back to the village.
        property point landmark:Qt.point(-1,-1)
        // Leaving detail view explicitly resets the next zoom to the castle.
        onEnlargedChanged:if(!enlarged)landmark=Qt.point(-1,-1)
        home: landmark.x>=0 ? landmark : Qt.point((root.home%root.cols+.5+root.direction*.27)/root.cols,
                                                (Math.floor(root.home/root.cols)+.5)/root.rows)
        function visit(at) {
            landmark=Qt.point(root.px(at)/mapWidth,root.py(at)/mapHeight)
            frame(true)
        }
        onMovementEnded:if(enlarged && manualView)
            landmark=Qt.point((area.x+area.width/2)/mapWidth,(area.y+area.height/2)/mapHeight)
        ArcadeViewport.Contact {
            id:edgeAlert
            objectName:"frontierAlert"
            parent: viewport
            camera: viewport
            urgent: true
            destination: Qt.point(root.px(root.threatened),root.py(root.threatened))
            edge: alarm.running ? viewport.outsideEdge(destination.x,destination.y) : -1
            onClicked:viewport.landmark=Qt.point(destination.x/viewport.mapWidth,destination.y/viewport.mapHeight)
            Accessible.name: (root.threatened===root.home ? root.buildings[0] : qsTranslate("ArcadePane","Damage"))+" !"
        }
        ArcadeViewport.Surface {
            id: field
            objectName:"frontierWorld"
            camera:viewport
            LayoutMirroring.enabled:false
            LayoutMirroring.childrenInherit:true
            // The full texture paints separately. A turn towards an ongoing battle can
            // precede its first frame. Paint that destination, even on reconnect.
            Rectangle {
                id:firstGround
                objectName:"frontierFirstGround"
                anchors.fill:parent; visible:!land.ready
                color:scenery.season===3?"#9fced1":scenery.season===2?"#b78d50":"#799847"
                // A one-pixel forest marker only works at map scale.
                TacticalMap {
                    visible:!viewport.enlarged
                    displayWidth:field.width; displayHeight:field.height
                    grass:firstGround.color
                }
                Loader {
                    id:village
                    objectName:"frontierFirstVillage"
                    active:parent.visible && viewport.enlarged
                    // Cover the viewport plus a one-cell margin, without
                    // allocating a square canvas on tall or wide screens.
                    readonly property int rx:Math.min(10,Math.ceil(viewport.width/(2*root.tile*viewport.detailZoom))+1)
                    readonly property int ry:Math.min(10,Math.ceil(viewport.height/(2*root.rowHeight*viewport.detailZoom))+1)
                    readonly property int targetCell:viewport.landmark.x<0 ? root.home :
                        Math.min(root.cols-1,Math.floor(viewport.landmark.x*root.cols))+
                        Math.min(root.rows-1,Math.floor(viewport.landmark.y*root.rows))*root.cols
                    onTargetCellChanged:if(item)item.requestPaint()
                    width:land.step*(2*rx+1); height:Math.round(land.step*.4)*2*(2*ry+1)
                    x:root.px(targetCell)-(rx+.5)*root.tile; y:root.py(targetCell)-(ry+.5)*root.rowHeight
                    transform:Scale { xScale:field.width/land.width; yScale:field.height/land.height }
                    sourceComponent: SceneCanvas {
                        onPaint: {
                            const c=getContext("2d"), x=village.targetCell%root.cols, y=Math.floor(village.targetCell/root.cols)
                            const rx=village.rx, ry=village.ry
                            c.reset()
                            c.fillStyle=firstGround.color
                            c.fillRect(0,0,width,height)
                            c.scale(width/((rx*2+1)*72),height/((ry*2+1)*57))
                            c.translate((rx-x)*72,(ry-y)*57)
                            World.reveal(c,land.known,"",root.cols,land.seed,root.homes,root.statue,
                                         land.season,land.layout,{x,y,rx,ry})
                        }
                    }
                }
            }
            SceneCanvas {
                id: land
                objectName:"frontierLand"
                property bool ready: false
                opacity: ready ? 1 : 0
                onPainted: ready = !!painted
                readonly property string known: root.terrain.toUpperCase()
                readonly property int seed: scenery.seed
                readonly property int season: scenery.season
                readonly property int layout: root.d.landscape??0
                onSeasonChanged: refreshGround()
                onLayoutChanged: refreshGround()
                property string painted: ""
                // Canvas allocates at device scale. Cap the backing store on dense
                // displays and keep shoreline joins at whole cell centres.
                readonly property int step: 2*Math.ceil((root.rows>49 ? 18 : root.rows>39 ? 23 : 27)
                                                        /Math.max(1,Screen.devicePixelRatio/1.5))
                width:step*root.cols; height:Math.round(step*.4)*2*root.rows
                // Share the scene's render loop. A private Canvas queue can
                // leave both clients waiting for terrain even after the match.
                renderStrategy: Canvas.Cooperative
                transform: Scale { xScale: field.width/land.width; yScale: field.height/land.height }
                onKnownChanged: if(visible && painted!==known) requestPaint()
                function refreshGround() {
                    ready=false
                    painted=""
                    if(visible && available) requestPaint()
                }
                onSeedChanged: refreshGround()
                onHeightChanged: refreshGround()
                onWidthChanged: refreshGround()
                onAvailableChanged: refreshGround()
                onVisibleChanged: if(visible) refreshGround()
                onPaint: {
                    // Snapshot the QML strings once, as in the fog layer. Looking up
                    // the whole map across the QML boundary per tile stalls movement.
                    const cells=known
                    const old=painted
                    if(!visible || !cells || old===cells)return
                    const c=getContext("2d")
                    if(!old) {
                        c.reset()
                        c.scale(width/(root.cols*72),height/(root.rows*57))
                        World.meadow(c,root.cols*72,root.rows*57,seed,season,layout)
                    }
                    World.reveal(c,cells,old,root.cols,seed,root.homes,root.statue,season,layout)
                    painted=cells
                }
            }
            Repeater {
                id:depots
                readonly property var hubs:root.sites.filter(b=>b[1]===root.seat && (b[2]===0 || b[2]===9) && b[4]!==1)
                readonly property string roads:root.d.haul?.join("/")+"/"+root.sites.filter(b=>b[1]===root.seat).map(b=>b[0]).join(",")
                model:hubs.length
                // Each village caches only its local roads and fields.
                delegate:SceneCanvas {
                    required property int index
                    readonly property int hub:depots.hubs[index]?.[0]??-1
                    readonly property string paths:depots.roads
                    width:660;height:528
                    x:root.px(hub)-6*root.tile; y:root.py(hub)-6*root.rowHeight
                    transform:Scale {xScale:root.tile/55;yScale:root.rowHeight/44}
                    visible:hub>=0 && root.alive && viewport.inView(x,y,12*root.tile)
                    onHubChanged:requestPaint()
                    onPathsChanged:if(visible)requestPaint()
                    onVisibleChanged:if(visible)requestPaint()
                    onPaint:if(visible) World.roads(getContext("2d"),hub,root.sites,root.cols,root.seat,
                        root.mineBase===hub?root.mine:null,root.distance(root.depot,hub)<=5?root.wood:null,root.depot,scenery.season)
                }
            }
            // One filtered texel per cell blends explored ground into fog without blurring the artwork.
            SceneCanvas {
                id: fog
                readonly property string mask: root.terrain
                property string painted: ""
                width:root.cols+2;height:root.rows+2
                x:-root.tile;y:-root.rowHeight
                smooth:true
                transform: Scale { xScale: root.tile; yScale: root.rowHeight }
                onMaskChanged: if(visible) requestPaint()
                onAvailableChanged: if(available) {painted="";requestPaint()}
                onVisibleChanged: if(visible) {painted="";requestPaint()}
                onPaint: {
                    if(!visible)return
                    const c=getContext("2d"), cells=mask, old=painted, cols=root.cols
                    if(!old || old.length!==cells.length) {
                        c.reset()
                        c.fillStyle="#0d282d";c.fillRect(0,0,width,height)
                    }
                    for(const i of World.changes(cells,old)) {
                        const t=cells[i]
                        if(!old && t==="?")continue
                        const x=i%cols+1, y=Math.floor(i/cols)+1
                        c.clearRect(x,y,1,1)
                        if(t!=="?" && t===t.toUpperCase())continue
                        c.fillStyle=t==="?"?"#0d282d":"#b0102b32"
                        c.fillRect(x,y,1,1)
                    }
                    painted=cells
                }
            }
            Repeater {
                model:contacts
                delegate:Rectangle {
                    required property int at
                    objectName:"frontierLastSeen"
                    z:2;width:20;height:width;radius:width/2
                    scale:1/viewport.zoom*(root.distant?.55:1)
                    x:root.px(at)-width/2;y:root.py(at)-height/2
                    color:"#d0281f34";border.color:"#ffca79"
                    Text {
                        anchors.centerIn:parent
                        text:"?";font.bold:true;font.pixelSize:14;color:"#ffd28d"
                    }
                    NumberAnimation on opacity { from:.95;to:.24;duration:8000;running:visible }
                }
            }
            Repeater {
                id:sources
                model:2
                delegate:Item {
                    id:source
                    required property int index
                    readonly property int at:root.d.haul?.[1+2*index]??-1
                    objectName:"frontierSource_"+at
                    readonly property bool blocked:!!(root.d.blocked & (1<<index))
                    visible:at>=0 && (blocked || !root.distant || root.mode==="work") && viewport.inView(x,y,width)
                    z:3;width:root.tile*.46;height:width
                    x:root.px(at)+root.tile*.13;y:root.py(at)-root.rowHeight*.72
                    Rectangle {
                        anchors.centerIn:parent
                        width:24;height:width;radius:width/2
                        color:source.blocked?"#932f35":"#df1a3137"
                        border.color:root.cell===source.at?"white":source.blocked?"#ffcc76":"#dda955"
                        border.width:1.3
                        scale:(root.tile*viewport.zoom<14?.62:source.visible && source.blocked?1+.16*scenery.pulse(1150):1)/viewport.zoom
                        Emblem {
                            anchors.centerIn:parent
                            width:parent.width*.78;height:width
                            icon:source.index?"wood":"gold"
                        }
                        Text {
                            visible:root.mode==="work"
                            anchors.left:parent.right;anchors.verticalCenter:parent.verticalCenter
                            text:"+";font.pixelSize:20;font.bold:true
                            color:"#ffedb4";style:Text.Outline;styleColor:"#153339"
                        }
                        Rectangle {
                            visible:source.blocked;anchors.centerIn:parent
                            width:parent.width*.84;height:2.5;rotation:-45
                            color:"#fff4de";radius:1
                        }
                    }
                }
            }
            SceneCanvas {
                id: captureArea
                objectName:"frontierCapture"
                visible: root.statue>=0
                width:384; height:384
                x:root.px(root.statue)-width/2; y:root.py(root.statue)-height/2
                transform: Scale {
                    origin.x:captureArea.width/2; origin.y:captureArea.height/2
                    xScale:2*root.costs.radius*root.tile/captureArea.width
                    yScale:2*root.costs.radius*root.rowHeight/captureArea.height
                }
                readonly property real progress: root.monument[2] ? root.monument[2]/root.costs.capture :
                    root.monument[1]===-1 ? 0 : root.monument[1]===0 ? 1 : -1
                readonly property int pressure: root.d.pressure || 0
                SceneMotion.Travel {
                    id:claims
                    clock:scenery; duration:captureArea.pressure?460:160; animate:captureArea.visible
                    destination:captureArea.pressure ? Qt.point(captureArea.pressure/100,1-captureArea.pressure/100)
                        : Qt.point(Math.max(0,captureArea.progress),Math.max(0,-captureArea.progress))
                }
                readonly property real first:claims.cx
                readonly property real second:claims.cy
                onFirstChanged: requestPaint()
                onSecondChanged: requestPaint()
                onPaint: {
                    const c=getContext("2d"), top=-Math.PI/2, tau=Math.PI*2
                    c.reset();c.scale(width/100,height/100)
                    c.beginPath();c.arc(50,50,47,0,tau)
                    c.fillStyle="#17ffe4a0";c.fill()
                    c.strokeStyle="#cb142f34";c.lineWidth=6;c.stroke()
                    c.strokeStyle="#a5ffd993";c.lineWidth=3.5;c.stroke()
                    // One track. During a contest the statue itself retains the owner's colour.
                    for(let side=0;side<2;++side) {
                        const share=side ? Math.min(second,1-first) : first
                        if(share<=0)continue
                        c.beginPath()
                        c.arc(50,50,47,top,top+(side?-1:1)*tau*share,side===1)
                        c.strokeStyle=root.color(side);c.lineWidth=4;c.stroke()
                    }
                }
            }
            Item {
                id:shrine
                objectName:"frontierMonument"
                visible:root.statue>=0
                x:root.px(root.statue)-width/2;y:root.py(root.statue)-height*.84
                width:root.tile*1.14;height:width
                Emblem {
                    anchors.fill:parent;anchors.bottomMargin:parent.height*.2
                    icon:"statue";ink:root.banner
                    Accessible.role:Accessible.StaticText
                    Accessible.name:root.tribute
                }

            }
            Repeater {
                model:root.homes.length
                delegate: Text {
                    required property int index
                    readonly property int cell: root.homes[index]||0
                    visible: !!root.d.alive?.[index] && !root.sites.some(b=>b[0]===cell)
                    x:root.px(cell)-width/2;y:root.py(cell)-height/2
                    text:"◇"; color:root.color(index); font.pixelSize:root.tile
                }
            }
            SceneCanvas {
                visible: root.mode==="build" && root.cell>=0
                width:88;height:70
                x:root.px(root.cell)-width/2;y:root.py(root.cell)-height/2
                scale:root.tile/80
                onPaint: {
                    const c=getContext("2d"); c.reset()
                    c.fillStyle="#67482516"; c.fillRect(6,5,76,60)
                    c.strokeStyle="#fff7c0"; c.lineWidth=1.5; c.strokeRect(6,5,76,60)
                    c.lineCap="round"
                    for(let i=0;i<4;i++) {
                        c.save(); c.translate(i%2?82:6,i>1?65:5); c.scale(i%2?-1:1,i>1?-1:1)
                        Art.line(c,[0,16,0,0,17,0],"#986429",7)
                        Art.line(c,[0,16,0,0,17,0],"#ffe495",4)
                        c.restore()
                    }
                }
                Emblem { icon:"repair";width:45;height:45;anchors.centerIn:parent }
            }
            Item {
                visible:root.rally>=0
                z:3
                x:root.px(root.rally);y:root.py(root.rally)
                readonly property real dx:root.px(root.cell)-x
                readonly property real dy:root.py(root.cell)-y
                Rectangle {
                    y:-height/2; width:Math.hypot(parent.dx,parent.dy)
                    height:Math.max(1.7/root.camera.zoom,root.tile*.042)
                    transformOrigin:Item.Left
                    rotation:Math.atan2(parent.dy,parent.dx)*180/Math.PI
                    color:"#bfffdd74"
                }
                Emblem {
                    objectName:"frontierRallyFlag"
                    x:-width/2;y:-height*.83
                    width:Math.max(24/root.camera.zoom,root.tile*.7);height:width
                    icon:"flag";ink:root.color(root.seat)
                }
            }
            Emblem {
                readonly property bool inFog:root.marchLead>=0 && root.terrain[root.marker]==="?"
                readonly property int at:root.waypoint>=0 ? root.waypoint : root.marker
                visible:root.waypoint>=0 || (inFog && root.mode==="main" && !ping.running)
                x:root.px(at)-width/2;y:root.py(at)-height*.82;z:4
                width:Math.max(25/viewport.zoom,root.tile*.7);height:width
                icon:"flag";ink:root.waypoint>=0 ? root.color(root.seat) : march.ink
            }
            SceneMotion.Trace {
                id:march
                objectName:"frontierMarchTrace"
                zoom:viewport.zoom
                z:4
                from:Qt.point(0,0)
                to:Qt.point(root.px(root.marker),root.py(root.marker))
                ink:"#fff099"
                duration:700
            }
            Rectangle {
                visible:root.cell<0 && ping.running
                width:72;height:72;radius:36
                scale:root.tile/76
                x:root.px(root.marker)-width/2;y:root.py(root.marker)-height/2
                color:"#55ffe995";border.color:"#fff099";border.width:3
            }
            Repeater {
                model:Math.min(root.span,root.costs.build[10].max)
                delegate:Rectangle {
                    required property int index
                    readonly property int at:root.cell+(root.wallEnd<root.cell?-1:1)*index*root.wallStep
                    x:root.px(at)-width/2;y:root.py(at)-height/2
                    z:3; width:root.tile; height:root.rowHeight
                    color:root.fits?"#6658e49b":"#89c43123";border.color:root.fits?"#ffe09b":"#ff8b65"
                    border.width:1.6/viewport.zoom
                    Emblem {anchors.centerIn:parent;icon:"house10";width:parent.width;height:width;opacity:.82}
                }
            }
            DragHandler {
                enabled:root.mode==="wall"
                target:null
                onActiveTranslationChanged:if(active) {
                    const p=centroid.position
                    if(p.x>=0 && p.y>=0 && p.x<field.width && p.y<field.height)
                        root.wallAt(Math.floor(p.x/root.tile)+Math.floor(p.y/root.rowHeight)*root.cols)
                }
                onGrabChanged:(transition,point)=>{
                    if(transition===PointerDevice.UngrabExclusive && root.mode==="wall")root.placeWall()
                }
            }
            TapHandler {
                gesturePolicy:TapHandler.DragThreshold
                // Remember the fighter under the finger at press time. Resolve the
                // closest drawn centre once, even if ranks cross before release.
                property int pressedUnit:0
                property int resource:-1
                property Item pressedWorker
                onPressedChanged: {
                    if(!pressed)return
                    pressedUnit=0
                    resource=-1
                    pressedWorker=null
                    if(cursor.activeFocus)cursor.focus=false
                    if(root.directing)return
                    const p=point.position
                    // One recognizer owns the marker and the ground underneath.
                    // Otherwise the same tap sends the identical job twice.
                    for(let i=0;i<sources.count;++i) {
                        const s=sources.itemAt(i)
                        if(s?.visible && Math.hypot(s.x+s.width/2-p.x,s.y+s.height/2-p.y)<=18/viewport.zoom) {
                            resource=s.at
                            return
                        }
                    }
                    const reach=point.device.type===PointerDevice.TouchScreen && !root.distant ? 22/viewport.zoom : 0
                    let best=Infinity
                    for(let i=0;i<army.count;++i) {
                        const u=army.itemAt(i)
                        if(!u?.selectable)continue
                        const dx=p.x-u.x-u.width/2,dy=p.y-u.y-u.height/2
                        if(Math.max(Math.abs(dx),Math.abs(dy))>Math.max(reach,u.width/2))continue
                        const distance=dx*dx+dy*dy
                        if(distance>=best)continue
                        best=distance
                        pressedUnit=u.unitId
                    }
                    if(!pressedUnit && root.mode==="main")for(let i=0;i<hands.count;++i) {
                        const hand=hands.itemAt(i)
                        if(hand?.visible && hand.opacity>.4 && hand.contains(Qt.point(p.x-hand.x,p.y-hand.y))) {
                            pressedWorker=hand
                            break
                        }
                    }
                }
                onTapped: {
                    if(resource>=0) {root.pick(resource);return}
                    if(pressedUnit) {
                        const fighter=root.units.find(u=>u[0]===pressedUnit && u[1]===root.seat)
                        if(fighter && !root.directing)root.aim(pressedUnit,fighter[2])
                        return
                    }
                    const p=point.pressPosition
                    const row=p.y/root.rowHeight
                    const at=Math.floor(p.x/root.tile)+Math.floor(row)*root.cols
                    // The keep projects into the next tile. Keep a strip of grass
                    // accessible behind it, and never redirect an explicit order.
                    const roof=at+root.cols===root.home && row%1>=.25 &&
                               !root.directing && !root.sites.some(b=>b[0]===at)
                    const target=roof ? root.home : at
                    // Miners pass behind the keep. Woodcutters cross in front.
                    if(pressedWorker && !(pressedWorker.miner && target===root.home) && !root.isSupplyCell(target)) {
                        root.run("work")
                        return
                    }
                    root.pick(target)
                }
            }
            Repeater {
                model:siteModel
                delegate: Item {
                    id: site
                    objectName:"frontier_site_"+cell
                    z:1
                    required property int unitId
                    required property int owner
                    required property int kind
                    required property int hp
                    required property int job
                    required property int remaining
                    required property int queued
                    required property int links
                    readonly property int cell:unitId
                    readonly property bool busy:job>0
                    readonly property bool castle:kind===0
                    opacity:root.emphasis(owner)
                    x:root.px(cell)-width/2;y:root.py(cell)-height*(castle?.63:.60)
                    width:root.tile*(castle?2.06:site.kind===10?1.13:1.32);height:width
                    visible:viewport.inView(x-width/2,y-height,width*2)
                    SceneCanvas {
                        visible:root.selected?.[0]===site.cell
                        anchors.horizontalCenter:parent.horizontalCenter
                        width:132;height:48;scale:site.width/132
                        y:site.height*.78-height/2
                        onPaint: {
                            const c=getContext("2d");c.reset()
                            Art.oval(c,"#54ffee80",66,24,61,19)
                            c.strokeStyle="#fff099";c.lineWidth=3;c.stroke()
                        }
                    }
                    SceneCanvas {
                        width:132;height:width;anchors.centerIn:parent;scale:site.width/width;smooth:true
                        readonly property int kind:site.kind
                        readonly property string ink:root.color(site.owner)
                        opacity:site.job===1?.59:1
                        onKindChanged:requestPaint()
                        onInkChanged:requestPaint()
                        readonly property int edges:site.links
                        onEdgesChanged:requestPaint()
                        onPaint:{const c=getContext("2d"); c.reset();Art.house(c,kind,66,79,104,ink,true,edges)}
                        Loader {
                            active:site.kind===3
                            x:22;y:9
                            sourceComponent: SceneCanvas {
                                width:88;height:88
                                onPaint:Art.sails(getContext("2d"),44,44,104/96)
                                rotation:site.visible && scenery.activeScene && site.job!==1 && root.game.phase==="playing"
                                    ? scenery.phase(12000)*360 : 0
                            }
                        }
                    }
                    Loader {
                        active:site.visible && site.job!==1 && site.hp<root.costs.hp[site.kind]*.63
                        x:site.width*.43;y:site.height*.02;width:site.width*.52;height:width
                        sourceComponent:SceneMotion.Blaze {
                            sourceIndex:site.cell;clock:scenery;severe:site.hp<root.costs.hp[site.kind]*.3
                        }
                    }
                    UnitHealth {
                        clock:scenery
                        x:parent.width*.15;y:parent.height*.92;width:parent.width*.7;height:Math.max(3/viewport.zoom,root.tile*.083)
                        fraction:site.hp/root.costs.hp[site.kind]
                        tint:root.color(site.owner); player:site.owner; zoom:viewport.zoom; local:site.owner===root.seat
                    }
                    Loader {
                        active:site.visible && site.busy; anchors.centerIn:parent
                        scale:Math.min(1,viewport.zoom/2)/viewport.zoom
                        sourceComponent: ArcadeToken.Counter {
                            objectName:"frontierClock_"+site.cell; mark:"control"
                            text:site.remaining+(site.queued>1?"   ×"+site.queued:"")
                            color:"white";style:Text.Outline;styleColor:"#1b2036";font.pixelSize:15
                        }
                    }
                    Loader {
                        active:site.visible && site.busy && root.selected?.[0]===site.cell
                        anchors.left:parent.horizontalCenter
                        anchors.bottom:parent.top
                        width:28/viewport.zoom;height:width
                        sourceComponent:Rectangle {
                            radius:width/2;color:"#ec0d292d";border.color:"#ffdb85"
                            Emblem {
                                anchors.centerIn:parent;width:parent.width*.76;height:width
                                icon:site.job===2 ? "person"+(root.recruits[0]??0) :
                                     site.job===3 ? "research" : "repair"
                                objectName:"frontierJob_"+icon
                            }
                        }
                    }
                    Loader {
                        active:site.castle
                        anchors.horizontalCenter:parent.horizontalCenter
                        y:-root.tile*.53;width:root.tile*.62;height:width
                        sourceComponent: Item {
                            ArcadeAvatar {
                                anchors.centerIn:parent
                                width:48;height:width;scale:parent.width/width
                                focusBoard:root; pane:root.pane;seat:site.owner
                            }
                        }
                    }
                }
            }
            Repeater {
                id:hands
                model:root.alive?root.d.workers:0
                delegate: Item {
                    id:hand
                    objectName:"frontierWorker_"+index
                    required property int index
                    readonly property bool miner:index<root.d.miners
                    readonly property real phase: ((root.tick+index*root.costs.workerOffset)%root.costs.cycle)/root.costs.cycle
                    readonly property real progress: 1-Math.abs(2*phase-1)
                    readonly property var path:miner?root.mine:root.wood
                    readonly property real t:.18+.82*progress
                    width:root.tile*.55;height:width
                    visible:!!path && viewport.inView(x-width,y-height,width*3)
                    // Miners return behind the castle. Woodcutters approach from the foreground.
                    z:miner ? 0 : 2
                    opacity: root.emphasis(root.seat)*Math.min(1,progress*6)
                    rotation:visible && scenery.activeScene ? (miner?-1:1)*12*Math.max(0,1-Math.abs(phase-.5)*18) : 0
                    transformOrigin:Item.Bottom
                    SceneMotion.Travel {
                        id:haul; stride:.88
                        clock:scenery;duration:192;animate:hand.visible
                        destination:hand.path ? Qt.point((hand.index%2?.09:-.09)+2*(1-hand.t)*hand.t*hand.path.mx+hand.t*hand.t*hand.path.x,
                            .15*(1-hand.t)*(1-hand.t)+2*(1-hand.t)*hand.t*hand.path.my+hand.t*hand.t*hand.path.y) : Qt.point(0,0)
                    }
                    x:root.px(miner?root.mineBase:root.depot)-width/2+root.tile*haul.cx
                    y:root.py(miner?root.mineBase:root.depot)-height/2+root.rowHeight*haul.cy
                    onPhaseChanged:if(visible && phase>=.5 && phase<.5+1/root.costs.cycle)worker.strike(true)
                    ArcadeFigure {
                        id:worker
                        anchors.fill:parent
                        kind:0; ink:root.color(root.seat); clock:scenery; moving:haul.moving; strideFrame:haul.strideFrame
                        actorId:hand.index; zoom:viewport.zoom; course:Qt.point(haul.heading.x*root.tile,haul.heading.y*root.rowHeight)
                    }
                    Emblem {
                        visible:hand.phase>=.5
                        scale:scenery.activeScene ? 1+.17*Math.sin(Math.PI*hand.progress) : 1
                        Rectangle {
                            z:-1;anchors.fill:parent;anchors.margins:-2;radius:width/2
                            visible:root.statueActive && root.monument[1]===root.seat%2
                            color:"#66ffdc73";border.color:"#ffdb74"
                        }
                        icon:hand.miner?"gold":"wood"
                        x:parent.width*.59;y:parent.height*.4
                        width:parent.width*.46;height:width
                    }
                }
            }
            Repeater {
                id:army
                model:fighters
                delegate: Item {
                    id:unit
                    readonly property alias figure: fighter
                    opacity:root.emphasis(owner)
                    z:selected ? 3.75 : 3+.5*Math.floor(posY/5)/Math.max(1,root.rows*2)
                    required property int unitId
                    required property int size
                    required property bool guarded
                    required property int owner
                    required property int kind
                    required property int posX
                    required property int posY
                    required property int dx
                    required property int dy
                    required property int cell
                    required property int crowd
                    required property int hp
                    readonly property bool selected: owner===root.seat && root.mode==="move" &&
                        (root.individual?unitId===root.individual:(!root.group||kind===root.group))
                    objectName:"frontier_unit_"+unitId
                    readonly property bool selectable:visible && size===1 && !root.directing && owner===root.seat
                    Accessible.role:Accessible.Button
                    Accessible.name:root.people[kind]
                    Accessible.ignored:!selectable
                    Accessible.onPressAction:if(selectable)root.aim(unitId,kind)
                    width:root.tile*(crowd===1?.94:crowd===2?.8:crowd<=4?.67:.56);height:width
                    SceneMotion.Travel {
                        id:travel; stride:unit.kind===2 ? 15 : 11
                        clock:scenery;duration:185
                        destination:Qt.point(unit.posX,unit.posY)
                        animate:unit.visible
                    }
                    property point spacing:Qt.point(dx,dy)
                    Behavior on spacing {
                        enabled:unit.visible && scenery.activeScene
                        PropertyAnimation { duration:travel.duration }
                    }
                    x:((travel.cx+spacing.x)/10+.5)*root.tile-width/2
                    y:((travel.cy+spacing.y)/10+.5)*root.rowHeight-height*.49
                    visible:size>0 && viewport.inView(x,y,width)
                    Loader {
                        active:unit.size>1 && unit.visible
                        anchors.centerIn:parent
                        scale:1/viewport.zoom
                        sourceComponent: Button {
                            id:squad
                            objectName:"frontierSquad_"+unit.owner
                            readonly property bool own:unit.owner===root.seat
                            width:40;height:width;padding:0;text:unit.size
                            Accessible.name:(root.pane.players[unit.owner]?.name || "")+" · "+qsTr("Army")+" × "+text
                            onClicked:{
                                const p=unit.mapToItem(viewport,unit.width/2,unit.height/2)
                                viewport.zoomAt(viewport.detailZoom/viewport.zoom,p.x,p.y)
                            }
                            contentItem:Text {
                                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                                text:squad.text;font.bold:true;font.pixelSize:squad.own?13:11;color:squad.own?"#152535":"white"
                            }
                            leftInset:own?9:11;rightInset:leftInset;topInset:leftInset;bottomInset:leftInset
                            background:Rectangle {
                                radius:width/2;color:squad.own?root.color(unit.owner):"#14202c"
                                border.width:2;border.color:squad.visualFocus||squad.down?"#ffe17b":squad.own?"white":root.color(unit.owner)
                            }
                        }
                    }
                    Loader {
                        // Draw at a stable resolution. A fighter can span only four map units.
                        active:unit.selected && unit.visible
                        anchors.centerIn:parent;anchors.alignWhenCentered:false
                        scale:unit.width/64
                        sourceComponent:Rectangle {
                            width:70;height:width;radius:width/2
                            color:"#44fff8af";border.width:9;border.color:"#512c21"
                            Rectangle {
                                anchors.fill:parent;anchors.margins:3;radius:width/2
                                color:"transparent";border.width:4;border.color:"#fff193"
                            }
                        }
                    }
                    ArcadeFigure {
                        id:fighter
                        visible:unit.size===1
                        anchors.centerIn:parent;anchors.alignWhenCentered:false
                        width:unit.width*.9;height:width
                        styleName:root.terrain[Math.round(travel.cy/10)*root.cols+Math.round(travel.cx/10)]==="W" ? "skiff" : "frontier"
                        kind:unit.kind; ink:root.color(unit.owner)
                        upgraded:unit.owner===root.seat && !!((root.d.tech & (1<<root.costs.train[unit.kind].upgrade)) || (root.d.specialists & (1<<unit.kind)))
                        course:travel.heading.x || travel.heading.y ?
                            Qt.point(travel.heading.x*root.tile,travel.heading.y*root.rowHeight) : Qt.point(unit.owner%2?-1:1,0)
                        clock:scenery; moving:travel.moving; strideFrame:travel.strideFrame
                        actorId:unit.unitId; zoom:viewport.zoom
                    }
                    Loader {
                        active:unit.guarded && unit.visible && !root.distant
                        x:unit.width*.64;y:unit.height*.57
                        width:unit.width*.4;height:width
                        sourceComponent:Emblem { icon:"guard" }
                    }
                    Connections {
                        target:fighter.visible ? missiles : null
                        function onVolley(attacks) {
                            const target=attacks.get(unit.cell*root.people.length+unit.kind)
                            if(target!==undefined)fighter.strike(false,Qt.point(root.px(target)-root.px(unit.cell),
                                                                               root.py(target)-root.py(unit.cell)))
                        }
                    }
                    UnitHealth {
                        clock:scenery; visible:fighter.visible
                        x:parent.width*.18;width:parent.width*.64;height:Math.max(2/viewport.zoom,root.tile*.067);y:parent.height*.866
                        fraction:unit.hp/root.costs.troopHp[unit.kind]; tint:root.color(unit.owner)
                        player:unit.owner; local:unit.owner===root.seat; zoom:viewport.zoom
                    }
                }
            }
            Item {
                id:missiles
                objectName:"frontierVolley"
                z:4
                signal volley(var attacks)
                function fire(shot) {
                    if(!visible || children.length>=28)return
                    const start=shot[0],end=shot[1]
                    if(!viewport.inView(root.px(end),root.py(end)))return
                    return flight.createObject(missiles,{start:start,end:end,kind:shot[2]})
                }
                Component {
                    id:flight
                    SceneMotion.Transient {
                        id:bolt
                        required property int start
                        required property int end
                        required property int kind
                        clock:scenery
                        duration:kind===6?490:melee?340:310
                        windup:kind===0 ? 0 : scenery.releaseTime
                        visible:progress>0
                        // The blade makes contact on its forward stroke. Arrows and
                        // siege shots travel all the way to their destination first.
                        property list<ArcadeFigure> victims
                        readonly property bool contact: progress>=(melee ? .25 : 1)
                        onContactChanged: if(contact && scenery.travelActive) {
                            for(const victim of victims)if(victim?.visible)victim.hit()
                            if(viewport.inView(root.px(end),root.py(end)))
                                root.impact(end,kind===5,false,kind)
                        }
                        readonly property real dx:root.px(end)-root.px(start)
                        readonly property real dy:root.py(end)-root.py(start)
                        readonly property bool arrow:kind===3 || kind===0
                        readonly property bool melee:kind===1 || kind===2
                        readonly property color ink:kind===5?"#8bffae":kind===4?"#cfa0ff":kind===6?"#ff8b38":"#fff0bd"
                        // Sweep at arm's reach. Only projectiles cross the whole gap.
                        readonly property real reach:melee ? .43+.27*progress : progress
                        x:root.px(start)+dx*reach
                        y:root.py(start)+dy*reach-root.tile*(.16+(melee?0:kind===6?.95:.2)*4*progress*(1-progress))
                        rotation: Math.atan2(dy,dx)*180/Math.PI
                        opacity:Math.min(1,(1-progress)*5)
                        Loader {
                            objectName:bolt.melee ? "frontierMelee_"+bolt.end : ""
                            anchors.centerIn:parent
                            width:64;height:width
                            scale:root.tile*(bolt.melee ? 1.1 : bolt.kind===6 ? .86 : .62)/width
                            rotation:bolt.melee ? bolt.progress*142-78 : 0
                            sourceComponent:bolt.melee ? blade : projectile
                        }
                        Component { id:blade; SceneMotion.Sweep {} }
                        Component {
                            id:projectile
                            // Render at a stable resolution before the map zoom.
                            // The tips sit at the impact point even at overview scale.
                            SceneFigure {
                                pixels:64
                                design:"frontier/shot/"+bolt.kind
                                onPaintPose:c=>{
                                    if(bolt.arrow) {
                                        c.path([3,40,16,42,38,42,32,31,61,48,32,65,38,54,16,54,3,56,9,48],
                                               "#562f25","#361923",3)
                                        c.path([6,42,37,46,35,38,57,48,35,58,37,51,6,54,14,48],
                                               "#fff2bc","",0)
                                    } else {
                                        const siege=bolt.kind===6
                                        c.path([2,48,39,34,48,48,39,62],siege?"#eefa7320":bolt.ink,"",0)
                                        c.oval(45,48,16,16,bolt.ink,"#402838")
                                        c.oval(46,47,10,10,siege?"#353647":"#fff7e2","")
                                        c.oval(44,42,5,4,siege?"#a8b1c6":"white","")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Repeater {
                id:impacts
                model:6
                delegate:ArcadeBurst {
                    property int at:0
                    property bool heavy:false
                    width:heavy?104:76;height:width
                    x:root.px(at)-width/2;y:root.py(at)-height/2
                    z:4;scale:root.tile*(heavy?2.45:1.55)/width
                }
            }
            Rectangle {
                objectName:"frontierDelivery"
                z:5;visible:delivery.running && root.villageDetail && viewport.inView(x,y,width)
                onVisibleChanged:if(visible && scenery.activeScene)deposit.restart()
                SequentialAnimation on rotation {
                    id:deposit;running:false
                    NumberAnimation {from:-7;to:3;duration:130}
                    NumberAnimation {to:0;duration:230;easing.type:Easing.OutCubic}
                }
                width:earnings.implicitWidth+12;height:22;radius:6
                transformOrigin:Item.Center
                scale:Math.min(1,viewport.zoom/2)/viewport.zoom
                x:root.px(root.home)-root.direction*root.tile*1.6-width/2
                y:root.py(root.home)-root.tile*.62-height/2
                color:"#e00b2928";border.color:"#cccfac63"
                Row {
                    id:earnings
                    anchors.centerIn:parent; spacing:3
                    Text { visible:root.gainGold>0;text:"+"+root.gainGold;color:"#ffe399";font.bold:true;font.pixelSize:13 }
                    Emblem { visible:root.gainGold>0;icon:"gold";width:16;height:16 }
                    Text { visible:root.gainWood>0;text:"+"+root.gainWood;color:"#ffe399";font.bold:true;font.pixelSize:13 }
                    Emblem { visible:root.gainWood>0;icon:"wood";width:16;height:16 }
                }
            }
        }
    }
    SceneCanvas {
        anchors.centerIn:viewport
        width:320;height:320
        smooth: GraphicsInfo.api!==GraphicsInfo.Software
        transformOrigin:Item.Center
        transform:Scale { origin.x:160;origin.y:160;xScale:viewport.width/320;yScale:viewport.height/320 }
        onPaint:{
            const c=getContext("2d");c.reset()
            const edges=c.createRadialGradient(160,160,91,160,160,227)
            edges.addColorStop(0,"#00092527");edges.addColorStop(.58,"#15092527")
            edges.addColorStop(1,"#83092527")
            c.fillStyle=edges;c.fillRect(0,0,320,320)
        }
    }
    ArcadeLandscape {
        id:scenery; scene:"frontier"; match:root.game.id || ""; created:root.game.created || 0
        anchors.fill:viewport
        // Keep keyboard focus above clouds and night tint, clipped to the battlefield.
        ArcadeBoard.GridCursor {
            id:cursor
            objectName:"frontierCursor"
            home:root.home;columns:root.cols;rows:root.rows
            zoom:1
            width:root.tile*viewport.zoom;height:root.rowHeight*viewport.zoom
            x:viewport.insetX+column*width-viewport.contentX
            y:viewport.insetY+row*height-viewport.contentY
            enabled:root.alive
            Accessible.name:Info.title("frontier")
            Accessible.description:{
                if(!activeFocus)return coordinates
                const building=root.sites.find(b=>b[0]===at && b[1]===root.seat)
                return building ? root.buildings[building[2]]+" · "+coordinates : coordinates
            }
            onReveal:viewport.revealControl(cursor)
            onChoose:root.pick(at)
            canCancel:root.mode!=="main"
            onCancel:root.reset()
        }
        onExposedChanged: {
            // Resume at the live positions, without replaying unseen travel or damage.
            if(exposed) {
                root.forgetContacts()
                root.syncFighters()
                root.syncSites(root.sites)
            } else {
                fighters.clear()
                siteModel.clear()
            }
        }
    }
    Rectangle {
        anchors.bottom:viewport.bottom;anchors.bottomMargin:8
        anchors.horizontalCenter:viewport.horizontalCenter
        visible:relay.running
        color:"#ed112a28";radius:7
        width:Math.min(viewport.width-12,bonus.implicitWidth+20);height:30
        border.color:root.banner
        RowLayout {
            id:bonus
            anchors.fill:parent;anchors.margins:5;spacing:4
            Emblem {icon:"statue";ink:root.banner;implicitWidth:21}
            Text {
                Layout.fillWidth:true;Layout.minimumWidth:0
                color:root.banner;font.bold:true;font.pixelSize:12;text:root.control
                fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;elide:Text.ElideRight
            }
            Text {visible:root.statueActive;text:"+1";font.bold:true;color:"#ffdb77"}
            Emblem {visible:root.statueActive;icon:"gold";implicitWidth:16}
            Text {visible:root.statueActive;text:"+1";font.bold:true;color:"#ffd5a1"}
            Emblem {visible:root.statueActive;icon:"wood";implicitWidth:16}
        }
    }
    // The tactical map uses only cells already revealed by the host.
    component TacticalMap: SceneCanvas {
        id:map
        required property real displayWidth
        required property real displayHeight
        property color grass:"#8bb86b"
        width:root.cols; height:root.rows; smooth:false
        transform: Scale { xScale:map.displayWidth/root.cols; yScale:map.displayHeight/root.rows }
        readonly property string mask:root.terrain
        property string painted:""
        onMaskChanged:if(visible)requestPaint()
        onAvailableChanged:if(available){painted="";requestPaint()}
        onVisibleChanged:if(visible){painted="";requestPaint()}
        onPaint:{
            if(!visible)return
            const c=getContext("2d"),cells=mask,cols=root.cols,old=painted,meadow=grass
            if(old.length!==cells.length)c.reset()
            for(const i of World.changes(cells,old)) {
                const x=i%cols,y=Math.floor(i/cols)
                if(cells[i]==="?"){c.clearRect(x,y,1,1);continue}
                const k=cells[i].toUpperCase(),lit=k===cells[i]
                c.fillStyle=k==="W"?(lit?"#39bbdc":"#225d78"):k==="B"?"#ffd176":
                            k==="R"?(lit?"#adb9cd":"#586379"):k==="F"?(lit?"#1a4c34":"#20382c"):k==="M"?(lit?"#f5cb4d":"#a68a48"):
                            lit?meadow:"#49644d"
                c.fillRect(x,y,1,1)
            }
            painted=cells
        }
    }
    Rectangle {
        id:mini
        objectName:"frontierOverview"
        // On short screens keep the command side of the starting village clear.
        readonly property bool leading: viewport.height<305 && root.direction===1
        anchors.top:hud.bottom; anchors.topMargin:7
        // Changing both horizontal anchors on rotation can stretch the map permanently.
        x:leading ? 7 : viewport.width-width-7
        width:Math.min(136,root.width*.24,viewport.height*.28/viewport.aspect)
        height:width*viewport.aspect
        visible:viewport.enlarged && height>=28
        color:"#e9112935";radius:5;border.color:"#dfcd87"
        TacticalMap {
            id:overview
            x:3; y:3
            displayWidth:mini.width-6; displayHeight:mini.height-6
        }
        Repeater {
            model:contacts
            delegate:Rectangle {
                required property int at
                x:3+(at%root.cols+.5)*overview.displayWidth/root.cols-width/2
                y:3+(Math.floor(at/root.cols)+.5)*overview.displayHeight/root.rows-height/2
                width:5;height:5;rotation:45;color:"#ffc47d";border.color:"#371f26"
            }
        }
        Repeater {
            model:root.homes.length
            delegate: Rectangle {
                required property int index
                readonly property int c:root.homes[index]||0
                x:3+(c%root.cols+.5)*overview.displayWidth/root.cols-width/2
                y:3+(Math.floor(c/root.cols)+.5)*overview.displayHeight/root.rows-height/2
                width:6;height:6;visible:!!root.d.alive?.[index]
                color:root.color(index);border.color:"#192137"
            }
        }
        Rectangle {
            x:3+Math.max(0,viewport.contentX-viewport.insetX)*overview.displayWidth/(viewport.zoom*viewport.mapWidth)
            y:3+Math.max(0,viewport.contentY-viewport.insetY)*overview.displayHeight/(viewport.zoom*viewport.mapHeight)
            width:Math.min(overview.displayWidth,viewport.width*overview.displayWidth/(viewport.zoom*viewport.mapWidth))
            height:Math.min(overview.displayHeight,viewport.height*overview.displayHeight/(viewport.zoom*viewport.mapHeight))
            color:"transparent";border.color:"white"
        }
        Rectangle {
            visible:root.statue>=0
            x:3+(root.statue%root.cols+.5)*overview.displayWidth/root.cols-width/2
            y:3+(Math.floor(root.statue/root.cols)+.5)*overview.displayHeight/root.rows-height/2
            width:7;height:7;rotation:45
            color:root.banner;border.color:"#261c1c"
        }
        Rectangle {
            objectName:"frontierMarchDestination"
            visible:root.marchLead>=0
            x:3+(root.marker%root.cols+.5)*overview.displayWidth/root.cols-width/2
            y:3+(Math.floor(root.marker/root.cols)+.5)*overview.displayHeight/root.rows-height/2
            width:13;height:width;radius:width/2
            color:"transparent";border.color:march.ink;border.width:2
        }
        Rectangle {
            objectName:"frontierMarchPosition"
            visible:root.marchLead>=0
            x:3+(root.marchLead%root.cols+.5)*overview.displayWidth/root.cols-width/2
            y:3+(Math.floor(root.marchLead/root.cols)+.5)*overview.displayHeight/root.rows-height/2
            width:7;height:width;radius:width/2
            color:root.color(root.seat);border.color:march.ink
        }
        MouseArea {
            anchors.fill:parent
            // A tap directs the army. Swiping across the inset must not send it.
            property point down
            onPressed: mouse=>down=Qt.point(mouse.x,mouse.y)
            onPositionChanged: mouse=>{
                if(pressed && Math.hypot(mouse.x-down.x,mouse.y-down.y)>=Qt.styleHints.startDragDistance)
                    down=Qt.point(-1,-1)
            }
            onClicked: mouse=> {
                if(root.directing && down.x<0)return
                const at=root.directing ? down : mouse
                const x=Math.min(.999,Math.max(0,(at.x-3)/overview.displayWidth))
                const y=Math.min(.999,Math.max(0,(at.y-3)/overview.displayHeight))
                if(root.directing)root.pick(Math.floor(x*root.cols)+root.cols*Math.floor(y*root.rows))
                else {
                    viewport.landmark=Qt.point(x,y)
                    viewport.centerAt(viewport.landmark)
                }
            }
        }
    }


    // A warning always navigates, even while the minimap accepts army orders.
    // With no minimap the same target sits directly over the threatened site.
    Button {
        id:mapAlert
        objectName:"frontierMapAlert"
        parent:mini.visible ? mini : viewport
        visible:alarm.running && (mini.visible || !edgeAlert.visible)
        Accessible.name:edgeAlert.Accessible.name
        width:44; height:width; z:8; padding:0
        readonly property point target:edgeAlert.destination
        x:(mini.visible ? 3+target.x*overview.displayWidth/viewport.mapWidth :
                         (target.x-viewport.area.x)*viewport.zoom)-width/2
        y:(mini.visible ? 3+target.y*overview.displayHeight/viewport.mapHeight :
                         (target.y-viewport.area.y)*viewport.zoom)-height/2
        background:null
        contentItem:Item {
            Rectangle {
                anchors.centerIn:parent
                width:mini.visible ? 20 : 26; height:width; radius:width/2
                color:mapAlert.down ? "#582737" : "#932f35"
                border.color:mapAlert.visualFocus ? "white" : "#ffdf9a"; border.width:2
                Text { anchors.centerIn:parent; text:"!"; color:"white"; font.bold:true; font.pixelSize:14 }
            }
        }
        onClicked: {
            if(viewport.enlarged) {
                viewport.landmark=Qt.point(target.x/viewport.mapWidth,target.y/viewport.mapHeight)
                viewport.reveal(target)
            } else viewport.visit(root.threatened)
        }
    }

    SceneMotion.Handoff {
        id:lumber
        objectName:"frontierLumber"
        inView:!!parent?.visible && root.villageDetail
        clearAbove:hud.height
        from:field.mapToItem(root,root.px(root.home),root.py(root.home))
        to:hud.mapToItem(root,hud.width*.35,hud.height/2)
        width:26;height:26;duration:1060;z:8
        Emblem {anchors.fill:parent;icon:"wood"}
    }
    Rectangle {
        id:hud
        width:parent.width;height:root.lowLandscape?30:root.height<350?34:41
        gradient: Gradient {
            GradientStop { position:0; color:"#1e4741" }
            GradientStop { position:1; color:"#0b282b" }
        }
        Rectangle { anchors.bottom:parent.bottom;width:parent.width;height:1;color:"#ba9f60" }
        RowLayout {
            width:Math.min(parent.width-16,720);anchors.horizontalCenter:parent.horizontalCenter
            anchors.top:parent.top;anchors.bottom:parent.bottom
            spacing:4
            Repeater {
                model:3
                delegate:RowLayout {
                    id: resource
                    objectName:"frontierResource_"+index
                    required property int index
                    // Allocate by available space. Neither digit count nor font metrics move neighbours.
                    Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;spacing:3
                    Accessible.role:Accessible.StaticText
                    Accessible.name:[qsTranslate("ArcadePane","Gold"),qsTr("Wood"),qsTr("Army")+" + "+root.people[0]][index]+" "+quantity.text
                    Emblem {
                        icon:["gold","wood","person0"][resource.index]
                        implicitWidth:resource.index===2?(root.width<360?20:26):19
                        ink:root.color(root.seat)
                    }
                    Text {
                        id:quantity
                        Layout.fillWidth:true;Layout.minimumWidth:0
                        fontSizeMode:Text.HorizontalFit;minimumPixelSize:9
                        font.features: {"tnum":1}
                        text:resource.index===0 ? root.d.gold : resource.index===1 ? root.d.wood : root.d.pop+"/"+root.d.cap
                        font.bold:true;font.pixelSize:Theme.fontSize(root.width<360?13:16)
                        color:["#ffdb77","#ffd5a1","#d7efcd"][resource.index]
                    }
                }
            }
            Button {
                id:monumentButton
                objectName:"frontier_statue"
                Layout.preferredWidth:36;Layout.fillHeight:true
                Accessible.name:root.tribute
                background:Rectangle {radius:6;color:monumentButton.hovered||root.statueActive?"#4e917452":"transparent";border.color:monumentButton.visualFocus?"white":"transparent"}
                contentItem:Emblem {icon:"statue";ink:root.banner}
                padding:2
                onClicked: {
                    viewport.visit(root.statue)
                    if(root.directing)root.pick(root.statue)
                    relay.restart()
                }
            }
            Row {
                spacing:2
                Emblem { icon:"flag";ink:root.color(root.seat);width:18;height:18 }
                Text {
                    anchors.verticalCenter:parent.verticalCenter
                    width:Math.min(implicitWidth,Math.max(28,root.width*.16))
                    elide:Text.ElideRight
                    color:"#c5f3e7";text:root.arcade.teamName(Math.max(0,root.seat)%2)
                    font.bold:true;font.pixelSize:Theme.fontSize(12)
                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:12
                }
            }
        }
    }
    Rectangle {
        id:tray
        anchors.bottom:parent.bottom;anchors.right:parent.right
        width:root.lowLandscape?Math.min(176,root.width*.27):parent.width
        readonly property bool compact:root.height<368
        // Reserve the same caption space for every command at a given text size.
        // Changing selection must not resize the map underneath the pointer.
        readonly property int growth:Math.max(0,Math.min(12,Theme.fontSize(12)-12))
        height:root.lowLandscape?root.height-hud.height:(compact?78:94)+growth*5
        gradient:Gradient {
            GradientStop {position:0;color:"#173a33"}
            GradientStop {position:1;color:"#082628"}
        }
        Rectangle {width:parent.width;height:1;color:"#c4a160"}
        Label {
            id:trayCaption
            objectName:"frontierInstruction"
            x:root.lowLandscape?3:8;y:3;width:parent.width-2*x
            font.pixelSize:Theme.fontSize(12);font.bold:true
            fontSizeMode:Text.Fit;minimumPixelSize:12
            color:"#ffe4a8";horizontalAlignment:Text.AlignHCenter
            elide:Text.ElideRight
            height:root.lowLandscape?maximumLineCount*15+tray.growth*2:16+tray.growth*3
            // System line spacing varies by platform. Leave room for descenders.
            lineHeightMode:root.lowLandscape?Text.FixedHeight:Text.ProportionalHeight
            lineHeight:root.lowLandscape?height/maximumLineCount-1:1
            wrapMode:Text.Wrap
            maximumLineCount:root.lowLandscape ? (width<136?3:2) : tray.growth>0?2:1
            verticalAlignment:Text.AlignVCenter
            text: !root.alive ? qsTranslate("GamePane","Defeat") :
                  root.mode==="wall" ? "▥  "+root.buildings[10]+"    ↔   ↕     × "+root.span :
                  root.mode==="supply" && root.d.supply ? (root.cell===root.d.haul[1]
                      ? "◆ × "+root.d.supply[0]+"     "+root.people[0]+" → +"+root.d.supply[2]
                      : "▤ × "+root.d.supply[1]+"     "+root.people[0]+" → +"+root.d.supply[3]) :
                  root.mode==="move" && root.tactic==="via" ? "⚑  "+(root.waypoint<0?"1 / 2":"2 / 2")+"  ⌖" :
                  root.mode==="rally" ? "⚑   "+qsTr("Rally point")+"   ⌖" :
                  root.recruits.length ? root.selected[5]+" s"+root.nextShipment+"   "+root.recruits.map(u=>root.people[u]).join("  ›  ")+
                      "     "+root.recruits.length+"/"+root.costs.trainingSlots :
                  root.selected ? root.buildings[root.kind]+root.nextShipment+(root.selected[3]<root.costs.hp[root.kind]?"  ♥ "+root.selected[3]+"/"+root.costs.hp[root.kind]:"")+
                      (root.cell===root.d.depot?"   +"+root.costs.woodBonus+" "+qsTr("Wood"):"") :
                  root.mode==="build" ? "" :
                  root.mode==="specialize" ? root.upgrade+"    1 / 2" :
                  root.mode==="move" ? (root.group ? root.people[root.group] : qsTr("Army"))+" × "+
                      (root.individual ? 1 : root.readyTroops(root.group))+"   →   ⌖"+(root.d.boats?"   /   ⚓":"") :
                  root.mode==="army"?qsTr("Select troops, then tap a destination"):
                  root.mode==="work" ? root.production(0,root.d.miners)+"     "+root.production(1,root.d.workers-root.d.miners)+
                      (root.d.supply?"   / "+root.costs.cycle/5+" s":"") :
                  root.mode==="main" && root.marchLead>=0 ? qsTr("Army")+"   →   ⚑" :
                  qsTr("Tap open ground to build")
        }
        GridLayout {
            id:commandRow
            width:Math.min(parent.width-10,900);anchors.horizontalCenter:parent.horizontalCenter
            anchors.top:parent.top;anchors.bottom:parent.bottom
            anchors.topMargin:root.mode==="build"?6:trayCaption.height+anchors.bottomMargin
            anchors.bottomMargin:root.lowLandscape?3:5
            columns:root.lowLandscape?1:3;columnSpacing:4;rowSpacing:4;visible:root.alive
            Button {
                id:back;objectName:"frontier_back"
                visible:root.mode!=="main"
                Accessible.name:qsTranslate("Channels","Close")
                Layout.preferredWidth:32;Layout.minimumWidth:32;Layout.fillHeight:!root.lowLandscape
                Layout.fillWidth:root.lowLandscape;Layout.preferredHeight:root.lowLandscape?27:-1
                background:ArcadeKey { control:back;surface:"#173a33";ink:"#ffdb85" }
                contentItem:Text {
                    text:"×";color:"#ffdf94";font.pixelSize:22
                    horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                }
                onClicked:root.reset()
            }
            Flickable {
                id:options
                Layout.fillWidth:true;Layout.fillHeight:true
                readonly property int cardWidth:88+tray.growth*2
                readonly property int cardHeight:(root.mode==="main"?44:50)+tray.growth*2
                readonly property bool vertical:root.lowLandscape
                readonly property real available:vertical?commandRow.height-(back.visible?31:0):commandRow.width-(back.visible?36:0)
                readonly property bool paged: vertical?available<root.commands.length*(cardHeight+4)-4:
                    root.commands.length>3 && available<root.commands.length*(cardWidth+4)-4
                readonly property int perPage: Math.max(1,Math.floor(((vertical?height:width)+4)/((vertical?cardHeight:cardWidth)+4)))
                clip:true
                boundsBehavior:Flickable.StopAtBounds
                flickableDirection:vertical?Flickable.VerticalFlick:Flickable.HorizontalFlick
                contentWidth:paged && !vertical ? (width+4)*root.commands.length/perPage-4 : width
                contentHeight:paged && vertical ? (height+4)*root.commands.length/perPage-4 : height
                onContentWidthChanged:contentX=0
                onContentHeightChanged:contentY=0
                Connections {
                    target:root
                    function onModeChanged() { options.contentX=0;options.contentY=0 }
                }
                GridLayout {
                    width:options.contentWidth;height:options.contentHeight
                    columns:options.vertical?1:Math.max(1,root.commands.length);columnSpacing:4;rowSpacing:4
            Repeater {
                model:root.commands.length
                delegate: Button {
                    id:option
                    required property int index
                    readonly property var modelData:root.commands[index] || ({id:"",name:"",icon:""})
                    objectName:"frontier_"+modelData.id
                    readonly property var cost: modelData.cost || []
                    readonly property var amounts: modelData.workers || cost
                    readonly property bool stacked:width<124+tray.growth*5 && !root.lowLandscape
                    text:modelData.name
                    Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:1;Layout.fillHeight:true
                    padding:0
                    enabled: !modelData.lock && (!cost.length || (root.d.gold>=cost[0] && root.d.wood>=cost[1]))
                    opacity:enabled?1:.56
                    Accessible.description: amounts.length?qsTranslate("ArcadePane","Gold")+" "+amounts[0]+" · "+qsTr("Wood")+" "+amounts[1]:modelData.hint||""
                    background: ArcadeKey {
                        control:option;selected:!!option.modelData.active
                        surface:"#173a33";ink:"#ffdb85"
                    }
                    contentItem: Item {
                        Emblem {
                            id:picture
                            icon:option.modelData.icon;ink:root.color(root.seat)
                            width:option.stacked ? Math.max(16,Math.min(46,parent.height-details.height-3)) : Math.min(parent.height*.78,option.width*.29)
                            height:width
                            x:option.stacked ? (parent.width-width)/2 : Math.max(4,(parent.width-details.width-width-6)/2)
                            y:option.stacked ? (parent.height-details.height-height)/2 : (parent.height-height)/2
                        }
                        Column {
                            id:details
                            x:option.stacked?2:picture.x+picture.width+4
                            y:option.stacked?parent.height-height-3:(parent.height-height)/2
                            width:option.stacked?parent.width-4:Math.min(132+tray.growth*10,parent.width-picture.width-12)
                            spacing:option.stacked?0:3
                            Text {
                                objectName:"orderName"
                                width:parent.width;height:(option.stacked?15:19)+tray.growth*1.25
                                text:option.text
                                font.pixelSize:Theme.fontSize(option.stacked?12:14);font.bold:true;fontSizeMode:Text.Fit
                                minimumPixelSize:9;elide:Text.ElideRight
                                color:"#fff2d6";horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                            }
                            Row {
                                id:effectRow
                                visible:!option.amounts.length
                                width:parent.width
                                readonly property int size:option.stacked?16:23
                                height:Math.max(opponents.count?size:15,15+tray.growth*1.25)
                                Repeater {
                                    id:opponents
                                    model:option.modelData.targets||[]
                                    delegate:Emblem {
                                        required property string modelData
                                        objectName:modelData==="guard"?"frontierProtection":""
                                        icon:modelData;ink:root.color(root.seat+1)
                                        width:effectRow.size;height:width
                                        y:(effectRow.height-height)/2
                                    }
                                }
                                Text {
                                    objectName:"orderHint"
                                    width:parent.width-opponents.count*parent.size;height:parent.height
                                    text:option.modelData.bonus||option.modelData.hint||""
                                    font.pixelSize:Theme.fontSize(12);fontSizeMode:Text.Fit;minimumPixelSize:9;elide:Text.ElideRight
                                    color:"#ffdc90";horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                                }
                            }
                            Row {
                                visible:option.amounts.length>0
                                anchors.horizontalCenter:parent.horizontalCenter
                                height:15+tray.growth;spacing:option.stacked?3:6
                                Repeater {
                                    model:2
                                    delegate: Row {
                                        id:price
                                        required property int index
                                        visible:!!option.modelData.workers || !!option.cost[index]
                                        spacing:1
                                        Emblem {
                                            icon:price.index?"wood":"gold"
                                            width:option.stacked?12:15;height:width
                                            anchors.verticalCenter:parent.verticalCenter
                                        }
                                        Text {
                                            objectName:"orderPrice_"+price.index
                                            readonly property int deficit:(option.cost[price.index]||0)-(price.index?root.d.wood:root.d.gold)
                                            text:deficit>0?"−"+deficit:option.amounts[price.index]||0
                                            color:deficit>0?"#ff977e":"#ffdc90"
                                            anchors.verticalCenter:parent.verticalCenter
                                            font.pixelSize:Theme.fontSize(option.stacked?10:12);font.bold:true
                                        }
                                    }
                                }
                            }
                        }
                    }
                    onClicked:root.run(modelData.id)
                }
            }
                }
            }
            Button {
                id:more
                objectName:"frontier_more"
                visible:options.paged
                Layout.preferredWidth:32;Layout.minimumWidth:32;Layout.fillHeight:!root.lowLandscape
                Layout.fillWidth:root.lowLandscape;Layout.preferredHeight:root.lowLandscape?27:-1
                Accessible.name:qsTr("More")
                background:ArcadeKey { control:more;surface:"#173a33";ink:"#ffdb85" }
                contentItem:Text {
                    text:options.vertical?(options.atYEnd?"↑":"↓"):(options.atXEnd?"‹":"›");color:"#ffdf94";font.pixelSize:25
                    horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                }
                onClicked: {
                    if(options.vertical)options.contentY=options.atYEnd?0:Math.min(options.contentHeight-options.height,options.contentY+options.height+4)
                    else options.contentX=options.atXEnd?0:Math.min(options.contentWidth-options.width,options.contentX+options.width+4)
                }
            }
        }
    }
    function ready(k) {
        return k<0 || sites.some(b=>b[1]===seat && b[2]===k && b[4]!==1)
    }
    function readyTroops(k) {
        return units.filter(u=>u[1]===seat && (!k || u[2]===k)).length
    }
    function actions() {
        if(!alive) return []
        if(mode==="wall") return [{id:"wall",icon:"house10",name:buildings[10]+" × "+span,lock:!fits,
            cost:costs.build[10].cost.slice(0,2).map(n=>n*span)}]
        if(mode==="work" || mode==="supply") {
            const jobs=[{id:"gold",icon:"gold",name:qsTranslate("ArcadePane","Gold"),hint:d.miners+"  +1",lock:d.miners>=d.workers},
                        {id:"wood",icon:"wood",name:qsTr("Wood"),hint:(d.workers-d.miners)+"  +1",lock:d.miners<=0}]
            if(mode==="work") return jobs
            return [jobs[cell===d.haul[1]?0:1],
            {id:"escort",icon:"person1",name:qsTranslate("ArcadeInfo","Escort"),hint:"⛨  × 1",lock:!readyTroops(0)},
            {id:"divert",icon:cell===d.haul[1]?"gold":"wood",name:qsTranslate("Channels","Move"),hint:"↻"}]
        }
        if(mode==="specialize") return (d.offer || []).map(k=>{
            const n=costs.train[k].bonus
            const effect=["", "⛨  ←  "+people[3]+"   −"+n,"⚔  "+people[3]+" / "+people[6]+"   +"+n,
                qsTranslate("ForestBoard","Range")+"  +"+n, "✹   ◎ "+n,"♥   −"+(n/5)+" s","⚔  "+buildings[4]+" / "+buildings[10]+"   +"+n]
            const targets=k===1?["person3","guard"]:k===2?["person3","person6"]:k===6?["house4","house10"]:[]
            return {id:"specialize_"+k,icon:"person"+k,name:people[k],hint:effect[k],targets,
                    bonus:targets.length?(k===1?"−":"+")+n:""}
        })
        if(mode==="build") return costs.build.map((b,k)=>{
            if(k===0 || (k===9)===nearBase(cell))return null
            const missing=!ready(b.need),count=sites.filter(v=>v[1]===seat && v[2]===k).length
            const forest=k===5 && [-1,0,1].some(y=>[-1,0,1].some(x=>
                cell%cols+x>=0 && cell%cols+x<cols && terrain[cell+y*cols+x]==="F"))
            return {id:"build_"+k,icon:"house"+k,name:buildings[k]+(b.max>1 || count?" "+count+"/"+b.max:"")+
                    (forest?"  +"+costs.woodBonus+" ▤":""),cost:missing?[]:b.cost,
                hint:missing?"← "+buildings[b.need]:k===9?"♟ +"+costs.keepCapacity+"   ◆ +"+costs.woodBonus:"",
                lock:missing || count>=b.max}
        }).filter(b=>b!==null)
        if((mode==="site" || mode==="rally") && selected) {
            const b=selected,k=b[2],choices=[]
            if(b[4] && b[4]!==2) return [{id:"busy",name:buildings[k],icon:"house"+k,hint:b[5]+" s",lock:true}]
            costs.train.forEach((unit,i)=>{
                if(unit.site!==k)return
                const missing=!ready(unit.need)
                const why=missing ? "← "+buildings[unit.need] :
                    recruits.length>=costs.trainingSlots ? recruits.length+"/"+costs.trainingSlots :
                    d.pop>=d.cap ? "♟ "+d.pop+"/"+d.cap :
                    i===0 && d.workers+recruits.length>=8 ? people[0]+" 8/8" : ""
                choices.push({id:"train_"+i,icon:"person"+i,name:((d.specialists&(1<<i))?"★ ":"")+people[i],
                    cost:why?[]:unit.cost, hint:why, lock:!!why})
            })
            if(recruits.length>1)choices.push({id:"cancel",icon:"person"+recruits[recruits.length-1],
                name:qsTranslate("Channels","Cancel"),hint:"↶  "+people[recruits[recruits.length-1]]})
            if(k!==0 && costs.train.some(u=>u.site===k))
                choices.push({id:"rally",icon:"flag",name:qsTr("Rally point"),active:mode==="rally",hint:rally>=0?"⚑  ✓":"⌖"})
            if(b[4]===2)return choices
            const learned=!!(d.tech&(1<<k))
            const damage=qsTranslate("ArcadePane","Damage"), reach=qsTranslate("ForestBoard","Range")
            const effects=[qsTranslate("ArcadePane","Gold")+" / "+qsTr("Wood")+" +3",damage+" +6",
                damage+" +6  ↑", "♟ +2",reach+" +1  ⚔ +4",people[3]+"  ◎ +1  ·  ⚓", "⚔ +2   ⛨ +2",
                "★ +6   ♥ +5",people[6]+" +12"]
            if(k<9) choices.push({id:"research",icon:"research",name:effects[k],hint:learned?"✓":"",
                cost:learned?[]:costs.build[k].research,
                lock:learned || sites.some(v=>v[1]===seat && v[2]===k && v[4]===3)})
            if(k!==0) {
                const refund=costs.build[k].refund
                const drop=k===3?(learned?6:4):k===9?costs.keepCapacity:0
                const over=drop>0 && d.pop>d.cap-drop
                choices.push({id:"sell",icon:"gold",name:qsTranslate("ForestBoard","Sell"),
                    hint:over?"♟ "+d.pop+" / "+(d.cap-drop):"+ "+refund[0]+" ◆  "+refund[1]+" ▤",lock:over})
            }
            if(b[3]<costs.hp[k])choices.push({id:"repair",icon:"repair",name:qsTranslate("EchoBoard","Repairs"),cost:costs.repair})
            return choices
        }
        if(mode==="army" || mode==="move") {
            const stances=mode==="move" ? [
                {id:"guard",name:qsTranslate("EchoBoard","Guard"),icon:"guard",hint:"⛨",active:tactic==="guard"},
                {id:"via",name:qsTr("Rally point"),icon:"flag",hint:d.boats?"⚓  →  ⌖":"↱   ⌖",active:tactic==="via"},
                {id:"return",name:qsTranslate("Studio","Back"),icon:"house0",hint:"↶"}] : []
            return stances.concat(people.map((name,k)=>{
            const n=readyTroops(k)
            return {id:"group_"+k,icon:k?"person"+k:"flag",name:k?name:qsTr("Army"),hint:"× "+n,
                    active:group===k&&!individual,lock:!n}
            }).filter((order,k)=>k===0 || !order.lock))
        }
        return [...(d.offer?[{id:"draft",icon:"research",name:upgrade,hint:"♟  |  ♞",active:true}]:[]),
                {id:"castle",icon:"house0",name:buildings[0],hint:"♥ "+(sites.find(b=>b[0]===home)?.[3]||0)},
                {id:"work",icon:"person0",name:people[0],workers:[d.miners,d.workers-d.miners]},
                {id:"army",icon:"person1",name:qsTr("Army"),hint:"× "+readyTroops(0)}]
    }
    function run(id) {
        if(id==="build_10") {wallEnd=cell;mode="wall"}
        else if(id==="wall")placeWall()
        else if(id==="guard" || id==="via") {tactic=tactic===id?"":id;waypoint=-1}
        else if(id==="return") {tactic="";waypoint=-1;pick(home)}
        else if(id==="draft")mode="specialize"
        else if(id.startsWith("specialize_"))order({op:"specialize",kind:Number(id.split("_")[1])})
        else if(id==="rally")mode=mode==="rally"?"site":"rally"
        else if(id==="castle") {goHome();pick(home)}
        else if(id==="army" || id==="work") {reset();mode=id}
        else if(id==="gold" || id==="wood") {
            const count=d.miners+(id==="gold"?1:-1)
            if(count>=0 && count<=d.workers)play({op:"assign",miners:count})
        }
        else if(id.startsWith("group_")) aim(0,Number(id.slice(-1)))
        else if(id.startsWith("build_") || id.startsWith("train_")) {
            const [op,kind]=id.split("_")
            order({op:op,kind:Number(kind),cell:cell})
        }
        else order({op:id,cell:cell})
    }
}
