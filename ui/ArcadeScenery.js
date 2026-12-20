.pragma library

// Public match UUID only. Never draw from the host's private simulation generator.
function seedFor(match,scene) {
    let h=5381
    for (const ch of scene+match) h=((h*33)^ch.charCodeAt(0))>>>0
    return h & 0x7fffffff
}

// UTC dates keep shared scenes consistent without sending calendar data.
function calendar(stamp,south) {
    const date=new Date(stamp), month=date.getUTCMonth(), day=date.getUTCDate()
    const season=(Math.floor(((month+10)%12)/3)+(south?2:0))%4
    const festival=month===9 && day>=24 ? "halloween" :
        (month===11 && day>=15 || month===0 && day<=2) ? "lights" :
        (south?month===9:month===3) && day>=8 && day<=22 ? "bloom" :
        (south?month===0:month===6) && day>=10 && day<=24 ? "bunting" : ""
    return {season,festival}
}
function solar(minutes,rise,set) {
    const phase=Math.max(0,Math.min(1,(minutes-rise)/Math.max(1,set-rise)))
    const twilight=Math.max(0,Math.min(1,(Math.min(minutes-rise,set-minutes)+38)/76))
    const night=((minutes-set+1440)%1440)/Math.max(1,1440-set+rise)
    return {x:2*phase-1,height:Math.sin(phase*Math.PI),light:twilight*twilight*(3-2*twilight),
            moonX:2*Math.min(1,night)-1,moonHeight:Math.sin(Math.PI*Math.min(1,night))}
}
// Shared furniture is also used in miniature on the islands and castle terraces.
function box(c,x,y,w,h,r,ink) {
    c.beginPath();c.roundedRect(x,y,w,h,r,r);c.fillStyle=ink;c.fill()
}
function line(c,a,b,x,y,width,ink) {
    c.beginPath();c.moveTo(a,b);c.lineTo(x,y);c.strokeStyle=ink;c.lineWidth=width;c.stroke()
}
function bench(c,col) {
    oval(c,"#522b3231",2,3,45,9)
    for(const x of [-32,32]) {
        line(c,x,-38,x,-3,6,"#263944");line(c,x,-10,x*1.1,3,5,"#293846")
    }
    for(const y of [-40,-30,-20,-14]) {
        box(c,-41,y,82,9,3,"#543932");box(c,-40,y,80,7,2,col)
        box(c,-39,y,78,2,1,"#88ffda9d")
        for(const x of [-32,32])oval(c,"#ffd690",x,y+4,1.3,1.3)
    }
    for(const x of [-37,37]) {
        box(c,x-3,-22,6,16,2,"#263944");box(c,x-5,-24,10,6,3,"#476169")
    }
}
function lantern(c,col,night) {
    if(night) {
        glow(c,0,-12,78,47,"#ffbb53",.52*night)
        glow(c,0,-60,60,55,"#ffd479",.95*night)
    }
    oval(c,"#273343",0,0,13,5);box(c,-7,-13,14,14,3,col)
    box(c,-4,-53,8,47,2,col);box(c,-3,-44,2,34,1,"#8cb3ac")
    for(const y of [-46,-14])box(c,-7,y,14,3,1,"#d99e53")
    polygon(c,col,[-14,-72,14,-72,10,-47,-10,-47])
    polygon(c,night?"#ffd269":"#ffedc5",[-10,-69,10,-69,7,-51,-7,-51])
    oval(c,"#fffbd9",-1,-60,4,8)
    polygon(c,col,[-18,-71,0,-83,18,-71])
    box(c,-17,-73,34,3,1,"#384654");oval(c,"#eca458",0,-83,3,4)
    if(night)glow(c,0,-60,26,26,"#ffef9c",.7*night)
}
function cloudStrip(c,w,h,seed) {
    const r=randomFor(seed)
    c.save()
    for(let i=0;i<6;i++) {
        const x=(i+.25+r()*.45)*w/6,y=h*(.25+r()*.40),size=9+r()*12
        const g=c.createLinearGradient(0,y-size,0,y+size*.7)
        g.addColorStop(0,"rgba(224,238,245,.36)");g.addColorStop(1,"rgba(80,104,137,.12)")
        c.fillStyle=g
        c.beginPath();c.moveTo(x-size*1.6,y)
        c.bezierCurveTo(x-size*1.3,y-size*.5,x-size*.8,y-size*.5,x-size*.6,y-size*.5)
        c.bezierCurveTo(x-size*.3,y-size*1.3,x+size*.7,y-size,x+size*.8,y-size*.4)
        c.bezierCurveTo(x+size*1.6,y-size*.4,x+size*1.7,y+size*.25,x+size,y+size*.4)
        c.quadraticCurveTo(x,y+size*.7,x-size*1.6,y);c.closePath();c.fill()
    }
    c.restore()
}
// Seasonal details stay at the edge of a scene, outside its interactive area.
function festivalTrim(c,w,h,festival,seed) {
    if(!festival || w<12 || h<8)return
    const r=randomFor(seed), step=festival==="lights"?13:22
    c.save();c.lineWidth=1.3;c.strokeStyle=festival==="halloween"?"#49343f":"#58775d"
    c.beginPath();c.moveTo(0,2);c.quadraticCurveTo(w/2,Math.min(h*.28,12),w,2);c.stroke()
    for(let x=6;x<w-3;x+=step) {
        const t=x/w,y=2+2*t*(1-t)*Math.min(h*.28,12)
        if(festival==="lights") {
            glow(c,x,y+3,7,7,"#ffce70",.6)
            oval(c,["#ffd573","#ff8b67","#90dbff"][Math.floor(x/step)%3],x,y+3,2,3)
        } else if(festival==="halloween") {
            polygon(c,"#5c526e",[x-4,y,x+4,y,x,y+7])
        } else if(festival==="bloom") {
            for(let j=0;j<5;j++) {
                const a=j*Math.PI*2/5
                oval(c,"#ffd2df",x+3*Math.cos(a),y+3*Math.sin(a),2.3,2.3)
            }
            oval(c,"#efb653",x,y,1.6,1.6)
        } else {
            polygon(c,["#f0a755","#80bbaf","#e77b72"][Math.floor(x/step)%3],[x-5,y,x+5,y,x+1,y+8])
        }
    }
    if(festival==="halloween" && h>25)
        for(let x=10+r()*3;x<w-5;x+=125) pumpkin(c,x,h-7,1)
    c.restore()
}
function pumpkin(c,x,y,scale) {
    c.save();c.translate(x,y);c.scale(scale,scale)
    oval(c,"#642c3040",1,4,9,2.6)
    oval(c,"#783731",0,0,8,6)
    for(const dx of [-3.6,3.6,0]) oval(c,dx?"#ec7b29":"#ffad45",dx,-.8,3.8,5.5)
    line(c,0,-6,1,-9,2,"#537649")
    polygon(c,"#58283a",[-5,-1,-3,-4,-1,-1])
    polygon(c,"#58283a",[1,-1,3,-4,5,-1])
    polygon(c,"#58283a",[-4,1,-1,2,0,1,1,2,4,1,1,4,-1,4])
    c.restore()
}
function climate(seed,stamp,south=(seed&1)!==0) {
    const date=new Date(stamp), year=date.getUTCFullYear()
    const day=Math.floor((stamp-Date.UTC(year,0,1))/86400000)
    const dates=calendar(stamp,south)
    const length=360+Math.sin((day-80)*Math.PI*2/365.25)*(south?-85:85)
    const random=randomFor((seed+Math.floor(stamp/10800000)*7919)>>>0)()
    const weather=random<.47?0:random<.69?1:dates.season===3 && random<.91?3:random<.94?2:4
    return {season:dates.season,festival:dates.festival,weather,rise:720-length,set:720+length}
}

// Deterministic decorations. Simulation randomness belongs to the host.
function randomFor(seed) {
    return function() {
        seed=(1664525*seed+1013904223)>>>0
        return seed/4294967296
    }
}
function glassPane(c,x,y,w,h,frame,tint) {
    c.fillStyle=frame;c.fillRect(x,y,w,h)
    c.fillStyle=tint;c.fillRect(x+w*.05,y+h*.05,w*.9,h*.9)
    polygon(c,"#54ffffff",[x+w*.06,y+h*.93,x+w*.58,y+h*.07,x+w*.78,y+h*.07,x+w*.26,y+h*.93])
}
function polygon(c,fill,a) {
    c.beginPath(); c.moveTo(a[0],a[1])
    for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
    c.closePath(); c.fillStyle=fill; c.fill()
}

// Radial light falloff. Radii are expressed in the caller's scene coordinates.
function glow(c,x,y,rx,ry,hex,strength) {
    const n=parseInt(hex.slice(1),16),r=(n>>16)&255,g=(n>>8)&255,b=n&255
    c.save();c.translate(x,y);c.scale(1,ry/rx)
    const light=c.createRadialGradient(0,0,rx*.04,0,0,rx)
    light.addColorStop(0,"rgba("+r+","+g+","+b+","+strength+")")
    light.addColorStop(.42,"rgba("+r+","+g+","+b+","+(strength*.42)+")")
    light.addColorStop(1,"rgba("+r+","+g+","+b+",0)")
    c.fillStyle=light;c.fillRect(-rx,-rx,rx*2,rx*2);c.restore()
}
function elementLight(c,kind,w,h) {
    const ink=({frost:"#87dfff",fire:"#ff873e",bolt:"#bb85ff",wind:"#78edbd"})[kind]||"#ffe1a1"
    c.save();c.scale(w/100,h/100)
    glow(c,50,73,49,22,ink,.68)
    glow(c,50,45,43,42,ink,.48)
    if(kind==="bolt") {
        c.beginPath();c.moveTo(73,24);c.lineTo(66,37);c.lineTo(74,38);c.lineTo(66,51)
        c.strokeStyle="rgba(226,194,255,.74)";c.lineWidth=1.5;c.stroke()
    } else if(kind==="wind") {
        c.strokeStyle="rgba(177,255,216,.53)";c.lineWidth=1.5
        for(let i=0;i<2;++i) {
            c.beginPath();c.ellipse(13+i*4,45+i*10,74-i*8,22-i*4);c.stroke()
        }
    }
    c.restore()
}
// Normalised candle sprites share the same warm falloff as the elemental lights.
function candleGlow(c,w,h) {
    c.save();c.scale(w/100,h/100)
    c.beginPath();c.moveTo(47,52);c.lineTo(26,84);c.quadraticCurveTo(49,95,71,83);c.lineTo(53,52);c.closePath()
    c.fillStyle="rgba(24,12,30,.24)";c.fill()
    glow(c,50,48,48,43,"#ffaf53",.53)
    glow(c,50,56,31,20,"#ffdc84",.55)
    c.restore()
}
function candle(c,w,h) {
    c.save();c.scale(w/100,h/100)
    function oval(x,y,rx,ry,col) {
        c.beginPath();c.ellipse(x-rx,y-ry,rx*2,ry*2);c.fillStyle=col;c.fill()
    }
    oval(51,76,15,5,"rgba(29,13,28,.48)")
    oval(50,73,13,5,"#a76a43");oval(50,71,11,4,"#e8ab68")
    const wax=c.createLinearGradient(43,0,57,0)
    wax.addColorStop(0,"#c18a61");wax.addColorStop(.4,"#ffe2a2");wax.addColorStop(1,"#b7805d")
    c.fillStyle=wax;c.fillRect(44,43,12,27);oval(50,43,6,2.5,"#ffedbc")
    c.fillStyle="#62443a";c.fillRect(49.5,37,1.3,6)
    polygon(c,"#f8a245",[50,25,55,34,52,40,47,39,45,35])
    polygon(c,"#fff0ad",[50,29,52,35,50,38,47,35])
    c.restore()
}
function ripples(c,r) {
    for(let n=0;n<6;n++) {
        const x=r()*35-17,y=r()*32-16,w=6+r()*11
        c.beginPath();c.moveTo(x-w/2,y)
        c.quadraticCurveTo(x,y-2.8,x+w/2,y-1)
        c.strokeStyle=n%3?"#537fb8a9":"#7976d2b7"
        c.lineWidth=n%3?1:1.6;c.stroke()
    }
}
// Shared by the live map and the illustrated rules. Only redraw when the map changes.
function forestStar(c, x, y, radius) {
    c.save()
    c.translate(x,y)
    c.scale(radius,radius)
    const glow=c.createRadialGradient(0,0,.4,0,0,1.65)
    glow.addColorStop(0,"#ffdf67")
    glow.addColorStop(1,"rgba(255,208,55,0)")
    c.fillStyle=glow
    c.fillRect(-1.65,-1.65,3.3,3.3)
    c.beginPath(); c.arc(0,0,.91,0,Math.PI*2)
    c.fillStyle="#2f2939"; c.fill()
    c.lineWidth=.07; c.strokeStyle="#f8a946"; c.stroke()
    const points=[]
    c.beginPath()
    for(let i=0;i<10;i++) {
        const a=i*Math.PI/5-Math.PI/2, r=i%2 ? .46 : 1
        points.push([Math.cos(a)*r,Math.sin(a)*r])
        c.lineTo(points[i][0],points[i][1])
    }
    c.closePath(); c.lineJoin="round"; c.strokeStyle="#fff6bb"; c.stroke()
    for(let i=0;i<10;i++) {
        const p=points[i], q=points[(i+1)%10]
        c.beginPath(); c.moveTo(0,0); c.lineTo(p[0],p[1]); c.lineTo(q[0],q[1]); c.closePath()
        c.fillStyle=i%2 ? "#fff397" : "#ffa120"; c.fill()
    }
    c.restore()
}

const foliage=[
        ["#092f40","#125245","#26805a","#5daa5e","#b8d95b"],
        ["#102f3c","#144838","#207858","#54a454","#c2da67"],
        ["#36223e","#752f42","#ab463c","#e7853a","#ffcd65"],
        ["#24365b","#295271","#428595","#96d5d9","#ecffff"]
    ]

// One silhouette for the terrain, banner and illustrated rules. Colours follow the scene.
function pine(c,x,y,height,tones=foliage[0]) {
    const s=height/50
    c.save(); c.translate(x,y); c.scale(s,s)
    c.beginPath(); c.ellipse(-12,-4,32,10)
    c.fillStyle="#60243c2b"; c.fill()
    c.fillStyle="#543e2d"; c.fillRect(-2,-18,5,20)
    c.fillStyle="#ad8053"; c.fillRect(-2,-13,1.7,13)
    for(let i=0;i<3;i++) {
        const w=15-i*3,h=-6-10*i
        polygon(c,tones[i],[-w,h,-w*.68,h-4,-w*.9,h-3,0,h-24,w*.93,h-4,w*.7,h-4,w,h,4,h+1,1,h+3,-2,h+2,-8,h+3,-7,h])
        polygon(c,tones[i+1],[-w,h-1,0,h-24,5,h-10,2,h-12,5,h-6,-1,h-8,-2,h-3,-7,h-6])
        polygon(c,tones[i+2],[-w*.76,h-6,0,h-24,-1,h-13,-3,h-14,-6,h-7,-7,h-10])
    }
    c.restore()
}

function oval(c,color,x,y,w,h) {
    c.beginPath(); c.ellipse(x-w,y-h,w*2,h*2)
    c.fillStyle=color; c.fill()
}
function stone(c,x,y,r) {
    oval(c,"rgba(5,16,35,.38)",x+2,y+3,r*1.1,r*.63)
    polygon(c,"#314856",[x-r,y,x-r*.6,y-r*.61,x+.3*r,y-r*.8,x+r,y-r*.1,x+.5*r,y+r*.5,x-r*.62,y+r*.37])
    polygon(c,"#739398",[x-r,y,x-r*.6,y-r*.61,x+.3*r,y-r*.8,x+.53*r,y-r*.29,x-r*.2,y+r*.01])
    polygon(c,"rgba(255,255,225,.23)",[x-r*.6,y-r*.61,x+.3*r,y-r*.8,x-.27*r,y-r*.48])
}
function broadleaf(c,x,y,height,tones=foliage[0]) {
    const size=height/50
    c.save()
    c.translate(x,y)
    c.scale(size,size)
    oval(c,"#56122e26",4,1,16,5.4)
    oval(c,"#64264223",0,1,9,3)
    c.fillStyle="#543e2d"; c.fillRect(-2,-18,5,20)
    c.fillStyle="#ad8053"; c.fillRect(-2,-13,1.7,13)
    const [dark,,mid,,light]=tones
    oval(c,dark,0,-18,16,13)
    for(const [a,b,r] of [[7,-22,10],[-8,-21,10],[0,-30,11],[-3,-17,9]]) {
        oval(c,dark,a,b,r,r*.91)
        oval(c,mid,a-1,b-2,r*.91,r*.8)
        oval(c,light,a-3,b-4,r*.67,r*.5)
        polygon(c,"#68f3f5a1",[a-r+1,b-3,a-4,b-7,a+2,b-8,a-4,b-5])
    }
    c.restore()
}
function skyline(c,w,h,key,tones,lights) {
    for(let layer=0;layer<3;layer++) {
        c.fillStyle=tones[layer]
        for(let i=0;i<48;i++) {
            const a=(Math.imul(i+layer*55,187157)^(key>>>6))>>>0
            const x=i*w/47,y=h*(.24+.055*layer+(a%19)*.004), roof=y-h*(a%13)*.009
            c.fillRect(x,roof,w/47+1,h*.17)
            if(a%4===0) c.fillRect(x+w/94,roof-h*.05,1,h*.05)
            if(lights && a%3===0) {
                c.fillStyle="#ebc28b"
                c.fillRect(x+w/380,roof+h*.008,Math.min(2,w/130),Math.min(2,h/80))
                c.fillStyle=tones[layer]
            }
        }
    }
}

// A close branch sits in front of the distant canopy and moves in the opposite direction.
function branch(c,seed,season) {
    c.reset()
    c.translate(5,5)
    const tones=foliage[season]
    for(let i=0;i<11;i++) {
        const t=i/10
        c.save()
        c.rotate(.1+t*1.35)
        const r=94+((seed+31*i)%53)-50*Math.sin(Math.PI*t)
        c.beginPath(); c.moveTo(-7,0)
        c.quadraticCurveTo(r*.52,-31,r,0)
        c.quadraticCurveTo(r*.40,33,-7,0)
        c.fillStyle=tones[i%2]; c.fill()
        c.beginPath(); c.moveTo(0,0)
        c.quadraticCurveTo(r*.52,-29,r-2,0)
        c.quadraticCurveTo(r*.45,-3,0,0)
        c.fillStyle=tones[i%2+1]; c.fill()
        c.beginPath();c.moveTo(9,0);c.lineTo(r*.87,-2)
        c.lineWidth=1.6;c.strokeStyle=tones[3];c.stroke()
        if(i%3===0) {
            c.beginPath();c.arc(r*.64,-7,2.4,0,Math.PI*2)
            c.fillStyle=tones[4];c.fill()
        }
        c.restore()
    }
}

function cloudLane(tall,lane) {return tall?(lane?.669:.327):(lane?.597:.335)}
function paint(c,width,height,scene,seed,season=seed%4) {
    c.reset()
    const scale=Math.min(width,height)/460, w=width/scale, h=height/scale, tau=Math.PI*2
    c.scale(scale,scale)
    const random=randomFor(seed)
    function box(x,y,a,b,color) {
        c.fillStyle=color; c.fillRect(x,y,a,b)
    }
    function oval(x,y,a,b,color) {
        c.fillStyle=color; c.beginPath(); c.ellipse(x-a,y-b,a*2,b*2); c.fill()
    }
    function poly(points,color) { polygon(c,color,points) }
    function wash(x,y,r,color) {
        const g=c.createRadialGradient(x,y,0,x,y,r)
        g.addColorStop(0,color); g.addColorStop(1,"transparent")
        box(x-r,y-r,r*2,r*2,g)
    }
    function gradient(y,end,top,bottom) {
        const g=c.createLinearGradient(0,y,0,end)
        g.addColorStop(0,top);g.addColorStop(1,bottom)
        return g
    }
    const shade="rgba(5,16,35,.38)", gleam="rgba(255,255,225,.23)"
    const leaves=foliage[season]
    function crown(x,y,r) {
        oval(x+5,y+9,r*1.12,r*.92,shade)
        oval(x,y,r,r*.86,leaves[0])
        for(let j=0;j<9;j++) {
            const a=j*tau/9, size=r*(.37+random()*.2)
            const u=x+Math.sin(a)*r*.69,v=y+Math.cos(a)*r*.58
            const level=1+Math.floor(random()*2)
            oval(u,v,size,size*.8,leaves[0])
            oval(u-1,v-size*.27,size*.95,size*.72,leaves[level])
            oval(u-size*.24,v-size*.55,size*.59,size*.35,leaves[level+1])
        }
        for(let j=0;j<24;j++) {
            const a=random()*tau, u=x+r*Math.sin(a)*random(),v=y+r*Math.cos(a)*random()*.92
            poly([u-4,v,u,v-4,u+5,v-2,u+1,v+2],leaves[1+Math.floor(random()*4)])
        }
    }
    function meadow() {
        const grass=[
            ["#10453f","#48945a","#9dc852"],["#143c40","#286246","#89b854"],
            ["#42334c","#826147","#d69a4a"],["#233d60","#619298","#bbd7c5"]
        ][season]
        box(0,0,w,h,gradient(0,h,grass[0],grass[1]))
        wash(w*.51,h*.43,Math.max(w,h)*.69,grass[2])
        for(let i=0;i<115;i++){
            const x=random()*w,y=random()*h,s=9+random()*54
            oval(x,y,s,s*.57,i%2 ? "rgba(255,243,156,.035)" : "rgba(4,42,49,.048)")
        }
        for(let i=0;i<700;i++) {
            const x=random()*w,y=random()*h,r=1+random()*2
            poly([x-r*2,y-r,x,y,x+r,y-r*1.65,x+r*.6,y+r],i%2 ? gleam : "rgba(14,47,50,.18)")
            if(i%11===0) oval(x+2,y-3,1.3,1.4,i%3 ? "#ffe495" : "#c2aafa")
        }
    }
    // Small groups along the boundary, with open ground for towers and counters.
    function borderGrove() {
        for(let side=0;side<4;side++) {
            const length=side%2 ? h : w
            for(let d=0;d<length;d+=17+random()*19) {
                const f=d/length,t=1-Math.sin(Math.PI*f)
                if(t<.09)continue
                const inset=random()*t*43-5
                const x=side===1 ? w-inset : side===3 ? inset : d
                const y=side===0 ? inset : side===2 ? h-inset : d
                const size=.5+t*.7
                stone(c,x+7,y+6,10*size)
                if(random()<.5)pine(c,x,y+15,size*50,leaves)
                else crown(x,y,28*size)
                if(random()<.42) {
                    const u=x+(x<w/2 ? 18 : -18), v=y+17
                    wash(u,v,24,"rgba(82,255,236,.36)")
                    box(u-1,v-1,3,7,"#ffddac")
                    oval(u,v-3,7,4,season===1 ? "#ffaf72" : "#46ded6")
                    oval(u-1,v-5,3,1.3,"#ffffdb")
                }
            }
        }
    }
    function sea() {
        const water=[["#092a57","#05788d","#26cec7"],["#201f52","#415785","#60bfc8"],
                     ["#061934","#154d6e","#37a7ae"],["#193558","#3175a2","#99eee8"]][season]
        box(0,0,w,h,gradient(0,h,water[0],water[1]))
        wash(w*.46,h*.48,Math.min(w,h)*.68,water[2])
        for(let i=0;i<52;i++) {
            const x=random()*w,y=random()*h,r=random()*48+17
            oval(x,y,r,r*.67,"rgba(9,43,82,.08)")
        }
        for(let i=0;i<690;i++) {
            const x=random()*w,y=random()*h,r=1+random()*8
            oval(x,y,r,.55,i%3 ? "rgba(156,248,255,.21)" : "rgba(14,55,99,.29)")
            if(i%47===0) {box(x-1,y-3,1,6,"#96edee");box(x-4,y,7,1,"#e2ffff")}
        }
        for(let i=0;i<4;i++){
            const x=i%2 ? w : 0,y=i<2 ? 0 : h,r=95+random()*58
            for(let j=0;j<4;j++) {
                const size=r*(1-j*.12)
                oval(x,y,size,size*.83,["rgba(103,255,236,.2)","#72e5df","#e8c585","#3f7058"][j])
            }
            for(let j=0;j<11;j++) {
                const a=random()*Math.PI/2,d=(.25+random()*.59)*r
                const u=x+(x?-1:1)*d*Math.cos(a),v=y+(y?-1:1)*d*Math.sin(a)*.84
                stone(c,u,v,8+random()*10)
                if(j%2)crown(u,v,11+random()*15)
            }
        }
    }
    function fortress(x,y,red) {
        c.save();c.translate(x,y)
        const roof=red ? "#b8324b" : "#2859be", cap=red ? "#ff8960" : "#76e5ff"
        // A stepped floating bastion. The lower facets stay in cool shadow.
        oval(3,17,65,16,shade)
        poly([-60,12,-32,-5,35,-5,60,11,53,24,17,32,-24,31,-55,23],"#3b355a")
        poly([-60,12,-33,-4,36,-4,60,11,22,25,-25,25],"#f0ba6c")
        poly([-55,12,-33,-3,36,-3,55,11,20,22,-25,22],"#977660")
        for(let i=-1;i<=1;i+=2){
            const x=i*47
            poly([x-9,11,x-7,-11,x+7,-11,x+9,11,x,15],"#5b4056")
            box(x-6,-10,8,21,"#e5b97c")
            poly([x-12,-10,x,-37,x+12,-10,x,-7],roof)
            poly([x-12,-10,x,-37,x-2,-10],cap)
            box(x-6,-10,12,2,"#fbd185")
            box(x-2,-5,3,7,"#ffec93")
        }
        box(-35,-12,70,30,"#605474")
        box(-35,-12,70,22,"#c79574")
        for(let i=0;i<7;i++)box(-34+i*10,-17,6,8,"#fbd699")
        for(let i=-1;i<=1;i++) {
            const a=i*31,b=i===0 ? -12 : 0
            box(a-12,b-18,24,36,"#544269")
            box(a-11,b-18,18,33,"#c49376");box(a-11,b-17,5,31,"#ffe09c")
            box(a-13,b-16,26,3,"#fcce7c");box(a-13,b+10,26,3,"#744956")
            for(const x of [a-7,a+2]){
                box(x,b-10,5,10,"#3e2f53")
                box(x+1,b-9,2,7,"#ffc652")
                wash(x+2,b-6,9,"#7afa9e23")
            }
            poly([a-10,b+2,a-2,b+2,a-2,b+11,a-6,b+15,a-10,b+11],roof)
            box(a-8,b+4,3,4,"#ffeab1")
            box(a,b-51,1.5,23,"#502842")
            poly([a+1,b-51,a+17,b-47,a+1,b-42],cap)
            poly([a-17,b-19,a,b-45,a+17,b-19],roof)
            poly([a-17,b-19,a,b-45,a-4,b-19],cap)
            poly([a-4,b-19,a,b-45,a+17,b-19,a+6,b-18],"#670f173e")
            poly([a-9,b-31,a,b-35,a+8,b-31,a,b-33],"#ffe097")
            box(a-17,b-20,34,2,"#f9c476")
        }
        oval(0,7,10,10,"#563346");box(-10,6,20,13,"#563346")
        for(let i=-2;i<=2;i++)box(i*3-1,6,1.5,12,"#bc7650")
        for(let s of [-1,1]) {
            wash(s*14,4,13,"#ff8b21");oval(s*14,4,2,3,"#fff8a4")
        }
        c.restore()
    }
    function skyKeep() {
        const tall=h>w
        meadow()
        const sky=gradient(0,h,["#2362ae","#803e7d","#293d6c","#42679d"][season],["#a3ebff","#ffbd8b","#718da4","#d0eeff"][season])
        for(let side=0;side<2;side++) {
            const length=tall ? h : w, step=length/35
            const edge=[]
            for(let i=0;i<=35;i++)edge.push(22+random()*11+23*Math.sin(Math.PI*i/35)**6)
            c.save()
            if(!tall)c.transform(0,1,1,0,0,0)
            if(side){c.translate(tall ? w : h,0);c.scale(-1,1)}
            c.save()
            c.beginPath();c.moveTo(0,0)
            for(let j=0;j<=35;j++)c.lineTo(edge[j],j*step)
            c.lineTo(0,length);c.closePath();c.clip()
            box(0,0,66,length,sky)
            for(let i=0;i<35;i++) {
                const y=i*step,r=6+random()*13
                oval(random()*13,y,r,r*1.25,"rgba(230,250,255,.60)")
                oval(0,y-r*.6,r*.78,r*.78,"rgba(247,254,255,.52)")
            }
            c.restore()
            for(let i=0;i<35;i++) {
                const y=i*step,a=edge[i],b=edge[i+1]
                poly([a-17,y,b-17,y+step+1,b+3,y+step+1,a+3,y],i%2?"#514461":"#413953")
                poly([a-9,y,b-4,y+step+1,b+6,y+step+1,a+6,y],"#94715a")
                poly([a,y,b,y+step+1,b+7,y+step+1,a+7,y],leaves[2])
            }
            c.restore()
            for(let j=1;j<34;j+=2) {
                const d=edge[j]+4, cross=side ? 460-d : d
                const x=tall ? cross : j*step,y=tall ? j*step : cross
                if(j%5===1)stone(c,x,y,8)
                else pine(c,x,y+9,(.44+random()*.35)*50,leaves)
            }
        }
        // These two mosaics use exactly the same axes as the playable lanes.
        // Leave the central cut open so the silhouettes of large formations read.
        const length=tall?h:w, cross=tall?w:h
        const local=(u,v)=>tall?[u,v]:[v,u]
        // A ravine separates the two keeps. Light fades below the bridge.
        c.save()
        if(!tall)c.transform(0,1,1,0,0,0)
        const cut=length/2
        for(let i=0;i<2;i++){
            const s=i?1:-1
            for(let u=58;u<cross-60;u+=10) {
                const d=10+Math.sin(u*.067)*5+random()*11
                box(u,cut,11,s*d,"#71636491")
                poly([u,cut+s*d,u+9,cut+s*(d-7),u+13,cut+s*(d+8),u+3,cut+s*(d+10)],s>0?"#785044":"#493453")
                box(u,cut+s*(d+7),11,s*3,leaves[2])
            }
        }
        c.restore()
        for(const lane of [0,1]) {
            const axis=cloudLane(tall,lane)*cross
            c.save()
            if(!tall)c.transform(0,1,1,0,0,0)
            c.translate(axis,0)
            const n=Math.max(16,Math.floor(length/22)),step=length*.76/n
            const haze=c.createLinearGradient(-46,0,46,0)
            for(const [p,col] of [[0,"#00dcac68"],[.28,"#83dfbc80"],[.53,"#a4edd49b"],[.8,"#7dd4b679"],[1,"#00dcac68"]])
                haze.addColorStop(p,col)
            box(-46,length*.12,92,length*.76,haze)
            for(let i=0;i<n;++i){
                const y=length*.12+i*step
                if(Math.abs(y-cut)<step*1.35)continue
                for(const side of [-1,1]){
                    const x=(5+random()*24)*side
                    const b=2+random()*5,d=1+random()*3
                    poly([x-b,y,x,y-d,x+b,y-1,x+b*.8,y+d,x-b,y+d],"#6c957556")
                    poly([x-b,y,x,y-d-1,x+b,y-2,x+b*.8,y+1,x-b,y+d-1],"#98ffebbf")
                }
            }
            box(-36,cut-23,72,46,"#503549")
            for(let i=-2;i<=2;i++) {
                box(-34,cut+i*9-4,68,8,i%2?"#b76a39":"#d49350")
                box(-33,cut+i*9-4,66,2,"#f0c07b")
            }
            for(const sign of [-1,1]){
                const y=length/2+sign*21
                box(-38,y-4,76,8,"#46344c")
                box(-39,y-4,78,3,"#ffc76e")
                for(const x of [-36,36]){
                    poly([x-7,y,x,y-11,x+7,y,x,y+11],"#392944")
                    poly([x-5,y,x,y-8,x+5,y,x,y+8],"#f3bf69")
                    poly([x-3,y,x,y-5,x+3,y,x,y+5],"#93f5ff")
                }
            }
            c.restore()
        }
        const mid=cross*(cloudLane(tall,0)+cloudLane(tall,1))*.5
        for(const side of [-1,1]) for(let i=0;i<6;i++) {
            const [x,y]=local(mid+random()*15-7,length*(.5+side*(.078+.049*i)))
            if(i%3===0) stone(c,x,y,10)
            else pine(c,x,y+14,21+random()*22,leaves)
        }
        const [cx,cy]=local(mid,length*.5)
        wash(cx,cy,57,"#afffe49a")
        for(let j=0;j<8;j++){
            c.save();c.translate(cx,cy);c.rotate(j*tau/8)
            poly([-7,0,0,-29,7,0],"#61475c");poly([-4,0,0,-25,4,0],"#ffdd8f")
            c.restore()
        }
        oval(cx,cy,10,10,"#594059");oval(cx,cy,7,7,"#aaf4ff")
        fortress(tall?w/2:46,tall?h-26:h*.48,false)
        fortress(tall?w/2:w-46,tall?65:h*.48,true)
    }
    function vault() {
        const glow=["#ff9853","#ffba5d","#96ddff","#cfaaff"][season]
        box(0,0,w,h,"#17132f")
        for(let x=0;x<w;x+=29) {
            box(x,0,27,h,gradient(0,h,"#362137",random()<.5?"#6a342e":"#4e2a38"))
            box(x+1,0,1,h,"#774333")
            for(let i=0;i<10;i++)box(x+random()*26,random()*h,.8,random()*90,shade)
            for(let y=random()*110;y<h;y+=137) {
                box(x,y,27,2,"#2b1c2a");oval(x+6,y+5,1.5,1.5,"#b46c3f")
            }
        }
        for(let side=0;side<2;side++){
            c.save()
            if(side){c.translate(w,0);c.scale(-1,1)}
            for(let i=0;i<3;i++) {
                const x=39+i*78
                oval(x,38,32,31,"#160f29")
                oval(x,38,29,28,"#755036")
                oval(x,38,26,25,"#40315e")
                box(x-26,38,52,64,gradient(38,102,"#40315e","#214563"))
                for(let j=-1;j<2;j++)box(x+j*12,32,2,70,"#191931")
                for(let j=0;j<4;j++)box(x-26,40+j*15,52,2,"#191931")
            }
            box(0,101,w*.5,12,"#251627");box(0,101,w*.5,3,"#9f5737")
            for(let i=0;i<85;i++) {
                const x=random()*w*.36,y=h-random()*65
                oval(x,y,6,4,"#76321f");oval(x,y-2,6,3,"#efa438");oval(x-1,y-3,4,1,"#ffe687")
            }
            for(let i=0;i<9;i++){
                const x=17+random()*85,y=h-22-random()*27,s=random()*43+10
                poly([x-7,y,x-11,y-s*.7,x-5,y-s,x+7,y-s*.6,x+8,y],"#7147a5")
                poly([x-7,y,x-11,y-s*.7,x-5,y-s,x-1,y-s*.65],"#da94ff")
            }
            box(35,0,3,72,"#d29451")
            box(25,70,24,37,"#362039")
            box(28,74,18,28,glow)
            for(let j=0;j<3;j++)box(29+j*7,74,1.4,28,"#7c422f")
            poly([20,74,36,55,54,74],"#b87545")
            wash(37,87,83,glow);oval(37,87,4,11,"#fff7c0")
            c.restore()
        }
    }
    function studio() {
        const ink=scene==="draw" ? "#137e94" : "#6b428e"
        box(0,0,w,h,gradient(0,h,"#171734","#261731"))
        wash(w*.45,h*.44,Math.max(w,h)*.69,ink)
        // Gold pinpricks, fountain-pen strokes and pencils frame the steady writing surface.
        for(let i=0;i<100;++i) {
            const x=random()*w,y=random()*h,r=random()*2+.4
            oval(x,y,r,r,i%3 ? "#ebdeff55" : "#f5cc84b0")
            if(i%8===0) poly([x-6,y,x-1,y-1,x,y-9,x+1,y-1,x+6,y,x+1,y+1,x,y+9,x-1,y+1],"#ffe1a0")
        }
        for(let i=0;i<4;++i) {
            c.save()
            c.translate(i%2?w:0,i>1?h:0); c.scale(i%2?-1:1,i>1?-1:1)
            for(let k=0;k<4;k++) {
                c.beginPath(); c.moveTo(-2,118+k*8)
                c.bezierCurveTo(45,99,36,26+k*5,130+k*11,-10)
                c.lineWidth=k===2?3:1.2; c.strokeStyle=k===2?"#ffdb8d88":"#e7beed55"; c.stroke()
            }
            c.translate(44,42); c.rotate(.68+random()*.23)
            if(scene==="draw") {
                box(-9,-47,18,81,["#fd7277","#45ccbe","#ea8ec2","#f2ac42"][i])
                box(-5,-44,3,78,gleam);box(-9,-35,18,8,"#f4dbab")
                poly([-9,34,9,34,0,56],"#ffdeb0")
                poly([-3,49,3,49,0,56],"#171a37")
            } else {
                box(-8,-49,16,59,"#18132e");box(-9,6,18,4,"#fad895")
                poly([-7,10,-16,28,0,57,16,28,7,10],"#f0aa51")
                poly([-7,10,-16,28,0,57,0,10],"#ffe4a8")
                oval(0,29,4,4,"#583451");box(-1,30,2,25,"#583451")
            }
            c.restore()
        }
    }
    if(scene==="word" || scene==="draw")studio()
    else if(scene==="loot")vault()
    else if(scene==="islands")sea()
    else if(scene==="cloud")skyKeep()
    else {meadow();borderGrove()}
    const v=c.createRadialGradient(w/2,h/2,80,w/2,h/2,Math.hypot(w,h)*.52)
    v.addColorStop(0,"rgba(8,12,32,0)");v.addColorStop(.7,"rgba(8,12,32,.08)");v.addColorStop(1,"rgba(8,12,32,.48)")
    box(0,0,w,h,v)
}
