pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery
import "StormScenery.js" as Bridges
import "IslandScenery.js" as Harbour
import "FrontierArt.js" as Village
import "ArcadeFunkenArt.js" as Sparks
import "ConvoyArt.js" as Convoy

ColumnLayout {
    id: example
    required property string gameId
    required property int capacity
    required property string variant
    required property GameBoard elements
    signal pieceHeard(string kind)
    objectName: "gameExample_"+gameId
    spacing: 8
    readonly property bool pieces: gameId==="elements"
    readonly property bool cards: gameId==="loot"
    property real cardArea:Infinity
    readonly property bool units: gameId==="cloud" || gameId==="storm"
    readonly property var names: cards ? Info.lootLabels() : []
    readonly property var hints: cards ? Info.lootHints() : []
    property int selected: cards ? 0 : -1

    // Fixed examples use the actual board artwork. No session state, timers or hidden solutions.
    Item {
        id: scene
        visible: !example.pieces && !example.cards
        Layout.fillWidth: true
        readonly property bool radio: example.gameId==="echo" && example.variant==="radio"
        Layout.preferredHeight: radio ? 174 : Math.round(width*120/340)
        clip: true
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true
        // A figure kind or token name, followed by centre and size in board coordinates.
        readonly property var objects: {
            switch(example.gameId) {
            case "cloud": return [[0,62,38,38],[1,102,38,38],[2,62,79,41],[0,102,79,38]]
            case "storm": return [[1,169,46,44],[1,38,86,39]]
            case "forest": return [["frost",94,29,48],[3,53,60,37],[1,280,60,37],["fire",243,92,47]]
            case "trail":
                if(example.variant==="territory" || example.variant==="baton")return []
                if(example.variant==="loops")return [[2,108,60,37]]
                if(example.variant==="symbiosis")return [[2,265,60,39]]
                if(example.variant==="bounty")return [["star",264,60,42]]
                if(example.variant==="shed")return [["scale",255,60,36],["scale",284,60,36],["scale",313,60,36]]
                return [[2,266,60,32],[3,310,28,40],[4,310,92,40]]
            case "islands": return [["castle",56,55,93],["beacon",279,55,87]]
            case "relic": {
                const pieces=[["water",28,31,44],["relic",46,15,23],["water",28,90,44]]
                if (example.capacity>2)
                    pieces.push(["water",222,62,47],["relic",240,44,25],["water",303,62,47],["receive",267,94,46])
                else pieces.push(["relic",213,58,51],["home",302,54,49])
                return pieces
            }
            case "word": case "draw": return [[1,288,64,73]]
            default: return []
            }
        }
        SceneCanvas {
            id: drawing
            visible:!scene.radio
            anchors.fill: parent
            readonly property string game: example.gameId
            onGameChanged: requestPaint()
            readonly property string variant: example.variant
            onVariantChanged: requestPaint()
            readonly property int seats:example.capacity
            onSeatsChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                if (!visible || width<1 || height<1) return
                const c=getContext("2d")
                c.reset()
                if(game==="storm") Bridges.paint(c,width,height,1,0,0,3,[0,1,2])
                else if(["cloud","forest","islands","word","draw"].includes(game))
                    Scenery.paint(c,width,height,game,0)
                c.setTransform(width/340,0,0,height/120,0,0)
                c.lineCap="round"; c.lineJoin="round"
                const ink="#102037", gold="#ffda71", mint="#8af5d2", paper="#fff3cd", coral="#ff827a"
                function box(x,y,w,h,color) { c.fillStyle=color; c.fillRect(x,y,w,h) }
                function dot(x,y,r,color) {
                    c.beginPath(); c.arc(x,y,r,0,Math.PI*2); c.fillStyle=color; c.fill()
                }
                function line(points,color,weight) {
                    c.beginPath(); c.moveTo(points[0],points[1])
                    for(let i=2;i<points.length;i+=2)c.lineTo(points[i],points[i+1])
                    c.strokeStyle=color; c.lineWidth=weight; c.stroke()
                }
                function arrow(x,y,end,color) {
                    line([x,y,end,y],ink,8); line([end-9,y-7,end,y,end-9,y+7],ink,8)
                    line([x,y,end,y],color,3); line([end-9,y-7,end,y,end-9,y+7],color,3)
                }
                function badge(x,y,w,text,color) {
                    box(x-w/2,y-13,w,26,ink)
                    c.fillStyle=color; c.font="bold 17px sans-serif"; c.textAlign="center"
                    c.fillText(text,x,y+6)
                }
                switch(game) {
                case "convoy":
                    Convoy.sea(c,340,120,5,1)
                    Convoy.ship(c,52,55,26,1,false,mint)
                    arrow(91,56,136,mint)
                    for(let y=0;y<3;y++) for(let x=0;x<3;x++) {
                        if(x!==1 && y!==1)continue
                        box(146+x*22,24+y*22,20,20,"#2b7087")
                        if((x===1 && y===0) || (x===2 && y===1)) dot(156+x*22,34+y*22,5,gold)
                    }
                    badge(176,100,54,"◎ 2",mint)
                    arrow(219,56,250,gold)
                    box(278,42,28,28,"#cf6c56")
                    dot(292,56,7,gold)
                    badge(292,100,54,"✛ 1",gold)
                    break
                case "funken":
                    box(0,0,340,120,"#183c45")
                    for(let n=0;n<4;n++){
                        c.save();c.translate(18+n*76,10);c.scale(.76,.76)
                        Sparks.tile(c,n===0?9:5,n===3?8:10,0,12+n)
                        if(n===1)Sparks.guard(c,61,83,.92,0)
                        c.restore()
                    }
                    badge(171,99,124,"✓   +9 ★   ♟ ↩",gold)
                    break
                case "frontier":
                    box(0,0,340,120,"#426d45")
                    for(let i=0;i<24;i++) Scenery.pine(c,(i*73)%340,10+(i*3)%28,26)
                    Village.house(c,0,48,62,70,"#59cbf7")
                    Village.house(c,1,136,68,61,"#59cbf7")
                    Village.house(c,0,294,57,72,coral)
                    Village.stone(c,94,105,24)
                    arrow(165,64,243,paper)
                    badge(198,32,55,"♟ ♞",gold)
                    break
                case "cloud":
                    for(const y of [40,72]) arrow(135,y,246,paper)
                    box(272,97,62,7,ink); box(274,99,36,3,coral)
                    break
                case "storm": {
                    // Show the actual crossed approach and pair the fox's
                    // insignia on the deployment card with its destination.
                    const path=Bridges.routes(340,120,0,[0,1,2])[1]
                    dot(38,86,27,ink)
                    arrow(64,96,path[33].x,mint)
                    for(let n=33;n>=20;n-=2) {
                        dot(path[n].x,path[n].y,4,ink)
                        dot(path[n].x,path[n].y,2.4,mint)
                    }
                    dot(170,50,27,gold); dot(170,50,24,ink)
                    badge(209,28,38,"×2",gold)
                    for (const [x,y] of [[58,68],[191,67]]) {
                        dot(x,y,14,ink)
                        Bridges.seal(c,x,y,22,1)
                    }
                    break
                }
                case "islands":
                    arrow(106,62,229,gold)
                    dot(311,31,14,ink);dot(311,31,12,gold)
                    line([305,31,317,31],ink,3);line([311,25,311,37],ink,3)
                    break
                case "forest":
                    for(const band of [[26,"#795635"],[19,"#d4aa6b"]]) {
                        line([0,60,340,60],band[1],band[0])
                        line([170,0,170,120],band[1],band[0])
                    }
                    arrow(88,60,126,Info.color(0))
                    c.save(); c.translate(170,60); c.rotate(Math.PI); arrow(-82,0,-44,Info.color(2)); c.restore()
                    c.beginPath(); c.arc(170,60,38,Math.PI,Math.PI*1.86)
                    c.strokeStyle=paper; c.lineWidth=3; c.stroke()
                    line([193,28,205,44,189,43],paper,3)
                    Scenery.forestStar(c,170,60,24)
                    break
                case "relic":
                    box(0,0,340,120,ink)
                    for(let j=0;j<2;j++) {
                        for(let i=0;i<3;i++)
                            box(2+i*57,2+j*59,55,57,i===j+1?"#366058":"#213e55")
                        arrow(51,30+j*59,84,mint)
                    }
                    arrow(97,89,121,mint)
                    badge(150,90,35,"◆1","#88f6ff")
                    box(178,2,160,116,"#1d394d")
                    arrow(245,60,273,gold)
                    if(example.capacity>2) {
                        line([202,87,242,87],mint,4)
                        line([283,87,323,87],mint,4)
                    } else badge(300,101,44,"×2",gold)
                    break
                case "trail": {
                    box(0,0,340,120,"#141d3c")
                    for(let x=0;x<340;x+=16) for(let y=0;y<120;y+=16) dot(x,y,1,"#39426a")
                    function snake(path,body,shine) {
                        line(path,ink,20)
                        line(path,body,15)
                        for(let i=2;i<path.length-2;i+=2)dot(path[i],path[i+1]-2,5,shine)
                        const x=path[path.length-2],y=path[path.length-1]
                        dot(x,y,17,ink);dot(x,y,15,shine)
                        dot(x+6,y-5,3,ink);dot(x+6,y+5,3,ink)
                    }
                    if(variant==="loops") {
                        snake([30,31,49,41,52,61,66,85,94,97,128,95,156,79,167,55,152,32,115,23,80,28,54,49],"#249790",mint)
                        arrow(197,60,242,mint)
                        badge(278,60,49,"+5",gold)
                        break
                    }
                    if(variant==="baton") {
                        snake([16,46,34,53,50,59,68,56,85,44],"#249790",mint)
                        snake([326,56,309,62,291,60,273,51,256,43],"#8156b2","#e9acff")
                        arrow(140,46,198,gold)
                        badge(75,93,88,"1 s   +1",gold)
                        badge(169,93,65,(2.5).toLocaleString(Qt.locale(),"f",1)+" s",paper)
                        if(seats>3) {
                            for(const [x,y] of [[85,44],[256,43]]) {
                                c.beginPath();c.arc(x,y,20,0,Math.PI*2);c.strokeStyle=gold;c.lineWidth=2;c.stroke()
                            }
                            badge(262,93,52,"+3",gold)
                        }
                        break
                    }
                    if(variant==="symbiosis") {
                        snake([18,30,39,34,58,43,78,42,99,36,119,30],"#249790",mint)
                        snake([18,88,40,81,61,76,81,76,100,83,119,90],"#8156b2","#e9acff")
                        Info.mark(c,"symbiosis",119,60,24,paper)
                        for(const y of [30,90])badge(176,y,45,"+5",gold)
                        arrow(202,60,234,mint)
                        break
                    }
                    if(variant==="territory") {
                        for(let i=0;i<10;i++)box(3+i*18,44+18*Math.round(1.3*Math.sin(i*.74)),17,17,"#247d8a")
                        box(188,53,17,17,mint)
                        arrow(218,60,245,mint)
                        Info.mark(c,"territory",270,60,27,mint)
                        badge(310,60,38,"+1",gold)
                    }
                    const body=[]
                    for(let i=0;i<15;i++)body.push(12+i*11,59+24*Math.sin(i*.45))
                    snake(body,"#249790",mint)
                    if(variant==="shed") {
                        line([195,60,209,60,234,23,287,23],mint,4)
                        arrow(276,23,310,mint)
                        line([205,77,222,94],coral,5)
                        line([222,77,205,94],coral,5)
                        Info.mark(c,"shed",262,98,22,mint)
                        badge(297,98,40,"≥6",paper)
                    } else if(variant!=="territory") {
                        arrow(200,60,239,mint)
                        badge(266,21,42,variant==="bounty"?"+3":"+5",gold)
                    }
                    break
                }
                case "neon": {
                    // Reuse the radar symbols. The left marker identifies the mission,
                    // the right column separates a normal point from the extra award.
                    const mode=variant||"classic", classic=mode==="classic", rescue=mode==="rescue"
                    const cyan="#76ecff", violet="#a792ff"
                    box(0,0,340,120,"#11122d")
                    Scenery.glow(c,69,55,120,87,"#6e54fc",.53)
                    for(let i=0;i<12;i++){
                        const y=25+(i*31)%45
                        box(i*10,y,9,83-y,ink)
                        line([10*i,y,i*10+8,y],violet,1)
                        for(let j=y+5;j<79;j+=9)box(i*10+2,j,2,3,"#5576b5")
                    }
                    for(let x=-100;x<510;x+=56)line([63,79,x,120],"#423a80",1)
                    for(let y of [83,90,103])line([0,y,340,y],"#423a80",1)
                    c.save();c.translate(62,90);c.scale(1,.24)
                    dot(0,0,48,cyan);dot(0,0,45,ink);dot(0,0,32,violet);dot(0,0,30,ink)
                    c.restore()
                    Scenery.glow(c,62,54,49,56,cyan,.41)
                    dot(62,51,34,cyan);dot(62,51,32,ink)
                    Info.mark(c,classic?"fire":mode,62,51,46,classic||rescue?coral:cyan)
                    const y=mode==="core"?60:33
                    function award(y,points) {
                        arrow(207,y,237,mint)
                        badge(272,y,50,"+"+points,gold)
                        Info.mark(c,"bounty",308,y,21,gold)
                    }
                    if(classic||rescue) {
                        Info.mark(c,classic?"impact":"rescue",158,y,31,mint)
                        if(classic) {
                            Info.mark(c,"rescue",158,86,31,coral)
                            line([140,102,175,69],coral,3)
                        } else {
                            Info.mark(c,"rescue",136,86,28,mint)
                            line([158,86,168,86],paper,3);line([163,81,163,91],paper,3)
                            dot(186,78,6,paper);line([178,94,180,88,192,88,194,94],paper,4)
                        }
                        award(86,2)
                    } else {
                        badge(158,y,78,Info.neonSeconds(Info.neonHoldTicks(mode)),paper)
                        if(mode==="escort") {
                            Info.mark(c,"baton",158,86,31,cyan)
                            award(86,3)
                        } else if(mode==="control") {
                            Info.mark(c,"clockwise",158,86,29,cyan)
                            badge(222,86,65,"18 s",paper)
                        }
                    }
                    award(y,1)
                    break
                }
                case "draw": case "word":
                    box(18,15,144,90,paper)
                    if(game==="draw") {
                        line([32,27,73,43,105,42,146,26,134,74,90,94,46,75,32,27],ink,4)
                        line([44,68,70,73,89,89,108,72,137,67],"#d86226",4)
                        dot(69,61,4,ink);dot(110,61,4,ink);dot(90,81,6,ink)
                    }
                    arrow(184,60,224,paper)
                    break
                case "evac":
                    box(0,0,340,120,"#102833")
                    for(let i=0;i<5;++i) {
                        line([i*26,0,136+i*14,60,i*26,120],"#2e5056",1)
                        line([340-i*26,0,204-i*14,60,340-i*26,120],"#2e5056",1)
                    }
                    Info.mark(c,"fire",32,60,35,coral)
                    arrow(56,60,82,paper)
                    Info.mark(c,"core",112,60,38,mint)
                    Info.mark(c,"ammo",39,101,21,"#62ebfa")
                    Info.mark(c,"parcel",103,101,20,"#c9bbff")
                    Info.mark(c,"delivery",137,101,20,"#c9bbff")
                    arrow(140,60,166,paper)
                    Info.mark(c,"rescue",202,32,34,gold)
                    line([189,69,202,65,215,69,214,85,202,96,190,85,189,69],mint,3)
                    arrow(232,60,258,paper)
                    line([274,62,294,42,314,62,314,80,274,80,274,62],mint,4)
                    break
                case "echo":
                    box(0,0,340,120,"#14313b")
                    for(let i=0;i<3;i++) {
                        const y=26+34*i, tint=i===1?coral:mint
                        box(15,y-14,126,28,ink)
                        for(let j=0;j<19;j++) {
                            const a=2+((i===1?j*7+4:j*4)%10)
                            line([26+j*5.7,y-a,26+j*5.7,y+a],tint,2)
                        }
                    }
                    line([149,26,166,26,166,94,149,94],mint,3)
                    arrow(172,60,207,mint)
                    dot(264,60,42,"#315b5e"); dot(264,60,35,ink)
                    line([246,61,260,74,285,46],mint,7)
                    break
                }
            }
        }
        Loader {
            anchors.fill:parent
            active:scene.radio
            sourceComponent: Rectangle {
                color:"#14313b"; radius:Theme.controlRadius
                EchoPuzzle {
                    anchors.fill:parent; anchors.margins:4
                    panel:[3,0,1,2,3]
                    seed:0; radio:true; mine:false; motion:false
                }
            }
        }
        ArcadeToken.RelayMark {
            objectName:"relayGrace"
            visible:example.gameId==="trail" && example.variant==="baton"
            remaining:visible ? 5 : 0
            x:scene.width*.343-width/2; y:scene.height*.377-height/2
            width:Math.max(20,scene.width*.088); height:width
        }
        ArcadeToken.RelayMark {
            objectName:"relayPass"
            visible:example.gameId==="trail" && example.variant==="baton"
            x:scene.width*.655-width/2; y:scene.height*.377-height/2
            width:Math.max(20,scene.width*.088); height:width
            remaining:0
        }
        Repeater {
            model:scene.objects
            Loader {
                id:sample
                required property var modelData
                readonly property var code: modelData[0]
                width:scene.width*modelData[3]/340; height:width
                x:scene.width*modelData[1]/340-width/2; y:scene.height*modelData[2]/120-height/2
                sourceComponent: example.gameId==="trail" ? (typeof code==="number" ? pickup : trailMark) : example.gameId==="islands" ? harbour :
                                 typeof code==="number" ? figure : code==="water" ? waterPiece : code==="home" ? home : token
                Component { id:home; Glyph { symbol:"home"; color: Info.color(0) } }
                Component { id:pickup; ArcadeToken.Pickup { kind:sample.code } }
                Component { id:trailMark; ArcadeToken.TrailMark { prize:sample.code==="star"; own:false; ink:"#ff9484" } }
                Component {
                    id: harbour
                    Item {
                        SceneCanvas {
                            anchors.centerIn: parent
                            width: 200; height: width; scale: sample.width/200
                            onPaint: Harbour.paint(getContext("2d"),7,sample.code==="castle"?0:3,"#82efd8")
                        }
                    }
                }
                Component { id:token; ArcadeToken { kind:sample.code; objectName:kind==="receive"?"relicHandoff":"" } }
                Component {
                    id:figure
                    ArcadeFigure {
                        kind:sample.code; ink:"#6fcae0"
                        styleName:["word","draw"].includes(example.gameId) ? "cloud" : example.gameId
                    }
                }
                Component {
                    id:waterPiece
                    Image { source:example.elements.art(sample.code); fillMode:Image.PreserveAspectFit; sourceSize.width:144 }
                }
            }
        }
        Repeater {
            model: example.gameId==="forest" ? 2 : 0
            CrystalHealth {
                required property int index
                width: scene.width*54/340
                x: scene.width*(index ? .78 : .06)
                y: scene.height*(index ? .09 : .83)
                value: index ? to-3 : to-1
            }
        }
        Label {
            visible:example.gameId==="storm"
            x:scene.width*.61; y:scene.height*.46
            text:"» ↑   ⚔ ↑"; color:"#8af5d2"; font.bold:true
            font.pixelSize:Math.round(scene.width*.048); padding:3
            background: Rectangle { radius:5; color:"#102037" }
        }
        Text {
            visible:example.gameId==="word"
            x:scene.width*.065; width:scene.width*.4; height:scene.height
            horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
            objectName:"wordExample"
            //: Write "fox" with a missing letter or syllable, as in the word game.
            text: qsTr("F_x")
            font.letterSpacing: 2
            font.bold:true; font.pixelSize:Theme.fontSize(22); fontSizeMode:Text.Fit; minimumPixelSize:10
            color:"#492a61"
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: example.gameId==="forest"
        spacing: 6
        Repeater {
            model: example.gameId==="forest" ? 2 : 0
            Pane {
                id: enemy
                required property int index
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                padding: 0; leftPadding: 3; rightPadding: 5
                background: Rectangle { radius: Theme.panelRadius; color: Theme.raised }
                contentItem: RowLayout {
                    spacing: 4
                    ArcadeFigure {
                        Layout.preferredWidth: 34; Layout.preferredHeight: 38
                        kind: enemy.index ? 4 : 0; styleName: "forest"
                    }
                    Label {
                        objectName: "crystalKind_"+enemy.index
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: enemy.index ? qsTr("Boss") : qsTr("Enemy")
                        color: Theme.text; font.pixelSize: Theme.fontSize(13); wrapMode: Text.Wrap
                    }
                    Label {
                        objectName: "crystalCost_"+enemy.index
                        font.pixelSize: Theme.fontSize(14); font.bold: true
                        color: "#fff8de"; padding: 5
                        text: enemy.index ? "−3 ♥" : "−1 ♥"
                        background: Rectangle { radius: height/2; color: "#841d39" }
                    }
                }
            }
        }
    }
    // A single, local move uses the same legal destinations and impact sequence
    // as a match. Only the two revealed fighters are part of the example.
    GridLayout {
        columns:2
        visible:example.pieces || example.gameId==="relic"
        Layout.fillWidth:true
        columnSpacing:example.pieces ? 14 : 6
        Loader {
            id: exercise
            active:example.pieces
            visible:active
            Layout.preferredWidth:Math.max(132,Math.min(186,example.width*.49))
            Layout.preferredHeight:Layout.preferredWidth
            Layout.rowSpan:2
            sourceComponent:GameBoard {
                objectName:"elementsPractice"
                identity:"a"
                property int destination:-1
                myTurn:destination<0
                game: {
                    const [attack,defence,effect]=[
                        ["water","fire","extinguish"],["fire","ice","melt"],["ice","water","freeze"]
                    ][Math.max(0,example.selected-3)]
                    const board=[{},{owner:"b",kind:defence},{},{},{},{},{},{},{}]
                    board[destination<0 ? 4 : destination]={owner:identity,kind:attack}
                    return {
                        id:"example-"+attack,width:3,arcade:true,connected:true,phase:"playing",
                        players:[{id:identity,team:0,name:qsTranslate("Channels","Move")},{id:"b",team:1,name:qsTr("Enemy")}],
                        sides:[0,1],board:board,turn:destination<0 ? identity : "",round:destination<0 ? 1 : 2,
                        lastBattle:destination===1 ? {number:1,from:4,to:1,attacker:identity,defender:"b",
                            attack:attack,defence:defence,winner:identity,effect:effect} : {}
                    }
                }
                onCellPicked: cell => {
                    if(cell===4) selected=selected<0 ? cell : -1
                    else if(legal(cell)) {
                        selected=-1
                        destination=cell
                    }
                }
            }
        }
        Item {
            Layout.alignment:Qt.AlignHCenter
            Layout.preferredWidth:example.pieces && example.width<270 ? 54 : 78
            Layout.preferredHeight:Layout.preferredWidth
            ElementsIcon {
                objectName:"gameHelpElements"
                anchors.fill:parent
                visible:!reset.visible
            }
            ActionButton {
                id:reset
                objectName:"elementsPracticeReset"
                anchors.centerIn:parent
                width:54; height:54
                visible:!!exercise.item && !exercise.item.myTurn && !exercise.item.effectRunning
                text:qsTranslate("ArcadePane","Play again")
                glyph:"arcade-clockwise"; iconOnly:true; hints:false; primary:true
                onClicked:exercise.item.destination=-1
            }
        }
        Label {
            Layout.fillWidth:true; Layout.minimumWidth:0
            text:qsTranslate("GamePane","Water beats Fire. Fire beats Ice. Ice beats Water.")
            horizontalAlignment:example.pieces ? Text.AlignHCenter : Text.AlignLeft
            wrapMode:Text.Wrap; color:Theme.text; font.pixelSize:Theme.fontSize(14)
        }
    }
    Row {
        Layout.alignment:Qt.AlignHCenter
        visible:example.units
        LayoutMirroring.enabled:false; LayoutMirroring.childrenInherit:true
        spacing:4
        Repeater {
            model: example.units ? [0,1,2,0] : []
            Row {
                required property int index
                required property int modelData
                spacing:4
                Label {
                    visible:parent.index>0; text:"›"; color:Theme.accent
                    font.pixelSize:25; font.bold:true; anchors.verticalCenter:parent.verticalCenter
                }
                ArcadeFigure {
                    width:Math.min(43,example.width*.17); height:width
                    kind:parent.modelData; styleName:example.gameId; ink:"#6fcae0"
                    Accessible.role:Accessible.Graphic
                    Accessible.name:[qsTranslate("CloudBoard","Sprout"),qsTranslate("CloudBoard","Fox"),
                                     qsTranslate("CloudBoard","Giant")][parent.modelData]
                }
            }
        }
    }
    readonly property Component piecePicker: GridLayout {
        id: picker
        columns:width>=480 ? 6 : 3
        columnSpacing:6; rowSpacing:6
        Repeater {
            model:["neutral","trap","core","water","fire","ice"]
            Button {
                id: piece
                required property int index
                required property string modelData
                objectName:"examplePiece_"+modelData
                Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredWidth:90
                readonly property int artSize: picker.columns===6 ? 34 : 46
                Layout.preferredHeight:artSize+pieceLabel.implicitHeight+10; padding:4
                Accessible.name:example.elements.label(modelData)
                onClicked: {
                    example.selected=example.selected===index ? -1 : index
                    exercise.item.destination=-1
                    exercise.item.selected=example.selected>=3 ? 4 : -1
                    example.pieceHeard(modelData)
                }
                background:Rectangle {
                    radius:Theme.panelRadius; color:piece.down?Theme.input:Theme.raised
                    border.width:2
                    border.color:piece.visualFocus || piece.index===example.selected?Theme.accent:"transparent"
                }
                contentItem:ColumnLayout {
                    spacing:2
                    Image {
                        source:example.elements.art(piece.modelData); sourceSize:Qt.size(128,128)
                        fillMode:Image.PreserveAspectFit
                        Layout.preferredWidth:piece.artSize; Layout.preferredHeight:piece.artSize; Layout.alignment:Qt.AlignHCenter
                    }
                    Label {
                        id:pieceLabel
                        Layout.fillWidth:true; Layout.minimumWidth:0
                        horizontalAlignment:Text.AlignHCenter
                        text:example.elements.label(piece.modelData)
                        color:Theme.text; font.pixelSize:Theme.fontSize(13)
                        wrapMode:Text.Wrap
                    }
                }
            }
        }
    }
    GridLayout {
        id: deck
        visible: example.cards
        Layout.fillWidth:true; Layout.topMargin:example.cards?5:0
        readonly property int rowsNeeded:Math.max(1,Math.ceil(example.names.length/columns))
        readonly property real cardHeight:Math.max(54,Math.floor(
            (example.cardArea-Layout.topMargin-(rowsNeeded-1)*rowSpacing)/rowsNeeded))
        columns: 4
        rowSpacing: 7; columnSpacing: 4
        Repeater {
            model:example.names
            LootCard {
                required property int index
                required property string modelData
                objectName:"exampleCard_"+index
                code:index; text:modelData; hint:example.hints[index]
                marked:example.selected===index
                Layout.fillWidth:true; Layout.minimumWidth:0
                Layout.preferredWidth:78; Layout.preferredHeight:Math.min(106,deck.cardHeight,example.width*.303)
                onClicked:example.selected=index
            }
        }
    }
    readonly property string detail: {
        if (!cards && !pieces) return ""
        if(example.cards)
            return example.names[example.selected]+" · "+example.hints[example.selected]
        switch(example.selected) {
        case 0: return qsTranslate("GamePane","Choose its element in its first fight. Ties let you choose again.")
        case 1: return qsTranslate("GamePane","Stays put. Defeats every attacker.")
        case 2: return qsTranslate("GamePane","Stays put. Protect it to stay in the game.")
        case 3: return qsTranslate("GamePane","Water extinguishes Fire")
        case 4: return qsTranslate("GamePane","Fire melts Ice")
        case 5: return qsTranslate("GamePane","Ice freezes Water")
        default:
            if (example.capacity<=2)
                return qsTranslate("GamePane","Choose Trap, then Core. Move one square. Capture the other Core to win.")
            return qsTranslate("GamePane","Place trap")+" → "+qsTranslate("GamePane","Place core")
                   +"\n"+qsTranslate("Channels","Move")+" 1  ↑ ↓ ← →"
        }
    }
}
