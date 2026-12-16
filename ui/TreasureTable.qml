import QtQuick

// A turned walnut rim and gold inlay on plum felt. Only the table size changes this artwork.
Canvas {
    id: table
    objectName: "lootTable"
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        if(width<1 || height<1) return
        const c=getContext("2d"), tau=2*Math.PI
        c.reset()
        c.translate(width/2,height/2)
        c.scale(width/400,height/400)
        function ring(r,color,stroke,w) {
            c.beginPath(); c.arc(0,0,r,0,tau)
            if(color) { c.fillStyle=color; c.fill() }
            if(stroke) { c.lineWidth=w; c.strokeStyle=stroke; c.stroke() }
        }
        const wood=c.createLinearGradient(0,-195,0,195)
        wood.addColorStop(0,"#ffbe60"); wood.addColorStop(.18,"#873e29")
        wood.addColorStop(.72,"#4b1f26"); wood.addColorStop(1,"#e19849")
        c.save(); c.translate(0,6); ring(193,"#311322","#1b0c1e",5); c.restore()
        ring(194,wood,"#371427",3); ring(190,null,"#ffcf70",2)
        ring(185,null,"#632620",4); ring(181,null,"#efab52",2)
        const felt=c.createRadialGradient(-13,-22,4,0,0,180)
        felt.addColorStop(0,"#793675"); felt.addColorStop(.65,"#502157"); felt.addColorStop(1,"#270e36")
        ring(177,felt,"#391523",4)
        ring(174,null,"#efb051",2); ring(169,null,"#b46e45",1)
        ring(159,null,"#b2756545",1)
        c.lineCap="round"
        for(let i=0;i<32;++i) {
            c.rotate(tau/32)
            c.beginPath(); c.moveTo(-14,-163); c.quadraticCurveTo(0,-146,14,-163)
            c.strokeStyle="#c28c57"; c.lineWidth=1.2; c.stroke()
            c.beginPath(); c.arc(0,-162,i%4===0 ? 3.8 : 1.8,0,tau)
            c.fillStyle="#ffd678"; c.fill()
            if(i%4===0) {
                c.beginPath(); c.moveTo(0,-195); c.lineTo(9,-184)
                c.lineTo(0,-173); c.lineTo(-9,-184); c.closePath()
                c.fillStyle="#72206f"; c.strokeStyle="#ffd776"; c.lineWidth=2; c.fill(); c.stroke()
                c.beginPath(); c.moveTo(-4,-184); c.lineTo(0,-191); c.lineTo(4,-184)
                c.fillStyle="#ff94ff"; c.fill()
            }
        }
        // Interlocking petal loops and radial lobes around the dragon.
        c.strokeStyle="#e1909c"; c.lineWidth=1.15; c.globalAlpha=.44
        for(let i=0;i<16;++i) {
            c.rotate(tau/16)
            c.beginPath(); c.moveTo(0,-43)
            c.bezierCurveTo(-48,-81,-11,-110,0,-141)
            c.bezierCurveTo(11,-110,48,-81,0,-43)
            c.stroke()
        }
        ring(76,null,"#ffd891",2); ring(69,"#39103f","#ffbc78",1)
        c.globalAlpha=1
    }
}
