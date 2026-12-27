import QtQuick
import "ArcadeInfo.js" as Info

SceneCanvas {
    id: root
    property string symbol: "audio"
    property string description: ""
    Accessible.role: Accessible.Graphic
    Accessible.name: description
    property color color: Theme.text
    implicitWidth: 18
    implicitHeight: 18
    onSymbolChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const c = getContext("2d")
        c.reset(); c.scale(width / 24, height / 24)
        c.strokeStyle = color; c.fillStyle = color; c.lineWidth = 1.6
        c.lineCap = "round"; c.lineJoin = "round"
        const line = function(points) {
            c.beginPath(); c.moveTo(points[0], points[1])
            for (let i = 2; i < points.length; i += 2) c.lineTo(points[i], points[i + 1])
            c.stroke()
        }
        if (symbol.startsWith("arcade-")) {
            Info.mark(c,symbol.slice(7),12,12,24,color)
        } else if (symbol === "expression") {
            c.beginPath(); c.arc(12, 12, 9, 0, Math.PI * 2); c.stroke()
            line([9, 9, 9, 10]); line([15, 9, 15, 10])
            c.beginPath(); c.arc(12, 12, 5, .45, Math.PI - .45); c.stroke()
        } else if (symbol === "outfit") {
            line([8,3,2,6,3,11,6,10,6,21,18,21,18,10,21,11,22,6,16,3])
            c.beginPath(); c.arc(12, 3, 4, 0, Math.PI); c.stroke()
        } else if (symbol === "hammer") {
            line([10,10,3,18,3,20,5,21,13,13])
            line([5,7,9,3,13,3,18,8,20,7,22,9,17,14,15,12,16,10,12,7,9,6,5,7])
        } else if (symbol === "furnish") {
            line([5,11,5,7,7,5,17,5,19,7,19,11])
            line([3,18,3,11,7,11,7,14,17,14,17,11,21,11,21,18,3,18])
            line([5,18,5,20]); line([19,18,19,20])
        } else if (symbol === "blueprint") {
            line([9,21,3,21,3,3,21,3,21,21,15,21])
            line([3,12,8,12]); line([13,12,21,12]); line([13,12,13,3])
        } else if (symbol === "doors") {
            line([3,21,21,21]); line([5,21,5,4,19,4,19,21]); line([5,4,14,7,14,21]); line([11,14,11,15])
        } else if (symbol === "paw") {
            for (const [x,y] of [[4,10],[9,6],[15,6],[20,10]]) {
                c.beginPath(); c.arc(x,y,1.8,0,Math.PI*2); c.fill()
            }
            c.beginPath(); c.moveTo(12,10)
            c.bezierCurveTo(8,10,2,20,8,20)
            c.quadraticCurveTo(12,18,16,20)
            c.bezierCurveTo(22,20,16,10,12,10); c.fill()
        } else if (symbol === "floor") {
            line([6,7,18,7,22,19,2,19,6,7]); line([12,7,12,19]); line([5,12,19,12])
        } else if (symbol === "wall") {
            c.strokeRect(3,4,18,16); line([3,9,21,9]); line([3,15,21,15])
            line([12,4,12,9]); line([8,9,8,15]); line([16,9,16,15]); line([12,15,12,20])
        } else if (symbol === "rug") {
            c.strokeRect(5,6,14,12); line([8,12,12,9,16,12,12,15,8,12])
            for (let y=7;y<=17;y+=5) { line([2,y,5,y]); line([19,y,22,y]) }
        } else if (symbol === "grid") {
            for (const x of [3,14]) for (const y of [3,14]) c.strokeRect(x,y,7,7)
        } else if (symbol === "table") {
            line([2,10,5,5,19,5,22,10,2,10,2,12,22,12,22,10])
            line([4,12,4,20]); line([20,12,20,20]); line([8,12,8,16]); line([16,12,16,16])
        } else if (symbol === "window") {
            c.strokeRect(4,3,16,17); line([12,3,12,20]); line([4,10,20,10]); line([2,20,22,20])
        } else if (symbol === "plant") {
            line([6,14,18,14,16,21,8,21,6,14]); line([12,14,12,10])
            c.beginPath(); c.moveTo(12,11)
            c.quadraticCurveTo(3,12,3,4); c.quadraticCurveTo(11,4,12,11)
            c.quadraticCurveTo(12,2,21,2); c.quadraticCurveTo(21,11,12,11); c.stroke()
        } else if (symbol === "bulb") {
            c.beginPath(); c.arc(12,10,6,Math.PI-.95,2*Math.PI+.95)
            c.lineTo(15,17); c.lineTo(9,17); c.closePath(); c.stroke()
            line([10,21,14,21]); line([2,10,3,10]); line([21,10,22,10])
            line([4,3,5,4]); line([19,4,20,3])
        } else if (symbol === "tabletop") {
            line([3,14,21,14]); line([5,14,5,21]); line([19,14,19,21])
            line([8,5,15,5,15,9,13,11,10,11,8,9,8,5]); line([15,6,18,6,18,9,15,9])
        } else if (symbol === "pen") {
            line([3,21,4,15,16,3,21,8,9,20,3,21]); line([13,6,18,11]);line([4,15,9,20])
        } else if (symbol === "line") {
            line([6,18,18,6])
            for (const i of [4,20]) { c.beginPath(); c.arc(i,24-i,2,0,Math.PI*2); c.stroke() }
        } else if (symbol === "eraser") {
            line([10,20,4,14,15,3,21,9,10,20]); line([8,10,14,16]); line([10,20,21,20])
        } else if (symbol === "erase") {
            line([4,6,20,6]); line([9,6,9,3,15,3,15,6]); line([6,6,7,21,17,21,18,6])
            line([10,10,10,17]); line([14,10,14,17])
        } else if (symbol === "selectArea") {
            c.strokeRect(3,3,5,5); c.strokeRect(16,16,5,5)
            line([11,5,19,5,19,12]); line([5,11,5,19,12,19])
        } else if (symbol === "map") {
            line([3,5,9,3,15,5,21,3,21,19,15,21,9,19,3,21,3,5])
            line([9,3,9,19]);line([15,5,15,21])
        } else if (symbol === "hosts") {
            line([3,5,21,5,21,11,3,11,3,5])
            line([3,14,21,14,21,20,3,20,3,14])
            line([6,8,7,8]); line([6,17,7,17])
        } else if (symbol === "sidebar" || symbol === "expandSidebar") {
            c.strokeRect(2,4,20,16); line([9,4,9,20])
            line(symbol === "sidebar" ? [17,9,14,12,17,15] : [14,9,17,12,14,15])
        } else if (symbol === "fit") {
            line([3,9,3,3,9,3]); line([15,3,21,3,21,9])
            line([3,15,3,21,9,21]); line([15,21,21,21,21,15])
        } else if (symbol === "search" || symbol === "magnify") {
            if (symbol === "magnify") { line([7,10,13,10]); line([10,7,10,13]) }
            c.beginPath(); c.arc(10, 10, 6, 0, Math.PI * 2); c.stroke()
            line([15, 15, 21, 21])
        } else if (symbol === "info") {
            c.beginPath(); c.arc(12, 12, 9, 0, Math.PI * 2); c.stroke()
            line([12, 11, 12, 17]); c.beginPath(); c.arc(12, 7, 1, 0, Math.PI * 2); c.fill()
        } else if (symbol === "flag") {
            line([4,3,4,21])
            c.beginPath(); c.moveTo(5,4); c.lineTo(22,4); c.lineTo(17,9)
            c.lineTo(22,14); c.lineTo(5,14); c.closePath(); c.fill()
        } else if (symbol === "trophy") {
            line([6, 3, 18, 3, 17, 11, 12, 15, 7, 11, 6, 3]); line([12, 15, 12, 21]); line([7, 21, 17, 21])
            line([6, 5, 2, 5, 3, 10, 7, 12]); line([18, 5, 22, 5, 21, 10, 17, 12])
        } else if (symbol === "eye" || symbol === "eyeOff") {
            c.beginPath(); c.moveTo(2,12)
            c.bezierCurveTo(7,3,17,3,22,12); c.bezierCurveTo(17,21,7,21,2,12); c.stroke()
            c.beginPath(); c.arc(12,12,3,0,Math.PI*2); c.stroke()
            if(symbol==="eyeOff") line([4,3,20,21])
        } else if (symbol === "ban") {
            c.beginPath(); c.arc(12,12,9,0,Math.PI*2); c.stroke()
            line([6,6,18,18])
        } else if (symbol === "copy") {
            c.strokeRect(8, 8, 13, 13); line([4, 16, 3, 16, 3, 3, 16, 3, 16, 4])
        } else if (symbol === "translate") {
            line([3, 6, 14, 6]); line([8, 3, 8, 6]); line([5, 8, 12, 15]); line([12, 6, 10, 11, 3, 16])
            line([13, 21, 18, 10, 23, 21]); line([15, 17, 21, 17])
        } else if (symbol === "mic" || symbol === "mute") {
            c.beginPath(); c.roundedRect(9, 3, 6, 12, 3, 3); c.stroke()
            c.beginPath(); c.arc(12, 12, 7, 0, Math.PI); c.stroke()
            line([12, 19, 12, 22]); line([8, 22, 16, 22])
            if (symbol === "mute") line([3, 3, 21, 21])
        } else if (symbol === "speaker" || symbol === "deafen") {
            line([3, 9, 7, 9, 13, 4, 13, 20, 7, 15, 3, 15, 3, 9])
            if (symbol === "deafen") { line([17, 9, 23, 15]); line([23, 9, 17, 15]) }
            else { c.beginPath(); c.arc(13, 12, 6, -.8, .8); c.stroke(); c.beginPath(); c.arc(13, 12, 10, -.8, .8); c.stroke() }
        } else if (symbol === "home") {
            line([3, 10, 12, 3, 21, 10]); line([5, 9, 5, 21, 10, 21, 10, 14, 14, 14, 14, 21, 19, 21, 19, 9])
        } else if (symbol === "receiver" || symbol === "hangup") {
            if (symbol === "receiver") { c.translate(12,12); c.rotate(-2.36); c.translate(-12,-12) }
            c.beginPath(); c.moveTo(2,14); c.bezierCurveTo(2,6,22,6,22,14)
            c.lineTo(22,16); c.lineTo(17,16); c.lineTo(16,12)
            c.quadraticCurveTo(12,11,8,12); c.lineTo(7,16); c.lineTo(2,16); c.closePath(); c.fill(); c.stroke()
        } else if (symbol === "headphones") {
            c.beginPath(); c.arc(12, 11, 8, Math.PI, Math.PI * 2); c.stroke()
            c.beginPath(); c.roundedRect(4, 11, 4, 9, 2, 2); c.stroke()
            c.beginPath(); c.roundedRect(16, 11, 4, 9, 2, 2); c.stroke()
        } else if (symbol === "game") {
            c.beginPath(); c.roundedRect(2, 6, 20, 13, 5, 5); c.stroke()
            line([6, 12, 12, 12]); line([9, 9, 9, 15])
            c.beginPath(); c.arc(17, 10, 1, 0, 7); c.fill()
            c.beginPath(); c.arc(19, 14, 1, 0, 7); c.fill()
        } else if (symbol === "star" || symbol === "starFilled") {
            c.beginPath()
            for (let i=0; i<10; ++i) {
                const r=i%2 ? 4.8 : 10, angle=Math.PI*i/5
                const x=12+r*Math.sin(angle), y=12-r*Math.cos(angle)
                if (i===0) c.moveTo(x,y)
                else c.lineTo(x,y)
            }
            c.closePath()
            if (symbol === "starFilled") { c.fillStyle=Theme.accent; c.fill() }
            c.stroke()
        } else if (symbol === "music") {
            line([9, 17, 9, 5, 20, 3, 20, 15])
            c.beginPath(); c.ellipse(3, 15, 6, 5); c.fill()
            c.beginPath(); c.ellipse(14, 13, 6, 5); c.fill()
        } else if (symbol === "play") {
            line([7, 4, 20, 12, 7, 20, 7, 4])
        } else if (symbol === "stop") {
            c.fillRect(6, 6, 12, 12)
        } else if (symbol === "settings") {
            c.beginPath(); c.arc(12, 12, 6, 0, Math.PI * 2); c.stroke()
            c.beginPath(); c.arc(12, 12, 2, 0, Math.PI * 2); c.stroke()
            for (let i = 0; i < 8; ++i) { const a = i * Math.PI / 4; line([12 + 7 * Math.cos(a), 12 + 7 * Math.sin(a), 12 + 9 * Math.cos(a), 12 + 9 * Math.sin(a)]) }
        } else if (symbol === "person") {
            c.beginPath(); c.arc(12, 7, 4, 0, Math.PI * 2); c.stroke()
            c.beginPath(); c.arc(12, 21, 8, Math.PI, Math.PI * 2); c.stroke()
        } else if (symbol === "speech") {
            c.lineWidth=2.8
            line([3,10,3,14]); line([7.5,6,7.5,18]); line([12,2,12,22]); line([16.5,7,16.5,17]); line([21,10,21,14])
        } else if (symbol === "signal") {
            line([5, 18, 5, 21]); line([10, 13, 10, 21]); line([15, 8, 15, 21]); line([20, 3, 20, 21])
        } else if (symbol === "remote") {
            line([3, 4, 21, 4, 21, 16, 3, 16, 3, 4]); line([12, 16, 12, 21]); line([8, 21, 16, 21])
            line([8, 10, 16, 10, 13, 7]); line([16, 10, 13, 13])
        } else if (symbol === "image") {
            line([3, 3, 21, 3, 21, 21, 3, 21, 3, 3]); line([3, 17, 9, 11, 14, 16, 17, 13, 21, 17])
            c.beginPath(); c.arc(16, 8, 2, 0, 7); c.stroke()
        } else if (symbol === "paste") {
            line([8, 5, 4, 5, 4, 21, 20, 21, 20, 5, 16, 5])
            line([8, 3, 16, 3, 16, 7, 8, 7, 8, 3])
            line([8, 12, 16, 12]); line([8, 16, 14, 16])
        } else if (symbol === "screen") {
            line([3, 4, 21, 4, 21, 16, 3, 16, 3, 4])
            line([12, 16, 12, 21]); line([8, 21, 16, 21])
        } else if (symbol === "previous" || symbol === "next") {
            if (symbol === "previous") { c.translate(24, 0); c.scale(-1, 1) }
            line([5, 5, 16, 12, 5, 19, 5, 5]); line([19, 5, 19, 19])
        } else if (symbol === "send") {
            line([4, 4, 21, 12, 4, 20, 7, 12, 4, 4]); line([7, 12, 15, 12])
        } else if (symbol === "more") {
            for (let i = 5; i <= 19; i += 7) { c.beginPath(); c.arc(i, 12, 1.2, 0, 7); c.fill() }
        } else if (symbol === "down") {
            line([7, 10, 12, 15, 17, 10])
        } else if (symbol === "sleep") {
            line([7, 5, 18, 5, 7, 18, 18, 18])
        } else if (symbol === "check") {
            line([5, 12, 10, 17, 20, 6])
        } else if (symbol === "chat") {
            line([4, 4, 20, 4, 20, 16, 10, 16, 4, 21, 4, 4])
            line([8, 8, 16, 8]); line([8, 12, 13, 12])
        } else if (symbol === "channel") {
            line([8, 3, 5, 21]); line([18, 3, 15, 21])
            line([3, 9, 21, 9]); line([2, 16, 20, 16])
        } else if (symbol === "shield") {
            line([12, 3, 20, 6, 19, 15, 12, 22, 5, 15, 4, 6, 12, 3])
            line([8, 12, 11, 15, 16, 9])
        } else if (symbol === "lock") {
            c.beginPath(); c.roundedRect(5, 10, 14, 11, 2, 2); c.stroke()
            c.beginPath(); c.arc(12, 10, 4, Math.PI, Math.PI * 2); c.stroke()
            line([12, 14, 12, 17])
        } else if (symbol === "leave") {
            line([10, 4, 4, 4, 4, 20, 10, 20]); line([9, 12, 21, 12])
            line([16, 7, 21, 12, 16, 17])
        } else if (symbol === "link") {
            line([8, 14, 5, 17, 8, 20, 13, 15]); line([11, 9, 16, 4, 20, 8, 16, 12])
            line([9, 15, 15, 9])
        } else if (symbol === "remove") {
            line([4, 6, 20, 6]); line([9, 6, 9, 3, 15, 3, 15, 6])
            line([6, 6, 7, 21, 17, 21, 18, 6])
            line([10, 10, 10, 17]); line([14, 10, 14, 17])
        } else if (symbol === "close") {
            line([6, 6, 18, 18]); line([18, 6, 6, 18])
        } else if (symbol === "plus") {
            line([12, 4, 12, 20]); line([4, 12, 20, 12])
        } else if (symbol === "reset") {
            c.beginPath(); c.arc(12, 12, 8, Math.PI, Math.PI * 2.65); c.stroke()
            line([4, 5, 4, 12, 10, 12])
        } else {
            line([4, 8, 20, 8]); line([4, 16, 20, 16])
            c.fillRect(8, 5, 3, 6); c.fillRect(15, 13, 3, 6)
        }
    }
}
