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
function bay(c,band,stripe,material,roof,far,shade,ink,face,rack) {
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
        stripe(.062,.927,roof+.174,.214,shade?"#213439":"#455758")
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
        stripe(.14,.84,-.75,.112,steel)
        stripe(.43,.48,-.75,.112,"#172226")
        stripe(.19,.35,-.65,-.42,"#112125")
        stripe(.64,.8,-.25,-.08,"#132225")
        stripe(.67,.77,-.21,-.19,ink)
        stripe(.15,.84,-.048,-.02,"#293a3e")
    } else {
        stripe(.126,.864,-.26,.14,"#0f1d22")
        c.beginPath()
        for(let i=0;i<5;i++)stripe(.16,.83,i*.069-.224,i*.069-.194)
        c.fillStyle=steel;c.fill()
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

// Independent articulated joints share the distance-based stride of Neon Tag.
function scout(c,yaw,front,stride,fire,lit,guard) {
    const dark="#091720", cloth="#384e53", armour="#b0beb4", stripe="#ffac46"
    c.fillStyle="#88050d12";c.beginPath();c.ellipse(-31,41,62,11);c.fill()
    for(const side of [-1,1]) {
        const swing=side*stride,x=side*10+swing*yaw*12,up=8*Math.max(0,swing)
        c.strokeStyle=dark;c.lineWidth=13
        c.beginPath();c.moveTo(side*8,6);c.lineTo(x+yaw*5,25-up);c.lineTo(x,42-up);c.stroke()
        c.fillStyle=cloth;c.fillRect(x-5,16-up,10,16)
        c.fillStyle=armour;c.fillRect(x-5,21-up,10,5)
        c.fillStyle=dark;c.fillRect(x-7+yaw*3,40-up,15,7)
    }
    c.translate(0,-Math.abs(stride)*2)
    Art.polygon(c,dark,[-18,-20,-9,-26,10,-26,19,-18,14,12,-14,12])
    Art.polygon(c,cloth,[-15,-16,10,-20,15,3,-11,5])
    for(const side of [-1,1]){
        const x=side*19
        c.fillStyle=dark;c.fillRect(x-6,-16,13,25)
        Art.polygon(c,armour,[x-7,-11,x-4,-18,x+3,-18,x+7,-13,x+6,-6,x-5,-6])
        Art.polygon(c,"#687f80",[x+3,-18,x+7,-13,x+6,-6,x+1,-6])
        c.fillStyle=lit;c.fillRect(x-6,-10,12,3)
        Art.polygon(c,cloth,[x-5,-5,x+4,-5,x+6,3,x-3,6])
        c.fillStyle=dark;c.fillRect(x-5,4,9,6)
        c.fillStyle="#536461";c.fillRect(x-4,5,7,2)
    }
    c.fillStyle="#151e21";c.fillRect(-16,6,32,6)
    c.fillStyle="#707b6d"
    for(const x of [-14,-6,6])c.fillRect(x,6,7,5)
    if(!front) {
        c.fillStyle=dark;c.fillRect(-13,-18,26,24)
        Art.polygon(c,"#617572",[-10,-13,-6,-17,7,-17,10,-13,10,3,-10,3])
        Art.polygon(c,"#374848",[-10,-5,10,-8,10,3,-10,3])
        c.fillStyle="#091313";c.fillRect(-8,-13,16,6)
        c.fillStyle="#75ffe0";c.fillRect(-6,-12,12,3)
        c.fillStyle=stripe;c.fillRect(-7,-3,3,5);c.fillRect(-2,-3,3,5)
        c.fillStyle=dark;c.fillRect(-14,-31,2,18)
    } else {
        c.fillStyle=lit;c.fillRect(-10,-13,9,3)
        c.fillStyle=dark;c.fillRect(-15,-6,32,8)
        c.fillStyle=armour;c.fillRect(-12,-5,8,7)
    }
    const sign=yaw<0?-1:1, muzzle=sign*22+yaw*13
    c.fillStyle=dark;c.fillRect(Math.min(0,muzzle),fire?-9:-6,Math.abs(muzzle),7)
    c.fillStyle=fire?"#fff4bd":"#91a7a5";c.fillRect(muzzle-3,fire?-10:-7,7,5)
    c.translate(yaw*5,fire?-2:0)
    c.scale(.88,.96)
    Art.polygon(c,dark,[-15,-35,-9,-45,6,-45,14,-38,15,-26,8,-19,-9,-19,-15,-25])
    Art.polygon(c,armour,[-13,-34,-6,-43,6,-43,12,-36,10,-27,-10,-27])
    Art.polygon(c,"#577273",[4,-43,12,-36,10,-27,3,-27])
    Art.polygon(c,"#f2f1cc",[-12,-35,-6,-43,3,-43,-6,-39])
    c.fillStyle=stripe;c.fillRect(-12,-36,24,4)
    c.fillStyle="#0a151b";c.fillRect(-15,-33,4,9);c.fillRect(11,-33,4,9)
    if(front || Math.abs(yaw)>.65) {
        c.fillStyle="#0d222c";c.fillRect(-12+yaw*6,-34,24,9)
        c.fillStyle=guard?"#e8ffff":"#71edd8";c.fillRect(-10+yaw*6,-33,17,3)
        c.fillStyle="#316669";c.fillRect(-10+yaw*6,-30,13,3)
        c.fillStyle="#647075";c.fillRect(-6+yaw*5,-26,12,7)
    } else {
        c.fillStyle="#28383e";c.fillRect(-7,-34,14,9)
        c.fillStyle=lit;c.fillRect(-5,-32,10,2)
    }
}

// Insulated pulse tool, with its sight line aligned to the central aim point.
function tool(c,ink) {
    Art.polygon(c,"#081318",[9,90,35,55,61,46,64,18,74,7,93,7,107,25,118,36,157,63,160,90])
    Art.polygon(c,"#4c6061",[39,88,64,46,71,22,98,22,145,59,160,90])
    Art.polygon(c,"#adbcad",[52,63,66,33,102,33,139,62,120,56,81,39,73,71])
    Art.polygon(c,"#172c34",[82,32,114,42,156,79,156,90,73,90])
    Art.polygon(c,"#c66a32",[95,48,116,54,151,87,135,90])
    for(let i=0;i<4;i++) {
        const x=94+i*9,y=56+i*8
        Art.polygon(c,"#0d181b",[x,y,x+12,y+4,x+17,y+10,x+6,y+6])
    }
    c.fillStyle="#112028";c.fillRect(64,12,36,29)
    c.fillStyle="#7b918c";c.fillRect(67,14,30,22)
    c.fillStyle="#0b1c21";c.fillRect(69,16,25,17)
    c.fillStyle=ink;c.fillRect(72,20,19,3);c.fillRect(80,19,2,10)
    c.fillStyle="#11212b";c.fillRect(68,47,26,32)
    c.fillStyle=ink
    for(let j=0;j<4;j++)c.fillRect(72,51+j*6,18-j*3,3)
    Art.polygon(c,"#7f573d",[0,90,16,66,36,52,54,53,67,76,59,90])
    for(let i=0;i<3;i++) {
        const x=21-i*7,y=65+i*7
        Art.polygon(c,"#352c2a",[x,y,x+24,y+1,x+31,y+8,x-2,y+5])
    }
}
