pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info
import "FrontierArt.js" as Village
import "ArcadeFunkenArt.js" as Sparks
import "ConvoyArt.js" as Convoy

Image {
    id: banner
    required property string gameId
    property color surround: Theme.surface
    ArcadeCorners { border.color: banner.surround }
    readonly property bool painted: gameId==="storm" || gameId==="evac" || gameId==="echo" || gameId==="frontier" || gameId==="funken" || gameId==="convoy"
    source: !painted && /^[a-z]+$/.test(gameId) ? Info.art("banner-"+gameId) : ""
    fillMode: Image.PreserveAspectCrop
    clip: true
    mipmap: true
    Loader {
        anchors.fill: parent
        active: banner.painted && banner.visible
        sourceComponent: SceneCanvas {
            id: art
            readonly property bool storm: banner.gameId==="storm"
            onStormChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                if(width<1 || height<1) return
                const c=getContext("2d")
                c.reset()
                const w=256*width/height, m=w/2
                c.scale(width/w,height/256)
                if(banner.gameId==="convoy") { Convoy.banner(c,w,256,172); return }
                function poly(a,color) {
                    c.beginPath(); c.moveTo(a[0],a[1])
                    for(let i=2;i<a.length;i+=2) c.lineTo(a[i],a[i+1])
                    c.closePath(); c.fillStyle=color; c.fill()
                }
                function sun(x,y,r,color) {
                    c.fillStyle=color; c.beginPath(); c.arc(x,y,r,0,Math.PI*2); c.fill()
                }
                const sky=c.createLinearGradient(0,0,0,256)
                sky.addColorStop(0,storm?"#241964":"#1d646c")
                sky.addColorStop(.52,storm?"#9f68f2":"#ffc975")
                sky.addColorStop(1,storm?"#ff996a":"#f46b45")
                c.fillStyle=sky; c.fillRect(0,0,w,256)
                // Clouds and the distant ridge are painted once per size, never per frame.
                for(let i=0;i<18;i++) {
                    const x=(i*127.31)%w, y=12+(i*53)%102
                    const haze=c.createRadialGradient(x,y,1,x,y,76)
                    haze.addColorStop(0,storm?"#4492deff":"#52fcf3af");haze.addColorStop(1,"transparent")
                    sun(x,y,76,haze)
                }
                for(let i=-50;i<w+50;i+=57){
                    const y=95+32*Math.sin(i*.05)
                    poly([i-72,180,i,y,i+86,168,i+86,200,i-72,200],storm?"#66434592":"#55428179")
                    poly([i-21,y+24,i,y,i+27,y+22,i+7,y+16,i,y+24],storm?"#b6bdecff":"#7efde9aa")
                }
                const sx=m+(storm?0:68)
                for(let r=125;r>=65;r-=15) sun(sx,103,r,"#21ffecb3")
                sun(sx,103,63,"#fff6b8")
                for(let i=0;i<60;i++) sun((i*57.4)%w,12+(i*79)%150,1+i%3,"#aefffdd2")
                if(banner.gameId==="evac") {
                    c.fillStyle="#da0a2439";c.fillRect(0,0,w,256)
                    for(let i=0;i<w;i+=37) {
                        const roof=126+(i*751)%92
                        c.fillStyle="#12263c";c.fillRect(i,roof,36,256-roof)
                        for(let y=roof+8;y<244;y+=13) {
                            c.fillStyle=y%3?"#254766":"#dc9361";c.fillRect(i+6,y,21,4)
                        }
                    }
                    poly([m-22,92,m-96,256,m+96,256,m+22,92],"#5566fff1")
                    poly([m-106,50,m-24,68,m,44,m+24,68,m+106,50,m+66,101,m+18,100,m,136,m-18,100,m-66,101],"#081722")
                    for(const side of [-1,1]) {
                        poly([m+side*94,60,m+side*24,75,m+side*63,89],"#568898")
                        sun(m+side*55,98,6,"#82ffe5")
                    }
                    Info.mark(c,"core",m,83,40,"#ffe2a1")
                    Info.mark(c,"core",m,206,57,"#ffca54")
                    return
                }
                if(banner.gameId==="funken") {
                    c.fillStyle="#306e60";c.fillRect(0,144,w,112)
                    c.save();c.translate(m-170,116);c.scale(.7,.7)
                    for(let i=-Math.ceil(w/65);i<Math.ceil(w/65);i++) {
                        c.save();c.translate(200+i*100,0)
                        const terrain=[1,3,9,6,2,4,1][((i+9)%7+7)%7]
                        Sparks.tile(c,terrain,terrain===6?5:0,1,i+221)
                        c.restore()
                    }
                    c.restore()
                    Village.house(c,0,m-3,130,114,"#fbd260")
                    Sparks.crystal(c,m-109,151,35)
                } else if(banner.gameId==="frontier") {
                    Village.banner(c,w,m)
                } else if(storm) {
                    for(let j=0;j<2;j++) {
                        c.save(); c.translate(m,0); c.scale(j?1:-1,1)
                        for(let i=0;i<w/2;i+=120) {
                            poly([i,136,i+45,92,i+140,149,i+140,225,i+68,192],"#aa484c98")
                            poly([i+30,160,i+82,124,i+122,197,i+92,250],"#ca293969")
                        }
                        poly([122,0,113,36,81,69,117,57,79,128,134,48,100,58,150,0],"#cefaff")
                        for(let i=0;i<11;i++) {
                            const a=20+i*3, y=105+i*i*1.35
                            poly([0,y,a,y,a+4,y+i*2+3,0,y+i*2+3],i%2?"#ab6860":"#d49364")
                            poly([a,y,a+8,y-2,a+13,y+i*2+3,a,y+i*2+3],"#ffd98b")
                            c.strokeStyle="#661d343e";c.lineWidth=4
                            c.beginPath();c.moveTo(a,y-18);c.lineTo(a+3,y-16+i*3);c.stroke()
                            c.fillStyle="#653749";c.fillRect(a,y-18,6,24)
                            c.fillStyle="#ffeeb2";c.fillRect(a,y-18,6,4)
                            if(i%3===0)poly([a+3,y-16,a+21,y-10,a+3,y-4],"#e34563")
                        }
                        c.restore()
                    }
                    c.fillStyle="#ffe4ab"; c.fillRect(m-16,70,32,39)
                    poly([m-25,74,m,34,m+25,74],"#d6415f")
                    poly([m-24,74,m,34,m+2,74],"#ff7b5b")
                    c.fillStyle="#472c62";c.fillRect(m-4,83,8,26)
                } else {
                    for(let j=0;j<2;j++) for(let i=0;i<w+40;i+=37) {
                        const h=(i*17+j*24)%112+30
                        const base=j?238:201
                        c.fillStyle=j?"#244752":"#99725c"; c.fillRect(i,base-h,40,h)
                        c.fillRect(i+11,base-h-14,4,19)
                        c.fillStyle=j?"#356465":"#ae8863";c.fillRect(i,base-h,9,h)
                        for(let k=0;k<h-14;k+=18) {
                            c.fillStyle=k%3?"#42716d":"#fbcd72"
                            c.fillRect(i+13,base-h+k+5,6,8);c.fillRect(i+25,base-h+k+5,5,8)
                        }
                    }
                    for(let x=0;x<w+30;x+=21) {
                        const h=(x*13)%101+44
                        for(let k=0;k<3;k++) {
                            const r=15+6*k,y=250-h+k*h*.26
                            poly([x-r,y+h*.6,x,y,x+r,y+h*.6],"#123f40")
                            poly([x-r,y+h*.6,x,y,x,y+h*.6],"#276254")
                        }
                    }
                    const x=m-73
                    c.strokeStyle="#ffe38a"; c.lineWidth=5
                    for(let i=1;i<=3;i++) {
                        c.beginPath();c.arc(x,106,16*i,3.8,5.65);c.stroke()
                    }
                    c.fillStyle="#0f2a34";c.fillRect(x-4,106,8,120)
                    sun(x,106,9,"#fff596")
                    c.translate(m+57,10)
                    poly([-124,256,-91,180,-41,142,30,142,88,193,111,256],"#0c2934")
                    poly([-105,256,-83,185,-43,161,22,153,-24,196,-48,256],"#3d8273")
                    sun(-8,125,69,"#103442");sun(-7,119,65,"#72ae8c");sun(3,126,60,"#346858")
                    poly([-64,141,-52,101,-22,82,21,91,44,124,39,160,1,187,-46,164],"#183546")
                    poly([-49,115,-26,100,17,107,30,128,18,142,-33,136],"#7fffe8")
                    poly([-49,115,-26,100,-8,104,-31,132],"#e5fff3")
                    poly([-68,149,-4,168,45,138,41,176,-15,199,-56,181],"#d46635")
                    poly([-45,158,-8,170,41,146,-3,182],"#ffb448")
                    sun(-60,130,17,"#132c37"); sun(-60,130,10,"#f7b664")
                    poly([-41,86,-32,67,0,57,23,69,-4,66],"#c4ebaf")
                    poly([-21,118,-9,109,14,113,22,126,6,123,-5,130],"#2aa6ad")
                    for(let i=0;i<5;i++){
                        c.fillStyle="#345248"; c.fillRect(-18+7*i,148,4,10)
                    }
                    poly([-91,242,-70,188,-52,175,-45,208,-54,253],"#456858")
                    poly([32,164,50,174,88,228,48,211],"#456858")
                    c.translate(-m-57,-10)
                }
                const shade=c.createRadialGradient(m,112,62,m,112,w*.57)
                shade.addColorStop(0,"transparent");shade.addColorStop(1,"#8810112b")
                c.fillStyle=shade;c.fillRect(0,0,w,256)
                for(let j=0;j<52;j++) {
                    const x=(j*334.1)%w,y=114+(j*41)%146
                    sun(x,y,j%3+.6,storm?"#9effef9a":"#bdabfce4")
                }
            }
            Repeater {
                model: art.storm ? 2 : 0
                ArcadeFigure {
                    required property int index
                    width:parent.height*.85; height:width; y:parent.height*.12
                    x:(parent.width-width)/2+(index?1:-1)*parent.height*.52
                    kind:1+index; styleName:"storm"; ink:Info.playerColor(index); mirrored:index===1
                }
            }
        }
    }
}
