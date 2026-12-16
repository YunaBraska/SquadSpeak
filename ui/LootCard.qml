pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic

Button {
    id: card
    required property int code
    required property bool marked
    required property string hint
    readonly property color ink: ["#193568","#791f41","#214e46","#804219","#46216d"][code]
    readonly property color glow: ["#5de4ff","#ff715f","#71f2a4","#ffb441","#d99bff"][code]
    readonly property bool lit: marked || hovered || visualFocus
    Accessible.description: hint
    Accessible.checkable: true
    Accessible.checked: marked
    hoverEnabled: true
    padding: 0
    transform: Translate {
        y: card.down ? 1 : card.marked ? -5 : 0
        Behavior on y { NumberAnimation { duration: Theme.reducedMotion ? 0 : 140 } }
    }
    background: Rectangle {
        radius: width*.078
        color: card.marked ? "#fff082" : card.lit ? "#fff8d3" : "#c69b61"
        Rectangle {
            anchors.fill: parent; anchors.margins: card.lit ? 3 : 1.5
            radius: parent.radius-1
            color: card.ink
            border.color: "#391925"
            Rectangle {
                anchors.fill: parent; anchors.margins: 3
                radius: parent.radius*.7; color: "transparent"; border.color: "#bdffd285"
            }
        }
    }
    contentItem: Item {
        Canvas {
            id: art
            readonly property int symbol: card.code
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width-10; height: parent.height*.72
            y: 5
            onSymbolChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                if (width<1 || height<1) return
                const c=getContext("2d"), tau=2*Math.PI
                c.reset()
                c.translate(width/2,height/2)
                const s=Math.min(width/100,height/84)
                c.scale(s,s)
                const gold="#ffda83", ivory="#fff2ca", outline="#331d34"
                function disc(x,y,r,fill,stroke,lw) {
                    c.beginPath(); c.arc(x,y,r,0,tau)
                    if(fill) { c.fillStyle=fill; c.fill() }
                    if(stroke) { c.lineWidth=lw; c.strokeStyle=stroke; c.stroke() }
                }
                function shape(points,color,stroke,lw) {
                    c.beginPath(); c.moveTo(points[0],points[1])
                    for(let k=2;k<points.length;k+=2) c.lineTo(points[k],points[k+1])
                    c.closePath(); c.fillStyle=color; c.fill()
                    if(stroke) { c.strokeStyle=stroke; c.lineWidth=lw; c.stroke() }
                }
                c.lineJoin="round"; c.lineCap="round"
                const aura=c.createRadialGradient(0,0,2,0,0,43)
                aura.addColorStop(0,card.glow); aura.addColorStop(1,"transparent")
                disc(0,0,43,aura)
                for(let i=0;i<24;i++) {
                    c.rotate(tau/24)
                    shape([-2,-21,0,i%2 ? -34 : -41,2,-21],"#fff4ba45")
                }
                disc(0,0,34,null,gold,1)
                for(const sign of [-1,1]) {
                    const x=sign*42
                    shape([x,-38,x+3,-32,x,-26,x-3,-32],gold)
                    shape([x,21,x+1,26,x+5,27,x+1,28,x,33,x-1,28,x-5,27,x-1,26],ivory)
                }
                if(symbol===0) {
                    shape([0,5,8,0,31,22,23,30],gold,outline,3)
                    disc(-6,-6,22,gold,outline,3)
                    disc(-6,-6,17,"#136891","#b27a36",2)
                    shape([-21,-6,-12,-12,-6,-13,1,-12,9,-6,1,0,-6,1,-12,0],ivory)
                    disc(-6,-6,7,"#42dbff"); disc(-6,-6,4,outline); disc(-4,-9,2,ivory)
                    c.beginPath(); c.arc(-6,-6,14,3.8,4.75); c.lineWidth=2; c.strokeStyle=ivory; c.stroke()
                } else if(symbol===1) {
                    const points=[]
                    for(let i=0;i<20;i++) {
                        const r=i%2 ? 19 : 32
                        points.push(r*Math.sin(tau*i/20),-r*Math.cos(tau*i/20))
                    }
                    shape(points,"#fd6241",outline,3)
                    disc(0,0,17,"#8d203e",gold,2)
                    shape([-4,-11,4,-11,2,3,-2,3],ivory)
                    disc(0,9,3,ivory)
                } else if(symbol===2) {
                    shape([-24,-20,8,0,-24,20],ivory,outline,3)
                    shape([10,-21,20,-21,20,21,10,21],gold,outline,3)
                    for(let i=-1;i<=1;i++) {
                        c.fillStyle=gold; c.fillRect(-34+Math.abs(i)*3,i*7-1,7,2)
                    }
                } else if(symbol===3) {
                    for(const sign of [-1,1]) {
                        c.save(); c.translate(sign*11,0); c.rotate(sign*.26)
                        c.beginPath(); c.roundedRect(-15,-22,30,44,4,4)
                        c.fillStyle=ivory; c.fill(); c.lineWidth=3; c.strokeStyle=outline; c.stroke()
                        shape([0,-11,8,0,0,11,-8,0],sign<0 ? "#cb4044" : "#5c338b")
                        c.restore()
                    }
                } else {
                    for(const color of [gold,ivory]) {
                        c.rotate(Math.PI)
                        c.beginPath(); c.arc(0,0,21,3.16,5.63)
                        c.strokeStyle=outline; c.lineWidth=12; c.stroke()
                        c.strokeStyle=color; c.lineWidth=7; c.stroke()
                        shape([5,-9,23,-2,25,-24],color,outline,2)
                    }
                }
            }
        }
        Rectangle {
            x: 5; y: art.y+art.height
            width: parent.width-10; height: parent.height-y-5; radius: 3
            gradient: Gradient {
                GradientStop { position: 0; color: "#ffe0a2" }
                GradientStop { position: .36; color: "#fff2cc" }
                GradientStop { position: 1; color: "#eed09b" }
            }
            Text {
                id: title
                topPadding: 1; width: parent.width-4; height: parent.height
                anchors.horizontalCenter: parent.horizontalCenter
                text: card.text; color: card.ink; font.bold: true
                font.pixelSize: Math.min(20,card.width*.15); minimumPixelSize: 9; fontSizeMode: Text.Fit
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
        }
        Rectangle {
            anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 3
            visible: card.marked; color: "#fff18c"; border.color: "#583b1f"
            width: Math.min(30,parent.width*.26); height: width; radius: width/2
            Text { anchors.centerIn: parent; text: "✓"; color: "#302233"; font.bold: true; font.pixelSize: parent.width*.74 }
        }
    }
}
