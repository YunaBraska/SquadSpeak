pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property int kind
    property int owner: 0
    objectName:"strategyUnit_"+owner
    required property color ink
    readonly property bool onBridge: styleName==="storm"
    property real health: 1
    property alias course: art.course
    readonly property alias mirrored: art.mirrored
    property bool selected: false
    property bool showMarker: selected
    property bool shield: false
    property bool moving: false
    property alias clock: art.clock
    property alias actorId: art.actorId
    property alias zoom: art.zoom
    property alias strideFrame: art.strideFrame
    property alias preparation: art.preparation
    signal damaged()
    function strike(direction=Qt.point(0,0)) { art.strike(true,direction) }
    property string styleName: "cloud"
    readonly property bool effectRunning: art.effectRunning
    Rectangle {
        width: parent.width*(root.onBridge?.68:.73); height: parent.height*.20; radius: height/2
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height*(root.onBridge?.76:.72)
        color: root.onBridge ? "#99121c32" : Qt.alpha(root.ink,.52)
        border.color: root.selected ? "#fff6bf" : root.onBridge ? root.ink : "#73223041"
        border.width: (root.selected || root.onBridge ? 1.5 : 1)/root.zoom
    }
    ArcadeFigure {
        id: art
        anchors.fill: parent
        kind: root.kind; ink: root.ink
        styleName: root.styleName; moving: root.moving
    }
    Text {
        visible: root.shield; text: "⬡"; color: "#a4f5ff"; style: Text.Outline; styleColor: "#23566b"
        font.bold: true; font.pixelSize: root.width*.37; anchors.right: parent.right; anchors.top: parent.top
    }
    UnitHealth {
        width: parent.width*(root.onBridge?.64:.83); height: Math.max(4,parent.height*(root.onBridge?.075:.09))
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height*.94
        fraction: root.health; tint: root.ink
        clock:root.clock; markLocal:false
        player:root.owner; local:root.selected; zoom:root.zoom
        onHit: {art.hit();root.damaged()}
    }
    Text {
        objectName:"localMarker"
        visible:root.showMarker
        text:"▼"; color:"white"; style:Text.Outline; styleColor:"#142238"
        anchors.horizontalCenter:parent.horizontalCenter; anchors.bottom:parent.top
        anchors.bottomMargin:-height*.25
        font.bold:true; font.pixelSize:Math.max(12/root.zoom,Math.min(15/root.zoom,root.width*.27))
    }
}
