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
    component Contact: Rectangle {
        required property int edge
        required property string label
        visible:edge>=0 && label.length>0
        width:38; height:23; radius:12; z:7
        color:"#ed391e30";border.color:"#ffb683"
        x:edge===0 ? parent.width-width-5 : edge===2 ? 5 : (parent.width-width)/2
        y:edge===1 ? parent.height-height-5 : edge===3 ? 5 : (parent.height-height)/2
        Text {
            x:4; anchors.verticalCenter:parent.verticalCenter
            rotation:parent.edge*90; text:"➤";color:"#ffb683";font.pixelSize:12
        }
        Text {
            x:17;width:18;horizontalAlignment:Text.AlignHCenter;anchors.verticalCenter:parent.verticalCenter
            text:parent.label; color:"white";font.bold:true;font.pixelSize:13
        }
    }
    // Keep the backing store bounded while zooming. Transform the whole
    // drawing, so a projectile originating outside the viewport still enters it.
    component Overlay: Canvas {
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

    function positionAt(x,y) {
        contentX=Math.max(0,Math.min(contentWidth-width,x))
        contentY=Math.max(0,Math.min(contentHeight-height,y))
    }
    function centerAt(point) {
        positionAt(insetX+point.x*mapWidth*zoom-width/2,insetY+point.y*mapHeight*zoom-height/2)
    }
    function frame(close) {
        cancelFlick()
        zoom=close ? detailZoom : 1
        centerAt(home)
    }
    // A row of choices can appear or disappear between waves. Keep a manual
    // view through height-only changes instead of jumping back to the home tile.
    property bool manualView: false
    onDraggingChanged: if (dragging) manualView=true
    function toggle() { manualView=true; frame(!enlarged) }
    Component.onCompleted: frame(startClose)
    onWidthChanged: if (width>0 && height>0) { manualView=false; frame(startClose) }
    onHeightChanged: if (!manualView && width>0 && height>0) frame(startClose)

    // Preserve the point under the fingers, including the margins of a fitted board.
    function zoomAt(factor,x,y) {
        manualView=true
        const mx=(contentX+x-insetX)/zoom, my=(contentY+y-insetY)/zoom
        cancelFlick()
        zoom=Math.max(1,Math.min(Math.max(3,detailZoom*1.35),zoom*factor))
        positionAt(insetX+mx*zoom-x,insetY+my*zoom-y)
    }
    Item {
        parent: view
        anchors.fill: parent
        PinchHandler {
            target: null
            onScaleChanged: delta=>{
                if (active) view.zoomAt(delta,centroid.position.x,centroid.position.y)
            }
        }
        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse
            onWheel: event=>{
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
