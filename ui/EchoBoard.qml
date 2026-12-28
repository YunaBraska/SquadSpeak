pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeFigures.js" as Figures
import "ArcadeScenery.js" as Scenery
import "StudioArt.js" as Interiors

ArcadeBoard {
    id: root
    readonly property real speakerTop: scene.y + scene.parent.y

    readonly property bool effectRunning: trek.moving || impact.running || echoes.running
    readonly property var sites: d.sites || []
    readonly property var roles: [qsTr("Guard"), qsTr("Scout"), qsTr("Medic"), qsTr("Technician")]
    readonly property var marks: ["◇ −3", "↪︎", "✚ +4", "⌕ → ▣"]
    readonly property var inks: ["#ffac80", "#a9efad", "#8ee5ed", "#d4b8ff"]
    readonly property var labels: [qsTr("Archive"), qsTr("Supplies"), qsTr("Rest"), qsTr("Rescue")]
    readonly property var siteMarks: ["⌕", "▣", "✚", "SOS"]
    readonly property bool medical: themeIndex>=2
    readonly property string depotBonus: medical?"⌂+3♥":"⌂+3▣"
    readonly property bool pack: d.gear?.[d.turn]===0
    function findsFood(site) { return (site===1 && pack) || (site===2 && assisted(3)) }
    function visitCost(cost,site=meeting) {
        const gain=findsFood(site) ? Math.min(2,10-d.food+cost) : 0
        return gain===cost ? "±0 ▣" : gain>cost ? "+1 ▣" : "−"+cost+" ▣"
    }
    readonly property string power: qsTr("Power the archive")
    readonly property var clues: [
        qsTr("Filters are clean"), qsTr("High readings inside"), qsTr("Warnings from our transmitter"),
        qsTr("Yesterday’s ferry ticket"), qsTr("Fresh ropes under the bridge"), qsTr("Siren is a docking signal"),
        qsTr("Plants match lab samples"), qsTr("Flowers contain an antidote"), qsTr("First bloom opened the airlock"),
        qsTr("The rails are still warm"), qsTr("Voices on platform 3"), qsTr("The last train never left")
    ]
    // Keep the actual last scene in place until the shared results transition takes over.
    readonly property bool exhausted: d.hp===0
    // Read the stage and health from one snapshot. Hiding the field cancels the last walk.
    readonly property bool field: d.stage==="field" || d.hp===0
    readonly property bool mine: d.turn===seat && d.stage!=="finished"
    readonly property int count: (d.clues||[]).length
    readonly property bool bunker: d.stage==="bunker"
    readonly property bool missionDone: d.missionSeat>=0
    readonly property bool panelOpen: d.stage==="puzzle"
    readonly property bool finale: d.stage==="final" || (d.stage==="finished" && d.result>=0)
    readonly property bool hasCrate: (d.items||[]).some(item=>item>0)
    readonly property bool returningCrew: !!sites[3]?.used && !sites[3]?.lost
    readonly property bool firstStep: field && count===0 && lastSite<0 && !sites[0]?.used && d.food>0
    readonly property int taskSite: !missionDone && !firstStep && !(d.mission===2 && hasCrate) ?
        ([3,2,1,-1][d.mission] ?? -1) : -1
    readonly property bool canFinishTask: field && taskSite>=0 && !sites[taskSite]?.used &&
        (d.mission!==1 || !d.used?.[2]) && d.food>0 && (d.mission!==2 || d.items?.length<3)
    readonly property bool returnHome: field && mine && ((count>=3 && !canFinishTask) || d.food<=1 ||
        (d.focus<0 && !canFinishTask) || d.items?.length>=3 || (d.mission===2 && !missionDone && hasCrate))
    readonly property string goal: qsTr("Bring three clues home")
    readonly property string mission: Info.echoMission(d.mission)
    readonly property string instruction: {
        if(exhausted) return qsTranslate("GamePane","Defeat")
        if(firstStep) return qsTr("Tap the archive to collect a clue")
        if(field && d.need && !sites[0]?.lost) return power+"  ϟ ×"+d.need
        if(!missionDone && (canFinishTask || (bunker && d.mission===3 && parts>0) ||
                           (d.mission===2 && hasCrate)))
            return [qsTr("Rescue a group at SOS"),qsTr("Visit the camp as a medic"),
                    hasCrate ? qsTr("Bring supplies back to the bunker") : labels[1]+"  →  ⌂ "+qsTr("Bunker"),
                    qsTr("Build a room in the bunker")][d.mission]
        if(bunker && count>=3) return qsTr("Sector %1").arg(d.sector+1)+" →"
        if(field && sites[0]?.lost) return "× "+labels[0]+"  →  ⌂ "+qsTr("Bunker")
        return goal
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
    readonly property bool rescued: d.encounter?.site===lastSite && d.support?.[visitor]===3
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
    property int visitedSector: -1
    readonly property int themeIndex: (d.seed || 0) % 4
    readonly property int lastSite: field ? (d.last?.site ?? -1) : -1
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
        if (d.stage==="field" && d.sector!==visitedSector) {
            if(visitedSector>=0 && d.support?.some(t=>t===1 || t===2)) {
                shelter.restart()
                cue("rescue")
            }
            visitedSector=d.sector
        }
        if (!field || lastSite<0) { impact.stop(); flash.opacity=0 }
    }
    // A chat refresh republishes the same board. Only a new decision may
    // replace the player's role or close a pending encounter or discard.
    readonly property string decision: [game.id, game.round, d.stage, d.sector, d.turn, d.last?.site].join("/")
    onDecisionChanged: update()
    Component.onCompleted: { ready=true; update() }

    component Explorer: ArcadeAvatar {
        id: explorer
        required property int index
        property bool lowerRow: false
        readonly property bool acting: index===root.d.turn && root.d.stage!=="finished"
        pane: root.pane; seat: index
        Accessible.description: acting ? Info.turnLabel(root.game.players,root.seat,index) : ""
        turnMarker: acting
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
            objectName: strip.rooms ? "" : "echoOwner"
            visible: !strip.rooms && root.seat>=0
            planning: visible && !root.mine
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
                Accessible.checked: chosen
                padding: 2
                background: CardFrame {
                    marked: card.chosen; lit: card.hovered || card.visualFocus; down: card.down
                    ink: card.chosen ? "#245044" : "#1d353e"; rim: strip.rooms && card.enabled ? "#f6c574" : "#638690"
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

    component Portrait: SceneCanvas {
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
            const draw=themeIndex!==3 && k<1 ? Scenery.broadleaf : Scenery.pine
            draw(ctx,x,y,k*46,Scenery.foliage[themeIndex])
        }
        function house(x,y,k) {
            const z=34*k
            const shadow=terrain.shadowStep*k*4
            poly([[x-22,y],[x+23,y+5],[x+23+shadow,y-12],[x-22+shadow,y-16]],"#60243234")
            block(x,y,29,14,z,pal[5],"#896754","#523f3c")
            block(x,y-z+2,31,16,5,"#bfa078","#cf9266","#5d4e4b")
            if(k>1) {
                line(x+13,y-z-6,x+13,y-z-35,"#34273d",2.5)
                line(x+5,y-z-23,x+21,y-z-31,"#323850",2.5)
                beacon(x+13,y-z-36,4,"#ff5e43")
            }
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
        // A cutaway room uses the same household pieces as the studio. The
        // broken walls, floor and furnishings are stable for this sector.
        function furniture(x,y,id,scale) {
            ctx.save();ctx.translate(x,y);ctx.scale(scale,scale)
            Interiors.household(ctx,id,"#758178","#39484c");ctx.restore()
        }
        function ruin(x,y,r,broken) {
            block(x,y+4,37,18,6,"#657669","#40574f","#304747")
            tile(x,y+1,32,15,"#777e69")
            line(x-21,y+2,x+10,y-12,"#535f51",2)
            line(x-6,y+11,x+20,y-2,"#535f51",2)
            const a=broken?24:36
            poly([[x-36,y+3],[x,y-15],[x,y-15-a],[x-8,y-10-a],
                  [x-13,y-8-a*.62],[x-23,y-3-a*.78],[x-36,y+3-a*.7]],"#596b65")
            poly([[x,y-15],[x+36,y+3],[x+36,y-14],[x+25,y-21],
                  [x+17,y-18-a*.37],[x,y-15-a]],"#425a57")
            line(x-29,y-8,x-22,y-12,"#a4a88b",2)
            ctx.save();ctx.translate(x+7,y-42);ctx.transform(1,.5,0,1,0,0)
            Scenery.glassPane(ctx,0,0,12,11,"#293e3d","#39605d")
            ctx.restore()
            line(x+6,y-30,x+20,y-23,"#8a9580",2)
            line(x-30,y-18,x-22,y-22,"#758477",2)
            line(x-20,y-31,x-12,y-35,"#758477",2)
            furniture(x-9,y-4,r<.5?Interiors.fixtures.wardrobe:Interiors.fixtures.bed,r<.5 ? .34 : .32)
            ctx.save();ctx.translate(x-27,y-7);ctx.scale(.18,.18)
            Scenery.lantern(ctx,"#43566c",.45);ctx.restore()
            Scenery.glow(ctx,x-27,y-13,30,23,"#ff962e",.78)
            for(const offset of [2,17,29]){
                const u=x+offset,v=y-33+offset*.43
                line(u,v,u-2,v+17+offset%9,"#32493e",3)
                for(let l=0;l<4;l++)oval(u+(l%2?1:-3),v+l*5,4,2,"#718740")
            }
            for(let j=0;j<4;++j) {
                const u=x-23+j*14,v=y+6+(j%2)*4
                block(u,v,5,3,3+j%2*3,"#8d9179","#52635c","#394b48")
            }
            if(broken) {
                for(let j=0;j<3;++j) {
                    const u=x-24+j*11
                    line(u,y+4,u-3,y-9-j*3,"#637c55",3)
                    oval(u-3,y-9-j*3,5,3,"#829c68")
                }
            }
        }
        function hash(x,y) {
            let n=Math.imul(x+13,73856093)^Math.imul(y+7,19349663)^(d.seed || 0)
            n=Math.imul(n^(n>>>16),0x45d9f3b)
            return ((n^(n>>>16))>>>0)/4294967296
        }
        function person(x,y) {
            ctx.save();ctx.translate(x-12,y-23);ctx.scale(.25,.25)
            Figures.paint(ctx,0,"#efb94d","echo",false,false)
            ctx.restore()
        }
        function beacon(x,y,r,color) {
            Scenery.glow(ctx,x,y,r*3.4,r*1.9,color,.76)
            oval(x,y,r*.58,r*.42,color)
        }
        function line(x,y,u,v,col,size) {
            ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(u,v)
            ctx.lineWidth=size; ctx.strokeStyle=col; ctx.stroke()
        }
        ctx.clearRect(0,0,1100,680)
        oval(553,387,475,187,"#41101b25")
        if(field) {
            // The sector is a cutaway above the flooded city, not a flat mat.
            // These strata end at the same projected cell corners as the roads.
            for(let i=0;i<13;i++)for(const s of [-1,1]) {
                const x=550+s*40*i,y=577-19.7*i,d=34+hash(i,s)*26
                const base=themeIndex===3?"#35516b":"#293949"
                poly([[x,y],[x+s*40,y-20],[x+s*40,y-20+d],[x+s*4,y+d]],base)
                poly([[x,y],[x+s*40,y-20],[x+s*31,y+4],[x+s*17,y+d*.77]],s<0?"#495767":"#214051")
                line(x,y+22,x+s*38,y+3,"#869b91",2.5)
                if(i%4===1) {
                    const u=x+s*9
                    line(u,y+15,u,y+d*.77,"#151e35",8)
                    line(u,y+22,u,y+d*.66,"#ffaf62",3)
                    beacon(u,y+27,7,"#ffae46")
                }
            }
        }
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
            // The bunker is occupied, but its old workstations remain visible.
            const desk=point(8,5),locker=point(4,6)
            block(desk.x,desk.y,22,10,12,"#887d65","#625647","#404a49")
            furniture(desk.x,desk.y-10,Interiors.fixtures.fridge,.32)
            furniture(locker.x,locker.y,Interiors.fixtures.wardrobe,.43)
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
                ruin(p.x,p.y, r, true)
                line(p.x-12,p.y-34,p.x+12,p.y-10,"#ff9273",4)
                line(p.x-12,p.y-10,p.x+12,p.y-34,"#ff9273",4)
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
                if(kind===d.encounter?.site) {
                    const x0=p.x-11,y0=p.y-23
                    Scenery.glow(ctx,x0,y0,48,38,"#ffbf57",.74)
                    poly([[x0-6,y0-7],[x0+6,y0-7],[x0+6,y0+7],[x0-6,y0+7]],"#ffec96")
                    line(x0,y0-7,x0,y0+7,"#754327",2)
                    line(x0-6,y0,x0+6,y0,"#754327",2)
                    poly([[x0-6,y0+7],[x0+6,y0+7],[x0+28,y0+32],[x0-8,y0+38]],"rgba(255,201,97,.32)")
                }
            } else if(!near && x!==6 && y!==6 && x!==2 && x!==9 && y!==2 && y!==9 &&
                      !(x<2&&y>3&&y<9) && !(themeIndex===2&&(x>=10||y<=1||y>=10)) &&
                      Math.abs(x-6)+Math.abs(y-6)>2) {
                if(r<(themeIndex===0 ? .62 : themeIndex===1 ? .15 : .40)) {tree(p.x+5,p.y-3,.65+r*2);tree(p.x-12,p.y+6,.55)}
                else if(r<(themeIndex===1 ? .91 : .57)) {
                    if(hash(x+17,y+23)<.62) ruin(p.x,p.y,r,true)
                    else house(p.x,p.y,1+Math.floor(r*7)%2)
                }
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
            const color="#ffca72"
            oval(start.x,start.y,22,10,"#60142124")
            for(let k=-1;k<=1;k+=2) {
                line(start.x,start.y-26,start.x+k*23,start.y-33,"#243947",6)
                oval(start.x+k*23,start.y-34,14,4,"#203143")
                oval(start.x+k*23,start.y-35,9,2,color)
            }
            block(start.x,start.y-18,16,8,14,"#7d98a6","#2c3b4b","#17293a")
            beacon(start.x,start.y-25,8,color)
        }
    }

    Rectangle { anchors.fill: parent; color: "#102029" }
    GridLayout {
        id: expedition
        anchors.fill: parent
        readonly property bool split: root.lowLandscape
        readonly property bool sideHud: split && root.field
        readonly property real sideWidth: Math.max(164,Math.min(360,width*.46))
        columns: split ? 2 : 1
        visible: root.field || root.bunker
        enabled: root.meeting<0
        rowSpacing:split ? 2 : 3
        columnSpacing:2
        RowLayout {
            Layout.row:0; Layout.column:expedition.sideHud ? 1 : 0
            Layout.minimumWidth:0
            Layout.fillWidth: true
            Layout.preferredHeight: expedition.split ? 24 : 34
            Layout.leftMargin: 7; Layout.rightMargin: 7
            Text { text: root.field ? "◆ "+(root.d.sector||1) : "⌂"; color: "#a9efad"; font.bold: true }
            Text {
                Layout.fillWidth: true
                text: "♥ "+(root.d.hp??0)+"/8   ▣ "+(root.d.food??0)+(root.d.lit?"   ϟ ◇":"")+
                    (root.field && root.themeIndex===2?"   ☂ ↯"+(root.built(2)?2:3):"")+
                    (root.d.rescued?"   SOS "+root.d.rescued:"")
                font.pixelSize:root.width<400 ? 12 : 14; fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                color: "#ffe0a2"; font.bold: true; horizontalAlignment: Text.AlignHCenter
                Accessible.name: text+" · "+root.labels[3]+" "+(root.d.rescued||0)
            }
            Text {
                objectName: "echoGoal"
                Layout.maximumWidth: root.width*.43
                Layout.preferredHeight: expedition.split ? 24 : 34; verticalAlignment: Text.AlignVCenter
                font.pixelSize:root.width<400 ? 12 : 14; fontSizeMode:Text.Fit; minimumPixelSize:10
                text: "⌕ "+root.count+"/3"+(expedition.split && expedition.sideWidth<240 ? "" : "  →  ⌂  →  ϟ")
                font.bold: true; color:root.count===3 ? "#ffda77" : "#b6ecd5"
                Accessible.name: root.labels[0]+" "+root.count+"/3 → "+qsTr("Bunker")+" · "+qsTr("Choose the last use of power")
            }
        }
        Rectangle {
            id: missionStrip
            visible: root.field || root.bunker
            Layout.row:1; Layout.column:expedition.sideHud ? 1 : 0
            Layout.fillWidth:true; Layout.preferredHeight:root.compact?36:44
            Layout.leftMargin:5; Layout.rightMargin:5
            // Beside landscape chat, the two full sentences no longer fit next to the mission.
            readonly property bool shortIntro: root.firstStep && width<245
            // The final puzzle requires both objectives. Only the acting explorer gets the tap prompt.
            color:root.missionDone?"#1c4139":"#193441"; radius:8
            Text {
                id: missionTitle
                objectName:"echoMission"
                anchors.left:parent.left; anchors.leftMargin:6
                y: root.firstStep && !root.mine ? (parent.height-height)/2 : root.compact?1:3
                width:parent.width-12-(bonus.visible ? (root.firstStep ? bonus.width : bonus.contentWidth)+6 : 0)
                horizontalAlignment:Text.AlignHCenter
                Accessible.name: missionStrip.shortIntro ? root.goal : text
                text:missionStrip.shortIntro ? "⌕ ×3 → ⌂" : root.firstStep ? root.goal :
                     (root.missionDone?"✓ ":["SOS  ","✚  ","▣  ","⚙  "][root.d.mission]||"")+root.mission
                color:root.missionDone?"#acffd4":"#ffe1a0"; font.bold:true
                font.pixelSize:root.compact?13:15; fontSizeMode:Text.Fit; minimumPixelSize:10
            }
            Text {
                id:bonus
                objectName:"echoBonus"
                visible:root.bunker || root.firstStep || (root.field && root.count>0)
                anchors.right:parent.right; anchors.rightMargin:7
                anchors.verticalCenter: root.firstStep ? parent.verticalCenter : missionTitle.verticalCenter
                text:root.firstStep ? root.mission : Info.echoBonus(root.d)
                color:text.startsWith("★")?"#ffdb7c":"#cae3e3"
                width:missionStrip.shortIntro ? Math.max(0,parent.width-82) : parent.width*(root.firstStep ? .31 : .4)
                height:root.firstStep ? parent.height-4 : font.pixelSize+3
                horizontalAlignment:root.firstStep ? Text.AlignHCenter : Text.AlignRight
                verticalAlignment:Text.AlignVCenter
                wrapMode:root.firstStep ? Text.Wrap : Text.NoWrap
                font.pixelSize:root.compact?12:14; font.bold:true
                fontSizeMode:Text.Fit; minimumPixelSize:9
                elide:root.firstStep ? Text.ElideNone : Text.ElideRight
            }
            Text {
                objectName:"echoNextAction"
                visible: !feedback.visible && (!root.firstStep || root.mine)
                anchors.top:missionTitle.bottom
                anchors.horizontalCenter:root.firstStep ? missionTitle.horizontalCenter : parent.horizontalCenter
                width:root.firstStep ? missionTitle.width : parent.width-12
                horizontalAlignment:Text.AlignHCenter
                Accessible.name:root.instruction
                text:missionStrip.shortIntro ? root.labels[0]+" → ⌕" : root.instruction
                elide:Text.ElideRight
                font.pixelSize:root.compact?12:13; fontSizeMode:Text.Fit; minimumPixelSize:9
                color:"#daf2f4"
            }
            // The mission strip has a reserved line on every screen. Keep the
            // outcome off the next player's targets, even in a short landscape view.
            Text {
                id: feedback
                objectName: "echoVisitOutcome"
                visible: flash.visible && !!text
                readonly property int change: -(root.d.last?.damage||0)
                readonly property int lost: root.d.last?.lost ?? -1
                anchors.top:missionTitle.bottom; anchors.bottom:parent.bottom
                width:parent.width-12; anchors.horizontalCenter:parent.horizontalCenter
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                opacity:flash.opacity
                font.pixelSize:root.compact?13:15; font.bold:true
                fontSizeMode:Text.Fit; minimumPixelSize:10
                color: change<0 ? "#ffb594" : "#b8ffde"
                text:root.exhausted ? change+" ♥  →  0" :
                     (root.rescued ? "♥ "+root.labels[3]+"   " : "")+
                     (root.lastSite===0?"⌕ +1  ":root.lastSite===1?root.depotBonus+"  ":
                        root.lastSite===3?"SOS +1   ◇ −2  ":!change?"✚ ±0":"")+
                     (change!==0?(change>0?"+":"")+change+" ♥":"")
            }
        }
        Loadout {
            rooms:true
            Layout.row:expedition.split ? 0 : 2; Layout.column:expedition.split ? 1 : 0
        }
        Item {
            id: scene
            Layout.column:0; Layout.row:expedition.split ? (root.bunker ? 2 : 0) : 3
            Layout.rowSpan:expedition.sideHud ? 4 : 1
            Layout.minimumWidth:expedition.sideHud ? Math.min(196,root.width*.5) : 0
            Layout.preferredWidth:expedition.split ? root.width-expedition.sideWidth : root.width
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 60
            clip: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position:0; color:root.field ? ["#314438","#17333d","#655138","#253d53"][root.themeIndex] : "#253743" }
                    GradientStop { position:1; color:"#11232a" }
                }
            }
            SceneCanvas {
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
                    Scenery.glow(c,cx,cy,r*5,r*4,t<2?"#ffd397":"#9bebff",.52)
                    // Derelict elevated track against the sun. Its gaps and
                    // pylons sit behind the playable diorama, outside fog data.
                    for(let k=0;k<12;k++) {
                        const x=k*w/11,y=h*(.166+.035*Math.sin(k*.47))
                        if(k===3 || k===8)continue
                        c.fillStyle="#8548364b";c.fillRect(x,y,w*.017,h*.25)
                        const next=h*(.166+.035*Math.sin((k+1)*.47))
                        Scenery.line(c,x,y,x+w/11,next,h*.015,"#89452d46")
                        Scenery.line(c,x,y-3,x+w/11,next-3,1,"#e4be8b")
                    }
                    Scenery.skyline(c,w,h,key,["#70546770","#ad1f3a4b","#e2142e37"],true)
                    const fog=c.createLinearGradient(0,h*.27,0,h*.49)
                    fog.addColorStop(0,"#00152d35");fog.addColorStop(1,"#152d35")
                    c.fillStyle=fog;c.fillRect(0,h*.27,w,h*.73)
                    Scenery.sunTrack(c,w,h,key,cx,h*.46,t>=2)
                    const ripples=Scenery.randomFor(key)
                    for(let i=0;i<108;i++){
                        const y=.46+ripples()*.54,x=ripples()
                        c.fillStyle=i%3?"#245aadb3":"#1c9be8dd"
                        c.fillRect(x*w,y*h,w*(.02+ripples()*.07),.6+1.6*y)
                    }
                    Scenery.glow(c,w*.5,h*.578,w*.68,h*.41,"#20bca7",.38)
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
            Rectangle {
                id: shelterLight
                anchors.fill:parent; color:"transparent";opacity:0
                border.width:4; border.color:"#88ebba";radius:12;z:2
                NumberAnimation on opacity { id:shelter;running:false;from:.82;to:0;duration:1350 }
            }
            Repeater {
                model: root.d.support || []
                Button {
                    id: companion
                    required property int index
                    required property int modelData
                    visible: modelData>0
                    objectName: "echoSupport_"+index
                    Text {
                        objectName: "echoArrival_"+companion.index
                        anchors.left: parent.right; anchors.leftMargin: 3
                        anchors.verticalCenter: parent.verticalCenter
                        visible: shelter.running && companion.modelData===2
                        text: "→ "+root.perks[companion.index]
                        Accessible.name:root.effects[companion.index]
                        font.bold:true; font.pixelSize:12; color:"#b3ffdb"
                        style: Text.Outline; styleColor:"#142934"
                    }
                    z: 3
                    x: 5; y: scene.height-(root.compact?5:43)-(4-modelData)*(height+2)
                    width: 52; height: root.compact?24:29
                    Accessible.name: root.effects[index]+" · "+timeLeft.text
                    background: Rectangle {
                        radius: 15; color: "#e610222b"
                        border.color: shelter.running && companion.modelData<3 ? "#96ffd2" : "#77958c"
                        border.width: shelter.running && companion.modelData<3 ? 2 : 1
                    }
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
                readonly property real avatarSize: Math.max(16,Math.min(38,width*.073,height*.108))
                // Leave the centre free for the two rows of explorers.
                readonly property real flank: avatarSize*2.2+2
                readonly property real sideSpace: Math.max(0,scene.width/2-flank-6)
                width: Math.min(scene.width*1.02, (scene.height-(root.compact?0:46))*1.76)
                height: Math.min(scene.height-(root.compact?0:46),width*(expedition.sideHud ? 1.24 : .96))
                anchors.centerIn: parent
                anchors.verticalCenterOffset: root.compact?0:Math.min(16,(scene.height-height)/2-43)
                SceneCanvas {
                    id: terrain
                    // The repair and final choice still take place in the shelter.
                    // Move the existing texture instead of rendering a second map.
                    parent: briefing.visible ? shelterBackdrop : map
                    readonly property int shadowStep: {
                        const sun=atmosphere.sunlight
                        return root.field ? Math.round(-5*sun.direction) : 0
                    }
                    onShadowStepChanged: if (visible) requestPaint()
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
                    match:root.game.id || ""; created:root.game.created || 0
                }
                Item {
                    // Travel follows the projected warning line. Its destination is also drawn when still.
                    id: pulse
                    // The next wave is already in the snapshot. Finish showing
                    // the accepted visit before previewing that next threat.
                    readonly property int victim: trek.moving ?
                        (feedback.lost>=0 ? feedback.lost : root.lastSite) : root.d.target
                    readonly property var site: root.sites[victim]
                    readonly property bool diverted: (trek.moving ? root.d.last?.role : root.selectedRole)===1
                    readonly property point start: root.point(7,5)
                    readonly property point end: diverted || !site ? root.point(11,6) : root.point(site.x,site.y)
                    visible: root.field && !!site && (trek.moving ? !root.assisted(1) : !root.exhausted)
                    readonly property real progress: !visible || !atmosphere.activeScene ? 0 :
                        trek.moving ? 1-Math.hypot(trek.destination.x-trek.cx,trek.destination.y-trek.cy)/
                                      Math.max(1,Math.hypot(trek.heading.x,trek.heading.y)) :
                        atmosphere.phase(1500)
                    // Changing roles redirects only this trace. The terrain stays cached.
                    SceneMotion.Trace {
                        preview: pulse.visible
                        from: Qt.point(pulse.start.x*map.width/1100,(pulse.start.y-30)*map.height/680)
                        to: Qt.point(pulse.end.x*map.width/1100,pulse.end.y*map.height/680)
                        ink: pulse.diverted ? "#adffcf" : "#ff9569"
                    }
                    // A fixed-size light stays on the actual destination even
                    // when decorative movement is disabled. Only tint repaints it.
                    SceneCanvas {
                        objectName:"echoThreat"
                        x:pulse.end.x*map.width/1100-width/2
                        y:pulse.end.y*map.height/680-height/2
                        width:96;height:48
                        scale:Math.max(.5,map.width/650)
                        opacity:atmosphere.activeScene ? .55+.45*pulse.progress : .8
                        readonly property bool safe:pulse.diverted
                        onSafeChanged: requestPaint()
                        onPaint:{
                            const c=getContext("2d")
                            c.reset();c.scale(1,.5)
                            const light=c.createRadialGradient(48,48,0,48,48,48)
                            light.addColorStop(0,"transparent")
                            light.addColorStop(.48,safe?"#bb66ffce":"#dfff6031")
                            light.addColorStop(1,"transparent")
                            c.fillStyle=light;c.fillRect(0,0,96,96)
                        }
                    }
                    Rectangle {
                        x:(pulse.start.x+(pulse.end.x-pulse.start.x)*pulse.progress)*map.width/1100-width/2
                        y:(pulse.start.y-30+(pulse.end.y-pulse.start.y+30)*pulse.progress)*map.height/680-height/2-drop.elevation
                        SceneMotion.GroundShadow {
                            id:drop; width:parent.width
                            elevation:4*pulse.progress*(1-pulse.progress)*map.height*.045
                            y:parent.height*.74+elevation
                        }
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
                    visible: root.protectedMove && !trek.moving && !root.exhausted
                    x: trek.destination.x/1100*map.width-width/2
                    y: trek.destination.y/680*map.height-height/2
                    height: width; width: Math.min(87,map.width*.215); radius: width/2
                    color: "#3565eccd";border.color:"#8bffda";border.width:2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter; anchors.top:parent.bottom
                        anchors.topMargin: root.d.turn>=2 ? 9 : 0
                        text:"◇ −2"; font.pixelSize:13; color:"#adffe8"; font.bold:true; style:Text.Outline; styleColor:"#142024"
                    }
                }
                // One route for the entire party. A resize only reprojects the current position.
                SceneMotion.Travel {
                    id: trek
                    clock: atmosphere
                    smooth: true
                    stride: 125
                    duration: 540
                    // Resolve the visit before updating its destination. On the first
                    // step the old animate binding would otherwise snap to the site.
                    animate: root.lastSite>=0 && !!root.sites[root.lastSite]
                    destination: animate ? root.point(root.sites[root.lastSite].x,root.sites[root.lastSite].y) :
                        root.field ? root.point(6,6) : Qt.point(550,313)
                    onMovingChanged: {
                        if (moving) {
                            impact.stop()
                            flash.opacity=0
                        } else if (animate && atmosphere.travelActive) {
                            impact.restart()
                            echoes.restart()
                            root.cueAt(root.rescued ? "rescue" : root.d.last.damage>0 ? "game-trap" :
                                root.lastSite===0 ? "piece-core" : root.lastSite===3 ? "rescue" : "game-move",
                                map,trek.cx*map.width/1100,trek.cy*map.height/680)
                        }
                    }
                }
                Repeater {
                    model: (root.field || root.bunker) ? (root.game.players?.length || 0) : 0
                    Explorer {
                        id: avatar
                        officeHead: true
                        Accessible.ignored: false
                        lowerRow: index>=2
                        width: map.avatarSize; height: width
                        ArcadeFigure {
                            id: suit
                            objectName: "echoSuit_"+avatar.index
                            styleName: "expedition"; kind: 0
                            poses: 9 // Idle and eight walking poses. Expeditions never enter melee.
                            clock: atmosphere; actorId: avatar.index
                            ink: Info.playerColor(avatar.index)
                            moving: trek.moving; strideFrame: trek.strideFrame
                            course: trek.moving ? Qt.point(trek.heading.x*map.width/1100,trek.heading.y*map.height/680) :
                                Qt.point(0,1)
                            width: avatar.width*1.76; height: width
                            anchors.horizontalCenter: parent.horizontalCenter
                            z: -3
                        }
                        SceneCanvas {
                            id: gearBadge
                            readonly property int gearKind: root.d.gear?.[avatar.index] ?? 0
                            onGearKindChanged: requestPaint()
                            visible: root.game.capacity<=2 || !root.field || avatar.index===root.d.turn
                            width:Math.max(13,avatar.width*.52); height:width
                            x:avatar.index%2===0 ? -6 : avatar.width-width+6
                            y:avatar.height-height*.54
                            onVisibleChanged: if(visible) requestPaint()
                            onPaint: {
                                const c=getContext("2d");c.reset();c.scale(width/96,height/96)
                                Figures.equipment(c,gearBadge.gearKind)
                            }
                        }
                        readonly property bool single: root.game.capacity===1 || (index===2 && root.game.capacity===3)
                        // Close ranks between the two side labels on the northern approach.
                        readonly property real spread: lowerRow ? Math.min(1,Math.max(0,(trek.cy-162)/115)) : 0
                        x: trek.cx/1100*map.width-width/2 +
                           (single ? 0 : (index%2-.5)*(width+7 + spread*(width*1.7-7)))
                        y: trek.cy/680*map.height-suit.height*.86 + (lowerRow ? suit.height+1 : 0)
                        z: lowerRow ? 1 : 0
                        Rectangle {
                            z:-1; x:-width*.4; y:parent.height*.69; radius:width/2
                            width:parent.width*.66; height:width*.33; color:"#80203439"
                            visible: avatar.acting && root.field && (root.d.support||[]).some(t=>t>0)
                            Rectangle {
                                width:parent.width*.53; height:width*1.25;radius:width*.3
                                anchors.horizontalCenter:parent.horizontalCenter
                                y:-height*.8; color:"#293e49";border.color:"#eebd6a"
                                Rectangle { width:parent.width*.86;height:width;radius:width/2;y:-height*.64;
                                    anchors.horizontalCenter:parent.horizontalCenter;color:"#97794f";border.color:"#ffe4a0" }
                            }
                        }
                    }
                }
                ArcadeBurst {
                    id: echoes; visible: root.lastSite>=0 && !trek.moving; anchors.centerIn:flash; width:Math.min(map.width*.26,155);height:width
                    ink: flash.border.color
                }
                Rectangle {
                    id: flash
                    objectName: "echoImpact"
                    visible: root.field && root.lastSite>=0 && opacity>0
                    width: map.width*.10; height: width*.45; radius: width/2
                    color: "transparent"; border.width: 3
                    border.color: (root.d.last?.damage||0)>0 ? "#ff9b70" : "#b9ffa9"
                    x: trek.destination.x/1100*map.width-width/2
                    y: trek.destination.y/680*map.height-height/2
                    opacity: 0
                    SequentialAnimation {
                        id: impact
                        NumberAnimation { target: flash; property: "opacity"; from: 0; to: 1; duration: atmosphere.activeScene ? 90 : 0 }
                        PauseAnimation { duration: feedback.lost>=0 ? 1460 : 760 }
                        NumberAnimation { target: flash; property: "opacity"; to: 0; duration: 280 }
                    }
                }
                Rectangle {
                    id: loss
                    objectName: "echoLoss"
                    readonly property var site: root.sites[feedback.lost]
                    readonly property point pos: site ? root.point(site.x,site.y) : Qt.point(0,0)
                    visible: !!site && flash.visible
                    opacity: flash.opacity
                    x: pos.x*map.width/1100-width/2
                    y: pos.y*map.height/680-height/2
                    width: Math.min(lostName.implicitWidth+18,Math.max(36,Math.min(map.width*.37,
                        2*Math.min(pos.x,1100-pos.x)*map.width/1100-10)))
                    height: Math.max(23,lostName.implicitHeight+6)
                    radius: height/2; color:"#ef401e24"; border.color:"#ffac63"; border.width:2
                    Accessible.role: Accessible.StaticText
                    Accessible.name: site ? "× "+root.labels[feedback.lost] : ""
                    Loader {
                        active: loss.visible && atmosphere.activeScene
                        anchors.horizontalCenter:parent.horizontalCenter
                        anchors.verticalCenter:parent.top
                        width:parent.height*1.6;height:width
                        sourceComponent:SceneMotion.Blaze { sourceIndex:feedback.lost; clock:atmosphere }
                    }
                    Text {
                        id: lostName
                        objectName: "echoLostSite"
                        Accessible.ignored:true
                        anchors.centerIn:parent; width:parent.width-10
                        horizontalAlignment:Text.AlignHCenter
                        text:loss.Accessible.name; color:"#ffe4bc"
                        style:Text.Outline;styleColor:"#642112"
                        font.bold:true;font.pixelSize:root.compact?12:14
                        fontSizeMode:Text.HorizontalFit; minimumPixelSize:10; elide:Text.ElideRight
                    }
                }
                Repeater {
                    id: sitePins
                    model: root.field ? root.sites.length : 0
                    Button {
                        id: pin
                        required property int index
                        readonly property var site: root.sites[index] || ({})
                        readonly property point pos: root.point(site.x || 0,site.y || 0)
                        readonly property bool charging: !!site.relay && root.d.need>0
                        readonly property bool locked: index===0 && root.d.need>0
                        readonly property bool lethal: typeof root.d.moves?.[index]?.[root.selectedRole]==="number" &&
                            root.d.hp+root.d.moves[index][root.selectedRole]===0
                        readonly property bool primary: enabled && !lethal && (charging || index===0 ||
                            (root.canFinishTask && index===root.taskSite && !root.d.need))
                        readonly property bool target: root.d.target===index
                        readonly property bool danger: target && root.selectedRole!==1 && !(site.relay && root.assisted(5))
                        readonly property string bonus: charging && root.selectedRole===3 ? "ϟ" :
                            index===1 && root.selectedRole===1 ? "▣" : index===3 && root.selectedRole===2 ? "♥" : ""
                        readonly property bool cargoFull:!enabled && root.mine && root.d.items?.length===3 &&
                            !site.used && !locked && !root.d.used?.[root.selectedRole] && root.d.food>0 &&
                            (index===1 || (index===0 && root.selectedRole!==3 && !root.assisted(4)))
                        readonly property bool canCopy:cargoFull && index===0 &&
                            typeof root.d.moves?.[0]?.[3]==="number"
                        readonly property string effect: lethal ? root.healthChange(index) : cargoFull ? "▣ 3/3"+(canCopy?"  → ϟ":"") : locked ? "ϟ ×"+root.d.need :
                            (target && !danger ? root.marks[1]+" " : danger ? "! " : "")+root.healthChange(index)+
                            (index===3 ? "  ◇−2" : index===1 ? "  "+root.depotBonus : "")+(pin.bonus ? " →"+pin.bonus+"×2" : "")
                        readonly property string label: (charging?"ϟ ":index===1 && root.d.escort<0?"⚠ ":root.siteMarks[index]+" ")+root.labels[index]
                        readonly property string cost: lethal ? "−1 ▣" : typeof root.d.moves?.[index]?.[root.selectedRole]==="number" ?
                            root.visitCost(1,index) : ""
                        readonly property bool forfeits: enabled && !target && root.d.target>=0 &&
                            root.selectedRole!==1 && !root.assisted(1)
                        // Show the helper where its benefit applies, even after the
                        // arrival cue has faded. The forecast remains authoritative.
                        readonly property var helpers: [0,1,2,3,4,5].filter(k=>{
                            if(!root.assisted(k))return false
                            if(k===0)return root.lastSite<0 && index===root.d.focus
                            if(k===1)return target
                            if(k===3)return index===2
                            if(k===5)return !!site.relay
                            return index===0
                        })
                        objectName: "echoSite_"+index
                        // On short maps the projected sites converge. Let the buttons
                        // use the empty corners of the scene, leaving the party in view.
                        readonly property bool corners: map.height<178
                        readonly property bool west: site.x<6
                        readonly property bool north: site.y<6
                        readonly property real badgeSpace: corners && marker.visible ? marker.width+4 : 0
                        width: corners ? Math.max(0,Math.min(116,map.sideSpace-badgeSpace)) :
                               Math.min(154,Math.max(102,map.width*.30),map.width*.365,
                                        site.x===site.y ? 154 : map.sideSpace)
                        height: Math.max(38,Math.min(48,map.height*.17))
                        x: corners ? map.width/2+(west ? -width-map.flank : map.flank) :
                           Math.max(6,Math.min(map.width-width-6,pos.x/1100*map.width-width/2))
                        y: corners ? (north ? 4 : map.height-height-5) :
                           site.x===site.y ? (site.x<6 ? 4 : map.height-height-5) :
                           Math.max(height+10,Math.min(map.height-height,map.height*.325-height/2))
                        visible: !root.exhausted && !site.used && !(index===0 && (root.d.clues||[]).length>=3)
                        enabled: root.canVisit(index)
                        padding: 2
                        Accessible.name: label+" "+cost+" · "+effect+(locked||charging?" · "+root.power:"")+
                            (forfeits?" · × "+root.labels[root.d.target]:"")+
                            (root.canHelp(index)?" · "+root.effects[root.visitor]:"")+
                            helpers.map(k=>" · "+root.effects[k]).join("")
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 2
                            y: pin.y<10 ? pin.height-7 : -9
                            spacing: -2
                            Repeater {
                                model: pin.helpers
                                Portrait {
                                    required property int modelData
                                    kind: modelData
                                    width: root.compact?16:21
                                }
                            }
                        }
                        scale: down ? .94 : 1
                        background: Rectangle {
                            radius: 9; color: pin.primary ? "#ffdb86" : pin.locked ? "#ec263443" : "#f5112a33"
                            border.width: pin.primary ? 2 : 1
                            border.color: pin.visualFocus ? "white" : pin.cargoFull ? "#ffd078" : pin.danger || pin.lethal ? "#ff8056" : pin.primary ? "#fff0bf" : "#83a99c"
                            Rectangle {
                                anchors.fill:parent; anchors.margins:-4; radius:12; color:"transparent"
                                border.width:2; border.color:"#ffdb96"; visible:pin.primary
                                opacity: visible && atmosphere.activeScene ? .25+.60*atmosphere.pulse(1300) : 1
                            }
                        }
                        contentItem: Item {
                            Text {
                                id: location
                                anchors.left: parent.left; anchors.right: expense.left
                                anchors.rightMargin: expense.width>0 ? 3 : 0
                                height: parent.height*.5; verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: pin.width<110 && !pin.charging && !pin.danger ? root.labels[pin.index] : pin.label
                                font.pixelSize: Math.min(15,Math.max(12,pin.width*.103)); font.bold: true
                                color: pin.primary ? "#302116" : "#fff0ce"
                                fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                            }
                            Text {
                                id: expense
                                height: location.height; anchors.right: parent.right
                                verticalAlignment: Text.AlignVCenter
                                text: pin.cost.replace(" ","")
                                color: pin.primary ? "#50271a" : text.startsWith("+") ? "#aaffc8" : "#f9cf9e"
                                font.pixelSize: Math.min(13,Math.max(10,pin.width*.10)); font.bold: true
                            }
                            Text {
                                anchors.top:location.bottom; anchors.bottom:parent.bottom
                                width: parent.width; horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: pin.effect.replace(/ +/g,"").replace("⌂"," ⌂").replace("→"," ").replace("◇"," ◇")
                                color: pin.primary ? "#50271a" : pin.locked ? "#ffda79" : text.includes("−") ? "#ffad88" : "#b5f7bc"
                                font.pixelSize: Math.min(14,Math.max(12,pin.width*.10)); font.bold: true
                                fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                            }
                        }
                        Portrait {
                            id: marker
                            objectName: "echoVisitor_"+pin.index
                            visible: root.canHelp(pin.index)
                            kind:root.visitor
                            width:root.width<410?24:30
                            x: pin.corners ? (pin.west ? -width-3 : pin.width+3) :
                               pin.site.x===pin.site.y ? pin.width+4 : pin.west ? 0 : pin.width-width
                            y: pin.corners || pin.site.x===pin.site.y ? (pin.height-height)/2 : pin.height+2
                            TapHandler { onTapped:root.visit(pin.index) }
                            scale: visible && atmosphere.activeScene ? .94+.14*atmosphere.pulse(1440) : 1
                        }
                        Rectangle {
                            // Warn once at the site the wave would destroy, including the north site.
                            objectName: "echoAtRisk"
                            x: !pin.corners && pin.y<18 ? -width-3 : (pin.width-width)/2
                            y: pin.corners ? (pin.north ? pin.height : -height) : pin.y<18 ? (pin.height-height)/2 : -height
                            visible: !trek.moving && pin.target && !root.assisted(1) && root.selectedRole!==1
                            color:"#7d3427";border.color:"#ff9a76";radius:5;height:16;width:dangerIcon.implicitWidth+9
                            Text {
                                id:dangerIcon;anchors.centerIn:parent;font.bold:true;font.pixelSize:11;color:"#ffe7d7"
                                text:(pin.site.relay && root.d.need>0?"ϟ":root.siteMarks[pin.index])+" → ×"
                            }
                        }
                        onClicked: root.visit(index)
                    }
                }
            }
        }
        GridLayout {
            Layout.row:expedition.split ? 2 : 4; Layout.column:expedition.split ? 1 : 0
            Layout.fillWidth:true; Layout.minimumWidth:0
            Layout.preferredWidth:expedition.split ? expedition.sideWidth-12 : root.width-12
            Layout.leftMargin:6; Layout.rightMargin:6
            visible:root.field
            opacity: root.exhausted ? .25 : 1
            columns:expedition.split && expedition.sideWidth<230 ? 2 : 4
            rowSpacing:3; columnSpacing:4
            Repeater {
                model: 4
                RadioButton {
                    id: role
                    required property int index
                    indicator: null
                    checked: root.selectedRole===index
                    objectName: "echoRole_"+index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 80
                    Layout.preferredHeight: expedition.split ? 36 : root.compact?40:58
                    padding: 2
                    enabled: root.field && root.mine && !root.d.used?.[index]
                    Accessible.name: root.roles[index]+"  "+root.marks[index]
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: checkable
                    Accessible.checked: checked
                    background: ArcadeKey {
                        control: role; selected: role.checked
                        surface: "#172e35"; ink: root.inks[role.index]
                    }
                    contentItem: Item {
                        // Fallback fonts for symbols can be taller than an entire line of text.
                        Text {
                            width: parent.width; height: parent.height-caption.height
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: root.d.used?.[role.index] ? "✓" : root.marks[role.index]
                            font.pixelSize:root.compact?14:22; fontSizeMode:Text.Fit; minimumPixelSize:9
                            color: root.inks[role.index]; font.bold: true
                        }
                        Text {
                            id: caption
                            width: parent.width; height: Math.min(20,Math.floor(parent.height*.46))
                            anchors.bottom: parent.bottom
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: root.roles[role.index]; color: "#e9f1e4"
                            font.pixelSize:12; fontSizeMode:Text.Fit; minimumPixelSize:9; elide:Text.ElideRight
                        }
                    }
                    onClicked: { root.selectedRole=index; root.cue("game-choose") }
                }
            }
        }
        Loadout {
            rooms:false
            Layout.row:expedition.split ? 1 : 5; Layout.column:expedition.split ? 1 : 0
        }
        RowLayout {
            opacity: root.exhausted ? .25 : 1
            Layout.row:expedition.split ? (root.bunker ? 2 : 3) : 6
            Layout.column:expedition.split ? 1 : 0
            Layout.minimumWidth:0
            Layout.preferredWidth:expedition.split ? expedition.sideWidth-10 : root.width-10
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
                        width: Math.min(42,(expedition.split ? expedition.sideWidth*.115 : root.width*.09)); height: 39; padding: 1
                        enabled: root.mine && code>=0
                        Accessible.name: code<0 ? qsTranslate("ArcadePane","Open") :
                            qsTranslate("CloudBoard","Remove")+" · "+root.labels[code===0?0:1]
                        background: Rectangle {
                            color: root.discard===item.index ? "#703e39" : "#1d3338"
                            radius:7; border.color:item.code>=0?"#d0bb83":"#435759"
                            border.width:root.d.items?.length===3?2:1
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
                    readonly property int rations: Math.min(10-(root.d.food||0),(root.bunker ? (index===0?2:0) : -1)+(root.built(0)?1:0)+(root.d.aid?.[1]?1:0))
                    readonly property int healing: Math.min(8-(root.d.hp||0),(root.bunker && index===1?2:0)+(root.built(1)?1:0)+(root.returningCrew?1:0)+(root.d.aid?.[2]?1:0))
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
                    background: ArcadeKey {
                        control: route; filled: route.primary
                        surface: "#1d353b"; ink: "#ffd381"
                        SceneCanvas {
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
                        text:expedition.sideHud && expedition.sideWidth<255 ? (route.index ? "→" : "⌂") : route.text; color:route.primary?"#332718":"#c5dad6"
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
        function dismiss() {
            const site=sitePins.itemAt(root.meeting)
            root.meeting=-1
            if(site?.visible && site.enabled)site.forceActiveFocus(Qt.BacktabFocusReason)
        }
        onVisibleChanged: if(visible) decline.forceActiveFocus(Qt.TabFocusReason)
        Keys.onEscapePressed: dismiss()
        MouseArea { anchors.fill:parent; onClicked:meetingShade.dismiss() }
        Rectangle {
            anchors.centerIn:parent
            width:Math.min(354,parent.width-16); height:Math.min(parent.height-8,238)
            color:"#152c36"; border.color:"#e4bb73"; radius:16
            MouseArea { anchors.fill:parent }
            Button {
                anchors.right:parent.right; anchors.top:parent.top; z:1
                width:42; height:42; text:"×"; flat:true
                id: leaveEncounter
                objectName:"echoClose"; Accessible.name:qsTranslate("Channels","Close")
                KeyNavigation.tab:decline
                background:Rectangle { color:"transparent"; radius:6; border.width:leaveEncounter.visualFocus?2:0; border.color:"#ffdc8c" }
                contentItem: Text { text:"×"; font.pixelSize:23; horizontalAlignment:Text.AlignHCenter; color:"white" }
                onClicked:meetingShade.dismiss()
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
                        KeyNavigation.tab:accept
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
                        KeyNavigation.tab:leaveEncounter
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
        color: "#102328"
        z: 5
        clip:true
        Item {
            id:shelterBackdrop
            anchors.centerIn:parent
            // In portrait, scale the dim scenery instead of rasterizing the wide
            // off-screen wings at device resolution. Controls stay native size.
            width:Math.max(1,Math.min(960,parent.width,parent.height*1.6))
            height:width*680/1100
            scale:Math.max(1,parent.width/width,parent.height/height)
        }
        Rectangle {
            anchors.fill:parent
            gradient:Gradient {
                GradientStop { position:0; color:"#60102328" }
                GradientStop { position:.32; color:"#da0a2026" }
                GradientStop { position:.63; color:"#c20a2026" }
                GradientStop { position:1; color:"#66102328" }
            }
        }
        Flickable {
            id: briefing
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
                    Layout.preferredHeight:root.game.mode==="radio" && !root.mine ? 174 : Math.max(238,Math.min(root.height-96,375))
                    visible:root.panelOpen; active:visible
                    sourceComponent: EchoPuzzle {
                        panel: root.d.panel || []
                        radio: root.game.mode==="radio"
                        seed: root.d.seed||0
                        mine: root.mine
                        motion: true
                        onFeedback: name => {
                            if (radio) root.pane.dismissActionNotice()
                            root.cue(name)
                        }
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
                        SceneCanvas {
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
                    id: endings
                    readonly property int rowHeight: 48
                    // Use the room left below the actual transcripts, excluding the footer.
                    readonly property bool sideBySide: briefing.height-y < 3*rowHeight+2*rowSpacing
                    columns: sideBySide ? 3 : 1; rowSpacing:9
                    Repeater {
                        model: root.d.choices || []
                        Button {
                            required property int index
                            required property int modelData
                            id: decision
                            objectName: "echoFinal_"+index
                            Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredWidth:100
                            Layout.preferredHeight:endings.sideBySide ? 56 : endings.rowHeight
                            enabled: root.mine
                            readonly property bool chosen: root.d.result===index
                            padding:endings.sideBySide?2:6
                            text: (chosen ? (root.d.success ? "✓ " : "× ") : "") + Info.echoAnswer(modelData)
                            background: Rectangle {
                                color: decision.chosen ? (root.d.success ? "#226a4e" : "#893f38") :
                                    decision.down || decision.hovered ? "#325550" : "#1d393d"
                                radius:9; border.color:decision.visualFocus?"#ffdb80":"#699f96"
                            }
                            contentItem: Text {
                                text:endings.sideBySide?decision.text.replace("   ","\n"):decision.text
                                font.bold:true; color:decision.chosen?"white":root.mine?"#ddf8e9":"#89a59b"
                                horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                                font.pixelSize:endings.sideBySide?12:14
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
