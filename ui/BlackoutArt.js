.pragma library
.import "ArcadeScenery.js" as Art

// The same clipped world panels and depth samples serve both first-person games.
// Blackout is an enclosed utility station. All fittings stay in world coordinates.

// Match the cold vault, forge, garden and switchyard to the host's two
// ramp elevations and to the outer edge of the insertion chamber.
const palette=["#ffcb71","#6fdfff","#ff884d","#9cf99a","#c4a0ff"]
function sector(x,y,{n,wing,edge}) {
    if(y<=wing)return 1
    if(y>=n-wing-1)return 2
    return x<n/2-edge-.5 ? 3 : x>n/2+edge-.5 ? 4 : 0
}

// Low skylight over the garden, suspended power rails over the switchyard.
// Keep the reactor's circular opening clear. The central ring provides its
// own lighting, so there is no second grid of lamps behind it.
function serviceDeck(panel,x,y,{n,wing,edge},roof) {
    const centre=n*.5, span=wing+.5
    const a=centre-edge-.5, b=n-a, lo=Math.max(0,Math.floor(x)-7), hi=Math.min(n,Math.ceil(x)+7)
    for(const cold of [true,false]) {
        const start=cold ? 0:n-span, end=start+span
        if(y<start-7 || y>end+7)continue
        panel(lo,hi,start,end,roof,roof,cold?"#183557":"#411d25")
        const edge=cold ? wing-2 : n-wing+2
        const d=cold ? 1 : -1
        panel(lo,hi,edge,edge+d*.43,.34,.34,"#101a23")
        panel(lo,hi,edge+d*.09,edge+d*.28,.34,.34,cold?"#32a6ce":"#d95625")
        panel(lo,hi,edge+d*.15,edge+d*.215,.34,.34,cold?"#e1ffff":"#fff7ad")
        if(cold) {
            for(let j=1;j<span;j+=2){
                panel(lo,hi,j,j+.52,roof,roof-.09,"#081d30")
                panel(lo,hi,j+.28,j+.44,roof-.05,roof-.075,"#a3ebff")
            }
        } else {
            for(let i=lo-lo%3;i<hi;i+=3) {
                panel(i,i+.85,start,end,roof-.1,roof-.1,"#170e1b")
                panel(i+.08,i+.44,start,end,roof-.11,roof-.11,"#92321d")
                panel(i+.1,i+.21,start,end,roof-.12,roof-.12,"#ffab5c")
            }
        }
    }
    const near=Math.max(span,Math.floor(y)-7), far=Math.min(n-span,Math.ceil(y)+7)
    if(near>=far)return
    if(lo<a) {
        panel(lo,a,near,far,roof,roof,"#144337")
        for(let j=Math.ceil(near/3)*3;j<far;j+=3) {
            if(j+.8>n-span)continue
            panel(lo,a,j,j+.78,roof,roof-.19,"#246052")
            panel(lo,a,j+.55,j+.78,roof-.13,roof-.19,"#b2f6c0")
            panel(lo,a,j+.78,j+.96,roof-.19,roof,"#081e21")
        }
    }
    if(hi>b) {
        panel(b,hi,near,far,roof,roof,"#251e41")
        for(let i=b+.5;i<hi;i+=2.5) {
            panel(i,i+.72,near,far,roof-.23,roof-.23,"#100e20")
            panel(i+.04,i+.16,near,far,roof-.24,roof-.24,"#9567d4")
            panel(i+.48,i+.56,near,far,roof-.24,roof-.24,"#d4b8ff")
        }
    }
    // Channelled deck edging leads to the two side halls. Stop at
    // the foot of the ramps to preserve the elevation change.
    const bottom=span+2, end=n-bottom
    if(lo<a && x<a+5) {
        panel(1,a,bottom,end,0,0,"#47124c35")
        panel(a-1.23,a-1,bottom,end,0,0,"#071f23")
        panel(a-1.18,a-1.13,bottom,end,0,0,"#7ab489")
    }
    if(hi>b && x>b-5) {
        panel(b,n-1,bottom,end,0,0,"#4f2c2351")
        for(const i of [b+.32,b+.83]) {
            panel(i,i+.18,bottom,end,0,0,"#161929")
            panel(i+.04,i+.08,bottom,end,0,0,"#ab8ae4")
        }
    }
    for(const j of [span+1,n-span-1.42]){
        if(j>=near && j<far) {
            panel(a,b,j,j+.42,roof-.18,roof-.18,"#0c1a21")
            panel(a,b,j+.11,j+.19,roof-.19,roof-.19,"#89f4e3")
        }
    }
}

// Silhouettes belong to the wall, so they cannot obstruct movement or
// suggest a gap where the host has solid cover.
function exhibit(poly,stripe,zone,k,ink) {
    if(zone===3) {
        // Hydroponic bays. Layer the silhouettes behind sloped glass.
        poly("#0c3c39",[.08,.22,.08,-.32,.22,-.58,.78,-.58,.92,-.32,.92,.22])
        stripe(.24,.76,-.55,-.49,"#83eac1")
        for(let i=0;i<3;i++) {
            const x=.25+i*.24, h=.21+(k*7+i*2)%5*.084
            const light=i===1 ? "#95ec76":"#4cb486"
            poly("#538768",[x-.02,.16,x-.01,.13-h,x+.015,.13-h,x+.012,.16])
            for(let s=0;s<3;s++) {
                const y=.15-h*s*.33, d=(s+i+k)%2 ? .14:-.14
                poly(light,[x,y,x+.22*d,y-.104,x+d,y-.15,x+.81*d,y-.04])
                poly("#1b6853",[x,y,x+d,y-.15,x+.81*d,y-.04])
            }
            if(i===k%3)poly("#ffab55",[x,.17-h,x-.068,.08-h,x+.012,.106-h,x+.06,.06-h,x+.046,.14-h])
        }
        stripe(.08,.92,.155,.235,"#52746a")
        stripe(.09,.91,.16,.177,"#a3d8b0")
        poly("#3e8effdc",[.12,-.28,.25,-.52,.38,-.52,.12,.04])
        stripe(.72,.74,-.49,.156,"#093436")
    } else if(zone===4) {
        // Porcelain insulators and a luminous zigzag between copper contacts.
        poly("#332752",[.09,-.5,.9,-.5,.9,.13,.8,.22,.18,.22,.09,.13])
        for(const x of [.22,.78]) {
            stripe(x-.04,x+.04,-.58,.16,"#bc7549")
            for(let j=0;j<4;j++) {
                const y=j*.135-.412
                poly("#836ec0",[x-.117,y,x-.083,y-.065,x+.083,y-.065,x+.117,y,x+.06,y+.028,x-.06,y+.028])
                stripe(x-.106,x+.106,y-.024,y,"#d1c3fa")
            }
            stripe(x-.09,x+.09,.08,.19,"#101a2d")
        }
        poly("#ac7aff",[.54,-.437,.357,-.09,.49,-.09,.42,.12,.651,-.184,.51,-.184])
        poly("#faf3ff",[.54,-.437,.407,-.129,.54,-.129,.42,.12,.59,-.163,.483,-.163])
        stripe(.18,.82,-.51,-.476,ink)
    } else if(zone===1) {
        // Frosted observation port, staggered crystal strata behind it.
        poly("#6997b3",[.07,-.38,.22,-.578,.78,-.578,.93,-.38,.93,.12,.78,.228,.22,.228,.07,.12])
        poly("#124265",[.099,-.36,.24,-.545,.76,-.545,.90,-.36,.90,.09,.75,.19,.25,.19,.099,.09])
        for(let i=0;i<4;i++) {
            const x=.24+i*.16, y=-.12-((i*3+k)%5)*.081
            poly("#55c5ff",[x-.13,.11,x-.08,y+.105,x,y,x+.067,y+.12,x+.11,.11])
            poly("#20629b",[x,y,x+.067,y+.12,x+.11,.11,x+.004,.11])
            poly("#daffff",[x-.08,y+.105,x,y,x+.067,y+.12,x+.013,y+.078])
        }
        stripe(.18,.82,.08,.13,"#081e3a")
        stripe(.24,.76,.122,.153,ink)
        poly("#47aeefff",[.15,-.31,.29,-.5,.43,-.5,.15,-.014])
    } else {
        // Hexagonal kiln, hot centre, two staggered armoured baffles.
        poly("#692327",[.08,.204,.08,-.27,.28,-.515,.72,-.515,.92,-.27,.92,.204])
        poly("#ff632a",[.16,.19,.16,-.25,.34,-.431,.66,-.431,.84,-.25,.84,.19])
        poly("#ffc243",[.18,.19,.29,-.19,.46,.008,.59,-.32,.77,.186])
        stripe(.16,.84,.095,.181,"#fff4a8")
        for(let i=0;i<4;i++)stripe(.22+i*.158,.28+i*.158,-.43,.176,"#3e252a")
        stripe(.08,.92,-.065,.01,"#391c21")
        stripe(.08,.92,-.006,.015,ink)
        stripe(.084,.92,.166,.196,"#ac4721")
    }
}

// Low plant beds and cable trays carry the islands' overhead structures.
// Even at their lowest point these surfaces cover the eye and weapon line.
function pedestal(band,stripe,poly,zone,roof,ink,finish,large) {
    const garden=zone===3
    band(roof,.5,"#09181e")
    band(roof+.018,roof+.097,garden?"#456358":"#646075")
    band(roof+.034,roof+.054,ink)
    band(roof+.13,.34,finish)
    band(.39,.412,ink)
    if(!large)return
    if(garden) {
        poly("#1c4438",[.06,-.12,.94,-.12,.8,.28,.2,.28])
        poly("#37665b",[.12,-.115,.88,-.115,.76,.237,.27,.237])
        poly("#173938",[.14,-.095,.84,-.095,.78,-.012,.21,-.012])
        stripe(.41,.6,.129,.15,ink)
        for(const x of [.16,.79]) {
            poly("#0a3f34",[x-.12,-.29,x+.16,-.29,x+.06,-.12,x+.1,-.002,x-.01,-.047])
            poly("#6fb155",[x-.085,-.29,x+.07,-.29,x-.03,-.12])
        }
    } else {
        for(let i=0;i<4;i++) {
            const x=.1+i*.208
            poly("#140f23",[x,-.142,x+.16,-.142,x+.13,.29,x+.018,.29])
            stripe(x+.046,x+.117,-.092,.218,"#814b47")
            stripe(x+.053,x+.081,-.092,.218,"#dc9767")
        }
        stripe(.043,.95,.02,.081,"#18192c")
        stripe(.053,.91,.034,.054,ink)
    }
}

// One perspective-correct face. Skip fine fittings on distant walls.
function bay(c,band,stripe,poly,material,roof,far,shade,ink,k,rack,finish,zone,large,rim) {
    const glass=material==="3", structural=material==="4"
    band(roof,.5,shade?"#12232b":"#33474a")
    band(roof,roof+.06,"#0a161c")
    band(.32,.5,"#101a20")
    band(.398,.427,ink)
    if(far)return
    const steel=shade?"#36484d":"#586b6c"
    // In a narrow strip most window dividers and bolts fall below a pixel.
    // Keep the frame and the sector lights, including on oblique faces.
    if(!large) {
        stripe(.06,.94,roof+.17,.22,glass ? "#235058" : steel)
        stripe(.16,.71,roof+.1,roof+.14,ink)
        return
    }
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
    } else if(zone && !structural && (rim ? (zone===3 || k%2===0) : k===0 || k===3)) {
        exhibit(poly,stripe,zone,k,ink)
    } else if(zone===4 && !structural) {
        stripe(.1,.87,-.37,.16,"#1d1b32")
        stripe(.13,.74,-.324,-.26,"#89663d")
        for(let i=0;i<3;i++) {
            const x=.28+i*.19
            stripe(x,x+.09,-.32,.19,"#80554b")
            stripe(x,x+.038,-.32,.19,"#cc9175")
        }
        stripe(.1,.87,-.148,-.035,"#0d0e25")
        stripe(.16,.77,-.124,-.097,"#9d89ff")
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
    stripe(.13,.78,roof+.085,roof+.143,"#09151a")
    stripe(.15,.29,roof+.1,roof+.128,ink)
    if(k!==2)stripe(.32,.75,roof+.1,roof+.128,k===0?"#ffeac2":"#abdad5")
    c.beginPath()
    for(let i=0;i<3;i++)stripe(.085+i*.068,.12+i*.068,.347,.388)
    c.fillStyle="#e9b55f";c.fill()
    if(k===1 || k===4) {
        stripe(.78,.93,.205,.44,"#16252b")
        stripe(.8,.914,.23,.391,"#73543d")
        stripe(.825,.889,.255,.353,"#141d24")
        stripe(.824,.888,.281,.304,ink)
        stripe(.06,.17,roof+.03,-.12,"#19272d")
        stripe(.085,.126,roof+.06,-.22,"#91593e")
    }
}

// The same perspective transform draws the rim, glass and rotor on a wall.
// Polygon coordinates are local to the panel, so a partially hidden turbine
// does not shrink as someone walks past the doorway.
function machinery(poly, stripe, ink, cold, rotor, live) {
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
        if(live)return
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
        if(!live) {
            stripe(.145,.85,-.129,-.078,"#1b303a")
            stripe(.145,.85,-.129,-.119,"#6c878c")
        }
        stripe(.34,.66,.242,.266,ink)
    }
}

// The static housing and its moving parts share the same centre. One blade
// carries a warning stripe, making the direction readable at a low frame rate.
function impeller(c) {
    c.translate(64,64)
    for(let i=0;i<7;i++) {
        c.rotate(Math.PI*2/7)
        Art.polygon(c,"#17272d",[6,1,43,-35,62,-4,54,10,19,13])
        Art.polygon(c,"#557880",[9,1,46,-34,62,-7,54,5,21,10])
        Art.polygon(c,"#a4c4bf",[9,1,46,-34,49,-29,24,-6])
        Art.polygon(c,"#345559",[19,7,60,-11,53,4,22,10])
        if(!i)Art.polygon(c,"#ffb34e",[38,-25,46,-34,61,-8,55,2,47,5])
    }
    for(const [r,ink] of [[22,"#06161e"],[18,"#749294"],[14,"#293f46"],[8,"#ffca73"]]) {
        c.fillStyle=ink;c.beginPath();c.arc(0,0,r,0,Math.PI*2);c.fill()
    }
    c.fillStyle="#e9ffff";c.fillRect(10,-2,6,4)
}

function press(c) {
    Art.polygon(c,"#08191f",[0,0,128,0,128,20,115,30,13,30,0,20])
    c.fillStyle="#935435";c.fillRect(3,3,122,16)
    c.fillStyle="#ffc15a";c.fillRect(3,3,122,3)
    for(let i=10;i<112;i+=20)
        Art.polygon(c,"#2b2725",[i+6,6,i+15,6,i+8,18,i-1,18])
    c.fillStyle="#789595";c.fillRect(14,22,100,4)
}

// The same chassis carries the live sentry and the exposed pickup.
// The fins open on the host's twenty charge ticks and fold on interruption.
// Match the pursuing drone's swept wings on the map and the noise meter.
function wings(c,x,y,r,ink) {
    c.save(); c.translate(x,y); c.scale(r/10,r/10)
    Art.polygon(c,ink,[-10,-6,-2,-3,0,-6,2,-3,10,-6,7,2,0,6,-7,2])
    Art.polygon(c,"#211925",[-4,-1,4,-1,0,3])
    c.restore()
}
function sentry(c,armour,charge,unit,mode,drone,position) {
    const heat=charge/20, live=armour>0, detailed=unit>=39
    const scanning=drone && live && !charge && mode==="-"
    const light=mode==="H"?"#89eeff":mode==="E"?"#d898ff":scanning?"#ffcb70":live ? heat>.65?"#ffbb57":"#ff7354" : "#6affde"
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
    // Tie the scanner to the existing movement snapshots. No idle redraw.
    if(scanning && unit>=13) {
        const x=12*Math.sin(position*1.6)
        face("#39ffca69",[-2,1,2,1,x+8,26,x-8,26])
        c.strokeStyle="#edffda8b";c.lineWidth=1.2
        c.beginPath();c.moveTo(x-7,26);c.lineTo(x+7,26);c.stroke()
    }
    if(charge) {
        face("#43ff6944",[-3,0,3,0,13+heat*8,24,-13-heat*8,24])
        c.strokeStyle=light;c.lineWidth=.5
        c.beginPath();c.moveTo(0,0);c.lineTo(17*Math.sin(heat*6.28),24);c.stroke()
        c.beginPath();c.arc(0,0,21,-Math.PI/2,Math.PI*(heat*2-.5));c.lineWidth=1.2;c.stroke()
    }
    for(const side of [-1,1]) {
        c.save();c.scale(side,1);c.rotate(-.49*heat)
        if(drone) {
            face(iron,[6,-4,25,-17,20,1,7,8])
            face("#906048",[8,-4,23,-14,18,0,9,3])
            face("#ffc488",[10,-5,23,-14,18,-7])
            face(light,[11,1,19,-3,17,1,10,5])
            c.restore()
            continue
        }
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

// A thermal suit, a barrier projector and a lifting chevron share the same
// ground contact and are occluded by the existing depth buffer.
function cacheMark(c,r) {
    Art.polygon(c,"#221b19",[-r,-r*.55,0,-r*1.25,r,-r*.55,r,r*.55,0,r*1.25,-r,r*.55])
    Art.polygon(c,"#ffbc51",[-r*.8,-r*.45,0,-r,r*.8,-r*.45,r*.8,r*.45,0,r,-r*.8,r*.45])
    c.fillStyle="#37271a"
    c.fillRect(-r*.53,-r*.15,r*1.06,r*.3);c.fillRect(-r*.15,-r*.55,r*.3,r*1.1)
}

// A low cyan magazine rack and an amber optional data capsule. Keep both
// pinned to the projected floor and inside the existing wall clip.
function cache(c,size,points) {
    c.scale(size/40,size/40)
    const ink=points ? "#ffbd56" : "#62ebfa"
    c.fillStyle="#9f05121a";c.beginPath();c.ellipse(-31,-5,62,12);c.fill()
    Art.polygon(c,"#13252e",[-23,-23,-13,-31,17,-31,23,-23,22,-4,17,0,-18,0,-23,-4])
    Art.polygon(c,"#45626a",[-21,-23,-12,-30,15,-30,21,-23])
    c.fillStyle=ink;c.fillRect(-21,-22,42,3)
    c.fillStyle="#75929b";c.fillRect(-19,-16,4,13);c.fillRect(15,-16,4,13)
    if(points) {
        cacheMark(c,8)
        c.fillStyle="#ffdc85";c.font="bold 18px sans-serif";c.textAlign="center"
        c.fillText("+"+points,0,-35)
    } else for(const x of [-10,-2,6]) {
        c.fillStyle=ink;c.fillRect(x,-15,4,10);c.fillRect(x+1,-17,2,3)
    }
}

function beacon(c,size,stage,held,ink,freight) {
    c.scale(size/46,size/46)
    c.fillStyle="#a1091520";c.beginPath();c.ellipse(-35,-8,70,17);c.fill()
    c.strokeStyle=ink;c.lineWidth=2;c.stroke()
    for(const side of [-1,1]) {
        c.fillStyle=ink;c.fillRect(side*27-2,-14,4,14)
        Art.glow(c,side*27,-14,10,7,ink,.56)
    }
    if(freight) {
        if(stage===1) {
            Art.polygon(c,"#63548b",[-20,-30,0,-39,20,-30,20,-9,0,0,-20,-9])
            Art.polygon(c,"#ad9ae0",[-20,-30,0,-39,20,-30,0,-21])
            Art.polygon(c,"#362951",[0,-21,20,-30,20,-9,0,0])
            Art.polygon(c,"#e8dcff",[-13,-33,-8,-35,12,-26,12,-13,7,-11,7,-24])
            c.fillStyle=ink;c.fillRect(-15,-19,8,4)
        } else {
            c.fillStyle="#7261ac";c.fillRect(-24,-12,48,9)
            c.fillStyle=ink;c.fillRect(-20,-12,40,2)
            for(const y of [-52,-38])Art.polygon(c,ink,[-16,y,0,y+9,16,y,16,y+7,0,y+17,-16,y+7])
        }
        return
    }
    if(stage===1) {
        Art.polygon(c,"#172635",[-20,-1,-17,-15,-10,-21,8,-20,17,-12,20,-1,7,-4,0,-12,-6,-5])
        Art.polygon(c,"#f1783b",[-18,-9,-20,-26,-9,-35,7,-34,15,-26,19,-9,10,-10,5,-21,-4,-15,-8,-8])
        Art.polygon(c,"#ffd081",[-16,-26,-11,-33,2,-30,-7,-15,-14,-13])
        c.fillStyle="#2b2228";c.beginPath();c.arc(-3,-36,12,0,Math.PI*2);c.fill()
        c.fillStyle="#ffc063";c.beginPath();c.arc(-3,-37,10,0,Math.PI*2);c.fill()
        c.fillStyle="#173645";c.fillRect(-10,-40,15,8)
        c.fillStyle="#c7edff";c.fillRect(-9,-39,8,2)
        c.fillStyle="#fffbe0";c.fillRect(-4,-63,4,14);c.fillRect(-9,-58,14,4)
        return
    }
    c.lineWidth=3
    if(stage===2) {
        c.fillStyle="#142a37"
        c.beginPath();c.arc(0,-29,18,0,Math.PI*2);c.fill()
        c.strokeStyle="#496773";c.stroke()
        c.strokeStyle=ink
        c.beginPath();c.arc(0,-29,18,-Math.PI/2,Math.PI*(2*held-.5));c.stroke()
        Art.polygon(c,ink,[-9,-34,0,-38,9,-34,7,-24,0,-18,-7,-24])
    } else for(const y of [-20,-33,-46])
        Art.polygon(c,ink,[-15,y,0,y-9,15,y,15,y+6,0,y-2,-15,y+6])
}
