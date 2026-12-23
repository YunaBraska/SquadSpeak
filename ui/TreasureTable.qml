import QtQuick
import "ArcadeScenery.js" as Scenery

// The same walnut rim and gold inlay follow the layout of the chests.
SceneCanvas {
    id: table
    objectName: "lootTable"
    required property bool grid
    onGridChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        if(width<1 || height<1) return
        const c=getContext("2d"), tau=2*Math.PI
        c.reset()
        c.translate(width/2,height/2)
        c.scale(width/400,height/400)
        function ring(r,color,stroke,w) {
            c.beginPath()
            if(grid && r>100) c.roundedRect(-r,-r,2*r,2*r,32,32)
            else c.arc(0,0,r,0,tau)
            if(color) { c.fillStyle=color; c.fill() }
            if(stroke) { c.lineWidth=w; c.strokeStyle=stroke; c.stroke() }
        }
        const wood=c.createLinearGradient(0,-195,0,195)
        wood.addColorStop(0,"#ffbe60"); wood.addColorStop(.18,"#873e29")
        wood.addColorStop(.72,"#4b1f26"); wood.addColorStop(1,"#e19849")
        c.save()
        c.translate(0,7);ring(193,"#301427","#1b0c1e",5)
        for(let i=0;!grid && i<56;++i) {
            c.rotate(tau/56)
            Scenery.polygon(c,i%2 ? "#944224" : "#c97230",[-8,194,8,194,6,188,-6,188])
        }
        c.restore()
        ring(194,wood,"#371427",3); ring(190,null,"#ffcf70",2)
        ring(185,null,"#632620",4); ring(181,null,"#efab52",2)
        const felt=c.createRadialGradient(-13,-22,4,0,0,180)
        felt.addColorStop(0,"#267985"); felt.addColorStop(.64,"#163849"); felt.addColorStop(1,"#17132e")
        ring(177,felt,"#391523",4)
        ring(174,null,"#efb051",2); ring(169,null,"#b46e45",1)
        ring(159,null,"#b2756545",1)
        c.lineCap="round"
        for(let i=0;i<(grid?4:32);++i) {
            c.rotate(tau/(grid?4:32))
            if(!grid) {
                c.beginPath(); c.moveTo(-14,-163); c.quadraticCurveTo(0,-146,14,-163)
                c.strokeStyle="#c28c57"; c.lineWidth=1.2; c.stroke()
                c.beginPath(); c.arc(0,-162,i%4===0 ? 3.8 : 1.8,0,tau)
                c.fillStyle="#ffd678"; c.fill()
            }
            if(grid || i%4===0) {
                c.beginPath(); c.moveTo(0,-195); c.lineTo(9,-184)
                c.lineTo(0,-173); c.lineTo(-9,-184); c.closePath()
                c.fillStyle="#72206f"; c.strokeStyle="#ffd776"; c.lineWidth=2; c.fill(); c.stroke()
                c.beginPath(); c.moveTo(-4,-184); c.lineTo(0,-191); c.lineTo(4,-184)
                c.fillStyle="#ff94ff"; c.fill()
            }
        }
        // A central nest of enamel scales. Keep the playing surface calm
        // under the loot and make the dragon read as its light source.
        Scenery.glow(c,0,0,150,150,"#30ffcf",.27)
        for(let i=0;i<24;i++) {
            c.rotate(tau/24)
            Scenery.polygon(c,i%2 ? "#45479da2":"#5737868b",[-10,-62,0,-118,10,-62,0,-46])
            Scenery.polygon(c,"#6cffde8e",[0,-56,0,-98,6,-65])
        }
        ring(65,"#252344","#ffc065",2)
        ring(58,"#49314a","#8e5526",2)
        for(let j=0;j<52;j++) {
            c.rotate(2.4)
            const y=Math.sqrt((j*7)%52)*7.2
            Scenery.oval(c,"#76361e",0,y,8,6)
            Scenery.oval(c,j%2?"#e68b22":"#ffbd3c",0,y-1.6,7,5)
            Scenery.oval(c,"#ffef9a",-1,y-4,4,1.3)
        }
        c.globalAlpha=1
    }
}
