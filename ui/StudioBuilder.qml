pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "StudioArt.js" as Art

Rectangle {
    id: dock
    objectName: "studioBuilderPanel"
    required property var studio
    readonly property bool dismantle:!studio.canEdit
    readonly property bool attached: !!studio.editorSlot
    parent: attached ? studio.editorSlot : studio
    readonly property bool side:attached || (selected && !dismantle && studio.width>=690 && studio.availableHeight>=350)
    property string mode:"objects"
    property int brush:-2
    property var edgeTarget:null
    readonly property bool furnishing:selected && mode==="objects"
    readonly property int tileMaterial: {
        if(!selected)return -1
        const r=studio.room,v=r.tiles?Number(r.tiles[row*r.w+column]):7
        return v===7?(r.style?.[0]??0):v
    }
    function wallAt(x,y,side) {
        return Art.exposedEdge(studio.room,x,y,side) ? Art.wallOverride(studio.room,x,y,side)
                                                     : Art.partition(studio.room,x,y,side)
    }
    readonly property int firstSide: {
        if(!selected)return -1
        for(let i=0;i<4;i++)if(Art.partition(studio.room,column,row,i)>=0)return i
        for(let i=0;i<4;i++)if(Art.exposedEdge(studio.room,column,row,i))return i
        return 0
    }
    readonly property int shownSide:edgeTarget?.side??firstSide
    readonly property int shownWall: {
        if(!selected)return -1
        const value=wallAt(column,row,shownSide)
        return value>=0?value&7:Art.exposedEdge(studio.room,column,row,shownSide)?(studio.room.style?.[1]??0):-1
    }
    readonly property bool interior:edgeSelected && !Art.exposedEdge(studio.room,edgeTarget.x,edgeTarget.y,edgeTarget.side)
    function paintEdge(x,y,side,code) {
        const wall=[x,y,side,code]
        if(!Art.exposedEdge(studio.room,x,y,side))wall.push(true)
        studio.action("wall",{wall})
    }
    function chooseMode(next) {
        if(selected && !dismantle) {
            mode=next
            brush=-2
            edgeTarget=next==="wall"?{x:column,y:row,side:firstSide}:null
            return
        }
        resetSelection()
        mode=next
        if(next==="floor")brush=studio.room.style?.[0]||0
    }
    function canPaintEdge(x,y,side) {
        return !dismantle && studio.canRestyle && Art.inside(studio.room,x,y) &&
            (Art.exposedEdge(studio.room,x,y,side) || !!studio.office.partitions) &&
            !studio.doors.some(d=>d.x===x && d.y===y && d.side===side)
    }
    readonly property bool edgeSelected:!!edgeTarget && canPaintEdge(edgeTarget.x,edgeTarget.y,edgeTarget.side)
    readonly property int edgeCode: !edgeSelected ? -1 :
        wallAt(edgeTarget.x,edgeTarget.y,edgeTarget.side)
    readonly property int wallCode: brush>=0 && mode==="wall" ? brush : edgeCode
    readonly property int wallFinish: wallCode>=0 ? wallCode>>3 : studio.room.style?.[5]||0
    function selectWall(x,y,side,paint=true) {
        if(!canPaintEdge(x,y,side))return false
        if(selected || !Art.exposedEdge(studio.room,x,y,side)) {
            if(x!==column || y!==row)select(x,y,0)
            mode="wall"
        } else if(mode!=="wall")chooseMode("wall")
        edgeTarget={x,y,side}
        if(paint && brush!==-2)paintEdge(x,y,side,brush)
        return true
    }
    function pickEdge(x,y,px,py) {
        const r=studio.room
        if(mode==="floor" || marking || !!corner.length || group>=0 || dismantle || !studio.canRestyle || !Art.inside(r,x,y))return false
        const distances=[py,60-px,48-py,px]
        // A centre tap along the perimeter means the exterior wall. An
        // explicit tap on a different edge still selects that partition.
        const center=Math.min(...distances)>12
        if(mode==="wall" && center)
            for(let i=0;i<4;i++)if(Art.exposedEdge(r,x,y,i) && canPaintEdge(x,y,i))return selectWall(x,y,i)
        let side=-1
        for(let i=0;i<4;i++) {
            if((mode!=="wall" && distances[i]>12) || (side>=0 && distances[side]<=distances[i]))continue
            if(!Art.exposedEdge(r,x,y,i) && mode!=="wall" && Art.partition(r,x,y,i)<0)continue
            if(!canPaintEdge(x,y,i))continue
            side=i
        }
        if(side<0)return false
        return selectWall(x,y,side)
    }
    function finishWall(index) {
        // Selecting a wall first edits that wall. Choosing a material before
        // selecting a wall makes it a brush for subsequent edges.
        const code=index<0 ? -1 : index===7?7:index+(wallFinish<<3)
        if(edgeSelected && brush===-2)paintEdge(edgeTarget.x,edgeTarget.y,edgeTarget.side,code)
        else {brush=code;edgeTarget=null}
    }
    function finishSurface(index) {
        if(mode==="wall") {
            const material=wallCode>=0 ? wallCode&7 : studio.room.style?.[1]||0
            const code=material+(((wallFinish+1)%4)<<3)
            if(edgeSelected)paintEdge(edgeTarget.x,edgeTarget.y,edgeTarget.side,code)
            if(!edgeSelected || brush!==-2)brush=code
            return
        }
        const r=studio.room, style=(r.style||[0,0,0,0]).slice()
        while(style.length<6)style.push(0)
        style[index]=(style[index]+1)%4
        studio.action("resize",{name:r.name,w:r.w,h:r.h,theme:r.theme,style})
    }
    // A preview can already be visible while the room owner is validating it.
    property bool placing:false
    signal placed()
    onDirtyChanged:if(!dirty && placing && !!current && !blocked && kind>=0) {
        placing=false
        placed()
    }
    // Only keep reversible single-cell edits. No room snapshots or remote history.
    property var changes:[]
    property int cursor:0
    readonly property string roomKey: studio.office.host+"/"+studio.at+"/"+(studio.room.id||"")
    onRoomKeyChanged:clearHistory()
    function clearHistory(){cursor=0;changes=[]}
    // Reconcile only on accepted layout changes. A later edit to the same cell
    // retires its history even if another builder eventually restores our value.
    Connections {
        target:dock.studio
        enabled:dock.changes.length>0
        function onRoomChanged(){dock.reconcileHistory()}
    }
    function reconcileHistory() {
        const latest=new Map()
        for(let i=changes.length-1;i>=cursor;--i)latest.set(changes[i].key,i)
        for(let i=0;i<cursor;++i)latest.set(changes[i].key,i)
        const stale=new Set()
        for(const [key,i] of latest) {
            const c=changes[i], value=readCell(c)
            if(c.wall && value===-2)continue // A floor tile can temporarily cover this edge.
            if(JSON.stringify(value)===JSON.stringify(i<cursor?c.after:c.before))c.confirmed=true
            else if(c.confirmed)stale.add(key)
        }
        if(!stale.size)return
        const keep=c=>!stale.has(c.key)
        cursor=changes.slice(0,cursor).filter(keep).length
        changes=changes.filter(keep)
    }
    function readCell(c) {
        const r=studio.room
        if(c.wall)return canPaintEdge(c.x,c.y,c.side) && c.interior!==Art.exposedEdge(r,c.x,c.y,c.side)?wallAt(c.x,c.y,c.side):-2
        if(c.floor) {
            if(!Art.inside(r,c.x,c.y))return -1
            return r.tiles ? Number(r.tiles[c.x+c.y*r.w]) : 7
        }
        return r.items.find(v=>v[0]===c.x && v[1]===c.y && (v[5]||0)===c.layer) || []
    }
    function commit(request) {
        const p=request.wall || request.tile || request.item || [request.x,request.y]
        const c={floor:!!request.tile,wall:!!request.wall,interior:request.wall?.[4]===true,x:p[0],y:p[1],side:request.wall?p[2]:0,layer:request.layer || p[5] || 0}
        c.before=readCell(c)
        c.after=c.wall?p[3]:c.floor?p[2]:(request.item||[])
        const safe=c.wall || c.floor || (![c.before[2],c.after[2]].some(k=>k===51 || k===105 || k===106)
            && (c.layer!==0 || !items.some(v=>v[0]===c.x && v[1]===c.y && v[5]===2)))
        if(!studio.network.officeAction(studio.office.host,request))return false
        if(!safe){clearHistory();return true}
        if(JSON.stringify(c.before)!==JSON.stringify(c.after)) {
            c.key=c.interior?[c.x-(c.side===3?1:0),c.y-(c.side===0?1:0),"divider"+(c.side%2)].join("/"):
                [c.x,c.y,c.wall?"wall"+c.side:c.floor?"floor":c.layer].join("/")
            changes=changes.slice(Math.max(0,cursor-31),cursor).concat([c])
            cursor=changes.length
        }
        return true
    }
    function step(redo,execute) {
        if(!visible || !studio.canEdit)return false
        const c=changes[redo?cursor:cursor-1]
        if(!c)return false
        const expected=redo?c.before:c.after, target=redo?c.after:c.before
        if(JSON.stringify(readCell(c))!==JSON.stringify(expected))return false
        // Undo can target a different tile from the one selected in the editor.
        if(!c.wall && !c.floor && !c.layer && studio.catalog.seats.includes(expected[2])
            && !studio.catalog.seats.includes(target[2]) && studio.seatedAt(c.x,c.y))return false
        if(!execute)return true
        const op=c.wall?{op:"wall",wall:[c.x,c.y,c.side,target]}:
            c.floor?{op:"tile",tile:[c.x,c.y,target]}:
            target.length?{op:"place",item:target}:{op:"erase",x:c.x,y:c.y,layer:c.layer}
        if(c.interior)op.wall.push(true)
        if(!studio.network.officeAction(studio.office.host,Object.assign(op,{room:studio.at,expect:expected})))return false
        c.confirmed=false
        cursor+=redo?1:-1
        if(c.wall) {
            if(!c.interior)resetSelection()
            chooseMode("wall")
            selectWall(c.x,c.y,c.side,false)
        } else if(!c.floor) {
            select(c.x,c.y,c.layer)
        }
        return true
    }
    function apply() {
        if (!dirty || marking || corner.length || group>=0 || connection)return
        placing=true
        studio.action("place",{item:draft})
    }
    function cancelPlacement() {
        if(placing)select(column,row,surface)
    }
    function editDevice() {
        const spec=[column,row,kind,paint,turn,0,finish]
        if(current?.[2]===kind)spec.push(...current.slice(7))
        studio.channelRequested({op:"phone",edit:true,item:spec})
    }
    readonly property var items:studio.room.items
    property int column:-1
    property int row:0
    property int surface:0
    property int kind:-1
    property int paint:2
    property int turn:0
    property int finish:0
    property bool marking:false
    property var corner:[]
    property int group:-1
    readonly property var groups:studio.office.groups||[]
    readonly property var rect:corner.length?[Math.min(column,corner[0]),Math.min(row,corner[1]),
        Math.max(column,corner[0]),Math.max(row,corner[1])]:[column,row,column,row]
    readonly property int count:corner.length?items.filter(v=>v[0]>=rect[0] && v[0]<=rect[2] &&
        v[1]>=rect[1] && v[1]<=rect[3]).length:0
    readonly property var batch:{
        if(!selected)return []
        if(group>=0)return (groups[group]||[]).map(v=>[column+v[0],row+v[1]].concat(v.slice(2)))
        if(!corner.length || (kind!==0 && surface!==3) || kind<0)return []
        const list=[]
        for(let x=rect[0];x<=rect[2] && list.length<=studio.catalog.maxGroup;++x)
            for(let y=rect[1];y<=rect[3] && list.length<=studio.catalog.maxGroup;++y)
                if(x!==column || y!==row || !current || dirty)
                    list.push([x,y,kind,paint,turn,surface,finish])
        return list
    }
    readonly property var selectionRect:group>=0 && batch.length?[
        Math.min(...batch.map(v=>v[0])),Math.min(...batch.map(v=>v[1])),
        Math.max(...batch.map(v=>v[0])),Math.max(...batch.map(v=>v[1]))]:rect
    readonly property bool conflict:batch.length>studio.catalog.maxGroup || items.length+batch.length>studio.catalog.maxItems ||
        batch.some(d=>!Art.inside(studio.room,d[0],d[1]) || (d[5]===1 && d[1]!==0) ||
            items.some(v=>d[0]===v[0] && d[1]===v[1] && (d[5]||0)===(v[5]||0)))
    function resetBatch(){group=-1;marking=false;corner=[]}
    readonly property int edge:!selected || (surface!==0 && surface!==1)?-1:
        row===0 && column>0 && column<studio.room.w-1?0:
        row===studio.room.h-1 && column>0 && column<studio.room.w-1?2:
        row>0 && row<studio.room.h-1?(column===0?3:column===studio.room.w-1?1:-1):-1
    readonly property bool canBuildDoor:edge>=0 && Art.exposedEdge(studio.room,column,row,edge) && !studio.doors.some(d=>d.x===column && d.y===row) &&
        (edge!==0 || !find(1)) && (studio.canAddRoom || studio.canLink)
    readonly property bool selected:column>=0
    readonly property var base:find(0)
    readonly property var current:find(surface)
    onCurrentChanged:if(selected && !placing && !marking && !corner.length && group<0 && !connection)readSelection()
    readonly property bool canStack:!!base && studio.catalog.supports.includes(base[2])
    readonly property bool connection:kind===105 || kind===106
    readonly property bool locked:current?.[2]>studio.catalog.limit ||
        (current?.[2]===106 && current.length===8 && !studio.office.owner) ||
        (surface===0 && find(2)?.[2]>studio.catalog.limit)
    readonly property bool blocked:locked || (surface===1 && studio.doors.some(d=>d.x===column && d.y===0))
    readonly property bool dirty:selected && !blocked && kind>=0 && (!current || current[2]!==kind || current[3]!==paint || current[4]!==turn || (current[6]||0)!==finish)
    readonly property var draft:{
        if(!dirty)return null
        const spec=[column,row,kind,paint,turn,surface]
        if(kind===12 && current?.[2]===12 && current.length===8)spec.push(finish,current[7])
        else if(finish)spec.push(finish)
        return spec
    }
    readonly property var preview:{
        if(marking||corner.length||group>=0)return conflict?items:items.concat(batch)
        if(!draft)return items
        const result=items.filter(v=>v[0]!==column || v[1]!==row ||
             ((v[5]||0)!==surface && !(surface===0 && v[5]===2 && !studio.catalog.supports.includes(kind))))
        return result.concat([draft])
    }
    property string category:""
    readonly property var actions: [Art.fixtures.wardrobe,36,51,46,7,89,0,9,97,105,106,12,55,63,64,65,66,76,77,99,100,101]
    readonly property var sections: {
        if(!visible || !furnishing || dismantle || surface===3)return []
        const groups=[
            {key:"actions",glyph:"play",name:qsTr("Interactive furniture"),items:actions},
            {key:"tables",glyph:"table",name:qsTr("Tables"),items:[0,72,8,81,88,111,118,124]},
            {key:"seats",glyph:"furnish",name:qsTr("Seating"),items:[1,5,10,89,50,102,113,117,123]},
            {key:"windows",glyph:"window",name:qsTr("Windows"),items:[14,67,68,131,132,133]},
            {key:"garden",glyph:"plant",name:qsTranslate("EchoBoard","Garden"),items:[2,4,40,41,42,43,45,52,90,91,92,93,96,104,107,110,112,120]},
            {key:"media",glyph:"screen",name:qsTr("Media"),items:[7,36,46,51,55,64,65,66,76,77,105,106,114,115,118]},
            {key:"light",glyph:"bulb",name:qsTr("Lighting"),items:[3,15,20,74,103,108,109,119,125]},
            {key:"home",glyph:"home",name:qsTr("Household"),items:[6,9,49,75,78,79,80,81,82,83,84,85,86,87,88,97,99,100,101,116,126]},
            {key:"party",glyph:"star",name:qsTr("Decorations"),items:[16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,121,122,125,127,128,129,130]}
        ]
        return groups.filter(g=>studio.catalog.layers[surface].some(k=>g.items.includes(k)))
    }
    readonly property var section: sections.find(g=>g.key===category)
    readonly property var catalogue: {
        if(!visible || !furnishing || dismantle)return []
        const ids=studio.catalog.layers[surface]
        if(section)return section.items.filter(k=>ids.includes(k))
        return actions.filter(k=>ids.includes(k)).concat(ids.filter(k=>!actions.includes(k)))
    }
    function find(mount) {
        return items.find(v=>v[0]===column && v[1]===row && (v[5]||0)===mount)
    }
    function readSelection() {
        kind=current?.[2]??-1;paint=current?.[3]??2;turn=current?.[4]??0;finish=current?.[6]??0
    }
    function select(x,y,mount) {
        edgeTarget=null
        mode="objects"
        placing=false
        if(x>=0)brush=-2
        if(marking && x>=0) {corner=[x,y];marking=false;return}
        resetBatch()
        if(surface!==mount || x<0)category=""
        column=x;row=y;surface=mount
        readSelection()
        // Keep alternative panes together even on a shelf with only one visible row.
        if(mount===1 && Art.glass(kind))category="windows"
        else if(kind>=0 && section && !section.items.includes(kind))category=""
        tiles.positionViewAtBeginning()
        if(kind>=0)Qt.callLater(tiles.keepSelectionVisible)
    }
    function resetSelection(){brush=-2;select(-1,0,0)}
    onCanStackChanged:if(!canStack && surface===2)select(column,row,0)
    width:attached?parent.width:!selected?Math.min(570,studio.width-12):dismantle?Math.min(330,studio.width-12):side?250:studio.width-12
    readonly property bool materialWrap:width-12<(mode==="wall"?9:10)*34-2
    readonly property int paletteHeight:materialWrap?136:94
    height: attached?parent.height:!selected?(mode==="objects"?56:paletteHeight):dismantle?118:side?studio.availableHeight-12:mode!=="objects"?paletteHeight+(mode==="wall"?92:48):Math.min(Math.max(208,studio.availableHeight*(kind>=0?.47:.40)),kind<0?278:320)
    readonly property bool compact:!side || height<500
    readonly property bool tight:compact && height<308 && swatches.visible
    anchors.right:parent.right;anchors.rightMargin:attached?0:!selected?(studio.width-width)/2:6
    anchors.bottom:parent.bottom;anchors.bottomMargin:attached?0:6+studio.toolbarInset
    radius:attached?0:!selected && mode==="objects"?height/2:Math.min(14,Theme.panelRadius);color:Theme.surface;clip:true
    component Chip: StudioButton {
        quiet:!picked
        implicitWidth:36;implicitHeight:34
        font.pixelSize:13
    }
    component LayerButton: Chip {
        id:layer
        required property string label
        required property string symbol
        required property string probe
        required property int code
        required property string sample
        readonly property real preferred:Math.max(implicitWidth,Math.ceil(layerMetrics.advanceWidth(label))+14)
        FontMetrics {id:layerMetrics;font:layer.font}
        FontMetrics {id:minimumLabel;font.family:layer.font.family;font.bold:true;font.pixelSize:10}
        readonly property real labelMinimum:Math.ceil(minimumLabel.advanceWidth(label))
        leftPadding:2;rightPadding:2
        implicitHeight:dock.selected?44:36
        Layout.fillWidth:true;Layout.preferredWidth:dock.selected?Math.max(46,Math.min(96,labelMinimum+12)):preferred
        text:label
        Accessible.name:label+(dock.selected?" "+sample:"")
        contentItem:Item {
            objectName:layer.probe
            readonly property int value:layer.code
            implicitWidth:layer.wide?layer.labelMinimum:18;implicitHeight:34
            Column {
                anchors.centerIn:parent;spacing:0
                Glyph {
                    anchors.horizontalCenter:parent.horizontalCenter
                    width:16;height:16;symbol:layer.symbol
                    color:layer.palette.windowText
                    visible:!layer.wide
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:layer.label;font.pixelSize:dock.selected?12:13;font.bold:layer.picked
                    width:Math.max(1,layer.availableWidth);horizontalAlignment:Text.AlignHCenter
                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:10
                    color:layer.palette.windowText;visible:layer.wide
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:layer.sample;font.pixelSize:17;font.bold:true;color:layer.palette.windowText
                    visible:dock.selected
                }
            }
        }
        readonly property bool wide:availableWidth>=labelMinimum && (dock.selected || width>=preferred)
        iconOnly:!wide
    }
    component FinishChip: Chip {
        id:finishButton
        required property int material
        property color sample:"#7a96b2"
        contentItem:Row {
            spacing:5
            leftPadding:Math.max(0,(width-preview.width-(caption.visible?caption.width+spacing:0))/2)
            SceneCanvas {
                id:preview
                objectName:"studioFinishPreview"
                anchors.verticalCenter:parent.verticalCenter
                width:24;height:24
                readonly property color ink:finishButton.sample
                readonly property int surface:finishButton.material
                onInkChanged:requestPaint()
                onSurfaceChanged:requestPaint()
                onPaint:{
                    const c=getContext("2d");c.reset()
                    Art.box(c,1,3,22,20,5,"#5a443e58")
                    Art.box(c,1,1,22,19,5,ink)
                    Art.finish(c,surface,1,1,22,19,true)
                    c.beginPath();c.roundedRect(1,1,22,19,5,5);c.strokeStyle="#80504c62";c.stroke()
                }
            }
            Text {
                id:caption
                anchors.verticalCenter:parent.verticalCenter
                text:dock.studio.finishNames[finishButton.material]
                font:finishButton.font;color:Theme.text
                visible:implicitWidth+preview.width+8<=parent.width
            }
        }
    }
    Row {
        id:history
        anchors.right:done.left;anchors.verticalCenter:done.verticalCenter;spacing:2;z:2
        anchors.verticalCenterOffset:dock.selected && !dock.tight && dock.width<335 ? 38 : 0
        visible:dock.changes.length>0 && !dock.dismantle
        Chip {
            id:back;objectName:"studioUndo";text:"↶";font.pixelSize:21
            Accessible.name:qsTranslate("Studio","Undo");enabled:dock.step(false,false)
            onClicked:dock.step(false,true)
            Shortcut {sequences:[StandardKey.Undo];enabled:back.visible && back.enabled;onActivated:back.clicked()}
        }
        Chip {
            id:forward;objectName:"studioRedo";text:"↷";font.pixelSize:21
            Accessible.name:qsTr("Redo");enabled:dock.step(true,false)
            onClicked:dock.step(true,true)
            Shortcut {sequences:[StandardKey.Redo];enabled:forward.visible && forward.enabled;onActivated:forward.clicked()}
        }
    }
    // Keep the tabs under the same finger when the first edit reveals undo.
    readonly property real reserved:done.width+6+(!dismantle && (!selected || tight || width>=335)?history.width:0)
    Chip {
        id:done
        objectName:"studioDone";glyph:"close";width:Theme.touchTarget;height:width;z:2
        anchors.right:parent.right;anchors.top:parent.top;anchors.margins:dock.compact?3:5
        Accessible.name:qsTranslate("Channels","Close");onClicked:dock.studio.tool=""
    }
    ColumnLayout {
        id:editor
        anchors.fill:parent;anchors.margins:dock.compact?4:10;spacing:dock.compact?2:6
        RowLayout {
            id:tools
            visible:!dock.selected || !dock.dismantle
            Layout.fillWidth:true;Layout.rightMargin:dock.reserved;spacing:3
            Layout.minimumHeight:dock.selected?44:34
            LayerButton {
                id:objectsTab;objectName:"studioBrush_-2";probe:"studioCellObject"
                label:qsTranslate("Studio","Objects");symbol:"furnish";picked:dock.mode==="objects"
                code:dock.current?.[2]??-1;sample:code<0?"–":Art.icons[code]||"?"
                enabled:!dock.dismantle || dock.mode==="objects"
                onClicked:dock.chooseMode("objects")
            }
            LayerButton {
                id:floorTab;objectName:"studioBuildFloors";probe:"studioCellFloor"
                label:qsTr("Floor");symbol:"floor";visible:!dock.dismantle;picked:dock.mode==="floor"
                code:dock.tileMaterial;sample:code===8?"🪨":Art.floors[code]||"–"
                onClicked:dock.chooseMode("floor")
            }
            LayerButton {
                id:wallTab;objectName:"studioBuildWalls";probe:"studioCellWall"
                label:qsTr("Wall");symbol:"wall";visible:!dock.dismantle && dock.studio.canRestyle;picked:dock.mode==="wall"
                code:dock.shownWall;sample:code===7?"🚪":Art.walls[code]||"–"
                onClicked:dock.chooseMode("wall")
            }
            Chip {
                id:roomsTab;objectName:"studio_rooms";glyph:"blueprint";text:qsTranslate("Studio","Rooms")
                visible:dock.studio.canEdit || dock.studio.canRemoveRoom || dock.studio.linksAllowed
                onClicked:{dock.studio.previousRooms=dock.studio.rooms.length;dock.studio.panel("rooms")}
            }
        }
        RowLayout {
            visible:dock.selected && !dock.tight
            Layout.fillWidth:true;spacing:5
            Text {
                objectName:"studioBuildTarget"
                Layout.fillWidth:true;elide:Text.ElideRight
                text:(dock.locked?"🔒  ":dock.kind>=0?(Art.icons[dock.kind]||"")+"  ":"")+
                    (dock.marking?qsTr("Select a spot")+"  ↘":dock.corner.length || dock.group>=0?
                     (dock.selectionRect[2]-dock.selectionRect[0]+1)+" × "+(dock.selectionRect[3]-dock.selectionRect[1]+1)+"   ·   "+(dock.group>=0?dock.batch.length:dock.count)+" / "+dock.studio.catalog.maxGroup:
                     (dock.surface===2?qsTr("On top")+"   ·   ":dock.surface===3?qsTr("Rug")+"   ·   ":"⌖  ")+
                     (dock.column+1)+" · "+(dock.row+1))+
                    (dock.section && !dock.marking && !dock.corner.length && dock.group<0 ? "   ·   "+dock.section.name : "")
                color:Theme.text;font.pixelSize:14;font.bold:true
            }
            Item { Layout.preferredWidth:dock.dismantle?38:history.visible && dock.width<335?history.width+32:0;Layout.preferredHeight:dock.compact?21:32 }
        }
        RowLayout {
            Layout.fillWidth:true;spacing:3
            visible:dock.furnishing
            Chip {
                objectName:"studioBack"; text:"‹"; font.pixelSize:22;implicitWidth:32
                Accessible.name:qsTranslate("Studio","Back")
                onClicked:dock.select(-1,0,0)
            }
            Repeater {
                model:[0,3,2,1]
                Chip {
                    required property int modelData
                    objectName:"studioLayer_"+modelData
                    Layout.fillWidth:true;Layout.preferredWidth:1
                    glyph:["floor","wall","tabletop","rug"][modelData]
                    Accessible.name:[qsTr("Floor"),qsTr("Wall"),qsTr("On top"),qsTr("Rug")][modelData]
                    implicitHeight:38
                    picked:dock.surface===modelData
                    enabled:dock.selected && (modelData!==2 || dock.canStack)
                    onClicked:dock.select(dock.column,modelData===1?0:dock.row,modelData)
                }
            }
            Chip {
                objectName:"studioArea";glyph:"selectArea";visible:dock.furnishing && !dock.dismantle
                picked:dock.marking||!!dock.corner.length
                Accessible.name:qsTr("Select area")
                onClicked:{const start=!picked;dock.resetBatch();dock.marking=start}
            }
        }
        RowLayout {
            id:sides
            visible:dock.selected && dock.mode==="wall"
            Layout.fillWidth:true;spacing:4
            Repeater {
                model:4
                Chip {
                    required property int index
                    objectName:"studioSide_"+index
                    text:["↑","→","↓","←"][index];font.pixelSize:20
                    Layout.fillWidth:true;implicitHeight:40
                    enabled:dock.selected && dock.canPaintEdge(dock.column,dock.row,index)
                    picked:dock.shownSide===index
                    onClicked:dock.selectWall(dock.column,dock.row,index,false)
                }
            }
            Chip {
                objectName:"studioInnerDoor"
                visible:dock.interior && dock.edgeCode>=0
                glyph:"doors";implicitHeight:40;Layout.fillWidth:true
                Accessible.name:qsTr("Wall")+" · "+(picked?qsTranslate("Channels","Close"):qsTranslate("Channels","Open"))
                picked:dock.edgeCode===7
                onClicked:dock.finishWall(picked?(dock.studio.room.style?.[1]??0):7)
            }
        }
        Flow {
            id:materials
            visible:dock.mode!=="objects" && !dock.dismantle
            enabled:!dock.selected || !walls || dock.edgeSelected
            Layout.fillWidth:true;spacing:2
            readonly property bool walls:dock.mode==="wall"
            readonly property var choices:visible?(walls?[-1,0,1,2,3,4,5,6]:[8,2,0,1,3,4,5,6,-1]):[]
            readonly property int chipWidth:dock.materialWrap?Math.floor((width-8)/5):
                Math.max(32,Math.min(49,Math.floor((width-2*choices.length)/(choices.length+1))))
            Repeater {
                model:materials.choices
                delegate:Chip {
                    required property int modelData
                    objectName:(materials.walls?"studioWallStyle_":"studioBrush_")+modelData
                    width:materials.chipWidth;height:39
                    enabled:!(materials.walls && dock.interior && dock.edgeCode===7 && modelData<0)
                    glyph:modelData===-1?(materials.walls?"reset":"erase"):""
                    picked:materials.walls && dock.wallCode>=0 ? (dock.wallCode&7)===modelData : (dock.selected && !materials.walls ? dock.tileMaterial : dock.brush)===modelData
                    Accessible.name:modelData===-1?qsTranslate("Channels","Remove"):
                        (materials.walls?qsTr("Wall")+" "+Art.walls[modelData]:qsTr("Floor")+" "+(modelData===8?"🪨":Art.floors[modelData]))
                    ToolTip.visible:hovered;ToolTip.text:Accessible.name;ToolTip.delay:420
                    onClicked: {
                        if(materials.walls)dock.finishWall(modelData)
                        else if(dock.selected) {
                            dock.studio.action("tile",{tile:[dock.column,dock.row,modelData]})
                        } else dock.brush=modelData
                    }
                    SceneCanvas {
                        anchors.centerIn:parent;width:Math.min(36,parent.width-7);height:27;visible:parent.modelData>=0
                        readonly property string materialState:[materials.walls,parent.modelData,dock.studio.room.theme,dock.studio.season].join("/")
                        onMaterialStateChanged:requestPaint()
                        onPaint:{
                            const c=getContext("2d");c.reset()
                            if(materials.walls) {
                                c.scale(width/60,height/72)
                                Art.floor(c,{w:1,h:1,theme:dock.studio.room.theme,style:[0,parent.modelData,0]},0)
                            } else {
                                c.scale(width/60,height/48)
                                Art.floorMaterial(c,{w:1,h:1,theme:dock.studio.room.theme,style:[parent.modelData]},60,48,
                                    dock.studio.season,[],"",()=>.5)
                            }
                        }
                    }
                }
            }
            FinishChip {
                visible:materials.visible && (!dock.selected || materials.walls && dock.edgeCode>=0 && dock.edgeCode!==7)
                enabled:dock.studio.canRestyle
                objectName:"studioSurface_"+(materials.walls?1:0)
                readonly property int section:materials.walls?5:4
                readonly property int finish:materials.walls ? dock.wallFinish : dock.studio.room.style?.[section]||0
                width:materials.chipWidth;height:39
                material:finish
                Accessible.name:(materials.walls?qsTr("Wall"):qsTranslate("Channels","Whole room"))+" · "+dock.studio.finishNames[finish]
                ToolTip.visible:hovered;ToolTip.text:Accessible.name;ToolTip.delay:420
                onClicked:dock.finishSurface(section)
            }
        }
        Item {
            visible:!dock.furnishing
            Layout.fillHeight:true; Layout.fillWidth:true
            Text {
                anchors.centerIn:parent; width:parent.width
                visible:dock.mode==="objects" && parent.height>implicitHeight
                horizontalAlignment:Text.AlignHCenter; wrapMode:Text.Wrap
                text:"⌖   "+qsTr("Select a spot"); color:Theme.text; font.bold:true
            }
        }
        Flow {
            visible:dock.sections.length>0
            Layout.fillWidth:true
            Repeater {
                model:dock.sections.concat([{key:"",glyph:"grid",name:qsTranslate("Studio","Objects")}])
                StudioButton {
                    required property var modelData
                    objectName:"studioCategory_"+modelData.key
                    width:Math.min(46,Math.floor(parent.width/(dock.sections.length+1)))
                    height:dock.height>=270?Theme.touchTarget:35;quiet:true
                    picked:modelData.key===dock.category
                    glyph:modelData.glyph
                    text:modelData.name
                    onClicked:{dock.category=picked?"":modelData.key;tiles.positionViewAtBeginning()}
                }
            }
        }
        GridView {
            id:tiles;objectName:"studioFurniture";visible:dock.furnishing && !dock.dismantle
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:42;clip:true
            interactive:contentHeight>height
            boundsBehavior:Flickable.StopAtBounds
            enabled:dock.selected && !dock.blocked
            opacity:enabled?1:.55
            cellWidth:Math.floor(width/Math.max(3,Math.floor(width/54)))
            cellHeight:Math.max(42,Math.min(60,height/Math.max(1,Math.floor(height/46))))
            model:dock.catalogue
            // Opening the colour strip can shrink a scrolled catalogue by several rows.
            function keepSelectionVisible() {
                if(!visible || dock.kind<0)return
                const index=model.indexOf(dock.kind)
                if(index>=0)positionViewAtIndex(index,GridView.Contain)
            }
            onHeightChanged:Qt.callLater(keepSelectionVisible)
            onCellWidthChanged:Qt.callLater(keepSelectionVisible)
            ScrollBar.vertical:ScrollBar {width:5}
            delegate: Chip {
                id:option
                required property int modelData
                objectName:"studioPick_"+modelData
                enabled:!dock.studio.editedSeat || dock.studio.catalog.seats.includes(modelData)
                opacity:enabled?1:.4
                Glyph {
                    visible:option.modelData===Art.fixtures.wardrobe
                    anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:2
                    symbol:"outfit";color:Theme.accent;width:15;height:15;z:2
                }
                width:tiles.cellWidth-4;height:tiles.cellHeight-4
                picked:dock.kind===modelData
                Accessible.name:modelData===Art.fixtures.wardrobe?qsTranslate("Channels","Appearance"):
                    modelData===36?qsTranslate("ArcadeInfo","Arcade"):Art.icons[modelData]
                onClicked:{
                    dock.group=-1;dock.kind=modelData;dock.turn=0
                    if(dock.connection && !dock.marking && !dock.corner.length)dock.editDevice()
                    else dock.apply()
                }
                contentItem:SceneCanvas {
                    readonly property int accent:option.picked?dock.paint:[1,9,2,5,0,3][option.modelData%6]
                    onAccentChanged:requestPaint()
                    readonly property int season:dock.studio.season
                    onSeasonChanged:requestPaint()
                    onPaint:{
                        const c=getContext("2d"), id=option.modelData
                        const carpet=dock.surface===3
                        c.reset();c.translate(width/2,height*(carpet?.5:.84))
                        const ratio=Math.min(width/92,height/90)*(carpet?(id===69?.28:.44):Art.tv(id)?(id===76?.59:id===7?.8:1):1)
                        c.scale(ratio,ratio)
                        Art.item(c,id,accent,0,0,640,0,season,dock.surface)
                    }
                }
                Text {
                    anchors.centerIn:parent;visible:Art.charm(option.modelData)
                    text:visible?Art.icons[option.modelData]:"";font.pixelSize:22
                }
                Text {
                    anchors.bottom:parent.bottom;anchors.right:parent.right;anchors.margins:3
                    text:option.modelData===77?"XL":option.modelData===76?"S":option.modelData===7?"M":""
                    color:Theme.text;font.pixelSize:10;font.bold:true
                }
            }
        }
        GridLayout {
            visible:dock.furnishing && !dock.dismantle
            Layout.fillWidth:true
            // Share a row on short screens, even with all three furniture sets saved.
            columns:dock.compact?2:1
            columnSpacing:8;rowSpacing:6
            RowLayout {
                visible:!dock.dismantle && dock.selected && (!!dock.corner.length || dock.groups.length>0)
                spacing:4
                Chip {
                    objectName:"studioRemember";glyph:"copy";visible:!!dock.corner.length
                    enabled:dock.count>0 && dock.count<=dock.studio.catalog.maxGroup && !dock.items.some(v=>v[2]>dock.studio.catalog.limit &&
                        v[0]>=dock.rect[0] && v[0]<=dock.rect[2] && v[1]>=dock.rect[1] && v[1]<=dock.rect[3])
                    Accessible.name:qsTranslate("Channels","Save")
                    onClicked:{dock.studio.action("remember",{corner:dock.rect});dock.resetBatch()}
                }
                Repeater {
                    model:dock.groups.length
                    Chip {
                        required property int index
                        objectName:"studioGroup_"+index
                        readonly property var saved:dock.groups[index]||[]
                        enabled:saved.every(v=>v[2]<=dock.studio.catalog.limit)
                        text:saved.length?((Art.icons[saved[0][2]]||"?")+" "+saved.length):""
                        picked:dock.group===index
                        Accessible.name:qsTranslate("Studio","Objects")+" "+(index+1)
                        implicitWidth:Theme.touchTarget;implicitHeight:Theme.touchTarget
                        onClicked:{const use=!picked;dock.resetBatch();if(use)dock.group=index}
                    }
                }
            }
            Flickable {
                id:swatches
                objectName:"studioPalette"
                readonly property int target:Qt.platform.os==="android"?48:Theme.touchTarget
                readonly property var paints:Art.paints.slice(0,dock.studio.catalog.furniturePaintCount)
                readonly property int rows:dock.compact?1:Math.ceil(paints.length/Math.max(1,Math.floor(width/target)))
                readonly property int columns:Math.ceil(paints.length/rows)
                readonly property int cell:Math.max(target,Math.floor(width/columns))
                Layout.fillWidth:true;Layout.preferredWidth:1
                Layout.minimumHeight:rows*target
                Layout.maximumHeight:Layout.minimumHeight
                enabled:dock.selected && !dock.locked
                visible:!dock.dismantle && dock.kind>=0 && !dock.marking && dock.group<0
                contentWidth:columns*cell
                clip:true;interactive:contentWidth>width
                boundsBehavior:Flickable.StopAtBounds
                flickableDirection:Flickable.HorizontalFlick
                ScrollIndicator.horizontal:ScrollIndicator {active:swatches.interactive}
                function reveal(index) {
                    if(!visible || !width)return
                    const left=index%columns*cell
                    contentX=Math.max(0,Math.min(left,Math.max(contentX,left+cell-width)))
                }
                onWidthChanged:reveal(dock.paint)
                onVisibleChanged:reveal(dock.paint)
                Connections {
                    target:dock
                    function onPaintChanged(){swatches.reveal(dock.paint)}
                }
                WheelHandler {
                    enabled:swatches.interactive
                    target:null
                    onWheel:event=>{
                        const dy=event.pixelDelta.y || event.angleDelta.y*swatches.cell/120
                        if(!dy || event.angleDelta.x)return
                        swatches.contentX=Math.max(0,Math.min(swatches.contentWidth-swatches.width,swatches.contentX-dy))
                        event.accepted=true
                    }
                }
                Grid {
                    columns:swatches.columns
                    Repeater {
                        model:swatches.visible?swatches.paints:[]
                        Chip {
                            id:tint
                            required property int index
                            required property string modelData
                            objectName:"studioPaint_"+index
                            width:swatches.cell;height:swatches.target
                            picked:dock.paint===index
                            Accessible.name:qsTranslate("Channels","Colour palette")+" "+(index+1)
                            onActiveFocusChanged:if(activeFocus)swatches.reveal(index)
                            background:Item {
                                Rectangle {
                                    anchors.centerIn:parent;width:30;height:width;radius:width/2;color:tint.modelData
                                    border.color:tint.hovered||tint.visualFocus?Theme.text:Theme.border;border.width:tint.hovered||tint.visualFocus?2:1
                                    Rectangle {
                                        visible:tint.picked
                                        anchors.centerIn:parent;width:20;height:width;radius:width/2;color:"#241e36"
                                        Glyph {anchors.centerIn:parent;symbol:"check";color:"white";width:16;height:16}
                                    }
                                }
                            }
                            onClicked:{dock.paint=index;dock.apply()}
                        }
                    }
                }
            }
        }
        RowLayout {
            id:objectActions
            visible:dock.furnishing && (dock.kind>=0 || dock.canBuildDoor || dock.dismantle || dock.group>=0 || !!dock.corner.length)
            spacing:6;Layout.fillWidth:true
            Layout.minimumHeight:Theme.touchTarget
            Chip {
                Layout.fillWidth:true;Layout.preferredHeight:Theme.touchTarget
                objectName:"studioErase";glyph:"erase";visible:dock.kind>=0 || dock.dismantle
                enabled:!!dock.current && !dock.locked && !dock.studio.editedSeat
                Accessible.name:qsTranslate("Channels","Remove")
                onClicked:{
                    dock.studio.action("erase",{x:dock.column,y:dock.row,layer:dock.surface})
                    dock.kind=-1
                }
            }
            Chip {
                Layout.fillWidth:true;Layout.preferredHeight:Theme.touchTarget
                visible:!dock.dismantle;text:"↻";font.pixelSize:19;enabled:!dock.locked && dock.kind>=0 && !Art.glass(dock.kind)
                Accessible.name:qsTranslate("GameHelp","Rotate")
                onClicked:{dock.turn=(dock.turn+1)%4;dock.apply()}
            }
            Chip {
                objectName:"studioBuildDoor"
                parent:sides.visible?sides:objectActions
                visible:dock.canBuildDoor && (!sides.visible || dock.shownSide===dock.edge)
                implicitWidth:Theme.touchTarget;Layout.preferredHeight:Theme.touchTarget
                Accessible.name:qsTranslate("Studio","Rooms")
                primary:true
                contentItem:Item {
                    Glyph {symbol:"doors";color:Theme.accentText;width:20;height:20;x:1;anchors.verticalCenter:parent.verticalCenter}
                    Text {anchors.right:parent.right;anchors.top:parent.top;text:"+";font.pixelSize:13;font.bold:true;color:Theme.accentText}
                }
                onClicked:dock.studio.addDoor(dock.edge,dock.edge%2?dock.row:dock.column)
            }
            FinishChip {
                Layout.fillWidth:true;Layout.preferredHeight:Theme.touchTarget
                objectName:"studioFinish";visible:!dock.dismantle;enabled:!dock.locked && dock.kind>=0 && !Art.glass(dock.kind)
                material:dock.finish;sample:Art.paints[dock.paint]
                Accessible.name:dock.studio.finishNames[dock.finish]
                picked:dock.finish!==0;onClicked:{dock.finish=(dock.finish+1)%4;dock.apply()}
            }
            Chip {
                Layout.fillWidth:true;Layout.preferredHeight:Theme.touchTarget
                glyph:dock.connection?"settings":"check"
                Accessible.name:dock.connection?qsTranslate("Channels","Settings"):qsTranslate("Channels","Save")
                primary:!dock.connection;font.bold:true;font.pixelSize:18
                objectName:"studioApply";visible:!dock.dismantle && (dock.connection || dock.group>=0 || !!dock.corner.length)
                enabled:!dock.marking && (dock.group>=0||dock.corner.length?
                    dock.batch.length>0 && !dock.conflict:dock.dirty || (dock.connection && !dock.blocked))
                onClicked:{
                    if(dock.batch.length){dock.studio.action("group",{items:dock.batch});dock.resetBatch()}
                    else if(dock.connection)dock.editDevice()
                }
            }
        }
    }
}
