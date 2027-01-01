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
    Component {
        id: windowView
        SceneCanvas {
            width:104;height:50
            property int minute:720
            property int drawn:-1
            onMinuteChanged:requestPaint()
            onPaint:{
                const c=getContext("2d"), sun=Scenery.solar(minute,360,1080)
                c.reset()
                StudioArt.horizon(c,sun,1,1,12)
                drawn=minute
            }
        }
    }
    function test_noSkyCutWhenTheSunCrossesTheHorizon() {
        const window=createTemporaryObject(windowView,testCase)
        function render(minute) {
            window.minute=minute
            tryCompare(window,"drawn",minute)
            window.Window.window.update()
            verify(waitForRendering(window))
            return grabImage(window)
        }
        function change(a,b) {
            let delta=0
            for(let x=0;x<a.width;x+=2)for(let y=0;y<a.height;y+=2)
                delta+=Math.abs(a.red(x,y)-b.red(x,y))+Math.abs(a.green(x,y)-b.green(x,y))
            return delta
        }
        const span=change(render(0),render(720))
        verify(span>0)
        for(const minute of [360,1080]) {
            const cut=change(render(minute-1),render(minute+1))
            verify(cut<span/6,"Two twilight minutes changed "+Math.round(cut*100/span)+"% of the day/night difference")
        }
    }
    function test_moonStaysOnItsRisingEdgeAtSunset() {
        for(const [rise,set] of [[360,1080],[280,1160],[420,1000]]) {
            const before=Scenery.solar(set-1,rise,set),after=Scenery.solar(set+1,rise,set)
            verify(Math.abs(after.moonX-before.moonX)<.01,"The moon jumped across the horizon")
        }
    }
    function test_lightDirectionIsContinuousThroughMidnightAndTwilight() {
        for(const [rise,set] of [[360,1080],[280,1160],[420,1000]]) {
            let prev=Scenery.solar(1439,rise,set)
            for(let minute=0;minute<1440;++minute) {
                const sun=Scenery.solar(minute,rise,set)
                verify(Math.abs(prev.direction-sun.direction)<.05,"Light jumped at minute "+minute)
                verify(Math.abs(prev.elevation-sun.elevation)<.01)
                prev=sun
            }
        }
    }
    function test_localWeatherIsSharedWithinAThreeHourPeriod() {
        const first=Date.UTC(2026,1,4,3,7), last=Date.UTC(2026,1,4,5,59)
        const sky=Scenery.climate(Scenery.seedFor("home","sky"),first,true)
        compare(StudioArt.localSky(first,"home",true),[sky.rise,sky.set,sky.weather,1])
        compare(StudioArt.localSky(last,"home",true),[sky.rise,sky.set,sky.weather,1])
    }
}
