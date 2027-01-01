.pragma library
.import "ArcadeScenery.js" as Scenery
.import "ArcadeFigures.js" as Figures

const poly=Scenery.polygon
function line(c,a,ink,w) {
    c.strokeStyle=ink; c.lineWidth=w
    c.beginPath(); c.moveTo(a[0],a[1])
    for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
    c.stroke()
}
const oval=Scenery.oval
function stone(c,x,y,w) {
    c.save(); c.translate(x,y);c.scale(w/20,w/20)
    poly(c,"#87542b",[-11,0,-6,-10,1,-14,9,-9,11,0,5,4,-6,4])
    poly(c,"#ffca4f",[-10,-2,-6,-10,1,-14,6,-6,-1,1])
    poly(c,"#fff8a5",[-6,-10,1,-14,3,-10,-1,-5])
    poly(c,"#ef8c20",[6,-6,10,0,0,3,-1,1])
    c.restore()
}
function sails(c,x,y,scale) {
    c.save(); c.translate(x,y); c.scale(scale,scale); c.rotate(.55)
    for(let i=0;i<4;i++) {
        c.rotate(Math.PI/2)
        poly(c,"#64412a",[-10,-37,2,-37,2,0,-2,0,-2,-10,-10,-10])
        poly(c,"#ffe7a4",[-8,-35,-1,-35,-1,-12,-8,-12])
        for(let t=-29;t<-12;t+=7) line(c,[-8,t,-1,t],"#c38b44",1.3)
    }
    oval(c,"#5a3b2b",0,0,5,5)
    oval(c,"#ffc561",-1,-1,3,3)
    c.restore()
}
function house(c,k,x,y,w,ink,separateSails=false,links=0) {
    c.save(); c.translate(x,y); c.scale(w/96,w/96)
    c.lineJoin="round"; c.lineCap="round"
    function arch(x,y,w,h,fill) {
        c.fillStyle=fill; c.beginPath(); c.moveTo(x-w/2,y)
        c.lineTo(x-w/2,y-h*.65); c.quadraticCurveTo(x,y-h*1.35,x+w/2,y-h*.65)
        c.lineTo(x+w/2,y); c.closePath(); c.fill()
    }
    function flag(x,y,size) {
        c.save(); c.translate(x,y); c.scale(size,size)
        line(c,[0,5,0,-18],"#48382e",2.4)
        oval(c,"#f8cf78",0,-18,2.1,2.1)
        poly(c,ink,[1,-16,11,-18,23,-14,18,-10,23,-5,10,-8,1,-6])
        poly(c,"#ffe7a3",[5,-12,9,-15,13,-12,9,-9])
        c.restore()
    }
    function shield(x,y,s) {
        c.save();c.translate(x,y);c.scale(s,s)
        poly(c,"#604a32",[-9,-10,0,-12,9,-10,8,2,0,9,-8,2])
        poly(c,ink,[-7,-9,0,-10,7,-9,6,1,0,7,-6,1])
        poly(c,"#ffdf84",[0,-7,4,-2,0,3,-4,-2]);c.restore()
    }
    if(k===10 && links) {
        // Meet the adjacent gate halfway in the same texture as the tower.
        // Leave one paint unit of overlap for fractional camera scales.
        const right=links&1, south=links&2, left=links&4, north=links&8
        if(north || south) {
            const top=north?-45:0, bottom=south?45:0
            c.fillStyle="#4a3b36";c.fillRect(-15,top,33,bottom-top)
            c.fillStyle="#967554";c.fillRect(6,top,9,bottom-top)
            c.fillStyle="#e1c192";c.fillRect(-13,top,19,bottom-top)
            c.fillStyle="#ffeaac";c.fillRect(-13,top,4,bottom-top)
            for(let y=top+3;y<bottom;y+=11) {
                line(c,[-12,y,6,y,15,y+3],"#876446",1.3)
                c.fillStyle="#f5d490";c.fillRect(5,y-3,6,6)
            }
        }
        if(left || right) {
            const start=left?-55:0, span=(right?55:0)-start
            battlement(start,14,span)
            line(c,[start,15,start+span,15],"#5c4135",3)
        }
        if(left && right && !south && !north) {
            arch(0,14,23,26,"#443630")
            arch(0,14,17,21,"#a37549")
            shield(0,-7,.78)
        } else {
            spire(0,15,.9)
            shield(0,1,.71)
        }
        c.restore()
        return
    }
    // Stone apron and the soft cast shadow anchor every structure to the ground.
    poly(c,"#59143438",[-43,22,-18,-5,27,-11,53,8,43,33,12,41,-24,36])
    const skirt=[-45,17,-28,7,30,7,46,16,46,25,25,36,-21,36,-44,27]
    poly(c,"#443843",skirt)
    poly(c,"#826354",[-42,20,1,29,44,19,44,24,24,34,-21,34,-42,27])
    for(let k=-2;k<=2;k++)line(c,[k*10,26,k*10,34],"#594749",1.3)
    poly(c,"#ffe5a9",[-44,17,-26,5,28,5,45,17,26,30,-21,30,-44,23])
    poly(c,"#ccaa77",[-42,17,-25,7,28,7,42,17,25,28,-20,28,-42,22])
    if(k===0) {
        for(let i=0;i<3;i++) {
            const y=30+3*i,span=10+i*2
            line(c,[-span,y,span,y],"#564146",3.4)
            line(c,[-span,y-1,span,y-1],"#ffdc93",1.9)
        }
    }
    for(let row=0;row<3;row++) {
        const yy=15+row*6
        line(c,[-34+row*2,yy,34-row*2,yy],"#987f60",.75)
        for(let xx=-29+(row%2)*6;xx<32;xx+=12)
            line(c,[xx,yy,xx-2,yy+4],"#a28b69",.75)
    }
    function wall(x,y,width,height) {
        poly(c,"#514034",[x-1,y+1,x-1,y-height-1,x+width+1,y-height-1,x+width+1,y+1])
        const g=c.createLinearGradient(x,y-height,x+width,y)
        g.addColorStop(0,"#fff0c1");g.addColorStop(.52,"#dfc392");g.addColorStop(1,"#b39770")
        poly(c,g,[x,y,x,y-height,x+width,y-height,x+width,y])
        for(let yy=5;yy<height;yy+=7) {
            line(c,[x,y-yy,x+width,y-yy],"#907553",.8)
            for(let xx=(yy%2?7:13);xx<width;xx+=15)
                line(c,[x+xx,y-yy,x+xx,y-Math.min(height,yy+7)],"#a58a66",.7)
        }
    }
    function spire(x,y,s) {
        c.save();c.translate(x,y);c.scale(s,s)
        poly(c,"#514036",[-13,0,-13,-37,0,-43,14,-37,14,0,1,6])
        wall(-12,-1,14,36)
        poly(c,"#a18c72",[2,3,2,-36,13,-37,13,-1])
        for(let yy=-30;yy<-2;yy+=8)
            line(c,[3,yy+2,12,yy-1],"#75634d",.75)
        arch(-5,-19,5,11,"#593925");arch(8,-21,4,10,"#39464c")
        arch(-5,-20,2.6,8,"#ffdf78");arch(8,-22,2,6,"#ffb336")
        line(c,[-14,-36,2,-33,15,-37],"#fff0bb",2.5)
        poly(c,"#243748",[-17,-36,-8,-49,0,-66,10,-48,18,-37,2,-32])
        const roof=c.createLinearGradient(-14,-38,0,-65)
        roof.addColorStop(0,"#59052942");roof.addColorStop(1,"#a3ffffff")
        const face=[-15,-37,-7,-48,0,-64,2,-35]
        poly(c,ink,[-15,-37,-7,-48,0,-64,10,-48,16,-38,2,-35])
        poly(c,roof,face)
        poly(c,"#7f07273f",[2,-35,0,-64,10,-48,16,-38])
        poly(c,"#73061930",[2,-35,10,-48,16,-38])
        line(c,[-15,-37,2,-34,16,-38],"#a3d8e6",1.3)
        line(c,[-9,-48,1,-45,10,-48],"#347ba0",.9)
        line(c,[-5,-55,0,-53,5,-55],"#70b5d3",.8)
        line(c,[-10,-39,-4,-50,0,-60],"#a3e8fa",1.1)
        c.restore()
    }
    function battlement(x,y,width) {
        wall(x,y,width,17)
        line(c,[x-1,y-17,x+width+1,y-17],"#fff0bc",2)
        for(let i=1;i<width-3;i+=9) {
            c.fillStyle="#765e46";c.fillRect(x+i,y-23,6,7)
            c.fillStyle="#e8ce98";c.fillRect(x+i,y-23,4.5,5)
        }
    }
    if(k===10) {
        battlement(-38,12,76)
        spire(-31,11,.52);spire(30,11,.52)
        arch(0,14,24,29,"#443630");arch(0,14,18,24,"#a37549")
        for(let i=-6;i<=6;i+=4)line(c,[i,12,i,-5],"#4a332a",1.3)
        line(c,[-8,4,8,4],"#f5c977",2);shield(0,-12,.75)
    } else if(k===9) {
        wall(-22,12,44,32)
        spire(0,0,.92);battlement(-28,15,56)
        arch(-8,16,15,19,"#46332a");shield(13,1,.75);flag(0,-54,.9)
    } else if(k===0) {
        // A two-tier donjon and gold pennants give the capital a taller silhouette.
        wall(-32,5,65,31)
        for(const s of [-1,1]) {
            poly(c,ink,[s*11,-24,s*19,-24,s*19,-48,s*9,-59,s*6,-33])
            line(c,[s*8,-57,s*18,-47],"#ffe594",1.6)
            poly(c,"#fdb857",[s*10,-55,s*10,-64,s*21,-58])
        }
        spire(-23,-2,.76);spire(23,-2,.76);spire(0,-6,.94)
        battlement(-31,21,63)
        spire(-30,20,.60);spire(30,20,.60)
        wall(-11,24,22,25)
        arch(0,25,17,22,"#493329")
        arch(0,24,13,19,"#95613b")
        for(let i=-5;i<=5;i+=3)line(c,[i,22,i,9],"#593c2d",.9)
        line(c,[-6,17,6,17],"#e4b46b",1.5)
        shield(0,0,.62)
        for(const x of [-14,14]) {
            line(c,[x,19,x,10],"#623b2e",2.5)
            Scenery.glow(c,x,9,10,12,"#ff842f",.85)
            oval(c,"#fff8a0",x,8,2,3.6)
            poly(c,ink,[x-4,2,x-4,-10,x+4,-10,x+4,2,x,6])
            line(c,[x-4,-8,x+4,-8],"#ffd169",1.3)
        }
        flag(0,-55,.85)
    } else if(k===7) {
        // Observatory with a luminous crystal and two side turrets.
        spire(-22,12,.65); spire(23,14,.62)
        wall(-15,22,30,51)
        arch(0,23,11,18,"#54375b")
        poly(c,"#312047",[-24,-24,0,-59,24,-24,0,-18])
        poly(c,"#9060d5",[-21,-25,0,-56,8,-23,-2,-21])
        poly(c,"#d5a5ff",[-18,-26,0,-56,-6,-25])
        oval(c,"#fee993",0,-13,7,7)
        oval(c,"#5ccfff",0,-14,5,5)
        poly(c,"#95fff4",[-6,-52,0,-67,6,-52,0,-44])
        flag(23,-22,.67)
    } else if(k===5 || k===6 || k===8) {
        // Long timber shed, foundry or siege yard.
        const forge=k===6, timber=k===5
        if(forge) {
            wall(7,-8,14,42)
            line(c,[6,-51,22,-51],"#473634",6)
            oval(c,"#afbbc1",16,-58,6,4)
            oval(c,"#7ab9c5c8",23,-64,9,5)
        }
        wall(-32,16,56,30)
        poly(c,"#684029",[24,17,24,-16,35,-22,35,10])
        poly(c,"#493326",[-40,-9,-18,-39,23,-34,40,-17,8,-7])
        poly(c,forge?"#b1412b":timber?"#528249":"#41648b",[-37,-11,-17,-37,22,-32,8,-9])
        for(let i=0;i<5;i++)line(c,[-33+4*i,-14-5*i,8+3*i,-12-5*i],forge?"#eb8040":timber?"#a4bf61":"#74aac4",1.3)
        arch(-9,17,27,24,"#462e24")
        if(forge) {
            poly(c,"#ff7b28",[-19,15,-18,1,-13,5,-7,-5,1,7,0,15])
            poly(c,"#ffde69",[-16,15,-10,5,-6,9,-3,6,0,15])
            poly(c,"#485563",[6,1,35,1,28,8,21,8,20,16,29,21,8,21,15,16,13,9,6,6])
            line(c,[5,1,35,1],"#dfdec9",3)
        } else if(timber) {
            for(const [x,y] of [[-27,19],[-14,21],[-20,10]]) {
                line(c,[x,y,x+24,y-6],"#8c4b26",11)
                oval(c,"#553424",x,y,6.6,6.6)
                oval(c,"#efb35c",x,y,5,5)
                oval(c,"#ae6933",x,y,2,2)
            }
            line(c,[13,15,21,-8],"#693e25",4)
            poly(c,"#a6dae0",[15,-11,32,-14,29,-2,14,-5])
        } else {
            line(c,[-24,14,25,-35],"#693b23",7)
            line(c,[-26,10,23,-39],"#e9ad5b",3)
            oval(c,"#424650",27,-39,9,9)
            oval(c,"#8c939a",25,-42,5,4)
            for(const x of [-23,11]) {
                oval(c,"#67442b",x,15,10,10)
                oval(c,"#e2af6c",x,15,7,7)
                oval(c,"#594531",x,15,3,3)
            }
        }
        flag(-18,-35,.75)
    } else if(k===4) {
        spire(0,20,1.08);flag(0,-54,.86)
        shield(-12,10,.63)
    } else if(k===3) {
        // Tapered stone tower with a wooden gallery below the turning sails.
        poly(c,"#5b402c",[-24,22,-16,-34,16,-34,24,22,0,26])
        poly(c,"#f6dfaf",[-21,20,-14,-32,14,-32,21,20,0,24])
        poly(c,"#b39770",[5,23,3,-32,14,-32,21,20])
        for(let y=-23;y<19;y+=9) line(c,[-15-y*.13,y,0,y+2,15+y*.13,y],"#b68f65",1)
        poly(c,"#5e402d",[-25,-31,0,-57,25,-31,1,-26])
        poly(c,"#cf6435",[-21,-32,0,-54,20,-32,1,-29])
        poly(c,"#ffbe5a",[-21,-32,0,-54,-6,-31])
        line(c,[-24,-6,0,-3,24,-6],"#654429",4)
        arch(0,23,13,19,"#68412e")
        line(c,[10,7,10,19],"#815438",2)
        if(!separateSails) sails(c,0,-24,1)
    } else {
        // The barracks has a watch post. The stable has a low hay canopy.
        if(k===1) {
            spire(19,-4,.79)
            flag(19,-52,.82)
        }
        wall(-31,18,42,30)
        poly(c,"#a48661",[11,18,11,-12,33,-19,33,10])
        for(let yy=-8;yy<11;yy+=7)line(c,[12,yy,32,yy-6],"#72573e",.9)
        line(c,[-31,18,-31,-12,10,-12,10,18],"#725137",2.5)
        poly(c,"#25384b",[-38,-10,-16,-41,24,-35,40,-15,11,-8])
        const roof=c.createLinearGradient(-32,-12,8,-40)
        roof.addColorStop(0,"#155882");roof.addColorStop(.55,"#258bc0");roof.addColorStop(1,"#77d6e8")
        poly(c,roof,[-36,-12,-15,-39,23,-34,11,-10])
        poly(c,"#124469",[11,-10,23,-34,38,-16])
        poly(c,"#1d5e86",[17,-17,23,-33,36,-17])
        for(let j=0;j<4;j++) {
            const yy=-15-j*6
            line(c,[-31+j*4,yy,12+j*2,yy+3],"#123e60",.95)
            for(let xx=-25+j*5;xx<10+j*2;xx+=9)
                line(c,[xx,yy,xx+4,yy-5],"#87cce3",.8)
        }
        line(c,[-35,-11,11,-9,38,-15],"#8ec9d9",1.7)
        if(k===1) {
            arch(-12,19,15,20,"#50372a")
            shield(-12,-5,1.05)
        } else {
            poly(c,"#573f2d",[-38,-7,-31,-18,11,-15,14,-3,-12,-1])
            poly(c,"#eeb44f",[-36,-8,-30,-16,10,-13,12,-5,-12,-3])
            for(let x=-30;x<9;x+=5) line(c,[x,-13,x-3,-7],"#ffe69a",2)
            arch(-11,19,22,24,"#493229")
            // Stall rails and a horse's head distinguish the stable.
            line(c,[-21,15,0,15],"#c48c4e",2)
            poly(c,"#d99b58",[-16,11,-15,3,-12,-1,-11,3,-7,2,-3,6,-5,10,-10,10,-11,14])
            oval(c,"#352b24",-7,6,1.2,1.2)
            line(c,[-22,19,-22,4],"#ad7740",2)
            for(const x of [7,21,35]) line(c,[x,24,x,10],"#674025",3.4)
            for(const y of [13,20]) line(c,[5,y,37,y-3],"#e5af68",3.6)
            flag(-16,-37,.76)
        }
        arch(21,3,6,11,"#493a2b")
        line(c,[18,-7,24,-7],"#ffd98b",1)
    }
    c.restore()
}
function banner(c,w,m) {
    for(let i=0;i<4;i++) {
        c.beginPath(); c.moveTo(0,256)
        for(let x=0;x<=w+10;x+=8)c.lineTo(x,125+26*i+Math.sin(x*.021+i*2)*23)
        c.lineTo(w+10,256); c.closePath();c.fillStyle=["#71995c","#407d51","#89ab52","#3f7142"][i];c.fill()
    }
    for(let i=0;i<21;i++)Scenery.pine(c,(i*69)%w,176+i%4*11,34+(i*19)%53)
    poly(c,"#d1a459",[m-8,157,m+70,172,m+40,196,m-4,212,m+52,256,m-40,256,m-68,211,m+19,179,m-23,165])
    house(c,3,m+74,161,79,"#f86335")
    house(c,0,m-27,128,169,"#50ccff")
    for(let i=0;i<8;i++)Scenery.pine(c,m+(i%2?-1:1)*(125+i*12),246-i%3*7,78+i*9)
    stone(c,m+65,223,42);stone(c,m+94,221,24)
}

// The same silhouettes appear on the board, in the resource bar and on order buttons.
function statue(c,ink) {
    c.reset()
    oval(c,"#66372b24",50,84,38,10)
    poly(c,"#5e5346",[16,84,23,69,72,69,80,84,49,90])
    poly(c,"#e3cf90",[18,81,25,69,72,69,78,81,48,86])
    poly(c,"#766951",[25,73,30,61,65,61,70,73,48,80])
    poly(c,"#f7dfa3",[25,71,30,61,65,61,70,71,48,75])
    for(const sign of [-1,1]) {
        c.save(); c.translate(48,42); c.scale(sign,1)
        poly(c,"#77634c",[3,3,37,-25,33,-7,26,-4,30,-2,19,7,21,10,5,16])
        poly(c,"#fff2b0",[5,4,34,-23,27,-10,11,2,27,-5,19,2,8,8,19,6,7,13])
        c.restore()
    }
    poly(c,"#4d4e4b",[32,65,37,35,47,28,59,35,65,65,48,69])
    poly(c,"#dcbe7c",[36,63,40,36,47,30,56,35,60,62,47,65])
    oval(c,"#8b764e",48,24,12,13)
    poly(c,"#ffe9a1",[35,23,37,13,48,5,59,13,61,23,50,21,48,32,46,21])
    poly(c,"#514435",[34,37,48,33,62,37,60,52,48,62,36,52])
    poly(c,ink,[37,39,48,36,59,39,57,51,48,58,39,51])
    poly(c,"#fffad3",[48,39,53,45,48,53,43,45])
}
function emblem(c,id,ink) {
    if(id==="statue") {statue(c,ink);return}
    c.reset()
    if(id.startsWith("person")) { Figures.paint(c,Number(id.slice(-1)),ink,"frontier",false,false); return }
    if(id.startsWith("house")) { house(c,Number(id.slice(5)),48,60,81,ink); return }
    c.lineJoin="round"
    c.lineCap="round"
    if(id==="guard") {
        poly(c,"#182336",[5,11,48,1,91,11,84,60,48,94,12,60])
        poly(c,"#ffdc83",[11,16,48,6,85,16,79,56,48,87,17,56])
        poly(c,"#196085",[18,21,48,13,78,21,72,54,48,78,24,54])
        poly(c,"#419ec7",[18,21,48,13,48,78,24,54])
        poly(c,"#fffada",[48,21,53,39,68,42,53,47,48,66,43,47,28,42,43,39])
    } else if(id==="wood") {
        for(const [x,y] of [[22,65],[51,73],[36,46]]) {
            poly(c,"#532b1f",[x-13,y-12,x+16,y-36,x+33,y-35,x+42,y-22,x+39,y-10,x+12,y+13])
            poly(c,"#ad5326",[x-11,y-11,x+18,y-34,x+30,y-32,x+39,y-22,x+36,y-12,x+8,y+13])
            poly(c,"#eb9144",[x-10,y-9,x+19,y-32,x+30,y-30,x,y-4])
            oval(c,"#643623",x,y,18,18);oval(c,"#ffc074",x,y,14,14)
            oval(c,"#b35b2d",x,y,8,8);oval(c,"#ffe3a1",x,y,5,5)
        }
    } else if(id==="flag") {
        c.fillStyle="#f1c379";c.fillRect(19,12,7,76)
        oval(c,"#ffe097",22,13,8,8)
        poly(c,ink,[25,19,49,11,88,22,72,39,87,56,52,48,25,55])
        poly(c,"#ffeeba",[48,19,58,32,48,44,37,32])
    } else if(id==="repair") {
        poly(c,"#d98a44",[13,77,59,21,72,34,26,89])
        poly(c,"#ffd78b",[13,77,59,21,64,26,17,82])
        poly(c,"#648797",[25,17,45,6,78,32,88,52,74,63,59,46])
        poly(c,"#c1e2e8",[25,17,45,6,78,32,60,40])
        poly(c,"#f1ffff",[59,46,77,32,84,38,64,51])
    } else if(id==="research") {
        poly(c,"#265066",[39,13,59,13,59,38,84,76,80,87,15,87,11,76,39,38])
        poly(c,"#baf4ef",[35,9,62,9,62,17,56,17,56,39,81,75,78,83,18,83,15,75,42,39,42,17,35,17])
        poly(c,"#277f80",[46,17,52,17,52,40,74,76,22,76,46,40])
        poly(c,"#3ce1ab",[22,76,36,55,61,55,74,76])
        oval(c,"#ecffca",43,63,5,5);oval(c,"#ecffca",52,46,3,3)
        oval(c,"#ffe777",65,20,5,5);oval(c,"#ffe777",75,10,3,3)
    }
}
