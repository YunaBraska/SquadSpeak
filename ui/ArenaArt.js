.pragma library
.import "ArcadeScenery.js" as Art

// Build static scenery once from the same floor plan as the radar. All solids
// sit above head height or over solid cells, leaving the firing lanes free.
function build({n,wing,gates,rows,edge},indoor) {
    if(wing<0 || !n)return []
    const mid=n/2, groups=[], tau=Math.PI*2
    let mesh
    function at(x,y,r,limit) {
        mesh={x,y,r,limit,faces:[],light:null}
        groups.push(mesh)
    }
    function face(ink,points) {
        if(mesh.across)points=points.map(v=>[v[1],v[0],v[2]])
        let x=0,y=0,base=Infinity,top=-Infinity
        for(const v of points){
            x+=v[0];y+=v[1];base=Math.min(base,v[2]);top=Math.max(top,v[2])
        }
        x/=points.length;y/=points.length
        let radius=0
        for(const v of points)radius=Math.max(radius,Math.hypot(v[0]-x,v[1]-y))
        mesh.faces.push({ink,x,y,points,radius,base,top,depth:0})
    }
    function circle(x,y,z,r,i,count,tilt) {
        const a=tau*i/count
        return [x+r*Math.cos(a),y+r*Math.sin(a),z+tilt*Math.cos(a)]
    }
    // A circular profile can flare out, taper or end at a single point.
    function belt(x,y,z,r,top,end,inks,steps,tilt=0) {
        for(let i=0;i<steps;i++) {
            const points=[circle(x,y,z,r,i,steps,tilt),circle(x,y,z,r,i+1,steps,tilt)]
            points.push(circle(x,y,top,end,i+1,steps,tilt))
            if(end)points.push(circle(x,y,top,end,i,steps,tilt))
            face(inks[i%inks.length],points)
        }
    }
    function ring(x,y,z,r,w,ink,tilt=0) {
        belt(x,y,z,r,z,r-w,[ink],16,tilt)
    }
    if(indoor) {
        const center=Math.floor(mid)
        const radius=edge-.82
        for(const cross of [false,true])for(const side of [-1,1]) {
            const wall=center+side*edge
            const open=i=>(cross?rows[i][wall]:rows[wall][i])==="."
            for(let i=center-edge+1;i<center+edge;){
                if(!open(i)){++i;continue}
                const first=i
                while(i<center+edge && open(i))++i
                const y=wall+.5-side*.5
                const light=indoor[cross ? (side<0 ? 3 : 4) : (side<0 ? 1 : 2)]
                beam((first+i)*.5,y,(i-first)*.5,cross,light,true)
                // Light the threshold and point toward the matching wing.
                // Keep the marker inside the door so it cannot draw over a wall.
                const t=-side
                face("#0a1c24",[[-.78,0,0],[.78,0,0],[.78,t*.78,0],[-.78,t*.78,0]])
                face(light,[[-.76,t*.04,0],[.76,t*.04,0],[.76,t*.1,0],[-.76,t*.1,0]])
                face(light,[[0,t*.19,0],[.47,t*.57,0],[.47,t*.76,0],[0,t*.45,0],[-.47,t*.76,0],[-.47,t*.57,0]])
            }
        }
        // The last row of each production line has a gantry. The structures
        // follow the actual islands, including the staggered end of each vault.
        for (const cold of [true,false]) {
            const row=cold ? wing-3 : n-wing+2
            for(let x=2;x<n-2;){
                if(rows[row][x]!=="1"){++x;continue}
                const left=x
                while(rows[row][x]==="1")++x
                const y=cold ? row+1.4 : row-.5
                at((left+x)*.5,y,1.8,8)
                if(cold) {
                    for(let i=-2;i<=2;++i){
                        const dx=i*.45, tip=1.09+Math.abs(i)*.114
                        belt(dx,0,1.64,.246,tip,0,["#357ea1","#8cd5ec","#c7ffff","#4894cd"],4)
                    }
                    face("#bdfaff",[[-1.3,-.25,1.64],[1.3,-.25,1.64],[1.3,.25,1.64],[-1.3,.25,1.64]])
                } else {
                    face("#231a22",[[-1.6,-.18,1.55],[1.6,-.18,1.55],[1.6,.18,1.55],[-1.6,.18,1.55]])
                    for(const z of [-.18,.18]){
                        face("#8a4826",[[-1.6,z,1.55],[1.6,z,1.55],[1.6,z,1.72],[-1.6,z,1.72]])
                        face("#ffbe46",[[-1.6,z,1.55],[1.6,z,1.55],[1.6,z,1.58],[-1.6,z,1.58]])
                    }
                    belt(0,0,1.57,.32,1.32,.21,["#282230","#e48824","#543024"],6)
                    for(const sign of [-1,1]){
                        const u=sign*.12,d=sign*.32
                        face("#e8a34a",[[u,0,1.4],[d,0,1.24],[d,0,1.08],[u,0,1.02],[sign*.19,0,1.18]])
                    }
                }
            }
        }
        // Locate real centre islands on the map rather than reconstructing
        // their seeded positions. Canopies and cables never occupy a lane.
        for(let y=wing+2;y<n-wing-2;y++)for(let x=6;x<center-edge-1;x++) {
            if(rows[y][x]==="3" && rows[y][x+1]==="3" && rows[y-1][x]==="3" && rows[y+1][x]==="3") {
                at(x+.5,y+.5,2.4,15)
                belt(0,0,.76,.66,1.54,.21,["#1b443e","#337965","#84b269"],7)
                for(let i=0;i<11;i++) {
                    const a=i*tau/11, dx=Math.cos(a),dy=Math.sin(a)
                    const r=1.5+.22*(i%4), h=1.17-(i%3)*.14
                    const tip=[r*dx,r*dy,h], base=[0,0,1.46]
                    const top=[dx,dy,1.65], p=[dx-dy*.48,dy+dx*.48,1.44], q=[dx+dy*.48,dy-dx*.48,1.44]
                    face(i%3?"#499751":"#92bc53",[base,p,tip,top])
                    face(i%3?"#15594c":"#30763e",[base,top,tip,q])
                    if(i%2)belt(dx*1.4,dy*1.4,1.24,.11,.866,0,["#f98b42","#f8cf56"],4)
                }
                mesh.light=[1.49,1.15,"#5ef383"]
            }
            const east=n-1-x
            if(rows[y][east+1]==="3" && rows[y][east]==="." &&
                rows[y-1][east-1]==="3" && rows[y+1][east-1]==="3") {
                at(east+.5,y+.5,2,15)
                for(const sign of [-1,1]) {
                    belt(0,sign,.76,.38,1.65,.23,["#451e4b","#8c5363","#c78574"],6)
                    for(let i=0;i<3;i++)belt(0,sign,.93+i*.245,.46,1.05+i*.245,.34,["#8769cf","#c7a2ff"],6)
                    face("#110c2c",[[-.12,sign,1.57],[.12,sign,1.57],[.12,0,1.18],[-.12,0,1.18]])
                    face("#cfadff",[[-.04,sign,1.56],[.04,sign,1.56],[.04,0,1.17],[-.04,0,1.17]])
                }
                belt(0,0,1.34,.4,1.09,.22,["#7651a3","#a37cee","#dac7ff"],6)
                belt(0,0,1.09,.22,.93,0,["#fcf2ff","#dac7ff"],6)
                mesh.light=[1.14,1.35,"#9953ff"]
            }
        }
        at(mid,mid,radius+.8,radius*2.35)
        const iron=["#2a4145","#516868","#0f2931"]
        belt(0,0,1.66,radius+.3,1.24,radius,iron,16)
        belt(0,0,1.24,radius,1.24,radius-.58,["#071318"],16)
        belt(0,0,1.24,radius-.58,1.66,radius-.7,iron,16)
        belt(0,0,1.29,radius-.66,1.38,radius-.7,["#33c2c2","#cffff2","#9cffec","#102229"],16)
        belt(0,0,1.51,radius-.71,1.56,radius-.72,["#f59d43","#673b26"],16)
        ring(0,0,1.234,radius-.06,.065,"#ffb251")
        ring(0,0,1.23,radius-.41,.09,"#8effec")
        for(let i=0;i<8;i++) {
            const f=(j,r,h)=>circle(0,0,h,r,j,48,0)
            const a=i*6
            face("#20343a",[f(a-.7,radius+.4,1.69),f(a+.7,radius+.4,1.69),f(a+.7,radius-.04,1.14),f(a-.7,radius-.04,1.14)])
            face("#112328",[f(a-.7,radius-.04,1.14),f(a+.7,radius-.04,1.14),f(a+.7,radius-.6,1.14),f(a-.7,radius-.6,1.14)])
            face("#e69141",[f(a-.4,radius-.04,1.135),f(a+.4,radius-.04,1.135),f(a+.4,radius-.39,1.135),f(a-.4,radius-.39,1.135)])
        }
        // Sling a narrow power bus under the reactor at each diagonal.
        for(let i=3;i<24;i+=6) {
            const lug=(j,r,z)=>circle(0,0,z,r,j,24,0)
            face("#09151c",[lug(i-.5,radius-.73,1.67),lug(i+.5,radius-.73,1.67),
                           lug(i+.5,radius-.69,1.21),lug(i-.5,radius-.69,1.21)])
            for(const r of [1.32,1.41,1.5])
                face("#ffa14d",[lug(i-.26,radius-.76,r),lug(i+.26,radius-.76,r),
                               lug(i+.26,radius-.76,r+.035),lug(i-.26,radius-.76,r+.035)])
        }
        // The painted landing circle stays on the floor when a scout walks underneath.
        ring(0,0,0,radius-.05,.14,"#81101b20")
        ring(0,0,.001,radius-.25,.038,"#c4ffca76")
        ring(0,0,.001,radius-.38,.044,"#9f63dbca")
        for(let i=0;i<16;++i) {
            const tick=(j,r)=>circle(0,0,.002,r,j,64,0)
            face(i%4===0?"#dbefac46":"#879fada8",[tick(i*4,radius-.52),tick(i*4+.5,radius-.52),
                    tick(i*4+.8,radius-.8),tick(i*4+.3,radius-.8)])
        }
    } else {
        at(mid,mid,2.1,n)
        const pink=["#ff78ae","#ff3277","#aa1c74","#ff438b"]
        belt(0,0,1.81,.61,2.4,.33,["#fff6bb","#ffd0ad","#ff8a9e","#ff5e8b"],8)
        belt(0,0,2.4,.33,2.4,0,["#ffdacd"],8)
        belt(0,0,1.81,.61,.99,0,pink,8)
        ring(0,0,1.68,1.28,.07,"#fff4c2",.45)
        ring(0,0,1.68,1.49,.045,"#fa6aa4",.54)
        ring(0,0,1.81,1.27,.046,"#46efff",-.51)
        ring(0,0,0,1.46,.06,"#a8fe568f")
        mesh.light=[1.78,1.65,"#ff4186"]
        // A ringed planet in the elevated observatory.
        at(mid,wing*.5,2.6,wing+6)
        const hues=["#155681","#187da7","#4ebdc5","#fff7c0","#ffab6d","#ff675f"]
        for(let i=0;i<6;i++) {
            const low=(i-3)/3, high=(i-2)/3
            belt(0,0,2.5+low,Math.sqrt(1-low*low),2.5+high,Math.sqrt(1-high*high),[hues[i]],12)
        }
        ring(0,0,2.5,2.24,.32,"#72efec",-.63)
        ring(0,0,2.5,2.45,.052,"#fff1c8",-.71)
        mesh.light=[2.5,2.9,"#47fff3"]
        // The opposite hall has a folded firebird with a swept silhouette.
        // Its underside and the leading edges stay visible from the side ramps.
        at(mid,n-wing*.5,2.85,wing+6)
        for(const side of [-1,1]) {
            const tip=[side*2.7,.45,3.21],joint=[side*1.17,-.41,2.43]
            const chest=[0,-.34,1.8],back=[0,.58,2.1],elbow=[side*1.44,.15,2.12]
            face("#ffbe57",[chest,joint,tip,elbow])
            face("#dc493e",[chest,back,elbow])
            face("#f87231",[back,elbow,tip])
            face("#ffefd3",[chest,joint,tip,[side*1.21,-.44,2.32]])
            for(let i=0;i<3;i++) {
                const x=side*(1.15-i*.32)
                face(["#fc7553","#fa464c","#ffac46"][i],
                    [[x,-.34,2.29-i*.12],[x+side*1.24,.19,2.62-i*.43],[x+side*.45,.09,2.05-i*.18],chest])
            }
            face("#fff7ab",[[0,-.93,2.42],[side*.31,-.42,2.47],chest])
            face("#ff853a",[[side*.31,-.42,2.47],back,chest])
            face("#ff493a",[chest,back,[side*.67,1.39,1.33]])
        }
        mesh.light=[2.19,3.26,"#ff6a30"]
        // Contrasting silhouettes over the side galleries: a blossom crown
        // in the west and a cluster of blue spires in the east.
        for(const side of [-1,1]) {
            const x=side<0 ? wing : n-1-wing
            for(const sign of [-1,1]) {
                // Grow out of an actual wall, never out of a doorway.
                let y=Math.floor(mid)+sign*2
                while(y>wing && y<n-1-wing && rows[y][x]===".")y+=sign
                if(rows[y][x]===".")continue
                at(x+.5,y+.5,2.1,wing+3)
                if(side<0) {
                    const wood="#401c34"
                    belt(0,0,1.08,.16,2.05,.125,[wood,"#824163"],5)
                    for(let i=-1;i<=1;i++) {
                        const dx=i*.72,dy=i*.63*sign,z=2.41-Math.abs(i)*.45
                        face(wood,[[0,-.12,1.42],[0,.12,1.42],[dx,dy+.13,z],[dx,dy-.13,z]])
                        belt(dx,dy,z,1.02,z-.4,.44,["#912961","#c33978","#e9538b"],6)
                        belt(dx,dy,z,1.02,z+.47,0,["#f25196","#ffb5a2","#ff8796","#fd6980"],6)
                    }
                    mesh.light=[2.14,2.2,"#ff4091"]
                } else {
                    for(let i=-1;i<=1;i++){
                        const z=3.48-Math.abs(i)*.94
                        belt(i*.54,i*.41,1.2,.51,z,0,["#406bdc","#6bfbff","#1c75af","#a9fff5","#2b9db7"],5)
                    }
                    mesh.light=[1.99,2.25,"#1ebdff"]
                }
            }
        }
    }
    // The light is recessed in a solid lintel. Its corners stay above the
    // pilots, including when a player reaches the top of a sloping ramp.
    function beam(center,top,half,across,light,hub) {
        at(across?top:center,across?center:top,half+.15,hub?8:9)
        mesh.across=across
        const bottom=hub ? .78 : 1.04, high=hub?1.27:1.49
        const metal=indoor?"#385057":"#3f447e"
        for(const side of [-1,1]) {
            const x=side*half,u=x*.59
            face("#0b1725",[[x,0,bottom],[u,0,high],[0,0,high],[0,0,1.73],[x,0,1.73]])
            face(metal,[[x,.11,bottom],[u,.11,high],[u,-.11,high],[x,-.11,bottom]])
            for(const z of [-.11,.11])
                face(light,[[x,z,bottom+.05],[u,z,high+.05],[u,z,high+.10],[x,z,bottom+.1]])
        }
        face("#0b1821",[[-half*.59,-.11,high],[half*.59,-.11,high],[half*.59,.11,high],[-half*.59,.11,high]])
        face(light,[[-half*.44,-.06,high-.005],[half*.44,-.06,high-.005],[half*.44,.06,high-.005],[-half*.44,.06,high-.005]])
    }
    for(const g of gates) {
        const light=indoor ? indoor[g.sign>0 ? 1 : 2] : (g.sign>0?"#acf6ff":"#ff8e69")
        beam((g.left+g.right)*.5,g.top,(g.right-g.left)*.5,false,light,false)
    }
    return groups
}

// Wall emblems echo the silhouettes above each side of the arena.
function emblem(poly,west,signal) {
    if(west) {
        for(let i=0;i<5;i++) {
            const a=i*Math.PI*.4, x=Math.sin(a),y=-Math.cos(a)
            poly(i===0?"#ffe1bc":signal,
                 [.5+x*.033,-.035+y*.033, .5+x*.146+y*.09,-.035+y*.146-x*.09,
                  .5+x*.228+y*.061,-.035+y*.228-x*.061, .5+x*.187,-.035+y*.187,
                  .5+x*.228-y*.061,-.035+y*.228+x*.061, .5+x*.146-y*.09,-.035+y*.146+x*.09])
        }
    } else {
        poly(signal,[.23,-.163,.42,-.084,.48,.156,.31,.069])
        poly(signal,[.77,-.163,.58,-.084,.52,.156,.69,.069])
        poly("#efffff",[.5,-.294,.579,-.185,.5,.113,.421,-.185])
    }
}

// Paint before solid faces. The scene and its floor markings use the same
// camera and near plane, and the wall pass occludes them without a new timer.
function draw(c,groups,px,py,eye,cos,sin,focal,half,horizon) {
    const visible=[], cone=half/focal, vertical=horizon/focal
    for(const g of groups) {
        const x=g.x-px,y=g.y-py,z=x*cos+y*sin,u=y*cos-x*sin
        if(z+g.r<=.08 || z>g.limit || Math.abs(u)>(z+g.r)*cone+g.r)continue
        g.depth=z
        g.offset=u
        visible.push(g)
    }
    const faces=[]
    visible.sort((a,b)=>b.depth-a.depth)
    for(const g of visible) {
        const z=g.depth,u=g.offset
        if(g.light && z>g.light[1]*.75) {
            const h=focal/z
            Art.glow(c,half+u*h,horizon+(eye-g.light[0])*h,g.light[1]*h,g.light[1]*h,g.light[2],.42)
        }
        faces.length=0
        for(let i=0;i<g.faces.length;++i) {
            const f=g.faces[i]
            const distance=z+f.x*cos+f.y*sin
            const offset=u+f.y*cos-f.x*sin
            const far=distance+f.radius
            if(far<=.08 || Math.abs(offset)>far*cone+f.radius ||
               f.base>eye+far*vertical || f.top<eye-far*vertical)continue
            f.depth=distance
            faces.push(f)
        }
        faces.sort((a,b)=>b.depth-a.depth)
        for(let i=0;i<faces.length;i++) {
            const f=faces[i], vertices=f.points, last=vertices[vertices.length-1]
            let d=z+last[0]*cos+last[1]*sin,t=u+last[1]*cos-last[0]*sin,h=eye-last[2]
            c.beginPath()
            for(let k=0;k<vertices.length;k++) {
                const v=vertices[k]
                const b=z+v[0]*cos+v[1]*sin,a=u+v[1]*cos-v[0]*sin,y=eye-v[2]
                if((d>.08)!==(b>.08)) {
                    const q=(.08-d)/(b-d)
                    c.lineTo(half+(t+(a-t)*q)*focal/.08,horizon+(h+(y-h)*q)*focal/.08)
                }
                if(b>.08)c.lineTo(half+a*focal/b,horizon+y*focal/b)
                d=b;t=a;h=y
            }
            c.closePath();c.fillStyle=f.ink;c.fill()
        }
    }
}
