import QtQuick
import "ArcadeInfo.js" as Info
import Squad.Scene 1.0

// Fixed internal coordinates keep bevels, lighting and silhouettes consistent at any zoom.
SceneCanvas {
    id: token
    // Match the portrait ring inside the team rim. A rounded foot identifies
    // your own fighters even when the two colours look similar.
    component PieceBase: Rectangle {
        required property bool own
        required property int side
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * .80
        width: parent.width * (side >= 0 ? .94 : .76)
        height: parent.height * (side >= 0 ? .20 : .17)
        radius: own ? height / 2 : Math.min(2, height * .22)
        border.color: side >= 0 ? Info.color(side) : Qt.darker(color, 1.4)
        border.width: side >= 0 ? Math.min(1.6, height * .24) : 1
    }
    // One static strip. Empty outlines keep their place when a life is lost.
    component Hearts: SceneCanvas {
        required property int remaining
        required property int slots
        required property int size
        required property color tint
        implicitWidth: slots * size
        implicitHeight: size
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTranslate("ArcadePane","Lives")+" "+remaining+"/"+slots
        onRemainingChanged: requestPaint()
        onTintChanged: requestPaint()
        onPaint: {
            const c=getContext("2d")
            c.reset()
            c.scale(width/(slots*16),height/16)
            c.fillStyle=c.strokeStyle=tint
            c.lineWidth=1.5
            c.lineJoin="round"
            for(let i=0;i<slots;i++) {
                c.beginPath()
                c.moveTo(8,14)
                c.bezierCurveTo(-2,6,4,-1,8,5)
                c.bezierCurveTo(12,-1,18,6,8,14)
                c.closePath()
                if(i<remaining)c.fill()
                c.stroke()
                c.translate(16,0)
            }
        }
    }
    // Both lane games use the same three counters. The smaller figure is
    // always an opponent, even while choosing a unit before the first fight.
    component Advantage: Row {
        id: edge
        required property int kind
        required property color rival
        required property string styleName
        height: 22
        Accessible.ignored: true
        Text {
            text:"›"; color:"#afffda"; font.bold:true; font.pixelSize:edge.height
            anchors.verticalCenter:parent.verticalCenter
        }
        ArcadeFigure {
            height:edge.height; width:height
            kind:(edge.kind+1)%3; ink:edge.rival; styleName:edge.styleName; mirrored:true
        }
    }
    // The host changes the five notches only every half second. A locked
    // baton and a catchable one differ in both silhouette and colour.
    component RelayMark: Rectangle {
        id: medal
        required property int remaining
        property string carrier: ""
        readonly property bool locked: remaining>0
        implicitWidth:24; implicitHeight:width; radius:width/2
        color:locked ? "#152338" : "#ffda65"
        border.width:1; border.color:locked ? "#94b6ca" : "#fff3c4"
        Accessible.role:Accessible.Graphic
        Accessible.name:qsTranslate("ArcadeInfo","Relay")+" "+carrier+" · "+
            (locked ? (remaining/2).toLocaleString(Qt.locale(),"f",remaining%2)+" s" : qsTranslate("ForestBoard","Ready"))
        Glyph {
            anchors.centerIn:parent
            width:parent.width*(medal.locked ? .62 : .78); height:width
            symbol:medal.locked ? "lock" : "arcade-baton"
            color:medal.locked ? "#fff3c4" : "#30200b"
            Accessible.ignored:true
        }
        Repeater {
            model:medal.remaining
            Rectangle {
                required property int index
                width:medal.width*.13;height:width;radius:width/2
                x:(medal.width-width)/2+medal.width*.42*Math.sin(index*Math.PI*.4)
                y:(medal.width-width)/2-medal.width*.42*Math.cos(index*Math.PI*.4)
                color:"#ffe68c"
            }
        }
    }
    // A counter stays numeric when a system font has no game symbols.
    component Counter: Text {
        id: counter
        required property string mark
        font.bold:true
        font.pixelSize:14
        leftPadding:font.pixelSize+3
        Accessible.role:Accessible.StaticText
        Glyph {
            width:counter.font.pixelSize; height:width
            anchors.verticalCenter:parent.verticalCenter
            symbol:"arcade-"+counter.mark; color:counter.color
            Accessible.ignored:true
        }
    }
    // A single, cached face for the airborne prize, prices and tiny HUD icons.
    component Coin: SceneFigure {
        design: "coin"
        pixels: 64
        implicitWidth: 17; implicitHeight: implicitWidth
        onPaintPose: brush=>{
            brush.oval(48,52,43,43,"#a8501e","#321b23")
            brush.oval(48,45,41,41,"#ffbf43","#fff2ac")
            brush.oval(48,45,33,33,"#db7d21","#fff099")
            brush.path([48,17,66,45,48,74,30,45],"#ffe593","#6b3b20",2)
            brush.path([48,17,48,74,30,45],"#fffad1","",0)
            brush.path([48,74,66,45,48,45],"#f1ab34","",0)
        }
    }
    // Only another snake can score a star or collide with a shed scale.
    component TrailMark: SceneFigure {
        required property bool prize
        required property bool own
        required property string ink
        objectName:"trailMark"
        design:"trail/"+(prize?"prize":"scale")+"/"+(own?"own":prize?"gold":ink)
        pixels:64
        Accessible.role:Accessible.Graphic
        Accessible.ignored:own
        Accessible.name:prize ? qsTranslate("ArcadeInfo","Bounty")+" +3" : qsTranslate("ArcadePane","Crashes")
        onPaintPose:c=>{
            const star=[48,4,60,35,92,48,60,61,48,92,36,61,4,48,36,35,48,4]
            const spike=[7,8,48,23,89,8,74,48,89,88,48,73,7,88,22,48,7,8]
            if(own) {
                c.path(prize?star:spike,"#70151a3a","#9aafc9",6)
            } else if(prize) {
                c.path(star,"#ffb438","#653213",8)
                c.path([48,5,60,35,90,48,48,48,35,61,6,48,36,35],"#ffec85","",0)
                c.path([48,25,55,41,70,48,55,54,48,71,41,54,26,48,41,41],"white","",0)
            } else {
                c.path(spike,"#532137","#ff8c70",8)
                c.path([16,16,48,48,80,16,48,30],"#ffd4ba","",0)
                c.oval(48,48,15,15,ink,"#160d31")
            }
        }
    }
    component Pickup: SceneFigure {
        id: pickup
        required property int kind
        pixels:64
        design:"trail/"+kind
        onPaintPose: c=>{
            if(kind<3) {
                c.oval(48,48,46,46,"#101f32","")
                c.oval(48,48,40,40,["#ff9379","#9deca6","#ffd168"][kind],"")
                if(!kind)c.oval(35,32,12,10,"#fff3ce","")
                return
            }
            const shield=kind===3, tint=shield?"#56edff":"#dc9aff"
            c.oval(48,48,48,48,shield?"#2256edff":"#30d27dff","")
            c.oval(48,48,40,40,shield?"#6756edff":"#88cf76ff","")
            c.oval(48,48,33,33,tint,"")
            c.oval(48,48,28,28,"#182142","")
            if(shield) {
                c.path([48,26,68,33,65,54,58,65,48,72,38,65,31,54,28,33],"#e5ffff","",0)
                c.path([48,33,61,37,59,53,55,60,48,65],"#41c3ed","",0)
            } else {
                c.path([34,33,34,52,38,60,43,64,53,64,58,60,62,52,62,33],"",tint,11)
                for(const x of [34,62])c.path([x-6,29,x+6,29,x+6,41,x-6,41],"white","",0)
            }
        }
        Text {
            anchors.centerIn:parent
            objectName:"fruitPoints"
            visible:pickup.kind===1 || pickup.kind===2
            text:pickup.kind===1?"2":"5"
            font.pixelSize:Math.round(pickup.width*.73);font.bold:true;color:"#112435"
        }
    }
    required property string kind
    property int level: 1
    property bool poisoned: false
    property bool enhanced: false
    property bool opened: false
    property bool damaged: false
    property color accent: ({fire:"#ff7544",frost:"#60dfff",bolt:"#cd8cff",wind:"#6af1bc",
                             chest:"#ffd069",relic:"#ffe596"})[kind] || "#80daff"
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onKindChanged: requestPaint()
    onLevelChanged: requestPaint()
    onPoisonedChanged: requestPaint()
    onEnhancedChanged: requestPaint()
    onDamagedChanged: requestPaint()
    onOpenedChanged: requestPaint()
    onAccentChanged: requestPaint()
    onPaint: {
        const c=getContext("2d")
        c.reset()
        c.scale(width/100,height/100)
        const edge="#211628", gold="#ffbb51", sun="#fff5be", a=accent
        function face(v,fill,line,lw) {
            c.beginPath(); c.moveTo(v[0],v[1])
            for(let i=2;i<v.length;i+=2)c.lineTo(v[i],v[i+1])
            c.closePath(); c.fillStyle=fill;c.fill()
            if(line){c.lineWidth=lw||2;c.strokeStyle=line;c.stroke()}
        }
        function orb(x,y,r,fill,stroke,lw) {
            c.beginPath();c.arc(x,y,r,0,Math.PI*2);c.fillStyle=fill;c.fill()
            if(stroke){c.lineWidth=lw||2;c.strokeStyle=stroke;c.stroke()}
        }
        function halo(x,y,r,color) {
            const glow=c.createRadialGradient(x,y,0,x,y,r)
            glow.addColorStop(0,color);glow.addColorStop(1,"transparent");orb(x,y,r,glow)
        }
        function gem(x,y,r,col) {
            face([x,y-r,x+r*.65,y,x,y+r,x-r*.65,y],col,edge,2)
            face([x,y-r,x,y+r,x-r*.65,y],Qt.lighter(col,1.4))
            face([x,y+r,x+r*.65,y,x,y],Qt.darker(col,1.65))
            face([x,y-r,x-r*.62,y,x,y-r*.44],"#eaffff")
        }
        c.lineJoin="round"
        if(kind==="receive") {
            face([6,56,28,47,56,56,60,61,56,65,35,62,54,71,87,50,94,52,93,59,59,88,47,88,22,78,6,84],"#86ffcf")
            gem(53,25,22,"#ffda71")
            return
        }
        if(kind==="relic") {
            halo(50,47,49,"#ffb644")
            orb(50,50,34,"#c32e3562",gold,5)
            for(let i=0;i<4;i++){c.save();c.translate(50,50);c.rotate(i*Math.PI/2)
                face([-8,-32,0,-49,8,-32,0,-24],sun,edge);c.restore()}
            gem(50,49,32,"#57ffe6");return
        }
        c.save();c.scale(1,.24);orb(54,351,43,"#76111823");c.restore()
        if(kind==="chest") {
            // A rounded cedar lid and recessed right face keep the latch
            // legible even when the table fits 26 chests on a phone.
            face([9,42,70,44,90,35,88,77,69,87,12,82],"#9c3d26",edge,5)
            face([70,44,90,35,88,77,69,87],"#502033",edge,2)
            face([12,58,68,60,67,65,13,63],"#d96832")
            face([11,74,70,79,88,71,88,77,69,86,12,82],"#d58132",edge,1.7)
            for(const x of [16,57]) {
                face([x,45,x+7,45,x+7,82,x,81],gold,edge)
                orb(x+3.5,73,2.1,sun)
            }
            const y=opened ? -14 : 0
            if (opened) face([9,39,88,35,79,56,17,60],"#251c38",gold,4)
            face([6,48+y,10,26+y,20,19+y,41,14+y,80,18+y,91,29+y,93,43+y,68,53+y],"#da5f2c",edge,5)
            face([66,50+y,65,32+y,73,22+y,83,23+y,91,31+y,93,43+y],"#602034",edge,2)
            face([10,30+y,22,18+y,71,21+y,64,32+y],"#ffa44c")
            for(const x of [14,56])face([x,45+y,x+2,27+y,x+10,18+y,x+19,19+y,x+10,29+y,x+8,45+y],gold,edge)
            face([6,41+y,68,45+y,92,37+y,92,45+y,68,54+y,7,50+y],gold,edge)
            if(opened) {
                c.beginPath();c.moveTo(30,61);c.lineTo(45,76);c.lineTo(71,49)
                c.lineWidth=10;c.strokeStyle="#fff6c1";c.stroke()
            } else {
                orb(39,51+y,12,sun,edge,3);orb(39,49+y,4,edge);face([39,50,35,58,43,58],edge)
            }
            return
        }
        halo(48,30,34,Qt.alpha(a,.76))
        face([11,82,16,67,84,67,91,82,52,94],"#374769",edge,4)
        face([20,70,26,38,76,38,81,73,50,84],"#475578",edge,4)
        face([22,69,28,40,49,44,49,81],"#8794b0")
        face([51,45,75,38,79,71,51,81],"#292b4e")
        for(let i=0;i<level;i++){
            const y=76-i*8
            face([20,y-8,50,y,80,y-8,80,y-3,50,y+5,20,y-3],i===0?gold:a,edge,1)
        }
        face([12,32,89,32,82,48,50,55,18,48],Qt.darker(a,1.9),edge,4)
        face([11,32,48,23,89,32,50,43],a,edge,2)
        // Each tier changes the silhouette. Insets and coloured glacis
        // distinguish a bastion from a base even with the level label hidden.
        if(level>=2) for(const side of [-1,1]) {
            c.save();c.translate(50,0);c.scale(side,1)
            face([20,74,24,44,37,42,45,79,34,85],"#303250",edge,2)
            face([23,73,25,46,29,44,32,79],"#979ebb")
            face([22,59,40,55,41,62,23,66],a,edge,1)
            if(level>=3) {
                face([19,40,26,23,35,13,44,31,42,46,30,50],"#42405d",edge,2)
                gem(34,30,level===4?18:12,a)
            }
            if(level===4) {
                face([21,34,31,2,37,10,47,5,45,24,33,38],gold,edge,2)
                face([29,26,32,9,38,16,43,12,39,23],sun)
            }
            c.restore()
        }
        if(kind==="wind") {
            for(let i=0;i<2;++i){c.save(); if(i){c.translate(100,0);c.scale(-1,1)}
                for(let j=0;j<3;j++)face([43,26+j*6,2+j*5,6+j*11,12+j*4,24+j*9,45,39],j===0?sun:a,edge)
                c.restore()}
        } else if(kind==="fire") {
            face([14,34,9,16,30,27,34,9,43,16,53,1,72,17,86,7,83,31,66,43,34,41],a,edge,3)
            face([17,28,30,33,45,26,43,39,26,37],"#ffd967")
            face([50,27,69,25,81,16,71,36,51,43],"#e74b34")
        } else if(kind==="bolt") {
            face([56,1,30,25,46,25,36,49,72,16,53,19,66,1],sun,edge,3)
        } else for(const i of [-1,1])gem(50+i*21,25,enhanced?23:14,a)
        if(kind!=="bolt") gem(50,23,20,kind==="fire"?gold:a)
        for(const x of [29,66]) {
            face([x,51,x+4,53,x+4,63,x,62],"#131e3b")
            face([x+1,53,x+3,54,x+3,60,x+1,60],sun)
        }
        gem(50,57,10,damaged?"#ff6442":a)
        if(poisoned)for(const x of [20,80])orb(x,51,8,"#a5fa4e",edge,3)
        if(enhanced){orb(30,8,3,sun);orb(78,17,4,sun)}
    }
}
