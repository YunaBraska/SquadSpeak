.pragma library
.import "ArcadeScenery.js" as Landscape
.import "FrontierArt.js" as Buildings

// One baked miniature per harbour. The coast belongs to the map, the flag to the owner.
function paint(c,seed,kind,ink) {
    c.reset(); c.save(); c.scale(2,2)
    const random=Landscape.randomFor(seed)
    const stone="#5f5053", gold="#ffcf72", cream="#fff1cd", shade="#29384a"
    function face(fill,points){ Landscape.polygon(c,fill,points) }
    function oval(fill,x,y,w,h){ Landscape.oval(c,fill,x,y,w,h) }
    function line(fill,w,points){ Buildings.line(c,points,fill,w) }
    const coast=[]
    for(let i=0;i<16;++i) {
        const a=i*Math.PI/8, r=.87+random()*.13
        coast.push(Math.cos(a)*r,Math.sin(a)*r)
    }
    function outline(y,w,h) {
        return coast.map((v,i)=>i%2?y+v*h:50+v*w)
    }
    const rim=outline(61,44,21), foot=outline(70,43,20)
    face("#4b143554",outline(73,49,22))
    face("#7864ffe3",outline(67,50,24))
    face("#c5f1ed",outline(67,47,23))
    face("#37b5ae",outline(67,46,22))
    face(stone,foot)
    for(let i=0;i<16;i+=2)
        face(["#93715a","#754f46","#c38c5c","#986847"][i/2%4],rim.slice(i,i+4).concat(foot[i+2],foot[i+3],foot[i],foot[i+1]))
    face("#e6b56c",rim); face("#fff2bd",outline(58,44,20))
    face(kind===5?"#865950":"#628943",outline(57,40,18))
    face(kind===5?"#a16c54":"#a6bd56",outline(54,39,17))
    oval("#4e314548",55,61,30,9)
    for(const dir of [-1,1]) {
        const x=50+dir*(26+4*random())
        if(kind!==5) {
            Landscape.pine(c,x,54,24+random()*11)
            Landscape.broadleaf(c,x+dir*6,59,15+random()*9)
        }
        line("#e6fffa",1.3,[x-4,83,x+3,83,x+7,81])
        line("#69edf9",1.6,[x+dir*6,78,x+dir*14,76])
    }
    // A dock set into the near shore.
    for(let i=0;i<4;i++) {
        const x=70+i*2,y=63+i*3
        line("#6c4a3e",4,[x-5,y,x+7,y-3]);line("#f3be75",2.4,[x-5,y-1,x+7,y-4])
    }
    if(kind===0 || kind===2) {
        Buildings.house(c,kind===0?0:5,50,kind===0?46:44,kind===0?58:64,ink)
        if(kind===2) Buildings.sails(c,59,39,.63)
    } else if(kind===1) {
        // Harbour with a two-masted cutter.
        face("#644434",[14,48,41,53,85,42,74,60,44,68,25,61])
        face("#b87742",[15,49,41,56,84,43,79,51,43,61,23,56])
        line(gold,2,[14,48,41,54,85,42])
        for(const [x,y,r] of [[35,21,21],[56,10,26]]) {
            line(shade,2.4,[x,y-2,x,55])
            face("#d6bd8b",[x-1,y,x-1,49,x-r,45,x-r*.35,y+7])
            face(cream,[x-2,y,x-6,43,x-r,45,x-r*.35,y+7])
            face(ink,[x+1,y,x+15,y+4,x+1,y+8])
        }
        face("#fcdeb4",[59,23,80,40,60,44])
        line("#a3fff7",2,[21,63,38,69,67,65])
    } else if(kind===3) {
        Landscape.glow(c,50,26,44,25,"#fff2a1",.9)
        face("#72fff9b8",[50,24,97,10,97,28,50,28])
        oval(stone,50,60,21,7);oval("#ffe1a0",50,57,20,6)
        face("#8e463d",[35,57,42,27,58,27,65,57,51,63])
        for(const [y,w,col] of [[55,13,cream],[45,11,"#ef503c"],[35,9,cream]]) {
            face(col,[50-w,y,52,y+4,52,y-6,52-w,y-10])
            face(col===cream?"#c59f83":"#b63332",[52,y+4,50+w,y,48+w,y-10,52,y-6])
        }
        line(shade,4,[35,29,53,32,66,28])
        face(gold,[41,18,59,18,59,28,41,28]);oval(cream,49,23,5,5)
        face("#c64339",[35,19,50,6,65,19,51,21]);face("#f8864d",[35,19,50,6,53,19])
        line(shade,3,[47,48,47,54])
    } else if(kind===4) {
        // Striped trading pavilion with produce stalls.
        face("#693e37",[25,38,67,37,77,43,76,58,60,66,25,61])
        line(gold,3,[25,61,26,39,61,41,61,65,75,58,75,40])
        face("#ac4134",[16,40,34,19,66,22,82,43,62,47])
        for(let i=0;i<6;i++) {
            const x=16+i*8,y=40+i
            const col=i%2?"#ef5d41":cream
            face(col,[x,y,34+i*4,19+i*.4,38+i*4,19+(i+1)*.4,x+8,y+1])
            oval(col,x+4,y,4.2,4.7)
            oval(["#eaae45","#91bc54","#e87536"][i%3],x+9,55+i*.68,4,4)
        }
        line("#eca055",5,[23,59,63,64])
    } else {
        face("#493c4b",[13,59,29,43,39,20,63,20,75,45,88,58,59,67,34,65])
        face("#967375",[14,58,39,20,49,27,33,57])
        face("#665269",[39,65,53,23,67,58,60,66])
        face("#ff6531",[37,22,49,24,64,19,75,49,61,35,55,57,47,32,30,47])
        face("#ffcc44",[37,21,63,20,54,40,51,29,36,36])
        oval("#6c392f",51,20,13,5);oval("#ffd554",51,21,11,3.8)
        Landscape.glow(c,51,19,28,17,"#ffa21c",.7)
        for(let j=0;j<5;++j) oval(cream,40+random()*20,4+random()*12,1.4,1.9)
    }
    // The same cast-iron furniture and lights can be placed in the office.
    if(kind===0 || kind===2 || kind===4) {
        c.save();c.translate(26,59);c.scale(.16,.16);Landscape.bench(c,"#b97951");c.restore()
        c.save();c.translate(74,58);c.scale(.17,.17);Landscape.lantern(c,"#43566c",.4);c.restore()
    }
    c.restore()
}
