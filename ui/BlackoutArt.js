.pragma library
.import "ArcadeScenery.js" as Art

// The same clipped world panels and depth samples serve both first-person games.
// Blackout is an enclosed utility station. All fittings stay in world coordinates.

function serviceDeck(panel,x,y,n,wing,roof) {
    const left=Math.max(0,Math.floor(x)-8), right=Math.min(n,left+17)
    const near=Math.max(0,Math.floor(y)-8), far=Math.min(n,near+17)
    const metal="#0c1a21", trim="#526568"
    // A cold ribbed canopy in the laboratory. The furnace bay uses longitudinal
    // heat ducts instead, so reversing direction still reveals which end this is.
    for(const sign of [-1,1]) {
        const top=sign<0?0:n-wing-.5, end=top+wing+.5
        if(near>=end || far<=top)continue
        panel(left,right,top,end,roof,roof,sign<0?"#113649":"#4e2424")
        if(sign<0) {
            for(let j=1;j<end;j+=2){
                panel(left,right,j,j+.42,roof,roof,metal)
                panel(left,right,j+.11,j+.18,roof,roof,"#7aedff")
            }
        } else {
            for(let i=left-left%3;i<right;i+=3) {
                panel(i,i+.62,top,end,roof,roof,metal)
                panel(i+.08,i+.44,top,end,roof,roof,"#9f3222")
                panel(i+.16,i+.23,top,end,roof,roof,"#ffab5c")
            }
        }
    }
    const a=Math.max(near,wing+.5),b=Math.min(far,n-wing-.5)
    if(a>=b)return
    for(let i=left-left%3;i<right;i+=3) {
        panel(i,i+.28,a,b,roof,roof,metal)
        panel(i+.26,i+.31,a,b,roof,roof,trim)
        panel(i+.43,i+.51,a,b,roof,roof,"#87472d")
    }
    for(let j=Math.ceil(a/3)*3;j+.44<=b;j+=3) {
        panel(left,right,j,j+.32,roof,roof,metal)
        panel(left,right,j+.29,j+.33,roof,roof,trim)
        for(let i=left-left%3;i<right;i+=3) {
            if((i+j)%2)continue
            const warm=(i*5+j*7+n)%5===0
            panel(i+.61,i+2.42,j-.06,j+.44,roof,roof,"#091319")
            panel(i+.73,i+2.3,j+.04,j+.32,roof,roof,warm?"#eb8043":"#7bc6bd")
            panel(i+.76,i+2.27,j+.09,j+.24,roof,roof,warm?"#fff0ab":"#e6fff6")
        }
    }
}

// One perspective-correct face. Skip fine fittings on distant walls.
function bay(c,band,stripe,material,roof,far,shade,ink,face,rack,finish) {
    const glass=material==="3", structural=material==="4"
    band(roof,.5,shade?"#12232b":"#33474a")
    band(roof,roof+.06,"#0a161c")
    band(.32,.5,"#101a20")
    band(.398,.427,ink)
    if(far)return
    const steel=shade?"#36484d":"#586b6c"
    band(roof+.08,roof+.12,steel)
    band(.285,.31,steel)
    if(!rack) {
        stripe(.035,.95,roof+.15,.245,"#0a161a")
        stripe(.062,.927,roof+.174,.214,finish)
    }
    stripe(0,.044,roof,.42,"#0c191f")
    stripe(.048,.065,roof,.42,steel)
    if(rack) {
        stripe(.05,.96,roof+.135,.4,"#152931")
    } else if(glass) {
        stripe(.093,.89,-.64,.074,"#13252a")
        stripe(.126,.86,-.59,.036,"#2c636d")
        stripe(.126,.86,-.56,-.39,"#427e80")
        stripe(.126,.86,-.58,-.54,"#a1f2df")
        stripe(.126,.86,-.16,.036,"#224851")
        stripe(.15,.31,-.23,.036,"#172e34")
        stripe(.32,.4,-.17,.036,"#172e34")
        stripe(.68,.84,-.35,.036,"#172e34")
        stripe(.58,.615,-.59,.04,"#121c23")
    } else if(structural) {
        stripe(.105,.875,-.79,.138,"#101f24")
        stripe(.14,.84,-.75,.112,finish)
        stripe(.43,.48,-.75,.112,"#172226")
        stripe(.19,.35,-.65,-.42,"#112125")
        stripe(.64,.8,-.25,-.08,"#132225")
        stripe(.67,.77,-.21,-.19,ink)
        stripe(.15,.84,-.048,-.02,"#293a3e")
    } else {
        stripe(.126,.864,-.26,.14,"#0f1d22")
        c.beginPath()
        for(let i=0;i<5;i++)stripe(.16,.83,i*.069-.224,i*.069-.194)
        c.fillStyle=finish;c.fill()
        stripe(.72,.76,-.28,.157,"#19282c")
    }
    if(rack)return
    // Fixtures and wear follow the physical panel, not which face is in shadow.
    const k=(face>>1)%5
    stripe(.13,.78,roof+.085,roof+.143,"#09151a")
    stripe(.15,.29,roof+.1,roof+.128,ink)
    if(k!==2)stripe(.32,.75,roof+.1,roof+.128,k===0?"#ffeac2":"#abdad5")
    c.beginPath()
    for(let i=0;i<3;i++)stripe(.085+i*.068,.12+i*.068,.347,.388)
    c.fillStyle="#e9b55f";c.fill()
    if(k===1 || k===4) {
        stripe(.78,.93,.205,.44,"#9f4b2d")
        stripe(.06,.17,roof+.03,-.12,"#19272d")
        stripe(.085,.126,roof+.06,-.22,"#91593e")
    }
}

// The same perspective transform draws the rim, glass and rotor on a wall.
// Polygon coordinates are local to the panel, so a partially hidden turbine
// does not shrink as someone walks past the doorway.
function machinery(poly, stripe, ink, cold, rotor) {
    if(rotor) {
        const disk=(r,fill,y)=>{
            const points=[]
            for(let k=0;k<16;k++){
                const a=k*Math.PI/8
                points.push(.5+r*Math.cos(a),y+r*Math.sin(a))
            }
            poly(fill,points)
        }
        disk(.422,"#0b181e",-.01)
        disk(.398,"#6b8785",-.03)
        disk(.363,"#11232b",-.021)
        disk(.328,"#050d11",-.022)
        for(let i=0;i<7;i++){
            const a=i*Math.PI*2/7,x=Math.cos(a),y=Math.sin(a)
            poly(i<4?"#385057":"#4d6c6d",[.5+x*.06,-.02+y*.06,.5+x*.237+y*.19,-.02+y*.237-x*.19,
                .5+x*.307,-.02+y*.307,.5+x*.237-y*.06,-.02+y*.237+x*.06])
        }
        disk(.121,"#0a1a1e",-.021)
        disk(.088,"#617572",-.022)
        disk(.05,ink,-.022)
    } else {
        const edge=cold?"#aadfff":"#ffd290",center=cold?"#4ba5bc":"#cb5933"
        poly("#071623",[.13,-.41,.2,-.55,.8,-.55,.87,-.41,.87,.24,.8,.34,.2,.34,.13,.24])
        for(let i=0;i<2;i++) {
            const x=.21+i*.33
            stripe(x,x+.25,-.43,.218,cold?"#235364":"#6c2d26")
            stripe(x+.03,x+.2,-.43,.218,center)
            stripe(x+.057,x+.106,-.43,.212,edge)
            stripe(x+.065,x+.084,-.43,.21,"#eafffc")
            stripe(x-.012,x+.262,-.46,-.399,"#819597")
            stripe(x-.012,x+.262,.154,.23,"#455863")
            stripe(x,x+.25,-.384,-.35,ink)
        }
        stripe(.145,.85,-.129,-.078,"#1b303a")
        stripe(.145,.85,-.129,-.119,"#6c878c")
        stripe(.34,.66,.242,.266,ink)
    }
}

// The same chassis carries the live sentry and the exposed pickup.
// The fins open on the host's twenty charge ticks and fold on interruption.
function sentry(c,armour,charge,unit) {
    const heat=charge/20, live=armour>0, detailed=unit>=39
    const light=live ? heat>.65?"#ffbb57":"#ff7354" : "#6affde"
    const face=(ink,points)=>Art.polygon(c,ink,points)
    const iron="#091319"
    Art.glow(c,0,0,24,22,light,live ? .33+heat*.45:.64)
    if(!live) {
        for(const side of [-1,1]) {
            c.save();c.scale(side,1)
            face(iron,[7,3,14,0,17,5,11,11,4,12])
            face("#547677",[8,6,14,2,15,5,8,10])
            c.restore()
        }

        return
    }
    if(charge) {
        face("#43ff6944",[-3,0,3,0,13+heat*8,24,-13-heat*8,24])
        c.strokeStyle=light;c.lineWidth=.5
        c.beginPath();c.moveTo(0,0);c.lineTo(17*Math.sin(heat*6.28),24);c.stroke()
        c.beginPath();c.arc(0,0,21,-Math.PI/2,Math.PI*(heat*2-.5));c.lineWidth=1.2;c.stroke()
    }
    for(const side of [-1,1]) {
        c.save();c.scale(side,1);c.rotate(-.49*heat)
        face(iron,[2,-4,12,-10,18,-7,16,5,10,9,3,4])
        face("#456276",[4,-3,12,-9,17,-6,15,1,7,5])
        face("#c5d6cd",[6,-3,12,-9,17,-6,13,-6])
        face("#a94320",[11,-4,17,-6,15,2,11,5])
        face(light,[12,-4,17,-6,16,-3,12,-1])
        if(detailed) {
            face(iron,[7,-2,10,-4,12,4,10,6])
            face("#ffbe6b",[13,1,16,-1,15,3,12,5])
            face("#e9edd6",[9,8,14,5,12,8,9,10])
        }
        c.restore()
    }
    face(iron,[-10,-4,-6,-10,5,-10,10,-4,8,6,3,10,-4,10,-8,6])
    face("#8fa5a0",[-10,-4,-5,-10,4,-10,9,-4,5,-6,0,-8,-6,-6])
    face("#41535a",[-9,0,-5,5,5,5,9,0,7,6,2,9,-3,9,-7,6])
    c.save()
    c.rotate(heat*1.6)
    if(detailed)for(let i=0;i<6;i++){
        c.rotate(Math.PI/3)
        face(i%2?"#af502a":"#f0974a",[-4,-6,0,-7.7,3.8,-6,.8,-5,-2,-4])
    }
    c.restore()
    c.fillStyle=iron;c.beginPath();c.arc(0,0,5.55,0,Math.PI*2);c.fill()
    const aperture=3.1+heat*1.9
    c.fillStyle=light;c.beginPath();c.arc(0,0,aperture,0,Math.PI*2);c.fill()
    c.fillStyle="#a32b18";c.beginPath();c.arc(.3,.4,aperture*.73,0,Math.PI*2);c.fill()
    c.fillStyle="#fff5c3";c.fillRect(-2,-.75,4,1.5)
    if(detailed) {
        c.fillStyle="white";c.fillRect(-2,-2.7,1.35,1)
        Art.glow(c,0,0,7+heat*4,7+heat*4,light,.4+heat*.4)
    }
    c.fillStyle="#112129";c.fillRect(-armour*2.7-1,-15,armour*5.4+2,3.6)
    c.fillStyle="#ffedc8"
    for(let i=0;i<armour;i++)c.fillRect(i*5.4-armour*2.7+.35,-14.3,4.7,2.1)
}

// The casualty stays in the room. Keep the rescue cross above the silhouette.
function fallen(c,ink) {
    c.fillStyle="#b5071016";c.beginPath();c.ellipse(-40,-4,80,16);c.fill()
    Art.polygon(c,"#102329",[-34,-3,-28,-14,-8,-15,3,-10,19,-16,35,3,14,4,7,0,-4,6,-29,6])
    Art.polygon(c,"#889c92",[-32,-11,-20,-16,-14,-9,-17,1,-29,2])
    Art.polygon(c,ink,[-14,-9,-6,-13,4,-8,-4,-4,-13,-5])
    c.fillStyle="#192431";c.beginPath();c.arc(0,-29,17,0,Math.PI*2);c.fill()
    c.fillStyle="#ff927b";c.fillRect(-11,-33,22,8);c.fillRect(-4,-40,8,22)
}
