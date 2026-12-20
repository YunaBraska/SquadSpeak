pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "StudioArt.js" as Art

Rectangle {
    id: dock
    required property var studio
    readonly property bool dismantle:!studio.canEdit
    readonly property bool attached: !!studio.editorSlot
    parent: attached ? studio.editorSlot : studio
    readonly property bool side:attached || (selected && !dismantle && studio.width>=690 && studio.availableHeight>=350)
    property int brush:-2
    property var edgeTarget:null
    function pickEdge(x,y,px,py) {
        const r=studio.room
        if(brush!==-2 || dismantle || !studio.canRestyle || !Art.inside(r,x,y))return false
        const distances=[py,60-px,48-py,px]
        const adjacent=[[0,-1],[1,0],[0,1],[-1,0]]
        let side=-1
        for(let i=0;i<4;i++) {
            if(distances[i]>12 || (side>=0 && distances[side]<=distances[i]))continue
            if(Art.inside(r,x+adjacent[i][0],y+adjacent[i][1]))continue
            if(studio.doors.some(d=>d.x===x && d.y===y && d.side===i))continue
            side=i
        }
        if(side<0)return false
        select(-1,0,0)
        edgeTarget={x,y,side}
        return true
    }
    function finishWall(index) {
        const r=studio.room,style=(r.style||[0,0,0,0]).slice()
        if(style[1]===index)return
        style[1]=index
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
    function readCell(c) {
        const r=studio.room
        if(c.floor) {
            if(!Art.inside(r,c.x,c.y))return -1
            return r.tiles ? Number(r.tiles[c.x+c.y*r.w]) : 7
        }
        return r.items.find(v=>v[0]===c.x && v[1]===c.y && (v[5]||0)===c.layer) || []
    }
    function commit(request) {
        const p=request.tile || request.item || [request.x,request.y]
        const c={floor:!!request.tile,x:p[0],y:p[1],layer:request.layer || p[5] || 0}
        c.before=readCell(c)
        c.after=c.floor?p[2]:(request.item||[])
        const safe=c.floor || (![c.before[2],c.after[2]].some(k=>k===51 || k===105 || k===106)
            && (c.layer!==0 || !items.some(v=>v[0]===c.x && v[1]===c.y && v[5]===2)))
        if(!studio.network.officeAction(studio.office.host,request))return false
        if(!safe){clearHistory();return true}
        if(JSON.stringify(c.before)!==JSON.stringify(c.after)) {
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
        if(!execute)return true
        const op=c.floor?{op:"tile",tile:[c.x,c.y,target]}:target.length?{op:"place",item:target}:
            {op:"erase",x:c.x,y:c.y,layer:c.layer}
        if(!studio.network.officeAction(studio.office.host,Object.assign(op,{room:studio.at,expect:expected})))return false
        cursor+=redo?1:-1
        if(!c.floor) {
            select(c.x,c.y,c.layer)
            kind=target[2]??-1;paint=target[3]??2;turn=target[4]??0;finish=target[6]??0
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
    readonly property bool conflict:batch.length>studio.catalog.maxGroup || items.length+batch.length>studio.catalog.maxItems ||
        batch.some(d=>!Art.inside(studio.room,d[0],d[1]) || (d[5]===1 && d[1]!==0) ||
            items.some(v=>d[0]===v[0] && d[1]===v[1] && (d[5]||0)===(v[5]||0)))
    function resetBatch(){group=-1;marking=false;corner=[]}
    readonly property int edge:!selected || (surface!==0 && surface!==1)?-1:
        row===0 && column>0 && column<studio.room.w-1?0:
        row===studio.room.h-1 && column>0 && column<studio.room.w-1?2:
        row>0 && row<studio.room.h-1?(column===0?3:column===studio.room.w-1?1:-1):-1
    readonly property bool canBuildDoor:edge>=0 && !studio.doors.some(d=>d.x===column && d.y===row) &&
        (edge!==0 || !find(1)) && (studio.canAddRoom || studio.canLink)
    readonly property bool selected:column>=0
    readonly property var base:find(0)
    readonly property var current:find(surface)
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
    readonly property var sections: {
        if(!visible || !selected || dismantle || surface===3)return []
        const groups=[
            ["tables","🍽",[0,72,8,81,88,111,118,124]],
            ["seats","🛋",[1,5,10,89,50,102,113,117,123]],
            ["windows","🪟",[14,67,68,131,132,133]],
            ["garden","🪴",[2,4,40,41,42,43,45,52,90,91,92,93,96,104,107,110,112,120]],
            ["media","📻",[7,36,46,51,55,64,65,66,76,77,105,106,114,115,118]],
            ["light","💡",[3,15,20,74,103,108,109,119,125]],
            ["home","☕",[6,9,49,75,78,79,80,81,82,83,84,85,86,87,88,97,99,100,101,116,126]],
            ["party","🎉",[16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,121,122,125,127,128,129,130]]
        ]
        return groups.filter(g=>studio.catalog.layers[surface].some(k=>g[2].includes(k)))
    }
    readonly property var catalogue: {
        if(!visible || !selected || dismantle)return []
        const ids=studio.catalog.layers[surface]
        const section=sections.find(g=>g[0]===category)
        return section?ids.filter(k=>section[2].includes(k)):ids
    }
    function find(mount) {
        return items.find(v=>v[0]===column && v[1]===row && (v[5]||0)===mount)
    }
    function select(x,y,mount) {
        edgeTarget=null
        placing=false
        if(x>=0)brush=-2
        if(marking && x>=0) {corner=[x,y];marking=false;return}
        resetBatch()
        if(surface!==mount || x<0)category=""
        column=x;row=y;surface=mount
        kind=current?.[2]??-1;paint=current?.[3]??2;turn=current?.[4]??0;finish=current?.[6]??0
        tiles.positionViewAtBeginning()
    }
    function resetSelection(){brush=-2;select(-1,0,0)}
    onCanStackChanged:if(!canStack && surface===2)select(column,row,0)
    width:attached?parent.width:!selected?Math.min(570,studio.width-12):dismantle?Math.min(330,studio.width-12):side?250:studio.width-12
    height: attached?parent.height:!selected?58:dismantle?96:side?studio.availableHeight-12:Math.min(studio.availableHeight*(kind>=0?.40:.36),kind<0?222:284)
    readonly property bool compact:!side
    readonly property bool tight:compact && height<266 && swatches.visible
    anchors.right:parent.right;anchors.rightMargin:attached?0:!selected?(studio.width-width)/2:6
    anchors.bottom:parent.bottom;anchors.bottomMargin:attached?0:6+studio.toolbarInset
    radius:attached?0:!selected?height/2:Math.min(14,Theme.panelRadius);color:Theme.surface;clip:true
    component Chip: StudioButton {
        quiet:!picked
        implicitWidth:36;implicitHeight:34
        font.pixelSize:13
    }
    Row {
        id:history
        anchors.right:done.left;anchors.verticalCenter:done.verticalCenter;spacing:2;z:2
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
    readonly property real reserved:38+(history.visible?history.width:0)
    Chip {
        id:done
        objectName:"studioDone";glyph:"close";width:32;height:32;z:2
        anchors.right:parent.right;anchors.top:parent.top;anchors.margins:dock.compact?7:10
        Accessible.name:qsTranslate("Channels","Close");onClicked:dock.studio.tool=""
    }
    ColumnLayout {
        anchors.fill:parent;anchors.margins:dock.compact?6:10;spacing:dock.compact?4:6
        RowLayout {
            visible:dock.selected && !dock.tight
            Layout.fillWidth:true;spacing:5
            Text {
                objectName:"studioBuildTarget"
                Layout.fillWidth:true;elide:Text.ElideRight
                text:(dock.locked?"🔒  ":dock.kind>=0?(Art.icons[dock.kind]||"")+"  ":"")+
                    (dock.marking?qsTr("Select a spot")+"  ↘":dock.corner.length?
                     (dock.rect[2]-dock.rect[0]+1)+" × "+(dock.rect[3]-dock.rect[1]+1)+"   ·   "+dock.count+" / "+dock.studio.catalog.maxGroup:
                     [qsTr("Floor"),qsTr("Wall"),qsTr("On top"),qsTr("Rug")][dock.surface]+
                     "   ·   "+(dock.column+1)+" · "+(dock.row+1))
                color:Theme.text;font.pixelSize:14;font.bold:true
            }
            Item { Layout.preferredWidth:dock.reserved;Layout.preferredHeight:dock.compact?25:28 }
        }
        RowLayout {
            Layout.fillWidth:true;spacing:3
            visible:dock.selected
            Layout.rightMargin:dock.tight?dock.reserved:0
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
                objectName:"studioArea";glyph:"selectArea";visible:dock.selected && !dock.dismantle
                picked:dock.marking||!!dock.corner.length
                Accessible.name:qsTr("Select area")
                onClicked:{const start=!picked;dock.resetBatch();dock.marking=start}
            }
        }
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
                    implicitWidth:43
                    onClicked:{const use=!picked;dock.resetBatch();if(use)dock.group=index}
                }
            }
            Item {Layout.fillWidth:true}
        }
        RowLayout {
            visible:!!dock.edgeTarget
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.rightMargin:dock.reserved;spacing:2
            Chip {
                text:"‹"; font.pixelSize:22;implicitWidth:32;Accessible.name:qsTranslate("Studio","Back")
                onClicked:dock.select(-1,0,0)
            }
            ListView {
                Layout.fillWidth:true;Layout.fillHeight:true;orientation:ListView.Horizontal;clip:true
                model:visible?Art.walls.length:0
                delegate:Chip {
                    required property int index
                    objectName:"studioWallStyle_"+index
                    width:51;height:42
                    picked:index===(dock.studio.room.style?.[1]||0)
                    Accessible.name:qsTr("Wall")+" "+Art.walls[index]
                    onClicked:dock.finishWall(index)
                    Canvas {
                        anchors.centerIn:parent;width:42;height:28
                        onPaint:{
                            const c=getContext("2d");c.reset();c.scale(width/120,height/72)
                            Art.floor(c,{w:2,h:1,theme:dock.studio.room.theme,style:[0,parent.index,0]},0)
                        }
                    }
                }
            }
        }
        ListView {
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.rightMargin:dock.reserved
            visible:!dock.selected && !dock.edgeTarget
            spacing:4;clip:true
            orientation:ListView.Horizontal
            model:!visible ? [] : dock.dismantle?[-2]:[-2,8,2,0,1,3,4,5,6,-1]
            delegate: Chip {
                required property int modelData
                objectName:"studioBrush_"+modelData
                width:42;height:42
                glyph:modelData===-2?(dock.dismantle?"erase":"furnish"):modelData===-1?"erase":""
                Accessible.name:modelData===-2?qsTr("Select a spot"):modelData===-1?qsTranslate("Channels","Remove"):qsTr("Floor")+" "+(modelData===8?"🪨":Art.floors[modelData])
                picked:dock.brush===modelData
                onClicked:dock.brush=picked?-2:modelData
                Canvas {
                    anchors.centerIn:parent;width:32;height:28;visible:parent.modelData>=0
                    onPaint:{
                        const c=getContext("2d");c.reset();c.scale(32/60,28/48)
                        Art.floorMaterial(c,{w:1,h:1,theme:dock.studio.room.theme,style:[parent.modelData]},60,48,
                            dock.studio.season,[],"",()=>.5)
                    }
                }
            }
        }
        Flow {
            visible:dock.sections.length>0
            Layout.fillWidth:true
            Repeater {
                model:[["","▦"]].concat(dock.sections)
                StudioButton {
                    required property var modelData
                    objectName:"studioCategory_"+modelData[0]
                    width:Math.max(30,Math.min(45,Math.floor(parent.width/(dock.sections.length+1))))
                    height:35;font.pixelSize:18;quiet:true
                    picked:modelData[0]===dock.category
                    contentItem:Text {
                        text:parent.modelData[1];font.pixelSize:18;color:Theme.text
                        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                    }
                    Accessible.name:modelData[0]?modelData[1]:qsTranslate("Studio","Objects")
                    onClicked:{dock.category=picked?"":modelData[0];tiles.positionViewAtBeginning()}
                }
            }
        }
        GridView {
            id:tiles;objectName:"studioFurniture";visible:dock.selected && !dock.dismantle
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:42;clip:true
            interactive:contentHeight>height
            boundsBehavior:Flickable.StopAtBounds
            enabled:dock.selected && !dock.blocked
            opacity:enabled?1:.55
            cellWidth:Math.floor(width/Math.max(3,Math.floor(width/54)))
            cellHeight:Math.max(42,Math.min(60,height/Math.max(1,Math.floor(height/46))))
            model:dock.catalogue
            ScrollBar.vertical:ScrollBar {width:5}
            delegate: Chip {
                id:option
                required property int modelData
                objectName:"studioPick_"+modelData
                width:tiles.cellWidth-4;height:tiles.cellHeight-4
                picked:dock.kind===modelData
                Accessible.name:modelData===36?qsTranslate("ArcadeInfo","Arcade"):Art.icons[modelData]
                onClicked:{
                    dock.group=-1;dock.kind=modelData;dock.turn=0
                    if(dock.connection && !dock.marking && !dock.corner.length)dock.editDevice()
                    else dock.apply()
                }
                contentItem:Canvas {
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
            id:swatches
            Layout.fillWidth:true;columns:dock.side?7:14
            enabled:dock.selected && !dock.locked
            columnSpacing:2;rowSpacing:2
            visible:!dock.dismantle && dock.kind>=0 && !dock.marking && dock.group<0
            Repeater {
                model:swatches.visible?Art.paints:[]
                Chip {
                    id:tint
                    required property int index
                    required property string modelData
                    objectName:"studioPaint_"+index
                    Layout.fillWidth:true;Layout.preferredWidth:1;implicitHeight:dock.side?29:27
                    Accessible.name:modelData
                    background:Rectangle {
                        anchors.centerIn:parent;width:Math.min(tint.width-2,24);height:width;radius:width/2;color:tint.modelData
                        border.color:"white";border.width:tint.hovered||tint.visualFocus?2:0
                        Glyph {
                            visible:dock.paint===tint.index;symbol:"check"
                            anchors.centerIn:parent;color:tint.index>=8 && tint.index<11?"white":"#241e36"
                        }
                    }
                    onClicked:{dock.paint=index;dock.apply()}
                }
            }
        }
        RowLayout {
            visible:dock.selected
            spacing:6
            Chip {
                Layout.fillWidth:dock.dismantle
                objectName:"studioErase";glyph:"erase";enabled:!!dock.current && !dock.locked
                Accessible.name:qsTranslate("Channels","Remove")
                onClicked:{
                    dock.studio.action("erase",{x:dock.column,y:dock.row,layer:dock.surface})
                    dock.kind=-1
                }
            }
            Chip {
                visible:!dock.dismantle;text:"↻";font.pixelSize:19;enabled:!dock.locked && dock.kind>=0 && !Art.glass(dock.kind)
                Accessible.name:qsTranslate("GameHelp","Rotate")
                onClicked:{dock.turn=(dock.turn+1)%4;dock.apply()}
            }
            Chip {
                objectName:"studioBuildDoor";visible:dock.canBuildDoor;implicitWidth:42
                Accessible.name:qsTranslate("Studio","Rooms")
                primary:true
                contentItem:Item {
                    Glyph {symbol:"doors";color:Theme.accentText;width:20;height:20;x:1;anchors.verticalCenter:parent.verticalCenter}
                    Text {anchors.right:parent.right;anchors.top:parent.top;text:"+";font.pixelSize:13;font.bold:true;color:Theme.accentText}
                }
                onClicked:dock.studio.addDoor(dock.edge,dock.edge%2?dock.row:dock.column)
            }
            Chip {
                objectName:"studioFinish";visible:!dock.dismantle;enabled:!dock.locked && dock.kind>=0 && !Art.glass(dock.kind)
                text:dock.studio.finishIcons[dock.finish];font.pixelSize:19
                Accessible.name:dock.studio.finishNames[dock.finish]
                picked:dock.finish!==0;onClicked:{dock.finish=(dock.finish+1)%4;dock.apply()}
            }
            Chip {
                Layout.fillWidth:true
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
