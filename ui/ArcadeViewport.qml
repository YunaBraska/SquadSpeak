import QtQuick
import QtQuick.Controls.Basic

Flickable {
    id: view
    required property string gameId
    objectName: "arcadeViewport_"+gameId
    property real mapWidth: width
    property real mapHeight: height
    property real detailZoom: 2
    property bool startClose: false
    property point home: Qt.point(.5,.5)
    property real zoom: 1
    readonly property bool enlarged: zoom>1.001
    readonly property bool pinching: pinchHandler.active
    readonly property real insetX: (contentWidth-mapWidth*zoom)/2
    readonly property real insetY: (contentHeight-mapHeight*zoom)/2
    contentWidth: Math.max(width,mapWidth*zoom)
    contentHeight: Math.max(height,mapHeight*zoom)
    boundsBehavior: Flickable.StopAtBounds
    acceptedButtons: Qt.LeftButton
    clip: true

    // Scene graph scaling keeps painted maps and their pointer targets in one coordinate system.
    component Surface: Item {
        required property ArcadeViewport camera
        parent: camera.contentItem
        width: camera.mapWidth; height: camera.mapHeight
        x: camera.insetX; y: camera.insetY
        scale: camera.zoom; transformOrigin: Item.TopLeft
    }

    // Map-space bounds shared by moving figures and paint layers.
    readonly property rect area: Qt.rect((contentX-insetX)/zoom,(contentY-insetY)/zoom,width/zoom,height/zoom)
    function inView(x,y,size=0) {
        return x+size>=area.left && y+size>=area.top && x<=area.right && y<=area.bottom
    }
    // Aggregate contacts by screen edge. Use map coordinates so panning and
    // pinching never require updating the simulation or storing camera state.
    function outsideEdge(px,py) {
        const dx=(px-area.x)/area.width-.5, dy=(py-area.y)/area.height-.5
        if(Math.max(Math.abs(dx),Math.abs(dy))<=.5)return -1
        return Math.abs(dx)>Math.abs(dy) ? (dx>0?0:2) : (dy>0?1:3)
    }
    // The marker is fixed to the viewport, never a command on the map.
    component Contact: Button {
        id: contact
        required property ArcadeViewport camera
        required property int edge
        required property point destination
        property int count: 0
        property bool urgent: false
        property point aim: destination
        readonly property real dx: aim.x-camera.area.x-camera.area.width/2
        readonly property real dy: aim.y-camera.area.y-camera.area.height/2
        readonly property color ink: urgent ? "#ffdf9a" : "#b7e9ff"
        visible: edge>=0 && (urgent || count>0)
        enabled: visible
        width: Math.max(44,caption.implicitWidth+29); height: 44; z: 7
        padding: 0; topInset: 7; bottomInset: 7
        x: edge===0 ? parent.width-width-3 : edge===2 ? 3 : (parent.width-width)/2
        y: edge===1 ? parent.height-height-2 : edge===3 ? 2 : (parent.height-height)/2
        text: (urgent ? (count>0 ? "!  " : "!") : "") + (count>0 ? count : "")
        onClicked: camera.reveal(destination)
        background: Rectangle {
            radius: height/2
            color: contact.down ? "#584973" : contact.urgent ? "#932f35" : "#ed14263b"
            border.color: contact.visualFocus ? "white" : contact.ink
            border.width: contact.visualFocus ? 3 : contact.urgent ? 2 : 1
        }
        contentItem: Row {
            layoutDirection: contact.edge===0 ? Qt.RightToLeft : Qt.LeftToRight
            leftPadding: (width-15-caption.implicitWidth-3)/2
            spacing: 3
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 15; horizontalAlignment: Text.AlignHCenter
                rotation: Math.atan2(contact.dy,contact.dx)*180/Math.PI
                text: "➤"; color: contact.ink; font.pixelSize: 15
            }
            Text {
                id: caption
                anchors.verticalCenter: parent.verticalCenter
                text: contact.text; color: "white"; font.bold: true; font.pixelSize: 14
            }
        }
    }
    // Keep the backing store bounded while zooming. Transform the whole
    // drawing, so a projectile originating outside the viewport still enters it.
    component Overlay: SceneCanvas {
        required property ArcadeViewport camera
        property bool scaledParent: true
        readonly property real factor: scaledParent ? 1 : camera.zoom
        x: Math.max(0,Math.floor(camera.area.x*factor))
        y: Math.max(0,Math.floor(camera.area.y*factor))
        width: Math.max(1,Math.min(parent.width-x,Math.ceil(camera.area.width*factor)+1))
        height: Math.max(1,Math.min(parent.height-y,Math.ceil(camera.area.height*factor)+1))
        onXChanged: if(visible)requestPaint()
        onYChanged: if(visible)requestPaint()
        onWidthChanged: if(visible)requestPaint()
        onHeightChanged: if(visible)requestPaint()
        onVisibleChanged: if(visible)requestPaint()
        function beginFrame() {
            const c=getContext("2d")
            c.reset()
            c.translate(-x,-y)
            return c
        }
    }

    function positionAt(x,y,animate=false,focus=null) {
        travel.stop()
        const left=Math.max(-leftMargin,Math.min(contentWidth-width+rightMargin,x))
        const top=Math.max(-topMargin,Math.min(contentHeight-height+bottomMargin,y))
        if (focus && manualView) manualCenter=focus
        else rememberFocus(left,top)
        if (animate) {
            across.to=left; down.to=top
            travel.start()
        } else {
            contentX=left
            contentY=top
        }
    }
    function revealControl(control) {
        if (!enlarged) return
        // Some boards scale a surface, others lay out their tiles at zoomed size.
        const box=control.mapToItem(contentItem,Qt.rect(0,0,control.width,control.height))
        reveal(Qt.point((box.x+box.width/2-insetX)/zoom,(box.y+box.height/2-insetY)/zoom),
               Math.max(box.width,box.height)/zoom)
    }
    function reveal(point, size=0) {
        // Focus needs the full control. Map markers without a size explicitly request centering.
        if (size>0 && !enlarged) return
        cancelFlick()
        if (size>0) {
            const half=size/2
            if (point.x-half>=area.left && point.x+half<=area.right &&
                point.y-half>=area.top && point.y+half<=area.bottom) {
                // A second key press can overtake a pan to the previous target.
                if (travel.running) {
                    travel.stop()
                    rememberFocus(contentX,contentY)
                }
                return
            }
        }
        manualView=true
        positionAt(insetX+point.x*zoom-width/2, insetY+point.y*zoom-height/2,true)
    }
    ParallelAnimation {
        id: travel
        NumberAnimation { id: across; target:view; property:"contentX"; duration:245; easing.type:Easing.OutCubic }
        NumberAnimation { id: down; target:view; property:"contentY"; duration:245; easing.type:Easing.OutCubic }
    }
    onVisibleChanged: if(!visible) travel.stop()
    function centerAt(point) {
        positionAt(insetX+point.x*mapWidth*zoom-width/2,insetY+point.y*mapHeight*zoom-height/2,false,point)
    }
    function frame(close) {
        cancelFlick()
        zoom=close ? detailZoom : 1
        centerAt(home)
        // The zoom button selects a framing, not a fixed map coordinate.
        // Refit on resize until a pan, pinch or targeting action sets a focus.
        manualCenter=null
    }
    property bool manualView: false
    // Record a user's target before Flickable clamps its offsets on resize.
    // Keep that target even if a wider viewport temporarily hits a map edge.
    property var manualCenter: null
    function rememberFocus(left,top) {
        if (manualView && enlarged && mapWidth>0 && mapHeight>0)
            manualCenter=Qt.point((left+width/2-insetX)/(zoom*mapWidth),
                                  (top+height/2-insetY)/(zoom*mapHeight))
    }
    function rotateFocus(counterclockwise) {
        if (!manualView || !enlarged || !manualCenter) return
        const c=manualCenter
        centerAt(counterclockwise ? Qt.point(c.y,1-c.x) : Qt.point(1-c.y,c.x))
    }
    function refit() {
        if (!visible || !Window.window || !manualView || !enlarged || width<=0 || height<=0) return
        if (manualCenter) centerAt(manualCenter)
        else frame(true)
    }
    function reframe() {
        // Restore the focus before presenting the resized frame. Delay zoom
        // changes until the bars that depend on the zoom have been laid out.
        if (manualView) {
            if (zoom>1.001 && width>0 && height>0) {
                if (manualCenter) centerAt(manualCenter)
                else {
                    centerAt(home)
                    manualCenter=null
                }
            }
            Qt.callLater(refit)
        }
        else if (width>0 && height>0) frame(startClose)
    }
    onManualViewChanged: if (manualView) rememberFocus(contentX,contentY)
    onDraggingChanged: if (dragging) { travel.stop(); manualView=true }
    onMovementEnded: rememberFocus(contentX,contentY)
    function toggle() { manualView=true; frame(!enlarged) }
    Component.onCompleted: frame(startClose)
    onWidthChanged: reframe()
    onHeightChanged: reframe()
    onMapWidthChanged: if (manualView) reframe()
    onMapHeightChanged: if (manualView) reframe()

    // Preserve the point under the fingers, including the margins of a fitted board.
    function zoomAt(factor,x,y,dx=0,dy=0) {
        manualView=true
        const mx=(contentX+x-insetX)/zoom, my=(contentY+y-insetY)/zoom
        // Some boards reserve space for fixed controls when zoom starts.
        const pivotY=view.y+y
        cancelFlick()
        zoom=Math.max(1,Math.min(Math.max(3,detailZoom*1.35),zoom*factor))
        positionAt(insetX+mx*zoom-x-dx,insetY+my*zoom-pivotY+view.y-dy)
    }
    component Pinch: PinchHandler {
        target: null
        signal transformed(real factor, real x, real y, real dx, real dy)
        property point previous
        property real previousScale: 1
        onActiveChanged: if(active) {
            previous=centroid.position
            previousScale=1
        }
        // One transform per touch frame, including translation without a scale change.
        onUpdated: if(active && activeScale>0) {
            const p=centroid.position
            const dx=p.x-previous.x,dy=p.y-previous.y
            if(dx || dy || activeScale!==previousScale)
                transformed(activeScale/previousScale,previous.x,previous.y,dx,dy)
            previous=p
            previousScale=activeScale
        }
    }
    Item {
        parent: view
        anchors.fill: parent
        Pinch {
            id: pinchHandler
            onTransformed:(factor,x,y,dx,dy)=>view.zoomAt(factor,x,y,dx,dy)
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            scrollGestureEnabled: false
            onWheel: event=>{
                // Keep a pressed order on its original cell even at clamped map edges.
                if (event.buttons & Qt.LeftButton) {event.accepted=true; return}
                // Precision wheels can report both distances. Consume exactly one.
                const delta=event.angleDelta.y || event.pixelDelta.y*3
                if (!delta) {event.accepted=false; return}
                view.zoomAt(Math.pow(1.2,Math.max(-3,Math.min(3,delta/120))),event.x,event.y)
                event.accepted=true
            }
        }
    }
    ScrollIndicator.horizontal: ScrollIndicator {}
    ScrollIndicator.vertical: ScrollIndicator {}
}
