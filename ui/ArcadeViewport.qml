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
                if (!event.angleDelta.y || event.pixelDelta.y) {event.accepted=false; return}
                view.zoomAt(Math.pow(1.2,event.angleDelta.y/120),event.x,event.y)
                event.accepted=true
            }
        }
    }
    ScrollIndicator.horizontal: ScrollIndicator {}
    ScrollIndicator.vertical: ScrollIndicator {}
}
