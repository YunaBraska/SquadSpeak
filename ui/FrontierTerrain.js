.pragma library
.import "FrontierArt.js" as Art
.import "ArcadeScenery.js" as Scenery

function rock(c,x,y,s) {
    c.save(); c.translate(x,y); c.scale(s,s)
    Art.oval(c,"#4f173e30",2,1,12,4)
    Art.poly(c,"#535e53",[-10,-1,-7,-9,1,-13,8,-9,11,0,3,3,-6,2])
    Art.poly(c,"#929c83",[-10,-1,-7,-9,1,-13,8,-9,1,-6,-2,1])
    Art.poly(c,"#d5cba0",[-7,-9,1,-13,8,-9,-1,-6])
    c.restore()
}
// Chipped strata, a lit ridge and a cool face give a pass a clear footprint.
function crag(c,x,y,w,h,snow) {
    c.save(); c.translate(x,y); c.scale(w/60,h/60)
    Art.oval(c,"#6321353c",7,1,35,10)
    Art.poly(c,"#263644",[-32,1,-17,-30,-12,-29,1,-60,11,-39,18,-36,31,2,16,6,9,3,-8,8])
    Art.poly(c,"#506179",[-30,0,-16,-28,-11,-27,1,-57,8,-17,0,-9,4,0,-9,6])
    Art.poly(c,"#81949a",[-30,0,-16,-28,-12,-26,1,-57,-1,-31,-14,-13,-13,-19])
    Art.poly(c,"#a4b7a9",[-29,-2,-17,-27,-14,-23,-10,-26,-5,-22,-12,-18,-15,-22])
    Art.poly(c,"#35475d",[1,-57,11,-36,17,-34,29,1,15,3,7,-4,-1,1,3,-13,-2,-16])
    Art.poly(c,"#637989",[9,-21,17,-34,22,-13,15,-18,11,-10])
    Art.poly(c,snow?"#effcff":"#dfdabb",[-10,-31,1,-57,11,-36,6,-38,3,-32,-1,-43,-5,-32,-5,-39])
    Art.poly(c,snow?"#a4d8ec":"#b9bca1",[1,-57,11,-36,6,-38,3,-32,-1,-43])
    c.restore()
}
function adit(c,r) {
    Art.oval(c,"#523a291a",1,9,33,14)
    crag(c,-11,7,48,38,false); crag(c,12,10,46,46,false)
    Art.poly(c,"#221b24",[-19,15,-15,-9,3,-13,15,-5,18,14])
    Art.poly(c,"#9f4b24",[-12,14,-10,-3,6,-4,9,13])
    Art.poly(c,"#432d28",[-9,12,-7,-2,3,-2,5,12])
    for(const x of [-15,12]) {
        Art.line(c,[x,16,x+(x<0?3:-3),-10],"#392636",7)
        Art.line(c,[x-1,15,x-1+(x<0?3:-3),-9],"#bc6b30",4)
        Art.line(c,[x-2,10,x-1+(x<0?2:-2),-8],"#f8bc65",1.3)
    }
    Art.line(c,[-20,-9,16,-12],"#402435",9)
    Art.line(c,[-19,-10,15,-13],"#c07a39",6)
    Art.line(c,[-19,-13,15,-16],"#ffce75",1.7)
    for(let i=0;i<4;i++) Art.line(c,[-10-i,10+i*4,5+i,10+i*4],"#734629",2.5)
    for(const x of [-7,2]) Art.line(c,[x,7,x*1.6,23],"#ccd0b5",1.6)
    for(const [x,y] of [[17,7],[24,10],[21,16],[-24,14]]) Art.stone(c,x,y,10+r()*4)
    Art.oval(c,"#ffe673",6,1,2.4,3.8)
    Scenery.glow(c,6,2,18,16,"#ffab21",.7)
    Art.poly(c,"#fffecc",[21,-8,22,-2,28,0,22,1,21,6,20,1,15,0,20,-2])
}
function copse(c,r,season,ridge) {
    const autumn=season===2,winter=season===3
    const light=autumn?["#5a2833","#a43925","#dd582b","#ff9443","#ffe582"]:
                winter?Scenery.foliage[3]:["#204735","#316036","#6fa833","#a2c83f","#e5ed67"]
    const dark=winter?["#142d4a","#164453","#2f6c76","#65a9a9","#bddfcc"]:Scenery.foliage[1]
    // A single cast shadow for a stand, with the same base as its trunks.
    Art.poly(c,"#6022373b",[-30,8,-17,-8,12,-14,36,0,51,17,38,15,53,28,21,24,18,33,-7,26,-18,27])
    Art.oval(c,"#65213934",0,10,41,20)
    for(const [x,y,h] of [[-21,-4,42],[8,-4,50],[23,5,41],[-6,8,50],[-22,18,30],[12,21,35]]) {
        const pine=ridge || r()>.52
        const shade=pine && r()>.21?dark:light
        if(pine) Scenery.pine(c,x,y,h*(.78+r()*.4),shade)
        else Scenery.broadleaf(c,x,y,h*(.8+r()*.3),shade)
    }
    Scenery.stone(c,25,18,4)
    for(let i=0;i<4;i++)Art.oval(c,"#ffc853",r()*37-17,r()*9+12,1.3,1)
}
function isWater(k) {
    return k==="W" || k==="B"
}
// Marching squares over the four revealed cell centres around each grid vertex.
// A bend spans two cells, so the river and the lakes have continuous banks.
function water(c,tiles,cols,vertex,seed,waterCells) {
    const x=vertex%(cols+1),y=Math.floor(vertex/(cols+1))
    const row=(y-1)*cols
    const cells=[row+x-1,row+x,row+x+cols,row+x+cols-1]
    const wet=cells.map((i,n)=>{
        const col=x-Number(n===0 || n===3)
        if(col<0 || col>=cols || i<0 || i>=tiles.length)return false
        if(!isWater(tiles[i]))return false
        waterCells.add(i)
        return true
    })
    // Extend the current through the north and south borders of the map.
    if(!y) {wet[0]=wet[3]; wet[1]=wet[2]}
    if(y*cols===tiles.length) {wet[3]=wet[0]; wet[2]=wet[1]}
    const count=wet.filter(Boolean).length
    if(!count)return
    const r=Scenery.randomFor(seed+vertex*1949)
    c.save()
    c.translate(x*72,y*57);c.scale(1,57/72)
    const diagonal=count===2 && wet[0]===wet[2]
    const corner=count===3 ? wet.indexOf(false) : wet.findIndex((v,i)=>v && !wet[(i+3)%4])
    if(count!==4)c.rotate(corner*Math.PI/2)
    const bend=(r()-.5)*16
    function edge() {
        if(count===2 && !diagonal) {
            c.moveTo(-36,0); c.bezierCurveTo(-17,bend,17,bend,36,0)
        } else {
            c.moveTo(0,-36);c.bezierCurveTo(0,-12+bend,-12-bend,0,-36,0)
        }
    }
    for(let n=0;n<=(diagonal?1:0);n++) {
        if(n)c.rotate(Math.PI)
        c.beginPath()
        if(count===4)c.rect(-36,-36,72,72)
        else {
            edge()
            if(count===2 && !diagonal) {c.lineTo(36,-36);c.lineTo(-36,-36)}
            else if(count===3) {c.lineTo(-36,36);c.lineTo(36,36);c.lineTo(36,-36)}
            else c.lineTo(-36,-36)
            c.closePath()
        }
        c.save();c.clip()
        c.fillStyle="#186e83";c.fillRect(-37,-37,74,74)
        if(count!==4) {
            c.beginPath();edge()
            for(const [color,width] of [["#217e8b",33],["#359996",22],["#81cdb4",13],["#d7c080",9],["#837449",4]]) {
                c.strokeStyle=color;c.lineWidth=width;c.stroke()
            }
        }
        c.restore()
        if(count!==4 && r()<.67) {
            const straight=count===2 && !diagonal
            const a=straight ? 0 : -9-bend*.38, b=straight ? bend*.75 : -9+bend*.38
            if(r()<.52) {
                rock(c,a,b,.42+r()*.33)
                rock(c,a+8,b+2,.28)
            } else {
                for(let j=0;j<5;j++) {
                    const x=a+3*j-6,y=b+r()*4,dy=7+r()*8
                    Art.line(c,[x,y,x-1,y-dy*.48,x-3+r()*6,y-dy],"#405e30",2.4)
                    Art.oval(c,"#e1b550",x,y-dy,1.35,2.4)
                }
            }
        }
    }
    c.restore()
}
function ripples(c,r,deck) {
    Scenery.ripples(c,r)
    if(deck) {
        // The map uses rectangular cells. Run the planks across the path
        // and extend the outer boards into the curved banks.
        if(deck.vertical) { c.scale(1,57/72); c.rotate(Math.PI/2) }
        const start=deck.first?-43:-36.6, end=deck.last?43:36.6
        c.fillStyle="#684831";c.fillRect(start,-16,end-start,35)
        c.fillStyle="#493723";c.fillRect(start,13,end-start,6)
        c.fillStyle="#bc854d";c.fillRect(start,-14,end-start,28)
        for(let j=0;j<8;j++) {
            const x=-36+j*9
            c.fillStyle=j%3===0?"#ba824b":j%3===1?"#d39b59":"#c88e50"
            c.fillRect(x+.6,-14,8,28)
            c.fillStyle="#e0b374";c.fillRect(x+.7,-13,1.2,25)
            Art.line(c,[x+4,-8,x+5,-1,x+4,5],"#98643c",.7)
            for(const y of [-12,11])Art.oval(c,"#67452e",x+4,y,1.15,1.15)
        }
        Art.line(c,[start,-16,end,-16],"#70492d",2.5)
        Art.line(c,[start,16,end,16],"#573a27",3)
        for(const x of [-32,32])for(const y of [-16,16]) {
            Art.oval(c,"#563927",x,y,3.2,2.4)
            Art.oval(c,"#d4a36a",x-.5,y-1,2.1,1.6)
        }
    }
}
// All artwork uses a 72 x 57 ground plane. The backing store stays bounded as the camera zooms.
function meadow(c,w,h,seed,season,layout,patch) {
    const r=Scenery.randomFor(seed+483)
    const g=c.createLinearGradient(0,0,w,h)
    const hues=season===3 ? ["#3e6775","#9fced1","#74a1ac"] :
               season===2 ? ["#675134","#c99444","#aa7b37"] :
               layout===1 ? ["#285848","#8fbb5a","#619052"] :
               layout===2 ? ["#18705a","#9cce6a","#57a35c"] : ["#285837","#bbd65c","#73a13e"]
    g.addColorStop(0,hues[0]);g.addColorStop(.24,hues[1]);g.addColorStop(.5,hues[2])
    g.addColorStop(.78,hues[1]);g.addColorStop(1,hues[0])
    c.fillStyle=g; c.fillRect(0,0,w,h)
    Scenery.facets(c,w,h,seed,false)
    Scenery.dapple(c,w,h,seed,season===3)
    for(let i=0;i<w*h/24000;i++) {
        const x=r()*w,y=r()*h,d=75+r()*98
        const tint=r()<.5?(season===3?"#faffff":"#fff985"):"#103c38"
        // Consume the same random choices as the full meadow, even outside the clip.
        if(patch && (Math.abs(x-patch.cx)>108+d*1.4 || Math.abs(y-patch.cy)>85.5+d))continue
        Scenery.glow(c,x,y,d*1.4,d,tint,.19)
    }
    // The full build grid is shown only during placement.
    c.beginPath()
    for(let x=72;x<w;x+=72) { c.moveTo(x,0);c.lineTo(x,h) }
    for(let y=57;y<h;y+=57) { c.moveTo(0,y);c.lineTo(w,y) }
    c.strokeStyle="#0ef6efab";c.lineWidth=1.1;c.stroke()
}
function grass(c,r,snow) {
    if(snow) {
        if(r()<.27) {
            const x=r()*40-18,y=r()*30-14
            Art.poly(c,"#6892b0bb",[x-16,y,x-5,y-7,x+5,y-5,x+15,y+1,x,y+4])
            Art.poly(c,"#9ae4f8fc",[x-16,y,x-5,y-8,x+6,y-6,x+15,y,x,y+2])
        }
        for(let i=0;i<14;i++){
            c.fillStyle=i%3?"#a0f4ffff":"#53618396"
            c.fillRect(r()*71-36,r()*56-28,r()*2.9+1,r()*1.8+.65)
        }
        return
    }
    for(let i=0;i<24;i++) {
        c.fillStyle=i%3?"#54f5ec95":"#411b5022"
        c.fillRect(r()*71-36,r()*56-28,r()*2.9+.7,r()*1.35+.55)
    }
    for(let j=0;j<8;j++) {
        const x=r()*66-33,y=r()*52-24
        if(r()<.78) {
            Art.line(c,[x-3,y-4,x,y,x+3,y-5],"#8843692e",1.5)
            Art.line(c,[x+1,y,x+4,y-4],"#7cdbe467",1.1)
        } else {
            Art.oval(c,"#885c762a",x+1,y+1,2.4,1.6)
            Art.oval(c,r()>.5?"#fff1ad":"#ffd04e",x,y,1.9,1.4)
            Art.oval(c,"#ffefbb",x+4,y-3,1.4,1.1)
        }
    }
    if (r()<.21) rock(c,18,-7,.42)
    if (r()<.25) {
        const x=r()*48-24, y=r()*34-17
        for (let n=0;n<3;++n) {
            const a=x+n*5,b=y+r()*4,s=2+r()*2
            Art.oval(c,"#62345924",a+1,b+1,s*1.35,s*.65)
            Art.oval(c,"#597b26",a,b-1,s,s*.8)
            Art.oval(c,"#bfd760",a-1,b-2,s*.75,s*.44)
        }
    }
}
// All layers can receive coalesced snapshots. Compare each canvas with its own
// last paint and skip unchanged runs before crossing into per-cell drawing.
function changes(cells,previous) {
    if(previous.length!==cells.length)previous=""
    const changed=[]
    for(let i=0;i<cells.length;i+=64) {
        if(previous && cells.slice(i,i+64)===previous.slice(i,i+64))continue
        const end=Math.min(i+64,cells.length)
        for(let j=i;j<end;++j) if(cells[j]!==previous[j]) changed.push(j)
    }
    return changed
}
function reveal(c,tiles,old,cols,seed,homes,statue,season,layout,patch) {
    const vertices=new Set(), wet=new Set()
    const depleted=[]
    const cells=patch ? [] : changes(tiles,old)
    if(patch) {
        const {x,y,rx,ry}=patch
        for(let row=Math.max(0,y-ry);row<=y+ry && row*cols<tiles.length;row++)
            for(let col=Math.max(0,x-rx);col<=x+rx && col<cols;col++)
                cells.push(row*cols+col)
    }
    for(const i of cells) {
        const k=tiles[i]
        if(k==="?")continue
        if(k==="G" && (old[i]==="M" || old[i]==="F")) {
            depleted.push(i)
            continue
        }
        const v=i+Math.floor(i/cols)
        // New land can cover a neighbouring bank with a tree or a rock.
        if(old || isWater(k)) {
            for(const corner of [v,v+1,v+cols+1,v+cols+2]) vertices.add(corner)
        }
        if(isWater(k))continue
        const r=Scenery.randomFor(i*4331+seed)
        c.save();c.translate((i%cols+.5)*72,(Math.floor(i/cols)+.5)*57)
        // The statue stands on a clean, undecorated patch of grass.
        const clearing=statue>=0 && Math.hypot(i%cols-statue%cols,Math.floor(i/cols)-Math.floor(statue/cols))<=3.5
        if(!clearing) grass(c,r,season===3)
        if(k==="R") {
            crag(c,-12,6,54,43+r()*15,true)
            crag(c,9,14,61,55+r()*18,true)
            Scenery.pine(c,-23,18,29,Scenery.foliage[3])
        } else if(!clearing && k==="F") copse(c,r,season,layout===1)
        else if(!clearing && k==="M") adit(c,r)
        else if(!clearing && homes.some(home=>{
            const dx=i%cols-home%cols,dy=Math.floor(i/cols)-Math.floor(home/cols)
            const d=dx*dx+dy*dy
            return d>25 && d<=36
        })) {
            if(r()<.7) {
                Scenery.pine(c,-17,3,41+r()*18,Scenery.foliage[season])
                Scenery.broadleaf(c,4,10,34+r()*12,Scenery.foliage[season])
            } else rock(c,16,2,.75)
        }
        c.restore()
    }
    for(const v of vertices)water(c,tiles,cols,v,seed,wet)
    for(const i of wet) {
        c.save();c.translate((i%cols+.5)*72,(Math.floor(i/cols)+.5)*57)
        let deck=null
        if(tiles[i]==="B") {
            // At the fog boundary the landing can be visible one move before
            // the next plank. Use a single known bank, never guess across water.
            const north=tiles[i-cols], south=tiles[i+cols]
            const west=i%cols ? tiles[i-1] : undefined, east=(i+1)%cols ? tiles[i+1] : undefined
            const vertical=north==="B" || south==="B"
            const horizontal=west==="B" || east==="B"
            const bankY=north==="G" || south==="G", bankX=west==="G" || east==="G"
            if(vertical || horizontal) {
                const before=vertical?north:west, after=vertical?south:east
                deck={vertical,first:before!=="B",last:after!=="B"}
            } else if(bankX!==bankY) {
                deck={vertical:bankY,first:(bankY?north:west)==="G",last:(bankY?south:east)==="G"}
            }
        }
        ripples(c,Scenery.randomFor(i*4331+seed),deck)
        c.restore()
    }
    // A felled tree can overlap the next tile. Restore the 3x3 footprint and
    // include neighbours whose crowns, rocks or banks project into that clip.
    for(const i of depleted) {
        const x=i%cols,y=Math.floor(i/cols)
        c.save()
        c.beginPath()
        c.rect((x-1)*72,(y-1)*57,216,171)
        c.clip()
        meadow(c,cols*72,tiles.length/cols*57,seed,season,layout,{cx:(x+.5)*72,cy:(y+.5)*57})
        reveal(c,tiles,"",cols,seed,homes,statue,season,layout,{x,y,rx:3,ry:3})
        c.restore()
    }
}

function curve(x,y,bend) {
    const k=bend/Math.hypot(x,y)
    return {x,y,mx:x*.45-y*k,my:y*.45+x*k}
}
// Pick the nearest revealed supply in the village. The same curve drives the road and the workers.
function supply(at,hub,cols,side,mining) {
    if(!(at>=0) || !cols)return null
    return curve(at%cols-hub%cols,Math.floor(at/cols)-Math.floor(hub/cols)+(mining?.18:-.44),
                 side*(mining?-1.48:.68))
}
// Local roads start at the castle. A building adds one spur for as long as it stands.
function roads(c,home,sites,cols,seat,mine,wood,depot,season) {
    c.reset()
    c.translate(330,264)
    c.scale(55,44)
    c.lineCap="round"
    // Furrows, grain, and split-rail fences frame the keep. Crops lie on
    // the ground so a real construction always reads over them.
    const frost=season===3
    for(const side of [-1,1]) {
        c.save();c.translate(side*1.04,.84);c.rotate(-side*.12)
        Art.poly(c,"#785c43",[-.55,-.33,.55,-.33,.55,.3,-.55,.3])
        for(let i=0;i<7;i++) {
            const x=-.49+i*.154
            c.fillStyle=frost?"#c3dadd":i%2?"#cf983f":"#ecb448"
            c.fillRect(x,-.34,.13,.61)
            for(let j=0;j<5;j++) {
                const y=j*.12-.3
                Art.line(c,[x+.02,y,x+.075,y+.034,x+.13,y-.038],frost?"#ecfaff":"#ffe58d",.034)
            }
        }
        for(const y of [.22,.1])Art.line(c,[-.6,y,.6,y],"#764b2e",.046)
        for(let i=-2;i<=2;i++) {
            Art.line(c,[i*.28,.34,i*.28,.035],"#513a2f",.069)
            Art.line(c,[i*.28-.012,.27,i*.28-.012,.038],"#e6b974",.032)
            if(frost)Art.oval(c,"#f1ffff",i*.28,.03,.046,.026)
        }
        c.restore()
    }
    function trail({x,y,mx,my},thick) {
        const d=Math.hypot(x,y)
        for(const [color,width] of [["#56564720",1.24],["#d7c79b56",1],["#c9eac078",.78]]) {
            c.beginPath()
            c.moveTo(0,.15)
            c.quadraticCurveTo(mx,my,x,y)
            c.strokeStyle=color; c.lineWidth=width*thick
            c.stroke()
        }
        // Wheel ruts sit inside the lighter worn road.
        for(const lane of [-1,1]) {
            const nx=lane*y*.17*thick/d,ny=-lane*x*.17*thick/d
            c.beginPath();c.moveTo(nx,.15+ny);c.quadraticCurveTo(mx+nx,my+ny,x+nx,y+ny)
            c.strokeStyle="#72986732";c.lineWidth=.025;c.stroke()
        }
        const r=Scenery.randomFor(home+Math.floor(x*1024+y*301))
        for(let i=0;i<d*7;i++) {
            const t=r(),u=1-t
            c.fillStyle=i%2?"#8bffe3a3":"#7d976f46"
            c.fillRect(2*u*t*mx+t*t*x+(r()-.5)*thick,.15*u*u+2*u*t*my+t*t*y+(r()-.5)*thick,.05,.028)
        }
    }
    if(mine) trail(mine,.29)
    if(wood) {
        c.save()
        c.translate(depot%cols-home%cols,Math.floor(depot/cols)-Math.floor(home/cols))
        trail(wood,.29)
        c.restore()
    }
    for(const [cell,owner,kind] of sites) {
        if(owner!==seat || !kind || kind>=9) continue
        const dx=cell%cols-home%cols, dy=Math.floor(cell/cols)-Math.floor(home/cols)
        if(dx*dx+dy*dy<=25) trail(curve(dx,dy+.22,.19),.24)
    }
}
