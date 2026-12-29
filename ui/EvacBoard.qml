pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scene

ArcadeBoard {
    id: root
    readonly property bool mine: game.phase==="playing" && seat===d.turn
    readonly property bool down: d.hp?.includes(0) ?? false
    readonly property bool ready: d.at===12 && d.cargo>=2 && !down
    readonly property bool wide: width>height*1.38 && width>=520
    readonly property bool compact: height<465
    readonly property real edge: Math.max(100,Math.min(wide?width-168:width-8,
        height-(wide?8:crew.height+actions.height+brief.height+meter.height+16),605))
    readonly property real rail: wide?Math.min(252,width-edge-10):width
    readonly property bool effectRunning: flightX.running || flightY.running || pulse.running || sweep.running
    function distance(i) {
        return Math.abs(Math.floor(i/5)-Math.floor(d.at/5))+Math.abs(i%5-d.at%5)
    }
    readonly property bool unseen: !!d.risk?.some((v,i)=>v<0 && distance(i)<=2)
    readonly property color mint:"#75f1db"
    readonly property color gold:"#ffcf71"
    readonly property color warning:"#ff806d"
    readonly property int step: d.air??23
    property int previousScans: -1
    property int previousCargo: -1
    property bool entered:false
    Component.onCompleted: {
        previousScans=d.scans;previousCargo=d.cargo;entered=true
    }
    onStepChanged: {
        if(!entered || !visible || !d.hp || d.last<0)return
        const scan=previousScans>d.scans, found=d.cargo>previousCargo
        if(scan)sweep.restart()
        if(d.damage || found || d.shield)pulse.restart()
        turnContact(d.last,scan?"game-phase":found?"game-coins":d.damage?"game-trap":
                    d.shield?"game-ward":"",squad,squad.width/2,squad.height/2)
        previousScans=d.scans;previousCargo=d.cargo
    }
    Rectangle {
        anchors.fill:parent
        gradient:Gradient {
            GradientStop {position:0;color:"#1d3d51"}
            GradientStop {position:.6;color:"#102031"}
            GradientStop {position:1;color:"#0c1525"}
        }
    }
    component Caption: Text {
        color:"#edf9ff";font.bold:true;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
        font.pixelSize:root.compact?12:15;minimumPixelSize:9;fontSizeMode:Text.Fit;textFormat:Text.PlainText
    }
    Item {
        id:sidebar
        width:root.rail;height:parent.height
        x:root.wide?(root.width+root.edge-width)/2:0
        Row {
            id:crew
            width:parent.width-8;anchors.horizontalCenter:parent.horizontalCenter
            height:root.compact?52:Math.min(85,root.height*.123)
            y:5
            Repeater {
                model:root.game.players?.length??0
                Item {
                    id:unit
                    required property int index
                    width:crew.width/Math.max(1,root.game.players.length);height:crew.height
                    readonly property bool turn:index===root.d.turn
                    ArcadeAvatar {
                        id:face
                        width:Math.min(unit.width-9,unit.height*.66);height:width
                        anchors.horizontalCenter:parent.horizontalCenter;y:5
                        pane:root.pane;seat:unit.index;turnMarker:unit.turn
                        opacity:root.d.hp?.[unit.index]?1:.42
                        Accessible.description:unit.turn?Info.turnLabel(root.game.players,root.seat,unit.index):""
                    }
                    Row {
                        anchors.horizontalCenter:face.horizontalCenter;anchors.bottom:face.bottom
                        spacing:2
                        Repeater {
                            model:5
                            Rectangle {
                                required property int index
                                width:Math.max(4,(face.width-8)/5);height:4;radius:1
                                color:index<root.d.hp?.[unit.index]?root.mint:"#263344"
                            }
                        }
                    }
                    Caption {
                        anchors.top:face.bottom;anchors.bottom:parent.bottom;width:parent.width-2
                        text:face.name;color:unit.turn?root.gold:"#b6d2e0";elide:Text.ElideRight;font.pixelSize:13
                    }
                }
            }
        }
        Caption {
            id:brief
            anchors.top:crew.bottom;width:parent.width;height:root.compact?22:34
            text:root.down?qsTranslate("EchoBoard","Rescue")+"   ✚":
                root.ready?qsTranslate("EchoBoard","Evacuate survivors"):
                qsTranslate("EchoBoard","Bring supplies back to the bunker")
            color:root.down?root.warning:root.gold;wrapMode:Text.WordWrap;maximumLineCount:2
        }
        Item {
            id:meter
            anchors.top:brief.bottom;anchors.horizontalCenter:parent.horizontalCenter
            width:Math.min(480,parent.width-24);height:root.compact?23:32
            Caption {width:parent.width*.33;height:parent.height;text:"◆ "+root.d.cargo+(root.d.cargo>=2?" ✓":" / 2");color:root.gold}
            Caption {x:parent.width*.33;width:parent.width*.32;height:parent.height;text:"O₂ "+root.step;color:root.step<=root.distance(12)+4?root.warning:root.mint}
            Caption {x:parent.width*.65;width:parent.width*.35;height:parent.height;text:"⌂  "+root.distance(12)+(root.d.shield?"  ⬡":"");color:root.mint}
            Rectangle {
                width:parent.width;height:3;anchors.bottom:parent.bottom;color:"#355468"
                Rectangle {height:3;width:parent.width*root.step/23;color:root.step<=root.distance(12)+4?root.warning:root.mint}
            }
        }
        component Order: Button {
            id:key
            required property string op
            required property color ink
            objectName:"evac"+op[0].toUpperCase()+op.slice(1)
            width:root.wide?actions.width:(actions.width-actions.spacing*2)/3
            height:root.wide?Math.max(34,Math.min(56,(sidebar.height-meter.y-meter.height-21)/3)):root.compact?43:53
            enabled:root.mine
            onClicked:root.play({op})
            background:ArcadeKey {control:key;ink:key.ink;filled:key.op==="extract" && key.enabled}
            contentItem:Caption {
                text:key.text
                color:!key.enabled?"#88a4b1":key.op==="extract"?"#102031":key.ink
            }
        }
        Grid {
            id:actions
            anchors.bottom:parent.bottom;anchors.bottomMargin:5;anchors.horizontalCenter:parent.horizontalCenter
            columns:root.wide?1:3;spacing:5;width:Math.min(550,parent.width-12)
            Order {
                op:"scan";ink:root.mint;text:"⌖  "+qsTranslate("EchoBoard","Scout")+"  "+root.d.scans
                enabled:root.mine && root.d.scans>0 && root.unseen
            }
            Order {
                op:"cover";ink:"#a0beff";text:"⬡  "+qsTranslate("EchoBoard","Guard")+"  2"
                enabled:root.mine && !root.d.shield
            }
            Order {
                op:root.down?"rescue":"extract";ink:root.down?root.warning:root.gold
                text:root.down?"✚  "+qsTranslate("EchoBoard","Rescue"):"⌂  "+qsTranslate("EchoBoard","Bunker")
                enabled:root.mine && (root.down || root.ready)
            }
        }
    }
    Item {
        id:map
        width:root.edge;height:width
        x:(root.width-width-(root.wide?sidebar.width:0))/2
        y:root.wide?(parent.height-height)/2:meter.y+meter.height+(actions.y-meter.y-meter.height-height)/2
        readonly property real cell:width/5
        // The entire unmoving district shares a single texture. Paint again only
        // when reconnaissance changes, never during the walk or a clock tick.
        SceneCanvas {
            anchors.fill:parent
            readonly property string layout:[root.game.id,root.d.risk,root.d.nodes].join("/")
            onLayoutChanged:requestPaint()
            onPaint:{
                if(width<1 || !root.d.risk)return
                const c=getContext("2d"),random=Scene.randomFor(Scene.seedFor(root.game.id,"evac"))
                c.reset();c.scale(width/500,height/500)
                c.fillStyle="#101e2b";c.fillRect(0,0,500,500)
                for(let i=0;i<25;i++){
                    const risk=root.d.risk[i],depot=root.d.nodes.includes(i),pad=i===12
                    c.save();c.translate(i%5*100,Math.floor(i/5)*100)
                    const ground=pad?"#19525b":depot?"#533f36":risk<0?"#243449":risk===0?"#244654":"#522e3a"
                    Scene.box(c,4,4,92,92,7,ground)
                    // Raised buildings, parapets, service lanes and lit windows.
                    for(const x of [10,62])for(const y of [16,61]) {
                        const h=12+random()*16,w=18+random()*11,lit=random()
                        c.fillStyle="#5002121a";c.fillRect(x+6,y+6,w+3,h+3)
                        c.fillStyle="#101e30";c.fillRect(x,y,w,h+6)
                        c.fillStyle=risk<0?"#31455b":"#54717b";c.fillRect(x,y-5,w,h)
                        c.fillStyle="#73233546";c.fillRect(x+3,y-2,w-6,h-6)
                        c.fillStyle=lit>.7?"#e0b16a":"#597787";c.fillRect(x+2,y+h-3,5,2)
                    }
                    if(depot) {
                        Scene.glow(c,50,48,48,48,"#ffb831",.58)
                        Scene.oval(c,"#532915",50,71,26,8)
                        Scene.polygon(c,"#ed9236",[29,33,50,40,50,72,29,60])
                        Scene.polygon(c,"#af5526",[50,40,71,33,71,60,50,72])
                        Scene.polygon(c,"#ffe096",[29,33,51,23,71,33,50,43])
                        Scene.polygon(c,"#754538",[37,29,43,26,63,37,63,65,57,69,57,39])
                        Scene.line(c,30,34,30,59,3,"#ffe592")
                        Scene.line(c,40,41,40,64,5,"#5e3a32")
                    } else if(pad) {
                        Scene.oval(c,"#102633",50,51,34,34)
                        Scene.oval(c,"#80edd6",50,48,33,33)
                        Scene.oval(c,"#143c47",50,48,30,30)
                        for(const x of [39,61])Scene.line(c,x,34,x,62,6,"#d1fff0")
                        Scene.line(c,39,48,61,48,6,"#d1fff0")
                    } else if(risk>0) {
                        Scene.glow(c,50,44,47,45,"#fc5c5b",.48)
                        Scene.polygon(c,"#ff9b76",[50,20,76,65,24,65])
                        Scene.line(c,50,34,50,50,5,"#511e32")
                        Scene.oval(c,"#511e32",50,58,3,3)
                    }
                    c.restore()
                }
            }
        }
        Repeater {
            model:25
            Button {
                id:sector
                required property int index
                objectName:"evacStep_"+index
                readonly property bool node:!!root.d.nodes?.includes(index)
                readonly property bool pad:index===12
                readonly property int risk:root.d.risk?.[index]??-1
                readonly property bool nearby:root.distance(index)===1
                readonly property bool here:index===root.d.at
                width:map.cell-3;height:width;x:1.5+(index%5)*map.cell;y:1.5+Math.floor(index/5)*map.cell
                enabled:root.mine && nearby
                Accessible.name:qsTranslate("EchoBoard","Sector %1").arg(index+1)+" "+
                    (pad?qsTranslate("EchoBoard","Bunker"):node?qsTranslate("EchoBoard","Supplies"):"")+" "+(risk<0?"?":risk)
                onClicked:root.play({op:"step",at:index})
                background:Rectangle {
                    radius:7
                    border.width:sector.enabled?2:1
                    border.color:sector.enabled?(sector.hovered?"white":root.mint):
                        sector.node?"#ca9855":sector.nearby?"#558f9f":"transparent"
                    color:sector.down?"#448ffbda":sector.enabled?"#1450fffb":"transparent"
                }
                contentItem:Item {
                    Caption {
                        anchors.centerIn:parent;visible:!sector.here && sector.nearby && !sector.node && !sector.pad && sector.risk<=0
                        font.pixelSize:Math.min(30,sector.width*.4)
                        text:sector.risk<0?"?":"✓";color:sector.risk<0?"#bed3e5":root.mint
                    }
                    Caption {
                        anchors.right:parent.right;anchors.bottom:parent.bottom
                        visible:sector.risk>0;text:"−"+sector.risk;color:"#ffdbca"
                        style:Text.Outline;styleColor:"#4c172b"
                        font.pixelSize:Math.min(16,sector.width*.23)
                    }
                }
            }
        }
        Item {
            id:squad
            width:map.cell;height:width
            property real col:(root.d.at??12)%5
            property real row:Math.floor((root.d.at??12)/5)
            x:col*width;y:row*height
            Behavior on col { NumberAnimation {id:flightX;duration:300;easing.type:Easing.InOutCubic} }
            Behavior on row { NumberAnimation {id:flightY;duration:300;easing.type:Easing.InOutCubic} }
            Rectangle {
                id:wave;width:parent.width*.64;height:width;radius:width/2
                anchors.centerIn:parent;opacity:0;border.color:root.mint;border.width:2;color:"transparent"
                ParallelAnimation {
                    id:sweep
                    NumberAnimation {target:wave;property:"scale";from:1;to:6;duration:650}
                    NumberAnimation {target:wave;property:"opacity";from:.9;to:0;duration:650}
                }
            }
            Rectangle {
                anchors.centerIn:parent;width:parent.width*.72;height:width;radius:width/2
                color:"#112b42";border.width:root.d.shield?4:2;border.color:root.d.shield?"#9bbaff":root.gold
                ArcadeAvatar {
                    anchors.centerIn:parent;width:parent.width*.84;height:width
                    pane:root.pane;seat:root.d.turn??0
                }
            }
            ArcadeBurst {id:pulse;anchors.centerIn:parent;width:parent.width*1.5;height:width;ink:root.d.damage?root.warning:root.gold}
        }
    }
}
