.pragma library
.import "ArcadeScenery.js" as Landscape

// Everything is drawn in logical scene units. The map uses a 40-unit cell;
// callers can resize it without changing coastlines or ship silhouettes.
function poly(c,fill,p) { Landscape.polygon(c,fill,p) }
function oval(c,fill,x,y,rx,ry) { Landscape.oval(c,fill,x,y,rx,ry) }
function stroke(c,col,width,p) {
    if(p.length<4)return
    c.beginPath();c.moveTo(p[0],p[1])
    for(let i=2;i<p.length;i+=2)c.lineTo(p[i],p[i+1])
    c.strokeStyle=col;c.lineWidth=width;c.stroke()
}
function tintMix(hex,other,t) {
    const a=parseInt(hex.slice(1),16),b=parseInt(other.slice(1),16)
    const n=s=>Math.round(((a>>s)&255)*(1-t)+((b>>s)&255)*t)
    return "rgb("+n(16)+","+n(8)+","+n(0)+")"
}
function sea(c,w,h,seed,season) {
    if(w<=0 || h<=0)return
    const r=Landscape.randomFor(seed>>>0), winter=season===3
    c.save();c.beginPath();c.rect(0,0,w,h);c.clip()
    const base=c.createLinearGradient(0,0,w*.45,h)
    base.addColorStop(0,winter?"#183b59":"#153c58")
    base.addColorStop(.47,winter?"#1b506a":"#12758b")
    base.addColorStop(1,"#112e48")
    c.fillStyle=base;c.fillRect(0,0,w,h)
    Landscape.facets(c,w,h,seed,true)
    // Broad, gently broken currents, beneath the fine surface markings.
    for(let i=0;i<Math.max(3,Math.floor(w*h/15000));++i) {
        const x=r()*w,y=r()*h,rx=34+r()*76,ry=7+r()*19
        c.beginPath();c.moveTo(x-rx,y)
        c.bezierCurveTo(x-rx*.35,y-ry,x+rx*.25,y+ry*.75,x+rx,y-ry*.25)
        c.bezierCurveTo(x+rx*.28,y+ry*1.35,x-rx*.32,y+ry*.22,x-rx,y)
        c.closePath();c.fillStyle=i%2?"rgba(75,178,180,.085)":"rgba(9,32,63,.12)";c.fill()
    }
    const step=32
    for(let y=8;y<h+12;y+=step)for(let x=0;x<w+25;x+=step) {
        const xx=x+r()*20-10,yy=y+r()*15-7,len=5+r()*13
        c.beginPath();c.moveTo(xx-len*.5,yy)
        c.quadraticCurveTo(xx-len*.1,yy-2-r()*2,xx+len*.5,yy-1)
        c.strokeStyle=r()<.32?"rgba(139,221,222,.32)":"rgba(82,160,184,.24)"
        c.lineWidth=.85;c.stroke()
        if(r()<.32)stroke(c,"rgba(135,210,217,.17)",.7,[xx+3,yy+3,xx+len*.5+3,yy+2])
    }
    c.restore()
}
// Trace the outline once with land on the right, rounding each corner
// between edge midpoints. A right turn separates diagonally touching reefs.
function shoreline(c,cells,land,n,r) {
    const dx=[1,0,-1,0],dy=[0,1,0,-1]
    const seen=new Set()
    c.beginPath()
    for(const a of cells) {
        if(land(a.i,a.j-1) || seen.has(a.i+","+a.j))continue
        let i=a.i,j=a.j,dir=0
        const points=[]
        do {
            if(dir===0)seen.add(i+","+j)
            // Vary the distance from the grid without covering navigable water.
            const inset=.03+.15*r()
            points.push([(i+dx[dir]*.5-dy[dir]*inset)*n,(j+dy[dir]*.5+dx[dir]*inset)*n])
            i+=dx[dir];j+=dy[dir]
            const x=i+(dx[dir]-dy[dir]-1)/2,y=j+(dy[dir]+dx[dir]-1)/2
            if(!land(x,y))dir=(dir+1)%4
            else if(land(x+dy[dir],y-dx[dir]))dir=(dir+3)%4
        } while(i!==a.i || j!==a.j || dir!==0)
        const last=points[points.length-1]
        c.moveTo((last[0]+points[0][0])/2,(last[1]+points[0][1])/2)
        for(let k=0;k<points.length;++k) {
            const p=points[k],q=points[(k+1)%points.length]
            c.quadraticCurveTo(p[0],p[1],(p[0]+q[0])/2,(p[1]+q[1])/2)
        }
        c.closePath()
    }
}
// The generated water masks line up across fleet boundaries. One shared
// coastline also covers the margins, so there is no per-captain backdrop.
function chart(c,x,y,u,w,h,sectors,sideways,seed,season) {
    if(u<=0 || !sectors.length)return
    const r=Landscape.randomFor(seed>>>0), n=40
    const edgeX=Math.min(16,Math.ceil(x/u)+1),edgeY=Math.min(16,Math.ceil(y/u)+1)
    const field=Array.from({length:h},()=>Array(w).fill(0))
    for(const z of sectors)for(let j=0;j<9;++j)for(let i=0;i<9;++i) {
        field[z.y+j][z.x+i]=(z.rows[j] & (1<<i)) ? (z.ally ? 1 : 2) : -1
    }
    const split=sectors.length>1, length=sideways?h:w
    const gap=Math.floor(length*(.38+.24*r()))
    const tip=Math.max(1,Math.round(.09*length))
    const land=(a,b)=>{
        if(a< -edgeX || b< -edgeY || a>=w+edgeX || b>=h+edgeY)return false
        const value=field[b]?.[a]
        if(value)return value===-1
        const t=sideways?b:a, d=sideways?a-Math.floor(w/2):b-Math.floor(h/2)
        // Keep the beacon on continuous land and leave a strait at its tip.
        if(split && Math.abs(d)<=1) {
            const distance=Math.abs(t-gap)-tip
            if(d===0)return distance>0
            // Join adjacent land to the cape instead of leaving thin parallel strips.
            const bank=sideways ? field[b]?.[a+d] : field[b+d]?.[a]
            return distance>1 && (bank===-1 || distance>length*.18)
        }
        // Continue the ends of the strait into the margins. Keep open sea
        // around the nameplates and outside staggered fleet positions.
        return split && Math.abs(d)<2+Math.min(4,Math.max(-t,t-length+1)*.52)
            && (t<0 || t>=length)
    }
    c.save();c.translate(x,y);c.scale(u/n,u/n)
    for(let j=0;j<h;++j)for(let i=0;i<w;++i)if(field[j][i]>0) {
        const a=i*n,b=j*n
        c.fillStyle=field[j][i]===1?"rgba(18,156,160,.17)":"rgba(6,23,54,.36)"
        c.fillRect(a,b,n+.2,n+.2)
        stroke(c,"rgba(160,207,220,.38)",1.05,[a,b+n,a,b,a+n,b])
        stroke(c,"rgba(177,239,235,.73)",1.1,[a+3,b+8,a+3,b+3,a+8,b+3])
    }
    const cells=[]
    for(let j=-edgeY;j<h+edgeY;++j)for(let i=-edgeX;i<w+edgeX;++i)if(land(i,j)) {
        if(land(i-1,j) || land(i+1,j) || land(i,j-1) || land(i,j+1))cells.push({i,j})
        else {
            // A round outline on a single reef looks too much like a sonar ping.
            oval(c,"rgba(102,195,182,.24)",(i+.5)*n,(j+.55)*n,16,11)
            Landscape.stone(c,(i+.5)*n,(j+.5)*n,12+3*r())
        }
    }
    shoreline(c,cells,land,n,r)
    // Shade the cliff face seaward. Reuse the shoreline path so the surf,
    // ridge and actual impassable cells agree even on the narrowest channel.
    c.lineWidth=20;c.strokeStyle="#45122b44";c.stroke()
    const grass=["#486f65","#386963","#736854","#719198"][season%4]
    const wash=c.createLinearGradient(0,0,w*n*.4,h*n)
    wash.addColorStop(0,tintMix(grass,"#193849",.26))
    wash.addColorStop(.55,grass)
    wash.addColorStop(1,tintMix(grass,"#193849",.39))
    c.lineWidth=10;c.strokeStyle="rgba(88,201,193,.13)";c.stroke()
    c.lineWidth=5;c.strokeStyle="rgba(123,181,160,.23)";c.stroke()
    c.fillStyle=wash;c.fill()
    c.save();c.clip()
    c.lineWidth=15;c.strokeStyle="#60332034";c.stroke()
    c.lineWidth=7;c.strokeStyle="#87b49872";c.stroke()
    c.restore()
    c.lineWidth=1.6;c.strokeStyle="rgba(232,208,156,.66)";c.stroke()
    // Small groups of trees leave isolated reefs and the beacon clear.
    c.save();c.globalAlpha=.6
    for(const a of cells) {
        if(r()>.31 || !land(a.i+1,a.j) || !land(a.i-1,a.j))continue
        const tx=(a.i+.35+r()*.3)*n,ty=(a.j+.65)*n
        const height=land(a.i,a.j-1) ? 25+13*r() : 13+8*r()
        Landscape.pine(c,tx,ty,height,Landscape.foliage[season])
        if(r()<.7)Landscape.pine(c,tx+10,ty+3,height*.73,Landscape.foliage[season])
    }
    c.restore()
    if(split) {
        const xx=(sideways?Math.floor(w/2):gap-tip-1)*n
        const yy=(sideways?gap-tip-1:Math.floor(h/2))*n
        // The beacon at the end of the cape is visible at overview scale.
        oval(c,"rgba(18,39,50,.44)",xx+24,yy+28,13,5)
        poly(c,"#f7edd1",[xx+10,yy+28,xx+15,yy-3,xx+24,yy-3,xx+30,yy+28])
        poly(c,"#ce5742",[xx+12,yy+17,xx+14,yy+8,xx+26,yy+8,xx+28,yy+17])
        poly(c,"#913a32",[xx+9,yy-4,xx+19,yy-13,xx+30,yy-4])
        c.fillStyle="#543a40"; c.fillRect(xx+11,yy-4,17,8)
        c.fillStyle="#fff6a1"; c.fillRect(xx+14,yy-3,10,5)
        Landscape.glow(c,xx+19,yy,17,11,"#ffdf84",.62)
    }
    c.restore()
}
function ship(c,x,y,u,kind,vertical,tint) {
    if(u<=0)return
    c.save()
    c.translate(x,y)
    if(vertical)c.rotate(Math.PI/2)
    c.scale(u/40,u/40)
    const navy="#102439", light="#fff0c8", blue=tintMix(tint,"#163049",.54)
    // Hull class never changes when a captain refits a module. Leave clear water
    // between the bows of the catamaran, including at the scale of a dock key.
    function hull(points,deck,paint) {
        c.save();c.translate(1,3)
        poly(c,"rgba(4,17,30,.60)",points)
        c.restore()
        poly(c,navy,points)
        poly(c,paint,deck)
    }
    function bridge(x,y,w) {
        poly(c,navy,[x-w,y-7,x+w-2,y-7,x+w+2,y,x+w-1,y+6,x-w,y+6])
        poly(c,"#5591a2",[x-w+2,y-3,x+w-2,y-3,x+w,y+1,x+w-2,y+3,x-w+2,y+3])
        stroke(c,"#b5fff8",1.6,[x-w+3,y,x+w-2,y])
        poly(c,light,[x-w+1,y-9,x+w-3,y-9,x+w,y-4,x-w+2,y-3])
    }
    function battery(x,y) {
        oval(c,navy,x,y+1,9,8)
        poly(c,"#b78150",[x-7,y-4,x,y-8,x+6,y-5,x+6,y+3,x-3,y+5,x-7,y+2])
        poly(c,"#fbd08a",[x-7,y-4,x,y-8,x+6,y-5,x+3,y,x-5,y])
        for(const dy of [-4,1]) {
            stroke(c,navy,3.8,[x+3,y+dy,x+17,y+dy])
            stroke(c,light,1.3,[x+3,y+dy-1,x+16,y+dy-1])
        }
    }
    if(kind===0) {
        // Armoured cruiser, stepped deck, paired heavy batteries and funnels.
        hull([-55,-12,-29,-16,28,-16,56,0,29,16,-30,16,-55,12],
             [-52,-10,-29,-14,27,-14,52,0,27,13,-30,13,-52,10],blue)
        poly(c,"#7896a1",[-50,-8,26,-11,48,0,24,9,-50,8])
        stroke(c,light,2,[-51,-10,-28,-14,27,-14,51,0])
        stroke(c,tint,3,[-48,10,-23,13,26,12,48,1])
        for(const t of [-22,-12]) {
            oval(c,navy,t,1,5,8);oval(c,"#f28649",t,-3,4,6);oval(c,navy,t,-5,3,3)
        }
        bridge(4,-1,10)
        battery(25,0)
        c.save();c.scale(-1,1);battery(36,0);c.restore()
    } else if(kind===1) {
        // Twin wave-piercing hulls with a high observation dome.
        for(const side of [-1,1]) {
            c.save();c.scale(1,side)
            hull([-34,6,21,6,37,11,22,17,-32,17],[-31,8,21,8,33,11,21,15,-30,15],light)
            stroke(c,blue,4,[-30,12,12,12])
            stroke(c,tint,2,[-27,11,15,11])
            c.restore()
        }
        poly(c,navy,[-22,-11,6,-11,14,0,6,11,-22,11])
        poly(c,"#3e6e82",[-19,-10,5,-10,10,0,5,9,-19,9])
        oval(c,navy,-5,0,12,12);oval(c,"#fcbf63",-5,-2,10,10)
        oval(c,"#166984",-5,-3,8,8);oval(c,"#5bf5f4",-7,-5,5,5)
        oval(c,"#edffff",-8,-7,2.4,2)
    } else if(kind===2) {
        // Long, swept dart with flared stabilisers and two exposed engines.
        hull([-34,-17,1,-11,38,0,1,11,-34,17,-24,0],
             [-30,-14,0,-9,34,0,0,9,-30,14,-20,0],blue)
        for(const side of [-1,1]) {
            stroke(c,tint,4,[-31,side*14,-2,side*9,27,side*1])
            stroke(c,"#ff844d",5,[-34,side*10,-22,side*8])
            stroke(c,light,1.6,[-33,side*11,-23,side*9])
        }
        poly(c,light,[-17,-7,9,-5,30,0,9,5,-17,7,-10,0])
        poly(c,navy,[-8,-5,5,-4,14,0,5,4,-8,5,-3,0])
        bridge(-7,0,8)
        stroke(c,"#9ddce0",2.5,[4,-2,11,0,4,2])
    } else {
        // Flat-sided tender with an exposed timber cargo well and orange floats.
        hull([-35,-14,20,-14,35,-8,35,8,20,15,-35,15],
             [-32,-12,19,-12,32,-6,32,6,19,12,-32,12],"#af774a")
        for(const t of [-26,-11]) {
            poly(c,navy,[t-5,-11,t+8,-11,t+8,11,t-5,11])
            poly(c,"#ff9249",[t-3,-10,t+6,-10,t+6,8,t-3,8])
            stroke(c,light,3,[t-3,-4,t+6,-4])
        }
        bridge(15,0,9)
        stroke(c,tint,3,[-32,13,20,13,32,7])
        stroke(c,light,1.6,[-32,-12,18,-12,31,-6])
    }
    c.restore()
}
// Wide key art. Keep the lower left quiet for the chooser title.
function banner(c,w,h,seed) {
    if(w<=0||h<=0)return
    c.save();c.beginPath();c.rect(0,0,w,h);c.clip()
    sea(c,w,h,seed,0)
    const sky=c.createLinearGradient(0,0,0,h*.48)
    sky.addColorStop(0,"#153052");sky.addColorStop(.44,"#967593");sky.addColorStop(.8,"#ffb378");sky.addColorStop(1,"#ffe09b")
    c.fillStyle=sky;c.fillRect(0,0,w,h*.36)
    const r=Landscape.randomFor((seed+51)>>>0)
    Landscape.glow(c,w*.73,h*.22,w*.18,h*.19,"#ffd590",.62)
    oval(c,"#ffe5ac",w*.73,h*.22,h*.095,h*.095)
    for(let i=0;i<5;++i) {
        const xx=w*(.12+i*.19),yy=h*(.12+r()*.08)
        stroke(c,"rgba(168,195,193,.23)",1.5,[xx-14,yy,xx,yy-2,xx+22,yy-1])
    }
    poly(c,"#314e5b",[0,h*.36,w*.07,h*.30,w*.13,h*.31,w*.20,h*.23,w*.27,h*.31,w*.32,h*.27,w*.40,h*.36])
    poly(c,"#456374",[w*.79,h*.36,w*.84,h*.27,w*.89,h*.30,w*.94,h*.19,w,h*.25,w,h*.37])
    stroke(c,"rgba(229,207,155,.53)",1,[0,h*.36,w,h*.36])
    for(let i=0;i<14;i++){
        const sx=w*.73+(r()-.5)*h*.19,sy=h*(.37+i*.011)
        stroke(c,"rgba(255,195,126,.44)",1+r()*2,[sx,sy,sx+h*r()*.12,sy])
    }
    // Low-poly rocky island on the far right.
    const ix=w*.93,iy=h*.47,s=h*.28
    poly(c,"#334554",[ix-s,iy,ix-s*.68,iy-s*.37,ix,iy-s*.75,ix+s*.69,iy-s*.18,ix+s,iy+s*.17,ix,iy+s*.34])
    poly(c,"#5f6b6b",[ix-s,iy,ix-s*.68,iy-s*.37,ix,iy-s*.75,ix-s*.2,iy-s*.08])
    poly(c,"#b49a65",[ix-s*.70,iy-s*.30,ix,iy-s*.79,ix+s*.60,iy-s*.21,ix+s*.28,iy,ix-s*.45,iy-s*.03])
    poly(c,"#66876c",[ix-s*.60,iy-s*.34,ix,iy-s*.78,ix+s*.53,iy-s*.23,ix+s*.19,iy-s*.12,ix-s*.35,iy-s*.13])
    // Formation moves diagonally toward the viewer, with long converging wakes.
    for(const p of [[.66,.47,.45,2],[.83,.60,.66,1],[.70,.77,1.10,0]]) {
        const xx=w*p[0],yy=h*p[1],u=h*p[2]*.27
        c.save();c.translate(xx,yy);c.rotate(-.16)
        stroke(c,"rgba(154,220,218,.36)",2,[0,-u*.17,-u*2.7,-u*.46,-u*4,-u*.50])
        stroke(c,"rgba(154,220,218,.27)",2,[0,u*.17,-u*2.7,u*.42,-u*4,u*.49])
        ship(c,0,0,u,p[3],false,"#42b9c3")
        c.restore()
    }
    // Distant gunfire, slender and warm against the cool sea.
    stroke(c,"rgba(255,195,116,.68)",1.6,[w*.75,h*.53,w*.81,h*.47])
    oval(c,"#ffe6ac",w*.81,h*.47,2.5,1.4)
    const shade=c.createLinearGradient(0,h*.4,w*.58,h*.4)
    shade.addColorStop(0,"rgba(9,24,43,.50)");shade.addColorStop(1,"rgba(12,28,47,0)")
    c.fillStyle=shade;c.fillRect(0,h*.36,w*.58,h*.64)
    c.restore()
}
