pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeFunkenArt.js" as Art
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id:root
    objectName:"funkenBoard"
    readonly property var camera:viewport
    readonly property var atlas:{const revision=d.moves;return pane.network.funkenMap()}
    readonly property var tiles:atlas.tiles||[]
    readonly property int stock:atlas.free?.[seat]??0
    readonly property int season:landscape.season
    property int guard:-1
    readonly property string timing:qsTr("Guards only on new tiles")
    function signed(value) { return (value>=0?"+":"")+value }
    property int inspectedSide:0
    readonly property var offers:d.offer||[]
    readonly property bool falling: effectRunning && links.settle<1
    readonly property int presentedTurn: falling && last ? last[4] : d.turn??-1
    readonly property bool mine:!falling && d.turn===seat && game.phase==="playing"
    readonly property int seed:Scenery.seedFor(game.id||"","funken")
    readonly property int n:pane.network.arcadeRules.funken.width
    readonly property var last:d.moves ? tiles[tiles.length-1] : null
    readonly property var plan:{
        const occupied=[]
        let x1=n,x2=0,y1=n,y2=0
        for(const row of tiles) {
            const x=row[0],y=row[1]
            if(!occupied[y])occupied[y]=[]
            occupied[y][x]=row
            x1=Math.min(x1,x);x2=Math.max(x2,x);y1=Math.min(y1,y);y2=Math.max(y2,y)
        }
        return {tiles:tiles,land:occupied,left:x1-1,top:y1-1,w:x2-x1+3,h:y2-y1+3}
    }
    // One four-bit rotation mask per offer. The engine computes these once
    // per placement, locally, using the same edge checks as the host.
    readonly property var sites:atlas.sites||[]
    readonly property var frontier:sites.filter(s=>s[1]&(15<<(4*choice))).map(s=>s[0])
    readonly property var rotationMasks:{
        const masks=[]
        for(const site of sites)masks[site[0]]=site[1]
        return masks
    }
    function rotations(cell) { return ((rotationMasks[cell]||0)>>(4*choice))&15 }
    function orientation(cell,start) {
        const bits=rotations(cell)
        for(let i=0;i<4;i++){
            const angle=(start+i)%4
            if(bits&(1<<angle))return angle
        }
        return -1
    }
    function orient(cell,start) {
        const angle=orientation(cell,start)
        if(angle>=0)turns=angle
        selected=angle>=0 ? cell : -1
    }
    readonly property real unit:Math.max(1,Math.min(96,(viewport.width-8)/plan.w,(viewport.height-8)/plan.h))
    // Coalesce layout changes. The timer dies with the board when the player leaves.
    onUnitChanged:fitForTouch.restart()
    Timer {
        id:fitForTouch
        interval:0
        onTriggered: {
            if(!root.visible || root.game.phase!=="playing" || root.unit<=1 || viewport.moving || viewport.pinching)return
            // Re-evaluate the focal tile after layout, when both scale and origin may have changed.
            const cell=root.inspected>=0 ? root.inspected : root.selected>=0 ? root.selected :
                root.falling && root.last ? root.last[1]*root.n+root.last[0] : -1
            if(cell<0) {
                if(!viewport.manualView)viewport.frame(viewport.startClose)
                return
            }
            if(!viewport.manualView)viewport.zoom=viewport.startClose ? viewport.detailZoom : 1
            root.revealCell(cell,true)
        }
    }
    property int choice:0
    property int turns:0
    property int selected:-1
    property int inspected:-1
    readonly property var inspection:inspectedSide && details.other?details.other:details
    readonly property var details:{
        const revision=d.moves
        return inspected<0 ? ({}) : pane.network.funkenInspect(inspected%n,Math.floor(inspected/n))
    }
    readonly property var inspectedTile:inspected<0 ? null : plan.land[Math.floor(inspected/n)]?.[inspected%n]
    property bool territory:false
    property bool showSpots:false
    readonly property var card:offers[choice]||[0,0]
    function rotated(angle){return ((card[1]<<angle)|(card[1]>>(4-angle)))&15}
    readonly property int direction:rotated(turns)
    readonly property var preview:selected<0 || !mine ? ({}) :
        pane.network.funkenPreview(selected%n,Math.floor(selected/n),choice,turns,guard)
    readonly property var district:ready ? preview : inspection
    readonly property var districtCells:new Set(district.cells||[])
    // Keeping a guard is legal everywhere. Do not silently spend it when
    // trying a different site or turning the tile before confirmation.
    onChoiceChanged:if(guard>0)guard=-1
    // Legal rotations keep the same neighbours and claims on this tile.
    onTurnsChanged:if(visible && selected>=0 && mine)cue("game-fold")
    onSelectedChanged:{
        if(selected<0 || guard>0)guard=-1
        revealCell(selected)
    }
    onInspectedChanged:revealCell(inspected)
    function revealCell(cell,minimal=false) {
        if(cell<0 || !viewport.enlarged)return
        const x=(cell%n-plan.left)*unit, y=(Math.floor(cell/n)-plan.top)*unit
        if(!minimal)return viewport.reveal(Qt.point(x+unit/2,y+unit/2),unit)
        const rect=viewport.area
        // After a resize the proposed tile needs its neighbours for the edge comparison.
        const space=Math.max(0,(Math.min(rect.width,rect.height)-unit)/2)
        const margin=Math.min(space,unit*(cell===selected ? 1.05 : .35))
        const dx=Math.min(0,x-margin-rect.left)+Math.max(0,x+unit+margin-rect.right)
        const dy=Math.min(0,y-margin-rect.top)+Math.max(0,y+unit+margin-rect.bottom)
        if(dx || dy)viewport.positionAt(viewport.contentX+dx*viewport.zoom,viewport.contentY+dy*viewport.zoom,true)
    }
    readonly property bool ready:preview.points!==undefined
    property int lastMove:-1
    property var past:[]
    property int gain:0
    // Keep the existing terrain texture under the single falling tile.
    property var settled: null
    property var returns: []
    property var closures: []
    property int closedOwners:0
    // Match the two guard positions on the rendered tile, including split plots.
    function guardCenter(tile,side) {
        const foot=Art.guardFoot[side]||Art.guardFoot[1]
        return Qt.point((tile[0]-plan.left+foot.x/100)*unit,
                        (tile[1]-plan.top+(foot.y-23)/100)*unit)
    }
    function readClosures() {
        const before=settled?.tiles||[]
        closures=[];closedOwners=0;returns=[]
        if(!before.length || tiles.length!==before.length+1)return
        const trips=[],finished=new Set()
        let leaders=0
        for(let i=0;i<tiles.length;i++) {
            const row=tiles[i]
            // The union roots can change after a merge. Compare the same tile and side.
            for(let side=0;side<2;side++)
                if(row[8+side] && !before[i]?.[8+side]) {
                    finished.add(row[10+side])
                    leaders |= row[side?7:5]
                }
            const prior=i<before.length ? before[i][6] : d.board?.[i]?.[5]
            if(prior && !row[6]) trips.push({tile:row,side:prior})
        }
        if(finished.size)closures=Array.from(finished)
        closedOwners=leaders
        returns=trips
    }
    property real progress:1
    readonly property bool effectRunning:arrival.running
    Keys.onEscapePressed:event=>{
        if(inspected>=0)inspected=-1
        else if(ready) {
            const spot=spots.itemAt(frontier.indexOf(selected))
            selected=-1
            spot?.forceActiveFocus(Qt.TabFocusReason)
        } else event.accepted=false
    }
    // Score only legal destinations, and only on a key press. Islands can
    // have wide gaps, so an empty adjacent square must not trap focus.
    function focusSite(from=null,dx=0,dy=0) {
        const area=viewport.area
        const x=from ? from.x : area.x+(area.width-unit)/2
        const y=from ? from.y : area.y+(area.height-unit)/2
        let target=null, distance=Infinity
        for(let i=0;i<spots.count;++i) {
            const spot=spots.itemAt(i)
            if(!spot)continue
            const u=spot.x-x,v=spot.y-y
            if(from && u*dx+v*dy<=0)continue
            const sideways=u*dy-v*dx
            const score=u*u+v*v+2*sideways*sideways
            if(score<distance) { target=spot;distance=score }
        }
        target?.forceActiveFocus(Qt.TabFocusReason)
    }
    function choose(cell) {
        inspected=-1
        // A second tap still previews. Only the confirm button spends the guard.
        if(mine && cell!==selected)orient(cell,turns)
    }
    function commit() {
        if(ready && play({op:"place",x:selected%n,y:Math.floor(selected/n),kind:choice,rotation:turns,guard:preview.guard}))selected=-1
    }
    function settleTile() {
        settled=plan
        past=game.players.map(p=>p.score)
    }
    onPlanChanged: {
        if(!d.board || d.moves===lastMove)return
        // A fast reply can interrupt a long closure. Changing the duration of a
        // running reveal would advance its contact point into the next move.
        arrival.stop()
        progress=0
        // Read the new boundaries before choosing the length of the reveal.
        readClosures()
        selected=-1;turns=0;choice=0;showSpots=false
        if(visible && lastMove>=0 && d.moves===lastMove+1) {
            const i=d.board[d.board.length-1][4]
            gain=game.players[i].score-(past[i]||0)
            arrival.start()
            fitForTouch.restart()
        } else {
            settleTile()
        }
        lastMove=d.moves
    }
    NumberAnimation {id:arrival;target:root;property:"progress";from:0;to:1;duration:root.closures.length?1550:720}
    Rectangle {
        anchors.fill:parent;radius:12
        gradient:Gradient {GradientStop{position:0;color:"#112547"}GradientStop{position:.45;color:"#086673"}GradientStop{position:1;color:"#142642"}}
    }
    SceneCanvas {
        x:-8;y:-8;width:parent.width+16;height:parent.height+16
        // Only the distant water drifts. Tiles and touch targets stay registered.
        transform:Translate {x:landscape.drift.x*5;y:landscape.drift.y*5}
        readonly property int season:root.season
        onSeasonChanged:requestPaint()
        onWidthChanged:requestPaint()
        onHeightChanged:requestPaint()
        onPaint:{const c=getContext("2d");c.reset();Art.sea(c,width,height,root.seed,season)}
    }
    ArcadeViewport {
        id:viewport
        gameId:"funken"
        onWidthChanged:fitForTouch.restart()
        onHeightChanged:fitForTouch.restart()
        x:3; y:hud.height+4
        width:Math.max(1,(controls.beside ? controls.x : parent.width)-6)
        height:Math.max(1,(controls.beside ? parent.height : controls.y)-y-3)
        mapWidth:root.plan.w*root.unit;mapHeight:root.plan.h*root.unit
        startClose:root.unit<42 && (width<520 || root.lowLandscape)
        detailZoom:Math.min(3,Math.max(1.35,44/root.unit))
        home:Qt.point(((root.tiles[root.seat]?.[0]??8)+.5-root.plan.left)/root.plan.w,
                      ((root.tiles[root.seat]?.[1]??8)+.5-root.plan.top)/root.plan.h)
        ArcadeViewport.Surface {
            camera:viewport
            id:map
            // Rasterise at a bounded scale. Panning and pinch zoom only transform this layer.
            SceneCanvas {
                id:terrain
                readonly property int resolution:Math.min(104,Math.max(60,Math.ceil(root.unit*1.35)))
                width:land.w*resolution;height:land.h*resolution
                x:(land.left-root.plan.left)*root.unit
                y:(land.top-root.plan.top)*root.unit
                scale:root.unit/resolution;transformOrigin:Item.TopLeft
                readonly property var land:root.settled||root.plan
                readonly property bool owners:root.territory
                readonly property int viewer:root.seat
                onViewerChanged:requestPaint()
                readonly property int season:root.season
                onSeasonChanged:requestPaint()
                onOwnersChanged:requestPaint()
                onLandChanged:requestPaint()
                onWidthChanged:requestPaint()
                onHeightChanged:requestPaint()
                onPaint:{
                    const c=getContext("2d");c.reset();c.scale(resolution/100,resolution/100)
                    for(const row of land.tiles) {
                        c.save();c.translate((row[0]-land.left)*100,(row[1]-land.top)*100)
                        Art.shoal(c);c.restore()
                    }
                    for(const row of land.tiles){
                        c.save();c.translate((row[0]-land.left)*100,(row[1]-land.top)*100)
                        Art.landTile(c,row,land.land,root.seed+row[0]+row[1]*35,terrain.season);c.restore()
                    }
                    for(const row of land.tiles){
                        c.save();c.translate((row[0]-land.left)*100,(row[1]-land.top)*100)
                        Art.rim(c,row,land.land,owners,null,viewer);c.restore()
                    }
                }
            }
            Repeater {
                id:spots
                model:root.mine?root.frontier:[]
                delegate:Button {
                    id:spot
                    required property int modelData
                    objectName:"funkenCell_"+modelData
                    hoverEnabled:true
                    readonly property bool aiming:visible && (pressed || hovered || visualFocus)
                    onAimingChanged:{
                        if(aiming)ghost.spot=spot
                        else if(ghost.spot===spot)ghost.spot=null
                    }
                    x:(modelData%root.n-root.plan.left)*root.unit
                    y:(Math.floor(modelData/root.n)-root.plan.top)*root.unit
                    width:root.unit;height:width;padding:1
                    Accessible.name:String.fromCharCode(65+modelData%root.n)+(Math.floor(modelData/root.n)+1)
                    Accessible.selectable:true
                    Accessible.selected:modelData===root.selected
                    onVisualFocusChanged:if(visualFocus)root.revealCell(modelData)
                    Keys.onLeftPressed:root.focusSite(spot,-1,0)
                    Keys.onRightPressed:root.focusSite(spot,1,0)
                    Keys.onUpPressed:root.focusSite(spot,0,-1)
                    Keys.onDownPressed:root.focusSite(spot,0,1)
                    background:Rectangle{
                        radius:Math.min(12,width*.18)
                        color:spot.aiming?"#30f2d896":"transparent"
                        border.width:spot.aiming?2:0
                        border.color:"#f1d89b"
                    }
                    contentItem:Text {
                        readonly property bool aligned:!!(root.rotations(spot.modelData)&(1<<root.turns))
                        visible:spot.modelData!==root.selected && root.inspected<0
                        text:root.ready ? "•" : aligned ? "+" : "↻"
                        font.bold:true;font.pixelSize:Math.max(11,Math.min(26,spot.width*.46))
                        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                        color:"#ffedac"
                        opacity:spot.aiming ? 0 : root.ready ? .62 : (root.showSpots||!root.d.moves) ? .96 : .63
                    }
                    onClicked:{
                        root.showSpots=false
                        root.choose(modelData)
                        if(visualFocus && root.ready)guards.itemAt(root.preview.guard)?.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
            }
            // Occupied plots remain inspectable for every player, including off turn.
            Repeater {
                model:SceneMotion.Slots { size:root.tiles.length }
                delegate:Button {
                    id:plot
                    required property int index
                    readonly property var modelData:root.tiles[index] || [0,0,0]
                    readonly property int cell:modelData[1]*root.n+modelData[0]
                    objectName:"funkenInspectCell_"+cell
                    onVisualFocusChanged:if(visualFocus)root.revealCell(cell)
                    x:(modelData[0]-root.plan.left)*root.unit
                    y:(modelData[1]-root.plan.top)*root.unit
                    width:root.unit;height:width;padding:0
                    Accessible.name:Art.symbols[modelData[2]]+" "+String.fromCharCode(65+modelData[0])+(modelData[1]+1)
                    background:Rectangle {
                        readonly property bool outside:!!root.district.cells && !root.districtCells.has(plot.cell)
                        color:plot.hovered || plot.visualFocus ? "#30f2d896" : outside ? "#640e2432" : "transparent"
                        radius:outside ? 0 : Math.min(12,width*.18)
                        border.width:plot.modelData[6] && root.highlightedSeat===plot.modelData[4] ?
                            Math.max(2/viewport.zoom,plot.width*.055) : 0
                        border.color:"#ffdf74"
                    }
                    onClicked:{root.selected=-1;root.showSpots=false;root.inspectedSide=modelData[6]===2?1:0;root.inspected=cell}
                }
            }
            // A new landscape can finish a different district from the selected one.
            Repeater {
                model:root.preview.returning||[]
                delegate:Pawn {
                    required property int modelData
                    readonly property var tile:root.tiles[modelData]
                    readonly property point center:root.guardCenter(tile,tile[6])
                    objectName:"funkenRelease_"+modelData
                    seat:tile[4]
                    width:root.unit*.5
                    x:center.x-width/2;y:center.y-height/2
                    SceneMotion.TurnLight {}
                }
            }
            // Paint only the newly completed regions once, then fade the result.
            Loader {
                active:root.effectRunning && !root.falling && root.closures.length>0
                anchors.fill:parent
                opacity:Math.min(1,root.progress*9,(1-root.progress)*3)
                sourceComponent: SceneCanvas {
                    onPaint:{
                        const c=getContext("2d"),closed=new Set(root.closures)
                        c.reset();c.scale(root.unit/100,root.unit/100)
                        for(const row of root.tiles) {
                            if(!closed.has(row[10]) && !closed.has(row[11]))continue
                            c.save();c.translate((row[0]-root.plan.left)*100,(row[1]-root.plan.top)*100)
                            Art.rim(c,row,root.plan.land,true,closed,root.seat);c.restore()
                        }
                    }
                }
            }
            TileImage {
                id:ghost
                objectName:"funkenGhost"
                property Item spot
                readonly property int angle:spot ? root.orientation(spot.modelData,root.turns) : -1
                visible:angle>=0 && root.mine && !root.ready && root.inspected<0
                x:spot?.x || 0; y:spot?.y || 0
                width:root.unit;height:width
                opacity:.74
                terrainId:root.card[0];mask:angle<0 ? 0 : root.rotated(angle)
            }
            TileImage {
                objectName:"funkenPreview"
                x:root.ready?(root.selected%root.n-root.plan.left)*root.unit:-width
                y:root.ready?(Math.floor(root.selected/root.n)-root.plan.top)*root.unit:-height
                // One preview texture stays sharp even when a large map has tiny logical tiles.
                width:Math.max(72,root.unit);height:width
                transformOrigin:Item.TopLeft;scale:root.unit/width
                opacity:root.ready?1:0
                terrainId:root.card[0];mask:root.direction
                Pawn {
                    objectName:"funkenPreviewGuard"
                    readonly property var foot:Art.guardFoot[root.preview.guard]||Art.guardFoot[1]
                    visible:!!root.preview.guard;seat:root.seat;width:parent.width*.43
                    x:parent.width*foot.x/100-width/2
                    y:parent.height*foot.y/100-height*45/48
                }
            }
            // Selection follows the same feature before and after placement.
            // Repaint its members only. The large terrain texture remains cached.
            Repeater {
                model:root.district.terrain===9 ? 0 : root.district.cells?.length??0
                delegate:SceneCanvas {
                    required property int index
                    readonly property int modelData:feature.cells?.[index]??-1
                    readonly property int column:modelData%root.n
                    readonly property int row:Math.floor(modelData/root.n)
                    readonly property var feature:root.district
                    x:(column-root.plan.left)*root.unit
                    y:(row-root.plan.top)*root.unit
                    width:terrain.resolution;height:width
                    scale:root.unit/width;transformOrigin:Item.TopLeft
                    onFeatureChanged:requestPaint()
                    onPaint:{
                        const c=getContext("2d")
                        c.reset()
                        if(modelData<0)return
                        const mask=modelData===root.selected ? root.direction : root.plan.land[row]?.[column]?.[3]
                        let rim=0
                        for(let d=0;d<4;++d) {
                            const [dx,dy]=Art.neighbors[d]
                            if(column+dx<0 || column+dx>=root.n || !root.districtCells.has(modelData+dy*root.n+dx))
                                rim|=1<<d
                        }
                        c.scale(width/100,width/100)
                        Art.district(c,feature.terrain===5 || feature.terrain===6 ? mask : 0,rim,feature.gaps[index])
                    }
                }
            }
            // Paint one moving tile, never the full landscape during the landing.
            Loader {
                active:!!root.last && root.falling && landscape.exposed
                x:links.x;y:links.y;width:root.unit;height:width
                sourceComponent:Item {
                    SceneMotion.GroundShadow {
                        id:coast; width:parent.width; y:parent.height*.81
                        elevation:width*.46*(1-links.settle)*(1-links.settle)
                    }
                    SceneCanvas {
                        objectName:"funkenLandingTile"
                        width:parent.width;height:width*1.12
                        y:-coast.elevation
                        rotation:(root.last[4]%2?1:-1)*8*(1-links.settle)
                        onPaint:{
                            if(!root.last)return
                            const c=getContext("2d"),row=root.last
                            c.reset();c.scale(width/100,width/100)
                            Art.landTile(c,row,root.plan.land,root.seed+row[0]+row[1]*35,terrain.season)
                        }
                    }
                }
            }
            Glyph {
                objectName:"funkenLastTile"
                anchors.centerIn:links
                width:root.unit*1.2; height:width
                visible:!!root.last && !root.falling && root.inspected<0 && root.selected<0
                symbol:"fit"; color:"#ffe694"
                Accessible.ignored:true
            }
            // A glint follows each newly joined owned region, including the
            // independent land and route on a crossing tile.
            Item {
                id:links
                readonly property real settle:Math.min(1,root.progress*arrival.duration/270)
                onSettleChanged:if(settle===1 && root.last && root.effectRunning) {
                    root.settleTile()
                    // Snapshot the origin at contact. A quick reply may reframe the board.
                    for(const trip of root.returns) {
                        const origin=map.mapToItem(root,root.guardCenter(trip.tile,trip.side))
                        guardFlight.createObject(root,{seat:trip.tile[4],from:origin})
                    }
                    const score=root.gain>3 || root.closures.length
                    root.turnContact(root.last[4],score ? "piece-core" : "",links,width/2,height/2)
                }
                visible:!!root.last && root.effectRunning && !root.falling
                Rectangle {
                    anchors.fill:parent; anchors.margins:2; radius:6
                    visible:!!root.last?.[8] || !!root.last?.[9]
                    color:"transparent";border.width:3;border.color:"#ffde7a"
                    opacity:1-root.progress
                }
                x:((root.last?.[0]??0)-root.plan.left)*root.unit
                y:((root.last?.[1]??0)-root.plan.top)*root.unit
                width:root.unit;height:width
                Repeater {
                    model:links.visible?4:0
                    Item {
                        required property int index
                        readonly property var offset:Art.neighbors[index]
                        readonly property var neighbour:root.plan.land[(root.last?.[1]??-99)+offset[1]]?.[(root.last?.[0]??-99)+offset[0]]
                        readonly property bool joined:!!neighbour && [10,11].some(layer=>
                            (root.last?.[layer]??-1)>=0 &&
                            (root.last[layer]===neighbour[10] || root.last[layer]===neighbour[11]) &&
                            !!((root.last?.[layer===10?5:7]??0)&(1<<(root.last?.[4]??0))))
                        x:root.unit/2+offset[0]*root.unit*root.progress*.55-3
                        y:root.unit/2+offset[1]*root.unit*root.progress*.55-3
                        width:6;height:6;rotation:45
                        opacity:joined?(1-root.progress):0
                        Rectangle {anchors.fill:parent;radius:2;color:"#fff0b0"}
                    }
                }
            }
            Item {
                visible:!!root.last && root.effectRunning && !root.falling
                x:((root.last?.[0]??0)-root.plan.left)*root.unit;y:((root.last?.[1]??0)-root.plan.top)*root.unit
                width:root.unit;height:width
                ArcadeBurst {
                    anchors.centerIn:parent
                    width:parent.width*(root.gain>0 ? 1.32 : .72);height:width
                    ink:root.gain>0 ? "#ffdf80" : "#b6ead1"
                    progress:Math.max(0,
                        (root.progress*arrival.duration-225)/(arrival.duration-225))
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter;y:-(root.progress)*root.unit*.6
                    visible:root.gain!==0
                    text:(root.gain>0?"+":"")+root.gain;font.bold:true;font.pixelSize:17
                    color:"#fff7bb";style:Text.Outline;styleColor:"#202d28";opacity:Math.min(1,(1-root.progress)*3)
                }
            }
        }
    }
    ArcadeLandscape {id:landscape;scene:"funken";match:root.game.id || ""; created:root.game.created || 0;opacity:.72}
    // Inspection replaces the hand without covering the district or resizing the map.
    Rectangle {
        id:inspector
        objectName:"funkenInspection"
        visible:root.inspected>=0 && root.inspection.owners!==undefined
        x:controls.x;y:controls.y;width:controls.width;height:controls.height
        radius:controls.radius;color:controls.color
        RowLayout {
            id:inspectHeader
            x:6;y:3;width:parent.width-12;height:44;spacing:4
            TileImage {
                objectName:"funkenInspectedLandmark"
                banner:terrainId===9 ? root.inspectedTile[4] : 0
                terrainId:root.inspectedTile?.[2]??0;mask:root.inspectedTile?.[3]??0
                Layout.preferredWidth:28;Layout.preferredHeight:28
            }
            Text {
                Layout.fillWidth:true
                text:root.inspected<0?"":String.fromCharCode(65+root.inspected%root.n)+(Math.floor(root.inspected/root.n)+1)
                    +"   "+(root.inspection.closed?"✓":root.inspection.terrain===9?"":qsTr("Open edges")+" "+root.inspection.open)
                    +((root.inspection.leaders?.length||0)>1 ? "  =" : "")
                color:"#f2e3b4";font.bold:true;font.pixelSize:13
                Layout.minimumWidth:0;fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;elide:Text.ElideRight
            }
            Repeater {
                model:root.details.other?2:0
                FeatureButton {
                    required property int index
                    objectName:"funkenRegion_"+index
                    emblem:(index?root.details.other:root.details)?.terrain??0
                    Accessible.name:qsTr("Region")+" "+text
                    Layout.preferredWidth:Math.min(76,Math.max(44,inspector.width*.21))
                    highlighted:root.inspectedSide===index
                    onClicked:root.inspectedSide=index
                }
            }
            Button {
                id:closeInspect
                objectName:"funkenInspectClose"
                text:"×";padding:0;Layout.preferredWidth:44;Layout.preferredHeight:44
                Accessible.name:qsTranslate("Channels","Close")
                contentItem:Text {text:closeInspect.text;color:"#e4d7b6";font.pixelSize:21
                    horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
                background:Rectangle {radius:6;color:closeInspect.hovered?"#49645b":"transparent"}
                onClicked:root.inspected=-1
            }
        }
        Text {
            objectName:"funkenInspectRule"
            x:10;y:47;width:parent.width-20;height:20
            text:root.timing
            color:"#c2dbd4";font.pixelSize:13;fontSizeMode:Text.HorizontalFit;minimumPixelSize:10
            verticalAlignment:Text.AlignVCenter
        }
        RowLayout {
            anchors.left:parent.left;anchors.right:parent.right
            anchors.leftMargin:12;anchors.rightMargin:12
            anchors.bottom:parent.bottom;anchors.bottomMargin:7
            height:parent.height-74;spacing:7
            Text {
                Layout.fillWidth:true;visible:!root.inspection.owners
                text:qsTr("Unclaimed")+"  ★ 0";color:"#e5d5a1";font.pixelSize:13
                elide:Text.ElideRight
            }
            Grid {
                id:leaders
                visible:!!root.inspection.owners
                Layout.fillWidth:true;Layout.minimumWidth:0
                columns:Math.max(1,Math.ceil((root.inspection.leaders?.length||0)/2))
                spacing:2
                Repeater {
                    model:root.inspection.leaders?.length??0
                    Row {
                        id:ownerRow
                        required property int index
                        readonly property int modelData:root.inspection.leaders?.[index]??0
                        width:Math.max(0,leaders.width/leaders.columns-2);spacing:4
                        ArcadeAvatar {pane:root.pane;seat:ownerRow.modelData;width:24;height:24}
                        Text {
                            width:Math.max(0,parent.width-28);visible:width>=18
                            elide:Text.ElideRight;textFormat:Text.PlainText
                            anchors.verticalCenter:parent.verticalCenter
                            readonly property int count:root.inspection.votes?.[ownerRow.modelData]??0
                            text:(count>1 ? count+"×  " : "")+(root.arcade.players[ownerRow.modelData]?.name||"")
                            color:Info.playerColor(ownerRow.modelData);font.pixelSize:13
                        }
                    }
                }
            }
            Repeater {
                model:[qsTr("Tile"),qsTr("Region")]
                Column {
                    id:amount
                    required property int index
                    required property string modelData
                    Layout.preferredWidth:Math.min(68,inspector.width*.20);spacing:3
                    Text {width:parent.width;text:amount.modelData;fontSizeMode:Text.HorizontalFit;minimumPixelSize:9
                        color:"#d5d9bb";font.pixelSize:12;elide:Text.ElideRight;horizontalAlignment:Text.AlignHCenter}
                    Text {width:parent.width;text:"★ "+((amount.index?root.inspection.region:root.inspection.field)??0)
                        color:"#f2e3b4";font.bold:true;font.pixelSize:14;horizontalAlignment:Text.AlignHCenter}
                }
            }
        }
    }
    Component {
        id:guardFlight
        SceneMotion.Handoff {
            id:returning
            required property int seat
            objectName:"funkenReturn_"+seat
            readonly property var slot:scoreSlots.itemAt(seat)
            to:slot?slot.mapToItem(root,slot.width/2,slot.height/2):from
            width:24;height:28;z:22;duration:800
            clearAbove:hud.height
            Pawn {width:parent.width;seat:returning.seat}
            Component.onCompleted:launch()
            onLanded:destroy()
        }
    }
    component Pawn:SceneCanvas {
        required property int seat
        height:width*1.17
        onSeatChanged:requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset();c.scale(width/40,height/48)
            Art.guard(c,20,45,1,seat)
        }
    }
    component TileImage: SceneCanvas {
        required property int terrainId
        required property int mask
        property int banner:0
        readonly property string key:[terrainId,mask,banner,root.season].join("/")
        onKeyChanged:requestPaint()
        onWidthChanged:requestPaint()
        onHeightChanged:requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset();c.scale(width/100,height/100)
            Art.tile(c,terrainId,mask,banner,terrainId*713,root.season)
        }
    }
    // A second line is only needed when the portraits no longer fit.
    Rectangle {
        id:hud
        readonly property bool twoRows:root.width<63*root.arcade.players.length+120
        width:parent.width;height:twoRows?78:50
        color:"#e3203b42"
        ColumnLayout {
            anchors.fill:parent;anchors.margins:4;spacing:2
            RowLayout {
                Layout.fillWidth:true;Layout.fillHeight:true;spacing:7
                Row {
                    id:standings
                    Layout.fillWidth:hud.twoRows
                    Layout.alignment:Qt.AlignVCenter
                    spacing:2
                    Repeater {
                        id:scoreSlots
                        model:root.arcade.players.length
                        delegate:Item {
                            id:entry
                            required property int index
                            readonly property var player:root.arcade.players[index]||({})
                            readonly property int points:root.past[index]??0
                            readonly property color tint:Info.playerColor(index)
                            width:hud.twoRows?Math.min(61,Math.floor((root.width-12)/Math.max(1,root.arcade.players.length))-2):61
                            height:hud.twoRows?42:36
                            Rectangle {
                                visible:!!(root.district.owners & (1<<entry.index))
                                anchors.fill:parent;radius:7;color:Qt.alpha(entry.tint,.2)
                                border.width:1;border.color:entry.tint
                            }
                            Rectangle {
                                objectName:"funkenMajority_"+entry.index
                                visible:root.effectRunning && !!(root.closedOwners & (1<<entry.index)) &&
                                    !root.falling && (root.progress>.2)
                                anchors.fill:parent;radius:7;color:Qt.alpha(entry.tint,.2)
                                border.width:2;border.color:entry.tint
                            }
                            // Before the builder commits, link each payout to its recipient.
                            Rectangle {
                                id:payout
                                objectName:"funkenPayout_"+entry.index
                                readonly property var credit:root.ready ? root.preview.others?.[entry.index] : null
                                readonly property int points:credit?.points||0
                                readonly property int recovered:credit?.returned||0
                                visible:!!credit
                                y:hud.height; width:parent.width; height:awards.height+6
                                radius:7; color:"#f5162d35"; border.color:entry.tint
                                Accessible.role:Accessible.StaticText
                                Accessible.name:(entry.player.name||"")+" · "+qsTranslate("ArcadePane","Points")+" "+points+
                                    (recovered ? " · "+qsTr("Guards returned")+" +"+recovered : "")
                                Column {
                                    id:awards
                                    anchors.centerIn:parent
                                    Text {
                                        visible:payout.points>0
                                        width:payout.width-4; height:17
                                        text:"★"+root.signed(payout.points)
                                        color:"#ffdf80";font.bold:true;font.pixelSize:13
                                        horizontalAlignment:Text.AlignHCenter
                                        fontSizeMode:Text.HorizontalFit;minimumPixelSize:9
                                    }
                                    Row {
                                        visible:payout.recovered>0
                                        anchors.horizontalCenter:parent.horizontalCenter
                                        spacing:2
                                        Loader {
                                            active:payout.recovered>0
                                            sourceComponent:Pawn {width:13;seat:entry.index}
                                        }
                                        Text {text:root.signed(payout.recovered);color:"#e6fff7";font.bold:true;font.pixelSize:12}
                                    }
                                }
                            }
                            Item {
                                width:entry.width
                                y:hud.height+4
                                opacity:root.ready ? 0 : 1
                                SceneMotion.Change {
                                    objectName:"funkenGain_"+entry.index
                                    anchors.horizontalCenter:parent.horizontalCenter
                                    font.pixelSize:14
                                    value:entry.points
                                }
                            }
                            ArcadeAvatar {
                                focusBoard:root;pane:root.pane;seat:entry.index
                                turnMarker:root.game.phase==="playing" && root.presentedTurn===entry.index
                                width:21;height:21
                                x:hud.twoRows?(entry.width-width)/2:5;y:hud.twoRows?3:7
                            }
                            Text {
                                objectName:"funkenScore_"+entry.index
                                text:entry.points
                                color:entry.tint;font.bold:true;font.pixelSize:11
                                x:hud.twoRows?0:29;y:hud.twoRows?27:0
                                height:hud.twoRows?15:entry.height;width:hud.twoRows?entry.width:entry.width-29
                                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                            }
                            Accessible.role:Accessible.StaticText
                            Accessible.name:(entry.player.name||"")+" · "+entry.points
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:6
                    visible:!hud.twoRows
                    Item {Layout.fillWidth:true}
                    Text {text:(root.d.moves||0)+"/"+(root.d.limit||0);color:"#d4d7b8";font.pixelSize:11}
                }
                TerritoryToggle {visible:!hud.twoRows}
            }
            RowLayout {
                visible:hud.twoRows;Layout.fillWidth:true;spacing:5
                TerritoryToggle {}
                Item {Layout.fillWidth:true}
                Text {text:(root.d.moves||0)+"/"+(root.d.limit||0);color:"#d4d7b8";font.pixelSize:10}
            }
            Rectangle {
                Layout.fillWidth:true;Layout.preferredHeight:2;radius:1;color:"#546863"
                Rectangle {width:parent.width*Math.min(1,(root.d.moves||0)/Math.max(1,root.d.limit||1));height:parent.height;radius:1;color:"#cbb77d"}
            }
        }
    }
    component TerritoryToggle:Button {
        id:toggle
        objectName:visible?"funkenOwnership":""
        padding:0
        Layout.preferredWidth:44;Layout.preferredHeight:hud.twoRows?26:36
        Accessible.name:qsTr("Ownership")
        Accessible.checkable:true;Accessible.checked:root.territory
        contentItem:Item {
            Glyph { anchors.centerIn:parent; symbol:"arcade-territory"; color:root.territory?"#ffe09a":"#becdb0" }
        }
        background:ArcadeKey {control:toggle;surface:"#203f3c";ink:"#e0ce92";selected:root.territory}
        onClicked:root.territory=!root.territory
    }
    component TileButton:Button{
        id:cmd
        padding:0
        Layout.fillHeight:true
        background:ArcadeKey {
            control:cmd;surface:cmd.enabled?"#24453f":"#253e43"
            ink:"#ebd391";selected:cmd.highlighted
        }
        contentItem:Text{
            text:cmd.text;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
            color:cmd.enabled?"#ffe69c":"#739493";font.bold:true;font.pixelSize:18
        }
    }
    component FeatureButton:TileButton {
        id:feature
        required property int emblem
        property int option:-1
        readonly property string caption:emblem<0 ? qsTr("Keep guard") :
            emblem===5 ? qsTr("Road") : emblem===6 ? qsTr("River") :
            emblem===4 ? qsTr("Village") : emblem===3 ? qsTr("Farm") : qsTr("Place guard")
        readonly property int deferred:option>=0 && enabled && root.ready ? root.preview.deferred[option] : 0
        readonly property string change:option<0 || !enabled || !root.ready ? "" :
            deferred ? "⌛ "+deferred : root.signed(root.preview.choices[option])
        text:caption+" "+change
        contentItem:Column {
            spacing:0
            topPadding:Math.max(1,Math.floor((height-40)/2))
            Text {
                objectName:"funkenGuardCaption"
                width:parent.width-4;x:2;height:21
                text:feature.caption;font.pixelSize:12;font.bold:true
                wrapMode:Text.WordWrap;maximumLineCount:2
                fontSizeMode:Text.Fit;minimumPixelSize:9;elide:Text.ElideRight
                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                color:feature.enabled ? "#e5f4ea" : "#b2bebf"
            }
            Row {
                anchors.horizontalCenter:parent.horizontalCenter
                spacing:3
                Loader {
                    active:feature.visible && feature.emblem>=0
                    width:active?16:0;height:16
                    sourceComponent:TileImage {terrainId:feature.emblem;mask:10}
                    opacity:feature.enabled?1:.45
                }
                Pawn {visible:feature.emblem<0;seat:root.seat;width:15;anchors.verticalCenter:parent.verticalCenter}
                Glyph {visible:!feature.enabled;symbol:"lock";width:16;height:16;color:"white"}
                Text {
                    visible:text.length>0;text:feature.change
                    height:18;verticalAlignment:Text.AlignVCenter
                    font.pixelSize:feature.width<59?11:14;font.bold:true
                    fontSizeMode:Text.VerticalFit;minimumPixelSize:10
                    color:feature.highlighted?"#fff1a8":"#d6ece6"
                }
            }
        }
    }
    Rectangle {
        id:controls
        visible:!inspector.visible
        readonly property bool beside:root.lowLandscape
        readonly property bool tight:width<210
        // The hand keeps its footprint when rotation or confirmation appears.
        // Leave the board most of the height in a short landscape window.
        readonly property int edge:beside ? 53 :
            Math.floor(Math.max(53,Math.min(96,(root.height-hud.height)*.17,(width-144)/3)))
        height:edge+79
        width:beside ? Math.min(318,root.width*.5) : Math.min(456,root.width)
        x:beside ? root.width-width : (root.width-width)/2
        y:beside ? (root.height+hud.height-height)/2 : root.height-height
        color:"#ee203b42";radius:beside || width<root.width ? 10 : 0
        RowLayout {
            x:9;y:3;height:22;width:parent.width-18;spacing:6
            Pawn {visible:!controls.tight;seat:root.seat;Layout.preferredWidth:16;Layout.preferredHeight:19}
            Text {
                objectName:"funkenStock"
                readonly property int after:root.stock+(root.ready ? root.preview.returned-Number(!!root.preview.guard) : 0)
                text:(after===root.stock ? "" : root.stock+" → ")+after+"/5"
                color:after>root.stock ? "#98ffd4" : "#ffe9af";font.bold:true;font.pixelSize:14
            }
            Item { visible:!root.mine; Layout.fillWidth:true }
            Text {
                objectName:"funkenGuardRule"
                visible:root.mine
                Layout.fillWidth:true;Layout.minimumWidth:0
                readonly property int pending:root.ready ? root.preview.deferred[root.preview.guard] : 0
                text:!root.ready ? root.timing :
                    !root.preview.allowed ? (root.stock ? qsTr("Region occupied") : qsTr("All guards in use")) :
                    "★ "+root.signed(root.preview.points)+(pending ? "    ⌛ "+root.signed(pending) : "")
                Accessible.description:pending ? qsTr("At game end")+" "+pending : ""
                color:"#f2e3b4";font.bold:true;font.pixelSize:13
                fontSizeMode:Text.HorizontalFit;minimumPixelSize:10
            }
        }
        component Direction: Text {
            text:"→";color:"#aed2cb";font.pixelSize:20
            verticalAlignment:Text.AlignVCenter
        }
        // Everyone sees the same tiles. Keep the map still at handoff and
        // make clear whose choice this is while the hand is read-only.
        RowLayout {
            visible:!root.mine && root.presentedTurn>=0
            id:handoff
            anchors.horizontalCenter:parent.horizontalCenter
            y:26;height:44;width:Math.min(implicitWidth,controls.width-16)
            readonly property bool recap: !!root.last && !root.falling && !controls.tight
            spacing:8
            TileImage {
                objectName:"funkenPreviousTile"
                visible:handoff.recap
                terrainId:root.last?.[2]??0;mask:root.last?.[3]??0
                Layout.preferredWidth:34;Layout.preferredHeight:34
            }
            Direction {visible:handoff.recap}
            ArcadeAvatar {
                pane:root.pane;seat:Math.max(0,root.presentedTurn)
                Layout.preferredWidth:32;Layout.preferredHeight:32
            }
            Text {
                objectName:"funkenChoosing"
                text:root.arcade.players[root.presentedTurn]?.name||""
                Layout.minimumWidth:0;Layout.fillWidth:true
                font.pixelSize:15;font.bold:true;color:"#ffdf80"
                elide:Text.ElideRight
            }
        }
        RowLayout {
            x:5;y:26;height:44;width:parent.width-10;spacing:controls.width<320 ? 2 : 5
            TileButton {
                objectName:"funkenTip"
                visible:root.mine && !root.ready && !!root.atlas.tip?.length
                text:"↗";Layout.preferredWidth:44
                Accessible.name:qsTr("Region")
                onClicked:{
                    const [x,y,rotation]=root.atlas.tip
                    root.choice=0;root.turns=rotation;root.selected=x+y*root.n;root.guard=0
                    root.inspected=-1
                }
            }
            Row {
                visible:root.mine && !root.ready
                Layout.alignment:Qt.AlignHCenter
                spacing:9
                TileImage {width:30;height:30;terrainId:root.card[0];mask:root.direction}
                Direction {height:30}
                Rectangle {
                    width:30;height:30;radius:5;color:"#334ada93";border.color:"#95ffe3"
                    Text {anchors.centerIn:parent;text:"+";font.pixelSize:21;font.bold:true;color:"#d8fff6"}
                }
            }
            Text {
                objectName:"funkenDistrictValue"
                visible:root.ready
                Layout.fillWidth:true;Layout.minimumWidth:Math.min(92,controls.width*.28)
                text:visible ? qsTr("Region")+" ★ "+root.preview.region+"\n"+(root.preview.closed?"✓":qsTr("Open edges")+" "+root.preview.open) : ""
                font.bold:true;font.pixelSize:13;fontSizeMode:Text.HorizontalFit;minimumPixelSize:9
                horizontalAlignment:Text.AlignHCenter;color:"#ffe7a0"
                Accessible.name:text
            }
            Repeater {
                id:guards
                model:root.card[1]?3:2
                FeatureButton {
                    required property int index
                    objectName:"funkenGuard_"+index
                    option:index
                    visible:root.ready
                    enabled:visible && (!index || !!(root.preview.allowed&index))
                    highlighted:root.preview.guard===index
                    Layout.minimumWidth:index===0 ? Math.min(94,controls.width*.30) : 44
                    Layout.preferredWidth:Math.max(44,Math.min(98,(controls.width-132)/(root.card[1]?3:2))+(index===0 ? 14 : 0))
                    emblem:index===0?-1:index===1?root.card[0]:root.card[0]===5?4:3
                    Accessible.name:enabled ? text : caption+" "+(root.stock?qsTr("Region occupied"):qsTr("All guards in use"))
                    Accessible.checkable:true;Accessible.checked:highlighted
                    onClicked:root.guard=index
                }
            }
        }
        RowLayout {
            anchors.fill:parent;anchors.margins:4;anchors.topMargin:75;spacing:controls.tight ? 2 : 4
            Repeater {
                model:root.offers.length
                TileButton {
                    id:offer
                    required property int index
                    readonly property var pair:root.offers[index]||[0,0]
                    readonly property bool chosen:root.choice===index
                    highlighted:chosen && root.mine
                    enabled:root.mine && root.sites.some(s=>s[1]&(15<<(4*index)));objectName:"funkenPiece_"+index
                    Layout.fillWidth:true;Layout.preferredWidth:controls.edge
                    readonly property bool retract:chosen && root.ready
                    Accessible.name:retract ? qsTranslate("Channels","Cancel") : Art.symbols[pair[0]]
                    onClicked:{
                        if(retract) { root.selected=-1;return }
                        root.choice=index;root.turns=0;root.showSpots=true;root.inspected=-1
                        if(root.selected>=0)root.orient(root.selected,0)
                        if(visualFocus && !root.ready)root.focusSite()
                    }
                    background:Item {}
                    contentItem:Item {
                        TileImage {
                            objectName:"handTile_"+offer.index
                            anchors.centerIn:parent
                            width:Math.max(0,Math.min(parent.width,parent.height)-4); height:width
                            terrainId:offer.pair[0];mask:offer.chosen?root.direction:offer.pair[1]
                            opacity:offer.enabled ? 1 : root.mine ? .35 : .73
                            Rectangle {
                                visible:offer.retract
                                anchors.right:parent.right
                                width:Math.min(26,parent.width*.44);height:width
                                color:"#e3203b42";radius:width/2
                                Glyph {anchors.fill:parent;anchors.margins:3;symbol:"close";color:"#ffe69c"}
                            }
                            Rectangle {
                                anchors.fill:parent;anchors.margins:-2
                                visible:offer.highlighted || offer.visualFocus || (offer.enabled && offer.hovered)
                                radius:5;color:"transparent";border.width:offer.highlighted ? 3 : 1
                                border.color:offer.highlighted ? "#ffdf80" : "#c2eeff"
                            }
                        }
                    }
                }
            }
            TileButton {
                objectName:"funkenRotate"
                contentItem:Item {
                    Glyph { anchors.centerIn:parent; symbol:"arcade-clockwise"; color:parent.enabled?"#ffe69c":"#739493"; width:25; height:25 }
                }
                readonly property int next:root.selected<0 ? (root.turns+1)%4 : root.orientation(root.selected,root.turns+1)
                visible:root.mine && !!root.card[1] && root.card[1]!==15
                enabled:visible && next>=0 && root.rotated(next)!==root.direction
                Accessible.name:qsTranslate("GameHelp","Rotate")
                Layout.preferredWidth:Math.max(44,Math.min(58,controls.width*.15))
                onClicked:root.turns=next
            }
            TileButton {
                objectName:"funkenPlace";visible:root.ready; enabled:visible
                background:ArcadeKey {control:confirm;surface:"#24453f";ink:"#ffda80";filled:true}
                Layout.preferredWidth:Math.min(88,controls.width*.234)
                id:confirm
                text:qsTranslate("Channels","Confirm")
                readonly property string reward:root.preview.points ? "★ "+root.signed(root.preview.points) : "✓"
                Accessible.name:text+" · "+(root.preview.guard?qsTr("Place guard"):qsTr("Keep guard"))+" "+reward
                contentItem:Column {
                    topPadding:Math.max(0,(height-41)/2)
                    Text {
                        width:parent.width;text:confirm.reward;font.bold:true;color:"#203e39";font.pixelSize:17
                        horizontalAlignment:Text.AlignHCenter
                    }
                    Text {
                        width:parent.width-4;x:2;text:confirm.text;font.pixelSize:12;font.bold:true;color:"#203e39"
                        fontSizeMode:Text.HorizontalFit;minimumPixelSize:9;horizontalAlignment:Text.AlignHCenter
                    }
                }
                onClicked:root.commit()
            }
        }
    }
}
