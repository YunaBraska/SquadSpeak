pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root

    readonly property var sites: d.sites || []
    readonly property var roles: [qsTr("Guard"), qsTr("Scout"), qsTr("Medic"), qsTr("Technician")]
    readonly property var marks: ["◇ −3", "↪", "✚ +4", "⌕ → ▣"]
    readonly property var inks: ["#ffac80", "#a9efad", "#8ee5ed", "#d4b8ff"]
    readonly property var labels: [qsTr("Archive"), qsTr("Supplies"), qsTr("Rest"), qsTr("Rescue")]
    readonly property var siteMarks: ["⌕", "▣", "✚", "SOS"]
    readonly property bool medical: themeIndex>=2
    readonly property string depotBonus: medical?"♥ +3":"▣ +3"
    readonly property bool pack: d.gear?.[d.turn]===0
    function findsFood(site) { return (site===1 && pack) || (site===2 && assisted(3)) }
    function visitCost(cost) {
        const gain=findsFood(meeting) ? Math.min(2,10-d.food+cost) : 0
        return gain===cost ? "±0 ▣" : gain>cost ? "+1 ▣" : "−"+cost+" ▣"
    }
    readonly property string power: qsTr("Power the archive")
    readonly property var clues: [
        qsTr("Filters are clean"), qsTr("High readings inside"), qsTr("Warnings from our transmitter"),
        qsTr("Yesterday’s ferry ticket"), qsTr("Fresh ropes under the bridge"), qsTr("Siren is a docking signal"),
        qsTr("Plants match lab samples"), qsTr("Flowers contain an antidote"), qsTr("First bloom opened the airlock"),
        qsTr("The rails are still warm"), qsTr("Voices on platform 3"), qsTr("The last train never left")
    ]
    readonly property bool field: d.stage === "field"
    readonly property bool mine: d.turn === seat
    readonly property int count: (d.clues||[]).length
    readonly property bool bunker: d.stage==="bunker"
    readonly property bool missionDone: d.missionSeat>=0
    readonly property bool panelOpen: d.stage==="puzzle"
    readonly property bool finale: d.stage==="final"
    readonly property bool hasCrate: (d.items||[]).some(item=>item>0)
    readonly property bool returningCrew: !!sites[3]?.used && !sites[3]?.lost
    readonly property bool firstStep: field && count===0 && !sites[0]?.used && d.food>0
    readonly property int taskSite: !missionDone && !firstStep && !(d.mission===2 && hasCrate) ?
        ([3,2,1,-1][d.mission] ?? -1) : -1
    readonly property bool canFinishTask: field && taskSite>=0 && !sites[taskSite]?.used &&
        (d.mission!==1 || !d.used?.[2]) && d.food>0 && (d.mission!==2 || d.items?.length<3)
    readonly property bool returnHome: field && mine && ((count>=3 && !canFinishTask) || d.food<=1 ||
        (d.focus<0 && !canFinishTask) || d.items?.length>=3 || (d.mission===2 && !missionDone && hasCrate))
    readonly property string mission: Info.echoMission(d.mission)
    readonly property string instruction: {
        if(firstStep) return qsTr("Tap the archive to collect a clue")
        if(field && d.need && !sites[0]?.lost) return power+"  ϟ ×"+d.need
        if(!missionDone && (canFinishTask || (bunker && d.mission===3 && parts>0) ||
                           (d.mission===2 && hasCrate)))
            return [qsTr("Rescue a group at SOS"),qsTr("Visit the camp as a medic"),
                    qsTr("Bring supplies back to the bunker"),qsTr("Build a room in the bunker")][d.mission]
        if(bunker && count>=3) return qsTr("Sector %1").arg(d.sector+1)+" →"
        if(field && sites[0]?.lost) return "× "+labels[0]+"  →  ⌂ "+qsTr("Bunker")
        return qsTr("Bring three clues home")
    }
    readonly property bool nextSector: field && mine && !returnHome && !!sites[0]?.used
    readonly property bool protectedMove: field && (lastSite===3 || (lastSite<0 && assisted(0)))
    readonly property var rooms: [qsTr("Garden"),qsTr("Clinic"),qsTr("Antenna")]
    readonly property var equipment: [qsTr("Pack"),qsTr("Medkit"),qsTr("Visor"),qsTr("Gloves")]
    readonly property var gearMarks: ["▣ +2", "SOS ♥ +2", "⌕ ◇ −1", "ϟ ◇ −2"]
    readonly property var effects: [qsTr("Dog · 2 less damage on the first visit"),
        qsTr("Drone · protects skipped sites"),qsTr("Guide · one fewer relay"),
        qsTr("Fox · find two rations at camp"),qsTr("Archivist · clues take no space"),
        qsTr("Mechanic · no damage at relays")]
    readonly property var perks: ["◇ −2","↯ ×","ϟ −1","✚ ▣ +2","⌕ ▣ 0","ϟ ◇ 0"]
    readonly property int parts: Math.min(2,(d.saved||0)+(d.supplies||0))-(d.rooms?.length||0)
    readonly property int visitor: d.encounter?.kind ?? 0
    property int meeting: -1
    function built(i) { return d.rooms?.includes(i) ?? false }
    function assisted(i) { return d.support?.[i]>0 && d.support[i]<3 }
    function canHelp(i) {
        return i===d.encounter?.site && d.food>=2 && canVisit(i) && d.hp+d.moves[i][selectedRole]>0
    }
    readonly property bool compact: height<405
    property int discard: -1
    property int selectedRole: 1
    property bool ready: false
    property string eventKey: ""
    readonly property int themeIndex: (d.seed || 0) % 4
    readonly property int lastSite: field ? (d.last?.site ?? -1) : -1
    readonly property point party: !field ? Qt.point(550,313) : lastSite >= 0 && sites[lastSite] ?
        point(sites[lastSite].x, sites[lastSite].y) : point(6, 6)
    function point(x,y) { return Qt.point(550+40*(x-y), 83+19.7*(x+y)) }
    function healthChange(i) {
        const delta=d.moves?.[i]?.[selectedRole]
        if (typeof delta!=="number") return "—"
        if (d.hp+delta===0) return "×  −"+Math.abs(delta)+" ♥"
        return !delta ? "✓" : (delta>0 ? "+" : "−")+Math.abs(delta)+" ♥"
    }
    function canVisit(i) {
        return field && mine && typeof d.moves?.[i]?.[selectedRole]==="number"
    }
    function visit(i) {
        if (!canVisit(i)) return
        if (canHelp(i)) meeting=i
        else play({op:"visit",site:i,role:selectedRole})
    }
    function update() {
        selectedRole = d.role>=0 ? d.role : (d.used||[]).indexOf(0)
        if (d.stage==="field" && d.saved===3 && !missionDone)
            selectedRole = d.mission===1 && !d.used?.[2] ? 2 : !d.used?.[1] ? 1 : selectedRole
        discard = -1
        meeting = -1
        if (!ready) return
        terrain.requestPaint()
        const last=d.last || {}, key=[d.sector,last.site,last.role,d.used?.join(""),d.stage].join(":")
        if (d.stage!=="field" || last.site<0) { impact.stop(); flash.opacity=0; return }
        if (key!==eventKey) {
            eventKey=key
            impact.restart()
            cue(d.encounter?.site===last.site && d.support?.[visitor]===3 ? "rescue" : last.damage>0 ? "game-trap" : last.site===0 ? "piece-core" : last.site===3 ? "rescue" : "game-move")
        }
    }
    onDChanged: update()
    Component.onCompleted: { ready=true; update() }

    component Explorer: ArcadeAvatar {
        id: explorer
        required property int index
        property bool lowerRow: false
        readonly property bool acting: index===root.d.turn
        pane: root.pane; seat: index
        Accessible.description: acting ? Info.turnLabel(root.game.players,root.seat,index) : ""
        ToolTip.visible: acting && hover.hovered
        ToolTip.delay: 400
        ToolTip.text: Accessible.description
        HoverHandler { id: hover }
        Rectangle {
            visible: explorer.acting
            anchors.fill: parent; radius: width/2; color:"transparent"
            border.width: 2; border.color: pointer.color
        }
        Text {
            id: pointer
            objectName: "echoTurn_"+explorer.index
            visible: explorer.acting
            Accessible.ignored: true
            anchors.horizontalCenter: parent.horizontalCenter
            // Point inward from the free edge so the second row never hides another face.
            y: explorer.lowerRow ? explorer.height-3 : 3-height
            text: explorer.lowerRow ? "▲" : "▼"
            color: root.mine ? "#adffba" : "#ffda77"
            font.bold: true; font.pixelSize: Math.min(20,Math.max(14,explorer.width*.62))
            style: Text.Outline; styleColor: "#0d2029"
        }
    }

    component Loadout: RowLayout {
        id: strip
        required property bool rooms
        visible: root.bunker
        Layout.fillWidth: true
        Layout.leftMargin: 5; Layout.rightMargin: 5
        spacing: 4
        Text {
            visible: strip.rooms
            Layout.preferredWidth: 30
            horizontalAlignment: Text.AlignHCenter
            color: root.parts>0 ? "#ffda85" : "#c2d4d7"
            text: "⚙ "+root.parts+"\n"+(root.d.rooms?.length||0)+"/2"
            font.bold: true; font.pixelSize: 12
        }
        ArcadeAvatar {
            objectName: "echoOwner"
            visible: !strip.rooms && root.seat>=0
            pane: root.pane; seat:root.seat
            Layout.preferredWidth: root.width<340?22:30; Layout.preferredHeight:Layout.preferredWidth
        }
        Repeater {
            model: root.bunker ? (strip.rooms ? 3 : 4) : 0
            Button {
                id: card
                required property int index
                readonly property bool chosen: strip.rooms ? root.built(index) : root.d.gear?.[root.seat]===index
                readonly property string effect: strip.rooms ? ["▣ +1","♥ +1","↯ −1"][index] : root.gearMarks[index]
                readonly property string label: strip.rooms ? root.rooms[index] : root.equipment[index]
                objectName: (strip.rooms ? "echoBuild_" : "echoGear_")+index
                Layout.preferredWidth: 80; Layout.minimumWidth: 0; Layout.fillWidth: true
                Layout.preferredHeight: root.compact?42:52
                enabled: !chosen && root.seat>=0 && (!strip.rooms || (root.parts>0 && root.mine))
                readonly property string description: label+" · "+(strip.rooms ? qsTr("Sector %1").arg(root.d.sector+1) :
                    index===3 ? root.power : root.labels[[1,3,0][index]])+"  "+effect
                Accessible.name: description
                ToolTip.visible: hovered || down || visualFocus
                ToolTip.delay: 450; ToolTip.text:description
                Accessible.checked: chosen
                padding: 2
                background: Rectangle {
                    radius: 8
                    color: card.chosen?"#245044":card.down || card.hovered?"#375662":"#1d353e"
                    border.color: card.visualFocus?"white":card.chosen?"#96f1c0":strip.rooms && card.enabled?"#f6c574":"#44646d"
                }
                contentItem: Column {
                    spacing: root.compact?1:3
                    topPadding: root.compact?2:5
                    Text {
                        width: parent.width; horizontalAlignment:Text.AlignHCenter
                        font.bold:true; font.pixelSize:root.width<400?12:14; fontSizeMode:Text.Fit; minimumPixelSize:9
                        color: card.chosen?"#aefbcc":card.enabled?"#ffdb8e":"#a2b3b3"
                        text:(card.chosen?"✓ ":"")+card.effect
                    }
                    Text {
                        width:parent.width; horizontalAlignment:Text.AlignHCenter
                        font.pixelSize:root.width<400?12:13; fontSizeMode:Text.Fit; minimumPixelSize:8
                        font.letterSpacing:root.width<340?-.2:0; elide:Text.ElideRight
                        color:card.enabled || card.chosen?"#edf4ea":"#a2b3b3"
                        text:card.label
                    }
                }
                scale: down ? .94 : 1
                Behavior on scale { NumberAnimation { duration: atmosphere.activeScene ? 160 : 0 } }
                onClicked: {
                    root.play({op:strip.rooms?"build":"equip",kind:index,sector:root.d.sector})
                    root.cue(strip.rooms?"piece-core":"game-choose")
                }
            }
        }
    }

    component Portrait: Canvas {
        required property int kind
        height: width
        onKindChanged: requestPaint()
        onPaint: {
            const c=getContext("2d")
            c.reset(); c.scale(width/64,height/64)
            function disk(x,y,r,color) {
                c.fillStyle=color; c.beginPath(); c.arc(x,y,r,0,Math.PI*2); c.fill()
            }
            function shape(points,color) {
                c.fillStyle=color; c.beginPath(); c.moveTo(points[0],points[1])
                for(let i=2;i<points.length;i+=2) c.lineTo(points[i],points[i+1])
                c.closePath(); c.fill()
            }
            const ink="#142838",cream="#ffefc0",mint="#97ffda"
            disk(32,32,32,"#ffda80"); disk(32,32,29,ink)
            if(kind===0) {
                shape([10,14,26,23,38,23,54,14,51,43,32,56,13,43],"#e69047")
                shape([13,19,23,25,15,32],"#853d38"); shape([51,19,41,25,49,32],"#853d38")
                shape([12,36,26,40,32,32,38,40,52,36,46,49,32,56,18,49],cream)
                disk(22,33,3,ink); disk(42,33,3,ink);disk(32,42,4,ink)
            } else if (kind===1) {
                c.fillStyle="#8ca7c6";c.fillRect(12,21,5,16);c.fillRect(47,21,5,16);c.fillRect(13,31,38,6)
                c.fillStyle=mint;c.fillRect(7,18,16,4);c.fillRect(41,18,16,4)
                disk(32,35,16,"#b8e4f2");disk(32,35,12,"#416081");disk(32,35,8,ink);disk(34,33,5,mint)
            } else if (kind===3) {
                shape([10,10,26,21,38,21,54,10,50,37,32,56,14,37],"#fc6d39")
                shape([14,16,23,23,17,29],"#732933");shape([50,16,41,23,47,29],"#732933")
                shape([9,33,22,36,32,47,42,36,55,33,32,56],cream)
                disk(24,33,3,ink);disk(40,33,3,ink);disk(32,47,4,ink)
            } else if (kind===4) {
                disk(32,27,19,"#a399cd");disk(32,31,15,"#efb286")
                disk(25,29,7,ink);disk(39,29,7,ink);disk(26,28,3,mint);disk(40,28,3,mint)
                shape([11,36,32,42,53,36,51,51,32,57,13,51],"#caa2ff")
                shape([14,35,30,40,30,51,14,46],cream);shape([50,35,34,40,34,51,50,46],cream)
            } else if (kind===5) {
                disk(32,36,19,"#e49573");disk(32,26,18,"#efa844")
                c.fillStyle=cream;c.fillRect(29,9,6,16);c.fillRect(10,24,44,5)
                disk(24,36,7,ink);disk(40,36,7,ink);disk(25,35,3,mint);disk(41,35,3,mint)
                shape([20,44,32,47,44,44,40,52,32,55,24,52],"#7f4143")
            } else {
                shape([9,46,18,16,33,8,48,17,55,46,32,55],"#519f91")
                shape([15,40,22,23,34,18,45,24,49,40,32,50],ink)
                disk(25,33,3,mint); disk(39,33,3,mint)
                shape([12,41,35,46,51,39,45,53,28,57,17,52],"#ff9651")
            }
        }
    }

    function paintMap(ctx,w,h) {
        if (!w || !h) return
        ctx.reset()
        ctx.scale(w/1100,h/680)
        if (!field) {
            ctx.translate(550,340)
            ctx.scale(1.31,1.31)
            ctx.translate(-550,-340)
        }
        const palettes=[
            ["#497254","#608056","#426457","#689962","#315347","#ce8f61"],
            ["#67685f","#797963","#345c54","#838470","#254847","#b87951"],
            ["#3e7268","#6b9075","#5e725b","#527d67","#426355","#d57b51"],
            ["#83a3b0","#a2bcc3","#334e53","#b7cfce","#254544","#667f90"]]
        const pal=palettes[themeIndex] || palettes[0]
        function poly(pts,color,stroke) {
            ctx.beginPath(); ctx.moveTo(pts[0][0],pts[0][1])
            for(let k=1;k<pts.length;k++) ctx.lineTo(pts[k][0],pts[k][1])
            ctx.closePath(); ctx.fillStyle=color; ctx.fill()
            if(stroke) {ctx.strokeStyle=stroke;ctx.lineWidth=1.5;ctx.stroke()}
        }
        function oval(x,y,rx,ry,col) {
            ctx.beginPath();ctx.ellipse(x-rx,y-ry,rx*2,ry*2);ctx.fillStyle=col;ctx.fill()
        }
        function tile(x,y,a,b,col) {poly([[x-a,y],[x,y-b],[x+a,y],[x,y+b]],col)}
        function block(x,y,a,b,z,top,left,right) {
            poly([[x-a,y-z],[x,y+b-z],[x,y+b],[x-a,y]],left)
            poly([[x,y+b-z],[x+a,y-z],[x+a,y],[x,y+b]],right)
            tile(x,y-z,a,b,top)
        }
        function tree(x,y,k) {
            oval(x+3,y+1,13*k,5*k,"#90152b31")
            block(x,y,3*k,2*k,12*k,"#8c7354","#695342","#493e32")
            for(let n=0;n<3;n++) {
                const a=(15-n*3)*k, b=y-(9+n*7)*k, top=y-(29+n*8)*k
                poly([[x-a,b],[x,top],[x+2*k,b+5*k]],themeIndex===3?"#dcebed":"#76ad68")
                poly([[x+2*k,b+5*k],[x,top],[x+a,b]],themeIndex===3?"#497380":"#234f44")
            }
        }
        function house(x,y,k) {
            const z=34*k
            poly([[x-22,y],[x+23,y+5],[x+42+k*7,y-14],[x+8,y-18]],"#60243234")
            block(x,y,29,14,z,pal[5],"#896754","#523f3c")
            for(let n=0;n<Math.ceil(k);n++) for(let j=0;j<3;j++) {
                const u=x-25+j*8, v=y-z+9+j*4+n*24
                poly([[u,v],[u+5,v+2],[u+5,v+10],[u,v+8]],n%2?"#a9b592":"#e4b979")
            }
            tile(x,y-z-2,25,12,"#8b806c")
            block(x+4,y-z-4,9,5,7,"#b7b08d","#796554","#494b49")
            poly([[x-7,y+6],[x-7,y-6],[x-2,y-3],[x-2,y+9]],"#302f36")
            for(let j=0;j<3;j++) {
                const dx=x+6+6*j,dy=y-z+13-j*3
                poly([[dx,dy],[dx+3,dy-1],[dx+3,dy+5],[dx,dy+6]],"#273438")
            }
        }
        function hash(x,y) {
            let n=Math.imul(x+13,73856093)^Math.imul(y+7,19349663)^(d.seed || 0)
            n=Math.imul(n^(n>>>16),0x45d9f3b)
            return ((n^(n>>>16))>>>0)/4294967296
        }
        function person(x,y) {
            oval(x+3,y,9,4,"#6b11232d")
            block(x,y,5,3,11,"#efb94d","#fead4a","#bc6440")
            oval(x,y-15,5,6,"#ffddb1")
            oval(x,y-18,5,3,"#335160")
        }
        function beacon(x,y,r,color) {
            for(let k=3;k>0;k--) oval(x,y,r*k,r*k*.55,"#29"+color.slice(1))
            oval(x,y,r*.58,r*.42,color)
        }
        function line(x,y,u,v,col,size) {
            ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(u,v)
            ctx.lineWidth=size; ctx.strokeStyle=col; ctx.stroke()
        }
        ctx.clearRect(0,0,1100,680)
        oval(553,387,475,187,"#41101b25")
        if (!field) {
            for(let n=0;n<=16;n++) for(let x=2;x<=10;x++) {
                const y=n+4-x
                if(y<2||y>10) continue
                const p=point(x,y)
                block(p.x,p.y+15,40.5,20,15,(x+y)%2?"#445761":"#52656b","#2c484b","#1a363c")
                if(x===2||y===2) {
                    block(p.x,p.y,40,20,70,"#76888a","#28424d","#324854")
                    const dir=y===2?-1:1
                    for(let j=0;j<3;j++)
                        line(p.x,p.y-47+j*6,p.x+dir*40,p.y-67+j*6,j===1?"#357681":"#172f3a",4)
                    if ((x+y)%3===0) {
                        line(p.x,p.y-64,p.x+dir*31,p.y-79,"#fbd07a",5)
                        beacon(p.x+dir*16,p.y-72,12,"#ffc971")
                    }
                } else if (x===4 || x===8) {
                    line(p.x-18,p.y+9,p.x+18,p.y-9,"#f0ab54",3)
                }
            }
            for(let x=3;x<10;x++) {
                const p=point(x,3)
                block(p.x,p.y,32,16,43,"#64767a","#334a53","#243d46")
                block(p.x,p.y-44,22,10,3,"#1d363f","#40505a","#193842")
                for(let j=0;j<3;j++) line(p.x-26,p.y-31+7*j,p.x-7,p.y-22+7*j,j===0?"#95e3c2":"#1d353f",4)
                if (x<3+root.d.saved) beacon(p.x,p.y-47,10,"#86ffd3")
            }
            // The central console and the archive light up as recordings arrive.
            const center=point(6,6)
            block(center.x,center.y+12,73,36,13,"#193944","#2b454f","#183442")
            for(let k=0;k<3;k++) {
                ctx.beginPath();ctx.ellipse(center.x-63+k*6,center.y-31+k*3,126-k*12,62-k*6)
                ctx.strokeStyle=k<d.saved?"#6ceab6":"#486970";ctx.lineWidth=3;ctx.stroke()
            }
            for(let i=0;i<3;i++) {
                const b=point(9,8-i)
                block(b.x,b.y,28,14,12,"#c19969","#5b554c","#3e4444")
                tile(b.x,b.y-14,24,11,"#368078")
                tile(b.x-11,b.y-18,11,5,"#f5e2bf")
            }
            for(let j=0;j<3;++j) {
                const p=point(3,5+j)
                block(p.x,p.y,25,12,24,"#354951","#23373f","#536f70")
                tile(p.x,p.y-25,18,8,j<d.saved?"#ffda78":"#65858a")
                if(j<d.saved) beacon(p.x,p.y-27,16,"#ffdc7f")
            }
            const door=point(2,7)
            block(door.x,door.y,24,12,63,"#a2b3a5","#233a39","#314e4a")
            for(let j=0;j<3;j++) tile(door.x,door.y-56+j*12,18,5,"#7ab69b")
            for(let n=0;n<Math.min(8,(d.supplies||0)+(d.saved||0));n++) {
                const p=point(4+n%4,8+Math.floor(n/4))
                block(p.x,p.y,22,11,25,"#daa366","#9d754a","#68513c")
            }
            if (built(0)) {
                for (let j=0;j<3;j++) {
                    const p=point(5+j,9)
                    block(p.x,p.y,38,19,17,"#523736","#ac7648","#795338")
                    for (let k=-1;k<=1;k++) {
                        const x=p.x+k*13,y=p.y-20+k*5
                        line(x,y,x,y-24,"#a6d580",3)
                        for (let s of [-1,1]) oval(x+s*7,y-15+s*5,9,7,s===1?"#6fbc61":"#b3ec70")
                        oval(x,y-27,5,6,"#ff9855")
                    }
                    beacon(p.x,p.y-31,13,"#95ef65")
                }
            }
            if (built(1)) {
                const p=point(9,7)
                block(p.x,p.y,61,30,46,"#ecedcf","#a4c4bd","#597f87")
                line(p.x-21,p.y-56,p.x+21,p.y-36,"#ea5655",12)
                line(p.x-21,p.y-36,p.x+21,p.y-56,"#ea5655",12)
                for(let j=0;j<3;j++) line(p.x+8,p.y-6+j*7,p.x+48,p.y-26+j*7,"#15485c",4)
                beacon(p.x+27,p.y-10,15,"#5bf8d9")
            }
            if (built(2)) {
                const p=point(4,4)
                block(p.x,p.y,48,23,26,"#54859c","#2a4856","#263640")
                line(p.x,p.y-25,p.x,p.y-96,"#eae3bf",7)
                for(let j=0;j<3;++j) {
                    const r=14+j*10
                    oval(p.x,p.y-80+j*20,r,r*.44,"#385569")
                    oval(p.x,p.y-85+j*20,r,r*.44,"#83dee9")
                }
                beacon(p.x,p.y-103,22,"#6deaff")
            }
            for(let i=0;i<Math.min(d.rescued,8);i++) {
                const p=point(7+i%2,4+Math.floor(i/2))
                person(p.x,p.y)
            }
            return
        }
        for(let n=0;n<=24;n++) for(let x=0;x<=12;x++) {
            const y=n-x
            if(y<0||y>12) continue
            const p=point(x,y), r=hash(x,y)
            block(p.x,p.y+19,40.5,20,19,r<.33?pal[1]:r<.66?pal[0]:pal[3],"#334d45","#233e40")
            if(x===6||y===6||((y===2||y===9)&&x>=2&&x<=9)||((x===2||x===9)&&y>2&&y<9)) {
                tile(p.x,p.y,39,19,"#6b776c");tile(p.x,p.y,27,13,"#606e65")
                const slope=x===6||x===9||x===2?-1:1
                line(p.x-9,p.y-4*slope,p.x+9,p.y+4*slope,"#d4cda2",2)
                if (themeIndex===1 && y===6) {
                    for(let k=-1;k<=1;k+=2) line(p.x-20,p.y-10+k*6,p.x+20,p.y+10+k*6,"#292d34",3)
                    for(let j=-1;j<2;j++) line(p.x-9+j*14,p.y+4+j*7,p.x+9+j*14,p.y-4+j*7,"#725844",3)
                }
            } else if((x<2&&y>3&&y<9)||(themeIndex===2&&(x>=10||y<=1||y>=10))) {
                tile(p.x,p.y,40.5,20,"#3d8084");oval(p.x-10,p.y,12,1,"#86c6bc")
            } else {
                for(let i=0;i<4;i++) {
                    const u=p.x+hash(x+i,y)*36-17,v=p.y+hash(x,y+i)*12-6
                    line(u,v,u+2,v-3,themeIndex===3?"#dceef9":"#9dbe77",2)
                }
            }
        }
        for(let n=0;n<=24;n++) for(let x=0;x<=12;x++) {
            const y=n-x
            if(y<0||y>12) continue
            const p=point(x,y), r=hash(x,y)
            const site=sites.find(s=>s.x===x && s.y===y)
            const near=sites.some(s=>Math.abs(s.x-x)+Math.abs(s.y-y)<2)
            if(site && site.lost) {
                oval(p.x,p.y,34,15,"#8d261a27")
                for(let j=0;j<4;j++) block(p.x-20+11*j,p.y+5*(j%2),9,5,7+5*(j%2),"#ad5840","#4a3339","#43292b")
                line(p.x-12,p.y-34,p.x+12,p.y-10,"#ff9273",5)
                line(p.x-12,p.y-10,p.x+12,p.y-34,"#ff9273",5)
            } else if(site && !site.used) {
                const kind=sites.indexOf(site)
                oval(p.x,p.y,41,20,site.relay&&d.need?"#90ffcd56":"#6c70dfc7")
                if(kind===0) {
                    house(p.x,p.y,2)
                    beacon(p.x,p.y-79,11,d.need?"#ef856a":"#ffdc80")
                    ctx.strokeStyle="#ffe7ad";ctx.lineWidth=2
                    for(let k=0;k<3;k++) {
                        ctx.beginPath();ctx.arc(p.x,p.y-82,12+k*7,3.8,5.63);ctx.stroke()
                    }
                } else if(kind===1) {
                    for(let k=0;k<3;k++) block(p.x-16+k*14,p.y-8+(k%2)*6,12,6,16,
                        medical?"#fbe8d6":"#e8b167",medical?"#c75e54":"#a75d37","#754537")
                    if(d.mission===2 && !missionDone) {
                        block(p.x-22,p.y+8,17,8,36,"#9af2f8","#3384a2","#196786")
                        line(p.x-22,p.y-31,p.x-8,p.y-39,"#ade5df",5)
                        oval(p.x-8,p.y-31,3,5,"#89f5ff")
                        beacon(p.x-20,p.y-10,13,"#82eaff")
                    }
                    if(d.escort<0) {
                        person(p.x-32,p.y+6); person(p.x+29,p.y+10)
                        line(p.x+18,p.y-4,p.x+18,p.y-60,"#29343c",5)
                        poly([[p.x+18,p.y-60],[p.x+54,p.y-50],[p.x+18,p.y-40]],"#ff714f")
                    }
                    if(medical) {
                        line(p.x-8,p.y-31,p.x+8,p.y-31,"#ff695f",6)
                        line(p.x,p.y-39,p.x,p.y-23,"#ff695f",6)
                    }
                } else if(kind===3) {
                    block(p.x,p.y,20,9,6,"#648a8d","#435b61","#28505a")
                    for(let k=-1;k<=1;k+=2) {
                        line(p.x+15*k,p.y-5,p.x,p.y-68,"#ede0c1",4)
                        line(p.x+10*k,p.y-24,p.x-7*k,p.y-46,"#c77258",3)
                    }
                    oval(p.x,p.y-69,12,12,"#55ff9263")
                    oval(p.x,p.y-69,6,6,"#ff7651")
                    person(p.x-22,p.y+8);person(p.x+15,p.y+12)
                } else {
                    poly([[p.x-29,p.y],[p.x,p.y-40],[p.x+29,p.y],[p.x,p.y+13]],"#dfb47b")
                    poly([[p.x,p.y-40],[p.x+29,p.y],[p.x,p.y+13]],"#966344")
                    if(d.mission===1 && !missionDone) {
                        for(let i=0;i<6;i++) {
                            const x=p.x-32+11*i,y=p.y+13+6*(i%2)
                            line(x,y,x-3,y-17,"#9aff99",3)
                            oval(x-3,y-18,6,6,i%2?"#fa8baf":"#fada80")
                        }
                        beacon(p.x,p.y+3,16,"#ff87af")
                    }
                }
            } else if(!near && x!==6 && y!==6 && x!==2 && x!==9 && y!==2 && y!==9 &&
                      !(x<2&&y>3&&y<9) && !(themeIndex===2&&(x>=10||y<=1||y>=10)) &&
                      Math.abs(x-6)+Math.abs(y-6)>2) {
                if(r<(themeIndex===0 ? .62 : themeIndex===1 ? .15 : .40)) {tree(p.x+5,p.y-3,.65+r*2);tree(p.x-12,p.y+6,.55)}
                else if(r<(themeIndex===1 ? .91 : .57)) house(p.x,p.y,1+Math.floor(r*7)%2)
                else if(r<.62) block(p.x,p.y,11,6,6,"#a7ac90","#737962","#515c55")
            }
        }
        if (themeIndex===1) {
            for(let j=0;j<3;j++) {
                const p=point(2+j,6)
                block(p.x,p.y,30,15,28,j===2?"#db9564":"#a5bcbc","#55505a","#9c523c")
                for(let k=0;k<3;k++)
                    line(p.x-25+k*8,p.y-20+k*4,p.x-25+k*8,p.y-14+k*4,"#f5cc8e",5)
                if(j===2) beacon(p.x+12,p.y-9,6,"#ffc777")
            }
        }
        if (d.need && !sites[0]?.used) {
            const dest=point(sites[0].x,sites[0].y)
            for(const p of sites) if(p.relay && !p.lost) {
                const start=point(p.x,p.y)
                ctx.setLineDash(p.used?[]:[7,8])
                line(start.x,start.y,dest.x,dest.y,p.used?"#aef096":"#97ffdf81",3)
            }
            ctx.setLineDash([])
        }
        if(d.target>=0 && sites[d.target]) {
            const start=point(7,5)
            const dest=selectedRole===1 ? point(11,6) : point(sites[d.target].x,sites[d.target].y)
            const color=selectedRole===1 ? "#adffcf" : "#ff9569"
            oval(start.x,start.y,22,10,"#60142124")
            for(let k=-1;k<=1;k+=2) {
                line(start.x,start.y-26,start.x+k*23,start.y-33,"#243947",6)
                oval(start.x+k*23,start.y-34,14,4,"#203143")
                oval(start.x+k*23,start.y-35,9,2,color)
            }
            block(start.x,start.y-18,16,8,14,"#7d98a6","#2c3b4b","#17293a")
            beacon(start.x,start.y-25,8,color)
            ctx.strokeStyle=color;ctx.lineWidth=4;ctx.setLineDash([12,7])
            ctx.beginPath();ctx.moveTo(start.x,start.y-30);ctx.lineTo(dest.x,dest.y);ctx.stroke();ctx.setLineDash([])
            ctx.beginPath();ctx.ellipse(dest.x-42,dest.y-20,84,40);ctx.stroke()
        }
    }

    Rectangle { anchors.fill: parent; color: "#102029" }
    ColumnLayout {
        anchors.fill: parent
        visible: root.field || root.bunker
        enabled: root.meeting<0
        spacing: 3
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            Layout.leftMargin: 7; Layout.rightMargin: 7
            Text { text: root.field ? "◆ "+(root.d.sector||1) : "⌂"; color: "#a9efad"; font.bold: true }
            Text {
                Layout.fillWidth: true
                text: "♥ "+(root.d.hp??0)+"/8   ▣ "+(root.d.food??0)+
                    (root.field && root.themeIndex===2?"   ☂ ↯"+(root.built(2)?2:3):"")+
                    (root.d.rescued?"   SOS "+root.d.rescued:"")
                font.pixelSize:root.width<400 ? 12 : 14; fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                color: "#ffe0a2"; font.bold: true; horizontalAlignment: Text.AlignHCenter
                Accessible.name: text+" · "+root.labels[3]+" "+(root.d.rescued||0)
            }
            Text {
                objectName: "echoGoal"
                Layout.maximumWidth: root.width*.43
                Layout.preferredHeight: 34; verticalAlignment: Text.AlignVCenter
                font.pixelSize:root.width<400 ? 12 : 14; fontSizeMode:Text.Fit; minimumPixelSize:10
                text: "⌕ "+root.count+"/3  →  ⌂  →  ϟ"
                font.bold: true; color:root.count===3 ? "#ffda77" : "#b6ecd5"
                Accessible.name: root.labels[0]+" "+root.count+"/3 → "+qsTr("Bunker")+" · "+qsTr("Choose the last use of power")
                ToolTip.visible: goalHover.hovered || goalTap.pressed
                ToolTip.text: Accessible.name
                HoverHandler { id: goalHover }
                TapHandler { id: goalTap }
            }
        }
        Rectangle {
            visible: root.field || root.bunker
            Layout.fillWidth:true; Layout.preferredHeight:root.compact?36:44
            Layout.leftMargin:5; Layout.rightMargin:5
            color:root.missionDone?"#1c4139":"#193441"; radius:8
            Text {
                id: missionTitle
                objectName:"echoMission"
                anchors.left:parent.left; anchors.leftMargin:6; y:root.compact?1:3
                width:parent.width-12-(bonus.visible?bonus.width+6:0); horizontalAlignment:Text.AlignHCenter
                text:(root.missionDone?"✓ ":["SOS  ","✚  ","▣  ","⚙  "][root.d.mission]||"")+root.mission
                color:root.missionDone?"#acffd4":"#ffe1a0"; font.bold:true
                font.pixelSize:root.compact?13:15; fontSizeMode:Text.Fit; minimumPixelSize:10
            }
            Text {
                id:bonus
                objectName:"echoBonus"
                visible:root.bunker || (root.field && root.count>0)
                anchors.right:parent.right; anchors.rightMargin:7
                anchors.verticalCenter:missionTitle.verticalCenter
                text:Info.echoBonus(root.d)
                color:text.startsWith("★")?"#ffdb7c":"#cae3e3"
                width:Math.min(parent.width*.4,implicitWidth+2)
                horizontalAlignment:Text.AlignRight
                font.pixelSize:root.compact?12:14; font.bold:true
                fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
            }
            Text {
                objectName:"echoNextAction"
                anchors.top:missionTitle.bottom; anchors.horizontalCenter:parent.horizontalCenter
                width:parent.width-12; horizontalAlignment:Text.AlignHCenter
                text:root.instruction
                font.pixelSize:root.compact?12:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                color:"#daf2f4"
            }
        }
        Loadout { rooms: true }
        Item {
            id: scene
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 60
            clip: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position:0; color:root.field ? ["#314438","#17333d","#655138","#253d53"][root.themeIndex] : "#253743" }
                    GradientStop { position:1; color:"#11232a" }
                }
            }
            Canvas {
                id: skyline
                width: scene.width+32; height: scene.height
                x: -16+atmosphere.drift.x*7
                visible: root.field
                readonly property double key: root.d.seed||0
                onKeyChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: if(visible) requestPaint()
                onPaint: {
                    if(!visible || width<2 || height<2) return
                    const c=getContext("2d"), t=root.themeIndex, w=width,h=height
                    c.reset()
                    const sky=c.createLinearGradient(0,0,0,h)
                    sky.addColorStop(0,["#225261","#623c56","#24485e","#24395c"][t])
                    sky.addColorStop(.24,["#feb963","#ff9f74","#90beb6","#90cde1"][t])
                    sky.addColorStop(.48,"#203b46"); sky.addColorStop(1,"#11232b")
                    c.fillStyle=sky; c.fillRect(0,0,w,h)
                    const cx=w*((key&128)?.72:.25), cy=h*.146, r=Math.min(w*.058,h*.064)
                    for(let k=4;k>0;k--) {
                        c.fillStyle=k===1?(t<2?"#ffedab":"#dcf7ff"):"#26ffecc3"
                        c.beginPath(); c.arc(cx,cy,r*(.62+k*.38),0,Math.PI*2); c.fill()
                    }
                    for(let layer=0;layer<3;layer++) {
                        c.fillStyle=["#70546770","#ad1f3a4b","#e2142e37"][layer]
                        for(let i=0;i<48;i++) {
                            const a=(Math.imul(i+layer*55,187157)^(key>>>6))>>>0
                            const x=i*w/47,y=h*(.24+.055*layer+(a%19)*.004), roof=y-h*(a%13)*.009
                            c.fillRect(x,roof,w/47+1,h*.17)
                            if(a%4===0) c.fillRect(x+w/94,roof-h*.05,1,h*.05)
                            if(a%3===0) {
                                c.fillStyle="#ebc28b"
                                c.fillRect(x+2,roof+4,2,2)
                                c.fillStyle=["#70546770","#ad1f3a4b","#e2142e37"][layer]
                            }
                        }
                    }
                    const fog=c.createLinearGradient(0,h*.27,0,h*.49)
                    fog.addColorStop(0,"#00152d35");fog.addColorStop(1,"#152d35")
                    c.fillStyle=fog;c.fillRect(0,h*.27,w,h*.73)
                }
            }
            Rectangle {
                visible: !root.compact && root.count>0
                width: Math.min(scene.width-14, Math.max(130,intel.implicitWidth+24))
                height: 32
                anchors.bottom:parent.bottom; anchors.bottomMargin:6; anchors.horizontalCenter:parent.horizontalCenter
                radius: 8; color:"#e910222b"; border.color:root.d.need?"#ffcd70":"#486e74"; z:2
                Text {
                    id: intel
                    anchors.centerIn: parent; width:parent.width-12; height:parent.height-4
                    text:"⌕  "+(root.clues[root.d.clues?.[root.count-1]]||"")
                    wrapMode:Text.Wrap; font.bold:true; font.pixelSize:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                    color:"#ffe5ac"; horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                }
            }
            Repeater {
                model: root.d.support || []
                Button {
                    id: companion
                    required property int index
                    required property int modelData
                    visible: modelData>0
                    objectName: "echoSupport_"+index
                    z: 3
                    x: 5; y: scene.height-(root.compact?5:43)-(4-modelData)*(height+2)
                    width: 52; height: root.compact?24:29
                    Accessible.name: root.effects[index]+" · "+timeLeft.text
                    ToolTip.visible: hovered || down || visualFocus
                    ToolTip.text: root.effects[index]
                    background: Rectangle { radius: 15; color: "#e610222b"; border.color: "#77958c" }
                    contentItem: Item {
                        Portrait { width:companion.height-2; x:1; anchors.verticalCenter:parent.verticalCenter; kind:companion.index }
                        Text {
                            id: timeLeft
                            anchors.right:parent.right; anchors.rightMargin:5; anchors.verticalCenter:parent.verticalCenter
                            font.pixelSize:12; font.bold:true; color:companion.modelData===3?"#ffdb85":"#b9ffbf"
                            text:companion.modelData===3?"→2":companion.modelData
                        }
                    }
                    padding:0
                }
            }
            Item {
                id: map
                readonly property real avatarSize: Math.max(18,Math.min(33,width*.073))
                width: Math.min(scene.width*1.02, (scene.height-(root.compact?0:46))*1.76)
                height: Math.min(scene.height-(root.compact?0:46),width*.96)
                anchors.centerIn: parent
                anchors.verticalCenterOffset: root.compact?0:Math.min(16,(scene.height-height)/2-43)
                Canvas {
                    id: terrain
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onVisibleChanged: if(visible) requestPaint()
                    onPaint: root.paintMap(getContext("2d"),width,height)
                }
                ArcadeLandscape {
                    id: atmosphere
                    parent: scene
                    z: 1
                    scene: root.field?"echo":"bunker"
                    match: root.game.id + String(root.d.seed || 0)
                    season: root.field ? root.themeIndex : 0
                }
                Item {
                    // Travel follows the projected warning line. Its destination is also drawn when still.
                    id: pulse
                    readonly property var site: root.sites[root.d.target]
                    readonly property bool diverted: root.selectedRole===1
                    readonly property point start: root.point(7,5)
                    readonly property point end: diverted || !site ? root.point(11,6) : root.point(site.x,site.y)
                    visible: root.field && !!site
                    property real progress: 0
                    NumberAnimation on progress {
                        running: pulse.visible && atmosphere.activeScene
                        from:0; to:1; loops: Animation.Infinite; duration:1500
                    }
                    Rectangle {
                        x:(pulse.start.x+(pulse.end.x-pulse.start.x)*pulse.progress)*map.width/1100-width/2
                        y:(pulse.start.y-30+(pulse.end.y-pulse.start.y+30)*pulse.progress)*map.height/680-height/2
                        width:17; height:width; radius:9
                        color:pulse.diverted?"#5c74ffc5":"#77ff6530"
                        Rectangle {
                            anchors.centerIn:parent; width:7; height:7; radius:4
                            color:pulse.diverted?"#baffd2":"#ffba61";border.color:"white"
                        }
                    }
                }
                Rectangle {
                    objectName: "echoCover"
                    visible: root.protectedMove
                    x: root.party.x/1100*map.width-width/2
                    y: root.party.y/680*map.height-height/2
                    height: width; width: Math.min(87,map.width*.215); radius: width/2
                    color: "#3565eccd";border.color:"#8bffda";border.width:2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter; anchors.top:parent.bottom
                        anchors.topMargin: root.d.turn>=2 ? 9 : 0
                        text:"◇ −2"; font.pixelSize:13; color:"#adffe8"; font.bold:true; style:Text.Outline; styleColor:"#142024"
                    }
                }
                Repeater {
                    model: (root.field || root.bunker) ? (root.game.players?.length || 0) : 0
                    Explorer {
                        id: avatar
                        lowerRow: index>=2
                        width: map.avatarSize; height: width
                        Text {
                            visible: root.game.capacity<=2 || !root.field || avatar.index===root.d.turn
                            x: avatar.index%2===0 ? -6 : parent.width-width+6
                            y: parent.height-height+4
                            font.pixelSize: 11; font.bold:true
                            color:"#ffde94"; style: Text.Outline; styleColor:"#0b1922"
                            text: ["▣","✚","⌕","ϟ"][root.d.gear?.[avatar.index]] || ""
                        }
                        x: root.party.x/1100*map.width + (index%2-(root.game.capacity===1?0:.5))*width*.95-width/2
                        y: root.party.y/680*map.height + Math.floor(index/2)*height*.86-height*.87
                        Behavior on x { enabled: root.lastSite>=0; NumberAnimation { duration: atmosphere.activeScene ? 520 : 0; easing.type: Easing.InOutQuad } }
                        Behavior on y { enabled: root.lastSite>=0; NumberAnimation { duration: atmosphere.activeScene ? 520 : 0; easing.type: Easing.InOutQuad } }
                    }
                }
                Rectangle {
                    id: flash
                    objectName: "echoImpact"
                    visible: root.field && root.lastSite>=0 && opacity>0
                    width: map.width*.10; height: width*.45; radius: width/2
                    color: "transparent"; border.width: 3
                    border.color: (root.d.last?.damage||0)>0 ? "#ff9b70" : "#b9ffa9"
                    x: root.party.x/1100*map.width-width/2
                    y: root.party.y/680*map.height-height/2
                    opacity: 0
                    SequentialAnimation {
                        id: impact
                        NumberAnimation { target: flash; property: "opacity"; from: 0; to: 1; duration: atmosphere.activeScene ? 325 : 0 }
                        NumberAnimation { target: flash; property: "opacity"; to: 0; duration: atmosphere.activeScene ? 820 : 250 }
                    }
                }
                Text {
                    id: feedback; z:4
                    visible: flash.visible
                    readonly property int change: -(root.d.last?.damage||0)
                    readonly property int lost: root.d.last?.lost ?? -1
                    x: Math.max(0,Math.min(map.width-width,flash.x+(flash.width-width)/2))
                    y: Math.max(0,flash.y+flash.height/2-map.avatarSize-16-height-(atmosphere.activeScene ? 14*(1-opacity) : 0))
                    opacity:flash.opacity
                    font.pixelSize:17; font.bold:true; style:Text.Outline; styleColor:"#142024"
                    color:change<0?"#ffab93":"#d4ffad"
                    text:(root.lastSite===0?"⌕ +1  ":root.lastSite===1?root.depotBonus+"  ":root.lastSite===3?"SOS +1   ◇ −2  ":"")+
                         (change!==0?(change>0?"+":"")+change+" ♥":"")+
                         (lost>=0?"  × "+root.siteMarks[lost]:"")
                }
                Repeater {
                    model: root.field ? root.sites.length : 0
                    Button {
                        id: pin
                        required property int index
                        readonly property var site: root.sites[index] || ({})
                        readonly property point pos: root.point(site.x || 0,site.y || 0)
                        readonly property bool charging: !!site.relay && root.d.need>0
                        readonly property bool locked: index===0 && root.d.need>0
                        readonly property bool primary: enabled && (charging || index===0 ||
                            (root.canFinishTask && index===root.taskSite && !root.d.need))
                        readonly property bool target: root.d.target===index
                        readonly property bool danger: target && root.selectedRole!==1 && !(site.relay && root.assisted(5))
                        readonly property string effect: locked ? "ϟ ×"+root.d.need :
                            (target && !danger ? "↪ " : danger ? "! " : "")+root.healthChange(index)+
                            (index===3 ? "  ◇−2" : index===1 ? "  "+root.depotBonus : "")
                        readonly property string label: (charging?"ϟ ":index===1 && root.d.escort<0?"⚠ ":root.siteMarks[index]+" ")+root.labels[index]+
                            (root.findsFood(index) && root.d.food<10 ? " +1 ▣" : index===0 && root.assisted(4) ? " ▣ 0" : "")
                        readonly property bool forfeits: enabled && !target && root.d.target>=0 &&
                            root.selectedRole!==1 && !root.assisted(1)
                        objectName: "echoSite_"+index
                        width: Math.min(128,Math.max(62,map.width*.273))
                        height: Math.max(36,Math.min(44,map.height*.135))
                        x: Math.max(6,Math.min(map.width-width-6,pos.x/1100*map.width-width/2))
                        y: site.x===site.y ? (site.x<6 ? 4 : map.height-height-5) :
                           Math.max(height+10,Math.min(map.height-height,map.height*.325-height/2))
                        visible: !site.used && !(index===0 && (root.d.clues||[]).length>=3)
                        enabled: root.canVisit(index)
                        padding: 2
                        Accessible.name: label+" · "+effect+(locked||charging?" · "+root.power:"")+
                            (forfeits?" · × "+root.labels[root.d.target]:"")+
                            (root.canHelp(index)?" · "+root.effects[root.visitor]:"")
                        ToolTip.visible: (hovered || down) && (root.canHelp(index) || charging || locked || danger)
                        ToolTip.delay: 450
                        ToolTip.text: root.canHelp(index) ? root.effects[root.visitor] :
                            locked || charging ? root.power : qsTranslate("ArcadePane","Damage")+"  "+root.d.strength
                        scale: down ? .94 : 1
                        background: Rectangle {
                            radius: 9; color: pin.primary ? "#ffdb86" : pin.locked ? "#ec263443" : "#f5112a33"
                            border.width: pin.primary ? 2 : 1
                            border.color: pin.visualFocus ? "white" : pin.danger ? "#ff8056" : pin.primary ? "#fff0bf" : "#83a99c"
                            Rectangle {
                                anchors.fill:parent; anchors.margins:-4; radius:12; color:"transparent"
                                border.width:2; border.color:"#ffdb96"; visible:pin.primary
                                SequentialAnimation on opacity {
                                    running: atmosphere.activeScene && pin.primary; loops: Animation.Infinite
                                    NumberAnimation { from:.25;to:.85;duration:650 }
                                    NumberAnimation { from:.85;to:.25;duration:650 }
                                }
                            }
                        }
                        contentItem: Column {
                            spacing: 0
                            Text {
                                width: parent.width; horizontalAlignment: Text.AlignHCenter
                                text: pin.label
                                font.pixelSize: Math.max(11,Math.min(14,map.width*.032)); font.bold: true
                                color: pin.primary ? "#302116" : "#fff0ce"; fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                            }
                            Text {
                                width: parent.width; horizontalAlignment: Text.AlignHCenter
                                text: pin.effect
                                color: pin.primary ? "#50271a" : pin.locked ? "#ffda79" : text.includes("−") ? "#ffad88" : "#b5f7bc"
                                font.pixelSize: Math.max(11,Math.min(12,map.width*.025)); font.bold: true
                                fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                            }
                        }
                        Rectangle {
                            anchors.right: parent.right; y: pin.site.y===10 ? -11 : parent.height-3
                            visible: pin.forfeits
                            width:loss.implicitWidth+8; height:15; radius:5
                            color:"#7d3427";border.color:"#ff9a76"
                            Text {
                                id:loss;anchors.centerIn:parent; font.pixelSize:11; font.bold:true
                                color:"#ffe7d7"; text:"× "+(root.siteMarks[root.d.target]||"")
                            }
                        }
                        Portrait {
                            id: marker
                            objectName: "echoVisitor_"+pin.index
                            visible: root.canHelp(pin.index)
                            kind:root.visitor
                            width:root.width<410?24:30
                            x: pin.site.x===pin.site.y ? pin.width+4 : -4
                            y: pin.site.x===pin.site.y ? (pin.height-height)/2 : pin.height-3
                            TapHandler { onTapped:root.visit(pin.index) }
                            SequentialAnimation on scale {
                                running: marker.visible && atmosphere.activeScene
                                loops: Animation.Infinite
                                NumberAnimation { from:.94;to:1.08;duration:720;easing.type:Easing.InOutSine }
                                NumberAnimation { from:1.08;to:.94;duration:720;easing.type:Easing.InOutSine }
                            }
                        }
                        onClicked: root.visit(index)
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 6; Layout.rightMargin: 6
            visible: root.field
            uniformCellSizes: true
            spacing: 4
            Repeater {
                model: 4
                Button {
                    id: role
                    required property int index
                    objectName: "echoRole_"+index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 80
                    Layout.preferredHeight: root.compact?40:58
                    padding: 2
                    enabled: root.field && root.mine && !root.d.used?.[index]
                    Accessible.name: root.roles[index]+"  "+root.marks[index]
                    Accessible.checked: root.selectedRole===index
                    background: Rectangle {
                        radius: 8
                        color: root.selectedRole===role.index ? "#294d3f" : "#20363b"
                        border.color: role.visualFocus ? "white" : root.selectedRole===role.index ? "#a9efad" : "#456068"
                    }
                    contentItem: Column {
                        topPadding: root.compact ? 1 : 5
                        spacing: root.compact?0:3
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.d.used?.[role.index] ? "✓" : root.marks[role.index]; font.pixelSize:root.compact?14:22; color: root.inks[role.index]; font.bold: true }
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.roles[role.index]; color: "#e9f1e4"; font.pixelSize:12; fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight }
                    }
                    onClicked: { root.selectedRole=index; terrain.requestPaint(); root.cue("game-choose") }
                }
            }
        }
        Loadout { rooms: false }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 5; Layout.rightMargin: 5
            Layout.bottomMargin: 6
            spacing: 5
            Row {
                visible: root.field
                spacing: 3
                Repeater {
                    model: 3
                    Button {
                        id: item
                        required property int index
                        readonly property int code: root.d.items?.[index] ?? -1
                        objectName: "echoItem_"+index
                        width: Math.min(42,root.width*.09); height: 39; padding: 1
                        enabled: root.mine && code>=0
                        Accessible.name: code<0 ? qsTranslate("ArcadePane","Open") :
                            qsTranslate("CloudBoard","Remove")+" · "+root.labels[code===0?0:1]
                        background: Rectangle {
                            color: root.discard===item.index ? "#703e39" : "#1d3338"
                            radius:7; border.color:item.code>=0?"#d0bb83":"#435759"
                        }
                        contentItem: Text {
                            text: root.discard===item.index?"×":item.code<0?"·":["⌕","▣","✚"][item.code]
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                            font.pixelSize:21; font.bold:true; color:item.code<0?"#a0b7bc":"#ffdc90"
                        }
                        onClicked: {
                            if(root.discard===index) root.play({op:"drop",index:index})
                            else root.discard=index
                        }
                    }
                }
            }
            Repeater {
                model: 2
                Button {
                    id: route
                    required property int index
                    readonly property bool primary: root.field && (index===0 ? root.returnHome : root.nextSector)
                    readonly property int region: root.d.routes?.[index] ?? 0
                    readonly property int contact: root.d.contacts?.[index] ?? -1
                    Accessible.name: text+(contact<0?"":" · "+root.effects[contact])
                    ToolTip.visible: contact>=0 && (hovered || down || visualFocus)
                    ToolTip.text: root.effects[contact] || ""
                    ToolTip.delay: 350
                    readonly property int rations: Math.min(10-(root.d.food||0),(root.bunker ? (index===0?2:0) : -1)+(root.built(0)?1:0))
                    readonly property int healing: Math.min(8-(root.d.hp||0),(root.bunker && index===1?2:0)+(root.built(1)?1:0)+(root.returningCrew?1:0))
                    readonly property string gain: (rations>0?"  ▣ +"+rations:rations<0?"  −1 ▣":"")+
                        (healing>0?"  ♥ +"+healing:"")
                    objectName: root.bunker?"echoRoute_"+index:index===0?"echoHome":"echoNext"
                    Layout.fillWidth: true; Layout.preferredWidth: 105; Layout.minimumWidth: 0
                    Layout.preferredHeight: root.bunker ? (root.compact ? 66 : 88) : 40
                    visible: root.bunker || (root.field && (index===0 || (root.d.food>1 && root.count<3)))
                    enabled: root.mine
                    text: root.field && index===0 ? "⌂ "+qsTr("Bunker") :
                        (root.bunker && region===2?"☂ ↯"+(root.built(2)?2:3)+"  ":"")+qsTr("Sector %1").arg((root.d.sector||0)+1)+gain+" →"
                    onClicked: root.play(root.bunker ? {op:"next",route:index} : {op:index===0?"home":"next"})
                    background: Rectangle {
                        radius: 8; color: route.primary?"#ffd381":"#1d353b"
                        border.color: route.visualFocus?"white":route.primary?"#ffebc1":"#416060"
                        Canvas {
                            visible: root.bunker
                            x: 4; y: 4; width:parent.width-8; height:Math.max(1,parent.height-34)
                            readonly property int landscape: route.region
                            onLandscapeChanged: requestPaint()
                            onVisibleChanged: if(visible) requestPaint()
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                if(!visible || width<=0) return
                                const c=getContext("2d"), t=landscape,w=width,h=height
                                c.reset()
                                const sky=c.createLinearGradient(0,0,0,h)
                                sky.addColorStop(0,["#357779","#a14a4d","#385a78","#5580a2"][t])
                                sky.addColorStop(1,["#fbd685","#ffbf66","#84d2cf","#ecffff"][t])
                                c.fillStyle=sky; c.fillRect(0,0,w,h)
                                c.fillStyle="#ffeda9"; c.beginPath();c.arc(w*.68,h*.41,h*.21,0,6.29);c.fill()
                                for(let j=0;j<2;j++) {
                                    const step=t===1?w/22:w/13
                                    c.fillStyle=j?"#142d39":"#703b5768"
                                    for(let k=0;k<24;k++) {
                                        const x=step*(k-j*.5),y=(.18+.26*j+(k*7%11)*.03)*h
                                        if (t===1) c.fillRect(x,y,step-1,h-y)
                                        else {
                                            c.beginPath();c.moveTo(x,y);c.lineTo(x-step,h);c.lineTo(x+step,h);c.fill()
                                        }
                                    }
                                }
                                if(t===2) {
                                    c.fillStyle="#39778b"; c.fillRect(0,h*.66,w,h*.34)
                                    for(let k=0;k<17;k++) {
                                        c.fillStyle="#85c3c4";c.fillRect(w*(k*13%17)/17,h*(.68+.037*(k%8)),w*.07,1)
                                    }
                                }
                            }
                        }
                        Rectangle {
                            objectName: "echoContact_"+route.index
                            visible: route.contact>=0
                            x:6; y:6
                            radius:height/2; height:root.compact?28:34
                            width:Math.min(parent.width-12,height+benefit.implicitWidth+12)
                            color:"#eb0f2530"
                            Portrait { kind:route.contact; width:parent.height }
                            Text {
                                id:benefit
                                x:parent.height+4; anchors.verticalCenter:parent.verticalCenter
                                font.bold:true; font.pixelSize:root.compact?12:14; color:"#ffecbb"
                                text:root.perks[route.contact] || ""
                            }
                        }
                    }
                    contentItem: Text {
                        topPadding: root.bunker ? Math.max(0,route.height-31) : 0
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        font.bold:true; font.pixelSize:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                        text:route.text; color:route.primary?"#332718":"#c5dad6"
                    }
                }
            }
        }
    }
    Rectangle {
        id: meetingShade
        z: 8; anchors.fill:parent
        color:"#b408141e"
        visible: root.meeting>=0
        onVisibleChanged: if(visible) decline.forceActiveFocus()
        Keys.onEscapePressed: root.meeting=-1
        MouseArea { anchors.fill:parent; onClicked:root.meeting=-1 }
        Rectangle {
            anchors.centerIn:parent
            width:Math.min(354,parent.width-16); height:Math.min(parent.height-8,238)
            color:"#152c36"; border.color:"#e4bb73"; radius:16
            MouseArea { anchors.fill:parent }
            Button {
                anchors.right:parent.right; anchors.top:parent.top; z:1
                width:42; height:42; text:"×"; flat:true
                objectName:"echoClose"; Accessible.name:qsTranslate("Channels","Close")
                contentItem: Text { text:"×"; font.pixelSize:23; horizontalAlignment:Text.AlignHCenter; color:"white" }
                onClicked:root.meeting=-1
            }
            ColumnLayout {
                anchors.fill:parent; anchors.margins:12; spacing:6
                Portrait {
                    Layout.alignment:Qt.AlignHCenter
                    Layout.preferredHeight:Math.max(32,Math.min(69,meetingShade.height-220))
                    Layout.preferredWidth:Layout.preferredHeight; kind:root.visitor
                }
                Text {
                    Layout.fillWidth:true; Layout.fillHeight:true
                    font.pixelSize:16; font.bold:true; fontSizeMode:Text.Fit; minimumPixelSize:11
                    horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                    text:root.effects[root.visitor]; color:"#ffebc5"; wrapMode:Text.Wrap
                }
                Text {
                    Layout.alignment:Qt.AlignHCenter
                    font.pixelSize:14; font.bold:true; color:"#9aebd8"
                    text:qsTr("Sector %1").arg((root.d.sector||0)+1)+" → "+((root.d.sector||0)+2)
                }
                RowLayout {
                    Layout.fillWidth:true
                    spacing:8
                    Button {
                        id:decline
                        objectName:"echoSolo"
                        Layout.fillWidth:true; Layout.preferredWidth:110; Layout.minimumWidth:0
                        Layout.preferredHeight:48
                        text:(root.labels[root.meeting]||"")+"  "+root.visitCost(1)
                        background:Rectangle { color:decline.down?"#39606a":"#213e48"; border.color:decline.visualFocus?"#fff0c1":"#50717b"; radius:8 }
                        contentItem:Text {
                            text:decline.text; color:"white"; font.pixelSize:14; fontSizeMode:Text.Fit; minimumPixelSize:9; font.bold:true
                            horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                        }
                        onClicked:root.play({op:"visit",site:root.meeting,role:root.selectedRole})
                    }
                    Button {
                        id:accept
                        objectName:"echoHelp"
                        Layout.fillWidth:true; Layout.preferredWidth:110; Layout.minimumWidth:0
                        Layout.preferredHeight:48
                        text:qsTr("Help")+"  "+root.visitCost(2)
                        Accessible.name:text+" · "+root.effects[root.visitor]
                        background:Rectangle { color:accept.down?"#dcaf61":"#ffdc8c"; border.color:accept.visualFocus?"white":"#ffdc8c"; border.width:2; radius:8 }
                        contentItem:Text {
                            text:accept.text; color:"#30251a"; font.pixelSize:14; fontSizeMode:Text.Fit; minimumPixelSize:9; font.bold:true
                            horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                        }
                        onClicked:root.play({op:"visit",site:root.meeting,role:root.selectedRole,help:root.visitor,sector:root.d.sector})
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: root.finale || root.panelOpen
        color: "#14282c"
        z: 5
        Flickable {
            anchors.fill: parent
            anchors.margins: 10
            contentWidth: width
            contentHeight: Math.max(height,finalColumn.implicitHeight)
            clip: true
            ColumnLayout {
                id: finalColumn
                width: Math.min(480,parent.width)
                x: (parent.width-width)/2
                y: Math.max(0,(parent.height-height)/2)
                spacing: root.compact?4:10
                Row {
                    Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 20; spacing: 5
                    Repeater {
                        model: root.finale || root.panelOpen ? root.game.players?.length || 0 : 0
                        Explorer { width: 36; height: width }
                    }
                }
                Loader {
                    Layout.fillWidth:true
                    Layout.preferredHeight:Math.max(238,Math.min(root.height-96,375))
                    visible:root.panelOpen; active:visible
                    sourceComponent: EchoPuzzle {
                        panel: root.d.panel || []
                        seed: root.d.seed||0
                        mine: root.mine
                        motion: !Theme.reducedMotion
                        onFeedback: (name)=>root.cue(name)
                        onSolved: (tiles)=>root.play({op:"solve",tiles:tiles})
                    }
                }
                Text {
                    visible:root.finale
                    text: qsTr("Choose the last use of power")
                    textFormat:Text.PlainText
                    horizontalAlignment:Text.AlignHCenter
                    color: "#ffdf9a"; font.bold: true; font.pixelSize: 17; wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                Text {
                    Layout.fillWidth: true; color: "#90e5cd"; font.bold:true; font.pixelSize:14
                    visible:root.finale
                    text: "⌕  "+qsTr("Two clues agree")
                    horizontalAlignment:Text.AlignHCenter; wrapMode:Text.Wrap
                }
                Repeater {
                    model: root.finale ? root.d.clues : []
                    Rectangle {
                        id: recording
                        required property int modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.compact?Math.max(31,transcript.implicitHeight+3):Math.max(43,transcript.implicitHeight+12)
                        color:"#142328"; border.color:"#305256"; radius:6
                        Canvas {
                            anchors.left:parent.left; anchors.leftMargin:9
                            anchors.verticalCenter:parent.verticalCenter; width:45; height:30
                            onPaint: {
                                const ctx=getContext("2d")
                                ctx.reset()
                                const id=Math.floor(recording.modelData/3)
                                ctx.fillStyle=["#82ddc6","#f5b277","#ec95c2","#88c8ff"][id]
                                for(let i=0;i<15;i++) {
                                    const amplitude=Math.abs(Math.sin((i+1)*(.35+id*.23)))
                                    const v=1+amplitude*(10+(i*7+id)%4)
                                    ctx.fillRect(i*3,15-v,2,2*v)
                                }
                            }
                        }
                        Text {
                            id: transcript
                            anchors.verticalCenter:parent.verticalCenter; x:64; width:parent.width-72
                            text:root.clues[recording.modelData]
                            color: "#e5f4e9"; wrapMode: Text.Wrap; font.pixelSize:root.compact?12:13
                        }
                    }
                }
                GridLayout {
                    visible:root.finale; Layout.fillWidth:true
                    columns:root.compact?3:1; rowSpacing:9
                    Repeater {
                        model: root.d.choices || []
                        Button {
                            required property int index
                            required property int modelData
                            id: decision
                            objectName: "echoFinal_"+index
                            Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredWidth:100
                            Layout.preferredHeight:root.compact?56:48
                            enabled: root.mine
                            padding:root.compact?2:6
                            text: Info.echoAnswer(modelData)
                            background: Rectangle {
                                color: decision.down || decision.hovered ? "#325550" : "#1d393d"
                                radius:9; border.color:decision.visualFocus?"#ffdb80":"#699f96"
                            }
                            contentItem: Text {
                                text:root.compact?decision.text.replace("   ","\n"):decision.text
                                font.bold:true; color:root.mine?"#ddf8e9":"#89a59b"
                                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                                font.pixelSize:root.compact?12:14
                                fontSizeMode:Text.Fit; minimumPixelSize:9; wrapMode: Text.WordWrap
                            }
                            onClicked: root.play({op:"final",choice:index})
                        }
                    }
                }
            }
            ScrollBar.vertical: ScrollBar {}
        }
    }
}
