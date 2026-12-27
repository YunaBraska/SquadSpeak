import QtQuick

// The live board, the flipbook and the final relay strip use one stroke format.
SceneCanvas {
    required property var points
    // A held pointer belongs to the old sheet. Finish that stroke once and
    // wait for a fresh press before interpreting coordinates on the new one.
    component Pen: MouseArea {
        id: pen
        anchors.fill: parent
        property bool lifted: false
        property bool label: false
        property ArcadeViewport viewport
        signal labelAt(real px, real py)
        signal endStroke(bool cancel)
        // The cursor uses paper coordinates. Only actual ink reaches the network.
        ArcadeBoard.DirectionSurface {
            id: tip
            objectName: "paperCursor"
            property int column: 20
            property int row: 13
            property bool down: false
            readonly property real px: column*pen.width/40
            readonly property real py: row*pen.height/26
            width: 20; height: width
            x: px-width/2; y: py-height/2
            enabled: pen.enabled
            activeFocusOnTab: enabled
            Accessible.ignored: !enabled
            Accessible.role: Accessible.Button
            Accessible.name: qsTranslate("Studio","Pen")+" "+column+", "+row
            Accessible.checkable: !pen.label
            Accessible.checked: down
            Accessible.onPressAction: toggle()
            function stop(cancel) {
                if(!down)return
                down=false
                pen.endStroke(cancel)
            }
            function toggle() {
                if(!visible || !enabled || pen.pressed)return
                forceActiveFocus(Qt.TabFocusReason)
                pen.viewport?.revealControl(tip)
                if(pen.label)pen.labelAt(px,py)
                else if(down)stop(false)
                else { down=true; pen.sample(px,py,true) }
            }
            onActiveFocusChanged: if(activeFocus)pen.viewport?.revealControl(tip);else stop(true)
            onStep: (dx,dy)=>{
                if(!visible || !enabled || pen.pressed)return
                forceActiveFocus(Qt.TabFocusReason)
                const u=Math.max(0,Math.min(40,column+dx)), v=Math.max(0,Math.min(26,row+dy))
                if(u===column && v===row)return
                column=u; row=v
                pen.viewport?.revealControl(tip)
                if(down)pen.sample(px,py,false)
            }
            Keys.onPressed: event=>{
                if(event.key===Qt.Key_Escape && down)stop(true)
                else if([Qt.Key_Space,Qt.Key_Return,Qt.Key_Enter].includes(event.key)) {
                    if(!event.isAutoRepeat)toggle()
                } else if(!arrow(event.key))return
                event.accepted=true
            }
            Rectangle {
                anchors.fill: parent
                visible: tip.activeFocus
                radius: width/2
                color: tip.down ? "#c04048" : "#254e88"
                border.width: 2; border.color: "white"
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width*(tip.down ? .42 : .22); height: width
                    radius: tip.down ? 1 : width/2; color: "white"
                }
            }
        }
        signal sample(real px, real py, bool start)
        onWidthChanged: if(pressed)lifted=true
        onHeightChanged: if(pressed)lifted=true
        onPressed: mouse=>{
            tip.stop(false)
            if(tip.activeFocus)tip.focus=false
            lifted=false
            sample(mouse.x,mouse.y,true)
        }
        onClicked: mouse=>{if(!lifted && label)labelAt(mouse.x,mouse.y)}
        onPositionChanged: mouse=>{if(pressed && !lifted)sample(mouse.x,mouse.y,false)}
    }
    property int penStride: 0
    readonly property var pens: ["#243658","#245bc6","#bd2a32","#007554","#7840b0","#995200"]
    // A negative sample starts a disconnected stroke, independent of screen size.
    function samplePoint(x,y,previous) {
        const px=Math.round(400*Math.max(0,Math.min(1,x/width)))
        const py=Math.round(260*Math.max(0,Math.min(1,y/height)))
        const value=1+px+500*py, last=Math.abs(previous||0)%(penStride||Infinity)-1
        if(last<0)return -value
        return Math.hypot(last%500-px,Math.floor(last/500)-py)>4 ? value : 0
    }
    // Both the room and the game send snapshots. An acknowledgement or a
    // clock tick can replace the array without changing any visible ink.
    property var requestedInk: []
    onPointsChanged: {
        const previous=requestedInk
        if(previous.length===points.length && !previous.some((value,i)=>value!==points[i]))return
        requestedInk=points
        requestPaint()
    }
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const c=getContext("2d"); c.reset(); c.scale(width/400,height/260)
        c.fillStyle="#fff7e2"; c.fillRect(0,0,400,260)
        c.fillStyle="#dbcdb4"
        for(let x=10;x<400;x+=16) for(let y=10;y<260;y+=16) c.fillRect(x,y,1.3,1.3)
        let pen=0
        c.strokeStyle=pens[0];c.lineWidth=4;c.lineCap="round";c.lineJoin="round";c.beginPath()
        for(let i=0;i<points.length;++i) {
            const v=points[i]
            let code=Math.abs(v)
            if(v<0 && penStride) {
                const next=Math.floor(code/penStride)
                if(next!==pen) {
                    c.stroke(); c.beginPath(); pen=next; c.strokeStyle=pens[pen]
                }
                code%=penStride
            }
            const n=code-1, x=n%500,y=Math.floor(n/500)
            if(v<0 && penStride && typeof points[i+2]==="string") {
                const right=(points[i+1]-1)%500, label=points[i+2]
                c.stroke(); c.beginPath(); c.save()
                c.fillStyle=pens[pen]; c.font="bold 15px sans-serif"; c.textBaseline="middle"
                c.translate(x+2,y+10)
                c.scale(Math.min(1,(right-x-4)/Math.max(1,c.measureText(label).width)),1)
                c.fillText(label,0,0)
                c.restore()
                i+=2
            } else if(v<0) {
                c.moveTo(x,y)
                // A move alone paints nothing. Give single taps round caps,
                // including a whiteboard stroke whose two endpoints coincide.
                if(i+1===points.length || points[i+1]<0 || points[i+1]===code)c.lineTo(x+.1,y)
            } else c.lineTo(x,y)
        }
        c.stroke()
    }
}
