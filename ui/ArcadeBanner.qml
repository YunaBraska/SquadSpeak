pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeInfo.js" as Info

Image {
    id: banner
    required property string gameId
    readonly property bool painted: gameId==="storm" || gameId==="echo"
    source: !painted && Info.games.includes(gameId) ? Info.art("banner-"+gameId) : ""
    fillMode: Image.PreserveAspectCrop
    clip: true
    mipmap: true
    Loader {
        anchors.fill: parent
        active: banner.painted && banner.visible
        sourceComponent: Canvas {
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
                const sx=m+(storm?0:68)
                for(let r=125;r>=65;r-=15) sun(sx,103,r,"#21ffecb3")
                sun(sx,103,63,"#fff6b8")
                for(let i=0;i<60;i++) sun((i*57.4)%w,12+(i*79)%150,1+i%3,"#aefffdd2")
                if(storm) {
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
                            c.fillStyle="#653749";c.fillRect(a,y-18,6,24)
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
                }
            }
            Repeater {
                model: art.storm ? 2 : 0
                Image {
                    required property int index
                    width:parent.height*.85; height:width; y:parent.height*.12
                    x:(parent.width-width)/2+(index?1:-1)*parent.height*.52
                    source:Info.art(9+index); mirror:index===1; fillMode: Image.PreserveAspectFit
                    sourceSize.width:240
                }
            }
        }
    }
}
