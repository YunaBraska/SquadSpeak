.pragma library

// A single projection keeps the rendered walkways, interaction and moving pieces aligned.
function point(width, height, x, z, h) {
    const k=1+.072*z+.025*h
    return {x:width*(.5+(.267*x-.058*z)*k),y:height*(.462+.15*z+.046*x+.005*z*z-.158*h*k),k:k}
}
function pathX(l,z) { return (l-1)*(.99+.085*Math.cos(1.7*z)) }
// A lane is a destination, even when its approach passes over another bridge.
function approach(lane,z,crossing) {
    const t=Math.max(0,Math.min(1,(Math.abs(z)-.34)/1.32))
    const shift=lane===crossing ? 1 : lane===crossing+1 ? -1 : 0
    const lift=shift===1 ? .23 : shift===-1 ? -.09 : 0
    const x=pathX(lane+shift*t*t*(3-2*t),z)
    return {x:x,z:z,h:.08+.14*Math.cos(.92*z)+lift*Math.sin(t*Math.PI)}
}
function walk(width,height,lane,distance,own,crossing) {
    const p=approach(lane,(own?1:-1)*(1.60-distance*.0079),crossing)
    return point(width,height,p.x,p.z,p.h+.015)
}
function routes(width,height,crossing) {
    return [0,1,2].map(lane=>Array.from({length:37},(_,j)=>{
        const p=approach(lane,(j-18)/10,crossing)
        return point(width,height,p.x,p.z,p.h)
    }))
}
function nearest(paths,x,y,crossing) {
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
    return best
}

function paint(g,width,height,seed,side,crossing,links) {
    g.reset()
    const scale=Math.min(width/390,height/448),tau=2*Math.PI
    const palette=side ? ["#ff827a","#65f6e1"] : ["#65f6e1","#ff827a"]
    function project(x,z,h) { return point(width,height,x,z,h) }
    function poly(points,c){g.fillStyle=c;g.beginPath();for(let i=0;i<points.length;i+=2)g.lineTo(points[i],points[i+1]);g.closePath();g.fill()}
    function ellipse(x,y,rx,ry,c){g.fillStyle=c;g.beginPath();g.ellipse(x-rx,y-ry,rx*2,ry*2);g.fill()}
    function line(x,y,x1,y1,c,w=1){g.strokeStyle=c;g.lineWidth=w;g.beginPath();g.moveTo(x,y);g.lineTo(x1,y1);g.stroke()}
    function gem(x,y,r,c){g.save();g.translate(x,y);g.shadowColor=c;g.shadowBlur=16;poly([0,-r,r*.68,0,0,r,-r*.68,0],c);g.shadowBlur=0;poly([0,-r,0,r,-r*.68,0],'#72ffffff');poly([0,r,-r*.68,0,r*.68,0],'#600b2d56');g.restore()}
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
     plate(oval(x,z,w*.94,d*.94,14),h+.032,h+.015,['#609789','#59907d','#87b995']);
    }
    function tree(x,z,h,size){
     const p=project(x,z,h),r=size*scale*p.k;
     ellipse(p.x+3,p.y+1,r*.48,r*.15,'#aa142d42')
     line(p.x,p.y,p.x,p.y-r,'#412f36',r*.12);
     for(let j=0;j<3;j++){
      const w=r*(.43-j*.07),y=p.y-r*(.16+j*.25);
      poly([p.x-w,y,p.x,y-r*.63,p.x+w,y,p.x,y+w*.3],['#1b4754','#226160','#3f8370'][j]);
      poly([p.x-w,y,p.x,y-r*.63,p.x,y+w*.3],['#286558','#408574','#78b28d'][j])
     }
    }
    function tower(x,z,ground,side,s){
     const team=palette[side],r=.12*s,h=ground+.29*s;
     const stone=['#f6dcc0','#766179','#b49791','#e5c4ad'];
     box(x,z,r*1.25,r*1.18,ground+.06,ground-.02,['#a89baa','#4d4961','#786679']);
     box(x,z,r,r,h,ground+.05,stone);
     const p=project(x,z+r,h-.11*s),e=project(x,z+r,h-.21*s);
     line(p.x,p.y,e.x,e.y,'#413950',scale*5);
     line(p.x-1,p.y,e.x-1,e.y,team,scale*2);
     box(x,z,r*1.13,r*1.13,h+.04,h-.028,stone);
     const cap=project(x,z,h+.26*s),base=oval(x,z,r*1.6,r*1.58,8);
     for(let i=0;i<4;i++){
      const L=project(base[i][0],base[i][1],h+.045),R=project(base[i+1][0],base[i+1][1],h+.045);
      poly([L.x,L.y,R.x,R.y,cap.x,cap.y],(side?['#a5425a','#c34d57','#f2795b','#ffb46f']:['#205576','#19869d','#2eb9b0','#78e7c4'])[i])
     }
     gem(cap.x,cap.y,scale*3.2,'#ffde87')
     if(s>=1){line(cap.x,cap.y,cap.x,cap.y-16*scale,'#ffd98a',scale*1.5);
     poly([cap.x,cap.y-16*scale,cap.x+17*scale,cap.y-12*scale,cap.x,cap.y-7*scale],team)}
    }
    function drawBoard(){
     function castle(side){
      const dir=side?-1:1;
      for(const sign of [-1,1]) {
       tree(.95*sign,dir*2.15,.06,34);tree(.74*sign,dir*2.24,.06,24);
       for(let j=0;j<6;j++)box(sign*(.14+j*.137),dir*1.91,.067,.088,.08,.062,['#b6b9a2','#827679','#6d7277']);
       tower(sign*.45,dir*2.06,.08,side,.82)
      }
      tower(0,dir*2.16,.08,side,1.18)
     }
     islet(0,-1.94,1.29,.53,.025,.59,1);
     castle(1);
     islet(0,1.94,1.27,.53,.025,.59,0);
     function ramp(lane,sign){
      const top=lane===crossing
      for(let k=0;k<10;k++){
       const j=sign<0 ? 9-k : k
       const z=.31+j*.147
       const a=approach(lane,sign*z,crossing), b=approach(lane,sign*(z+.15),crossing)
       const w=.195
       const pts=[project(a.x-w,a.z,a.h),project(a.x+w,a.z,a.h),
                  project(b.x+w,b.z,b.h),project(b.x-w,b.z,b.h)]
       const deck=pts.reduce((a,p)=>a.concat([p.x,p.y]),[])
       poly(deck.map((v,i)=>i%2?v+scale*6:v),'#563c4a')
       poly(deck,top ? ['#d7975b','#ffd18a','#edb774'][j%3] : ['#a77963','#dea87c','#c49271'][j%3])
       for (const [i,k] of [[0,3],[1,2]]) {
        const u=pts[i],v=pts[k]
        line(u.x,u.y,v.x,v.y,'#674046',4*scale)
        line(u.x,u.y-scale,v.x,v.y-scale,top?'#ffe9a7':'#ffd49e',2.4*scale)
        if (j%3===0) box(a.x+(i?w:-w),a.z,.026,.026,a.h+.092,a.h,['#ffe8a3','#84574b','#52313f'])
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
      const x=pathX(l,0);
      islet(x,0,.394,.43,.207,.64,10+l);
      for(const [r,h,c] of [[.331,.256,'#e1bd83'],[.298,.27,'#213d55'],[.265,.28,'#506279']])plate(oval(x,0,r,r*1.17,16),h,h-.036,[c,'#494159','#726578']);
      for(let j=0;j<10;j++){let p=project(x+Math.cos(j*tau/10)*.28,Math.sin(j*tau/10)*.333,.285);ellipse(p.x,p.y,1.5,1.5,'#ffde86')}
     }
     castle(0);
    }
    function sky(t){
     const stops=g.createLinearGradient(0,0,0,height);const tones=[["#143765","#648eb6","#ef9e79","#60477f"],["#311c57","#cf7187","#ffc594","#4d4472"],["#10243d","#345a7f","#6496a5","#192a4b"],["#112660","#5486c8","#c6e5fa","#465187"]][seed%4]
     stops.addColorStop(0,tones[0]);stops.addColorStop(.38,tones[1]);stops.addColorStop(.66,tones[2]);stops.addColorStop(1,tones[3]);g.fillStyle=stops;g.fillRect(0,0,width,height);
     g.save();
     const x=width*(.145+(seed%7)*.008),y=height*.145,r=32*scale;
     const halo=g.createRadialGradient(x,y,0,x,y,3*r);halo.addColorStop(0,'#ecfffada');halo.addColorStop(.33,'#57fffabe');halo.addColorStop(1,'#00efffff');g.fillStyle=halo;g.fillRect(x-3*r,y-3*r,6*r,6*r);
     ellipse(x,y,r,r,'#fff4ca');
     for(let i=0;i<48;i++){let px=((i*.618)%1)*width,py=((i*.243)%1)*height*.4;ellipse(px,py,1,1,'#82fff6d1')}
     for(let j=0;j<17;j++){
      const px=width*((j*.747)%1.3-.1),py=height*(.26+(j*.713)%1*.6),d=scale*(18+(j*57)%44)
      poly([px-d,py,px-d*.5,py-d*.1,px-d*.14,py-d*.32,px+d*.77,py-d*.12,px+d,py,px+d*.22,py+d,px-d*.25,py+d*.6],'#652d4263');
      poly([px-d,py,px+d*.77,py-d*.12,px+d,py,px+d*.15,py+d*.2],'#7db0c1db')
     }
     for(let j=0;j<16;j++){
      const x=width*((j*.343+t*.006)%1.55-.35),y=height*((j*.273)%1*.84+.11),s=width*(.044+.045*(j%3)/2)
      for(let i=0;i<5;i++)ellipse(x+s*i*.59,y-s*Math.sin(i)*.27,s*.84,s*(.17+.28*Math.abs(Math.sin(i))),'#40ffe9db')
     }
     g.restore()
    }

    sky(seed%256)
    drawBoard()
}
