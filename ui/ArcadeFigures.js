.pragma library

// Poses share a 96-unit design grid with badges and expedition artwork.
// The native atlas and Canvas icons use the same silhouettes.
function paint(c, kind, ink, style, stride, upgraded, phase=0, atlas=false, pose=0, light=0, aspect=0) {
    const hurt=pose===9, wind=pose===10, contact=pose===11, recovery=pose===12
    const reach=contact ? 1 : recovery ? .46 : wind ? -.64 : hurt ? -.38 : 0
    const swing=stride ? Math.sin(phase) : 0, cycle=stride ? Math.cos(phase) : 0
    const step=7*swing
    const bob=stride ? 2*Math.cos(2*phase) : 0
    const drop=hurt?3:wind?4:recovery?2:0
    function pivot(x,y,a) { c.save();c.translate(x,y);c.rotate(a);c.translate(-x,-y) }
    const edge="#25313c", dark="#50382d", gold="#e9b65f", shine="#fff0b7"
    const skin="#e9aa70", skinLight="#ffcf91", steel="#7896a3", silver="#c9e0db"
    const col=String(ink || "#65b9dc")
    function poly(color, a, stroke, weight) {
        if(atlas) { c.path(a,color,stroke||"",weight||1.7); return }
        c.beginPath();c.moveTo(a[0],a[1])
        for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
        c.closePath();c.fillStyle=color;c.fill()
        if(stroke){c.strokeStyle=stroke;c.lineWidth=weight||1.7;c.stroke()}
    }
    function oval(color,x,y,rx,ry,stroke) {
        if(atlas) { c.oval(x,y,rx,ry,color,stroke||""); return }
        c.beginPath();c.ellipse(x-rx,y-ry,rx*2,ry*2);c.fillStyle=color;c.fill()
        if(stroke){c.strokeStyle=stroke;c.lineWidth=1.6;c.stroke()}
    }
    function line(color,w,a) {
        if(atlas) { c.path(a,"",color,w); return }
        c.beginPath();c.moveTo(a[0],a[1])
        for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
        c.strokeStyle=color;c.lineWidth=w;c.stroke()
    }
    function limb(a,color,w) {
        line(edge,w+2.7,a);line(color,w,a)
    }
    function gem(x,y,r,color) {
        poly(color,[x,y-r,x+r*.7,y,x,y+r,x-r*.7,y],edge,1.3)
        poly(shine,[x,y-r+1,x,y,x-r*.58,y])
        line("#99ffffff",.9,[x-r*.4,y-1,x,y-r*.7])
    }
    function shield(x,y,s) {
        c.save();c.translate(x,y);c.scale(s,s)
        poly(gold,[-12,-11,0,-15,12,-11,11,3,7,10,0,15,-8,10,-12,1],edge,2)
        poly(col,[-9,-9,0,-12,9,-9,8,2,5,8,0,11,-6,8,-9,1],dark,1)
        poly("#ffffff55",[-8,-8,-1,-11,-1,9,-6,5])
        gem(0,-1,4,shine);c.restore()
    }
    function staff(x,y,magic) {
        limb([x,y+28,x+2,y-19], "#946033",3)
        if(magic) {
            oval("#866340",x+2,y-22,7,8,edge)
            gem(x+2,y-24,8,col)
            line(shine,1.5,[x-4,y-19,x+1,y-16,x+6,y-19])
        }
    }
    function sword(x,y) {
        limb([x-2,y+5,x+1,y-5],dark,2.7)
        poly(steel,[x-2,y-6,x+4,y-23,x+8,y-28,x+8,y-17,x+2,y-5],edge)
        poly(silver,[x,y-8,x+6,y-25,x+4,y-13])
        line(gold,3,[x-7,y-7,x+5,y-3])
    }
    function bow(x,y) {
        const arc=[]
        for(let i=0;i<=10;i++) {const t=i/10;arc.push(x-3+40*t*(1-t),y-18+36*t+t*t)}
        line(edge,4,arc);line("#c38642",2.3,arc)
        const nock=x-(wind?27:contact?0:3)
        line(shine,1.5,[x-3,y-18,nock,y,x-3,y+19])
        if(contact) {
            // The string snaps forward, leaving two short pressure lines.
            line("#acf3f9ff",1.3,[x-9,y-11,x-7,y,x-9,y+11])
            line("#c0fff1bf",2,[x+5,y,x+16,y-1])
        } else if(!recovery) {
            line(gold,1.8,[nock-4,y,x+12,y-2])
            poly(silver,[x+10,y-5,x+16,y-2,x+10,y+1])
        }
    }
    function feet(x,y,delta,color) {
        const lift=6*Math.max(0,x<48 ? cycle : -cycle)
        y-=lift
        limb([x,y-14+lift,x-2+delta+lift*.7,y-7,x+delta,y],color,5)
        line("#9c714a",1.3,[x-2+delta,y-5,x+2+delta,y-4])
        limb([x+delta,y,x+delta+6,y],dark,4.2)
    }
    // A planted foot and a lifted foot alternate. Knees and toes face right.
    function marchLeg(x,y,near,scale=1,cloth=steel) {
        const sign=near?1:-1, lift=7*Math.max(0,sign*cycle)*scale
        const stance=contact?7:wind?5:hurt?-3:recovery?4:0
        const foot=x+sign*(step+stance)*scale, floor=82-lift-drop, knee=(x+foot)/2+(4+drop)*scale
        const mid=(y+floor)/2-2*scale
        poly(near?cloth:"#455461",[x-5*scale,y,x+5*scale,y,x+6*scale,mid,
            foot+3*scale,floor-3*scale,foot-4*scale,floor-3*scale,knee-5*scale,mid],edge,1.8)
        poly(near?"#a3b4b1":"#61727a",[x-3*scale,y,knee,mid,foot-2*scale,floor-4*scale,
            knee-4*scale,mid],null)
        poly(near?"#80583d":"#574637",[foot-5*scale,floor-6*scale,foot+3*scale,floor-6*scale,
            foot+10*scale,floor-2*scale,foot+9*scale,floor+1,foot-5*scale,floor+1],edge,1.8)
        line(near?gold:dark,1.3,[foot-3*scale,floor-4*scale,foot+4*scale,floor-3*scale])
    }
    c.save()
    if(!atlas) { c.lineJoin="round";c.lineCap="round" }
    // Cloth belongs to the cached pose. No additional per-frame paint or network state.
    function mantle(x,y,size) {
        const hem=11*cycle+6*reach, tail=-5*swing-6*reach
        c.save();c.translate(x,y);c.scale(size,size)
        poly(col,[4,1,-7,0,-18,9,-30+tail,12+hem*.48,-33+tail,23+hem,-22,21+hem*.63,-17,27+hem*.52,-5,18,8,7],edge,1.8)
        poly("#63213959",[-6,2,-20,17+hem*.64,-30+tail,21+hem,-19,20+hem*.7,-16,24+hem*.5,-4,14])
        line(upgraded?shine:"#88ffffff",1.6,[-28+tail,13+hem*.48,-17,10,-8,3])
        if(upgraded)line(gold,2.4,[-31+tail,20+hem,-21,18+hem*.63,-16,23+hem*.52,-6,16])
        c.restore()
    }
    const broad=(style==="frontier" && kind===6) || (style==="storm" && kind===2)
    const bat=style==="forest" && kind===3
    const sun=light===4 ? 0 : Math.sign(light)
    const length=Math.abs(light)===2 ? 19 : Math.abs(light)===3 ? 12 : 7
    if(light && sun) {
        // The cast runs away from the light. The short sole shadow stays planted.
        pivot(48,84,sun*.19)
        oval("#38203145",48-sun*length,84,bat?14:23,bat?4:6)
        c.restore()
    }
    oval(bat?"#48212b34":"#6b18273a",48,84,broad?38:bat?16:27,bat?4:6)
    if(!bat) oval("#64202334",48,83,broad?27:18,3)
    c.translate(0,drop)
    // The wing cycle lifts the body above a grounded shadow. Siege wheels
    // roll without bouncing. Keep the weight on the near foot at contact.
    const roll=style==="frontier" && kind===6
    if(bat) c.translate(0,-8+3*cycle+reach*6)
    else if(style!=="storm" && !roll) c.translate(0,bob)
    if(style==="expedition") {
        // The circular player portrait slots into the high collar. All four
        // suits share the atlas, floor shadow and boot cycle used by the army.
        const side=Math.abs(aspect)<2, back=aspect<0
        if(side) {
            marchLeg(52,65,false,.87)
            marchLeg(41,65,true,.89,"#71828a")
        } else {
            feet(39,81,step*.25,steel)
            feet(54,81,-step*.25,steel)
        }
        const lead=side?5:0
        function sleeve(x,dir) {
            const hand=x+dir*4-(side?dir*step*1.45:0)
            const wrist=66+dir*cycle*4
            limb([x,52,x+dir*5,59,hand,wrist],col,8)
            oval("#303e48",hand,wrist,5,5,edge)
        }
        sleeve(64,1)
        poly(col,[29,49,44,44,63,46,68,57,62,70,34,70,28,60],edge,2.4)
        poly("#80253644",[29,50,45,57,53,70,34,70,28,60])
        line(edge,5,[33,67,61,67])
        line("#ffe5a0",2,[34,63,61,63])
        if(!back) {
            line(edge,2,[48+lead,52,48+lead,67])
            oval("#fff9a6",56+lead,57,3,3,edge)
        }
        if(back || side) {
            const x=back && !side ? 48 : 31
            poly("#455366",[x-9,48,x+8,48,x+10,65,x-10,65],edge)
            line(col,4,[x-7,54,x+6,54])
            line("#bfccce",2,[x-7,60,x+6,60])
        }
        sleeve(32,-1)
        line("#d9e7d8",3,[32,51,48,54,64,51])
        c.restore()
        return
    }
    function portrait(worker,archer,mage,healer,back=false,side=0) {
        if(back) {
            oval(worker?dark:mage || healer || archer?col:steel,48,31,13,14,edge)
            line("#68304152",2,[37,35,48,39,58,35])
        } else {
            oval(skin,48,31,13,14,edge)
            oval(skinLight,45,29,10,11)
        }
        if(worker) {
            poly("#a36d36",[32,28,34,20,42,15,53,16,61,22,63,28],edge)
            poly(gold,[35,25,39,20,46,17,53,19,56,23])
            line(shine,2.2,[31,28,64,28])
        } else if(mage || healer || archer) {
            poly(col,[33,31,35,23,41,16,53,15,61,23,64,31,55,29,42,28],edge)
            poly("#ffffff55",[36,26,42,18,51,17,47,22])
            line(gold,2,[33,31,44,28,55,29,64,31])
        } else {
            poly(steel,[33,30,34,23,40,17,51,15,60,20,64,30,59,35,56,29,39,29],edge)
            poly(silver,[35,26,40,19,49,17,54,20,44,23])
            line(edge,2.2,[37,30,58,30])
            poly(col,[43,17,39,12,44,9,52,11,55,16])
        }
        if(back)return
        c.translate(side*5,0)
        oval(edge,45,34,1.5,2);oval(edge,54,34,1.5,2)
        line("#a06446",1.3,[45,40,50,41,53,39])
    }
    // The local atlas stores one side, both foreshortened views and two
    // diagonals. The scene graph reflects the other three headings.
    const frontier=style==="frontier", forest=style==="forest"
    const back=aspect<0, side=aspect===0 ? 1 : Math.abs(aspect)===1 ? .69 : 0
    const facing=back ? -1 : 1
    const sprout=!frontier && kind===0, fox=!frontier && kind===1
    const heavy=forest ? kind===4 : !frontier && kind===2
    const spirit=forest && kind===2
    const crest=heavy ? "#ffcd76" : spirit ? "#92ffe7" : shine
    function foxHead() {
        poly("#d85a30",[-20,1,-17,-22,-5,-13,6,-13,18,-22,19,1,12,12,0,16,-12,12],edge,2)
        poly("#ff9d49",[-18,-2,-16,-19,-6,-10,8,-11,15,-5,1,2,-9,-4])
        for(const sign of [-1,1])poly("#8a4033",[sign*15,-16,sign*9,-10,sign*16,-6])
        if(!back) {
            const n=side*10
            poly(shine,[-18,1,n-7,5,n,-1,n+7,5,19,1,13,11,n,16,-12,11],edge)
            for(const sign of [-1,1])line(edge,3,[n+sign*5,1,n+sign*10,-2])
            poly(edge,[n-4,7,n+4,7,n,11])
        } else line("#a73d2a",2,[-13,5,-4,9,1,6,7,9,14,4])
    }
    // The wing nearest the viewer foreshortens on a turn. In the rear
    // view the ears and shoulder blades cover the eyes.
    if(bat) {
        const head=48+side*(15+reach*6)
        function wing(sign) {
            c.save();c.translate(48,48);c.scale(sign*(1+sign*side*.17-side*.33),1)
            const tip=-21+16*swing+reach*17, elbow=-24+9*swing+reach*7
            poly("#492f62",[4,-5,13,elbow,26,elbow-2,44,tip-1,39,tip+16,31,tip+9,26,tip+23,17,tip+16,9,13],edge,2)
            poly("#b273da",[6,-3,14,elbow,25,elbow-1,44,tip-1,27,elbow+5,16,elbow+5])
            poly("#855098",[15,elbow+5,28,elbow+4,25,tip+19,19,tip+12])
            line("#edb6e0",1.4,[11,-9,16,elbow+2,29,elbow+1,41,tip])
            c.restore()
        }
        wing(1)
        poly("#6d477f",[29,43,48,36,64,43,60,62,47,71,34,60],edge,2)
        poly("#ae85c2",[32,46,46,39,55,43,48,57])
        if(!side)wing(-1)
        c.save();c.translate(head,39+facing*3)
        poly("#875099",[-16,2,-17,-18,-6,-10,5,-11,15,-18,16,2,7,10,-8,10],edge,2)
        poly("#d9a0d4",[-16,-16,-7,-9,-12,-6])
        poly("#be7cbd",[-10,-9,5,-10,12,-7,4,-3,-9,-4])
        if(!back) {
            for(const sign of [-1,1]) {
                if(sign===1 && side===1)continue
                const ex=side*9+sign*6
                oval(edge,ex,0,4.7,4);oval("#ffe48c",ex+side,0,2.7,2.6)
            }
            poly("#f6bb91",[side*14-4,5,side*14+4,4,side*14+1,9])
        }
        c.restore()
        if(side)wing(-1)
        gem(48+side*6,56,5,back?"#cf90e1":"#ff9956")
    } else if((style==="storm" || forest) && fox && aspect) {
        // A quadruped has a longer footprint along its travel axis.
        const neck=48+side*14, rump=48-side*12
        function brush() {
            const tx=rump-15*side-7+6*cycle, ty=back?59:40
            poly("#b24a30",[rump+5,60,tx-9,ty+11,tx-12,ty-6,tx-3,ty-14,tx+6,ty-3,tx+11,ty+12,rump+9,51],edge,2)
            poly("#ff9141",[rump,59,tx-5,ty+8,tx-7,ty-4,tx+3,ty-5,tx+7,ty+12])
            poly(shine,[tx-11,ty-5,tx-3,ty-14,tx+6,ty-3,tx,ty+4,tx-4,ty])
        }
        function paws(front) {
            for(const sign of [-1,1]) {
                const x=(front?neck:rump)+sign*10
                const beat=sign*(front?1:-1)
                const foot=front!==back?81:69, lift=9*Math.max(0,beat*cycle)
                const toe=x+side*(beat*step+reach*7)
                limb([x,53,x+3,62,toe,foot-lift-facing*beat*step*.48],front!==back?"#93432a":"#613639",5)
            }
        }
        if(!back)brush()
        paws(back)
        oval("#c85733",48,54,19+side*7,15,edge)
        paws(!back)
        poly(col,[25,45,46,36,70,44,60,62,48,68,31,57],edge)
        poly("#70ffffff",[25,45,46,36,62,42,45,49])
        c.save();c.translate(neck+side*4,34+bob+(back?-3:3)+reach*4*facing)
        foxHead()
        c.restore()
        if(back)brush()
    } else if(roll && aspect) {
        // Draw the wheels edge-on and articulate the throwing arm in depth.
        const lever=wind?-15:contact?16:reach*14
        for(const sign of [-1,1]) {
            const x=48+24*sign, y=71+sign*side*6
            oval(dark,x,y,6+side*5,13,edge)
            line(gold,2,[x-4,y+4*cycle,x+4,y+4*cycle])
        }
        poly("#9e6535",[16,59,37+side*12,43,72,48,80,66,55,78,18,70],edge,2)
        poly(col,[19,60,55,66,77,60,77,67,55,74,19,68],dark)
        limb([27,60,43,33,66,60],"#d09144",5)
        const x=48+side*(20+lever), y=22+facing*lever
        limb([48-side*12,57,x,y],"#985d32",7)
        poly(gold,[x-11,y-6,x+10,y-5,x+7,y+6,x-8,y+6],edge)
        if(!contact && !recovery)oval("#95a5a9",x,y-5,7,7,edge)
        limb([31,36,65,41],dark,3)
        gem(48,39,6,back?col:gold)
    } else if(frontier && kind===2 && aspect) {
        // Rider and mount overlap in the opposite order as they turn.
        const x=48+side*18
        for(const near of [false,true])for(const sign of [-1,1]) {
            const dx=48+sign*11+(near!==back?1:-1)*side*13
            const gait=sign*(near?1:-1)
            limb([dx,55,dx+step*gait*.5,66,dx+side*step*gait,(near?82:73)-8*Math.max(0,gait*cycle)],
                 near?"#bb7946":dark,5)
        }
        oval("#9a5c3a",48,55,20+6*side,16,edge)
        function bridle() {
            poly("#bc7746",[x-12,54,x-10,32,x-4,38,x+3,37,x+11,31,x+13,56,x+7,64,x-7,64],edge,2)
            poly("#f2c987",[x-6,39,x+3,42,x+4,58,x-3,57])
            if(!back) {
                oval(dark,x+3*side,61,9,6,edge)
                for(const sign of [-1,1])oval(edge,x+sign*7+side*2,49,2,2)
                line(gold,2,[x-11,49,x,57,x+12,49])
            }
        }
        if(back)bridle()
        poly(col,[30,33,49,27,62,35,67,51,48,59,26,54],edge,2)
        oval(steel,48,23,13,12,edge)
        poly(silver,[37,21,43,14,53,14,57,18,44,20])
        if(!back)line(edge,3.8,[41+side*6,24,57+side*3,24])
        poly(col,[43,13,37,8,47,5,53,10,52,15])
        shield(27,41,.79)
        pivot(70,41,(back?-.55:.4)+reach*1.25)
        sword(70,41);c.restore()
        if(!back)bridle()
        else limb([44,53,44-7*side,65,40-7*side+swing*5,75],dark,5)
    } else if(aspect || (forest && !fox)) {
        const giant=heavy, worker=frontier && kind===0, knight=frontier && kind===1
        const magic=frontier && (kind===4 || kind===5)
        const coat=giant?"#637488":sprout?"#7fac4b":fox?"#db6b38":spirit?"#518ba8":steel
        const span=giant?16:10
        for(const sign of [-1,1]) {
            const x=48+sign*span
            const lift=Math.max(0,cycle*sign)*(heavy?4:8)
            const floor=81-lift+facing*sign*step*.48-drop
            const toe=x+side*(sign*step+4)
            limb([x,55,x+side*5,68-lift*.45,toe,floor],coat,giant?10:6)
            limb([toe-3,floor,toe+4,floor+1],dark,giant?6:4)
        }
        if(fox) {
            pivot(41,58,.17*cycle-.25*reach)
            poly("#e77c33",[42,53,29,53,13,38,7,49,12,65,23,71,42,66],edge)
            poly(shine,[13,38,7,49,11,59,17,53,23,55,20,47])
            c.restore()
        }
        if(spirit || magic) {
            poly(col,[35,37,59,36,71,73,53,78,46,74,34,79,22,72],edge,2)
            poly("#66304364",[35,43,47,45,41,71,29,73])
            line(gold,2,[28,70,42,74,49,70,55,74,66,70])
        } else {
            const w=giant?28:19
            poly(coat,[48-w,46,43,33,56,33,48+w,47,48+w-6,64,48,70,48-w+6,64],edge,2)
            poly(col,[49-w,46,46,40,47+w,44,55,61,44,67,51-w,58],edge)
            poly("#63ffffff",[49-w,46,46,40,58,43,41,50])
            line(dark,3.8,[52-w,61,49,65,45+w,60])
            gem(48+side*6,56,giant?8:4,crest)
        }
        // Keep class equipment on the near side and off the face when
        // viewed from behind. Arms trade height on alternating steps.
        for(const sign of [-1,1]) {
            const power=giant || spirit
            const x=48+sign*(power?(wind?23:33):23)+side*reach*6
            const y=power && (wind || contact) ? (wind?19:giant?69:17) :
                52+sign*step*.85+reach*facing*7
            limb([48+sign*14,42,x+sign*3,(44+y)/2,x,y],coat,power?8:5)
            if(power) {
                poly(coat,[x-9,y-6,x-3,y-11,x+7,y-8,x+10,y+3,x+4,y+11,x-7,y+8],edge,2)
                poly(silver,[x-8,y-5,x-3,y-10,x+6,y-7,x,y-4])
                gem(x,y,6,crest)
                if(wind || contact) {
                    oval(giant?"#7aff9448":"#765cffac",x,y,wind?9:12,wind?9:12)
                    line(crest,2,[x-8,y,x+8,y]);line(shine,2,[x,y-8,x,y+8])
                }
            } else if(sign<0 && (knight || sprout))shield(x+side*reach*12,y,forest && contact ? 1.16 : .93)
            else if(sign===1) {
                if(knight){pivot(x,y,.3+reach*(back?-.42:1.55));sword(x,y);c.restore()}
                if(worker) {
                    pivot(x,y,.31+reach*1.72)
                    limb([x,y+8,x,y-17],dark,3)
                    poly(steel,[x-9,y-16,x+2,y-23,x+10,y-17,x+9,y-11,x,y-15,x-8,y-11],edge)
                    c.restore()
                }
                if(magic) {
                    staff(x,y,true)
                    if(kind===5){line("#cfffe2",3,[x-4,y-24,x+8,y-24]);line("#cfffe2",3,[x+2,y-30,x+2,y-18])}
                } else if(frontier && kind===3) {
                    pivot(x,y,facing*(1-side)*Math.PI/2)
                    bow(x,y)
                    c.restore()
                } else if(style==="storm" && sprout) {
                    pivot(x,y,wind?-.4:contact?1.32:.1)
                    limb([x,y+22,x,y-22],dark,3)
                    poly(silver,[x-6,y-20,x,y-34,x+6,y-20,x,y-16],edge)
                    c.restore()
                } else if(sprout)gem(x,y,contact?9:5,shine)
                else if(fox && contact)for(let i=-1;i<=1;i++)line(shine,2,[x-3+i*4,y,x+i*4,y+8*facing])
            }
        }
        if(back && !worker) {
            const hem=70+3*cycle
            poly(col,[31,39,62,38,67-side*8,hem-6,51,hem,43,hem-5,24-side*5,hem],edge,2)
            poly("#56223148",[31,42,48,48,43,hem-5,24-side*5,hem])
            line(gold,1.8,[29-side*5,hem-4,43,hem-9,51,hem-4,62-side*8,hem-9])
            gem(47,48,5,crest)
        }
        c.save();c.translate(48+side*(giant?7:10)+side*reach*4,32+drop*.5+(back?-2:1)+reach*facing*3)
        if(fox)foxHead()
        else if(frontier) {
            c.translate(-48,-32)
            portrait(worker,kind===3,kind===4,kind===5,back,side)
        } else {
            const w=giant?23:17, hood=spirit
            const top=hood?col:coat
            poly(top,[-w,-3,-w*.61,-14,0,hood?-24:-18,w*.66,-14,w,-4,w-2,9,5,15,-9,14,-w,7],edge,2)
            poly("#65ffffff",[-w+2,-4,-w*.55,-13,0,hood?-22:-16,6,-13,-5,-9,-10,-3])
            poly("#5f1a3043",[2,-10,w*.66,-13,w-1,-3,w-3,7,6,13,11,2])
            if(!back) {
                const mid=side*9, left=mid-13, right=Math.min(w,mid+14)
                poly("#142938",[left,-2,right,-4,right,5,mid+1,9,left,6],edge)
                for(const sign of [-1,1]) {
                    const ex=mid+sign*5
                    line(crest,3,[ex-2,1,ex+1,sign<0?2:0])
                }
                if(side===1)poly(crest,[w-3,2,w+5,4,w-3,7],edge)
            } else line("#8a253145",2,[-w+3,4,0,8,w-3,3])
            if(sprout) {
                poly("#8bb348",[-4,-13,-20,-16,-28,-27,-12,-25,0,-15,8,-27,22,-29,16,-18,4,-13],edge)
                line("#deed7b",2,[-22,-24,-5,-16,3,-15,16,-25])
            } else if(giant && forest) {
                poly(gold,[-20,-9,-22,-23,-10,-16,0,-26,11,-16,20,-22,18,-9],edge,2)
                gem(0,-15,6,col)
            } else if(giant) {
                poly("#778965",[-22,-4,-16,-15,-6,-19,7,-17,18,-11,21,-4,4,-7,-13,-4],edge,2)
                poly("#bcca8d",[-16,-12,-6,-17,7,-15,11,-11,-6,-12])
            } else if(spirit) {
                for(const sign of [-1,1])poly("#a2e8dd",[sign*13,-7,sign*25,-19,sign*21,-2,sign*15,2],edge)
                gem(0,-10,5,shine)
            } else poly(col,[-7,-13,-11,-24,-1,-27,8,-16,6,-12],edge)
        }
        c.restore()
    } else if(style==="storm" || (forest && fox)) {
        // Facets are lit from the upper left like the floating citadels.
        function paw(x,y,k,side,color) {
            const front=side>0
            const beat=k+(front?.82:0)
            const tx=x+side+(stride?13*Math.sin(beat):side+reach*(front?14:-9)), lift=stride?Math.max(0,Math.cos(beat)):0
            const foot=83-drop-11*lift-(front && contact ? 16 : 0), bend=front?5:-5
            const knee=(tx+x)/2+bend, mid=71-8*lift
            line(color,8,[x,y,knee,mid,tx,foot,tx+4,foot-1])
        }
        const shade="#26374c", face="#14293b", light="#fff0ba"
        if(kind===1) {
            // Running fox, with a white brush and a wind-blown team mantle.
            const h=1+1.6*bob+(wind?5:contact?-7:hurt?2:0)
            paw(40,61+h,phase+Math.PI,-5,face)
            paw(64,58+h,phase,4,face)
            paw(39,61+h,phase,-5,shade)
            paw(60,58+h,phase+Math.PI,4,shade)
            c.translate(0,h)
            pivot(38,51,.24*cycle-.12+reach*.4)
            poly("#8e3b2b",[43,59,23,60,8,50,3,33,16,24,16,35,34,41],shade)
            poly("#ed7533",[36,54,13,48,5,39,9,20,20,33,34,39])
            poly(light,[5,39,6,16,23,34,13,32,14,42])
            c.restore()
            poly("#bf5429",[30,57,45,43,64,43,76,56,60,70,42,66,31,76,25,70],shade)
            poly("#ffa645",[28,57,44,43,64,44,50,54,41,53,34,67])
            poly(light,[57,56,76,53,69,70,63,76,56,67])
            pivot(61,46,.2*swing)
            poly(col,[64,47,51,32,29,25,38,34,21,34,40,44,52,55,60,62,81,48],shade)
            poly("#44ffffff",[52,40,30,35,50,35,62,46])
            c.restore();pivot(65,49,-.09*swing+.24*reach-(hurt?.25:0))
            poly("#f48131",[48,36,43,14,61,23,69,21,81,9,82,33,92,42,82,51,66,50,49,42],shade,2)
            poly("#74352c",[48,21,58,27,51,34]);poly("#a84626",[75,24,80,15,80,30])
            poly("#ffbc57",[50,35,61,23,72,23,80,34,70,31,64,38])
            poly(light,[47,39,63,38,71,44,80,38,91,42,81,51,65,51])
            poly(face,[62,32,71,35,70,39,66,38]);poly(face,[84,39,94,41,88,46])
            c.restore()
            gem(61,56,5,gold)
        } else if(kind===0) {
            // Sprout: the leaf crown and shield overlap a right-facing visor.
            marchLeg(39,59,false,.88,shade)
            pivot(57,46,-.17*swing)
            if(contact) {
                poly("#b3bffbff",[56,46,74,40,94,46,78,50])
                line(light,1.8,[71,36,82,39,92,44])
            }
            limb([56,46,68,54-8*reach,76+6*reach,48-2*reach],"#65984b",5)
            if(contact || recovery) {
                pivot(64,46,recovery?-.43:-.07)
                limb([37,47,83,47],"#ad8041",3.5)
                poly(silver,[78,41,95,47,78,53,81,47],shade)
                poly(light,[78,41,95,47,81,47]);c.restore()
            } else {
                pivot(77,47,-.74*(wind?1:hurt?.58:0))
                line(shade,5,[72,82,85,29]);line(gold,2.4,[72,82,85,29])
                poly(silver,[78,32,91,13,92,30,84,38],shade)
                poly(light,[78,32,91,13,84,37]);c.restore()
            }
            c.restore()
            poly("#256154",[22,57,32,43,50,37,62,43,69,59,57,70,37,72,25,66],shade)
            poly(col,[30,49,45,41,59,43,66,54,59,63,45,68,32,60],shade)
            poly("#65b36b",[31,49,45,42,55,43,44,52,35,57])
            marchLeg(54,60,true,.9,"#65984b")
            pivot(37,48,.2*swing-.35*reach)
            c.translate(hurt?19:wind?9:-4*reach,hurt?-5:0)
            limb([35,48,28,54,32,61],"#71a74e",5)
            poly(gold,[19,50,33,45,47,51,43,68,31,78,20,68],shade,2)
            poly(col,[22,52,33,48,44,52,40,67,31,74,23,66])
            poly("#78ffffff",[23,53,32,49,31,70,25,65])
            gem(32,59,6,light);c.restore()
            pivot(53,34,-.08*swing)
            poly("#55934c",[34,27,42,19,57,20,68,28,72,35,67,42,54,45,39,39],shade,2)
            poly("#a6d354",[36,27,44,21,56,22,65,28,52,28,40,34])
            poly(face,[45,30,59,27,70,30,68,37,55,39,45,36])
            poly(light,[55,31,63,29,65,33,58,35]);line(light,2,[68,31,70,32])
            poly("#3c9870",[43,26,28,23,15,12,16,5,33,10,49,23],shade,2)
            poly("#cded6a",[17,7,33,12,44,23,31,19])
            poly("#98ca4f",[48,23,53,11,70,5,65,18,57,25],shade,1.7)
            line(light,1.5,[51,23,63,12]);c.restore()
        } else {
            // Giant: staggered basalt shoulders frame an angled team breastplate.
            marchLeg(35,59,false,1.35,"#43596a")
            pivot(64,40,-.11*swing-.58*reach)
            poly("#435766",[59,36,72,32,81,39,86,54,82,65,71,68,63,59],face,2)
            poly("#869399",[64,36,73,34,81,41,75,47,67,46])
            poly("#647784",[74,48,84,48,86,58,80,65,71,60])
            c.restore()
            poly("#405866",[18,38,31,27,50,22,67,30,76,44,73,57,60,67,42,71,25,62],face,2.3)
            poly("#869399",[20,38,32,28,50,25,47,35,30,44])
            poly(col,[32,46,48,36,64,38,73,48,67,59,53,67,37,63],face,2)
            poly("#66ffffff",[34,46,49,38,60,39,51,47,42,52])
            poly("#55212e44",[53,47,71,47,66,59,53,65,43,63])
            gem(55,52,8,gold);gem(55,52,4,light)
            marchLeg(55,60,true,1.32,"#758685")
            // The fist crosses the chest on extension. Keep the elbow attached.
            if(contact || recovery) limb([29,43,43,54,60,48],"#455867",14)
            pivot(28,42,.16*swing-1.6*reach)
            c.translate(0,contact?31:recovery?10:0)
            poly("#536876",[13,40,23,33,34,35,42,45,39,58,34,70,23,75,12,69,8,56],face,2.3)
            poly("#a5a99c",[11,44,23,35,34,37,39,44,29,47,17,51])
            poly("#71828a",[12,54,23,49,34,52,38,59,32,69,22,71,14,65])
            poly(col,[14,43,25,38,35,40,39,45,30,50,17,49]);c.restore()
            pivot(52,26,-.06*swing)
            poly("#74838b",[31,23,37,13,49,8,63,12,71,21,75,30,70,38,56,43,40,39],face,2.2)
            poly("#aeb4ac",[33,23,39,14,50,10,61,14,67,20,53,18,43,25])
            poly("#4d626d",[56,23,70,21,74,30,69,38,56,41,50,34])
            poly(face,[44,27,57,23,70,25,72,31,61,35,49,35])
            line(light,3.8,[54,29,59,28]);line(light,3.2,[66,28,69,28])
            poly("#688268",[30,22,31,15,39,18,45,10,53,14,61,11,68,18,55,18,42,22])
            c.restore()
        }
    } else if(style==="frontier" && kind===6) {
        // Wheeled siege engine
        for(const x of [25,69]) {
            oval(dark,x,76,11,11,edge);oval("#b27a42",x,76,8,8,gold)
            for(let a=0;a<4;a++) {
                const t=a*Math.PI/4+phase/8
                line(dark,1.7,[x-Math.cos(t)*7,76-Math.sin(t)*7,x+Math.cos(t)*7,76+Math.sin(t)*7])
            }
            oval(gold,x,76,2.5,2.5)
        }
        poly("#9e6535",[14,68,31,53,71,55,85,69,77,74,20,74],edge,2.5)
        poly(gold,[20,63,38,53,70,55,79,63],dark)
        pivot(54,34,wind?-1.35:contact?.68:recovery?.26:hurt?-.5:0)
        limb([32,62,54,30,70,18],"#ab7544",6)
        poly(dark,[64,14,78,13,82,20,70,24],edge)
        if(!contact && !recovery) oval("#8495a0",73,13,6,6,edge)
        c.restore()
        limb([43,62,56,35,67,61],"#c59255",4)
        oval(gold,54,34,4,4,edge)
    } else if(style==="frontier" && kind===2) {
        // Horse and armoured rider, with separate far and near legs.
        mantle(42,27,.88)
        line(dark,4,[20,58,11,57-3*swing,6,67-5*cycle])
        // Diagonal pairs carry the trot. Forelegs fold while hind legs push.
        function hoof(x,near,fore) {
            const sign=near===fore?1:-1
            const lift=8*Math.max(0,sign*cycle)+(fore && contact?10:0)
            const toe=x+sign*step+(fore?1:-1)*(2+6*reach)
            const knee=(x+toe)/2+(fore?1:-1)*(3+lift*.62)
            limb([x,63,knee,72-lift*.58,toe,81-lift],near?"#b27243":"#71422b",near?4.8:4)
            line(edge,3.6,[toe-1,82-lift,toe+4,82-lift])
        }
        hoof(29,false,false);hoof(61,false,true)
        oval(dark,44,59,25,11,edge)
        oval("#b67a46",43,56,23,9)
        poly("#a5683b",[57,60,62,43,69,33,78,34,85,44,84,50,73,48,68,61],edge,2)
        poly("#d29452",[62,55,68,41,73,36,81,40,82,46,74,45,68,58])
        poly(dark,[69,35,65,31,69,30,74,35,77,29,79,32,78,37])
        oval(edge,77,40,1.6,1.7)
        line(gold,2,[69,38,73,46,80,48])
        hoof(30,true,false);hoof(55,true,true)
        poly(col,[30,49,53,48,59,58,47,63,32,59],edge)
        line(gold,2,[32,51,49,53,55,51])
        poly(steel,[34,47,36,34,46,30,54,37,53,48,46,52],edge)
        oval(steel,45,27,9,10,edge)
        poly(silver,[37,27,39,20,46,18,51,21,45,25])
        line(edge,2.5,[41,28,53,28])
        poly(col,[43,18,40,13,45,10,52,15,51,20])
        limb([50,36,57+6*reach,36],"#8299a1",5)
        pivot(57,36,contact?1.06:wind?-.12:reach*1.12)
        sword(57,36);c.restore()
        shield(hurt?51:34-5*reach,hurt?37:44,.68)
    } else if(style==="cloud" && kind===0) {
        // Leafling: a folded leaf crest, forward visor and broad team shield.
        marchLeg(41,59,false,.79,"#587a44")
        pivot(59,47,-.15*swing+(wind?.64:hurt?.82:0))
        limb([57,47,69+7*reach,53-7*reach,75+10*reach,47],"#75a14f",5)
        c.translate(10*reach,0)
        poly("#a4c85a",[71,48,75,42,82,42,77,49],edge)
        if(wind || contact) {
            oval("#76e1ff72",78,45,10,10)
            gem(78,45,wind?5:8,"#b8ef55")
        }
        c.restore()
        poly("#3d7042",[31,44,46,39,62,43,69,57,60,67,44,70,30,61],edge,2)
        poly(col,[33,45,46,41,62,45,66,56,59,64,43,67,32,58],edge,1.8)
        poly("#ffffff55",[34,46,46,42,51,46,41,54,34,55])
        poly("#522b3744",[52,47,65,56,58,65,44,67,53,57])
        marchLeg(53,61,true,.84,"#78974f")
        pivot(38,49,.16*swing-.22*reach)
        c.translate(hurt?21:wind?8:-5*reach,hurt?-6:0)
        limb([37,48,30,55,34,61],"#8db453",5)
        shield(35,56,1.03)
        c.restore()
        pivot(54,34,-.07*swing)
        poly("#86ab50",[38,26,47,19,59,21,68,29,70,37,63,43,48,44,38,38],edge,2)
        poly("#bedb76",[40,27,48,22,58,24,64,29,52,29,43,34])
        poly("#4d7840",[61,29,69,31,70,37,63,42,55,42,62,37])
        poly("#39583c",[49,30,63,28,69,31,68,36,55,38,48,35])
        poly(shine,[58,31,64,30,65,34,59,35])
        poly("#7ca747",[43,26,29,20,22,8,36,12,48,23],edge,1.7)
        poly("#c4dd77",[24,10,37,15,45,23,34,20])
        poly("#65954a",[49,24,54,12,68,7,64,19,56,27],edge,1.7)
        line("#b9d96c",1.5,[51,23,63,13])
        c.restore()
    } else if(style==="cloud" && kind===1) {
        // Fox: long white muzzle, brush tail and a wind-blown team tunic.
        pivot(34,58,.21*cycle+.58*reach)
        poly("#b7562e",[39,57,28,51,20,39,10,34,6,46,12,59,23,69,37,69],edge,2)
        poly("#ef8939",[34,57,23,48,16,40,9,38,13,51,24,62,34,64])
        poly("#ffe2aa",[7,45,10,35,19,39,16,47,22,56,14,54])
        c.restore()
        marchLeg(40,60,false,.76,"#625448")
        pivot(58,46,-.2*swing+(wind?1.15:hurt?.92:recovery?.73:0))
        limb([56,47,65+9*reach,53-8*reach,73+12*reach,48],"#c8743e",5)
        oval(dark,74+12*reach,47,5,4)
        if(contact || recovery) for (let i=-1;i<=1;++i) line(shine,1.7,[87,47+3*i,95,45+5*i])
        c.restore()
        poly(col,[33,44,49,40,61,44,66,53,61,65,49,69,34,64,29,54],edge,2)
        poly("#ffffff55",[34,46,49,42,55,46,43,53,34,56])
        poly("#572f384e",[54,46,65,53,60,65,50,68,56,57])
        line(gold,2,[34,61,48,65,61,61])
        marchLeg(53,62,true,.79,"#86664a")
        pivot(37,47,.23*swing+.71*reach);limb([36,47,28,55,24,51],"#c36e39",4.8)
        poly(col,[35,45,28,43,15,45,23,51,15,57,32,52],edge,1.5);c.restore()
        pivot(57,32,-.06*swing-.16*reach)
        c.translate(4*reach,wind?3:contact?-3:0)
        poly("#c66932",[40,26,46,18,59,17,69,23,76,30,87,36,85,42,72,46,59,43,46,40],edge,2)
        poly("#f4a54c",[42,26,49,20,61,19,72,27,66,30,52,28])
        poly("#ffe0a2",[49,34,62,32,71,34,85,36,83,41,73,44,61,41])
        poly("#bd6434",[43,24,39,8,52,16,56,23],edge,1.8)
        poly("#774034",[42,12,50,18,49,22])
        poly("#e78637",[60,22,67,9,72,7,74,24,69,29],edge,1.8)
        poly("#774034",[66,22,71,12,72,23])
        poly(edge,[61,29,69,29,72,32,66,35,61,33])
        oval(shine,68,31,1.4,1.7);poly(dark,[81,35,88,36,86,40,82,39])
        c.restore()
    } else if(style==="cloud" && kind===2) {
        // Moss giant: broad angled stone plates and a lit team breastplate.
        marchLeg(37,59,false,1.32,"#596b60")
        pivot(63,41,-.09*swing-.48*reach)
        poly("#485d62",[60,36,72,34,80,42,84,59,78,67,67,65,62,51],edge,2)
        poly("#899478",[65,37,74,37,79,44,72,48,65,46])
        poly("#6e795d",[75,48,83,50,84,60,77,66,70,60])
        c.restore()
        poly("#435967",[20,37,33,27,53,25,70,34,75,50,69,63,54,72,33,68,21,55],edge,2.4)
        poly("#889172",[22,38,34,29,51,28,45,40,29,48])
        poly(col,[32,46,48,38,64,39,71,48,65,62,52,68,36,63],edge,2)
        poly("#ffffff44",[34,47,48,40,59,41,49,49,39,54])
        poly("#462b3d51",[53,47,70,48,65,61,52,67,43,63])
        gem(56,53,8,gold);gem(56,53,4,col)
        marchLeg(56,62,true,1.28,"#788273")
        if(contact || recovery) limb([29,43,43,54,60,47],"#596c6a",14)
        pivot(29,43,.12*swing-(wind?-.83:hurt?1.12:contact?1.58:recovery?.67:0))
        c.translate(0,contact?33:recovery?10:0)
        poly("#596c6a",[18,38,27,34,37,39,39,52,34,68,24,73,14,65,11,53],edge,2.2)
        poly("#a7a781",[15,44,25,36,34,40,31,49,19,52])
        poly("#77836b",[14,54,22,50,31,54,33,64,24,70,16,64])
        poly(col,[17,43,29,40,34,45,30,51,18,50])
        if(contact || wind) line(shine,2.5,[15,57,25,61,23,66,33,63])
        c.restore()
        pivot(50,27,-.055*swing)
        poly("#78846c",[32,24,37,15,48,11,62,14,70,22,73,31,67,39,53,43,39,38],edge,2)
        poly("#b0ad83",[34,24,39,16,49,13,61,16,67,22,54,21,42,28])
        poly("#52675d",[56,24,69,22,72,31,66,39,54,42,59,34])
        poly("#394e4c",[44,27,58,24,70,26,68,33,54,35,45,33])
        line(shine,3,[54,29,59,29]);line(shine,2.8,[65,28,68,28])
        poly("#769b4d",[31,24,31,16,39,19,44,12,52,15,60,12,67,18,58,18,43,23])
        c.restore()
    } else {
        // Humanoid troops. Gear determines the silhouette before colour does.
        const worker=style==="frontier" && kind===0
        const archer=style==="frontier" ? kind===3 : kind===1
        const mage=style==="frontier" ? kind===4 : kind===2
        const healer=style==="frontier" && kind===5
        if(!worker)mantle(40,42,mage||healer?1.05:archer?.74:.93)
        if(style==="frontier") {
            marchLeg(41,59,false,.94,steel);marchLeg(52,61,true,.95,steel)
        } else { feet(39,82,step,steel);feet(56,82,-step,steel) }
        if(mage || healer) {
            poly(col,[37,42,57,41,66,72,55,78,48,74,35,78,28,73],edge,2)
            line(gold,1.8,[31,71,42,73,49,70,58,73,64,70])
        } else {
            poly(col,[34,43,57,42,64,51,61,68,50,72,34,68,30,52],edge,2)
            poly("#ffffff44",[35,45,45,43,42,63,33,61])
            line(dark,4,[33,61,61,61]);line(gold,1.3,[34,60,60,60])
            oval(gold,48,61,2.8,2.8)
        }
        if(!archer && (worker || mage || healer))
            limb([33,47,27,55,23-step,51],skin,4.4)
        const wrist=71+step+(archer?5:3)*reach
        limb([60,47,68,54-7*reach,wrist,49-4*reach],skin,4.4)
        if(worker) {
            pivot(71+step,48,.25*cycle+reach*1.94); c.translate(step,0)
            limb([72,58,73,32],dark,3)
            poly(steel,[65,33,80,33,81,39,65,39],edge);c.restore()
        } else if(archer) {
            bow(wrist,45)
            const hand=wind?wrist-27:contact?32:recovery?29:61
            limb([34,48,wind?21:40,wind?43:53,hand,wind?45:49],skin,5)
            line(col,5,[34,48,wind?22:40,wind?44:53])
        } else if(mage || healer) {
            pivot(wrist,48,.33*reach)
            staff(wrist,37,true)
            if(contact || wind) oval(healer?"#9b93ffb3":"#8a91eeff",wrist+2,13,11,11)
            c.restore()
            if(healer) {
                poly(gold,[26,49,35,49,35,62,26,62],edge)
                line("#f6f0ca",2,[30,52,30,59]);line("#f6f0ca",2,[27,55,33,55])
            }
        } else {
            pivot(wrist,45,contact?1.21:wind?-.25:reach*1.4)
            sword(wrist,44);c.restore()
            shield(hurt?50:29-step-4*reach,hurt?47:55,.82)
        }
        if(style==="frontier") {
            // A near cheek, one full eye and a narrow far eye establish the facing.
            poly(skin,[36,27,43,19,56,20,62,26,64,33,69,36,64,39,61,44,50,46,39,40],edge,1.8)
            poly(skinLight,[43,26,53,22,60,27,60,34,66,36,60,40,50,42,43,36])
            poly("#9f6549",[37,30,43,28,45,38,51,43,41,39])
            if(worker) {
                poly("#a36d36",[32,28,36,20,45,15,57,16,64,22,66,27],edge)
                poly(gold,[35,24,41,18,51,17,58,20,48,21])
                line(shine,2,[34,28,48,26,66,28])
            } else if(mage || healer || archer) {
                poly(col,[33,29,36,22,43,16,55,16,62,23,66,28,55,26,42,30],edge,1.8)
                poly("#ffffff55",[37,23,44,18,53,17,48,22])
                line(gold,2,[35,29,48,26,63,28])
            } else {
                poly(steel,[32,30,34,23,41,17,53,15,61,20,66,27,59,28,47,27,39,32],edge,2)
                poly(silver,[35,25,42,19,52,17,58,20,46,23])
                line(edge,2,[39,30,48,28,63,29])
                poly(col,[43,18,39,12,46,9,54,12,56,16])
            }
            oval(edge,56,33,1.7,2.1);oval(edge,64,33,1,1.6)
            line("#a06446",1.3,[56,41,61,40,63,39])
        } else {
            portrait(worker,archer,mage,healer)
        }
        if(!worker && !mage && !healer && !archer) {
            poly(steel,[39,45,48,43,57,45,56,54,48,58,39,53],edge)
            line(silver,1.5,[42,47,47,45,52,46])
        }
    }
    // Contact accents share the silhouette's cached pose and mirror with its weapon.
    if(!aspect && contact && style==="frontier" && (kind===1 || kind===2)) {
        const h=kind===2 ? 0 : 11
        poly("#76bbecfa",[48,4+h,65,6+h,79,13+h,89,26+h,92,38+h,83,27+h,73,16+h,63,10+h])
        line("#e6ffffdf",2,[58,5+h,72,9+h,82,16+h,89,26+h,92,37+h])
        line("#99bfeaff",1.6,[74,5+h,84,12+h,91,21+h])
    } else if(!aspect && contact && (style==="storm" || style==="cloud") && kind===2) {
        poly("#bdffdb8d",[61,77,52,66,68,73,72,65,73,74,94,62,85,77])
        line("#ffefb5",2,[79,69,85,60])
        line("#ffefb5",2,[54,71,47,63])
    } else if(!aspect && contact && style==="frontier" && (kind===4 || kind===5)) {
        const gleam=kind===5 ? "#a4ffd0" : "#b2f6ff"
        poly(gleam,[76,1,79,10,89,13,79,15,76,24,73,16,66,13,74,10])
        line(shine,2,[82,21,89,28])
    }
    if(upgraded) {
        // A small gold rank clasp remains readable at board scale.
        gem(48,65,4,gold)
    }
    c.restore()
}

// Small equipment badges used beside the expedition's player portraits.
function equipment(c, kind) {
    const edge="#263444", gold="#f4c778", light="#fff0b7"
    function face(color,a) {
        c.beginPath();c.moveTo(a[0],a[1])
        for(let i=2;i<a.length;i+=2)c.lineTo(a[i],a[i+1])
        c.closePath();c.fillStyle=color;c.fill();c.strokeStyle=edge;c.lineWidth=2;c.stroke()
    }
    c.save();c.lineJoin="round";c.lineCap="round"
    if(kind===0) {
        face("#996743",[22,23,30,13,65,13,76,25,76,74,68,82,27,82,20,72])
        face("#d39e62",[23,25,31,17,65,17,72,25,66,40,28,40])
        face(gold,[40,34,55,34,55,48,40,48])
    } else if(kind===1) {
        face("#c54e45",[15,28,81,28,83,70,74,79,22,79,14,70])
        face(light,[40,36,55,36,55,45,65,45,65,58,55,58,55,68,40,68,40,58,30,58,30,45,40,45])
    } else if(kind===2) {
        face("#567c8c",[10,37,24,28,44,33,51,38,59,33,77,28,87,37,81,60,62,64,51,51,43,51,33,64,15,60])
        face("#84d8da",[16,39,25,34,42,38,40,49,31,58,20,55])
        face("#84d8da",[59,38,75,34,81,39,77,55,64,58,56,49])
    } else {
        face("#b7824e",[28,79,20,62,13,46,19,40,28,47,27,23,34,20,40,38,41,14,49,13,52,37,56,18,64,20,63,43,70,30,77,34,72,61,62,80])
        face(gold,[26,68,65,67,62,81,29,81])
    }
    c.restore()
}
