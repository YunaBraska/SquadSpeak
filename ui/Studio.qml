pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "StudioArt.js" as Art
import "ArcadeScenery.js" as Scenery

Rectangle {
    id: root
    objectName: "studio"
    required property var network
    required property var voice
    required property var soundOutput
    required property bool cuesEnabled
    required property var office
    required property var members
    required property var memberLevel
    required property bool showAddresses
    required property bool animatedAvatars
    required property double portraitTime
    property var share
    signal channelRequested(var request)
    signal invitationRequested(var plan)
    required property var channels
    required property var accessLabel
    required property bool canOpenArcade
    signal arcadeRequested(string game)
    signal radioRequested()
    signal screenRequested()
    signal viewerRequested()
    signal memberRequested(var member,bool contextual)
    signal messageRequested(double sequence)
    required property bool historyVisible
    property bool musicPlaying:false
    property bool canShare:false
    readonly property alias speakerSlot:voiceStrip
    property real toolbarInset:0
    readonly property bool sharingHere:!!share && share.active && share.hostId===office.host
    readonly property string own: network.remoteMode ? (network.remoteView.ownId || "") : network.ownId
    readonly property string profileName: network.remoteMode ? (network.remoteView.name || "") : root.voice.userName
    readonly property string portrait: network.remoteMode ? (network.remoteView.avatarId || "") : root.voice.avatar
    readonly property var catalog:network.officeCatalog
    readonly property bool canRestyle:room.theme<Art.themes.length && (room.style?.[0]||0)<Art.floors.length &&
        (room.style?.[1]||0)<Art.walls.length
    readonly property var people: office.people || ({})
    readonly property var me: people[own] || ({room:0,x:7,y:5})
    readonly property int at: me.room
    // Only an accepted room edit or a new connection replaces the floor plan.
    readonly property string layoutKey: (office.host||"")+"/"+office.layoutRevision
    property var rooms: []
    onLayoutKeyChanged: {
        if(tool==="shift")tool=""
        if(walkingTo?.itemKey && !office.rooms?.[at]?.items?.some(v=>JSON.stringify(v)===walkingTo.itemKey))
            walkingTo=null
        rooms=office.rooms || []
    }
    readonly property var room: rooms[at]?.items ? rooms[at] : ({name:"",items:[],theme:0,w:15,h:11,parent:-1})
    readonly property string title: room.name || qsTranslate("ArcadePane","Lobby")
    // A channel roster only contains its own participants.
    readonly property string occupants: Object.keys(people).join(",")
    readonly property var occupantIds: occupants?occupants.split(","):[]
    readonly property bool crowded: occupantIds.length>24
    // Keep wide, clickable nameplates clear of controls one row behind the player.
    function sharedDevice(spec,role) {
        return spec[2]===51 || role==="arcade" || role==="display" || role==="radio" || role==="connection"
    }
    readonly property var consoles: room.items.filter(v=>!v[5] && sharedDevice(v,itemAction(v)))
    readonly property var labelsAbove: {
        // Pack measured labels at their destination. Movement between tiles
        // changes neither the chosen lane nor the local player's priority.
        const spans=[], lanes={}, result={}, roster=people
        let local
        for(let i=0;i<actors.count;++i) {
            const actor=actors.itemAt(i)
            // The camera culls actors during travel. Use intent, not viewport
            // visibility, so panning never repacks the row of nameplates.
            if(!actor || !actor.tag.wanted)continue
            const p=roster[actor.unitId]
            if(!p)continue
            const left=p.x*60+actor.tag.x
            const span={id:actor.unitId,y:p.y,left,right:left+actor.tag.width}
            if(span.id===own)local=span
            spans.push(span)
        }
        spans.sort((a,b)=>a.left-b.left)
        for(const span of spans) {
            const row=lanes[span.y] || (lanes[span.y]=[])
            let lane=local && span!==local && local.y===span.y &&
                     span.left<local.right+6 && local.left<span.right+6 ? 1 : 0
            while(span.left<row[lane]+6)++lane
            result[span.id]=lane
            row[lane]=span.right
        }
        return result
    }
    readonly property var memberById: {
        const index={}
        for(const m of members)index[m.id]=m
        // The local badge follows the same effective switches as the footer.
        // Chat-only roster entries describe a closed stream, not the switches.
        if(index[own] || office.host===own) {
            const local=network.remoteMode ? network.remoteView : voice
            index[own]=Object.assign({id:own,name:profileName,avatarId:portrait},index[own],
                                     {muted:local.muted,deafened:local.deafened})
        }
        return index
    }
    readonly property bool canDismantle:!!me.edit
    readonly property bool canEdit:canDismantle && rooms.length<=office.roomLimit
    readonly property bool canAddRoom:canEdit && !!office.manager && rooms.length<office.roomLimit
    readonly property bool canRemoveRoom:!network.remoteMode && !!office.owner && at>0
    readonly property bool canLink:canEdit && !!office.manager && rooms.length>1
    readonly property bool linksAllowed:!!office.manager && (canLink || doors.length>0 || !!office.extended)
    readonly property bool tvActive: !!share && (!!network.screenView.available || (share.active && share.hostId===office.host))
    SceneMotion {
        reduceAmbience:Theme.reducedMotion
        id:motion
        visible:!planLoader.active
        followPointer:!root.inspector && !root.tool && !root.historyVisible && !root.doorWalk && !root.overview
        petsWalking:animals.inMotion
    }
    readonly property double skyTime:Math.floor(portraitTime/125)*125
    readonly property double ambientTick:motion.activeScene?skyTime:-1
    property double stamp: network.officeNow()
    // Solo speech never reaches the host. Keep its idle badge suppressed
    // through pauses using the existing room clock, without a presence ping.
    property double localAwakeUntil: 0
    readonly property int minutes: Math.floor(stamp/60000)%1440
    readonly property string clockText: String(Math.floor(minutes/60)).padStart(2,"0")+":"+String(minutes%60).padStart(2,"0")
    readonly property var sky: office.sky || []
    readonly property var climate:sky.length?sky:Art.localSky(stamp,office.host,!!office.south)
    readonly property var dates:Scenery.calendar(stamp,!!climate[3])
    readonly property int season:dates.season
    property int weather:climate[2]
    // Share the portrait clock. Even a very small difference in opacity changes
    // every shadow, so never schedule a display-rate animation for cloud cover.
    property int skyCondition:0
    property real rainOpacity:1
    property real transmission:1
    property var weatherFade:null
    readonly property real skyTransmission:[1,.45,.16,.28,.1][weather]
    function settleWeather() {
        weatherFade=null
        skyCondition=weather
        rainOpacity=1
        transmission=skyTransmission
    }
    // When hidden, settleWeather reads the new light level synchronously.
    onSkyTransmissionChanged: {
        if(!entered || !active)settleWeather()
        else weatherFade={start:skyTime,opacity:rainOpacity,light:transmission}
    }
    onSkyTimeChanged:if(weatherFade) {
        const elapsed=skyTime-weatherFade.start
        if(elapsed<0 || elapsed>=4950)settleWeather()
        else if(elapsed<750)rainOpacity=weatherFade.opacity*(1-elapsed/750)
        else {
            skyCondition=weather
            rainOpacity=Math.min(1,(elapsed-750)/1450)
            const f=.5-.5*Math.cos(Math.PI*(elapsed-750)/4200)
            transmission=weatherFade.light+(skyTransmission-weatherFade.light)*f
        }
    }
    // A movement update can replace the office snapshot without changing the sky.
    readonly property int sunrise:climate[0]
    readonly property int sunset:climate[1]
    readonly property var solar:Scenery.solar(minutes,sunrise,sunset)
    property real daylight:solar.light
    Behavior on daylight {
        id: lightChange
        enabled:root.entered && root.active && Math.abs(root.daylight-lightChange.targetValue)>.02
        NumberAnimation {duration:5800; easing.type:Easing.InOutSine}
    }
    readonly property bool dark:daylight<.5
    property real sunX:-solar.x
    // The usual minute step moves the tip of a shadow by less than a pixel.
    // Keep the longer blend for a new host, a clock correction or a resumed app.
    Behavior on sunX {
        id: shadowChange
        enabled:root.entered && root.active && Math.abs(root.sunX-shadowChange.targetValue)>.01
        NumberAnimation {duration:4500; easing.type:Easing.InOutSine}
    }
    readonly property real sunPower:daylight*transmission
    readonly property bool active: motion.exposed
    readonly property real drift: motion.drift.x*.7
    // Include the next cell, so a moving pet enters the clip at its current host time.
    function nearViewport(x,y,w,h) {
        return scene.x+(x+w)*scene.scale>0 && scene.x+x*scene.scale<frameWidth &&
               scene.y+(y+h)*scene.scale>0 && scene.y+y*scene.scale<frameHeight
    }
    function actorFor(id) {
        for(let i=0;i<actors.count;++i) {
            const actor=actors.itemAt(i)
            if(actor?.unitId===id)return actor
        }
        return null
    }
    readonly property var localTag:actorFor(own)?.tag
    function showsSpeaker(id) {
        if(!scene.visible || scene.scale<.62 || zoom<.62)return false
        const person=actorFor(id)
        if(!person?.tag.visible || !person.tag.enabled)return false
        const tag=person.tag
        const left=scene.x+(person.x+tag.x)*scene.scale
        const top=scene.y+(person.y+tag.y)*scene.scale
        return left>=0 && left+tag.width*scene.scale<=frameWidth &&
            top>=0 && top+tag.height*scene.scale<tools.y
    }
    function visibleMedia(v) {
        const x=scene.x+(v[0]+.5)*60*scene.scale
        const y=scene.y+((v[5]===1?68:96+v[1]*48)-(v[5]===2?30:0))*scene.scale
        return x+70*scene.scale>0 && x-70*scene.scale<width && y>0 && y-90*scene.scale<frameHeight
    }
    readonly property bool online:active && !build
    readonly property bool idleTV:online && !tvActive && room.items.some(v=>Art.tv(v[2]) && visibleMedia(v))
    readonly property string frameIds:online?room.items.filter(v=>v[2]===12 && (visibleMedia(v) || v===picture))
        .map(v=>v[7]||0).join(","):""
    readonly property string demand:idleTV+"|"+frameIds
    onDemandChanged:network.officeTelevision(idleTV,frameIds?frameIds.split(",").map(Number):[])
    Component.onDestruction:{network.officeTelevision(false,[]);root.soundOutput.stopOfficeCue()}
    onActiveChanged: {
        if(active) {
            stamp=network.officeNow()
            speechExpiry.refresh()
        } else {
            speechExpiry.stop()
            if(weatherFade)settleWeather()
            walkingTo=null
            if (settleView.running) settleView.complete()
            arrivalMark.stop()
            previewLines={}
            crossing.clear()
            if(soundOutput)soundOutput.stopOfficeCue()
        }
    }
    onCuesEnabledChanged:if(!cuesEnabled && soundOutput)soundOutput.stopOfficeCue()
    Timer {
        running:root.active;interval:Math.max(100,60020-root.stamp%60000);repeat:true
        onTriggered:root.stamp=root.network.officeNow()
    }
    readonly property real frameWidth:width-(build && editor.side && !editor.attached?editor.width+12:0)
    readonly property real availableHeight:Math.max(0,height-toolbarInset)
    readonly property real frameHeight:Math.max(0,availableHeight-(shifting && !tools.inEditor?tools.height+10:build && !editor.side?editor.height+12:0))
    readonly property var extent:Art.bounds(room,editingRoom && (!overview || !shifting)?[]:doors)
    readonly property real fit:Math.min((frameWidth-18)/extent.w,(frameHeight-(editingRoom?58:110))/extent.h)
    property bool overview:false
    // Express user zoom in scene units. Opening a drawer must not fit the world again.
    property real chosenZoom:0
    // Store the builder offset in room coordinates so rotation keeps the same landmark.
    property real scrollX:0
    property real scrollY:0
    readonly property real baseZoom:Math.max(Window.width<580?.82:.70,Math.min(1.34,Window.width/885,(height-32)/630))
    // The closed tool row stays above the drawer. Keep headwear, the name
    // and both feet in the remaining strip without losing the user's zoom.
    readonly property real walkHeight:Math.max(1,frameHeight-buttons.height-16)
    property bool dressing:false
    readonly property bool freeCamera:editingRoom || overview
    readonly property real zoom:Math.max(.005,overview && !singleTile ? fit : Math.min(chosenZoom || (singleTile?Math.max(1,baseZoom):baseZoom),
        freeCamera ? 2.75 : (walkHeight-6)/124))
    function panBy(dx,dy) {
        scrollX=Math.max(-scene.maxX,Math.min(scene.maxX,scene.panX+dx))/zoom
        scrollY=Math.max(-scene.maxY,Math.min(scene.maxY,scene.panY+dy))/zoom
    }
    function changeZoom(factor,point=null,dx=0,dy=0) {
        if (!isFinite(factor) || factor<=0 || fit<=0) return
        if (settleView.running) settleView.complete()
        const anchor=build && point ? scene.mapFromItem(root,point) : null
        const next=Math.min(2.75,Math.max(Math.min(fit,baseZoom),zoom*factor))
        overview=!singleTile && next<=fit+.001 && factor<1
        chosenZoom=next
        if(overview) {
            scrollX=0;scrollY=0
        } else if(anchor) {
            const moved=scene.mapToItem(root,anchor)
            panBy(point.x+dx-moved.x,point.y+dy-moved.y)
        } else if(build && editor.selected) {
            scrollX=scene.width/2-60*editor.column-30
            scrollY=scene.height/2-(editor.surface===1?36:96+48*editor.row)
        }
    }
    function resetCamera() {
        // A new view replaces the remaining camera travel, not the actor's last step.
        if (settleView.running) settleView.complete()
        chosenZoom=0;scrollX=0;scrollY=0
    }
    onEditingRoomChanged: {
        if(editingRoom && singleTile)focusFirstTile()
        else if(editingRoom && !overview && scene) {
            scrollX=room.w*30-scene.focusX
            scrollY=scene.height/2-scene.focusY+(scene.footLine-frameHeight/2-22)/zoom
        }
    }
    readonly property var joins:Art.joins(contents)
    readonly property var contents:build?editor.preview:room.items
    function itemAction(spec) {
        const kind=spec[2]
        if(catalog.seats.includes(kind))return "seat"
        if(Art.tv(kind) || [33,64,65,66].includes(kind))return "display"
        if([36,55,63].includes(kind))return "arcade"
        if([99,100,101].includes(kind))return "pet"
        if(kind===105 || kind===106)return "connection"
        if(kind===12)return "picture"
        if(kind===46)return "radio"
        if(kind===45)return "motion"
        return [0,9,51,97,Art.fixtures.wardrobe].includes(kind)?"use":""
    }
    function canUseItem(spec,role=itemAction(spec)) {
        if(editingRoom || !role)return false
        if(role==="display")return tvActive || canShare
        if(role==="arcade")return canOpenArcade
        if(role==="pet")return animals.canLure
        if(role==="connection")return !network.remoteMode || (spec[2]===106 && spec.length===8)
        if(role==="picture")return canEdit
        if(role==="radio")return radio.enabled
        return true
    }
    // Keep a hint legible in a phone overview without covering the adjacent tile.
    readonly property real deviceHintScale:Math.min(2,Math.max(1,.92/scene.scale))
    // Group adjacent devices only when they perform the same action. A row
    // of cabinets needs one hint, but a whiteboard beside it needs its own.
    readonly property var idleDeviceBadges: {
        if(!active || editingRoom)return {}
        const selected=interaction?.target?.fixtureIndex
        const cells=new Map(), hints={}
        // Pad the grid so that adjacent rows never wrap at the room edge.
        const stride=room.w+2
        for(let i=0;i<contents.length;++i) {
            const spec=contents[i], role=itemAction(spec)
            if(role==="seat" || role==="connection" || !canUseItem(spec,role))continue
            const cell=spec[1]*stride+spec[0], layer=spec[5]||0, prior=cells.get(cell)
            if(prior && (prior.index===selected || (i!==selected && prior.layer>=layer)))continue
            const distance=i===selected ? -1 : (spec[0]-me.x)**2+(spec[1]-me.y)**2
            cells.set(cell,{index:i,layer,distance,action:role==="use" ? spec[2] : role})
        }
        for(const [cell,first] of cells) {
            if(first.grouped)continue
            first.grouped=true
            let nearest=first
            const pending=[cell]
            while(pending.length) {
                const current=pending.pop()
                for(let y=-1;y<=1;++y)for(let x=-1;x<=1;++x) {
                    const pos=current+y*stride+x, next=cells.get(pos)
                    if(!next || next.grouped || next.action!==first.action)continue
                    next.grouped=true
                    pending.push(pos)
                    if(next.distance<nearest.distance || (next.distance===nearest.distance &&
                       (next.layer>nearest.layer || (next.layer===nearest.layer && next.index<nearest.index))))
                        nearest=next
                }
            }
            hints[nearest.index]=true
        }
        return hints
    }
    // A movement update replaces the office snapshot. Keep the existing scenery
    // and precipitation delegates when no window has changed.
    readonly property string windowLayout:JSON.stringify(Art.facade(room,contents,doors.filter(d=>d.side===0)))
    readonly property var facade:JSON.parse(windowLayout)
    readonly property string connections:JSON.stringify(Art.connected(design,at,qsTranslate("ArcadePane","Lobby")))
    readonly property var doors:JSON.parse(connections)
    readonly property var finishNames:[qsTr("Matte"),qsTr("Smooth"),qsTr("Rough"),qsTr("Glossy")]
    property var doorPlan:null
    property var adjustment:null
    property bool movingRoom:false
    readonly property bool shifting:tool==="shift" && !!adjustment
    readonly property var design:shifting?Art.shifted(rooms,at,adjustment):rooms
    function startShift(d) {
        const lateral=d.side%2
        adjustment={to:d.to,id:d.id,target:d.portal?d.to:rooms[d.to].id,portal:!!d.portal,name:d.name,entry:d.entry||0,
                    side:d.side,door:lateral?d.y:d.x,back:d.portal || !d.dest?0:lateral?d.dest.y:d.dest.x,
                    near:Art.openings(rooms,at,d.id),far:d.portal || d.locked?[]:Art.openings(rooms,d.to,d.id)}
        movingRoom=false;tool="shift"
    }
    function proposal(side,door,back) {
        const d=adjustment
        if(!d || !d.near[side].includes(door))return null
        if(!d.portal && d.far.length && !d.far[(side+2)%4].includes(back))return null
        return Object.assign({},d,{side,door,back})
    }
    function nudge(step) {
        if(!shifting)return null
        const d=adjustment
        // Moving both ends slides the opening. Moving only the far end slides the room.
        return proposal(d.side,d.door+(movingRoom?0:step),d.back+(d.portal?0:movingRoom?-step:step))
    }
    function onWall(side,offset) {
        if(!shifting)return null
        const d=adjustment
        const door=offset??d.near[side][0]
        const back=d.portal?0:side===d.side?d.back+door-d.door:d.far[(side+2)%4][0]
        return proposal(side,door,back)
    }
    function saveShift() {
        const d=adjustment
        if(!d || !proposal(d.side,d.door,d.back))return
        action("shift",{to:d.target,doorId:d.id,side:d.side,door:d.door,back:d.back,entry:d.entry})
        tool=""
    }
    property int jumpTarget:-1
    component Transit: Item {
        id:ring
        property real progress:0
        property bool entering:true
        opacity:Theme.reducedMotion ? 1-progress : Math.min(1,(1-progress)*4)
        onProgressChanged:if(!Theme.reducedMotion)field.requestPaint()
        SceneCanvas {
            id:field
            x:-70;y:-116;width:140;height:146
            onPaint:{
                const c=getContext("2d");c.reset();c.translate(70,116)
                const t=ring.entering?ring.progress:1-ring.progress
                c.save();c.scale(1,.36)
                for(let i=0;i<3;i++) {
                    const radius=36+i*9
                    c.lineWidth=i===0?6:3;c.strokeStyle=["#996e47ed","#9fffff","#985bff"][i]
                    const a=Theme.reducedMotion?0:t*5*(i%2?-1:1)
                    for(let n=0;n<3;n++) {
                        c.beginPath();c.arc(0,0,radius,a+n*2.094,a+n*2.094+(i?1.82:2.1));c.stroke()
                    }
                }
                c.restore()
                if(Theme.reducedMotion)return
                const y=-94*t, w=35+19*Math.sin(Math.PI*t)
                const beam=c.createLinearGradient(-w,0,w,0)
                beam.addColorStop(0,"#007765ff");beam.addColorStop(.24,"#b367ffdc")
                beam.addColorStop(.5,"#f0ffffff");beam.addColorStop(.76,"#b367ffdc");beam.addColorStop(1,"#007765ff")
                c.fillStyle=beam
                for(const h of [25,10,3]) {
                    c.globalAlpha=h===3?1:h===10?.4:.16
                    c.fillRect(-w,y-h/2,2*w,h)
                }
                for(let row=0;row<14;row++)for(let col=-5;col<=5;col++) {
                    const dy=-7*row, k=(row*17+col*13+83)%19
                    const light=1-Math.abs(dy-y)/32
                    if(light<=0 || k<5)continue
                    c.globalAlpha=light;c.fillStyle=k%3?"#86ffe3":"#b9a2ff"
                    c.fillRect(col*7-2,dy-3,k%2?5:3,k%2?5:3)
                }
            }
        }
    }
    Component {
        id:peerTransit
        Transit {
            id:burst
            objectName:"studioPeerTransit";z:3500
            NumberAnimation on progress {
                from:0;to:1;duration:Theme.reducedMotion?320:740
                onFinished:burst.destroy()
            }
        }
    }
    Component {
        id:departure
        OfficeFigure {
            id:leaving
            required property point origin
            required property point exitPoint
            required property string host
            objectName:"studioDeparture_"+personId
            visible:root.active && root.office.host===host && !root.people[personId]
            transformOrigin:Item.Bottom
            x:step.cx-37;y:step.cy-86;z:step.cy+3
            phase:step.walked%strideLength*2*Math.PI/strideLength
            heading:Math.round(Math.atan2(exitPoint.y-origin.y,exitPoint.x-origin.x)*4/Math.PI)
            SceneMotion.Travel {
                id:step
                clock:motion;speed:scene.walkingSpeed;smooth:true
                destination:leaving.exitPoint
                onMovingChanged:if(!moving)leaving.destroy()
            }
            function leave() {
                step.enterFrom(origin)
                if(!step.moving)destroy()
            }
        }
    }
    property real arrival:1
    NumberAnimation {id:arrivalFlash;target:root;property:"arrival";from:0;to:1;duration:Theme.reducedMotion?350:900}
    property var selectedPicture:null
    readonly property var picture:selectedPicture?room.items.find(v=>v[2]===12 && v[0]===selectedPicture[0] &&
        v[1]===selectedPicture[1] && (v[5]||0)===(selectedPicture[5]||0)):null
    onPictureChanged:if(!picture && tool==="picture")tool=""
    function choosePicture(step) {
        if(!picture || !canEdit)return
        const count=office.pictureCount, item=picture.slice(0,5)
        const offset=step || 1+Math.floor(Math.random()*(count-1))
        item.push(picture[5]||0,picture[6]||0,((picture[7]||0)+offset+count)%count)
        action("place",{item})
    }
    property string tool: ""
    signal wardrobeRequested()
    // The wardrobe belongs to the room. Its only visual parent is the shared details panel.
    readonly property Component wardrobe: Component {
        ScrollView {
            id: closet
            Binding {target:root;property:"dressing";value:closet.visible}
            clip: true
            contentWidth: availableWidth
            contentHeight: fields.height
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            property int expanded: -1
            readonly property var labels: [qsTr("Skin tone"),qsTr("Clothing"),qsTr("Secondary colour"),
                                           qsTr("Primary colour"),qsTr("Accessories")]
            function reveal(row) {
                if (!visible || !row || row.slot!==expanded) return
                const top=row.y, bottom=top+row.height
                contentItem.contentY=Math.max(0, Math.min(top,Math.max(contentItem.contentY,bottom-availableHeight)))
            }
            component Coat: SceneCanvas {
                required property int cut
                readonly property var look:[0,cut,root.outfit[2],root.outfit[3]]
                onLookChanged: requestPaint()
                onPaint: {
                    const c=getContext("2d"), zoom=Math.min(width,height)/47
                    c.reset();c.translate(width/2,height/2);c.scale(zoom,zoom);c.translate(0,27)
                    Art.officeBody(c,look,false,-1,2,0,true)
                    Art.officeCollar(c,look,false)
                }
            }
            Column {
                id: fields
                // Reveal the expanded picker only after the Flow has its final height.
                onPositioningComplete: if (closet.expanded>=0) closet.reveal(pickers.itemAt(pickers.model.indexOf(closet.expanded)))
                width: closet.availableWidth
                spacing: 4
                RowLayout {
                    width:parent.width
                    height:Math.max(46,aliasField.implicitHeight)
                    Label {text:qsTranslate("Channels","Your name");color:Theme.muted; Layout.maximumWidth:fields.width*.38;wrapMode:Text.Wrap}
                    EntryField {
                        id:aliasField
                        objectName:"studioProfileName"
                        Layout.fillWidth:true;Layout.minimumWidth:0
                        leftPadding:8;rightPadding:8
                        maximumLength:128; Accessible.name:qsTranslate("Channels","Your name")
                        text:root.profileName
                        onEditingFinished:{
                            if(text!==root.profileName) {
                                if(root.network.remoteMode)root.network.remoteAction("profile",{name:text})
                                else root.voice.setUserName(text)
                            }
                            text=Qt.binding(()=>root.profileName)
                        }
                    }
                }
                Column {
                    objectName:"studioAvatarRow"
                    width:parent.width;spacing:4
                    Label {text:qsTr("Avatar");color:Theme.muted}
                    ListView {
                        id:heads
                        width:parent.width;height:88
                        clip:true;orientation:ListView.Horizontal;spacing:6
                        model:(root.network.remoteMode?root.network.remoteView.supporter:root.voice.supporterEnabled)?root.voice.avatars:root.voice.avatars.slice(0,10)
                        boundsBehavior:Flickable.StopAtBounds
                        function showPortrait() {
                            if(!count || !visible || width<=0)return
                            currentIndex=Math.max(0,model.indexOf(root.portrait))
                            positionViewAtIndex(currentIndex,ListView.Center)
                        }
                        onCountChanged:if(count)Qt.callLater(showPortrait)
                        onWidthChanged:if(count)Qt.callLater(showPortrait)
                        onVisibleChanged:if(visible)Qt.callLater(showPortrait)
                        delegate:StudioButton {
                            required property string modelData
                            objectName:"studioHead_"+modelData
                            id:faceOption
                            width:78;height:78;Accessible.name:modelData;hoverEnabled:true
                            picked:root.portrait===modelData
                            onClicked:root.network.remoteMode ? root.network.remoteAction("profile",{avatar:modelData}) : root.voice.setAvatar(modelData)
                            contentItem:VoiceAvatar {
                                avatar:faceOption.modelData;identity:avatar;circular:true
                                animated:visible && root.animatedAvatars && (faceOption.hovered || faceOption.visualFocus || faceOption.down)
                                level:animated?.35:0
                                animationTime:animated ? root.portraitTime : 0
                            }
                            background:Rectangle {
                                radius:width/2;color:parent.picked?Theme.accent:"transparent"
                                border.width:parent.visualFocus?2:0;border.color:Theme.text
                            }
                        }
                        ScrollBar.horizontal:ScrollBar{}
                    }
                }
                Repeater {
                    id:pickers
                    // Fabric is slot 3, piping is slot 2 in the shared outfit.
                    model:[1,3,2,0,4]
                    Column {
                        id:row
                        required property int modelData
                        readonly property int slot:modelData
                        readonly property bool opened:closet.expanded===slot
                        readonly property int value:slot===1?Art.coatCut(root.outfit):root.outfit[slot]
                        readonly property var options:[Art.skins,Art.coats,Art.paints,Art.paints,Art.hats][slot]
                        width:fields.width
                        StudioPickerRow {
                            id:part
                            objectName:"studioLook_"+row.slot
                            width:row.width;height:Math.max(48,implicitHeight)
                            text:closet.labels[row.slot]
                            picked:row.opened
                            onClicked:closet.expanded=row.opened?-1:row.slot
                            preview:Component {
                                Item {
                                    Loader {
                                        anchors.fill:parent
                                        active:row.slot===1
                                        sourceComponent:Coat {cut:row.value}
                                    }
                                    Rectangle {
                                        anchors.centerIn:parent
                                        visible:row.slot!==1 && row.slot!==4
                                        width:48;height:24;radius:12;border.color:Theme.border
                                        color:visible?row.options[row.value]:"transparent"
                                    }
                                    Text {
                                        anchors.centerIn:parent
                                        visible:row.slot===4
                                        text:row.value?Art.hats[row.value]:"🎩";opacity:row.value?1:.55
                                        font.pixelSize:23
                                    }
                                }
                            }
                        }
                        Flow {
                            id:options
                            visible:row.opened
                            width:row.width;spacing:3
                            readonly property int columns:Math.max(1,Math.min(row.slot===1?6:9,Math.floor((width+spacing)/47)))
                            Repeater {
                                model:row.opened?row.options:[]
                                StudioButton {
                                    id:choice
                                    required property int index
                                    required property var modelData
                                    objectName:"studioPick_"+index
                                    width:Math.floor((options.width+options.spacing)/options.columns)-options.spacing
                                    height:row.slot===1?51:44
                                    picked:index===row.value
                                    Accessible.name:row.slot===4 ? (index?modelData:qsTranslate("Channels","Remove")) : part.Accessible.name+" "+(index+1)
                                    onClicked:{
                                        if(picked)return
                                        const look=root.outfit.slice(0,5)
                                        look[row.slot]=index
                                        root.action("look",{look})
                                    }
                                    contentItem:Item {
                                        Loader {
                                            active:row.slot===1;anchors.fill:parent
                                            sourceComponent:Coat {cut:choice.index}
                                        }
                                        Rectangle {
                                            visible:row.slot!==1 && row.slot!==4
                                            anchors.centerIn:parent
                                            width:32;height:32;radius:16
                                            color:visible?choice.modelData:"transparent";border.color:Theme.border
                                        }
                                        Text {
                                            visible:row.slot===4;anchors.centerIn:parent
                                            text:choice.index?choice.modelData:"∅";font.pixelSize:21;color:Theme.text
                                        }
                                        Rectangle {
                                            visible:choice.picked;anchors.right:parent.right;anchors.top:parent.top
                                            height:15;width:15;radius:8;color:Theme.accent
                                            Glyph {anchors.centerIn:parent;symbol:"check";width:13;height:13;color:Theme.accentText}
                                        }
                                    }
                                    background:Rectangle {
                                        radius:Theme.controlRadius
                                        color:choice.hovered || choice.picked?Theme.raised:"transparent"
                                        border.width:choice.picked || choice.visualFocus?2:0;border.color:Theme.accent
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Stable catalogue order for unused reactions, with three familiar starter shortcuts.
    readonly property var emojiIds:Art.moods.map((symbol,i)=>i).filter(i=>i>0 && ![5,6,7,9,10,11,12].includes(i))
    readonly property var recent:network.reactionOrder.filter(i=>emojiIds.includes(i))
    readonly property var reactions:recent.concat(emojiIds.filter(i=>!recent.includes(i)))
    readonly property var quick:recent.concat([27,23,13].filter(i=>!recent.includes(i))).slice(0,3)
    readonly property var statuses:[12,27,7,5,6,2,3,8,9,10,11]
    function react(id) {
        if(!network.reactInOffice(office.host,id)) {problem.restart();return}
        tool=""
    }
    property int petSlot: 0
    readonly property var residents:office.pets||[]
    readonly property bool canManagePets:!!me.edit && !!office.petSupport
    readonly property bool managingPets:tool==="pets" && canManagePets
    onCanManagePetsChanged:if(!canManagePets && tool==="pets")tool=""
    function cue(effect) {
        if(active && !build && !focused && root.cuesEnabled)
            soundOutput.playOfficeCue("office-"+effect,1)
    }
    Timer {
        interval:82000; repeat:true
        running:root.active && !root.build && root.room.theme===2 &&
                (root.weather===2 || root.weather===4) && !root.focused && root.cuesEnabled
        onTriggered:root.cue("rain")
    }
    readonly property bool seated:!!me.sit && !camera.moving && camera.cx===cameraTarget.x && camera.cy===cameraTarget.y
    readonly property int mood:me.mood||0
    property bool entered:false
    function arrive(jump) {
        cue(jump?"jump":"door")
        if(jump)arrivalFlash.restart()
    }
    property var doorWalk:null
    function prepareDoorWalk(request) {
        const door=doors.find(d=>d.id===request.doorId)
        if(!door || door.portal)return
        // The extra 90 scene units include the rear wall and front lip.
        // Measure the actual gap between connected tile centres for aligned rooms.
        const lateral=door.side%2===1, sign=door.side===1 || door.side===2?1:-1
        const dx=door.dest ? door.rx+(door.dest.x-door.x)*60 : 0
        const dy=door.dest ? door.ry+(door.dest.y-door.y)*48 : 0
        const aligned=door.dest && Math.abs(dx)<=60 && Math.abs(dy)<=138 &&
                      (lateral?dx===60*sign:dy===138*sign)
        doorWalk={channel:request.channel,origin:scene.mapToItem(root,camera.cx,camera.cy),
                  dx:aligned?dx:lateral?60*sign:0,dy:aligned?dy:lateral?0:138*sign}
    }
    function finishDoorWalk() {
        if(!doorWalk || doorWalk.channel!==office.host)return
        // Preserve the last screen position across the new room's local origin.
        // The normal walking animation then covers the full connecting passage.
        scene.centerOnArrival()
        const atDoor=scene.mapToItem(root,camera.cx,camera.cy)
        scene.slideX=doorWalk.origin.x-atDoor.x
        scene.slideY=doorWalk.origin.y-atDoor.y
        const onward=crossing.onward
        if(crossing.frame)uncover.restart()
        else cue("door")
        doorWalk=null
        // Resume only after our feet have crossed the actual entry tile. A new
        // tap or a different room cancels this like any other pending walk.
        if(onward && Art.inside(room,onward.x,onward.y)) {
            walkingTo={x:me.x,y:me.y,onward}
            Qt.callLater(crossThreshold)
        }
        // Clearing the passage starts the final step in destination coordinates.
        // The room-change callback may already have run on the previous frame.
        scene.centerOnArrival()
        settleView.restart()
    }
    // Both rooms have their own origin. Rebase before the first destination
    // frame, then walk the final step in that room's local coordinates.
    readonly property point cameraTarget: {
        const x=(me.x+.5)*60, y=72+(me.y+.5)*48
        if(doorWalk?.channel!==office.host || !doorWalk)return Qt.point(x,y)
        return Qt.point(x-doorWalk.dx,y-doorWalk.dy)
    }

    Timer {id:arrivalMark;interval:730}
    onCameraTargetChanged:if(entered && active && !motion.travelActive && !build && !doorWalk)arrivalMark.restart()
    Component.onCompleted:{settleWeather();entered=true}
    onSeatedChanged:if(entered && seated)cue("cloth")
    onMoodChanged:if(entered && mood===2)cue("coffee");else if(entered && (mood===25 || mood===28))cue("clap")
    property int roomTheme: 0
    property var styleChoice:[0,0,0,0]
    // Ink changes do not invalidate the room geometry or interrupt an editor.
    readonly property var inkPoints: hasPaper ? office.rooms?.[at]?.ink || [] : []
    readonly property var papers:room.items.filter(v=>v[2]===51)
    readonly property bool hasPaper:papers.length>0
    // Live lines are disposable. A missed preview never changes the saved sheet.
    property var previewLines: ({})
    readonly property var sheet: {
        const lines=Object.values(previewLines)
        return lines.length ? inkPoints.concat.apply(inkPoints,lines) : inkPoints
    }
    function preview(handle,offset,samples) {
        const previous=previewLines[handle]
        if(!samples.length && !previous)return
        if(offset && previous?.length!==offset)return
        const lines=Object.assign({},previewLines)
        if(samples.length)lines[handle]=offset?previous.concat(samples):samples
        else delete lines[handle]
        previewLines=lines
    }
    onHasPaperChanged:if(!hasPaper){previewLines={};if(tool==="ink")tool=""}
    readonly property string boardHost:office.host || ""
    onBoardHostChanged:previewLines={}
    // Every wall in this room mirrors the same drawing. Rasterize it once,
    // only on demand. The editor always receives the full live sheet.
    Loader {
        id:wallDrawing
        x:-width-1; width:80; height:48
        active:root.active && scene.visible && root.papers.some(v=>root.visibleMedia(v))
        sourceComponent:SketchPaper {
            id:raster
            penStride:root.catalog.penStride
            points:[]
            Component.onCompleted:points=root.sheet
            Connections {
                target:root
                function onSheetChanged(){if(!refresh.running) refresh.start()}
                function onBoardHostChanged(){raster.points=[];refresh.restart()}
            }
            Timer {
                id:refresh;interval:1000
                onTriggered:raster.points=root.sheet
            }
        }
    }
    readonly property var trophy: {
        const g=network.currentGame
        if(g?.hostId!==office.host || g.phase!=="finished")return ""
        return g.players?.find(p=>p.id===g.winner)?.name||""
    }
    property bool create: true
    property var walkingTo: null
    // Furniture delegates are indexed by the current room contents. Retain the
    // highlight and action only while the original interactive fixture exists.
    readonly property Item pendingDevice: walkingTo?.host===office.host && walkingTo?.device?.enabled &&
        walkingTo.itemKey===walkingTo.device.itemKey ? walkingTo.device : null
    property var speech: ({})
    readonly property bool focused:room.items.some(v=>v[2]===98 && v[0]===me.x && v[1]===me.y)
    onFocusedChanged:if(focused){speech=({});root.soundOutput.stopOfficeCue()}
    readonly property var outfit: me.look || office.initialLook || Art.defaultLook(own)
    readonly property bool build: tool==="build"
    readonly property bool editingRoom:build || shifting || tool==="rooms" || tool==="links"
    property bool inspector:false
    property bool buildInSidebar: false
    property Item editorSlot: null
    readonly property real buildPanelHeight:build?editor.drawerHeight:0
    color:"#232139";clip:true
    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true

    function action(op,payload) {
        const request=Object.assign({op,room:at},payload)
        if(op==="jump" || op==="enter") {
            request.channel=rooms[payload.to]?.id
            channelRequested(request)
        } else if(!(build && (op==="tile" || op==="wall" || op==="place" || op==="erase")
                    ? editor.commit(request) : network.officeAction(office.host,request))) {
            if(op==="move")walkingTo=null
            if(op==="place")editor.cancelPlacement()
            problem.restart()
        }
    }
    onCanAddRoomChanged:if(!canAddRoom && tool==="rooms" && create)configure(false)
    onLinksAllowedChanged:if(!linksAllowed && !canAddRoom && tool==="links")tool=""
    function panel(name) {
        tool=tool===name?"":name
        if(tool==="rooms") configure(canAddRoom && (rooms.length===1 || !canRestyle))
        if(tool==="pets" && !office.extended)petSlot=Math.max(0,residents.findIndex(k=>k>0))
    }
    function addDoor(side,offset) {
        previousRooms=rooms.length
        configure(canAddRoom);doorName.clear();tool="links"
        doorPlan={side,offset}
    }
    function configure(add) {
        doorPlan=null
        create=add
        nameField.text=add?"":room.name
        across.value=add?12:room.w; deep.value=add?9:room.h
        roomTheme=add?(room.theme+1)%Art.themes.length:room.theme
        styleChoice=add?[0,0,0,0]:(room.style||[0,0,0,0]).slice()
    }
    function style(index,value) {
        const next=styleChoice.slice()
        if(index>=4 && next.length===4)next.push(0,0)
        next[index]=value;styleChoice=next
    }
    function freeDoor() {
        let slot=Math.floor(room.w/2)
        for(let i=0;i<room.w-2 && (doors.some(d=>d.y===0 && d.x===slot) || room.items.some(v=>v[5]===1 && v[0]===slot));++i)slot=1+slot%(room.w-2)
        return slot
    }
    function commitRoom(name=nameField.text) {
        action(create?"room":"resize",{name,w:across.value,h:deep.value,theme:roomTheme,
               door:doorPlan?.offset??freeDoor(),side:doorPlan?.side??0,style:styleChoice,singleTile:create})
    }
    function portal(id,address="") {
        action("portal",{to:id,x:doorPlan?.offset??freeDoor(),side:doorPlan?.side??0,shareAddress:!!address,address})
        tool=""
    }
    function doorState(id) {
        if(!id)return ""
        if(office.portalPending===id)return office.portalStatus || "pending"
        const saved=channels.find(ch=>ch.id===id)
        const locked=rooms.some(r=>r.id===id && r.gate)
        if((saved?.online || saved?.hosting) && !locked)return "approved"
        if(office.portalResult===id && office.portalStatus && !(locked && office.portalStatus==="approved")) {
            if(office.portalStatus==="cancelled")return ""
            return office.portalStatus==="failed"?"error":office.portalStatus
        }
        return locked && (!saved?.access || saved.access==="approved")?"password":saved?.access||""
    }
    function doorMark(id) {
        switch(doorState(id)) {
        case "approved": return "✓"
        case "pending": case "connecting": return "◷"
        case "password": return "🔒"
        case "rejected": case "denied": case "blocked": case "kicked": return "⊘"
        case "busy": case "error": case "full": return "!"
        default: return "↗"
        }
    }
    function indicator(id) {
        switch(doorMark(id)){
        case "✓":return "#55edaa"
        case "◷":case "🔒":return "#ffce50"
        case "⊘":return "#ff6578"
        case "!":return "#ca96ff"
        default:return "#ced9ee"
        }
    }
    PanelDialog {
        id: linkPrompt;
        objectName:"officeLinkConfirmation"
        parent:Overlay.overlay; anchors.centerIn:parent; modal:true
        width:Math.min(380,parent.width-24)
        property int sourceRoom:-1
        property string sourceHost:""
        property string targetId:""
        property string targetName:""
        property string address:""
        property bool showAddress:false
        property var pad:null
        function confirm(target,device=null) {
            pad=device
            sourceRoom=root.at;sourceHost=root.office.host
            targetId=target.id;targetName=target.name;address=target.address;showAddress=false
            open()
        }
        title:qsTranslate("Channels","Invitation")
        contentItem:ColumnLayout {
            spacing:10
            Label {
                Layout.fillWidth:true;wrapMode:Text.WrapAnywhere;textFormat:Text.PlainText
                text:linkPrompt.targetName;font.bold:true
            }
            StudioButton {
                objectName:"officeShowLinkAddress";visible:root.showAddresses
                glyph:linkPrompt.showAddress?"eyeOff":"eye";Accessible.name:qsTranslate("Channels","Show address")
                onClicked:linkPrompt.showAddress=!linkPrompt.showAddress
            }
            Label {
                objectName:"officeLinkAddress";visible:root.showAddresses && linkPrompt.showAddress
                Layout.fillWidth:true;wrapMode:Text.WrapAnywhere;textFormat:Text.PlainText
                text:visible?linkPrompt.address:"";color:Theme.muted
            }
            Label {
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:qsTr("Share this address with everyone in this room?")
            }
            RowLayout {
                Layout.fillWidth:true
                StudioButton {text:qsTranslate("Channels","Cancel");onClicked:linkPrompt.reject()}
                Item {Layout.fillWidth:true}
                StudioButton {
                    objectName:"officeLinkAccept";primary:true
                    text:qsTranslate("Channels","Save")
                    enabled:root.at===linkPrompt.sourceRoom && root.office.host===linkPrompt.sourceHost &&
                        !!root.office.manager && !!root.office.extended && !!root.network.officePortalTargets?.some(
                            t=>t.id===linkPrompt.targetId && t.address===linkPrompt.address)
                    onClicked:linkPrompt.accept()
                }
            }
        }
        onAccepted:{
            if(pad)root.action("place",{item:pad.concat([targetId]),shareAddress:true,address})
            else root.portal(targetId,address)
        }
    }
    function confirmPad(target,spec) {
        linkPrompt.confirm(target,spec)
    }
    function interact(x,y,wall) {
        if (build && !editor.selected && editor.mode==="floor") {
            if (canEdit && !wall && (Art.inside(room,x,y) || (editor.brush>=0 && Art.adjacent(room,x,y))))
                action("tile",{tile:[x,y,editor.brush]})
            return
        }
        if((editingRoom && !build && !shifting) || (build && editor.mode==="wall"))return
        if(!Art.inside(room,x,y)) {
            if(build && canEdit && !wall && Art.adjacent(room,x,y))
                action("tile",{tile:[x,y,room.style?.[0]||0]})
            return
        }
        if(shifting) {
            const side=y===0?0:x===room.w-1?1:y===room.h-1?2:x===0?3:-1
            if(side>=0)adjustment=onWall(side,side%2?y:x)||adjustment
            return
        }
        const base=room.items.find(v=>v[0]===x && v[1]===y && !v[5])
        if(build) {
            // Only pan a selected tile if the drawer would cover it.
            const tile=Qt.point(60*x+30,wall?36:96+48*y)
            const focus=zoom>fit && !editor.furnishing && toolbarInset>0 ? scene.mapToItem(root,tile) : null
            const scale=zoom
            editor.select(x,y,wall?1:0)
            if(focus && fit>0) {
                const moved=scene.mapToItem(root,tile)
                panBy(focus.x-moved.x,Math.min(focus.y,frameHeight-24*scale)-moved.y)
            }
        } else if(!wall) {
            walkingTo=null;travel.intent=null
            const canSit=!!base && catalog.seats.includes(base[2])
            action("move",{x:x,y:y,sit:canSit && !(me.sit && me.x===x && me.y===y)})
        }
    }
    function seatedAt(x,y) {
        return occupantIds.find(id=>{
            const p=people[id]
            return p?.room===at && p.sit && p.x===x && p.y===y
        }) || ""
    }
    readonly property string editedSeat:build && editor.selected && !editor.surface &&
        catalog.seats.includes(editor.current?.[2]) ? seatedAt(editor.column,editor.row) : ""
    onEditedSeatChanged:if(!editedSeat)problem.stop()
    function meet(table) {
        const distance=v=>Math.abs(v[0]-table[0])+Math.abs(v[1]-table[1])
        const seats=room.items.filter(v=>!v[5] && catalog.seats.includes(v[2]) && ![8,10,72,89].includes(v[2])
            && distance(v)<=3 && !seatedAt(v[0],v[1]))
        const seat=seats.sort((a,b)=>distance(a)-distance(b))[0]
        if(seat)interact(seat[0],seat[1],false)
        else problem.restart()
    }
    function routeTo(from,to) {
        const r=root.room
        const floor={w:r.w,h:r.h,style:r.style||[],partitions:r.partitions}
        if(r.tiles)floor.tiles=r.tiles
        return root.network.officeRoute(floor,from,to)
    }
    function approach(device,spec) {
        // Prefer an empty edge of the device. Wall fixtures and tiny rooms
        // can also be used from the floor cell beneath them.
        const [x,y]=spec
        let target={x,y}, best=Infinity
        if(me.x!==x || me.y!==y) {
            for(const [tx,ty] of [[x-1,y],[x+1,y],[x,y+1],[x,y-1]]) {
                if(!Art.inside(room,tx,ty) || room.items.some(v=>!v[5] && v[0]===tx && v[1]===ty))continue
                if(room.partitions) {
                    const edge=Art.partition(room,x,y,tx<x?3:tx>x?1:ty<y?0:2)
                    if(edge>=0 && edge!==7)continue
                    if(!routeTo(cameraTarget,Qt.point(60*tx+30,48*ty+96)).length)continue
                }
                const distance=(tx-me.x)**2+(ty-me.y)**2
                if(distance<best){best=distance;target={x:tx,y:ty}}
            }
        }
        walk({x:target.x,y:target.y,device,itemKey:JSON.stringify(spec),host:office.host})
    }
    function walk(door) {
        if(editingRoom)return
        // A pending admission keeps the walk alive. Its sign must still allow cancellation.
        if(!door.device && office.portalPending){
            const to=door.portal?door.to:rooms[door.to]?.id
            if(to===office.portalPending){tool="";travel.ask({to,name:door.name})}
            return
        }
        if(doorWalk)return
        tool="";travel.intent=null;walkingTo=door
        if(me.x===door.x && me.y===door.y)Qt.callLater(crossThreshold)
        else action("move",{x:door.x,y:door.y})
    }
    Timer {running:!!root.walkingTo && !camera.moving;interval:3000;onTriggered:root.walkingTo=null}
    // Wait for both the confirmed position and the actual end of the walk.
    // With animations disabled the position change alone is sufficient.
    function crossThreshold() {
        const d=walkingTo
        if(!d || camera.moving || me.x!==d.x || me.y!==d.y)return
        const device=pendingDevice
        walkingTo=null
        if(d.onward) {
            if(Art.inside(room,d.onward.x,d.onward.y))action("move",d.onward)
            return
        }
        if(d.throughSide!==undefined) {
            if(Art.partition(room,d.x,d.y,d.throughSide)===7)cue("door")
            return
        }
        if(d.itemKey) {
            // A builder may remove or replace a target during the walk.
            if(active && !build && device)device.operate()
            return
        }
        if(d.portal) {
            if(doors.some(v=>v.id===d.id))travel.ask(d)
            return
        }
        const source=office.host
        function enter(frame) {
            if(!root.active || root.office.host!==source || root.me.x!==d.x || root.me.y!==d.y ||
                    root.build || !root.doors.some(v=>v.id===d.id && v.to===d.to))return
            crossing.clear()
            crossing.target=root.rooms[d.to]?.id||""
            crossing.frame=frame
            crossing.onward=d.landing||null
            root.action("enter",{to:d.to,doorId:d.id})
            if(!root.doorWalk)crossing.clear()
        }
        // Capture only on an ordinary threshold, never continuously while moving.
        const factor=Math.min(1,1280/Math.max(1,width,height))
        if(d.locked || !root.grabToImage(enter,Qt.size(Math.round(width*factor),Math.round(height*factor))))enter(null)
    }
    onMeChanged:if(walkingTo)Qt.callLater(crossThreshold)
    readonly property bool solidFloor:room.tiles?!room.tiles.includes("."):!room.style?.[2]
    readonly property bool singleTile:!!room.tiles && room.tiles.replace(/\./g,"").length===1
    onAtChanged: {
        editor.clearHistory()
        if(singleTile)overview=false
        if(!doorWalk)resetCamera()
        // Also centre when the two rooms happen to have identical coordinates.
        scene.arriving=true
        Qt.callLater(scene.centerOnArrival)
        tool="";walkingTo=null;speech=({});travel.intent=null
        jumpTarget=-1
    }
    onToolChanged: {
        if(tool==="build") {
            crossing.clear()
            editor.resetSelection()
            if(canEdit && singleTile)editor.chooseMode("floor")
        }
        if(tool)walkingTo=null
        if(tool!=="picture")selectedPicture=null
        if(tool!=="shift")adjustment=null
    }
    function focusFirstTile() {
        if(!singleTile)return
        const cell=room.tiles.search(/[^.]/)
        if(cell<0)return
        scrollX=scene.width/2-60*(cell%room.w+.5)
        scrollY=scene.height/2-96-48*Math.floor(cell/room.w)
    }
    onCanEditChanged: if(!canEdit) {
        editor.clearHistory()
        if(build || shifting || tool==="picture" || tool==="rooms")tool=""
    }
    onCanDismantleChanged:if(!canDismantle && build)tool=""
    onOfficeChanged: if((tool==="rooms" || (tool==="links" && doorPlan)) && office.rooms?.length>previousRooms)tool=""
    property int previousRooms: 0
    Connections {
        target:root.network
        function onOfficeClockChanged(){root.stamp=root.network.officeNow()}
        function onOfficeInkPreview(host,handle,offset,points) {
            if(root.active && root.hasPaper && host===root.office.host)root.preview(handle,offset,points)
        }
        function onOfficeReaction(host,person,emoji) {
            if(!root.active || root.office.host!==host || root.build || !Art.moods[emoji])return
            const actor=root.actorFor(person)
            if(!actor?.visible)return
            if(!actor.reaction)actor.reaction=reactionBubble.createObject(actor,{objectName:"officeReaction_"+person})
            actor.reaction.show(Art.moods[emoji])
        }
        function onOfficeTransit(host,x,y,arriving,id) {
            if(!root.active || root.office.host!==host || root.build) return
            const px=(x+.5)*60, py=72+(y+.5)*48
            if(!root.nearViewport(px-80,py-120,160,160))return
            // The local room knows its thresholds, even when the adjoining
            // room is private. Never load a remote floor for this animation.
            const gate=root.doors.find(d=>!d.portal && d.x===x && d.y===y)
            if(gate) {
                const edge=Qt.point(px+(gate.side===1?1:gate.side===3?-1:0)*42,
                                    py+(gate.side===2?1:gate.side===0?-1:0)*69)
                if(arriving) {
                    // The roster is published after the presence event.
                    Qt.callLater(function() {
                        if(!root.active || root.office.host!==host)return
                        const a=root.actorFor(id)
                        if(a && a.person.x===x && a.person.y===y)a.path.enterFrom(edge)
                    })
                } else {
                    const a=root.actorFor(id)
                    if(a)departure.createObject(scene,{personId:id,avatar:a.member.avatarId||a.member.avatar||"mossling",
                        name:a.member.name||"",outfit:a.outfit,origin:Qt.point(a.x,a.y),
                        scale:a.scale,exitPoint:edge,host})?.leave()
                }
                root.cue("door")
                return
            }
            peerTransit.createObject(scene,{x:px,y:py,entering:arriving})
            root.cue("jump")
        }
        function onOfficeRejected(){editor.clearHistory();root.jumpTarget=-1;root.walkingTo=null;editor.cancelPlacement();problem.restart()}
        function onOfficeSpeech(host,record) {
            if(host!==root.office.host || !root.visible || root.focused || planLoader.active)return
            const sender=record.sender, key=root.people[sender]?sender:"lobby"
            const now=motion.frames.now(), previous=(root.speech[key]||[]).filter(e=>e.until>now)
            const raw=record.text.trim(), image=record.image?.hash || ""
            const url=raw.match(/^https?:\/\/([^/?#\s]+)(?:[/?#]\S*)?$/i)
            const text=url ? "↗ "+url[1].split("@").pop() :
                       (image || /[\x60*_[\]]/.test(raw) ? chatContent.plainText(record).replace(/\uFFFC/g,"").trim() : raw)
            const myName=root.memberById[root.own]?.name
            const next=Object.assign({},root.speech)
            next[key]=previous.slice(-2).concat([{text:(key===sender?"":record.name+"  ·  ")+text.slice(0,200),
                mention:!!myName && raw.toLowerCase().includes("@"+myName.toLowerCase()),
                image,sequence:record.sequence,
                until:now+Math.min(12000,4000+45*text.length)}])
            root.speech=next
        }
    }
    onSpeechChanged:speechExpiry.schedule()
    Timer {
        id:speechExpiry
        // A short reply can expire before an earlier long message.
        function schedule() {
            stop()
            if(!root.active)return
            let deadline=Infinity
            for(const stack of Object.values(root.speech))
                for(const e of stack)deadline=Math.min(deadline,e.until)
            if(isFinite(deadline)) {
                interval=Math.max(1,deadline-motion.frames.now())
                start()
            }
        }
        function refresh() {
            const now=motion.frames.now()
            let next
            for(const [key,stack] of Object.entries(root.speech)) {
                if(!stack.some(e=>e.until<=now))continue
                if(!next)next=Object.assign({},root.speech)
                next[key]=stack.filter(e=>e.until>now)
                if(!next[key].length)delete next[key]
            }
            if(next)root.speech=next
            else schedule() // Early timer or a room becoming visible again.
        }
        onTriggered:refresh()
    }
    Timer { id:problem;interval:3200;onRunningChanged:if(running)ack.stop() }
    component Passage: Item {
        id:threshold
        required property int side
        property int style:0
        property bool vault:false
        property var nearRoom:null
        property var farRoom:null
        readonly property bool joined:!!farRoom
        property color lamp:"#83efdf"
        readonly property bool lateral:side%2===1
        width:lateral?Art.jambWidth:86
        height:Art.passageDepth
        SceneCanvas {
            anchors.fill:parent
            anchors.topMargin:threshold.lateral ? -48 : -38
            readonly property real shade:Math.round(floorShade.opacity*20)/20
            readonly property real night:Math.round((1-root.daylight)*20)/20
            readonly property string paintKey:[threshold.side,threshold.style,threshold.vault,threshold.lamp,
                threshold.nearRoom?.theme,threshold.nearRoom?.style,threshold.nearRoom?.w,
                threshold.farRoom?.theme,threshold.farRoom?.style,threshold.farRoom?.w,root.season,night,shade].join("/")
            onPaintKeyChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                c.save();c.translate(0,-anchors.topMargin)
                Art.landing(c,threshold.nearRoom,threshold.side,root.season,threshold.nearRoom===root.room?shade:-1,night)
                Art.landing(c,threshold.farRoom,(threshold.side+2)%4,root.season,-1,night)
                c.restore()
                if(threshold.vault){
                    if(threshold.lateral){c.translate(10,-anchors.topMargin+6);c.scale(52/86,1)}
                    else c.translate(0,-anchors.topMargin+45-78)
                    Art.vault(c,threshold.lamp.toString())
                } else Art.passage(c,threshold.style,threshold.side,threshold.joined,threshold.lamp.toString(),-anchors.topMargin)
            }
        }
    }
    component SpeechStack: Column {
        id:stackRoot
        required property string key
        required property real offsetY
        property string speaker:""
        readonly property var entries:root.speech[key]||[]
        visible:entries.length>0 && !root.historyVisible && !root.build && !root.focused
        spacing:4;z:500
        // Anchor to the speaker or door in world space, but keep the text readable at overview zoom.
        readonly property real px:visible?scene.x+parent.x*scene.scale:0
        readonly property real py:visible?scene.y+parent.y*scene.scale:0
        readonly property bool offscreen:px<0 || px>root.width || py<0 || py>root.height
        transformOrigin:Item.TopLeft
        scale:1/Math.max(.1,scene.scale)
        x:visible?(Math.max(6,Math.min(px-width/2,root.width-width-6))-px)*scale:0
        y:visible?(Math.max(48,Math.min(py+offsetY*scene.scale-(offsetY<0?height:0),tools.y-6-height))-py)*scale:0
        Repeater {
            model:stackRoot.entries.slice(0,-1)
            Bubble {
                required property int index
                required property var modelData
                objectName:"studioEarlier_"+stackRoot.key+"_"+index
                entry:modelData
            }
        }
        Bubble {
            objectName:stackRoot.key==="lobby"?"studioLobbySpeech":"studioSpeech_"+stackRoot.key
            entry:stackRoot.entries[stackRoot.entries.length-1]
        }
    }
    component Bubble: Rectangle {
        id:bubble
        required property var entry
        readonly property string message:entry?.text||""
        // A departing actor detaches the repeated bubbles before destroying them.
        anchors.horizontalCenter:parent?.horizontalCenter
        readonly property bool emoji:message.length<=12 && /[\u2600-\u27bf\ud83c-\ud83e]/.test(message) && !/[a-zA-Z0-9 ]/.test(message)
        visible:!!entry && !root.build && !root.focused
        z:500;color:entry?.mention?"#fff0bd":"#fffaf8";radius:12
        border.color:entry?.mention?"#e8ae33":"#548685ac";border.width:entry?.mention?2:1
        Accessible.role:Accessible.Button
        Accessible.name:message || qsTranslate("ChatPanel","Image attached")
        function openMessage() {
            if(!entry || !parent)return
            const sequence=entry.sequence
            const next=Object.assign({},root.speech)
            delete next[parent.key]
            root.speech=next
            root.messageRequested(sequence)
        }
        Accessible.onPressAction:openMessage()
        activeFocusOnTab:visible
        Keys.onReturnPressed:openMessage()
        Keys.onSpacePressed:openMessage()
        MouseArea {
            anchors.fill:parent;cursorShape:Qt.PointingHandCursor
            onClicked:bubble.openMessage()
        }
        width:Math.max(1,Math.min(224,root.width-20,Math.max(preview.width,body.implicitWidth)+24))
        height:body.height+preview.height+16
        // Never start an image download for a transient bubble.
        Image {
            id:preview
            anchors.top:parent.top;anchors.topMargin:8;anchors.horizontalCenter:parent.horizontalCenter
            width:visible?112:0;height:visible?64:0
            visible:!!bubble.entry?.image
            sourceSize:Qt.size(180,110);fillMode:Image.PreserveAspectFit
            source:{ root.network.imageRevision;return visible ? root.network.imageSource(bubble.entry.image) : "" }
            Glyph { anchors.centerIn:parent;symbol:"image";visible:preview.status!==Image.Ready;color:"#4b4560" }
        }
        Text {
            id:body;anchors.top:preview.bottom;anchors.horizontalCenter:parent.horizontalCenter
            width:Math.max(1,parent.width-22);height:text?implicitHeight:0
            color:"#28253b";text:(bubble.parent?.offscreen && bubble.parent.speaker?bubble.parent.speaker+"  ·  ":"")+parent.message; textFormat:Text.PlainText
            wrapMode:Text.Wrap;maximumLineCount:3;elide:Text.ElideRight;font.pixelSize:bubble.emoji?29:Theme.fontSize(14)
        }
    }
    component PetPortrait: SceneCanvas {
        required property int kind
        onKindChanged: requestPaint()
        readonly property int season: root.season
        onSeasonChanged: requestPaint()
        onPaint: {
            const c=getContext("2d");c.reset()
            if(!kind)return
            const scale=Math.min(width/62,height/49)
            c.translate(width/2,height*.87);c.scale(scale,scale)
            Art.pet(c,kind,false,season)
        }
    }
    component Glazing: Item {
        id:glazing
        readonly property string trim:root.build ? "" : root.dates.festival
        required property int place
        required property var layout
        width:parent.width;height:72
        Repeater {
            model:parent.layout.exterior
            delegate:Item {
                id:panorama
                required property var modelData
                objectName:"studioExterior_"+glazing.place
                x:modelData.x*60;y:1;width:modelData.count*60;height:68;clip:true
                Vista {
                    anchors.fill:parent
                    inFrame:glazing.place!==root.at || root.nearViewport(panorama.x,0,width,80)
                    seed:glazing.place*17+149
                    outdoors:true
                }
                Repeater {
                    model:panorama.modelData.count
                    Rectangle {
                        required property int index
                        width:60;height:68;x:index*60
                        color:"#2062cede";border.color:"#95507381";border.width:2
                        Rectangle {width:6;height:78;rotation:29;x:28;y:-8;color:"#40ffffff"}
                    }
                }
                Rectangle {
                    width:parent.width;height:5;y:63;color:"#293b49"
                    Rectangle {width:parent.width;height:1.5;y:1;color:"#b7d2d7"}
                }
                SceneMotion.Trim {
                    anchors.fill:parent
                    festival:glazing.trim
                    seed:panorama.modelData.x+glazing.place
                }
            }
        }
        Repeater {
            model:parent.layout.cuts
            Rectangle {
                required property var modelData
                x:modelData.x*60;width:modelData.count*60;height:70
                color:"#376acca9";border.color:"#b4e3f7";border.width:1
                Repeater {
                    model:parent.modelData.count
                    Rectangle {
                        required property int index
                        x:index*60;y:0;width:3;height:70;color:"#95517388"
                        Rectangle {x:28;y:3;width:9;height:63;rotation:29;color:"#38ffffff"}
                    }
                }
                Rectangle {
                    width:parent.width;height:5;y:65;color:"#354c59"
                    Rectangle {width:parent.width;height:1.5;y:1;color:"#c8e3df"}
                }
            }
        }
        Panes {model:parent.layout.panes;place:parent.place;panoramic:parent.layout.exterior.length>0}
    }
    component Panes: Repeater {
        id:panesView
        required property bool panoramic
        required property int place
        Rectangle {
            id:windowFrame
            required property var modelData
            objectName:(panesView.place===root.at?"studioWindow_":"studioAdjacentWindow_"+panesView.place+"_")+modelData.x
            x:modelData.x*60+2;y:5;width:modelData.count*60-4;height:54
            radius:modelData.kind===67?9:4
            border.width:4;border.color:Art.paints[modelData.paint]
            color:"transparent"
            SceneMotion.Trim {
                anchors.fill:parent;z:2
                festival:root.build || panesView.panoramic ? "" : root.dates.festival
                seed:panesView.place+windowFrame.modelData.x
            }
            Loader {
                anchors.fill:parent;anchors.margins:4
                active:!panesView.panoramic
                sourceComponent:Vista {
                    seed:panesView.place*17+windowFrame.modelData.x*63
                    inFrame:panesView.place!==root.at || root.nearViewport(windowFrame.x,0,width,80)
                }
            }
            Loader {
                anchors.fill:parent
                active:windowFrame.modelData.kind>=131
                sourceComponent:SceneCanvas {
                    readonly property var spec:windowFrame.modelData
                    onSpecChanged:requestPaint()
                    onPaint:{
                        const c=getContext("2d");c.reset()
                        Art.windowBars(c,spec.kind,width,height,windowFrame.border.color)
                    }
                }
            }
            Repeater {
                id:mullions
                model:windowFrame.modelData.kind>=131 || windowFrame.modelData.kind===67?0:windowFrame.modelData.count*(windowFrame.modelData.kind===68?4:2)-1
                Rectangle {
                    required property int index
                    height:windowFrame.height;width:windowFrame.modelData.kind===68?2:3
                    x:(index+1)*windowFrame.width/(mullions.count+1)-width/2
                    color:windowFrame.border.color
                }
            }
            Rectangle {visible:windowFrame.modelData.kind<131 && windowFrame.modelData.kind!==67;width:parent.width;y:19;height:3;color:windowFrame.border.color}
            Rectangle {visible:windowFrame.modelData.kind===68;width:parent.width;y:37;height:2;color:windowFrame.border.color}
            Rectangle {width:parent.width+4;x:-2;height:4;y:parent.height-1;radius:2;color:"#ffe7ba"}
        }
    }
    component OfficeImage: Image {
        required property string png
        anchors.fill:parent;fillMode:Image.PreserveAspectCrop;clip:true
        source:png ? "image://office/"+png : ""
        visible:status===Image.Ready
    }
    component Artwork: Item {
        id:artwork
        required property int motif
        Loader {
            anchors.fill:parent;active:!download.visible
            sourceComponent:Vista {picture:true;seed:13+19*artwork.motif}
        }
        OfficeImage {
            id:download
            objectName:"studioArtwork"
            png:root.online?(root.network.officePictures[artwork.motif]||""):""
        }
    }
    component FloorLight: Item {
        id:light
        required property var layoutRoom
        anchors.fill:parent
        property real strength:root.build?.35:1
        Behavior on strength {NumberAnimation{duration:Theme.reducedMotion?0:480}}
        opacity:strength*((light.layoutRoom.theme===8?.33:.47)*(1-root.daylight)+.07*(1-root.sunPower))
        readonly property bool cut:light.layoutRoom.tiles?light.layoutRoom.tiles.includes("."):!!light.layoutRoom.style?.[2]
        Rectangle {
            anchors.fill:parent;visible:!light.cut
            gradient:Gradient {
                GradientStop {position:0;color:"#ed18243e"}
                GradientStop {position:.25;color:"#af293751"}
                GradientStop {position:.68;color:"#8e34415b"}
                GradientStop {position:1;color:"#cf18263f"}
            }
        }
        Loader {
            anchors.fill:parent;active:light.cut
            sourceComponent: SceneCanvas {
                readonly property string layout:[light.layoutRoom.w,light.layoutRoom.h,light.layoutRoom.tiles,light.layoutRoom.style?.[2]].join("/")
                onLayoutChanged:if(visible)requestPaint()
                onPaint:{
                    const c=getContext("2d");c.reset();c.save()
                    Art.clipRoom(c,light.layoutRoom)
                    const g=c.createLinearGradient(0,0,0,height)
                    g.addColorStop(0,"#ed18243e");g.addColorStop(.25,"#af293751")
                    g.addColorStop(.68,"#8e34415b");g.addColorStop(1,"#cf18263f")
                    c.fillStyle=g;c.fillRect(0,0,width,height);c.restore()
                }
            }
        }
    }
    component Vista: Item {
        id:view
        required property int seed
        property bool picture:false
        property bool outdoors:false
        property bool inFrame:true
        readonly property var sun:picture ? Scenery.solar(360+720*(.14+(seed%71)*.01),360,1080) : root.solar
        readonly property int quarter:picture?seed%4:root.season
        readonly property int condition:picture?0:root.skyCondition
        // Do not invalidate the entire sky and forest for a fractional
        // change smaller than one pixel in the software renderer.
        readonly property real shift:picture?0:outdoors && GraphicsInfo.api===GraphicsInfo.Software
            ? Math.round(root.drift*13)/13 : root.drift
        width:80;height:48;clip:true
        SceneCanvas {
            objectName:"studioWindowSky"
            x:-12+5*view.shift;width:view.width+24;height:view.height+2
            readonly property var sun:view.sun
            onSunChanged:requestPaint()
            readonly property string key:[view.seed,view.condition,view.quarter].join("/")
            onKeyChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                if(view.outdoors)Art.valley(c,width,height,sun,view.quarter,view.condition,view.seed)
                else {
                    c.scale(width/104,height/50)
                    Art.horizon(c,sun,view.quarter,view.condition,view.seed)
                }
            }
        }
        SceneCanvas {
            x:-20+13*view.shift;width:view.width+40;height:view.height+2
            readonly property real light:Math.round(view.sun.light*24)/24
            readonly property string key:[view.seed,view.quarter,light].join("/")
            onKeyChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                if(view.outdoors)Art.grove(c,width,height,view.quarter,light,view.seed+179)
                else {
                    c.scale(width/120,height/50)
                    Art.trees(c,view.quarter,light,view.seed+179)
                }
            }
        }
        SceneWeather {
            anchors.fill: parent
            objectName:"studioPrecipitation"
            visible: root.active && view.inFrame && view.condition>=2
            opacity:root.rainOpacity
            // A strip of glass should not cost as many particles as the whole sky.
            count: view===landscape ? 38 : Math.min(24,Math.max(3,Math.ceil(width/20)))
            covered:visible && view===landscape && root.solidFloor
                ? Qt.rect(scene.x+18*scene.scale,scene.y+80*scene.scale,
                          Math.max(0,(scene.width-36)*scene.scale),Math.max(0,(scene.height-104)*scene.scale))
                : Qt.rect(0,0,0,0)
            room: true
            rain: view.condition===2 || view.condition===4
            snow: view.condition===3
            tint: "#d8e9faff"
            time:visible && root.ambientTick>=0 ?
                     (snow && view!==landscape ? Math.floor(root.ambientTick/250)*250 : root.ambientTick) : -1
        }
    }
    // Both layers use the same local light and weather as the windows.
    Vista {
        id:landscape
        seed:root.room.theme+149
        // A solid room covering the viewport occludes the outdoor layers.
        // Leave the sky in place at open walls, windows and door cuts.
        visible: !root.solidFloor || root.build || root.doors.length>0 ||
            scene.x+18*scene.scale>0 || scene.y+80*scene.scale>0 ||
            scene.x+(scene.width-18)*scene.scale<root.width ||
            scene.y+(scene.height-24)*scene.scale<root.height
        width:root.width;height:root.height;outdoors:true
    }
    // Reduce contrast only behind the rooms, keeping their light and colours intact.
    Rectangle {
        anchors.fill:parent
        color:Qt.rgba(.13+.44*root.daylight,.16+.49*root.daylight,.26+.43*root.daylight,.51-.06*root.daylight)
    }
    Item {
        width:root.frameWidth;height:root.frameHeight
        Shortcut { sequence:"Ctrl+0";enabled:root.visible
            onActivated:{root.resetCamera();root.overview=!root.singleTile && (root.build || !root.overview)} }
        Shortcut { sequences:[StandardKey.ZoomIn];enabled:root.visible;onActivated:root.changeZoom(1.25) }
        Shortcut { sequences:[StandardKey.ZoomOut];enabled:root.visible;onActivated:root.changeZoom(.8) }
        WheelHandler {
            target:null
            onWheel:event=>root.changeZoom(Math.pow(1.0015,event.angleDelta.y),Qt.point(event.x,event.y))
        }
        ArcadeViewport.Pinch {
            onTransformed:(factor,x,y,dx,dy)=>{
                if(root.build || factor!==1)root.changeZoom(factor,Qt.point(x,y),dx,dy)
            }
        }
        DragHandler {
            enabled:root.build;target:null
            onTranslationChanged:delta=>root.panBy(delta.x,delta.y)
        }
    }
    Item {
        id: scene; objectName:"studioScene"
        readonly property real walkingSpeed: 260
        // Follow the existing scene clock. A separate display-rate animation
        // would repaint the whole room between movement frames.
        property real focusX: camera.cx
        property real focusY: camera.cy
        visible:!planLoader.active
        transformOrigin:Item.TopLeft;scale:root.zoom
        width:root.room.w*60;height:root.room.h*48+90
        // In a zoomed editor the outermost tile must be reachable at the centre.
        readonly property real maxX:root.singleTile || !root.overview?(width/2-30)*scale:Math.max(0,(width*scale-root.frameWidth)/2+18)
        readonly property real maxY:root.singleTile || !root.overview?(height/2-24)*scale:Math.max(0,(height*scale-root.frameHeight+60)/2+18)
        function aligned(value) {
            if (GraphicsInfo.api!==GraphicsInfo.Software) return value
            const dpr=Screen.devicePixelRatio || 1
            return Math.round(value*dpr)/dpr
        }
        // Move only the actor inside the middle of the visible room. Resize,
        // chat and zoom can move the bounds even while the player stands still.
        property bool arriving:false
        function centerOnArrival() {
            focusX=camera.cx
            focusY=camera.cy
            arriving=camera.moving
        }
        readonly property real safeX:root.frameWidth*.22/Math.max(.005,scale)
        // A seated resident with headwear reaches 113 units above the origin.
        // Shrink the dead zone before letting the chat cover the resident.
        readonly property real topLimit:113*scale+3
        readonly property real bottomLimit:root.walkHeight-11*scale-3
        readonly property real safeY:Math.max(0,Math.min(root.frameHeight*.20,
            (bottomLimit-topLimit)/2)/Math.max(.005,scale))
        readonly property real footLine:Math.max(topLimit+safeY*scale,
            Math.min(bottomLimit-safeY*scale,root.frameHeight/2+16*scale))
        function follow(center,position,limit) {
            if (arriving || !camera.ready || !camera.animate || root.overview) return position
            const delta=position-center
            return center+Math.sign(delta)*Math.max(0,Math.abs(delta)-limit)*(camera.moving?.5:1)
        }
        onSafeXChanged:if(camera.ready)focusX=Math.max(camera.cx-safeX,Math.min(camera.cx+safeX,focusX))
        onSafeYChanged:if(camera.ready)focusY=Math.max(camera.cy-safeY,Math.min(camera.cy+safeY,focusY))
        property real slideX:0
        property real slideY:0
        NumberAnimation {
            id:settleView; target:scene; properties:"slideX,slideY"; to:0
            duration:Theme.reducedMotion?0:440; easing.type:Easing.InOutSine
        }
        readonly property real panX:Math.min(maxX,Math.max(-maxX,root.scrollX*scale))
        readonly property real panY:Math.min(maxY,Math.max(-maxY,root.scrollY*scale))
        x:aligned(root.frameWidth/2+slideX-(root.freeCamera?root.extent.x+root.extent.w/2:focusX)*scale+
            (root.editingRoom?panX:0))
        y:aligned(slideY+(root.freeCamera ?
            root.frameHeight/2-(root.extent.y+root.extent.h/2)*scale : footLine-focusY*scale)+
            (root.editingRoom?22+panY:root.freeCamera?-6:0))
        Behavior on scale { enabled:!root.build; NumberAnimation {duration:Theme.reducedMotion?0:180} }
        SceneMotion.Travel {
            id:camera
            onCxChanged:scene.focusX=scene.follow(scene.focusX,cx,scene.safeX)
            onCyChanged: {
                // Before the first layout there is no space to clamp to.
                // Keep the arrival point until the toolbar and floor fit.
                if (scene.bottomLimit <= scene.topLimit) {
                    scene.focusY = cy
                    return
                }
                // Camera easing must not carry the feet under the toolbar.
                const eased=scene.follow(scene.focusY,cy,scene.safeY)
                const scale=Math.max(.005,scene.scale)
                scene.focusY=Math.max(cy-(scene.bottomLimit-scene.footLine)/scale,
                    Math.min(eased,cy+(scene.footLine-scene.topLimit)/scale))
            }
            onMovingChanged: {
                if(moving)arrivalMark.stop()
                else {
                    if(scene.arriving)scene.centerOnArrival()
                    if(root.entered && root.active && !root.build && !root.shifting && !root.doorWalk &&
                        root.jumpTarget<0 && root.arrival===1 && cx===destination.x && cy===destination.y)
                        arrivalMark.restart()
                    if(root.walkingTo)Qt.callLater(root.crossThreshold)
                }
            }
            clock:motion; speed:scene.walkingSpeed; smooth:true
            animate:!root.doorWalk && root.arrival===1 && root.jumpTarget<0 && !root.build
            routeTo:root.room.partitions && !root.doorWalk ? root.routeTo : null
            destination:root.cameraTarget
        }
        SceneCanvas {
            id:background;anchors.fill:parent
            // A newly loaded office can have working controls one frame
            // before the room has been painted. Reuse the live canvas signal.
            property bool presented:false
            onPainted: if (!presented) presented=true
            smooth: GraphicsInfo.api!==GraphicsInfo.Software || scene.scale<.8
            readonly property string theme:[root.room.w,root.room.h,root.room.theme,root.room.style,root.room.tiles,root.room.walls,root.room.partitions,root.season,root.dates.festival,root.build?editor.mode:"",root.windowLayout,root.connections].join("/")
            onThemeChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                Art.floor(c,root.room,0,root.build?[]:root.facade.cuts,root.doors,root.season,root.build?"":root.dates.festival)
                if(root.build && editor.mode==="wall") {
                    c.strokeStyle="#acfff4ca";c.lineWidth=1.5
                    for(let x=0;x<root.room.w;++x)for(let y=0;y<root.room.h;++y)
                        for(let side=0;side<4;++side)if(Art.exposedEdge(root.room,x,y,side) && editor.canPaintEdge(x,y,side)) {
                            const [left,top,w,h]=Art.edgeRect(x,y,side)
                            c.strokeRect(left+1,top+1,w-2,h-2)
                        }
                } else if(root.build) {
                    c.strokeStyle="#80745089"; c.lineWidth=1.5
                    for(let i=0;i<root.room.w;++i)if(Art.inside(root.room,i,0))c.strokeRect(i*60+1,2,58,68)
                    c.strokeStyle="#3d634265"; c.lineWidth=1.2
                    for(let i=0;i<root.room.w;++i)for(let j=0;j<root.room.h;++j) {
                        if(Art.inside(root.room,i,j)) c.strokeRect(i*60+1,73+j*48,58,46)
                        else if(Art.adjacent(root.room,i,j)) {
                            c.fillStyle="#49e3fff3";c.fillRect(i*60+2,74+j*48,56,44)
                            c.fillStyle="#daf9ff";c.fillRect(i*60+22,95+j*48,16,2);c.fillRect(i*60+29,88+j*48,2,16)
                        }
                    }
                }
            }
        }
        // Scene graph opacity and transforms change independently of the cached floor.
        FloorLight {id:floorShade;objectName:"studioFloorLight";layoutRoom:root.room}
        SceneCanvas {
            y:64;width:scene.width;height:Math.min(242,scene.height-y)
            visible:!root.build && root.facade.beams.length>0 && root.active
            opacity:root.sunPower*(root.facade.exterior.length?.54:1)
            readonly property string lighting:Math.round(root.sunX*24)+"|"+root.facade.beams.join(",")
            onLightingChanged:if(visible)requestPaint()
            onVisibleChanged:if(visible)requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset();c.translate(0,-64)
                Art.sunbeams(c,root.facade.beams,(1-root.sunX)/2)
            }
        }
        Repeater {
            // The editor and map never display cast shadows. Release those
            // delegates while either surface is open or the office is hidden.
            model:SceneMotion.Slots { size:root.active && !root.build && !planLoader.active?root.room.items.length:0 }
            Rectangle {
                required property int index
                readonly property var spec:root.room.items[index]||[0,0,0]
                objectName:"studioShadow_"+index
                readonly property var profile:Art.shadowProfile(spec[2])
                visible:!spec[5] && root.sunPower>.02
                width:profile[0]*(spec[4]%2?.68:1)
                height:profile[1]+profile[2]*(.25+.75*Math.abs(root.sunX))
                x:(spec[0]+.5)*60-width/2
                y:96+spec[1]*48-height*.15
                transformOrigin:Item.Top;rotation:-root.sunX*46;radius:width*.40
                gradient:Gradient {
                    GradientStop {position:0;color:"#9c22303f"}
                    GradientStop {position:.48;color:"#5023303d"}
                    GradientStop {position:1;color:"#0023303d"}
                }
                // All shadows already share the same light transition.
                opacity:root.sunPower*.66
            }
        }
        Glazing {layout:root.facade;place:root.at;z:2}
        ArcadeBoard.GridCursor {
            id:planCursor
            objectName:"studioPlanCursor"
            enabled:root.build && root.canDismantle
            visible:enabled
            home:root.me.y*columns+root.me.x
            rows:root.room.h;columns:root.room.w;zoom:scene.scale
            width:60;height:48;z:3992
            x:column*60;y:72+row*48
            Accessible.name:editor.mode==="wall" ? qsTranslate("StudioBuilder","Wall") : qsTranslate("StudioBuilder","Floor")
            onEnabledChanged:if(enabled)at=home
            onReveal:{
                const p=mapToItem(root,width/2,height/2)
                if(p.x<30*zoom || p.x>root.frameWidth-30*zoom ||
                   p.y<24*zoom || p.y>root.frameHeight-24*zoom)
                    root.panBy(root.frameWidth/2-p.x,root.frameHeight/2-p.y)
            }
            onChoose:{
                if(editor.mode==="wall")editor.pickEdge(column,row,30,24)
                else root.interact(column,row,false)
            }
            onCancel:editor.resetSelection()
        }
        Rectangle {
            objectName:"studioCursor";visible:root.build && editor.selected && !editor.edgeSelected
            readonly property var area:editor.selectionRect
            readonly property bool wall:editor.surface===1 && editor.group<0 && !editor.corner.length
            x:area[0]*60;y:wall?0:72+area[1]*48;z:3990
            width:(area[2]-area[0]+1)*60;height:wall?72:(area[3]-area[1]+1)*48;radius:6
            color:"#22ffed8b";border.pixelAligned:false;border.color:editor.conflict||editor.blocked||root.editedSeat && problem.running?"#ff655b":"#fff7b4";border.width:3/scene.scale
            Rectangle {
                anchors.fill:parent;anchors.margins:-1/scene.scale
                color:"transparent";border.pixelAligned:false;border.width:1/scene.scale;border.color:"#393443";radius:parent.radius
            }
            Rectangle {
                id:placedMark
                objectName:"studioPlaced"
                width:22;height:22;radius:11;scale:1/scene.scale
                x:parent.width-width/2;y:-height/2
                visible:ack.running
                color:"#185942";border.color:"#bdffda"
                Glyph {anchors.centerIn:parent;width:15;height:15;symbol:"check";color:"white"}
                SequentialAnimation {
                    id:ack
                    PropertyAction {target:placedMark;property:"opacity";value:1}
                    PauseAnimation {duration:560}
                    NumberAnimation {target:placedMark;property:"opacity";to:0;duration:Theme.reducedMotion?0:180}
                }
            }
        }
        Rectangle {
            objectName:"studioEdge"; z:3991
            readonly property var target:editor.edgeTarget
            readonly property var area:target?Art.edgeRect(target.x,target.y,target.side,editor.interior):[0,0,0,0]
            visible:root.build && editor.edgeSelected
            x:area[0];y:area[1];width:area[2];height:area[3]
            radius:3;color:"#55ffdd77";border.color:"#fff5b4";border.width:2/scene.scale
        }
        MouseArea {
            objectName:"studioWall";width:parent.width;height:72;enabled:root.build
            onClicked:mouse=>{
                const x=Math.floor(mouse.x/60)
                if(editor.mode==="wall")editor.selectWall(x,0,0)
                else root.interact(x,0,true)
            }
        }
        MouseArea {
            id:floorHit
            objectName:"studioFloor";y:72;width:parent.width;height:root.room.h*48
            function crossDoor(px,py) {
                if(!root.room.partitions || root.editingRoom || px<0 || py<0 || px>=width || py>=height)return false
                const crossing=Art.crossingAt(root.room,root.me,Math.floor(px/60),Math.floor(py/48),px%60,py%48)
                if(!crossing)return false
                root.walk(crossing)
                return true
            }
            onClicked:mouse=>{
                const x=Math.floor(mouse.x/60),y=Math.floor(mouse.y/48)
                if(root.build) {
                    planCursor.focus=false
                    planCursor.at=y*root.room.w+x
                    if(editor.pickEdge(x,y,mouse.x%60,mouse.y%48))return
                } else if(crossDoor(mouse.x,mouse.y))return
                root.interact(x,y,false)
            }
        }
        // A confirmed destination stays on the floor while the figure travels to it.
        Rectangle {
            id:walkDestination
            objectName:"studioWalkDestination"
            visible:root.active && !root.build && !root.shifting && !root.doorWalk && camera.moving
            width:52;height:24;radius:12
            x:camera.destination.x-width/2;y:camera.destination.y-height/2
            z:1
            color:"#88453358";border.width:2;border.color:"#fff1a7"
            Rectangle {
                anchors.fill:parent;anchors.margins:-2;radius:parent.radius+2
                color:"transparent";border.width:2;border.color:"#c43e3447"
            }
            Rectangle {
                anchors.centerIn:parent;width:11;height:11;rotation:45;radius:1
                color:"#fff3b0";border.color:"#644c37"
            }
        }
        // One marker follows the current target. Decorative props never pick it up.
        SceneMotion.Focus {
            id:interaction
            objectName:"studioInteraction"
            property Item hoverTarget
            readonly property Item target:hoverTarget?.pressed ? hoverTarget : root.pendingDevice || hoverTarget
            parent:target || scene
            visible:!!target
            anchors.fill:parent
            anchors.margins:-3
            scale:target?.pressed ? .96 : 1
            Behavior on scale { NumberAnimation { duration:Theme.reducedMotion ? 0 : 110 } }
        }
        Repeater {
            model:SceneMotion.Slots { size:root.contents.length }
            Item {
                id:obj
                required property int index
                readonly property var spec:root.contents[index] || [0,0,0,0,0]
                readonly property int kind:spec[2]
                readonly property bool connection:kind===105 || kind===106
                readonly property bool roomPad:kind===106 && spec.length===8
                function useConnection() {
                    if(roomPad && Array.isArray(spec[7])) {
                        const key="pad:"+spec[0]+","+spec[1]
                        travel.intent={pad:spec,to:spec[7][0],name:spec[7][4],source:root.office.host,
                                       address:root.office.externalPortals?.[key]||""}
                    } else if(roomPad)root.channelRequested({op:"jump",room:root.at,pad:spec,channel:spec[7]})
                    else root.channelRequested({op:"phone",item:spec})
                }
                readonly property int mount:spec[5]||0
                readonly property bool inFrame:root.active && scene.x+(x+60)*scene.scale>0 && scene.x+(x-60)*scene.scale<root.width
                    && scene.y+(y+15)*scene.scale>0 && scene.y+(y-(connection?144:90))*scene.scale<root.frameHeight
                x:(spec[0]+.5)*60;y:mount===1?68:72+(spec[1]+.5)*48
                // On a shared tile the device stays usable once a walker stops.
                z:!root.build && use.enabled && root.sharedDevice(spec,use.role)
                    ? y+3 : mount===3?.1:y+(mount===2?1:0)
                visible:inFrame && !(mount===1 && Art.glass(kind))
                readonly property bool desk:(kind===8 || kind===72) && mount===0
                readonly property var occupant:desk?root.memberById[root.seatedAt(spec[0],spec[1])]:null
                Item {
                    y:obj.mount===2?-28:0
                    transformOrigin:Item.Bottom
                    scale:(obj.mount===2?.71:1)*Art.screenScale(obj.kind)*(obj.kind===52?.63+.37*(root.minutes/1440):1)
                    transform:Scale { yScale:obj.mount===1 && obj.kind===77?.69:1 }
                    SceneCanvas {
                        width:obj.mount===3?320:160;height:obj.mount===3?280:170;x:-width/2;y:obj.mount===3?-140:-115
                        readonly property int mask:Art.joinMask(root.joins,obj.spec)
                        readonly property string stateKey:mask+":"+obj.spec.join(".")+":"+(Art.luminous.has(obj.kind)?Math.round((1-root.sunPower)*30):obj.kind===11?root.minutes:obj.kind===104?root.season:0)
                        onStateKeyChanged:requestPaint()
                        onPaint:{
                            const c=getContext("2d");c.reset();c.translate(-x,-y)
                            c.save();Art.item(c,obj.spec[2],obj.spec[3],obj.spec[4],1-root.sunPower,root.minutes,mask,root.season,obj.mount);c.restore()
                            Art.finish(c,obj.spec[6],x,y,width,height,true)
                        }
                    }
                    Text {
                        visible:Art.charm(obj.kind)
                        x:-width/2;y:-height-7;font.pixelSize:33
                        text:visible?Art.icons[obj.kind]:""
                        transform:Scale {origin.x:17;xScale:(obj.spec[4]%2?.68:1)*(obj.spec[4]>=2?-1:1)}
                    }
                    Loader {
                        active:obj.visible && obj.connection && !!obj.spec[7]
                        anchors.horizontalCenter:parent.horizontalCenter
                        y:-110-height
                        sourceComponent:Rectangle {
                            objectName:"phoneSign_"+obj.index
                            Rectangle {
                                anchors.horizontalCenter:parent.horizontalCenter;anchors.top:parent.bottom
                                width:obj.kind===106?2:4;height:(obj.kind===106?65:39)/parent.scale;color:obj.kind===106?"#7897fff3":"#324656"
                                Rectangle { width:1;height:parent.height;color:"#a8ccd3" }
                            }
                            width:badge.width+14;height:27;radius:9
                            color:"#f428273a";border.color:"#9fe7d9"
                            transformOrigin:Item.Bottom
                            scale:Math.max(1,.84/scene.scale)
                            Row {
                                id:badge;anchors.centerIn:parent;spacing:5
                                Glyph {visible:obj.roomPad;symbol:"doors";color:"#94ffeb";width:18;height:18}
                                ProviderIcon {visible:!obj.roomPad;provider:!obj.roomPad && obj.spec[7]?.startsWith("ts:")?"teamspeak":"mumble";width:19;height:19}
                                Text {
                                    text:obj.roomPad && Array.isArray(obj.spec[7])?obj.spec[7][4]:obj.roomPad?(root.rooms.find(r=>r.id===obj.spec[7])?.name||"⌾"):obj.spec[8]||""
                                    textFormat:Text.PlainText
                                    anchors.verticalCenter:parent.verticalCenter
                                    color:"#fffaff";font.pixelSize:13;font.bold:true
                                    width:Math.min(126,implicitWidth);elide:Text.ElideRight
                                }
                            }
                            TapHandler {
                                enabled:!root.build
                                onTapped:root.approach(use,obj.spec)
                            }
                        }
                    }
                    Text {
                        objectName:"studioClock_"+obj.index
                        visible:obj.kind===48
                        text:visible?root.clockText:"";color:"#a1ffda";font.pixelSize:15;font.bold:true
                        x:-width/2;y:-34-height/2;scale:obj.spec[4]%2?.68:1
                    }
                    Loader {
                        active:obj.visible && (Art.tv(obj.kind) || obj.kind===14 || obj.kind===12)
                        width:80; x:-40;y:-57;height:48
                        transform:Scale {origin.x:40;xScale:obj.spec[4]%2?.68:1}
                        sourceComponent:Item {
                            Loader {
                                active:obj.kind===12
                                anchors.fill:parent
                                sourceComponent:Artwork {motif:obj.spec[7]||0}
                            }
                            Loader {
                                active:obj.kind!==12 && !television.active && !photo.visible
                                sourceComponent:Vista {
                                    picture:Art.tv(obj.kind)
                                    seed:obj.index*131+root.at*17+(picture?Math.floor(root.stamp/1800000):0)
                                }
                            }
                            OfficeImage {
                                id:photo
                                visible:!television.active && status===Image.Ready
                                png:Art.tv(obj.kind) && root.idleTV?root.network.officePhoto:""
                            }
                            Loader {
                                anchors.fill:parent
                                id: television
                                active:false
                                Binding {
                                    target:television; property:"active"; delayed:true
                                    value:Art.tv(obj.kind) && root.tvActive && !root.build && obj.inFrame
                                }
                                sourceComponent:ScreenPanel {network:root.network;share:root.share;hostId:root.office.host;compact:true}
                            }
                        }
                    }
                    Loader {
                        active:obj.kind===51 && obj.inFrame && !!wallDrawing.item
                        x:-40;y:-57;width:80;height:48
                        sourceComponent:SceneCanvas {
                            id:thumb
                            objectName:"studioThumbnail_"+obj.index
                            readonly property var source:wallDrawing.item
                            Connections {
                                target:thumb.source
                                function onPainted(){thumb.requestPaint()}
                            }
                            // Same logical size. Keep the source device pixel ratio.
                            onPaint:if(source) getContext("2d").drawImage(source,0,0)
                        }
                    }
                    Label {
                        visible:!!text
                        text:obj.kind===56?root.trophy:obj.desk?(obj.occupant?.name||""):""
                        textFormat:Text.PlainText
                        width:Math.min(100,implicitWidth);elide:Text.ElideRight;font.pixelSize:12;font.bold:true
                        x:-width/2;y:obj.desk?8:-70;color:"#fff7d0";padding:3
                        background:Rectangle {color:"#343247";radius:5}
                    }
                    Loader {
                        active:obj.kind===45 && obj.inFrame && !root.build && !Theme.reducedMotion
                        sourceComponent: Item {
                            objectName:"studioFountain_"+obj.index
                            // Only move the glints. The stone and water stay on the cached layer.
                            // A short glint travels down each jet. Run continuously on focus,
                            // otherwise let the cached water rest between glints.
                            readonly property int tick: Math.max(0,root.ambientTick/125)%60
                            readonly property real phase: use.highlighted || use.selected ? tick%12/12 : Math.min(tick,12)/12
                            Repeater {
                                model:4
                                Rectangle {
                                    required property int index
                                    visible:parent.phase<1
                                    readonly property real t:(parent.phase+(index%2)*.5)%1
                                    x:(index<2?-1:1)*(10+7*t*(2-t))-1.4
                                    y:-37+28*t*t
                                    width:2.8;height:4;radius:1.4;color:"#f5ffff"
                                }
                            }
                        }
                    }
                    Loader {
                        active:obj.kind===46 && obj.inFrame && root.musicPlaying && !root.build
                        sourceComponent:Item {
                            id:equalizer
                            objectName:"studioRadioWave"
                            // A steady level still identifies an active station.
                            // Limit decorative redraws independently of the portrait frame rate.
                            readonly property real beat:motion.activeScene ? root.ambientTick/125%1000*.5 : 0
                            y:obj.mount===2 ? -14 : 0
                            Repeater {
                                model:5
                                Rectangle {
                                    required property int index
                                    width:4;height:5+13*Math.pow(Math.sin(equalizer.beat*1.6+index*2.35),2)
                                    x:index*6-14;y:-42-height;radius:2
                                    color:index%2?"#fff1a6":"#70ffcf"
                                    border.color:"#ad274749"
                                }
                            }
                            Repeater {
                                model:Theme.reducedMotion ? 0 : 2
                                Text {
                                    required property int index
                                    readonly property real t:(equalizer.beat*.13+index*.5)%1
                                    x:(index?1:-1)*(18+7*t)-width/2;y:-52-26*t
                                    text:index?"♪":"♫";color:"#fff8c6";font.bold:true;font.pixelSize:17
                                    style:Text.Outline;styleColor:"#503656";opacity:1-t*t
                                }
                            }
                        }
                    }
                    MouseArea {
                        id:use
                        objectName:"studioUse_"+obj.index
                        readonly property int fixtureIndex:obj.index
                        hoverEnabled:enabled && visible
                        readonly property bool highlighted:enabled && visible && (pressed || containsMouse || activeFocus)
                        onHighlightedChanged:{
                            if(highlighted) interaction.hoverTarget=use
                            else if(interaction.hoverTarget===use) interaction.hoverTarget=null
                        }
                        onPositionChanged:if(highlighted)interaction.hoverTarget=use
                        onPressedChanged:if(pressed)interaction.hoverTarget=use
                        onActiveFocusChanged:if(activeFocus)interaction.hoverTarget=use
                        readonly property string role:root.itemAction(obj.spec)
                        readonly property bool display:role==="display"
                        readonly property bool arcade:role==="arcade"
                        readonly property bool petItem:role==="pet"
                        readonly property bool seat:role==="seat"
                        readonly property bool standingUp:seat && !!root.me.sit && root.me.x===obj.spec[0] && root.me.y===obj.spec[1]
                        readonly property bool selected:interaction.target===use
                        readonly property string actionGlyph:display?"screen":arcade?"game":petItem?"paw":
                            obj.connection?(obj.roomPad?"doors":"receiver"):
                            obj.kind===45?"settings":obj.kind===51?"blueprint":obj.kind===46?"music":obj.kind===12?"image":
                            obj.kind===Art.fixtures.wardrobe?"outfit":obj.kind===0?"furnish":
                            standingUp?"person":obj.kind===10 || obj.kind===Art.fixtures.bed?"sleep":seat?"furnish":"tabletop"
                        width:obj.kind===89?92:obj.kind===10?68:obj.kind===1||obj.kind===102?94:display || obj.kind===51?80:48
                        height:obj.kind===89 || obj.kind===10?72:obj.kind===105?78:obj.kind===36?82:display || obj.kind===51?54:44;x:-width/2;y:petItem?-height/2-8:-height+(display?-5:4)
                        enabled:root.canUseItem(obj.spec,role)
                        cursorShape:enabled?Qt.PointingHandCursor:Qt.ArrowCursor
                        readonly property var itemSpec:obj.spec
                        readonly property string itemKey:JSON.stringify(itemSpec)
                        onItemKeyChanged:{
                            // A reused index must not retain the pointer or focus
                            // of the removed object that occupied it earlier.
                            if(interaction.hoverTarget===use)interaction.hoverTarget=null
                            if(activeFocus)focus=false
                        }
                        activeFocusOnTab:enabled && visible
                        Accessible.ignored:!enabled
                        Accessible.role:Accessible.Button
                        Accessible.name:display?(root.tvActive?qsTranslate("ScreenPanel","Open screen stream"):qsTranslate("Channels","Share screen")):
                            arcade?qsTranslate("ArcadeInfo","Arcade"):petItem?qsTr("Pets")+" · "+Art.icons[obj.kind]:
                            obj.connection?qsTranslate("Channels","Join"):
                            obj.kind===45?qsTranslate("Channels","Reduce motion"):
                            obj.kind===51?qsTranslate("Channels","Open")+" · 📝":obj.kind===46?qsTranslate("Channels","Radio"):
                            obj.kind===12?qsTranslate("Channels","Open")+" · 🖼️":obj.kind===Art.fixtures.wardrobe?qsTranslate("Channels","Appearance"):
                            obj.kind===0 || seat?qsTranslate("Channels","Move")+" · "+(standingUp?"🧍":obj.kind===10 || obj.kind===Art.fixtures.bed?"🛏️":"🪑"):
                            qsTr("Reactions")+" · ☕"
                        Accessible.onPressAction:activate()
                        Keys.onReturnPressed:activate()
                        Keys.onSpacePressed:activate()
                        onClicked:activate()
                        function activate() {
                            if(!enabled || !visible)return
                            if(petItem){
                                root.walkingTo=null
                                root.action("lure",{x:obj.spec[0],y:obj.spec[1]})
                            } else if(obj.kind===0)root.meet(obj.spec)
                            else if(seat)root.interact(obj.spec[0],obj.spec[1],false)
                            else root.approach(use,obj.spec)
                        }
                        // Keep chairs legible as furniture, and signposted doors
                        // as they are. Less obvious devices announce their action.
                        Loader {
                            objectName:"studioActionBadge_"+obj.index
                            active:use.enabled && obj.visible && !obj.connection &&
                                (use.selected || (!!root.idleDeviceBadges[obj.index] && width*scale*scene.scale>=12))
                            visible:active
                            x:use.seat?-1:use.width-width+1;y:0
                            width:22;height:22
                            scale:root.deviceHintScale
                            transformOrigin:use.seat?Item.TopLeft:Item.TopRight
                            sourceComponent:Rectangle {
                                radius:width/2
                                color:use.selected?"#fff0a8":"#f0273548"
                                border.color:use.selected?"#372e42":"#b2f3e7ad";border.width:1
                                Glyph {
                                    anchors.centerIn:parent;width:16;height:16
                                    symbol:use.actionGlyph;color:use.selected?"#293245":"#fff4c0"
                                    Accessible.ignored:true
                                }
                            }
                        }
                        function operate() {
                            if(display) {
                                if(root.tvActive)root.viewerRequested()
                                else root.screenRequested()
                            }
                            else if(obj.kind===9 || obj.kind===97)root.action("mood",{mood:root.me.mood===2?0:2})
                            else if(obj.kind===12){root.selectedPicture=obj.spec;root.tool="picture"}
                            else if(obj.kind===Art.fixtures.wardrobe){root.tool="";root.wardrobeRequested()}
                            else if(obj.kind===51)root.panel("ink")
                            else if(obj.kind===45)root.voice.setMotionMode(Theme.reducedMotion?"off":"on")
                            else if(obj.kind===46)root.radioRequested()
                            else if(obj.connection)obj.useConnection()
                            else if(arcade)root.arcadeRequested(obj.kind===63?"funken":"")
                        }
                    }
                }
            }
        }
        // Visible neighbors use the same world units, without opening additional media streams.
        Repeater {
            model:root.doors.length
            Loader {
                id:preview
                required property int index
                readonly property var gate:root.doors[index]||({x:0,y:0,to:-1})
                readonly property var next:gate.locked?null:root.rooms[gate.to]
                width:gate.w||0;height:gate.h||0
                x:gate.rx||0;y:gate.ry||0
                readonly property bool inFrame: !!next && root.active && !root.build &&
                    root.nearViewport(x,y,width,height)
                // Keep recently clipped edges warm during a turn. Never preload unseen rooms.
                readonly property bool nearEdge: !!next && root.active && !root.build &&
                    root.nearViewport(x-180,y-144,width+360,height+288)
                property bool keepWarm:false
                onInFrameChanged: keepWarm=!inFrame && nearEdge && !!item
                onNearEdgeChanged: if(!nearEdge)keepWarm=false
                onGateChanged: keepWarm=false
                Timer {
                    running:preview.keepWarm && !camera.moving
                    interval:950
                    onTriggered:preview.keepWarm=false
                }
                active:inFrame || (nearEdge && keepWarm)
                visible:inFrame
                z:gate.side===0?-1:0
                sourceComponent:Item {
                    id:neighbor
                    objectName:"studioAdjacent_"+preview.gate.to
                    readonly property var thresholds:Art.connected(root.design,preview.gate.to,"")
                    readonly property var facade:Art.facade(preview.next||{},preview.next?.items||[],
                        thresholds.filter(d=>d.side===0))
                    readonly property bool clock:!!preview.next?.items?.some(v=>v[2]===11)
                    readonly property string layout:JSON.stringify([preview.next,thresholds])
                    clip:true
                    SceneCanvas {
                        anchors.fill:parent
                        readonly property string content:neighbor.layout+root.season+root.dates.festival+root.dark+(neighbor.clock?root.minutes:0)
                        onContentChanged:requestPaint()
                        onPaint:{
                            const q=preview.next
                            if(!q)return
                            const c=getContext("2d");c.reset();Art.floor(c,q,0,neighbor.facade.cuts,neighbor.thresholds,root.season,root.dates.festival)
                            const links=Art.joins(q.items)
                            for(const v of q.items.slice().sort((a,b)=>(a[5]===3?-1:a[1])-(b[5]===3?-1:b[1]))) {
                                if(v[5]===1 && Art.glass(v[2]))continue
                                c.save();c.translate((v[0]+.5)*60,v[5]===1?68:96+v[1]*48)
                                if(v[5]===2){c.translate(0,-28);c.scale(.71,.71)}
                                if(Art.tv(v[2]))c.scale(Art.screenScale(v[2]),v[5]===1 && v[2]===77?1.09:Art.screenScale(v[2]))
                                Art.item(c,v[2],v[3],v[4],root.dark,root.minutes,Art.joinMask(links,v),root.season,v[5]||0)
                                c.restore()
                            }
                        }
                    }
                    FloorLight {layoutRoom:preview.next||{}}
                    Glazing {layout:neighbor.facade;place:preview.gate.to}
                    Rectangle {
                        visible:root.shifting && root.movingRoom && root.adjustment.to===preview.gate.to
                        anchors.fill:parent;z:2;radius:12;color:"#107df5db"
                        border.color:"#84fada";border.width:Math.max(3,3/scene.scale)
                    }
                    Repeater {
                        // Adjacent rooms reuse cached art. They never initiate a download.
                        readonly property string frames:JSON.stringify((preview.next?.items||[]).filter(v=>v[2]===12))
                        model:JSON.parse(frames)
                        Artwork {
                            required property var modelData
                            objectName:"studioAdjacentPicture_"+preview.gate.to
                            motif:modelData[7]||0
                            x:(modelData[0]+.5)*60-40
                            y:(modelData[5]===1?68:96+modelData[1]*48)-57-(modelData[5]===2?28:0)
                            width:80;height:48
                            transform:Scale {origin.x:40;xScale:modelData[4]%2?.68:1}
                        }
                    }
                    Rectangle { anchors.fill:parent; color:"#24111c2b" }
                    Repeater {
                        model:neighbor.thresholds.filter(d=>d.id!==preview.gate.id)
                        Passage {
                            required property var modelData
                            nearRoom:preview.next
                            side:modelData.side;style:modelData.entry||0
                            vault:!!modelData.portal || !!modelData.locked
                            x:side===1?parent.width-width:side===3?0:(modelData.x+.5)*60-width/2
                            y:side%2?96+modelData.y*48-height/2:(side===0?0:parent.height)-18
                        }
                    }
                    Passage {
                        id:returnDoor
                        nearRoom:preview.next
                        side:(preview.gate.side+2)%4;style:preview.gate.entry||0
                        visible:lateral ? preview.gate.ry+(preview.gate.dest?.y||0)*48!==preview.gate.y*48 :
                            preview.gate.rx+(preview.gate.dest?.x||0)*60!==preview.gate.x*60
                        x:lateral?(side===1?parent.width-width:0):(preview.gate.dest?.x+.5)*60-width/2
                        y:lateral?96+preview.gate.dest?.y*48-height/2:(side===0?0:parent.height)-18
                    }
                    MouseArea {
                        anchors.fill:parent;enabled:!root.editingRoom;cursorShape:Qt.PointingHandCursor
                        onClicked:event=>{
                            if(returnDoor.visible && returnDoor.contains(mapToItem(returnDoor,event.x,event.y))){
                                root.walk(preview.gate)
                                return
                            }
                            const x=Math.floor(event.x/60),y=Math.floor((event.y-72)/48)
                            if(y<0 || y>=preview.next.h || !Art.inside(preview.next,x,y))return
                            root.walk(Object.assign({},preview.gate,{landing:{x,y}}))
                        }
                    }
                }
            }
        }
        // An empty frame is scenery until its owner chooses a destination.
        // Never treat it as a route or publish a room for it.
        Repeater {
            model:Art.wallOverrides(root.room).filter(d=>d.material===7 &&
                Art.canOpen(root.room,d.side,d.x,d.y,root.doors))
            Passage {
                id:frameDoor
                required property var modelData
                readonly property int offset:lateral?modelData.y:modelData.x
                objectName:"studioUnlinkedDoor_"+side+"_"+offset
                side:modelData.side;style:1;nearRoom:root.room
                x:(side===1?scene.width:side===3?0:(offset+.5)*60)-width/2
                y:(lateral?96+offset*48:(side===0?0:scene.height)+Art.seamOffset)-height/2
                z:root.build?4000:side===2?1899:y+height/2
                enabled:root.build && root.canEdit && !!root.office.manager
                opacity:enabled?1:.76
                MouseArea {
                    anchors.fill:parent;cursorShape:Qt.PointingHandCursor
                    onClicked:root.addDoor(frameDoor.side,frameDoor.offset)
                }
            }
        }
        Repeater {
            model:root.doors.length
            Item {
                id:gate
                required property int index
                readonly property var spot:root.doors[index] || ({x:0,y:0,name:"",to:-1})
                readonly property bool occupied:root.me.x===spot.x && root.me.y===spot.y
                x:spot.side===1?scene.width-28:spot.side===3?28:(spot.x+.5)*60
                y:spot.side%2?96+spot.y*48:spot.side===0?39:scene.height-39
                z:1900
                Loader {
                    objectName:"studioPartition_"+gate.spot.to
                    active:!root.build && !!gate.spot.glazed && gate.spot.end>gate.spot.start
                    visible:active
                    readonly property bool vertical:gate.spot.side%2===1
                    width:vertical?13:gate.spot.end-gate.spot.start
                    height:vertical?gate.spot.end-gate.spot.start:gate.spot.side===0?68:13
                    x:vertical?(gate.spot.side===1?15:-28):gate.spot.start-gate.x
                    y:vertical?gate.spot.start-gate.y:gate.spot.side===0?-38:8
                    sourceComponent:Item {
                        id:glassWall
                        clip:true
                        Repeater {
                            model:Art.wallSpans(gate.spot.start,gate.spot.end,gate.spot)
                            Rectangle {
                                required property var modelData
                                x:gate.spot.side%2?0:modelData[0]-gate.spot.start
                                y:gate.spot.side%2?modelData[0]-gate.spot.start:0
                                width:gate.spot.side%2?glassWall.width:modelData[1]-modelData[0]
                                height:gate.spot.side%2?modelData[1]-modelData[0]:glassWall.height
                                color:"#5069bec6";border.width:2;border.color:"#bbdef9fb";clip:true
                                Rectangle {
                                    x:parent.width*.3;y:parent.height*.2;width:5;height:Math.max(parent.width,parent.height)
                                    rotation:38;color:"#50ffffff"
                                }
                            }
                        }
                    }
                }
                Passage {
                    id:passage;objectName:"studioPassage_"+gate.spot.to;side:gate.spot.side||0;style:gate.spot.entry||0
                    // The side jamb extends over the arrival tile. Keep people
                    // in front of it and the destination sign above both.
                    parent:scene
                    z:side!==2 && !root.build ? gate.y : gate.z-1
                    vault:!!gate.spot.portal || !!gate.spot.locked
                    nearRoom:root.room
                    farRoom: !root.build && !vault && !!gate.spot.w && !!gate.spot.dest && gate.spot.end>gate.spot.start &&
                        (lateral ? gate.spot.ry+gate.spot.dest.y*48===gate.spot.y*48
                                 : gate.spot.rx+gate.spot.dest.x*60===gate.spot.x*60) ? root.rooms[gate.spot.to] : null
                    lamp:vault?sign.light:"#83efdf"
                    x:(side===1?scene.width:side===3?0:gate.x)-width/2
                    y:(lateral ? gate.y : (side===0?0:scene.height)+Art.seamOffset)-height/2
                    MouseArea {
                        anchors.fill:parent
                        enabled:!root.editingRoom || (root.build && root.office.manager && root.canEdit && (!gate.spot.portal || !!root.office.extended))
                        cursorShape:Qt.PointingHandCursor
                        onClicked:root.build?root.startShift(gate.spot):root.walk(gate.spot)
                    }
                }
                Rectangle {
                    visible:root.shifting && !root.movingRoom && root.adjustment.id===gate.spot.id
                    width:passage.width+12/scene.scale;height:passage.height+12/scene.scale
                    x:-width/2;y:-height/2;radius:12;color:"#157df5db"
                    border.color:"#84fada";border.width:2/scene.scale
                }
                StudioButton {
                    objectName:"studioMoveDoor_"+(gate.spot.id?.startsWith("tree:")?gate.spot.to:gate.spot.id)
                    visible:root.build && editor.mode!=="floor" && !!root.office.manager && root.canEdit && (!gate.spot.portal || !!root.office.extended)
                    scale:1/scene.scale
                    x:-width/2+(gate.spot.side===1?-20:gate.spot.side===3?20:0)*scale
                    y:-height/2+(gate.spot.side===0?10:gate.spot.side===2?-16:0)*scale
                    text:"✥";primary:true
                    Accessible.name:qsTranslate("Channels","Move")+" · "+gate.spot.name
                    onClicked:root.startShift(gate.spot)
                }
                StudioButton {
                    id:sign
                    objectName:"studioDoor_"+(gate.spot.id?.startsWith("tree:")?gate.spot.to:gate.spot.id)
                    readonly property bool portal:!!gate.spot.portal
                    readonly property string destination:portal?gate.spot.to:(root.rooms[gate.spot.to]?.id||"")
                    readonly property string mark:root.doorMark(destination)
                    readonly property color light:root.indicator(destination)
                    readonly property real screenX:scene.x+gate.x*scene.scale
                    scale:Math.max(1,(portal ? .84 : .68)/scene.scale)
                    transformOrigin:Item.Center
                    readonly property real offset:gate.spot.side%2 ? (gate.spot.side===1?-1:1)*(width*scale/2+6) : 0
                    x:-width/2+(Math.max(width*scale*scene.scale/2+5,Math.min(root.width-width*scale*scene.scale/2-5,screenX+offset*scene.scale))-screenX)/scene.scale
                    // The returned position is already known while the portrait is
                    // still arriving. Keep the north sign below its feet throughout.
                    readonly property real belowArrival:Math.max(86,camera.cy-gate.y+16)
                    y:passage.joined && !gate.occupied && !passage.lateral && root.overview && scene.scale<=root.fit*1.25
                        ? passage.y-gate.y+(gate.spot.side===0 ? -40-height*(scale+1)/2 : passage.height+6+height*(scale-1)/2)
                        : gate.spot.side===0 ? (gate.occupied?belowArrival:44)+height*(scale-1)/2 :
                        gate.occupied && gate.spot.side%2 ? 18+height*(scale-1)/2 :
                        -(gate.occupied?138:gate.spot.side===2?18:passage.height/2+4)-height*(scale+1)/2
                    width:Math.min(portal?174:126,implicitWidth+(portal?16:0));implicitHeight:portal?36:28
                    text:mark+"  "+gate.spot.name;font.pixelSize:portal?15:13
                    Accessible.name:gate.spot.name+" · "+(mark==="✓"?qsTranslate("Channels","Access approved"):root.accessLabel(root.doorState(destination)))
                    enabled:!root.office.portalPending || root.office.portalPending===destination
                    background:Rectangle {
                        radius:sign.portal?13:9
                        color:sign.hovered?Theme.raised:Theme.surface
                        border.width:sign.portal || sign.visualFocus?2:0
                        border.color:sign.visualFocus?"#fff1c8":sign.light
                    }
                    contentItem:RowLayout {
                        spacing:5
                        Rectangle {
                            visible:sign.portal || sign.mark!=="✓"
                            Layout.leftMargin:4
                            implicitWidth:sign.portal?24:18;implicitHeight:implicitWidth;radius:12;color:sign.light
                            Text {anchors.centerIn:parent;text:sign.mark;font.pixelSize:17;font.bold:true;color:"#172335"}
                        }
                        Text {
                            Layout.fillWidth:true;Layout.rightMargin:4
                            Layout.leftMargin:sign.portal || sign.mark!=="✓"?0:5
                            text:gate.spot.name;textFormat:Text.PlainText
                            color:Theme.text;elide:Text.ElideRight;font:sign.font;horizontalAlignment:Text.AlignHCenter
                        }
                    }
                    visible:!root.editingRoom
                    onClicked:root.walk(gate.spot)
                }
            }
        }
        // Text-only participants have no avatar position in this channel.
        Item {
            visible:!!root.speech.lobby
            x:visible?camera.cx:0;y:visible?camera.cy:0;z:4200
            SpeechStack {
                key:"lobby"
                offsetY:48
            }
        }
        StudioPets {id:animals;studio:root;clock:motion}
    Component {
        id:reactionBubble
        Label {
            id:bubble
            x:-width-27; y:-54-rise; z:20
            property real rise:0
            font.pixelSize:26; padding:6
            scale:Math.min(1.7,Math.max(1,1/scene.scale))
            background:Rectangle {radius:height/2;color:Theme.surface;border.color:Theme.border}
            transformOrigin:Item.Right
            function show(symbol) {
                life.stop()
                text=symbol
                rise=0;opacity=1
                life.start()
            }
            SequentialAnimation {
                id:life
                NumberAnimation {target:bubble;property:"rise";to:Theme.reducedMotion?0:14;duration:380;easing.type:Easing.OutCubic}
                PauseAnimation {duration:1250}
                NumberAnimation {target:bubble;property:"opacity";to:0;duration:230}
                onFinished:bubble.destroy()
            }
        }
    }
    component OfficeFigure: Item {
        id:figureRoot
        required property var outfit
        required property string avatar
        property string personId:""
        property bool sitting:false
        property bool sleeping:false
        property bool muted:false
        property bool available:true
        property bool animated:false
        property real level:0
        property real phase:-1
        property int heading:2
        property bool resting:false
        readonly property bool speaking:head.speaking
        property alias name:head.name
        readonly property string appearance:JSON.stringify(outfit)+sitting
        // Different residents take different strides, but all footfalls follow
        // displacement along the actual path. The portrait stays upright.
        readonly property real strideLength:96+head.animationSeed%25
        width:74;height:97
        SceneCanvas {
            anchors.fill:parent;visible:!figureRoot.resting
            readonly property string look:figureRoot.appearance
            onLookChanged:requestPaint()
            // Twelve poses per stride. No paint work for the body at rest.
            readonly property int pose:figureRoot.phase<0 ? -1 : Math.floor(figureRoot.phase*6/Math.PI)
            onPoseChanged:requestPaint()
            onPaintDirectionChanged:requestPaint()
            readonly property int paintDirection:pose<0 ? 2 : figureRoot.heading
            onPaint:{
                const c=getContext("2d");c.reset();c.translate(37,86)
                Art.officeBody(c,figureRoot.outfit,figureRoot.sitting,pose*Math.PI/6,
                               paintDirection,figureRoot.strideLength/8)
                if(figureRoot.outfit[4]===15) {
                    c.save();if(figureRoot.sitting)c.translate(0,-8)
                    Art.officeHeadset(c,false);c.restore()
                }
            }
        }
        VoiceAvatar {
            id:head
            objectName:figureRoot.personId?"studioPortrait_"+figureRoot.personId:""
            x:14;y:13-(figureRoot.sitting?8:0);width:46;height:43
            officeHead:true;avatar:figureRoot.avatar;identity:figureRoot.personId
            // Offscreen people and stationary wardrobe samples need no clock updates.
            animationTime:figureRoot.personId && figureRoot.visible && root.active ? root.portraitTime : 0
            animated:figureRoot.animated
            sleeping:figureRoot.sleeping;muted:figureRoot.muted;available:figureRoot.available
            level:figureRoot.level
        }
        SceneCanvas {
            anchors.fill:parent;visible:!figureRoot.resting
            readonly property string look:figureRoot.appearance
            onLookChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset();c.translate(37,86)
                Art.officeCollar(c,figureRoot.outfit,figureRoot.sitting)
                if(figureRoot.outfit[4]===15) {
                    c.save();if(figureRoot.sitting)c.translate(0,-8)
                    Art.officeHeadset(c,true);c.restore()
                }
            }
        }
    }
        SceneMotion.Entities {
            id:roster
            readonly property var ids:root.occupantIds
            onIdsChanged:reconcile(new Map(ids.map(id=>[id,true])))
        }
        Repeater {
            id:actors
            model:roster
            Item {
                id:actor
                property var reaction:null
                readonly property alias tag:nameplate
                required property string unitId
                objectName:"studioActor_"+unitId
                // Portrait loading must not hide a member or disable their actions.
                opacity:root.build && root.editedSeat!==unitId ? .55 : 1
                readonly property var person:root.people[unitId] || ({x:0,y:0})
                readonly property var member:root.memberById[unitId] || ({})
                readonly property var outfit:self ? root.outfit : person.look || Art.defaultLook(unitId)
                readonly property bool self:unitId===root.own
                readonly property real level:member.available && !member.muted ? root.memberLevel(unitId) : 0
                // The portrait already holds speech across short gaps and cancels it on mute.
                readonly property bool talking:figure.speaking
                readonly property bool walking:self?camera.moving:walk.moving
                readonly property bool seated:!!person.sit && !walking
                readonly property bool resting:seated && onBed
                readonly property bool onBed:(self || seated) &&
                    root.room.items.some(v=>!v[5] && (v[2]===10 || v[2]===89) && v[0]===person.x && v[1]===person.y)
                onTalkingChanged: if(self && !talking && !root.network.remoteMode)
                    root.localAwakeUntil=root.network.officeNow()+60*60*1000
                readonly property bool idle:!walking && !talking && (resting || (!!member.sleeping &&
                    (!self || root.network.remoteMode || root.stamp>=root.localAwakeUntil)))
                // Show the occupant without intercepting edits on the selected seat.
                visible:self || root.nearViewport(x-150,y-220,300,340)
                enabled:!root.build
                scale:root.crowded && !self && !talking && !personHit.containsMouse ? .78 : 1
                x:self?camera.cx:walk.cx;y:self?camera.cy:walk.cy
                // Pass in front of devices (y+3) on the same row, never those nearer the camera.
                z:root.speech[unitId] || reaction?3600:y+(walking?3.2:2)+(self?.1:0)
                readonly property var path:self?camera:walk
                SceneMotion.Travel {
                    id:walk
                    clock:motion; speed:scene.walkingSpeed; smooth:true
                    animate:!root.build && actor.visible
                    routeTo:root.room.partitions ? root.routeTo : null
                    destination:actor.self ? Qt.point(0,0) : Qt.point((actor.person.x+.5)*60,72+48*(actor.person.y+.5))
                }
                // Shadows belong to the floor, independently of the gait pose.
                Rectangle {
                    visible:!actor.seated && root.sunPower>.02
                    x:-13;y:-2;width:26;height:18+26*Math.abs(root.sunX);radius:13
                    transformOrigin:Item.Top;rotation:-root.sunX*46
                    opacity:root.sunPower*.62
                    gradient:Gradient {
                        GradientStop {position:0;color:"#8223303d"}
                        GradientStop {position:.55;color:"#4023303d"}
                        GradientStop {position:1;color:"#0023303d"}
                    }
                }
                Rectangle {
                    visible:!actor.seated;x:-20;y:-19;width:40;height:40;radius:20
                    transform:Scale {origin.x:20;origin.y:20;yScale:.23}
                    gradient:Gradient {
                        GradientStop {position:0;color:"#00323b43"}
                        GradientStop {position:.25;color:"#30323b43"}
                        GradientStop {position:.5;color:"#73323b43"}
                        GradientStop {position:.75;color:"#30323b43"}
                        GradientStop {position:1;color:"#00323b43"}
                    }
                }
                Rectangle {
                    objectName:actor.self?"studioArrival":""
                    visible:!actor.seated && actor.self
                    readonly property bool arrived:actor.self && arrivalMark.running && !root.build
                    x:-width/2;y:-height/2-1;width:arrived ? 62 : 52;height:arrived ? 26 : 20;radius:height/2
                    color:arrived ? "#65fff1a3" : "#3dfff5c3"
                    border.width:arrived ? 3 : 2
                    border.color:actor.talking?"#5cffa2":"#fff6b8"
                }
                Loader {
                    objectName:actor.self?"studioTeleport":""
                    active:actor.self && root.arrival<1
                    visible:active;z:2
                    sourceComponent:Transit { progress:root.arrival }
                }
                OfficeFigure {
                    id:figure
                    x:-37;y:resting?-75:-86;width:74;height:97
                    resting:actor.resting
                    objectName:"studioFigure_"+actor.unitId
                    name:actor.member.name||"…"
                    avatar:actor.member.avatarId||actor.member.avatar||"mossling"
                    outfit:actor.outfit;personId:actor.unitId
                    sitting:actor.seated && !resting;sleeping:actor.idle;level:actor.level
                    muted:!!actor.member.muted;available:actor.member.available!==false
                    animated:actor.visible && motion.exposed && root.animatedAvatars
                    phase:actor.walking && visible ? actor.path.walked%strideLength*2*Math.PI/strideLength : -1
                    heading:actor.walking ? Math.round(Math.atan2(actor.path.destination.y-actor.y,
                                                                 actor.path.destination.x-actor.x)*4/Math.PI) : 2
                }
                Text {
                    objectName:"studioAccessory_"+actor.unitId
                    readonly property int hat:actor.outfit[4]
                    readonly property bool glasses:hat===18 || hat>=34
                    visible:hat!==15 && !actor.resting
                    text:hat?Art.hats[hat]:"";font.pixelSize:glasses?21:20
                    x:-width/2;y:(glasses?-54:-71)-height/2-(actor.seated?8:0)
                }
                Rectangle {
                    id:nameplate;objectName:"studioNameplate_"+actor.unitId
                    readonly property bool wanted:root.build || !root.crowded || actor.self ||
                                                  actor.talking || personHit.containsMouse || personHit.activeFocus
                    visible:wanted
                    // Only compare passing labels to the local player. The roster
                    // already assigns separate lanes at the destination.
                    opacity:{
                        if(!visible || actor.self || personHit.activeFocus || !(camera.moving || actor.walking))return 1
                        const top=actor.y+y-camera.cy, bottom=top+height
                        const faceGap=Math.abs(top+height/2+54)-22
                        const own=root.localTag
                        const labelGap=own?Math.max(own.y-bottom,top-own.y-own.height):20
                        if(faceGap>=20 && labelGap>=20)return 1
                        const left=actor.x+x-camera.cx, right=left+width
                        const face=Math.max(faceGap,left-12,-12-right)
                        const label=labelGap>=20?20:Math.max(labelGap,own.x-right,left-own.x-own.width)
                        return Math.max(0,Math.min(20,face,label)/20)
                    }
                    enabled:opacity>.5
                    MouseArea {anchors.fill:parent;enabled:!!actor.member.id;cursorShape:Qt.PointingHandCursor
                        acceptedButtons:Qt.LeftButton|Qt.RightButton
                        onClicked:event=>root.memberRequested(actor.member,event.button===Qt.RightButton)}
                    readonly property int above:root.labelsAbove[actor.unitId]||0
                    width:labels.width+14;height:24
                    x:{
                        const centre=-width/2
                        if(!visible)return centre
                        // Keep the label and its tap target inside the lateral doorpost.
                        const p=actor.person
                        if((p.x===0 || p.x===root.room.w-1) &&
                           root.doors.some(d=>d.side%2 && d.x===p.x && d.y===p.y))
                            return p.x===0?Math.max(centre,-18):Math.min(centre,18-width)
                        if(inFront && !overDevice)
                            return actor.x*scene.scale+scene.x>root.frameWidth/2 ? -42-width : 42
                        if(actor.walking || inFront)return centre
                        for(const v of root.consoles) {
                            if(actor.person.y-v[1]!==1)continue
                            const side=actor.person.x-v[0]
                            if(side===1)return Math.max(centre,-30)
                            if(side===-1)return Math.min(centre,30-width)
                        }
                        return centre
                    }
                    readonly property bool inFront:visible && !actor.walking && root.consoles.some(v=>
                        v[0]===actor.person.x && v[1]+1===actor.person.y)
                    // Use the gap below the sign, or move sideways in a shallow chat viewport.
                    readonly property bool overDevice:inFront && scene.y+(actor.y-130-height)*scene.scale>=0
                    y:(overDevice?-130:actor.person.look?.[4]?-81:-71)-height-(actor.seated?8:0)-above*35
                    // The local tag stays light, including while its owner speaks or rests.
                    readonly property color ink:actor.self ? "#202737" : "white"
                    color:actor.self ? "#fff2bf" : actor.talking ? "#155543" : actor.idle ? "#d94c525a" : "#de263645"
                    radius:height/2
                    border.width:actor.talking || actor.self?1.5:0
                    border.color:actor.self ? "#42352c" : "#70ffc0"
                    Row {
                        id:labels;anchors.centerIn:parent;spacing:4;height:parent.height
                        Glyph {
                            objectName:"studioSpeaking_"+actor.unitId
                            width:17;height:17;anchors.verticalCenter:parent.verticalCenter
                            visible:actor.talking;symbol:"speech";color:actor.self?"#105343":"#b6ffdc"
                            description:qsTranslate("VoiceAvatar","Speaking")
                        }
                        Glyph { width:15;height:15;anchors.verticalCenter:parent.verticalCenter;visible:root.build;symbol:"lock";color:nameplate.ink }
                        Glyph { width:15;height:15;anchors.verticalCenter:parent.verticalCenter;visible:!!actor.member.muted;symbol:"mute";color:nameplate.ink
                            objectName:"studioMuted_"+actor.unitId;description:qsTranslate("VoiceAvatar","Muted") }
                        Glyph { width:15;height:15;anchors.verticalCenter:parent.verticalCenter;visible:!!actor.member.deafened;symbol:"deafen";color:nameplate.ink
                            objectName:"studioDeafened_"+actor.unitId;description:qsTranslate("VoiceAvatar","Deafened") }
                        Glyph { width:18;height:18;anchors.verticalCenter:parent.verticalCenter;visible:!!actor.member.playing;symbol:"game";color:actor.self?nameplate.ink:"#a1ffed"
                            objectName:"studioPlaying_"+actor.unitId;description:qsTranslate("ArcadeInfo","Arcade") }
                        Text {width:Math.min(138,implicitWidth);elide:Text.ElideMiddle;textFormat:Text.PlainText;font.pixelSize:13;font.bold:true
                            anchors.verticalCenter:parent.verticalCenter;color:nameplate.ink;text:actor.member.name||"…" }
                        Text {objectName:"studioRest_"+actor.unitId;visible:actor.idle;text:"zZ";font.pixelSize:12;font.bold:true;color:actor.self?nameplate.ink:"#c4daff"
                            anchors.verticalCenter:parent.verticalCenter}
                    }
                }
                MouseArea {
                    id:personHit;hoverEnabled:root.crowded
                    objectName:"studioPerson_"+actor.unitId
                    enabled:!root.editingRoom && !!actor.member.id
                    x:-23;y:-67;width:46;height:actor.resting?34:66
                    cursorShape:Qt.PointingHandCursor
                    acceptedButtons:Qt.LeftButton|Qt.RightButton
                    activeFocusOnTab:true
                    Accessible.role:Accessible.Button
                    Accessible.name:actor.member.name||""
                    function activate(contextMenu) {
                        if(!actor.self || contextMenu)root.memberRequested(actor.member,contextMenu)
                        else if(actor.onBed && !actor.walking)root.interact(actor.person.x,actor.person.y,false)
                        else root.panel("mood")
                    }
                    Accessible.onPressAction:activate(false)
                    Keys.onReturnPressed:activate(false)
                    Keys.onSpacePressed:activate(false)
                    onClicked:event=>{
                        // A person just south of a door visually overlaps the threshold.
                        if(event.button===Qt.LeftButton && root.room.partitions) {
                            const p=mapToItem(floorHit,event.x,event.y)
                            if(floorHit.crossDoor(p.x,p.y))return
                        }
                        activate(event.button===Qt.RightButton)
                    }
                }
                Label {
                    objectName:"studioFocus_"+actor.unitId
                    readonly property bool focusZone:actor.self?root.focused:root.room.items.some(v=>v[2]===98 && v[0]===actor.person.x && v[1]===actor.person.y)
                    visible:!root.build && (focusZone || !!actor.person.mood)
                    x:16;y:-65;font.pixelSize:actor.person.mood===7?12:24;font.bold:true
                    color:"white";text:actor.person.mood?Art.moods[actor.person.mood]:focusZone?Art.moods[3]:"";padding:3
                    background:Rectangle {visible:actor.person.mood===7;radius:7;color:"#604771"}
                }
                SpeechStack {
                    key:actor.unitId
                    offsetY:nameplate.y-4
                    speaker:actor.member.name||""
                }
            }
        }
    }
    // A neighbor's floor canvas can take one polish pass to render after
    // changing origins. Keep the final authorized frame until then.
    Image {
        id:crossing
        anchors.fill:parent;z:8000;cache:false
        property var frame:null
        property var onward:null
        property string target:""
        visible:!!frame && root.office.host===target
        source:frame?frame.url:""
        function clear() {uncover.stop();frame=null;onward=null;target="";opacity=1}
        SequentialAnimation {
            id:uncover
            PauseAnimation {duration:Theme.reducedMotion?0:24}
            ScriptAction {script:root.cue("door")}
            NumberAnimation {target:crossing;property:"opacity";to:0;duration:Theme.reducedMotion?0:85;easing.type:Easing.InOutSine}
            ScriptAction {script:crossing.clear()}
        }
    }
    onDoorWalkChanged:if(!doorWalk && !uncover.running)crossing.clear()
    Item {
        id:voiceStrip;enabled:false;x:8;y:51;width:root.frameWidth-16;height:root.frameHeight-y
    }
    StudioBuilder {
        id:editor;studio:root;visible:root.build
        onPlaced:{problem.stop();ack.restart()}
        onColumnChanged:ack.stop()
        onRowChanged:ack.stop()
        onSurfaceChanged:ack.stop()
        onPlacingChanged:if(placing)ack.stop()
    }
    Rectangle {
        id:travel
        property var intent:null
        readonly property bool waiting:!!intent?.waiting
        readonly property bool returning:!!intent?.returning
        readonly property string target:intent?.to||""
        readonly property bool valid:!!intent && intent.source===root.office.host &&
            (waiting ? root.office.portalPending===target : returning ?
             !!root.office.canReturn && !root.office.portalPending :
             intent.pad ? !root.office.portalPending && !!intent.address &&
                 root.room.items.some(v=>v[2]===106 && JSON.stringify(v)===JSON.stringify(intent.pad)) :
             !root.office.portalPending &&
             root.doors.some(d=>d.id===intent.doorId && d.to===target && d.x===root.me.x && d.y===root.me.y) &&
             (root.office.externalPortals?.[intent.doorId]||"")===intent.address)
        onValidChanged:if(!valid)intent=null
        function ask(door) {
            intent={to:door?.to||"",doorId:door?.id||"",source:root.office.host,returning:!door,waiting:!!root.office.portalPending,
                    name:door?.name||root.office.returnName,address:root.office.externalPortals?.[door?.id]||""}
        }
        visible:valid;z:4;radius:15;color:Theme.surface;border.color:Theme.border
        width:Math.min(root.width-14,400);height:Math.max(58,journey.implicitHeight+18)
        anchors.bottom:parent.bottom;anchors.bottomMargin:7+root.toolbarInset;anchors.horizontalCenter:parent.horizontalCenter
        RowLayout {
            anchors.fill:parent;anchors.margins:7;spacing:6
            StudioButton {
                objectName:"studioStay";glyph:"close";Accessible.name:qsTranslate("Channels","Close")
                onClicked:travel.intent=null
            }
            ColumnLayout {
                id:journey;Layout.fillWidth:true;spacing:2
                Label {
                    Layout.fillWidth:true;elide:Text.ElideMiddle;textFormat:Text.PlainText
                    text:root.office.name||root.title;color:Theme.muted;font.pixelSize:12
                }
                Label {
                    Layout.fillWidth:true;textFormat:Text.PlainText;wrapMode:Text.WrapAnywhere
                    text:(travel.waiting?"◷  ":"→  ")+(travel.intent?.name||"")+" ?"
                    color:Theme.text;font.bold:true;font.pixelSize:14
                }
                StudioButton {
                    id: endpointToggle
                    objectName:"studioShowEndpoint"
                    visible:root.showAddresses && !!travel.intent?.address && !travel.waiting
                    glyph:picked?"eyeOff":"eye";Accessible.name:qsTranslate("Channels","Show address")
                    picked:false
                    onVisibleChanged:if(!visible)picked=false
                    onClicked:picked=!picked
                    Connections {
                        target:travel
                        function onIntentChanged(){endpointToggle.picked=false}
                    }
                }
                Label {
                    objectName:"studioEndpoint";visible:endpointToggle.visible && endpointToggle.picked
                    Layout.fillWidth:true;textFormat:Text.PlainText;wrapMode:Text.WrapAnywhere
                    text:visible?travel.intent?.address||"":"";color:Theme.text;font.pixelSize:12
                }
            }
            StudioButton {
                objectName:"studioCancelPortal";visible:travel.waiting
                text:qsTranslate("Channels","Cancel")
                onClicked:{travel.intent=null;root.action("cancelPortal",{})}
            }
            StudioButton {
                objectName:"studioCross";visible:!travel.waiting;enabled:travel.valid;primary:true
                glyph:"check";Accessible.name:qsTranslate("Channels","Join")+" · "+(travel.intent?.name||"")
                onClicked:{
                    const request=travel.intent.pad?{op:"jump",room:root.at,pad:travel.intent.pad,
                        channel:travel.target,address:travel.intent.address}:travel.returning?{op:"return"}:{op:"cross",to:travel.target,doorId:travel.intent.doorId,address:travel.intent.address}
                    travel.intent=null
                    root.channelRequested(request)
                }
            }
        }
    }
    Loader {
        id:planLoader
        anchors.fill:parent;z:8000
        active:root.tool==="map"
        sourceComponent:Rectangle {
            id:plan
            color:Theme.surface; radius:10;focus:true
            Keys.onEscapePressed:root.tool=""
            readonly property var boxes:Art.floorPlan(root.rooms)
            readonly property real minX:Math.min(0,...boxes.map(b=>b.x))
            readonly property real minY:Math.min(0,...boxes.map(b=>b.y))
            readonly property real spanX:Math.max(1,...boxes.map(b=>b.x+b.w))-minX
            readonly property real spanY:Math.max(1,...boxes.map(b=>b.y+b.h))-minY
            readonly property real ratio:Math.max(.137,Math.min(.34,(page.width-6)/spanX,(page.height-6)/spanY))
            readonly property string query:search.text.trim().replace(/^@/,"").toLowerCase()
            readonly property var matches: {
                if(!query)return []
                return root.rooms.map((r,i)=>i).filter(i=>root.rooms[i].w && ((root.rooms[i].name||qsTranslate("ArcadePane","Lobby")).toLowerCase().includes(query)
                    || (i===root.at && root.members.some(m=>m.name?.toLowerCase().includes(query)))))
            }
            readonly property var target:boxes.find(b=>b.index===(query && matches.length?matches[0]:root.at))
            onQueryChanged:refocus.restart()
            Timer {id:refocus;interval:0;onTriggered:page.frame(false)}

            MouseArea { anchors.fill:parent; onWheel:event=>event.accepted=true }
            RowLayout {
                id:bar;anchors.top:parent.top;anchors.left:parent.left;anchors.right:parent.right;anchors.margins:10
                spacing:8
                Glyph {symbol:"map";color:Theme.accent;Layout.leftMargin:4}
                Label {text:qsTr("Rooms");color:Theme.text;font.bold:true;visible:plan.width>520}
                Item {Layout.fillWidth:true;visible:plan.width>520}
                TextField {
                    id:search;objectName:"mapSearch";Layout.preferredWidth:260;Layout.fillWidth:plan.width<=520;Layout.minimumWidth:48
                    color:Theme.text;placeholderText:qsTr("Rooms")+"  /  @";placeholderTextColor:Theme.muted;font.pixelSize:14
                    leftPadding:34;rightPadding:32;maximumLength:128;selectByMouse:true
                    Accessible.name:qsTr("Rooms")
                    background:Rectangle {radius:10;color:Theme.input;border.color:search.activeFocus?Theme.accent:Theme.border;implicitHeight:38}
                    Glyph {anchors.verticalCenter:parent.verticalCenter;x:9;symbol:"search";color:Theme.muted}
                    StudioButton {anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;visible:search.length>0;
                        quiet:true;glyph:"close";width:32;height:32;Accessible.name:qsTranslate("Channels","Close");onClicked:search.clear()}
                }
                StudioButton {
                    objectName:"zoomMap";glyph:page.enlarged?"fit":"magnify"
                    Accessible.name:page.enlarged?qsTranslate("GamePane","Fit to screen"):qsTranslate("GamePane","Zoom in")
                    onClicked:page.toggle()
                }
                StudioButton {objectName:"closeMap";glyph:"close";Accessible.name:qsTranslate("Channels","Close");onClicked:root.tool=""}
            }
            ArcadeViewport {
                id:page
                gameId:"office"
                anchors {top:bar.bottom;left:parent.left;right:parent.right;bottom:parent.bottom;margins:8}
                mapWidth:plan.spanX*plan.ratio;mapHeight:plan.spanY*plan.ratio
                home:plan.target ? Qt.point((plan.target.x+plan.target.w/2-plan.minX)/plan.spanX,
                                            (plan.target.y+plan.target.h/2-plan.minY)/plan.spanY) : Qt.point(.5,.5)
                onHomeChanged: if(!manualView)refocus.restart()
                ArcadeViewport.Surface {
                    camera:page
                    Repeater {
                        model:plan.boxes
                        Rectangle {
                            required property var modelData
                            readonly property var other:plan.boxes.find(b=>b.index===root.rooms[modelData.index]?.parent)||modelData
                            readonly property real dx:other.x+other.w/2-modelData.x-modelData.w/2
                            readonly property real dy:other.y+other.h/2-modelData.y-modelData.h/2
                            x:(modelData.x+modelData.w/2-plan.minX)*plan.ratio
                            y:(modelData.y+modelData.h/2-plan.minY)*plan.ratio-height/2
                            width:Math.hypot(dx,dy)*plan.ratio;height:5;color:Theme.border
                            transformOrigin:Item.Left;rotation:Math.atan2(dy,dx)*180/Math.PI
                        }
                    }
                    Repeater {
                        model:plan.boxes
                        Button {
                            id:node
                            readonly property int roomIndex:modelData.index
                            required property var modelData
                            objectName:"mapRoom_"+roomIndex
                            readonly property var space:root.rooms[roomIndex]||({})
                            readonly property var ids:here?Object.keys(root.people):[]
                            readonly property bool here:roomIndex===root.at
                            readonly property bool speaking:here && ids.some(id=>!root.memberById[id]?.muted && root.memberLevel(id)>.001)
                            readonly property bool broadcast:here && root.tvActive && !!space.items?.some(v=>Art.tv(v[2]))
                            readonly property color accent:here?Theme.accent:Qt.lighter(Art.paints[(roomIndex*5+2)%8],Theme.dark?1.2:.78)
                            readonly property bool large:height>98 && width>118
                            readonly property bool themed:height>=60 && width>=70
                            enabled:!plan.query || plan.matches.includes(roomIndex)
                            opacity:enabled?1:.32
                            x:(modelData.x-plan.minX)*plan.ratio+5;y:(modelData.y-plan.minY)*plan.ratio+5
                            width:modelData.w*plan.ratio-10;height:modelData.h*plan.ratio-10
                            padding:3;hoverEnabled:true
                            text:space.name||qsTranslate("ArcadePane","Lobby")
                            Accessible.name:text+" · "+qsTranslate("Channels","Show all %1 members").arg(ids.length)
                            Accessible.checked:here
                            ToolTip.visible:hovered && label.truncated;ToolTip.text:text;ToolTip.delay:350
                            background:Rectangle {
                                color:Qt.tint(Theme.surface,Qt.rgba(node.accent.r,node.accent.g,node.accent.b,
                                    node.pressed ? .42 : node.hovered || node.here ? .22 : .09))
                                border.width:node.visualFocus || node.here || node.speaking?3:1
                                border.color:node.speaking?Theme.text:node.accent;radius:12
                            }
                            contentItem:Item {
                                Column {
                                width:parent.width;anchors.centerIn:parent;spacing:node.large?6:1
                                Text { visible:node.themed;anchors.horizontalCenter:parent.horizontalCenter;text:Art.themes[node.space.theme]||"⌂";color:Theme.text;font.pixelSize:node.large?26:16 }
                                Text {
                                    id:label;width:parent.width-6;anchors.horizontalCenter:parent.horizontalCenter
                                    text:node.text;textFormat:Text.PlainText;elide:Text.ElideRight;font.bold:true
                                    font.pixelSize:node.large?Theme.fontSize(16):12;minimumPixelSize:10;fontSizeMode:Text.HorizontalFit;color:Theme.text;horizontalAlignment:Text.AlignHCenter
                                }
                                Row {
                                    anchors.horizontalCenter:parent.horizontalCenter;spacing:4
                                    Glyph {visible:node.here;symbol:"home";color:node.accent;width:15;height:15}
                                    Text {text:node.here?node.ids.length:root.doorMark(node.space.id);color:node.accent;font.pixelSize:12;font.bold:true}
                                    Glyph {visible:node.broadcast;width:14;height:14;symbol:"screen";color:Theme.text}
                                    Glyph {visible:node.here && root.musicPlaying;width:14;height:14;symbol:"music";color:Theme.text}
                                }
                                }
                            }
                            onClicked: {
                                root.tool=""
                                if(!here) {
                                    const gate=root.doors.find(d=>!d.portal && d.to===roomIndex)
                                    if(gate)root.walk(gate)
                                    else {
                                        root.jumpTarget=roomIndex
                                        root.action("jump",{to:roomIndex,x:Math.floor(space.w/2),y:Math.floor(space.h/2)})
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Label {
                visible:plan.query && !plan.matches.length
                anchors.centerIn:parent;padding:12;text:qsTranslate("Channels","No matches");color:Theme.text
                background:Rectangle{color:Theme.surface;radius:10}
            }
        }
    }
    // At an external threshold the previous host's room is already gone.
    // Use the destination's name rather than retaining a picture of that room.
    Label {
        id:arrivalTitle
        anchors.centerIn:parent
        visible:!background.presented && !!root.office.canReturn
        width:Math.max(0,parent.width-36)
        text:visible ? root.office.name || root.title : ""
        textFormat:Text.PlainText
        font.bold:true; font.pixelSize:20; color:"#fff4dc"
        horizontalAlignment:Text.AlignHCenter; elide:Text.ElideRight
    }
    Rectangle {
        id:tools;objectName:"studioTools"
        readonly property bool inEditor:!!root.editorSlot && !root.build
        parent:inEditor ? root.editorSlot : root
        visible:!arrivalTitle.visible && !root.inspector && !planLoader.active && root.tool!=="ink" && !root.build && !travel.visible
        anchors.bottom:parent.bottom;anchors.bottomMargin:inEditor?0:6+root.toolbarInset;anchors.horizontalCenter:parent.horizontalCenter
        color:Theme.surface;radius:inEditor?0:root.tool?Theme.panelRadius:height/2
        border.color:Theme.border;border.width:root.tool && !inEditor?1:0
        width:inEditor?parent.width:Math.min(root.width-10,root.tool?400:buttons.implicitWidth+16)
        height:inEditor?parent.height:buttons.height+10+(root.tool?tray.height+6:0)
        Row {
            id:buttons;visible:!root.shifting;height:visible?implicitHeight:0;spacing:3;y:5;anchors.horizontalCenter:parent.horizontalCenter
            readonly property int count:visibleChildren.filter(b=>b instanceof StudioButton).length
            readonly property real available:tools.inEditor ? tools.parent.width : root.tool ? Math.min(400,root.width-10) : root.width-10
            readonly property real keyWidth:Math.max(1,Math.min(46,Math.floor((available-12)/Math.max(1,count))-spacing))
            component ToolKey:StudioButton {
                width:buttons.keyWidth; height:42; quiet:true
                font.pixelSize:21
            }
            Repeater {
                model:3
                ToolKey {
                    required property int index
                    objectName:"studioQuick_"+index
                    visible:!root.editingRoom && (!root.tool || root.tool==="mood" || root.tool==="status")
                    text:Art.moods[root.quick[index]]||""
                    Accessible.name:qsTr("Reactions")+" · "+text
                    onClicked:root.react(root.quick[index])
                }
            }
            ToolKey {
                objectName:"studio_mood"
                visible:!root.editingRoom
                glyph:"expression";picked:root.tool==="mood"
                Accessible.name:qsTr("Reactions")
                onClicked:root.panel("mood")
                Rectangle {
                    anchors.centerIn:parent;anchors.horizontalCenterOffset:9;anchors.verticalCenterOffset:-7
                    height:13;width:13;radius:7;color:Theme.surface
                    Glyph {anchors.fill:parent;symbol:"plus";color:Theme.text}
                }
            }
            ToolKey {
                objectName:"studio_status"
                visible:!root.editingRoom
                text:Art.moods[root.mood||12]
                font.pixelSize:root.mood===7?12:19
                picked:root.tool==="status" || !!root.mood
                Accessible.name:"✋ · AFK · 🤒"
                onClicked:root.panel("status")
            }
            Repeater {
                model:["pets","build"]
                ToolKey {
                    required property int index
                    required property string modelData
                    visible:!root.editingRoom && (index===0?root.canManagePets:(root.canDismantle || root.canRemoveRoom || root.linksAllowed) && !root.buildInSidebar)
                    glyph:index===0?"paw":root.canEdit?"hammer":"erase"
                    Accessible.name:index===0?qsTr("Pets"):root.canEdit?qsTr("Objects"):qsTranslate("Channels","Remove")
                    objectName:"studio_"+modelData
                    picked:root.tool===modelData
                    onClicked:root.panel(modelData)
                }
            }
            ToolKey {
                objectName:"studioReturn"
                visible:!root.editingRoom && !!root.office.canReturn && !root.office.portalPending
                text:"↩";font.pixelSize:21;quiet:true
                Accessible.name:qsTr("Back")+" · "+(root.office.returnName||"")
                onClicked:{root.tool="";travel.ask(null)}
            }
            ToolKey {
                objectName:"studioReturnLobby";visible:!root.editingRoom && !!root.office.canReturnLobby && !root.office.portalPending
                text:"⌂";font.pixelSize:21;quiet:true
                Accessible.name:qsTranslate("ArcadePane","Lobby")
                onClicked:root.action("returnLobby",{})
            }
            ToolKey {
                visible:root.sharingHere && root.canShare
                objectName:"studioStopShare";quiet:true
                Accessible.name:qsTranslate("Channels","Stop sharing")
                contentItem:Glyph {symbol:"stop";color:Theme.danger}
                onClicked:root.screenRequested()
            }
            ToolKey {
                visible:root.tool==="rooms" || root.tool==="links"
                glyph:"hammer";text:qsTr("Objects");quiet:true
                onClicked:root.tool="build"
            }
            ToolKey {
                objectName:"studioCloseTray";visible:!!root.tool;quiet:true
                implicitWidth:36;implicitHeight:42;glyph:"close"
                Accessible.name:qsTranslate("Channels","Close")
                onClicked:root.tool=""
            }
        }
        Flickable {
            id:tray
            y:buttons.height+10;x:7;width:parent.width-14
            visible:!!root.tool;clip:true;boundsBehavior:Flickable.StopAtBounds
            height:tools.inEditor?Math.max(0,tools.height-y-6):Math.max(0,Math.min(root.availableHeight-110,242,contentHeight))
            contentHeight:fields.implicitHeight
            onVisibleChanged:contentY=0
            Connections {target:root;function onToolChanged(){tray.contentY=0}}
            ScrollBar.vertical:ScrollBar{}
            ColumnLayout {
                id:fields;width:tray.width;spacing:8
                RowLayout {
                    id:styles
                    visible:root.canEdit && ((root.shifting && !root.adjustment.portal) ||
                            (root.tool==="links" && !!root.doorPlan) ||
                            (root.tool==="rooms" && root.create && !root.doorPlan))
                    Layout.fillWidth:true;spacing:4
                    Repeater {
                        model:styles.visible?5:0
                        StudioButton {
                            id:option
                            required property int index
                            objectName:"studioEntry_"+index
                            Layout.fillWidth:true;Layout.minimumWidth:30;implicitHeight:52
                            Accessible.name:qsTranslate("Channels","Appearance")+" · "+(index+1)
                            picked:(root.shifting?root.adjustment.entry:root.styleChoice[3])===index
                            onClicked:{
                                if(root.shifting)root.adjustment=Object.assign({},root.adjustment,{entry:index})
                                else root.style(3,index)
                            }
                            Passage { anchors.centerIn:parent;side:0;style:option.index;scale:Math.min(.55,(parent.width-6)/86) }
                        }
                    }
                }
                ColumnLayout {
                    visible:root.shifting;Layout.fillWidth:true;spacing:6
                    RowLayout {
                        Layout.fillWidth:true
                        StudioButton {
                            objectName:"studioShiftCancel";text:"✕";Accessible.name:qsTranslate("Channels","Cancel")
                            onClicked:root.tool=""
                        }
                        Label {
                            Layout.fillWidth:true;Layout.minimumWidth:0;horizontalAlignment:Text.AlignHCenter
                            text:root.adjustment?.name||"";color:Theme.text;textFormat:Text.PlainText
                            elide:Text.ElideRight;font.bold:true
                        }
                        StudioButton {
                            objectName:"studioShiftAccess";glyph:"shield"
                            visible:!!root.office.manager && !root.adjustment?.portal
                            Accessible.name:qsTranslate("Channels","Manage member")
                            onClicked:root.channelRequested({op:"access",to:root.adjustment.target})
                        }
                        StudioButton {
                            objectName:"studioShiftUnlink";glyph:"remove"
                            visible:!!root.office.manager
                            Accessible.name:qsTranslate("Channels","Remove")
                            onClicked:{
                                root.action("unlink",{to:root.adjustment.target,doorId:root.adjustment.id})
                                root.tool="build"
                            }
                        }
                        StudioButton {
                            objectName:"studioShiftSave";text:"✓";primary:true
                            Accessible.name:qsTranslate("Channels","Save")
                            onClicked:root.saveShift()
                        }
                    }
                    RowLayout {
                        Layout.fillWidth:true;spacing:4
                        StudioButton {
                            objectName:"studioShiftDoor";glyph:"doors";picked:!root.movingRoom
                            Accessible.name:qsTranslate("Channels","Move")+" · 🚪"
                            onClicked:root.movingRoom=false
                        }
                        StudioButton {
                            objectName:"studioShiftRoom";visible:!root.adjustment?.portal
                            glyph:"home";picked:root.movingRoom
                            Accessible.name:qsTranslate("Channels","Move")+" · "+qsTranslate("Channels","Room")
                            onClicked:root.movingRoom=true
                        }
                        Item {Layout.fillWidth:true}
                        Repeater {
                            model:root.shifting?[-1,1]:[]
                            StudioButton {
                                required property int modelData
                                readonly property var draft:root.nudge(modelData)
                                objectName:modelData<0?"studioShiftMinus":"studioShiftPlus"
                                text:root.adjustment?.side%2?(modelData<0?"↑":"↓"):(modelData<0?"←":"→")
                                Layout.fillWidth:true;enabled:!!draft
                                Accessible.name:qsTranslate("Channels","Move")+" "+text
                                onClicked:root.adjustment=draft
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth:true;spacing:4
                        Repeater {
                            model:root.shifting?4:0
                            StudioButton {
                                required property int index
                                id:wallPick;objectName:"studioEdge_"+index
                                readonly property var draft:root.onWall(index)
                                Layout.fillWidth:true;picked:index===root.adjustment?.side
                                enabled:picked || !!draft
                                Accessible.name:qsTranslate("Channels","Move")+" "+["↑","→","↓","←"][index]
                                onClicked:if(!picked)root.adjustment=draft
                                contentItem:Rectangle {
                                    anchors.centerIn:parent;width:25;height:21;color:"transparent";radius:4
                                    border.color:Theme.border
                                    Rectangle {
                                        width:wallPick.index%2?4:parent.width;height:wallPick.index%2?parent.height:4
                                        x:wallPick.index===1?parent.width-width:0;y:wallPick.index===2?parent.height-height:0
                                        color:Theme.accent;radius:2
                                    }
                                }
                            }
                        }
                    }
                }
                Loader {
                    visible:active;active:root.tool==="picture" && !!root.picture && root.canEdit
                    Layout.alignment:Qt.AlignHCenter;Layout.preferredWidth:Math.min(244,tray.width-14)
                    Layout.preferredHeight:Math.min(142,Math.max(52,root.height-218))
                    sourceComponent:Rectangle {
                        objectName:"studioPicturePreview"
                        color:Art.paints[root.picture?.[3]||0];radius:8
                        Artwork {anchors.fill:parent;anchors.margins:6;motif:root.picture?.[7]||0}
                    }
                }
                RowLayout {
                    visible:root.tool==="picture" && !!root.picture && root.canEdit
                    Layout.alignment:Qt.AlignHCenter;spacing:6
                    StudioButton {text:"‹";objectName:"studioPicturePrev";Accessible.name:qsTr("Previous picture");onClicked:root.choosePicture(-1)}
                    Label {text:((root.picture?.[7]||0)+1)+" / "+root.office.pictureCount;color:Theme.text}
                    StudioButton {text:"›";objectName:"studioPictureNext";Accessible.name:qsTr("Next picture");onClicked:root.choosePicture(1)}
                    StudioButton {text:"⚄";objectName:"studioPictureShuffle";Accessible.name:qsTr("Random picture");onClicked:root.choosePicture(0)}
                    StudioButton {glyph:"close";objectName:"studioPictureClose";Accessible.name:qsTranslate("Channels","Close");onClicked:root.tool=""}
                }
                GridLayout {
                    visible:root.managingPets
                    Layout.fillWidth:true;columnSpacing:3;rowSpacing:4
                    columns:tray.width>=300?8:4
                    Repeater {
                        model:root.managingPets?root.residents.length:0
                        StudioButton {
                            id:slot
                            quiet:true
                            required property int index
                            readonly property int kind:root.residents[index]||0
                            objectName:"studioPetSlot_"+index
                            Layout.fillWidth:true;Layout.preferredWidth:1;implicitHeight:44
                            visible:!!root.office.extended || !!kind;glyph:kind?"":"plus";picked:root.petSlot===index
                            Accessible.name:(kind?Art.pets[kind]:qsTranslate("Channels","Add"))+" · "+(index+1)
                            PetPortrait {anchors.fill:parent;visible:slot.kind>0;kind:slot.kind}
                            onClicked:root.petSlot=index
                        }
                    }
                }
                Rectangle {
                    visible:root.managingPets || root.tool==="mood" || root.tool==="status"
                    Layout.fillWidth:true;implicitHeight:1;color:Theme.border
                }
                Flow {
                    id:choices
                    Layout.fillWidth:true;spacing:4
                    readonly property bool reacting:root.tool==="mood"
                    readonly property bool status:root.tool==="status"
                    readonly property var emojis:status ? root.statuses : reacting ? root.reactions : []
                    readonly property int columns:root.managingPets?6:Math.max(4,Math.floor(width/42))
                    Repeater {
                        model:choices.reacting || choices.status ? choices.emojis.map(i=>Art.moods[i]) : root.managingPets?(root.office.extended?Art.pets:Art.pets.slice(0,1)):0
                        StudioButton {
                            id:option
                            required property int index
                            required property var modelData
                            readonly property int choice:choices.reacting || choices.status ? (choices.emojis[index]||0) : index
                            objectName:"studioPick_"+choice
                            enabled:!root.managingPets || !!root.office.extended || !!root.residents[root.petSlot]
                            implicitWidth:Math.floor((choices.width+choices.spacing)/choices.columns)-choices.spacing
                            implicitHeight:root.managingPets?47:38
                            glyph:root.managingPets && !index?"erase":modelData==="∅"?"close":""
                            text:root.managingPets?"":modelData
                            font.pixelSize:text==="AFK"?12:19
                            Accessible.name:modelData==="∅"?qsTranslate("Channels","Remove"):String(modelData)
                            Loader {
                                anchors.fill:parent
                                active:root.managingPets && option.index>0
                                sourceComponent:PetPortrait {kind:option.index}
                            }
                            picked:choices.status?root.mood===choice:root.managingPets && root.residents[root.petSlot]===index
                            background:Rectangle {
                                radius:10
                                color:option.hovered || option.picked?Theme.raised:Theme.input
                                border.width:option.picked||option.visualFocus?2:0;border.color:Theme.accent
                                Rectangle {
                                    visible:option.picked;anchors.right:parent.right;anchors.top:parent.top
                                    height:15;width:15;radius:8;color:"#ffdc96"
                                    Glyph {anchors.centerIn:parent;symbol:"check";width:13;height:13;color:"#241c38"}
                                }
                            }
                            onClicked:{
                                if(choices.reacting)root.react(choice)
                                else if(choices.status){root.action("mood",{mood:root.mood===choice?0:choice});root.tool=""}
                                else if(root.managingPets) {
                                    root.action("pet",{slot:root.petSlot,kind:index,before:root.residents[root.petSlot]})
                                }
                            }
                        }
                    }
                }
                ColumnLayout {
                    visible:root.tool==="links" && !!root.office.manager
                    Layout.fillWidth:true;spacing:5
                    RowLayout {
                        Layout.fillWidth:true
                        StudioButton {
                            text:"‹";Accessible.name:qsTr("Back");onClicked:root.tool=root.doorPlan?"build":"rooms"
                        }
                        Label {
                            text:(root.doorPlan?["↑ ","→ ","↓ ","← "][root.doorPlan.side]:"")+root.title;textFormat:Text.PlainText
                            Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;color:Theme.text
                        }
                        StudioButton {
                            objectName:"studioInvite";visible:!root.network.remoteMode && !!root.office.extended && root.canEdit;text:"＋  "+qsTranslate("Channels","Invitation");font.pixelSize:13
                            Layout.maximumWidth:tray.width*.5
                            Accessible.name:qsTranslate("Channels","Add room")+" · "+qsTranslate("Channels","Invitation")
                            onClicked:root.invitationRequested(root.doorPlan)
                        }
                    }
                    RowLayout {
                        visible:!!root.doorPlan && root.canAddRoom
                        Layout.fillWidth:true
                        TextField {
                            id:doorName;objectName:"studioDoorName"
                            Layout.fillWidth:true;Layout.minimumWidth:0;maximumLength:32
                            placeholderText:qsTranslate("Channels","New room")
                            Accessible.name:placeholderText;color:Theme.text;placeholderTextColor:Theme.muted
                            background:Rectangle {radius:9;color:Theme.input;border.color:doorName.activeFocus?Theme.accent:Theme.border}
                            onAccepted:if(text.trim() && root.canAddRoom)root.commitRoom(text.trim())
                        }
                        StudioButton {
                            objectName:"studioCreateDoorTarget";glyph:"check";primary:true
                            enabled:!!doorName.text.trim()
                            Accessible.name:qsTranslate("Channels","New room")
                            onClicked:root.commitRoom(doorName.text.trim())
                        }
                    }
                    Repeater {
                        model:root.tool==="links" && root.office.manager && !root.doorPlan?root.doors:[]
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth:true
                            StudioButton {
                                visible:root.canEdit;Layout.fillWidth:true;Layout.minimumWidth:0
                                objectName:"studioMove_"+(modelData.id.startsWith("tree:")?(root.room.parent===modelData.to?root.room.id:root.rooms[modelData.to].id):modelData.id)
                                text:["↑","→","↓","←"][modelData.side]+" "+(1+(modelData.side%2?modelData.y:modelData.x))+"    "+modelData.name
                                Accessible.name:qsTranslate("Channels","Move")+" · "+text
                                onClicked:root.startShift(modelData)
                            }
                            StudioButton {
                                objectName:"studioAccess_"+modelData.id
                                visible:!modelData.portal && !!root.office.manager
                                glyph:"shield";Accessible.name:qsTranslate("Channels","Manage member")+" · "+modelData.name
                                onClicked:root.channelRequested({op:"access",to:root.rooms[modelData.to].id})
                            }
                            StudioButton {
                                objectName:"studioUnlink_"+(modelData.id.startsWith("tree:")?(root.room.parent===modelData.to?root.room.id:root.rooms[modelData.to].id):modelData.id)
                                text:"✕";Accessible.name:qsTranslate("Channels","Remove")+" · "+modelData.name
                                onClicked:{root.action("unlink",{to:modelData.portal?modelData.to:root.rooms[modelData.to].id,doorId:modelData.id});root.tool=""}
                            }
                        }
                    }
                    Repeater {
                        model:root.tool==="links" && root.office.manager && root.canEdit?
                            root.network.officePortalTargets:[]
                        StudioButton {
                            required property var modelData
                            objectName:"studioLink_"+modelData.id
                            text:(modelData.owned?"⌂  ":"↗  ")+modelData.name;font.pixelSize:14
                            Layout.fillWidth:true;Layout.minimumWidth:0
                            picked:false
                            onClicked:{
                                if(modelData.owned) {
                                    root.action("link",{to:modelData.id,entry:root.doorPlan?root.styleChoice[3]:0,side:root.doorPlan?.side??0,door:root.doorPlan?.offset??root.freeDoor()})
                                    root.tool=""
                                }
                                else linkPrompt.confirm(modelData)
                            }
                        }
                    }
                }
                ColumnLayout {
                    visible:root.tool==="rooms";Layout.fillWidth:true
                    RowLayout {
                        Layout.fillWidth:true
                        StudioButton {
                            visible:!!root.doorPlan;text:"‹";Accessible.name:qsTr("Back")
                            onClicked:root.tool="links"
                        }
                        StudioButton {objectName:"studioAddRoom";visible:root.canAddRoom && !root.doorPlan;text:"＋";Accessible.name:qsTranslate("Channels","Add");picked:root.create;onClicked:root.configure(true)}
                        StudioButton {objectName:"studioEditRoom";visible:root.canEdit && !root.doorPlan;text:root.canRestyle?"✎":"🔒";enabled:root.canRestyle;picked:!root.create;onClicked:root.configure(false)}
                        StudioButton {
                            objectName:"studioLinks";visible:root.linksAllowed && !root.doorPlan
                            text:"↗  "+qsTranslate("Channels","Room")
                            Layout.maximumWidth:Math.min(126,tray.width*.42);font.pixelSize:13
                            Accessible.name:qsTranslate("Channels","Invitation")
                            onClicked:root.tool="links"
                        }
                        StudioButton {
                            objectName:"studioDemolish";glyph:"erase";visible:root.canRemoveRoom && !root.create
                            Accessible.name:qsTranslate("Channels","Remove")+" · "+root.title
                            onClicked:root.channelRequested({op:"delete"})
                        }
                        TextField {
                            visible:root.canEdit
                            color:Theme.text;placeholderTextColor:Theme.muted
                            background:Rectangle {radius:9;color:Theme.input;border.color:nameField.activeFocus?Theme.accent:Theme.border}
                            id:nameField;objectName:"studioName";readOnly:!root.office.manager;Layout.fillWidth:true; Layout.minimumWidth:30; maximumLength:32
                            placeholderText:root.create?qsTr("Rooms"):root.title
                            onAccepted:if(text.trim() && (root.create?root.canAddRoom:root.canRestyle))root.commitRoom()
                        }
                        StudioButton {
                            glyph:"check";primary:true;objectName:"studioSave";visible:root.canEdit;enabled:(root.create?root.canAddRoom:root.canRestyle) && nameField.text.trim().length>0
                            Accessible.name:qsTranslate("Channels","Save")
                            onClicked:root.commitRoom()
                        }
                    }
                    RowLayout {
                        visible:root.canEdit && !root.create;Layout.fillWidth:true
                        Text {text:"↔  "+across.value;color:Theme.text;font.bold:true}
                        Slider {id:across;objectName:"studioRoomWidth";from:8;to:36;stepSize:1;snapMode:Slider.SnapAlways;Layout.fillWidth:true;Layout.minimumWidth:25}
                        Text {text:"↕  "+deep.value;color:Theme.text;font.bold:true}
                        Slider {id:deep;objectName:"studioRoomHeight";from:6;to:28;stepSize:1;snapMode:Slider.SnapAlways;Layout.fillWidth:true;Layout.minimumWidth:25}
                    }
                    Flow {
                        Layout.fillWidth:true;spacing:3
                        Repeater {
                            model:root.canEdit && !root.create && root.tool==="rooms"?Art.themes:[]
                            StudioButton {
                                required property int index
                                required property string modelData
                                objectName:"studioTheme_"+index
                                id:collection
                                Accessible.name:modelData
                                implicitWidth:37;implicitHeight:49;picked:root.roomTheme===index
                                contentItem:Column {
                                    spacing:2;topPadding:1
                                    Text {width:parent.width;height:26;horizontalAlignment:Text.AlignHCenter;text:collection.modelData;font.pixelSize:18}
                                    Row {
                                        anchors.horizontalCenter:parent.horizontalCenter
                                        Repeater {
                                            model:Art.colors[collection.index]
                                            Rectangle {required property string modelData;width:9;height:6;color:modelData;radius:2}
                                        }
                                    }
                                }
                                onClicked:{
                                    root.roomTheme=index
                                    const palette=Art.finishes[index]
                                    root.style(0,palette[0]);root.style(1,palette[1])
                                }
                            }
                        }
                    }
                }
                StudioButton {
                    objectName:"studioMap"
                    visible:root.tool==="doors" && root.rooms.filter(r=>!!r.w).length>1
                    glyph:"map";Accessible.name:qsTr("Rooms")
                    onClicked:root.panel("map")
                }
                Flow {
                    visible:root.tool==="doors";Layout.fillWidth:true;spacing:5
                    Repeater {
                        model:root.tool==="doors"?root.doors:[]
                        StudioButton {
                            required property var modelData
                            objectName:"studioGo_"+(modelData.id?.startsWith("tree:")?modelData.to:modelData.id)
                            text:(modelData.portal?root.doorMark(modelData.to):modelData.locked?root.doorMark(root.rooms[modelData.to]?.id):["↑","→","↓","←"][modelData.side])+"  "+modelData.name
                            width:Math.min(tray.width,implicitWidth);font.pixelSize:14
                            enabled:!modelData.portal || !root.office.portalPending || modelData.to===root.office.portalPending
                            onClicked:root.walk(modelData)
                        }
                    }
                }
            }
        }
    }
    Loader {
        anchors.horizontalCenter:parent.horizontalCenter
        y:(root.frameHeight-height)/2
        active:root.tool==="ink" && root.hasPaper
        width:Math.max(1,Math.min(1180,root.frameWidth-12))
        readonly property bool compact:width<710
        readonly property int toolsHeight:compact?91:49
        height:Math.min(width*260/400*(item?.magnification??1)+toolsHeight,Math.max(toolsHeight+1,root.frameHeight-8))
        sourceComponent:Rectangle {
            id:pad
            readonly property real magnification:boardView.zoom
            color:Theme.surface;radius:Theme.controlRadius
            property int pen:0
            property string mode:"pen"
            readonly property bool erasing:mode==="eraser"
            readonly property bool shaping:mode==="line" || mode==="box" || mode==="circle"
            readonly property int used:root.inkPoints.reduce((n,p)=>n+(typeof p==="string"?p.length:1),0)
            readonly property var penNames:[qsTr("Navy"),qsTr("Blue"),qsTr("Red"),
                qsTr("Green"),qsTr("Purple"),qsTr("Orange")]
            function select(tool) {
                caption.visible=false
                mode=mode===tool?"pen":tool
            }
            MouseArea {anchors.fill:parent}
            ArcadeViewport {
                id:boardView
                gameId:"paper";width:pad.width;height:pad.height-pad.parent.toolsHeight
                interactive:pad.mode==="pan" && enlarged
                mapWidth:Math.min(width,height*400/260);mapHeight:mapWidth*260/400
                onEnlargedChanged:if(!enlarged && pad.mode==="pan")pad.select("pen")
                ArcadeViewport.Surface {
                    camera:boardView
                    SketchPaper {
                        id:paper;objectName:"studioPaper"
                        // Rasterize zoomed phone sheets at one extra resolution
                        // step. Panning reuses the texture and coordinates.
                        readonly property int density:boardView.enlarged && boardView.mapWidth<640 ? 2 : 1
                        width:parent.width*density;height:parent.height*density
                        transformOrigin:Item.TopLeft;scale:1/density
                        property var line:[]
                        property int sent:0
                        property point tip:Qt.point(-1,-1)
                        property point sweepStart:Qt.point(-1,-1)
                        penStride:root.catalog.penStride
                        points:line.length ? root.sheet.concat(line) : root.sheet
                        function sample(x,y) {
                            if(pad.erasing || pad.shaping) {
                                tip=Qt.point(Math.round(400*Math.max(0,Math.min(1,x/width))),
                                             Math.round(260*Math.max(0,Math.min(1,y/height))))
                                if(sweepStart.x<0)sweepStart=tip
                                if(pad.shaping) {
                                    const a=sweepStart.x,b=sweepStart.y,dx=tip.x-a,dy=tip.y-b
                                    const path=[]
                                    if(pad.mode==="line") {
                                        if(dx || dy)path.push(-1-a-500*b-pad.pen*penStride,1+tip.x+500*tip.y)
                                    } else if(dx && dy) {
                                        if(pad.mode==="box") {
                                            path.push(1+a+500*b,1+tip.x+500*b,1+tip.x+500*tip.y,1+a+500*tip.y)
                                        } else {
                                            for(let i=0;i<24;i++) {
                                                const t=i*Math.PI/12
                                                path.push(1+Math.round(a+dx*(1+Math.cos(t))/2)+500*Math.round(b+dy*(1+Math.sin(t))/2))
                                            }
                                        }
                                        path.push(path[0])
                                        path[0]=-path[0]-pad.pen*penStride
                                    }
                                    line=path
                                }
                            } else {
                                if(pad.used+line.length>=root.catalog.boardPoints)return
                                const value=samplePoint(x,y,line[line.length-1])
                                if(!value)return
                                if(line.length>=root.catalog.strokePoints) {
                                    line=line.filter((_,i)=>i%2===0 || i===line.length-1)
                                    sent=0
                                }
                                line=line.concat([value<0 ? value-pad.pen*penStride : value])
                            }
                            if(!flush.running)flush.start()
                        }
                        function sendPreview() {
                            if(pad.erasing) {
                                if(tip.x<0)return
                                root.action("eraseInk",{fromX:sweepStart.x,fromY:sweepStart.y,x:tip.x,y:tip.y})
                                sweepStart=tip
                                tip=Qt.point(-1,-1)
                            } else if(pad.shaping) {
                                root.action("previewInk",{offset:0,points:line})
                                sent=line.length
                            } else if(line.length>sent) {
                                root.action("previewInk",{offset:sent,points:line.slice(sent)})
                                sent=line.length
                            }
                        }
                        function finish(cancel) {
                            flush.stop()
                            // Stored strokes require two endpoints. A tap ends where it began.
                            const stroke=pad.mode==="pen" && line.length===1 ? [line[0],-line[0]%penStride] : line
                            if(pad.erasing && !cancel)sendPreview()
                            else if(!cancel && stroke.length>1 && pad.used+stroke.length<=root.catalog.boardPoints)
                                root.action("ink",{points:stroke})
                            else if(sent)root.action("previewInk",{offset:0,points:[]})
                            line=[];sent=0;tip=Qt.point(-1,-1);sweepStart=tip
                        }
                        Timer {id:flush;interval:80;onTriggered:paper.sendPreview()}
                        SketchPaper.Pen {
                            viewport:boardView
                            label:pad.mode==="label"
                            cursorShape:label?Qt.IBeamCursor:Qt.CrossCursor
                            onEndStroke:cancel=>paper.finish(cancel)
                            enabled:pad.mode!=="pan"
                            onSample:(px,py)=>{if(pad.mode!=="label")paper.sample(px,py)}
                            onLiftedChanged:if(lifted && pad.mode!=="label")paper.finish(false)
                            onCanceled:paper.finish(true)
                            onReleased:mouse=>{
                                if(lifted || pad.mode==="label")return
                                paper.sample(mouse.x,mouse.y)
                                paper.finish(false)
                            }
                            onLabelAt:(px,py)=>{
                                caption.origin=Qt.point(Math.round(400*px/width),Math.min(240,Math.round(260*py/height)))
                                caption.clear();caption.visible=true;caption.forceActiveFocus()
                            }
                        }
                    }
                }
            }
            TextField {
                id:caption;objectName:"studioCaption";visible:false
                // A hidden editor can still receive keyboard events in Qt Quick.
                enabled:visible
                property point origin:Qt.point(0,0)
                width:Math.min(260,boardView.width)
                x:Math.max(0,Math.min(boardView.width-width,boardView.insetX+boardView.mapWidth*origin.x*boardView.zoom/400-boardView.contentX))
                y:Math.max(0,Math.min(boardView.height-height,boardView.insetY+boardView.mapHeight*origin.y*boardView.zoom/260-boardView.contentY))
                maximumLength:root.catalog.labelLength
                rightPadding:44
                onAccepted:submit()
                Keys.onEscapePressed:visible=false
                function submit() {
                    const value=text.trim(), w=Math.min(400,value.length*10+8)
                    if(!value || pad.used+2+value.length>root.catalog.boardPoints)return
                    const x=Math.min(origin.x,400-w),y=origin.y
                    root.action("ink",{points:[-1-x-500*y-pad.pen*paper.penStride,1+x+w+500*(y+20),value]})
                    visible=false
                }
                StudioButton {
                    anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                    text:"✓";quiet:true
                    enabled:!!caption.text.trim() && pad.used+caption.text.trim().length+2<=root.catalog.boardPoints
                    onClicked:caption.submit()
                }
            }
            Rectangle {
                y:boardView.height;width:parent.width;height:3;color:Theme.border
                Rectangle {width:parent.width*Math.min(1,(pad.used+paper.line.length)/root.catalog.boardPoints)
                    height:3;color:width>=parent.width ? Theme.danger : Theme.accent}
            }
            RowLayout {
                y:boardView.height+4;height:42;spacing:0
                width:Math.min(pad.parent.compact ? pad.width-6 : pad.width*.405,310)
                x:pad.parent.compact ? (pad.width-width)/2 : tools.x-width
                Repeater {
                    model:paper.pens
                    StudioButton {
                        id:swatch
                        required property int index
                        required property string modelData
                        objectName:"studioPen_"+index
                        Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:36
                        quiet:true; padding:0
                        Accessible.name:pad.penNames[index]
                        Accessible.checked:!pad.erasing && pad.pen===index
                        contentItem:Item {
                            Rectangle {
                                anchors.centerIn:parent;width:Math.min(parent.width-4,25);height:width;radius:width/2
                                color:swatch.modelData
                                Text {anchors.centerIn:parent;text:"✓";font.bold:true;font.pixelSize:15;color:"white"
                                    visible:!pad.erasing && pad.pen===swatch.index}
                            }
                        }
                        onClicked:{pad.pen=index;if(pad.erasing || pad.mode==="pan")pad.select("pen")}
                    }
                }
                Rectangle {implicitWidth:1;implicitHeight:22;color:Theme.border}
                StudioButton {
                    objectName:"studioEraser";glyph:"eraser";text:qsTr("Eraser")
                    quiet:true;Layout.fillWidth:true;Layout.minimumWidth:0;picked:pad.erasing
                    onClicked:pad.select("eraser")
                }
            }
            RowLayout {
                id:tools;anchors.bottom:parent.bottom;anchors.bottomMargin:2
                width:Math.min(pad.parent.compact ? pad.width-6 : pad.width*.59,440)
                x:pad.parent.compact ? (pad.width-width)/2 : (pad.width+Math.min(pad.width*.405,310)-width)/2
                height:42;spacing:0
                Repeater {
                    model:["pen","line","box","circle","label","pan"]
                    StudioButton {
                        required property int index
                        required property string modelData
                        objectName:["studioFreehand","studioLine","studioBox","studioCircle","studioLabel","studioPan"][index]
                        glyph:index<2?modelData:""
                        text:["","","□","○","T","✥"][index];font.pixelSize:21
                        Accessible.name:[qsTr("Pen"),qsTr("Line"),qsTr("Rectangle"),qsTr("Ellipse"),qsTr("Text"),qsTranslate("Channels","Move")][index]
                        quiet:true;Layout.fillWidth:true;Layout.minimumWidth:0
                        enabled:modelData!=="pan" || boardView.enlarged
                        picked:pad.mode===modelData
                        onClicked:pad.select(modelData)
                    }
                }
                StudioButton {
                    objectName:"studioPaperZoom";glyph:boardView.enlarged?"fit":"magnify"
                    text:boardView.enlarged?qsTranslate("GamePane","Fit to screen"):qsTranslate("GamePane","Zoom in")
                    quiet:true;Layout.fillWidth:true;Layout.minimumWidth:0
                    onClicked:boardView.toggle()
                }
                StudioButton {
                    id:undo;objectName:"studioPaperUndo";text:"↶";enabled:!!root.office.rooms?.[root.at]?.mayUndo
                    quiet:true;Layout.fillWidth:true;Layout.minimumWidth:0
                    Accessible.name:qsTr("Undo")
                    onClicked:root.action("undoInk",{})
                    Shortcut {sequences:[StandardKey.Undo];enabled:undo.visible && undo.enabled && !caption.visible;onActivated:undo.clicked()}
                }
                StudioButton {
                    objectName:"studioPaperClear";glyph:"erase";text:qsTranslate("PartyBoard","Clear")
                    quiet:true;destructive:true;Layout.fillWidth:true;Layout.minimumWidth:0
                    visible:!!root.office.manager;enabled:root.inkPoints.length>0
                    onClicked:root.action("ink",{points:[]})
                }
                StudioButton {
                    objectName:"studioPaperClose";glyph:"close";text:qsTranslate("Channels","Close")
                    quiet:true;Layout.fillWidth:true;Layout.minimumWidth:0
                    onClicked:root.tool=""
                }
            }
        }
    }
    Label {
        anchors.centerIn:parent;width:Math.min(parent.width-24,implicitWidth)
        visible:problem.running && !root.editedSeat;color:"white";padding:10;wrapMode:Text.Wrap
        text:qsTr("Check room size, position and permissions")
        background:Rectangle {color:"#953e55";radius:7}
    }
}
