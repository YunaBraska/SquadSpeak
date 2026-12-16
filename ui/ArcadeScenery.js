.pragma library

// Public match UUID only. Never draw from the host's private simulation generator.
function seedFor(match,scene) {
    let h=5381
    for (const ch of scene+match) h=((h*33)^ch.charCodeAt(0))>>>0
    return h & 0x7fffffff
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
        ["#36223e","#752f42","#ab463c","#e7853a","#ffcd65"],
        ["#10203e","#14375a","#185c73","#379689","#87d9a1"],
        ["#24365b","#295271","#428595","#96d5d9","#ecffff"]
    ]

// A close branch sits in front of the distant canopy and moves in the opposite direction.
function branch(c,seed) {
    c.reset()
    c.translate(5,5)
    const tones=foliage[seed%4]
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

function paint(c,width,height,scene,seed) {
    c.reset()
    const scale=Math.min(width,height)/460, w=width/scale, h=height/scale, tau=Math.PI*2
    c.scale(scale,scale)
    let state=seed
    function random() {
        state=(1664525*state+1013904223)>>>0
        return state/4294967296
    }
    function box(x,y,a,b,color) {
        c.fillStyle=color; c.fillRect(x,y,a,b)
    }
    function oval(x,y,a,b,color) {
        c.fillStyle=color; c.beginPath(); c.ellipse(x-a,y-b,a*2,b*2); c.fill()
    }
    function poly(points,color) {
        c.beginPath(); c.moveTo(points[0],points[1])
        for(let i=2;i<points.length;i+=2)c.lineTo(points[i],points[i+1])
        c.closePath(); c.fillStyle=color; c.fill()
    }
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
    const season=seed%4
    const shade="rgba(5,16,35,.38)", gleam="rgba(255,255,225,.23)"
    const leaves=foliage[season]
    function stone(x,y,r) {
        oval(x+2,y+3,r*1.1,r*.63,shade)
        poly([x-r,y,x-r*.6,y-r*.61,x+.3*r,y-r*.8,x+r,y-r*.1,x+.5*r,y+r*.5,x-r*.62,y+r*.37],"#314856")
        poly([x-r,y,x-r*.6,y-r*.61,x+.3*r,y-r*.8,x+.53*r,y-r*.29,x-r*.2,y+r*.01],"#739398")
        poly([x-r*.6,y-r*.61,x+.3*r,y-r*.8,x-.27*r,y-r*.48],gleam)
    }
    function pine(x,y,s) {
        c.save();c.translate(x,y);c.scale(s,s)
        oval(4,1,16,5,shade)
        box(-2,-14,4,16,"#50323a")
        for(let k=0;k<3;k++) {
            const r=16-k*3, b=-4-10*k
            poly([-r,b,-r*.68,b-8,0,b-29,r,b,r*.26,b-2,0,b+2],leaves[k])
            poly([-r,b-2,0,b-29,-2,b-9,-6,b-4,-6,b-7],leaves[k+2])
            poly([-2,b-9,0,b-29,r,b-2,4,b-6],leaves[k+1])
        }
        c.restore()
    }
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
            ["#10453f","#48945a","#9dc852"],["#42334c","#826147","#d69a4a"],
            ["#122542","#205465","#459385"],["#233d60","#619298","#bbd7c5"]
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
                stone(x+7,y+6,10*size)
                if(random()<.5)pine(x,y+15,size)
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
            if(i%17===0) {box(x-1,y-3,1,6,"#96edee");box(x-4,y,7,1,"#e2ffff")}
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
                stone(u,v,8+random()*10)
                if(j%2)crown(u,v,11+random()*15)
            }
        }
    }
    function fortress(x,y,red) {
        c.save();c.translate(x,y)
        const roof=red ? "#b8324b" : "#2859be", cap=red ? "#ff8960" : "#76e5ff"
        oval(3,14,54,13,shade)
        box(-35,-12,70,30,"#605474")
        box(-35,-12,70,22,"#c79574")
        for(let i=0;i<7;i++)box(-34+i*10,-17,6,8,"#fbd699")
        for(let i=-1;i<=1;i++) {
            const a=i*31,b=i===0 ? -12 : 0
            box(a-12,b-18,24,36,"#544269")
            box(a-11,b-18,18,33,"#c49376");box(a-11,b-17,5,31,"#ffe09c")
            box(a-13,b-16,26,3,"#fcce7c");box(a-13,b+10,26,3,"#744956")
            box(a-2,b-10,4,9,"#3e2f53")
            box(a,b-51,1.5,23,"#502842")
            poly([a+1,b-51,a+17,b-47,a+1,b-42],cap)
            poly([a-17,b-19,a,b-45,a+17,b-19],roof)
            poly([a-17,b-19,a,b-45,a-4,b-19],cap)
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
                if(j%5===1)stone(x,y,8)
                else pine(x,y+9,.44+random()*.35)
            }
        }
        // Positions shared with CloudBoard, measured perpendicular to the two lanes.
        for(let lane=0;lane<2;lane++) {
            const cross=laneFraction(tall,lane)*460
            c.save()
            if(!tall)c.transform(0,1,1,0,0,0)
            const len=tall ? h : w
            for(const band of [[24,"#715444"],[21,"#cc9460"],[17,"#edcb89"]])
                box(cross-band[0]/2,0,band[0],len,band[1])
            for(let i=0;i<len;i+=12) {
                box(cross-8,i,16,1.1,"#bb8d63")
                box(cross-5+random()*9,i,1.1,12,"#d1a26d")
                box(cross-8,i+1,15,1,gleam)
            }
            c.restore()
        }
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
function laneFraction(tall,lane) { return tall ? (lane ? .669 : .327) : (lane ? .597 : .335) }
