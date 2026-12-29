pragma ComponentBehavior: Bound
import QtQuick
import Squad.Scene 1.0
import "ArcadeScenery.js" as Scenery

SceneMotion {
    id: root
    ambience: true
    objectName: "arcadeLandscape"
    required property string match
    required property double created
    required property string scene
    clip: true
    readonly property int seed: Scenery.seedFor(match,scene==="bunker"?"echo":scene)
    // Rejoining clients have the same match timestamp. Only the sun follows the clock.
    readonly property int minute: Math.floor((ambientTime || Date.now())/60000)%1440
    readonly property var climate: Scenery.climate(seed,created)
    readonly property var sunlight: Scenery.solar((minute+(seed%24)*60)%1440,climate.rise,climate.set)
    figureLight: {
        if (indoors) return 0
        if (rain || snow) return 4
        if (sunlight.light < .2) return sunlight.moonX < 0 ? -3 : 3
        return (sunlight.x < 0 ? -1 : 1) * (sunlight.height < .48 ? 2 : 1)
    }
    readonly property int season: climate.season
    readonly property string festival: climate.festival
    readonly property bool indoors: scene==="bunker" || scene==="loot" || scene==="word" || scene==="draw"
    readonly property int weather: climate.weather
    readonly property bool rain: !indoors && (weather===2 || weather===4 || (weather===3 && season!==3))
    readonly property bool snow: !indoors && weather===3 && season===3 && scene!=="islands"
    // In scene coordinates, inset enough to leave the full particle at edges.
    property rect solidArea: Qt.rect(0,0,0,0)
    readonly property real unit: Math.min(width,height)
    readonly property real shift: Math.min(14,unit*.029)
    // Bound raster cost independently of pinch zoom. Panning and light use scene graph transforms.
    SceneCanvas {
        id: ground
        visible: root.scene!=="trail" && root.scene!=="echo" && root.scene!=="bunker" && root.scene!=="storm" && root.scene!=="frontier" && root.scene!=="funken" && root.scene!=="convoy"
        readonly property real resolution: Math.min(1,1400/Math.max(1,root.width,root.height))
        width: Math.ceil(root.width*resolution); height: Math.ceil(root.height*resolution)
        // Keep a small bleed around the moving background. Roads and input stay fixed.
        readonly property real bleed: root.scene==="cloud" ? 0 : Math.ceil(root.shift*.5)
        scale: (1+2*bleed/Math.max(1,root.unit))/resolution
        transformOrigin: Item.TopLeft
        x: bleed ? (root.width-width*scale)/2-light.x*.48 : 0
        y: bleed ? (root.height-height*scale)/2-light.y*.48 : 0
        readonly property string key: root.seed+"/"+root.season
        onKeyChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if(visible) requestPaint()
        onPaint: {
            if (!visible || width<2 || height<2) return
            Scenery.paint(getContext("2d"),width,height,root.scene,root.seed,root.season)
        }
    }
    // A soft foreground shadow moves against the light. The terrain and hit targets stay aligned.
    Loader {
        active:root.scene==="frontier" && root.visible
        sourceComponent: SceneCanvas {
            width:256;height:256
            // Only soft gradients here. Keep filtered sampling on the GPU.
            smooth: GraphicsInfo.api!==GraphicsInfo.Software
            transform: Scale { xScale:root.width*1.45/256; yScale:root.height*1.45/256 }
            x:-root.width*(.22+root.sunlight.direction*.07)-light.x*1.6
            y:-root.height*.22-light.y*1.6
            readonly property int key:root.seed
            readonly property bool wet: root.rain
            onWetChanged:requestPaint()
            onKeyChanged:requestPaint()
            onPaint:{
                const c=getContext("2d"); c.reset()
                const r=Scenery.randomFor(key)
                for(let i=0;i<6;i++) {
                    const x=r()*256,y=r()*256,radius=32+r()*58
                    const cloud=c.createRadialGradient(x,y,0,x,y,radius)
                    cloud.addColorStop(0,root.rain?"#4a0b2947":"#270f3430")
                    cloud.addColorStop(1,"#000f3430")
                    c.fillStyle=cloud;c.fillRect(x-radius,y-radius,radius*2,radius*2)
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "#122445"
        visible: !root.indoors && opacity>0
        opacity: .16*(1-root.sunlight.light)+(root.rain ? .055 : 0)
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
        SceneCanvas {
            width: 384; height: width
            readonly property bool shafts: !root.indoors && !root.rain && root.scene!=="frontier"
            readonly property string tint: root.indoors ? "#ffb145" :
                ["#ffef9a","#ffbd8b","#99d3ff","#d5faff"][root.season]
            smooth: shafts || GraphicsInfo.api!==GraphicsInfo.Software
            onShaftsChanged: requestPaint()
            onTintChanged: requestPaint()
            scale: Math.max(root.width,root.height)*1.5/width
            x: root.width*(root.indoors ? ((root.seed & 16) ? .26 : .74) : .5+root.sunlight.direction*.42)-width/2
            y: root.height*(root.indoors ? .5 : .28-root.sunlight.elevation*.19)-height/2
            opacity: root.indoors ? 1 : .24+.76*root.sunlight.light
            onPaint: {
                const c=getContext("2d"); c.reset()
                const glow=c.createRadialGradient(192,192,0,192,192,192)
                glow.addColorStop(0,tint)
                glow.addColorStop(1,"transparent")
                c.fillStyle=glow; c.globalAlpha=.22; c.fillRect(0,0,384,384)
                if(!shafts) return
                c.globalAlpha=.15
                for(let i=0;i<5;++i){
                    const d=(i-2)*37
                    c.beginPath();c.moveTo(184+d,60);c.lineTo(193+d,60)
                    c.lineTo(170+d,384);c.lineTo(137+d,384);c.fill()
                }
            }
        }
        SceneWeather {
            anchors.fill: parent
            visible: root.activeScene && root.ambience
            covered: root.solidArea.width>0 ?
                Qt.rect(root.solidArea.x-light.x,root.solidArea.y-light.y,root.solidArea.width,root.solidArea.height) :
                root.solidArea
            count: root.rain ? 46 : 26
            rain: root.rain
            snow: root.snow
            seed: root.seed
            drift: light.x
            time: visible ? root.ambientTime : 0
            tint: root.rain || root.snow ? "#dff9ff" : root.scene==="islands" ? "#b9ffff" : "#ffec91"
        }
    }
    // Cloud shadows are a cached strip. Motion follows the shared scene clock.
    SceneCanvas {
        id:clouds
        visible:!root.indoors && (root.weather===1 || root.weather===4)
        width:320;height:76
        scale:Math.max(root.width,root.unit)*1.15/width
        transformOrigin:Item.TopLeft
        x:-root.width*.08+light.x*.6;y:-root.unit*.035
        readonly property int key:root.seed
        onKeyChanged:if(visible)requestPaint()
        onVisibleChanged:if(visible)requestPaint()
        onPaint:{const c=getContext("2d");c.reset();Scenery.cloudStrip(c,width,height,key)}
    }
    Repeater {
        model: root.visible && root.scene!=="storm" && root.festival ? 2 : 0
        SceneMotion.Trim {
            id:trim
            required property int index
            seed: root.seed+index
            festival: root.festival
            width:Math.min(150,root.width*.22);height:34
            x:index?root.width-width:0;y:0
            transform:Scale { origin.x:trim.width/2; xScale:trim.index? -1 : 1 }
        }
    }
    Repeater {
        model: root.visible && (root.scene==="forest" || root.scene==="islands") ? 4 : 0
        SceneCanvas {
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
            readonly property int season: root.season
            onSeasonChanged: requestPaint()
            onPaint: Scenery.branch(getContext("2d"),key+index*124,season)
        }
    }
}
