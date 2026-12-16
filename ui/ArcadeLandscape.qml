pragma ComponentBehavior: Bound
import QtQuick
import "ArcadeScenery.js" as Scenery

Item {
    id: root
    objectName: "arcadeLandscape"
    required property string match
    required property string scene
    anchors.fill: parent
    clip: true
    readonly property int seed: Scenery.seedFor(match,scene)
    property int season: seed%4
    readonly property bool indoors: scene==="bunker" || scene==="loot" || scene==="word" || scene==="draw"
    readonly property bool activeScene: visible && width>0 && height>0 && !Theme.reducedMotion
        && Window.visibility!==Window.Hidden && Window.visibility!==Window.Minimized
        && (Qt.platform.os!=="android" && Qt.platform.os!=="ios" || Application.state===Qt.ApplicationActive)
    readonly property bool rain: !indoors && season===2
    readonly property bool snow: !indoors && season===3 && scene!=="islands"
    readonly property real unit: Math.min(width,height)
    readonly property real shift: Math.min(14,unit*.029)
    HoverHandler {
        id: pointer
        parent: root.parent
        enabled: root.activeScene
        blocking: false
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
    }
    PointHandler {
        id: touch
        parent: root.parent
        target: null
        enabled: root.activeScene
        acceptedDevices: PointerDevice.TouchScreen
    }
    readonly property var tilt: Theme.arcadeTilt
    // Loader can destroy a board directly, without first hiding the scene.
    Component.onDestruction: motionBinding.when=false
    Binding {
        id: motionBinding
        target: root.tilt
        property: "active"
        when: !!root.tilt && root.activeScene
        value: true
    }
    readonly property point drift: {
        if(!activeScene) return Qt.point(0,0)
        if(!touch.active && !pointer.hovered) return tilt ? tilt.offset : Qt.point(0,0)
        // Flickable delivers content coordinates to handlers on its viewport.
        // Anchor the light to the visible scene even when a large board is panned.
        const scenePoint=touch.active ? touch.point.scenePosition : pointer.point.scenePosition
        const p=root.mapFromItem(null,scenePoint.x,scenePoint.y)
        return Qt.point(Math.max(-1,Math.min(1,p.x*2/width-1)),Math.max(-1,Math.min(1,p.y*2/height-1)))
    }

    // Bound raster cost independently of pinch zoom. Panning and light use scene graph transforms.
    Canvas {
        id: ground
        visible: root.scene!=="echo" && root.scene!=="bunker" && root.scene!=="storm"
        readonly property real resolution: Math.min(1,1400/Math.max(1,root.width,root.height))
        width: Math.ceil(root.width*resolution); height: Math.ceil(root.height*resolution)
        // Keep a small bleed around the moving background. Roads and input stay fixed.
        readonly property real bleed: root.scene==="cloud" ? 0 : Math.ceil(root.shift*.5)
        scale: (1+2*bleed/Math.max(1,root.unit))/resolution
        transformOrigin: Item.TopLeft
        x: bleed ? (root.width-width*scale)/2-light.x*.48 : 0
        y: bleed ? (root.height-height*scale)/2-light.y*.48 : 0
        readonly property int key: root.seed
        onKeyChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if(visible) requestPaint()
        onPaint: {
            if (!visible || width<2 || height<2) return
            Scenery.paint(getContext("2d"),width,height,root.scene,key)
        }
    }
    // Only decorative layers drift. The paths, board and hit targets stay registered.
    Item {
        id: light
        objectName: "sceneLight"
        x: root.drift.x*root.shift
        y: root.drift.y*root.shift
        width: root.width; height: root.height
        Behavior on x { enabled: root.activeScene; SmoothedAnimation { duration: 180; velocity: -1 } }
        Behavior on y { enabled: root.activeScene; SmoothedAnimation { duration: 180; velocity: -1 } }
        Canvas {
            width: 384; height: width
            readonly property int key: root.seed
            scale: Math.max(root.width,root.height)*1.5/width
            x: root.width*((key & 16) ? .26 : .74)-width/2
            y: root.height*(root.indoors ? .5 : .16)-height/2
            onKeyChanged: requestPaint()
            onPaint: {
                const c=getContext("2d"); c.reset()
                const glow=c.createRadialGradient(192,192,0,192,192,192)
                glow.addColorStop(0,root.indoors ? "#ffb145" : ["#ffef9a","#ffbd8b","#99d3ff","#d5faff"][key%4])
                glow.addColorStop(1,"transparent")
                c.fillStyle=glow; c.globalAlpha=.22; c.fillRect(0,0,384,384)
                if(root.indoors || root.rain) return
                c.globalAlpha=.15
                for(let i=0;i<5;++i){
                    const d=(i-2)*37
                    c.beginPath();c.moveTo(184+d,60);c.lineTo(193+d,60)
                    c.lineTo(170+d,384);c.lineTo(137+d,384);c.fill()
                }
            }
        }
        Repeater {
            model: root.activeScene ? (root.rain ? 46 : 26) : 0
            Rectangle {
                id: mote
                required property int index
                readonly property real offset: ((root.seed%1009+index*337+index*index*53)%1009)/1009
                readonly property int period: (root.rain ? 780 : root.snow ? 6400 : 5100)+(index*137)%(root.rain ? 410 : 2900)
                property real phase
                readonly property real t: (phase+offset)%1
                width: root.rain ? 1 : 2+index%3
                height: root.rain ? 11 : width
                radius: width/2
                x: ((root.seed%541+index*151)%541)/541*root.width
                    +light.x*(index%3)*.65+(root.rain ? (1-t)*42 : Math.sin(t*6.28)*9)
                y: (root.snow || root.rain ? t : 1-t)*root.height
                rotation: root.rain ? 11 : 0
                color: root.rain || root.snow ? "#dff9ff" : root.scene==="islands" ? "#b9ffff" : "#ffec91"
                opacity: (root.rain ? .42 : .82)*Math.sin(t*Math.PI)
                NumberAnimation on phase { from: 0; to: 1; duration: mote.period; loops: Animation.Infinite }
            }
        }
    }
    Repeater {
        model: root.visible && (root.scene==="forest" || root.scene==="islands") ? 4 : 0
        Canvas {
            id: foliage
            required property int index
            readonly property int key: root.seed
            readonly property real extent: Math.min(120,root.unit*.23)
            width: 156; height: width
            x: (index%2 ? root.width : 0)-light.x*1.35
            y: (index>1 ? root.height : 0)-light.y*1.35
            transform: Scale {
                xScale: (foliage.index%2 ? -1 : 1)*foliage.extent/foliage.width
                yScale: (foliage.index>1 ? -1 : 1)*foliage.extent/foliage.height
            }
            onKeyChanged: requestPaint()
            onPaint: Scenery.branch(getContext("2d"),key+index*124)
        }
    }
}
