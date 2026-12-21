import QtQuick
import QtTest
import "../ui"
import "../ui/ArcadeScenery.js" as Scenery
import "../ui/StudioArt.js" as StudioArt

TestCase {
    id: testCase
    name: "Environment"
    when: windowShown
    width:300; height:90
    visible:true
    Component {
        id: sample
        SceneCanvas {
            width:300; height:90
            property bool painted:false
            onPaint:{
                const c=getContext("2d");c.reset()
                c.save();c.translate(38,76);StudioArt.item(c,20,3,0,.8,720);c.restore()
                c.save();c.translate(102,76);StudioArt.item(c,56,3,0,.8,720);c.restore()
                c.save();c.translate(145,76);StudioArt.item(c,103,3,0,.8,720);c.restore()
                c.save();c.translate(207,76);StudioArt.item(c,22,3,0,.8,720);c.restore()
                c.save();c.translate(264,76);StudioArt.item(c,44,3,0,.8,720);c.restore()
                Scenery.festivalTrim(c,width,26,"halloween",42)
                painted=true
            }
        }
    }
    function test_sharedObjectsRender() {
        const canvas=createTemporaryObject(sample,testCase)
        verify(!!canvas)
        tryCompare(canvas,"painted",true)
        canvas.Window.window.update()
        verify(waitForRendering(canvas))
        const image=grabImage(canvas)
        const scale=image.width/canvas.width
        for (const center of [38,102,145,207,264]) {
            let painted=0
            for (let x=center-12;x<=center+12;x+=2)
                for (let y=35;y<79;y+=2)
                    if (image.alpha(Math.round(x*scale),Math.round(y*scale))>0) ++painted
            verify(painted>4,"Shared scenery missing at x="+center)
        }
    }
    function test_calendarAndSolarPosition() {
        const halloween=Scenery.calendar(Date.UTC(2026,9,31,12),false)
        compare(halloween.season,2)
        compare(halloween.festival,"halloween")
        compare(Scenery.calendar(Date.UTC(2026,9,31,12),true).season,0)
        compare(Scenery.calendar(Date.UTC(2026,11,25,12),false).festival,"lights")
        compare(Scenery.calendar(Date.UTC(2026,3,15,12),false).festival,"bloom")
        compare(Scenery.calendar(Date.UTC(2026,7,10,12),false).festival,"")
        const morning=Scenery.solar(360,360,1080)
        const noon=Scenery.solar(720,360,1080)
        const evening=Scenery.solar(1080,360,1080)
        compare(morning.x,-1)
        compare(noon.x,0)
        compare(evening.x,1)
        fuzzyCompare(noon.height,1,0.001)
        const midnight=Scenery.solar(0,360,1080)
        compare(midnight.height,0)
        fuzzyCompare(midnight.moonHeight,1,0.001)
        verify(Scenery.solar(1439,360,1080).moonX < midnight.moonX)
        verify(Scenery.solar(1,360,1080).moonX > midnight.moonX)
    }
    function test_localWeatherIsSharedWithinAThreeHourPeriod() {
        const first=Date.UTC(2026,1,4,3,7), last=Date.UTC(2026,1,4,5,59)
        const sky=Scenery.climate(Scenery.seedFor("home","sky"),first,true)
        compare(StudioArt.localSky(first,"home",true),[sky.rise,sky.set,sky.weather,1])
        compare(StudioArt.localSky(last,"home",true),[sky.rise,sky.set,sky.weather,1])
    }
}
