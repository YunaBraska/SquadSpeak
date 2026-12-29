.pragma library
.import "ArcadeScenery.js" as Art

const kits = {
    medic:    {symbol:"revive", color:"#82ffd3", shell:"#e5ece5"},
    hacker:   {symbol:"hack", color:"#55ddff", shell:"#52a4af"},
    scout:    {symbol:"sonar", color:"#df9cff", shell:"#a387c9"},
    guard:    {symbol:"defense", color:"#89baff", shell:"#6089b4"},
    saboteur: {symbol:"impact", color:"#ff8962", shell:"#c26444"},
    supplier: {symbol:"supply", color:"#ffda77", shell:"#c59951"}
}

// The slide, grips and emitter are drawn once at display size. The scene
// graph translates their textures during kick and return, independently of aim.
function tool(c,rescue,ink,role) {
    const kit=rescue && kits[role]
    const dark=rescue?"#081518":"#090e25", metal=rescue?"#637879":"#586898"
    const edge=rescue?"#dce4cb":"#d6edff", trim=kit ? kit.color : rescue ? "#e37730":"#8893e4"
    const face=(colour,path)=>Art.polygon(c,colour,path)
    // 240 x 128. A narrow, forward-pointing barrel flares into a two-handed grip.
    const steel=c.createLinearGradient(64,0,176,0)
    for(const [stop,col] of [[0,dark],[.21,metal],[.27,edge],[.36,metal],[.52,dark],[.75,metal],[.9,dark],[1,metal]])
        steel.addColorStop(stop,col)
    face(dark,[0,128,26,93,61,73,78,38,95,33,102,7,111,3,135,3,146,18,151,35,170,45,190,78,219,94,240,128])
    face(steel,[51,127,81,42,99,36,105,9,133,9,143,41,161,49,185,128])
    face(dark,[86,126,97,51,108,32,132,32,152,66,167,128])
    for(const sign of [-1,1]) {
        c.save();c.translate(120,0);c.scale(sign,1)
        // Grip, gauntlet and separate knuckle plates.
        face(rescue?"#65351e":"#203059",[59,128,68,82,91,92,115,128])
        for(let i=0;i<3;i++) {
            const x=58+i*4,y=85+i*14
            face(dark,[x,y,x+13,y-5,x+27,y+4,x+32,y+16,x,y+14])
            face(rescue?"#8e6242":"#46527e",[x+2,y+2,x+12,y-3,x+25,y+5,x+27,y+10,x+12,y+4,x+2,y+9])
            face(rescue?"#d0a47e":"#83a3d8",[x+2,y+2,x+12,y-3,x+18,y+1,x+12,y,x+2,y+6])
        }
        face("#0b1626",[19,128,26,46,46,37,74,79,64,128])
        face(metal,[23,119,29,47,45,41,62,70,43,122])
        face(edge,[30,49,45,41,55,59,45,46,32,54,24,107])
        if(rescue) {
            face(trim,[49,126,60,74,70,83,60,126])
            for(let i=0;i<4;i++){
                const y=76+i*11,x=51-i*2.7
                face(dark,[x,y,x+7,y-3,x+6,y+3,x-1,y+7])
            }
            c.fillStyle="#132827";c.fillRect(30,56,11,38)
            for(let i=0;i<4;i++){c.fillStyle=i===0?ink:"#78918a";c.fillRect(32,59+i*9,7,4)}
        } else {
            face("#182640",[28,115,33,59,44,49,53,64,40,114])
            face(ink,[29,112,35,61,44,54,49,63,38,112])
            face("#daffff",[36,63,44,55,37,66,32,105])
            face(trim,[45,122,58,77,68,83,55,122])
            Art.glow(c,41,76,23,39,ink,.23)
        }
        face("#788897",[42,128,45,117,63,121,63,128])
        c.fillStyle=dark;c.fillRect(49,122,4,4)
        c.restore()
    }
    // A sight with occlusion around the aperture and an inset power cell.
    if(rescue) {
        face(dark,[95,45,97,13,104,4,139,4,147,14,147,44])
        face("#b2baa2",[98,22,101,12,107,7,138,7,143,13,143,29,139,15,105,15,99,29])
        c.fillStyle="#485d5c";c.fillRect(99,18,44,23)
        c.fillStyle="#051619";c.fillRect(103,14,36,23)
        c.fillStyle=ink;c.fillRect(107,23,28,2);c.fillRect(120,21,2,11)
        face("#6e8780",[104,15,129,15,108,21])
        face(trim,[93,93,97,59,106,48,100,86])
        face(trim,[138,50,151,70,162,112,147,86])
        if(kit) {
            // Fixed hardware silhouettes keep the kit identifiable with the
            // ability on cooldown, even without reading the role colour.
            if(role==="medic") {
                face(dark,[40,79,44,47,63,43,69,76])
                c.fillStyle=trim;c.fillRect(45,58,18,6);c.fillRect(51,52,6,18)
            } else if(role==="scout") {
                c.fillStyle=dark;c.beginPath();c.arc(55,56,17,0,Math.PI*2);c.fill()
                c.strokeStyle=trim;c.lineWidth=3
                for(const r of [6,12]){c.beginPath();c.arc(55,56,r,0,Math.PI*2);c.stroke()}
                c.fillStyle=edge;c.fillRect(51,50,4,4)
            } else if(role==="guard") {
                for(const x of [0,1]) {
                    c.save();if(x){c.translate(240,0);c.scale(-1,1)}
                    face(dark,[19,89,22,44,58,33,69,51,53,93])
                    face(steel,[24,83,27,48,55,40,63,53,48,88])
                    face(trim,[27,49,55,40,58,44,27,54])
                    c.restore()
                }
            } else if(role==="hacker") {
                c.fillStyle=dark;c.fillRect(37,36,32,31);c.fillRect(39,10,5,30)
                c.fillStyle=trim;c.fillRect(39,10,5,7)
                for(let i=0;i<4;i++)c.fillRect(43+i*6,56-i*4,4,5+i*4)
            } else if(role==="supplier") {
                for(const x of [35,47,59]) {
                    c.fillStyle=dark;c.fillRect(x,39,12,35)
                    c.fillStyle=trim;c.fillRect(x+2,43,8,21);c.fillRect(x+3,39,6,3)
                }
            } else {
                face(dark,[30,49,54,30,74,47,63,72,37,71])
                face(trim,[35,50,51,36,53,47,65,41,48,64,46,52])
            }
        }
    } else {
        face(dark,[97,43,101,15,109,8,131,8,139,15,143,43,120,54])
        face(ink,[101,34,105,17,110,12,130,12,136,18,139,34,120,44])
        face("#20294b",[105,31,109,18,131,18,135,31,120,39])
        face("#ceffff",[108,17,112,13,129,13,131,17])
        face("#10142c",[102,52,120,61,138,52,146,85,120,103,94,85])
        Art.glow(c,120,25,30,17,ink,.3)
    }
    face("#040e1b",[100,128,103,70,110,60,133,60,145,128])
    face(metal,[101,128,104,69,110,61,133,61,137,69,111,66,106,128])
    for(let i=0;i<5;i++){
        c.fillStyle=ink;c.fillRect(112-i,73+i*10,17+i*2,4)
        c.fillStyle="#91ffffff";c.fillRect(112-i,73+i*10,12,1)
    }
    face("#070f19",[93,125,110,119,137,119,149,128,93,128])
}

// One transparent texture for the reflected light, plasma fork and muzzle.
function discharge(c,rescue) {
    const tone=rescue?"#ff992b":"#47edff", bright=rescue?"#fff0ab":"#cdfbff"
    c.translate(100,92)
    Art.glow(c,0,0,94,64,tone,.55)
    for(let i=0;i<8;i++){
        c.rotate(Math.PI/4)
        const r=i%2===0 ? 53:26
        Art.polygon(c,tone,[-8,4,0,-r,8,4])
        Art.polygon(c,bright,[-4,3,0,-r*.73,4,3])
    }
    Art.polygon(c,"#fffdf5",[-12,0,-6,-12,6,-12,12,0,5,11,-7,11])
    if(!rescue) {
        c.strokeStyle=bright;c.lineWidth=2
        c.beginPath();c.ellipse(-31,-13,62,26);c.stroke()
    }
}

// All poses use the same 100-unit silhouette and the same contact plane.
// Keep the team shell at range, reserve joints and material insets for close views.
// Shared pose, silhouette-specific kit. Skip small accessories beyond the
// existing detail cutoff rather than generating six full character atlases.
function pilot(c,rescue,turn,stride,reload,damage,ink,size,key,role) {
    const face=(colour,path)=>Art.polygon(c,colour,path)
    const front=Math.cos(turn)<0, yaw=Math.sin(turn), profile=Math.abs(yaw)
    const dark=rescue?"#09171d":"#090e29", steel=rescue?"#62797b":"#455176"
    const kit=rescue && kits[role]
    const armour=kit ? kit.shell : rescue?"#cfccb5":ink, edge=rescue?"#fff0c8":"#edffff"
    const shot=reload>=4, kick=reload===5?1:reload===4 ? .57:reload===3 ? .16:0
    const detail=size>=66
    c.fillStyle="#91040a18";c.beginPath();c.ellipse(-31,37,62,11);c.fill()
    // Ground light on the boots, below the darkest part of the cast shadow.
    if(detail) {
        face("#55070b16",[-16,42,3,11,26,10,37,20,19,32,14,43])
        if(!rescue)Art.glow(c,0,42,34,6,ink,.44)
    }
    if(detail && rescue) {
        // Twin pressure cylinders, high radio aerial and a work light.
        c.fillStyle=dark;c.fillRect(-21,-37,1.8,24)
        c.fillStyle="#ffab51";c.fillRect(-21,-37,1.8,3)
        for(const x of [-21,13]){
            c.fillStyle="#081618";c.fillRect(x-1,-23,10,30)
            c.fillStyle="#b06222";c.fillRect(x,-21,8,24)
            c.fillStyle="#fdb85e";c.fillRect(x+1,-22,4,23)
        }
    }
    for(const side of [-1,1]) {
        const swing=side*stride, up=Math.max(0,swing)*9
        const ankle=side*(11-profile*7)+yaw*swing*16, knee=side*12+yaw*(5+swing*5)
        const foot=43-up, bend=23-up*.6
        c.strokeStyle=dark;c.lineWidth=12;c.beginPath();c.moveTo(side*8,6)
        c.lineTo(knee,bend);c.lineTo(ankle,foot-4);c.stroke()
        face(dark,[ankle-6,foot-7,ankle+5,foot-7,ankle+7+yaw*5,foot-3,ankle+7+yaw*5,foot+2,ankle-7+yaw*4,foot+2])
        face(armour,[knee-6,bend-5,knee+6,bend-5,ankle+5,foot-9,ankle-3,foot-11])
        if(detail){
            face(steel,[side*6,10,side*13,8,knee+side*5,bend-5,knee-side*2,bend-6])
            face("#405668",[ankle-5,foot-7,ankle+3,foot-6,ankle+4+yaw*4,foot-3,ankle-5+yaw*4,foot-4])
            face(steel,[knee,bend-4,knee+6,bend-5,ankle+5,foot-9,ankle,foot-10])
            face(edge,[knee-6,bend-5,knee,bend-7,knee+5,bend-5,knee-5,bend-3])
            face(dark,[knee-5,bend-3,knee+4,bend-3,knee+3,bend+1,knee-3,bend+2])
            c.fillStyle=rescue?"#f5993f":ink;c.fillRect(knee-3,bend-2,5,1.5)
            face(rescue?"#886241":ink,[ankle-6+yaw*4,foot,ankle+7+yaw*5,foot,ankle+7+yaw*5,foot+2,ankle-6+yaw*4,foot+2])
        }
    }
    c.translate(-yaw*kick*3,-Math.abs(stride)*2+damage*2)
    c.rotate(stride*.05-damage*.16)
    const span=19-profile*6
    // Articulated shoulders: the outside arm leads the running cycle.
    for(const side of [-1,1]){
        const swing=stride*side
        c.save();c.scale(side,1);c.translate(span,-10+swing*2)
        c.rotate((front ? .2:-.1)+swing*yaw*.38+kick*.22)
        face(dark,[-5,-10,5,-11,11,-4,9,10,6,22,-4,20,-7,4])
        face(armour,[-5,-6,3,-9,9,-3,8,2,-5,4])
        if(detail){
            face(edge,[-6,-6,3,-10,9,-3,2,-6])
            face("#75101a30",[3,-8,9,-3,8,2,4,3])
            face(steel,[-4,8,6,6,5,14,-4,16])
            c.fillStyle=ink;c.fillRect(-2,9,7,2)
            face(key,[4,-9,10,-4,9,7,7,-1])
            if(rescue) {
                if(role==="guard") {
                    face(dark,[-7,-9,4,-13,15,-9,13,7,5,11,-4,5])
                    face(steel,[-5,-8,4,-10,12,-7,11,6,6,8,-2,4])
                    face(kit.color,[-4,-6,10,-6,9,-2,-4,-3])
                } else if(role==="medic") {
                    c.fillStyle=dark;c.fillRect(-4,-8,12,12)
                    c.fillStyle=kit.color;c.fillRect(-3,-4,10,4);c.fillRect(0,-7,4,10)
                } else {
                    c.fillStyle=kit ? kit.color : "#f48239";c.fillRect(-3,-4,10,3)
                    c.fillStyle="#142730";c.fillRect(0,-6,3,7)
                }
            } else {
                face(dark,[2,-8,10,-20,12,-9,7,-4])
                face(ink,[5,-9,10,-17,9,-9,7,-6])
            }
        }
        c.restore()
    }
    c.scale(1-profile*.24,1)
    face(dark,[-20,-14,-13,-23,10,-23,20,-14,14,10,9,15,-9,15,-15,10])
    face(steel,[-16,-12,0,-18,15,-12,10,3,-9,6])
    if(rescue && !front) {
        face(dark,[-14,6,-14,-14,-8,-21,9,-21,14,-15,14,6])
        face("#7d9289",[-12,5,-12,-12,-6,-17,9,-17,11,-13,11,5])
        c.fillStyle="#223938";c.fillRect(-10,-12,19,14);c.fillRect(-11,-28,2,13)
        c.fillStyle=kit ? kit.color : "#80ffca";c.fillRect(-7,-10,12,3)
        c.fillStyle="#fb9f47";c.fillRect(-7,-4,3,5);c.fillRect(-1,-4,3,5)
    } else {
        face(armour,[-17,-14,0,-8,17,-14,12,-4,0,3,-12,-4])
        face(edge,[-15,-14,0,-9,14,-14,0,-6])
        face(ink,[-10,1,0,6,10,1,9,5,0,10,-9,5])
        if(detail) {
            face("#6306122e",[17,-14,12,-4,0,3,0,-6])
            face("#8306112e",[-15,-14,15,-14,5,-9,-5,-9])
            if(rescue) {
                c.fillStyle="#303f41";c.fillRect(-13,4,26,8)
                for(const x of [-12,-3,6]){
                    c.fillStyle="#97a18f";c.fillRect(x,4,6,6)
                    c.fillStyle=dark;c.fillRect(x+1,6,4,2)
                }
            }
        }
    }
    if(kit) {
        face(kit.color,[-14,-12,0,-6,14,-12,11,-7,0,-1,-11,-7])
        if(!front && role==="medic") {
            c.fillStyle=dark;c.fillRect(-8,-16,16,16)
            c.fillStyle=kit.color;c.fillRect(-6,-10,12,4);c.fillRect(-2,-14,4,12)
        }
    }
    if(detail && role==="supplier") {
        for(const x of [-21,9]) {
            c.fillStyle=dark;c.fillRect(x,1,13,15)
            c.fillStyle="#986d38";c.fillRect(x+1,2,11,12)
            c.fillStyle=kit.color;c.fillRect(x+1,3,11,3);c.fillRect(x+5,4,3,5)
        }
    }
    c.scale(1/(1-profile*.24),1)
    // The visor recedes around the cheek in profile. The pack faces the viewer
    // when running away, so the pilot never appears to aim backwards.
    c.save();c.translate(yaw*6,-30-kick*2)
    c.scale(rescue ? .89:1.04,1)
    face(dark,[-20,-2,-13,-13,-5,-16,9,-15,19,-7,20,6,12,14,0,18,-15,12])
    face(armour,[-18,-3,-12,-12,-5,-14,9,-13,17,-6,16,6,8,12,-11,10])
    face(edge,[-17,-4,-12,-12,-5,-14,6,-13,-8,-9])
    face("#7011263e",[8,-13,17,-6,16,7,8,12,4,4])
    if(detail) {
        face(key,[-19,-2,-13,-13,-5,-16,9,-15,-5,-14,-12,-12,-17,-2,-14,9])
        if(rescue) {
            face(kit ? kit.color : "#de6d28",[-16,-7,-13,-10,11,-11,16,-7,7,-8,-7,-8])
            c.fillStyle=dark;c.fillRect(-7,-16,14,7)
            c.fillStyle="#fdfdcc";c.fillRect(-5,-15,10,3)
            Art.glow(c,0,-14,14,6,"#ffcf83",.36)
        }
    }
    if(front || profile>.55) {
        c.translate(yaw*5,0);c.scale(1-profile*.21,1)
        face(dark,[-17,-4,-6,-7,10,-6,17,-3,14,6,0,12,-14,6])
        if(detail){
            const lens=c.createLinearGradient(0,-6,0,9)
            lens.addColorStop(0,rescue?"#e99e38":"#46608e")
            lens.addColorStop(.52,"#112237")
            lens.addColorStop(1,rescue?"#137274":"#204e85")
            face(lens,[-15,-3,-6,-5,10,-4,15,-2,13,4,0,9,-12,5])
            face("#78e7ffff",[-12,-3,-7,-5,1,-5,-7,4,-11,3])
        }
        const lensLight=shot?"#fff4c0":kit ? kit.color : rescue?"#6bf9e1":"#acffff"
        if(detail && rescue) {
            face("#9dffffe1",[-13,-3,-5,-5,6,-4,-1,-2,-9,0])
            c.fillStyle=lensLight;c.fillRect(-11,1,7,1.3);c.fillRect(3,1,7,1.3)
            for(const x of [-12,7]){
                c.fillStyle="#2a3c3a";c.fillRect(x,6,6,7)
                c.fillStyle="#f48f38";c.fillRect(x+1,8,4,3)
            }
        } else {
            face(lensLight,[-14,-3,-2,-4,13,-2,6,1,-5,1])
            if(detail) {
                face("#ecfcff",[-10,-3,-3,-4,7,-3,-3,-2])
                face(ink,[-12,6,0,11,12,6,9,10,0,14,-9,10])
                Art.glow(c,0,-1,18,6,"#70f6ff",.45)
            }
        }
        if(rescue) {
            face(dark,[-9,9,-4,5,5,5,10,10,5,15,-5,15])
            c.fillStyle=steel;c.fillRect(-4,8,8,2);c.fillRect(-3,12,6,1)
        }
    } else {
        face(steel,[-14,-4,0,1,15,-4,11,6,0,9,-13,5])
        c.fillStyle=dark;c.fillRect(-9,0,18,6)
        c.fillStyle=ink;c.fillRect(-6,1,12,2)
    }
    if(detail && kit) {
        if(role==="scout") {
            // Angled optical rangefinder mounted above the visor.
            face(dark,[-15,-16,11,-16,16,-11,11,-6,-12,-6,-16,-10])
            c.fillStyle=kit.color;c.fillRect(-11,-13,6,4);c.fillRect(-2,-13,10,4)
        } else if(role==="hacker" || role==="saboteur") {
            const radio=role==="hacker"
            for(const x of [-19,15]) {
                const tip=radio ? (x<0 ? -22:-17) : -8
                c.fillStyle=dark;c.fillRect(x,tip,5,tip*-1+6)
                c.fillStyle=kit.color;c.fillRect(x+1,tip+1,3,radio ? 5:11)
                if(!radio) { c.fillStyle=dark;c.fillRect(x-2,2,9,7);c.fillStyle=kit.color;c.fillRect(x,4,5,2) }
            }
        }
    }
    c.restore()
    if(front || profile>.54) {
        // Keep the gun on one shoulder across zero yaw.
        const x=13*(front?-1:1)*(1-profile)+yaw*(34-kick*7)
        const y=-6-kick*6+stride*1.6
        const side=x>0?1:-1
        face(dark,[-side*8,0,x-side*3,y-6,x+side*6,y-4,x+side*5,y+6,-side*5,7])
        face(steel,[-side*7,0,x-side*2,y-5,x+side*4,y-4,2,3])
        if(detail) {
            const hand=side*4
            face(armour,[-side*16,2,-side*10,1,hand,-4,hand+side*3,1,-side*8,7,-side*16,6])
            face(steel,[-side*14,4,hand,0,hand+side*2,2,-side*8,7])
            face(edge,[-side*9,-3,x-side*4,y-6,x-side*3,y-4,-side*6,-2])
            c.fillStyle=dark;c.fillRect(x-5,y-8,8,2)
            c.fillStyle=ink;c.fillRect(x-4,y-7,5,1.5)
        }
        c.fillStyle=dark;c.fillRect(x-6,y-6,12,12)
        if(detail) {
            face(steel,[x-6,y-6,x+6,y-6,x+6,y+5,x+4,y+3,x+4,y-4,x-5,y-4])
            c.fillStyle=steel;c.fillRect(x-5,y+2,8,2)
        }
        c.fillStyle=shot?"#fff4bc":ink;c.fillRect(x-4,y-4,8,3)
        if(shot) {
            if(detail)Art.glow(c,x,y,17,17,rescue?"#ffab51":ink,.8)
            face(edge,[x-12,y,x-3,y-2,x,y-11,x+3,y-3,x+12,y,x+2,y+2,x,y+10,x-2,y+3])
        }
    }
}

// Short-lived fracture on a visible target. Never infer a hit from a trigger press.
function fracture(c,power,size) {
    const radius=30+(1-power)*19
    c.strokeStyle="#fff6c2";c.lineWidth=size<48?5:2
    c.beginPath()
    for(let i=0;i<6;i++) {
        c.rotate(Math.PI/3)
        c.moveTo(radius,-11);c.lineTo(radius+3,-2);c.lineTo(radius,7)
    }
    c.stroke()
    if(size>=48){
        Art.glow(c,0,-6,39,45,"#ff9953",power*.62)
        for(let i=0;i<7;i++){
            c.rotate(.898)
            const x=radius-3-i%3*3
            Art.polygon(c,i%2?"#ff9053":"#fff6ae",[x,0,x+6,-3,x+11,0,x+3,1])
        }
    }
}
