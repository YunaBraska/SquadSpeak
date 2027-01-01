.pragma library
.import "ArcadeScenery.js" as Scenery
.import "ArcadeInfo.js" as Info

const neighbors=[[0,-1],[1,0],[0,1],[-1,0]]
const symbols=["🌼","🌲","⛰","🌾","🏘","🛤","🌊","💎","🏛","🏰"]
function poly(c,points,color) {
    c.beginPath();c.moveTo(points[0],points[1])
    for(let i=2;i<points.length;i+=2)c.lineTo(points[i],points[i+1])
    c.closePath();c.fillStyle=color;c.fill()
}
function oval(c,x,y,rx,ry,color) {
    c.beginPath();c.ellipse(x-rx,y-ry,rx*2,ry*2);c.fillStyle=color;c.fill()
}
function line(c,a,color,width) {
    c.beginPath();c.moveTo(a[0],a[1])
    for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
    c.strokeStyle=color;c.lineWidth=width;c.lineCap="round";c.lineJoin="round";c.stroke()
}
function tree(c,x,y,s,season=1) {
    c.save();c.translate(x,y);c.scale(s,s)
    oval(c,4,0,14,4,"rgba(65,93,74,0.400)")
    line(c,[0,0,0,-13],"#725c42",3)
    const palettes=[
        ["#38634d","#6c965d","#4b7951","#99b778","#638b5c","#b3c58a"],
        ["#345c49","#648c54","#416c48","#7eaf53","#557d4c","#a7b87a"],
        ["#74533d","#b47745","#896044","#d29a57","#a36d42","#e0af6c"],
        ["#49695d","#749384","#577667","#a0b6a1","#6f8e79","#c9d4b8"]
    ]
    const p=palettes[season%4]
    poly(c,[-13,-9,0,-37,13,-9,4,-6,-5,-7],p[0])
    poly(c,[-13,-9,0,-37,0,-13,-5,-8],p[1])
    poly(c,[-10,-19,0,-42,10,-19,1,-17],p[2])
    poly(c,[-10,-19,0,-42,0,-22,-5,-19],p[3])
    poly(c,[-7,-28,0,-45,7,-28,0,-26],p[4])
    poly(c,[-7,-28,0,-45,0,-30,-4,-27],p[5])
    if(season===3) {
        poly(c,[-7,-28,0,-45,7,-28,1,-33],"#dce4d2")
        poly(c,[-10,-19,-5,-30,-1,-25,-4,-22],"#c0d0bd")
    }
    c.restore()
}
function house(c,x,y,s,roof) {
    c.save();c.translate(x,y);c.scale(s,s)
    oval(c,3,1,18,5,"rgba(82,98,79,0.467)")
    poly(c,[-13,-2,-13,-20,1,-27,15,-18,15,-2,1,3],"#ebd6a5")
    poly(c,[1,3,1,-18,15,-18,15,-2],"#a57b55")
    poly(c,[-16,-19,-3,-34,3,-34,17,-20,1,-15],roof)
    poly(c,[-16,-19,-3,-34,3,-34,1,-15],"#ef9960")
    line(c,[-15,-19,1,-15,17,-20],"#765d4c",1.3)
    c.fillStyle="#71634e";c.fillRect(-6,-11,5,12)
    c.fillStyle="#eddb9c";c.fillRect(6,-12,4,5)
    c.restore()
}
function mountain(c,x,y,s) {
    c.save();c.translate(x,y);c.scale(s,s)
    oval(c,3,0,28,5,"rgba(86,102,91,0.400)")
    poly(c,[-27,-2,-3,-43,27,-2,4,2],"#687c77")
    poly(c,[-27,-2,-3,-43,1,-10,-6,-15,-11,-5],"#aab5a3")
    poly(c,[-3,-43,27,-2,8,-9,1,-10],"#788983")
    poly(c,[-15,-22,-3,-43,10,-24,2,-28,-2,-24,-7,-28],"#f2f1e2")
    c.restore()
}
function gem(c,x,y,s) {
    c.save();c.translate(x,y);c.scale(s,s)
    oval(c,0,0,13,4,"rgba(77,110,95,0.400)")
    poly(c,[0,-32,11,-15,5,0,-5,0,-11,-15],"#2e9b9e")
    poly(c,[0,-32,0,-3,-5,0,-11,-15],"#86ebcb")
    poly(c,[0,-32,11,-15,2,-14],"#d1e8c6")
    c.restore()
}
// A larger crystal for the shared game banner.
function crystal(c,x,y,r) {
    c.save();c.translate(x,y);c.scale(r/32,r/32)
    gem(c,0,20,1.35)
    c.restore()
}
function castle(c,x,y,seat) {
    c.save();c.translate(x,y)
    const banner=Info.playerColor(seat)
    oval(c,4,0,29,8,"rgba(34,54,59,.42)")
    poly(c,[-21,-1,-21,-21,0,-32,19,-21,19,-1,-2,4],"#ffdfa1")
    poly(c,[-2,4,-2,-18,19,-21,19,-1],"#b58961")
    poly(c,[-17,-19,-2,-35,15,-19,-1,-16],"#286081")
    poly(c,[-17,-19,-2,-35,-1,-16],"#5c9ab4")
    for(const tx of [-19,14]) {
        poly(c,[tx-6,0,tx-6,-30,tx+6,-30,tx+6,0],"#ffe7b6")
        poly(c,[tx+1,0,tx+1,-30,tx+6,-30,tx+6,0],"#b58961")
        poly(c,[tx-9,-27,tx,-40,tx+9,-27],"#203d58")
        poly(c,[tx-9,-27,tx,-40,tx,-27],"#4b84a4")
        line(c,[tx,-38,tx,-49],"#493f39",1.6)
        poly(c,[tx,-50,tx+14,-46,tx,-41],banner)
        line(c,[tx-2,-21,tx-2,-17],"#493f39",2.5)
    }
    poly(c,[-7,3,-7,-9,-2,-13,3,-9,3,3],"#583732")
    line(c,[-2,-9,-2,2],"#b8744f",1.7)
    c.restore()
}
function has(land,x,y) { return !!land[y]?.[x] }
// Curved shore corners join adjacent squares without a visible tile grid.
function corner(land,x,y,dx,dy) {
    return !has(land,x+dx,y) && !has(land,x,y+dy) && !has(land,x+dx,y+dy) ? 22 : 0
}
// Exposed edges bow gently into the island. Joined edges remain straight.
function shore(c,x,y,land) {
    const corners=[corner(land,x,y,-1,-1),corner(land,x,y,1,-1),
                   corner(land,x,y,1,1),corner(land,x,y,-1,1)]
    c.save();c.beginPath();c.moveTo(corners[0],0)
    for(let d=0;d<4;d++) {
        const [dx,dy]=neighbors[d], next=corners[(d+1)%4]
        if(!has(land,x+dx,y+dy)) c.quadraticCurveTo(50,5,100-next,0)
        else c.lineTo(100-next,0)
        c.quadraticCurveTo(100,0,100,next)
        c.translate(100,0);c.rotate(Math.PI/2)
    }
    c.closePath();c.restore()
}
function ground(c,kind,seed,season=1) {
    const r=Scenery.randomFor(seed+311)
    const groundColors=["#a6cd72","#91bc60","#d69d4c","#bedacf"]
    c.fillStyle=groundColors[season%4];c.fillRect(0,0,100,100)
    // Local vegetation follows the terrain without hard tile edges.
    const tint=kind===1?"75,116,75":kind===2?"109,119,99":kind===3?"167,135,75":
               kind===6?"91,147,123":kind===7?"94,150,124":"115,139,84"
    const wash=c.createRadialGradient(50,50,5,50,50,58)
    wash.addColorStop(0,"rgba("+tint+",.38)");wash.addColorStop(1,"rgba("+tint+",0)")
    c.fillStyle=wash;c.fillRect(0,0,100,100)
    for(let i=0;i<4;i++) {
        const x=8+r()*84,y=9+r()*82
        oval(c,x,y,6+r()*10,2+r()*4,season===3?"rgba(226,233,212,.23)":"rgba(91,119,77,.12)")
    }
    for(let i=0;i<5;i++) {
        const x=8+r()*84,y=9+r()*82
        if(season===3)line(c,[x-3,y,x+4,y-1],"rgba(223,230,204,.68)",1.5)
        else {
            oval(c,x,y,1+r()*2,1,"rgba(207,215,164,.52)")
            if(kind===0 || kind===1)line(c,[x-2,y-2,x,y,x+2,y-3],"rgba(95,128,91,.47)",1)
            if(kind===0 && season<2 && i%2===0) {
                oval(c,x,y-3,1.8,1.4,season===0?"#f1d8a2":"#d6b7a0")
            }
        }
    }
}
function feature(c,kind,mask,seat,seed,season=1) {
    const r=Scenery.randomFor(seed+17)
    if(kind===9) {
        tree(c,15,62,.76,season);tree(c,85,55,.81,season)
        c.save();c.translate(50,81);c.scale(1.38,1.38);castle(c,0,0,seat);c.restore()
    }
    else if(kind===1) {
        for(const [x,y,s] of [[25,60,.82],[57,49,.87],[78,73,.86],[42,85,1.02]])
            tree(c,x+r()*4-2,y,s,season)
    } else if(kind===2) {
        mountain(c,39,62,.94);mountain(c,68,77,.78)
        oval(c,19,78,5,2,"#aeb5a0")
    } else if(kind===3) {
        for(let i=0;i<5;i++) {
            const x=15+i*13
            line(c,[x,78,x+10,25],"#88744f",7)
            line(c,[x+1,76,x+11,24],"#edbd56",4)
            for(let j=0;j<4;j++)oval(c,x+3+j*2,65-j*10,3,2,"#ffe299")
        }
    } else if(kind===4) {
        house(c,32,61,1.05,"#b85337");house(c,67,81,1.08,"#993e34")
    } else if(kind===5 || kind===6) {
        const water=kind===6
        for(const [color,w] of (water?[["#275f69",30],["#54b3c0",24],["#c7f5e0",3]]:
                                        [["#7e7259",20],["#b6a17a",15],["#c9b58e",3]])) {
            for(let d=0;d<4;d++)if(mask&(1<<d)) {
                const [dx,dy]=neighbors[d]
                line(c,[50,50,50+dx*50,50+dy*50],color,w)
            }
            if(w>5)oval(c,50,50,w/2,w/2,color)
        }
        if((mask&(mask-1))===0) {
            if(water) {
                oval(c,50,50,18,16,"#467c83");oval(c,50,48,14,12,"#70cad2")
            } else house(c,51,60,.93,"#7f5240")
        }
        if(water) {
            line(c,[31,54,48,54],"#b5d6be",1.5)
            for(const x of [13,20,27])line(c,[x,35,x+5,16],"#e0c477",4)
        } else house(c,23,37,.62,"#a04332")
    } else if(kind===7) {
        gem(c,29,69,.65);gem(c,71,68,.72);gem(c,50,75,1.15)
    } else if(kind===8) {
        oval(c,51,74,29,6,"rgba(83,101,82,0.400)")
        for(const x of [30,49,68]) {
            const h=x===49?37:30
            c.fillStyle="#897765";c.fillRect(x-5,70-h,10,h)
            c.fillStyle="#e1d4b1";c.fillRect(x-5,70-h,5,h)
            c.fillStyle="#d0c4a4";c.fillRect(x-7,68-h,14,5)
        }
        poly(c,[22,35,50,20,78,35],"#a69b7f")
    } else {
        for(let i=0;i<3;i++) {
            const x=19+r()*62,y=18+r()*64
            oval(c,x,y,3,1.5,"#d3c795");line(c,[x,y,x-1,y-4],"#a3b87c",1)
        }
    }
}
// Full tile used for the offer and the placement ghost.
function tile(c,kind,mask,seat,seed,season) {
    c.save();ground(c,kind,seed,season);feature(c,kind,mask,seat,seed,season);c.restore()
}
// The same artwork is clipped to the connected coastline on the map.
// Foot positions in a 100 × 100 tile, shared with the return animation.
// The top left corner shows the village or crop. Keep its guard opposite it.
const guardFoot=[null,{x:56,y:87},{x:77,y:52}]
function guard(c,x,y,scale,seat) {
    c.save();c.translate(x,y);c.scale(scale,scale)
    oval(c,0,-3,19,4,"#5731453b")
    const ink=Info.playerColor(seat)
    c.lineJoin="round"
    for(const [color,w] of [["#182934",6],["#fff3d4",2.5]]) {
        poly(c,[-15,-4,-10,-20,-6,-25,6,-25,10,-20,15,-4],ink)
        c.strokeStyle=color;c.lineWidth=w;c.stroke()
        oval(c,0,-33,10,10,ink);c.stroke()
    }
    // A light shoulder and shaded base give even small pawns a clear facing.
    poly(c,[5,-23,10,-20,15,-4,-14,-4,3,-9],"rgba(12,28,58,.38)")
    line(c,[-8,-19,-12,-8],"rgba(255,255,255,.62)",2.5)
    oval(c,-3,-35,3,3,"#aaffffff")
    c.restore()
}
function landTile(c,row,land,seed,season) {
    const [x,y,kind,mask,seat]=row
    if(!has(land,x,y+1)) {
        // Only exposed coasts get a clay cross section. Interior features
        // flow between tiles without adding another ownership frame.
        c.save();c.translate(0,10);shore(c,x,y,land)
        c.fillStyle="#543c38";c.fill()
        c.translate(0,-4);shore(c,x,y,land);c.fillStyle="#ac7650";c.fill()
        c.restore()
    }
    c.save();shore(c,x,y,land);c.clip();ground(c,kind,seed,season)
    feature(c,kind,mask,seat,seed,season)
    c.restore()
}
// A single contour follows the land. Routes have a coloured centreline,
// so two features on one tile never produce nested ownership boxes.
// Gold follows the actual land perimeter or the centre of a route.
// A lit edge points at the empty neighbour needed to finish this feature.
function district(c,route,rim,gaps) {
    for(let d=0;d<4;d++) {
        const bit=1<<d
        if((route || rim)&bit) {
            const edge=route?[50,50,50,0]:[3,3,97,3]
            line(c,edge,"#34413b",8)
            line(c,edge,"#ffdf83",4)
        }
        if(gaps&bit) {
            Scenery.glow(c,50,5,33,16,"#ffbe31",.95)
            line(c,[30,5,70,5],"#724818",10)
            line(c,[30,5,70,5],"#fff3a9",6)
        }
        c.translate(100,0);c.rotate(Math.PI/2)
    }
}
function rim(c,row,land,showOwners,focus,self) {
    const [x,y,kind,mask]=row
    const route=kind===5 || kind===6
    function colours(id,votes) {
        if(focus) return focus.has(id)?["#fff6a4"]:[]
        const hues=[]
        for(let s=0;s<8;s++)if((showOwners || s===self) && (votes&(1<<s)))hues.push(Info.playerColor(s))
        return hues
    }
    const field=route?row[11]:row[10]
    const inks=colours(field,route?row[7]:row[5])
    const lane=route?colours(row[10],row[5]):[]
    c.save()
    if(!showOwners) c.globalAlpha=.72
    for(let d=0;d<4;d++) {
        const [dx,dy]=neighbors[d],other=land[y+dy]?.[x+dx]
        if(!other && !inks.length && !focus) {
            c.beginPath();c.moveTo(18,2);c.quadraticCurveTo(50,7,82,2)
            c.strokeStyle="#536f61";c.lineWidth=2.5;c.stroke()
        }
        if(inks.length && (!other || (other[10]!==field && other[11]!==field))) {
            const step=96/inks.length
            for(let i=0;i<inks.length;i++)line(c,[3+i*step,3,3+(i+1)*step,3],inks[i],2.8)
        }
        if(lane.length && (mask&(1<<d))) {
            for(let i=0;i<lane.length;i++)line(c,[50,i*50/lane.length,50,(i+1)*50/lane.length],lane[i],3.8)
        }
        c.translate(100,0);c.rotate(Math.PI/2)
    }
    c.restore()
    if(!focus && row[6]) {
        const foot=guardFoot[row[6]]
        guard(c,foot.x,foot.y,1.10,row[4])
    }
}
// A soft shoal around occupied ground gives the coastline depth.
function shoal(c) {
    const g=c.createRadialGradient(50,50,34,50,50,83)
    g.addColorStop(0,"rgba(142,193,166,.27)")
    g.addColorStop(1,"rgba(142,193,166,0)")
    c.fillStyle=g;c.fillRect(-33,-33,166,166)
}
function sea(c,w,h,seed,season=1) {
    const r=Scenery.randomFor(seed)
    if(w<=0 || h<=0)return
    Scenery.facets(c,w,h,seed,true)
    Scenery.sunTrack(c,w,h,seed,w*.24,h*.09,season===3)
    // An etched compass and sounding lines sit on the chart, below every tile.
    c.save();c.translate(w*.76,h*.22)
    const radius=Math.min(w,h)*.15
    for(let i=0;i<16;++i) {
        c.rotate(Math.PI/8)
        const tip=radius*(i%2?.54:i%4?.78:1)
        poly(c,[-radius*.09,0,0,-tip,0,0],"#26fff4ba")
        poly(c,[radius*.09,0,0,-tip,0,0],"#290a2434")
        line(c,[0,-radius*.82,0,-radius*.91],"#51fbe1ae",1.3)
    }
    for(const f of [.71,.81,1.05]) {
        c.beginPath();c.arc(0,0,radius*f,0,Math.PI*2);c.strokeStyle="#36ffdfac";c.lineWidth=1;c.stroke()
    }
    c.restore()
    for(let i=0;i<6;i++) {
        const x=i%2 ? w : 0,y=h*(.12+i*.155),s=Math.max(16,w*(.067+r()*.08))
        Scenery.glow(c,x,y,s*2,s*1.7,"#52f6de",.24)
        for(let j=0;j<3;j++){
            c.beginPath();c.ellipse(x-s+j*6,y-s*.86+j*4,2*s-j*12,1.72*s-j*8)
            c.strokeStyle="#3470e3ca";c.lineWidth=1.3;c.stroke()
        }
    }
    const sx=w*.16, sy=h*.10
    const light=c.createRadialGradient(sx,sy,1,sx,sy,Math.max(30,w*.24))
    light.addColorStop(0,season===3?"rgba(222,239,231,.24)":"rgba(255,215,139,.23)")
    light.addColorStop(1,"rgba(255,215,139,0)")
    c.fillStyle=light;c.fillRect(0,0,w,h)
    // Sunlight breaks into short reflections on the water, behind the land.
    for(let i=0;i<7;i++) {
        const yy=sy-7+i*4, span=3+i*1.6, xx=sx+Math.sin(i*2.7)*5
        line(c,[xx-span,yy,xx+span,yy],season===3?"rgba(230,244,235,.34)":"rgba(255,221,158,.38)",1.4)
    }
    // Broken, low-contrast swells keep the water quiet at every zoom.
    for(let y=9;y<h;y+=32+r()*17)for(let x=-35+r()*28;x<w;x+=58+r()*48) {
        const yy=y+r()*5,len=17+r()*20
        c.beginPath();c.moveTo(x,yy);c.quadraticCurveTo(x+len*.5,yy-3,x+len,yy)
        c.strokeStyle="rgba(161,201,188,0.145)";c.lineWidth=1;c.stroke()
    }
}
