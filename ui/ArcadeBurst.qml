pragma ComponentBehavior: Bound
import QtQuick

// A local impact. Use progress for a synchronised impact or call restart() for a standalone burst.
Item {
    id: burst
    property bool stationary:false
    property color ink: "#ffde7d"
    property real progress: clock.value
    readonly property bool running: clock.running || still.running
    function restart() {
        if (!visible) return
        if (burst.stationary) { clock.stop(); still.restart() }
        else { still.stop(); clock.restart() }
    }
    onVisibleChanged: if (!visible) { if (clock.running) clock.complete(); still.stop() }
    // A stationary contact mark also covers the externally timed effects.
    Timer { id: still; interval:420 }
    Loader {
        anchors.centerIn:parent
        active:burst.visible && burst.stationary && (burst.running || (burst.progress>0 && burst.progress<.72))
        width:Math.max(14,Math.min(70,burst.width*.52));height:width
        sourceComponent:Rectangle {
            radius:width/2;color:"transparent";border.width:2;border.color:burst.ink
            Rectangle {
                anchors.fill:parent;anchors.margins:-1
                radius:width/2;color:"transparent";border.width:1;border.color:"#a2201831"
            }
        }
    }
    NumberAnimation {
        id: clock
        property real value: 1
        target: clock; property: "value"; from: 0; to: 1; duration: 680
        easing.type: Easing.Linear
    }
    Loader {
        anchors.fill: parent
        active: burst.visible && !burst.stationary && burst.progress>0 && burst.progress<1
        sourceComponent: Item {
            // A short white contact, a split coloured flare, then ballistic sparks.
            Item {
                anchors.centerIn:parent
                width:parent.width*.77;height:width
                rotation:-24+12*burst.progress
                opacity:Math.max(0,1-burst.progress*2.7)
                scale:.48+burst.progress*1.65
                Rectangle {
                    anchors.centerIn:parent
                    width:parent.width;height:Math.max(2,width*.08);radius:height/2;color:burst.ink
                }
                Rectangle {
                    anchors.centerIn:parent
                    width:parent.width*.55;height:Math.max(2,width*.11);radius:height/2;color:"white";rotation:90
                }
                Rectangle {
                    anchors.centerIn:parent
                    width:parent.width*.22;height:width;rotation:45;color:"#fffff5"
                }
            }
            // Light falls onto the ground first. The ring and debris outlast it.
            Rectangle {
                anchors.centerIn:parent; anchors.verticalCenterOffset:parent.height*.08
                width:parent.width*(.65+.35*burst.progress);height:width*.31;radius:height/2
                color:burst.ink;opacity:.45*Math.pow(1-burst.progress,3)
            }
            Rectangle {
                anchors.centerIn: parent; width:parent.width*burst.progress*(2-burst.progress)*.93; height:width*.62; radius:height/2
                color:Qt.alpha(burst.ink,.17); border.color:burst.ink; border.width:2
                opacity:1-burst.progress
            }
            Repeater {
                // At unit scale twelve overlapping flecks turn the strike into a white disc.
                model: burst.width<60 ? 4 : burst.width<100 ? 7 : 12
                Rectangle {
                    required property int index
                    // Cast fragments onto an ellipse in ground space. Let the heavy
                    // ones bounce once, with a shorter arc and less forward travel.
                    readonly property real age: Math.max(0,(burst.progress-.029*(index%4))*1.16)
                    readonly property real landing:.66+.07*(index%4)
                    readonly property real arc: age<=landing ? age/landing : (age-landing)/(1-landing)
                    readonly property real lift: Math.max(0,arc*(1-arc))*(age<=landing?1:.14)
                    readonly property real distance: burst.width*age*(2-age)*(.31+(index%3)*.095)
                    readonly property real heading:index*2.4
                    x:(parent.width-width)/2+Math.cos(heading)*distance
                    y:(parent.height-height)/2+Math.sin(heading)*distance*.57-burst.width*lift*(.54+(index%4)*.26)
                    width:Math.max(2.4,burst.width*.039);height:width*(index%2?1:2.6)
                    radius:width*.2;rotation:index*137+Math.min(age,landing)*178
                    opacity:Math.max(0,Math.min(1,age*18,3*(1-age)))
                    color: index%3 ? burst.ink : "white"
                }
            }
        }
    }
}
