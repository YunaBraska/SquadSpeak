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
    // Wrap the moon's path at solar noon, while it is invisible.
    const nightMinute=minutes < (rise+set)/2 ? minutes+1440 : minutes
    const night=Math.max(0,Math.min(1,(nightMinute-set)/Math.max(1,1440-set+rise)))
    const light=twilight*twilight*(3-2*twilight)
    const x=2*phase-1,height=Math.sin(phase*Math.PI)
    const moonX=2*night-1,moonHeight=Math.sin(night*Math.PI)
    return {x,height,light,moonX,moonHeight,
            direction:x*light+moonX*(1-light),elevation:height*light+moonHeight*(1-light)}
}
function skyLights(c,sun,center,travel,base,lift,r) {
    c.save()
    for(const moon of [false,true]) {
        const visibility=moon ? 1-sun.light : sun.light
        if(visibility<=0)continue
        const x=center+travel*(moon?sun.moonX:sun.x), y=base-lift*(moon?sun.moonHeight:sun.height)
        const tint=moon?"#d7edff":"#fff4ca"
        c.globalAlpha=visibility
        glow(c,x,y,3*r,3*r,tint,.68)
        oval(c,tint,x,y,r,r)
        if(moon)oval(c,"#34466b",x+r*.36,y-r*.2,r*.76,r*.76)
    }
    c.restore()
}
function tintMix(hex,other,t) {
    if(t<=0)return hex
    if(t>=1)return other
    const a=parseInt(hex.slice(1),16),b=parseInt(other.slice(1),16)
    const n=s=>Math.round(((a>>s)&255)*(1-t)+((b>>s)&255)*t)
    return "rgb("+n(16)+","+n(8)+","+n(0)+")"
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
    const opacity=c.globalAlpha
    for(let layer=0;layer<3;layer++) {
        c.fillStyle=tones[layer]
        for(let i=0;i<48;i++) {
            const a=(Math.imul(i+layer*55,187157)^(key>>>6))>>>0
            const x=i*w/47,y=h*(.24+.055*layer+(a%19)*.004), roof=y-h*(a%13)*.009
            c.fillRect(x,roof,w/47+1,h*.17)
            if(a%4===0) c.fillRect(x+w/94,roof-h*.05,1,h*.05)
            if(lights && a%3===0) {
                c.globalAlpha=opacity*lights
                c.fillStyle="#ebc28b"
                c.fillRect(x+w/380,roof+h*.008,Math.min(2,w/130),Math.min(2,h/80))
                c.globalAlpha=opacity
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

// Irregular breaks in the canopy. Use a separate stream so adding artwork
// never shifts terrain, objects or playable lanes. Baked into the ground.
function dapple(c,w,h,seed,winter) {
    if(w<32 || h<32)return
    const r=randomFor(seed^0x7d8b), span=Math.min(w,h)
    c.save()
    for(let i=0;i<6;i++) {
        const x=i%2 ? w : 0, y=(Math.floor(i/2)+r()*.78)*h/3
        c.save();c.translate(x,y);c.scale(x?-1:1,1)
        const size=span*(.14+r()*.115)
        glow(c,0,0,size*1.6,size,"#102d48",winter ? .30 : .40)
        for(let j=0;j<12;j++) {
            const a=r()*size,b=(r()-.5)*size*1.3,d=size*(.045+r()*.14)
            polygon(c,j%4 ? "#130e2944" : "#1cfff6c4",
                [a-d,b,a-d*.21,b-d*.64,a+d,b-d*.36,a+d*.38,b+d*.45,a-d*.58,b+d*.48])
        }
        c.restore()
    }
    const shaft=c.createLinearGradient(0,0,0,h*.88)
    shaft.addColorStop(0,winter?"#48edffff":"#45ffec9e")
    shaft.addColorStop(1,"#00fff4ca")
    for(const f of [.18,.27,.54,.56]) {
        const x=w*f,s=span*((f===.18 || f===.56) ? .064 : .015)
        polygon(c,shaft,[x,0,x+s,0,x+span*.43+s*2,h*.88,x+span*.43,h*.88])
    }
    c.restore()
}

// A broken reflection, broad in the foreground. Short horizontal strokes
// stay visually distinct from links, occupied cells and navigation arrows.
function sunTrack(c,w,h,seed,x,y,cold) {
    if(w<32 || h<32)return
    const r=randomFor(seed^0x85ec),u=Math.min(w,h)
    c.save()
    glow(c,x,y,u*.54,u*.67,cold?"#6cddff":"#ffdc9b",.26)
    for(let i=0;i<64;i++) {
        const t=r(),sy=y+u*.58*t
        if(sy>=h)continue
        const dx=(r()+r()-1)*u*(.13+.28*t),tx=x+dx+u*.065*Math.sin(t*7)
        const s=u*(.006+r()*.046)*(1.12-.5*t)
        c.globalAlpha=(.22+.48*r())*(1-t)
        polygon(c,cold?"#b8ffff":"#fff2c3",[tx-s,sy,tx,sy-u*.003,tx+s,sy-u*.001,tx+s*.19,sy+u*.002])
    }
    c.restore()
}

// Broken planes of colour, baked into the existing map texture. The long
// axis follows wind over water and the shorter slopes of a grass terrace.
function facets(c,w,h,seed,water) {
    const random=randomFor(seed^0x2d0b)
    const cols=Math.ceil(9*w/Math.min(w,h)),rows=Math.ceil((water?20:11)*h/Math.min(w,h))
    const dx=w/cols,dy=h/rows
    const light=water?["#1477f3ff","#1666cfb2","#15234570","#10a2ffff","#1b042046"]:
                      ["#10fffac5","#1023314c","#17234e45","#19fff291","#0bc7ffdd"]
    let previous=[]
    for(let j=0;j<=rows;j++) {
        const points=[]
        for(let i=0;i<=cols;i++){
            const x=dx*(i+(i===0||i===cols ? 0 : (random()-.5)*.8))
            const y=dy*(j+(j===0||j===rows ? 0 : (random()-.5)*.76))
            points.push([x,y])
            if(!j||!i)continue
            const a=previous[i-1],b=previous[i],d=points[i-1]
            polygon(c,light[Math.floor(random()*5)],[a[0],a[1],b[0],b[1],x,y])
            if(random()<.55)polygon(c,light[Math.floor(random()*5)],[a[0],a[1],x,y,d[0],d[1]])
        }
        previous=points
    }
}

// Trim vertical land faces with a sunlit lip and a deep blue contact shadow.
function escarpment(c,x,y,width,depth,seed,ice) {
    const rand=randomFor(seed),n=8
    for(let i=0;i<n;++i) {
        const a=x+width*i/n,b=x+width*(i+1)/n
        const base=y+Math.sin(i*Math.PI/n)*depth*.18
        const fall=depth*(.55+rand()*.45)
        polygon(c,ice?"#38516c":"#433456",[a,base,b+1,base,b-3,base+fall,a+3,base+fall*.8])
        polygon(c,ice?"#729eb1":"#765268",[a,base,b-1,base,a+5,base+fall*.8])
        polygon(c,ice?"#c5eff1":"#ffda88",[a,base,b+1,base,b-1,base+2,a+1,base+4])
    }
}
// One baked set of cut stones per board. Pieces, legal targets and ownership
// are independent overlays, so no repaint is needed when the turn changes.
function paving(c,cols,rows,hex,ruins,board) {
    const slabs=ruins ? [["#be7855","#a25543","#733941"],["#a85b47","#87433e","#592e3e"]]
                       : [["#559295","#346777","#234457"],["#386b7b","#244e63","#19334c"]]
    // Gradients stay in stone coordinates. Reuse both finishes across the
    // board and vary the cut, so rows never look like repeated buttons.
    const faces=slabs.map(tones=>{
        const finish=c.createLinearGradient(.2,0,.68,1)
        finish.addColorStop(0,tones[0]);finish.addColorStop(.54,tones[1]);finish.addColorStop(1,tones[2])
        return finish
    })
    const path=hex?[.5,.012,.97,.244,.97,.737,.5,.969,.03,.737,.03,.244]:
                   [.08,.015,.92,.015,.985,.08,.985,.856,.919,.921,.08,.921,.015,.856,.015,.08]
    const lit=hex?[.03,.244,.5,.012,.97,.244,.5,.083,.086,.28,.03,.737]:
                  [.015,.08,.08,.015,.92,.015,.985,.08,.12,.064,.055,.12,.015,.856]
    const rim=hex?[.03,.737,.5,.969,.97,.737,.97,.244,.905,.69,.5,.88]:
                  [.015,.856,.893,.839,.985,.08,.985,.856,.919,.921,.08,.921]
    const random=randomFor(91*rows+cols), half=Math.floor(cols/2)
    c.save()
    for(let i=0;i<rows*cols;i++){
        const x=i%cols,y=Math.floor(i/cols)
        if((hex && Math.abs(x+y-2*half)>half)||board?.[i]?.void)continue
        const alt=(x+y)%2
        c.save();c.translate(x+(hex?(y-half)*.5:0),y+(hex?(half-y)*.1339746:0))
        // Extend only exposed south faces. A hex can have one exposed
        // half and a neighbour on the other, so draw each half separately.
        const bottom=ruins ? y===rows-1 : board?.[i+cols]?.void
        if(bottom || hex && (x===0 || x+y===3*half)) {
            const depth=.27+random()*.23
            for(const side of [-1,1]) {
                if(!bottom && (side<0 ? x!==0 : x+y!==3*half))continue
                const a=side<0 ? .013 : .987,b=hex?.72:.87,mid=hex?.97:.87
                const edge=ruins ? "#d59055" : "#71c1be"
                polygon(c,ruins?"#431f37":"#0d2136",[a,b,.5,mid,.5,mid+depth,a-side*.08,b+depth*.75])
                polygon(c,side<0 ? (ruins?"#814145":"#285565") : (ruins?"#612f3a":"#16374b"),
                        [a,b,.5,mid,.5,mid+depth*.81,a-side*.10,b+depth*.62])
                polygon(c,edge,[a,b+.09,.5,mid+.09,.5,mid+.14,a,b+.13])
            }
        }
        c.translate(0,.068);polygon(c,ruins?"#341f32":"#0c1828",path);c.translate(0,-.068)
        polygon(c,faces[alt],path)
        const cut=.17+random()*.42, depth=.17+random()*.42
        polygon(c,"#17fff4d8",hex?[.06,.27,.5,.063,.76,.19,cut,.29,.06,depth]:
                                      [.055,.08,cut,.045,cut*.72,depth*.62,.055,depth])
        polygon(c,ruins?"#8bffe3a2":"#818be6e3",lit)
        polygon(c,"#65122038",rim)
        // Let light from the horizon catch the north edge of each slab.
        if(!hex && (i%5===1 || i%7===2)) {
            polygon(c,ruins?"#24ffcb79":"#239de8f7",[.07,.08,.54,.08,.32,.45,.07,.63])
            polygon(c,"#1a111630",[.38,.83,.95,.34,.95,.82])
        }
        if(random()<.18) {
            // Small chips stay on the edge, clear of the pawn and move cues.
            polygon(c,"#720c192b",[.97,.41,.81,.45,.72,.56,.81,.49,.97,.50])
            polygon(c,"#54ffe4bb",[.97,.50,.81,.49,.97,.54])
        }
        c.restore()
    }
    c.restore()
}

// Project a mullioned window onto the room, under all interactive items.
function windowLight(c,w,h,moon) {
    c.save()
    const light=c.createLinearGradient(0,0,0,h*.79)
    light.addColorStop(0,moon?"#5ba8e6ff":"#59fff8c4")
    light.addColorStop(1,moon?"#00759ff6":"#00ffe997")
    for(let i=0;i<3;i++) {
        const x=.16+.126*i
        for(const y of [0,.28]) {
            const bottom=y===0 ? .254 : .79
            const a=(x+y*.52)*w,b=(x+bottom*.52)*w,pane=w*.111
            polygon(c,light,[a,y*h,a+pane,y*h,b+pane,bottom*h,b,bottom*h])
        }
    }
    c.restore()
}

function pencil(c,ink) {
    box(c,-51,-4,163,14,4,"#562b1427")
    box(c,-51,-8,144,13,3,ink)
    box(c,-46,-6,139,3,1,"#64fffbde");box(c,-44,-8,9,13,1,"#ead1a2")
    polygon(c,"#f9d5a5",[93,-8,118,-2,93,5])
    polygon(c,"#36283a",[110,-4,119,-2,110,1])
}

// The three words carry no star rating. The illustration tells the author
// whether the next action is drawing a clue or guessing letters.
function wordCard(c,draw) {
    if(draw) {
        c.rotate(-.16)
        box(c,-28,-18,60,44,4,"#760c111d")
        box(c,-30,-22,60,44,4,"#ffebc1")
        c.beginPath();c.moveTo(-21,9);c.bezierCurveTo(8,-38,-22,12,4,6)
        c.strokeStyle="#21658c";c.lineWidth=3;c.stroke()
        c.translate(5,6);c.rotate(2.42);c.scale(.34,.44);c.translate(-119,2)
        pencil(c,"#f38a4a")
    } else {
        for(const side of [1,-1]) {
            c.save();c.scale(side,1)
            polygon(c,"#b35b37",[0,0,36,-16,36,22,6,24,0,27])
            polygon(c,"#eab26a",[0,-10,33,-17,33,18,8,19,0,24])
            polygon(c,side===1?"#ffedbc":"#fff7dd",[0,-14,9,-20,29,-22,29,14,9,16,0,21])
            for(let i=-9;i<12;i+=7)line(c,6,i,23,i-3,1.8,"#a16b4b")
            c.restore()
        }
        polygon(c,"#cb3e59",[15,-21,23,-22,23,1,19,-2,15,2])
    }
}

// The interactive paper remains a 400:260 sheet for every drawing client.
// Paint the desk into the letterbox margins only, never into a shared stroke.
function desk(c,w,h,paperW,paperH) {
    c.reset()
    if(w<1 || h<1)return
    const l=(w-paperW)/2,t=(h-paperH)/2
    const grain=c.createLinearGradient(0,0,w,h)
    grain.addColorStop(0,"#664047");grain.addColorStop(.4,"#bc7352");grain.addColorStop(1,"#613745")
    c.fillStyle=grain;c.fillRect(0,0,w,h)
    const rand=randomFor(991)
    for(let i=0;i<h;i+=6) {
        c.beginPath();c.moveTo(0,i)
        c.bezierCurveTo(w*.37,i-8*rand(),w*.67,i+9*rand(),w,i-2)
        c.lineWidth=i%60===0 ? 2 : 1;c.strokeStyle=i%60===0 ? "#48301330" : "#1dffd690";c.stroke()
    }
    const colors=["#e76755","#ffbe3d","#65dece","#569efb","#d585ee"]
    for(let side=0;side<2;side++) {
        c.save()
        if(side){c.translate(w,h);c.rotate(Math.PI)}
        if(l>t){c.translate(0,h);c.rotate(-Math.PI/2)}
        const gap=Math.max(l,t),span=l>t?h:w
        if(gap>22){
            c.translate(span*.5,gap*.51)
            const s=Math.min(span/350,gap/81)
            c.scale(s,s)
            for(let j=0;j<3;j++){
                c.save();c.translate(-115,(j-1)*21);c.rotate((j-1)*.059)
                pencil(c,colors[side*2+j]);c.restore()
            }
            c.rotate(-.16)
            // Loose curls and a sharpened point look like studio materials,
            // not a colour selector. The game uses one shared ink colour.
            c.save();c.translate(88,0);c.rotate(side?.16:-.22)
            box(c,-51,-20,102,53,4,"#9d341c32")
            box(c,-54,-25,102,53,3,"#fff1c8")
            for(let i=0;i<4;i++) {
                c.beginPath();c.moveTo(-44+rand()*53,-16+i*10);c.lineTo(35-rand()*18,-17+i*10)
                c.strokeStyle=colors[i];c.lineWidth=4;c.lineCap="round";c.stroke()
            }
            box(c,-16,-31,30,11,0,"#bbe9c28b");c.restore()
        }
        c.restore()
    }
    windowLight(c,w,h,false)
    box(c,l+2,t+6,paperW,paperH,3,"#88251121")
    box(c,l-3,t-3,paperW+6,paperH+7,2,"#f3d09d")
}
function library(c,w,h) {
    c.reset()
    if(w<1 || h<1)return
    const light=c.createLinearGradient(0,0,0,h)
    light.addColorStop(0,"#342152");light.addColorStop(.39,"#985051")
    light.addColorStop(.5,"#52314a");light.addColorStop(.545,"#ffd690");light.addColorStop(1,"#fae7bd")
    c.fillStyle=light;c.fillRect(0,0,w,h)
    const mid=w*.5,limit=h*.48,rand=randomFor(345)
    for(let row=0;row<3;row++){
        const pitch=limit/3,y=(row+1)*pitch
        for(let x=0;x<w;){
            const size=6+rand()*12,height=pitch*(.45+rand()*.45)
            const flag=["#407b82","#ae5544","#5c4a79","#c17f51","#5d9c8b"][Math.floor(rand()*5)]
            box(c,x,y-height,size,height,2,flag)
            box(c,x+1,y-height+3,size-2,2,0,"#b2ffda9b");box(c,x,y-8,size,1,0,"#dba56f")
            box(c,x+size*.7,y-height+1,size*.3,height-1,0,"#61201139")
            x+=size+1
        }
        box(c,0,y-3,w,6,0,"#35192e");box(c,0,y-5,w,2,0,"#d59860")
    }
    windowLight(c,w,limit,false)
    const r=Math.min(w*.35,limit*.68)
    glow(c,mid,limit*.48,r*1.72,r*1.4,"#ffbe64",.83)
    const y=limit*.56
    oval(c,"#361c38",mid,y,r,r);oval(c,"#eab068",mid,y,r*.944,r*.944)
    oval(c,"#3d3155",mid,y,r*.91,r*.91)
    c.save();c.translate(mid,y)
    for(let j=0;j<16;j++){
        c.rotate(Math.PI/8)
        polygon(c,j%2 ? "#cb6656" : "#ffbc6c",[0,-r*.89,r*.15,-r*.65,0,-r*.31,-r*.15,-r*.65])
    }
    c.restore()
    glow(c,mid,y,r,r,"#fff39d",.86)
    for(let i=0;i<42;i++)oval(c,"#dfffe6a4",rand()*w,rand()*limit,rand()*1.7+.3,1.15)
    // An open folio behind the guess. No decoration crosses the letter wells.
    polygon(c,"#5f3241",[0,h*.54,mid,h*.465,w,h*.54,w,h,0,h])
    for(const dir of [-1,1]){
        c.save();c.translate(mid,0);c.scale(dir,1)
        for(let j=3;j>=0;j--){
            c.beginPath();c.moveTo(0,h*.518+3*j);c.quadraticCurveTo(w*.22,h*.433+4*j,mid,h*.506+j*4)
            c.lineTo(mid,h);c.lineTo(0,h);c.closePath()
            c.fillStyle=j?"#b78461":"#ffedc5";c.fill()
            c.strokeStyle="#ddb984";c.lineWidth=1;c.stroke()
        }
        for(let j=h*.72;j<h;j+=21)line(c,12,j,mid-10,j-2,1,"#38ae7236")
        c.restore()
    }
}
function sanctuary(c,w,h,seed,ruins) {
    const rand=randomFor(seed), sky=c.createLinearGradient(0,0,0,h)
    const hues=ruins?["#2b1539","#d26056","#faba73","#442347","#191730"]:["#091d40","#386895","#76ede9","#1f4569","#13142d"]
    for(let j=0;j<hues.length;j++)sky.addColorStop([0,.14,.25,.49,1][j],hues[j])
    c.fillStyle=sky;c.fillRect(0,0,w,h)
    const sun=w*(.3+rand()*.4)
    glow(c,sun,h*.175,135,135,ruins?"#ffd996":"#99fbff",.85)
    const skyInk=ruins?"#ffd37e":"#97eaff"
    // Broken rings and a rim-lit satellite frame the summit. The same
    // scene reads as a solar ruin or a night shrine on the two boards.
    c.save();c.translate(sun,h*.175);c.rotate(ruins?-.28:.26)
    for(const radius of [58,64,92]){
        c.beginPath();c.arc(0,0,radius,.17,Math.PI*1.94)
        c.lineWidth=radius===58?2:1;c.strokeStyle=ruins?"#87ffe6b0":"#71c6faff";c.stroke()
    }
    for(let i=0;i<24;i++) {
        c.rotate(Math.PI/12)
        line(c,0,-66,0,i%3?-69:-77,1.8,"#9dfff1b5")
    }
    glow(c,77,0,23,23,skyInk,.78)
    oval(c,skyInk,77,0,7,7)
    oval(c,ruins?"#6a3142":"#314674",79,1,6,6)
    const disc=c.createLinearGradient(0,-38,0,38)
    disc.addColorStop(0,"#fffde5");disc.addColorStop(1,skyInk)
    oval(c,disc,0,0,38,38)
    c.restore()
    for(let j=0;j<3;j++) {
        const base=(.29+j*.052)*h
        for(let x=-90;x<w+120;x+=72) {
            const high=(30+rand()*99)/(1+j*.29)
            polygon(c,["#96514870","#c431385f","#ec202745"][j],[x-70,base,x+14,base-high,x+115,base,x+94,base+h*.12,x-70,base+h*.12])
            polygon(c,"#38ffdfb5",[x-70,base,x+14,base-high,x-9,base-high*.29,x+8,base-high*.37])
        }
    }
    for(const dir of [-1,1]) {
        c.save();c.translate(dir<0?w:0,0);c.scale(dir,1)
        for(let j=0;j<5;j++) {
            const y=h*(.16+j*.20)+28*rand(),x=34*rand(),size=32+rand()*43
            polygon(c,"#141d34",[x-17,y,x-13,y-size,x,y-size-19,x+14,y-size,x+16,y])
            polygon(c,"#364361",[x-15,y,x-12,y-size,x,y-size-17,x,y])
            for(let k=0;k<2;k++){
                const v=y-size+6+k*7
                polygon(c,"#c4a26e",[x-18,v,x+18,v,x+18,v+3,x-18,v+3])
            }
            const ink=ruins?"#ffbe53":"#4dffe0"
            glow(c,x,y-size-16,40,47,ink,.58)
            polygon(c,ink,[x,y-size-32,x+6,y-size-20,x,y-size-11,x-6,y-size-20])
        }
        c.restore()
    }
    for(let i=0;i<105;i++)oval(c,"#9cffeeaf",rand()*w,rand()*h,1.1,1.25)
}
// Canvas and actors share the same gate centres, including at a reduced paint resolution.
function cloudKeep(w,h,red) {
    const unit=Math.min(w,h)/460
    return h>w ? [w*.5,red?82*unit:h-38*unit] : [red?w-69*unit:69*unit,h*.48]
}
// Reserve the same span for the marching files, bridge deck and approaches.
const cloudBand=.35
function cloudLane(tall,lane) {return (tall?.5:.48)+(lane?.215:-.215)}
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
        facets(c,w,h,seed,false)
        dapple(c,w,h,seed,season===3)
        for(let i=0;i<480;i++) {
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
        facets(c,w,h,seed,true)
        sunTrack(c,w,h,seed,w*.32,h*.08,season===3)
        // The pale shallows outline the shelves, leaving a dark shipping channel.
        for(let side of [-1,1]) {
            const x=side<0 ? 0 : w
            for(let j=0;j<4;++j) {
                const y=(j+random()*.65)*h/4
                glow(c,x,y,w*.35,h*.23,"#4efcce",.33)
                for(let k=0;k<3;++k) {
                    c.beginPath()
                    c.moveTo(x,y-h*.13)
                    c.bezierCurveTo(x-side*w*(.26-.034*k),y-h*.045,x-side*w*.08,y+h*.056,x,y+h*.13)
                    c.lineWidth=k===0 ? 2 : 1;c.strokeStyle="#32bcfff4";c.stroke()
                }
            }
        }
        for(let i=0;i<375;i++) {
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
        const halfDeck=cross*cloudBand/2+3
        const local=(u,v)=>tall?[u,v]:[v,u]
        // A ravine separates the two keeps. Light fades below the bridge.
        c.save()
        if(!tall)c.transform(0,1,1,0,0,0)
        const cut=length/2
        const abyss=c.createLinearGradient(0,cut-39,0,cut+37)
        abyss.addColorStop(0,"#245768");abyss.addColorStop(.39,"#48cfcf")
        abyss.addColorStop(.66,"#227495");abyss.addColorStop(1,"#152b58")
        box(43,cut-27,cross-86,54,abyss)
        for(let i=0;i<6;i++)escarpment(c,43+i*(cross-86)/6,cut-30,(cross-86)/6,19,seed+i,season===3)
        for(let i=0;i<2;i++){
            const s=i?1:-1
            for(let u=42;u<cross-42;u+=10) {
                const d=27+Math.sin(u*.067)*4+random()*6
                box(u,cut+s*d,11,s*6,"#53634941")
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
            const haze=c.createLinearGradient(-halfDeck,0,halfDeck,0)
            for(const [p,col] of [[0,"#00dcac68"],[.28,"#83dfbc80"],[.53,"#a4edd49b"],[.8,"#7dd4b679"],[1,"#00dcac68"]])
                haze.addColorStop(p,col)
            box(-halfDeck,length*.12,halfDeck*2,length*.76,haze)
            for(let i=0;i<n;++i){
                const y=length*.12+i*step
                if(Math.abs(y-cut)<step*1.35)continue
                for(const side of [-1,1]){
                    const x=(5+random()*halfDeck*.74)*side
                    const b=2+random()*5,d=1+random()*3
                    poly([x-b,y,x,y-d,x+b,y-1,x+b*.8,y+d,x-b,y+d],"#6c957556")
                    poly([x-b,y,x,y-d-1,x+b,y-2,x+b*.8,y+1,x-b,y+d-1],"#98ffebbf")
                }
            }
            c.save()
            c.translate(0,cut)
            box(-halfDeck,-42,2*halfDeck,84,"#503549")
            // Stagger the joints, keeping the deck quieter than the fighters.
            for(let i=0;i<7;i++) {
                const y=i*10-34
                box(-halfDeck+2,y,2*halfDeck-4,9,i%2?"#a76743":"#b77a4c")
                box(-halfDeck+2,y,2*halfDeck-4,1,"#e9b574")
                for(let x=-halfDeck+20+(i%2)*26;x<halfDeck-5;x+=53) {
                    box(x,y,1.5,9,"#693e36")
                    box(x-3,y+3,1.5,2,"#f1c48f")
                }
            }
            for(const sign of [-1,1]) {
                const y=sign*38
                box(-halfDeck-2,y-5,2*halfDeck+4,10,"#563947")
                box(-halfDeck-2,y-4,2*halfDeck+4,3,"#dfaa64")
                box(-halfDeck+4,y,2*halfDeck-8,3,"#90623f")
            }
            c.restore()
            c.restore()
            // Half-buried shoulder stones and pairs of signal fires line the approaches.
            for(const sign of [-1,1]) for(const dir of [-1,1]) {
                const [x,y]=local(axis+sign*(halfDeck+1),cut+dir*44)
                stone(c,x,y+6,10)
                glow(c,x,y-6,29,25,"#ffc33d",.86)
                poly([x-6,y+2,x+1,y-20,x+6,y-2,x,y+6],"#ff7b32")
                oval(x,y-2,3,6,"#fffaaa")
            }
        }
        const mid=cross*(cloudLane(tall,0)+cloudLane(tall,1))*.5
        for(const side of [-1,1]) for(let i=0;i<6;i++) {
            const [x,y]=local(mid+random()*15-7,length*(.5+side*(.078+.049*i)))
            if(i%3===0) stone(c,x,y,10)
            else pine(c,x,y+14,21+random()*22,leaves)
        }
        const [cx,cy]=local(mid,length*.5)
        wash(cx,cy,27,"#afffe46a")
        for(let j=0;j<8;j++){
            c.save();c.translate(cx,cy);c.rotate(j*tau/8)
            poly([-5,0,0,-16,5,0],"#61475c");poly([-3,0,0,-13,3,0],"#ffdd8f")
            c.restore()
        }
        oval(cx,cy,6,6,"#594059");oval(cx,cy,4,4,"#aaf4ff")
        for(const red of [false,true]) {
            const [x,y]=cloudKeep(w,h,red)
            glow(c,x,y,107,82,red?"#ff7848":"#4bd9ff",.52)
            c.save();c.translate(x,y);c.scale(1.16,1.16)
            fortress(0,0,red);c.restore()
        }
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
        windowLight(c,w,h,true)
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
    else if(scene==="elements" || scene==="relic")sanctuary(c,w,h,seed,scene==="relic")
    else if(scene==="loot")vault()
    else if(scene==="islands")sea()
    else if(scene==="cloud")skyKeep()
    else {meadow();borderGrove()}
    const v=c.createRadialGradient(w/2,h/2,80,w/2,h/2,Math.hypot(w,h)*.52)
    v.addColorStop(0,"rgba(8,12,32,0)");v.addColorStop(.7,"rgba(8,12,32,.08)");v.addColorStop(1,"rgba(8,12,32,.48)")
    box(0,0,w,h,v)
}
