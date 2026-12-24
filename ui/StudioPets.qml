pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "StudioArt.js" as Art

// The host supplies one route per decision. Sample absolute time even after
// joining mid-walk, changing tabs, dropping frames or reducing motion.
Repeater {
    id: colony
    required property var studio
    required property SceneMotion clock
    readonly property bool inMotion: {
        for(let i=0;i<count;++i) {
            const resident=itemAt(i) as Resident
            if(resident?.interpolating)return true
        }
        return false
    }
    model: studio.residents.some(kind=>kind>0) ? studio.residents.length : 0
    readonly property bool canLure: {
        for(let i=0;i<count;++i) {
            const resident=itemAt(i) as Resident
            if(resident?.enabled && !resident.walking)return true
        }
        return false
    }
    delegate: Resident {}
    component Resident: Item {
        id: pet
        required property int index
        objectName:"studioPet_"+index
        readonly property var office:colony.studio
        // An unrelated avatar step must not restart this route.
        readonly property string route:(office.office.trips?.[index]||[]).join(",")
        readonly property var trip:route ? route.split(",").map(Number) : []
        readonly property int kind:trip[0]||0
        readonly property int pace:trip[2]||445
        readonly property bool awake:!!kind && office.active && !office.build
        property double stamp:0
        readonly property real progress:Math.max(0,(stamp-(trip[1]||0))/pace)
        readonly property int step:Math.min(Math.floor(progress),Math.max(0,trip.length-5))
        readonly property int cell:trip[4+step]??0
        readonly property int next:trip[5+step]??cell
        readonly property bool walking:cell!==next
        readonly property bool snoozing:!walking && trip[3]===1
        readonly property bool onLap:inFrame && kind===1 && snoozing && Object.values(office.people).some(
            person=>person.sit && person.room===place && person.x===cx && person.y===cy)
        readonly property int place:Math.floor(cell/1200)
        readonly property int cx:cell%40
        readonly property int cy:Math.floor(cell%1200/40)
        readonly property int nextPlace:Math.floor(next/1200)
        readonly property bool facesLeft:{
            if(walking && dx)return dx<0
            // A late joiner has the same route. Keep the last horizontal
            // step through a vertical leg and at rest, without a new timer.
            for(let i=step+4;i>4;--i) {
                const a=trip[i-1], b=trip[i]
                if(Math.floor(a/1200)!==Math.floor(b/1200))continue
                if(a%40!==b%40)return b%40<a%40
            }
            return false
        }
        readonly property var room:office.rooms[place]
        readonly property var nextDoor:place===office.at ? null : office.doors.find(d=>!d.portal && d.to===place)
        // The two cells of a threshold have different room-local origins.
        readonly property var destination:nextPlace===place ? nextDoor : nextPlace===office.at ? null :
            office.doors.find(d=>!d.portal && d.to===nextPlace)
        readonly property real dx:(destination?.rx||0)-(nextDoor?.rx||0)+(next%40-cx)*60
        readonly property real dy:(destination?.ry||0)-(nextDoor?.ry||0)+(Math.floor(next%1200/40)-cy)*48
        readonly property bool continuous:nextPlace===place || ((nextPlace===office.at || !!destination)
            && (Math.abs(dx)===60 && Math.abs(dy)<=48 || Math.abs(dy)===138 && Math.abs(dx)<=60))
        readonly property real fraction:walking && continuous && !Theme.reducedMotion ? progress-step : 0
        function heightAt(n) {
            const obj=room?.items.find(v=>!v[5] && v[0]===n%40 && v[1]===Math.floor(n%1200/40))?.[2]
            return obj===0?32:[1,5,8,10,50,72,89].includes(obj)?16:obj===100?7:0
        }
        readonly property int lift:heightAt(cell)
        readonly property int landing:walking && nextPlace===place?heightAt(next):lift
        readonly property real arc:walking && (landing || lift) ? 4*fraction*(1-fraction)*Math.max(lift,landing) : 0
        readonly property bool inFrame: awake && !!room && (place===office.at || !!nextDoor) &&
            office.nearViewport((nextDoor?.rx||0)+cx*60-80,(nextDoor?.ry||0)+cy*48-52,220,238)
        visible:inFrame
        enabled:visible && place===office.at
        readonly property bool interpolating:inFrame && walking && colony.clock.activeScene
        readonly property real floorY:(nextDoor?.ry||0)+72+(cy+.5)*48+fraction*dy
        readonly property real hop:interpolating && (kind===3 || kind===10) ? 5*Math.sin(Math.PI*fraction) : 0
        width:48;height:44
        x:(nextDoor?.rx||0)+(cx+.5)*60+fraction*dx-width/2
        y:floorY-height-lift*(1-fraction)-landing*fraction-arc
        z:place!==office.at ? .6 : hearts.running ? 3700 : onLap || (kind===1 && landing && fraction>.55) ? 3601 : floorY+1.5
        function touch(actor) {
            hearts.actor=actor
            hearts.restart();glow.restart()
            if(actor===office.own)office.cue(kind===1?"purr":kind===4?"cloth":"chirp")
        }
        function sample() {
            if(!awake)return
            const now=office.network.officeNow(), end=trip[1]+(trip.length-5)*pace
            stamp=now
            if(trip[3]===2 && now>=end && now<end+1400 && hearts.arrival!==end && visible) {
                hearts.arrival=end
                touch("")
            }
        }
        Component.onCompleted:sample()
        onTripChanged:if(awake)sample()
        onAwakeChanged:if(awake)sample()
        onKindChanged:hearts.stop()
        Connections {
            target:pet.office.network
            function onOfficeClockChanged(){pet.sample()}
            function onOfficePetTouched(host,slot,actor) {
                if(pet.visible && slot===pet.index && host===pet.office.office.host)pet.touch(actor)
            }
        }
        Connections {
            target:colony.clock
            enabled:pet.interpolating
            function onPetTimeChanged(){pet.sample()}
        }
        Connections {
            target:pet.office
            function onAtChanged(){pet.sample()}
        }
        Timer {
            // Outside the local rooms, wake only at a possible re-entry.
            readonly property int wakeStep: {
                if(!pet.awake || !pet.walking || pet.interpolating)return -1
                if(pet.place===pet.office.at || pet.nextDoor)return pet.step+1
                for(let i=pet.step+1;i<pet.trip.length-4;++i) {
                    const room=Math.floor(pet.trip[i+4]/1200)
                    if(room===pet.office.at || pet.office.doors.some(d=>!d.portal && d.to===room))return i
                }
                return -1
            }
            running:wakeStep>=0
            repeat:true;interval:Math.max(1,Math.ceil(pet.pace*(wakeStep-pet.progress)))
            onTriggered:pet.sample()
        }
        Rectangle {
            visible:!pet.onLap;x:5;y:parent.height-9+pet.arc;width:38;height:10;radius:5
            gradient:Gradient {
                GradientStop {position:0;color:"#49304742"}
                GradientStop {position:.55;color:"#6a233039"}
                GradientStop {position:1;color:"#10384242"}
            }
        }
        SceneCanvas {
            id:body
            width:72;height:64;x:-12;y:-14-pet.hop
            transform:Scale {
                origin.x:36;origin.y:54
                xScale:(pet.facesLeft?-1:1)*yScale
                yScale:pet.onLap?.72:1
            }
            readonly property string styleKey:pet.kind+"/"+pet.snoozing+"/"+pet.office.season
            onStyleKeyChanged:requestPaint()
            readonly property int pose:pet.interpolating ? Math.floor(pet.fraction*6) : -1
            onPoseChanged:requestPaint()
            onPaint:{
                const c=getContext("2d");c.reset()
                if(pet.kind){c.translate(36,54);Art.pet(c,pet.kind,pet.snoozing,pet.office.season,pose*Math.PI/3)}
            }
        }
        Text {
            visible:pet.snoozing && !hearts.running;x:pet.onLap?44:30;y:pet.onLap?6:-12
            text:"zᶻ";color:"#fff9df";font.pixelSize:15;font.bold:true
            style:Text.Outline;styleColor:"#5e5364"
        }
        ArcadeBurst {id:glow;stationary:Theme.reducedMotion;anchors.centerIn:parent;width:71;height:71;ink:"#ff94a0"}
        Timer {id:hearts;interval:1400;property string actor:"";property double arrival:0}
        Label {
            visible:hearts.running && !!hearts.actor && !!text
            objectName:"studioPetVisitor_"+pet.index
            text:pet.office.members.find(member=>member.id===hearts.actor)?.name||""
            textFormat:Text.PlainText
            width:Math.min(135,implicitWidth);elide:Text.ElideRight
            anchors.horizontalCenter:parent.horizontalCenter
            y:pet.cy===pet.room?.h-1 ? -50 : pet.height+3
            leftPadding:7;rightPadding:7;topPadding:2;bottomPadding:2
            font.pixelSize:13;font.bold:true;color:"#fff7ea"
            background:Rectangle {radius:9;color:"#ee473253"}
        }
        Text {
            objectName:"studioPetHeart_"+pet.index
            visible:hearts.running;anchors.horizontalCenter:parent.horizontalCenter
            text:"♥";color:"#fc6476";style:Text.Outline;styleColor:"#fff4df";font.pixelSize:25
            y:-25
            NumberAnimation on y {running:hearts.running && !Theme.reducedMotion;from:-10;to:-32;duration:1100}
        }
        Button {
            anchors.fill:parent
            objectName:"studioPetTouch_"+pet.index
            Accessible.name:Art.pets[pet.kind]
            background:Item{}
            onClicked:if(!hearts.running)pet.office.action("stroke",{slot:pet.index})
        }
    }
}
