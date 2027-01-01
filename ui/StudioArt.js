.pragma library
.import "ArcadeScenery.js" as Landscape
.import "ArcadeFunkenArt.js" as Funken

const paints=["#b47aeb","#ef806d","#49b69a","#ffbd50","#db658c","#498fcd","#559260","#f7dfb3","#613f4a","#b46e49","#293951","#f8fbff","#8d37ce","#2965a8","#25d1f4","#95f1d0","#c1e15f","#fff291","#e6791f","#f64a77","#923448","#62333c","#575674","#181c28","#aea6d4","#8fb7a8","#005c60","#feaaac"]
const skins=["#ffe2bd","#f7bd83","#cc8760","#a15e47","#75473c","#54343a","#ebac95","#ffe7d6","#fff","#7f8293","#ec69aa","#a6e2fc","#b89eff","#984ad3","#6052a1","#59c89d","#89a248","#ec9b4b","#ffd549","#466a96"]
const coats=[0,1,2,3,4,5,6,7,8,9,10,11]
const themes=["🌿","☕","🌊","🎬","🎃","🎄","🌸","🪐","⛲","🛖","🍺","💻","⛩","🍳","🛁","🛏️","🪷","🎋","🍵","🎛","🧑‍💻","🏕","🥞","🎆","🧣"]
const floors=["🪵","▦","🌱","◆","▥","🪨","畳"]
const walls=["▤","🧱","▥","🪵","✧","🌿","障"]
const finishes=[[0,0],[0,1],[4,2],[3,4],[3,1],[0,3],[2,5],[1,4],[2,5],[4,3],[0,1],[1,0],[6,6],[1,1],[1,2],[0,0],[2,5],
                [2,5],[6,6],[1,4],[0,2],[5,3],[0,1],[3,4],[0,3]]
function inside(room,x,y) {
    if (x<0 || y<0 || x>=room.w || y>=room.h) return false
    if (room.tiles) return room.tiles[y*room.w+x]!=="."

    const shape=room.style?.[2]||0, wing=Math.floor(room.w/3)
    return !shape || y<Math.floor(room.h*2/3) || (x<room.w-wing && (shape===1 || x>=wing))
}
function exposedEdge(room,x,y,side) {
    const neighbor=[[0,-1],[1,0],[0,1],[-1,0]][side]
    return !!neighbor && inside(room,x,y) && !inside(room,x+neighbor[0],y+neighbor[1])
}
function edgeRect(x,y,side,interior=false) {
    if(interior) {
        const left=60*x, top=72+48*y
        return side%2 ? [left+(side===1?60:0)-6,top,12,48] :
                        [left,top+(side===2?48:0)-6,60,12]
    }
    return [60*x+(side===1?48:0),side===0 && y===0?0:72+48*y+(side===2?36:0),
        side%2?12:60,side===0 && y===0?72:side%2?48:12]
}
function wallOverrides(room) {
    const records=[], walls=room.walls||""
    for(let i=0;i<walls.length;i+=4) {
        const code=parseInt(walls[i+3],36)
        records.push({x:parseInt(walls[i],36),y:parseInt(walls[i+1],36),side:Number(walls[i+2]),
                      material:code&7,finish:code>>3})
    }
    return records
}
function partition(room,x,y,side) {
    const key=(x-(side===3?1:0)).toString(36)+(y-(side===0?1:0)).toString(36)+(side%2?1:2)
    const edges=room.partitions||""
    for(let i=0;i<edges.length;i+=4)if(edges.slice(i,i+3)===key)return parseInt(edges[i+3],36)
    return -1
}
// Both floor tiles share the same threshold. A tap always aims across it.
function crossingAt(room,me,x,y,px,py) {
    const distances=[py,60-px,48-py,px]
    let side=-1
    for(let i=0;i<4;i++) {
        if(distances[i]>8 || (side>=0 && distances[i]>=distances[side]))continue
        if(partition(room,x,y,i)===7)side=i
    }
    if(side<0)return null
    const dx=[0,1,0,-1][side],dy=[-1,0,1,0][side]
    if((me.x-x)*dx+(me.y-y)*dy>0)return {x,y,throughSide:side}
    return {x:x+dx,y:y+dy,throughSide:(side+2)%4}
}
function dividers(c,room) {
    const edges=room.partitions
    for(let i=0;i<edges.length;i+=4) {
        const x=parseInt(edges[i],36),y=parseInt(edges[i+1],36)
        const vertical=edges[i+2]==="1",code=parseInt(edges[i+3],36)
        const span=vertical?48:60,door=code===7
        const base=door?"#aa7346":wallTrim(room,code&7)
        c.save()
        c.translate(60*(x+(vertical?1:0)),72+48*(y+(vertical?0:1)))
        if(vertical)c.rotate(Math.PI/2)
        box(c,0,-1,span,10,3,"#52221c24")
        if(door) {
            box(c,0,-4,span,8,2,"#f0ca82")
            box(c,8,-2,span-16,4,2,"#966344")
            // Two open leaves, seen from above. Leave the walking lane clear.
            for(const sign of [-1,1]) {
                c.save()
                c.translate(sign<0?span-7:7,-3)
                c.rotate(sign*1.17)
                const leaf=span/2-8
                box(c,0,-3,leaf,7,2,"#593a2a")
                box(c,0,-2,leaf-1,4,1,"#d69d5c")
                oval(c,leaf-4,2,2,2,"#ffdf75")
                c.restore()
            }
        }
        for(const [a,w] of (door?[[0,9],[span-9,9]]:[[0,span]])) {
            box(c,a,-6,w,12,2,tint(base,-.42))
            box(c,a,-9,w,12,2,base)
            box(c,a,-9,w,3,1,tint(base,.46))
            if(!door) {
                for(let j=8;j<w;j+=14)box(c,j,-6,1,7,0,tint(base,-.23))
                finish(c,code>>3,a,-8,w,9,true)
            }
            for(const end of [a,a+w-5])box(c,end,-10,5,14,1,tint(base,.18))
        }
        c.restore()
    }
}
function wallOverride(room,x,y,side) {
    const key=x.toString(36)+y.toString(36)+side, walls=room.walls||""
    for(let i=0;i<walls.length;i+=4)if(walls.slice(i,i+3)===key)return parseInt(walls[i+3],36)
    return -1
}
// The same grid and the same camera scale apply on both sides of each doorway.
function edge(room,side,offset) {
    if(side%2)return {x:side===1?room.w-1:0,y:offset??Math.floor(room.h/2)}
    return {x:offset??Math.floor(room.w/2),y:side===2?room.h-1:0}
}
// Place a rectangle beyond the requested side of its parent. Try the doorway
// alignment first, then slide along the wall. Only move outward when that wall
// has no room left. All collision tests use the final projected bounds.
function placeRoom(parent, side, door, room, occupied, gap, returnDoor) {
    const w=room.w*60, h=room.h*48+90, lateral=side%2===1
    const here=edge(parent.room,side,door), dest=edge(room,(side+2)%4,returnDoor)
    const ideal=lateral ? parent.y+(here.y-dest.y)*48 : parent.x+(here.x-dest.x)*60
    const lo=lateral?parent.y:parent.x, span=lateral?parent.h:parent.w, size=lateral?h:w
    const normals=[0], tangents=[ideal]
    for(const box of occupied) {
        const far=side===1 ? box.x+box.w-parent.x-parent.w :
                  side===3 ? parent.x-box.x :
                  side===2 ? box.y+box.h-parent.y-parent.h : parent.y-box.y
        if(far>0)normals.push(far+gap)
        const start=lateral?box.y:box.x, length=lateral?box.h:box.w
        tangents.push(start-size-gap,start+length+gap)
    }
    // A doorway needs a visible shared stretch of wall.
    const overlap=lateral?48:60
    tangents.push(lo-size+overlap,lo+span-overlap)
    normals.sort((a,b)=>a-b)
    tangents.sort((a,b)=>Math.abs(a-ideal)-Math.abs(b-ideal)||a-b)
    const clear=(x,y)=>occupied.every(q=>
        x+w+gap<=q.x || q.x+q.w+gap<=x || y+h+gap<=q.y || q.y+q.h+gap<=y)
    for(const distance of normals)for(const t of tangents) {
        if(t+size<lo+overlap || t>lo+span-overlap)continue
        const x=side===1?parent.x+parent.w+gap+distance:side===3?parent.x-w-gap-distance:t
        const y=side===2?parent.y+parent.h+gap+distance:
                side===0?parent.y-h-gap-distance:t
        if(clear(x,y))return {x,y,w,h,room}
    }
    // A finite set of rectangles always leaves space beyond its outer edge.
    const far=occupied.reduce((v,q)=>Math.max(v,side===1?q.x+q.w:side===3?-q.x:
        side===2?q.y+q.h:-q.y),0)
    return {x:side===1?far+gap:side===3?-far-w-gap:ideal,
            y:side===2?far+gap:side===0?-far-h-gap:ideal,w,h,room}
}

// Channel order is independent of door order. Lay out each detached tree
// once, keeping the indices from the authenticated channel directory.
function floorPlan(rooms) {
    const boxes=[], occupied=[]
    function place(i) {
        const room=rooms[i]
        if(boxes[i])return boxes[i]
        const parent=room.parent>=0?place(room.parent):null
        const rect=parent ? placeRoom(parent,room.side||0,room.door,room,occupied,16,room.back) :
            {x:occupied.reduce((end,b)=>Math.max(end,b.x+b.w+110),0),y:0,w:room.w*60,h:room.h*48+90,room}
        occupied.push(rect)
        boxes[i]=rect
        return rect
    }
    for(let i=0;i<rooms.length;++i)if(rooms[i].w)place(i)
    return boxes.map((q,index)=>({index,x:q.x,y:q.y,w:q.w,h:q.h})).filter(Boolean)
}
// A draft changes one door. Extra doors never change the spatial tree.
function shifted(rooms,at,draft) {
    const plan=rooms.slice(), room=rooms[at]
    if(!draft.id.startsWith("tree:")) {
        const list=(room.doors||[]).map(d=>d.slice()), index=list.findIndex(d=>d[0]===draft.id)
        if(index<0)return plan
        const d=list[index], target=rooms.findIndex(r=>r.id===d[1])
        d[2]=draft.side;d[3]=draft.door
        if((d.length===5 || d.length===6) && target>=0) {
            const other=(rooms[target].doors||[]).map(v=>v.slice()), back=other.find(v=>v[0]===d[0])
            d[4]=draft.back;d[5]=draft.entry
            if(back){back[2]=(draft.side+2)%4;back[3]=draft.back;back[4]=draft.door;back[5]=draft.entry}
            plan[target]=Object.assign({},rooms[target],{doors:other})
        }
        plan[at]=Object.assign({},room,{doors:list})
    } else {
        const reverse=room.parent===draft.to, child=reverse?at:draft.to
        plan[child]=Object.assign({},rooms[child],reverse?
            {side:(draft.side+2)%4,door:draft.back,back:draft.door}:
            {side:draft.side,door:draft.door,back:draft.back})
        const style=(rooms[child].style||[0,0,0,0]).slice()
        style[3]=draft.entry
        plan[child].style=style
    }
    return plan
}
// Use the same perimeter and occupancy rules when adding or moving a door.
function canOpen(room,side,x,y,taken) {
    const offset=side%2?y:x
    if(offset<1 || offset>=(side%2?room.h:room.w)-1)return false
    const location=edge(room,side,offset)
    return location.x===x && location.y===y && inside(room,x,y) &&
        (side!==0 || !room.items.some(v=>v[5]===1 && v[0]===x)) &&
        !taken.some(d=>d.x===x && d.y===y)
}
// Openings exclude only the selected door, so parallel doors remain obstacles.
function openings(rooms,at,exclude) {
    const room=rooms[at], taken=connected(rooms,at,"").filter(d=>d.id!==exclude)
    return [0,1,2,3].map(side=>{
        const span=side%2?room.h:room.w, mid=Math.floor(span/2), free=[]
        for(let i=1;i<span-1;++i) {
            const cell=edge(room,side,i)
            if(canOpen(room,side,cell.x,cell.y,taken))free.push(i)
        }
        return free.sort((a,b)=>Math.abs(a-mid)-Math.abs(b-mid)||a-b)
    })
}
// Include the entire wall in each cutaway, even next to the active room.
function connected(rooms,at,lobby) {
    const links=[], room=rooms[at]
    if(!room?.w)return links
    const occupied=[{x:0,y:0,w:room.w*60,h:room.h*48+90}]
    for(let i=0;i<rooms.length;++i) {
        const next=rooms[i], back=room.parent===i
        if(!next.w) {
            // Gate coordinates belong solely to the room we're standing in.
            if(lobby && next.gate && next.gate[2]?.startsWith("tree:")) {
                const [side,offset]=next.gate
                links.push(Object.assign(edge(room,side,offset),{id:next.gate[2],to:i,side,name:next.name,locked:true}))
            }
            continue
        }
        if(!back && next.parent!==at)continue
        const link=back?room:next, side=((link.side||0)+(back?2:0))%4
        const here=edge(room,side,back?link.back:link.door)
        const dest=edge(next,(side+2)%4,back?link.door:link.back)
        const placed=placeRoom({x:0,y:0,w:room.w*60,h:room.h*48+90,room},
            side,back?(side%2?here.y:here.x):link.door,next,occupied,0,back?link.door:link.back)
        const rx=placed.x, ry=placed.y, w=placed.w, h=placed.h
        occupied.push({x:rx,y:ry,w,h})
        const lateral=side%2===1
        const upper=side===0?next:room, wing=upper.style?.[2]?Math.floor(upper.w/3)*60:0
        const touching=lateral ? (side===1 ? rx===room.w*60 : rx===-w) :
                                 (side===0 ? ry===-h : ry===room.h*48+90)
        const reach=(r,e)=>r.style?.[2] && (e===1 || r.style[2]===2)?Math.floor(r.h*2/3):r.h
        const start=lateral ? 72+Math.max(0,ry) :
            Math.max(0,(side===0?rx:0)+(upper.style?.[2]===2?wing:0),rx)
        const end=!touching ? start : lateral ? 72+Math.min(reach(room,side)*48,ry+reach(next,4-side)*48) :
            Math.min(room.w*60-(side===2?wing:0),rx+w-(side===0?wing:0))
        links.push({id:"tree:"+(back?room.id:next.id),to:i,name:next.name||lobby,entry:link.style?.[3]||0,side,
            x:here.x,y:here.y,rx,ry,w,h,dest,
            glazed:room.style?.[1]===2 || next.style?.[1]===2,start,end})
    }
    for(const d of room.doors||[]) {
        const side=d[2], here=edge(room,side,d[3]), to=rooms.findIndex(r=>r.id===d[1])
        if(d.length===8)links.push(Object.assign(here,{id:d[0],to:d[1],side,name:d[7],portal:true}))
        else if(to>=0) {
            const next=rooms[to], locked=!next.w
            links.push(Object.assign(here,{id:d[0],to,side,name:next.name||lobby,locked,entry:d[5]||0,
                dest:locked?null:edge(next,(side+2)%4,d[4]),rx:0,ry:0,w:0,h:0}))
        }
    }
    return links
}
// Group contiguous visible panes. Interior glass has no sky, rain or sunbeam.
function facade(room,items,north) {
    const panes=[],beams=[],cuts=[],exterior=[]
    const wall=room.style?.[1]===2, byColumn=new Map()
    for(const v of items)if(v[5]===1 && glass(v[2]))byColumn.set(v[0],v)
    function extend(list,x,kind,paint) {
        const last=list[list.length-1]
        if(last && last.x+last.count===x && last.kind===kind && last.paint===paint)++last.count
        else list.push({x,count:1,kind,paint})
    }
    for(let x=0;x<room.w;++x) {
        const n=north.find(d=>x===d.x)
        const v=byColumn.get(x)
        if(!n && (wall || v)) {
            beams.push(x)
            if(wall)extend(exterior,x,0,0)
            if(v)extend(panes,x,v[2],v[3])
        }
    }
    return {panes,beams,cuts,exterior}
}
// Every threshold has the same opening on the wall's tangent axis.
function opening(door) {
    const center=door.side%2?96+door.y*48:(door.x+.5)*60
    return [center-26,center+26]
}
function wallSpans(start,end,door) {
    const [a,b]=opening(door), spans=[]
    if(start<Math.min(end,a))spans.push([start,Math.min(end,a)])
    if(Math.max(start,b)<end)spans.push([Math.max(start,b),end])
    return spans
}
// Clip only wall artwork, leaving the floor and the adjacent room visible.
function clipNorth(c,w,h,doors) {
    c.beginPath();c.rect(-60,-60,w+120,h+240)
    for(const door of doors||[])if(door.side===0) {
        const [a,b]=opening(door), top=-1, bottom=73
        c.moveTo(a,top);c.lineTo(a,bottom);c.lineTo(b,bottom);c.lineTo(b,top);c.closePath()
    }
    c.clip()
}
const jambWidth=72
const northWall=72, southWall=18
const passageDepth=northWall+southWall
const seamOffset=(northWall-southWall)/2
function bounds(room,doors) {
    const w=room.w*60,h=room.h*48+passageDepth
    let x=0,y=0,right=w,bottom=h
    for(const d of doors) {
        if(!d.portal && !d.locked && d.w) {
            x=Math.min(x,d.rx);y=Math.min(y,d.ry)
            right=Math.max(right,d.rx+d.w);bottom=Math.max(bottom,d.ry+d.h)
        } else {
            // Reserve the visible jamb only. Do not infer the size of a locked room.
            if(d.side===1)right=Math.max(right,w+jambWidth/2)
            else if(d.side===3)x=Math.min(x,-jambWidth/2)
            else if(d.side===2)bottom=Math.max(bottom,h+northWall)
            else y=Math.min(y,-southWall-38)
        }
    }
    return {x,y,w:right-x,h:bottom-y}
}
function localSky(stamp,host,south) {
    const sky=Landscape.climate(Landscape.seedFor(host||"","sky"),stamp,south)
    return [sky.rise,sky.set,sky.weather,south?1:0]
}
const colors=[
    ["#eacda9","#bbd7c6","#457869"],["#deb08b","#f1ceb2","#97555a"],
    ["#a9d8d6","#cbe4fa","#387594"],["#75526a","#422e52","#b13450"],
    ["#725169","#413450","#eb7f38"],["#e3d3bd","#dae9eb","#417661"],
    ["#f1d8cc","#ead5e1","#ab638b"],["#574f85","#30284f","#635cb3"],
    ["#e6d5aa","#b6dccd","#427d70"],["#ca9361","#94573a","#a54437"],
    ["#aa7155","#835047","#e2a04e"],["#dbcab9","#c2d8e6","#42608e"],["#ded093","#ffefcd","#72453d"],
    ["#eed8b0","#cbdbcf","#607a6c"],["#cee6ee","#b7e0ed","#5487a2"],
    ["#e6c6ab","#e6d6ef","#7e6791"],["#a4cb83","#b6dca3","#42644d"],
    ["#a9c790","#659d83","#29585a"],["#dac488","#efd9a5","#b73539"],
    ["#58365e","#382949","#bc62d8"],["#b9ccdc","#d6ecea","#316885"],
    ["#d9b581","#ce8355","#825439"],["#d7c6bb","#99d3cb","#bd4940"],
    ["#547193","#303059","#d59c37"],["#bf8563","#8f4645","#236d61"]]
const icons=["🪵","🛋️","🪴","💡","🌴","🪑","📚","📺","🖥️","☕","🛏️","🕒","🖼️","🧸","🪟","🪩",
             "🎃","🕸️","🦇","👻","🕯️","⚰️","🔮","🍬","🎄","🎁","⛄","🔔","🦌","🧦","🛷","❄️",
             "🍿","🎥","🎟️","🎤","🕹️","🎸","🎹","🎯","🌷","🌵","🌻","🍄","🏰","⛲","📻","🚀",
             "⏰","🗄️","🛞","📝","🪴","📷","🧋","🎮","🥇","🪭","🪆","🔭","🐠","🖌️","💿","🧩",
             "💻","🖥","▥","▭","▦","▰","⬭","◇","▤","▨","☀","🍵","S","XL",
             "🍳","🧊","🚰","▧","🚽","🛁","🚿","🪞","🚰","🚪","▤","🛌","🪷","🌷","🌿","🪨","▤","▥","⛱","☕","🎧","🥣","🧺","🎾","🪑","🏮","🌲","☎",
             "🌀","🎋","🏮","🏮","⛩","🍵","🌸","🪑","🎛","🔊","🥤","💺","🖥","💡","⛺","🪘","🎊","🛋","🍽","🌟","🥞","🎆","🎐","🔥","🎀","◠","▥","▤","🗄️","💡","📀","📚","🫖"]
const luminous=new Set([3,74,103,108,109,119,122,125,127,128,129,135])
const pets=["∅","🐈","🐕","🐇","🐢","🦊","🐥","🐧","🐼","🦜","🐸","🦔"]
const hats=["∅","🎓","🎩","👑","🧢","👒","🎀","🪖","🎃","👻","🎄","🎅","🦌","🌸","🌻","🎧","🤠","☃️","🕶️","🦇","🐱","🐻","🪐","🍄",
            "🐸","🦊","🐼","🦉","🐙","🐰","🦄","🌈","🌙","🎂","👓","🥽"]
const moods=["∅","👋","☕","🎧","💡","🤒","💤","AFK","🍜","⏳","💻","📞","✋","👍","👎","❤️","😂","🥳","😮","😅","😢","🤔","🙈","👀","🔥","👏","💯","✅","🎉","🎂","🚀","🙏"]
function box(c,x,y,w,h,r,ink) {
    c.beginPath();c.roundedRect(x,y,w,h,r,r);c.fillStyle=ink;c.fill()
}
function oval(c,x,y,w,h,ink) {
    c.beginPath();c.ellipse(x-w,y-h,2*w,2*h);c.fillStyle=ink;c.fill()
}
function line(c,a,b,x,y,width,ink) {
    c.beginPath();c.moveTo(a,b);c.lineTo(x,y);c.strokeStyle=ink;c.lineWidth=width;c.stroke()
}
// Paint one material with a lit face, a midtone and a shaded edge. The
// colour input remains the user's selected swatch.
function tint(hex,amount) {
    const n=parseInt(hex.slice(1),16),target=amount>0?255:24,ratio=Math.abs(amount)
    const rgb=[(n>>16)&255,(n>>8)&255,n&255].map(v=>Math.round(v+(target-v)*ratio))
    return "rgb("+rgb.join(",")+")"
}
function material(c,x,y,w,h,r,ink) {
    const g=c.createLinearGradient(x,y,x,y+h)
    g.addColorStop(0,tint(ink,.27));g.addColorStop(.24,ink);g.addColorStop(.7,ink);g.addColorStop(1,tint(ink,-.30))
    box(c,x,y,w,h,r,g)
}
function bevel(c,x,y,w,h,r,ink) {
    material(c,x,y,w,h,r,ink)
    line(c,x+r,y+1,x+w-r,y+1,1.3,"#8efff7e5")
    line(c,x+r,y+h-1,x+w-r,y+h-1,1.5,"#54422b32")
}
function vault(c,lamp) {
    box(c,0,0,86,78,7,"#182338");box(c,3,2,80,74,6,"#53647b")
    box(c,7,5,72,70,4,"#283951");box(c,10,9,66,61,4,"#8499aa")
    box(c,13,13,60,54,4,"#566a83")
    for(const y of [16,49]){
        box(c,4,y,11,15,2,"#29364c");box(c,6,y+1,7,10,2,"#bcc9ce")
    }
    for(const [r,ink] of [[22,"#33415c"],[19,"#a4b9c9"],[15,"#4d6072"]])oval(c,35,39,r,r,ink)
    for(let i=0;i<6;i++)line(c,35,39,35+14*Math.cos(i*Math.PI/3),39+14*Math.sin(i*Math.PI/3),3,"#d1e4eb")
    oval(c,35,39,7,7,"#18283c");oval(c,35,39,4,4,"#ffd280")
    box(c,56,22,25,36,4,"#132235");box(c,60,25,17,6,2,lamp)
    for(let i=0;i<9;i++)box(c,60+i%3*6,35+Math.floor(i/3)*7,4,5,1,"#d7e5ef")
    box(c,20,0,46,10,4,"#182338");box(c,23,2,40,6,3,lamp)
}
// The walking surface spans both wall cuts. Only the threshold is projected
// along the wall. Posts, hinges and door leaves always stand upright.
function passage(c,style,side,joined,lamp,headroom) {
    c.translate(0,headroom)
    const cross=side%2
    const [frame,wood,light]=[
        ["#3e4148","#9f9e89","#e3dabe"],["#522e29","#a55e39","#f4b770"],
        ["#592d28","#ab4935","#ffe4a3"],["#284852","#528b94","#b8f1ee"],
        ["#27314a","#576685","#8af8ea"]][style]||["#374451","#737e83","#eadaba"]
    function slab(points,ink) {
        c.beginPath();c.moveTo(points[0],points[1])
        for(let i=2;i<points.length;i+=2)c.lineTo(points[i],points[i+1])
        c.closePath();c.fillStyle=ink;c.fill()
    }
    // A single, narrow sill is fixed to the shared plane of both jambs.
    const mid=cross?36:43, base=45
    if(cross) {
        box(c,32,18,8,59,1,frame)
        box(c,33,18,5,59,1,wood)
        line(c,34,18,34,77,1.4,light)
    } else {
        const top=side===0 && !joined ? 45 : 0
        const bottom=side===2 && !joined ? 45 : 90
        for(const x of [13,67]) {
            box(c,x,top,6,bottom-top,1,frame)
            box(c,x+1,top,4,bottom-top,1,wood)
        }
        box(c,13,41,60,8,1,frame)
        box(c,13,42,60,5,1,wood)
        line(c,13,42,73,42,1.4,light)
    }
    function post(x,y,h) {
        oval(c,x,y,10,3,"#46292030")
        box(c,x-7,y-h,14,h,1,frame)
        box(c,x-5,y-h+1,9,h-2,1,wood)
        line(c,x-4,y-h+1,x-4,y-3,2,light)
        if(style===0)for(let k=13;k<h-4;k+=14)line(c,x-5,y-k,x+5,y-k,2,frame)
        box(c,x-8,y-7,16,8,2,frame);box(c,x-7,y-7,14,3,1,wood)
        box(c,x-8,y-h-3,16,7,1,frame);box(c,x-7,y-h-4,14,5,1,light)
    }
    function leaf(sliding) {
        box(c,0,0,sliding?16:18,58,1,frame)
        box(c,2,2,sliding?12:14,54,1,style===2?"#ffedbe":style===3?"#a3d8e1":wood)
        if(style===1) {
            for(let y of [6,33]) {
                box(c,4,y,10,18,1,frame);box(c,5,y+2,8,15,1,"#cd8549")
                line(c,5,y+2,12,y+2,1,light)
            }
            oval(c,13,28,2.4,2.4,"#ffe695")
        } else if(style===2) {
            for(let y=9;y<56;y+=9)line(c,2,y,14,y,1.5,wood)
            line(c,8,2,8,56,1.4,wood)
        } else if(style===3){
            slab([3,5,15,16,15,24,3,13],"#a4fcffff")
            line(c,13,27,13,36,2,frame)
        } else box(c,9,8,3,40,1,lamp)
    }
    if(cross) {
        // The back jamb carries the open leaf. The near jamb is cut away
        // with the foreground wall, leaving the full width of the path visible.
        c.save()
        c.translate(mid,18)
        if(side===3)c.scale(-1,1)
        if(style!==0) {
            slab([0,0,32,8,35,20,2,7],"#452d2644")
            const dir=side===3?-1:1
            c.setTransform(dir*1.65,.42,0,1,mid+dir*5,headroom+18-58)
            leaf(style===2 || style===4)
        }
        c.restore()
        post(mid,18,56)
        post(mid,77,16)
        return
    }
    const top=base-62
    for(let x of [14,72])post(x,base,59)
    for(let right of [false,true]) {
        c.save()
        if(right){c.translate(86,0);c.scale(-1,1)}
        c.translate(0,top)
        slab([14,57,4,68,24,68,32,59],"#49211323")
        if(style===0) {
            // Curved masonry returns make the open arch read even at overview zoom.
            c.beginPath();c.moveTo(16,3);c.lineTo(42,3);c.lineTo(42,11)
            c.quadraticCurveTo(22,11,20,35);c.lineTo(16,35);c.closePath()
            c.fillStyle=frame;c.fill()
            c.beginPath();c.moveTo(17,30);c.quadraticCurveTo(18,9,43,8)
            c.strokeStyle=wood;c.lineWidth=6;c.stroke()
        } else {
            // Both leaves are hinged to the jambs. Keep the centre walkable.
            const sliding=style===2 || style===4
            const hinge=sliding?7:4
            c.setTransform(right?-1:1,sliding?0:.35,0,1,right?86-hinge:hinge,headroom+top+(sliding?6:1))
            leaf(sliding)
        }
        c.restore()
    }
    box(c,4,top-5,78,10,2,frame);box(c,5,top-4,76,5,2,wood)
    line(c,6,top-4,80,top-4,2,light)
    if(style===0)box(c,38,top-3,10,13,2,light)
    if(style===2)box(c,1,top-7,84,5,2,frame)
    if(style===4)box(c,22,top-1,42,3,1,lamp)
}
function sunbeams(c,panes,phase) {
    c.save()
    const dx=(.5-phase)*160,h=154+Math.abs(dx),warm=phase<.14||phase>.86
    const light=c.createLinearGradient(0,72,0,h+72)
    light.addColorStop(0,warm?"#88ffb461":"#72fff6cb");light.addColorStop(1,"#00fff3ce")
    for(const pane of panes) {
        const x=pane*60+30
        for(const offset of [-40,3]){
            const a=x+offset
            c.fillStyle=light
            c.beginPath();c.moveTo(a,72);c.lineTo(a+37,72);c.lineTo(a+37+dx,72+h);c.lineTo(a+dx,72+h);c.closePath();c.fill()
        }
    }
    c.restore()
}
// Trace the cutaway walls in room coordinates. Open only actual thresholds
// and glazed spans. A notched floor has its own inner corners.
function wallTrim(room,material=room.style?.[1]) {
    return [null,"#ac705a","#8296a3","#b98052","#6ab7c6","#51805e","#915a40"][material] ||
        (colors[room.theme]||colors[0])[2]
}
function rim(c,room,doors,trim,overrides) {
    const w=room.w*60, bottom=72+room.h*48, shape=room.style?.[2]||0
    const wing=shape?Math.floor(room.w/3)*60:0, elbow=shape?72+Math.floor(room.h*2/3)*48:bottom
    const left=shape===2?wing:0, right=w-wing
    function edge(side,at,lo,hi,paint=trim,openings=doors,material=-1,surface=0) {
        const vertical=side%2, sign=side===1||side===2?-1:1
        function strip(start,end) {
            if(end<=start)return
            function band(inset,depth,ink) {
                c.fillStyle=ink
                if(vertical)c.fillRect(at+sign*inset,start,sign*depth,end-start)
                else c.fillRect(start,at+sign*inset,end-start,sign*depth)
            }
            // A narrow cut face, a sunlit cap and a soft inner contact shadow.
            const back=side===0,depth=back?8:side===2?18:12
            const shade=c.createLinearGradient(vertical?at:0,vertical?0:at,vertical?at+sign*(depth+14):0,vertical?0:at+sign*(depth+14))
            shade.addColorStop(0,"#a5262a39");shade.addColorStop(.58,"#503e3343");shade.addColorStop(1,"#003e3343")
            band(0,depth+14,shade)
            band(0,depth,tint(paint,-.64))
            band(1,depth-3,tint(paint,-.30))
            band(2,back?3:side===2?8:6,paint)
            band(2,1.8,tint(paint,.62))
            if(surface) {
                if(vertical)finish(c,surface,sign>0?at:at-depth,start,depth,end-start)
                else finish(c,surface,start,sign>0?at:at-depth,end-start,depth)
            }
            if(!back)band(depth-3,2,"#74312636")
            // The cutaway keeps the floor accessible. A few material joints
            // make the painted side readable even without an upright wall.
            if(material>0 && !back) {
                const spacing=material===1?12:material===6?15:24
                for(let t=start+spacing;t<end;t+=spacing) {
                    c.fillStyle=tint(paint,-.42)
                    if(vertical)c.fillRect(at+sign*3,t,sign*(depth-5),1)
                    else c.fillRect(t,at+sign*3,1,sign*(depth-5))
                    c.fillStyle=tint(paint,.42)
                    if(vertical)c.fillRect(at+sign*3,t+1,sign*(depth-5),1)
                    else c.fillRect(t+1,at+sign*3,1,sign*(depth-5))
                }
            }
        }
        let start=lo
        for(const [a,b] of openings.filter(d=>d.side===side).map(opening).sort((a,b)=>a[0]-b[0])) {
            strip(start,Math.min(hi,a));start=Math.max(start,b)
        }
        strip(start,hi)
    }
    edge(0,0,0,w)
    edge(3,0,0,left?elbow:bottom)
    edge(1,w,0,elbow)
    if(left){edge(2,elbow,0,left+13);edge(3,left,elbow,bottom)}
    if(wing){edge(2,elbow,right-13,w);edge(1,right,elbow,bottom)}
    edge(2,bottom,left,right)
    for(const {x,y,side,material,finish:surface} of overrides) {
        if(!exposedEdge(room,x,y,side))continue
        const outer=side===0?y===0:side===1?x===room.w-1:side===2?y===room.h-1:x===0
        const at=side===0?(y===0?0:72+y*48):side===1?(x+1)*60:side===2?72+(y+1)*48:x*60
        const start=side%2?72+y*48:x*60
        edge(side,at,start,start+(side%2?48:60),wallTrim(room,material),outer?doors:[],material,surface)
    }
}
function steppingStones(c,mid,y,r,season=0) {
    // The garden and the path tile in the builder use the same fitted slabs.
    // Keep the walkable centre clear even in snow.
    for(const side of [-1,1]) {
        const x=mid+side*22,cy=y+side*3,rx=18+r()*3,ry=11+r()*2
        const winter=season===3
        const stone=winter?(r()<.5?"#819ba7":"#96a5ab"):r()<.5?"#999e87":"#c3af8b"
        const cut=3+r()*6, pitch=r()*3-1.5
        const shape=[-rx,-ry+cut, -rx+cut,-ry+1, rx-6,-ry, rx,-ry+6,
                     rx-2,ry-4, rx-8,ry, -rx+5,ry-1,-rx,ry-6]
        c.save();c.translate(x,cy);c.rotate(pitch*.07)
        oval(c,1,4,rx+2,ry+1,winter?"#51516d89":"#64334526")
        c.translate(0,3);Landscape.polygon(c,tint(stone,-.42),shape);c.translate(0,-3)
        const face=c.createLinearGradient(-rx,-ry,rx,ry)
        face.addColorStop(0,tint(stone,.42));face.addColorStop(.52,stone);face.addColorStop(1,tint(stone,-.17))
        Landscape.polygon(c,face,shape)
        Landscape.polygon(c,"#48314350",[rx,-ry+6,rx-2,ry-4,rx-8,ry,-rx+5,ry-1,rx-9,ry-4])
        Landscape.polygon(c,winter?"#dbf7ffff":"#9dfff9dd",
            [-rx,-ry+cut,-rx+cut,-ry+1,rx-6,-ry,rx-10,-ry+2,-rx+cut,-ry+(winter?6:3),-rx+1,2])
        for(let i=0;i<2;i++)oval(c,(r()-.5)*rx,(r()-.5)*ry,1.6,.9,"#54566662")
        c.restore()
    }
}
function floorMaterial(c,room,w,h,season,doors,festival,r) {
    const col=colors[room.theme]||colors[0],ground=room.style?.[0]||0,leaves=Landscape.foliage[season]
    if(ground===8) {
        c.save();c.scale(w/96,h/66)
        steppingStones(c,45,16,r,season);steppingStones(c,50,48,r,season);c.restore()
        return
    }
    box(c,0,0,w,h,4,col[0])
    if(ground===6) {
        // Tatami: interlocked woven mats, cloth hems and fine parallel reeds.
        for(let y=0;y<h;y+=96)for(let x=0;x<w;x+=120) {
            const sw=Math.min(120,w-x),sh=Math.min(96,h-y),base=(x/120+y/96)%2?"#c5bc83":"#d6ce98"
            material(c,x+2,y+2,sw-3,sh-3,1,base)
            for(let k=4;k<sh-2;k+=4)line(c,x+4,y+k,x+sw-2,y+k,1,"#55fff0bd")
            box(c,x+1,y+1,4,sh-1,0,"#665d45");line(c,x+3,y+1,x+3,y+sh,1,"#afa279")
            line(c,x+6,y+sh-2,x+sw,y+sh-2,2,"#8b8055")
        }
        line(c,w-2,0,w-2,h,4,"#665d45")
    } else if(ground===1 || ground===5) {
        // Cut stone and glazed tile: the thin bevel casts a tiny grout shadow.
        c.fillStyle=ground===5?"#756f65":tint(col[2],-.38);c.fillRect(0,0,w,h)
        for(let i=0;i<room.h;i++)for(let j=0;j<room.w;j++) {
            const x=j*60,y=i*48,base=ground===5?(r()<.5?"#a6afa7":"#c4c2b1"):((i+j)%2?tint(col[0],.30):tint(col[0],-.15))
            if(ground===5) {
                bevel(c,x+1,y+1,58,46,5,base)
                for(let k=0;k<4;++k) {
                    const u=x+8+r()*43,v=y+6+r()*33
                    line(c,u,v,u+3+r()*8,v+1,1.2,"#316d7169")
                }
            } else {
                box(c,x+1,y+1,58,46,2,base)
                line(c,x+3,y+2,x+56,y+2,1.4,"#9dfff9e6")
                line(c,x+2,y+46,x+57,y+46,1.5,"#59405050")
                if((i+j)%2===0){c.fillStyle="#18ffffff";c.fillRect(x+6,y+6,47,5)}
            }
        }
    } else if(ground===2) {
        const winter=season===3,grass=c.createLinearGradient(0,0,w*.35,h)
        const turf=[["#527d59","#93ba67","#769c61"],["#3d7958","#83b868","#60935b"],["#806447","#bda25f","#a48b54"],["#859fae","#dcebf0","#c0d8dd"]][season]
        grass.addColorStop(0,turf[0]);grass.addColorStop(.45,turf[1]);grass.addColorStop(1,turf[2])
        c.fillStyle=grass;c.fillRect(0,0,w,h)
        for(let i=0;i<room.h*3;++i) {
            const x=r()*w,y=r()*h,rx=38+r()*82,ry=12+r()*24
            Landscape.glow(c,x,y,rx,ry,winter?(i%3?"#efffff":"#597d8c"):(i%3?"#60944c":"#ffeab1"),.14)
            if(i%3===0)Landscape.glow(c,x+rx*.2,y-ry*.23,rx*.62,ry*.58,winter?"#ffffff":"#0c4a49",.12)
        }
        Landscape.dapple(c,w,h,room.w*317+room.h,winter)
        // The small texture reads as clustered grass or snow, not a dot grid.
        for(let k=0;k<room.w*room.h*5;k++) {
            const x=r()*w,y=r()*h
            if(winter)oval(c,x,y,1+r()*2.2,.7+r(),k%3?"#95f6ffff":"#36698799")
            else {
                line(c,x,y,x-3,y-5,1.4,"#61508047");line(c,x,y,x+2,y-4,1.5,"#80aed068")
                if(k%7===0)oval(c,x,y-4,season===2?4:2,1.6,season===2?"#c77539":"#fff0c8")
            }
        }
        if(room.theme===8 && w>=120) {
            // Low beds root the planted edges in the soil. Keep door openings
            // and the stepping-stone lane free through every season.
            for(const side of [-1,1]) {
                const x=side<0?15:w-15
                for(let y=20;y<h;y+=33) {
                    if(doors?.some(d=>d.side===(side<0?3:1) && Math.abs(y-24-d.y*48)<42))continue
                    Landscape.glow(c,x,y,32,28,winter?"#677b86":"#435b33",.36)
                    for(let k=0;k<5;++k) {
                        const px=x+(r()-.5)*34,py=y+(r()-.5)*22
                        oval(c,px,py+3,10,6,leaves[0]);oval(c,px,py,10,7,leaves[2])
                        oval(c,px-2,py-4,7,4,leaves[3])
                        if(winter)oval(c,px-2,py-6,5.7,3,"#e5f5ff")
                        else if(k%2)oval(c,px,py-5,2.4,2,k%3?"#ffe8b1":"#f3878c")
                    }
                }
            }
            for(let y=19;y<h;y+=32) {
                steppingStones(c,w*.5+Math.sin(y/54)*17,y,r,season)
                if(festival==="halloween" && y%128===19)Landscape.pumpkin(c,w*.18,y+12,1.5)
            }
        }
    } else if(ground===3) {
        material(c,0,0,w,h,4,col[2])
        for(let i=0;i<room.h*2;i++)for(let j=0;j<room.w*2;j++) {
            const x=j*30+15,y=i*24+12
            Landscape.polygon(c,"#1bfff5d5",[x-12,y,x,y-9,x+12,y,x,y+9])
            if((i+j)%2===0)Landscape.polygon(c,"#23402a44",[x-9,y,x,y+7,x+9,y,x,y+9])
        }
    } else {
        // Stagger the real plank joints. Light catches the upper bevel while
        // the wood grain runs along the boards, independently of the tile grid.
        const vertical=ground===4,span=vertical?h:w,across=vertical?w:h
        c.save()
        if(vertical)c.transform(0,1,1,0,0,0)
        for(let y=0,row=0;y<across;y+=24,++row) {
            const sh=Math.min(24,across-y),base=tint(col[0],(r()-.5)*.11)
            const grain=c.createLinearGradient(0,y,0,y+sh)
            grain.addColorStop(0,tint(col[0],.16));grain.addColorStop(.13,base)
            grain.addColorStop(.76,base);grain.addColorStop(1,tint(col[0],-.10))
            c.fillStyle=grain;c.fillRect(0,y,span,sh)
            line(c,0,y+sh-.5,span,y+sh-.5,1,"#52634438")
            line(c,0,y+1,span,y+1,1,"#3ffff1d2")
            for(let x=row%2?54:134;x<span;x+=150) {
                line(c,x,y,x,y+sh,1.2,"#56634832")
                line(c,x+1.5,y+2,x+1.5,y+sh-1,1,"#55fff0d7")
            }
            for(let x=12;x<span;x+=70) {
                const a=x+r()*20,b=y+4+r()*Math.max(1,sh-9),len=14+r()*38
                c.beginPath();c.moveTo(a,b);c.quadraticCurveTo(a+len*.5,b+1.8,Math.min(span,a+len),b-.6)
                c.lineWidth=.9;c.strokeStyle=row%2?"#295d3e2e":"#2afff3d9";c.stroke()
            }
        }
        c.restore()
    }
    finish(c,room.style?.[4],0,0,w,h)
}
// The rear wall is 72 high and the front lip 18. Bridge the 90-unit
// floor gap with a half tile from each room, even on the return trip.
function landing(c,room,side,season,shade,night) {
    if(!room || side%2)return
    c.save()
    c.translate(13,side===0?45:0)
    c.beginPath();c.rect(4,0,52,45);c.clip()
    floorMaterial(c,{w:1,h:1,theme:room.theme,style:room.style},60,48,season,[],"",Landscape.randomFor(room.w+room.theme*448))
    const preview=shade<0
    c.fillStyle=preview?"#191747":"#15123e"
    c.globalAlpha=preview ? Number(night)*(room.theme===8 && room.style?.[1]===5 ? .30 : .42) : shade
    c.fillRect(0,0,60,45)
    if(preview){c.globalAlpha=1;c.fillStyle="#24111c2b";c.fillRect(0,0,60,45)}
    c.restore()
}
function adjacent(room,x,y) {
    return inside(room,x+1,y)||inside(room,x-1,y)||inside(room,x,y+1)||inside(room,x,y-1)
}
function clipRoom(c,room) {
    const w=room.w*60,h=room.h*48,shape=room.style?.[2]||0
    if(room.tiles){
        c.beginPath()
        for(let x=0;x<room.w;++x)for(let y=0;y<room.h;++y)if(inside(room,x,y))
            c.rect(x*60,y===0?0:72+y*48,60,48+(y===0?72:0)+(y===room.h-1?18:0))
        c.clip()
    } else if(shape){
        const edge=Math.floor(room.w/3)*60, cut=72+Math.floor(room.h*2/3)*48
        c.beginPath();c.moveTo(0,0);c.lineTo(w,0);c.lineTo(w,cut);c.lineTo(w-edge,cut)
        c.lineTo(w-edge,h+90);c.lineTo(shape===2?edge:0,h+90)
        if(shape===2){c.lineTo(edge,cut);c.lineTo(0,cut)}
        c.closePath();c.clip()
    }
}

function paintNorthWall(c,room,w,wall,night,season,festival,r,surface=room.style?.[5]) {
    const col=colors[room.theme]||colors[0], hedge=wall===5 && room.theme===8
    const leaves=Landscape.foliage[season]
    const plaster=c.createLinearGradient(0,0,0,72)
    plaster.addColorStop(0,tint(col[1],.35));plaster.addColorStop(.24,col[1]);plaster.addColorStop(.83,tint(col[1],-.19));plaster.addColorStop(1,tint(col[1],-.35))
    c.fillStyle=plaster;c.fillRect(0,0,w,72)
    if(wall===1) {
        c.fillStyle="#797169";c.fillRect(0,0,w,63)
        for(let i=0;i<4;i++)for(let x=i%2?-25:0;x<w;x+=51) {
            const brick=r()<.5?"#bc927b":"#ad806b"
            material(c,x,1+i*15,49,14,1.8,brick)
            line(c,x+2,2+i*15,x+46,2+i*15,1,"#80ffe7c4")
            if(r()>.65)line(c,x+11,8+i*15,x+20,8+i*15,.8,"#52684b46")
        }
    } else if(wall===2) {
        for(let x=2;x<w;x+=60)Landscape.glassPane(c,x,3,56,56,"#733d7196","#90d8f6ff")
    } else if(wall===3){
        for(let x=0;x<w;x+=30) {
            box(c,x,0,29,60,1,r()<.5?"#984f34":"#af6042")
            line(c,x+4,0,x+4,60,2,"#26ffdb92")
        }
        for(let x=0;x<w;x+=160) {line(c,x,0,x+80,60,9,"#f7d8ac");line(c,x+80,60,x+160,0,9,"#f7d8ac")}
    } else if(wall===4) {
        for(let x=0;x<w;x+=21)box(c,x,0,18,60,4,"#462e1c47")
        line(c,0,7,w,7,3,"#bcfcd68c")
        for(let x=12;x<w;x+=48)oval(c,x,22,2,2,"#ffdf84")
    } else if(wall===6){
        box(c,0,0,w,61,1,"#fff1c9")
        for(let x=0;x<w;x+=15)line(c,x,0,x,62,x%60?1.5:5,x%60?"#b47a53":"#704539")
        for(let y=0;y<62;y+=15)line(c,0,y,w,y,y===0||y===60?7:2,"#975f43")
    } else if(hedge) {
        box(c,0,0,w,72,9,leaves[1])
        for(let x=5;x<w;x+=15) {
            const y=20+r()*12
            oval(c,x,y+5,20,20,leaves[0])
            oval(c,x,y,19,17,r()<.5?leaves[2]:leaves[3])
            oval(c,x-5,y-7,13,9,leaves[3])
            if(season===3) {
                oval(c,x-5,y-10,12,6,"#c7e0e9")
                oval(c,x-9,y-12,7,3,"#f2fbff")
            } else if(r()<.6)oval(c,x,y-6,2.4,2.1,"#ffe7c0")
        }
        if(festival)Landscape.festivalTrim(c,w,24,festival,room.w)
        // Low timber fence with a string of lights between the posts.
        for(const y of [42,56]) {
            bevel(c,0,y,w,7,2,"#b88d61")
            line(c,0,y+4,w,y+4,1,"#5854382c")
        }
        for(let x=0;x<w;x+=120) {
            material(c,x-5,28,10,38,2,"#8b6148");bevel(c,x-7,26,14,6,2,"#c8a47a")
            if(season===3)box(c,x-7,25,14,3,1,"#e7f6fb")
            for(let k=0;k<8 && x+k*15<w;++k) {
                const px=x+k*15,y=25+12*Math.sin(k*Math.PI/8)
                line(c,px,y,px+15,25+12*Math.sin((k+1)*Math.PI/8),1.6,"#273c3c")
                if(k%2) {
                    if(night)Landscape.glow(c,px,y+4,17,17,"#ffbd53",.8*night)
                    oval(c,px,y+4,3,4,"#fff4b1")
                }
            }
        }
    } else if(wall===5){
        for(let x=0;x<w;x+=7) oval(c,x,4,9,6+r()*30,r()<.5?"#477953":"#6c9e6d")
    }
    if(!hedge) {
        // A cap catches the key light. Recessed plinth and wall sconces separate
        // the upright surface from the walking plane.
        box(c,0,0,w,5,0,tint(col[1],-.50))
        box(c,0,1,w,2,0,tint(col[1],.55))
        box(c,0,55,w,5,0,tint(col[1],-.38))
        box(c,0,60,w,8,1,tint(wallTrim(room,wall),-.22))
        line(c,0,60,w,60,1.5,"#94fff4d9")
    }
    finish(c,surface,0,0,w,59)
}

function floor(c,room,night,cuts=[],doors=null,season=0,festival="") {
    const w=room.w*60,h=room.h*48,col=colors[room.theme]||colors[0],r=Landscape.randomFor(room.w+room.theme*448)
    const [,wall]=room.style||[0,0,0]
    const hedge=wall===5 && room.theme===8
    const overrides=wallOverrides(room)
    c.save()
    clipRoom(c,room)
    c.save();clipNorth(c,w,h,doors)
    // Cross-section of the platform: the front riser and rim form a single
    // raised slab, without changing the walking or doorway coordinates.
    box(c,0,0,w,h+90,10,"#2a2a3a")
    box(c,1,1,w-2,h+84,8,tint(col[1],-.20))
    paintNorthWall(c,room,w,wall,night,season,festival,r)
    for(const segment of overrides)if(segment.y===0 && segment.side===0 && exposedEdge(room,segment.x,0,0)) {
        c.save();c.beginPath();c.rect(segment.x*60,0,60,72);c.clip();c.translate(segment.x*60,0)
        paintNorthWall(c,room,60,segment.material,night,season,festival,Landscape.randomFor(segment.x+room.theme*448),segment.finish)
        c.restore()
    }
    c.restore()
    c.save();c.translate(0,72)
    floorMaterial(c,room,w,h,season,doors,festival,r)
    c.restore()
    const trim=wallTrim(room)
    if(room.tiles)for(let y=0;y<room.h;++y)for(let x=0;x<room.w;++x) {
        const material=room.tiles[y*room.w+x]
        if(material===".")continue
        const u=x*60,v=72+y*48
        if(material!=="7"){
            // Set each clip in room coordinates so Canvas restores it at the
            // same origin when the next tile and its exposed walls are drawn.
            c.save();c.beginPath();c.rect(u,v,60,48);c.clip();c.translate(u,v)
            floorMaterial(c,{w:1,h:1,theme:room.theme,style:[Number(material)]},60,48,season,[],festival,Landscape.randomFor(x+83*y+1))
            c.restore()
        }
        if(y>0 && !inside(room,x,y-1)){
            box(c,u,v,60,14,0,"#373248");box(c,u,v+1,60,11,0,col[1])
            box(c,u,v+1,60,3,0,"#bdfff1df");box(c,u,v+11,60,2,0,trim)
            box(c,u,v+14,60,4,0,"#3d201739")
        }
        if(y<room.h-1 && !inside(room,x,y+1)){
            box(c,u,v+40,60,8,0,"#373248");box(c,u,v+41,60,4,0,trim)
            box(c,u,v+41,60,1,0,"#bdfff1df")
        }
        for(const dir of [-1,1])if(x+dir>=0 && x+dir<room.w && !inside(room,x+dir,y)){
            const end=u+(dir===1?52:0)
            box(c,end,v,8,48,0,"#373248");box(c,end+1,v,6,46,0,trim)
            box(c,end+2,v+1,2,45,0,"#bdfff1df")
        }
    }
    c.save();clipNorth(c,w,h,doors);c.translate(0,72)
    box(c,0,-13,w,15,2,col[2]);box(c,0,-13,w,4,1,"#90ffffff")
    const shadow=c.createLinearGradient(0,0,0,58)
    shadow.addColorStop(0,"#77302339");shadow.addColorStop(.25,"#3331263a");shadow.addColorStop(1,"#0032263e")
    c.fillStyle=shadow;c.fillRect(0,0,w,58)
    if(!hedge)for(let i=0;i<room.w;i+=3) {
        const x=i*60+30
        box(c,x-6,-49,12,19,3,"#624b46")
        bevel(c,x-7,-51,14,15,3,"#edcd97")
        oval(c,x,-38,5.6,2.3,"#fff4cf")
    }
    c.restore()
    if(doors)rim(c,room,doors,trim,overrides)
    if(room.partitions)dividers(c,room)
    if(night) {c.globalAlpha=(hedge?.30:.42)*Number(night);c.fillStyle="#191747";c.fillRect(0,1,w,h+72)}
    c.restore()
    // Continue the floor below an interior pane, never the outdoor backdrop.
    for(const pane of cuts) box(c,pane.x*60,0,60*pane.count,72,0,col[0])
}
function tv(kind) { return kind===7 || kind===76 || kind===77 }
function screenScale(kind) { return kind===76?.64:kind===77?1.58:1 }
function glass(kind) { return kind===14 || kind===67 || kind===68 || (kind>=131 && kind<=133) }
function windowBars(c,kind,w,h,col) {
    c.save()
    c.strokeStyle=col;c.lineWidth=2.4;c.beginPath()
    function bar(x,y,u,v){c.moveTo(x,y);c.lineTo(u,v)}
    if(kind===131) {
        const n=Math.max(1,Math.round(w/72))
        for(let i=0;i<n;++i) {
            const x=i*w/n,mid=x+w/(2*n)
            c.moveTo(x,h);c.lineTo(x,h*.5)
            c.bezierCurveTo(x,-3,x+w/n,-3,x+w/n,h*.5)
            bar(mid,h*.125,mid,h)
            bar(x,h*.5,x+w/n,h*.5)
        }
    } else if(kind===132) {
        for(let x=10;x<w-3;x+=10)bar(x,0,x,h)
        for(let y=12;y<h;y+=14)bar(0,y,w,y)
        c.fillStyle="#46ffedc8";c.fillRect(0,0,w,h)
    } else {
        for(let y=0;y<2;++y)bar(0,10+y*5,w,10+y*5)
        for(let x=w*.16;x<w;x+=w*.68)bar(x,0,x,h)
    }
    c.stroke();c.restore()
}
function rug(c,id,paint,turn) {
    const col=paints[paint]
    if(turn%2)c.scale(.67,1.14)
    if(id===70) {
        oval(c,0,4,91,51,"#52351e38");oval(c,0,0,90,51,col)
        oval(c,0,0,84,47,"#cefff3c6");oval(c,0,0,81,44,col)
        for(let k=0;k<12;k++){
            const a=k*Math.PI/6
            oval(c,Math.sin(a)*66,Math.cos(a)*34,3,2,"#91ffefb9")
        }
    } else {
        const w=id===69?153:98,h=id===69?116:65
        box(c,-w,4-h,w*2,h*2,16,"#50372030")
        box(c,-w,-h,2*w,2*h,16,col)
        box(c,7-w,7-h,2*w-14,2*h-14,13,"#95fff4d9")
        box(c,10-w,10-h,2*w-20,2*h-20,10,col)
        for(let x=20-w;x<w-18;x+=26)for(let y=22-h;y<h-16;y+=26)
            Landscape.polygon(c,"#26ffffff",[x-6,y,x,y-4,x+6,y,x,y+4])
        if(id===71)for(let j=0;j<2;j++)for(let y=9-h;y<h-5;y+=7)
            line(c,j?w:-w,y,j?w+8:-w-8,y,3,"#ffdd9f")
    }
}
function monitor(c,col,laptop) {
    box(c,-18,-4,36,6,3,"#394254")
    box(c,-4,-17,8,16,2,col)
    const top=laptop?-37:-51
    box(c,-30,top,60,37,4,col);box(c,-28,top+2,56,32,2,"#182445")
    box(c,-25,top+5,16,26,2,"#384665")
    for(let i=0;i<5;i++) {
        box(c,-22,top+8+i*4,7+i%3,2,1,"#92aeca")
        box(c,-6,top+8+i*4,14+(i*11)%16,2,1,["#faab88","#65dcb0","#8bc5ef"][i%3])
    }
    if(laptop) {
        Landscape.polygon(c,col,[-30,-1,30,-1,36,9,-36,9])
        box(c,-26,1,52,4,1,"#344356");box(c,-6,5,12,3,1,"#90ffffff")
    }
}
function charm(id) {
    return id>=15 && id<=62 && !(id>=48 && id<=52) && ![16,36,45,46,55].includes(id)
}
// The object canvas has a transparent surround. Clip its finish to the painted pixels.
function finish(c,type,x,y,w,h,object=false) {
    if(!type)return
    c.save()
    c.beginPath();c.rect(x,y,w,h);c.clip()
    if(object)c.globalCompositeOperation="source-atop"
    if(type===2) {
        const r=Landscape.randomFor(97613)
        const n=Math.min(3000,Math.floor(w*h/55))
        for(let i=0;i<n;++i) {
            const a=x+w*r(),b=y+h*r()
            c.fillStyle=i%2?"#47ffffff":"#383a2a27"
            c.fillRect(a,b,1+r()*3,1.8)
        }
    } else {
        const gloss=type===3
        const stripe=c.createLinearGradient(x,y,x+w*.7,y+h*.54)
        stripe.addColorStop(0,"#399dc7e1");stripe.addColorStop(.33,"#16ffffff")
        stripe.addColorStop(.4,gloss?"#aaf4feff":"#43fffbe7");stripe.addColorStop(.56,"#04ffffff")
        stripe.addColorStop(1,"#3534425e")
        c.fillStyle=stripe;c.fillRect(x,y,w,h)
        if(gloss)for(let a=x-w;a<x+w;a+=Math.max(66,w*.43)) {
            const d=h*.65
            for(const step of [0,13])line(c,a+step,y+h,a+d+step,y,step?3:12,"#5affffff")
        }
    }
    c.restore()
}

const fixtures={fridge:79,wardrobe:87,bed:89}
function household(c,id,col,edge) {
    const ink="#304254",ceramic="#fffaf0",steel="#81919e",water="#69bdd5"
    if([78,80,81,86,88,94].includes(id)){
        const size=id===88?19:28
        box(c,-size,-35,size*2,39,4,edge)
        box(c,-size,-39,size*2,38,4,col)
        for(const k of [-1,1]) {
            const x=k<0?-size+2:1
            box(c,x,-25,size-3,23,2,"#39faf7f0")
            box(c,x+(k<0?size-10:3),-21,4,6,2,ink)
        }
        box(c,-size-2,-43,size*2+4,17,3,id===78?ink:ceramic)
        if(id===78) {
            for(const x of [-14,14]){oval(c,x,-35,9,5,steel);oval(c,x,-35,6,3,ink)}
            box(c,-23,-24,46,19,3,ink);box(c,-19,-19,38,10,2,"#934738");box(c,-18,-22,36,2,1,ceramic)
        } else if(id===80 || id===86) {
            oval(c,0,-34,19,7,steel);oval(c,0,-35,17,5,water)
            line(c,-4,-38,-4,-52,4,ink);line(c,-4,-52,5,-52,4,ink)
        } else if(id===94)box(c,-size,-42,size*2,15,2,col)
    } else if(id===fixtures.fridge || id===fixtures.wardrobe) {
        box(c,-26,-75,52,80,5,edge);box(c,-26,-79,52,79,6,col)
        box(c,-23,-77,46,73,4,"#40fff5ea")
        if(id===fixtures.fridge) {
            line(c,-26,-48,26,-48,3,ink)
            for(const y of [-69,-42])box(c,14,y,4,15,2,steel)
            box(c,-14,-65,11,9,1,"#e98b6f")
        } else {
            // An open rail reads as clothing even at catalogue scale.
            box(c,-22,-73,44,52,2,"#382f45")
            line(c,-21,-67,21,-67,3,"#f8cb82")
            for(const [x,cloth] of [[11,"#ef8267"],[-1,"#68cbbc"],[-12,"#fff4d8"]]) {
                line(c,x,-68,x,-61,2,"#f8cb82")
                bevel(c,x-7,-60,15,35,3,cloth)
                line(c,x-6,-56,x-9,-44,5,cloth)
                line(c,x-3,-59,x+1,-53,2,tint(cloth,-.36))
            }
            bevel(c,-22,-18,44,14,2,col)
            box(c,-7,-15,14,4,2,"#fff1c8")
            bevel(c,-29,-81,58,7,2,edge)
        }
    } else if(id===82) {
        oval(c,0,2,13,7,steel);box(c,-13,-23,26,24,7,ceramic)
        box(c,-19,-46,38,25,5,col);box(c,-20,-48,40,6,2,ceramic)
        box(c,-14,-39,8,4,2,ink)
        oval(c,0,-15,21,15,steel);oval(c,0,-18,21,15,ceramic)
        oval(c,0,-17,14,9,water)
    } else if(id===83) {
        for(const x of [-31,31])box(c,x-3,-10,6,17,3,edge)
        box(c,-44,-32,88,33,13,col);box(c,-48,-38,96,26,12,ceramic)
        box(c,-42,-34,84,17,10,water)
        for(let i=0;i<9;i++)oval(c,-34+i*6,-23-i%3*3,3+i%3,3,"#bfffffff")
        line(c,32,-32,32,-48,5,steel);line(c,32,-48,20,-48,5,steel)
    } else if(id===84) {
        box(c,-28,-14,56,19,4,ceramic);box(c,-27,-79,54,76,3,"#a4a9dce6")
        for(const x of [-26,0,26])line(c,x,-79,x,-5,3,col)
        line(c,-27,-78,27,-78,4,col)
        line(c,-19,-45,-19,-70,3,steel);oval(c,-12,-67,9,4,ink)
        for(let j=0;j<4;j++)line(c,-17+j*4,-61,-19+j*6,-41,1.5,ceramic)
        line(c,6,-34,6,-26,3,ink)
    } else if(id===85) {
        oval(c,0,-31,23,29,col);oval(c,0,-31,19,24,"#a5e5f1")
        line(c,-11,-24,7,-46,4,ceramic);line(c,-4,-23,12,-42,2,ceramic)
    } else if(id===fixtures.bed) {
        material(c,-47,-67,94,78,7,"#765346")
        bevel(c,-45,-66,90,24,6,col)
        material(c,-43,-57,86,61,7,ceramic)
        for(const x of [-40,2]) {
            bevel(c,x,-54,38,20,6,"#ecd5bd")
            line(c,x+5,-38,x+33,-38,1,"#8eb6a38c")
        }
        material(c,-46,-34,92,42,6,col)
        bevel(c,-46,-36,92,11,4,col)
        for(let i=-35;i<=35;i+=14) {
            c.beginPath();c.moveTo(i,-20);c.quadraticCurveTo(i+2,-3,i-1,3)
            c.lineWidth=1.3;c.strokeStyle="#45ffffff";c.stroke()
        }
        material(c,-46,1,92,8,3,col)
    } else if(id===90) {
        oval(c,0,-8,55,33,col);oval(c,0,-9,50,29,"#357e91")
        c.save();c.translate(0,-10);Landscape.ripples(c,Landscape.randomFor(194));c.restore()
        for(let i=0;i<13;i++)oval(c,50*Math.sin(i*.48),27*Math.cos(i*.48)-9,10,6,i%2?"#929387":"#b3b99f")
        for(const x of [-22,22]){oval(c,x,-7,11,6,"#69b266");oval(c,x,-11,5,4,"#ffd1cf")}
    } else if(id===91 || id===92) {
        if(id===92) {
            for(let i=-2;i<=2;++i) {
                line(c,i*12,-1,i*12,-77,4,col);line(c,-28,-40+i*15,28,-40+i*15,3,col)
            }
        }
        material(c,-27,-20,54,22,4,col);bevel(c,-30,-24,60,8,3,"#9b6b4c")
        box(c,-25,-22,50,3,1,"#49372d")
        for(let i=-3;i<=3;i++) {
            const y=-32-(id===92?31:0)-8*(i%2)
            line(c,i*8,-20,i*8,y,3,"#326a50")
            oval(c,i*8+3,y+5,6,4,"#57aa70")
            oval(c,i*8,y,4,5,i%2?"#ffcd68":"#ed80a1")
        }
    } else if(id===93) {
        for(let i=-1;i<=1;i++){oval(c,i*17,i*10,13,8,edge);oval(c,i*17,i*10-3,13,8,col)}
    } else if(id===95) {
        line(c,-25,-44,25,-44,5,steel)
        for(const x of [-19,1]) {box(c,x,-44,18,35,3,x<0?col:ceramic);box(c,x,-16,18,4,1,"#6667bed9")}
    } else if(id===96) {
        oval(c,0,0,13,6,edge);line(c,0,-65,0,0,4,edge)
        for(let i=-2;i<=1;++i)Landscape.polygon(c,i%2?col:ceramic,[0,-78,21*i,-53,21*i+21,-53])
        oval(c,0,-78,4,3,col)
    }
}
// Matching surface pieces share edges. Store no extra shape or size on the wire.
function joins(items) {
    const cells={}, result={}
    function key(v,x,y){return [x,y,v[2],v[3],v[4],v[5]||0,v[6]||0].join(":")}
    for(const v of items)if(v[2]===0 || v[5]===3)cells[key(v,v[0],v[1])]=v
    for(const k in cells) {
        const v=cells[k],x=v[0],y=v[1]
        let edges=0
        if(cells[key(v,x-1,y)])edges|=1
        if(cells[key(v,x+1,y)])edges|=2
        if(cells[key(v,x,y-1)])edges|=4
        if(cells[key(v,x,y+1)])edges|=8
        result[x+40*y+(v[5]||0)*1200]=edges
    }
    return result
}
function joinMask(links,v){return links[v[0]+40*v[1]+(v[5]||0)*1200]||0}
function surface(c,id,col,edges) {
    const table=id===0,y=table?-26:0, edge=table?"#74453e":"#d6ffefc1"
    if(table && !(edges&8)){
        for(const x of [-26,21])box(c,x,-16,5,31,2,edge)
        box(c,-30,-7,60,10,1,edge)
    }
    c.fillStyle=col;c.fillRect(-30,y-24,60.3,48.3)
    if(!(edges&1))line(c,-28,y-24,-28,y+24,3,edge)
    if(!(edges&2))line(c,28,y-24,28,y+24,3,edge)
    if(!(edges&4))line(c,-30,y-22,30,y-22,3,"#aafff4ce")
    if(!(edges&8))line(c,-30,y+22,30,y+22,3,edge)
    if(table)for(const dy of [-13,-3,8])line(c,-29,y+dy,29,y+dy,1,"#24ffebcc")
    else if(id===98){
        c.beginPath();c.arc(0,0,10,Math.PI,Math.PI*2);c.strokeStyle="#fff6c8";c.lineWidth=3;c.stroke()
        for(const x of [-13,7])box(c,x,-2,6,12,3,"#fff6c8")
    } else for(const x of [-12,12])Landscape.polygon(c,"#55fffcd9",[x,7,x-8,0,x,-7,x+8,0])
}
function decor(c,id,col,night) {
    const ink="#24344a",wood="#774036",cream="#ffebba",gold="#ffc95b",ice="#96fff2"
    const poly=points=>Landscape.polygon(c,col,points)
    const glow=(x,y,r)=>Landscape.glow(c,x,y,r,r,"#ffd985",.24+.52*night)
    switch(id) {
    case 134: case 136: { // The tops share the desk mounting plane at -28.
        const records=id===136, half=records?32:17
        for(const d of [-1,1]) {
            line(c,d*(half-6),-6,d*(half-4),4,4,wood)
            line(c,d*(half-4),1,d*(half-4),4,3,gold)
        }
        box(c,-half,-28,half*2,26,3,"#4c3232")
        if(records) {
            box(c,-half+3,-24,31,19,1,ink)
            for(let i=0;i<6;i++) {
                const x=-27+i*4
                line(c,x,-6,x+(i>3?4:0),-22,3,[col,cream,"#46ae9a",gold,"#de7763",cream][i])
            }
            bevel(c,5,-24,24,19,2,col)
            oval(c,17,-15,8,8,ink);oval(c,17,-15,5,5,"#65505a");oval(c,17,-15,2,2,gold)
        } else {
            for(const y of [-24,-14]) {
                bevel(c,-15,y,30,10,2,col)
                box(c,-4,y+3,8,3,1,gold)
            }
        }
        Landscape.polygon(c,tint(col,.29),[-half+3,-37,half-3,-37,half+2,-27,-half-2,-27])
        bevel(c,-half-2,-28,half*2+4,4,1,col)
        break
    }
    case 135: { // Pleated linen reading light, with a warm pool on the bedside table.
        if(night>0) {
            Landscape.glow(c,0,-29,70,64,"#ffab47",.78*night)
            Landscape.glow(c,0,0,42,13,"#ffbf6a",.8*night)
        }
        oval(c,0,-2,14,5,wood);oval(c,0,-4,12,4,gold)
        bevel(c,-3,-28,6,25,2,"#b97932")
        oval(c,0,-11,8,8,col);oval(c,-3,-13,2,3,"#b0ffffff")
        const shade=c.createLinearGradient(-22,0,22,0)
        shade.addColorStop(0,tint(col,-.24));shade.addColorStop(.42,tint(col,.5))
        shade.addColorStop(1,col)
        Landscape.polygon(c,shade,[-13,-49,13,-49,22,-23,-22,-23])
        for(let i=-2;i<=2;++i)line(c,i*5,-48,i*8,-23,1.3,"#5579523a")
        oval(c,0,-49,13,3,cream);oval(c,0,-23,22,4,"#9f602f")
        oval(c,0,-24,21,3,"#ffe4a3")
        if(night>0)Landscape.glow(c,0,-28,30,22,"#fff4bf",Number(night))
        break
    }
    case 137:
        for(let i=0;i<3;++i) {
            const x=-24+i*3,y=-8-i*8
            bevel(c,x,y,43,9,2,[col,wood,"#448788"][i])
            box(c,x+6,y+2,37,5,1,cream)
            line(c,x+14,y+3,x+14,y+10,3,i===2?"#ed735a":gold)
        }
        break
    case 138:
        oval(c,0,0,32,8,wood);oval(c,0,-3,31,7,gold)
        oval(c,0,-14,14,13,col);oval(c,0,-26,10,3,col)
        oval(c,0,-30,3,3,gold)
        Landscape.polygon(c,col,[-10,-10,-22,-23,-16,-23,-9,-18])
        oval(c,13,-16,7,8,col);oval(c,14,-16,4,5,wood)
        for(const x of [-21,22]) {
            bevel(c,x-7,-11,14,11,4,"#f8e9dc")
            oval(c,x,-11,7,3,cream);oval(c,x,-11,5,2,"#9b4a25")
        }
        break
    case 106: // Transport pad
        oval(c,0,-1,30,13,ink);oval(c,0,-5,29,12,col);oval(c,0,-6,25,10,ice)
        oval(c,0,-6,22,8,"#193963");oval(c,0,-6,16,6,col);oval(c,0,-6,13,4,ice)
        Landscape.glow(c,0,-23,38,47,"#5cefff",.60)
        for(const x of [-23,23]) {
            box(c,x-4,-35,8,31,3,ink);box(c,x-2,-33,4,22,2,ice)
            box(c,x-5,-38,10,6,2,col)
        }
        for(const i of [-1,0,1]) {
            const x=i*11,y=-32+i*5
            Landscape.polygon(c,ice,[x,y-8,x+4,y,x,y+7,x-4,y])
        }
        break
    case 107: // Bamboo
        for(let i=-1;i<=1;i++) {
            const x=i*12
            line(c,x,0,x*1.35,-88+Math.abs(i)*16,6,col)
            for(let k=1;k<=4;k++) {
                const y=-k*16,a=x*(1+k*.06),b=a+(k%2?17:-17)
                line(c,a-3,y,a+3,y,2,cream)
                Landscape.polygon(c,k%2?"#7eb75b":"#316d52",[a,y,b,y-13,b-2,y-6])
            }
        }
        break
    case 108: // Stone lantern
        box(c,-15,-5,30,7,2,ink);box(c,-8,-27,16,24,3,"#778595")
        box(c,-14,-44,28,21,3,ink);box(c,-11,-41,22,15,2,cream)
        line(c,0,-41,0,-26,2,wood);poly([-22,-42,0,-59,22,-42])
        oval(c,0,-59,4,5,ink);glow(0,-33,34);break
    case 109: case 128:
        line(c,0,-72,0,-4,2,gold)
        if(id===109) {
            oval(c,0,-37,18,24,col)
            for(const x of [-10,0,10])line(c,x,-56,x,-18,1,"#a4ffd69d")
            for(const y of [-61,-16])box(c,-9,y,18,4,2,ink)
            glow(0,-36,31)
        } else {
            oval(c,0,-49,17,14,"#afbefffc")
            box(c,-18,-49,36,6,2,col);poly([-4,-32,7,-32,3,-7,-7,-9])
            oval(c,0,-35,4,4,gold)
        }
        break
    case 110:
        for(const x of [-21,21]) {
            box(c,x-3,-68,7,70,2,col);box(c,x-4,-10,9,13,1,ink)
        }
        box(c,-32,-53,64,5,1,col)
        Landscape.polygon(c,ink,[-38,-75,-24,-71,24,-71,38,-75,32,-64,-32,-64])
        box(c,-32,-64,64,5,1,col);box(c,-5,-63,10,16,1,gold);break
    case 111: case 118: case 124:
        for(const x of [-27,27])box(c,x,-21,5,25,1,wood)
        box(c,-32,-26,64,14,3,col);box(c,-33,-31,66,8,2,cream)
        if(id===118) {
            for(const x of [-16,16]) {
                box(c,x-15,-55,30,20,2,ink);box(c,x-12,-53,24,15,1,"#5697cc")
                line(c,x,-36,x,-30,3,ink)
                for(let i=0;i<3;i++)line(c,x-9,-50+i*4,x+4-i*2,-50+i*4,2,ice)
            }
        }
        if(id===124)for(let x=-28;x<28;x+=9)box(c,x,-23,5,10,1,cream)
        break
    case 112:
        line(c,0,0,-4,-57,8,wood)
        for(let i=0;i<9;i++) {
            const x=Math.sin(4*i)*23,y=-54+Math.cos(4*i)*14
            line(c,-2,-37,x,y,3,wood);oval(c,x,y,14,12,i%2?col:"#ffacbf")
            oval(c,x-4,y-4,6,3,"#fbdde4")
        }
        break
    case 113: case 117: case 123:
        for(const x of [-15,15])box(c,x-3,-12,6,16,1,wood)
        box(c,-23,id===113?-23:-44,46,id===113?21:40,9,ink)
        box(c,-21,id===113?-21:-42,42,id===113?16:36,8,col)
        if(id!==113)for(const x of [-9,9])oval(c,x,-29,2,2,cream)
        box(c,-22,-15,44,12,5,"#5affffff")
        if(id===123) for(const x of [-22,22])box(c,x-5,-24,10,21,4,col)
        break
    case 114:
        box(c,-34,-35,68,35,3,ink);box(c,-31,-32,62,15,3,col)
        for(const x of [-17,17]){oval(c,x,-25,12,6,ink);oval(c,x,-25,4,2,ice)}
        for(let i=0;i<9;i++)box(c,-27+i*6,-7-i%4*2,4,4+i%4*2,1,i%2?gold:ice)
        break
    case 115: case 121:
        if(id===115) {
            box(c,-17,-61,34,62,4,ink)
            for(const y of [-47,-19]){oval(c,0,y,12,12,col);oval(c,0,y,8,8,ink);oval(c,0,y,4,4,ice)}
        } else {
            poly([-17,-44,17,-44,8,-17,13,1,-13,1,-8,-17])
            for(let x=-12;x<=12;x+=8)line(c,x,-41,-x/2,-19,2,gold)
            oval(c,0,-44,18,7,wood);oval(c,0,-45,16,5,cream)
        }
        break
    case 116: case 126:
        oval(c,0,-4,18,7,cream)
        if(id===116) {
            box(c,-9,-26,18,23,4,col);oval(c,0,-26,9,3,cream)
            line(c,2,-26,8,-38,3,gold)
        } else {
            for(const y of [-6,-10,-14]){oval(c,0,y,13,5,wood);oval(c,0,y-2,13,5,gold)}
            box(c,-4,-20,9,5,1,col)
        }
        break
    case 119: case 125: case 130:
        for(let i=-3;i<=3;i++) {
            const x=i*10,y=-39-i*i
            if(i<3)line(c,x,y,x+10,-39-(i+1)*(i+1),2,ink)
            if(id===130)poly([x-5,y,x+5,y,x,y+13])
            else {
                if(id===125)line(c,x-5,y+5,x+5,y+5,3,cream)
                oval(c,x,y+5,3,id===125?7:4,i%2?col:gold);glow(x,y+5,13)
            }
        }
        break
    case 120:
        poly([-34,0,0,-66,34,0]);Landscape.polygon(c,cream,[-21,0,0,-47,21,0])
        Landscape.polygon(c,ink,[-13,0,0,-37,13,0])
        for(const x of [-1,1])line(c,x*32,0,-x*6,-76,3,wood)
        break
    case 122: case 127:
        for(let i=0;i<12;i++){
            const angle=i*Math.PI/6,x=Math.cos(angle),y=Math.sin(angle)
            line(c,x*8,-41+y*8,x*23,-41+y*23,3,i%2?col:gold)
            oval(c,x*29,-41+y*29,2,2,cream)
        }
        if(id===127)box(c,-13,-13,26,14,2,col)
        glow(0,-41,25);break
    case 129:
        box(c,-31,-49,62,51,4,col);box(c,-34,-53,68,6,2,wood)
        box(c,-22,-38,44,38,9,ink);box(c,-17,-10,34,6,3,wood)
        for(const x of [-10,0,10]) {
            Landscape.polygon(c,x?gold:"#ff6834",[x-7,-11,x+1,x?-29:-36,x+7,-11])
        }
        glow(0,-18,43);break
    }
}
// The floor-plane footprint and height of common objects are useful for
// both contact and projected shadows. The hit areas still belong to Studio.
function shadowProfile(kind) {
    if(kind===136)return [63,17,28]
    if(kind===134)return [34,14,26]
    if([3,4,6,36,79,84,87,104,105,107,110].includes(kind))return [34,15,46]
    if([0,1,7,8,9,10,72,77,83,89,90,102,118,124].includes(kind))return [76,19,30]
    if([103,108,109,119,122,127,129].includes(kind))return [23,11,39]
    return [33,12,17]
}
function gardenBench(c,col) {
    for(const x of [-35,35]) {
        material(c,x-3,-42,7,46,2,"#344450")
        line(c,x,-16,x+(x<0?-4:4),4,5,"#283943")
    }
    for(const y of [-42,-30,-18]) {
        bevel(c,-43,y,86,10,2,col)
        line(c,-36,y+6,30,y+7,1,"#5448322c")
        for(const x of [-35,35])oval(c,x,y+5,1.3,1.3,"#e9c983")
    }
    Landscape.polygon(c,tint(col,-.30),[-44,-19,44,-19,47,-8,-47,-8])
    Landscape.polygon(c,tint(col,.18),[-42,-21,42,-21,46,-12,-46,-12])
    material(c,-46,-12,92,6,2,col)
    for(const x of [-39,39]) {
        material(c,x-3,-24,6,16,2,"#445660")
        bevel(c,x-6,-26,12,6,3,"#63737a")
    }
}
function gardenTree(c,col,season) {
    const palette=season===3?["#173e42","#25625b","#438c78","#83bcad","#effbff"]:
        ["#173c3d",tint(col,-.50),col,tint(col,.25),tint(col,.53)]
    material(c,-5,-25,10,27,2,"#805b43")
    for(let i=0;i<4;i++) {
        const y=-13-i*17,w=33-i*5,tip=y-36
        const shape=[-w,y-1,-w*.70,y-8,-w*.88,y-15,0,tip,w*.86,y-12,w*.66,y-7,w,y-1,12,y+4,0,y+2,-12,y+5]
        Landscape.polygon(c,palette[0],shape)
        Landscape.polygon(c,palette[1],[-w+2,y-3,0,tip,w*.48,y-15,w-2,y-3,8,y+1,0,y,-13,y+1])
        Landscape.polygon(c,palette[2],[-w+3,y-6,-w*.6,y-16,0,tip,8,y-17,2,y-9,-9,y-12,-15,y-4])
        Landscape.polygon(c,palette[3],[-w*.70,y-13,0,tip,-2,y-22,-7,y-14])
        if(season===3) {
            Landscape.polygon(c,palette[4],[-w*.65,y-15,0,tip,6,y-22,1,y-20,-4,y-15,-8,y-19,-15,y-14])
            oval(c,-w*.45,y-12,w*.15,2.4,"#c9e7ef")
        }
        Landscape.polygon(c,"#4520394a",[2,tip,w*.86,y-12,w*.66,y-7,w,y-1,12,y+4,2,y-3])
        if(season===3) {
            Landscape.polygon(c,"#a4d5f7ff",[-w+2,y-4,-w*.61,y-8,-10,y-7,-3,y-10,6,y-6,9,y-4,2,y-5,-9,y-3,-14,y-5])
        }
        line(c,7,y-4,w*.63,y-7,1.3,"#53374e44")
    }
}
function gardenLantern(c,col,night) {
    if(night) {
        c.save();c.globalAlpha*=night
        const beam=c.createLinearGradient(0,-55,0,12)
        beam.addColorStop(0,"#91fff7ba");beam.addColorStop(1,"#08ffb054")
        Landscape.polygon(c,beam,[-9,-54,9,-54,47,5,-47,5])
        oval(c,0,3,44,12,"#32ffe690")
        for(const [x,y] of [[-12,-28],[21,-16],[-26,-8],[9,-34],[15,-4]]) {
            oval(c,x,y,1.3,1,"#efffe3a1")
        }
        c.restore()
        Landscape.glow(c,0,5,73,28,"#ffbb58",.62*night)
        Landscape.glow(c,0,-61,56,52,"#ffd479",.82*night)
    }
    oval(c,0,1,14,5,"#283a47");bevel(c,-8,-12,16,13,3,col)
    material(c,-4,-53,8,47,2,col);line(c,-2,-46,-2,-14,1.4,"#a6bcb9")
    for(const y of [-46,-14])bevel(c,-7,y,14,3,1,"#b58a54")
    Landscape.polygon(c,"#213441",[-16,-72,16,-72,11,-46,-11,-46])
    const glass=c.createLinearGradient(-10,-69,10,-49)
    glass.addColorStop(0,night?"#fff6b8":"#daece4");glass.addColorStop(.4,"#ffe397");glass.addColorStop(1,"#b78d49")
    Landscape.polygon(c,glass,[-12,-69,12,-69,8,-49,-8,-49])
    line(c,0,-70,0,-49,2.2,"#4e4b40");oval(c,-5,-61,3,7,"#fffce2")
    Landscape.polygon(c,tint(col,-.35),[-19,-71,0,-85,19,-71])
    Landscape.polygon(c,tint(col,.26),[-19,-71,0,-85,1,-71])
    bevel(c,-18,-73,36,3,1,col);oval(c,0,-85,3,4,"#d9aa65")
}
function item(c,id,paint,turn,night,minutes,edges=0,season=1,mount=0) {
    const col=paints[paint], shadow="#50372a37",edge="#573947"
    if(id>=icons.length) {
        box(c,-21,-38,42,38,7,"#314556")
        box(c,-19,-36,38,34,6,"#7093adc1")
        c.font="bold 24px sans-serif";c.textAlign="center";c.fillStyle="#ffffff"
        c.fillText("?",0,-10)
        return
    }
    if(edges || id===98){surface(c,id,col,edges);return}
    if(id>=69 && id<=71) {rug(c,id,paint,turn);return}
    if((id===3||id===74) && night) {
        Landscape.glow(c,0,3,64,23,"#ffc260",.60*Number(night))
        Landscape.glow(c,0,-28,73,68,"#ffcf69",.76*Number(night))
    }
    if(mount!==1 && id!==48 && !glass(id) && id!==11) {
        const footprint=shadowProfile(id)
        const rx=footprint[0]*(turn%2?.37:.56),ry=footprint[1]*.70
        Landscape.glow(c,3,5,rx+8,ry+5,"#25313d",.46)
        oval(c,1,3,rx,ry*.68,"#55232c32")
    }
    if(turn===1||turn===3)c.scale(.68,1)
    if(turn>=2)c.scale(-1,1)
    if(id>=106 && !glass(id)) return decor(c,id,col,night)
    if(id===105) {
        box(c,-23,-70,46,74,5,"#243144")
        box(c,-21,-68,42,70,4,col)
        box(c,-17,-51,34,48,3,"#213a50")
        for(let i=0;i<3;i++)box(c,-15,-49+i*15,30,13,2,i===0?"#a4edee":"#65a8bc")
        box(c,-2,-51,4,48,0,col)
        box(c,-25,-72,50,6,3,"#314155")
        box(c,-19,-65,38,12,2,"#fdf1c9")
        c.font="bold 14px sans-serif";c.textAlign="center";c.fillStyle="#223948";c.fillText("☎",0,-54)
        box(c,10,-29,5,9,2,"#fce29b")
    } else if(id===102) gardenBench(c,col)
    else if(id===103) gardenLantern(c,col,night)
    else if(id===104) gardenTree(c,col,season)
    else if(id===99) {
        box(c,-20,-12,40,16,6,edge);box(c,-18,-11,36,13,5,col)
        oval(c,0,-12,20,7,"#ffefcc");oval(c,0,-12,16,5,"#784638")
        for(let i=0;i<8;i++)oval(c,-12+i*3.4,-12-2*Math.sin(i*2),3,2,i%2?"#f7b76b":"#ca7e42")
        oval(c,0,-4,3,2,"#fff9ee")
    } else if(id===100) {
        oval(c,0,-4,29,17,edge);oval(c,0,-6,28,16,"#c58351")
        oval(c,0,-9,27,15,"#ffd49c");oval(c,0,-9,24,12,col)
        for(let x=-20;x<=20;x+=5)line(c,x,4-x*x/78,x+1,9-x*x/78,2,"#ffe1a3")
        oval(c,-10,-15,8,3,"#55fff6ed")
    } else if(id===101) {
        oval(c,0,-9,12,12,edge);oval(c,0,-10,11,11,col)
        c.beginPath();c.arc(-12,-19,14,0,1.48);c.strokeStyle="#fff5c8";c.lineWidth=2;c.stroke()
        oval(c,4,-14,3,2,"#aaffffff")
    } else if(id===97) {
        box(c,-22,-48,44,49,6,edge);box(c,-19,-45,38,19,4,col)
        box(c,-14,-39,12,6,2,"#a2ffe4");oval(c,10,-36,4,4,"#ffe2a5")
        box(c,-14,-24,28,18,3,"#232436");box(c,-3,-26,6,7,2,"#ffc879")
        oval(c,0,-8,10,4,"#c2795d");box(c,-7,-15,14,10,3,"#ffefcc")
        oval(c,0,-15,6,2,"#824739")
        for(const x of [-5,4])line(c,x,-52,x+3,-59,2,"#ccffffff")
    } else if(id>=78 && !glass(id))household(c,id,col,edge)
    else if(id===64 || id===65)monitor(c,col,id===64)
    else if(id===66) {
        for(const x of [-27,27]) {
            c.save();c.translate(x,0);c.scale(.87,.86);monitor(c,col,false);c.restore()
        }
        box(c,-18,3,36,7,2,"#f1ebe2")
    } else if(id===73) {
        box(c,-18,-58,30,61,4,edge);box(c,-15,-61,30,61,4,col)
        box(c,-12,-56,24,52,3,"#1e2d49")
        for(const y of [-20,-40]){oval(c,0,y,9,9,"#75dcbc");oval(c,0,y,6,6,col)}
        box(c,-9,-53,18,3,1,"#e0eaf2")
    } else if(id===74) {
        oval(c,-10,0,14,5,col);line(c,-10,-3,-19,-25,4,col);line(c,-19,-25,6,-36,4,col)
        oval(c,-19,-25,4,4,edge)
        Landscape.polygon(c,col,[1,-33,11,-39,24,-29,2,-19]);oval(c,14,-24,7,3,"#ffeda1")
    } else if(id===75) {
        box(c,-33,-9,66,15,7,"#754836")
        for(const x of [-22,22]) {oval(c,x,-6,9,6,col);oval(c,x,-9,8,4,"#8a9639")}
        oval(c,0,-13,15,12,col);oval(c,0,-24,9,4,col);oval(c,0,-28,3,3,edge)
        Landscape.polygon(c,col,[-12,-16,-23,-24,-17,-12,-9,-9])
        oval(c,14,-15,8,7,col);oval(c,15,-15,4,4,"#905a3f")
    } else if(id===13) {
        for(const x of [-14,14]){oval(c,x,-35,7,7,col);oval(c,x,-10,8,9,col)}
        oval(c,0,-12,14,14,col);oval(c,0,-27,18,14,col)
        oval(c,0,-22,9,7,"#ffddac");oval(c,0,-24,4,3,edge)
        for(const x of [-8,8])oval(c,x,-29,2.4,2.4,edge)
        box(c,-10,-15,20,4,2,"#ce4c63")
    } else if(id===22) {
        // A glass globe holds the same crystal used on the Funkenhain board.
        oval(c,0,-4,18,6,"#58465b");box(c,-15,-9,30,7,3,col)
        oval(c,0,-29,22,22,"#7db9d5d9");oval(c,0,-29,20,20,"#733b729d")
        c.save();c.translate(0,-12);Funken.gem(c,0,0,.94);c.restore()
        oval(c,-10,-40,4,6,"#baffffff");oval(c,-5,-46,3,2,"#dcffffff")
    } else if(id===44) {
        // A tabletop castle model shares its silhouette with the game.
        box(c,-25,-7,50,12,4,"#5d4856");box(c,-23,-10,46,8,3,col)
        c.save();c.scale(.66,.66);Funken.castle(c,0,-11,0);c.restore()
    } else if(id===20) {
        // The candle is shared with the treasure table.
        c.save();c.translate(-40,-62);c.scale(.8,.8)
        if(night)Landscape.candleGlow(c,100,100)
        Landscape.candle(c,100,100);c.restore()
    } else if(id===56) {
        // A Dämmerwald star mounted on a ribbon, using the crystal's own face.
        Landscape.polygon(c,"#558ac7",[-16,-52,-5,-54,5,-29,-6,-25])
        Landscape.polygon(c,"#d37070",[5,-54,17,-52,7,-25,-4,-29])
        Landscape.forestStar(c,0,-18,14)
    } else if(id===16) {
        line(c,0,-32,4,-47,6,"#527449")
        for(const k of [-1,1,0]) {
            oval(c,k*12,-17,13,19,col)
            oval(c,k*12,-17,12,17,k?"#baff8c37":"#d6ffb745")
        }
        Landscape.polygon(c,edge,[-16,-19,-9,-28,-5,-19])
        Landscape.polygon(c,edge,[16,-19,9,-28,5,-19])
        Landscape.polygon(c,edge,[-13,-14,-5,-10,0,-13,4,-10,14,-14,8,-5,-7,-5])
    } else if(id===46) {
        line(c,15,-26,24,-51,2,edge)
        material(c,-26,-33,52,36,6,col);bevel(c,-21,-29,42,8,2,"#f7e3bd")
        for(let x=-18;x<=18;x+=6)line(c,x,-27,x,-25,1.1,"#826849")
        box(c,-3,-29,2,8,1,"#e45145")
        for(const x of [-12,12]) {
            oval(c,x,-10,10,10,"#4a3b3d");oval(c,x,-10,8,8,"#a19680")
            const speaker=c.createRadialGradient(x-2,-12,1,x,-10,7)
            speaker.addColorStop(0,"#56626a");speaker.addColorStop(1,"#252c3b")
            oval(c,x,-10,7,7,speaker)
            for(const y of [-13,-10,-7])line(c,x-4,y,x+4,y,1,"#6f7376")
        }
        oval(c,20,-28,2.3,2.3,"#fff9d1")
    } else if(id===63) {
        box(c,-35,-16,70,19,6,edge);box(c,-36,-35,72,34,6,col)
        for(let i=0;i<6;i++) {
            const x=-29+20*(i%3),y=-31+14*Math.floor(i/3)
            box(c,x,y,18,13,2,i===5?"#fcdb87":"#83ab75")
            if(i%2)box(c,x+6,y,5,13,1,"#8acfe8")
            else Landscape.polygon(c,"#436854",[x+3,y+10,x+8,y+1,x+13,y+10])
        }
    } else if(id===36) {
        // A recessed playfield, illuminated marquee and a projecting control deck.
        const shell="#222038", rim="#14142b", cyan="#74fff4", gold="#ffda70"
        box(c,-23,-73,46,79,5,rim)
        box(c,-21,-73,42,76,4,col)
        box(c,-17,-64,34,65,2,shell)
        box(c,-25,-78,50,17,4,rim)
        box(c,-23,-76,46,13,3,col)
        box(c,-21,-74,42,9,2,shell)
        for(const x of [-12,0,12])Landscape.polygon(c,x?cyan:gold,[x-4,-70,x-1,-71,x,-74,x+1,-71,x+4,-70,x+1,-69,x,-66,x-1,-69])
        box(c,-19,-61,38,33,3,rim)
        const sky=c.createLinearGradient(0,-59,0,-31)
        sky.addColorStop(0,"#251454");sky.addColorStop(1,"#9054e2")
        box(c,-17,-59,34,28,4,sky)
        oval(c,5,-45,8,8,"#ff9461")
        for(let i=0;i<3;i++)box(c,-3,-45+i*3,16,1,0,"#ac4caa")
        Landscape.polygon(c,"#362364",[-17,-45,-11,-51,-1,-39,8,-43,12,-49,17,-45,17,-33,-17,-33])
        line(c,-17,-39,17,-39,1,cyan)
        for(const x of [-14,-7,7,14])line(c,x*.43,-39,x,-31,.8,"#e68dff")
        Landscape.polygon(c,cyan,[-6,-33,0,-41,6,-33,0,-35])
        for(const x of [-12,-7,12])box(c,x,-56+(x===-7?3:0),1.6,1.6,0,"#ffffff")
        Landscape.polygon(c,rim,[-22,-31,22,-31,26,-24,26,-17,-26,-17,-26,-24])
        Landscape.polygon(c,col,[-21,-30,21,-30,24,-23,-24,-23])
        box(c,-24,-23,48,2,1,cyan)
        line(c,-12,-26,-12,-34,3,rim);oval(c,-12,-34,4,4,"#fe456b");oval(c,-13,-35,1.3,1.3,"#ffe2ad")
        oval(c,9,-26,3,2,gold);oval(c,16,-28,3,2,"#f94e7e")
        box(c,-7,-15,14,13,2,rim);box(c,-3,-13,6,2,1,gold)
        for(const x of [-1,1])line(c,x*13,-14,x*13,-4,2,col)
        Landscape.glow(c,1,-46,28,25,"#7dafff",.13+.12*night)
    } else if(id===55) {
        box(c,-24,-27,48,22,10,col)
        for(const x of [-16,16])oval(c,x,-9,9,11,col)
        line(c,-18,-16,-6,-16,4,edge);line(c,-12,-22,-12,-10,4,edge)
        oval(c,11,-14,3,3,"#fbdf85");oval(c,17,-20,3,3,"#f37279")
    } else if(id===48) {
        box(c,-28,-48,56,28,5,edge);box(c,-26,-46,52,24,4,"#162937")
        box(c,-21,-48,12,2,1,col)
    } else if(id===49) {
        box(c,-26,-32,52,39,4,edge);box(c,-24,-30,48,34,4,col)
        box(c,-29,-38,58,14,4,"#ffe6c3")
        for(const y of [-20,-8]){box(c,-22,y,44,10,2,"#4434354b");box(c,-5,y+2,10,2,1,"#fff4c0")}
    } else if(id===50) {
        oval(c,0,-13,28,22,edge);oval(c,0,-18,28,21,col);oval(c,0,-22,19,11,"#55fff0e5")
    } else if(id===0||id===8||id===9||id===72) {
        // The near edge is a vertical fascia. The top projects toward the
        // viewer, with a bright chamfer and visible space below the desk.
        material(c,-36,-20,7,29,2,"#665047");material(c,29,-20,7,29,2,"#665047")
        material(c,-44,-18,88,9,2,"#78594c")
        const top=c.createLinearGradient(0,-38,0,-16)
        top.addColorStop(0,tint(col,.32));top.addColorStop(.61,col);top.addColorStop(1,tint(col,-.16))
        Landscape.polygon(c,top,[-39,-38,39,-38,45,-17,-45,-17])
        line(c,-39,-38,39,-38,1.5,"#9dfff1d2")
        line(c,-42,-26,42,-26,.8,"#42806a4e")
        line(c,-45,-17,45,-17,1.5,"#bcffe5bd")
        if(id===8) {
            box(c,-13,-30,26,8,2,"#353d4c");material(c,-4,-34,8,11,2,"#65798b")
            material(c,-26,-66,52,37,4,"#26384c")
            const screen=c.createLinearGradient(0,-63,0,-32)
            screen.addColorStop(0,"#355c7d");screen.addColorStop(1,"#14293b")
            box(c,-23,-63,46,29,2,screen)
            for(let j=0;j<3;j++)box(c,-18,-58+j*6,13+7*j,3,1,j===1?"#f0ca85":"#86cce0")
            Landscape.polygon(c,"#53ffffff",[-22,-62,-6,-62,-15,-35,-22,-35])
            bevel(c,-17,-23,34,8,2,"#cad1d6")
            for(let x=-13;x<15;x+=4)line(c,x,-21,x,-18,1,"#8796a2")
        } else if(id!==72) {
            oval(c,9,-21,10,4,"#85584b");box(c,1,-34,15,12,4,"#fffcf0")
            oval(c,8,-33,7,3,"#fff8e2");oval(c,8,-33,5,2,"#82503f")
            if(id===9) {
                // The espresso machine has a projecting tray, metal face and
                // open brew bay. Its function reads distinctly from a monitor.
                material(c,-34,-63,31,43,4,"#475d66")
                bevel(c,-32,-65,28,11,3,"#b7b9ac")
                box(c,-31,-51,25,24,3,"#203139")
                box(c,-30,-57,10,5,1,"#b5e8d0")
                oval(c,-13,-55,2.1,2.1,"#efb36c");oval(c,-8,-55,1.3,1.3,"#9ae0bf")
                line(c,-21,-48,-21,-41,3,"#cfd9d8");line(c,-15,-48,-15,-41,3,"#cfd9d8")
                bevel(c,-31,-29,26,6,2,"#b7c2b9")
                box(c,-25,-38,12,10,3,"#fff1c8");oval(c,-19,-37,5.5,2.2,"#895438")
                oval(c,-13,-33,2.3,3,"#f7d8a4")
            }
        }
    } else if(id===10) {
        c.save();c.scale(.72,1);household(c,fixtures.bed,col,edge);c.restore()
    } else if(id===1 || id===5) {
        const w=id===1?52:24
        for(const x of [3-w,w-9])box(c,x,-14,6,21,3,edge)
        box(c,-w,-47,2*w,45,9,edge)
        material(c,-w+1,-53,2*w-2,33,8,col)
        const backs=id===1?3:1,part=(2*w-13)/backs
        for(let j=0;j<backs;j++) {
            const x=6-w+part*j
            material(c,x,-48,part-2,22,6,col)
            line(c,x+3,-46,x+part-5,-46,1,"#83fff4e8")
        }
        Landscape.polygon(c,tint(col,-.40),[-w+5,-30,w-5,-30,w-2,-7,2-w,-7])
        for(let j=0;j<backs;j++) {
            const x=6-w+part*j,seat=c.createLinearGradient(0,-31,0,-8)
            seat.addColorStop(0,tint(col,-.12));seat.addColorStop(.5,tint(col,.28));seat.addColorStop(1,tint(col,-.22))
            box(c,x,-32,part-2,23,5,seat)
            line(c,x+3,-10,x+part-5,-10,1.3,"#a9ffe6dd")
        }
        material(c,-w,-9,2*w,12,5,col)
        for(const x of [-w,w-12]) {
            material(c,x,-32,12,29,5,col);oval(c,x+6,-30,6,6,tint(col,.31))
        }
        if(id!==5) {
            c.save();c.translate(16-w,-39);c.rotate(-.16)
            bevel(c,-2,-7,16,18,4,"#f6dfb4");c.restore()
        }
    } else if(id===2||id===4||id===52) {
        material(c,-13,-23,26,25,5,col)
        oval(c,0,-23,16,7,tint(col,.30));oval(c,0,-23,13,4.7,"#4c4438")
        const h=id===4?72:43
        line(c,0,-22,0,-h,5,"#634d36")
        for(let i=-2;i<=2;++i) {
            const y=-h+i*i*4,x=i*9
            line(c,0,-h+16,x,y,3,"#315a40")
            c.save();c.translate(x,y);c.rotate(i*.40)
            const leaf=c.createLinearGradient(-10,-9,10,12)
            leaf.addColorStop(0,"#aad28b");leaf.addColorStop(.34,"#5ba567");leaf.addColorStop(1,"#206450")
            oval(c,0,0,10,16,leaf);line(c,0,-11,0,12,1.1,"#6cdbbc7f");c.restore()
        }
    } else if(id===45) {
        // Two stone basins. Keep the water and highlights legible in the garden at dusk.
        oval(c,1,1,37,14,"#5548304e")
        for(const [y,size] of [[-8,35],[-38,18]]) {
            if(y===-38) {
                material(c,-6,-37,12,30,4,"#ded0b8")
                line(c,-3,-32,-3,-9,1.2,"#f6ead1")
            }
            oval(c,0,y+4,size,size*.38,"#7f7778")
            oval(c,0,y+2,size,size*.38,"#c7b9aa")
            oval(c,0,y,size,size*.38,"#fff2d6")
            oval(c,0,y,size-4,size*.30,"#276d84")
            const water=c.createLinearGradient(0,y-size*.25,0,y+size*.25)
            water.addColorStop(0,"#338399");water.addColorStop(.6,"#69c2cb");water.addColorStop(1,"#a5e8dc")
            oval(c,0,y+2,size-5,size*.26,water)
            for(const scale of [.48,.73]) {
                c.beginPath();c.ellipse(-size*scale,y-size*.20*scale,size*scale*2,size*.40*scale)
                c.strokeStyle="#89d8fff1";c.lineWidth=.9;c.stroke()
            }
        }
        for(const side of [-1,1]) {
            for(const x of [10,16]) {
                c.beginPath();c.moveTo(side*x,-36);c.quadraticCurveTo(side*(x+7),-34,side*(x+7),-8)
                c.lineWidth=3;c.strokeStyle="#b9f4f3";c.stroke()
                oval(c,side*(x+7),-7,4,1.5,"#f0ffff")
            }
            c.beginPath();c.moveTo(0,-38);c.quadraticCurveTo(side*3,-70,side*12,-47)
            c.strokeStyle="#bcfaff";c.lineWidth=2;c.stroke()
            oval(c,side*12,-43,1.4,2.4,"#faffff")
        }
        oval(c,0,-40,5,4,col)
        oval(c,-1,-42,2,1.4,"#fffeeb")
    } else if(id===3) {
        oval(c,0,0,14,5,edge);line(c,0,-1,0,-51,4,edge)
        Landscape.polygon(c,night>.45?"#ffdd82":col,[-11,-68,11,-68,20,-42,-20,-42])
        oval(c,0,-42,20,4,"#fff1c1")
    } else if(id===6) {
        material(c,-36,-78,72,80,5,"#704b40");bevel(c,-35,-82,70,78,4,col)
        box(c,-32,-79,64,72,2,tint(col,-.22))
        for(let k=0;k<3;++k) {
            box(c,-31,-76+24*k,62,20,2,"#40323a")
            material(c,-32,-57+24*k,64,4,1,col)
            for(let j=0;j<8;++j) {
                const h=10+(j*7+k*4)%10
                box(c,-29+j*7.5,-56+24*k-h,6.6,h,1,paints[(j+k+paint)%8])
            }
        }
    } else if(tv(id)||id===12||glass(id)||id===51) {
        box(c,-44,-61,88,58,5,col)
        box(c,-40,-57,80,48,3,id===51?"#fff7e2":tv(id)?"#344161":"#9de0ef")
        if(id!==51) {
            oval(c,20,-43,9,9,"#ffe191")
            Landscape.polygon(c,col,[-40,-9,-18,-40,6,-23,14,-28,40,-9])
        }
        if(glass(id) && id>=131) {
            c.save();c.translate(-40,-57);windowBars(c,id,80,49,col);c.restore()
        } else if(glass(id)&&id!==67) {
            for(let x=id===68?-20:0;x<40;x+=id===68?20:40)line(c,x,-57,x,-8,3,col)
            line(c,-40,-32,40,-32,3,col)
            if(id===68)line(c,-40,-46,40,-46,3,col)
        }
        if(tv(id))box(c,-14,-4,28,6,2,"#282b40")
    } else if(id===11) {
        oval(c,0,-39,24,24,col);oval(c,0,-39,20,20,"#fffae9")
        for(const [a,d] of [[minutes/60,15],[minutes/720,11]])
            line(c,0,-39,Math.sin(a*6.283)*d,-39-Math.cos(a*6.283)*d,3,"#303449")
    } else {
        box(c,-21,-9,42,13,5,col);oval(c,0,-9,21,6,"#74fff1de")
        line(c,-15,-5,15,-5,2,"#50ffffff")
    }
}
// The scenery is split between two cached canvases. Moving the camera only translates them.
function valley(c,w,h,sun,season,weather,seed) {
    const r=Landscape.randomFor(seed),cloud=weather>0,light=sun.light,phase=(sun.x+1)/2
    const dusk=Math.min(1,Math.max(0,(.18-Math.min(phase,1-phase))*6))
    const sky=c.createLinearGradient(0,0,0,h*.68)
    sky.addColorStop(0,cloud?"#728fa7":"#64b3db");sky.addColorStop(.95,cloud?"#c5ced4":"#ffe6c4")
    c.fillStyle=sky;c.fillRect(0,0,w,h)
    c.save();c.globalAlpha=dusk*.66;c.fillStyle="#f8a375";c.fillRect(0,0,w,h)
    c.globalAlpha=1-light;c.fillStyle="#182345";c.fillRect(0,0,w,h)
    for(let i=0;i<80;i++)oval(c,r()*w,r()*h*.56,1,1,"#fff9d6")
    c.restore()
    const size=Math.min(w,h)
    Landscape.skyLights(c,sun,w*.5,w*.42,h*.32,h*.21,size*.044)
    const hue=Landscape.tintMix("#3b4563",cloud?"#bacbd6":"#ecf6f7",light)
    for(let i=0;i<(cloud?17:5);i++){
        const x=r()*w,y=h*(.04+r()*.34),s=(.035+r()*.063)*size
        oval(c,x,y,1.8*s,.24*s,hue);oval(c,x-s*.3,y-.21*s,.8*s,.42*s,hue)
        oval(c,x+s*.54,y-.12*s,.6*s,.34*s,hue)
    }
    for(let k=0;k<3;k++){
        const ridge=[-1,h*.68],rise=(.31+k*.12)*h
        for(let i=0;i<=26;i++){
            const x=i*w/26, y=rise+Math.sin(i*.68+k)*h*.055+r()*h*.085
            ridge.push(x,y)
        }
        ridge.push(w,h*.69)
        const haze=c.createLinearGradient(0,rise-h*.12,0,h*.69)
        haze.addColorStop(0,["#a5bac4","#7699aa","#567e88"][k]);haze.addColorStop(1,["#718f9e","#476d80","#2a5061"][k])
        Landscape.polygon(c,haze,ridge)
        if(k===0)for(let i=4;i<ridge.length-3;i+=2){
            const x=ridge[i],y=ridge[i+1]
            if(y<ridge[i-1] && y<ridge[i+3])Landscape.polygon(c,"#deebf5",
                [x-w*.024,(y+ridge[i-1])*.5,x,y,x+w*.023,(y+ridge[i+3])*.5,x+1,y+6,x-5,y+10])
        }
    }
    const lake=c.createLinearGradient(0,h*.65,0,h)
    lake.addColorStop(0,"#91cccf");lake.addColorStop(1,"#367387")
    c.fillStyle=lake;c.fillRect(0,h*.65,w,h*.35)
    for(let i=0;i<110;i++){
        const x=w*r(),y=h*(.66+r()*.3)
        line(c,x,y,x+4+r()*32,y,1+r()*1.5,"#5bebffe5")
    }
    const mist=c.createLinearGradient(0,h*.15,0,h*.39)
    mist.addColorStop(0,"#000d173f");mist.addColorStop(1,"#0d173f")
    c.save();c.globalAlpha=(1-light)*.68;c.fillStyle=mist;c.fillRect(0,0,w,h);c.restore()
}
function treePalette(season,light) {
    const shade=["#132136","#162d47","#1e4057","#365672","#5c7087"]
    const leaves=[["#264957","#306666","#578b75","#87af77","#d1dc8e"],["#143f46","#195852","#24796e","#50a38a","#85c293"],
        ["#633f4a","#8d5144","#b56842","#de9245","#ffc165"],["#32455e","#40627e","#7796ad","#b5d7e3","#f6ffff"]][season]
    return shade.map((color,i)=>Landscape.tintMix(color,leaves[i],light))
}
function grove(c,w,h,season,light,seed) {
    const r=Landscape.randomFor(seed), tones=treePalette(season,light)
    for(let k=0;k<2;k++){
        const points=[0,h]
        for(let j=0;j<=32;j++){
            const f=j/32,y=h*(.83+k*.12+.045*Math.sin(f*5+k)-.2*Math.pow(2*f-1,4))
            points.push(f*w,y)
        }
        points.push(w,h);Landscape.polygon(c,tones[2-k],points)
        for(let j=0;j<32;j++){
            const f=j/32,size=Math.min(w,h)*(.04+.09*r()+.18*Math.pow(2*f-1,4))*(k?.97:.66)
            const draw=(j+seed)%3===0 ? Landscape.broadleaf : Landscape.pine
            draw(c,points[2+j*2]+.012*w,points[3+j*2]+9,size,tones)
        }
    }
}
function horizon(c,sun,season,weather,seed) {
    const r=Landscape.randomFor(seed),clouds=weather>0,light=sun.light,phase=(sun.x+1)/2
    const blue=Math.max(0,Math.min(1,(Math.min(phase,1-phase)-.02)*7))
    function skyColor(night,dusk,day) {
        const c=day.map((v,i)=>Math.round(night[i]*(1-light)+light*(dusk[i]*(1-blue)+v*blue)))
        return "rgb("+c.join(",")+")"
    }
    const sky=c.createLinearGradient(0,0,0,50)
    sky.addColorStop(0,skyColor([27,33,76],[145,105,153],clouds?[100,121,149]:[94,187,238]))
    sky.addColorStop(1,skyColor([128,107,162],[255,172,99],clouds?[206,211,218]:[255,234,186]))
    c.fillStyle=sky;c.fillRect(0,0,104,50)
    c.save();c.globalAlpha=1-light
    for(let i=0;i<16;++i)oval(c,r()*104,r()*26,.7,.7,"#fbf2da")
    c.restore()
    Landscape.skyLights(c,sun,52,32,34,23,6)
    const color=Landscape.tintMix("#626588",clouds?"#e3e3ed":"#fff7e7",light)
    c.save();c.globalAlpha=.56+light*(clouds?.23:.12)
    for(let i=0;i<(clouds?8:2);++i) {
        const a=r()*103,b=6+r()*14
        oval(c,a,b,13,3,color);oval(c,a-3,b-3,6,4,color)
    }
    c.restore()
    const peak=Landscape.tintMix("#3a3b66","#698799",light)
    for(let i=0;i<5;++i){
        const a=i*24, top=19+13*r()
        Landscape.polygon(c,peak,[a-26,45,a,top,a+27,45])
        Landscape.polygon(c,"#b2f3ffff",[a-7,top+7,a,top,a+8,top+7,a+2,top+5,a-2,top+7])
    }
    if(seed%3===0) {
        c.save(); c.translate(0,16)
        const buildings=["#99b3bd","#7898a2","#537988"]
        const city=["#574e75","#39365c","#232746"].map((tone,i)=>Landscape.tintMix(tone,buildings[i],light))
        Landscape.skyline(c,104,64,seed,city,1-light)
        c.restore()
    }
    box(c,0,38,104,12,0,Landscape.tintMix("#474d7c","#60aecb",light))
    for(let i=0;i<17;i++)box(c,r()*100,39+r()*8,r()*12,1,1,"#63fffbd8")
}
function trees(c,season,light,seed) {
    const r=Landscape.randomFor(seed), tones=treePalette(season,light)
    for(let i=0;i<14;i++){
        const x=i*9+1,h=10+r()*9+(i<4||i>9?r()*13:0)
        const draw=i%3===0 ? Landscape.broadleaf : Landscape.pine
        draw(c,x,48,h,tones)
    }
    box(c,0,47,120,4,0,Landscape.tintMix("#1c2644",season===3?"#fffffe":"#428564",light))
}
function defaultLook(identity) {
    const random=Landscape.randomFor(Landscape.seedFor(identity,"office"))
    return [Math.floor(random()*skins.length), Math.floor(random()*12),
            Math.floor(random()*paints.length), Math.floor(random()*paints.length), 0]
}
// The profile portrait supplies the hair. The second appearance slot
// selects the jacket cut, independent of the chosen colours and headwear.
function coatCut(look) { return look[1] }
// The profile portrait is drawn between this coat and its raised collar.
// All coordinates are relative to the figure's feet.
function officeBody(c,look,sitting,phase,heading=2,reach=13,coatOnly=false) {
    const dark="#3c3543", cloth=paints[look[3]]||paints[0]
    const trim=paints[look[2]]||"#e6c997", glove=skins[look[0]]||skins[0]
    const style=coatCut(look)
    function fabric(x,y,xx,yy,base) {
        const g=c.createLinearGradient(x,y,xx,yy)
        g.addColorStop(0,tint(base,-.43));g.addColorStop(.24,tint(base,.23))
        g.addColorStop(.57,base);g.addColorStop(1,tint(base,-.46))
        return g
    }
    function shape(draw,fill,edge) {
        c.beginPath();draw();c.closePath();c.fillStyle=fill;c.fill()
        if(edge){c.strokeStyle=edge;c.lineWidth=.8;c.stroke()}
    }
    function sleeve(x,y,xx,yy,w,color) {
        const dx=xx-x,dy=yy-y,len=Math.hypot(dx,dy)||1,nx=dy/len,ny=-dx/len
        shape(()=>{
            c.moveTo(x+nx*w*.55,y+ny*w*.55)
            c.quadraticCurveTo((x+xx)/2+nx*w*.65,(y+yy)/2+ny*w*.65,xx+nx*w*.38,yy+ny*w*.38)
            c.lineTo(xx-nx*w*.38,yy-ny*w*.38)
            c.quadraticCurveTo((x+xx)/2-nx*w*.6,(y+yy)/2-ny*w*.6,x-nx*w*.55,y-ny*w*.55)
        },fabric(x+nx*w,y+ny*w,x-nx*w,y-ny*w,color),dark)
    }
    c.save();if(sitting)c.translate(0,-8)
    const walking=!sitting && phase>=0, dx=Math.cos(heading*Math.PI/4),dy=Math.sin(heading*Math.PI/4)
    const legs=[-1,1].map(side=>{
        // One foot sweeps backward against the floor while the other lifts
        // and swings forward. Offset their cycles by half a stride.
        const cycle=(phase/(2*Math.PI)+(side===1?.5:0))%1
        const airborne=walking && cycle>=.5
        const swing=airborne?(cycle-.5)*2*Math.PI:0
        const advance=!walking?0:reach*(airborne?-Math.cos(swing):1-4*cycle)
        const lift=airborne?Math.sin(swing)*5:0
        const depth=walking?dy*advance*.43+side*dx*2.5:0
        const ankle=side*(sitting?10:6)+dx*advance
        return {side,advance,lift,depth,ankle}
    })
    legs.sort((a,b)=>a.depth-b.depth)
    if(!sitting && !coatOnly)for(const {side,ankle,depth,lift} of legs) {
        const toe=ankle+(walking?dx*2:side*1.5)
        oval(c,toe,depth-.5,5,2.2,lift>1?"#232b3037":"#57323b43")
    }
    if(!coatOnly)for(const leg of legs) {
        const {side,depth,lift,ankle}=leg
        const hip=side*5, knee=(hip+ankle)*.5+(walking?dx*lift*.4:0)
        const kneeY=(sitting?-12:-10)+depth*.48-lift*.55, footY=-2+depth-lift
        sleeve(hip,-19,knee,kneeY,6,"#505261")
        sleeve(knee,kneeY,ankle,footY-1,5.5,"#76523e")
        line(c,knee-2.5,kneeY,knee+2.5,kneeY,1.3,trim)
        const toe=ankle+(walking?dx*2:side*1.5)
        oval(c,toe,footY,4.7,2.4,dark)
        oval(c,toe,footY-.8,4.2,1.9,"#a07c60")
    }
    for(const {side:d,advance} of legs) {
        const sx=d*(style===2?14:11),ex=d*14-dx*advance*.24,ey=-26-dy*advance*.15
        const hx=d*14-dx*advance*.46,hy=-18-dy*advance*.36-Math.abs(advance)*.12
        sleeve(sx,-36,ex,ey,7,cloth);sleeve(ex,ey,hx,hy,6,cloth)
        line(c,hx-2.2,hy-1,hx+2.2,hy-1,1.5,trim)
        if(!coatOnly){oval(c,hx,hy+2,2.7,3.8,dark);oval(c,hx-.5,hy+1.5,2.1,3,glove)}
    }
    if(style===0)for(const d of [-1,1]) {
        c.save();c.scale(d,1)
        shape(()=>{c.moveTo(1,-29);c.quadraticCurveTo(11,-29,11,-22)
            c.quadraticCurveTo(12,-17,15,-14);c.quadraticCurveTo(8,-12,2,-16)
            c.lineTo(0,-23)},cloth,dark)
        c.restore()
    }
    const w=style===2?15:style===1?10:12, waist=style===1?8:11
    shape(()=>{c.moveTo(-7,-41);c.quadraticCurveTo(-w,-41,-w,-35)
        c.quadraticCurveTo(-w+1,-28,-waist,-22);c.lineTo(-waist-1,-18)
        c.quadraticCurveTo(0,-16,waist+1,-18);c.lineTo(waist,-22)
        c.quadraticCurveTo(w-1,-28,w,-35);c.quadraticCurveTo(w,-41,7,-41)
    },fabric(-w,-31,w,-29,cloth),dark)
    // A small shoulder seam and edge-lit hem make the coat readable even
    // when the figure is scaled to the office overview.
    for(const d of [-1,1])line(c,d*(w-3),-35,d*(w-4),-30,1.1,tint(cloth,.34))
    if(style===3) {
        Landscape.polygon(c,trim,[-11,-32,0,-28,11,-32,11,-26,0,-23,-11,-26])
        line(c,-10,-20,10,-20,2,trim)
    } else if(style===4 || style===5) {
        Landscape.polygon(c,cloth,[-11,-30,10,-30,style===4?17:12,-10,-15,-10])
        line(c,-14,-12,14,-12,3,trim)
        line(c,-9,-34,6,-21,3,trim)
        line(c,-12,-23,12,-23,4,style===4?dark:trim)
        if(style===5)for(let y=-29;y<=-15;y+=6)oval(c,4,y,1.5,1.5,"#fbdc87")
    } else if(style===6) {
        for(const d of [-1,1])line(c,d*7,-35,d*6,-23,4,trim)
        c.fillStyle=trim;c.fillRect(-8,-28,16,11);line(c,-5,-25,5,-25,1.5,dark)
    } else if(style===7 || style===8) {
        for(let y=-31;y<-18;y+=5)line(c,-11,y,11,y,style===7?2:4,trim)
        if(style===8)for(const d of [-1,1])line(c,5*d,-34,5*d,-18,2,cloth)
    } else if(style===9) {
        Landscape.polygon(c,trim,[-16,-37,16,-37,21,-24,0,-14,-21,-24])
        Landscape.polygon(c,cloth,[-17,-32,0,-24,17,-32,19,-28,0,-19,-19,-28])
    } else if(style===10) {
        line(c,-12,-27,12,-27,3,trim);line(c,-12,-22,12,-22,3,trim)
        line(c,0,-38,0,-18,1.8,dark)
        for(const d of [-1,1])oval(c,13*d,-32,6,4,trim)
    } else if(style===11) {
        Landscape.polygon(c,trim,[-11,-35,0,-24,11,-35,9,-30,0,-19,-9,-30])
        for(const d of [-1,1])line(c,5*d,-29,5*d,-24,1.4,"#fff")
        line(c,-6,-20,6,-20,2,trim)
    } else if(style===1) {
        Landscape.polygon(c,"#e4d3bc",[-7,-39,0,-28,7,-39,3,-33,0,-31,-3,-33])
        for(const y of [-27,-23,-19])oval(c,1.7,y,.9,.9,trim)
    } else {
        Landscape.polygon(c,dark,[-8,-39,0,-30,8,-39,3,-23,0,-19,-3,-23])
        line(c,0,-30,0,-19,1,trim)
        if(style===2)for(const y of [-32,-28,-24])line(c,5,y,11,y-1,1,dark)
        else {line(c,-10,-21,10,-21,2,dark);oval(c,0,-21,1.7,1.7,trim)}
    }
    c.restore()
}
function officeCollar(c,look,sitting) {
    c.save();if(sitting)c.translate(0,-8)
    const cloth=paints[look[3]]||paints[0], trim=paints[look[2]]||"#e6c997"
    const style=coatCut(look)
    for(const d of [-1,1]) {
        c.save();c.scale(d,1);c.beginPath()
        c.moveTo(13,-44);c.quadraticCurveTo(13,-39,8,-37)
        c.quadraticCurveTo(4,-34,0,-34);c.quadraticCurveTo(2,-38,7,-40)
        c.quadraticCurveTo(10,-43,13,-44);c.closePath()
        c.fillStyle=style===1?"#e4cdb4":cloth;c.fill()
        c.strokeStyle=style===1?"#645a66":trim;c.lineWidth=.8;c.stroke();c.restore()
    }
    c.restore()
}
function officeHeadset(c,front) {
    c.save()
    if(front) {
        for(const x of [-21,21]) {
            oval(c,x,-53,4,7,"#39384c");oval(c,x,-53,2.5,5,"#91b7bf")
        }
    } else {
        c.beginPath();c.moveTo(-22,-55);c.quadraticCurveTo(-29,-79,0,-75)
        c.quadraticCurveTo(29,-79,22,-55);c.strokeStyle="#39384c";c.lineWidth=3;c.stroke()
    }
    c.restore()
}
// Small paper-cut silhouettes. The scene graph moves the cached figure.
function pet(c,kind,asleep,season,phase=-1) {
    const ink="#382f40", white="#fff3dc", pink="#ff9881"
    const coat=["", "#ea923f","#bb703e","#efe4de","#75ad66","#e76d2d","#ffd15f",
                "#384660","#f0eee3","#49bcb4","#8bc959","#a27555"][kind]
    const ears=kind===1 || kind===5, bird=[6,7,9].includes(kind)
    const dark=kind===8 || kind===7 ? "#342d40" : "#853e31"
    function disc(x,y,w,h,fill) {
        oval(c,x,y,w+1.1,h+1.1,ink)
        const fur=c.createLinearGradient(x-w,y-h,x+w,y+h)
        fur.addColorStop(0,tint(fill,.28));fur.addColorStop(.43,fill);fur.addColorStop(1,tint(fill,-.20))
        oval(c,x,y,w,h,fur)
    }
    c.lineCap="round"
    if(asleep){c.translate(0,3);c.scale(1,.75)}
    if(ears || kind===2) {
        for(const [color,w] of [[ink,10],[coat,7]]) {
            c.beginPath();c.moveTo(-7,-6);c.quadraticCurveTo(-27,-3,-23,-21)
            c.strokeStyle=color;c.lineWidth=w;c.stroke()
        }
        if(kind!==1)oval(c,-23,-20,3.8,4,white)
    }
    if(kind===3)disc(-18,-10,5,5,white)
    if(kind===11)for(let i=0;i<10;i++) {
        const a=i/9*3.5+2.9
        Landscape.polygon(c,ink,[-6,-10,-7+17*Math.cos(a),-10+16*Math.sin(a),-7+21*Math.cos(a+.19),-10+21*Math.sin(a+.19)])
    }
    disc(-3,-11,14,11,kind===4?"#327565":coat)
    if(kind===4)for(let i=0;i<3;i++)oval(c,-12+i*6,-15+Math.abs(1-i)*3,2,3,"#b5d77f")
    if(kind===9)oval(c,-10,-13,6,8,"#5476b7")
    for(const x of [-10,5]) {
        const gait=asleep || phase<0 ? 0 : phase+(x<0?0:Math.PI)
        const moving=!asleep && phase>=0
        const stride=moving && kind!==3 && kind!==10 ? Math.cos(gait)*(kind===4?1.5:3.5) : 0
        const lift=!moving ? 0 : kind===3 || kind===10 ? 1.5*Math.sin(phase/2) : Math.max(0,Math.sin(gait))*2.5
        disc(x+stride,-2-lift,4,2.1,bird?"#ffb35a":white)
    }
    c.translate(bird?0:6,kind===4 || kind===11?7:asleep?6:0)
    if(ears)for(const d of [-1,1]) {
        Landscape.polygon(c,ink,[d*14,-21,d*13,-37,d*1,-30])
        Landscape.polygon(c,coat,[d*12,-21,d*11,-33,d*1,-26])
        Landscape.polygon(c,pink,[d*10,-24,d*10,-31,d*5,-26])
    }
    if(kind===3)for(const d of [-1,1]) {disc(d*7,-32,4,10,white);oval(c,d*7,-33,2,7,pink)}
    if(kind===8 || kind===10)for(const d of [-1,1])disc(d*9,-28,5,5,kind===8?ink:coat)
    if(kind===9)Landscape.polygon(c,"#e46049",[-7,-26,-9,-38,3,-29])
    disc(0,-20,13,11,kind===11?"#edbe89":coat)
    if(kind===1)for(const x of [-5,0,5])line(c,x,-29,x,-26,2,"#ac5328")
    if(kind===2)for(const d of [-1,1])disc(d*12,-21,4,8,dark)
    if(kind===7 || kind===9 || kind===5)for(const d of [-1,1])oval(c,d*5,-18,6.6,7.8,white)
    if(kind===8)for(const d of [-1,1])oval(c,d*6,-20,5,5,ink)
    if(!bird)oval(c,0,-15,7,4.7,white)
    for(const d of [-1,1]){
        const x=d*5.7
        if(asleep)line(c,x-2,-20,x+2,-20,1.9,kind===8?white:ink)
        else {oval(c,x,-20,2,2.7,ink);oval(c,x+.6,-21,1,1,"white")}
        if(kind!==8)oval(c,d*9,-16,2,1.2,pink)
    }
    if(bird)Landscape.polygon(c,"#f99232",[-4,-17,0,-13,4,-17,0,-19])
    else {oval(c,0,-16,2.4,1.6,kind===3?pink:ink);line(c,0,-15,0,-13,1.3,ink)}
    if(!asleep && !bird && kind!==4) {
        const scarf=["#5baf87","#369cc4","#df7d43","#d45362"][season]
        line(c,-7,-9,6,-9,3,scarf);oval(c,-1,-7,2,2,"#ffda78")
    }
}
