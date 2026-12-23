import QtQuick
import QtTest
import "../ui"

TestCase {
    name: "ScreenRendering"
    when: windowShown
    readonly property var view: scene.item
    Loader { id: scene; sourceComponent: Channels { visible: true } }
    QtObject {
        id: screenStatus
        property var screenView: ({available: true, watching: false, status: "busy", tier: -1})
        function screenInfo(id) { return screenView }
    }
    Component { id: statusPreview; ScreenPanel { width: 180; share: null; network: screenStatus } }
    function test_busyScreenExplainsTemporaryOverload() {
        const preview = createTemporaryObject(statusPreview, view.contentItem)
        verify(preview)
        const label = findChild(preview, "screenStatus")
        compare(label.text, qsTranslate("LocalChannel", "The host is busy. Try again shortly."))
        verify(label.width <= preview.width - 12)
        verify(label.implicitHeight > label.font.pixelSize * 2)
    }
    SignalSpy { id: screenChanges; target: channel; signalName: "screenChanged" }
    function initTestCase() {
        session.setMuted(true)
        session.setAvatarAnimation("off")
    }
    function cleanupTestCase() {
        view.close()
        scene.active = false
        wait(0)
    }

    function screenImageVisible(output) {
        const area = output.contentRect
        if (area.width <= 0 || area.height <= 0) return false
        for (const sample of [[0.25, 0.4, 82, 157, 147], [0.68, 0.6, 212, 164, 90]]) {
            const color = fixtures.renderedColor(output, area.x + area.width * sample[0], area.y + area.height * sample[1])
            if (Math.abs(color.r * 255 - sample[2]) > 25 || Math.abs(color.g * 255 - sample[3]) > 25
                || Math.abs(color.b * 255 - sample[4]) > 25) return false
        }
        return true
    }
    function cleanup() {
        const viewer = findChild(view, "screenViewer")
        if (viewer) viewer.close()
        channel.leave()
        remoteChannel.leave()
        channel.stopHost()
        remoteChannel.stopHost()
    }
    function test_screenPreviewAndSeparateResizableViewer() {
        verify(fixtures.startHost())
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(view.openHostChat(remoteChannel.ownId))
        verify(fixtures.shareTestImage())
        tryVerify(function() { return findChild(view, "screenPreview") !== null })
        const preview = findChild(view, "screenPreview")
        tryCompare(preview, "visible", true)
        tryVerify(function() { return channel.screenView.tier === 3 })
        tryVerify(function() { verify(fixtures.shareTestImage()); return channel.screenView.width > 0 }, 5000)
        compare(channel.screenView.width, 640)
        tryVerify(function() { return screenImageVisible(findChild(preview, "screenThumbnail")) }, 5000,
            "Decoded video pixels are visible in the thumbnail")
        mouseClick(preview)
        const viewer = findChild(preview, "screenViewer")
        tryCompare(viewer, "visible", true)
        viewer.width = 730; viewer.height = 420
        waitForRendering(viewer.contentItem)
        compare(viewer.width, 730)
        tryVerify(function() { return screenImageVisible(findChild(viewer, "screenFullSize")) }, 5000,
            "Decoded video pixels are visible in the resized viewer")
        if (imageDirectory.length > 0) {
            verify(fixtures.saveWindow(view, imageDirectory + "/screen-thumbnail.png"))
            verify(fixtures.saveWindow(viewer, imageDirectory + "/screen-viewer.png"))
        }
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        tryCompare(preview, "visible", false)
        verify(viewer.visible)
        compare(viewer.hostId, remoteChannel.ownId)
        screenChanges.clear()
        verify(view.openHostChat(remoteChannel.ownId))
        verify(screenChanges.count > 0, "Changing chat notifies the preview before another video frame arrives")
        tryCompare(preview, "visible", true)
        compare(channel.joinedHostId, channel.ownId)
        viewer.close()
        tryCompare(channel.screenView, "tier", 3)
        verify(fixtures.pressAccessible(preview))
        tryCompare(viewer, "visible", true)
        viewer.close()
        tryCompare(channel.screenView, "tier", 3)
        verify(channel.chatReady)
        verify(fixtures.shareTestImage(false))
        tryCompare(preview, "visible", false)
        verify(channel.chatReady)
    }

    function test_studioTelevisionShowsDecodedVideoUntilSharingStops() {
        view.width=1180; view.height=820
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId,true))
        verify(channel.join(remoteChannel.ownId,"127.0.0.1",remoteChannel.servicePort))
        tryVerify(()=>channel.chatReady && channel.joined)
        view.chatExpanded=true
        tryVerify(()=>view.studioSelected && !!findChild(view,"studio"))
        const office=findChild(view,"studio")
        verify(waitForPolish(view))
        view.update()
        verify(waitForRendering(office))
        tryVerify(()=>office.entered && office.visible && office.fit > 0)
        mouseWheel(office,office.width/2,office.height/2,0,-2400)
        tryVerify(()=>office.overview && Math.abs(findChild(office,"studioScene").scale-office.zoom)<.01)
        // Resize the existing garden TV with a single subscriber.
        verify(remoteChannel.joinSaved(remoteChannel.ownId))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined && remoteChannel.office.rooms?.length>0)
        const tv=office.room.items.find(it=>it[2]===7)
        verify(!!tv)
        const rescale=size=>remoteChannel.officeAction(remoteChannel.ownId,{op:"place",room:0,item:[tv[0],tv[1],size,tv[3],tv[4]]})
        verify(rescale(7))
        tryVerify(()=>office.room.items.some(it=>it[2]===7))
        verify(rescale(77))
        tryVerify(()=>office.room.items.some(it=>it[2]===77))
        verify(fixtures.shareTestImage())
        tryVerify(()=>!!findChild(office,"screenThumbnail"))
        tryVerify(()=>channel.screenView.tier===3)
        tryVerify(()=>{verify(fixtures.shareTestImage());return channel.screenView.width>0})
        tryVerify(()=>screenImageVisible(findChild(office,"screenThumbnail")),5000,"Office TV shows decoded preview pixels")
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-tv.png"))
        const display=findChild(office,"studioUse_"+office.room.items.findIndex(it=>it[2]===77))
        verify(display.enabled)
        mouseClick(display)
        const viewer=findChild(findChild(view,"channelScreen"),"screenViewer")
        tryCompare(viewer,"visible",true)
        viewer.width=648;viewer.height=400
        waitForRendering(viewer.contentItem)
        compare(viewer.width,648)
        tryVerify(()=>screenImageVisible(findChild(viewer,"screenFullSize")))
        if(imageDirectory.length)verify(fixtures.saveWindow(viewer,imageDirectory+"/studio-viewer.png"))
        viewer.close()
        tryCompare(viewer,"visible",false)
        for(const size of [76,7]) {
            verify(rescale(size))
            tryVerify(()=>office.room.items.some(it=>it[2]===size))
            tryVerify(()=>!!findChild(office,"screenThumbnail") && screenImageVisible(findChild(office,"screenThumbnail")))
        }
        verify(rescale(65))
        tryVerify(()=>office.room.items.some(it=>it[2]===65))
        tryVerify(()=>!findChild(office,"screenThumbnail"))
        const monitor=findChild(office,"studioUse_"+office.room.items.findIndex(it=>it[2]===65))
        verify(monitor.enabled)
        mouseClick(monitor)
        tryCompare(viewer,"visible",true)
        compare(viewer.width,648)
        viewer.close()
        verify(rescale(7))
        tryVerify(()=>!!findChild(office,"screenThumbnail"))
        remoteChannel.leave()
        verify(fixtures.shareTestImage(false))
        tryVerify(()=>!findChild(office,"screenThumbnail"))
    }
}
