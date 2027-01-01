.pragma library
.import "ArcadeScenery.js" as Landscape
.import "ArcadeInfo.js" as Info

// A single projection keeps the rendered walkways, interaction and moving pieces aligned.
function point(width, height, x, z, h) {
    const k=1+.072*z+.025*h
    return {x:width*(.5+(.267*x-.058*z)*k),y:height*(.462+.15*z+.046*x+.005*z*z-.158*h*k),k:k}
}
function pathX(l,z) { return (l-1)*(.99+.085*Math.cos(1.7*z)) }
// A lane is a destination, even when its approach passes over another bridge.
function approach(lane,z,crossing,terrain) {
    const t=Math.max(0,Math.min(1,(Math.abs(z)-.34)/1.32))
    const shift=lane===crossing ? 1 : lane===crossing+1 ? -1 : 0
    const lift=shift===1 ? .23 : shift===-1 ? -.09 : 0
    const x=pathX(lane+shift*t*t*(3-2*t),z)
    return {x:x,z:z,h:.08+.14*Math.cos(.92*z)+lift*Math.sin(t*Math.PI)+.055*((terrain||[0,0,0])[lane]||0)*Math.min(1,Math.abs(z))}
}
// Navigation and walking share the same samples. Keep the small elevation
// of the feet above the deck instead of projecting every actor on every frame.
function routes(width,height,crossing,terrain) {
    return [0,1,2].map(lane=>Array.from({length:37},(_,j)=>{
        const p=approach(lane,(j-18)/10,crossing,terrain)
        const deck=point(width,height,p.x,p.z,p.h)
        deck.walk=point(width,height,p.x,p.z,p.h+.015)
        return deck
    }))
}
function walk(path,distance,own) {
    const index=18+(own?1:-1)*(16-distance*.079)
    const i=Math.floor(index), f=index-i
    const a=path[i].walk,b=path[i+1].walk
    const sign=own ? -1 : 1
    return {x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f,k:a.k+(b.k-a.k)*f,
            dx:(b.x-a.x)*sign,dy:(b.y-a.y)*sign}
}
function nearest(paths,x,y,crossing,radius) {
    let best=-1, distance=Infinity
    for (let lane=0;lane<3;lane++) {
        const path=paths[lane]
        for (let j=1;j<path.length;j++) {
            const a=path[j-1], b=path[j], dx=b.x-a.x, dy=b.y-a.y
            const t=Math.max(0,Math.min(1,((x-a.x)*dx+(y-a.y)*dy)/(dx*dx+dy*dy)))
            const d=(a.x+t*dx-x)**2+(a.y+t*dy-y)**2
            if (d<distance || (lane===crossing && d<=distance+1)) { best=lane; distance=d }
        }
    }
    return distance<=radius*radius ? best : -1
}

// The inset on the platform and on its matching deployment card use the same seal.
function seal(c,x,y,size,kind) {
    c.save(); c.translate(x,y); c.scale(size/24,size/24)
    const color=["#c5ec87","#ffb976","#b4e1f3"][kind]
    if(kind===0) {
        Landscape.polygon(c,color,[-1,9,-9,4,-11,-7,-4,-4,0,2,5,-8,12,-10,10,1,3,7])
        Landscape.polygon(c,"#427469",[1,7,8,-4,3,6])
    } else if(kind===1) {
        Landscape.polygon(c,color,[-11,-10,-3,-5,3,-5,11,-10,9,3,0,10,-9,3])
        Landscape.polygon(c,"#80413b",[-8,-1,-2,1,-1,5])
        Landscape.polygon(c,"#80413b",[8,-1,2,1,1,5])
    } else {
        Landscape.polygon(c,color,[-11,-4,0,-10,11,-4,10,5,0,11,-10,5])
        Landscape.polygon(c,"#52768d",[-9,-2,-1,2,-1,8,-9,4])
        Landscape.polygon(c,"#354c65",[9,-2,1,2,1,8,9,4])
    }
    c.restore()
}

function paint(g,width,height,seed,side,crossing,links,terrain,season=seed%4,sun={x:-.65,height:.6,light:1},festival="",skyWidth=width) {
    g.reset()
    const scale=Math.min(width/390,height/448),tau=2*Math.PI
    const palette=[Info.color(side),Info.color(1-side)]
    function project(x,z,h) { return point(width,height,x,z,h) }
    function poly(points,c){g.fillStyle=c;g.beginPath();for(let i=0;i<points.length;i+=2)g.lineTo(points[i],points[i+1]);g.closePath();g.fill()}
    function ellipse(x,y,rx,ry,c){g.fillStyle=c;g.beginPath();g.ellipse(x-rx,y-ry,rx*2,ry*2);g.fill()}
    function line(x,y,x1,y1,c,w=1){g.strokeStyle=c;g.lineWidth=w;g.beginPath();g.moveTo(x,y);g.lineTo(x1,y1);g.stroke()}
    function gem(x,y,r,c){
     g.save(); g.translate(x,y)
     // Keep the glow local even when a bridge changes on a large software canvas.
     const glow=g.createRadialGradient(0,0,0,0,0,r*2)
     glow.addColorStop(0,c); glow.addColorStop(1,"transparent")
     g.fillStyle=glow; g.fillRect(-2*r,-2*r,4*r,4*r)
     poly([0,-r,r*.68,0,0,r,-r*.68,0],c)
     poly([0,-r,0,r,-r*.68,0],'#72ffffff')
     poly([0,r,-r*.68,0,r*.68,0],'#600b2d56')
     g.restore()
    }
    function plate(pts,top,bottom,colors){
     const a=pts.map(([x,z])=>project(x,z,top)),b=pts.map(([x,z])=>project(x,z,bottom));
     for(let j=0;j<a.length;j++){
      const i=(j+1)%a.length;
      if(a[i].x>a[j].x)continue;
      poly([a[j].x,a[j].y,a[i].x,a[i].y,b[i].x,b[i].y,b[j].x,b[j].y],colors[1+(j%(colors.length-1))])
     }
     poly(a.reduce((r,p)=>r.concat([p.x,p.y]),[]),colors[0]);
     g.strokeStyle='#21ffefb8';g.lineWidth=.85;g.stroke()
    }
    function oval(x,z,w,d,n=12){return Array.from({length:n},(_,i)=>[x+w*Math.cos(i*tau/n),z+d*Math.sin(i*tau/n)])}
    function box(x,z,w,d,h,b,cols){plate([[x-w,z-d],[x+w,z-d],[x+w,z+d],[x-w,z+d]],h,b,cols)}
    function islet(x,z,w,d,h,deep,s){
     const pts=oval(x,z,w,d,14),a=pts.map(([xx,zz])=>project(xx,zz,h)),bottom=project(x,z,h-deep);
     for(let i=0;i<7;i++){
      const L=a[i],R=a[i+1],xx=(L.x+R.x)/2,yy=(L.y+R.y)/2+deep*(.35+.32*Math.abs(Math.sin(i*15+s)))*height*.15;
      poly([L.x,L.y,R.x,R.y,bottom.x,bottom.y],['#273655','#293856','#374662','#283453'][i%4]);
      poly([L.x,L.y,R.x,R.y,xx,yy],['#616587','#44536f','#394965'][i%3]);
      poly([xx,yy,R.x,R.y,bottom.x,bottom.y],i%2?'#20304b':'#303854')
     }
     plate(pts,h+.015,h-.085,['#49726b','#29434a','#35605a','#416859']);
     // Thin streams spill over the lip of the suspended islands.
     const stream=a[s%2?2:5],fall=height*deep*.21
     const mist=g.createLinearGradient(0,stream.y,0,stream.y+fall)
     mist.addColorStop(0,season===3?'#d8ceefff':'#c47cefff');mist.addColorStop(1,'#005bceef')
     for(const offset of [-5,0,3]) {
      const fx=stream.x+offset*scale,fy=stream.y,fw=scale*(offset===0?4:1.55)
      poly([fx,fy,fx+fw,fy,fx+fw*1.7,fy+fall,fx-fw,fy+fall],mist)
     }
     Landscape.glow(g,stream.x,stream.y,14*scale,6*scale,"#a4faff",.74)
     const lawn=['#81aa7b','#609789','#b98456','#c3dfeb'][season]
     plate(oval(x,z,w*.94,d*.94,14),h+.032,h+.015,[lawn,'#59907d','#87b995']);
    }
    function tree(x,z,h,size){
     const p=project(x,z,h),r=size*scale*p.k;
     Landscape.pine(g,p.x,p.y,r,Landscape.foliage[season])
    }
    function tower(x,z,ground,end,s){
     const team=palette[end],r=.12*s,h=ground+.29*s;
     const stone=['#f6dcc0','#766179','#b49791','#e5c4ad'];
     box(x,z,r*1.25,r*1.18,ground+.06,ground-.02,['#a89baa','#4d4961','#786679']);
     box(x,z,r,r,h,ground+.05,stone);
     const p=project(x,z+r,h-.11*s),e=project(x,z+r,h-.21*s);
     for(const dx of [-.61,.61]){
      const u=project(x+r*dx,z+r,h-.08*s),v=project(x+r*dx,z+r,h-.16*s)
      line(u.x,u.y,v.x,v.y,'#6a5660',2.2*scale)
      if(sun.light<1)Landscape.glow(g,u.x,(u.y+v.y)*.5,9*scale,9*scale,"#ffbc5f",.74*(1-sun.light))
      line(u.x,u.y,v.x,v.y,'#ffec9b',scale*1.35)
     }
     line(p.x,p.y,e.x,e.y,'#413950',scale*5);
     line(p.x-1,p.y,e.x-1,e.y,team,scale*2);
     box(x,z,r*1.13,r*1.13,h+.04,h-.028,stone);
     const cap=project(x,z,h+.26*s),base=oval(x,z,r*1.6,r*1.58,8);
     for(let i=0;i<4;i++){
      const L=project(base[i][0],base[i][1],h+.045),R=project(base[i+1][0],base[i+1][1],h+.045);
      poly([L.x,L.y,R.x,R.y,cap.x,cap.y],(end!==side?['#a5425a','#c34d57','#f2795b','#ffb46f']:['#205576','#19869d','#2eb9b0','#78e7c4'])[i])
      if(season===3) {
       const snow=(p,t)=>[cap.x+(p.x-cap.x)*t,cap.y+(p.y-cap.y)*t]
       poly([...snow(L,.33),...snow(R,.33),cap.x,cap.y],"#e5f6ff")
      }
     }
     gem(cap.x,cap.y,scale*3.2,'#ffde87')
     if(s>=1){line(cap.x,cap.y,cap.x,cap.y-16*scale,'#ffd98a',scale*1.5);
     poly([cap.x,cap.y-16*scale,cap.x+17*scale,cap.y-12*scale,cap.x,cap.y-7*scale],team)}
    }
    function drawBoard(){
     function castle(side){
      const dir=side?-1:1;
      for(const sign of [-1,1]) {
       tree(1.09*sign,dir*2.08,.06,24);tree(.95*sign,dir*2.15,.06,34);tree(.74*sign,dir*2.24,.06,24);
       for(let j=0;j<6;j++)box(sign*(.14+j*.137),dir*1.91,.067,.088,.08,.062,['#b6b9a2','#827679','#6d7277']);
       tower(sign*.45,dir*2.06,.08,side,.82)
      }
      tower(0,dir*2.16,.08,side,1.18)
      for(const sign of [-1,1]) {
       const p=project(sign*.68,dir*1.91,.067)
       g.save();g.translate(p.x,p.y);g.scale(.17*scale,.17*scale)
       Landscape.lantern(g,"#43566c",1-sun.light);g.restore()
       if(festival==="halloween") {
        const a=project(sign*.83,dir*2.00,.073)
        Landscape.pumpkin(g,a.x,a.y,1.3*scale*a.k)
        Landscape.pumpkin(g,a.x+sign*13*scale*a.k,a.y+4*scale,.82*scale*a.k)
       } else if(festival) {
        const a=project(sign*.32,dir*2.06,.21),b=project(sign*.12,dir*2.06,.21)
        const l=a.x<b.x?a:b,r=l===a?b:a
        g.save();g.translate(l.x,l.y);g.rotate(Math.atan2(r.y-l.y,r.x-l.x))
        g.scale(.68*scale,.68*scale)
        Landscape.festivalTrim(g,Math.hypot(a.x-b.x,b.y-a.y)/(.68*scale),22,festival,seed)
        g.restore()
       }
      }
     }
     islet(0,-1.94,1.29,.53,.025,.59,1);
     castle(1);
     islet(0,1.94,1.27,.53,.025,.59,0);
     function ramp(lane,sign){
      const top=lane===crossing
      for(let k=0;k<10;k++){
       const j=sign<0 ? 9-k : k
       const z=.31+j*.147
       const a=approach(lane,sign*z,crossing,terrain), b=approach(lane,sign*(z+.15),crossing,terrain)
       const w=.195
       const pts=[project(a.x-w,a.z,a.h),project(a.x+w,a.z,a.h),
                  project(b.x+w,b.z,b.h),project(b.x-w,b.z,b.h)]
       const deck=pts.reduce((a,p)=>a.concat([p.x,p.y]),[])
       poly(deck.map((v,i)=>i%2?v+scale*6:v),'#563c4a')
       poly(deck,top ? ['#d7975b','#ffd18a','#edb774'][j%3] : ['#a77963','#dea87c','#c49271'][j%3])
       // Bake the sunlit plank lips, seams and underpass shade into the
       // static surface. Actors and lighting share the same projection.
       line(pts[0].x,pts[0].y,pts[1].x,pts[1].y,'#87593936',scale*1.2)
       line(pts[0].x,pts[0].y+scale,pts[1].x,pts[1].y+scale,'#76ffefc3',scale)
       if (lane===crossing+1 && j>=2 && j<=6)
        poly(deck,['#19231b3b','#50231b3b','#79231b3b','#58231b3b','#19231b3b'][j-2])
       for (const fraction of [.14,.86]) {
        const px=pts[0].x+(pts[1].x-pts[0].x)*fraction, py=pts[0].y+(pts[1].y-pts[0].y)*fraction
        ellipse(px,py+scale*2.6,scale*1.45,scale*1.15,'#8755403b')
       }
       for (const [i,k] of [[0,3],[1,2]]) {
        const u=pts[i],v=pts[k]
        line(u.x,u.y,v.x,v.y,'#674046',4*scale)
        line(u.x,u.y-scale,v.x,v.y-scale,top?'#ffe9a7':'#ffd49e',2.4*scale)
        if (j%3===0) {
         const px=a.x+(i?w:-w)
         box(px,a.z,.026,.026,a.h+.092,a.h,['#ffe8a3','#84574b','#52313f'])
         if(j===0 || j===9) {
          const lamp=project(px,a.z,a.h+.106)
          if (sun.light<1) Landscape.glow(g,lamp.x,lamp.y,9*scale,8*scale,"#ffb555",.78*(1-sun.light))
          ellipse(lamp.x,lamp.y,scale*2.1,scale*2.5,"#fff2b0")
         }
        }
       }
      }
     }
     for(const sign of [-1,1]) {
      for(let l=0;l<3;l++) if(l!==crossing) ramp(l,sign)
      ramp(crossing,sign)
     }
     for(let l=0;l<2;l++) if(links & (1<<l)){
      const mid=(pathX(l,0)+pathX(l+1,0))/2
      for(let j=-3;j<=3;j++)
       box(mid+j*.069,0,.035,.109,.243,.168,[j%2?'#f7ce8a':'#e29a5b','#684547','#89584f'])
      for(const z of [-.11,.11])
       box(mid,z,.205,.018,.272,.183,['#fff0aa','#9f6552','#663f3c'])
     }
     for(let l=0;l<3;l++){
      const x=pathX(l,0), kind=terrain[l]
      const stone=[['#6fba80','#2b5851','#447861'],['#dc9558','#854844','#a2563a'],
                   ['#88accc','#364774','#506392']][kind]
      islet(x,0,.419,.47,.207,.64,10+l)
      plate(oval(x,0,.376,.42,10),.263,.188,stone)
      const paving=oval(x,0,.295,.355,8)
      plate(paving,.282,.252,['#263852','#211f3c','#364568'])
      const p=project(x,0,.284)
      for(let j=0;j<8;j++){
       const a=paving[j], b=paving[(j+1)%8]
       const u=project(a[0],a[1],.284),v=project(b[0],b[1],.284)
       poly([p.x,p.y,u.x,u.y,v.x,v.y],j%2?'#3b5fcae6':'#254a6a95')
       line(p.x,p.y,u.x,u.y,'#6feddea4',1.2*scale)
      }
      for(let j=0;j<8;j++){
       const a=paving[j], b=paving[(j+1)%8]
       const u=project(a[0],a[1],.283), v=project(b[0],b[1],.283), p=project(x,0,.283)
       poly([u.x,u.y,v.x,v.y,p.x,p.y],j%2?'#253c688e':'#336497af')
       line(u.x,u.y,v.x,v.y,'#ffe0a2',1.6*scale)
      }
      // The three silhouettes stay recognisable when the centre is occupied.
      for(const sign of [-1,1]) for(let j=0;j<3;j++){
       const px=x+sign*(.21+j*.058), z=-.312+j*.068
       if(kind===0) tree(px,z,.27,j===1?22:14)
       else if(kind===1) box(px,z,.039,.043,j===1?.44:.366,.26,['#ffd58e','#a3553e','#d97942'])
       else {
        const p=project(px,z,.282)
        gem(p.x,p.y-(j===1?8:4)*scale,(j===1?14:8)*scale,'#95edff')
       }
      }
     }
     castle(0);
    }
    function sky(t,width){
     const stops=g.createLinearGradient(0,0,0,height);const tones=[["#143765","#648eb6","#ef9e79","#60477f"],["#311c57","#cf7187","#ffc594","#4d4472"],["#10243d","#345a7f","#6496a5","#192a4b"],["#112660","#5486c8","#c6e5fa","#465187"]][season]
     stops.addColorStop(0,tones[0]);stops.addColorStop(.38,tones[1]);stops.addColorStop(.66,tones[2]);stops.addColorStop(1,tones[3]);g.fillStyle=stops;g.fillRect(0,0,width,height);
     g.save();
     g.fillStyle="#101b3c";g.globalAlpha=(1-sun.light)*.68;g.fillRect(0,0,width,height);g.globalAlpha=1
     Landscape.skyLights(g,sun,width*.5,width*.36,height*.18,height*.10,32*scale)
     g.globalAlpha=1-sun.light
     if(sun.light<1)for(let i=0;i<48;i++){let px=((i*.618)%1)*width,py=((i*.243)%1)*height*.4;ellipse(px,py,1,1,'#82fff6d1')}
     g.globalAlpha=1
     for(let j=0;j<17;j++){
      const px=width*((j*.747)%1.3-.1),py=height*(.26+(j*.713)%1*.6),d=scale*(18+(j*57)%44)
      poly([px-d,py,px-d*.5,py-d*.1,px-d*.14,py-d*.32,px+d*.77,py-d*.12,px+d,py,px+d*.22,py+d,px-d*.25,py+d*.6],'#652d4263');
      poly([px-d,py,px+d*.77,py-d*.12,px+d,py,px+d*.15,py+d*.2],'#7db0c1db')
     }
     // Floating spurs recede through the haze beneath the playable causeways.
     // Each ridge ends in a vertical cliff, with thin falls of light below it.
     for(let i=0;i<9;i++){
      const side=i%2, x=side?width:0, y=height*(.13+i*.096)
      const reach=width*(.095+((i*73+seed)%100)*.0015), depth=reach*.91
      g.save();g.translate(x,y);if(side)g.scale(-1,1)
      g.globalAlpha=.54
      poly([0,-depth*.34,reach*.54,-depth*.17,reach,0,reach*.61,depth*.53,0,depth],'#192d50')
      poly([0,-depth*.34,reach*.54,-depth*.17,reach,0,reach*.37,depth*.05,0,depth*.01],'#617995')
      poly([reach*.37,depth*.05,reach,0,reach*.61,depth*.53],'#314768')
      const mist=g.createLinearGradient(0,0,0,depth*1.23)
      mist.addColorStop(0,'#ad80faff');mist.addColorStop(1,'#009fe7ff')
      g.fillStyle=mist;g.fillRect(reach*.74,depth*.02,reach*.08,depth*1.23)
      for(let j=0;j<4;j++)Landscape.pine(g,reach*(.31+j*.113),-depth*.04,reach*(.36-j*.062),Landscape.foliage[season])
      g.restore()
     }
     for(let j=0;j<11;j++){
      const x=width*((j*.343+t*.006)%1.55-.35),y=height*((j*.273)%1*.84+.11),s=width*(.044+.045*(j%3)/2)
      for(let i=0;i<5;i++)ellipse(x+s*i*.59,y-s*Math.sin(i)*.27,s*.84,s*(.17+.28*Math.abs(Math.sin(i))),'#2bffe9db')
     }
     g.restore()
    }

    sky(seed%256,skyWidth)
    g.translate((skyWidth-width)/2,0)
    drawBoard()
}
