import QtQuick
import QtQuick.Controls
import QtTest
import Squad.Scene 1.0
import "../ui"
import "../ui/AvatarAtlas.js" as Atlas
import "../ui/ArcadeInfo.js" as Info
import "../ui/StudioArt.js" as StudioArt

TestCase {
    id: test
    name: "DirectChannelControls"
    when: windowShown
    function waitForFrame(item) {
        item.Window.window.update()
        return waitForRendering(item)
    }
    function verifyLayout(target) {
        // Cocoa may withhold display updates on hosted runners. A software grab
        // renders the pending layout synchronously without waiting for a refresh.
        if (Qt.platform.pluginName === "cocoa" && isPolishScheduled(target))
            verify(grabImage(target.contentItem).width > 0)
        verify(waitForPolish(target))
    }
    width: 560
    height: 760
    readonly property var view: scene.item ? scene.item.view : null
    readonly property var controllerView: scene.item ? scene.item.controllerView : null
    readonly property var portrait: scene.item ? scene.item.portrait : null
    readonly property var portraitGallery: scene.item ? scene.item.portraitGallery : null
    readonly property var galleryPortraits: scene.item ? scene.item.galleryPortraits : null
    SignalSpy { id: callTransitions; target: view; signalName: "inPhoneChanged" }
    SignalSpy { id: previewRequests; target: view; signalName: "previewRequested" }
    SignalSpy { id: openedLinks; target: fixtures; signalName: "externalUrlOpened" }
    SignalSpy { id: dialogRejections; signalName: "rejected" }
    SignalSpy { id: stationSaves; target: radio; signalName: "stationSaved" }
    SignalSpy { id: membershipEvents; target: channel; signalName: "channelEvent" }
    SignalSpy { id: controllerQuitRequests; target: controllerView; signalName: "quitConfirmed" }
    SignalSpy { id: gameFeedback; signalName: "feedbackRequested" }
    SignalSpy { id: guestFeedback; signalName: "feedbackRequested" }
    Component { id: variablePortrait; VoiceAvatar { width: 96; height: 112 } }
    Component { id: portraitBackdrop; Rectangle { color: Theme.surface } }
    Component { id: atlasImage; Image { visible: false } }
    Component { id: literalName; Text { textFormat: Text.PlainText } }
    QtObject {
        id: deviceTilt
        property bool active: false
        property point offset: Qt.point(0,0)
    }
    QtObject {
        id: languageDisplay
        property var preparation: ({})
        property int downloads: 0
        readonly property bool supported: true
        readonly property bool available: true
        readonly property bool speechAvailable: true
        readonly property var languages: []
        readonly property int revision: 0
        signal changed()
        onPreparationChanged: changed()
        function channelPreferences(id) { return {} }
        function member(id) { return {} }
        function cancelPreparation() { preparation = ({}) }
        function acceptPreparation() { ++downloads; preparation = ({}); return true }
    }
    QtObject {
        id: updateDisplay
        property bool available: false
        property int checks: 0
        function check() { ++checks; return true }
    }
    QtObject {
        id: captureDisplay
        property bool captureAvailable: true
        property bool active: false
        property bool watching: false
        property bool audioAvailable: true
        property bool audioEnabled: false
        property bool computerAudio: true
        property string hostId: ""
        property string error: ""
        property var sources: []
        property int selectedSource: -1
        property bool permissionRequired: false
        property int settingsCalls: 0
        function openPermissionSettings() { ++settingsCalls; return true }
        property int refreshCalls: 0
        property int startCalls: 0
        property int previewCalls: 0
        property int stopPreviewCalls: 0
        property bool startSucceeds: true
        function start(index, hostId) { ++startCalls; selectedSource = index; return startSucceeds }
        function previewSource(index, sink) { ++previewCalls; selectedSource = index; return true }
        function stopPreview() { ++stopPreviewCalls; return true }
        function detach(sink) { return true }
        function attach(host, sink, preview) { return true }
        function stop() { active = false; return true }
        function refreshSources() { ++refreshCalls; return true }
        function setAudioEnabled(enabled) { audioEnabled = enabled; return true }
    }
    QtObject {
        id: licenseDisplay
        readonly property bool directDistribution: supporterLicense.directDistribution
        property bool configured: true
        property bool active: false
        property bool signedIn: false
        property bool busy: false
        property bool pending: false
        property string account: ""
        property string userCode: ""
        property url verificationUrl: "https://github.com/login/device"
        property date expiresAt: new Date(2030, 0, 1)
        property string status: ""
        property url purchaseUrl: "https://github.com/sponsors/YunaBraska"
        function reset() {
            configured = true; active = false; signedIn = false; busy = false; pending = false
            account = ""; userCode = ""; status = ""
            purchaseUrl = "https://github.com/sponsors/YunaBraska"
        }
        function signIn() { pending = true; userCode = "ABCD-EFGH"; status = ""; return true }
        function cancelSignIn() { pending = false; userCode = ""; return true }
        function refresh() { status = "Checked"; return true }
        function signOut() { account = ""; active = false; signedIn = false; return true }
    }
    Loader {
        id: scene
        active: false
        sourceComponent: Item {
            property alias view: view
            property alias controllerView: controllerView
            property alias portrait: portrait
            property alias portraitGallery: portraitGallery
            property alias galleryPortraits: galleryPortraits

            Channels { id: view; visible: true }
            Channels {
                id: controllerView; screen: null; network: remoteChannel; voice: remoteSession; visible: false
                // A finite native maximum allows large-window tests even on small CI desktops.
                maximumWidth: 1200; maximumHeight: 1200
            }
            VoiceAvatar { id: portrait; parent: view.contentItem; visible: false; width: 96; height: 112; name: "Testperson" }

            Rectangle {
                id: portraitGallery
                property bool online: true
                property int shownPortraits: 0
                parent: view.contentItem
                anchors.fill: parent; visible: false; z: 100; color: Theme.surface
                Grid {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
                    columns: 5; spacing: 6
                    Repeater {
                        id: galleryPortraits
                        model: portraitGallery.visible ? session.avatars : []
                        Column {
                            required property string modelData
                            required property int index
                            visible: index < portraitGallery.shownPortraits
                            width: (portraitGallery.width - 40) / 5; spacing: 6
                            VoiceAvatar { width: parent.width; height: width; avatar: modelData; animated: false; circular: true; online: portraitGallery.online }
                            Text { width: parent.width; text: modelData.split("-").map(function(word) { return word.charAt(0).toUpperCase() + word.slice(1) }).join(" "); color: Theme.text; font.pixelSize: 11; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap }
                        }
                    }
                }
            }
        }
    }


    function initTestCase() {
        // UI journeys check feedback signals. Only dedicated playback tests opt in to sound.
        if (audio.outputAvailable) verify(audio.setNotificationVolume(0))
        // Show application windows only after the test harness is exposed.
        // A transient child can otherwise cover its still-hidden parent.
        scene.active = true
        compare(scene.status, Loader.Ready)
        // Windows otherwise clamps large test windows to the CI desktop's dimensions.
        if (Qt.platform.os === "windows") {
            view.maximumWidth = 1200; view.maximumHeight = 1200
        }
        verify(waitForRendering(view.contentItem))
    }

    function init() {
        fixtures.resetDesktopNotifications()
        if(session.showAddresses)verify(session.setShowAddresses(false))
        session.setTextScale(100)
        systemAppearance.reducedMotion = false
        systemAppearance.textScale = 1
        systemAppearance.arcadeTilt = null
        view.touchControls = Qt.platform.os === "ios" || Qt.platform.os === "android"
        controllerView.touchControls = view.touchControls
        licenseDisplay.reset()
        captureDisplay.captureAvailable = true
        captureDisplay.error = ""
        captureDisplay.permissionRequired = false; captureDisplay.settingsCalls = 0
        captureDisplay.refreshCalls = 0; captureDisplay.startCalls = 0
        captureDisplay.startSucceeds = true
        verify(fixtures.setSupporter(false))
        verify(fixtures.expireChat())
        view.show()
        view.raise()
        view.requestActivate()
        tryCompare(view, "active", true)
        const shelf = findChild(view, "avatarShelf")
        shelf.currentIndex = session.avatars.indexOf(session.avatar)
        shelf.positionViewAtIndex(shelf.currentIndex, PathView.Center)
        session.setMotionMode("system")
        session.setAvatarAnimation("system")
        remoteSession.setAvatarAnimation("system")
        findChild(view, "channelsScroll").contentItem.contentY = 0
        session.setMuted(true)
        session.setPttButtonHeld(false)
        session.setPushToTalk(false)
        verifyLayout(view)
    }
    function cleanup() {
        verify(fixtures.populateMembers(0))
        view.language = audio.language
        const translation = audio.language.channelPreferences(channel.ownId)
        if (translation.messages || translation.voice || translation.outgoing || translation.voiceTarget)
            verify(audio.language.configureChannel(channel.ownId, false, "", false, ""))
        languageDisplay.preparation = ({})
        languageDisplay.downloads = 0
        view.network = channel
        Qt.inputMethod.hide()
        tryCompare(Qt.inputMethod, "visible", false)
        for (const window of [view, controllerView]) {
            if(window.hasStudio && window.office.host && (window.office.chat || !window.office.pinned || window.office.sidebar!==280))
                verify(window.network.officeAction(window.inspectedHost,{op:"view",chat:false,pinned:true,sidebar:280}))
            window.drawerFraction=.39
            window.pinForSession=false
            window.panel=""
            const game = findChild(window, "gamePane")
            game.close()
            const departure = findChild(game, "gameDepartureConfirmation")
            if (departure.visible) departure.accept()
            window.searchOpen = false
            window.expandedHosts = ({})
            window.updateChannelRows()
            findChild(window, "remoteTargetsDialog").close()
            window.closeSettings()
            if (window.details) window.details.close()
            for (const action of ["inspectMember"]) {
                const menu = findChild(window, action).menu
                menu.close()
                tryCompare(menu, "visible", false)
            }
        }
        findChild(view, "membersDialog").close()
        findChild(view, "privateMessagesDialog").close()
        verify(fixtures.populateMembers(0))
        findChild(view, "screenPicker").close()
        view.screen = screenShare
        view.supporter = supporterLicense
        view.updates = null
        session.setLanguage("en")
        portrait.online = false; portrait.level = 0
        portrait.online = true; portrait.avatar = "mossling"; portrait.systemMessage = false
        portrait.visible = false; portrait.animated = true
        portraitGallery.visible = false
        portraitGallery.online = true
        portraitGallery.shownPortraits = 0
        if (controllerView.visible) {
            controllerView.close()
            view.show(); view.requestActivate()
            tryCompare(view, "active", true)
        }
        controllerView.chatExpanded = false
        remoteSession.releasePttInput()
        for (const device of channel.controllers) channel.decideControl(device.id, false)
        remoteChannel.clearControlTarget()
        view.chatExpanded = false
        findChild(view, "joinPasswordDialog").close()
        findChild(view, "hostPasswordDialog").close()
        findChild(view, "discoverDialog").close()
        findChild(view, "settingsDialog").close()
        findChild(view, "channelInfoDialog").close()
        const requestInfo = findChild(view, "requestInfoDialog"); if (requestInfo) requestInfo.close()
        findChild(view, "chatAddMenu").close()
        findChild(view, "stationEditor").close()
        findChild(view, "radioBrowser").close()
        findChild(view, "newOwnChannelDialog").close()
        findChild(view, "removeOwnChannelDialog").close()
        if (channel.office.owner && channel.office.pets?.some(k=>k)) {
            const id=channel.joinedHostId
            // A fresh connection has its own edit budget. Remove only pets owned by this test.
            channel.leave()
            verify(channel.joinSaved(id))
            tryVerify(()=>channel.office.people?.[channel.ownId]?.edit)
            for(let i=0;i<channel.office.pets.length;++i) {
                const before=channel.office.pets[i]
                if(!before)continue
                if(i===5)wait(1050)
                verify(channel.officeAction(id,{op:"pet",room:channel.office.people[channel.ownId].room,slot:i,kind:0,before}))
                tryVerify(()=>!channel.office.pets[i])
            }
        }
        for (const id of channel.ownedChannels.map(c=>c.id)) if (id !== channel.ownId) verify(channel.removeOwnedChannel(id))
        radio.cancelStationCheck()
        findChild(view, "chatDraft").text = ""
        findChild(view, "chatPanel").drafts = ({})
        session.setAudioTestActive(false)
        channel.setHostPassword("")
        remoteChannel.setHostPassword("")
        chatContent.clearImage()
        for (const host of channel.savedChannels) channel.closeChat(host.id)
        for (const host of remoteChannel.savedChannels) remoteChannel.closeChat(host.id)
        remoteChannel.leave()
        remoteChannel.stopHost()
        channel.leave()
        channel.stopHost()
        tryVerify(function() {
            return channel.hostClients.length === 0 && remoteChannel.hostClients.length === 0
        })
        const mobile = Qt.platform.os === "android" || Qt.platform.os === "ios"
        view.width = mobile ? view.Screen.desktopAvailableWidth : 520
        view.height = mobile ? view.Screen.desktopAvailableHeight : 700
    }
    function test_chatActionsLiveBesideTheConversation_data() {
        return [{tag: "small", width: 360, height: 440}, {tag: "large", width: 1100, height: 820}]
    }
    function test_chatActionsLiveBesideTheConversation(data) {
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        view.screen = captureDisplay
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true); tryCompare(channel, "historyLoading", false)
        view.chatExpanded = true
        verify(waitForPolish(view))
        const menu = findChild(view, "chatAddMenu")
        if(!findChild(view,"chatPanel").visible)mouseClick(findChild(view,"panelChat"))
        verify(waitForPolish(view))
        mouseClick(findChild(view, "chatAdd")); tryCompare(menu, "opened", true)
        for (const name of ["browseStations", "shareScreen", "startGame", "chooseChatImage", "pasteChatImage"]) {
            const action = findChild(view, name)
            verify(action !== null, name)
            compare(action.menu, menu, name + " belongs to the composer menu")
            verify(action.glyph.length > 0, name + " has an icon")
        }
        verify(waitForRendering(findChild(view, "browseStations")))
        const menuPosition = menu.contentItem.mapToItem(view.contentItem, 0, 0)
        verify(menuPosition.y >= 0 && menuPosition.y + menu.contentItem.height <= view.contentItem.height)
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/chat-add-menu-" + data.tag + ".png"))
        mouseClick(findChild(view, "browseStations"))
        const browser = findChild(view, "radioBrowser")
        tryCompare(browser, "opened", true)
        compare(view.selectedHost, channel.ownId)
        browser.close()
        tryCompare(browser,"visible",false)
        tryCompare(view,"studioSelected",true)
        verify(fixtures.pressAccessible(findChild(view,"voiceConnection")))
        tryCompare(findChild(view,"studioRoomMenu"),"opened",true)
        const leave = findChild(view, "studioRoomLeave")
        verify(leave && leave.visible && leave.enabled)
        compare(leave.glyph, "leave")
        verify(fixtures.pressAccessible(leave))
        tryCompare(channel, "joined", false)
        verify(channel.chatReady, "Leave keeps the text conversation available")
        tryCompare(findChild(view,"studioRoomMenu"),"visible",false)
    }

    function test_stationBrowserOpensForTheRequestedOwnChannel_data() {
        return [{tag: "small", width: 360, height: 440}, {tag: "large", width: 1100, height: 820}]
    }
    function test_stationBrowserOpensForTheRequestedOwnChannel(data) {
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        const browser = findChild(view, "radioBrowser")
        verify(!view.showStations(remoteChannel.ownId))
        verify(!view.showStations("missing"))
        verify(!browser.opened)
        verify(view.showStations(channel.ownId))
        tryCompare(browser, "opened", true)
        compare(view.selectedHost, channel.ownId)
        compare(view.hostRadio, radio)
        verify(channel.joined)
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/tray-stations-" + data.tag + ".png"))
        browser.close(); tryCompare(browser, "opened", false)
        if (supporterLicense.directDistribution) {
            verify(fixtures.setSupporter(true))
            const other = channel.addOwnedChannel("Moon channel")
            verify(other.length > 0)
            verify(view.showStations(other))
            tryCompare(browser, "opened", true)
            compare(view.selectedHost, other)
            compare(view.hostRadio, radio.forChannel(other))
            compare(channel.joinedHostId, channel.ownId)
        }
    }

    function test_hostRadioFavoritesFromAnActiveGame() {
        verify(session.setLanguage("de"))
        view.width=360; view.height=560
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"frontier",capacity:2,teams:2}))
        const pane=findChild(view,"gamePane"), browser=findChild(view,"radioBrowser")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        const id=pane.game.id, music=visualChild(pane.contentItem,"gameRadio")
        verify(music && music.visible && music.enabled && music.Accessible.name.length)
        verify(pane.act("launch"))
        tryVerify(()=>pane.game.phase==="playing")
        verify(waitForPolish(view))
        mouseClick(music)
        tryCompare(browser,"opened",true)
        compare(view.selectedHost,pane.hostId)
        const list=findChild(view,"radioResults")
        const station=radio.searchStations("",0,2).items[1]
        const star=()=>{
            const item=list.itemAtIndex(0)?.entry.id===station.id ? list.itemAtIndex(0) : list.itemAtIndex(1)
            return item && visualChild(item,"favoriteStation_"+station.id)
        }
        tryVerify(()=>star() && star().visible && !star().checked)
        try {
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            mouseClick(star())
            tryVerify(()=>radio.searchStations("",0,1).items[0].id===station.id,2000,"The host applies the star")
            tryVerify(()=>list.itemAtIndex(0)?.entry.id===station.id,2000,"The list moves the star to the top")
            tryVerify(()=>star()?.checked,2000,"The favorite stays selected")
            verify(star().Accessible.name.includes(station.name))
            compare(radio.active,false)
            browser.close(); tryCompare(browser,"opened",false)
            compare(pane.game.id,id); compare(pane.game.phase,"playing")
            mouseClick(music); tryCompare(browser,"opened",true)
            tryVerify(()=>star()?.checked && list.itemAtIndex(0)?.entry.id===station.id)
            if(imageDirectory.length) {
                verify(waitForPolish(view)); verify(waitForFrame(star()))
                verify(fixtures.saveWindow(view,imageDirectory+"/game-radio-favorites.png"))
            }
            verify(waitForPolish(view))
            mouseClick(star())
            tryVerify(()=>star() && !star().checked && list.itemAtIndex(0)?.entry.id!==station.id)
            browser.close(); tryCompare(browser,"opened",false)
        } finally {
            if (radio.searchStations("",0,1).items[0].id===station.id) radio.setFavorite(station.id,false)
        }
    }

    function test_stationTransportUsesTheViewedChannel() {
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(fixtures.populateMembers(8)); tryVerify(function() { return channel.participants.length === 9 })
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.join(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        verify(fixtures.waitForVoiceJoin(remoteChannel.ownId), channel.status)
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true; view.width = 360; view.height = 440
        const stations = []
        try {
            for (const name of ["Forest radio", "Moon radio"]) {
                stationSaves.clear()
                verify(radio.saveStation("", name, fixtures.stationUrl() + "?station=" + stations.length))
                tryCompare(stationSaves, "count", 1, 17000)
                verify(stationSaves.signalArguments[0][1])
                stations.push(stationSaves.signalArguments[0][0].id)
            }
            const ordered = radio.searchStations("", 0, 2).items.map(entry => entry.id)
            verify(ordered.every(id => stations.includes(id)))
            verify(radio.play(ordered[0])); tryCompare(radio, "state", "playing", 17000)
            tryVerify(function() { return visualChild(view.contentItem, "nextStation") !== null })
            const next = visualChild(view.contentItem, "nextStation"), previous = visualChild(view.contentItem, "previousStation")
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            const members = visualChild(view.contentItem, "showMembers_" + channel.ownId)
            verify(members && members.visible)
            compare(members.text, "8")
            for (const scale of [100, 200]) {
                verify(session.setTextScale(scale)); verify(waitForPolish(view))
                for (const button of [members, next, previous, findChild(view, "joinViewedChannel")]) {
                    const position = button.mapToItem(view.contentItem, 0, 0)
                    verify(button.width >= 36 && position.x >= 0 && position.x + button.width <= view.contentItem.width,
                           "Radio and join controls fit beside a populated participant summary")
                }
            }
            verify(session.setTextScale(100))
            next.forceActiveFocus()
            mouseClick(next); compare(radio.selectedId, ordered[1])
            verify(next.activeFocus, "Changing stations keeps keyboard focus on the transport")
            tryCompare(radio, "state", "playing", 17000)
            mouseClick(previous); compare(radio.selectedId, ordered[0])
            tryCompare(radio, "state", "playing", 17000)
            const stop = visualChild(view.contentItem, "stopChatStation"), leave = findChild(view, "leaveViewedChannel")
            verify(!leave.visible, "Viewing the hosted radio does not offer leaving a different voice channel")
            compare(channel.joinedHostId, remoteChannel.ownId)
            verify(waitForFrame(view.contentItem))
            if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/chat-radio-controls.png"))
            mouseClick(stop); compare(radio.active, false)
            tryCompare(stop, "visible", false)
            verify(channel.joined, "Stopping radio leaves the voice connection intact")
            compare(channel.joinedHostId, remoteChannel.ownId)
        } finally {
            radio.stop()
            for (const id of stations) verify(radio.removeStation(id))
        }
    }

    function test_screenSharingRequiresCaptureSupport() {
        verify(fixtures.startHost())
        openOwnChatActions()
        const share = findChild(view, "shareScreen")
        compare(share.visible, screenShare.captureAvailable)
        view.screen = captureDisplay
        tryCompare(share, "visible", true)
        captureDisplay.captureAvailable = false
        tryCompare(share, "visible", false)
        verify(findChild(view, "browseStations").visible)
        compare(captureDisplay.refreshCalls, 0)
        compare(captureDisplay.startCalls, 0)
    }

    function test_hostUtilitiesRemainAvailableWithoutChat() {
        verify(fixtures.startHost())
        openOwnChatActions(); findChild(view, "chatAddMenu").close()
        captureDisplay.active = true; captureDisplay.hostId = channel.ownId
        view.screen = captureDisplay
        verify(channel.stopHost()); tryCompare(channel, "chatReady", false)
        const add = findChild(view, "chatAdd"), menu = findChild(view, "chatAddMenu")
        verify(add.visible && add.enabled)
        mouseClick(add); tryCompare(menu, "opened", true)
        verify(findChild(view, "browseStations").enabled)
        verify(!findChild(view, "chooseChatImage").enabled)
        verify(!findChild(view, "pasteChatImage").enabled)
        const share = findChild(view, "shareScreen")
        verify(share.visible && share.enabled)
        compare(share.text, "Stop sharing")
        view.selectedHost = remoteChannel.ownId
        verify(waitForRendering(share)); mouseClick(share)
        compare(captureDisplay.active, false)
        compare(view.selectedHost, remoteChannel.ownId, "Stopping does not retarget an open details pane")
    }

    function test_compactRosterLeavesRoomForNotices_data() {
        return [{tag: "small", width: 390, height: 440, count: 1},
                {tag: "minimum-group", width: 360, height: 360, count: 8},
                {tag: "large", width: 1100, height: 820, count: 1}]
    }
    function test_compactRosterLeavesRoomForNotices(data) {
        verify(session.setAvatar("courier")); verify(session.setAvatarAnimation("off"))
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true); tryCompare(channel, "historyLoading", false)
        for (let i = 0; i < 3; ++i) {
            verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
            verify(channel.leave()); tryCompare(channel, "joined", false)
        }
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(fixtures.populateMembers(data.count - 1))
        showTextChat()
        const chat = findChild(view, "chatPanel"), history = findChild(chat, "chatHistory")
        tryVerify(function() { return chat.showingEmptyContent && chat.records.length >= 5 })
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
        const roster = findChild(view, "voiceRoster")
        tryCompare(roster, "count", data.count)
        verify(roster.height <= chat.height * 0.4 + 1, "Participants use at most 40% when notices are present")
        verify(history.height > roster.height, "The history gets more space than the roster")
        roster.positionViewAtIndex(roster.model.findIndex(member => member.id === channel.ownId), GridView.Beginning)
        tryVerify(function() { return visualChild(roster, "member_" + channel.ownId) !== null })
        const tile = visualChild(roster, "member_" + channel.ownId)
        const avatar = findChild(tile, "participantAvatar")
        verify(avatar.height >= 24 && avatar.height <= roster.height)
        verify(tile.height <= roster.height, "A full participant row fits the smallest window")
        tryVerify(function() { return fixtures.portraitHasDetail(avatar) }, 5000,
                  "Avatar " + avatar.width + "x" + avatar.height + " in roster " + roster.width + "x" + roster.height)
        verify(waitForFrame(view.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/compact-chat-" + data.tag + ".png"))
    }

    function test_externalLoungePresentation_data() {
        return [{tag:"single-phone", width:390, count:1, theme:"light"},
                {tag:"few-desktop", width:1200, count:3, theme:"dark"},
                {tag:"many-phone", width:390, count:24, theme:"light"}]
    }

    function test_externalLoungePresentation(data) {
        // Exercise the common presentation with real participants and chat.
        // A live external connection is covered by the isolated provider journey.
        if (audio.outputAvailable) compare(audio.notificationVolume, 0)
        view.width=data.width; view.height=760
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel,"joined",true)
        verify(fixtures.populateMembers(data.count-1))
        tryCompare(channel,"chatReady",true)
        tryVerify(()=>channel.participants.length===data.count)
        showTextChat()
        const panel=findChild(view,"chatPanel")
        const loungeComponent=view.externalLoungeContent
        verify(!!loungeComponent)
        const previousTheme=session.theme
        try {
            verify(session.setTheme(data.theme))
            panel.emptyContent=loungeComponent
            panel.keepPresenceVisible=true
            const lounge=()=>findChild(panel,"externalVoiceLounge")
            // The component lives in the same chat layout as the normal roster.
            tryVerify(()=>!!lounge()?.visible)
            const grid=findChild(lounge(),"externalLoungeGrid")
            tryCompare(grid,"count",data.count)
            if(data.count<=3) tryCompare(findChild(grid,"memberGridScrollBar"),"visible",false)
            else tryCompare(findChild(grid,"memberGridScrollBar"),"visible",true)
            const ids=grid.model.map(m=>m.id).join(",")
            const last=channel.participants[data.count-1]
            grid.positionViewAtIndex(grid.count-1,GridView.Beginning)
            const tile=()=>visualChild(grid,"member_"+last.id)
            tryVerify(()=>!!tile()?.visible)
            const avatar=findChild(tile(),"participantAvatar")
            compare(avatar.muted,!!last.muted)
            compare(avatar.deafened,!!last.deafened)
            tryVerify(()=>fixtures.portraitHasDetail(avatar))
            verify(avatar.height>=24 && avatar.height<=grid.cellHeight)
            verify(grid.cellHeight<=grid.height+1)
            verify(grid.height%grid.cellHeight<grid.loungeRows+1,"The visible roster fits whole rows")
            verify(channel.sendChat("Conversation with the lounge open"))
            tryVerify(()=>channel.messages.some(m=>m.text==="Conversation with the lounge open"))
            tryCompare(panel,"showingEmptyContent",false)
            tryVerify(()=>!!lounge()?.visible)
            compare(grid.model.map(m=>m.id).join(","),ids)
            const history=findChild(panel,"chatHistory")
            verify(history.visible && history.height>lounge().height)
            verify(findChild(panel,"chatDraft").visible)
            if(data.width>=840) verify(findChild(view,"channelSidebar").visible)
            grid.positionViewAtBeginning()
            tryVerify(()=>{
                const portraits=grid.contentItem.children.filter(t=>t.objectName?.startsWith("member_") &&
                    t.y>=grid.contentY && t.y+t.height<=grid.contentY+grid.height+1).map(t=>findChild(t,"participantAvatar"))
                return portraits.length>0 && fixtures.portraitsHaveDetail(portraits,false)
            })
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/external-lounge-"+data.tag+".png"))
            // The inspected member stays reachable through the shared action.
            if(data.count>1) {
                grid.positionViewAtIndex(grid.count-1,GridView.Beginning)
                tryVerify(()=>!!tile()?.visible)
                verify(fixtures.pressAccessible(tile()))
                const inspect=findChild(view,"requestInfoDialog")
                tryCompare(inspect,"opened",true)
                compare(findChild(inspect,"requestIdentity").text,last.id)
                inspect.close()
            }
        } finally {
            panel.emptyContent=Qt.binding(()=>view?.participantContent||null)
            panel.keepPresenceVisible=Qt.binding(()=>!!view?.externalVoice)
            verify(session.setTheme(previousTheme))
        }
    }

    function test_externalLoungeFollowsSpeakingWithoutReordering() {
        if (audio.outputAvailable) compare(audio.notificationVolume, 0)
        startControlledVoice(3)
        controllerView.show(); controllerView.requestActivate()
        tryCompare(controllerView,"active",true)
        controllerView.width=1200; controllerView.height=760
        controllerView.chatExpanded=true
        tryCompare(controllerView,"viewingVoice",true)
        showTextChat(controllerView)
        const panel=findChild(controllerView,"chatPanel")
        tryCompare(panel,"active",true)
        try {
            panel.emptyContent=controllerView.externalLoungeContent
            panel.keepPresenceVisible=true
            const lounge=()=>findChild(panel,"externalVoiceLounge")
            tryVerify(()=>!!lounge()?.visible)
            const grid=findChild(lounge(),"externalLoungeGrid")
            tryCompare(grid,"count",3)
            const ids=grid.model.map(m=>m.id).join(",")
            const speaker=channel.participants.find(m=>m.available && !m.muted && !m.music)
            verify(!!speaker)
            const tile=()=>visualChild(grid,"member_"+speaker.id)
            tryVerify(()=>!!tile()?.visible)
            verify(fixtures.publishLevels({[speaker.id]:0.12}))
            tryVerify(()=>findChild(tile(),"participantAvatar").speaking)
            compare(grid.model.map(m=>m.id).join(","),ids)
            verify(fixtures.publishLevels({}))
            tryVerify(()=>!findChild(tile(),"participantAvatar").speaking)
            verify(channel.leave())
            tryVerify(()=>!controllerView.viewingVoice && (!lounge()?.visible || grid.count===0))
        } finally {
            panel.emptyContent=Qt.binding(()=>controllerView?.participantContent||null)
            panel.keepPresenceVisible=Qt.binding(()=>!!controllerView?.externalVoice)
        }
    }

    function test_participantPortraitsResizeWithoutSteps_data() {
        return [{tag: "single", count: 1, width: 391}, {tag: "group", count: 8, width: 743}]
    }
    function test_participantPortraitsResizeWithoutSteps(data) {
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(fixtures.populateMembers(data.count - 1))
        view.width = data.width
        showTextChat()
        tryVerify(function() { return findChild(view, "voiceRoster") !== null })
        const roster = findChild(view, "voiceRoster")
        tryCompare(roster, "count", data.count)
        let previous = -1, changes = 0
        for (let height = 360; height <= 920; height += 7) {
            view.height = height
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            const tile = visualChild(roster, "member_" + roster.model[0].id)
            verify(tile !== null)
            const avatar = findChild(tile, "participantAvatar")
            verify(avatar.height >= 24 && avatar.height <= tile.height)
            if (previous >= 0) {
                verify(avatar.height >= previous - 1, "A taller window must not shrink portraits")
                verify(avatar.height - previous <= 8, "No portrait size jump: " + previous + " -> " + avatar.height + " at height " + height)
                if (avatar.height > previous + 0.1) ++changes
            }
            previous = avatar.height
        }
        verify(changes >= 10, "Portraits grow through intermediate sizes")
    }

    function test_voiceStatusAndHoverAvoidDuplicateText() {
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(session.setDeafened(true))
        view.chatExpanded = true
        const strip = findChild(view, "activeSpeakers")
        tryCompare(strip, "count", 0)
        function showsDeafened(item) {
            if (!item.visible) return false
            if (item.text === "Deafened") return true
            return Array.from(item.children || []).some(showsDeafened)
        }
        verify(!showsDeafened(strip), "The output icon already shows deafening")
        showTextChat()
        tryVerify(function() { return findChild(view, "voiceRoster") !== null })
        const roster = findChild(view, "voiceRoster")
        const tile = visualChild(roster, "member_" + channel.ownId)
        verify(tile !== null)
        tile.forceActiveFocus()
        const tip = findChild(tile, "memberTooltip")
        const point = tile.mapToItem(view.contentItem, tile.width / 2, tile.height / 2)
        mouseMove(view.contentItem, point.x, point.y)
        wait(1300)
        verify(!tip.visible, "A visible name and state badges need no duplicate hover text")
        const mute = findChild(view, "mute")
        compare(mute.Accessible.name, "Unmute microphone")
        const help = findChild(mute, "actionTooltip")
        verify(help !== null)
        mouseMove(mute, mute.width / 2, mute.height / 2)
        wait(500)
        verify(!help.visible, "Passing over a symbol must not immediately open a tooltip")
        tryCompare(help, "visible", true, 2000)
        compare(help.text, mute.Accessible.name)
    }

    function test_joinedChannelCannotBeJoinedAgain() {
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        view.selectedHost = channel.ownId
        tryCompare(findChild(view, "joinChannel"), "enabled", false)
        for (let i = 0; i < 3; ++i) {
            verify(view.joinHost(channel.ownId))
            verify(channel.joined, "Double-clicking the current channel preserves its connection")
        }
    }

    function test_identityUnavailableKeepsDiagnosticVisibleAndBlocksJoin() {
        view.network = unreadyChannel
        tryCompare(view, "remote", false)
        compare(view.network.ready, false)
        const status = findChild(view, "channelStatus")
        verify(status !== null)
        tryCompare(status, "visible", true)
        compare(status.text, unreadyChannel.status)
        const retry = findChild(view, "retryIdentity")
        verify(retry !== null)
        verify(retry.visible && retry.enabled)
        verify(!findChild(view, "joinChannel").enabled)
        verify(!view.joinHost(channel.ownId))
        verify(!view.openHostChat(channel.ownId))
        view.notice = ""
        compare(status.text, unreadyChannel.status)
        view.network = channel
        tryCompare(retry, "visible", false)
        tryCompare(findChild(view, "joinChannel"), "enabled", true)
    }

    function test_screenPickerShowsFailureWithoutRetrying_data() {
        return [{tag: "enumeration", start: false}, {tag: "start", start: true}]
    }
    function test_screenPickerShowsFailureWithoutRetrying(data) {
        verify(fixtures.startHost())
        captureDisplay.active = false
        captureDisplay.sources = data.start ? [{index: 0, name: "Fixture window"}] : []
        captureDisplay.startSucceeds = false
        view.screen = captureDisplay; view.selectedHost = channel.ownId
        const share = findChild(view, "shareScreen"), picker = findChild(view, "screenPicker")
        openOwnChatActions()
        waitForRendering(share)
        mouseClick(share)
        tryCompare(picker, "opened", true)
        compare(captureDisplay.refreshCalls, 1)
        if (data.start) {
            const source = visualChild(picker.contentItem, "screenSource_0")
            verify(source !== null); waitForRendering(source); mouseClick(source)
            mouseClick(findChild(picker, "startScreenShare"))
        }
        captureDisplay.error = "Screen recording permission was denied. <b>Restart the app.</b>"
        const notice = findChild(picker, "screenCaptureError")
        verify(notice !== null, "The source picker must show the capture failure, not an empty panel")
        tryCompare(notice, "visible", true)
        compare(notice.text, captureDisplay.error)
        compare(notice.textFormat, Text.PlainText)
        waitForRendering(notice)
        compare(captureDisplay.refreshCalls, 1)
        compare(captureDisplay.startCalls, data.start ? 1 : 0)
        verify(!captureDisplay.active)
        mouseClick(findChild(picker, "dialogCancelButton"))
        tryCompare(picker, "visible", false)
        compare(captureDisplay.refreshCalls, 1)
    }

    function test_screenPermissionHelpDoesNotRetryCapture() {
        verify(fixtures.startHost())
        view.closeSettings(); view.screen = captureDisplay; view.selectedHost = channel.ownId
        captureDisplay.permissionRequired = true
        captureDisplay.error = "Allow screen recording in system settings."
        const picker = findChild(view, "screenPicker")
        picker.open(); tryCompare(picker, "opened", true)
        const settings = findChild(picker, "screenPermissionSettings")
        verify(settings !== null && settings.visible)
        view.requestActivate(); tryCompare(view, "active", true)
        view.update(); verify(waitForRendering(settings))
        mouseClick(settings)
        compare(captureDisplay.settingsCalls, 1)
        compare(captureDisplay.refreshCalls, 0)
        compare(captureDisplay.startCalls, 0)
        picker.close()
    }

    function test_screenSourceTitleDisplaysLiterally() {
        const title = "<b>Example window</b>"
        captureDisplay.sources = [{index: 7, name: title}]
        captureDisplay.selectedSource = -1
        view.screen = captureDisplay
        const picker = findChild(view, "screenPicker")
        try {
            picker.open()
            tryCompare(picker, "opened", true)
            tryVerify(function() { return visualChild(picker.contentItem, "screenSource_7") !== null })
            const row = visualChild(picker.contentItem, "screenSource_7")
            const reference = createTemporaryObject(literalName, test, {text: title, font: row.font})
            verify(reference)
            waitForRendering(row)
            fuzzyCompare(row.contentItem.implicitWidth, reference.implicitWidth, 0.1)
            mouseClick(row)
            compare(captureDisplay.selectedSource, 7)
            compare(captureDisplay.startCalls, 0)
            verify(picker.visible)
            verify(captureDisplay.previewCalls > 0)
            mouseClick(findChild(picker, "startScreenShare"))
            compare(captureDisplay.startCalls, 1)
            tryCompare(picker, "visible", false)
        } finally {
            picker.close()
            captureDisplay.sources = []
            captureDisplay.selectedSource = -1
        }
    }

    function test_screenAudioControlsFollowSourceOwnershipAndPlatform() {
        verify(fixtures.startHost())
        compare(session.supporterEnabled, false)
        captureDisplay.active = false
        captureDisplay.audioEnabled = false
        captureDisplay.audioAvailable = true
        captureDisplay.hostId = channel.ownId
        view.screen = captureDisplay
        view.selectedHost = channel.ownId
        const share = findChild(view, "shareScreen")
        openOwnChatActions()
        verify(share.visible)
        verify(share.enabled)
        waitForRendering(share)
        mouseClick(share)
        const picker = findChild(view, "screenPicker")
        tryCompare(picker, "opened", true)
        verify(findChild(picker, "screenAudioBeforeStart") === null)
        compare(captureDisplay.audioEnabled, false)
        captureDisplay.audioAvailable = false
        picker.close()
        tryCompare(picker, "visible", false)
        captureDisplay.audioAvailable = true
        captureDisplay.active = true
        captureDisplay.computerAudio = false
        const menuAudio = findChild(view, "screenAudioWhileSharing")
        openOwnChatActions()
        verify(menuAudio.visible)
        compare(menuAudio.text, "App audio")
        captureDisplay.audioAvailable = false
        verify(!menuAudio.visible)
        verify(captureDisplay.active)
        compare(captureDisplay.audioEnabled, false)
        captureDisplay.audioAvailable = true
        verify(menuAudio.visible)
        captureDisplay.computerAudio = true
        compare(menuAudio.text, "Computer audio")
        waitForRendering(menuAudio)
        mouseClick(menuAudio)
        compare(captureDisplay.audioEnabled, true)
        view.selectedHost = remoteChannel.ownId
        captureDisplay.hostId = remoteChannel.ownId
        openOwnChatActions()
        verify(!menuAudio.visible)
        findChild(view, "chatAddMenu").close()
    }

    function cleanupTestCase() {
        // Destroy the windows while the event loop can still release canvases.
        scene.active = false
        wait(0)
    }

    function openOwnChatActions() {
        view.closeSettings()
        if (view.details) view.details.close()
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
        const menu = findChild(view, "chatAddMenu")
        if(!findChild(view,"chatPanel").visible)mouseClick(findChild(view,"panelChat"))
        verify(waitForPolish(view))
        mouseClick(findChild(view, "chatAdd")); tryCompare(menu, "opened", true)
        return menu
    }

    function openOwnChannelInfo() {
        view.closeSettings()
        view.selectedHost = channel.ownId
        const info = findChild(view, "channelInfoDialog")
        if (!info.visible) info.open()
        tryCompare(info, "opened", true)
        return info
    }

    function openRoomSection(name) {
        const action=findChild(view,name)
        verify(action && action.visible)
        if (!action.checked) verify(fixtures.pressAccessible(action))
        tryCompare(action,"checked",true)
        verify(waitForFrame(view.contentItem))
    }

    function reveal(item, window) {
        const target = window || view
        let scrollName = "settingsScroll"
        let ancestor = item
        while (ancestor) {
            if (ancestor.objectName === "channelsScroll") { if (!ancestor.visible) { verify(fixtures.pressAccessible(findChild(target, "backToChannels"))); tryCompare(ancestor, "visible", true) } scrollName = "channelsScroll"; break }
            if (ancestor.objectName === "audioSettings") { target.openSettings(1); scrollName = "audioSettingsScroll"; break }
            if (ancestor.objectName === "channelInfoDialog") { ancestor.open(); scrollName = "channelInfoScroll"; break }
            if (ancestor.objectName === "generalSettings") { view.openSettings(0); break }
            if (ancestor.objectName === "discoverDialog") { ancestor.open(); break }
            ancestor = ancestor.parent
        }
        verifyLayout(target)
        const scroll = findChild(target, scrollName)
        const flick = scroll.contentItem
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, item.mapToItem(flick.contentItem, 0, 0).y - 20))
        verifyLayout(target)
    }

    function visualChild(parent, name) {
        if (parent.objectName === name) return parent
        for (const item of parent.children || []) {
            const match = visualChild(item, name)
            if (match) return match
        }
        return null
    }

    function test_singleChannelIsDirectAndSearchKeepsMultiChannelHierarchy() {
        verify(fixtures.startHost())
        view.chatExpanded = false
        const heading = visualChild(view.contentItem, "hostGroup_" + channel.ownId)
        verify(!heading || !heading.visible, "A single channel has no redundant host heading")
        const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        verify(row && row.visible)
        const provider = visualChild(view.contentItem, "channelProvider_" + channel.ownId)
        verify(provider && provider.visible)
        compare(provider.label, "SquadSpeak")
        if (!supporterLicense.directDistribution) return
        verify(fixtures.setSupporter(true))
        const extra = channel.addOwnedChannel("Find this channel")
        verify(extra.length > 0)
        tryVerify(function() { return visualChild(view.contentItem, "hostGroup_" + channel.ownId).visible })
        view.searchOpen = true
        findChild(view, "channelSearch").text = "Find this channel"
        tryVerify(function() { return visualChild(view.contentItem, "channelRow_" + channel.ownId) === null })
        verify(visualChild(view.contentItem, "hostGroup_" + channel.ownId).visible,
            "Filtering to one result does not remove its host hierarchy")
    }

    function test_navigationHierarchyUsesConsistentLevels_data() {
        return [{tag: "compact", width: 390, language: "en"},
            {tag: "split", width: 960, language: "en"},
            {tag: "rtl", width: 390, language: "ar"}]
    }
    function test_navigationHierarchyUsesConsistentLevels(data) {
        if (!supporterLicense.directDistribution) return
        view.width = data.width
        verify(session.setLanguage(data.language))
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(fixtures.setSupporter(true))
        verify(channel.addOwnedChannel("Second room").length > 0)
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        verify(fixtures.pressAccessible(visualChild(view.contentItem, "toggleHost_" + channel.ownId)))
        if (data.width >= 840) view.openHostChat(channel.ownId)
        const host = visualChild(view.contentItem, "hostGroup_" + channel.ownId)
        const direct = visualChild(view.contentItem, "channelName_" + remoteChannel.ownId)
        const child = visualChild(view.contentItem, "channelName_" + channel.ownId)
        verify(host && direct && child)
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
        compare(host.font.pixelSize, 14); compare(direct.font.pixelSize, 14); compare(child.font.pixelSize, 14)
        compare(host.font.weight, Font.DemiBold); compare(direct.font.weight, Font.DemiBold)
        compare(child.font.weight, Font.Normal, "Ownership is an icon, not an extra font weight")
        const rtl = data.language === "ar"
        const leading = function(item) { return item.mapToItem(view.contentItem, rtl ? item.width : 0, 0).x }
        compare(leading(direct), leading(host), "Single-channel entries align with host headings")
        compare((leading(child) - leading(host)) * (rtl ? -1 : 1), 12, "Children use one indentation step")
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/hierarchy-" + data.tag + ".png"))
    }

    function test_sameNamedDirectChannelsKeepOwnerContext() {
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setChannelName("General")); verify(remoteChannel.setChannelName("General"))
        verify(session.setUserName("Alice")); verify(remoteSession.setUserName("Bea"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        for (const pair of [[channel.ownId, "Alice"], [remoteChannel.ownId, "Bea"]]) {
            const labelName = "channelOwner_" + pair[0]
            const groupName = "hostGroup_" + pair[0]
            tryVerify(function() {
                const label = visualChild(view.contentItem, labelName)
                return label && label.visible
            })
            compare(visualChild(view.contentItem, labelName).text, pair[1])
            tryVerify(function() {
                const group = visualChild(view.contentItem, groupName)
                return group && !group.visible
            })
        }
        const row = visualChild(view.contentItem, "channelRow_" + remoteChannel.ownId)
        verify(waitForFrame(row)); mouseClick(row, 35, row.height / 2)
        compare(findChild(view, "conversationTitle").text, "General")
        view.requestActivate(); tryCompare(view, "active", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryCompare(row.parent, "activeFocus", true)
        keyClick(Qt.Key_Return)
        tryCompare(findChild(view, "chatPanel"), "visible", true)
        compare(channel.chatHostId, remoteChannel.ownId)
    }

    function test_voiceChatAppearanceAndPrimaryActions_data() {
        return [{tag: "compact-light", width: 390, mode: "light", scale: 100},
                {tag: "compact-dark-large-text", width: 390, mode: "dark", scale: 200},
                {tag: "wide-light", width: 1100, mode: "light", scale: 100},
                {tag: "wide-dark", width: 1100, mode: "dark", scale: 100}]
    }
    function test_voiceChatAppearanceAndPrimaryActions(data) {
        const previousTheme = session.theme
        try {
            view.width = data.width; view.height = 640
            verify(session.setTextScale(data.scale)); verify(session.setTheme(data.mode))
            verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
            verify(channel.setChannelName("Workshop")); verify(remoteChannel.setChannelName("Lounge"))
            verify(remoteChannel.decide(channel.ownId, true))
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            tryCompare(channel, "historyLoading", false)
            verify(channel.sendChat("Ready when you are.")); tryCompare(channel, "chatPending", false)
            const surface = findChild(view, "conversationBackground")
            verify(surface !== null, "The conversation itself shows its voice connection state")
            const chatOnlyColor = surface.color.toString()
            verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            verify(surface.color.toString() !== chatOnlyColor, "Joining changes the full conversation surface")
            const voiceColor = surface.color.toString()
            showTextChat()
            if (imageDirectory.length) {
                tryCompare(channel, "historyLoading", false)
                tryVerify(function() {
                    const avatar = visualChild(view.contentItem, "messageAvatar_" + channel.ownId)
                    return avatar && fixtures.portraitHasDetail(avatar)
                }, 5000, "The visible avatar is rendered before capture")
                verify(fixtures.saveWindow(view, imageDirectory + "/voice-joined-" + data.tag + ".png"))
            }
            verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
            tryCompare(channel, "chatReady", true)
            compare(surface.color.toString(), chatOnlyColor, "Another chat must not look voice-connected")
            compare(channel.joinedHostId, channel.ownId)
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            compare(surface.color.toString(), voiceColor)
            const leave = findChild(view, "leaveViewedChannel"), join = findChild(view, "joinViewedChannel")
            verify(leave.visible && leave.enabled); verify(!join.visible)
            const position = leave.mapToItem(view.contentItem, 0, 0)
            verify(position.y >= 0 && position.y + leave.height <= view.contentItem.height,
                   "Leave must be reachable immediately without opening channel details")
            if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/channel-actions-" + data.tag + ".png"))
            const draft = findChild(view, "chatDraft")
            draft.text = "Keep this for later"
            verify(waitForPolish(view))
            verify(waitForFrame(leave))
            mouseClick(findChild(view,"showStudio"))
            tryVerify(()=>view.studioSelected)
            const menu=openOfficeMenu(view)
            verify(fixtures.pressAccessible(findChild(menu,"studioRoomLeave")))
            tryCompare(channel, "joined", false)
            tryCompare(menu,"visible",false)
            tryVerify(()=>view.atHome && view.showChat && channel.chatReady)
            showTextChat()
            tryCompare(findChild(view, "chatPanel"), "visible", true)
            verify(!channel.joined, "Opening the retained chat must not rejoin voice")
            compare(draft.text, "Keep this for later")
            tryCompare(channel, "historyLoading", false)
            compare(channel.messages.length, 1)
            compare(channel.messages[0].text, "Ready when you are.")
            verify(join.visible && join.enabled); verify(!leave.visible)
            compare(surface.color.toString(), chatOnlyColor)
            verify(channel.chatReady, "Leaving voice preserves text chat")
            if (imageDirectory.length) { verify(waitForPolish(view)); verify(waitForFrame(view.contentItem));
                verify(fixtures.saveWindow(view, imageDirectory + "/voice-left-" + data.tag + ".png")) }
        } finally { session.setTheme(previousTheme) }
    }

    function test_localNoticesAndConnectionStatus_data() {
        return [{tag: "small", width: 390}, {tag: "large", width: 1100}]
    }
    function test_localNoticesAndConnectionStatus(data) {
        view.width = data.width; view.height = 700
        verify(fixtures.startHost())
        verify(channel.setChannelName("Workshop"))
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        const footer = findChild(view, "voiceConnection")
        verify(footer.visible)
        tryCompare(view,"atHome",true)
        compare(footer.text,"Workshop")
        verify(footer.enabled)
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        compare(footer.text, "Workshop"); verify(footer.enabled)
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        showChatPanel(view)
        tryCompare(history.rows, "count", 1)
        verify(history.rows.itemAt(0).localNotice)
        compare(channel.messages.length, 0)
        fixtures.advanceTime()
        verify(channel.sendChat("A real message")); tryCompare(channel, "chatPending", false)
        tryCompare(history.rows, "count", 2)
        verify(channel.leave())
        tryCompare(view,"atHome",true)
        compare(footer.text,"Workshop"); verify(footer.enabled)
        showChatPanel(view)
        tryCompare(history.rows, "count", 3)
        tryVerify(()=>!!history.rows.itemAt(2)?.localNotice)
        compare(channel.messages.length, 1)
        verify(channel.refreshChat()); tryCompare(channel, "historyLoading", false)
        tryCompare(history.rows, "count", 3)
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/local-notices-" + data.tag + ".png"))
    }

    function test_footerMenuKeepsVoiceAndViewedChatDistinct_data() {
        return [{tag: "compact", width: 390}, {tag: "split", width: 1100}]
    }

    function test_detailsReplaceOrShareChatWithoutLosingContext_data() {
        return [{tag: "compact", width: 390, scale: 100}, {tag: "split", width: 1100, scale: 100},
                {tag: "compact-large-text", width: 390, scale: 200}, {tag: "split-large-text", width: 1100, scale: 200}]
    }
    function test_detailsReplaceOrShareChatWithoutLosingContext(data) {
        verify(session.setTextScale(data.scale))
        view.width = data.width
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setChannelName("Workshop")); verify(remoteChannel.setChannelName("Lounge"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(remoteChannel.joinSaved(remoteChannel.ownId))
        verify(channel.joinSaved(channel.ownId))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
        verify(remoteChannel.sendChat(("A long conversation to retain its reading position.\n\n").repeat(60)))
        tryCompare(remoteChannel, "chatPending", false)
        const chat = findChild(view, "chatPanel"), history = findChild(chat, "chatHistory")
        const draft = findChild(chat, "chatDraft"), footer = findChild(view, "voiceConnection")
        const info = findChild(view, "channelInfoDialog")
        tryVerify(function() { return history.contentHeight > history.height * 2 && !chat.updating })
        draft.text = "Keep my lounge draft"
        verify(waitForPolish(view)); verify(waitForFrame(chat))
        tryCompare(chat, "updating", false)
        history.scrollTo(0)
        verify(fixtures.pressAccessible(footer))
        tryCompare(info, "opened", true)
        compare(findChild(info, "channelName").text, "Workshop")
        compare(channel.chatHostId, remoteChannel.ownId)
        compare(channel.joinedHostId, channel.ownId)
        compare(chat.visible, view.width >= 1100)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        const location = info.mapToItem(view.contentItem, 0, 0)
        verify(location.x >= 0 && location.y >= 0 && location.x + info.width <= view.contentItem.width)
        verify(location.y + info.height <= view.contentItem.height)
        if (chat.visible) {
            const chatRight = chat.mapToItem(view.contentItem, chat.width, 0).x
            verify(chatRight <= location.x, "Details share the conversation area without covering it")
        }
        openRoomSection("devicePreferences")
        const music = findChild(info, "channelMusicVolume")
        verify(music.height >= music.implicitHeight, "Enlarged music controls must fit their layout")
        const translation = findChild(info, "channelTranslationControls")
        if (translation.visible)
            verify(music.mapToItem(info, 0, music.height).y <= translation.mapToItem(info, 0, 0).y,
                   "Music controls must not overlap translation controls")
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/details-" + data.tag + ".png"))
        verify(fixtures.pressAccessible(findChild(info, "closeDetails")))
        tryCompare(info, "opened", false)
        tryCompare(chat, "visible", true)
        compare(draft.text, "Keep my lounge draft")
        tryCompare(chat, "updating", false)
        compare(history.contentY, 0)
        verify(fixtures.pressAccessible(footer)); tryCompare(info, "opened", true)
        verify(fixtures.pressAccessible(footer)); tryCompare(info, "opened", false)
        verify(fixtures.pressAccessible(footer)); tryCompare(info, "opened", true)
        keyClick(Qt.Key_Escape); tryCompare(info, "opened", false)
    }
    function test_detailsOnlyMarkVisibleChatRead_data() {
        return [{tag: "compact", width: 390}, {tag: "split", width: 1100}]
    }
    function test_detailsOnlyMarkVisibleChatRead(data) {
        view.width = data.width
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(remoteChannel.joinSaved(remoteChannel.ownId))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
        view.requestActivate(); tryCompare(view, "active", true)
        verify(fixtures.pressAccessible(findChild(view, "conversationOptions")))
        const info = findChild(view, "channelInfoDialog")
        tryCompare(info, "opened", true)
        verify(remoteChannel.sendChat("A message arriving while details are open"))
        tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return channel.messages.some(m => m.text === "A message arriving while details are open") })
        tryCompare(findChild(view, "chatPanel"), "updating", false)
        tryVerify(function() { return channel.savedChannels.some(c => c.id === remoteChannel.ownId && !!c.unread === (view.width < 1100)) })
        verify(fixtures.pressAccessible(findChild(info, "closeDetails")))
        tryVerify(function() { return channel.savedChannels.some(c => c.id === remoteChannel.ownId && !c.unread) })
    }
    function test_channelDetailsCloseWhenTheirChannelIsRemoved() {
        if (!supporterLicense.directDistribution) return
        verify(fixtures.startHost()); verify(fixtures.setSupporter(true))
        const id = channel.addOwnedChannel("Temporary room")
        verify(id.length > 0)
        const original = channel.channelName
        view.showChannelInfo(id)
        const info = findChild(view, "channelInfoDialog"), name = findChild(info, "channelName")
        tryCompare(info, "opened", true)
        openRoomSection("roomPreferences")
        reveal(name)
        name.forceActiveFocus(); tryCompare(name, "activeFocus", true)
        name.text = "An unfinished edit"
        verify(channel.removeOwnedChannel(id))
        tryCompare(info, "opened", false)
        compare(channel.channelName, original, "A removed channel must not redirect an edit to the main channel")
    }
    function test_footerMenuKeepsVoiceAndViewedChatDistinct(data) {
        view.width = data.width
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setChannelName("Workshop")); verify(remoteChannel.setChannelName("Lounge"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        const footer = findChild(view, "voiceConnection"), info = findChild(view, "channelInfoDialog")
        compare(footer.text, "Workshop")
        verify(fixtures.pressAccessible(footer))
        compare(channel.chatHostId, remoteChannel.ownId, "Opening voice details does not replace the viewed chat")
        tryCompare(info, "opened", true)
        compare(findChild(info, "channelName").text, "Workshop")
        info.close(); tryCompare(info, "visible", false)
        const context = findChild(view, "chatContext")
        verify(context.visible)
        verify(findChild(view, "chatOnlyHint").visible)
        verify(fixtures.pressAccessible(findChild(view, "conversationOptions")))
        tryCompare(info, "opened", true)
        tryCompare(info, "title", "Lounge")
        info.close(); tryCompare(info, "visible", false)
        view.openHostChat(channel.ownId); tryCompare(channel, "chatHostId", channel.ownId)
        tryCompare(context, "visible", false)
        verify(footer.visible); compare(footer.text, "Workshop")
        tryVerify(()=>view.hasStudio)
        verify(findChild(view, "panelHosts").visible)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/voice-footer-" + data.tag + ".png"))
    }

    function test_compactVoiceFooterKeepsNameWithRadioAndRemoteOffer() {
        view.width = 360
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(remoteChannel.setRemotePermission(channel.ownId, true))
        try {
            tryVerify(function() { return channel.remoteOffers.length === 1 })
            verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
            verify(fixtures.setBotMusicState("Test radio", "playing", true))
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            const name = findChild(view, "voiceChannelName")
            verify(name.visible && name.width >= 32, "The voice channel retains readable text: " + name.width
                + " px within " + findChild(view, "voiceConnection").width + " px")
            let edge = 0
            for (const key of ["panelChat", "panelHosts", "openSettings", "voiceConnection", "mute", "deafen", "remoteToggle"]) {
                const item = findChild(view, key), p = item.mapToItem(view.footer, 0, 0)
                verify(item.visible && p.x >= edge && p.x + item.width <= view.footer.width, key)
                edge = p.x + item.width
            }
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/footer-radio-remote.png"))
            mouseClick(findChild(view,"panelHosts"))
            tryVerify(()=>findChild(view,"addChannel").visible && findChild(view,"searchChannels").visible)
            verify(findChild(view,"remoteToggle").visible)
        } finally {
            verify(fixtures.setBotMusicState("", "stopped", false))
            verify(remoteChannel.setRemotePermission(channel.ownId, false))
            // Let the client receive the revocation before cleanup closes its chat socket.
            tryVerify(()=>channel.remoteOffers.length===0)
        }
    }

    function test_chatNavigationAdaptsWithoutLosingDraftOrVoice() {
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(function() { return channel.joined && channel.chatReady })
        view.width = 390; view.height = 620
        const panel = findChild(view, "chatPanel"), list = findChild(view, "channelsScroll")
        const draft = findChild(panel, "chatDraft")
        showTextChat()
        draft.text = "Keep while navigating and resizing"
        verify(panel.visible)
        verify(!list.visible, "Compact chat uses the available width")
        if (imageDirectory.length > 0) { verify(waitForPolish(view)); verify(waitForFrame(view.contentItem)); verify(fixtures.saveWindow(view, imageDirectory + "/navigation-compact-chat.png")) }
        const back = findChild(view, "backToChannels")
        verify(back && back.visible)
        verify(fixtures.pressAccessible(back))
        tryCompare(list, "visible", true)
        compare(panel.visible, false)
        if (imageDirectory.length > 0) { verify(waitForPolish(view)); verify(waitForFrame(view.contentItem)); verify(fixtures.saveWindow(view, imageDirectory + "/navigation-compact-list.png")) }
        compare(channel.joinedHostId, channel.ownId)
        verify(findChild(view, "voiceConnection").visible)
        const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        verify(waitForFrame(row)); mouseClick(row, 35, row.height / 2)
        tryCompare(panel, "visible", true)
        compare(draft.text, "Keep while navigating and resizing")
        view.width = 1100; view.height = 740
        tryCompare(list, "visible", true)
        verify(waitForFrame(panel))
        const a = list.mapToItem(view.contentItem, 0, 0), b = panel.mapToItem(view.contentItem, 0, 0)
        verify(b.x >= a.x + list.width, "Wide navigation and chat occupy separate columns")
        if (imageDirectory.length > 0) { verify(waitForPolish(view)); verify(waitForFrame(view.contentItem)); verify(fixtures.saveWindow(view, imageDirectory + "/navigation-wide.png")) }
        compare(channel.joinedHostId, channel.ownId)
        compare(draft.text, "Keep while navigating and resizing")
        view.width = 390
        tryCompare(list, "visible", false)
        compare(draft.text, "Keep while navigating and resizing")
    }

    function test_channelsStayGroupedAndRadioStateReachesOtherClients_data() {
        return [{tag: "desktop", width: 520, height: 700}, {tag: "compact", width: 320, height: 568}]
    }
    function test_channelsStayGroupedAndRadioStateReachesOtherClients(data) {
        if (!supporterLicense.directDistribution) return
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost()); verify(fixtures.setSupporter(true))
        verify(channel.setChannelName("Zulu"))
        const extra = channel.addOwnedChannel("Alpha")
        verify(extra.length > 0)
        verify(fixtures.pressAccessible(visualChild(view.contentItem, "toggleHost_" + channel.ownId)))
        const ownMusic = visualChild(view.contentItem, "channelMusic_" + extra)
        verify(ownMusic !== null); verify(!ownMusic.visible)
        verify(fixtures.setBotMusicState("Own station", "playing", true, extra))
        compare(ownMusic.visible, true)
        verify(fixtures.setBotMusicState("", "stopped", false, extra))
        compare(ownMusic.visible, false)
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        const position = function(id) {
            const row = visualChild(view.contentItem, "channelRow_" + id)
            return row ? row.mapToItem(view.contentItem, 0, 0).y : -1
        }
        tryVerify(function() { return position(extra) >= 0 && position(extra) < position(channel.ownId) })
        const ownedGroup = visualChild(view.contentItem, "hostGroup_" + channel.ownId)
        const foreignGroup = visualChild(view.contentItem, "channelRow_" + remoteChannel.ownId).parent.parent
        verify(ownedGroup !== null && foreignGroup !== null)
        compare(ownedGroup.text, session.userName)
        tryCompare(foreignGroup, "groupOwner", remoteSession.userName)
        verify(ownedGroup.selectByMouse)
        verify(session.setUserName("Willow Otter"))
        tryCompare(ownedGroup, "text", "Willow Otter")
        verify(remoteSession.setUserName("Moonlit Fox"))
        tryCompare(foreignGroup, "groupOwner", "Moonlit Fox")
        tryVerify(function() { return position(channel.ownId) < position(remoteChannel.ownId) }, 1000, "Own host remains above alphabetically earlier foreign hosts")
        view.update()
        verify(waitForRendering(view.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/host-owner-groups-" + data.tag + ".png"))
        verify(remoteSession.setUserName(session.userName))
        tryCompare(foreignGroup, "groupOwner", ownedGroup.text)
        verify(foreignGroup !== ownedGroup, "Identical profile names never merge different hosts")
        const ownToggle = visualChild(view.contentItem, "toggleHost_" + channel.ownId)
        verify(fixtures.pressAccessible(ownToggle))
        for (const id of [extra, channel.ownId]) {
            const row = visualChild(view.contentItem, "channelRow_" + id)
            verify(!row || !row.visible, "Collapsing a host hides all its channels")
        }
        verify(fixtures.pressAccessible(ownToggle))
        tryVerify(function() { return position(extra) >= 0 && position(extra) < position(channel.ownId) })
        verify(remoteSession.setUserName("Moonlit Fox with a surprisingly long but valid profile name"))
        tryCompare(foreignGroup, "groupOwner", remoteSession.userName)
        view.update()
        verify(waitForRendering(foreignGroup))
        verify(foreignGroup.width <= view.width)
        verify(foreignGroup.height > 0)
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryVerify(function() { return position(extra) < position(channel.ownId) })
        verify(fixtures.joinSavedVoice(extra), channel.status)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryVerify(function() { return position(extra) < position(channel.ownId) })
        const icon = visualChild(view.contentItem, "channelMusic_" + remoteChannel.ownId)
        verify(icon !== null); verify(!icon.visible)
        verify(fixtures.setTestMusic(true)); tryCompare(icon, "visible", true)
        verify(fixtures.setTestMusic(false)); tryCompare(icon, "visible", false)
    }

    function tapControl(item) {
        verify(item && item.visible && item.enabled)
        verify(waitForPolish(view))
        const finger = touchEvent(item)
        finger.press(0, item, item.width / 2, item.height / 2).commit()
        finger.release(0, item, item.width / 2, item.height / 2).commit()
    }
    function test_cancelGameDepartureKeepsTheViewedRoomAndItsDraft_data() {
        return [{tag:"drawer",width:390},{tag:"pinned",width:1140}]
    }
    function test_cancelGameDepartureKeepsTheViewedRoomAndItsDraft(data) {
        verify(session.setTheme("light"))
        verify(session.setLanguage("de"))
        resizeGameWindow(data.width,760)
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId,true))
        verify(channel.openChat(remoteChannel.ownId,"127.0.0.1",remoteChannel.servicePort))
        tryCompare(channel,"chatReady",true)
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joinedHostId===channel.ownId && channel.chatReady)
        verify(channel.gameAction("start",{id:"",round:0,game:"trail",capacity:4,teams:4,duration:90}))
        const pane=findChild(view,"gamePane"), chat=findChild(view,"chatPanel")
        const get=name=>visualChild(view.contentItem,name)
        tryVerify(()=>pane.visible && get("arcadeLaunch")?.enabled)
        tapControl(get("arcadeLaunch"))
        tryCompare(pane,"playing",true)
        tryVerify(()=>channel.currentGame.phase==="playing")
        const id=channel.currentGame.id
        if(view.wideLayout && !view.docked) tapControl(findChild(view,"pinScenePanel"))
        const docked=view.docked
        tapControl(findChild(view,"panelHosts"))
        const side=findChild(view,"channelSidebar")
        if (docked) {
            const handle=findChild(view,"channelResize")
            tryVerify(()=>handle.visible && side.width>0)
            const width=side.width
            handle.forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryVerify(()=>side.width>width)
        }
        const panelWidth=side.width
        const name="channelRow_"+remoteChannel.ownId
        tryVerify(()=>!!get(name)?.visible)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        mouseClick(get(name),35,get(name).height/2)
        tryVerify(()=>chat.visible && channel.chatHostId===remoteChannel.ownId && channel.chatReady)
        compare(view.docked,docked,"Reading a different room must preserve the game panel layout")
        const draft=findChild(chat,"chatDraft")
        draft.text="Bitte warte noch auf mich."
        const prompt=findChild(pane,"gameDepartureConfirmation")
        tryVerify(()=>!!get("joinViewedChannel")?.visible)
        tapControl(get("joinViewedChannel"))
        tryCompare(prompt,"opened",true)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/leave-game-"+data.tag+".png"))
        const cancel=prompt.standardButton(Dialog.Cancel)
        compare(cancel.text,qsTranslate("Channels","Cancel"))
        verify(cancel.width>=44 && cancel.height>=44)
        tapControl(cancel)
        tryCompare(prompt,"visible",false)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/after-cancel-"+data.tag+".png"))
        compare(channel.currentGame.id,id)
        compare(channel.joinedHostId,channel.ownId)
        compare(channel.chatHostId,remoteChannel.ownId,"A cancelled voice switch must keep the conversation open")
        verify(chat.visible && draft.visible && pane.visible)
        compare(view.docked,view.wideLayout)
        if(docked)compare(side.width,panelWidth)
        compare(draft.text,"Bitte warte noch auf mich.")
        const surface=fixtures.renderedColor(get("chatContext"),8,8)
        for(const label of ["conversationTitle","chatOnlyHint"])
            verifyTextContrast(get(label).color,surface,label)
        const join=get("joinViewedChannel")
        verifyTextContrast(join.palette.windowText,fixtures.renderedColor(join,4,4),"Join voice")
        if (docked) {
            failOnWarning(/Cannot set activeFocusOnTab/)
            const handle=findChild(view,"channelResize"), grip=findChild(view,"historyGrip")
            handle.forceActiveFocus()
            verify(handle.activeFocus)
            tapControl(findChild(view,"pinScenePanel"))
            tryVerify(()=>!view.docked && !handle.activeFocus)
            grip.forceActiveFocus()
            verify(grip.activeFocus)
            tapControl(findChild(view,"pinScenePanel"))
            tryVerify(()=>view.docked && !grip.activeFocus)
            compare(side.width,panelWidth)
        }
    }

    function test_gameBoardVoiceJourney_data() {
        return [{tag: "compact", width: 390, height: 760, language: "en", exit: "window"},
                {tag: "wide", width: 1100, height: 760, remoteHeight: 820, language: "en", exit: "channel"},
                {tag: "german", width: 390, height: 760, language: "de", exit: "quit"},
                {tag: "rtl", width: 390, height: 760, language: "ar", exit: "switch"},
                {tag: "reduced", width: 390, height: 760, language: "en", exit: "window"}]
    }
    function test_gameBoardVoiceJourney(data) {
        session.setLanguage(data.language)
        systemAppearance.reducedMotion = data.tag === "reduced"
        verify(session.setTheme(data.tag === "wide" || data.tag === "rtl" ? "dark" : "light"))
        function layout(window, height) {
            // iOS sets the final window bounds after applying the safe area.
            if (Qt.platform.os !== "ios") {
                window.width = data.width; window.height = height
                tryCompare(window, "width", data.width)
                tryCompare(window, "height", height)
            }
            verify(waitForPolish(window))
            tryVerify(() => window.width > 0 && window.contentItem.width === window.width &&
                window.footer.height > 0 && Math.abs(window.footer.y + window.footer.height - window.height) <= 1)
        }
        layout(view, data.height)
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.joined && remoteChannel.joined && channel.chatReady && remoteChannel.chatReady })
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel")
        if (!panel.visible) mouseClick(findChild(view,"panelChat"))
        verify(fixtures.pressAccessible(findChild(panel, "chatAdd")))
        tryCompare(findChild(panel, "chatAddMenu"), "opened", true)
        findChild(panel, "chatAddMenu").close()
        tryCompare(findChild(panel, "chatAddMenu"), "visible", false)
        verify(channel.gameAction("start", {id:"", round:0}))
        tryCompare(channel, "canStartGame", false)
        tryVerify(function() { return !!channel.currentGame.id })
        const id = channel.currentGame.id
        const ownGame = () => channel.currentGame
        const otherGame = () => remoteChannel.currentGame
        const board = findChild(view, "gamePane")
        const boardWindow = pane => pane === board ? view : controllerView
        verify(board !== null)
        compare(board.Window.window, view, "The game uses the channel window on every platform")
        const showHistory = open => {
            const button=findChild(view,"panelChat")
            verify(button && button.visible)
            verify(waitForFrame(view.contentItem))
            if (button.checked !== open) tapControl(button)
            tryCompare(button, "checked", open)
        }
        showHistory(true)
        tryCompare(board, "visible", true)
        verify(channel.joined && channel.currentGame.id === id)
        let card
        tryVerify(function() { card = findChild(panel, "gameCard_" + id); return card && card.visible })
        compare(card.LayoutMirroring.enabled, data.language === "ar")
        compare(findChild(card, "gameJoin").visible, false)
        verify(findChild(view, "panelChat").visible, "Chat and game share the channel view")
        showHistory(false)
        gameFeedback.target = board; gameFeedback.clear()
        tryCompare(board, "visible", true)
        const ownBoard = findChild(board, "gameBoard")
        verify(findChild(board, "gameReady") === null, "Selecting Trap and Core readies without another button")
        const trapCell = visualChild(board.contentItem, "gameCell_35")
        verify(fixtures.pressAccessible(trapCell))
        compare(board.trap, 35); compare(board.core, -1)
        verify(!trapCell.enabled, "A selected Trap cannot also become the Core")
        verify(fixtures.pressAccessible(visualChild(board.contentItem, "gameCell_36")))
        tryVerify(function() { return ownGame().setup && ownGame().players[0].ready })
        for (const kind of ["core", "trap"]) {
            let count = 0
            for (let i = 0; i < 42; ++i) if (visualChild(board.contentItem, "gameCell_" + i).kind === kind) ++count
            compare(count, 1, "Exactly one visible " + kind)
        }
        compare(visualChild(board.contentItem, "gameAvatar_0").avatar, session.avatar)
        boardWindow(board).update(); verify(waitForRendering(board.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/setup-" + data.tag + ".png"))
        controllerView.show(); controllerView.requestActivate(); controllerView.chatExpanded = true
        tryCompare(controllerView, "active", true)
        layout(controllerView, data.remoteHeight || data.height)
        verify(waitForFrame(controllerView.contentItem))
        const remotePanel = findChild(controllerView, "chatPanel")
        let other
        tryVerify(function() { other = findChild(remotePanel, "gameCard_" + id); return other && other.visible })
        if (imageDirectory.length) verify(fixtures.saveWindow(controllerView, imageDirectory + "/invitation-" + data.tag + ".png"))
        verify(fixtures.pressAccessible(findChild(other, "gameJoin")))
        const remoteBoard = findChild(controllerView, "gamePane")
        tryCompare(remoteBoard, "visible", true)
        tryVerify(function() { return !findChild(panel, "gameCard_" + id) && !findChild(remotePanel, "gameCard_" + id) })
        verify(fixtures.pressAccessible(visualChild(remoteBoard.contentItem, "gameCell_0")))
        verify(fixtures.pressAccessible(visualChild(remoteBoard.contentItem, "gameCell_1")))
        tryVerify(function() { return ownGame().phase === "playing" && otherGame().phase === "playing" })
        verify(channel.joined && remoteChannel.joined)
        compare(visualChild(board.contentItem, "gameAvatar_1").avatar, remoteSession.avatar)
        const renderedKinds = ({})
        for (let cell = 0; cell < 42; ++cell) {
            const art = visualChild(board.contentItem, "gamePiece_" + cell)
            const piece = ownGame().board[cell]
            tryCompare(art, "status", piece.kind ? Image.Ready : Image.Null)
            if (piece.kind) renderedKinds[piece.kind] = true
        }
        compare(Object.keys(renderedKinds).sort().join(","), "core,hidden,neutral,trap")
        for (const kind of ["fire", "water", "ice"])
            verify(!visualChild(board.contentItem, "gameChoice_" + kind).enabled)
        const move = function(window, from, to) {
            const surface = findChild(window, "gameBoard")
            tryCompare(surface, "effectRunning", false)
            verify(fixtures.pressAccessible(visualChild(window.contentItem, "gameCell_" + from)))
            verify(fixtures.pressAccessible(visualChild(window.contentItem, "gameCell_" + to)))
        }
        const mover = ownGame().turn === channel.ownId ? board : remoteBoard
        const from = mover === board ? 28 : 7, to = mover === board ? 21 : 14
        move(mover, from, to)
        tryVerify(function() { return ownGame().round === 2 && otherGame().round === 2 })
        verify(findChild(mover, "gameBoard").effectRunning, "A legal move has visible travel")
        tryVerify(()=>!!visualChild(mover.contentItem,"lastMoveDirection")?.visible,2000,
                  "After travel, the board keeps only the direction of the move")
        const responder = mover === board ? remoteBoard : board
        const responseFrom = mover === board ? 7 : 28, responseTo = mover === board ? 14 : 21
        move(responder, responseFrom, responseTo)
        tryVerify(function() { return ownGame().round === 3 && otherGame().round === 3 })
        move(mover, to, responseTo)
        tryVerify(function() { return ownGame().phase === "duel" && otherGame().phase === "duel" })
        compare(ownGame().lastBattle.effect, "choose")
        compare(visualChild(board.contentItem, "gameCell_" + to).background.border.width, 3)
        if (data.remoteHeight)
            verify(findChild(remoteBoard, "gameBoard").width > ownBoard.width + 1,
                   "The two players exercise different board sizes")
        for (const pane of [board, remoteBoard]) {
            const surface = findChild(pane, "gameBoard")
            const bubble = findChild(pane, "elementChoices")
            verify(bubble.visible)
            const x = bubble.mapToItem(surface, 0, 0).x
            verify(x >= 0 && x + bubble.width <= surface.width + 1,
                   "Element choices stay inside their player's board")
        }
        tryCompare(findChild(mover, "gameBoard"), "effectRunning", false)
        tryCompare(findChild(responder, "gameBoard"), "effectRunning", false)
        boardWindow(mover).requestActivate(); tryCompare(boardWindow(mover), "active", true)
        boardWindow(mover).update(); verify(waitForRendering(mover.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(mover), imageDirectory + "/choice-" + data.tag + ".png"))
        verify(gameFeedback.signalArguments.some(args => args[0] === "game-choose"))
        verify(fixtures.pressAccessible(visualChild(mover.contentItem, "gameChoice_fire")))
        tryVerify(function() { return mover.game.choice === "fire" })
        compare(responder.game.choice, "")
        verify(fixtures.pressAccessible(visualChild(responder.contentItem, "gameChoice_fire")))
        tryVerify(function() { return ownGame().round === 4 && otherGame().round === 4 })
        compare(ownGame().lastBattle.effect, "tie")
        tryCompare(findChild(mover, "gameBoard"), "effectRunning", false)
        tryCompare(findChild(responder, "gameBoard"), "effectRunning", false)
        verify(fixtures.pressAccessible(visualChild(mover.contentItem, "gameChoice_water")))
        tryVerify(function() { return mover.game.choice === "water" })
        compare(responder.game.choice, "")
        verify(fixtures.pressAccessible(visualChild(responder.contentItem, "gameChoice_fire")))
        tryVerify(function() { return ownGame().round === 5 && otherGame().round === 5 })
        const hitCount = () => gameFeedback.signalArguments.filter(args => args[0] === "game-extinguish").length
        compare(hitCount(), 0, "The impact cue must wait for the pieces to make contact")
        verify(findChild(board, "battleEffect").visible, "Combat stays visible, including reduced motion")
        const duelInk=findChild(board,"battleEffect").children.find(item=>typeof item.requestPaint==="function")
        if (duelInk)
            verify(duelInk.width<=3*ownBoard.tileSize && duelInk.height<=3*ownBoard.tileSize,
                   "A duel must not repaint the full board")
        boardWindow(board).requestActivate(); tryCompare(boardWindow(board), "active", true)
        // Capture the visible impact, driven by rendered frames rather than a sleep.
        const captureDeadline = Date.now() + 2000
        while (ownBoard.effectRunning && ownBoard.progress < 0.55 && Date.now() < captureDeadline) {
            boardWindow(board).update(); verify(waitForRendering(board.contentItem))
        }
        compare(hitCount(), 1)
        const attackerSeat = mover === board ? 0 : 1
        verify(visualChild(board.contentItem, "gamePlayer_" + attackerSeat).highlighted,
               "Keep the attacker marked until the clash resolves")
        const hit = gameFeedback.signalArguments.find(args => args[0] === "game-extinguish")
        verify(hit[1] < -1/3, "The duel in the leftmost column must sound on the left")
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/combat-" + data.tag + ".png"))
        tryCompare(ownBoard, "effectRunning", false)
        compare(hitCount(), 1, "The impact must not replay during recovery")
        verify(visualChild(board.contentItem, "lastMoveDirection").visible)
        verify(visualChild(board.contentItem, "battleSurvivor").visible)
        verify(visualChild(board.contentItem, "gamePlayer_" + (1-attackerSeat)).highlighted,
               "Hand the turn marker to the next player after recovery")
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/resulting-move-" + data.tag + ".png"))
        const nextFrom = mover === board ? 8 : 29, nextTo = mover === board ? 15 : 22
        move(responder, nextFrom, nextTo)
        tryVerify(function() { return ownGame().round === 6 && otherGame().round === 6 })
        move(mover, responseTo, nextTo)
        tryVerify(function() { return ownGame().phase === "duel" && otherGame().phase === "duel" })
        verify(!findChild(mover, "elementChoices").visible, "An established element cannot change against a neutral piece")
        verify(findChild(responder, "elementChoices").visible)
        const movingIndex = mover === board ? 0 : 1
        verify(!visualChild(board.contentItem, "gamePlayer_" + movingIndex).highlighted)
        verify(visualChild(board.contentItem, "gamePlayer_" + (1 - movingIndex)).highlighted)
        tryCompare(findChild(responder, "gameBoard"), "effectRunning", false)
        verify(fixtures.pressAccessible(visualChild(responder.contentItem, "gameChoice_fire")))
        tryVerify(function() { return ownGame().round === 7 && otherGame().round === 7 })
        tryCompare(ownBoard, "effectRunning", false)
        const cuesBeforeChat = gameFeedback.count
        if (data.tag === "wide") {
            const hostsTab = findChild(view,"panelHosts")
            verify(hostsTab && hostsTab.visible)
            mouseClick(hostsTab)
        }
        const chatBadge = findChild(view,"focusUnread")
        verify(chatBadge)
        verify(!chatBadge.visible)
        verify(remoteChannel.sendChat("Ready? Let's play."))
        tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return channel.messages.some(m => m.text === "Ready? Let's play.") })
        tryCompare(chatBadge, "visible", true)
        compare(gameFeedback.count, cuesBeforeChat, "Chat updates must not replay combat sounds")
        const beforeTab = ownGame().round
        view.requestActivate(); tryCompare(view, "active", true)
        verify(waitForPolish(view)); view.update(); verify(waitForRendering(chatBadge))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/game-unread-" + data.tag + ".png"))
        showHistory(true); tryCompare(panel, "visible", true)
        compare(panel.active, true)
        tryCompare(chatBadge, "visible", false)
        tryVerify(function() { return fixtures.portraitHasDetail(findChild(panel, "messageAvatar_" + remoteChannel.ownId)) }, 5000,
            "The message portrait paints after switching from the game")
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/game-chat-" + data.tag + ".png"))
        showHistory(false); tryCompare(board, "visible", true)
        compare(ownGame().round, beforeTab)
        verify(channel.joined && remoteChannel.joined)
        const ownTeam = visualChild(board.contentItem, "gameTeam_35")
        const otherTeam = visualChild(remoteBoard.contentItem, "gameTeam_35")
        compare(ownTeam.color, ownBoard.selfColor)
        compare(otherTeam.color, ownBoard.opponentColor)
        verify(ownTeam.radius > otherTeam.radius)
        const gamePortrait = visualChild(board.contentItem, "gameAvatar_0")
        compare(gamePortrait.muted, true)
        session.setMuted(false)
        tryCompare(gamePortrait, "muted", false)
        compare(gamePortrait.animationTime, view.avatarTime)
        session.setAvatarAnimation("off"); tryCompare(gamePortrait, "animated", false)
        session.setAvatarAnimation("on"); tryCompare(gamePortrait, "animated", true)
        session.setAvatarAnimation("system")
        session.setMuted(true)
        tryCompare(gamePortrait, "speaking", false)
        verify(fixtures.pressAccessible(findChild(board, "gameInfo")))
        const info = findChild(board, "gameInformation")
        tryCompare(info, "opened", true)
        const helpIcon = findChild(info, "gameHelpElements")
        tryVerify(function() {
            const water = fixtures.renderedColor(helpIcon, helpIcon.width * 0.5, helpIcon.height * 0.23)
            return water.b > water.r * 1.5 && water.g > water.r * 1.5
        }, 2000, "The element circle must render after opening the initially hidden help")
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/information-" + data.tag + ".png"))
        info.close(); tryCompare(info, "opened", false)
        const confirmation = findChild(board, "gameDepartureConfirmation")
        if (data.exit === "switch") {
            verify(fixtures.startRemoteHost())
            verify(remoteChannel.decide(channel.ownId, true))
            verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
            tryCompare(channel, "chatReady", true)
            verify(remoteSession.setAvatar("mechanic"))
            remoteSession.setMuted(false)
            const activePlayer = visualChild(board.contentItem, "gameAvatar_1")
            tryCompare(activePlayer, "avatar", "mechanic")
            tryCompare(activePlayer, "muted", false)
            remoteSession.setMuted(true)
            tryCompare(activePlayer, "muted", true)
        }
        const leave = function() {
            if (data.exit === "channel") view.leaveHost()
            else if (data.exit === "switch") view.joinHost(remoteChannel.ownId)
            else if (data.exit === "quit") view.confirmQuit()
            else board.close()
        }
        leave(); tryCompare(confirmation, "opened", true)
        verify(channel.joined && ownGame().phase === "playing")
        verify(fixtures.pressAccessible(confirmation.standardButton(Dialog.Cancel)))
        tryCompare(confirmation, "opened", false)
        verify(channel.joined && ownGame().phase === "playing")
        verify(board.visible, "Cancelling departure keeps the current game open")
        if (data.exit === "quit") {
            verify(fixtures.bindFeedback())
            view.quitConfirmed.connect(fixtures.shutdownFeedback)
        }
        leave(); tryCompare(confirmation, "opened", true)
        verify(fixtures.pressAccessible(confirmation.standardButton(Dialog.Ok)))
        tryVerify(function() { return otherGame().phase === "finished" && otherGame().winner === remoteChannel.ownId })
        if (data.exit === "quit") {
            view.quitConfirmed.disconnect(fixtures.shutdownFeedback)
            fixtures.unbindFeedback()
        }
        tryCompare(findChild(remoteBoard, "gameResult"), "visible", true)
        boardWindow(remoteBoard).requestActivate(); tryCompare(boardWindow(remoteBoard), "active", true)
        boardWindow(remoteBoard).update(); verify(waitForRendering(remoteBoard.contentItem))
        const resultPanel = findChild(remoteBoard, "gameResult"), resultPortraits = [], pending = [resultPanel]
        while (pending.length) {
            const item = pending.pop()
            if (item.avatar !== undefined && item.identity !== undefined) resultPortraits.push(item)
            for (const child of item.children || []) pending.push(child)
        }
        compare(resultPortraits.length, 2)
        const centers = resultPortraits.map(p => p.mapToItem(resultPanel, p.width / 2, p.height / 2))
        verify(Math.abs(centers[0].x-centers[1].x)<1 && Math.abs(centers[0].y-centers[1].y)>20,
               "Both portraits share the name column in separate rows")
        for (let seat=0;seat<2;++seat) {
            const id=remoteBoard.players[seat].id
            compare(Number(visualChild(resultPanel,"arcadeStat_"+seat+"_0").text),remoteBoard.remaining(id))
            compare(Number(visualChild(resultPanel,"arcadeStat_"+seat+"_1").text),remoteBoard.captured(id))
        }
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(remoteBoard), imageDirectory + "/victory-" + data.tag + ".png"))
        if (data.exit === "window") {
            verify(channel.joined && remoteChannel.joined, "Leaving a game alone preserves voice")
            tryVerify(function() { return !channel.currentGame.id }, 5000, "Closing discards the acknowledged result")
        } else if (data.exit === "channel") {
            tryCompare(channel, "joined", false)
            tryCompare(findChild(view, "conversation"), "visible", true)
            compare(channel.chatHostId,channel.ownId)
            showHistory(false)
            tryCompare(findChild(board, "gameResult"), "visible", true)
            boardWindow(board).requestActivate(); tryCompare(boardWindow(board), "active", true)
            if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/defeat-" + data.tag + ".png"))
            board.close()
        }
        remoteBoard.close()
        tryVerify(function() { return !remoteChannel.currentGame.id })
        gameFeedback.target = null
        verify(session.setTheme("system"))
    }

    function test_gameResultKeepsPlayerProfilesAfterVoiceLeave() {
        const previous = {name: session.userName, avatar: session.avatar,
                          remoteName: remoteSession.userName, remoteAvatar: remoteSession.avatar}
        try {
            verify(session.setUserName("Bea")); verify(session.setAvatar("mossling"))
            verify(remoteSession.setUserName("Cedar")); verify(remoteSession.setAvatar("courier"))
            verify(fixtures.startHost()); verify(channel.decide(remoteChannel.ownId, true))
            verify(channel.joinSaved(channel.ownId))
            verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.joined && remoteChannel.joined && channel.chatReady && remoteChannel.chatReady })
            verify(remoteChannel.gameAction("start", {id: "", round: 0}))
            tryVerify(function() { return !!remoteChannel.currentGame.id })
            const id = remoteChannel.currentGame.id
            verify(channel.gameAction("join", {id: id, round: 0}))
            const pane = findChild(view, "gamePane")
            tryVerify(function() { return pane.visible && pane.players.length === 2 })
            compare(visualChild(pane.contentItem, "gameAvatar_1").name, "Bea")
            compare(visualChild(pane.contentItem, "gameAvatar_1").avatar, "mossling")
            view.leaveHost()
            const dialog = findChild(pane, "gameDepartureConfirmation")
            tryCompare(dialog, "opened", true)
            verify(fixtures.pressAccessible(dialog.standardButton(Dialog.Ok)))
            tryCompare(channel, "joined", false)
            // Leaving voice returns to the home conversation automatically.
            tryCompare(findChild(view, "conversation"), "visible", true)
            compare(channel.chatHostId,channel.ownId)
            verify(waitForPolish(view))
            if(findChild(view,"panelChat").checked) mouseClick(findChild(view,"panelChat"))
            const result = findChild(pane, "gameResult")
            tryCompare(result, "visible", true)
            view.update(); verify(waitForRendering(result))
            const pending = [result], portraits = []
            while (pending.length) {
                const item = pending.pop()
                if (item.avatar !== undefined && item.identity !== undefined) portraits.push(item)
                for (const child of item.children || []) pending.push(child)
            }
            compare(portraits.length, 2)
            for (const portrait of portraits) {
                const own = portrait.identity === channel.ownId
                compare(portrait.name, own ? "Bea" : "Cedar", "Roster removal must not replace a result's player")
                compare(portrait.avatar, own ? "mossling" : "courier")
            }
        } finally {
            session.setUserName(previous.name); session.setAvatar(previous.avatar)
            remoteSession.setUserName(previous.remoteName); remoteSession.setAvatar(previous.remoteAvatar)
        }
    }

    function test_gamePromptsStayWithTheirMatch() {
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryCompare(channel, "chatReady", true)
        const pane = findChild(view, "gamePane")
        for (const prompt of ["gameComputerConfirmation", "gameDepartureConfirmation"]) {
            verify(channel.gameAction("start", {id: "", round: 0}))
            tryVerify(function() { return pane.game.id && pane.visible })
            const oldId = channel.currentGame.id, oldRound = channel.currentGame.round
            const action = prompt === "gameComputerConfirmation" ? "gameAddComputer" : "gameLeave"
            verify(fixtures.pressAccessible(visualChild(pane.contentItem, action)))
            const dialog = findChild(pane, prompt)
            tryCompare(dialog, "opened", true)
            // A second controller or host event can finish an activity while a prompt is open.
            verify(channel.gameAction("leave", {id: oldId, round: oldRound}))
            tryCompare(channel, "canStartGame", true)
            verify(channel.gameAction("start", {id: "", round: 0}))
            tryVerify(function() { return pane.game.id && pane.game.id !== oldId })
            tryCompare(dialog, "opened", false)
            compare(channel.currentGame.players.length, 1)
            compare(channel.currentGame.phase, "waiting")
            pane.close()
            const leave = findChild(pane, "gameDepartureConfirmation")
            tryCompare(leave, "opened", true)
            verify(fixtures.pressAccessible(leave.standardButton(Dialog.Ok)))
            tryVerify(function() { return !channel.currentGame.id })
        }
    }

    Component { id: echoPanel; EchoPuzzle { width:280; height:238 } }
    function test_arcadeEchoSwitchesAndScalesSubmitOnlySolvedBoards_data() {
        return [{tag:"memory",panel:[3,2,1,3,1],presses:[2,1,3,1],animate:true},
                {tag:"memoryStill",panel:[3,1,2,0,3],presses:[1,2,0,3]},
                {tag:"lamps",panel:[4,0,1,0,1],presses:[1,3]},
                {tag:"balance",panel:[5,5,2,6,3],presses:[0,3]}]
    }
    function test_arcadeEchoSwitchesAndScalesSubmitOnlySolvedBoards(row) {
        const panel=createTemporaryObject(echoPanel,view.contentItem,
            {panel:row.panel,seed:42,mine:false,motion:!!row.animate})
        verify(panel && waitForPolish(view))
        const tile=i=>visualChild(panel,"echoTile_"+i)
        const submissions=[]
        panel.solved.connect(v=>submissions.push(v.slice()))
        verify(!tile(0).enabled)
        panel.mine=true
        function tap(i) {
            const control=tile(i)
            verify(control.enabled && control.visible && control.width>=40 && control.height>=40)
            verify(control.Accessible.name.length>6)
            mouseClick(control)
        }
        if(row.animate) {
            tryVerify(()=>tile(0).enabled)
            mouseClick(visualChild(panel,"echoRepeat"))
            verify(!tile(0).enabled)
            tryVerify(()=>tile(0).enabled)
        }
        tap(0)
        if(row.panel[0]!==3) tap(0)
        if(row.animate) {
            verify(!tile(0).enabled)
            tryVerify(()=>tile(0).enabled)
        }
        compare(submissions.length,0)
        for(const i of row.presses) tap(i)
        tryCompare(submissions,"length",1)
        compare(submissions[0], row.panel[0]===5?[1,0,0,1]:row.panel.slice(1))
        verify(!tile(0).enabled)
    }

    function test_echoExpeditionKeepsThePartyAndConsequencesReadable_data() {
        return [{tag:"crew", seats:4}, {tag:"costs", seats:1}, {tag:"arrival", seats:1}, {tag:"reduced", seats:1},
                {tag:"exhaustion", seats:1}]
    }

    function test_echoExpeditionKeepsThePartyAndConsequencesReadable(row) {
        const mobile = Qt.platform.os==="ios" || Qt.platform.os==="android"
        if (!mobile) resizeGameWindow(320,568)
        verify(session.setLanguage("de"))
        systemAppearance.reducedMotion = row.tag==="reduced"
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"echo",capacity:row.seats,teams:1}))
        const pane=findChild(view,"gamePane")
        const item=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(waitForPolish(view))
        mouseClick(item("arcadeLaunch"))
        tryVerify(()=>pane.game.phase==="playing" && !!item("echoSite_0"))
        verify(waitForPolish(view))
        const role=i=>item("echoRole_"+i), pin=i=>item("echoSite_"+i)
        const actor=i=>item("arcadeAvatar_"+i)
        const bounds=a=>a.mapToItem(view.contentItem, Qt.rect(0,0,a.width,a.height))
        const center=r=>Qt.point(r.x+r.width/2,r.y+r.height/2)
        if (row.tag==="crew" || row.tag==="costs") {
            if (row.tag==="crew") {
                tryVerify(()=>role(0)?.visible && role(0).enabled)
                verify(waitForFrame(role(0)))
                mouseClick(role(0))
                tryVerify(()=>role(0).Accessible.checked && visualChild(pin(pane.game.data.target),"echoAtRisk")?.visible,
                          5000, "Picking the guard must show the threat before sending chat")
                verify(channel.sendChat("Take cover"))
                tryCompare(channel, "chatPending", false)
                verify(role(0).Accessible.checked, "Chat must not reset the guard or dismiss the warning")
            }
            for (const [w,h] of mobile ? [[view.width,view.height]] : [[320,568],[360,525],[640,360],[390,760],[1280,780]]) {
                if (!mobile) resizeGameWindow(w,h)
                verify(waitForPolish(view))
                for (let k=0;k<4;k++) {
                    const button=role(k)
                    for (const line of button.contentItem.children) {
                        const rect=line.mapToItem(button,Qt.rect(0,0,line.width,line.height))
                        verify(rect.y>=0 && rect.y+rect.height<=button.height+1 && !line.truncated &&
                               line.contentWidth<=button.width+1,
                               "Role label outside its button at "+w+"×"+h+": "+line.text)
                    }
                }
                if (row.tag==="crew") {
                    const threatened=pin(pane.game.data.target)
                    const alert=visualChild(threatened,"echoAtRisk")
                    verify(alert?.visible,"The site at risk needs a warning even at the top edge")
                    const r=bounds(alert)
                    verify(r.y>=0 && r.y+r.height<=view.height)
                    for (let i=0;i<4;i++) {
                        tryVerify(()=>actor(i)?.headReady,2000,"The expedition needs four loaded faces")
                        for (let j=i+1;j<4;j++)
                            verify(separateTargets(bounds(actor(i)),bounds(actor(j))),"Explorer portraits overlap at "+w+"×"+h)
                        for (let k=0;k<4;k++)
                            verify(separateTargets(bounds(actor(i)),bounds(pin(k))),"A destination covers an explorer at "+w+"×"+h)
                    }
                } else {
                    for (let i=0;i<4;i++) {
                        mouseClick(role(i))
                        verify(waitForPolish(view))
                        for(let k=0;k<4;k++) {
                            const button=pin(k)
                            verify(button.visible && button.enabled)
                            const lines=button.contentItem.children.filter(t=>t.visible && typeof t.truncated==="boolean")
                            verify(lines.length>=2)
                            for (const line of lines)
                                verify(!line.truncated,"Forecast clipped at "+w+"×"+h+" "+line.text)
                            verify(lines.some(l=>l.text.includes("▣")),"Show cost on every available site")
                        }
                    }
                }
                if(imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/echo-"+row.tag+"-"+w+".png"))
                }
            }
            if (row.tag==="crew") {
                mouseClick(role(1))
                tryVerify(()=>!visualChild(pin(pane.game.data.target),"echoAtRisk")?.visible)
            } else {
                if (!mobile) resizeGameWindow(360,525)
                mouseClick(role(0))
                mouseClick(pin(0))
                tryVerify(()=>pane.game.data.clues.length===1)
                mouseClick(role(1))
                verify(waitForPolish(view))
                for (const line of pin(1).contentItem.children)
                    verify(!line.truncated,"Supplies and the scout bonus must both fit "+line.text)
            }
            return
        }
        if (row.tag==="exhaustion") {
            // At least four damage at the first archive, one at the depot,
            // then at least two at the next archive and one at an open site.
            const visit=(who,where)=>{
                mouseClick(role(who))
                verify(pin(where).enabled)
                const health=pane.game.data.hp+pane.game.data.moves[where][who]
                mouseClick(pin(where))
                if (item("echoSolo")?.visible) mouseClick(item("echoSolo"))
                tryVerify(()=>pane.game.data.hp===health)
                verify(item("echoSuit_0").moving && !item("echoVisitOutcome").visible,"Including the final trip")
                tryVerify(()=>item("echoVisitOutcome")?.opacity>.5 && item("echoVisitOutcome").visible,1500)
            }
            visit(3,0)
            visit(2,1)
            if (pane.game.data.hp>0) {
                mouseClick(item("echoNext"))
                tryVerify(()=>pane.game.data.sector===2)
                visit(3,0)
                if (pane.game.data.hp>0) visit(2,pin(1).visible?1:3)
            }
            compare(pane.game.phase,"finished")
            verify(item("echoVisitOutcome").text.endsWith("→  0"))
            verify(!item("echoTurn_0").visible,"Do not signal another turn at zero health")
            for (let k=0;k<4;k++) verify(!pin(k).visible,"No more destinations after defeat")
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/echo-exhaustion.png"))
            tryVerify(()=>item("arcadeStat_0_4")?.visible)
            return
        }
        mouseClick(role(3))
        const suit=item("echoSuit_0")
        verify(suit && suit.visible,"Each explorer needs a body at the marker")
        const origin=center(bounds(actor(0)))
        gameFeedback.target=pane;gameFeedback.clear()
        try {
            mouseClick(pin(0))
            tryVerify(()=>pane.game.data.clues.length===1)
            const contact=()=>gameFeedback.signalArguments.filter(a=>a[0]==="game-trap" || a[0]==="piece-core")
            const message=item("echoVisitOutcome")
            const effect=item("echoImpact")
            verify(!message.visible && contact().length===0,"No outcome before the party moves")
            tryVerify(()=>suit.frame>=1 && suit.frame<=8 && Math.hypot(center(bounds(actor(0))).x-origin.x,
                center(bounds(actor(0))).y-origin.y)>4,750,"Travel needs a visible stride")
            const pose=suit.frame
            tryVerify(()=>suit.frame>=1 && suit.frame<=8 && suit.frame!==pose,450)
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/echo-walk-"+row.tag+".png"))
            tryVerify(()=>contact().length===1 && message.visible && message.opacity>.5,1100)
            const destination=center(bounds(effect)), portrait=bounds(actor(0))
            const body=bounds(suit)
            verify(Math.abs(center(portrait).x-destination.x)<2 && Math.abs(body.y+body.height*.86-destination.y)<2,
                   "The contact and sound must follow the person all the way to the site")
            verify(separateTargets(bounds(message),portrait),"Outcome must not cover the face")
            compare(message.text.includes("⌕"),true)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/echo-"+row.tag+".png"))
            }
            if (!mobile) resizeGameWindow(540,730)
            tryVerify(()=>!message.visible,2200)
            compare(contact().length,1,"Do not replay contact after resizing")
        } finally { gameFeedback.target=null }
    }

    function test_arcadeEchoEncounterAndTwoSectorSupport() {
        verify(session.setLanguage("de"))
        if (Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
            view.width=360
            view.height=525
        }
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"echo",capacity:1,teams:1}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        function press(name) {
            const item=visualChild(pane.contentItem,name)
            verify(item && item.visible && item.enabled,name)
            verify(waitForPolish(view))
            verify(fixtures.pressAccessible(item))
        }
        press("arcadeLaunch")
        tryVerify(()=>pane.game.phase==="playing")
        const encounter=pane.game.data.encounter
        press("echoRole_1")
        const supplies=visualChild(pane.contentItem,"echoSite_1")
        const camp=visualChild(pane.contentItem,"echoSite_2")
        verify(supplies.Accessible.name.includes("→▣×2"),supplies.Accessible.name)
        verify(!camp.Accessible.name.includes("×2"),camp.Accessible.name)
        const portrait=visualChild(pane.contentItem,"echoVisitor_"+encounter.site)
        verify(portrait.visible && waitForPolish(view))
        mouseClick(portrait)
        tryVerify(()=>visualChild(pane.contentItem,"echoClose").visible)
        press("echoClose")
        compare(pane.game.data.food,6)
        press("echoSite_"+encounter.site)
        const help=visualChild(pane.contentItem,"echoHelp")
        verify(waitForPolish(view))
        const corner=help.mapToItem(view.contentItem,help.width,help.height)
        verify(corner.x<=view.width && corner.y<=view.height && help.width>=84)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-meeting.png"))
        }
        press("echoHelp")
        const companion="echoSupport_"+encounter.kind
        tryVerify(()=>pane.game.data.support[encounter.kind]===3)
        verify(visualChild(pane.contentItem,companion).visible)
        const effect=visualChild(pane.contentItem,"echoImpact")
        const result=visualChild(pane.contentItem,"echoVisitOutcome")
        tryVerify(()=>!!result?.visible && result.opacity>.5,1100,"The outcome stays readable on arrival")
        verify(result.y>=0 && result.y+result.height<=result.parent.height && !result.truncated)
        const box=item=>item.mapToItem(view.contentItem,Qt.rect(0,0,item.width,item.height))
        verify(separateTargets(box(result),box(effect)))
        for (let i=0;i<4;i++) {
            const pin=visualChild(pane.contentItem,"echoSite_"+i)
            if (pin.visible) verify(separateTargets(box(result),box(pin)))
        }
        compare(pane.game.data.food,encounter.site===1?6:4)
        press("echoRole_0")
        press("echoSite_0")
        tryVerify(()=>pane.game.data.clues.length===1)
        press("echoHome")
        tryVerify(()=>pane.game.data.stage==="bunker")
        press("echoBuild_2")
        tryVerify(()=>pane.game.data.rooms[0]===2)
        press("echoGear_1")
        tryVerify(()=>pane.game.data.gear[0]===1)
        if(imageDirectory.length) {
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-bunker-small.png"))
        }
        const route=visualChild(pane.contentItem,"echoRoute_0")
        const contact=pane.game.data.contacts[0]
        verify(route.Accessible.name.includes(" · "))
        verify(visualChild(pane.contentItem,"echoContact_0").visible)
        press("echoRoute_0")
        tryVerify(()=>pane.game.data.support[encounter.kind]===2)
        compare(pane.game.data.encounter.kind,contact)
        const arrival=visualChild(pane.contentItem,"echoArrival_"+encounter.kind)
        verify(arrival && arrival.visible,"Show which earlier choice grants this sector's support")
        tryVerify(()=>[0,1,2,3].some(i=>{
            const site=visualChild(pane.contentItem,"echoSite_"+i)
            return site?.visible && site.Accessible.name.includes(visualChild(pane.contentItem,companion).Accessible.name.split(" · ")[0])
        }),2000,"The returning companion should be shown at the affected site")
        compare(pane.game.data.need,encounter.kind===2?0:1)
        verify(pane.game.data.strength<=2)
        if(imageDirectory.length) {
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-companion.png"))
        }
        verify(pane.act("leave"))
        tryVerify(()=>!pane.playing)
        pane.finishClose()
    }

    function test_arcadeEchoSoloReturnsWithThreeCluesAndReplays_data() {
        return [{tag:"phone",compact:false},{tag:"short",compact:true},
                {tag:"crew",compact:false,crew:4},{tag:"duo",compact:false,crew:2},{tag:"miss",compact:true,miss:true}]
    }
    function test_arcadeEchoSoloReturnsWithThreeCluesAndReplays(size) {
        verify(session.setLanguage("de"))
        if (Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
            view.width=size.compact?360:390
            view.height=size.compact?525:760
        }
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"echo",capacity:size.crew?4:1,teams:1}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        const id=pane.game.id
        function press(name) {
            const item=visualChild(pane.contentItem,name)
            verify(item && item.visible && item.enabled,name)
            verify(waitForPolish(view))
            verify(fixtures.pressAccessible(item))
            if(name.startsWith("echoSite_") && visualChild(pane.contentItem,"echoSolo")?.visible)
                press("echoSolo")
        }
        verify(visualChild(pane.contentItem,"echoBriefing").visible)
        if(imageDirectory.length && size.crew) {
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-lobby.png"))
        }
        for(let i=3;size.crew && i>=size.crew;--i) {
            press("arcadeShrink")
            tryVerify(()=>pane.game.capacity===i)
            compare(pane.game.teams,1)
        }
        gameFeedback.target=pane
        gameFeedback.clear()
        press("arcadeLaunch")
        tryVerify(()=>pane.game.phase==="playing")
        tryVerify(()=>visualChild(pane.contentItem,"echoMission")?.text.length>3)
        verify(visualChild(pane.contentItem,"echoNextAction").text.includes("Archiv"))
        if(size.crew) {
            for(let step=0;step<40;++step) {
                tryVerify(()=>pane.game.data.turn===0,6500)
                const state=pane.game.data
                if(state.stage==="puzzle") break
                const before=pane.game.round
                if(state.stage==="bunker") {
                    if(!state.rooms.length && state.saved+state.supplies>0) press("echoBuild_1")
                    else press("echoRoute_"+(state.hp<6?1:0))
                } else if(state.missionSeat===-1 && state.mission!==3 && state.last.site<0) {
                    const site=[3,2,1][state.mission]
                    press(state.mission===1?"echoRole_2":"echoRole_1")
                    press("echoSite_"+site)
                } else if(state.sites[0].used || state.focus<0 || state.clues.length===3) {
                    press("echoHome")
                } else {
                    press("echoRole_"+state.role)
                    press("echoSite_"+state.focus)
                }
                tryVerify(()=>pane.game.round!==before)
            }
        } else {
            for(let i=1;i<=3;i++) {
                tryVerify(()=>pane.game.data.stage==="field" && pane.game.data.sector===i)
                compare(pane.game.data.need,i-1)
                if (i===1) {
                    press("echoRole_1")
                    press("echoSite_3")
                    tryVerify(()=>pane.game.data.rescued===1)
                    tryVerify(()=>visualChild(pane.contentItem,"echoCover")?.visible)
                    if(imageDirectory.length) {
                        const avatar=visualChild(pane.contentItem,"arcadeAvatar_0")
                        const cover=visualChild(pane.contentItem,"echoCover")
                        const suit=visualChild(avatar,"echoSuit_0")
                        tryVerify(()=>Math.abs(avatar.x+avatar.width/2-cover.x-cover.width/2)<1 &&
                                      Math.abs(avatar.y+suit.y+suit.height*.86-cover.y-cover.height/2)<2)
                        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
                        verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-sos.png"))
                    }
                    press("echoRole_0")
                }
                for(let step=0;step<i-1;step++) {
                    const state=pane.game.data
                    verify(!visualChild(pane.contentItem,"echoSite_0").enabled)
                    const pin=visualChild(pane.contentItem,"echoSite_"+state.focus)
                    verify(state.sites[state.focus].relay && pin.enabled)
                    verify(pin.Accessible.name.includes("ϟ"))
                    if(imageDirectory.length && step===0) {
                        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                        verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-relay-"+i+".png"))
                    }
                    press(pin.objectName)
                    tryVerify(()=>pane.game.data.need===i-2-step)
                }
                press("echoSite_0")
                tryVerify(()=>pane.game.data.clues.length===i)
                press("echoHome")
                tryVerify(()=>pane.game.data.saved===i)
                verify(!visualChild(pane.contentItem,"echoImpact").visible)
                if(i<3) {
                    compare(pane.game.data.stage,"bunker")
                    const goal=visualChild(pane.contentItem,"echoBonus")
                    verify(goal && goal.visible && goal.text.includes("/"))
                    verify(goal.paintedWidth<=goal.width+1)
                    verify(visualChild(pane.contentItem,"echoTurn_0").visible)
                    verify(visualChild(pane.contentItem,"arcadeLandscape").indoors,"The bunker stays sheltered from weather")
                    const both=pane.game.data.routes
                    compare(both.length,2)
                    verify(both[0]!==both[1])
                    press("echoBuild_"+(i-1))
                    tryVerify(()=>pane.game.data.rooms.length===i)
                    verify(!visualChild(pane.contentItem,"echoBuild_2").enabled)
                    press("echoGear_"+(i+1))
                    tryVerify(()=>pane.game.data.gear[0]===i+1)
                    if(imageDirectory.length) {
                        wait(650)
                        verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-bunker-"+i+".png"))
                    }
                    press("echoRoute_"+(i-1))
                    tryVerify(()=>pane.game.data.seed%4===both[i-1])
                }
            }
            // The archive can be complete before the expedition's actual objective.
            if(pane.game.data.missionSeat===-1) {
                compare(pane.game.data.stage,"bunker")
                const medic=pane.game.data.mission===1
                verify(medic || pane.game.data.mission===2)
                press("echoRoute_1")
                tryVerify(()=>pane.game.data.stage==="field")
                verify(!visualChild(pane.contentItem,"echoSite_0").visible)
                press(medic?"echoRole_2":"echoRole_1")
                press(medic?"echoSite_2":"echoSite_1")
                tryVerify(()=>pane.game.data.missionSeat>=0 || pane.game.data.items.length>0)
                press("echoHome")
            }
        }
        tryVerify(()=>pane.game.data.stage==="puzzle")
        verify(pane.game.data.missionSeat>=0)
        const panel=pane.game.data.panel
        tryVerify(()=>visualChild(pane.contentItem,"echoTile_0")?.visible)
        verify(waitForPolish(view))
        const corner=visualChild(pane.contentItem,"echoTile_"+(panel[0]===2?15:3))
        const end=corner.mapToItem(view.contentItem,corner.width,corner.height)
        verify(end.x<=view.width && end.y<=view.height && corner.width>=38)
        if(imageDirectory.length) {
            // Capture the bars and the scale after their entrance animations.
            if(panel[0]===1 || panel[0]===5) wait(260)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-puzzle-"+panel[0]+"-"+size.tag+".png"))
        }
        if(panel[0]===3) tryVerify(()=>visualChild(pane.contentItem,"echoTile_0").enabled)
        const weights=panel.slice(1)
        const heavy=Math.max(...weights)
        const needsPair=weights.reduce((a,b)=>a+b,0)>2*heavy
        for(let i=0;i<4;i++) {
            if(panel[0]===5) {
                if(weights[i]===heavy || (needsPair && weights[i]===Math.min(...weights))) press("echoTile_"+i)
            } else if(panel[0]===4) {
                if(panel[i+1]) press("echoTile_"+i)
            } else if(panel[0]===3) {
                press("echoTile_"+panel[i+1])
            } else if(panel[0]===2) {
                press("echoTile_"+(panel[i+1]*4+i))
            } else {
                const tile=visualChild(pane.contentItem,"echoTile_"+i)
                for(let n=0;n<4 && !tile.Accessible.checked;n++) press(tile.objectName)
                verify(tile.Accessible.checked)
            }
        }
        tryVerify(()=>pane.game.data.stage==="final")
        tryVerify(()=>visualChild(pane.contentItem,"echoTurn_0")?.visible)
        verify(waitForPolish(view))
        const last=visualChild(pane.contentItem,"echoFinal_2")
        // The footer is inside the window but outside the clipped playfield.
        for (let p=last.parent;p;p=p.parent) {
            if (!p.clip) continue
            const bottom=last.mapToItem(p,last.width,last.height)
            verify(bottom.y<=p.height+1 && bottom.x<=p.width+1,
                   "Last ending falls outside the playfield at "+bottom.y+" of "+p.height)
        }
        if(imageDirectory.length) {
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-finale-"+size.tag+".png"))
        }
        const data=pane.game.data
        const sources=data.clues.map(c=>Math.floor(c/3))
        const answer=data.choices.findIndex(k=>sources.filter(s=>s===k).length===2)
        verify(answer>=0)
        const choice=size.miss?(answer+1)%3:answer
        mouseClick(visualChild(pane.contentItem,"echoFinal_"+choice))
        tryVerify(()=>pane.game.phase==="finished")
        const decision=visualChild(pane.contentItem,"echoFinal_"+choice)
        verify(decision?.visible && !decision.enabled,"Keep the chosen ending on screen until the scoreboard")
        verify(decision.text.includes(size.miss ? "×" : "✓"),"Use a symbol as well as color for the verdict")
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/echo-outcome-"+(size.miss?"loss":"win")+".png"))
        }
        compare(pane.game.winner,size.miss?"":channel.ownId)
        tryVerify(()=>!!visualChild(pane.contentItem,"arcadeStat_0_4"))
        compare(pane.game.data.results.length,size.crew || 1)
        compare(gameFeedback.signalArguments.filter(args=>["game-triumph","game-end","game-draw"].includes(args[0])).map(args=>args[0]),
                [size.miss?"game-end":"game-triumph"])
        gameFeedback.target=null
        compare(pane.game.data.results.reduce((n,r)=>n+r[0],0),3)
        compare(pane.game.data.results.reduce((n,r)=>n+r[3],0),size.crew?2:3)
        for(let seat=0;seat<pane.game.players.length;seat++) {
            const scores=[pane.game.players[seat].score,...pane.game.data.results[seat]]
            const name=visualChild(pane.contentItem,"arcadeName_"+seat)
            verify(name.visible)
            const center=name.mapToItem(pane.contentItem,0,name.height/2).y
            for(let i=0;i<5;i++) {
                const cell=visualChild(pane.contentItem,"arcadeStat_"+seat+"_"+i)
                verify(cell.visible && cell.text.endsWith(String(scores[i])))
                const values=pane.game.players.map((p,s)=>i===0?p.score:pane.game.data.results[s][i-1])
                const awarded=scores[i]===Math.max(...values) && scores[i]!==Math.min(...values)
                const star=visualChild(cell,"arcadeStar")
                compare(!!star && star.visible,awarded,"Star for a leading result in column "+i)
                verify(cell.Accessible.name.length>1)
                const cellCenter=cell.mapToItem(pane.contentItem,0,cell.height/2).y
                verify(Math.abs(center-cellCenter)<3,"Name and all scores share one table row")
            }
        }
        const outcome=visualChild(pane.contentItem,"echoOutcome")
        verify(outcome.visible && outcome.text.length>10)
        if(size.miss) verify(outcome.text.includes("× ") && outcome.text.includes("✓ "),
                             "The team can compare its choice with the correct one")
        else {
            const result=pane.game.data
            const earned=[result.rescued>=3, result.hp===8, result.supplies>=2, result.rooms.length===2]
            verify(outcome.text.includes(earned[result.mission]?"★":"☆"))
        }
        const ranking=visualChild(pane.contentItem,"arcadeResultsTable")
        tryCompare(visualChild(pane.contentItem,"arcadeResults").parent,"opacity",1)
        verify(ranking.contentWidth<=ranking.width+1)
        if(imageDirectory.length) {
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-"+(size.miss?"defeat":"win")+"-"+size.tag+".png"))
        }
        press("arcadeRematch")
        tryVerify(()=>pane.game.phase==="waiting" && pane.game.id!==id)
        compare(pane.game.rematchOf,id)
        press("arcadeLaunch")
        tryVerify(()=>pane.game.phase==="playing")
        compare(pane.game.data.rooms.length,0)
        compare(pane.game.data.gear[0],0)
        verify(pane.game.data.support.every(n=>n===0))
        verify(pane.act("leave"))
        tryVerify(()=>!pane.playing)
        pane.finishClose()
    }
    function roadCells(state) {
        const roads=new Array(state.width*state.width).fill(false)
        for (const route of state.paths) for (const cell of route) roads[cell]=true
        return roads
    }
    function test_forestWarningReturnsToTheCriticalApproachWithoutCasting() {
        resizeGameWindow(390,760)
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:1,teams:1}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>child("forestCard_0")?.visible)
        verify(fixtures.pressAccessible(child("forestCard_0")))
        const camera=child("arcadeViewport_forest"),star=child("forestStar")
        tryVerify(()=>pane.game.data.phase==="fight")
        if(camera.enlarged) verify(fixtures.pressAccessible(child("arcadeZoom")))
        tryVerify(()=>!camera.enlarged)
        for(let i=0;i<5;++i) mouseWheel(camera,18,18,0,360)
        const onScreen=()=>{
            const p=star.mapToItem(camera,star.width/2,star.height/2)
            return p.x>0 && p.x<camera.width && p.y>0 && p.y<camera.height
        }
        tryVerify(()=>!onScreen())
        const contacts=()=>[0,1,2,3].map(i=>child("forestContact_"+i)).filter(item=>item?.visible)
        tryVerify(()=>contacts().length>0)
        const warning=()=>contacts().find(c=>c.text?.includes("!"))
        tryVerify(()=>!!warning(),16000,"An urgent approach needs more than a count at the edge")
        const notice=warning(),zoom=camera.zoom
        verify(notice.width>=44 && notice.height>=44 && notice.Accessible.name.length>0)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-alert.png"))
        }
        mouseClick(notice)
        tryVerify(()=>{
            const p=star.mapToItem(camera,star.width/2,star.height/2)
            return Math.abs(p.x-camera.width/2)<2 && Math.abs(p.y-camera.height/2)<2
        },1200)
        fuzzyCompare(camera.zoom,zoom,.001)
        compare(pane.game.data.skill[0],0)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-return.png"))
        }
    }

    function test_frontierSellingTheBarracksDoesNotReportAnAttack() {
        resizeGameWindow(840,740)
        const {host}=joinArcadeFromChat({game:"frontier",capacity:2,teams:2})
        verify(host.act("launch"))
        const child=name=>visualChild(host.contentItem,name)
        tryVerify(()=>!!child("frontierOverview")?.visible)
        const d=host.game.data, cell=d.home+2
        verify(host.act("play",{input:{op:"build",kind:1,cell}}))
        tryVerify(()=>host.game.data.sites.some(b=>b[0]===cell && !b[4]),12000)
        mouseClick(child("frontier_site_"+cell))
        tryVerify(()=>child("frontier_sell")?.enabled)
        verify(fixtures.pressAccessible(child("frontier_sell")))
        tryVerify(()=>!host.game.data.sites.some(b=>b[0]===cell))
        const alert=child("frontierMapAlert")
        verify(!!alert)
        verify(!alert.visible,"Selling an idle building during peace must not display an attack")
    }

    function test_frontierUnderAttackCanBeLocatedWithoutOrderingTheArmy() {
        resizeGameWindow(390,760)
        const {host,guest}=joinArcadeFromChat({game:"frontier",capacity:2,teams:2})
        verify(host.act("launch"))
        const child=name=>visualChild(host.contentItem,name)
        tryVerify(()=>!!child("frontierOverview")?.visible && guest.game.phase==="playing")
        const d=host.game.data, camera=child("arcadeViewport_frontier")
        const home=d.home
        const world=child("frontierWorld")
        const mini=child("frontierOverview")
        // Move the defenders six cells behind the castle so the two armies
        // cannot intercept each other before the first siege impact.
        const dx=home%d.w-Math.floor(d.w/2),dy=Math.floor(home/d.w)-Math.floor(d.w/2)
        const refuge=home+6*(Math.abs(dx)>=Math.abs(dy)?(dx>0?1:-1):(dy>0?d.w:-d.w))
        const homeVisible=()=>{
            const pos=world.mapToItem(camera,(home%d.w+.5)*world.width/d.w,
                                              (Math.floor(home/d.w)+.5)*world.height/d.map.length)
            return pos.x>0 && pos.x<camera.width && pos.y>0 && pos.y<camera.height
        }
        const move=(pane,cell)=>pane.act("play",{input:{op:"move",kind:0,id:0,cell}})
        verify(move(host,refuge))
        tryVerify(()=>host.game.data.units.some(u=>u[1]===0 && u[6]===refuge))
        mouseClick(mini,mini.width/2,mini.height/2)
        tryVerify(()=>!homeVisible())
        const zoom=camera.zoom
        verify(fixtures.pressAccessible(child("frontier_army")))
        tryVerify(()=>!!child("frontier_group_0")?.visible)
        verify(fixtures.pressAccessible(child("frontier_group_0")))
        tryVerify(()=>!!child("frontier_guard")?.visible)
        verify(move(guest,home))
        tryVerify(()=>child("frontierAlert")?.visible,33000)
        const alert=child("frontierAlert")
        verify(alert.Accessible.name.length>0 && alert.width>=44 && alert.height>=44)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/frontier-alert.png"))
        }
        mouseClick(alert)
        tryVerify(homeVisible,1100)
        fuzzyCompare(camera.zoom,zoom,.001)
        verify(!alert.visible)
        verify(child("frontier_guard")?.visible,"Camera navigation keeps the pending order")
    }

    function test_forestNeighbouringTowersKeepSeparateFootprintsUntilSold() {
        resizeGameWindow(390,760)
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:1,teams:1}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>child("forestCard_0")?.visible)
        const state=pane.game.data, n=state.width, road=roadCells(state)
        const camera=child("arcadeViewport_forest"), map=child("forestMap")
        const tile=map.width/n
        const first=road.findIndex((blocked,i)=>{
            if(blocked || i%n>=n-1 || road[i+1])return false
            const pt=map.mapToItem(camera,(Math.floor(i/n)+.5)*tile,(n-i%n-1)*tile)
            return pt.x>tile && pt.y>tile && pt.x<camera.width-tile && pt.y<camera.height-tile
        })
        verify(first>=0)
        const build=cell=>pane.act("play",{input:{op:"build",kind:"frost",cell}})
        const tower=cell=>child("forestTower_"+cell)
        verify(build(first))
        tryVerify(()=>tower(first)?.visible)
        const solo=tower(first).width
        verify(build(first+1))
        tryVerify(()=>tower(first+1)?.visible)
        verify(waitForFrame(view.contentItem))
        const a=tower(first), b=tower(first+1)
        verify(a.y+a.height<=b.y || b.y+b.height<=a.y,"Adjacent silhouettes must not cover the next tower")
        const next=pane.game.data.towers.find(t=>t.cell===first+1)
        verify(pane.act("play",{input:{op:"sell",id:next.id}}))
        tryVerify(()=>!tower(first+1))
        fuzzyCompare(a.width,solo,.1)
    }

    function test_forestUsesSpareHudSpaceBeforeTakingMapHeight() {
        resizeGameWindow(640,360)
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:12,teams:2}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>child("forestPreview_0")?.visible && child("forestPreparation")?.visible)
        verify(waitForPolish(view))
        const unit=child("forestPreview_0"),cost=child("forestPreparation")
        const location=unit.mapToItem(cost,unit.width,unit.height/2)
        verify(location.x<=0 && location.y>=0 && location.y<=cost.height,
               "First wave fits beside tower capacity, leaving the space below for the map")
    }
    function test_arcadeForestInvalidCellsAndSelectedTowerStats() {
        resizeGameWindow(390,760)
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:2,teams:2}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>child("forestCard_0")?.visible && pane.game.data.ready?.[1]===1)
        const map=child("forestMap"),camera=child("arcadeViewport_forest"),state=pane.game.data
        if(camera.enlarged)verify(fixtures.pressAccessible(child("arcadeZoom")))
        tryVerify(()=>!camera.enlarged)
        const side=state.width,roads=roadCells(state),center=Math.floor(side*side/2)
        const home=state.paths[0][0],enemy=state.paths[2][0]
        const dist=(a,b)=>(a%side-b%side)**2+(Math.floor(a/side)-Math.floor(b/side))**2
        const free=(cell)=>!roads[cell] && !state.towers.some(t=>t.cell===cell)
        const own=roads.findIndex((_,cell)=>free(cell) && dist(cell,home)<=16 && dist(cell,home)<dist(cell,enemy))
        const rival=roads.findIndex((_,cell)=>free(cell) && dist(cell,home)>dist(cell,enemy))
        verify(own>=0 && rival>=0)
        const tap=cell=>{
            const rotated=camera.height>camera.width
            const tile=map.width/side
            mouseClick(map,((rotated ? Math.floor(cell/side):cell%side)+.5)*tile,
                           ((rotated ? side-1-cell%side:Math.floor(cell/side))+.5)*tile)
        }
        tap(center)
        tryVerify(()=>child("forestInvalidCell")?.visible)
        verify(!child("forestBuild_frost")?.visible)
        tap(rival)
        tryVerify(()=>child("forestInvalidCell")?.visible && child("forestInvalidCell").cell===rival)
        verify(!child("forestBuild_frost")?.visible)
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/forest-invalid-cell.png"))
        const chosen=state.offers[0][1],kind=["frost","fire","bolt","wind"][Math.floor(chosen/6)]
        tap(own)
        tryVerify(()=>child("forestBuild_"+kind)?.enabled)
        verify(fixtures.pressAccessible(child("forestBuild_"+kind)))
        tryVerify(()=>pane.game.data.towers.some(t=>t.owner===0 && t.cell===own))
        tap(own)
        tryVerify(()=>child("forestTowerStats")?.visible)
        verify(child("forestTowerOwner")?.text.includes(pane.players[0].name))
        verify(child("forestOwnMark_"+own)?.visible)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-selected-tower.png"))
        }
        verify(fixtures.pressAccessible(child("forestCloseSelection")))
        const terrain=child("forestTerrain"),textureWidth=terrain.width
        verify(waitForFrame(view.contentItem));wait(150)
        let paints=0
        const painted=()=>paints++
        terrain.painted.connect(painted)
        try {
            resizeGameWindow(420,760)
            compare(terrain.width,textureWidth)
            compare(paints,0,"Resizing within the same orientation reuses the terrain texture")
        } finally {terrain.painted.disconnect(painted)}
        verify(!child("forestReady")?.visible,"The wave starts by choosing a card")
        verify(fixtures.pressAccessible(child("forestCard_0")))
        tryVerify(()=>pane.game.data.phase==="fight")
        if(camera.enlarged)verify(fixtures.pressAccessible(child("arcadeZoom")))
        tryVerify(()=>!camera.enlarged)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        tap(own)
        tryVerify(()=>child("forestTowerBonus_"+(chosen%6))?.visible)
        verify(child("forestTowerBonus_"+(chosen%6)).text.includes("×1"))
        if(chosen%6<=2)verify(child("forestStat_"+[0,2,1][chosen%6]).text.includes("+"))
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-selected-bonus.png"))
        }
        verify(fixtures.pressAccessible(child("forestCloseSelection")))
        const empty=roads.findIndex((_,cell)=>cell!==own && free(cell) && dist(cell,home)<dist(cell,enemy) && dist(cell,center)<25)
        verify(empty>=0)
        tap(empty)
        tryVerify(()=>child("forestInvalidCell")?.visible)
        verify(!child("forestBuild_frost")?.visible)
    }

    function test_arcadeForestRaidersTurnTowardTheTowerTheyHit() {
        resizeGameWindow(390,760)
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:1,teams:1}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("launch"))
        tryVerify(()=>!!visualChild(host.contentItem,"forestCard_0"))
        const data=host.game.data,w=data.width
        // At the first counterattack the scout is three cells inside its gate.
        // Wind cannot kill a ground scout before the contact.
        const cell=data.paths[0][3]
        const adjacent=roadCells(data).findIndex((road,i)=>!road && Math.abs(i%w-cell%w)<=1
                            && Math.abs(Math.floor(i/w)-Math.floor(cell/w))<=1)
        verify(adjacent>=0)
        verify(host.act("play",{input:{op:"build",kind:"wind",cell:adjacent}}))
        verify(host.act("play",{input:{op:"ready"}}))
        tryVerify(()=>host.game.data.mobs?.length>0)
        const marker=visualChild(host.contentItem,"forestWarning_"+host.game.data.mobs[0].id)
        const actor=marker.parent.children.find(item=>item instanceof ArcadeFigure)
        const tower=visualChild(host.contentItem,"forestTower_"+adjacent)
        tryVerify(()=>tower.hp<tower.maxHp,4000,"Ground scout hits the tower")
        const p=tower.mapToItem(actor,tower.width*.5,tower.height*.5)
        tryVerify(()=>actor.frame===11,500,"Show contact with the tower")
        verify(actor.aim.x*(p.x-actor.width*.5)+actor.aim.y*(p.y-actor.height*.5)>0)
        tryCompare(actor,"effectRunning",false,1000)
    }
    function test_arcadeForestTowerVolley_data() {
        return ["frost","fire","bolt","wind"].map(kind=>({tag:kind}))
    }
    function test_arcadeForestTowerVolley(data) {
        verify(session.setLanguage("de"))
        if (Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
            view.width=390; view.height=760
        }
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:1,teams:1}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("launch"))
        tryVerify(()=>!!visualChild(host.contentItem,"forestCard_0"))
        const width=host.game.data.width, center=Math.floor(width*width/2)
        // Two frost towers in range of the first gate always fire on the same tick.
        const cells=[center+width]
        if (data.tag==="frost") {
            cells.length=0
            const gate=host.game.data.paths[0][0]
            roadCells(host.game.data).forEach((road,cell)=>{
                const dx=cell%width-gate%width, dy=Math.floor(cell/width)-Math.floor(gate/width)
                if (!road && cells.length<2 && dx*dx+dy*dy<=10) cells.push(cell)
            })
            compare(cells.length,2)
        }
        for (const cell of cells) {
            verify(host.act("play",{input:{op:"build",kind:data.tag,cell:cell}}))
            tryVerify(()=>!!visualChild(host.contentItem,"forestTower_"+cell))
        }
        if(data.tag==="frost") {
            const turret=visualChild(host.contentItem,"forestTower_"+cells[0])
            mouseClick(turret,turret.width*.5,turret.height*.60)
            verify(waitForFrame(view.contentItem))
            const details=visualChild(host.contentItem,"forestTowerDetails")
            const reach=visualChild(host.contentItem,"forestRange")
            verify(details?.visible && reach.visible)
            const at=details.mapToItem(reach,0,0)
            verify(at.y+details.height<=0 || at.y>=reach.height || at.x+details.width<=0 || at.x>=reach.width,
                   "Keep the first gate and the tower’s full firing radius clear")
        }
        gameFeedback.target=host
        gameFeedback.clear()
        try {
            verify(host.act("play",{input:{op:"ready"}}))
            tryVerify(()=>host.game.data.phase==="fight")
            if (data.tag==="wind") {
                tryVerify(()=>host.game.data.phase==="build",18000)
                verify(!gameFeedback.signalArguments.some(args=>args[0]==="game-wind"), "Ground wave")
                verify(gameFeedback.signalArguments.some(args=>args[0]==="game-crystal"), "Crystal hit")
                verify(host.act("play",{input:{op:"ready"}}))
                gameFeedback.clear()
            }
            const shots=()=>gameFeedback.signalArguments.filter(args=>args[0]==="game-"+data.tag).length
            const effects=visualChild(host.contentItem,"forestProjectiles")
            const salvo=visualChild(host.contentItem,"forestSalvo")
            tryVerify(()=>salvo?.visible && effects?.visible,12000,"Show the launch before impact")
            if(data.tag==="frost")
                verify(visualChild(host.contentItem,"forestAim_"+cells[0])?.visible,
                       "Show the selected tower’s contact in a simultaneous volley")
            compare(shots(),0,"The impact sound must wait for the projectile")
            if (data.tag==="wind")
                verify(visualChild(host.contentItem,"forestLastHit")?.visible,"The bat stays visible until the gust lands")
            if (imageDirectory.length) {
                wait(140)
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/forest-"+data.tag+"-cast.png"))
            }
            tryVerify(()=>shots()>0,1500,data.tag)
            compare(shots(),1,"One sound for the entire volley")
            verify(effects.visible,"Keep the impact on screen when the sound arrives")
            if (data.tag==="frost") {
                verify(host.act("play",{input:{op:"ice"}}))
                tryVerify(()=>gameFeedback.signalArguments.some(args=>args[0]==="game-freeze"))
                compare(shots(),1,"An ice storm must not replay the volley")
            }
            if (data.tag==="frost") {
                const camera=visualChild(host.contentItem,"arcadeViewport_forest")
                camera.zoomAt(2,camera.width/2,camera.height/2)
                camera.centerAt(Qt.point(.8,.8))
                tryVerify(()=>effects.width<=Math.ceil(camera.width)+1 && effects.height<=Math.ceil(camera.height)+1,
                          1000,"The effect surface must stay within the visible area")
                verify(effects.x>0 || effects.y>0)
                camera.frame(false)
                tryCompare(effects,"x",0)
                tryCompare(effects,"y",0)
            }
            if (imageDirectory.length) {
                wait(120)
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/forest-"+data.tag+"-hit.png"))
            }
            if (data.tag==="wind") tryVerify(()=>!visualChild(host.contentItem,"forestLastHit")?.visible,600)
        } finally {
            gameFeedback.target=null
        }
    }
    function test_arcadeForestCrystalLosesLifeOnImpact() {
        verify(session.setLanguage("de"))
        if (Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
            view.width=390; view.height=760
        }
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:1,teams:1}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("launch"))
        tryVerify(()=>!!visualChild(host.contentItem,"forestCard_0"))
        const bar=visualChild(host.contentItem,"crystalHealth_0")
        verify(bar && bar.visible,"The team crystal shows its health before the first wave")
        const approach=i=>visualChild(host.contentItem,"forestApproach_"+i)
        const star=visualChild(host.contentItem,"forestStar")
        for (const i of [0,1]) {
            verify(approach(i)?.visible,"Both routes are marked near the star before building")
            const point=approach(i).mapToItem(view.contentItem,approach(i).width/2,approach(i).height/2)
            verify(point.x>0 && point.x<view.width && point.y>0 && point.y<view.height)
        }
        const offset=i=>approach(i).mapToItem(star,approach(i).width/2,approach(i).height/2)
        fuzzyCompare(offset(0).x+offset(1).x,star.width,1)
        fuzzyCompare(offset(0).y+offset(1).y,star.height,1)
        const fill=visualChild(bar,"crystalFill")
        compare(bar.value,12)
        verify(fill.width>0)
        const air=visualChild(host.contentItem,"forestAirPreview")
        verify(air && !air.visible)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"forestCard_0")))
        tryVerify(()=>host.game.data.phase==="fight" && !approach(0) && !approach(1))
        // One human, no towers. Warn for the incoming lane before the first hit.
        const danger=()=>visualChild(host.contentItem,"forestDanger_0")
        tryVerify(()=>danger()?.visible,16000)
        compare(host.game.data.lives[0],12)
        const full=fill.width
        tryVerify(()=>host.game.data.lives[0]<12,16000)
        const impact=()=>visualChild(host.contentItem,"crystalHit_0")
        tryVerify(()=>impact()?.visible)
        compare(impact().text,"−1")
        compare(bar.value,11)
        verify(!danger()?.visible,"A second warning must not cover the damage at the crystal")
        const loss=visualChild(host.contentItem,"forestLoss_0")
        verify(loss && loss.visible && loss.text==="−1","Lost lives stay visible beside the team even when zoomed in")
        const team=visualChild(host.contentItem,"forestTeam_0")
        const corner=loss.mapToItem(team,0,loss.height)
        verify(corner.y<=team.height,"Team damage must not cover the incoming lane")
        fuzzyCompare(fill.width,full*11/12,.1)
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/crystal-hit.png"))
        }
        // The next two attackers arrive less than a second apart.
        // Both views must show one running total for the whole burst.
        tryVerify(()=>host.game.data.lives[0]<=10 && bar.value===10,4000)
        tryVerify(()=>impact()?.visible && impact().text==="−2",1100)
        compare(loss.text,impact().text)
        compare(bar.value,10)
        let peak=0
        const world=impact().parent.parent.parent
        tryVerify(()=>{
            peak=Math.max(peak,world.children.filter(c=>c.visible && visualChild(c,"crystalHit_0")?.visible).length)
            return host.game.data.phase==="build"
        },9000)
        compare(peak,1,"Only one damage number per team may occupy the crystal")
        compare(host.game.data.lives[0],5)
        tryCompare(bar,"value",5,1200)
        tryVerify(()=>!impact(),2200)
        tryVerify(()=>!loss.visible,1800)
        verify(air.visible)
        compare(air.Accessible.name,"Luft 2")
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-air-preview.png"))
        }
        systemAppearance.reducedMotion=true
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"forestCard_0")))
        // The faster air unit arrives on its own. Its burst ends before the
        // four remaining hits, including when motion is reduced.
        tryCompare(bar,"value",4,16000)
        tryVerify(()=>impact()?.visible && impact().text==="−1")
        tryVerify(()=>!impact(),2300)
        tryVerify(()=>host.game.phase==="finished",16000)
        compare(host.game.data.lives[0],0)
        tryCompare(bar,"value",0,1200)
        verify(impact()?.visible)
        compare(impact().text,"−4")
        compare(loss.text,impact().text)
        compare(fill.width,0)
        tryVerify(()=>!!visualChild(host.contentItem,"arcadeResults"),2500)
        verify(!impact())
        systemAppearance.reducedMotion=false
        host.finishClose()
    }
    function showChatPanel(window) {
        const chat = findChild(window,"panelChat")
        tryCompare(chat,"visible",true)
        if (!chat.picked) {
            verify(waitForPolish(window))
            verify(waitForFrame(chat))
            mouseClick(chat)
            tryCompare(chat,"picked",true)
        }
    }
    function showTextChat(target) {
        const window = target || view
        window.chatExpanded = true
        tryVerify(()=>window.hasStudio)
        if(window.studioSelected) {
            showChatPanel(window)
            const expand = findChild(window,"expandTextChat")
            tryCompare(expand,"visible",true)
            verify(waitForPolish(window))
            verify(waitForFrame(expand))
            mouseClick(expand)
        }
        tryVerify(()=>!window.studioSelected)
    }
    function test_officeAccessShowsPendingBuildersAndRecentRemoval() {
        view.width=390;view.height=775
        verify(session.setLanguage("de"))
        openFreshOffice()
        const me=channel.ownId,id=remoteChannel.ownId
        const child=name=>visualChild(view.contentItem,name)
        verify(channel.decide(id,false))
        verify(remoteChannel.join(me,"127.0.0.1",channel.servicePort))
        tryVerify(()=>channel.requests.some(p=>p.id===id))
        tryVerify(()=>findChild(view,"requestQueue")?.visible)
        const portrait=findChild(findChild(view,"requestQueue"),"avatarCanvas")
        tryVerify(()=>portrait.isImageLoaded(portrait.atlas))
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/anfrage.png"))
        mouseClick(findChild(view,"requestQueue"))
        tryVerify(()=>child("accessAllow_"+me+"_"+id)?.visible)
        verify(waitForFrame(view.contentItem))
        mouseClick(child("accessAllow_"+me+"_"+id))
        tryVerify(()=>remoteChannel.chatReady && !!channel.office.people?.[id])
        mouseClick(child("accessFilter_all"))
        tryVerify(()=>child("memberRights_"+id)?.enabled)
        mouseClick(child("memberRights_"+id))
        const sheet=findChild(view,"memberPermissions")
        tryCompare(sheet,"opened",true)
        tryVerify(()=>visualChild(sheet.contentItem,"accessGrant_"+id)?.enabled)
        verify(waitForFrame(view.contentItem))
        mouseClick(visualChild(sheet.contentItem,"accessGrant_"+id))
        tryVerify(()=>remoteChannel.office.people?.[id]?.edit)
        sheet.close()
        tryCompare(sheet,"visible",false)
        mouseClick(child("accessFilter_builder"))
        tryVerify(()=>child("manageMember_"+id)?.visible)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/baurecht.png"))
        verify(channel.kick(id))
        tryVerify(()=>!remoteChannel.joined)
        mouseClick(child("accessFilter_kicked"))
        tryVerify(()=>child("accessList").count===1)
        verify(remoteChannel.join(me,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && child("accessList").count===0)
        tryVerify(()=>remoteChannel.office.people?.[id]?.edit)
        verify(channel.setBlocked(id,true))
        mouseClick(child("accessFilter_blocked"))
        tryVerify(()=>child("unblock_"+id)?.visible)
        verify(waitForFrame(view.contentItem))
        mouseClick(child("unblock_"+id))
        tryVerify(()=>!channel.blockedClients.length)
        verify(channel.decide(id,false))
    }

    function test_roomAccessKeepsPlaceWhenAnotherGuestArrives() {
        view.width=390;view.height=630
        openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        verify(channel.decide(remoteChannel.ownId,false))
        verify(fixtures.populateMembers(16))
        tryVerify(()=>channel.hostClients.length===17,25000)
        verify(waitForFrame(view.contentItem))
        mouseClick(findChild(openOfficeMenu(view),"officeAccess"))
        const list=child("accessList")
        tryCompare(list,"count",16)
        list.positionViewAtEnd()
        verify(waitForFrame(list))
        const before=list.contentY-list.originY
        verify(before>list.height/2)
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryCompare(list,"count",17)
        verify(waitForFrame(list))
        verify(list.contentY-list.originY>=before-1,"A request must not jump back to the top")
        child("accessSearch").text="Member 03"
        tryCompare(list,"count",1)
        tryVerify(()=>list.atYBeginning)
    }

    function test_officeAccessSearchOverOneHundredMembers() {
        view.width=1120;view.height=805
        verify(session.setLanguage("de"))
        openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        verify(fixtures.populateMembers(105))
        tryVerify(()=>Object.keys(channel.office.people||{}).length===106,110000)
        const positions=Object.values(channel.office.people).map(p=>p.x+","+p.y)
        compare(new Set(positions).size,106,"Fill free spots before sharing a cell")
        tryVerify(()=>channel.chatReady && view.studioSelected)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        mouseClick(findChild(openOfficeMenu(view),"officeAccess"))
        tryVerify(()=>child("accessList")?.count>=105)
        const list=child("accessList")
        tryVerify(()=>list.contentItem.children.length>5)
        verify(list.contentItem.children.length<50)
        if(imageDirectory.length) {
            tryVerify(()=>Array.from({length:10},(_,i)=>list.itemAtIndex(i)).every(row=>{
                const avatar=row && findChild(row,"avatarCanvas")
                return avatar && avatar.isImageLoaded(avatar.atlas)
            }))
            verify(waitForFrame(list))
            verify(fixtures.saveWindow(view,imageDirectory+"/zugriff.png"))
        }
        const rows=list.contentItem.children.length, before=Date.now()
        child("accessSearch").text="Member 106"
        tryCompare(list,"count",1)
        console.info("105 guests, list children",rows,"filter update (ms)",Date.now()-before)
        child("accessSearch").text="---"
        tryCompare(list,"count",0)
        child("accessSearch").clear()
        tryVerify(()=>list.count>=105)
    }

    function test_officeHudUsesActivePalette() {
        view.width=390;view.height=790
        const theme=session.theme, palette=session.palette
        try {
            openFreshOffice()
            const panel=visualChild(view.contentItem,"studioTools")
            for(const row of test_paletteTextContrast_data()) {
                verify(session.setTheme(row.mode))
                verify(session.setPalette(row.palette))
                tryCompare(Theme,"dark",row.mode==="dark")
                tryCompare(Theme,"paletteName",row.palette)
                tryCompare(panel,"color",Theme.surface)
                compare(panel.border.color,Theme.border)
                if(imageDirectory.length && row.tag==="dark-ocean") {
                    verify(waitForFrame(panel))
                    verify(fixtures.saveWindow(view,imageDirectory+"/ocean.png"))
                }
            }
        } finally {
            session.setPalette(palette)
            session.setTheme(theme)
        }
    }

    function test_addressVisibilityRequiresLocalOptIn() {
        verify(fixtures.startHost())
        const info=openOwnChannelInfo()
        const address=()=>visualChild(info.contentItem,"channelAddress")
        verify(fixtures.pressAccessible(findChild(info,"inviteEndpoints")))
        verify(fixtures.pressAccessible(findChild(info,"internetHelpToggle")))
        tryVerify(()=>!!visualChild(info.contentItem,"inviteCode")?.text)
        verify(!address()?.visible && !address()?.text)
        info.close()
        view.openSettings(0)
        const toggle=findChild(view,"showAddresses")
        verify(!!toggle && !toggle.checked)
        reveal(toggle)
        verify(fixtures.pressAccessible(toggle))
        tryCompare(session,"showAddresses",true)
        verify(!findChild(controllerView,"showAddresses").checked)
        openOwnChannelInfo()
        verify(fixtures.pressAccessible(findChild(info,"inviteEndpoints")))
        tryVerify(()=>!!address()?.visible && address().text.includes("127.0.0.1"))
        verify(fixtures.pressAccessible(findChild(info,"internetHelpToggle")))
        verify(session.setShowAddresses(false))
        tryVerify(()=>!address()?.visible && !address()?.text)
        verify(visualChild(info.contentItem,"inviteCode").text.startsWith("sq:"))
    }

    function openRoomBuilder() {
        const get=name=>visualChild(view.contentItem,name)
        if(!get("studio").build) {
            const hammer=get("studio_build")?.visible?get("studio_build"):get("panelBuild")
            verify(hammer?.visible && hammer.enabled)
            verify(waitForFrame(view.contentItem))
            mouseClick(hammer)
        }
        tryVerify(()=>!!get("studio_rooms")?.visible)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        mouseClick(get("studio_rooms"))
        tryCompare(get("studio"),"tool","rooms")
    }
    function openStudioRooms(target) {
        const window=target||view
        const menu=findChild(window,"studioRoomMenu")
        verify(fixtures.pressAccessible(findChild(window,"voiceConnection")))
        tryCompare(menu,"opened",true)
        verify(fixtures.pressAccessible(findChild(menu,"studioRoomSwitch")))
        tryCompare(visualChild(window.contentItem,"studio"),"tool","doors")
    }
    function openStudioMap(target) {
        const window=target||view
        openStudioRooms(window)
        const map=visualChild(window.contentItem,"studioMap")
        tryVerify(()=>!!map?.visible)
        verify(fixtures.pressAccessible(map))
        tryCompare(visualChild(window.contentItem,"studio"),"tool","map")
    }
    function test_leavingAnotherRoomReturnsToPrivateHome() {
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId,true))
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.openSavedChat(channel.ownId))
        tryCompare(view,"atHome",true)
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>!!remoteChannel.office.people?.[remoteChannel.ownId])
        tryVerify(()=>!!channel.office.people?.[remoteChannel.ownId])
        verify(!remoteChannel.office.people[channel.ownId],"A local preview is not a voice participant")
        verify(channel.join(remoteChannel.ownId,"127.0.0.1",remoteChannel.servicePort))
        tryVerify(()=>view.viewingVoice && view.studioSelected && channel.office.host===remoteChannel.ownId)
        const menu=openOfficeMenu(view)
        verify(fixtures.pressAccessible(findChild(menu,"studioRoomLeave")))
        tryVerify(()=>view.atHome && view.showChat && channel.chatReady)
        verify(!channel.joined)
        compare(channel.office.host,channel.ownId)
        verify(!remoteChannel.office.people[channel.ownId])
    }

    function test_homeOfficeWithoutVoice_data() {
        return [{tag:"phone",w:390},{tag:"desktop",w:1160}]
    }
    function test_homeOfficeWithoutVoice(row) {
        view.width=row.w;view.height=760
        verify(fixtures.startHost())
        verify(channel.setChannelName("Workshop"))
        verify(channel.initialize())
        tryCompare(channel,"chatReady",true)
        compare(channel.chatHostId,channel.ownId)
        const office=()=>visualChild(view.contentItem,"studio")
        tryVerify(()=>office()?.visible && view.studioSelected)
        verify(!channel.joined)
        const me=()=>visualChild(office(),"studioActor_"+channel.ownId)
        tryVerify(()=>me()?.member.name===session.userName)
        const portrait=()=>visualChild(me(),"avatarCanvas")
        const footer=findChild(view,"voiceConnection")
        compare(footer.text,"Workshop")
        verify(fixtures.pressAccessible(footer))
        const menu=findChild(view,"studioRoomMenu")
        tryCompare(menu,"opened",true)
        verify(!findChild(menu,"studioRoomLeave").visible)
        const join=findChild(menu,"studioRoomJoin")
        verify(join.visible && join.height>=44)
        verify(findChild(menu,"studioRoomInfo").height>=44)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/home-menu-"+row.tag+".png"))
        verify(fixtures.pressAccessible(join))
        tryVerify(()=>channel.joined && view.studioSelected)
        verify(fixtures.pressAccessible(footer))
        tryCompare(menu,"opened",true)
        const original=office()
        verify(fixtures.pressAccessible(findChild(menu,"studioRoomLeave")))
        tryVerify(()=>!channel.joined && view.studioSelected && office()?.visible)
        compare(office(),original,"Disconnecting voice keeps the scene alive")
        compare(channel.chatHostId,channel.ownId)
        tryCompare(menu,"visible",false)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        // The voice handshake can finish before the new profile picture decodes.
        // On the first frame, clothing and accessories must not appear on their own.
        const hasHead=()=>portrait()?.isImageLoaded(portrait().atlas)
        verify(me().opacity===0 || hasHead(),"Never draw a headless resident")
        tryVerify(()=>me().opacity===1 && hasHead())
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/home-"+row.tag+".png"))
    }

    function test_studioKeepsVoiceControlsInOneRow() {
        view.width=360;view.height=690
        const office=openFreshOffice()
        const leave=findChild(view,"leaveViewedChannel")
        const roster=findChild(view,"voiceMembers"), footer=findChild(view,"voiceActivity")
        verify(waitForPolish(view))
        verify(!footer.visible && !roster.visible)
        verify(!visualChild(office,"studioDoors"))
        verify(!visualChild(office,"officeAccess")?.visible)
        const base=office.zoom
        mouseWheel(office,office.width/2,office.height/2,0,120)
        tryVerify(()=>office.zoom>base)
        mouseWheel(office,office.width/2,office.height/2,0,-120)
        tryVerify(()=>Math.abs(office.zoom-base)<.001)
        verify(findChild(view,"voiceChannelName").visible)
        verify(fixtures.pressAccessible(findChild(view,"voiceConnection")))
        const menu=findChild(view,"studioRoomMenu")
        tryCompare(menu,"opened",true)
        verify(findChild(menu,"studioRoomLeave").visible)
        menu.close()
        showTextChat()
        tryCompare(footer,"visible",true)
        verify(roster.visible)
    }
    function test_whisperUsesRoomHistoryButKeepsItsOwnDraft() {
        view.width=390;view.height=790
        verify(fixtures.startHost());verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>channel.chatReady && remoteChannel.chatReady && view.hasStudio)
        view.chatExpanded=true
        const panel=findChild(view,"chatPanel"), draft=findChild(panel,"chatDraft")
        verify(waitForPolish(view))
        if (!draft.visible) mouseClick(findChild(view,"panelChat"))
        tryCompare(draft,"visible",true)
        const button=findChild(panel,"chatAudience")
        tryVerify(()=>panel.destinations.length===2)
        tryVerify(()=>button.visible && button.enabled)
        function target(index) {
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            const chooser=findChild(view,"chatRecipients")
            verify(!!chooser,"recipient sheet")
            mouseClick(button)
            tryVerify(()=>!!chooser?.opened)
            const item=()=>chooser.contentItem.itemAtIndex(index)
            tryVerify(()=>!!item()?.visible)
            mouseClick(item())
        }
        draft.text="Public"
        target(1)
        compare(draft.text,"")
        draft.text="Secret"
        mouseClick(findChild(view,"panelHosts"))
        tryVerify(()=>!draft.visible)
        mouseClick(findChild(view,"panelChat"))
        tryVerify(()=>draft.visible)
        compare(draft.text,"Secret")
        target(0)
        compare(draft.text,"Public")
        target(1)
        compare(draft.text,"Secret")
        mouseClick(findChild(panel,"sendChat"))
        tryVerify(()=>remoteChannel.scopedMessages.length===1)
        compare(remoteChannel.scopedMessages[0].text,"Secret")
        tryVerify(()=>panel.records.some(m=>m.text==="Secret" && m.scope==="whisper"))
        verify(!channel.messages.some(m=>m.text==="Secret"))
        if (imageDirectory.length) {
            verify(waitForPolish(view))
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/whisper.png"))
        }
        draft.text="Private draft"
        verify(remoteChannel.leave())
        tryVerify(()=>!panel.destination)
        verify(!findChild(panel,"sendChat").enabled)
        compare(draft.text,"Private draft")
        target(0)
        compare(draft.text,"Public")
    }

    function test_studioHistoryOpensAtTheBubbleAndKeepsTheDraft() {
        verify(session.setLanguage("de"))
        view.width=390;view.height=790
        verify(fixtures.startHost());verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>channel.chatReady && remoteChannel.chatReady && view.hasStudio)
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        const panel=findChild(view,"chatPanel"), draft=findChild(panel,"chatDraft")
        const save=name=>{
            if(!imageDirectory.length)return
            wait(200)
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/"+name+".png"))
        }
        tryVerify(()=>!!panel.studioView && !panel.readable)
        view.requestActivate();tryCompare(view,"active",true)
        verify(!findChild(view,"gameViewTabs"),"The room has a history handle instead of a second tab bar")
        draft.text="Ich bringe Kaffee mit."
        const focus=findChild(view,"panelChat")
        verify(focus && focus.visible && !draft.visible)
        save("Buero-Fokus")
        mouseClick(focus)
        tryVerify(()=>draft.visible)
        mouseClick(focus)
        tryVerify(()=>!draft.visible)
        compare(draft.text,"Ich bringe Kaffee mit.")
        const send=text=>{verify(remoteChannel.sendChat(text));tryCompare(remoteChannel,"chatPending",false)}
        send("Guten Morgen! Wer ist schon da?")
        send("Ich habe den Besprechungsraum vorbereitet. Wir treffen uns um zehn am großen Tisch.\n\n"+
             "Für den Spieleabend am Freitag fehlen uns noch zwei Ideen. Wer möchte die erste Runde moderieren? "+
             "Wenn ihr etwas zeigen wollt, könnt ihr den Bildschirm im Kino benutzen.\n\n"+
             "Mein Vorschlag für den Ablauf\n"+
             ["18 Uhr · Ankommen im Garten","18.15 Uhr · Teams auslosen","18.30 Uhr · Kritzelblitz",
              "19 Uhr · Pause in der Küche","19.15 Uhr · Wolkenwacht","20 Uhr · Finale in Tangletrail",
              "20.30 Uhr · Siegerehrung","21 Uhr · Offene Runde"].join("\n\n"))
        const bubble=child("studioSpeech_"+remoteChannel.ownId)
        tryVerify(()=>bubble?.visible && bubble.message.startsWith("Ich habe"))
        verify(view.inspectedChannel.unread)
        const last=channel.messages[channel.messages.length-1].sequence
        save("Smartphone")
        mouseClick(bubble)
        tryVerify(()=>panel.readable && !!panel.studioView && child("messageRow_"+last)?.inViewport)
        verify(!bubble.visible,"An opened message must not cover the names above the history")
        tryVerify(()=>!panel.updating && !findChild(panel,"chatHistory").atYEnd,1800,"Opening a long message must start at its beginning")
        verify(view.inspectedChannel.unread)
        save("Smartphone-Verlauf")
        const grip=child("historyGrip")
        verify(grip && grip.visible)
        const before=panel.height
        const resize=delta=>{
            const p=grip.mapToItem(view.contentItem,grip.width/2,grip.height/2)
            mouseDrag(view.contentItem,p.x,p.y,0,delta,Qt.LeftButton,Qt.NoModifier,100)
        }
        resize(-140)
        tryVerify(()=>panel.readable && !!panel.studioView && panel.height>before+80)
        compare(draft.text,"Ich bringe Kaffee mit.")
        tryVerify(()=>fixtures.portraitHasDetail(child("messageAvatar_"+remoteChannel.ownId)))
        const history=findChild(panel,"chatHistory")
        history.scrollTo(history.contentHeight)
        tryVerify(()=>!view.inspectedChannel.unread)
        save("Smartphone-Chat")
        resize(190)
        tryVerify(()=>panel.studioView && panel.readable)
        resize(240)
        tryVerify(()=>!!panel.studioView && !panel.readable,900,"Dragging to the bottom closes the chat")
        send("Beginnen wir mit einer Runde Funkenhain?")
        send("Ich kann die Einladung übernehmen.")
        tryVerify(()=>!!findChild(view,"focusUnread")?.visible && view.inspectedChannel.unread)
        const unread=channel.messages.find(m=>m.text.startsWith("Beginnen wir")).sequence
        compare(channel.firstUnread,unread)
        verify(waitForPolish(view))
        mouseClick(focus)
        tryVerify(()=>panel.readable && child("messageRow_"+unread)?.inViewport)
        verify(!child("studioSpeech_"+remoteChannel.ownId).visible,"Do not repeat the open chat over the actors")
        save("Mobil")
        if(view.touchControls && !view.wideLayout) {
            mouseClick(focus)
            tryVerify(()=>!panel.readable && !draft.visible)
            compare(draft.text,"Ich bringe Kaffee mit.")
            return
        }
        view.width=1240;view.height=810
        tryVerify(()=>view.wideLayout && panel.readable)
        verify(waitForPolish(view))
        tryVerify(()=>focus.checked,1200,"Active tab follows the visible chat after resizing")
        tryVerify(()=>view.docked && draft.width<view.width/2)
        mouseClick(child("pinScenePanel"))
        tryVerify(()=>!view.docked && draft.width>view.width*.65)
        mouseClick(child("pinScenePanel"))
        tryVerify(()=>view.docked && draft.width<view.width/2)
        const handle=child("channelResize")
        mouseDrag(handle,handle.width/2,handle.height/2,105,0,Qt.LeftButton,Qt.NoModifier,100)
        tryVerify(()=>panel.width>344)
        verify(remoteChannel.gameAction("start",{id:"",round:0,game:"funken",capacity:4,teams:4}))
        tryVerify(()=>!!child("gameCard_"+remoteChannel.currentGame.id)?.visible)
        verify(waitForPolish(view))
        tryVerify(()=>!panel.updating)
        history.scrollTo(history.contentHeight)
        const unreadRow=child("messageRow_"+unread)
        tryVerify(()=>history.atYEnd && unreadRow.inViewport)
        tryVerify(()=>fixtures.portraitHasDetail(visualChild(unreadRow,"messageAvatar_"+remoteChannel.ownId)))
        save("Desktop")
        mouseClick(focus)
        tryVerify(()=>!child("channelSidebar").visible && panel.studioView && !panel.readable)
        compare(draft.text,"Ich bringe Kaffee mit.")
        verify(waitForPolish(view))
        mouseClick(focus)
        tryVerify(()=>panel.readable && child("channelSidebar").visible)
        send("https://example.org/termin")
        tryVerify(()=>child("studioSpeech_"+remoteChannel.ownId)?.message.includes("example.org") &&
                      !child("studioSpeech_"+remoteChannel.ownId).message.includes("/termin"))
        mouseClick(findChild(view,"panelHosts"))
        tryVerify(()=>!panel.readable)
        verify(waitForPolish(view))
        mouseClick(child("studioSpeech_"+remoteChannel.ownId))
        tryVerify(()=>panel.readable)
        compare(draft.text,"Ich bringe Kaffee mit.")
    }
    function test_studioMapFindsPeopleAndJumpsBetweenBranches() {
        verify(session.setLanguage("de"))
        view.width=1230;view.height=790
        const office=openFreshOffice(),host=office.office.host
        for(const [side,name,theme] of [[3,"Atelier",12],[1,"Küche",13],[0,"Kino",3],[2,"Lesegarten",8]]) {
            if(!supporterLicense.directDistribution && office.rooms.length>=3)break
            const before=office.rooms.length
            verify(channel.officeAction(host,{op:"room",room:0,side,door:side%2?5:7,name,theme,w:10,h:8}))
            tryVerify(()=>office.rooms.length===before+1)
        }
        const child=name=>visualChild(view.contentItem,name)
        const open=()=>{openStudioMap();tryVerify(()=>!!child("mapRoom_0")?.visible)}
        open()
        const filter=child("mapSearch")
        filter.text="@"+office.members.find(m=>m.id===channel.ownId).name
        tryVerify(()=>child("mapRoom_0").enabled && !child("mapRoom_1").enabled)
        filter.text="zz_no_room"
        tryVerify(()=>!child("mapRoom_0").enabled && !child("mapRoom_1").enabled)
        filter.text="Atelier"
        tryVerify(()=>!child("mapRoom_2").enabled && child("mapRoom_1").enabled)
        filter.clear()
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/Desktop-Plan.png"))
        }
        const camera=child("arcadeViewport_office")
        mouseClick(child("zoomMap"))
        tryVerify(()=>camera.enlarged)
        mouseClick(child("zoomMap"))
        tryVerify(()=>!camera.enlarged)
        mouseClick(child("mapRoom_1"))
        activeOffice(1)
        view.width=390;view.height=790
        open()
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/Smartphone-Plan.png"))
        }
        mouseClick(child("mapRoom_2"))
        const arrived=activeOffice(2)
        compare(arrived.room.id,channel.joinedHostId)
        tryVerify(()=>!!child("studioTeleport")?.visible)
        if(imageDirectory.length) {
            tryVerify(()=>arrived.arrival>=.42)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/teleport.png"))
        }
        tryVerify(()=>!child("studioTeleport")?.visible)
        verify(channel.joinedHostId!==host)
        verify(!child("mapRoom_0"))
    }
    function test_studioShowsPublicTextFromOutsideVoiceInTheLobby() {
        view.width=390;view.height=790
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.openChat(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>channel.chatReady && remoteChannel.chatReady && view.hasStudio)
        view.chatExpanded=true
        const panel=findChild(view,"chatPanel")
        tryVerify(()=>!!panel.studioView)
        verify(!remoteChannel.joined)
        verify(remoteChannel.sendChat("Grüße aus dem Textchat"))
        const bubble=()=>visualChild(view.contentItem,"studioLobbySpeech")
        tryVerify(()=>bubble()?.visible && bubble().message.endsWith("Grüße aus dem Textchat"))
        const id=bubble().entry.sequence
        verify(waitForPolish(view))
        verify(waitForFrame(bubble()))
        mouseClick(bubble())
        tryVerify(()=>panel.readable, 5000, "Clicking the lobby bubble opens chat")
        tryVerify(()=>visualChild(panel,"messageRow_"+id)?.inViewport, 5000, "The original message is in view")
        verify(!remoteChannel.joined)
    }
    function test_studioStackedMessagesOpenTheirOwnHistoryEntry() {
        view.width=390;view.height=790
        const office=openFreshOffice(),panel=findChild(view,"chatPanel")
        const pick=name=>visualChild(office,name)
        const lines=["Kaffee?","Auf der Terrasse","In fünf Minuten ☕"]
        for(const text of lines) {
            verify(channel.sendChat(text))
            tryCompare(channel,"chatPending",false)
        }
        const older=()=>pick("studioEarlier_"+channel.ownId+"_0")
        tryVerify(()=>!!older()?.visible)
        const newest=pick("studioSpeech_"+channel.ownId)
        compare(newest.message,lines[2])
        compare(older().message,lines[0])
        verify(older().mapToItem(office,0,older().height).y < newest.mapToItem(office,0,0).y)
        const sequence=older().entry.sequence
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/sprechblasen.png"))
        }
        mouseClick(older())
        tryVerify(()=>panel.readable && visualChild(panel,"messageRow_"+sequence)?.inViewport)
    }
    // The test host intentionally keeps its furniture across reconnects.
    function preserveTiles(studio,tiles) {
        const at=([x,y,layer])=>studio.room.items.find(v=>v[0]===x && v[1]===y && (v[5]||0)===layer)
        const originals=tiles.map(at)
        return function() {
            tiles.forEach((tile,i)=>{
                const [x,y,layer]=tile, item=originals[i]
                if(JSON.stringify(at(tile))===JSON.stringify(item))return
                const edit=item?{op:"place",room:0,item}:{op:"erase",room:0,x,y,layer}
                verify(channel.officeAction(studio.office.host,edit))
                tryVerify(()=>JSON.stringify(at(tile))===JSON.stringify(item))
            })
        }
    }
    function test_studioBedAndDecorUseDifferentInteractions() {
        view.width=1030;view.height=760
        const office=openFreshOffice(),pick=name=>visualChild(office,name)
        function install(x,k) {
            verify(channel.officeAction(office.office.host,{op:"place",room:0,item:[x,4,k,5,0]}))
            const item=()=>pick("studioUse_"+office.room.items.findIndex(v=>v[0]===x && v[1]===4 && v[2]===k))
            tryVerify(()=>!!item()?.visible)
            return item()
        }
        const restore=preserveTiles(office,[[5,4,0],[9,4,0]])
        const before=session.deafened, mic=session.muted
        try {
            verify(session.setMuted(false))
            verify(session.setDeafened(false))
            const bed=install(5,89)
            mouseClick(bed)
            tryVerify(()=>!!office.me.sit && office.me.x===5)
            tryVerify(()=>!!pick("studioRest_"+channel.ownId)?.visible)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/bett.png"))
            }
            tryVerify(()=>session.muted && session.deafened)
            verify(!pick("studioRestQuiet")?.visible)
            mouseClick(bed,bed.width-8,bed.height-9)
            tryVerify(()=>!office.me.sit)
            tryVerify(()=>!session.muted && !session.deafened)
            verify(session.setMuted(true))
            mouseClick(bed)
            tryVerify(()=>session.muted && session.deafened && office.me.sit)
            mouseClick(bed,bed.width-8,bed.height-9)
            tryVerify(()=>!office.me.sit && session.muted && !session.deafened)
            mouseClick(bed)
            tryVerify(()=>session.deafened && office.me.sit)
            verify(session.setDeafened(false))
            verify(session.setDeafened(true))
            mouseClick(bed,bed.width-8,bed.height-9)
            tryVerify(()=>!office.me.sit)
            verify(session.muted && session.deafened,"Manual controls take precedence")
            const plant=install(9,2)
            verify(!plant.enabled)
            compare(plant.cursorShape,Qt.ArrowCursor)
        } finally {session.setMuted(mic);session.setDeafened(before);restore()}
    }
    function test_studioCloseAndFurnitureCategories() {
        const {studio,child,press,shot,pick}=openStudioBuilder()
        // A selected tile must remain visible when the mobile furniture dock opens.
        view.width=390;view.height=760
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
        pick(6,8)
        const cursor=child("studioCursor"), dock=child("studioDone").parent
        tryVerify(()=>dock.selected && dock.column===6 && dock.row===8,2500,"Select the intended tile")
        tryVerify(()=>{
            const center=cursor.mapToItem(studio,cursor.width/2,cursor.height/2)
            const top=dock.mapToItem(studio,0,0).y
            return center.y<top-4 && center.y>44
        },2500,"The selected tile stays above the mobile editor")
        const target=child("studioBuildTarget")
        verify(target && target.visible && target.text.includes("7 · 9"),"The editor identifies the selected tile")
        // The grid creates its delegates over several frames after a resize.
        tryVerify(()=>!!child("studioFurniture")?.itemAtIndex(2)?.contentItem.available)
        verify(waitForFrame(view.contentItem))
        verify(child("studioDone").height>=44 && child("studioDone").width>=44,"Close the build drawer with a full-size touch target")
        const objects=child("studioBrush_-2")
        verify(objects.iconOnly || objects.availableWidth>=objects.contentItem.implicitWidth,"Object tab fits without ellipsis")
        shot("mobile-selection")
        for (const id of ["studioBuildFloors","studioBuildWalls","studio_rooms","studioPick_87"]) {
            const option=child(id)
            verify(option?.visible,id+" stays discoverable")
            const pos=option.mapToItem(dock,0,0)
            verify(pos.x>=-1 && pos.y>=-1 && pos.x+option.width<=dock.width+1 && pos.y+option.height<=dock.height+1,id+" fits")
        }
        verify(!!child("studioBack") && child("studioBack").visible,"The selected tile exposes its editor controls")
        press("studioDone")
        press("studio_build")
        view.width=1280;view.height=850
        verify(waitForPolish(view))
        const restore=preserveTiles(studio,[[6,4,0],[6,0,1]])
        try {
            pick(6,4)
            press("studioCategory_tables")
            tryVerify(()=>child("studioPick_0")?.visible)
            shot("tische")
            press("studioPick_0")
            tryVerify(()=>studio.room.items.some(v=>v[0]===6 && v[1]===4 && v[2]===0))
            press("studioLayer_1")
            press("studioCategory_windows")
            tryVerify(()=>child("studioPick_131")?.visible)
            press("studioPick_131")
            tryVerify(()=>studio.room.items.some(v=>v[0]===6 && v[2]===131))
            shot("fenster")
            press("studioDone")
            tryVerify(()=>!child("studioBrush_0"),1200,"Closing build mode releases floor previews")
            press("studio_mood")
            press("studioCloseTray")
            compare(studio.tool,"")
        } finally {restore()}
    }

    function test_studioImageAndMentionOpenTheSamePublicMessage() {
        view.width=390;view.height=760
        const office=openFreshOffice(),panel=findChild(view,"chatPanel")
        const bubble=()=>visualChild(office,"studioSpeech_"+channel.ownId)
        tryVerify(()=>!!office.members.find(m=>m.id===channel.ownId))
        const name=office.members.find(m=>m.id===channel.ownId).name
        verify(channel.sendChat("@"+name+" ☕"))
        tryVerify(()=>bubble()?.entry?.mention)
        tryCompare(channel,"chatPending",false)
        const chat=findChild(view,"panelChat")
        mouseClick(chat)
        tryVerify(()=>panel.readable)
        panel.attachmentHost=channel.chatHostId
        verify(chatContent.prepareFile(chatImageFile))
        tryCompare(chatContent,"busy",false)
        const send=findChild(panel,"sendChat")
        tryCompare(send,"enabled",true)
        verify(waitForPolish(view))
        mouseClick(send)
        tryVerify(()=>!!bubble()?.entry?.image)
        mouseClick(chat)
        tryVerify(()=>bubble()?.visible)
        const hash=bubble().entry.image, id=bubble().entry.sequence
        verify(!bubble().message.includes("attachment:"))
        mouseClick(bubble())
        tryVerify(()=>panel.readable && visualChild(panel,"messageRow_"+id)?.inViewport)
        tryVerify(()=>channel.imageSource(hash).length>0)
        compare(channel.messages.filter(m=>m.image?.hash===hash).length,1)
    }
    function test_scenePanelSharesSpaceWithoutLosingRoomControls_data() {
        return [{tag:"desktop",w:1280,h:820},{tag:"phone",w:390,h:820},{tag:"landscape",w:844,h:390},{tag:"small",w:320,h:568}]
    }
    function test_scenePanelSharesSpaceWithoutLosingRoomControls(row) {
        view.width=row.w;view.height=row.h
        const office=openFreshOffice(), get=name=>findChild(view,name)
        verify(waitForPolish(view))
        const history=get("chatPanel"), side=get("channelSidebar"), draft=get("chatDraft")
        verify(!side.visible && !history.visible && office.width>view.width-56,"A new room opens with the entire floor visible")
        const chat=get("panelChat"), hosts=get("panelHosts")
        for (const action of [chat,hosts,get("openSettings"),get("mute"),get("deafen"),get("voiceConnection")]) {
            verify(action && action.visible)
            const p=action.mapToItem(view.contentItem,0,0)
            verify(p.x>=-1 && p.x+action.width<=view.width+1,action.objectName)
        }
        const original=office.height
        mouseClick(chat)
        tryVerify(()=>history.visible && history.readable && draft.visible && side.height>100)
        verify(waitForPolish(view))
        compare(office.height,original)
        if(row.w>=840)verify(side.mapToItem(office,side.width,0).x<=0)
        else verify(side.mapToItem(office,0,0).y>0)
        draft.text="Bis gleich!"
        mouseClick(hosts)
        tryVerify(()=>get("channelsScroll").visible && !history.visible && office.visible)
        verify(get("addChannel").visible && get("searchChannels").visible)
        mouseClick(chat)
        tryCompare(history,"visible",true)
        compare(draft.text,"Bis gleich!")
        mouseClick(get("closeScenePanel"))
        tryVerify(()=>!side.visible && office.visible && !draft.visible)
        compare(office.height,original)
        const point=chat.mapToItem(view.footer,chat.width/2,chat.height/2)
        if(row.w>=840)mouseClick(chat)
        else mouseDrag(view.footer,point.x,point.y,0,-184,Qt.LeftButton,Qt.NoModifier,100)
        tryVerify(()=>history.visible && draft.visible,900,"Swiping up from the bubble opens the drawer")
        compare(draft.text,"Bis gleich!")
        keyClick(Qt.Key_Escape)
        tryVerify(()=>!history.visible)
        mouseClick(get("openSettings"))
        tryCompare(get("settingsDialog"),"opened",true)
        keyClick(Qt.Key_Escape)
        tryCompare(get("settingsDialog"),"visible",false)
        verify(channel.joined && office.visible)
        mouseClick(get("voiceConnection"))
        tryCompare(get("studioRoomMenu"),"opened",true)
        verify(fixtures.pressAccessible(get("studioRoomLeave")))
        tryCompare(channel,"joined",false)
    }
    function test_studioWideSidebarResizesWithoutMovingChatOrClosingOffice() {
        verify(session.setLanguage("de"))
        view.width=1160;view.height=770
        const office=openFreshOffice(), panel=findChild(view,"chatPanel"), draft=findChild(panel,"chatDraft")
        const tabs=findChild(view,"panelChat"), side=findChild(view,"channelSidebar")
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        mouseClick(tabs)
        tryVerify(()=>tabs.checked && panel.visible,1500,"The chat tab must open the sidebar")
        verify(waitForPolish(view))
        verify(view.docked,"On desktop the first open should be on the left")
        const hammer=findChild(view,"panelBuild")
        verify(hammer.visible && !findChild(office,"studio_build").visible,"One build action in the open wide sidebar")
        mouseClick(findChild(view,"pinScenePanel"))
        tryVerify(()=>!view.docked)
        mouseClick(findChild(view,"pinScenePanel"))
        tryVerify(()=>view.docked)
        const hosts=findChild(view,"channelsScroll"), handle=findChild(view,"channelResize")
        verify(waitForPolish(view))
        verify(tabs.visible && panel.visible && panel.readable && !hosts.visible)
        verify(tabs.checked)
        verify(session.setLanguage("en"))
        verify(waitForPolish(view))
        verify(tabs.checked)
        verify(session.setLanguage("de"))
        verify(panel.mapToItem(office,panel.width,0).x<0)
        draft.text="Kaffee?"
        const initial=side.width
        mouseDrag(handle,handle.width/2,handle.height/2,104,0,Qt.LeftButton,Qt.NoModifier,100)
        tryVerify(()=>side.width>initial+55)
        const resized=side.width
        tryVerify(()=>office.office.sidebar===Math.round(resized))
        mouseClick(findChild(view,"panelHosts"))
        tryVerify(()=>hosts.visible && !panel.readable && !panel.visible)
        verify(office.visible && side.width===resized)
        mouseClick(tabs)
        tryVerify(()=>panel.readable && office.visible)
        compare(draft.text,"Kaffee?")
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-sidebar.png"))
        }
        view.width=390
        tryVerify(()=>tabs.visible && !handle.visible && office.visible && panel.readable)
        compare(draft.text,"Kaffee?")
        verify(!findChild(view,"voiceActivity").visible)
    }
    function test_studioAudioUsesTheGameSpeakerStrip() {
        if (!deviceAudioTests) skip("Requires device audio")
        const previousVolume=audio.outputVolume, previousMuted=remoteSession.muted
        try {
            if(audio.outputAvailable)verify(audio.setOutputVolume(0))
            verify(session.setLanguage("de"))
            verify(session.setAvatarAnimation("on"))
            view.width=390;view.height=790
            verify(fixtures.startHost());verify(channel.decide(remoteChannel.ownId,true))
            verify(remoteSession.setMuted(false))
            verify(channel.joinSaved(channel.ownId))
            verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
            tryVerify(()=>channel.chatReady && remoteChannel.chatReady && channel.joined && remoteChannel.joined)
            verify(fixtures.bindAudioToChannel());verify(fixtures.bindShowcaseAudioToChannel())
            view.chatExpanded=true
            let studio=visualChild(view.contentItem,"studio")
            tryVerify(()=>!!studio?.visible)
            const id=remoteChannel.ownId
            const speaker=()=>visualChild(studio,"speaker_"+id)
            keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>studio.overview)
            arcadeSpeech.start()
            tryVerify(()=>!!speaker()?.visible,3000)
            const avatar=findChild(speaker(),"participantAvatar")
            tryVerify(()=>avatar.speaking && avatar.animated)
            const target=visualChild(studio,"studioActor_"+id)
            tryVerify(()=>target.talking)
            const selected=avatar.avatar
            keyClick(Qt.Key_0,Qt.ControlModifier)
            view.width=560
            verify(waitForPolish(view))
            keySequence(StandardKey.ZoomIn)
            tryVerify(()=>Math.abs(visualChild(studio,"studioScene").scale-studio.zoom)<.01)
            const face=()=>visualChild(studio,"studioFigure_"+id)
            tryVerify(()=>!!face()?.speaking && face().animated)
            compare(face().avatar,selected)
            const head=()=>visualChild(studio,"studioPortrait_"+id)
            tryVerify(()=>!!head()?.speaking && head().stateRow===1)
            compare(head().avatar,selected)
            tryVerify(()=>!speaker()?.visible)
            verify(!audio.playOfficeCue("office-purr",.2),"No pet cue during decoded speech")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/studio-speaker.png"))
            }
            const person=visualChild(studio,"studioPerson_"+id)
            verify(!!person)
            mouseClick(person)
            const details=findChild(view,"requestInfoDialog")
            tryCompare(details,"opened",true)
            compare(findChild(details,"requestIdentity").text,id)
            const actions=findChild(details,"memberActions")
            tryVerify(()=>actions.visible && actions.enabled)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/studio-person.png"))
            }
            verify(waitForFrame(details.contentItem))
            mouseClick(actions)
            const options=findChild(view,"allowRemoteControl").menu
            tryCompare(options,"opened",true)
            verify(findChild(view,"kickMember").visible && findChild(view,"blockMember").visible)
            const name=findChild(details,"requestName")
            verify(options.contentItem.mapToItem(view.contentItem,0,0).y>=name.mapToItem(view.contentItem,0,name.height).y,
                   "The person being moderated must remain visible above the menu")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/studio-moderation.png"))
            }
            options.close()
            details.close()
            arcadeSpeech.stop()
            tryVerify(()=>!!visualChild(view.contentItem,"studio")?.visible)
            studio=visualChild(view.contentItem,"studio")
            tryVerify(()=>!!face())
            tryCompare(face(),"speaking",false)
            for(let i=0;i<6;i++)verify(fixtures.advanceTime())
            tryVerify(()=>channel.participants.find(p=>p.id===id)?.sleeping)
            tryVerify(()=>!!face()?.sleeping && !face().speaking)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/studio-idle.png"))
            }
            arcadeSpeech.start()
            tryVerify(()=>!!face()?.speaking && !face().sleeping)
            arcadeSpeech.stop()
            failOnWarning(/QQmlVMEMetaObject: .*invalid context/)
            showTextChat()
            verify(remoteChannel.sendChat("Wer kommt mit in den Dämmerwald?"))
            const portrait=()=>visualChild(view.contentItem,"messageAvatar_"+id)
            tryVerify(()=>!!portrait()?.visible && portrait().avatar===selected)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/chat.png"))
            }
        } finally {
            arcadeSpeech.stop()
            fixtures.unbindShowcaseAudioFromChannel();fixtures.unbindAudioFromChannel()
            remoteSession.setMuted(previousMuted)
            if(audio.outputAvailable)audio.setOutputVolume(previousVolume)
        }
    }

    function test_studioGuestSeesSameOutfitsAndCannotModerateTheHost() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        controllerView.show()
        controllerView.chatExpanded=true
        const actor=(win,id)=>visualChild(win.contentItem,"studioActor_"+id)
        for(const id of [channel.ownId,remoteChannel.ownId]) {
            tryVerify(()=>!!actor(controllerView,id) && !!actor(view,id))
            compare(actor(controllerView,id).outfit.length,5)
            compare(actor(controllerView,id).outfit,actor(view,id).outfit)
            // The two rosters arrive independently of the floor plan.
            tryVerify(()=>!!actor(controllerView,id).member.avatarId && !!actor(view,id).member.avatarId)
            compare(actor(controllerView,id).member.avatarId,actor(view,id).member.avatarId)
        }
        const access=findChild(openOfficeMenu(controllerView),"officeAccess")
        verify(access && access.visible && access.glyph==="person")
        verify(waitForPolish(controllerView));verify(waitForFrame(access))
        mouseClick(access)
        const roster=findChild(controllerView,"membersDialog")
        tryCompare(roster,"opened",true)
        roster.close()
        tryCompare(roster,"visible",false)
        const person=visualChild(controllerView.contentItem,"studioPerson_"+channel.ownId)
        verify(waitForFrame(person))
        mouseClick(person)
        const details=findChild(controllerView,"requestInfoDialog")
        tryCompare(details,"opened",true)
        compare(findChild(details,"requestIdentity").text,channel.ownId)
        verify(!findChild(details,"memberActions").visible)
        details.close()
    }

    function test_guestWardrobeEditsOnlyTheVisitorProfile() {
        const original={name:remoteSession.userName, avatar:remoteSession.avatar}
        const owner={name:session.userName, avatar:session.avatar}
        const child=id=>visualChild(controllerView.contentItem,id)
        try {
            verify(fixtures.startHost())
            verify(channel.decide(remoteChannel.ownId,true))
            verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
            tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
            controllerView.show()
            controllerView.chatExpanded=true
            tryVerify(()=>!!child("studio")?.visible && !child("studio").canEdit)
            mouseClick(findChild(controllerView,"openSettings"))
            tryVerify(()=>!!child("openWardrobe")?.visible && child("sceneDrawer").opacity===1)
            verify(waitForFrame(controllerView.contentItem))
            mouseClick(child("openWardrobe"))
            tryVerify(()=>!!child("studioProfileName")?.visible)
            const alias=child("studioProfileName")
            compare(alias.text,original.name)
            alias.forceActiveFocus()
            alias.selectAll()
            keyClick(Qt.Key_Z)
            keyClick(Qt.Key_Return)
            tryCompare(remoteSession,"userName","z")
            const target=remoteSession.avatars[Number(original.avatar===remoteSession.avatars[0])]
            const list=child("studioHead_"+original.avatar).ListView.view
            list.positionViewAtBeginning()
            tryVerify(()=>!!child("studioHead_"+target)?.visible)
            verify(waitForFrame(controllerView.contentItem))
            mouseClick(child("studioHead_"+target))
            tryCompare(remoteSession,"avatar",target)
            compare(session.userName,owner.name)
            compare(session.avatar,owner.avatar)
        } finally {
            remoteSession.setUserName(original.name)
            remoteSession.setAvatar(original.avatar)
        }
    }

    function test_studioWalksToCabinetBeforeOpeningArcade() {
        resizeGameWindow(1150,840)
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        verify(waitForFrame(view.contentItem))
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const picker=findChild(view,"arcadePicker"), figure=child("studioFigure_"+host)
        const restore=preserveTiles(studio,[[2,4,0]])
        try {
            const item=[2,4,36,3,0]
            verify(channel.officeAction(host,{op:"place",room:0,item}))
            const cabinet=()=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===2 && v[1]===4 && v[2]===36))
            tryVerify(()=>!!cabinet()?.visible)
            mouseClick(cabinet())
            tryVerify(()=>figure.phase>=0 || picker.visible)
            verify(!picker.visible,"Do not open Arcade across the room")
            tryCompare(picker,"opened",true)
            compare(figure.phase,-1)
            compare(Math.abs(studio.me.x-2)+Math.abs(studio.me.y-4),1)
            picker.close()
            tryCompare(picker,"visible",false)
            mouseClick(cabinet())
            tryCompare(picker,"opened",true)
            picker.close()
        } finally {restore()}
    }
    function test_studioDeviceWalkCanBeDivertedOrCancelled_data() {
        return [{tag:"floor"},{tag:"remove"},{tag:"redirect"}]
    }
    function test_studioDeviceWalkCanBeDivertedOrCancelled(row) {
        resizeGameWindow(1150,840)
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        const scene=child("studioScene"), figure=child("studioFigure_"+host)
        verify(waitForFrame(view.contentItem))
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(scene.scale-studio.fit)<.01)
        const picker=findChild(view,"arcadePicker")
        const item=kind=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===(kind===36?2:12) && v[1]===4 && v[2]===kind))
        const restore=preserveTiles(studio,[[2,4,0],[12,4,0]])
        try {
            for(const v of [[2,4,36,3,0],[12,4,51,2,0]]) {
                verify(channel.officeAction(host,{op:"place",room:0,item:v}))
                tryVerify(()=>!!item(v[2])?.visible)
            }
            mouseClick(item(36))
            tryVerify(()=>figure.phase>=0)
            if(row.tag==="floor") {
                mouseClick(scene,10.5*60,72+7.5*48)
                tryVerify(()=>studio.me.x===10 && studio.me.y===7)
            } else if(row.tag==="remove") {
                verify(channel.officeAction(host,{op:"erase",room:0,x:2,y:4}))
                tryVerify(()=>!item(36))
            } else {
                mouseClick(item(51))
                verify(!child("studioPaper")?.visible)
                tryVerify(()=>!!child("studioPaper")?.visible)
                compare(Math.abs(studio.me.x-12)+Math.abs(studio.me.y-4),1)
                mouseClick(child("studioPaperClose"))
            }
            tryCompare(figure,"phase",-1)
            verify(waitForFrame(view.contentItem))
            verify(!picker.visible)
        } finally {restore()}
    }
    function test_studioCabinetInvitesThroughTheChatArcade() {
        verify(session.setUserName("Magnificent Butterfly"))
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        pick(6,4)
        press("studioCategory_media")
        press("studioPick_36")
        tryVerify(()=>has(6,4,36,0))
        press("studioDone")
        tryVerify(()=>!studio.build)
        const slot=studio.room.items.findIndex(v=>v[0]===6 && v[1]===4 && v[2]===36)
        const cabinet=child("studioUse_"+slot)
        verify(cabinet?.enabled && cabinet.height>=72,"The screen and the joystick both open Arcade")
        shot("cabinet")
        mouseClick(cabinet,cabinet.width/2,18)
        const picker=findChild(view,"arcadePicker"),pane=findChild(view,"gamePane")
        tryCompare(picker,"opened",true)
        compare(picker.choices.length,Object.keys(channel.arcadeRules).length)
        const title=visualChild(picker.contentItem,"arcadeTitle")
        verify(!!title)
        for(let i=0;i<3;i++)mouseClick(title,20,title.height/2)
        tryVerify(()=>visualChild(picker.contentItem,"arcadeVisitor")?.visible)
        if(imageDirectory.length) { wait(360); shot("surprise") }
        verify(!channel.gameId)
        picker.close()
        tryCompare(picker,"visible",false)
        const tag=child("studioNameplate_"+channel.ownId)
        verify(!tag.contains(cabinet.mapToItem(tag,cabinet.width/2,cabinet.height-28)))
        mouseClick(cabinet,cabinet.width/2,cabinet.height-28)
        tryCompare(picker,"opened",true)
        const cloud=visualChild(picker.contentItem,"pick_cloud")
        verify(fixtures.pressAccessible(cloud))
        tryVerify(()=>pane.visible && pane.game.game==="cloud" && pane.game.phase==="waiting")
        verify(pane.act("leave"))
        pane.finishClose()
    }
    function test_studioRadioAndScreenUseExistingHostControls() {
        view.width=1150;view.height=840
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.chatReady && channel.joined)
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>!!child("studio")?.visible)
        let studio=child("studio")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        function use(kind) {
            const index=studio.room.items.findIndex(v=>v[2]===kind)
            const item=child("studioUse_"+index)
            verify(index>=0 && item?.visible && item.enabled,"Interactive item "+kind)
            mouseClick(item)
        }
        tryVerify(()=>studio.room.items.some(v=>v[2]===46))
        verify(fixtures.setBotMusicState("Luna FM","playing",true))
        tryVerify(()=>!!child("studioRadioWave")?.visible)
        const meter=child("studioRadioWave")
        const bar=meter.children[0], initial=bar.height
        tryVerify(()=>Math.abs(bar.height-initial)>1,900,"Playback must change the displayed level")
        try {
            systemAppearance.reducedMotion=true
            verify(waitForFrame(meter))
            const level=bar.height
            wait(310)
            verify(meter.visible && bar.height===level,"A steady meter identifies playback with reduced motion")
        } finally {systemAppearance.reducedMotion=false}
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/radio.png"))
        }
        use(46)
        mouseClick(child("studioScene"),10.5*60,72+7.5*48)
        tryVerify(()=>studio.me.x===10 && studio.me.y===7)
        tryCompare(child("studioFigure_"+channel.ownId),"phase",-1)
        verify(!findChild(view,"radioBrowser").opened)
        verify(meter.visible,"Changing the destination leaves playback running")
        verify(fixtures.setBotMusicState("","stopped",false))
        tryVerify(()=>!child("studioRadioWave")?.visible)
        use(46)
        const stations=findChild(view,"radioBrowser")
        tryCompare(stations,"opened",true)
        stations.close();tryCompare(stations,"visible",false)
        captureDisplay.active=false
        view.screen=captureDisplay
        verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:[2,3,7,2,0]}))
        tryVerify(()=>studio.room.items.some(v=>v[2]===7))
        use(7)
        const picker=findChild(view,"screenPicker")
        tryCompare(picker,"opened",true)
        verify(!view.screen.active)
        picker.close()
        tryCompare(picker,"visible",false)
        captureDisplay.hostId=channel.ownId
        captureDisplay.active=true
        tryVerify(()=>!!child("studioStopShare")?.visible)
        verify(waitForFrame(view.contentItem))
        mouseClick(child("studioStopShare"))
        tryCompare(captureDisplay,"active",false)
        verify(channel.officeAction(studio.office.host,{op:"erase",room:0,x:2,y:3}))
        tryVerify(()=>!studio.room.items.some(v=>v[2]===7))
        systemAppearance.reducedMotion=true
        verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:[11,4,33,2,0]}))
        tryVerify(()=>studio.room.items.some(v=>v[2]===33))
        use(33)
        tryCompare(picker,"opened",true)
        compare(Math.abs(studio.me.x-11)+Math.abs(studio.me.y-4),1)
        verify(!view.screen.active)
        picker.close()
    }

    function test_studioBaseGardenLimitsAndDemolition() {
        verify(session.setLanguage("de"))
        view.width=1140;view.height=850
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>!!child("studio")?.visible)
        let studio=child("studio")
        function press(key) {
            verify(waitForPolish(view))
            const item=child(key)
            verify(item && item.visible && item.enabled,key)
            mouseClick(item)
        }
        compare(studio.rooms.length,1)
        compare(studio.office.roomLimit,3)
        for(const kind of [102,103,104])verify(studio.room.items.some(it=>it[2]===kind),"Garden item "+kind)
        verify(!studio.room.items.some(it=>[1,3,7,8,11,14,48].includes(it[2])))
        verify(!child("studio_pets").visible)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-garden.png"))
        }
        for(let i=1;i<=2;++i) {
            verify(channel.officeAction(channel.ownId,{op:"room",room:0,side:1,door:i,name:"Garten "+i,w:10,h:7,theme:1}))
            tryVerify(()=>studio.rooms?.length===i+1,5000,"Expected "+(i+1)+" rooms")
        }
        openRoomBuilder()
        verify(!child("studioDemolish")?.visible)
        verify(!child("studioAddRoom").visible)
        verify(child("studioLinks").visible)
        press("studioCloseTray")
        for(let i=2;i>=1;--i) {
            verify(channel.officeAction(channel.ownId,{op:"jump",room:0,to:i,x:4,y:3}))
            studio=activeOffice(i)
            openRoomBuilder()
            press("studioDemolish")
            compare(studio.rooms.length,i+1)
            confirmOfficeRemoval()
            studio=activeOffice(0)
            compare(studio.rooms.length,i)
            verify(studio.canAddRoom)
        }
    }

    function test_studioExpiryLeavesResidentsAndAllowsOnlyRemovalAboveTheLimit() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        verify(fixtures.startHost());verify(fixtures.setSupporter(true))
        const host=channel.ownId
        verify(channel.joinSaved(host))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>!!child("studio")?.visible)
        let studio=child("studio")
        function press(key) {
            verify(waitForPolish(view))
            const item=child(key)
            verify(item && item.visible && item.enabled,key)
            mouseClick(item)
        }
        for(let i=1;i<=3;++i) {
            verify(channel.officeAction(host,{op:"room",room:0,side:1,door:i,name:"Garten "+i,w:10,h:7,theme:1}))
            tryVerify(()=>studio.rooms?.length===i+1,5000,"Expected "+(i+1)+" rooms")
        }
        verify(channel.officeAction(host,{op:"jump",room:0,to:3,x:4,y:3}))
        studio=activeOffice(3)
        verify(channel.officeAction(studio.office.host,{op:"pet",room:3,slot:4,kind:2,before:0}))
        tryVerify(()=>studio.office.pets?.[4]===2)
        verify(channel.officeAction(studio.office.host,{op:"place",room:3,item:[2,2,2,0,0]}))
        tryVerify(()=>studio.room.items.length===1)
        press("studio_build")
        tryVerify(()=>studio.build)
        verify(fixtures.setSupporter(false))
        tryVerify(()=>!studio.build && child("studio_build").visible)
        compare(studio.rooms.length,4)
        compare(studio.at,3)
        // The setup used the five edits allowed per second.
        wait(1050)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        mouseClick(child("studioFloor"),2*60+30,2*48+24)
        tryVerify(()=>child("studioErase")?.enabled)
        verify(!child("studioApply").visible && !child("studioFinish").visible && !child("studioArea").visible)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-removal.png"))
        }
        press("studioErase")
        tryVerify(()=>studio.room.items.length===0)
        press("studioDone")
        press("studio_pets")
        tryVerify(()=>child("studioPetSlot_4")?.visible && !child("studioPetSlot_0").visible)
        verify(!child("studioPick_1")?.visible)
        press("studioPick_0")
        tryVerify(()=>!child("studio_pets").visible)
        for(let i=3;i>0;--i) {
            if(i<3) {
                verify(channel.officeAction(host,{op:"jump",room:0,to:i,x:4,y:3}))
                studio=activeOffice(i)
            }
            openRoomBuilder()
            compare(child("studioAddRoom").visible,i<2)
            press("studioDemolish")
            confirmOfficeRemoval()
            studio=activeOffice(0)
            compare(studio.rooms.length,i)
            verify(child("studio_build").visible && studio.canEdit)
            compare(studio.canAddRoom,i<3)
        }
    }

    // A prebuilt neighbouring room for tests of navigation, furniture and access.
    // New rooms created through the editor start at the threshold.
    function attachTestRoom(studio,name,theme,side,door,style=[0,0,0,0],furnish=true) {
        const count=studio.rooms.length
        verify(channel.officeAction(studio.office.host,{op:"room",room:studio.at,side,door,name,w:12,h:9,theme,style,furnish}))
        tryVerify(()=>studio.rooms.length===count+1)
        verify(waitForFrame(view.contentItem))
    }

    function test_studioWalkBuildEnterAndReadChat() {
        verify(session.setLanguage("de"))
        view.width=1130;view.height=790
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>!!child("studio"))
        let studio=child("studio")
        function press(name) {
            verify(waitForPolish(view))
            const item=child(name)
            verify(item && item.visible && item.enabled,name)
            mouseClick(item)
        }
        function shot(name) {
            if(!imageDirectory.length)return
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-"+name+".png"))
        }
        tryVerify(()=>studio.width>350 && studio.height>300)
        tryVerify(()=>!!child("studioMuted_"+channel.ownId)?.visible)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        shot("lobby")
        verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:[9,0,48,10,0,1]}))
        tryVerify(()=>studio.room.items.some(it=>it[2]===48))
        const clock=studio.room.items.findIndex(it=>it[2]===48)
        verify(clock>=0)
        tryCompare(child("studioClock_"+clock),"text",studio.clockText)
        verify(session.setMuted(false))
        tryVerify(()=>!child("studioMuted_"+channel.ownId)?.visible)
        verify(session.setMuted(true))
        let floor=child("studioFloor")
        const seat=studio.room.items.find(it=>it[2]===102)
        mouseClick(floor,seat[0]*60+30,seat[1]*48+18)
        tryVerify(()=>!!studio.me.sit)
        const walker=child("studioFigure_"+channel.ownId)
        tryVerify(()=>walker.phase>=0 && !walker.sitting,700,"Walk to the bench before sitting")
        tryCompare(walker,"sitting",true)
        // Sitting after a short walk keeps the room stable while the actor
        // remains clear of the edges.
        tryVerify(()=>{
            const x=floor.mapToItem(studio,seat[0]*60+30,seat[1]*48+24).x
            return x>studio.width*.2 && x<studio.width*.8
        })
        shot("seated")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        mouseClick(floor,8*60+20,5*48+20)
        tryVerify(()=>studio.me.x===8)
        tryVerify(()=>!studio.me.sit)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        press("studio_mood")
        press("studioPick_5")
        tryVerify(()=>studio.me.mood===5)
        press("studio_mood")
        press("studioPick_0")
        tryVerify(()=>!studio.me.mood)
        press("studio_mood")
        press("studio_look")
        press("studioPick_3")
        tryVerify(()=>studio.me.look?.[0]===3)
        press("studioLook_1")
        for (const cut of [1,0,2]) {
            press("studioPick_"+cut)
            tryVerify(()=>studio.me.look?.[1]===cut)
        }
        shot("coats")
        press("studioLook_2")
        press("studioPick_6")
        tryVerify(()=>studio.me.look?.[2]===6)
        compare(studio.me.look[1],2,"Changing color preserves the cut")
        shot("look")
        press("studioLook_4")
        press("studioPick_8")
        tryVerify(()=>studio.me.look?.[4]===8)
        tryVerify(()=>child("studioAccessory_"+channel.ownId)?.text==="🎃")
        shot("hats")
        press("studioPick_0")
        tryVerify(()=>!studio.me.look[4])
        attachTestRoom(studio,"Kino",3,0,7,[0,0,0,0],false)
        tryVerify(()=>studio.rooms.some(r=>r.name==="Kino"))
        const next=studio.rooms.findIndex(r=>r.name==="Kino")
        openStudioRooms()
        press("studioGo_"+next)
        studio=activeOffice(next)
        tryVerify(()=>findChild(view,"voiceChannelName").text.includes("Kino"),2500,
                  "The footer identifies the destination")
        floor=child("studioFloor")
        tryVerify(()=>Math.abs(floor.mapToItem(studio,390,408).y-studio.frameHeight/2-16*studio.zoom)<1,
                  5000,"Centre the entrance above the chat drawer")
        tryVerify(()=>!!child("studioAdjacent_0"))
        shot("adjacent")
        mouseClick(floor,6*60+20,6*48+12)
        tryVerify(()=>studio.me.y===6)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        function put(x,y,kind,layer=0) {
            mouseClick(layer===1?child("studioWall"):floor,x*60+20,layer===1?28:y*48+12)
            if(layer===2)press("studioLayer_2")
            press("studioPick_"+kind)
            tryVerify(()=>studio.room.items.some(v=>v[0]===x && v[1]===y && v[2]===kind && (v[5]||0)===layer))
        }
        shot("editor")
        put(5,4,7)
        put(8,4,16)
        shot("build")
        put(3,4,0)
        put(3,4,13,2)
        put(6,0,14,1)
        press("studioDone")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        shot("decor")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        verify(channel.sendChat("Filmabend!"))
        tryVerify(()=>!!child("studioSpeech_"+channel.ownId)?.visible)
        shot("speech")
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && !studio.people[remoteChannel.ownId])
        verify(remoteChannel.sendChat("Hallo aus der Lobby!"))
        tryVerify(()=>remoteChannel.messages.some(m=>m.text==="Hallo aus der Lobby!"))
        verify(!child("studioSpeech_"+remoteChannel.ownId))
        verify(!channel.messages.some(m=>m.text==="Hallo aus der Lobby!"))
        shot("door")
        showTextChat()
        tryVerify(()=>channel.messages.some(m=>m.text==="Filmabend!"))
        shot("chat")
        press("showStudio")
        tryVerify(()=>!!child("studio"))
        openStudioRooms();press("studioGo_0")
        activeOffice(0)
        view.width=390;view.height=760
        tryVerify(()=>child("studio").width<400)
        tryVerify(()=>Math.abs(child("studioScene").scale-child("studio").zoom)<.01)
        shot("phone")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-child("studio").fit)<.01)
        shot("wide")
    }

    function test_studioStylesFurnishesAndCrossesAChannelDoor() {
        verify(session.setLanguage("de"))
        view.width=1180;view.height=850
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function press(key) {
            const item=child(key)
            verify(item && item.enabled && item.visible,key)
            verify(fixtures.pressAccessible(item))
        }
        function shot(key) {
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-"+key+".png"))
        }
        const count=studio.rooms.length
        attachTestRoom(studio,"Lichtspielhaus",3,0,7,[3,2,2,1])
        compare(studio.rooms[count].style.join(","),"3,2,2,1")
        verify(studio.rooms[count].items.some(v=>v[2]===7))
        openStudioRooms()
        press("studioGo_"+count)
        studio=activeOffice(count)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        shot("cinema")
        if(!supporterLicense.directDistribution)return
        const next=channel.addOwnedChannel("Café")
        verify(next.length>0)
        openRoomBuilder()
        press("studioLinks")
        tryVerify(()=>!!child("studioLink_"+next)?.visible)
        press("studioLink_"+next)
        tryVerify(()=>studio.rooms.some(r=>r.id===next && r.parent===count))
        shot("security-door")
        openStudioRooms()
        press("studioGo_"+studio.rooms.findIndex(r=>r.id===next))
        tryCompare(channel,"joinedHostId",next)
        tryVerify(()=>channel.office.host===next && channel.joined)
    }

    function test_studioExternalDoorOpensOnlyAfterConfirmationAndReturnsToSource_data() {
        return [{tag:"invitation"}, {tag:"address-at-east-wall",east:true}]
    }

    function test_studioExternalDoorOpensOnlyAfterConfirmationAndReturnsToSource(data) {
        verify(session.setShowAddresses(true))
        if(!supporterLicense.directDistribution)return
        verify(session.setLanguage("de"))
        view.width=1050;view.height=810
        verify(fixtures.startHost());verify(fixtures.setSupporter(true));verify(fixtures.startRemoteHost())
        verify(remoteChannel.setChannelName("Bergstation"))
        const from=channel.ownId, to=remoteChannel.ownId, address="127.0.0.1:"+remoteChannel.servicePort
        const child=name=>visualChild(view.contentItem,name)
        function tap(name) {
            // The office animates continuously. Wait for the control to render,
            // independent of layout work elsewhere in the window.
            tryVerify(()=>child(name)?.visible && child(name).enabled,5000,name)
            verify(waitForFrame(view.contentItem),name)
            mouseClick(child(name))
        }
        function shot(file) {
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/"+file+".png"))
        }
        verify(remoteChannel.decide(from,true))
        verify(channel.joinSaved(from))
        tryVerify(()=>channel.chatReady && channel.joined && view.studioSelected)
        if(data.east) {
            tap("studio_build")
            tryVerify(()=>child("studioFloor")?.visible && Math.abs(child("studioScene").scale-child("studio").zoom)<.01)
            mouseClick(child("studioFloor"),14*60+30,4*48+24)
            tryVerify(()=>child("studioBuildDoor")?.visible)
            tap("studioBuildDoor")
        } else {openRoomBuilder();tap("studioLinks")}
        if(data.east)shot("studio-external")
        tap("studioInvite")
        const discover=findChild(view,"discoverDialog")
        tryCompare(discover,"opened",true)
        if(data.east)shot("studio-adresse")
        // A door accepts local channels and SquadSpeak addresses only. An
        // external provider must never steal the owner's voice connection.
        findChild(discover,"directAddress").text="ts3://127.0.0.1:1"
        tap("joinAddress")
        compare(channel.joinedHostId,from)
        verify(discover.opened)
        verify(!channel.savedChannels.some(c=>c.protocol==="teamspeak"))
        findChild(discover,"directAddress").text=data.east?address:remoteChannel.channelInvitation(to,address).code
        tap("joinAddress")
        tryCompare(discover,"opened",false)
        compare(channel.joinedHostId,from)
        tryVerify(()=>channel.chatHostId===from && view.studioSelected && !!child("studioLink_"+to)?.visible)
        tap("studioLink_"+to)
        const consent=findChild(view,"officeLinkConfirmation")
        tryCompare(consent,"opened",true)
        verify(!findChild(consent,"officeLinkAddress").visible)
        mouseClick(findChild(consent,"officeShowLinkAddress"))
        compare(findChild(consent,"officeLinkAddress").text,address)
        shot("studio-share-invite")
        consent.reject()
        verify(!channel.office.rooms[0].doors?.length)
        tap("studioLink_"+to)
        tryCompare(consent,"opened",true)
        mouseClick(findChild(consent,"officeLinkAccept"))
        tryVerify(()=>channel.office.rooms[0].doors?.length===1)
        const door=channel.office.rooms[0].doors[0][0]
        tryVerify(()=>channel.office.externalPortals?.[door]===address)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-child("studio").zoom)<.01)
        tap("studioDoor_"+door)
        tryVerify(()=>!!child("studioCross")?.visible)
        verify(!child("studioEndpoint").visible)
        tap("studioShowEndpoint")
        tryVerify(()=>child("studioEndpoint")?.visible)
        compare(child("studioEndpoint").text,address)
        compare(consent.opened,false)
        compare(channel.joinedHostId,from)
        shot("studio-knock")
        tap("studioStay")
        tryVerify(()=>!child("studioCross").visible)
        compare(channel.joinedHostId,from)
        const actorHit=child("studioPerson_"+from), gate=child("studioDoor_"+door)
        verify(!actorHit.contains(gate.mapToItem(actorHit,gate.width/2,gate.height/2)))
        tap("studioDoor_"+door)
        tryVerify(()=>!!child("studioCross")?.visible)
        verify(!child("studioEndpoint").visible)
        tap("studioCross")
        tryVerify(()=>channel.joinedHostId===to && channel.office.canReturn)
        tryVerify(()=>child("studioReturn")?.visible)
        shot("studio-return")
        tap("studioReturn")
        tryVerify(()=>!!child("studioCross")?.visible)
        tap("studioCross")
        tryVerify(()=>channel.joinedHostId===from && channel.office.host===from && !channel.office.canReturn)
        const room=channel.office.rooms[0], actor=()=>channel.office.people[from]
        compare(room.doors[0][2],data.east?1:0)
        tryVerify(()=>actor()?.room===0 && actor().x===(data.east?14:room.doors[0][3]) && actor().y===(data.east?4:0))
        verify(fixtures.setSupporter(false))
        tryVerify(()=>!channel.office.extended && !!child("studioDoor_"+door)?.visible)
        remoteChannel.stopHost()
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-child("studio").zoom)<.01)
        const returningGate=child("studioDoor_"+door), nameplate=child("studioNameplate_"+from)
        verify(!nameplate.contains(returningGate.mapToItem(nameplate,returningGate.width/2,returningGate.height/2)),
               "The returnee's name must not intercept the door")
        tap("studioDoor_"+door)
        tryVerify(()=>!!child("studioCross")?.visible)
        tap("studioCross")
        tryVerify(()=>child("studioDoor_"+door).text.includes("!"))
        compare(channel.joinedHostId,from)
        shot("studio-unreachable")
        openRoomBuilder()
        tap("studioLinks")
        verify(!child("studioInvite").visible)
        tap("studioUnlink_"+door)
        tryVerify(()=>!channel.office.rooms[0].doors?.length)
        verify(channel.closeChat(to))
        verify(channel.removeChannel(to))
    }

    function test_studioMapHidesUnapprovedRoomsAndForgetsRevokedPreviews() {
        verify(session.setLanguage("de"))
        verify(fixtures.startHost())
        const home=channel.ownId, guest=remoteChannel.ownId
        const archive=channel.addOwnedChannel("Archiv"), cafe=channel.addOwnedChannel("Café")
        verify(!!archive && !!cafe)
        verify(channel.decide(guest,true))
        verify(channel.ownChannel(cafe).decide(guest,true))
        verify(channel.joinSaved(home))
        tryVerify(()=>channel.office.rooms?.length===3)
        verify(channel.officeAction(home,{op:"link",room:0,to:archive,door:4,side:1}))
        tryVerify(()=>channel.office.rooms[1].parent===0)
        controllerView.width=960;controllerView.height=740
        controllerView.show();controllerView.chatExpanded=true
        verify(remoteChannel.join(home,"127.0.0.1",channel.servicePort))
        const child=name=>visualChild(controllerView.contentItem,name)
        function press(key) {
            tryVerify(()=>!!child(key)?.visible && child(key).enabled,5000,key)
            verify(waitForPolish(controllerView))
            verify(waitForFrame(controllerView.contentItem))
            mouseClick(child(key))
        }
        tryVerify(()=>controllerView.studioSelected && remoteChannel.chatHostId===home && remoteChannel.chatReady)
        openStudioMap(controllerView)
        tryCompare(child("studio"),"tool","map")
        tryVerify(()=>!!child("mapRoom_2")?.visible)
        verify(!child("mapRoom_1"))
        verify(channel.ownChannel(archive).decide(guest,true))
        tryVerify(()=>!!child("mapRoom_1")?.visible)
        press("closeMap")
        mouseWheel(child("studio"),180,300,0,-2400)
        tryVerify(()=>!!child("studioAdjacent_1")?.visible)
        verify(channel.ownChannel(archive).setBlocked(guest,true))
        tryVerify(()=>!child("studioAdjacent_1"))
        verify(child("studioDoor_1")?.visible)
        tryVerify(()=>child("studioPassage_1")?.vault && !child("studioPassage_1").joined)
        const locked=child("studioPassage_1")
        const frame=child("studio")
        tryVerify(()=>locked.mapToItem(frame,locked.width,0).x<=frame.width,3000,"The entire locked door must fit in the overview")
        if(imageDirectory.length){
            verify(waitForFrame(controllerView.contentItem))
            verify(fixtures.saveWindow(controllerView,imageDirectory+"/studio-locked.png"))
        }
        openStudioMap(controllerView)
        tryCompare(child("studio"),"tool","map")
        tryVerify(()=>!!child("mapRoom_2")?.visible)
        verify(!child("mapRoom_1"))
        press("mapRoom_2")
        tryCompare(remoteChannel,"joinedHostId",cafe)
    }

    function test_studioKnockKeepsTheOriginalOfficeAndChatUntilAdmission_data() {
        return [{tag:"denied"},{tag:"cancel",cancel:true},{tag:"password",password:true,cancel:true},
                {tag:"wrongPassword",password:true,wrong:true}]
    }
    function test_studioKnockKeepsTheOriginalOfficeAndChatUntilAdmission(data) {
        if(!supporterLicense.directDistribution)return
        verify(session.setLanguage("de"))
        verify(fixtures.startHost());verify(fixtures.setSupporter(true))
        const origin=channel.ownId, guest=remoteChannel.ownId
        const destination=channel.addOwnedChannel("Archiv")
        verify(!!destination)
        const archive=channel.ownChannel(destination)
        if(data.password) {
            verify(archive.setHostPassword("winterpark"))
            tryCompare(archive,"passwordBusy",false)
        }
        verify(channel.joinSaved(origin))
        tryVerify(()=>channel.office.host===origin && channel.office.rooms?.length===2 && !!channel.office.people?.[channel.ownId]?.edit)
        verify(channel.officeAction(origin,{op:"link",room:0,to:destination,door:4,side:0}))
        tryVerify(()=>channel.office.rooms[1]?.parent===0)
        verify(channel.decide(guest,true))
        controllerView.width=390;controllerView.height=768
        controllerView.show();controllerView.chatExpanded=true
        verify(remoteChannel.join(origin,"127.0.0.1",channel.servicePort))
        const child=name=>visualChild(controllerView.contentItem,name)
        tryVerify(()=>controllerView.studioSelected && child("studio")?.visible)
        let studio=child("studio"), draft=child("chatDraft")
        draft.text="Bis gleich"
        verify(waitForPolish(controllerView))
        verify(waitForFrame(studio))
        verify(studio.fit>0)
        mouseWheel(studio,180,300,0,-2400)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const sign=child("studioDoor_1")
        verify(sign?.visible)
        verify(!child("studioAdjacent_1"))
        verify(!studio.rooms[1].w && !studio.rooms[1].theme)
        verify(!archive.requests.some(r=>r.id===guest))
        mouseClick(sign)
        if(data.password) {
            tryCompare(remoteChannel,"passwordRequired",true)
            tryVerify(()=>!!visualChild(studio,"joinPasswordValue")?.visible)
            const field=visualChild(studio,"joinPasswordValue")
            compare(field.echoMode,TextInput.Password)
            verify(!findChild(controllerView,"joinPasswordDialog").visible)
            verify(!archive.requests.length)
            compare(remoteChannel.joinedHostId,origin)
            verify(waitForFrame(controllerView.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(controllerView,imageDirectory+"/studio-password.png"))
            const submit=visualChild(studio,"submitChannelPassword")
            field.text=data.wrong?"mistake":"winterpark"
            mouseClick(submit)
            if(data.wrong) {
                tryVerify(()=>field.visible && !field.text && remoteChannel.passwordRetrySeconds>0)
                verify(!archive.requests.length)
                compare(remoteChannel.joinedHostId,origin)
                field.text="corrected"
                verify(!submit.enabled)
                mouseClick(visualChild(studio,"cancelChannelPassword"))
                tryVerify(()=>!remoteChannel.passwordRequired && !studio.office.portalPending && !field.text)
                compare(remoteChannel.chatHostId,origin)
                compare(draft.text,"Bis gleich")
                verify(channel.officeAction(origin,{op:"unlink",room:0,to:destination}))
                tryVerify(()=>channel.office.rooms[1]?.parent===-1)
                return
            }
            tryVerify(()=>!remoteChannel.passwordRequired && !field.visible && !field.text)
        }
        tryVerify(()=>archive.requests.some(r=>r.id===guest))
        tryVerify(()=>sign.enabled && sign.text.includes("◷") && !child("studioCross").visible)
        compare(remoteChannel.chatHostId,origin)
        compare(remoteChannel.joinedHostId,origin)
        verify(studio.visible)
        if(imageDirectory.length) {
            verify(waitForFrame(controllerView.contentItem))
            verify(fixtures.saveWindow(controllerView,imageDirectory+"/studio-wait.png"))
        }
        if(data.cancel) {
            mouseClick(sign)
            tryVerify(()=>!!child("studioCancelPortal")?.visible)
            verify(waitForPolish(controllerView))
            mouseClick(child("studioCancelPortal"))
            tryVerify(()=>archive.requests.length===0)
            tryVerify(()=>!sign.text.includes("◷"))
        } else {
            verify(archive.decide(guest,false))
            tryVerify(()=>sign.enabled && sign.text.includes("⊘"))
            verify(!child("studioCross").visible && !child("studioCancelPortal").visible)
            if(imageDirectory.length) {
                verify(waitForFrame(controllerView.contentItem))
                verify(fixtures.saveWindow(controllerView,imageDirectory+"/studio-denied.png"))
            }
        }
        compare(remoteChannel.chatHostId,origin)
        compare(remoteChannel.joinedHostId,origin)
        compare(draft.text,"Bis gleich")
        verify(channel.officeAction(origin,{op:"unlink",room:0,to:destination}))
        tryVerify(()=>channel.office.rooms[1]?.parent===-1)
    }

    function confirmOfficeRemoval() {
        const dialog=findChild(view,"removeOwnChannelDialog")
        tryCompare(dialog,"opened",true)
        mouseClick(findChild(dialog,"confirmRemoveOwnChannel"))
        tryCompare(dialog,"opened",false)
    }
    function activeOffice(index) {
        const studio=()=>visualChild(view.contentItem,"studio")
        tryVerify(()=>studio()?.visible && studio().at===index && studio().room.id===channel.joinedHostId && channel.chatReady,5000,"Target channel "+index)
        verify(waitForPolish(view))
        return studio()
    }
    function openFreshOffice() {
        verify(fixtures.startHost())
        let host=channel.ownId
        if(supporterLicense.directDistribution) {
            verify(fixtures.setSupporter(true))
            verify(channel.setChannelName("Wildwood"))
        }
        verify(channel.joinSaved(host))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const studio=()=>visualChild(view.contentItem,"studio")
        tryVerify(()=>studio()?.visible && studio().office.host===host)
        return studio()
    }
    function test_studioArtWalksAcrossGardenAndFurnishedInteriorWithoutRepaintingFloor() {
        verify(session.setLanguage("en"))
        resizeGameWindow(1180,850)
        verify(session.setAvatarAnimation("on"))
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function screenshot(name) {
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-art-"+name+".png"))
        }
        function overview() {
            if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>studio.overview && Math.abs(child("studioScene").scale-studio.fit)<.01)
        }
        overview();screenshot("garden")
        const room=studio.rooms.length
        attachTestRoom(studio,"Garden café",1,0,7,[0,1,0,0])
        openStudioRooms()
        verify(fixtures.pressAccessible(child("studioGo_"+room)))
        studio=activeOffice(room)
        overview();screenshot("interior")
        const scene=child("studioScene"), actor=child("studioActor_"+channel.ownId)
        const floor=scene.children.find(item=>item.painted && item.width===scene.width && item.height===scene.height)
        verify(!!floor)
        const move=x=>verify(channel.officeAction(studio.office.host,{op:"move",room:studio.at,x,y:5}))
        move(3);tryCompare(actor,"x",210);wait(180)
        let paints=0,steps=0
        const painted=()=>paints++, moved=()=>steps++
        floor.painted.connect(painted);actor.xChanged.connect(moved)
        try {
            wait(600)
            const idle=[paints,steps]
            paints=0;steps=0
            const began=Date.now()
            move(9);tryCompare(actor,"x",570)
            console.info("Studio floor/position updates: idle 600ms",idle,"walk",[paints,steps],Date.now()-began,"ms")
            compare(idle[0],0);compare(idle[1],0)
            compare(paints,0,"Walking must not repaint the cached room")
            verify(steps>=5)
        } finally {floor.painted.disconnect(painted);actor.xChanged.disconnect(moved)}
        resizeGameWindow(390,760)
        if(studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>!studio.overview && Math.abs(scene.scale-studio.zoom)<.01)
        screenshot("interior-phone")
    }

    function test_studioActionHintIsReadableAndActivatesDevice_data() {
        return [{tag:"desktop",w:1150,h:840},{tag:"touch",w:390,h:760}]
    }
    function test_studioActionHintIsReadableAndActivatesDevice(data) {
        verify(session.setLanguage("en"))
        resizeGameWindow(data.w,data.h)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        const restore=preserveTiles(studio,[[5,4,0],[9,4,0],[8,6,0]])
        const send=a=>verify(channel.officeAction(host,Object.assign({room:0},a)))
        const control=kind=>child("studioUse_"+studio.room.items.findIndex(v=>v[2]===kind && v[1]===(kind===2?6:4) && v[0]===(kind===36?5:kind===51?9:8)))
        const shot=name=>{
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-action-"+data.tag+"-"+name+".png"))
        }
        try {
            for(const item of [[5,4,36,3,0],[9,4,51,2,0],[8,6,2,2,0]])send({op:"place",item})
            send({op:"move",x:7,y:5})
            tryVerify(()=>studio.me.x===7 && studio.me.y===5)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            tryVerify(()=>!!control(36)?.visible && !!control(51)?.visible && !!control(2)?.visible)
            const cabinet=control(36), board=control(51), plant=control(2)
            const picker=findChild(view,"arcadePicker")
            mouseMove(view.contentItem,4,4)
            shot("idle")
            const badge=child("studioActionBadge_"+cabinet.objectName.slice(10))
            verify(!!badge && badge.visible,"An idle Arcade cabinet has a visible action symbol before touch")
            compare(cabinet.Accessible.name,"Arcade")
            verify(board.Accessible.name.length>0 && board.Accessible.name!==cabinet.Accessible.name)
            verify(!plant.enabled)
            verify(!child("studioActionBadge_"+plant.objectName.slice(10))?.visible)
            if(data.tag==="touch") {
                const finger=touchEvent(cabinet)
                finger.press(0,cabinet,cabinet.width/2,cabinet.height/2).commit()
                tryVerify(()=>child("studioInteraction")?.visible)
                shot("pressed")
                finger.release(0,cabinet,cabinet.width/2,cabinet.height/2).commit()
            } else {
                mouseMove(cabinet,cabinet.width/2,cabinet.height/2)
                tryVerify(()=>child("studioInteraction")?.visible)
                shot("pressed")
                verify(fixtures.pressAccessible(cabinet))
            }
            verify(!picker.visible,"Opening waits for the confirmed arrival")
            tryCompare(picker,"opened",true)
            compare(Math.abs(studio.me.x-5)+Math.abs(studio.me.y-4),1)
            picker.close()
            tryCompare(picker,"visible",false)
            if(data.tag==="desktop") {
                mouseMove(view.contentItem,4,4)
                cabinet.forceActiveFocus(Qt.TabFocusReason)
                tryVerify(()=>cabinet.activeFocus && child("studioInteraction").visible)
                keyClick(Qt.Key_Space)
                tryCompare(picker,"opened",true)
                picker.close()
                tryCompare(picker,"visible",false)
            }
        } finally {restore()}
    }

    function test_studioRemovedDeviceDropsItsTargetHighlightImmediately() {
        resizeGameWindow(1150,840)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        const restore=preserveTiles(studio,[[2,4,0],[12,4,0]])
        const send=a=>verify(channel.officeAction(host,Object.assign({room:0},a)))
        const cabinet=()=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===2 && v[1]===4 && v[2]===36))
        try {
            send({op:"place",item:[2,4,36,3,0]});send({op:"place",item:[12,4,51,2,0]})
            send({op:"move",x:12,y:5})
            if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>studio.overview && Math.abs(child("studioScene").scale-studio.fit)<.01)
            const actor=child("studioActor_"+host)
            tryCompare(actor,"x",750)
            tryVerify(()=>!!cabinet()?.visible)
            mouseClick(cabinet())
            tryVerify(()=>child("studioWalkDestination").visible && child("studioInteraction").visible)
            mouseMove(view.contentItem,4,4)
            send({op:"erase",x:2,y:4})
            tryVerify(()=>!cabinet())
            verify(!child("studioInteraction").visible,"A removed target must not highlight a different item while walking")
            verify(child("studioWalkDestination").visible,"Removing an object preserves the confirmed walking destination")
            tryCompare(child("studioWalkDestination"),"visible",false)
            verify(!findChild(view,"arcadePicker").visible)
        } finally {restore()}
    }

    function test_studioDenseDevicesKeepNearestHintAndTouchTarget() {
        resizeGameWindow(390,760)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(),host=channel.ownId
        const child=name=>visualChild(studio,name)
        const restore=preserveTiles(studio,[[5,4,0],[6,4,0],[7,4,0]])
        const index=x=>studio.room.items.findIndex(v=>v[0]===x && v[1]===4 && v[2]===36)
        const badge=x=>child("studioActionBadge_"+index(x))
        const cabinet=x=>child("studioUse_"+index(x))
        try {
            for(const x of [5,6,7])verify(channel.officeAction(host,{op:"place",room:0,item:[x,4,36,3,0]}))
            verify(channel.officeAction(host,{op:"move",room:0,x:7,y:6}))
            tryVerify(()=>studio.me.x===7 && studio.me.y===6 && [5,6,7].every(x=>cabinet(x)?.visible))
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            tryCompare(child("studioActor_"+host),"y",72+6.5*48)
            mouseMove(view.contentItem,4,4)
            if(imageDirectory.length){verify(waitForFrame(view.contentItem));verify(fixtures.saveWindow(view,imageDirectory+"/studio-dense-idle.png"))}
            verify(badge(7).visible && !badge(5).visible && !badge(6).visible,"Only the nearest idle device in the dense group announces an action")
            verify(channel.decide(remoteChannel.ownId,true))
            verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
            tryVerify(()=>remoteChannel.chatReady && !!studio.people[remoteChannel.ownId])
            verify(remoteChannel.officeAction(host,{op:"move",room:0,x:5,y:5}))
            tryVerify(()=>studio.people[remoteChannel.ownId]?.x===5 && studio.people[remoteChannel.ownId]?.y===5)
            tryCompare(child("studioActor_"+remoteChannel.ownId),"x",330)
            tryCompare(child("studioActor_"+remoteChannel.ownId),"y",72+5.5*48)
            const target=cabinet(5),finger=touchEvent(target)
            finger.press(0,target,target.width/2,target.height/2).commit()
            tryVerify(()=>badge(5).visible && child("studioInteraction").target===target)
            if(imageDirectory.length){verify(waitForFrame(view.contentItem));verify(fixtures.saveWindow(view,imageDirectory+"/studio-dense-target.png"))}
            finger.release(0,target,target.width/2,target.height/2).commit()
            const picker=findChild(view,"arcadePicker")
            tryCompare(picker,"opened",true)
            picker.close()
            tryCompare(picker,"visible",false)
        } finally {if(remoteChannel.joined)remoteChannel.leave();restore()}
    }

    function test_studioWalkingSpeedScalesWithDistance() {
        view.width=1280; view.height=840
        const studio=openFreshOffice(), actor=visualChild(studio,"studioActor_"+channel.ownId)
        const move=x=>verify(channel.officeAction(studio.office.host,{op:"move",room:0,x,y:5}))
        move(3)
        tryCompare(actor,"x",210)
        move(4)
        tryCompare(actor,"x",270,550)
        move(11)
        tryVerify(()=>actor.x>270)
        wait(500)
        verify(actor.x>300 && actor.x<675,"A seven-cell walk must still be in progress")
        const position=actor.x
        move(3)
        tryVerify(()=>actor.x<position)
        tryCompare(actor,"x",210)
        const settled=actor.mapToItem(studio,0,0).x
        verify(settled>studio.width*.2 && settled<studio.width*.8,"Player remains in the camera safe area")
        systemAppearance.reducedMotion=true
        move(10)
        tryVerify(()=>actor.x>210 && actor.x<630,800,"Reduced effects keep the actual walk")
        tryCompare(actor,"x",630,3500)
    }
    function test_studioOpeningToolsSettlesOnlyTheScenery() {
        resizeGameWindow(1120,760)
        verify(session.setMotionMode("off"))
        const studio=openFreshOffice(), scene=visualChild(studio,"studioScene")
        view.requestActivate()
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        tryVerify(()=>view.active && studio.entered && studio.arrival===1 &&
                      Math.abs(scene.scale-studio.zoom)<.001 && !scene.arriving)
        const x=scene.x
        mouseMove(studio,studio.width*.88,studio.height*.2)
        tryVerify(()=>studio.drift>.32,1200)
        compare(scene.x,x,"Parallax must not move the floor or its hit targets")
        mouseClick(visualChild(studio,"studio_mood"))
        tryCompare(studio,"tool","mood")
        tryVerify(()=>Math.abs(studio.drift)<.01,900)
        mouseMove(studio,studio.width*.12,studio.height*.2)
        wait(250)
        verify(Math.abs(studio.drift)<.01)
        compare(scene.x,x)
    }

    function test_studioCameraFollowsOnlyBeyondTheSafeArea() {
        view.width=1280; view.height=840
        const studio=openFreshOffice(), host=channel.ownId
        const scene=visualChild(studio,"studioScene"), actor=visualChild(studio,"studioActor_"+host)
        const move=x=>verify(channel.officeAction(host,{op:"move",room:0,x,y:5}))
        move(3)
        tryCompare(actor,"x",210)
        wait(100)
        const atRest=scene.x
        move(4)
        tryCompare(actor,"x",270,550)
        compare(scene.x,atRest,"A short walk inside the safe area must not move the whole room")
        move(13)
        tryVerify(()=>scene.x<atRest-1)
        tryCompare(actor,"x",810)
        const screenX=actor.mapToItem(studio,0,0).x
        verify(screenX>studio.width*.2 && screenX<studio.width*.8,"Camera keeps the player clear of the edges")
        view.width=390
        tryVerify(()=>studio.width<410 && Math.abs(actor.mapToItem(studio,0,0).x-studio.width/2)<studio.width*.27,
                  1500,"A resize keeps the stationary player visible")
        keySequence(StandardKey.ZoomIn)
        tryVerify(()=>Math.abs(scene.scale-studio.zoom)<.01)
        verify(Math.abs(actor.mapToItem(studio,0,0).x-studio.width/2)<studio.width*.27)
    }
    function test_studioOverviewKeepsTheRoomStillWhileWalking() {
        resizeGameWindow(1080,728)
        const studio=openFreshOffice(), host=channel.ownId
        const scene=visualChild(studio,"studioScene"),actor=visualChild(studio,"studioActor_"+host)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>studio.overview && Math.abs(scene.scale-studio.fit)<.00001)
        const left=scene.x,top=scene.y,goal=actor.x>=450?3:11
        verify(channel.officeAction(host,{op:"move",room:0,x:goal,y:5}))
        tryCompare(actor,"x",goal*60+30)
        compare(scene.x,left,"At map fit the walls stay fixed as a person walks across the room")
        compare(scene.y,top)
    }

    function test_studioWalkingKeepsFeetOnPlaneAndSortsResidentsByDepth() {
        resizeGameWindow(1150,840)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
        try {
            tryVerify(()=>remoteChannel.chatReady && !!child("studioActor_"+remoteChannel.ownId))
            const move=(client,x,y)=>verify(client.officeAction(host,{op:"move",room:0,x,y}))
            const actor=child("studioActor_"+host), guest=child("studioActor_"+remoteChannel.ownId)
            const figure=child("studioFigure_"+host)
            move(channel,4,5);move(remoteChannel,7,6)
            tryCompare(actor,"x",270);tryCompare(actor,"y",336)
            tryCompare(guest,"x",450);tryCompare(guest,"y",384)
            for(let i=0;i<5;i++)keySequence(StandardKey.ZoomIn)
            tryVerify(()=>studio.zoom>2)
            const ground=figure.mapToItem(actor,37,86)
            move(channel,10,5)
            const guestName=child("studioNameplate_"+remoteChannel.ownId)
            let largestOffset=0,poses=new Set(),captured=false,faceClear=false
            tryVerify(()=>{
                if(figure.phase>=0) {
                    const contact=figure.mapToItem(actor,37,86)
                    largestOffset=Math.max(largestOffset,Math.hypot(contact.x-ground.x,contact.y-ground.y))
                    poses.add(figure.phase)
                    if(Math.abs(actor.x-guest.x)<28 && guestName.opacity<.25 && !guestName.enabled)faceClear=true
                    if(!captured && actor.x>350 && actor.x<510 && Math.cos(figure.phase)>.85) {
                        captured=true
                        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-walking-zoom.png"))
                    }
                }
                return actor.x===630
            },3500)
            verify(poses.size>=4)
            verify(faceClear,"A nameplate must not cover or intercept clicks on a passing face")
            tryVerify(()=>guestName.enabled && guestName.opacity===1)
            verify(largestOffset<.15,"Walking must not lift or rotate the entire figure off its ground contact")
            verify(actor.z<guest.z,"Residents farther back must appear behind nearer residents")
            move(channel,7,7)
            tryCompare(actor,"y",432)
            verify(actor.z>guest.z)
        } finally {remoteChannel.leave()}
    }

    function test_studioExplicitAvatarMotionShowsEachWalkDespiteSystemReduction() {
        resizeGameWindow(1024,740)
        const previous=session.avatarAnimation
        try {
            systemAppearance.reducedMotion=true
            verify(session.setAvatarAnimation("on"))
            const studio=openFreshOffice(), host=channel.ownId
            const child=name=>visualChild(studio,name)
            verify(channel.decide(remoteChannel.ownId,true))
            verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
            tryVerify(()=>remoteChannel.chatReady && !!child("studioActor_"+remoteChannel.ownId))
            for(const client of [channel,remoteChannel]) {
                const actor=child("studioActor_"+client.ownId), figure=child("studioFigure_"+client.ownId)
                const start=actor.x, x=start>=450?4:10, end=x*60+30
                const positions=new Set(),poses=new Set()
                if(client===channel)mouseClick(child("studioFloor"),end,5*48+24)
                else verify(client.officeAction(host,{op:"move",room:0,x,y:5}))
                tryVerify(()=>studio.people[client.ownId].x===x)
                tryVerify(()=>{
                    if(actor.x!==start && actor.x!==end) positions.add(actor.x)
                    if(figure.phase>=0) {
                        poses.add(figure.phase)
                        if (client===channel && positions.size>1) {
                            const step=Math.abs(actor.x-start)*2*Math.PI/figure.strideLength
                            verify(Math.abs(Math.cos(figure.phase)-Math.cos(step))<.03,
                                   "Feet must follow the actual displacement during acceleration")
                        }
                    }
                    return actor.x===end
                },3500)
                verify(positions.size>=4, "Expected intermediate positions for "+(client===channel?"self":"peer")+", got "+positions.size)
                verify(poses.size>=3, "The figure should take steps during the walk")
                compare(figure.phase,-1)
                verify(child("studioPortrait_"+client.ownId).animated)
            }
            verify(session.setAvatarAnimation("system"))
            tryVerify(()=>!child("studioPortrait_"+host).animated)
            verify(channel.officeAction(host,{op:"move",room:0,x:7,y:5}))
            tryVerify(()=>child("studioFigure_"+host).phase>=0,1000,"Reduced ambient motion must still show footfalls")
            tryCompare(child("studioActor_"+host),"x",450,3000)
            const mark=child("studioArrival")
            verify(!!mark?.visible,"Walking still identifies the arrival tile")
            tryCompare(mark,"visible",false,1200)
        } finally {
            if(remoteChannel.joined)remoteChannel.leave()
            session.setAvatarAnimation(previous)
            systemAppearance.reducedMotion=false
        }
    }
    function test_studioPausesHiddenPortraitsAndStopsWalkingAtRest() {
        resizeGameWindow(390,760)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
        try {
            tryVerify(()=>remoteChannel.chatReady && !!child("studioActor_"+remoteChannel.ownId))
            const move=(client,x)=>verify(client.officeAction(host,{op:"move",room:0,x,y:5}))
            const actor=child("studioActor_"+host), guest=child("studioActor_"+remoteChannel.ownId)
            const localPortrait=child("studioPortrait_"+host), hiddenPortrait=child("studioPortrait_"+remoteChannel.ownId)
            move(channel,2); move(remoteChannel,13)
            tryCompare(actor,"x",150); tryCompare(guest,"x",810)
            tryCompare(guest,"visible",false)
            let visibleTicks=0,hiddenTicks=0,positions=0
            const localTick=()=>++visibleTicks, hiddenTick=()=>++hiddenTicks, step=()=>++positions
            localPortrait.animationTimeChanged.connect(localTick)
            hiddenPortrait.animationTimeChanged.connect(hiddenTick)
            actor.xChanged.connect(step)
            try {
                wait(600)
                const idle=[visibleTicks,hiddenTicks,positions]
                visibleTicks=0;hiddenTicks=0;positions=0
                move(channel,5)
                tryCompare(actor,"x",330)
                const walking=[visibleTicks,hiddenTicks,positions]
                console.info("Office idle 600ms (visible/hidden portrait ticks, movement updates)",idle,
                             "walking 3 cells",walking)
                verify(idle[0]>0 && walking[0]>0,"Visible portraits keep their configured animation")
                compare(idle[2],0,"Stationary residents do not receive position updates")
                verify(walking[2]>=3,"The actor takes intermediate steps")
                compare(idle[1],0,"Offscreen portraits must not receive the shared avatar clock while idle")
                compare(walking[1],0,"Walking elsewhere must not wake an offscreen portrait")
                move(remoteChannel,5)
                tryCompare(guest,"visible",true)
                const returned=hiddenTicks
                tryVerify(()=>hiddenTicks>returned+1,3000,"A returning resident resumes portrait animation")
            } finally {
                localPortrait.animationTimeChanged.disconnect(localTick)
                hiddenPortrait.animationTimeChanged.disconnect(hiddenTick)
                actor.xChanged.disconnect(step)
            }
        } finally {remoteChannel.leave()}
    }

    function test_studioWalkShowsDestinationAndArrivalWithoutStaleMarkers() {
        resizeGameWindow(1280,840)
        verify(session.setAvatarAnimation("on"))
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(studio,name)
        const actor=child("studioActor_"+host)
        const floor=child("studioFloor")
        verify(channel.officeAction(host,{op:"move",room:0,x:3,y:5}))
        tryCompare(actor,"x",210)
        const marker=child("studioWalkDestination"), arrival=child("studioArrival")
        verify(marker && !marker.visible)
        mouseClick(floor,10.5*60,5.5*48)
        tryVerify(()=>marker.visible && actor.x>210 && actor.x<630)
        compare(marker.x+marker.width/2,630)
        compare(marker.y+marker.height/2,72+5.5*48)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-walk-destination.png"))
        }
        mouseClick(floor,4.5*60,5.5*48)
        tryVerify(()=>marker.visible && marker.x+marker.width/2===270)
        tryCompare(actor,"x",270)
        tryCompare(marker,"visible",false)
        verify(arrival.visible,"Completed movement highlights the actual arrival tile")
        tryCompare(arrival,"visible",false,1200)
        systemAppearance.reducedMotion=true
        verify(session.setAvatarAnimation("system"))
        mouseClick(floor,6.5*60,5.5*48)
        tryVerify(()=>marker.visible)
        tryCompare(actor,"x",390,2500)
        verify(!marker.visible && arrival.visible)
    }

    function test_studioMovementLeavesTheFloorPlanAlone() {
        view.width=1280;view.height=840
        let studio=openFreshOffice(), host=studio.office.host
        const send=a=>verify(channel.officeAction(host,Object.assign({room:0},a)))
        const count=studio.rooms.length
        send({op:"room",side:1,door:5,name:"East",theme:1,w:9,h:8})
        tryVerify(()=>studio.rooms.length===count+1)
        let changes=0
        const changed=()=>++changes
        studio.roomsChanged.connect(changed)
        try {
            send({op:"move",x:8,y:5})
            tryVerify(()=>studio.me.x===8)
            send({op:"move",x:6,y:5})
            tryVerify(()=>studio.me.x===6)
            compare(changes,0,"Walking must not invalidate the room list")
        } finally { studio.roomsChanged.disconnect(changed) }
        send({op:"jump",to:count,x:3,y:3})
        studio=activeOffice(count)
        compare(studio.title,"East")
        verify(channel.officeAction(studio.room.id,{op:"resize",room:count,w:10,h:8,name:"West",theme:1}))
        tryCompare(studio,"title","West")
        compare(studio.room.w,10)
        compare(channel.ownedChannels[count].name,"West")
    }
    function test_studioEachDirectionLinksBackToTheSameDoor() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        view.width=1280;view.height=850
        let studio=openFreshOffice(), host=studio.office.host
        const first=studio.rooms.length
        for(let side=0;side<4;++side) {
            verify(channel.officeAction(host,{op:"room",room:0,side,door:side%2?5:7,
                name:["Nord","Ost","Süd","West"][side],theme:1,w:9,h:7,style:[0,0,0,side],furnish:true}))
            tryVerify(()=>studio.rooms.length===first+side+1)
        }
        const child=name=>visualChild(view.contentItem,name)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        for(let i=0;i<4;i++) {
            const destination=child("studioAdjacent_"+(first+i))
            const threshold=child("studioPassage_"+(first+i))
            verify(!!threshold && !!destination && threshold.visible)
            const middle=threshold.mapToItem(child("studioScene"),threshold.width/2,threshold.height/2)
            const surface=child("studioScene")
            const seam=[27,surface.width,surface.height+27,0][i]
            fuzzyCompare(i%2?middle.x:middle.y,seam,0.5,"Door must bisect the two floor edges")
            const overlap=threshold.mapToItem(destination,0,0,threshold.width,threshold.height)
            verify(overlap.x<destination.width && overlap.y<destination.height &&
                   overlap.x+overlap.width>0 && overlap.y+overlap.height>0,
                   "The walkable threshold must reach the adjacent floor in direction "+i)
        }
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-doors.png"))
            studio.changeZoom(1.86)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-door-detail.png"))
            keyClick(Qt.Key_0,Qt.ControlModifier)
        }
        for(let i=0;i<4;++i) {
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
            const through=[], actor=()=>child("studioActor_"+channel.ownId)
            function track() {
                if(studio.at!==first+i || !actor()?.walking)return
                const a=actor(),point=a.mapToItem(studio,0,0)
                through.push({coord:i%2?a.x:a.y,x:point.x,y:point.y})
            }
            view.afterAnimating.connect(track)
            try {
                mouseClick(child("studioDoor_"+(first+i)))
                studio=activeOffice(first+i)
                tryVerify(()=>!!actor() && !actor().walking && !studio.doorWalk)
            } finally {view.afterAnimating.disconnect(track)}
            const span=Math.abs((through[0]?.coord||0)-(through[through.length-1]?.coord||0))
            verify(through.length>=3 && span>(i%2?34:90),"Must walk through the complete threshold "+i+" across "+through.length+" frames, distance "+span)
            verify(!child("studioTeleport")?.visible)
            studio=activeOffice(first+i)
            if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>!studio.walkingTo && Math.abs(child("studioScene").scale-studio.fit)<.01)
            if(imageDirectory.length && i===1) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/studio-back.png"))
            }
            mouseClick(child("studioDoor_0"))
            studio=activeOffice(0)
            if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
            verify(waitForFrame(studio))
        }
    }
    function test_studioDoorShowsOnlyCurrentOccupants() {
        verify(fixtures.startHost())
        const host=channel.ownId
        verify(channel.joinSaved(host))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        tryVerify(()=>visualChild(view.contentItem,"studio")?.visible)
        let studio=visualChild(view.contentItem,"studio")
        const next=studio.rooms.length
        verify(channel.officeAction(host,{op:"room",room:0,side:1,door:5,name:"East",theme:1,w:9,h:8}))
        tryVerify(()=>studio.rooms.length===next+1)
        verify(fixtures.populateMembers(2))
        tryVerify(()=>Object.keys(studio.people).length===3)
        verify(channel.officeAction(host,{op:"jump",room:0,to:next,x:2,y:3}))
        const there=activeOffice(next)
        tryVerify(()=>Object.keys(there.people).length===1)
        verify(!visualChild(there,"studioDoorCount_0"))
        verify(fixtures.populateMembers(0))
    }
    function test_studioBrieflyRetainsNeighborAtCameraEdge() {
        if (Qt.platform.os==="android" || Qt.platform.os==="ios")skip("Desktop camera width")
        // Move the entire east room past the edge, including the camera safe area.
        view.width=980;view.height=840
        let studio=openFreshOffice(), host=studio.office.host
        const count=studio.rooms.length
        const send=a=>verify(channel.officeAction(host,Object.assign({room:0},a)))
        const neighbor=()=>visualChild(studio,"studioAdjacent_"+count)
        const actor=()=>visualChild(studio,"studioActor_"+channel.ownId)
        send({op:"room",side:1,door:5,name:"East",theme:1,w:9,h:8})
        tryVerify(()=>studio.rooms.length===count+1)
        send({op:"move",x:12,y:5})
        tryVerify(()=>Math.abs(actor().x-750)<1 && !!neighbor()?.visible)
        const initial=neighbor()
        send({op:"move",x:3,y:5})
        tryVerify(()=>Math.abs(actor().x-210)<1)
        verify(!!initial,"The adjacent room was released before the walk finished")
        verify(!initial.visible,"The east room stays on screen at "+initial.mapToItem(studio,0,0).x+"/"+studio.width)
        verify(initial===neighbor(),"Keep the neighbor for the return trip")
        send({op:"move",x:12,y:5})
        tryVerify(()=>Math.abs(actor().x-750)<1)
        verify(initial && initial===neighbor())
        send({op:"move",x:3,y:5})
        tryVerify(()=>!neighbor(),3500,"Release rooms after the camera settles")
    }
    function test_studioPetMovesItsFeetWithoutIdleBodyRepaints_data() {
        return [{tag:"dog",kind:2},{tag:"rabbit",kind:3}]
    }
    function test_studioPetMovesItsFeetWithoutIdleBodyRepaints(data) {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        resizeGameWindow(1150,840)
        let studio=openFreshOffice()
        const room=studio.rooms.length, child=name=>visualChild(studio,name)
        attachTestRoom(studio,"Pet room",1,0,7,[0,1,0,0],false)
        openStudioRooms()
        verify(fixtures.pressAccessible(visualChild(view.contentItem,"studioGo_"+room)))
        studio=activeOffice(room)
        const send=a=>verify(channel.officeAction(studio.office.host,Object.assign({room},a)))
        send({op:"move",x:7,y:3})
        tryCompare(child("studioActor_"+channel.ownId),"x",450)
        const west=data.kind===2, start=west?9:5, bowl=west?5:9
        send({op:"group",items:[[start,4,100,4,0,0],[bowl,4,99,5,0,0]]})
        tryVerify(()=>studio.room.items.some(v=>v[2]===100) && studio.room.items.some(v=>v[2]===99))
        send({op:"pet",slot:0,kind:data.kind,before:0})
        tryVerify(()=>child("studioPet_0")?.visible)
        const pet=child("studioPet_0"), body=pet.children.find(item=>item.painted && item.width===72)
        verify(!!body)
        compare(pet.cell,room*1200+160+start)
        verify(waitForFrame(view.contentItem))
        let paints=0, hopped=false, shot=false
        const painted=()=>paints++
        body.painted.connect(painted)
        try {
            wait(200)
            compare(paints,0)
            for(let i=0;i<3;i++)keySequence(StandardKey.ZoomIn)
            send({op:"lure",x:bowl,y:4})
            tryVerify(()=>pet.walking)
            tryVerify(()=>{
                if(body.y<-15)hopped=true
                if(!shot && pet.walking && pet.visible && !pet.lift && !pet.landing && pet.fraction>.25 && pet.fraction<.75) {
                    shot=true
                    if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-pet-walk-"+data.tag+".png"))
                }
                return !pet.walking
            },6000)
            verify(shot,"The companion takes visible steps across the floor")
            compare(body.transform[0].xScale<0,west,"A pet stops facing the direction it approached from")
            compare(hopped,data.kind===3,"Rabbits add a hop to each stride")
            verify(paints>=3,"A walking pet renders intermediate footfalls")
            verify(waitForFrame(view.contentItem))
            paints=0;wait(200)
            compare(paints,0,"A stationary pet must not repaint its body")
        } finally {body.painted.disconnect(painted)}
    }

    function test_studioQuietPetLeavesThroughAnInteriorDoorWithoutMovingTheCaller() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        verify(session.setLanguage("de"))
        view.width=1280;view.height=840
        const child=name=>visualChild(view.contentItem,name)
        let studio=openFreshOffice()
        const send=a=>verify(channel.officeAction(studio.office.host,a))
        const before=studio.rooms.length
        // Painting a floor must not keep the east door from following a resize.
        send({op:"tile",room:0,tile:[2,2,6]})
        tryVerify(()=>studio.room.tiles?.[2*studio.room.w+2]==="6")
        send({op:"room",room:0,side:1,door:4,name:"Garden",theme:1,w:9,h:8})
        tryVerify(()=>studio.rooms.length===before+1)
        send({op:"place",room:0,item:[11,4,100,4,0,0]})
        tryVerify(()=>studio.room.items.some(v=>v[2]===100))
        send({op:"pet",room:0,slot:0,kind:3,before:0})
        tryVerify(()=>!!child("studioPet_0")?.visible)
        const rabbit=child("studioPet_0")
        // A person taking the resting spot prompts a quiet animal to find another.
        send({op:"move",room:0,x:11,y:4})
        tryVerify(()=>rabbit.walking)
        // The east door moves two cells while the rabbit is on its way.
        const wider=studio.room.w+2
        send({op:"resize",room:0,w:wider,h:studio.room.h,name:studio.room.name,theme:studio.room.theme})
        tryVerify(()=>studio.room?.w===wider)
        compare(studio.room.tiles[2*wider+2],"6")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        tryVerify(()=>studio.office.trips[0].slice(4).includes(4*40+wider-1),1800)
        // Observe an intermediate position between the two tile centres at the door.
        const edge=wider*60
        let crossed=false
        tryVerify(()=>{
            if(rabbit.visible && rabbit.x>edge-48 && rabbit.x<edge)crossed=true
            return rabbit.visible && rabbit.x>=edge+60
        },6000)
        if(!Theme.reducedMotion)verify(crossed,"Pet skipped the door threshold")
        compare(studio.at,0)
        compare(studio.me.x,11)
        compare(studio.me.y,4)
        verify(!rabbit.enabled)
        const bed=child("studioUse_"+studio.room.items.findIndex(item=>item[2]===100))
        verify(!bed.enabled) // A bed cannot call an animal through a wall.
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-pet-door.png"))
        }
        send({op:"erase",room:0,x:11,y:4})
        send({op:"resize",room:0,w:wider-2,h:studio.room.h,name:studio.room.name,theme:studio.room.theme})
        tryVerify(()=>studio.room.w===wider-2 && !studio.room.items.some(v=>v[0]===11 && v[1]===4 && v[2]===100))
    }

    function test_studioCatWaitsBeforeSleepingOnALapAndStaysWhenThePersonStands() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        verify(session.setLanguage("de"))
        view.width=1280;view.height=840
        const child=name=>visualChild(view.contentItem,name)
        let studio=openFreshOffice()
        const send=a=>verify(channel.officeAction(studio.office.host,a))
        send({op:"place",room:0,item:[4,4,100,4,0,0]})
        send({op:"pet",room:0,slot:0,kind:1,before:0})
        tryVerify(()=>!!child("studioPet_0")?.visible)
        const cat=child("studioPet_0")
        compare(cat.cell,164)
        send({op:"move",room:0,x:4,y:3,sit:true})
        tryVerify(()=>studio.me.sit)
        const start=channel.officeNow()
        tryVerify(()=>cat.walking || cat.cell===124,12500)
        verify(channel.officeNow()-start>=3000)
        tryVerify(()=>cat.cell===124 && cat.snoozing && cat.onLap)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-lap.png"))
        }
        send({op:"move",room:0,x:6,y:4})
        tryVerify(()=>!studio.me.sit && !cat.onLap)
        compare(cat.cell,124)
        verify(cat.snoozing)
        // Do not leave a second equally attractive bed for another animal.
        send({op:"erase",room:0,x:4,y:4})
        tryVerify(()=>!studio.room.items.some(v=>v[0]===4 && v[1]===4 && v[2]===100))
    }

    function test_studioBusyOfficeConvergesWithEightMovingResidents() {
        if (!supporterLicense.directDistribution) skip("Requires a supporter host")
        view.width=1280
        view.height=840
        const studio=openFreshOffice(), host=channel.ownId
        const guests=fixtures.officeGuests(7)
        compare(guests.length,7)
        try {
            for (let i=1;i<32;++i) verify(channel.addOwnedChannel("Atrium "+i).length>0)
            tryVerify(()=>studio.rooms.length===32,9000)
            for (const guest of guests) {
                verify(channel.decide(guest.ownId,true))
                verify(guest.join(host,"127.0.0.1",channel.servicePort))
                tryVerify(()=>guest.joined && guest.chatReady)
            }
            const clients=[channel,...guests]
            tryVerify(()=>clients.every(c=>Object.keys(c.office.people||{}).length===8),9000)
            for (let i=0;i<8;i++) {
                if (i===4) wait(1100) // Four edits per burst, below the server's edit rate limit.
                verify(channel.officeAction(host,{op:"pet",room:0,slot:i,kind:i+1,before:0}))
            }
            tryVerify(()=>clients.every(c=>c.office.pets?.[7]===8))
            const rounds=6
            for (let step=0;step<rounds;step++) {
                for (let i=0;i<clients.length;i++)
                    verify(clients[i].officeAction(host,{op:"move",room:0,x:3+i,y:step%2?4:6}))
                tryVerify(()=>clients.every(c=>clients.every((p,i)=>{
                    const pos=c.office.people[p.ownId]
                    return pos && pos.x===3+i && pos.y===(step%2?4:6)
                })),5000)
            }
            tryVerify(()=>clients.every((c,i)=>{
                const actor=visualChild(studio,"studioActor_"+c.ownId)
                return actor && Math.abs(actor.x-(3.5+i)*60)<1 && Math.abs(actor.y-(72+48*4.5))<1
            }))
            verify(waitForFrame(view.contentItem))
            const plates=clients.map(c=>visualChild(studio,"studioNameplate_"+c.ownId))
            for (const plate of plates) {
                verify(plate.visible)
                for (const other of plates) {
                    if (plate===other) continue
                    const pos=other.mapToItem(plate,0,0)
                    verify(pos.x>=plate.width || pos.x+other.width<=0 ||
                           pos.y>=plate.height || pos.y+other.height<=0,"Resident names overlap")
                }
            }
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-eight-moving.png"))
        } finally { fixtures.officeGuests(0) }
    }

    function test_studioEightResidentsCanShareOneRoom() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        verify(session.setLanguage("de"))
        view.width=390;view.height=760
        const child=name=>visualChild(view.contentItem,name)
        let studio=openFreshOffice()
        const press=key=>{
            verify(waitForPolish(view))
            const item=child(key)
            verify(item && item.enabled && item.visible,key)
            mouseClick(item)
        }
        if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        press("studio_pets")
        const start=channel.officeNow()
        for(let i=0;i<8;i++) {
            // Stay inside the host's five layout changes per second.
            if(i===4)tryVerify(()=>channel.officeNow()-start>1100)
            press("studioPetSlot_"+i)
            press("studioPick_"+(i+1))
            tryVerify(()=>studio.office.pets[i]===i+1)
        }
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-eight-phone.png"))
        }
        press("studio_pets")
        const occupied=new Set()
        for(let i=0;i<8;i++) {
            const pet=child("studioPet_"+i)
            verify(pet.visible)
            occupied.add(pet.x+","+pet.y)
        }
        compare(occupied.size,8)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-eight.png"))
        }
    }

    function test_studioSharedPetSlotsUseGlobalSoundControls() {
        if(!supporterLicense.directDistribution)skip("Requires a supporter host")
        verify(session.setLanguage("de"))
        view.width=1280;view.height=915
        const child=name=>visualChild(view.contentItem,name)
        let studio=openFreshOffice()
        function press(key) {
            verify(waitForPolish(view))
            const item=child(key)
            verify(item && item.enabled && item.visible,key)
            mouseClick(item)
        }
        function shot(file) {
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/"+file+".png"))
        }
        const accessories=[[5,4,100,4,0,0],[6,4,99,5,0,0],[9,6,101,2,0,0]]
        verify(channel.officeAction(studio.office.host,{op:"group",room:0,items:accessories}))
        tryVerify(()=>accessories.every(item=>studio.room.items.some(it=>it[2]===item[2])))
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        press("studio_pets")
        for(const [index,kind] of [1,2,3].entries()) {
            press("studioPetSlot_"+index)
            press("studioPick_"+kind)
            tryVerify(()=>studio.office.pets?.[index]===kind)
            tryVerify(()=>!!child("studioPet_"+index)?.visible)
        }
        verify(!!child("studioPetSlot_7") && !child("studioPetSlot_8"))
        verify(!/[0-9]/.test(child("studioPetSlot_0").text))
        verify(!/[0-9]/.test(child("studioPetSlot_7").text))
        shot("studio-kennel")
        press("studio_pets")
        press("studioPetTouch_1")
        tryVerify(()=>!!child("studioPetHeart_1")?.visible)
        tryVerify(()=>!!child("studioPetVisitor_1")?.visible)
        shot("studio-pets")
        const position=[studio.me.x,studio.me.y]
        press("studioUse_"+studio.room.items.findIndex(item=>item[2]===99))
        tryVerify(()=>!!child("studioPetHeart_0")?.visible)
        compare([studio.me.x,studio.me.y],position)
        view.width=390;view.height=760
        tryVerify(()=>studio.width>300 && studio.width<=390)
        verify(waitForFrame(view.contentItem))
        press("studio_mood")
        verify(!child("studioVolume") && !child("studioRain"))
        press("studio_pets")
        shot("studio-kennel-phone")
        press("studioPick_0")
        tryVerify(()=>studio.office.pets[2]===0 && !child("studioPet_2").visible)
        compare(studio.office.pets.join(","),"1,2,0,0,0,0,0,0")
    }

    function test_studioAvatarStaysInPlaceWhenOthersJoinAndLeave() {
        resizeGameWindow(980,710)
        const studio=openFreshOffice(),host=channel.ownId
        const avatar=id=>visualChild(studio,"studioActor_"+id)
        tryVerify(()=>!!avatar(host)?.visible)
        const own=avatar(host)
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
        tryVerify(()=>!!avatar(remoteChannel.ownId))
        verify(own && own===avatar(host),"Joining must not restart another person's walk")
        verify(remoteChannel.leave())
        tryVerify(()=>!avatar(remoteChannel.ownId))
        verify(own && own===avatar(host),"Leaving must not recreate other people")
    }
    function test_studioFurnitureSurvivesNeighbourEdits() {
        resizeGameWindow(980,710)
        const studio=openFreshOffice(), host=channel.ownId
        function add(x) {
            verify(channel.officeAction(host,{op:"place",room:0,item:[x,1,51,3,0,0]}))
            const index=()=>studio.room.items.findIndex(it=>it[0]===x && it[2]===51)
            tryVerify(()=>index()>=0 && !!visualChild(studio,"studioUse_"+index())?.visible)
            return visualChild(studio,"studioUse_"+index())
        }
        const original=add(7), name=original.objectName
        add(9)
        verify(original && original===visualChild(studio,name),"Adding a neighbour must keep the drawing surface")
        verify(waitForFrame(view.contentItem))
        mousePress(original)
        tryVerify(()=>!!visualChild(studio,"studioInteraction")?.visible,600,"Identify the item before using it")
        if(imageDirectory.length) {
            verify(waitForPolish(view)); wait(175); verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/office-interaction.png"))
        }
        mouseRelease(original)
        tryVerify(()=>!!visualChild(studio,"studioPaper")?.visible)
        mouseClick(visualChild(studio,"studioPaperClose"))
        for(const x of [7,9])verify(channel.officeAction(host,{op:"erase",room:0,x,y:1}))
    }
    function test_studioWallMirrorsShareOneLivePreview() {
        resizeGameWindow(980,710)
        const studio=openFreshOffice(),host=channel.ownId
        for(const x of [5,7,9])verify(channel.officeAction(host,{op:"place",room:0,item:[x,1,51,3,0,0]}))
        const wall=x=>visualChild(studio,"studioThumbnail_"+studio.room.items.findIndex(it=>it[0]===x && it[2]===51))
        tryVerify(()=>[5,7,9].every(x=>wall(x)?.visible))
        verify(waitForFrame(view.contentItem))
        const stroke=[-26041,101360], other=[-26081,101200]
        verify(channel.officeAction(host,{op:"ink",room:0,points:stroke}))
        tryCompare(studio,"sheet",stroke)
        verify(channel.officeAction(host,{op:"ink",room:0,points:other}))
        tryCompare(studio,"sheet",stroke.concat(other))
        tryVerify(()=>wall(5)?.source?.points.length===4,2000)
        verify(wall(5).source===wall(7).source && wall(7).source===wall(9).source && !!wall(5).source,
               "Visible frames must share the same drawing")
        // The current stroke list can arrive before the painted texture on a GPU.
        const hasDrawing=board=>{
            const paper=fixtures.renderedColor(board,6,6)
            const far=fixtures.renderedColor(board,74,42)
            const line=fixtures.renderedColor(board,40,23.5)
            return paper.r>.9 && paper.g>.86 && far.r>.9 && far.b>.78 && far.g>.86 && line.r<paper.r-.1
        }
        tryVerify(()=>[5,7,9].every(x=>hasDrawing(wall(x))),2500,"Every visible wall must show ink on paper")
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/office-mirrors.png"))
        verify(channel.officeAction(host,{op:"undoInk",room:0}))
        tryCompare(studio,"sheet",stroke)
        tryVerify(()=>[5,7,9].every(x=>wall(x)?.source?.points.length===2),2000)
        verify(channel.officeAction(host,{op:"undoInk",room:0}))
        for(const x of [5,7,9])verify(channel.officeAction(host,{op:"erase",room:0,x,y:1}))
    }
    function test_studioWhiteboardRemainsAccessibleWithFiftyPeople() {
        resizeGameWindow(390,790)
        openFreshOffice()
        const host=channel.ownId,child=name=>visualChild(view.contentItem,name)
        verify(fixtures.populateMembers(49))
        tryVerify(()=>channel.participants.length===50,20000)
        // The channel roster and the visible office arrive separately on reconnect.
        tryVerify(()=>channel.joined && child("studio")?.visible &&
                  child("studio").office.host===host && !!child("studio").office.people?.[host])
        const studio=child("studio"),x=studio.me.x,y=studio.me.y
        const restore=preserveTiles(studio,[[x,y,0]])
        try {
            verify(channel.officeAction(host,{op:"place",room:0,item:[x,y,51,3,0,0]}))
            const target=()=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===x && v[1]===y && v[2]===51))
            tryVerify(()=>!!target()?.visible)
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/people.png"))
            mouseClick(target())
            tryVerify(()=>!!child("studioPaper")?.visible,2500,"The standing crowd must not intercept the board")
            mouseClick(child("studioPaperClose"))
        } finally {restore()}
    }
    function test_studioWhiteboardZoomKeepsShapesAndTextInBoardCoordinates() {
        resizeGameWindow(1120,760)
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(view.contentItem,name)
        const restore=preserveTiles(studio,[[7,1,0]])
        try {
            verify(channel.officeAction(host,{op:"place",room:0,item:[7,1,51,3,0,0]}))
            const target=()=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===7 && v[1]===1 && v[2]===51))
            tryVerify(()=>!!target()?.visible)
            mouseClick(target())
            tryVerify(()=>!!child("studioPaper")?.visible)
            const paper=child("studioPaper"), camera=child("arcadeViewport_paper")
            verify(!!camera,"Use the shared camera for zoom and pan")
            const centre=paper.mapToItem(camera,paper.width/2,paper.height/2)
            mouseWheel(camera,centre.x,centre.y,0,240)
            tryVerify(()=>camera.zoom>1.3)
            verify(!!child("studioFreehand")?.picked)
            mouseClick(child("studioLine"))
            mouseClick(child("studioPen_2"))
            verify(child("studioLine").picked)
            mouseDrag(paper,paper.width*.4,paper.height*.4,paper.width*.2,0,Qt.LeftButton,Qt.NoModifier,150)
            const mark=()=>channel.office.rooms[0].ink||[]
            tryVerify(()=>mark().length===2)
            verify(mark()[0]<-paper.penStride && mark()[1]>0)
            mouseClick(child("studioPaperUndo"))
            tryVerify(()=>!mark().length)
            mouseClick(child("studioFreehand"))
            mouseClick(child("studioPen_0"))
            mouseDrag(paper,paper.width*.4,paper.height*.4,paper.width*.2,0,Qt.LeftButton,Qt.NoModifier,150)
            tryVerify(()=>mark().length>2)
            mouseClick(child("studioPaperUndo"))
            tryVerify(()=>!mark().length)
            mouseClick(child("studioBox"))
            mouseDrag(paper,paper.width*.4,paper.height*.4,paper.width*.2,paper.height*.2,Qt.LeftButton,Qt.NoModifier,150)
            const ink=()=>channel.office.rooms[0].ink||[]
            tryCompare(paper,"line",[])
            tryVerify(()=>ink().length===5)
            verify(Math.abs(Math.abs(ink()[0])%500-161)<=2)
            compare(Math.abs(ink()[0]),ink()[4])
            mouseClick(child("studioCircle"))
            mouseDrag(paper,paper.width*.45,paper.height*.45,paper.width*.1,paper.height*.1,Qt.LeftButton,Qt.NoModifier,120)
            tryVerify(()=>ink().length>20)
            const count=ink().length
            compare(Math.abs(ink()[5]),ink()[count-1])
            mouseClick(child("studioLabel"))
            mouseClick(paper,paper.width*.45,paper.height*.36)
            const input=child("studioCaption")
            tryVerify(()=>input.activeFocus)
            keyClick(Qt.Key_X)
            keyClick(Qt.Key_Return)
            tryVerify(()=>ink().length===count+3 && String(ink()[count+2]).toLowerCase()==="x")
            mouseClick(child("studioPaperUndo"))
            tryVerify(()=>ink().length===count)
            mouseClick(child("studioPan"))
            const before=camera.contentX
            mouseDrag(camera,camera.width/2,camera.height/2,80,0,Qt.LeftButton,Qt.NoModifier,200)
            tryVerify(()=>camera.contentX<before)
            compare(ink().length,count)
            mouseClick(child("studioPaperZoom"))
            tryCompare(camera,"zoom",1)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/board-tools.png"))
            }
            if (Qt.platform.os!=="android" && Qt.platform.os!=="ios") {
                resizeGameWindow(390,790)
                tryVerify(()=>camera.width<400)
                if(imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/board-tools-mobile.png"))
                }
                mouseClick(child("studioPaperZoom"))
                tryVerify(()=>camera.zoom>=2 && camera.height>370,1000,
                          "Zoom uses the extra portrait space instead of cropping the top and bottom")
                mouseClick(child("studioPaperZoom"))
            }
            mouseClick(child("studioPaperClear"))
            tryVerify(()=>!ink().length)
            mouseClick(child("studioPaperClose"))
        } finally {restore()}
    }
    function test_studioWhiteboardRejoinsAndUndoesOnlyOwnStroke() {
        verify(session.setLanguage("de"))
        if (Qt.platform.os==="android" || Qt.platform.os==="ios") orientChat(false)
        else resizeGameWindow(1120,760)
        const studio=openFreshOffice(), host=channel.ownId
        const child=name=>visualChild(view.contentItem,name)
        verify(channel.officeAction(host,{op:"place",room:0,item:[7,1,51,3,0,0]}))
        const boardIndex=()=>studio.room.items.findIndex(it=>it[2]===51)
        tryVerify(()=>boardIndex()>=0 && !!child("studioUse_"+boardIndex())?.visible)
        verify(waitForFrame(view.contentItem))
        mouseClick(child("studioUse_"+boardIndex()))
        tryVerify(()=>!!child("studioPaper")?.visible)
        const paper=child("studioPaper"), undo=child("studioPaperUndo")
        verify(!undo.enabled)
        verify(channel.decide(remoteChannel.ownId,true))
        const join=()=>{
            verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
            tryVerify(()=>remoteChannel.chatReady && remoteChannel.office.rooms?.[0]?.items?.some(it=>it[2]===51))
        }
        join()
        // The guest has not lifted their pen. The wall and the open editor
        // both display the preview, but the history has no completed stroke.
        const ridge=[-95037,48099,72640,36181,95303]
        const mini=child("studioThumbnail_"+boardIndex())
        verify(remoteChannel.officeAction(host,{op:"previewInk",room:0,offset:0,points:ridge.slice(0,2)}))
        tryCompare(paper,"points",ridge.slice(0,2),1000)
        compare(channel.office.rooms[0].ink?.length ?? 0,0)
        verify(remoteChannel.officeAction(host,{op:"previewInk",room:0,offset:2,points:ridge.slice(2)}))
        tryCompare(paper,"points",ridge,1000)
        tryVerify(()=>mini && mini.source?.points.length===ridge.length,2000)
        verify(!undo.enabled)
        verify(remoteChannel.officeAction(host,{op:"ink",room:0,points:ridge}))
        tryCompare(paper,"points",ridge)
        verify(!undo.enabled)
        const circle=[]
        for(let i=0;i<=24;i++)circle.push([301+29*Math.cos(i*Math.PI/12),76+29*Math.sin(i*Math.PI/12)])
        function draw(path,overlap=false) {
            const x=i=>path[i][0]*paper.width/400,y=i=>path[i][1]*paper.height/260
            let live=[]
            const preview=(room,handle,offset,points)=>{
                if(room===host && offset===live.length)live=live.concat(points)
            }
            remoteChannel.officeInkPreview.connect(preview)
            try {
                mousePress(paper,x(0),y(0))
                for(let i=1;i<path.length;i++)mouseMove(paper,x(i),y(i),4,Qt.LeftButton)
                tryVerify(()=>live.length>1,1000)
                compare(remoteChannel.office.rooms[0].ink,ridge)
                if(overlap) {
                    const local=paper.points.slice(ridge.length)
                    const meadow=[-3*131072-104021,101057,102610,100186,104247,102301,104386]
                    verify(remoteChannel.officeAction(host,{op:"previewInk",room:0,offset:0,points:meadow}))
                    tryCompare(paper,"points",ridge.concat(meadow,local),1000)
                    compare(channel.office.rooms[0].ink,ridge)
                    verify(remoteChannel.officeAction(host,{op:"previewInk",room:0,offset:0,points:[]}))
                    tryCompare(paper,"points",ridge.concat(local),1000)
                }
            } finally {
                mouseRelease(paper,x(path.length-1),y(path.length-1))
                remoteChannel.officeInkPreview.disconnect(preview)
            }
        }
        mouseClick(child("studioPen_2"))
        draw(circle,true)
        tryVerify(()=>paper.points.length>ridge.length+15 && undo.enabled)
        verify(paper.points[ridge.length]<-130401,"The second stroke retains its pen colour")
        tryVerify(()=>remoteChannel.office.rooms[0].ink?.length===paper.points.length)
        verify(remoteChannel.leave())
        tryVerify(()=>!remoteChannel.joined)
        join()
        tryVerify(()=>!!remoteChannel.office.rooms[0].mayUndo)
        compare(remoteChannel.office.rooms[0].ink,paper.points)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/whiteboard-shared.png"))
        }
        view.width=390;view.height=790
        verify(waitForPolish(view))
        const chat=findChild(view,"panelChat"),drawer=findChild(view,"sceneDrawer")
        if(!drawer.visible) verify(fixtures.pressAccessible(chat))
        tryVerify(()=>drawer.visible)
        verify(waitForFrame(view.contentItem))
        const done=child("studioPaperClose")
        tryVerify(()=>done.mapToItem(view.contentItem,0,done.height).y<=drawer.mapToItem(view.contentItem,0,0).y)
        if(imageDirectory.length) {
            wait(500);verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/mobile-whiteboard.png"))
        }
        mouseClick(undo)
        tryCompare(paper,"points",ridge)
        verify(!undo.enabled)
        draw([[60,225],[200,225],[340,225]])
        tryVerify(()=>undo.enabled)
        mouseClick(child("studioEraser"))
        // A quick swipe across the line must work even when neither endpoint touches it.
        mousePress(paper,paper.width/2,paper.height*194/260)
        mouseMove(paper,paper.width/2,paper.height*252/260,2,Qt.LeftButton)
        mouseRelease(paper,paper.width/2,paper.height*252/260)
        tryCompare(paper,"points",ridge)
        tryVerify(()=>!undo.enabled)
        verify(remoteChannel.officeAction(host,{op:"undoInk",room:0}))
        tryCompare(paper,"points",[])
    }
    function test_studioDeskPetWhiteboardAndGameTable() {
        if(!supporterLicense.directDistribution)return
        verify(session.setLanguage("de"))
        view.width=1130;view.height=790
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function use(kind) {
            const index=studio.room.items.findIndex(it=>it[2]===kind)
            const item=child("studioUse_"+index)
            verify(item && item.visible && item.enabled,"Object "+kind)
            mouseClick(item)
        }
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:[6,9,8,9,0]}))
        tryVerify(()=>studio.room.items.some(it=>it[2]===8))
        use(8)
        tryVerify(()=>!!studio.me.sit)
        mouseClick(child("studio_pets"))
        tryCompare(studio,"tool","pets")
        verify(waitForPolish(view))
        mouseClick(child("studioPick_2"))
        tryVerify(()=>studio.office.pets?.[0]===2)
        tryVerify(()=>child("studioPet_0")?.visible)
        mouseClick(child("studio_pets"))
        tryCompare(studio,"tool","")
        const companion=child("studioPet_0")
        verify(companion.enabled)
        mouseClick(companion)
        tryVerify(()=>child("studioPetHeart_0")?.visible)
        compare(studio.me.sit,true)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-companion.png"))
        }
        verify(channel.officeAction(studio.office.host,{op:"pet",room:0,slot:0,kind:0,before:2}))
        tryVerify(()=>!child("studioPet_0")?.visible)
        for(const item of [[7,1,51,3,0,0],[7,7,63,4,0,0]]) {
            verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:item}))
            tryVerify(()=>studio.room.items.some(it=>it[2]===item[2]))
        }
        use(51)
        tryVerify(()=>!!child("studioPaper")?.visible)
        const paper=child("studioPaper")
        mouseDrag(paper,48,70,100,100,Qt.LeftButton,Qt.NoModifier,200)
        tryVerify(()=>paper.points.length>1 && !paper.line.length)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/studio-whiteboard.png"))
        }
        mouseClick(child("studioPaperUndo"))
        tryCompare(paper,"points",[])
        mouseClick(child("studioPaperClose"))
        tryVerify(()=>!child("studioPaper"))
        use(63)
        tryVerify(()=>channel.currentGame.game==="funken" && channel.currentGame.phase==="waiting")
        compare(channel.games.length,1)
    }

    function openStudioBuilder() {
        verify(session.setLanguage("de"))
        if(!view.touchControls) { view.width=1280;view.height=850 }
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function press(name) {
            if(name.startsWith("studioPick_")) {
                const grid=child("studioFurniture")
                const index=grid.model.indexOf(Number(name.slice("studioPick_".length)))
                verify(index>=0,name)
                grid.positionViewAtIndex(index,GridView.Contain)
            }
            tryVerify(()=>{
                const item=child(name)
                return item && item.visible && item.enabled && item.width>0 && item.height>0
            },5000,name)
            verify(waitForFrame(view.contentItem),name)
            mouseClick(child(name))
        }
        function shot(key) {
            if(!imageDirectory.length)return
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/workshop-"+key+".png"))
        }
        function pick(x,y,wall=false) {
            const row=child(wall?"studioWall":"studioFloor")
            mouseClick(row,x*60+30,wall?32:y*48+24)
            tryVerify(()=>child("studioCursor")?.visible)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            verify(waitForFrame(view.contentItem))
        }
        function has(x,y,kind,layer,paint=-1) {
            return studio.room.items.some(v=>v[0]===x && v[1]===y && v[2]===kind && (v[5]||0)===layer && (paint<0||paint===v[3]))
        }
        press("studio_build")
        tryVerify(()=>!!child("studioApply"))
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        return {studio,child,press,shot,pick,has}
    }

    function test_studioGlassChoosesTheActualNeighborAndEachChannelHasItsRadio() {
        let {studio,child,press,shot,pick}=openStudioBuilder()
        const count=studio.rooms.length
        press("studioDone")
        attachTestRoom(studio,"Wintergarten",13,3,6,[1,2,0,0])
        tryCompare(studio,"tool","")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const radio=studio.room.items.findIndex(t=>t[2]===46)
        verify(radio>=0 && child("studioUse_"+radio).enabled)
        tryVerify(()=>!!child("studioPartition_"+count)?.visible)
        shot("glass")
        press("studioDoor_"+count)
        studio=activeOffice(count)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>!!child("studioPartition_0")?.visible)
        tryVerify(()=>!!child("studioExterior_"+count)?.visible)
        const other=studio.room.items.findIndex(t=>t[2]===46)
        if(other>=0)verify(child("studioUse_"+other).enabled)
        shot("interior")
        press("studioDoor_0")
        studio=activeOffice(0)
    }

    function test_studioGardenTemplateHasOutdoorSeatingWithoutLobbyRadio() {
        let {studio,child,press,shot,pick}=openStudioBuilder()
        const count=studio.rooms.length
        press("studioDone")
        attachTestRoom(studio,"Park",8,1,4,[2,5,0,0])
        tryCompare(studio,"tool","")
        openStudioRooms()
        press("studioGo_"+count)
        studio=activeOffice(count)
        compare(studio.room.style.slice(0,2).join(","),"2,5")
        verify(studio.room.items.some(it=>it[2]===103))
        verify(!studio.room.items.some(it=>[1,3,7,8,11,14,46,48].includes(it[2])))
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const bench=studio.room.items.findIndex(it=>it[2]===102)
        verify(bench>=0)
        press("studioUse_"+bench)
        tryVerify(()=>!!studio.me.sit)
        openRoomBuilder()
        press("studioDemolish")
        confirmOfficeRemoval()
        studio=activeOffice(0)
        compare(studio.rooms.length,count)
    }

    function test_studioCombinesAndSplitsWindowPanes() {
        const {child,press,shot,pick,has}=openStudioBuilder()
        for(const x of [3,4,5]) {
            pick(x,0,true)
            press("studioPick_14")
            press("studioPaint_2")
            tryVerify(()=>has(x,0,14,1,2))
        }
        tryVerify(()=>child("studioWindow_3")?.width>=170)
        shot("window")
        pick(4,0,true)
        press("studioErase")
        tryVerify(()=>!has(4,0,14,1))
        tryVerify(()=>child("studioWindow_3")?.width<62)
    }

    function test_studioReusesFurnitureAndInteractsWithItsSurfaces() {
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        pick(5,2)
        press("studioPick_0")
        tryVerify(()=>has(5,2,0,0))
        press("studioArea")
        pick(6,2)
        press("studioApply")
        tryVerify(()=>has(5,2,0,0) && has(6,2,0,0))
        pick(5,2)
        press("studioLayer_2")
        press("studioPick_97")
        tryVerify(()=>has(5,2,97,2))
        pick(5,2)
        press("studioArea")
        pick(6,2)
        press("studioRemember")
        tryVerify(()=>studio.office.groups?.[0]?.length===3)
        const dest=[9,2,11,7].find(x=>!studio.room.items.some(v=>v[1]===2 && (v[0]===x || v[0]===x+1)))
        verify(dest!==undefined)
        pick(dest,2)
        press("studioGroup_0")
        compare(child("studioCursor").width,120,"The saved two-cell footprint remains selected together")
        verify(child("studioBuildTarget").text.includes("2 × 1"))
        shot("group")
        press("studioApply")
        tryVerify(()=>has(dest,2,97,2) && has(dest+1,2,0,0))
        pick(5,8)
        press("studioLayer_3")
        press("studioPick_98")
        tryVerify(()=>has(5,8,98,3))
        press("studioArea")
        pick(6,8)
        press("studioApply")
        tryVerify(()=>has(5,8,98,3) && has(6,8,98,3))
        press("studioDone")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const use=(x,y,k)=>press("studioUse_"+studio.room.items.findIndex(v=>v[0]===x && v[1]===y && v[2]===k))
        use(5,2,97)
        tryVerify(()=>studio.me.mood===2)
        use(6,2,0)
        tryVerify(()=>!!studio.me.sit && studio.me.x===4 && studio.me.y===3)
        let floor=child("studioFloor")
        mouseClick(floor,5*60+30,8*48+24)
        tryVerify(()=>child("studioFocus_"+channel.ownId)?.focusZone)
        verify(channel.sendChat("Fokus"))
        tryVerify(()=>channel.messages.some(m=>m.text==="Fokus"))
        verify(!studio.speech[channel.ownId])
        shot("meeting")
        mouseClick(floor,5*60+30,9*48+24)
        tryVerify(()=>!studio.focused)
        verify(channel.sendChat("Zurück"))
        tryVerify(()=>child("studioSpeech_"+channel.ownId)?.message==="Zurück")
    }

    function test_studioSuddenClockCorrectionFadesTheFloor() {
        const office=openFreshOffice(), shade=findChild(office,"studioFloorLight")
        tryVerify(()=>office.entered && !!shade)
        const start=shade.opacity
        office.stamp=Math.floor(office.stamp/86400000)*86400000+(start>.2?12*3600000:0)
        tryVerify(()=>Math.abs(shade.opacity-start)>.03,3000)
        verify(Math.abs(shade.opacity-start)<.15,"A clock jump must not switch the whole floor at once")
    }

    function test_buildEdgeAndHoleKeepDifferentWallMaterialsAndUndo_data() {
        return [{tag:"desktop",w:1280,h:850},{tag:"touch",w:390,h:760},{tag:"compact",w:320,h:640}]
    }
    function test_buildEdgeAndHoleKeepDifferentWallMaterialsAndUndo(data) {
        const {studio,child,press,shot}=openStudioBuilder()
        resizeGameWindow(data.w,data.h)
        const floor=child("studioFloor")
        const before=studio.room.style[1], style=(before+1)%7
        const other=(before+2)%7
        const tile=studio.room.tiles?.[32]??"7"
        press("studioBuildWalls")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        const dock=child("studioDone").parent, finish=child("studioSurface_1")
        verify(finish.visible && finish.mapToItem(dock,0,finish.height).y<=dock.height,"All wall materials and finish fit in the active panel")
        shot("build-wall-tools-"+data.tag)
        function choose(item,x,y) {
            if(data.tag==="desktop")mouseClick(item,x,y)
            else {
                const finger=touchEvent(item)
                finger.press(0,item,x,y).commit();finger.release(0,item,x,y).commit()
            }
        }
        choose(floor,30,4*48+24)
        tryVerify(()=>!!child("studioEdge")?.visible)
        press("studioWallStyle_"+style)
        tryVerify(()=>studio.room.walls?.includes("043"+style))
        compare(studio.room.style[1],before)
        choose(child("studioWall"),4*60+30,35)
        tryVerify(()=>child("studioEdge")?.visible)
        press("studioWallStyle_"+other)
        tryVerify(()=>studio.room.walls?.includes("400"+other))
        verify(studio.room.walls.includes("043"+style))
        const originalFinish=studio.room.style[5]||0
        press("studioSurface_1")
        tryVerify(()=>studio.room.walls.includes("400"+(other+8*((originalFinish+1)%4)).toString(36)),
                  1500,"Only the selected edge receives the new finish")
        compare(studio.room.style[5]||0,originalFinish)
        verify(studio.room.walls.includes("043"+style))
        press("studioUndo")
        tryVerify(()=>studio.room.walls.includes("400"+other))
        press("studioUndo")
        tryVerify(()=>!studio.room.walls.includes("400"+other))
        verify(studio.room.walls.includes("043"+style))
        press("studioRedo")
        tryVerify(()=>studio.room.walls.includes("400"+other))
        verify(channel.officeAction(studio.office.host,{op:"tile",room:0,tile:[2,2,-1]}))
        tryVerify(()=>studio.room.tiles?.[32]===".")
        choose(floor,3*60+4,2*48+24)
        tryVerify(()=>child("studioEdge")?.visible && child("studioEdge").x>=170)
        shot("wall-"+data.tag)
        press("studioWallStyle_"+before)
        tryVerify(()=>studio.room.walls?.includes("323"+before))
        compare(studio.room.style[1],before)
        compare(studio.room.tiles[32],".")
        press("studioWallStyle_-1")
        tryVerify(()=>!studio.room.walls?.includes("323"+before))
        verify(channel.officeAction(studio.office.host,{op:"tile",room:0,tile:[2,2,Number(tile)]}))
        tryVerify(()=>studio.room.tiles?.[32]===tile)
        press("studioDone")
        if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        shot("painted-walls-"+data.tag)
        for(const [x,y,side] of [[0,4,3],[4,0,0]])
            verify(channel.officeAction(studio.office.host,{op:"wall",room:0,wall:[x,y,side,-1]}))
        tryVerify(()=>!studio.room.walls)
    }
    function test_buildGardenStonesAndUndoWithoutReplacingOtherEdits() {
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        const floor=child("studioFloor")
        const restore=preserveTiles(studio,[[4,3,0]])
        const prior=studio.room.tiles?.[32]??"7"
        press("studioBuildFloors")
        press("studioBrush_8")
        mouseClick(floor,150,120)
        tryVerify(()=>studio.room.tiles?.[32]==="8")
        press("studioUndo")
        tryVerify(()=>studio.room.tiles?.[32]===prior)
        press("studioRedo")
        tryVerify(()=>studio.room.tiles?.[32]==="8")
        press("studioBrush_-2")
        pick(4,3)
        const tools=child("studioFurniture")
        verify(tools.mapToItem(studio,tools.width,0).x<=0,"A wide screen uses the left sidebar for building")
        press("studioPick_0")
        tryVerify(()=>has(4,3,0,0))
        press("studioUndo")
        tryVerify(()=>!has(4,3,0,0))
        press("studioRedo")
        tryVerify(()=>has(4,3,0,0))
        shot("history")
        verify(channel.officeAction(studio.office.host,{op:"place",room:0,item:[4,3,1,1,0]}))
        tryVerify(()=>has(4,3,1,0))
        tryVerify(()=>!child("studioUndo").enabled)
        verify(has(4,3,1,0))
        restore()
        verify(channel.officeAction(studio.office.host,{op:"tile",room:0,tile:[2,2,Number(prior)]}))
        tryVerify(()=>studio.room.tiles?.[32]===prior)
    }
    function test_studioBuildWardrobeFromTheFloor() {
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        const restore=preserveTiles(studio,[[4,5,0]])
        try {
            resizeGameWindow(390,790)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            pick(4,5)
            tryVerify(()=>!!child("studioPick_87")?.visible)
            compare(child("studioFurniture").model[0],87)
            verify(waitForFrame(view.contentItem))
            shot("wardrobe")
            press("studioPick_87")
            tryVerify(()=>has(4,5,87,0))
            press("studioDone")
            tryCompare(studio,"tool","")
        } finally {restore()}
    }
    function test_studioWalksToWardrobeToChangeOutfit() {
        resizeGameWindow(1150,840)
        const studio=openFreshOffice(),host=channel.ownId
        const child=name=>visualChild(studio,name)
        const restore=preserveTiles(studio,[[2,4,0]])
        try {
            const own=child("studioPerson_"+host)
            tryVerify(()=>own?.visible && own.enabled)
            verify(waitForFrame(view.contentItem))
            mouseClick(own)
            tryCompare(studio,"tool","look")
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            mouseClick(child("studioCloseTray"))
            tryCompare(studio,"tool","")
            verify(channel.officeAction(host,{op:"place",room:0,item:[2,4,87,3,0]}))
            keyClick(Qt.Key_0,Qt.ControlModifier)
            const wardrobe=()=>child("studioUse_"+studio.room.items.findIndex(v=>v[0]===2 && v[1]===4 && v[2]===87))
            tryVerify(()=>!!wardrobe()?.enabled && Math.abs(child("studioScene").scale-studio.fit)<.01)
            verify(waitForFrame(view.contentItem))
            mouseClick(wardrobe())
            tryVerify(()=>child("studioFigure_"+host).phase>=0)
            compare(studio.tool,"")
            tryCompare(studio,"tool","look")
            compare(Math.abs(studio.me.x-2)+Math.abs(studio.me.y-4),1)
            if(imageDirectory.length) {
                verify(waitForPolish(view))
                tryVerify(()=>fixtures.portraitHasDetail(child("studioHead_"+session.avatars[3]).contentItem))
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/wardrobe-desktop.png"))
            }
        } finally {restore()}
    }
    function test_buildFloorPlaceFurnitureAndCreateRoomAtDoor() {
        let {studio,child,press,shot,pick,has}=openStudioBuilder()
        const floor=child("studioFloor")
        shot("grid")
        press("studioBuildFloors")
        mouseClick(floor,2*60+30,2*48+24)
        tryVerify(()=>!!studio.room.tiles && studio.room.tiles[32]!=="7",1200,"The Floor tab is immediately usable")
        verify(child("studioBuildFloors").visible)
        press("studioBrush_6")
        mouseClick(floor,2*60+30,2*48+24)
        tryVerify(()=>studio.room.tiles?.[32]==="6")
        press("studioBrush_-2")
        pick(3,3)
        verify(!child("studioPlaced")?.visible)
        press("studioPick_0")
        tryVerify(()=>has(3,3,0,0))
        tryVerify(()=>child("studioPlaced")?.visible,500,"Saved furniture should acknowledge the placement on that tile")
        verify(!child("studioApply").visible)
        shot("object")
        tryVerify(()=>!child("studioPlaced").visible,1500)
        press("studioErase")
        tryVerify(()=>!has(3,3,0,0))
        pick(14,4)
        verify(child("studioBuildDoor").contentItem.width>=28)
        press("studioBuildDoor")
        shot("door-target")
        press("studioNewRoom")
        child("studioName").text="Küche"
        press("studioSave")
        tryCompare(studio,"tool","")
        tryVerify(()=>studio.rooms.length===2 && !!studio.rooms[1].tiles)
        compare(studio.rooms[1].tiles.replace(/\./g,"").length,1)
        compare(studio.rooms[1].items.length,0)
        openStudioRooms()
        press("studioGo_1")
        studio=activeOffice(1)
        resizeGameWindow(390,790)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        tryVerify(()=>child("studioScene").scale*48>=38,1200,"The first floor tile should be large enough to tap on a phone")
        verify(child("studioBuildFloors").picked,"A one-tile room opens with a usable floor brush")
        const brush=child("studioFloor").mapToItem(studio,30,4*48+24)
        verify(brush.x>studio.frameWidth*.25 && brush.x<studio.frameWidth*.75,"Centre the first tile, including rooms entered along an edge")
        shot("one")
        mouseClick(child("studioFloor"),90,4*48+24)
        tryVerify(()=>studio.room.tiles.replace(/\./g,"").length===2)
        shot("two")
    }

    function test_studioMovesAnExistingDoorAndJumpsIntoFullSizeKitchen() {
        let {studio,child,press,shot,pick}=openStudioBuilder()
        const count=studio.rooms.length
        press("studioDone")
        attachTestRoom(studio,"Küche",13,1,4,[1,1,0,0,1,2])
        tryCompare(studio,"tool","")
        compare(studio.rooms[count].style.join(","),"1,1,0,0,1,2")
        compare(studio.rooms[count].side,1)
        compare(studio.rooms[count].door,4)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const adjacent=child("studioAdjacent_"+count)
        verify(!!adjacent && adjacent.visible)
        compare(adjacent.width,720)
        compare(adjacent.height,522)
        tryVerify(()=>child("studioAdjacentWindow_"+count+"_5")?.width>170)
        shot("linked")
        // The middle of the far north wall contains a window. Other slots work.
        openRoomBuilder()
        press("studioLinks")
        press("studioMove_"+studio.rooms[count].id)
        press("studioShiftRoom")
        press("studioShiftPlus")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        shot("kueche")
        press("studioEdge_2")
        compare(studio.doors[0].dest.x,4)
        press("studioShiftCancel")
        compare(studio.rooms[count].side,1)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        mouseClick(child("studioAdjacent_"+count),390,312)
        studio=activeOffice(count)
        tryVerify(()=>!!child("studioTeleport")?.visible)
        tryCompare(studio,"overview",false)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        tryVerify(()=>!child("studioTeleport")?.visible)
        shot("kitchen")
        openStudioRooms();press("studioGo_0")
        studio=activeOffice(0)
        compare(studio.me.x,14)
        compare(studio.me.y,4)
    }

    function test_studioSharedFrameKeepsFinishWhenCyclingPictures() {
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        pick(3,0,true)
        press("studioPick_12")
        press("studioFinish")
        tryVerify(()=>has(3,0,12,1))
        press("studioDone")
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        const frame=()=>studio.room.items.find(v=>v[2]===12 && v[0]===3)
        press("studioUse_"+studio.room.items.findIndex(v=>v[2]===12 && v[0]===3))
        press("studioPictureNext")
        tryVerify(()=>frame()[7]===1)
        compare(frame()[6],1)
        tryVerify(()=>!!child("studioPicturePreview")?.visible)
        shot("gallery")
        if(officeOnline) {
            tryVerify(()=>!!channel.officePictures[1],20000)
            shot("online")
        }
        press("studioPicturePrev")
        tryVerify(()=>frame()[7]===0)
        press("studioPictureShuffle")
        tryVerify(()=>frame()[7]>0)
        press("studioPictureClose")
        tryCompare(studio,"tool","")
    }

    function test_studioHomeTemplatesOpenOnTheChosenSide() {
        let {studio,child,press,shot,pick}=openStudioBuilder()
        const plans=[[2,0,14,82,"Bad"],[7,10,15,89,"Schlafzimmer"],[0,4,16,90,"Atrium"]]
        for(const [x,y,theme,kind,label] of plans.slice(0,supporterLicense.directDistribution?3:2)) {
            if(studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
            if(!studio.build)press("studio_build")
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            const count=studio.rooms.length
            press("studioDone")
            attachTestRoom(studio,label,theme,x===0?3:y===0?0:2,x===0?y:x)
            openStudioRooms();press("studioGo_"+count)
            studio=activeOffice(count)
            tryVerify(()=>studio.room.items.some(v=>v[2]===kind))
            const item=studio.room.items.find(v=>v[2]===kind)
            keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
            // The camera zoom finishes before the arriving avatar and its clickable label.
            const actor=child("studioActor_"+channel.ownId)
            tryVerify(()=>Math.abs(actor.x-(studio.me.x+.5)*60)<1 && Math.abs(actor.y-(studio.me.y+.5)*48-72)<1)
            mouseClick(child("studioFloor"),item[0]*60+30,item[1]*48+24)
            tryVerify(()=>studio.me.x===item[0] && studio.me.y===item[1])
            if(kind===89)tryVerify(()=>studio.me.sit===true)
            tryVerify(()=>Math.abs(child("studioActor_"+channel.ownId).x-item[0]*60-30)<1)
            keyClick(Qt.Key_0,Qt.ControlModifier)
            tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
            shot("room-"+theme)
            openStudioRooms();press("studioGo_0")
            studio=activeOffice(0)
            if(kind===89) {
                keyClick(Qt.Key_0,Qt.ControlModifier)
                tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
                tryVerify(()=>!!child("studioAdjacentPicture_"+count)?.visible)
            }
        }
        if(!studio.overview)keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        shot("house")
    }

    function test_studioAppliesEachSurfaceImmediately() {
        const {studio,child,press,shot,pick,has}=openStudioBuilder()
        verify(!child("studioApply").enabled)
        verify(!child("studioPick_72")?.visible)
        shot("start")
        pick(6,7)
        verify(!child("studioLayer_2").enabled)
        press("studioPick_72")
        press("studioPaint_9")
        shot("desk")
        tryVerify(()=>has(6,7,72,0,9))
        press("studioLayer_2")
        press("studioPick_64")
        press("studioPaint_5")
        shot("laptop")
        tryVerify(()=>has(6,7,64,2,5))
        press("studioLayer_3")
        press("studioPick_70")
        press("studioPaint_2")
        tryVerify(()=>has(6,7,70,3))
        shot("rug")
        verify(has(6,7,72,0,9) && has(6,7,64,2,5))
        press("studioDone")
        const old=studio.zoom
        keySequence(StandardKey.ZoomIn)
        tryVerify(()=>studio.zoom>old)
        keySequence(StandardKey.ZoomOut)
        view.width=390;view.height=800
        tryVerify(()=>studio.width===390)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        pick(6,7)
        shot("phone-selected")
        press("studioLayer_2")
        press("studioPick_65")
        shot("phone")
        for(let i=0;i<4;i++)keySequence(StandardKey.ZoomIn)
        const cursor=child("studioCursor")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        const center=cursor.mapToItem(studio,30,24)
        verify(Math.abs(center.x-studio.frameWidth/2)<20 && Math.abs(center.y-studio.frameHeight/2-22)<20)
        shot("close")
        mouseDrag(studio,studio.frameWidth/2,studio.frameHeight/2,65,0,Qt.LeftButton,Qt.NoModifier,200)
        tryVerify(()=>cursor.mapToItem(studio,30,24).x>center.x+25)
        view.width=360;view.height=640
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        const laptop=child("studioPick_64")
        const tileCenter=laptop.mapToItem(studio,laptop.width/2,laptop.height/2)
        verify(tileCenter.y>studio.frameHeight && tileCenter.y<child("studioPaint_0").mapToItem(studio,0,0).y)
        press("studioPick_64")
        tryVerify(()=>!child("studioApply").visible)
        shot("compact")
        press("studioDone")
        tryVerify(()=>has(6,7,64,2,5))
    }

    function test_studioJapaneseRoomKeepsTheLobbyVisibleAndLetsYouZoom() {
        verify(session.setLanguage("de"))
        view.width=1280;view.height=900
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function press(key) {
            verify(waitForPolish(view))
            const item=child(key)
            verify(item && item.enabled && item.visible,key)
            mouseClick(item)
        }
        function shot(key) {
            if(!imageDirectory.length)return
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/atelier-"+key+".png"))
        }
        const count=studio.rooms.length
        attachTestRoom(studio,"Hanami",12,0,7,[6,6,0,0])
        compare(studio.rooms[count].style.join(","),"6,6,0,0")
        openStudioRooms();press("studioGo_"+count)
        studio=activeOffice(count)
        tryVerify(()=>child("studioWindow_4")?.width>285)
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        tryVerify(()=>!!child("studioAdjacent_0")?.visible)
        shot("overview")
        const base=studio.zoom
        keySequence(StandardKey.ZoomIn);keySequence(StandardKey.ZoomIn)
        tryVerify(()=>Math.abs(child("studioScene").scale-base*1.5625)<.01)
        shot("hanami")
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.fit)<.01)
        mouseClick(child("studioWall"),6*60+30,35)
        press("studioPick_67")
        tryVerify(()=>child("studioWindow_6")?.modelData.kind===67)
        shot("panorama")
        press("studioDone")
        // A single replacement splits the continuous window into two matching pairs.
        tryVerify(()=>[4,6,7].map(x=>child("studioWindow_"+x)?.modelData.count).join(",")==="2,1,2")
    }

    function test_studioInvitationOpensTheSameArcadeLobby() {
        verify(session.setLanguage("de"))
        view.width=390; view.height=760
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady)
        verify(remoteChannel.gameAction("start",{id:"",round:0,game:"funken",capacity:4,teams:4}))
        tryVerify(()=>!!remoteChannel.currentGame.id)
        const id=remoteChannel.currentGame.id
        const child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>child("studio")?.visible && child("gameCard_"+id)?.visible)
        let studio=child("studio")
        tryVerify(()=>!!studio.people[remoteChannel.ownId])
        const bubble=child("studioSpeech_"+remoteChannel.ownId)
        verify(remoteChannel.sendChat("Wer spielt mit?"))
        tryVerify(()=>bubble?.visible && bubble.message==="Wer spielt mit?")
        tryVerify(()=>!remoteChannel.chatPending)
        const message="Noch drei Plätze frei. Wer baut mit mir die erste Handelsroute?"
        verify(remoteChannel.sendChat(message))
        tryCompare(bubble,"message",message)
        const start=Date.now()
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-invitation.png"))
        const point=bubble.mapToItem(studio,0,0)
        verify(point.x>=0 && bubble.mapToItem(studio,bubble.width,0).x<=studio.width,"Bubble stays inside the office")
        tryCompare(bubble,"visible",false,8000)
        verify(Date.now()-start>=6200)
        verify(channel.messages.some(m=>m.text===message))
        verify(child("gameCard_"+id)?.visible)
        const card=child("gameCard_"+id)
        verify(fixtures.pressAccessible(visualChild(card,"gameJoin")))
        tryVerify(()=>channel.currentGame.id===id && channel.currentGame.players.length===2)
    }

    function openIslands(n, width, height) {
        resizeGameWindow(width,height)
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"islands",capacity:n,teams:n}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        tryVerify(()=>!!visualChild(pane.contentItem,"port_0")?.visible)
        verify(waitForFrame(view.contentItem))
        return pane
    }

    function test_islandMarkedDestinationRemovesOnlyItsRoute() {
        const pane=openIslands(4,390,760)
        const port=i=>visualChild(pane.contentItem,"port_"+i)
        const routes=()=>pane.game.data.ports[0][4]
        mouseClick(port(1))
        tryVerify(()=>routes().includes(1))
        mouseClick(port(0))
        mouseClick(port(7))
        tryVerify(()=>routes().includes(7))
        mouseClick(port(0))
        const goal=port(1)
        mouseClick(goal,goal.width*.83,goal.height*.16)
        tryVerify(()=>!routes().includes(1),1000,"The cross at the destination must remove that line")
        verify(routes().includes(7))
        verify(visualChild(pane.contentItem,"islandEndpoint_1").visible)
    }

    function test_islandDragShowsTheDestinationAndCanBeAbandoned() {
        const pane=openIslands(4,390,760)
        const child=name=>visualChild(pane.contentItem,name)
        const map=child("arcadeViewport_islands")
        const center=i=>{const p=child("port_"+i);return p.mapToItem(map,p.width/2,p.height/2)}
        const a=center(0),b=center(1)
        mousePress(map,a.x,a.y,Qt.LeftButton)
        try {
            mouseMove(map,b.x,b.y,40,Qt.LeftButton)
            tryVerify(()=>!!child("islandDrop_1")?.visible,750,"The receiving island must light up before the drop")
            verify(!pane.game.data.started)
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/island-aim.png"))
            mouseMove(map,map.width*.05,map.height*.46,40,Qt.LeftButton)
            tryVerify(()=>!child("islandDrop_1")?.visible)
        } finally {mouseRelease(map,map.width*.05,map.height*.46,Qt.LeftButton)}
        verify(!pane.game.data.started)
        verify(!child("islandDragLine")?.visible)
        mouseDrag(map,a.x,a.y,b.x-a.x,b.y-a.y,Qt.LeftButton)
        tryVerify(()=>pane.game.data.ports[0][4].includes(1))
        verify(!child("islandDragLine")?.visible)
    }

    function test_islandOpeningFitsDirectTouchAndAccessibleActions_data() {
        return [{tag:"small",seats:8,w:320,h:640},{tag:"phone",seats:8,w:390,h:760},
                {tag:"six",seats:6,w:390,h:760},{tag:"duel",seats:2,w:1120,h:760}]
    }

    function test_islandOpeningFitsDirectTouchAndAccessibleActions(data) {
        const pane=openIslands(data.seats,data.w,data.h)
        const child=name=>visualChild(pane.contentItem,name)
        const map=child("arcadeViewport_islands")
        const goal=child("port_1")
        tryVerify(()=>pane.game.data.ports.every((_,i)=>child("port_"+i).width*map.zoom>=43.9),1000,
                  "All ports must be separate, usable targets at starting scale")
        const point=goal.mapToItem(map,goal.width/2,goal.height/2)
        verify(point.x>0 && point.x<map.width && point.y>0 && point.y<map.height)
        verify(fixtures.pressAccessible(goal))
        tryVerify(()=>pane.game.data.ports[0][4].includes(1))
        verify(fixtures.pressAccessible(child("port_0")))
        verify(fixtures.pressAccessible(goal))
        tryVerify(()=>!pane.game.data.ports[0][4].includes(1))
    }

    function test_islandTapCreatesAndRemovesRoute() {
        verify(session.setLanguage("de"))
        const pane=openIslands(4,390,760)
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>child("port_0")?.visible)
        const ports=pane.game.data.ports
        const from=child("port_0")
        const to=ports[0][5].slice().sort((a,b)=>Math.hypot(ports[b][0]-ports[0][0],ports[b][1]-ports[0][1])-
                                                   Math.hypot(ports[a][0]-ports[0][0],ports[a][1]-ports[0][1]))[0]
        const goal=child("port_"+to)
        verify(from && goal && to!==undefined)
        verify(waitForPolish(view))
        // Select the origin, then select the destination with a second tap.
        mouseClick(from); mouseClick(from)
        verify(child("islandRouteSlots")?.visible)
        mouseClick(goal)
        tryVerify(()=>pane.game.data.ports[0][4].includes(to))
        if (!Theme.reducedMotion) {
            const wake=child("islandRouteWake")
            verify(wake && wake.visible)
            const bearing=child("islandBearing")
            verify(bearing && bearing.visible,"The destination stays marked when the first ship arrives")
            compare(bearing.destination,to)
            verify(wake.from.x!==wake.to.x || wake.from.y!==wake.to.y)
            tryVerify(()=>!wake.visible)
        }
        const camera=child("arcadeViewport_islands")
        const a=from.mapToItem(camera,from.width/2,from.height/2)
        const b=goal.mapToItem(camera,goal.width/2,goal.height/2)
        mouseClick(camera,(a.x+b.x)/2,(a.y+b.y)/2)
        tryVerify(()=>!pane.game.data.ports[0][4].includes(to))
        verify(!child("islandBearing").visible)
        verify(child("islandEndpoint_0")?.visible && child("islandEndpoint_"+to)?.visible,
               "Removal marks both endpoints of exactly this route")
    }

    function resizeGameWindow(width,height) {
        view.width=width; view.height=height
        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
    }
    function separateTargets(a,b) {
        return a.right<=b.left+.5 || b.right<=a.left+.5 || a.bottom<=b.top+.5 || b.bottom<=a.top+.5
    }
    function checkTreasureSeats(pane) {
        const table=visualChild(pane.contentItem,"lootTable")
        const rect=item=>item.mapToItem(table,Qt.rect(0,0,item.width,item.height))
        const seats=pane.players.map((_,i)=>rect(visualChild(table,"lootGuest_"+i)))
        const boxes=pane.game.data.boxes.map((_,i)=>rect(visualChild(table,"chest_"+i)))
        for(const [i,s] of seats.entries()) {
            verify(boxes.every(b=>separateTargets(s,b)), "Seat "+i+" covers a chest at "+view.width+" × "+view.height)
            verify(s.left>=-1 && s.top>=-1 && s.right<=table.width+1 && s.bottom<=table.height+1,"Seat fits on table")
            verify(seats.slice(i+1).every(b=>separateTargets(s,b)),"Player controls do not overlap")
        }
        const dragon=visualChild(table,"lootDragonAim")
        const centre=dragon.mapToItem(table,dragon.width/2,dragon.height/2)
        for(const [i,b] of boxes.entries()) {
            verify(boxes.slice(i+1).every(other=>separateTargets(b,other)),"Adjacent chests have separate hit areas")
            verify(!(b.left<=centre.x && b.right>=centre.x && b.top<=centre.y && b.bottom>=centre.y),
                   "Keep the dragon visible between the chests")
        }
    }
    function test_lootTrapShowsCauseBeforeHeartBreak() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(channel.gameAction("start",{id:"",round:0,game:"loot",capacity:2,teams:2}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        verify(remoteChannel.gameAction("join",{id:host.game.id,round:host.game.round}))
        tryVerify(()=>host.players.length===2 && guest.visible)
        verify(host.act("launch"))
        tryVerify(()=>host.game.data?.offer?.length===6 && guest.game.data?.offer?.length===6 &&
                      !!host.contentItem && !!guest.contentItem)
        for(const pane of [host,guest]) {
            tryVerify(()=>!!pane.contentItem && visualChild(pane.contentItem,"lootDraft")?.visible)
            const draft=visualChild(pane.contentItem,"lootDraft")
            for(let i=0;i<3;i++) verify(fixtures.pressAccessible(visualChild(draft,"lootCard_"+i)))
        }
        tryVerify(()=>host.game.data.stage==="place" && guest.game.data.stage==="place")
        mouseClick(visualChild(host.contentItem,"chest_0"))
        mouseClick(visualChild(guest.contentItem,"chest_1"))
        tryVerify(()=>host.game.data.stage==="open" && !host.game.data.busy && !!host.contentItem)
        if (Qt.platform.os!=="android" && Qt.platform.os!=="ios") resizeGameWindow(562,688)
        checkTreasureSeats(host)
        const turnMarker=visualChild(host.contentItem,"arcadeAvatar_0")
        verify(turnMarker && turnMarker.turnMarker,"The playable seat has a turn marker")
        const current=visualChild(host.contentItem,"arcadeTurnAvatar")
        verify(current && current.visible && current.seat===0 && current.turnMarker)
        const life=host.game.data.life[0]
        gameFeedback.target=host; gameFeedback.clear()
        try {
            mouseClick(visualChild(host.contentItem,"chest_1"))
            tryVerify(()=>host.game.data.busy)
            const aim=visualChild(host.contentItem,"lootDragonAim")
            const heart=visualChild(host.contentItem,"lootImpactHeart")
            verify(!turnMarker.turnMarker,"Nobody can act during the dragon attack")
            verify(!current.visible,"Do not point at a player during a forced action")
            verify(aim && aim.visible,"The dragon targets the affected player first")
            const origin=visualChild(host.contentItem,"trapOrigin_1")
            verify(origin && origin.visible,"The opened chest stays marked through the dragon strike")
            verify(visualChild(origin,"trapImpact")?.visible,"The trapped chest has a drawn impact marker")
            const round=visualChild(host.contentItem,"treasureRound")
            verify(round?.visible && round.text===String(host.game.data.round),"Show the turn direction without a symbol font")
            verify(heart && heart.displayLife===life,"The heart breaks at impact")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/loot-dragon-aim.png"))
            }
            tryVerify(()=>heart.parent.t>.15 && heart.parent.t<.9,1200)
            compare(aim.mirror,heart.parent.tx<heart.parent.width/2,"The dragon must face the seat it hits")
            const otherAim=visualChild(guest.contentItem,"lootDragonAim")
            const otherHeart=visualChild(guest.contentItem,"lootImpactHeart")
            tryVerify(()=>otherHeart?.parent.t>0 && otherHeart.parent.t<1,1000)
            compare(otherAim.mirror,otherHeart.parent.tx<otherHeart.parent.width/2,"The guest sees the same attack from another seat")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/loot-dragon-flight.png"))
            }
            tryVerify(()=>heart.displayLife===life-1,1600,"The impact removes the visible heart")
            const rect=item=>item.mapToItem(heart.parent,Qt.rect(0,0,item.width,item.height))
            verify(separateTargets(rect(turnMarker),rect(heart)),"Keep the victim recognisable on impact")
            verify(gameFeedback.signalArguments.filter(args=>args[0]==="game-trap").length===1,
                   "Impact feedback: "+JSON.stringify(gameFeedback.signalArguments))
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/loot-dragon-impact.png"))
            }
            verify(host.act("leave"))
            if(guest.playing) verify(guest.act("leave"))
            host.finishClose(); guest.finishClose()
        } finally { gameFeedback.target=null }
    }

    function test_lootCompassGuidesTheTableAndShowsTheNextSeat() {
        if (Qt.platform.os==="android" || Qt.platform.os==="ios") orientChat(false)
        else resizeGameWindow(390,760)
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const pane=findChild(view,"gamePane")
        let compass=-1
        for(let attempt=0;attempt<24;++attempt) {
            verify(channel.gameAction("start",{id:"",round:0,game:"loot",capacity:10,teams:10}))
            tryVerify(()=>pane.visible && pane.game.phase==="waiting")
            verify(pane.act("launch"))
            tryVerify(()=>pane.game.data?.offer?.length===6)
            compass=Array.from(pane.game.data.offer).indexOf(5)
            if(compass>=0) break
            verify(pane.act("leave"))
            tryVerify(()=>!pane.playing)
            pane.finishClose()
        }
        verify(compass>=0)
        tryVerify(()=>!!pane.contentItem && visualChild(pane.contentItem,"lootDraft")?.visible)
        const draft=visualChild(pane.contentItem,"lootDraft")
        for (const i of [compass,(compass+1)%6,(compass+2)%6])
            verify(fixtures.pressAccessible(visualChild(draft,"lootCard_"+i)))
        tryVerify(()=>pane.game.data.stage==="place")
        mouseClick(visualChild(pane.contentItem,"chest_0"))
        tryVerify(()=>pane.game.data.stage==="open" && !pane.game.data.busy)
        verify(waitForPolish(view))
        const held=visualChild(pane.contentItem,"lootCard_0")
        mousePress(held)
        wait(Qt.styleHints.mousePressAndHoldInterval+150)
        const hint=visualChild(pane.contentItem,"lootHandHint")
        verify(hint.visible && hint.text===held.Accessible.description)
        mouseRelease(held)
        wait(180)
        verify(!pane.game.data.used && pane.game.data.hand.length===3,"Reading a card must not play it")
        mouseClick(held)
        tryVerify(()=>!!pane.game.data.compass && !pane.game.data.busy)
        const direction=pane.game.data.compass
        const arrow=visualChild(pane.contentItem,"lootCompass")
        verify(!!arrow && arrow.visible)
        compare(arrow.text,direction===2 ? "↔" : direction===1 ? "↑" : "↓")
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/loot-compass.png"))
        }
        mouseClick(visualChild(pane.contentItem,"chest_0"))
        tryVerify(()=>pane.game.data.turn===1 && !pane.game.data.effect)
        verify(!arrow.visible)
        const next=visualChild(visualChild(pane.contentItem,"lootTable"),"arcadeAvatar_1")
        verify(next.visible && next.turnMarker,"See the bot's seat while it considers a move")
        const actor=visualChild(pane.contentItem,"arcadeTurnAvatar")
        verify(actor.visible && actor.seat===1,"The header names the same active player as the table")
        verify(pane.act("leave"))
        pane.finishClose()
    }

    function test_lootTradeByMerchantAvatar() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        let offers=[], found=false
        // Deals are random. Start a fresh public game if neither player was dealt Trade.
        for(let attempt=0;attempt<16 && !found;++attempt) {
            verify(channel.gameAction("start",{id:"",round:0,game:"loot",capacity:2,teams:2}))
            tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
            verify(remoteChannel.gameAction("join",{id:host.game.id,round:host.game.round}))
            tryVerify(()=>host.players.length===2 && guest.visible)
            verify(host.act("launch"))
            tryVerify(()=>host.game.data?.offer?.length===6 && guest.game.data?.offer?.length===6)
            offers=[Array.from(host.game.data.offer),Array.from(guest.game.data.offer)]
            found=offers[0].includes(7) || offers[1].includes(7)
            if(!found) {
                verify(host.act("leave"))
                tryVerify(()=>guest.game.phase==="playing" || guest.game.phase==="cancelled")
                if(guest.playing) verify(guest.act("leave"))
                tryVerify(()=>!host.playing && !guest.playing)
                host.finishClose(); guest.finishClose()
            }
        }
        verify(found,"A deal with Trade is required")
        const merchant=offers[0].includes(7) ? 0 : 1
        const panes=[host,guest], actor=panes[merchant], receiver=panes[1-merchant]
        const actorPicks=[offers[merchant].indexOf(7)]
        for(let i=0;i<6 && actorPicks.length<3;++i)
            if(!actorPicks.includes(i)) actorPicks.push(i)
        // Keep the receiver's cards distinct from the merchant's remaining cards.
        const receiverPicks=[], remaining=actorPicks.slice(1).map(i=>offers[merchant][i])
        for(let i=0;i<6 && receiverPicks.length<3;++i)
            if(!remaining.includes(offers[1-merchant][i])) receiverPicks.push(i)
        for(let seat=0;seat<2;++seat) {
            const picks=seat===merchant ? actorPicks : receiverPicks
            tryVerify(()=>!!panes[seat].contentItem && visualChild(panes[seat].contentItem,"lootDraft")?.visible)
            const draft=visualChild(panes[seat].contentItem,"lootDraft")
            for(const i of picks) verify(fixtures.pressAccessible(visualChild(draft,"lootCard_"+i)))
        }
        tryVerify(()=>host.game.data.stage==="place" && guest.game.data.stage==="place")
        mouseClick(visualChild(host.contentItem,"chest_0"))
        mouseClick(visualChild(guest.contentItem,"chest_1"))
        tryVerify(()=>host.game.data.stage==="open" && guest.game.data.stage==="open" && !host.game.data.busy)
        if(merchant===1) {
            mouseClick(visualChild(host.contentItem,"chest_2"))
            tryVerify(()=>guest.game.data.turn===1 && !guest.game.data.busy)
        }
        const tradeIndex=Array.from(actor.game.data.hand).indexOf(7)
        verify(tradeIndex>=0)
        verify(waitForPolish(merchant===0 ? view : controllerView))
        const tradeCard=visualChild(actor.contentItem,"lootCard_"+tradeIndex)
        verify(tradeCard?.enabled)
        mouseClick(tradeCard)
        tryVerify(()=>actor.game.data.used,3000,"Trade takes effect on the first tap")
        verify(!visualChild(actor.contentItem,"lootConfirm"))
        tryVerify(()=>!actor.game.data.busy && actor.game.data.used)
        const scoreBefore=actor.game.players[merchant].score || 0
        gameFeedback.target=actor; gameFeedback.clear()
        try {
            mouseClick(visualChild(actor.contentItem,"chest_"+(merchant===0 ? 2 : 3)))
            tryVerify(()=>actor.game.data.effect==="gold")
            const score=visualChild(actor.contentItem,"lootScore_"+merchant)
            verify(!!score && score.visible)
            compare(Number(score.text),scoreBefore,"The treasure is still in flight")
            const coins=()=>gameFeedback.signalArguments.filter(args=>args[0]==="piece-core").length
            compare(coins(),0)
            tryVerify(()=>Number(score.text)===scoreBefore+1)
            compare(coins(),1)
        } finally { gameFeedback.target=null }
        tryVerify(()=>receiver.game.data.turn===1-merchant && receiver.game.data.merchant===merchant && !receiver.game.data.busy)
        verify(visualChild(receiver.contentItem,"lootOffer_"+merchant)?.visible,
               "The receiver can see which portrait accepts a trade")
        const beforeActor=JSON.stringify(Array.from(actor.game.data.hand).sort())
        const beforeReceiver=JSON.stringify(Array.from(receiver.game.data.hand).sort())
        const table=visualChild(receiver.contentItem,"lootTable")
        const avatar=visualChild(table,"arcadeAvatar_"+merchant)
        verify(avatar && avatar.visible,"The merchant's avatar is visible on the table")
        mouseClick(avatar)
        tryVerify(()=>receiver.game.data.effect==="card7" && receiver.game.data.merchant===undefined)
        for(const pane of panes) {
            tryVerify(()=>!!visualChild(pane.contentItem,"lootExchange")?.visible)
            verify(!visualChild(pane.contentItem,"playedCardFace")?.visible,"Accepting a trade only moves two card backs")
            compare(pane.game.data.target,merchant)
            compare(pane.game.data.victim,1-merchant)
        }
        tryVerify(()=>JSON.stringify(Array.from(actor.game.data.hand).sort())!==beforeActor &&
                      JSON.stringify(Array.from(receiver.game.data.hand).sort())!==beforeReceiver)
        verify(host.act("leave"))
        if(guest.playing) verify(guest.act("leave"))
        host.finishClose(); guest.finishClose()
    }

    function test_convoyEscortInterceptsBeforeHullImpact() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(channel.gameAction("start",{id:"",round:0,game:"convoy",capacity:2,teams:2}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        verify(remoteChannel.gameAction("join",{id:host.game.id,round:host.game.round}))
        tryVerify(()=>host.players.length===2 && guest.visible)
        verify(host.act("launch"))
        tryVerify(()=>host.game.data.fleets?.length===2 && guest.game.data.fleets?.length===2)
        verify(guest.act("play",{input:{op:"module",slot:0,kind:2}}))
        tryVerify(()=>guest.game.data.fleets[1][0][3]===2)
        verify(host.act("play",{input:{op:"ready"}}))
        verify(guest.act("play",{input:{op:"ready"}}))
        tryVerify(()=>host.game.data.wave===1 && guest.game.data.wave===1)
        const cell=guest.game.data.fleets[1][0][1]
        verify(guest.act("play",{input:{op:"order",kind:2,target:1,cell:cell,wave:1}}))
        verify(host.act("play",{input:{op:"order",kind:0,target:1,cell:cell,wave:1}}))
        tryVerify(()=>guest.game.data.volley?.some(v=>v[3]===3))
        const shot=visualChild(guest.contentItem,"convoyShot_0")
        const intercept=visualChild(guest.contentItem,"convoyIntercept_0")
        tryVerify(()=>intercept && intercept.visible)
        verify(visualChild(guest.contentItem,"convoyEscortWindow_0")?.visible,
               "The active single-use shield shows the remaining interception window")
        verify(shot && shot.flight<=shot.meet,"The escort stops the shot outside the hull")
        compare(guest.game.data.volley[0][0],-1,"The defending side never learns who fired")
        compare(guest.game.data.volley[0][4],-1,"The incoming projectile must not disclose the launch cell")
        const spent=visualChild(guest.contentItem,"convoySpent_0")
        if(imageDirectory.length) {
            tryVerify(()=>intercept.t>.45,1000)
            verify(waitForFrame(controllerView.contentItem))
            verify(fixtures.saveWindow(controllerView,imageDirectory+"/convoy-escort-intercept.png"))
        }
        tryVerify(()=>spent?.visible,1450,"The defender sees which single-use device intercepted the shot")
        fuzzyCompare(shot.x,shot.collision.x,.1,"The shell reaches the intercept, not the top left of the board")
        fuzzyCompare(shot.y,shot.collision.y,.1)
        const spentCenter=spent.mapToItem(controllerView.contentItem,spent.width/2,spent.height/2)
        verify(spentCenter.x>spent.width/2 && spentCenter.y>spent.height/2)
        verify(spentCenter.x<controllerView.width-spent.width/2 && spentCenter.y<controllerView.height-spent.height/2)
        tryVerify(()=>guest.game.data.wave===2)
        compare(guest.game.data.stats[1][4],1)
        compare(guest.game.data.stats[1][0],7)
        // The long ship still powers two shield charges while the last shell is airborne.
        const hull=guest.game.data.fleets[1][0], enemy=host.game.data.fleets[0][0]
        const shield=()=>visualChild(guest.contentItem,"convoyKind_2")
        for (let j=0;j<3;++j) {
            const wave=2+j
            tryVerify(()=>host.game.data.wave===wave && guest.game.data.wave===wave,6000)
            verify(guest.act("play",{input:{op:"order",kind:0,target:0,cell:enemy[1]+j*enemy[2],wave}}))
            verify(host.act("play",{input:{op:"order",kind:0,target:1,cell:hull[1]+j*hull[2],wave}}))
            tryVerify(()=>guest.game.data.resolving)
        }
        tryVerify(()=>visualChild(guest.contentItem,"convoyFlight_0")?.visible)
        compare(guest.game.data.charges[2],2)
        verify(shield().Accessible.name.endsWith("4"),"A sunk module must not disappear before impact")
        tryVerify(()=>shield().Accessible.name.endsWith("2"),2000)
        tryVerify(()=>host.game.data.wave===5 && guest.game.data.wave===5,5500)
        const coast=guest.game.data.water[1]
        const decks=[]
        for(const s of guest.game.data.fleets[1])
            for(let j=0;j<(s[0]===0?3:2);++j)decks.push(s[1]+j*s[2])
        let lure=0
        while(lure<81 && (!(coast[Math.floor(lure/9)] & (1<<(lure%9))) || decks.includes(lure)))++lure
        verify(lure<81)
        guestFeedback.target=guest
        guestFeedback.clear()
        try {
            verify(guest.act("play",{input:{op:"order",kind:3,target:1,cell:lure,wave:5}}))
            verify(host.act("play",{input:{op:"order",kind:0,target:1,cell:lure,wave:5}}))
            tryVerify(()=>guest.game.data.volley?.[0]?.[3]===4)
            tryVerify(()=>guestFeedback.signalArguments.some(args=>args[0]==="game-melt"),2000,
                      "The decoy uses the spatial splash cue")
        } finally {
            guestFeedback.target=null
        }
        verify(host.act("leave"))
        if(guest.playing) verify(guest.act("leave"))
        host.finishClose(); guest.finishClose()
    }

    function test_convoyDeployAndFire_data() {
        return [{tag:"duel",size:2,narrow:true},{tag:"teams",size:4},{tag:"six",size:6,narrow:true},{tag:"eight",size:8},{tag:"mobile",size:8,narrow:true},
                {tag:"ten",size:10,narrow:true},{tag:"twelve",size:12,narrow:true},{tag:"twelve-wide",size:12}]
    }
    function test_convoyDeployAndFire(row) {
        failOnWarning(/ConvoyBoard.qml:.*TypeError/)
        if(row.narrow)verify(session.setLanguage("de"))
        if(Qt.platform.os!=="android" && Qt.platform.os!=="ios") {
            view.width=row.narrow?390:1320;view.height=row.narrow?760:890
        }
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"convoy",capacity:row.size,teams:2}))
        const pane=findChild(view,"gamePane")
        function child(name){return visualChild(pane.contentItem,name)}
        function press(name){
            const item=child(name)
            verify(item && item.visible && item.enabled,name)
            mouseClick(item)
        }
        function shot(name){
            if(!imageDirectory.length)return
            verify(waitForFrame(view.contentItem))
            if (name==="fleet") {
                const zone=child("convoySea_0")
                tryVerify(()=>zone && zone.width>0 && waitForFrame(zone))
            }
            verify(fixtures.saveWindow(view,imageDirectory+"/convoy-"+row.tag+"-"+name+".png"))
        }
        tryVerify(()=>pane.visible && pane.game.phase==="waiting" && child("arcadeLaunch")?.visible)
        press("arcadeLaunch")
        tryVerify(()=>child("convoyBoard")?.visible && child("convoyKind_1")?.width>10)
        verify(waitForPolish(view))
        press("convoyKind_1")
        if (row.size>2) {
            for(let i=0;i<row.size;++i) {
                const ships=pane.game.data.fleets[i]
                if(!ships?.length || i===0)continue
                for(let j=0;j<ships.length;++j) {
                    const icon=child("convoyAlly_"+i+"_"+j)
                    verify(icon?.visible && icon.width>0,"Each allied hull shows its module")
                    compare(icon.Accessible.name,child("convoyModule_"+ships[j][3]).Accessible.name,
                            "Allied modules have the same spoken name as the matching command")
                }
            }
        }
        press("convoyModule_3")
        tryVerify(()=>pane.game.data.fleets[0][1][3]===3)
        shot("fleet")
        verify(child("convoyKind_1").Accessible.name !== child("convoyKind_2").Accessible.name,
               "Two ships carrying decoys must still be distinguishable by voice control")
        press("convoyModule_1")
        tryVerify(()=>pane.game.data.fleets[0][1][3]===1)
        press("convoyCommit")
        tryVerify(()=>pane.game.data.wave===1 && child("convoySea_1")?.width>10)
        const camera=child("arcadeViewport_convoy")
        verify(waitForFrame(view.contentItem))
        tryVerify(()=>camera && !camera.enlarged,1200,"All captains are visible before aiming")
        let water=pane.game.data.water[1]
        let field=child("convoySea_1")
        let p=30
        while(p<80 && !(water[Math.floor(p/9)] & (1<<(p%9))))++p
        function target(){
            verify(waitForPolish(view))
            if(row.tag==="duel" && pane.game.data.wave===2) {
                field.forceActiveFocus(Qt.TabFocusReason)
                keyClick(Qt.Key_Right)
                tryVerify(()=>child("convoyStatus").text.includes("F5"))
                keyClick(Qt.Key_Escape)
                verify(!child("convoyReticle").visible && !pane.game.data.resolving)
                for(let dx=p%9-4;dx!==0;dx-=Math.sign(dx))keyClick(dx>0?Qt.Key_Right:Qt.Key_Left)
                for(let dy=Math.floor(p/9)-4;dy!==0;dy-=Math.sign(dy))keyClick(dy>0?Qt.Key_Down:Qt.Key_Up)
                if(p===40)keyClick(Qt.Key_Home)
                shot("aim")
                keyClick(Qt.Key_Return)
                tryVerify(()=>pane.game.data.resolving)
                return
            }
            tryVerify(()=>!camera.moving && !pane.game.data.resolving)
            const x=field.width*(p%9+.5)/9,y=field.height*(Math.floor(p/9)+.5)/9
            const coordinate=String.fromCharCode(65+p%9)+(Math.floor(p/9)+1)
            mouseMove(field,x,y)
            mousePress(field,x,y)
            try {
                verify(waitForFrame(view.contentItem))
                verify(!pane.game.data.resolving,"Pressing previews the order without committing")
                verify(child("convoyReticle")?.visible,"The selected deck must be visible before release")
                const status=child("convoyStatus").text
                verify(status.includes(coordinate),"Expected "+coordinate+" at wave "+pane.game.data.wave+", got "+status)
                if(row.tag==="twelve" && camera.enlarged) {
                    const rim=field.width*.425/9
                    for(const dir of [-1,1]) {
                        const gold=[.5,1.5,2.5].some(inset=>{
                            const c=fixtures.renderedColor(field,x+dir*(rim-inset/camera.zoom),y)
                            return c.r>.74 && c.g>.53 && c.r>c.b+.2
                        })
                        verify(gold,"The targeting ring must remain visible on both sides at high zoom")
                    }
                }
                shot(pane.game.data.wave===1?"sonar":"aim")
            } finally {
                mouseRelease(field,x,y)
            }
            tryVerify(()=>pane.game.data.resolving)
        }
        const order=i=>child("convoyKind_"+i)
        verify(order(1).Accessible.name.endsWith("5"),"Sonar announces the remaining charges")
        verify(order(0).checked && !order(1).checked,"Fire is visibly selected on the shared order strip")
        if(row.tag==="duel") {
            const own=child("convoySea_0"), home=pane.game.data.fleets[0][0][1]
            const x=own.width*(home%9+.5)/9,y=own.height*(Math.floor(home/9)+.5)/9
            mouseMove(own,x,y)
            tryVerify(()=>child("convoyReticle")?.visible && child("convoyStatus").text.includes("⊘"))
            mouseClick(own,x,y)
            verify(!pane.game.data.resolving,"The fire key must not spend an order on our own ship")
        }
        press("convoyKind_1")
        verify(!order(0).checked && order(1).checked)
        if (row.tag==="duel") {
            const finger=touchEvent(field)
            const x=field.width*(p%9+.5)/9,y=field.height*(Math.floor(p/9)+.5)/9
            finger.press(0,field,x,y).commit()
            tryVerify(()=>child("convoyReticle")?.visible)
            finger.move(0,field,x+60,y).commit()
            finger.release(0,field,x+60,y).commit()
            tryVerify(()=>!child("convoyReticle").visible)
            verify(!pane.game.data.resolving,"Dragging cancels the preview without spending sonar")
        }
        target()
        tryVerify(()=>pane.game.data.wave===2,11000)
        compare(pane.game.data.echoes[0][2],p)
        // The bots may have sunk a sonar ship during the same volley.
        const sonars=pane.game.data.fleets[0].filter(ship=>ship[3]===1)
        compare(sonars.reduce((sum,ship)=>sum+ship[4],0),4,"One sonar pulse spent")
        const afloat=ship=>Array.from({length:ship[0]===0?3:2},(_,i)=>ship[1]+i*ship[2])
            .some(cell=>pane.game.data.marks[0][cell]!=="2")
        compare(pane.game.data.charges[1],sonars.filter(afloat).reduce((sum,ship)=>sum+ship[4],0))
        verify(!child("convoyKind_1").enabled,"One active contact per team")
        // The opposite corner is legal, even across several other fleets.
        const far=row.size-1
        field=child("convoySea_"+far)
        water=pane.game.data.water[far]
        p=30
        for(let i=0;i<81;++i) {
            const q=(30+i)%81
            if((water[Math.floor(q/9)] & (1<<(q%9))) && pane.game.data.marks[far][q]==="0") {p=q; break}
        }
        shot("sea")
        if (row.size===12 && row.narrow) {
            const touch=field.mapToItem(view.contentItem,field.width*(p%9+.5)/9,field.height*(Math.floor(p/9)+.5)/9)
            mousePress(view.contentItem,touch.x,touch.y)
            try {
                tryVerify(()=>camera.enlarged && field.width*camera.zoom>camera.width*.70,1100)
            } finally {
                mouseRelease(view.contentItem,touch.x,touch.y)
            }
            verify(!pane.game.data.resolving,"Releasing a long press must not fire")
            compare(pane.game.data.wave,2,"Inspecting a basin must not fire")
        }
        target()
        tryVerify(()=>!!child("convoyShot_0"))
        verify(!!child("convoyFlight_0"),"A volley has a separately visible flight")
        verify(pane.game.data.volley.some(v=>v[0]===0 && v[1]===far))
        tryVerify(()=>child("convoyShot_0")?.f>.43)
        if (pane.game.data.volley.length>1)
            verify(!child("convoyFlight_1")?.visible,"The second ship waits for the first shot to arrive")
        shot("flight")
        if (row.size===12) {
            const last=pane.game.data.volley.length-1
            if(last>=3) {
                tryVerify(()=>child("convoyFlight_"+last)?.visible,8400,"The last flight still appears on a full sea")
                verify(!child("convoyFlight_0")?.visible)
            }
        }
        tryVerify(()=>child("convoyBoard").time>.72,10000)
        shot("impact")
        tryVerify(()=>pane.game.data.wave===3,11000)
        verify(!child("convoyCommit").visible)
    }

    function test_arcadeFunkenInspectOccupiedLand() {
        verify(session.setLanguage("de"))
        view.width=390; view.height=760
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"funken",capacity:1,teams:1}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing")
        const field=visualChild(host.contentItem,"funkenBoard")
        const first=host.game.data.board[0]
        const cell=first[1]*field.n+first[0]
        const tile=visualChild(host.contentItem,"funkenInspectCell_"+cell)
        verify(tile && tile.enabled)
        verify(fixtures.pressAccessible(tile))
        const card=visualChild(host.contentItem,"funkenInspection")
        tryVerify(()=>card && card.visible)
        compare(field.inspection.owners,1)
        compare(field.inspection.leaders[0],0)
        compare(field.inspection.field,0)
        compare(host.game.data.moves,0)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"funkenInspectClose")))
        tryVerify(()=>!card.visible)
        compare(host.game.data.moves,0)
        const free=field.frontier[0]
        const space=visualChild(host.contentItem,"funkenCell_"+free)
        mousePress(space)
        const ghost=visualChild(host.contentItem,"funkenGhost")
        tryVerify(()=>!!ghost?.visible,600,"Show a matching orientation without placing the tile")
        const orientation=ghost.mask
        compare(host.game.data.moves,0)
        if(imageDirectory.length) {
            verify(waitForPolish(view)); wait(250); verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/funken-aim.png"))
        }
        mouseRelease(space)
        tryVerify(()=>field.ready && !ghost.visible)
        compare(field.direction,orientation)
        gameFeedback.target=host;gameFeedback.clear()
        const impacts=()=>gameFeedback.signalArguments.filter(args=>args[0]==="game-move" || args[0]==="piece-core")
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"funkenPlace")))
        tryVerify(()=>host.game.data.moves===1)
        compare(impacts().length,0,"The tile has not touched the board yet")
        tryVerify(()=>impacts().length===1)
        verify(tile && tile===visualChild(host.contentItem,"funkenInspectCell_"+cell),
               "Adding land must keep the previous inspection target")
        const placed=host.game.data.board[1]
        const plot=visualChild(host.contentItem,"funkenInspectCell_"+(placed[1]*field.n+placed[0]))
        verify(fixtures.pressAccessible(plot))
        tryVerify(()=>card.visible && field.inspection.field>0)
        compare(field.inspection.region,host.players[0].score-host.game.data.bonuses[0])
        const board=field.camera
        verify(card.y>=board.y+board.height || card.x>=board.x+board.width,
               "Inspecting a district must keep the entire board visible")
        verify(visualChild(card,"funkenInspectClose").width>=44)
        verify(!visualChild(host.contentItem,"funkenPiece_0").visible)
        verify(!visualChild(card,"funkenContractTitle"),"The tile panel must not mix in scores from other turns")
        tryCompare(field,"stock",field.inspection.closed?5:4)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/funken-inspection.png"))
        }
        compare(host.game.data.moves,1)
        verify(host.act("leave"))
    }

    function test_arcadeFunkenPreviewsThenPlacesAndScoresLand() {
        verify(session.setLanguage("de"))
        view.width=390; view.height=760
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const chat=findChild(view,"chatPanel"), host=findChild(view,"gamePane")
        if(!chat.visible)mouseClick(findChild(view,"panelChat"))
        verify(fixtures.pressAccessible(findChild(chat,"chatAdd")))
        tryCompare(findChild(chat,"chatAddMenu"),"opened",true)
        verify(fixtures.pressAccessible(findChild(chat,"startArcade")))
        const picker=findChild(chat,"arcadePicker")
        tryCompare(picker,"opened",true)
        verify(fixtures.pressAccessible(visualChild(picker.contentItem,"pick_funken")))
        tryVerify(()=>host.visible && host.game.phase==="waiting" && host.game.game==="funken")
        for(let i=host.game.capacity-1;i>=2;--i) {
            verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeShrink")))
            tryVerify(()=>host.game.capacity===i && host.game.teams===i)
        }
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing" && host.game.data?.board?.length===2)
        const field=visualChild(host.contentItem,"funkenBoard")
        function press(name) {
            const item=visualChild(host.contentItem,name)
            verify(item && item.visible && item.enabled,name)
            verify(fixtures.pressAccessible(item))
        }
        const current=visualChild(host.contentItem,"arcadeTurnAvatar")
        verify(current && current.visible && current.seat===0)
        verify(!visualChild(host.contentItem,"funkenGuard_0").visible,"Choose land before assigning a guard")
        verify(!visualChild(host.contentItem,"funkenPlace").visible,"No confirm before preview")
        compare(field.territory,false)
        press("funkenOwnership")
        tryCompare(field,"territory",true)
        compare(host.game.data.moves,0)
        press("funkenOwnership")
        tryCompare(field,"territory",false)
        let split=false
        for(let i=0;i<15;++i) {
            tryVerify(()=>host.game.data.turn===0 && host.game.data.moves===i*2,6000)
            const d=host.game.data
            const k=d.offer.findIndex((t,k)=>!!t[1] && field.sites.some(s=>s[1]&(15<<(4*k))))
            press("funkenPiece_"+Math.max(0,k))
            const tile=visualChild(host.contentItem,"handTile_"+Math.max(0,k))
            if(k>=0 && d.offer[k][1]!==15)press("funkenRotate")
            verify(field.frontier.length>0)
            const cell=field.frontier[Math.floor(field.frontier.length/2)]
            press("funkenCell_"+cell)
            verify(field.ready && (field.rotations(cell)&(1<<field.turns)))
            verify(waitForPolish(view))
            verify(tile.visible && tile.width>0 && Math.abs(tile.width-tile.height)<=1,
                   "Adding confirm and rotation actions never stretches the selected landscape")
            compare(host.game.data.moves,i*2)
            if((i===0 && (field.preview.allowed&1)) || (!split && k>=0 && field.preview.allowed===3)) {
                press("funkenGuard_0")
                compare(field.preview.guard,0)
                if(i===0)compare(field.preview.points,0)
                press("funkenGuard_1")
                compare(field.preview.guard,1)
                if(k>=0 && field.preview.allowed===3) {
                    press("funkenGuard_2")
                    compare(field.preview.guard,2)
                    split=true
                    if(imageDirectory.length){
                        verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
                        verify(fixtures.saveWindow(view,imageDirectory+"/funken-choice.png"))
                    }
                }
            }
            const points=field.preview.points
            verify(Number.isInteger(points))
            const reserve=field.stock+field.preview.returned-Number(!!field.preview.guard)
            verify(Number.isInteger(reserve) && reserve>=0 && reserve<=5)
            const gain=visualChild(host.contentItem,"funkenGain_0")
            verify(gain.mapToItem(field,0,0).y>=field.camera.y,"Score changes leave the contract strip clear")
            const district=field.preview
            const summary=visualChild(host.contentItem,"funkenDistrictValue")
            verify(summary && summary.visible)
            verify(summary.text.includes("★ "+district.region))
            verify(summary.text.includes(district.closed?"✓":"◇ "+district.open))
            verify(district.cells.includes(cell))
            compare(district.gaps.reduce((sum,mask)=>sum+mask.toString(2).split("1").length-1,0),district.open)
            const total=host.players[0].score+points
            tryCompare(visualChild(host.contentItem,"funkenPreview"),"opacity",1)
            if(i===14 && imageDirectory.length) {
                verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/funken-preview.png"))
            }
            press("funkenPlace")
            tryVerify(()=>host.game.data.moves===i*2+1)
            compare(host.players[0].score,total)
            compare(field.stock,reserve,"Return preview matches the authoritative guard supply")
            verify(!summary.visible)
            const actual=channel.funkenInspect(cell%field.n,Math.floor(cell/field.n))
            const feature=district.guard===2 ? actual.other : actual
            for(const key of ["region","open","cells","gaps","leaders","votes"])compare(feature[key],district[key],key)
            if(k>=0 && field.tiles[d.board.length][6]===2) {
                press("funkenInspectCell_"+cell)
                compare(field.inspection.terrain,d.offer[k][0]===5?4:3)
                press("funkenRegion_0")
                compare(field.inspection.terrain,d.offer[k][0])
                press("funkenRegion_1")
                if(imageDirectory.length){
                    tryVerify(()=>!field.effectRunning)
                    verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/funken-split.png"))
                }
                press("funkenInspectClose")
            }
        }
        verify(host.act("leave"))
    }

    function openFullGrove() {
        verify(session.setLanguage("de"))
        view.width=390; view.height=760
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"funken",capacity:8,teams:8}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing" && host.game.data?.turn===0)
        compare(host.players.length,8)
        compare(host.game.data.board.length,8)
        const child=name=>visualChild(host.contentItem,name)
        tryVerify(()=>child("funkenBoard")?.visible && child("arcadeViewport_funken") && child("arcadeZoom"))
        const field=child("funkenBoard")
        const viewport=child("arcadeViewport_funken")
        const zoom=child("arcadeZoom")
        verify(viewport && zoom && field)
        tryVerify(()=>viewport.enlarged && viewport.zoom*field.unit>=42)
        return {host,child,field,viewport,zoom}
    }
    function test_arcadeFunkenAccessibleSelectionRevealsClippedLand() {
        const {host,child,field,viewport}=openFullGrove()
        const inside=item=>{
            const r=item.mapToItem(viewport,Qt.rect(0,0,item.width,item.height))
            return r.x>=-.5 && r.x+r.width<=viewport.width+.5 && r.y>=-.5 && r.y+r.height<=viewport.height+.5
        }
        const plots=field.tiles.map(row=>child("funkenInspectCell_"+(row[0]+row[1]*field.n)))
        const plot=plots.find(item=>!inside(item))
        verify(!!plot)
        verify(fixtures.pressAccessible(plot))
        tryVerify(()=>inside(plot),1200,"Reveal all edges of the inspected plot")
        verify(fixtures.pressAccessible(child("funkenInspectClose")))
        const space=field.frontier.map(cell=>child("funkenCell_"+cell)).find(item=>!inside(item))
        verify(!!space)
        verify(fixtures.pressAccessible(space))
        tryVerify(()=>inside(space),1200,"Reveal the placement before confirming")
        compare(host.game.data.moves,0)
        verify(host.act("leave"))
    }

    function test_arcadeFunkenEightSeatsCompeteAndRematch() {
        const {host,child,field,viewport,zoom}=openFullGrove()
        const id=host.game.id
        verify(fixtures.pressAccessible(zoom))
        tryVerify(()=>!viewport.enlarged)
        verify(fixtures.pressAccessible(zoom))
        tryVerify(()=>viewport.enlarged)
        for(let turn=0;turn<15;++turn) {
            const moves=host.game.data.moves
            compare(moves,turn*8)
            const cell=field.frontier[turn%field.frontier.length]
            if(field.atlas.tip.length) {
                verify(fixtures.pressAccessible(child("funkenTip")))
                verify(field.ready && field.preview.guard===0)
            } else verify(fixtures.pressAccessible(child("funkenCell_"+cell)))
            verify(fixtures.pressAccessible(child("funkenPlace")))
            tryVerify(()=>host.game.phase==="finished" || (host.game.data.moves>moves && host.game.data.turn===0),20000)
            if(imageDirectory.length && (turn===6 || turn===12)) {
                if(turn===12) {view.width=1170;view.height=820}
                for(let i=0;i<8;i++)compare(child("funkenScore_"+i).text,String(host.players[i].score))
                tryVerify(()=>fixtures.portraitHasDetail(child("arcadeAvatar_0")))
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/funken-"+turn+".png"))
                if(turn===12) {
                    if(viewport.enlarged)verify(fixtures.pressAccessible(zoom))
                    tryVerify(()=>!viewport.enlarged)
                    const land=field.tiles.slice(8)
                    const plot=land.find(v=>v[6]===1 && v[3]) || land.find(v=>v[6]===1) || land[0]
                    const target=child("funkenInspectCell_"+(plot[0]+plot[1]*field.n))
                    verify(fixtures.pressAccessible(child("funkenOwnership")))
                    verify(waitForFrame(view.contentItem))
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/funken-borders.png"))
                    mouseClick(target)
                    tryCompare(child("funkenInspection"),"visible",true)
                    compare(field.inspection.owners,plot[6]===2?plot[7]:plot[5])
                    compare(host.game.data.moves,104)
                    verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/funken-owners.png"))
                    verify(fixtures.pressAccessible(child("funkenInspectClose")))
                }
            }
        }
        compare(host.game.phase,"finished")
        compare(host.game.data.moves,120)
        tryVerify(()=>!!child("arcadeResultsTable"))
        const podium=child("arcadeResults")
        for (const row of podium.rows) {
            compare(row.stats[0],host.players[row.pos].score)
            compare(row.stats[0],row.stats[1]+row.stats[2])
            compare(row.stats[2],host.game.data.bonuses[row.pos])
        }
        if(imageDirectory.length) {
            tryCompare(child("arcadeResults").parent,"opacity",1)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/funken-results.png"))
        }
        resizeGameWindow(390,432)
        const table=child("arcadeResultsTable")
        tryVerify(()=>table.height>=40 && table.contentHeight>0)
        const jump=child("arcadePersonalRank"), mine=child("arcadeName_0")
        // Full-screen phones can ignore a window resize. Exercise both real layouts.
        if(view.height<=432)verify(table.height<table.contentHeight)
        if(table.contentHeight>table.height) {
            verify(jump && jump.visible && jump.enabled,"Personal rank remains reachable in long results")
            const first=mine.mapToItem(table,0,0).y<table.contentHeight*.5
            table.contentY=first ? table.contentHeight-table.height : 0
            verify(waitForFrame(view.contentItem))
            verify(fixtures.pressAccessible(jump))
        } else {
            verify(!jump.enabled)
            for(let seat=0;seat<8;seat++) {
                const name=child("arcadeName_"+seat)
                const y=name.mapToItem(table,0,0).y
                verify(y>=-.5 && y+name.height<=table.height+.5)
            }
        }
        tryVerify(()=>{ const y=mine.mapToItem(table,0,0).y;return y>=-.5 && y+mine.height<=table.height+.5 })
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/funken-rank.png"))
        resizeGameWindow(390,760)
        verify(fixtures.pressAccessible(child("arcadeRematch")))
        tryVerify(()=>host.game.id!==id && host.game.phase==="waiting")
        compare(host.game.capacity,8)
        compare(host.players.length,1)
    }

    function test_arcadePickerAlwaysOffersAtLeastTwoSeats() {
        for(const [id,rule] of Object.entries(channel.arcadeRules)) {
            compare(rule.sizes[0],2,id)
            verify(rule.sizes.includes(rule.capacity),id)
        }
    }

    function test_arcadeLobbySwapsOccupiedSeatsByTapAndDrag() {
        const owner=session.userName, guest=remoteSession.userName
        try {
            checkSeatSwaps()
        } finally {
            session.setUserName(owner)
            remoteSession.setUserName(guest)
        }
    }
    function checkSeatSwaps() {
        verify(session.setLanguage("de"))
        resizeGameWindow(390,760)
        verify(session.setUserName("Lunar Puffin"))
        verify(remoteSession.setUserName("Mischievous Quokka"))
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>channel.chatReady && remoteChannel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"cloud",capacity:4,teams:2}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        verify(remoteChannel.gameAction("join",{id:host.game.id,round:host.game.round}))
        tryVerify(()=>host.players.length===2)
        const slot=i=>visualChild(host.contentItem,"arcadeSlot_"+i)
        verify(slot(0).visible && slot(1).visible)
        function checkTeams(label) {
            verify(waitForPolish(view))
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/teams-lobby-"+label+".png"))
            for(const i of [0,1]) {
                const team=Info.teamName(host.game.id,host.players[i].team)
                const subtitle=visualChild(slot(i),"arcadeSeatTeam_"+i)
                verify(subtitle?.visible && !subtitle.truncated,"A seat keeps its team when the header scrolls out of view")
                compare(subtitle.text,team)
                verify(slot(i).Accessible.description.includes(team))
                compare(visualChild(slot(i),"arcadeSeatName_"+i).font.bold,host.players[i].id===channel.ownId)
            }
        }
        checkTeams("before")
        verify(fixtures.pressAccessible(slot(0)))
        verify(fixtures.pressAccessible(slot(1)))
        tryVerify(()=>host.players[1].id===channel.ownId)
        checkTeams("after")
        resizeGameWindow(1120,760)
        checkTeams("desktop")
        compare(host.game.owner,channel.ownId)
        tryVerify(()=>remoteChannel.games.find(g=>g.id===host.game.id)?.players[0].id===remoteChannel.ownId)
        verify(waitForPolish(view))
        const from=slot(1), to=slot(0).mapToItem(from,slot(0).width/2,slot(0).height/2)
        mouseDrag(from,from.width/2,from.height/2,to.x-from.width/2,to.y-from.height/2,Qt.LeftButton)
        tryVerify(()=>host.players[0].id===channel.ownId)
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing")
    }

    function test_arcadeForestReadinessTracksHumans() {
        verify(session.setLanguage("de"))
        if (Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
            view.width=390; view.height=760
        }
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(channel.gameAction("start",{id:"",round:0,game:"forest",capacity:4,teams:2}))
        const host=findChild(view,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        const id=host.game.id
        verify(remoteChannel.gameAction("join",{id:id,round:host.game.round}))
        tryVerify(()=>host.players.length===2)
        verify(host.act("launch"))
        tryVerify(()=>host.game.data?.ready?.[3]===1)
        const ready=visualChild(host.contentItem,"forestPreparation")
        const viewport=visualChild(host.contentItem,"arcadeViewport_forest")
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeZoom")))
        tryVerify(()=>viewport.contentWidth<=viewport.width+1)
        verify(ready.text.includes("0/2"),"Two humans must confirm. Both bots are automatic.")
        const first=visualChild(host.contentItem,"forestCard_0")
        const second=visualChild(host.contentItem,"forestCard_1")
        verify(first && first.enabled && first.visible && second && second.enabled && second.visible)
        verify(first.Accessible.name && second.Accessible.name)
        const chosen=host.game.data.offers[0][2]
        verify(fixtures.pressAccessible(second))
        tryVerify(()=>host.game.data.offers[0][3]===chosen)
        compare(remoteChannel.currentGame.data.offers[0].length,0,"The other team sees the bonus only at wave start")
        verify(second.checked)
        verify(!first.checked)
        tryVerify(()=>ready.text.includes("1/2"))
        compare(host.game.data.phase,"build")
        verify(!second.enabled)
        compare(ready.Accessible.description,host.players[1].name)
        verify(visualChild(host.contentItem,"readyMark_0").visible)
        verify(!visualChild(host.contentItem,"readyMark_1").visible)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-forest-ready.png"))
        }
        tryVerify(()=>remoteChannel.currentGame.data?.ready?.[0]===1)
        const otherCard=remoteChannel.currentGame.data.offers[1][1]
        verify(remoteChannel.gameAction("play",{id:id,round:remoteChannel.currentGame.round,input:{op:"card",wave:1,card:otherCard}}))
        tryVerify(()=>host.game.data.phase==="fight")
        verify(!ready.visible)
        verify(waitForPolish(view))
        verify(viewport.contentWidth<=viewport.width+1,"Starting a wave keeps the selected map overview")
        compare(host.game.data.boosts[0][chosen],1)
        tryVerify(()=>remoteChannel.currentGame.data?.boosts?.[0]?.[chosen]===1)
        verify(!visualChild(host.contentItem,"readyMark_0").visible)
        verify(host.act("leave"))
        tryVerify(()=>!host.playing)
        tryVerify(()=>remoteChannel.currentGame.players?.[0]?.computer===true)
        compare(remoteChannel.currentGame.phase,"playing")
        compare(remoteChannel.currentGame.owner,remoteChannel.ownId)
    }

    function test_partyWordFeedbackIdentifiesLetterMissAndScore() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show();controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(channel.gameAction("start",{id:"",round:0,game:"word",capacity:2,teams:2,language:"en"}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        verify(remoteChannel.gameAction("join",{id:host.game.id,round:host.game.round}))
        tryVerify(()=>host.players.length===2 && guest.visible)
        verify(host.act("launch"))
        tryVerify(()=>guest.game.data?.choices?.length===3 && !!host.contentItem)
        const choices=guest.game.data.choices
        const longest=choices.reduce((a,b)=>a.length>=b.length?a:b)
        const word=longest.toUpperCase()
        verify(guest.act("play",{input:{op:"select",index:choices.indexOf(longest)}}))
        tryVerify(()=>host.game.data.phase===1 && !!host.contentItem)
        const answer=visualChild(host.contentItem,"partyAnswer")
        const submit=visualChild(host.contentItem,"partySubmit")
        compare(submit.glyph,"send")
        compare(submit.Accessible.name,answer.placeholderText)
        const feedback=visualChild(host.contentItem,"partyFeedback")
        verify(answer && submit && feedback)
        const score=visualChild(host.contentItem,"partyScore")
        verify(score?.visible && score.text===String(host.game.players[0].score),"The score stays visible when the team name is elided")
        const squad=visualChild(host.contentItem,"partyTeam")
        verify(squad?.visible && score.x>=squad.x+squad.width && score.x-(squad.x+squad.paintedWidth)<16,
               "Keep the score beside the team, separate from the points for solving the word")
        const potential=visualChild(host.contentItem,"guessReward")
        compare(potential.text,"+"+host.game.data.value)
        const timer=visualChild(host.contentItem,"roundClock")
        verify(timer?.visible && /^\d+:\d\d$/.test(timer.text),"The countdown is readable without a symbol font")
        verify(answer.height>=44 && submit.width>=44 && submit.height>=44,"The guess and submit controls need full-sized touch targets")
        const feather=visualChild(host.contentItem,"wordTurnFeather")
        verify(!!feather)
        tryCompare(feather,"recipient",host.game.data.turn)
        const glyphs=visualChild(host.contentItem,"partyGlyphs")
        const first=visualChild(glyphs,"revealedLetter_0")
        const last=visualChild(glyphs,"revealedLetter_"+(glyphs.letterCount-1))
        if (Qt.platform.os!=="android" && Qt.platform.os!=="ios") {
            for (const width of [353,365,376,390]) {
                view.width=width
                verify(waitForFrame(view.contentItem))
                if (glyphs.width>=glyphs.letterCount*14)
                    compare(first.mapToItem(glyphs,0,0).y,last.mapToItem(glyphs,0,0).y,
                            "The last letter stays on the word baseline at "+width)
            }
        }
        function send(value) {
            answer.text=value
            verify(fixtures.pressAccessible(submit))
        }
        send(Array.from(word)[0]+"\u0308")
        tryVerify(()=>host.game.data.effect==="letter" && feedback.visible)
        compare(feedback.kind,"letter"); compare(feedback.who,0)
        tryVerify(()=>first && first.visible && first.text.toUpperCase()===Array.from(word)[0])
        tryVerify(()=>!!visualChild(host.contentItem,"letterPath_0")?.visible,500,
                  "The guess links the sender to the revealed letter")
        const owl=visualChild(host.contentItem,"wordOwl")
        verify(owl && owl.visible && !owl.sleeping)
        verify(owl.mapToItem(first,0,owl.height).y<=0,"A reaction never covers the answer")
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/word-letter.png"))
        }
        const wrong=Array.from("XYZQABCDEFGHIJKLMNOPQRSTUVWXYZ").find(c=>!word.includes(c))
        verify(!!wrong)
        send(wrong)
        tryVerify(()=>host.game.data.effect==="miss" && feedback.visible)
        compare(feedback.kind,"miss");compare(host.game.data.mistakes,1)
        answer.text=wrong.toLowerCase()
        verify(!submit.enabled,"A repeated letter must not be sent as another guess")
        answer.text=wrong.toLowerCase()+"\u0301"
        verify(!submit.enabled,"An accent must not turn a repeated miss into a new attempt")
        answer.text="!42"
        verify(!submit.enabled,"Keep malformed guesses available for correction")
        compare(answer.text,"!42")
        answer.text="Été"
        verify(submit.enabled,"Accents are valid guesses")
        verify(owl.sleeping)
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/word-miss.png"))
        }
        send(word)
        tryVerify(()=>host.game.data.effect==="correct" && feedback.visible)
        compare(feedback.kind,"correct")
        verify(!owl.sleeping)
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/word-points.png"))
        }
        verify(host.game.players[0].score>0,"A correct word awards the guesser")
        const credit=visualChild(host.contentItem,"partyGain_0")
        verify(credit && credit.visible && credit.text.includes("+"+host.game.players[0].score))
        verify(host.act("leave"))
        if(guest.playing)verify(guest.act("leave"))
        host.finishClose();guest.finishClose()
    }

    function openArcadeDuelFromGarden(gameId) {
        verify(session.setLanguage("de"))
        if (Qt.platform.os !== "ios" && Qt.platform.os !== "android") {
            view.width = 390; view.height = 760
            controllerView.width = 390; controllerView.height = 650
        }
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.initialize())
        tryVerify(()=>view.atHome && channel.chatReady)
        const office=()=>visualChild(view.contentItem,"studio")
        tryVerify(()=>!!office()?.visible)
        const menu=openOfficeMenu(view)
        mouseClick(findChild(menu,"studioRoomJoin"))
        tryVerify(()=>channel.joined && channel.chatReady && view.studioSelected)
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        const chat=findChild(view,"chatPanel"), draft=findChild(chat,"chatDraft")
        mouseClick(findChild(view,"panelChat"))
        tryVerify(()=>chat.visible && draft.visible)
        draft.text="Bis gleich im Garten."
        function shot(window,label) {
            const drawer=findChild(window,"sceneDrawer")
            if(drawer.visible) tryCompare(drawer,"opacity",1)
            verify(waitForPolish(window));verify(waitForFrame(window.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(window,imageDirectory+"/journey-"+label+".png"))
        }
        shot(view,"chat")
        mouseClick(findChild(chat,"chatAdd"))
        tryCompare(findChild(chat,"chatAddMenu"),"opened",true)
        shot(view,"actions")
        mouseClick(findChild(chat,"startArcade"))
        const picker=findChild(chat,"arcadePicker")
        tryCompare(picker,"opened",true)
        const choice=visualChild(picker.contentItem,"pick_"+gameId)
        shot(view,"games")
        mouseClick(choice)
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        const id=host.game.id
        const hostControl=name=>visualChild(host.contentItem,name)
        for(let n=host.game.capacity;n>2;--n) {
            mouseClick(hostControl("arcadeShrink"))
            tryVerify(()=>host.game.capacity===n-1)
        }
        function leaveGame() {
            function close(pane) {
                const inPlay=pane.playing
                mouseClick(visualChild(pane.contentItem,"gameLeave"))
                if(inPlay) {
                    const prompt=findChild(pane,"gameDepartureConfirmation")
                    tryCompare(prompt,"opened",true)
                    verify(waitForPolish(prompt.contentItem))
                    verify(waitForFrame(pane.contentItem))
                    const leave=prompt.standardButton(Dialog.Ok)
                    verify(leave.visible && leave.width>=44 && leave.height>=44)
                    mouseClick(leave)
                    tryCompare(prompt,"opened",false)
                }
            }
            close(host)
            tryVerify(()=>view.studioSelected && !!office()?.visible && !host.visible)
            mouseClick(findChild(view,"panelChat"))
            tryVerify(()=>chat.visible && draft.visible)
            compare(draft.text,"Bis gleich im Garten.")
            compare(channel.joinedHostId,channel.ownId)
            const actor=()=>visualChild(office(),"studioActor_"+channel.ownId)
            tryVerify(()=>!!actor()?.visible && actor().opacity===1)
            shot(view,"return")
            if(guest.playing)tryVerify(()=>guest.game.players[0].computer && guest.game.owner===remoteChannel.ownId)
            close(guest)
            tryVerify(()=>controllerView.studioSelected && !guest.visible)
        }
        return {host,guest,hostControl,id,shot,leaveGame}
    }
    function test_neonDirectHitsEndInOneResultAndAPlayableRematch() {
        const {host,guest,hostControl,id,shot,leaveGame}=openArcadeDuelFromGarden("neon")
        const invitation=()=>visualChild(controllerView.contentItem,"gameCard_"+id)
        tryVerify(()=>!!invitation()?.visible)
        shot(controllerView,"neon-invited")
        mouseClick(findChild(invitation(),"gameJoin"))
        tryVerify(()=>host.players.length===2 && guest.visible)
        mouseClick(hostControl("arcadeMode_control"))
        tryVerify(()=>guest.game.mode==="control" && host.game.mode==="control")
        shot(view,"neon-lobby")
        gameFeedback.target=host
        guestFeedback.target=guest
        gameFeedback.clear()
        guestFeedback.clear()
        roomSounds.clear()
        const endings=spy=>spy.signalArguments.map(args=>args[0]).filter(k=>["game-triumph","game-end","game-draw"].includes(k))
        mouseClick(hostControl("arcadeLaunch"))
        tryVerify(()=>!!hostControl("neonFire")?.visible && guest.game.phase==="playing")
        const me=()=>host.game.data.pilots[0], rival=()=>guest.game.data.pilots[1]
        shot(view,"neon-ready")
        // Advance into mutual sight along the open lane with the on-screen stick.
        const pad=hostControl("neonMovePad")
        const startX=me()[0]
        const touch=touchEvent(pad)
        touch.press(0,pad,pad.width/2,pad.height*.035).commit()
        try {
            tryVerify(()=>Math.abs(me()[0]-startX)>1.5 && host.game.data.pilots[1][0]>0 && guest.game.data.pilots[0][0]>0)
        } finally { touch.release(0,pad,pad.width/2,pad.height*.035).commit() }
        shot(view,"neon-contact")
        let lastTap=0
        for(let life=2;life>0;--life) {
            for(let hit=1;hit<=3;++hit) {
                tryVerify(()=>me()[6]===0)
                const before=me()[11]
                const firedAt=Date.now()
                mouseClick(hostControl("neonFire"))
                tryVerify(()=>me()[11]===before+1,2000,
                          "Pulse "+(before+1)+" refused after recharge, previous tap was "+(firedAt-lastTap)+"ms ago")
                lastTap=firedAt
                compare(me()[10],(2-life)*3+hit,"A straight shot with both pilots visible must connect")
                if(hit===1 && life===2) {
                    tryVerify(()=>rival()[3]===2)
                    shot(view,"neon-hit")
                    shot(controllerView,"neon-hit-received")
                }
            }
            tryVerify(()=>rival()[4]===life-1)
            if(life===2) {
                const guard=visualChild(guest.contentItem,"neonSpawnGuard")
                tryVerify(()=>!!guard?.visible)
                shot(controllerView,"neon-respawn")
                tryVerify(()=>!guard.visible,3500)
            }
        }
        tryVerify(()=>host.game.phase==="finished" && guest.game.phase==="finished")
        compare(host.game.winner,channel.ownId)
        compare(me()[11],6)
        tryVerify(()=>!!hostControl("arcadeResultsTable")?.visible && !!visualChild(guest.contentItem,"arcadeResultsTable")?.visible)
        tryCompare(hostControl("arcadeResults").parent,"opacity",1)
        compare(endings(gameFeedback),["game-triumph"])
        compare(endings(guestFeedback),["game-end"])
        compare(roomSounds.count,0)
        shot(view,"neon-win")
        shot(controllerView,"neon-loss")
        compare(hostControl("arcadeStat_0_0").text,"2","Remaining lives explain why this 0–0 match has a winner")
        compare(hostControl("arcadeStat_1_0").text,"0")
        compare(hostControl("arcadeStat_0_1").text,"6")
        mouseClick(hostControl("arcadeRematch"))
        tryVerify(()=>host.game.id!==id && host.game.phase==="waiting")
        const replay=host.game.id
        compare(host.game.mode,"control")
        tryVerify(()=>remoteChannel.games.some(g=>g.id===replay && g.phase==="waiting"))
        compare(guest.game.id,id)
        mouseClick(visualChild(guest.contentItem,"arcadeRematch"))
        tryVerify(()=>host.players.length===2 && guest.game.id===replay)
        shot(view,"neon-replay")
        mouseClick(hostControl("arcadeLaunch"))
        tryVerify(()=>!!hostControl("neonFire")?.visible && guest.game.phase==="playing")
        compare(me()[10],0)
        compare(rival()[4],2)
        compare(rival()[3],3)
        compare(me()[5],8)
        gameFeedback.target=null
        guestFeedback.target=null
        leaveGame()
    }
    function test_arcadeScoreboardOffersHostFirstReplayAfterTwoHumanRounds() {
        const {host,guest,hostControl,id,shot,leaveGame}=openArcadeDuelFromGarden("word")
        const language=hostControl("arcadeLanguage")
        mouseClick(language)
        tryCompare(language.popup,"opened",true)
        const languages=language.popup.contentItem, french=language.indexOfValue("fr")
        languages.positionViewAtIndex(french,ListView.Center)
        tryVerify(()=>!!languages.itemAtIndex(french))
        verify(waitForFrame(view.contentItem))
        mouseClick(languages.itemAtIndex(french))
        tryVerify(()=>host.game.language==="fr")
        const invitation=()=>visualChild(controllerView.contentItem,"gameCard_"+id)
        tryVerify(()=>!!invitation()?.visible)
        shot(controllerView,"invited")
        mouseClick(findChild(invitation(),"gameJoin"))
        tryVerify(()=>host.players.length===2 && guest.visible)
        mouseClick(hostControl("arcadeDuration_120"))
        tryVerify(()=>guest.game.duration===120 && host.game.duration===120)
        verify(!visualChild(guest.contentItem,"arcadeDuration_120"))
        compare(visualChild(guest.contentItem,"arcadeGuestTime").text,"2:00")
        function checkSurface(phase) {
            verify(waitForFrame(view.contentItem))
            const paper=fixtures.renderedColor(view.footer,4,4)
            verify(paper.r<.25 && paper.g<.3 && paper.b<.35,phase+" keeps the game colours")
        }
        checkSurface("Lobby")
        shot(view,"lobby")
        const hints=hostControl("arcadeMode_hints")
        verify(hints?.visible && hints.Accessible.checkable && !hints.Accessible.checked)
        if(view.width>=390) verify(!hints.iconOnly,"Name the modes when two labels fit across the lobby")
        const summary=visualChild(guest.contentItem,"arcadeSelectedMode")
        verify(summary.visible && summary.text.length>0)
        mouseClick(hints)
        tryVerify(()=>summary.text===hints.text && hints.Accessible.checked)
        mouseClick(hostControl("arcadeMode_classic"))
        tryVerify(()=>!hints.Accessible.checked && summary.text!==hints.text)
        const launch=visualChild(host.contentItem,"arcadeLaunch")
        compare(launch.glyph,"play")
        compare(launch.Accessible.name,qsTranslate("ArcadePane","Start game"))
        const accent=fixtures.renderedColor(launch,launch.width*.12,launch.height*.6)
        verify(accent.r>accent.b && accent.r>accent.g,"Word Rescue carries its warm accent into the lobby")
        gameFeedback.target=host
        gameFeedback.clear()
        if (audio.outputAvailable) compare(audio.notificationVolume,0)
        roomSounds.clear()
        guestFeedback.target=guest
        guestFeedback.clear()
        const endings=spy=>spy.signalArguments.map(args=>args[0]).filter(k=>k==="game-end" || k==="game-win")
        mouseClick(launch)
        for(const [author,reader] of [[guest,host],[host,guest]]) {
            const secret=()=>visualChild(author.contentItem,"secret_0")
            tryVerify(()=>!!secret()?.visible && secret().enabled,8000)
            const word=secret().text
            shot(author===host?view:controllerView,author===host?"choose2":"choose1")
            mouseClick(secret())
            const answer=()=>visualChild(reader.contentItem,"partyAnswer")
            tryVerify(()=>reader.game.data.phase===1 && !!answer()?.visible)
            verify(reader.game.data.seconds>90 && reader.game.data.seconds<=120)
            const guess=text=>{
                answer().text=text
                const send=visualChild(reader.contentItem,"partySubmit")
                tryVerify(()=>send.visible && send.enabled)
                mouseClick(send)
            }
            if (reader===guest) {
                guess(word.toUpperCase()==="LUNE"?"SOLEIL":"LUNE")
                tryVerify(()=>reader.game.data.mistakes===1)
            }
            shot(reader===host?view:controllerView,reader===host?"guess1":"guess2")
            guess(word)
            tryVerify(()=>author.game.data.phase===2)
        }
        tryVerify(()=>host.game.phase==="finished" && guest.game.phase==="finished",8000)
        compare(host.game.data.round,host.game.data.total,"The last word stays on the last round during the transition")
        if (!visualChild(host.contentItem,"arcadeResultsTable"))
            compare(endings(gameFeedback).length,0,"The last move owns the sound until the scoreboard opens")
        verify(waitForPolish(view))
        tryVerify(()=>!!visualChild(host.contentItem,"arcadeResultsTable"))
        compare(host.game.winner,channel.ownId)
        const champion=visualChild(host.contentItem,"arcadeChampion_0")
        verify(!!champion && champion.visible && champion.width>=40,"Show the actual winner on the banner")
        if (view.width===390 && view.height===760) {
            resizeGameWindow(568,320)
            verify(champion.visible && champion.width>=40,"Keep the winner visible after rotating to landscape")
            tryCompare(visualChild(host.contentItem,"arcadeResults").parent,"opacity",1)
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/word-winner-landscape.png"))
            resizeGameWindow(390,760)
        }
        compare(endings(gameFeedback),["game-win"])
        compare(roomSounds.count,0,"Game feedback must not play through the test machine's speakers")
        tryVerify(()=>!!visualChild(guest.contentItem,"arcadeResultsTable"))
        compare(endings(guestFeedback),["game-end"])
        const table=visualChild(host.contentItem,"arcadeResultsTable")
        checkSurface("Results")
        if (view.width===390) {
            verify(table.contentWidth<=table.width,"Word scores fit without horizontal scrolling")
            const conversation=findChild(view,"conversation")
            compare(host.width,conversation.width,"The game uses the full conversation without a second frame")
            const outcome=visualChild(host.contentItem,"arcadeOutcome")
            verify(outcome && !outcome.truncated && outcome.text.includes(host.players[0].name))
            const playAgain=visualChild(host.contentItem,"arcadeRematch")
            verify(playAgain.height>=44 && playAgain.visible)
            verify(table.height>=table.contentHeight,"Both players fit at once")
        }
        if(imageDirectory.length) {
            tryCompare(visualChild(host.contentItem,"arcadeResults").parent,"opacity",1)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-results.png"))
            const previous=session.theme
            try {
                verify(session.setTheme("dark"))
                verify(waitForFrame(controllerView.contentItem))
                verify(fixtures.saveWindow(controllerView,imageDirectory+"/arcade-results-guest.png"))
            } finally { verify(session.setTheme(previous)) }
        }
        verify(channel.sendChat("Noch eine Runde?"))
        tryVerify(()=>remoteChannel.messages.some(m=>m.text==="Noch eine Runde?"))
        compare(endings(gameFeedback),["game-win"],"Refreshing chat must not repeat the result sound")
        compare(endings(guestFeedback),["game-end"])
        gameFeedback.target=null
        guestFeedback.target=null
        compare(hostControl("arcadeRematch").Accessible.name,qsTranslate("ArcadePane","Play again"))
        mouseClick(hostControl("arcadeRematch"))
        tryVerify(()=>host.game.id!==id && host.game.phase==="waiting")
        const replayId=host.game.id
        checkSurface("Replay")
        compare(host.game.language,"fr")
        compare(host.game.duration,120)
        tryVerify(()=>visualChild(host.contentItem,"arcadeDuration_120")?.primary)
        compare(host.players.length,1)
        tryVerify(()=>remoteChannel.games.some(g=>g.id===replayId && g.phase==="waiting"))
        compare(guest.game.id,id,"The guest remains in the previous result until opting in")
        const rotateGuest = Qt.platform.os!=="ios" && Qt.platform.os!=="android"
        if (rotateGuest) {
            controllerView.width=568
            controllerView.height=320
            verify(waitForPolish(controllerView))
            verify(waitForFrame(controllerView.contentItem))
        }
        const chatTab=findChild(controllerView,"panelChat")
        tryVerify(()=>chatTab && chatTab.visible)
        mouseClick(chatTab)
        const panel=findChild(controllerView,"chatPanel")
        let card
        tryVerify(()=>{card=findChild(panel,"gameCard_"+replayId);return card && card.visible})
        const records=panel.records
        compare(records.filter(r=>r.game===replayId).length,1,"The replay has one invitation")
        compare(records.filter(r=>r.game===id).length,0,"The finished match is not an invitation")
        const invitationIndex=records.findIndex(r=>r.game===replayId)
        const messageIndex=records.findIndex(r=>r.text==="Noch eine Runde?")
        verify(messageIndex>=0 && invitationIndex>messageIndex,"The replay invitation follows the latest message")
        compare(card.game.owner,channel.ownId)
        compare(card.game.id,replayId)
        verify(findChild(card,"gameJoin").visible && findChild(card,"gameJoin").enabled)
        if(imageDirectory.length) {
            wait(400)
            verify(waitForFrame(controllerView.contentItem))
            verify(fixtures.saveWindow(controllerView,imageDirectory+"/arcade-rematch.png"))
        }
        const history=findChild(panel,"chatHistory"), join=findChild(card,"gameJoin")
        verify(waitForPolish(controllerView))
        verify(waitForFrame(controllerView.contentItem))
        tryVerify(()=>join.mapToItem(history,0,0).y>=0 && join.mapToItem(history,0,join.height).y<=history.height,
                  1500,"Opening chat at the latest invitation must show the entire Join button")
        tryVerify(()=>visualChild(panel,"messageRow_"+records[messageIndex].sequence)?.inViewport,
                  1500,"The unread message before the invitation must remain visible")
        mouseClick(join)
        tryVerify(()=>host.players.length===2 && guest.game.id===host.game.id)
        tryVerify(()=>guest.game.phase==="waiting" && guest.players.length===2)
        if (rotateGuest) {
            controllerView.width=390
            controllerView.height=650
            verify(waitForPolish(controllerView))
            verify(waitForFrame(controllerView.contentItem))
        }
        mouseClick(findChild(view,"panelChat"))
        const hostPanel=findChild(view,"chatPanel")
        let hostCard
        tryVerify(()=>{hostCard=findChild(hostPanel,"gameCard_"+replayId);return hostCard && hostCard.visible})
        compare(hostPanel.records.filter(r=>r.game===replayId).length,1)
        verify(findChild(hostCard,"gameOpen").visible)
        verify(fixtures.pressAccessible(findChild(hostCard,"gameOpen")))
        tryCompare(host,"visible",true)
        mouseClick(chatTab)
        let fullCard
        tryVerify(()=>{fullCard=findChild(panel,"gameCard_"+replayId);return fullCard && fullCard.visible},
                  5000,"A full waiting lobby remains available to its participants")
        compare(panel.records.filter(r=>r.game===replayId).length,1)
        verify(findChild(fullCard,"gameOpen").visible)
        verify(!findChild(fullCard,"gameJoin").visible)
        verify(host.act("leave"))
        tryVerify(()=>guest.game.phase==="cancelled")
        if(chatTab.checked)mouseClick(chatTab)
        tryCompare(guest,"visible",true)
        verify(waitForFrame(controllerView.contentItem))
        verify(!visualChild(guest.contentItem,"board_word")?.visible,
               "Cancelling a waiting lobby must not flash a fresh game board")
        // The two clients receive the cancellation independently.
        for (const pane of [host,guest]) {
            tryVerify(()=>pane.game.phase==="cancelled")
            tryVerify(()=>visualChild(pane.contentItem,"arcadeRematch")?.visible)
            const again=visualChild(pane.contentItem,"arcadeRematch")
            const title=visualChild(pane.contentItem,"arcadeOutcome")
            tryVerify(()=>title.visible && !title.truncated && again.mapToItem(title,0,0).y<=title.height+44,
                      2000,"A cancelled lobby keeps its message and next action together")
        }
        tryCompare(visualChild(guest.contentItem,"arcadeResults").parent,"opacity",1)
        shot(controllerView,"cancelled")
        verify(fixtures.pressAccessible(hostControl("arcadeRematch")))
        tryVerify(()=>host.game.id!==replayId && host.game.phase==="waiting")
        verify(fixtures.pressAccessible(visualChild(guest.contentItem,"arcadeRematch")))
        tryVerify(()=>host.players.length===2 && guest.game.id===host.game.id)
        verify(host.act("leave"))
        tryVerify(()=>guest.game.phase==="cancelled")
        leaveGame()
    }
    function test_channelOwnerStopsOnlyPausedArcadeGame() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(remoteChannel.gameAction("start",{id:"",round:0,game:"draw",capacity:2,teams:2}))
        tryVerify(()=>remoteChannel.currentGame.phase==="waiting")
        const id=remoteChannel.gameId
        verify(remoteChannel.gameAction("launch",{id:id,round:remoteChannel.currentGame.round}))
        tryVerify(()=>remoteChannel.currentGame.phase==="playing")
        const info=openOwnChannelInfo()
        openRoomSection("roomPreferences")
        verify(!findChild(info,"stopPaused_"+id))
        verify(channel.kick(remoteChannel.ownId))
        let stop
        tryVerify(()=>{stop=findChild(info,"stopPaused_"+id);return stop && stop.visible})
        verify(fixtures.pressAccessible(stop))
        tryVerify(()=>channel.pausedGames.length===0)
        verify(channel.hosting)
        info.close()
    }

    function startSketchWithGuest(mode) {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"draw",capacity:2,teams:2}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(host.act("resize",{mode:mode}))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        const remotePanel=findChild(controllerView,"chatPanel")
        let card
        tryVerify(()=>{card=findChild(remotePanel,"gameCard_"+host.game.id);return card && card.visible})
        verify(fixtures.pressAccessible(findChild(card,"gameJoin")))
        tryVerify(()=>guest.visible && host.players.length===2 && host.game.mode===mode)
        verify(host.act("launch"))
        tryVerify(()=>guest.game.phase==="playing")
        return [host,guest]
    }

    function test_sketchWaitingShowsThePickerInsteadOfInactiveChoices() {
        const [host,guest]=startSketchWithGuest("relay")
        const picker=()=>visualChild(guest.contentItem,"partyPicker")
        tryVerify(()=>!!picker()?.visible,1200,"Show the player choosing the word")
        compare(picker().seat,guest.game.data.author)
        verify(!visualChild(guest.contentItem,"secret_0"))
        tryVerify(()=>!!visualChild(host.contentItem,"secret_0")?.visible)
        if(imageDirectory.length) {
            verify(waitForFrame(controllerView.contentItem))
            verify(fixtures.saveWindow(controllerView,imageDirectory+"/sketch-picker.png"))
        }
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"secret_0")))
        tryVerify(()=>guest.game.data.phase===1 && !picker()?.visible)
        verify(guest.act("leave"))
        verify(host.act("leave"))
    }

    function test_sketchRelayKeepsCaptionUntilInkIsVisible() {
        const [host,guest]=startSketchWithGuest("relay")
        const field=name=>visualChild(guest.contentItem,name)
        tryVerify(()=>!!visualChild(host.contentItem,"secret_0")?.visible)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"secret_0")))
        tryVerify(()=>guest.game.data.phase===1 && !!field("partyAnswer")?.visible)
        const answer=field("partyAnswer"), submit=field("partySubmit")
        answer.text="Blaue Eule"
        verify(!submit.enabled,"A relay needs ink before a caption can be sent")
        // Each client receives the round independently. Exercise the pen only
        // once the artist can touch it, even when the writer is a tick ahead.
        const paper=()=>visualChild(host.contentItem,"drawingPaper")
        tryVerify(()=>paper()?.visible && paper().width>80 && paper().height>70)
        mouseDrag(paper(),10,10,60,55,Qt.LeftButton)
        tryVerify(()=>host.game.data.strokes?.length>1,5000,"The artist receives the stroke acknowledgement")
        tryVerify(()=>guest.game.data.strokes?.length>1,5000,"The caption writer sees the drawn line")
        compare(answer.text,"Blaue Eule")
        verify(answer.acceptableInput,"A two-word caption is valid before submission")
        tryVerify(()=>submit.enabled,5000,"Ink unlocks submission without requiring another edit")
        verify(answer.height>=44 && submit.width>=44 && submit.height>=44)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"clearDrawing")))
        tryVerify(()=>!submit.enabled && !host.game.data.strokes.length)
        mouseDrag(paper(),12,12,56,52,Qt.LeftButton)
        tryVerify(()=>submit.enabled)
        verify(fixtures.pressAccessible(submit))
        tryVerify(()=>guest.game.data.phase===2 && !answer.text)
        compare(guest.game.data.caption,"BLAUE EULE")
        compare(guest.game.data.attempts[1],1)
        verify(guest.act("leave"))
        verify(host.act("leave"))
    }

    function test_arcadeFlipbookCanBeSteppedWithoutMotion() {
        const [host,guest]=startSketchWithGuest("flip")
        // The guest may receive the new round before the host has loaded its board.
        const choice=()=>visualChild(host.contentItem,"secret_0")
        tryVerify(()=>choice()?.visible && choice().enabled)
        verify(fixtures.pressAccessible(choice()))
        tryVerify(()=>guest.game.data.phase===1 && visualChild(guest.contentItem,"drawingPaper")?.visible)
        const paper=visualChild(guest.contentItem,"drawingPaper")
        const artist=()=>visualChild(host.contentItem,"drawingPaper")
        const flip=()=>visualChild(host.contentItem,"swapSketchFrame")
        // The guest can receive the choice before the artist. Draw on the real
        // surface and wait for every point to be acknowledged before switching.
        function line(y) {
            tryVerify(()=>artist()?.visible && artist().width>80 && artist().height>70 && flip()?.enabled)
            const surface=artist()
            mouseDrag(surface,15,y,50,12,Qt.LeftButton)
            tryVerify(()=>host.game.data.strokes.length>1 && flip().enabled,5000,"The artist sees the complete stroke")
            const points=host.game.data.strokes.slice()
            tryVerify(()=>guest.game.data.strokes.length===points.length,5000,"The guest sees every point")
            compare(guest.game.data.strokes,points)
            return points
        }
        const first=line(15)
        verify(fixtures.pressAccessible(flip()))
        tryVerify(()=>!host.game.data.strokes.length && !guest.game.data.strokes.length)
        compare(guest.game.data.other,first)
        const second=line(50)
        verify(first[0]!==second[0])
        systemAppearance.reducedMotion=true
        tryCompare(paper,"points",second)
        const step=visualChild(guest.contentItem,"previewSketchFrame")
        verify(step && step.visible,"Both flipbook frames must be available without animation")
        verify(fixtures.pressAccessible(step))
        tryCompare(paper,"points",first)
        compare(guest.game.data.strokes,second)
        verify(fixtures.pressAccessible(step))
        tryCompare(paper,"points",second)
        systemAppearance.reducedMotion=false
        verify(guest.act("leave"))
        tryVerify(()=>host.game.players[1].computer)
        verify(host.act("leave"))
    }
    function joinArcadeFromChat(options) {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",Object.assign({id:"",round:0},options)))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        const remotePanel=findChild(controllerView,"chatPanel")
        let card
        tryVerify(()=>{card=findChild(remotePanel,"gameCard_"+host.game.id);return card && card.visible})
        verify(fixtures.pressAccessible(findChild(card,"gameJoin")))
        tryVerify(()=>guest.visible && guest.players.length===2 && host.players.length===2)
        return {host,guest}
    }

    Component {
        id: matchSummary
        GamePane { anchors.fill:parent; network:channel; voice:session }
    }
    function test_switchingFromForestToFrontierOpensAtTheNewCastleWithoutResizing() {
        resizeGameWindow(390,760)
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        const pane=findChild(view,"gamePane")
        function launch(game) {
            verify(channel.gameAction("start",{id:"",round:0,game,capacity:12,teams:2}))
            tryVerify(()=>pane.visible && pane.game.phase==="waiting")
            verify(pane.act("launch"))
            tryVerify(()=>pane.game.phase==="playing")
            return pane.game
        }
        const forest=launch("forest")
        verify(pane.act("leave"))
        tryVerify(()=>!pane.playing)
        pane.finishClose()
        tryVerify(()=>!pane.visible)
        const frontier=launch("frontier")
        // Deliver both real playing snapshots to the same viewport, as when
        // switching between ongoing matches with no intervening lobby.
        const board=createTemporaryObject(matchSummary,view.contentItem,{game:forest,identity:forest.owner})
        const child=name=>visualChild(board.contentItem,name)
        tryVerify(()=>!!child("forestMap")?.visible)
        verify(waitForFrame(view.contentItem))
        failOnWarning(/FrontierBoard.qml.*Unable to assign/)
        board.game=frontier
        tryVerify(()=>!!child("frontierWorld")?.visible)
        verify(waitForFrame(view.contentItem))
        const camera=child("arcadeViewport_frontier")
        const castle=child("frontier_site_"+frontier.data.home)
        verify(castle && castle.visible)
        const p=castle.mapToItem(camera,castle.width/2,castle.height/2)
        verify(camera.contains(p),"The castle should be on screen on the first frame")
        verify(pane.game.data.sites.length>0)
    }
    function test_stormPersonalRankMatchesTheWinningTeamRows() {
        resizeGameWindow(568,320)
        const game=fixtures.stormResult()
        const pane=createTemporaryObject(matchSummary,view.contentItem,{game,identity:game.owner})
        const child=name=>visualChild(pane.contentItem,name)
        tryVerify(()=>!!child("arcadeResultsTable"))
        tryCompare(child("arcadeResults").parent,"opacity",1)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/storm-landscape.png"))
        const table=child("arcadeResultsTable"), jump=child("arcadePersonalRank")
        const player=game.players.findIndex(p=>p.id===game.owner)
        const name=child("arcadeName_"+player)
        verify(table.height>=2*name.height,"Compare two players at once ("+table.height+" of "+2*name.height+")")
        const expected=game.players.filter(p=>p.team===game.players[player].team && p.score>game.players[player].score).length+1
        if (table.contentHeight>table.height) {
            verify(jump.text.startsWith("#"+expected+" "))
            verify(fixtures.pressAccessible(jump))
        }
        tryVerify(()=>{ const y=name.mapToItem(table,0,0).y;return y>=-.5 && y+name.height<=table.height+.5 })
        compare(child("arcadeRank_"+player)?.text,String(expected),"Winning teammates keep their individual ranks")
        if(imageDirectory.length) {
            wait(280)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/storm-own-place.png"))
        }
    }

    function test_stormResultsShowTheSameTeamPointsAsTheLastTick() {
        verify(session.setLanguage("de"))
        resizeGameWindow(390,760)
        const game=fixtures.stormResult()
        compare(game.phase,"finished")
        const pane=createTemporaryObject(matchSummary,view.contentItem,{game,identity:game.owner})
        tryVerify(()=>!!visualChild(pane.contentItem,"arcadeResultsTable"))
        let rounded=false
        for(const [team,score] of game.data.points.entries()) {
            const members=game.players.filter(p=>p.team===team)
            if (members.reduce((sum,p)=>sum+p.score,0)!==score) rounded=true
            const label=visualChild(pane.contentItem,"arcadeStanding_"+team)
            verify(label.visible && label.label.endsWith("  "+score+" ★"),label.label+" expected "+score)
        }
        verify(rounded,"Exercise a team whose individual scores lose fractions when rounded")
        for (const [i,player] of game.players.entries()) {
            const team=visualChild(pane.contentItem,"arcadeRankTeam_"+i)
            verify(team?.visible && !team.truncated,"Players need a readable team name without relying on colour")
            compare(team.text,Info.teamName(game.id,player.team))
            const name=visualChild(pane.contentItem,"arcadeName_"+i)
            verify(name.mapToItem(team,0,name.height).y<=.5,"Team and name do not overlap")
            compare(name.Accessible.name,player.name)
        }
        if(imageDirectory.length) {
            tryCompare(visualChild(pane.contentItem,"arcadeResults").parent,"opacity",1)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/storm-totals.png"))
        }
        for(const [w,h] of [[320,568],[1120,760]]) {
            resizeGameWindow(w,h)
            verify(waitForFrame(view.contentItem))
            for(const [i,player] of game.players.entries()) {
                const team=visualChild(pane.contentItem,"arcadeRankTeam_"+i)
                verify(!team.truncated && team.paintedWidth<=team.width+1,player.name+" at "+w)
                if(w>=1000) verify(team.font.pixelSize>=16 && team.height>=18,"Team names should scale with the table")
            }
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/storm-totals-"+w+".png"))
        }
    }

    function launchStorm() {
        const {host,guest}=joinArcadeFromChat({game:"storm",capacity:2,teams:2})
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing" && guest.game.phase==="playing")
        for(const pane of [host,guest])
            tryVerify(()=>!!visualChild(pane.contentItem,"stormCard_2")?.visible)
        return {host,guest}
    }

    function test_stormTheFighterHoldingTheIslandStandsOutFromReserves() {
        const {host}=launchStorm()
        const field=visualChild(host.contentItem,"stormField")
        // The uncrossed lane is the most crowded along the vertical axis.
        const lane=host.game.data.crossing ? 0 : 2
        mouseClick(visualChild(host.contentItem,"stormCard_0"))
        for(let i=0;i<3;i++) {
            mouseClick(visualChild(field,"stormLane_"+lane))
            tryVerify(()=>host.game.data.units.length===i+1)
        }
        tryVerify(()=>host.game.data.control[lane]===0,6000)
        const units=field.children.map(item=>item.children?.find(c=>c.objectName==="strategyUnit_0")).filter(Boolean)
        compare(units.length,3)
        const size=unit=>unit.mapToItem(field,Qt.rect(0,0,unit.width,unit.height)).width
        // At the home end of the ramp perspective alone makes the reserves
        // larger than the fighter who is actually contesting the island.
        tryVerify(()=>size(units[0])>Math.max(size(units[1]),size(units[2])),1000)
    }

    function test_stormBothFrontFightersStrikeBeforeRecoiling() {
        const {host,guest}=launchStorm()
        const lane=host.game.data.terrain.indexOf(0)
        for(const pane of [host,guest]) {
            mouseClick(visualChild(pane.contentItem,"stormCard_2"))
            mouseClick(visualChild(pane.contentItem,"stormLane_"+lane))
        }
        tryVerify(()=>host.game.data.units.length===2)
        const field=visualChild(host.contentItem,"stormField")
        const fighters=[0,1].map(side=>visualChild(field,"strategyUnit_"+side))
        verify(fighters.every(item=>item && item.visible))
        const figures=fighters.map(unit=>unit.children.find(item=>item instanceof ArcadeFigure))
        verify(figures.every(item=>!!item))
        // Same host tick. Both figures must reach the contact drawing at once.
        tryVerify(()=>figures.every(actor=>actor.frame===11),6500)
        tryVerify(()=>figures.every(actor=>actor.frame===9),550)
        verify(host.game.data.units.every(row=>row[5]<25))
    }

    function test_stormFlankedIslandsExplainTheirActualScoringRate() {
        const {host,guest}=launchStorm()
        const left=host.game.data.links & 1 ? 0 : 1
        for(const [side,pane] of [host,guest].entries()) {
            mouseClick(visualChild(pane.contentItem,"stormCard_1"))
            mouseClick(visualChild(pane.contentItem,"stormLane_"+(left+side)))
        }
        tryVerify(()=>host.game.data.control[left]===0 && host.game.data.control[left+1]===1,5000)
        for(const pane of [host,guest]) {
            const armour=visualChild(pane.contentItem,"stormSupply_1")
            verify(armour.visible && armour.enabled && armour.width>=44 && armour.height>=44,
                   "Supply actions must be reachable on touch screens")
            mouseClick(armour)
            tryVerify(()=>pane.game.data.supply===2)
        }
        for(const lane of [left,left+1]) {
            const gold=host.game.data.wind===lane
            const island=visualChild(host.contentItem,"stormLane_"+lane)
            verify(island.Accessible.name.includes(gold ? "×2" : "×½"))
            compare(visualChild(host.contentItem,"stormFlank_"+lane).visible,!gold)
        }
    }

    function test_stormOpenSkyCancelsDeploymentWithoutSpendingEnergy() {
        const {host,guest}=launchStorm()
        const field=visualChild(host.contentItem,"stormField")
        const card=visualChild(host.contentItem,"stormCard_1")
        verify(waitForFrame(field))
        const x=field.width*.95, y=field.height*.92
        const sky=field.mapToItem(card,x,y)
        mouseDrag(card,card.width/2,card.height/2,sky.x-card.width/2,sky.y-card.height/2,Qt.LeftButton)
        mouseClick(field,x,y)
        // The first real deployment starts the host clock. A cancelled drag must not.
        const lane=host.game.data.terrain.indexOf(1)
        mouseClick(visualChild(field,"stormLane_"+lane))
        tryVerify(()=>guest.game.data.units.length>0)
        compare(guest.game.data.units.length,1)
        compare(guest.game.data.units[0].slice(1,4).join(","),"0,"+lane+",1")
        tryVerify(()=>host.game.data.power>=300 && host.game.data.power<400)
    }

    function test_stormSelectedUnitShowsItsTerrainAdvantageBeforeCommitting() {
        const {host,guest}=launchStorm()
        for (const pane of [host,guest]) {
            const field=visualChild(pane.contentItem,"stormField")
            for(const kind of [2,0,1]) {
                mouseClick(visualChild(pane.contentItem,"stormCard_"+kind))
                for(let lane=0;lane<3;++lane) {
                    const bonus=visualChild(field,"stormBonus_"+lane)
                    verify(!!bonus,"The matching island shows the unit's speed and attack bonus")
                    compare(bonus.visible,pane.game.data.terrain[lane]===kind)
                }
            }
            compare(pane.game.data.units.length,0)
        }
    }

    function test_cloudEditOneSlotWithoutChangingItsNeighbours_data() {
        return [{tag:"phone",w:320,h:480},{tag:"landscape",w:844,h:390},{tag:"desktop",w:1180,h:740}]
    }

    function test_cloudEditOneSlotWithoutChangingItsNeighbours(row) {
        resizeGameWindow(row.w,row.h)
        const {host}=joinArcadeFromChat({game:"cloud",capacity:2,teams:2})
        verify(host.act("launch"))
        const find=name=>visualChild(host.contentItem,name)
        const option=i=>find("cloudKind_"+i)
        const bounds=item=>item.mapToItem(view.contentItem,Qt.rect(0,0,item.width,item.height))
        tryVerify(()=>!!find("cloudSlot_0")?.visible)
        for(const [step,kind] of [1,2,-1].entries()) {
            const slot=find("cloudSlot_0")
            mouseClick(slot)
            tryVerify(()=>!!option(0)?.visible)
            verify(waitForPolish(view))
            if(imageDirectory && step<2) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/cloud-"+row.tag+"-"+step+".png"))
            }
            const list=[0,1,2,3].map(option).filter(b=>b?.visible)
            compare(list.length,step===0?3:4,"Only occupied slots offer removal")
            for(const b of list) {
                const r=bounds(b)
                verify(r.width>=44 && r.height>=44,"The unit picker needs finger-sized targets")
                verify(r.left>=0 && r.right<=view.width && r.top>=0 && r.bottom<=view.height)
                verify(separateTargets(r,bounds(slot)),"Keep the selected slot visible")
                verify(list.every(other=>other===b || separateTargets(r,bounds(other))))
            }
            if(step>0) verify(!option(step).enabled && option(step).Accessible.checked)
            mouseClick(option(kind<0?3:kind))
            tryVerify(()=>host.game.data.line[0]===kind && !option(0)?.visible)
            verify(host.game.data.line.slice(1).every(k=>k===-1))
        }
    }

    function deployCloudFoxes(separateLanes) {
        const {host,guest}=joinArcadeFromChat({game:"cloud",capacity:2,teams:2})
        verify(host.act("launch"))
        tryVerify(()=>host.game.phase==="playing" && guest.game.phase==="playing")
        for (const [side,pane] of [host,guest].entries()) {
            const lane=separateLanes ? side : 0
            for(let slot=0;slot<4;++slot) {
                verify(pane.act("play",{input:{op:"place",lane,slot,kind:1}}))
                tryVerify(()=>pane.game.data.line[lane*4+slot]===1)
            }
        }
        tryVerify(()=>host.game.data.fighting && guest.game.data.fighting)
        return {host,guest}
    }

    function test_cloudDefeatedFightersDoNotScoreCastleDamage() {
        const {host,guest}=deployCloudFoxes(false)
        tryVerify(()=>host.game.data.kills.some(n=>n>0) && guest.game.data.kills.some(n=>n>0),15000)
        for(const [side,pane] of [host,guest].entries()) {
            const kills=pane.game.data.kills[side]
            compare(pane.me.score,0)
            const progress=visualChild(pane.contentItem,"arcadeProgress")
            compare(progress.text.trim().split(/\s+/).slice(-1)[0],String(kills))
            verify(visualChild(pane.contentItem,"cloudDeparture")?.visible)
            verify(!visualChild(pane.contentItem,"cloudBreakthrough"))
        }
    }

    function test_cloudBreakthroughReachesBothKeepsWithoutDefeat() {
        const {host,guest}=deployCloudFoxes(true)
        const loss=side=>visualChild(host.contentItem,"cloudLoss_"+side)
        tryVerify(()=>loss(0)?.active || loss(1)?.active,14000)
        verify(!visualChild(host.contentItem,"cloudDeparture")?.visible,
               "Scoring a hit on a keep must never play the collapse of a defeated fighter")
        tryVerify(()=>host.game.data.wave===2 && guest.game.data.wave===2,5000)
        for(const [side,pane] of [host,guest].entries()) {
            compare(pane.me.score,4)
            compare(pane.game.data.kills[side],0)
            compare(pane.game.data.lives[1-side],28)
            const damage=visualChild(pane.contentItem,"cloudLoss_"+(1-side))
            verify(damage.visible && damage.amount===-4)
            const progress=visualChild(pane.contentItem,"arcadeProgress")
            verify(progress.text.includes("4") && progress.text.includes("0"))
        }
        tryVerify(()=>visualChild(host.contentItem,"cloudSlot_0").enabled)
        const arrival=visualChild(host.contentItem,"cloudBreakthrough")
        verify(arrival?.visible,"The last fighter completes its approach after the planning controls return")
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/cloud-breach.png"))
        tryVerify(()=>!visualChild(host.contentItem,"cloudBreakthrough"))
    }

    function test_arcadeGuestJoinsFromChatUntilHostLaunches() {
        const {host,guest}=joinArcadeFromChat({game:"trail",capacity:6,teams:6,duration:90})
        verify(!visualChild(guest.contentItem,"gameRadio").visible)
        verify(visualChild(host.contentItem,"gameRadio").visible)
        compare(guest.players[1].id,remoteChannel.ownId)
        compare(guest.game.phase,"waiting")
        verify(!visualChild(guest.contentItem,"arcadeLaunch").visible)
        const info=visualChild(guest.contentItem,"gameInfo")
        const guide=findChild(guest,"gameInformation")
        verify(fixtures.pressAccessible(info))
        tryCompare(guide,"opened",true)
        verify(host.act("launch"))
        tryVerify(()=>guest.game.phase==="playing" && guest.players.length===6)
        verify(guide.opened)
        verify(fixtures.pressAccessible(findChild(guide,"gameHelpClose")))
        tryCompare(guide,"opened",false)
        const seconds=guest.game.data.seconds
        verify(guest.act("play",{input:{op:"steer",angle:1.2}}))
        // The two boards load independently. A guest avatar alone says nothing about the host board.
        tryVerify(()=>visualChild(host.contentItem,"playerRing_5")?.visible &&
                      visualChild(guest.contentItem,"playerRing_5")?.visible)
        const colors=new Set()
        for(let i=0;i<6;++i) {
            const local=visualChild(host.contentItem,"playerRing_"+i)
            const remote=visualChild(guest.contentItem,"playerRing_"+i)
            verify(local && remote && local.visible && remote.visible)
            compare(local.border.color,remote.border.color)
            compare(visualChild(guest.contentItem,"snakeName_"+i).color,remote.border.color)
            colors.add(String(remote.border.color))
        }
        compare(colors.size,6)
        tryVerify(()=>guest.game.data.seconds<seconds)
        verify(fixtures.pressAccessible(info))
        tryCompare(guide,"opened",true)
        verify(host.act("leave"))
        tryVerify(()=>guest.game.players[0].computer && guest.game.phase==="playing")
        compare(guest.game.owner,remoteChannel.ownId)
        verify(guide.visible)
        guide.close()
        verify(guest.act("leave"))
        tryVerify(()=>!guest.playing)
        guest.finishClose()
    }
    Timer {
        id: arcadeSpeech
        interval: 20; repeat: true
        onTriggered: fixtures.sendShowcaseSpeechFrame()
    }
    function test_arcadeAvatarFollowsDecodedSpeechAndSilence_data() {
        return [{tag:"animated",setting:"on"}, {tag:"still",setting:"off"}, {tag:"team",setting:"on",team:true},
                {tag:"forest",setting:"on",game:"forest"}]
    }
    function test_arcadeAvatarFollowsDecodedSpeechAndSilence(data) {
        if (!deviceAudioTests) skip("Requires device audio")
        const previousVolume=audio.outputVolume, previousMuted=remoteSession.muted
        try {
            if(audio.outputAvailable) verify(audio.setOutputVolume(0))
            verify(session.setAvatarAnimation(data.setting))
            verify(fixtures.startHost())
            verify(channel.decide(remoteChannel.ownId,true))
            verify(remoteSession.setMuted(false))
            verify(channel.joinSaved(channel.ownId))
            verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
            tryVerify(()=>channel.chatReady && remoteChannel.chatReady && channel.joined && remoteChannel.joined)
            verify(fixtures.bindAudioToChannel())
            verify(fixtures.bindShowcaseAudioToChannel())
            view.chatExpanded=true
            if (data.team || data.game==="forest") { view.width=390; view.height=760; verify(session.setLanguage("de")) }
            verify(channel.gameAction("start",{id:"",round:0,game:data.team?"echo":data.game||"cloud",capacity:4,teams:data.team?1:2}))
            const pane=findChild(view,"gamePane")
            tryVerify(()=>pane.visible && pane.game.phase==="waiting" && remoteChannel.games.length>0)
            verify(remoteChannel.gameAction("join",{id:pane.game.id,round:pane.game.round}))
            tryVerify(()=>pane.players.length===2)
            verify(!view.inGameVoice && !view.teamVoice)
            verify(pane.act("launch"))
            tryVerify(()=>pane.game.phase==="playing" && !!visualChild(pane.contentItem,"arcadeAvatar_1"))
            const avatar=visualChild(pane.contentItem,"arcadeAvatar_1")
            const bot=visualChild(pane.contentItem,"arcadeAvatar_2")
            compare(avatar.identity,remoteChannel.ownId)
            verify(avatar.visible && !avatar.speaking)
            arcadeSpeech.start()
            tryVerify(()=>avatar.speaking && avatar.level>.001,5000,"Channel audio reaches the in-game speaker")
            compare(avatar.animated,data.setting==="on")
            const speakerId="speaker_"+remoteChannel.ownId
            tryVerify(()=>!!visualChild(pane.contentItem,speakerId)?.visible,2000,"The active speaker appears on the playing surface")
            const speaker=visualChild(pane.contentItem,speakerId)
            const header=visualChild(pane.contentItem,"gameInfo")
            const pos=speaker.mapToItem(pane.contentItem,0,0)
            verify(pos.y>=header.mapToItem(pane.contentItem,0,header.height).y,"Speaking must not replace the game title")
            verify(pos.x>=0 && pos.x+speaker.width<=pane.contentItem.width+1)
            if(data.game==="forest") {
                const team=visualChild(pane.contentItem,"forestTeam_0")
                verify(pos.y>=team.mapToItem(pane.contentItem,0,team.height).y,"Team health must remain visible during speech")
            }
            verify(!speaker.enabled,"The speaker must not intercept taps intended for the board")
            const badge=findChild(speaker,"participantAvatar")
            compare(badge.animated,data.setting==="on")
            verify(badge.speaking)
            verify(!findChild(badge,"microphoneBadge").visible && !findChild(badge,"speakingBadge")?.visible)
            compare(findChild(speaker,"memberName").text,avatar.name)
            compare(view.teamVoice,!!data.team)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/game-speaking-"+data.tag+".png"))
            }
            if (avatar.animated) {
                const frame=avatar.column
                tryVerify(()=>avatar.speaking && avatar.column!==frame,2000,"The speaker portrait animates")
            } else compare(avatar.column,0)
            verify(!bot.speaking)
            arcadeSpeech.stop()
            tryCompare(avatar,"speaking",false,5000)
            tryVerify(()=>!visualChild(pane.contentItem,speakerId)?.visible,5000)
            if (data.team) {
                verify(fixtures.startRemoteHost())
                verify(remoteChannel.decide(channel.ownId,true))
                verify(channel.openChat(remoteChannel.ownId,"127.0.0.1",remoteChannel.servicePort))
                tryVerify(()=>channel.chatReady && channel.chatHostId===remoteChannel.ownId)
                view.gameSelected=false
                tryVerify(()=>!pane.visible)
                verify(view.teamVoice)
                verify(view.joinHost(remoteChannel.ownId))
                const confirm=findChild(pane,"gameDepartureConfirmation")
                tryCompare(confirm,"opened",true)
                compare(channel.joinedHostId,channel.ownId)
                confirm.reject()
                tryCompare(confirm,"opened",false)
                verify(view.teamVoice && pane.playing && channel.joinedHostId===channel.ownId)
                verify(view.joinHost(remoteChannel.ownId))
                tryCompare(confirm,"opened",true)
                confirm.accept()
                tryVerify(()=>channel.joinedHostId===remoteChannel.ownId && !view.inGameVoice && !pane.playing)
                return
            }
            verify(pane.act("leave"))
            tryVerify(()=>!pane.playing)
            pane.finishClose()
        } finally {
            arcadeSpeech.stop()
            fixtures.unbindShowcaseAudioFromChannel()
            fixtures.unbindAudioFromChannel()
            remoteSession.setMuted(previousMuted)
            if(audio.outputAvailable) audio.setOutputVolume(previousVolume)
        }
    }

    Component {
        id: movingFigure
        Rectangle {
            id: background
            width: 104; height: width; color: "#152239"; z: 10000
            property alias actor: figure
            property alias elapsed: scene.ambientTime
            SceneMotion { id: scene }
            ArcadeFigure {
                id: figure
                anchors.centerIn: parent
                width: 96; height: width
                kind: 0; styleName: "storm"; moving: true; clock: scene
            }
        }
    }
    Component {
        id:contactEffect
        ArcadeBurst { width:92;height:92;z:10000 }
    }
    function test_sceneImpactShowsAStillMarkerWhenMotionIsReduced() {
        systemAppearance.reducedMotion=true
        try {
            const effect=createTemporaryObject(contactEffect,view.contentItem)
            verify(waitForFrame(effect))
            const empty=grabImage(effect)
            effect.restart()
            verify(waitForFrame(effect))
            const contact=grabImage(effect)
            verify(!empty.equals(contact),"Contacts stay legible with decorative motion disabled")
            wait(110)
            verify(contact.equals(grabImage(effect)),"No moving rays or expanding ring")
            tryCompare(effect,"running",false,1000)
            verify(waitForFrame(effect))
            verify(empty.equals(grabImage(effect)))
        } finally {systemAppearance.reducedMotion=false}
    }
    function test_sceneFiguresShowTheirDirectionAtRest_data() {
        const rows=[]
        for(const [style,count] of [["forest",5],["cloud",3],["storm",3],["frontier",7]])
            for(let kind=0;kind<count;kind++)rows.push({tag:style+kind,style,kind})
        return rows
    }

    function test_sceneFiguresShowTheirDirectionAtRest(data) {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName=data.style;actor.kind=data.kind;actor.moving=false
        const seen=[]
        for(const [x,y] of [[1,0],[1,1],[0,1],[-1,1],[-1,0],[-1,-1],[0,-1],[1,-1]]) {
            actor.course=Qt.point(x,y)
            verify(waitForFrame(surface))
            const img=grabImage(surface)
            verify(!seen.some(old=>old.equals(img)),data.tag+" repeats an earlier pose facing "+x+","+y)
            seen.push(img)
        }
        actor.course=Qt.point(1,0)
        verify(waitForFrame(surface))
        verify(seen[0].equals(grabImage(surface)),"Turning full circle must recover the same artwork")
    }

    function test_sceneStationaryFighterTurnsToStrikeAndReturnsToCourse() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName="frontier";actor.kind=3;actor.moving=false
        actor.course=Qt.point(0,-1)
        verify(waitForFrame(surface))
        const before=grabImage(surface)
        actor.strike(false,Qt.point(-1,0))
        verify(actor.mirrored)
        verify(waitForFrame(surface))
        verify(!before.equals(grabImage(surface)))
        tryCompare(actor,"mirrored",false,1500)
        verify(waitForFrame(surface))
        verify(before.equals(grabImage(surface)))
    }

    function test_sceneContactHasItsOwnSilhouette_data() {
        const rows=[]
        for (const style of ["cloud","storm","frontier"])
            for(let kind=0;kind<(style==="frontier"?7:3);++kind) rows.push({tag:style+kind,style,kind})
        return rows
    }
    function test_sceneContactHasItsOwnSilhouette(data) {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName=data.style
        actor.kind=data.kind
        // Compare the body itself without a scene translation or tilt.
        systemAppearance.reducedMotion=true
        try {
            const walk=[]
            for (let frame=0;frame<8;++frame) {
                actor.strideFrame=frame
                verify(waitForFrame(surface))
                walk.push(grabImage(surface))
            }
            actor.moving=false
            actor.strike(true)
            verify(waitForFrame(surface))
            const contact=grabImage(surface)
            verify(!walk.some(image=>image.equals(contact)),"Contact must not reuse a walking pose")
            actor.hit()
            verify(waitForFrame(surface))
            const recoil=grabImage(surface)
            verify(!contact.equals(recoil) && !walk.some(image=>image.equals(recoil)),"Hit reaction must have its own silhouette")
        } finally {systemAppearance.reducedMotion=false}
    }
    function test_sceneLeaningKeepsTheGroundContactUnderTheFeet() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        surface.color="#ffffff"
        actor.kind=2
        actor.moving=false
        function footprint() {
            verify(waitForFrame(surface))
            const img=grabImage(surface)
            const dpr=img.width/surface.width
            let mass=0,moment=0
            for(let y=Math.round(87*dpr);y<Math.round(94*dpr);y++)
                for(let x=0;x<img.width;x++) {
                    const shade=255-img.red(x,y)
                    mass+=shade
                    moment+=shade*x
                }
            verify(mass>0)
            return moment/mass/dpr
        }
        const planted=footprint()
        actor.preparation=.7
        const leaning=footprint()
        verify(Math.abs(planted-leaning)<1.5,"A wind-up dragged the footprint from "+planted+" to "+leaning)
    }

    function test_forestWingTipsStayInsideEveryFlightFrame() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        surface.color="white"
        actor.styleName="forest"
        actor.kind=3
        actor.zoom=2
        for(let i=0;i<8;i++) {
            actor.strideFrame=i
            verify(waitForFrame(surface))
            const img=grabImage(surface)
            const dpr=img.width/surface.width
            let tips=0
            for(let x=Math.floor(5*dpr);x<Math.floor(99*dpr);x++)
                if(img.green(x,Math.round(6*dpr))<213)tips++
            verify(tips===0,"The wings hit the top edge of flight frame "+i)
        }
    }

    function test_forestChargingEnemyBracesBeforeReleasingItsPulse_data() {
        return [{tag:"support",kind:2},{tag:"boss",kind:4}]
    }
    function test_forestChargingEnemyBracesBeforeReleasingItsPulse(data) {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName="forest"
        actor.kind=data.kind
        actor.moving=false
        systemAppearance.reducedMotion=true
        try {
            verify(waitForFrame(surface))
            const idle=grabImage(surface)
            actor.preparation=1
            verify(waitForFrame(surface))
            const charge=grabImage(surface)
            actor.strike(true)
            verify(waitForFrame(surface))
            const release=grabImage(surface)
            verify(!idle.equals(charge) && !charge.equals(release),"Charge and release need different poses even without tilt")
        } finally {systemAppearance.reducedMotion=false}
    }
    function test_sceneHoldsTheDrawUntilProjectileRelease() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName="frontier"
        actor.kind=3
        actor.moving=false
        verify(waitForFrame(surface))
        actor.strike()
        compare(actor.frame,10)
        actor.clock.frameTime=actor.swingAt+actor.clock.releaseTime-1
        compare(actor.frame,10,"The archer must hold the string until the projectile leaves")
        actor.clock.frameTime++
        compare(actor.frame,11,"The bow releases together with the projectile")
        actor.clock.frameTime=Date.now()
        actor.strike(true)
        compare(actor.frame,11,"Prepared melee attacks start at contact")
        tryCompare(actor,"effectRunning",false)
        compare(actor.frame,0)
    }
    function test_sceneImpactSettlesEvenWithReducedMotion() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.moving=false
        verify(waitForPolish(view))
        verify(waitForFrame(surface))
        const original=grabImage(surface)
        tryVerify(()=>original.equals(grabImage(surface)),1000,"The idle pose must be stable before the swing")
        actor.strike()
        verify(actor.frame!==0,"A planted fighter changes pose to strike")
        tryVerify(()=>!original.equals(grabImage(surface)),1000)
        tryVerify(()=>actor.impulse>0,1000,"The strike extends past the planted stance")
        actor.hit()
        verify(actor.impulse<0 && actor.frame!==0,"Recoil is visible even during the unit's own strike")
        tryCompare(actor,"effectRunning",false)
        verify(waitForFrame(surface))
        tryVerify(()=>original.equals(grabImage(surface)),1000,"A hit must return to the exact idle pose")
        try {
            systemAppearance.reducedMotion=true
            actor.strike()
            actor.hit()
            verify(actor.effectRunning && actor.frame!==0)
            tryCompare(actor,"effectRunning",false)
            verify(waitForFrame(surface))
            tryVerify(()=>original.equals(grabImage(surface)),1000,"The idle pose survives reduced motion")
        } finally { systemAppearance.reducedMotion=false }
    }
    function test_sceneReusesTheSamePosesAfterSwitchingBoards() {
        function show() {
            const surface=createTemporaryObject(movingFigure,view.contentItem)
            surface.actor.moving=false
            surface.actor.ink="#70ba96"
            return surface
        }
        let draws=0
        const first=show()
        first.actor.paintPose.connect(()=>++draws)
        verify(waitForFrame(first))
        const original=grabImage(first)
        verify(draws>0)
        first.destroy()
        verify(waitForFrame(view.contentItem))
        const second=show()
        draws=0
        second.actor.paintPose.connect(()=>++draws)
        verify(waitForFrame(second))
        verify(original.equals(grabImage(second)))
        compare(draws,0,"Identical figures should reuse the generated strip in the same window")
        const clock=second.actor.clock
        second.actor.clock=null
        verify(waitForFrame(second))
        verify(original.equals(grabImage(second)))
        compare(draws,0,"The standing icon can use the first pose")
        second.actor.kind=1
        verify(waitForFrame(second))
        compare(draws,1)
        verify(!original.equals(grabImage(second)))
        second.actor.clock=clock
        second.actor.moving=true
        verify(waitForFrame(second))
        verify(draws>1,"A static icon cannot supply the running poses")
    }
    function test_sceneShadowStaysOppositeTheSunWhenTurning() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.moving=false
        actor.styleName="cloud"
        actor.kind=2
        surface.color="#b6ce91"
        function shadow(light,mirrored) {
            actor.clock.figureLight=light
            actor.mirrored=mirrored
            verify(waitForFrame(surface))
            const img=grabImage(surface)
            const scale=img.width/surface.width
            let left=0,right=0
            // Compare the two side strips outside the feet, on the same ground.
            for(let x=10;x<23;x++)for(let y=75;y<90;y++) {
                left+=img.blue(Math.round(x*scale),Math.round(y*scale))
                right+=img.blue(Math.round((104-x)*scale),Math.round(y*scale))
            }
            return left-right
        }
        for(const mirrored of [false,true]) {
            verify(shadow(-2,mirrored)>0,"Morning light casts to the right")
            verify(shadow(2,mirrored)<0,"Evening light casts to the left")
        }
    }

    function test_sceneMirroringAndZoomKeepTheUnitCentred() {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.moving=false
        actor.kind=1
        actor.ink="#32b5e3"
        verify(waitForFrame(surface))
        const initial=grabImage(surface)
        actor.mirrored=true
        verify(waitForFrame(surface))
        verify(!initial.equals(grabImage(surface)))
        actor.mirrored=false
        actor.zoom=3
        actor.ink="#fb6767"
        verify(waitForFrame(surface))
        verify(!initial.equals(grabImage(surface)))
        actor.zoom=1
        actor.ink="#32b5e3"
        verify(waitForFrame(surface))
        verify(initial.equals(grabImage(surface)))
    }
    function test_sceneFiguresChangePoseBetweenEqualTilts_data() {
        return [{tag:"sprout",style:"storm",kind:0},{tag:"fox",style:"storm",kind:1},
                {tag:"giant",style:"storm",kind:2},{tag:"bat",style:"forest",kind:3},
                {tag:"runner",style:"forest",kind:1},{tag:"rider",style:"frontier",kind:2},
                {tag:"worker",style:"frontier",kind:0},{tag:"leaf",style:"cloud",kind:0}]
    }
    function test_sceneFiguresChangePoseBetweenEqualTilts(data) {
        const surface=createTemporaryObject(movingFigure,view.contentItem)
        const actor=surface.actor
        actor.styleName=data.style
        actor.kind=data.kind
        function sample(ms) {
            surface.elapsed=ms
            verify(waitForFrame(surface))
            return grabImage(surface)
        }
        const first=sample(115)
        verify(!first.equals(sample(345)),"Arms, legs or wings must change even at the same body angle")
        verify(first.equals(sample(1035)),"A complete cycle returns to the same pose")
        actor.moving=false
        verify(sample(115).equals(sample(345)),"Standing figures do not walk")
        actor.moving=true
        try {
            systemAppearance.reducedMotion=true
            verify(!sample(115).equals(sample(345)),"Reduced motion must preserve a moving unit’s gait")
        } finally { systemAppearance.reducedMotion=false }
        actor.visible=false
        const empty=sample(115)
        actor.visible=true
        verify(!empty.equals(sample(115)),"The figure returns when it becomes visible")
    }

    Component {
        id: trailSurface
        Rectangle {
            width: 260; height: 110; color: "black"; z: 10000
            property alias layerItem: strips
            SceneTrails { id: strips; anchors.fill: parent }
        }
    }
    function test_trailScalesJoinAroundCornersWithoutBridgingTheArenaSeam() {
        const surface=createTemporaryObject(trailSurface,view.contentItem)
        const paths=surface.layerItem
        // At the normal 14-unit pitch the flank stays continuous. A wrapped
        // link has a 14-unit step too, but cannot paint across the whole board.
        const cell=(x,y)=>x+260*y
        const rows=[[[cell(108,40),cell(94,40),cell(80,40),cell(66,40),
                      cell(66,54),cell(66,68),cell(66,82)]],
                    [[cell(18,18),cell(4,18),cell(250,18),cell(236,18)]]]
        paths.snapshot(rows,rows,["#fd8844","#20bfe8"],-1,-1)
        paths.time=1
        verify(waitForFrame(surface))
        const sample=(x,y)=>fixtures.renderedColor(surface,x,y)
        verify(sample(73,46).r>.35 && sample(72,61).r>.35,
               "The flanks of horizontal and vertical scales meet")
        verify(sample(140,18).b<.05,"A wrap cannot create a hazard in the middle")
    }

    function test_sceneTrailCrownStaysWithTheHeadDuringATurn() {
        const surface=createTemporaryObject(trailSurface,view.contentItem)
        const paths=surface.layerItem
        // At halfway the head has travelled from x=60 to 100. Its gold
        // rim must not jump to the final position at x=140.
        paths.snapshot([[[7940]]],[[[7860]]],["#0000ff"],0,0)
        paths.time=.5
        verify(waitForFrame(surface))
        verify(fixtures.renderedColor(surface,82,30).r>.7,"The crown follows the head")
        verify(fixtures.renderedColor(surface,158,30).r<.1,"No detached marker ahead")
    }

    function test_sceneTrailsInterpolateWrapAndReleaseRemovedSegments_data() {
        return [{tag:"landscape",rotation:0,scale:1},{tag:"portrait",rotation:90,scale:.7}]
    }
    function test_sceneTrailsInterpolateWrapAndReleaseRemovedSegments(row) {
        const surface=createTemporaryObject(trailSurface,view.contentItem,
            {x:38,y:116,rotation:row.rotation,scale:row.scale,clip:true})
        const paths=surface.layerItem
        const colorAt=(x,y)=>fixtures.renderedColor(surface,x,y)
        const rows=[[[7870,7840]],[[20820]]], colors=["#ff0000","#00ff00"]
        paths.snapshot(rows,[[[7910,7880]],[[21040]]],colors,0,-1)
        paths.time=.5
        verify(waitForFrame(surface))
        verify(colorAt(90,30).r>.9 && colorAt(60,30).r>.9)
        verify(colorAt(20,80).g>.9,"A wrap cannot animate across the playfield")
        verify(colorAt(130,80).g<.1)
        paths.snapshot([[[7940]]],rows,["#0000ff"],0,-1)
        paths.time=1
        verify(waitForFrame(surface))
        verify(colorAt(140,30).b>.9)
        verify(colorAt(60,30).r<.1 && colorAt(20,80).g<.1)
        paths.snapshot([],[],[],-1,-1)
        verify(waitForFrame(surface))
        verify(colorAt(140,30).b<.1)
    }

    Component {
        id: fleetSurface
        Rectangle {
            x: 65; y: 80; clip: true
            width: 260; height: 110; color: "black"; z: 10000
            property alias ships: fleet
            SceneFleet { id: fleet; anchors.fill: parent }
        }
    }
    function test_sceneFleetFollowsRouteAndRemovesArrivals() {
        const surface=createTemporaryObject(fleetSurface,view.contentItem)
        const ships=surface.ships, colors=["#ff0000","#00ff00"]
        const ports=[Qt.point(30,40),Qt.point(230,40)]
        // Counterflow must remain visible in two distinct lanes, including
        // when the boats pass the same point at exactly the same instant.
        const sail=(x,dir=1)=>fixtures.renderedColor(surface,x+dir,40+dir*(8-3))
        verify(waitForFrame(surface))
        ships.snapshot([[0,1,0,50,50],[1,0,1,50,50]],ports,colors)
        verify(waitForFrame(surface))
        verify(sail(130).r>.8 && sail(130,-1).g>.8,"Both sails must remain visible at the crossing")
        ships.snapshot([[0,1,0,10,10]],ports,colors)
        verify(waitForFrame(surface))
        ships.snapshot([[0,1,0,50,10],[1,0,1,20,20]],ports,colors)
        ships.time=.5
        verify(waitForFrame(surface))
        verify(sail(90).r>.8 && sail(90).g<.3,"First ship")
        verify(sail(190,-1).g>.8 && sail(190,-1).r<.3,"Second ship added while sailing")
        ships.time=1
        verify(waitForFrame(surface))
        verify(sail(130).r>.8 && sail(90).r<.1)
        ships.snapshot([],ports,colors)
        verify(waitForFrame(surface))
        verify(sail(130).r<.1 && sail(190,-1).g<.1)
    }

    Component {
        id: traveller
        SceneMotion {
            id: surface
            property point goal: Qt.point(0,0)
            property bool inView: true
            property alias position: trip.cx
            property alias path: trip
            SceneMotion.Travel {
                id: trip
                clock: surface
                duration: 420
                destination: surface.goal
                animate: surface.inView
            }
        }
    }
    function test_sceneWalkCycleTracksDistanceAcrossTurns() {
        const surface=createTemporaryObject(traveller,view.contentItem)
        verify(surface.activeScene)
        const leg=surface.path
        leg.stride=64
        surface.goal=Qt.point(18,0)
        tryCompare(surface,"position",18)
        compare(leg.strideFrame,2)
        surface.goal=Qt.point(18,22)
        tryCompare(leg,"cy",22)
        compare(leg.strideFrame,5)
        compare(leg.heading,Qt.point(0,22),"The last vertical leg must replace the old horizontal direction")
        surface.inView=false
        surface.goal=Qt.point(18,40)
        compare(leg.strideFrame,5,"Snapping offscreen is not walking")
    }
    function test_sceneRetiresTravelOutsideTheViewport() {
        const surface=createTemporaryObject(traveller,view.contentItem)
        verify(surface.activeScene)
        surface.goal=Qt.point(100,0)
        tryVerify(()=>surface.position>0 && surface.position<100)
        surface.inView=false
        tryCompare(surface,"position",100,200)
        surface.goal=Qt.point(70,0)
        compare(surface.position,70)
        surface.inView=true
        compare(surface.position,70)
        surface.goal=Qt.point(120,0)
        tryCompare(surface,"position",120)
        surface.goal=Qt.point(60,0)
        surface.visible=false
        compare(surface.position,60)
        surface.visible=true
        compare(surface.position,60)
    }

    function test_arcadeMotionFollowsTheVisibleGame() {
        failOnWarning(/ArcadePane.qml.*Cannot read property .* of null/)
        systemAppearance.arcadeTilt=deviceTilt
        view.width=390; view.height=760
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"trail",capacity:4,teams:4,duration:90}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        compare(deviceTilt.active,false)
        verify(pane.act("launch"))
        tryCompare(deviceTilt,"active",true)
        const light=visualChild(pane.contentItem,"sceneLight")
        const tabs=findChild(view,"panelChat")
        if (tabs.visible) mouseMove(tabs,2,2)
        deviceTilt.offset=Qt.point(.8,-.4)
        tryVerify(()=>light.x>2 && light.y<0)
        systemAppearance.reducedMotion=true
        tryCompare(deviceTilt,"active",false)
        tryCompare(light,"x",0)
        systemAppearance.reducedMotion=false
        tryCompare(deviceTilt,"active",true)
        if(tabs.visible) {
            mouseClick(tabs)
            tryVerify(()=>pane.visible && findChild(view,"chatPanel").visible && deviceTilt.active)
            mouseClick(tabs)
            tryCompare(deviceTilt,"active",true)
        }
        verify(pane.act("leave"))
        tryCompare(deviceTilt,"active",false)
        pane.finishClose()
    }
    function startNeonDuel(mode) {
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"neon",mode:mode,capacity:2,teams:2,duration:120}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(remoteChannel.gameAction("join",{id:pane.game.id,round:pane.game.round}))
        tryVerify(()=>pane.game.players.length===2)
        verify(pane.act("launch"))
        tryVerify(()=>pane.game.phase==="playing" && remoteChannel.currentGame.phase==="playing" &&
                     !!visualChild(pane.contentItem,"neonField"))
        return pane
    }

    function test_neonAReadyWeaponAcceptsTheNextTap() {
        resizeGameWindow(390,760)
        const host=startNeonDuel("control")
        const fire=visualChild(host.contentItem,"neonFire")
        const pilot=()=>host.game.data.pilots[0]
        const start=host.game.data.seconds
        // Fire near the end of a simulation tick. Five reload ticks can then
        // complete before a separate wall clock would expect them to.
        const end=Date.now()+2500
        while(host.game.data.seconds===start && Date.now()<end)wait(4)
        verify(host.game.data.seconds<start)
        wait(78)
        mouseClick(fire)
        tryVerify(()=>pilot()[11]===1 && pilot()[6]>0)
        mouseClick(fire)
        const deadline=Date.now()+1500
        while(pilot()[6] && Date.now()<deadline)wait(4)
        compare(pilot()[6],0)
        compare(pilot()[11],1,"The second tap during recharge must be ignored")
        mouseClick(fire)
        tryVerify(()=>pilot()[11]===2,1200,"The first tap after the game reports ready must fire")
    }

    function test_neonExpandedRadarKeepsTheMovementPadFree() {
        resizeGameWindow(640,320)
        const host=startNeonDuel("control")
        const radar=visualChild(host.contentItem,"neonRadar")
        const pad=visualChild(host.contentItem,"neonMovePad")
        const reticle=visualChild(host.contentItem,"neonReticle")
        const vitals=visualChild(host.contentItem,"neonVitals")
        const rect=item=>item.mapToItem(pad.parent,Qt.rect(0,0,item.width,item.height))
        for(const [w,h] of [[640,320],[568,320],[812,390],[320,568],[390,760],[1120,760]]) {
            resizeGameWindow(w,h)
            const small=radar.width
            mouseClick(radar)
            tryVerify(()=>radar.checked && radar.width>small+8)
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/radar-"+w+".png"))
            const box=rect(radar)
            const withObjective=Qt.rect(box.x,box.y,box.width,box.height+25)
            for(const control of [pad,reticle,vitals])
                verify(separateTargets(withObjective,rect(control)),w+"×"+h+" "+withObjective+" covers "+control.objectName+" "+rect(control))
            mouseClick(radar)
            tryCompare(radar,"checked",false)
        }
    }

    function test_neonRepairOnlyActsOnDamageAndDoesNotFireThroughCooldown() {
        resizeGameWindow(390,760)
        const host=startNeonDuel("control")
        const repair=visualChild(host.contentItem,"neonRepair")
        const me=()=>host.game.data.pilots[0]
        verify(repair?.visible && repair.width>=44)
        verify(!repair.enabled,"No repair is possible in a duel at full shield")
        const aim=remoteChannel.currentGame.data.pilots[1][0]>13.5 ? Math.PI : 0
        verify(remoteChannel.gameAction("play",{id:host.game.id,round:remoteChannel.currentGame.round,input:{op:"pulse",angle:aim}}))
        tryVerify(()=>me()[3]===2 && repair.enabled)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/ready.png"))
        mouseClick(repair)
        tryVerify(()=>me()[3]===3 && me()[7]>0 && !repair.enabled)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/restored.png"))
        mouseClick(repair)
        const finger=touchEvent(repair)
        finger.press(0,repair,repair.width/2,repair.height/2).commit()
        finger.release(0,repair,repair.width/2,repair.height/2).commit()
        tryVerify(()=>me()[7]<75)
        compare(me()[11],0,"Tapping the spent repair must never fire a pulse")
    }

    function test_neonMovementSurvivesAButtonPress() {
        resizeGameWindow(1120,760)
        const host=startNeonDuel("control")
        const field=visualChild(host.contentItem,"neonField")
        const fire=visualChild(host.contentItem,"neonFire")
        const position=()=>host.game.data.pilots[0][0]
        const start=position()
        view.requestActivate(); tryCompare(view,"active",true)
        verify(waitForFrame(view.contentItem))
        field.parent.forceActiveFocus()
        keyPress(Qt.Key_W)
        try {
            tryVerify(()=>Math.abs(position()-start)>.15)
            mouseClick(fire)
            tryVerify(()=>host.game.data.pilots[0][11]===1)
            const after=position()
            tryVerify(()=>Math.abs(position()-after)>1.05,1600,"A held walk must outlast the four-tick command timeout")
        } finally { keyRelease(Qt.Key_W) }
    }

    function test_neonIncomingDamageFollowsTheReticle_data() {
        return [{tag:"portrait",w:390,h:760},{tag:"landscape",w:812,h:390},{tag:"desktop",w:1120,h:760},
                {tag:"expanded",w:320,h:568}]
    }

    function test_neonIncomingDamageFollowsTheReticle(data) {
        resizeGameWindow(data.w,data.h)
        const host=startNeonDuel("control")
        const field=visualChild(host.contentItem,"neonField"), reticle=visualChild(host.contentItem,"neonReticle")
        const aim=remoteChannel.currentGame.data.pilots[1][0]>13.5 ? Math.PI : 0
        const shoot=()=>{
            tryVerify(()=>remoteChannel.currentGame.data.pilots[1][6]===0)
            verify(remoteChannel.gameAction("play",{id:host.game.id,round:remoteChannel.currentGame.round,input:{op:"pulse",angle:aim}}))
        }
        verify(waitForFrame(view.contentItem))
        // Rotate by a diagonal with the same gesture as a phone user.
        const x=field.width*.42, y=field.height*.55
        const drag=Math.round(Math.max(220,field.width)*.15625)
        const finger=touchEvent(field)
        finger.press(0,field,x,y).commit()
        finger.move(0,field,x+drag,y).commit()
        finger.release(0,field,x+drag,y).commit()
        tryVerify(()=>Math.abs(Math.sin(host.game.data.pilots[0][2]))>.1)
        const radar=visualChild(host.contentItem,"neonRadar")
        if(data.tag==="expanded" && view.width===320)mouseClick(radar)
        shoot()
        tryVerify(()=>host.game.data.pilots[0][3]===2)
        wait(80)
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/neon-sector-"+data.tag+".png"))
        const cue=visualChild(host.contentItem,"neonIncoming")
        verify(cue?.visible, "A hit with a bearing must be visible")
        function direction() {
            const center=cue.mapToItem(reticle,cue.width/2,cue.height/2)
            return Qt.point(center.x-reticle.width/2,center.y-reticle.height/2)
        }
        const offset=direction()
        const warning=cue.mapToItem(radar,cue.width/2,cue.height/2)
        verify(warning.x<0 || warning.x>radar.width || warning.y>radar.height+25,
               "An expanded map must not cover the incoming shot")
        const directionToRival=aim-Math.PI-host.game.data.pilots[0][2]
        const radius=Math.hypot(offset.x,offset.y)
        verify(radius>40 && radius<Math.min(field.width,field.height)*.32)
        verify(Math.abs(offset.x-radius*Math.sin(directionToRival))<3 && Math.abs(offset.y+radius*Math.cos(directionToRival))<3,
               "The marker should line up with the incoming shot at any aspect ratio")
        shoot()
        tryVerify(()=>host.game.data.pilots[0][3]===1)
        shoot()
        tryVerify(()=>host.game.data.pilots[0][4]===1)
        tryVerify(()=>!!visualChild(host.contentItem,"neonSpawnGuard")?.visible,1000)
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/neon-guard-"+data.tag+".png"))
        tryVerify(()=>!visualChild(host.contentItem,"neonSpawnGuard")?.visible,3500)
    }

    function test_neonMobileWalkingAimingAndFiringUseIndependentFingers() {
        resizeGameWindow(390,760)
        view.touchControls=true
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"neon",capacity:2,teams:2,duration:120}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(pane.act("launch"))
        tryVerify(()=>pane.game.phase==="playing" && !!visualChild(pane.contentItem,"neonField"))
        const field=visualChild(pane.contentItem,"neonField"), board=field.parent
        const pad=visualChild(board,"neonMovePad")
        const size=Math.min(96,field.width*.25)
        const move=pad ? pad.mapToItem(field,pad.width/2,pad.height*.15) : Qt.point(10+size/2,field.height-10-size*.85)
        const look=Qt.point(field.width*.55,field.height*.55), end=Qt.point(field.width*.63,look.y)
        const pilot=()=>pane.game.data.pilots[0], position=()=>Qt.point(pilot()[0],pilot()[1])
        const distance=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y)
        const start=position(), angle=board.angle
        const fingers=touchEvent(field)
        fingers.press(0,field,move.x,move.y).commit()
        tryVerify(()=>distance(position(),start)>.15,1800,"The left finger walks")
        fingers.stationary(0).press(1,field,look.x,look.y).commit()
        fingers.stationary(0).move(1,field,end.x,end.y).commit()
        tryVerify(()=>Math.abs(Math.sin(board.angle-angle))>.15,1200,"A second finger aims while walking")
        tryVerify(()=>Math.abs(Math.sin(pilot()[2]-angle))>.15,1200,"The host receives the new heading")
        const walking=position()
        fingers.move(0,field,move.x,move.y-4).stationary(1).commit()
        tryVerify(()=>distance(position(),walking)>.08,900,"Aiming must not interrupt the held movement finger")
        fingers.stationary(0).release(1,field,end.x,end.y).commit()
        compare(pilot()[11],0,"An aim drag must not consume ammo")
        const shoot=visualChild(board,"neonFire")
        verify(shoot?.visible)
        fingers.stationary(0).press(1,shoot,shoot.width/2,shoot.height/2).commit()
        fingers.stationary(0).release(1,shoot,shoot.width/2,shoot.height/2).commit()
        tryVerify(()=>pilot()[11]===1,1500,"Fire while holding the movement finger")
        fingers.release(0,field,move.x,move.y).commit()
        wait(350)
        const stopped=position()
        wait(400)
        compare(position(),stopped,"Releasing the movement finger stops walking")
    }

    function test_neonVerticalAimDragDoesNotFire_data() {
        return [{tag:"desktop",w:1120,h:760,touch:false},
                {tag:"touch",w:390,h:760,touch:true},
                {tag:"compact",w:320,h:640,touch:true}]
    }
    function test_neonVerticalAimDragDoesNotFire(data) {
        resizeGameWindow(data.w,data.h)
        view.touchControls=data.touch
        verify(fixtures.startHost());verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"neon",capacity:2,teams:2,duration:120}))
        const pane=findChild(view,"gamePane")
        tryVerify(()=>pane.visible && pane.game.phase==="waiting")
        verify(remoteChannel.gameAction("join",{id:pane.game.id,round:pane.game.round}))
        tryVerify(()=>pane.game.players.length===2)
        verify(pane.act("launch"))
        const field=()=>visualChild(pane.contentItem,"neonField")
        tryVerify(()=>pane.game.phase==="playing" && field()?.visible)
        verify(waitForFrame(view.contentItem))
        const x=field().width*.56,y=field().height*.49,dy=Math.min(80,field().height*.15)
        const shots=()=>pane.game.data.pilots[0][11]
        if(data.touch) {
            const finger=touchEvent(field())
            finger.press(0,field(),x,y).commit()
            for(let i=1;i<=4;++i)finger.move(0,field(),x,y+dy*i/4).commit()
            finger.release(0,field(),x,y+dy).commit()
        } else mouseDrag(field(),x,y,0,dy,Qt.LeftButton,Qt.NoModifier,200)
        if(imageDirectory.length){verify(waitForFrame(view.contentItem));verify(fixtures.saveWindow(view,imageDirectory+"/neon-vertical-drag-"+data.tag+".png"))}
        wait(600)
        compare(shots(),0,"Dragging vertically is an aim gesture, not a shot")
        if(data.touch) {
            const finger=touchEvent(field())
            finger.press(0,field(),x,y).commit();finger.release(0,field(),x,y).commit()
        } else mouseClick(field(),x,y)
        tryVerify(()=>shots()===1,1500,"A deliberate tap still fires")
    }

    function test_neonDesktopAimMoveAndPulseWithoutIdleWorldRepaints() {
        resizeGameWindow(1120,760)
        // Enter from the toolbar. A cursor already at the end of the swipe
        // would turn left and back again within a single network update.
        mouseMove(view.contentItem,2,2)
        const pane=startNeonDuel("classic")
        const field=visualChild(pane.contentItem,"neonField")
        const pilot=()=>pane.game.data.pilots[0], position=()=>Qt.point(pilot()[0],pilot()[1])
        verify(waitForFrame(view.contentItem));wait(250)
        const contacts=visualChild(pane.contentItem,"neonContacts")
        let paints=0, contactsPainted=0
        const painted=()=>paints++, moved=()=>contactsPainted++
        field.painted.connect(painted)
        contacts.painted.connect(moved)
        try {
            wait(1600)
            const idlePaints=paints
            paints=0
            compare(contactsPainted,0,"The countdown must not redraw stationary pilots")
            const original=pilot()[2]
            mouseMove(field,field.width*.42,field.height*.55)
            wait(40)
            mouseMove(field,field.width*.47,field.height*.55)
            tryVerify(()=>Math.abs(Math.sin(pilot()[2]-original))>.05)
            compare(pilot()[11],0)
            const before=position()
            keyPress(Qt.Key_W)
            tryVerify(()=>Math.hypot(position().x-before.x,position().y-before.y)>.15)
            keyRelease(Qt.Key_W)
            wait(300)
            console.info("Neon 1600ms idle world paints",idlePaints,"aim and walk paints",paints)
            verify(paints>0,"The field must paint during movement and aim")
            compare(idlePaints,0,"A countdown update alone must not repaint the 3D world")
            paints=0
            mouseClick(field,field.width*.47,field.height*.55)
            tryVerify(()=>pilot()[11]===1)
            tryVerify(()=>pilot()[6]===0)
            compare(paints,0,"Shooting and recharging must leave stationary walls untouched")
            const rival=remoteChannel.currentGame.data.pilots[1], startX=rival[0], startY=rival[1]
            verify(remoteChannel.gameAction("play",{id:pane.game.id,round:remoteChannel.currentGame.round,
                input:{op:"walk",angle:rival[2],x:0,y:1}}))
            // The host's own view may have no line of sight to the guest.
            tryVerify(()=>{const q=remoteChannel.currentGame.data.pilots[1];return q[0]!==startX || q[1]!==startY},3000,"guest walk")
            const seconds=pane.game.data.seconds
            tryVerify(()=>pane.game.data.seconds<seconds,3000,"host clock")
            compare(paints,0,"Moving pilots must not cast the static arena again")
        } finally {
            field.painted.disconnect(painted)
            contacts.painted.disconnect(moved)
        }
    }

    function test_arcadeImpactFollowsTheVisibleSide() {
        compare(Info.actionCue("neon","game-ward",-1),"game-ward-left")
        compare(Info.actionCue("neon","game-ward",.85),"game-ward-right")
        compare(Info.actionCue("neon","game-ward",.04),"game-ward")
        compare(Info.actionCue("cloud","piece-core",.6),"game-tower-right")
        compare(Info.actionCue("funken","piece-core",-.6),"game-spark-left")
        compare(Info.actionCue("elements","game-freeze",.72),"game-freeze-right")
        compare(Info.actionCue("elements","game-extinguish",-.86),"game-extinguish-left")
        compare(Info.actionCue("elements","game-melt",0),"game-melt")
        compare(Info.actionCue("forest","game-win",-1),"game-win")
    }

    function test_arcadeLobbyAndPlay_data() {
        const games=Object.keys(channel.arcadeRules)
        return games.map(id=>({tag:id,game:id,narrow:false})).concat(games.map(id=>({tag:id+"-narrow",game:id,narrow:true})),
            [{tag:"echo-radio",game:"echo",mode:"radio",narrow:true},
             {tag:"draw-flip",game:"draw",mode:"flip",narrow:true},
             {tag:"draw-relay",game:"draw",mode:"relay",narrow:true},
             ...["word","draw","forest","neon"].map(game=>({tag:game+"-landscape",game,narrow:true,width:568,height:320})),
             {tag:"word-hints",game:"word",mode:"hints",narrow:true},
             {tag:"neon-control",game:"neon",mode:"control",narrow:true},
             {tag:"neon-sixteen",game:"neon",targetCapacity:16,narrow:true},
             ...["loops","territory","shed","baton","bounty","symbiosis"].map(mode=>({tag:"trail-"+mode,game:"trail",mode:mode,narrow:true})),
             {tag:"trail-sixteen",game:"trail",mode:"territory",narrow:true,fullArena:true},
             {tag:"islands-four-small",game:"islands",seats:4,narrow:true,small:true},
             {tag:"islands-eight-narrow",game:"islands",targetCapacity:8,narrow:true},
             {tag:"loot-ten-narrow",game:"loot",targetCapacity:10,narrow:true},
             {tag:"word-sixteen-narrow",game:"word",targetCapacity:16,narrow:true},
             {tag:"draw-sixteen-narrow",game:"draw",targetCapacity:16,narrow:true},
             {tag:"storm-eight",game:"storm",narrow:false,seats:8},
             {tag:"storm-twelve",game:"storm",narrow:true,seats:12},
             {tag:"frontier-twelve",game:"frontier",narrow:true,seats:12},
             {tag:"forest-twelve",game:"forest",narrow:true,targetCapacity:12,groups:4},
             {tag:"cloud-sixteen",game:"cloud",narrow:false,seats:16},
             {tag:"storm-small",game:"storm",narrow:true,small:true},
             {tag:"echo-small",game:"echo",narrow:true,small:true},
             {tag:"draw-small",game:"draw",narrow:true,small:true},
             {tag:"frontier-small",game:"frontier",narrow:true,small:true},
             {tag:"frontier-eight-narrow",game:"frontier",narrow:true,seats:8},
             {tag:"relic-duel",game:"relic",narrow:false,seats:2},
             {tag:"relic-small",game:"relic",narrow:true,small:true,seats:8,width:320,height:568},
             {tag:"relic-six-narrow",game:"relic",narrow:true,seats:6},
             {tag:"relic-eight-narrow",game:"relic",narrow:true,seats:8},
             {tag:"relic-eight",game:"relic",narrow:false,seats:8},
             {tag:"loot-six-narrow",game:"loot",narrow:true,fullTable:true},
             {tag:"forest-three-narrow",game:"forest",narrow:true,groups:3},
             {tag:"forest-eight-narrow",game:"forest",narrow:true,groups:4},
             {tag:"forest-eight",game:"forest",narrow:false,groups:4}])
    }
    function test_arcadeLobbyAndPlay(data) {
        failOnWarning(/ArcadeKey.qml:.*TypeError|QML Palette: Binding loop/)
        failOnWarning(/GamePane.qml:.*Dialog: Binding loop detected/)
        if(data.game==="word" || data.game==="draw")failOnWarning(/PartyBoard.qml:.*TypeError/)
        compare(Theme.reducedMotion,false)
        if (data.narrow) verify(session.setLanguage("de"))
        if (Qt.platform.os !== "ios" && Qt.platform.os !== "android") {
            view.width = data.width || (data.small ? 360 : data.narrow ? 390 : 1120)
            view.height = data.height || (data.small ? 525 : 760)
        }
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(() => channel.joined && channel.chatReady)
        view.chatExpanded = true
        const chat = findChild(view,"chatPanel"), pane = findChild(view,"gamePane")
        function press(item) {
            verify(item && item.visible && item.enabled, item ? item.objectName : "missing control")
            verify(waitForPolish(view))
            verify(fixtures.pressAccessible(item))
        }
        if(!chat.visible)press(findChild(view,"panelChat"))
        press(findChild(chat,"chatAdd"))
        tryCompare(findChild(chat,"chatAddMenu"), "opened", true)
        press(findChild(chat,"startArcade"))
        const picker = findChild(chat,"arcadePicker")
        tryCompare(picker,"opened",true)
        compare(picker.available.slice().sort(),Object.keys(channel.arcadeRules).sort(),"Local host advertises every registered title")
        compare(picker.available.slice().sort(),picker.choices.slice().sort(),"One advertised entry per playable title")
        for (const [index,id] of picker.choices.entries())
            compare(channel.arcadeRules[id].order,index,"Unique menu position for "+id)
        const suffix = data.narrow ? "-narrow" : ""
        if (data.narrow && data.game === "cloud" && view.height>=760 && view.width===390) {
            verify(waitForPolish(view))
            const last=visualChild(picker.contentItem,"pick_"+picker.choices[picker.choices.length-1])
            verify(last.mapToItem(picker.contentItem,0,last.height).y<=picker.contentItem.height,
                   "All arcade titles fit on a 390 by 760 screen")
        }
        if (imageDirectory.length && data.game === "cloud") {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view, imageDirectory + "/arcade-selection" + suffix + ".png"))
        }
        verify(!findChild(chat, "startGame").visible)
        verify(!visualChild(picker.contentItem, "arcadeInvite"))
        const option=visualChild(picker.contentItem,"pick_"+data.game)
        const title=option.text
        press(option)
        tryVerify(()=>pane.visible && pane.game.phase === "waiting")
        const presets=({trail:[90,150,240],neon:[120,180,240],word:[60,90,120],draw:[30,45,60]})[data.game]
        const selected=presets?.[data.narrow ? 2 : 0]
        if (presets) {
            compare(pane.game.duration,presets[1])
            verify(waitForPolish(view))
            const slots=visualChild(pane.contentItem,"arcadeSlots")
            const avatar=visualChild(slots,"arcadeAvatar_0")
            verify(avatar && avatar.mapToItem(slots,0,avatar.height).y<=slots.height,
                   "Time controls leave the first player visible")
            for (const seconds of presets) {
                const choice=visualChild(pane.contentItem,"arcadeDuration_"+seconds)
                verify(choice && choice.visible && choice.enabled)
                compare(choice.primary,seconds===presets[1])
                const pos=choice.mapToItem(view.contentItem,0,0)
                verify(pos.x>=0 && pos.x+choice.width<=view.width && choice.width>=50 && choice.height>=35)
            }
            const control=visualChild(pane.contentItem,"arcadeDuration_"+selected)
            mouseClick(control)
            tryVerify(()=>pane.game.duration===selected && control.primary)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/time-"+data.tag+".png"))
            }
        } else {
            verify(!visualChild(pane.contentItem,"arcadeTimeLimit")?.visible)
        }
        function readRules(lobby) {
            const id=pane.game.id
            const button=visualChild(pane.contentItem,"gameInfo")
            verify(button && button.visible && button.Accessible.name.length>0, data.game+" has accessible help")
            if(data.narrow && pane.height>=410)
                verify(button.width>=44 && button.height>=44, "Game help needs a finger-sized target")
            verify(visualChild(pane.contentItem,"gameRadio")?.visible, data.game+" host can open the channel radio")
            if (lobby) press(button)
            else {
                // Launch adds the zoom control and relays out the header.
                verify(waitForPolish(view))
                verify(waitForFrame(view.contentItem))
                mouseClick(button)
            }
            const help=findChild(pane,"gameInformation")
            tryCompare(help,"opened",true)
            const variant=data.game==="trail" && pane.game.mode && pane.game.mode!=="classic" ?
                             " · "+Info.variantName(pane.game.mode,data.game) : ""
            compare(help.title,title+variant)
            verify(waitForPolish(view))
            const picture=findChild(help,"gameExample_"+data.game)
            verify(picture && picture.visible && picture.width>200 && picture.height>60, data.game+" visual example")
            if (data.game==="relic")
                compare(!!findChild(picture,"relicHandoff")?.visible,pane.game.capacity>2,
                        "Only paired games teach passing to a partner")
            if (!lobby && data.game==="trail") {
                if(data.mode==="baton") {
                    const baton=visualChild(picture,"relayPass")
                    verify(baton?.visible && baton.width>=20,"Show the baton moving between the runners")
                    verify(!visualChild(picture,"fruitPoints")?.visible)
                } else if(data.mode==="territory") {
                    verify(!visualChild(picture,"fruitPoints")?.visible,"Only occupied squares score in Territory")
                } else if(data.mode==="bounty" || data.mode==="shed") {
                    const trace=visualChild(picture,"trailMark")
                    verify(trace?.visible && trace.width>=24,"Show the actual trail marker instead of a five-point fruit")
                    verify(trace.Accessible.name.includes(data.mode==="bounty" ? "+3" : qsTranslate("ArcadePane","Crashes")))
                    verify(!visualChild(picture,"fruitPoints")?.visible)
                } else {
                    const fruit=visualChild(picture,"fruitPoints")
                    verify(fruit?.visible,"Teach the five-point fruit where fruit gives points")
                    if(data.mode==="loops")verify(fruit.mapToItem(picture,fruit.width/2,0).x<picture.width/2,"Show a fruit enclosed by the loop")
                }
            }
            if (presets) {
                const index=["word","draw"].includes(data.game) ? 1 : 2
                const stamp=visualChild(picture.parent,"gameRuleMark_"+index)
                compare(stamp.text,Math.floor(selected/60)+":"+String(selected%60).padStart(2,"0"))
            }
            const guide=findChild(help,"gameHelpScroll").contentItem
            verify(guide.contentWidth<=guide.width+1,"No sideways scrolling")
            compare(guide.contentY,0)
            const close=findChild(help,"gameHelpClose")
            if(data.narrow)verify(close.width>=44 && close.height>=44)
            if(["frontier","convoy","forest","funken"].includes(data.game)){
                const expand=visualChild(picture.parent,"gameMoreRules")
                verify(expand?.visible && !expand.checked,"Start with the objective and core actions")
                const initial=guide.contentHeight
                press(expand)
                tryVerify(()=>guide.contentHeight>initial)
                press(expand)
                tryVerify(()=>guide.contentHeight===initial)
            }
            const edge=close.mapToItem(view.contentItem,close.width,close.height)
            verify(edge.x<=view.width+1 && edge.y<=view.height+1)
            if (data.game==="loot") {
                const last=visualChild(picture,"exampleCard_11")
                verify(last && last.visible && last.width>=38 && last.Accessible.description.length>0)
                press(last)
                verify(findChild(help,"exampleDetail").text.includes(last.text))
            }
            if (data.narrow) {
                compare(close.text,"Schließen")
                if(data.game==="word") compare(findChild(picture,"wordExample").text,"F_chs")
                if(data.game==="echo") {
                    const goal=visualChild(picture.parent,"gameRule_3")
                    verify(goal.font.bold)
                    compare(goal.text,"Bring drei Spuren zum Bunker")
                    compare(visualChild(picture.parent,"gameRule_1").text,"Zwei Spuren verraten die Lösung")
                }
            }
            if(data.game!=="elements") {
                const rule=visualChild(picture.parent,"gameRule_0")
                verify(rule && rule.text.length && !rule.truncated)
            }
            if(data.game==="forest") {
                compare(visualChild(picture,"crystalCost_0").text,"−1 ♥")
                compare(visualChild(picture,"crystalCost_1").text,"−3 ♥")
                if(data.narrow) compare(visualChild(picture,"crystalKind_0").text,"Gegner")
            }
            if(data.game==="loot" || data.game==="elements") {
                const description=findChild(help,"exampleDetail")
                const hint=description.text
                const sample=visualChild(picture,data.game==="loot"?"exampleCard_1":"examplePiece_trap")
                press(sample)
                verify(description.text && description.text!==hint)
                if(data.game==="elements") {
                    press(sample)
                    compare(description.text,hint)
                }
            }
            if(!lobby && data.tag==="trail") {
                const seconds=pane.game.data.seconds
                tryVerify(()=>pane.game.data.seconds<seconds,3000,"Opening help does not stop the match")
            }
            if(imageDirectory.length && (lobby || data.small || (data.game==="trail" && data.mode))) {
                verify(waitForFrame(view.contentItem))
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/guide-"+data.tag+(lobby?"":"-playing")+".png"))
            }
            mouseClick(close)
            tryCompare(help,"opened",false)
            compare(pane.game.id,id)
            compare(pane.game.phase==="waiting",lobby)
            tryVerify(()=>!findChild(help,"gameExample_"+data.game))
        }
        readRules(true)
        verify(!visualChild(pane.contentItem,"arcadeViewport_elements"), "Lobby must not load a dormant Elements map")
        const deck = data.narrow ? "de" : data.game === "draw" ? "fr" : "ja"
        if (data.game === "draw" || data.game === "word") {
            const language = visualChild(pane.contentItem, "arcadeLanguage")
            verify(language.visible)
            compare(language.count, view.voice.languages.length)
            if (!data.narrow) {
                language.currentIndex = language.indexOfValue(deck)
                language.activated(language.currentIndex)
            }
            tryVerify(()=>pane.game.language===deck)
        }
        tryVerify(()=>pane.visible && pane.game.phase === "waiting")
        compare(pane.players.length,1)
        if (data.game==="neon" && !data.mode && !data.targetCapacity) {
            const solo=visualChild(pane.contentItem,"neonSolo")
            const squads=visualChild(pane.contentItem,"neonSquads")
            verify(solo?.visible && squads?.visible,"Show both team formats before the host chooses")
            for (const button of [solo,squads]) {
                verify(button.width>=44 && button.height>=44 && button.Accessible.checkable)
                verify(button.Accessible.name.length>0)
            }
            compare(squads.Accessible.checked,pane.game.teams<pane.game.capacity)
            if (data.narrow) {
                const german=solo.text
                verify(session.setLanguage("sq"))
                tryVerify(()=>solo.text!==german && solo.text===qsTranslate("ArcadePicker","Free for all"))
                verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
                if (imageDirectory.length)
                    verify(fixtures.saveWindow(view,imageDirectory+"/arcade-neon-translated.png"))
                const label=Array.from(solo.contentItem.children).find(item=>item.text===solo.text)
                verify(label && !label.truncated && label.contentHeight<=label.height+1,
                       "Show the complete translated team format")
                verify(session.setLanguage("de"))
                verify(waitForPolish(view))
            }
            mouseClick(solo)
            tryVerify(()=>pane.game.teams===pane.game.capacity && solo.Accessible.checked && !squads.Accessible.checked)
            mouseClick(squads)
            tryVerify(()=>pane.game.teams===2 && squads.Accessible.checked && !solo.Accessible.checked)
        }
        if (data.mode) {
            press(visualChild(pane.contentItem,"arcadeMode_"+data.mode))
            tryVerify(()=>pane.game.mode===data.mode)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-lobby-"+data.tag+".png"))
            }
        }
        const launch = visualChild(pane.contentItem,"arcadeLaunch")
        if (data.game === "cloud" && !data.seats) {
            press(visualChild(pane.contentItem,"arcadeGrow"))
            tryVerify(()=>pane.game.capacity===6)
        }
        if(data.fullArena) {
            for(let n=pane.game.capacity+1;n<=16;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
        }
        if (data.seats) {
            compare(pane.game.capacity,4)
            if (data.seats===2) {
                press(visualChild(pane.contentItem,"arcadeShrink"))
                tryVerify(()=>pane.game.capacity===2)
            }
            for (let n=6;n<=data.seats;n+=2) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
                compare(pane.game.teams,data.game==="relic" ? n/2 : 2)
            }
        }
        if (imageDirectory.length && (data.game==="cloud" || data.game==="frontier")) {
            verify(waitForFrame(view.contentItem))
            const id=data.game==="frontier" ? "-"+data.tag : suffix
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-lobby"+id+".png"))
        }
        if (data.fullTable) {
            for(let n=5;n<=6;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
        }
        if(data.targetCapacity) {
            for(let n=pane.game.capacity+1;n<=data.targetCapacity;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
            compare(pane.game.capacity,data.targetCapacity)
            verify(!visualChild(pane.contentItem,"arcadeGrow").enabled)
        }
        if (data.groups) {
            for(let n=pane.game.capacity+1;n<=data.groups*2;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
            const option=n=>visualChild(pane.contentItem,"forestTeams_"+n)
            for(const n of [1,data.groups]) {
                const button=option(n)
                verify(button?.visible && button.Accessible.checkable && button.height>=44 && button.width>=44,
                       "Pick the team count directly")
                press(button)
                tryVerify(()=>pane.game.teams===n && option(n)?.Accessible.checked)
            }
            if (imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-lobby-"+data.tag+".png"))
            }
        }
        if (data.game==="elements") {
            press(visualChild(pane.contentItem,"arcadeGrow"))
            tryVerify(()=>pane.game.capacity===8)
        }
        verify(waitForPolish(view))
        const seats=visualChild(pane.contentItem,"arcadeSlots")
        for (let n=0;n<pane.game.capacity;++n) {
            const place=visualChild(seats,"arcadeSlot_"+n)
            verify(place?.visible && place.height>=44 && place.width>=44,"Finger-sized seat "+n)
            const label=visualChild(place,"arcadeSeatTeam_"+n)
            const grouped=pane.game.teams>1 && pane.game.teams<pane.game.capacity
            compare(label.visible,grouped && (!!pane.game.players[n] || seats.contentHeight>seats.height))
            if(label.visible)compare(label.text,Info.teamName(pane.game.id,pane.game.sides[n]))
            const p=place.mapToItem(seats,0,0)
            verify(p.x>=-1 && p.x+place.width<=seats.width+1,"No team column should disappear off the side of the lobby")
            verify(p.y+place.height<=seats.contentHeight+1,"Each seat can be reached by scrolling vertically")
        }
        const bounds=launch.mapToItem(pane.contentItem,Qt.rect(0,0,launch.width,launch.height))
        verify(bounds.top>=0 && bounds.bottom<=pane.contentItem.height+.5 && bounds.height>=44,
               data.tag+" start button ends at "+bounds.bottom+" of "+pane.contentItem.height)
        if (data.tag.endsWith("-landscape")) mouseClick(launch)
        else press(launch)
        tryVerify(()=>pane.game.phase === (data.game==="elements" ? "preparing" : "playing"))
        tryVerify(()=>!!visualChild(pane.contentItem,"board_"+data.game))
        compare(pane.players.length,pane.game.capacity)
        verify(waitForPolish(view))
        const playingSurface=visualChild(pane.contentItem,"arcadePlayfield")
        if (["cloud","storm","frontier","neon","islands"].includes(data.game)) {
            const progress=visualChild(pane.contentItem,"arcadeProgress")
            verify(progress && progress.visible && !progress.truncated,"Progress fits the existing header")
            if(data.game==="neon") {
                const team=pane.players.filter(p=>p.team===pane.players[0].team).reduce((n,p)=>n+p.score,0)
                const goal=pane.game.data.goal
                if(data.targetCapacity===16)compare(goal,64)
                if(data.mode==="control")compare(goal,12)
                verify(progress.text.includes(team+"/"+goal),progress.text)
            } else if(data.game==="islands")
                verify(progress.text.includes(pane.players[0].score+"/"+pane.game.data.ports.length))
            else verify(progress.text.includes(pane.players[0].score.toString()))
        }
        verify(Math.abs(playingSurface.width-pane.width)<1,"Play must use the entire panel width")
        readRules(false)
        if (data.mode) compare(pane.game.mode,data.mode)
        if (presets) {
            compare(pane.game.duration,selected)
            verify(pane.game.data.seconds>selected-10 && pane.game.data.seconds<=selected)
        }
        compare(!!visualChild(pane.contentItem,"arcadeViewport_elements"),data.game==="elements")
        verify(!visualChild(pane.contentItem,"arcadeLaunch"), "Release lobby controls after launch")
        verify(!visualChild(pane.contentItem,"gamePlayer_0"), "Use only in-game avatars")
        verify(pane.players[1].computer)
        tryVerify(()=>!!visualChild(pane.contentItem,"arcadeAvatar_0"))
        if(data.game==="cloud") {
            const avatar=visualChild(pane.contentItem,"arcadeAvatar_0")
            session.setAvatarAnimation("on")
            tryCompare(avatar,"animated",true)
            compare(avatar.animationTime,view.avatarTime)
            session.setMuted(true)
            tryCompare(avatar,"muted",true)
            session.setMuted(false)
            tryCompare(avatar,"muted",false)
            session.setMuted(true)
            session.setAvatarAnimation("system")
        }
        if (data.game === "draw" || data.game === "word")
            compare(pane.game.language, deck)
        if (data.game==="funken") {
            verify(waitForPolish(view))
            for(let i=0;i<3;i++) {
                const offer=visualChild(pane.contentItem,"funkenPiece_"+i)
                const tile=visualChild(offer,"handTile_"+i)
                verify(tile.visible && Math.abs(tile.width-tile.height)<=1,
                       "Hand tiles keep the same square edges as the board, including when rotation is hidden")
                verify(tile.height>=(data.narrow?48:78),"Show terrain at a readable scale")
            }
        }
        if (data.game==="trail") {
            const field=visualChild(pane.contentItem,"board_trail")
            const score=visualChild(field,"trailScore")
            verify(score && score.visible,"The active scoring rule is visible throughout the match")
            const timer=visualChild(field,"roundClock")
            verify(timer?.visible && /^\d+:\d\d$/.test(timer.text),"The countdown is readable without a symbol font")
            const arena=visualChild(field,"trailArena")
            const head=visualChild(field,"snakeName_0").parent.parent
            const bounds=arena.mapToItem(field,Qt.rect(0,0,arena.width,arena.height))
            verify(bounds.x>=head.width/2-1 && bounds.x+bounds.width+head.width/2<=field.width+1,
                   "Keep the whole avatar visible when wrapping at either side")
            verify(bounds.y>=head.height/2-1,"The portrait must still fit when the snake wraps at the top")
            const hud=timer.parent.mapToItem(field,0,0)
            verify(bounds.y+bounds.height+head.height/2<=hud.y+1,"The bottom edge must not place heads on top of scores")
            for(const [name,column] of [["trailLength",0],["trailCrashes",2]]) {
                const stat=visualChild(field,name)
                verify(stat?.visible && stat.text.startsWith(String(pane.game.data.stats[0][column])))
                verify(stat.Accessible.name.length>0)
            }
            for(const [key,column] of [["trailShield",3],["trailMagnet",4]]) {
                const effect=visualChild(field,key)
                verify(!!effect && effect.width>=20 && effect.height>=20,"Dedicated status slot for "+key)
                compare(effect.visible,!!pane.game.data.stats[0][column])
                verify(effect.Accessible.name.length>0)
            }
            if(data.mode==="territory") {
                verify(score.text.includes(qsTranslate("ArcadeInfo","Territory")))
                tryVerify(()=>score.text.endsWith(" "+(pane.game.data.marks.join("").split("A").length-1)))
            }
            if(data.mode==="baton") {
                verify(score.text.startsWith(qsTranslate("ArcadeInfo","Relay")+" "),
                       "The relay caption is plain text alongside the drawn flag")
                const place=visualChild(field,"trailPlace")
                verify(place && place.visible && place.text.endsWith("/"+pane.game.teams),
                       "Relay ranks the teams that compete for the win")
            }
            if(data.mode==="shed") {
                const action=visualChild(field,"trailShed")
                verify(action.visible && action.width>=44 && action.height>=44)
                compare(action.enabled,pane.game.data.stats[0][0]>=6)
                if(action.enabled)compare(action.Accessible.name,qsTranslate("ArcadeInfo","Shedding"),
                                           "Announce the action without decorative symbols")
            }
            const values=[]
            function collectScores(item) {
                if(item.visible && (item.text==="2" || item.text==="5") && item.objectName==="fruitPoints")values.push(item)
                for(const child of item.children || [])collectScores(child)
            }
            collectScores(field)
            compare(values.length,pane.game.data.fruit.filter(f=>f[2]===1 || f[2]===2).length *
                    (["territory","baton"].includes(data.mode)?0:1),"Only show points that fruit actually pays")
        }
        if(data.fullArena) {
            // The score and timer sit outside the arena on a tall display.
            // Light app themes must not wash out the white game lettering.
            const playArea=visualChild(pane.contentItem,"arcadeLandscape").parent
            verify(waitForFrame(playArea))
            const backdrop=grabImage(playArea)
            const underScore=backdrop.pixel(Math.floor(backdrop.width/2),backdrop.height-3)
            verify(underScore.a>.9 && (underScore.r+underScore.g*2+underScore.b)/4<.42,
                   "Keep the light score on a dark background, including the letterbox")
            // The paired seams belong at the outside edges only. When the
            // arena rotates on a phone, the short edge must not cut across it.
            for(let y=Math.floor(backdrop.height/3);y<backdrop.height*.67;++y) {
                let cyan=0
                for (let x=10;x<backdrop.width-10;x+=3) {
                    const p=backdrop.pixel(x,y)
                    if(p.g>.53 && p.g-p.r>.15) ++cyan
                }
                verify(cyan<backdrop.width/7,"No false boundary across the arena at "+y)
            }
            compare(pane.game.data.w,1350)
            compare(pane.game.data.h,780)
            compare(pane.game.data.fruit.length,24)
            compare(pane.game.data.marks.length,26)
            compare(pane.game.data.snakes.length,16)
            const self=visualChild(pane.contentItem,"arcadeAvatar_0")
            const other=visualChild(pane.contentItem,"arcadeAvatar_1")
            verify(visualChild(self,"selfRing")?.visible)
            verify(!visualChild(other,"selfRing")?.visible)
            verify(self.z>other.z)
            const course=visualChild(self,"trailCourse")
            verify(course && course.visible,"The local head shows its course")
            function faces(x,y) {
                const origin=course.mapToItem(view.contentItem,course.width/2,course.height/2)
                const end=course.mapToItem(view.contentItem,course.width,course.height/2)
                const dx=end.x-origin.x,dy=end.y-origin.y
                return dx*x+dy*y>0 && Math.abs(dx*y-dy*x)<.12*Math.hypot(dx,dy)
            }
            keyClick(Qt.Key_Right)
            tryVerify(()=>faces(1,0),1400,"Right means right in portrait")
            const w=view.width,h=view.height
            resizeGameWindow(640,360)
            keyClick(Qt.Key_Down)
            tryVerify(()=>faces(0,1),1400,"Down means down in landscape")
            const labels=pane.players.map((_,i)=>visualChild(pane.contentItem,"snakeName_"+i))
            verify(labels[0].visible)
            const tags=labels.filter(item=>item.visible).map(item=>item.mapToItem(pane.contentItem,Qt.rect(0,0,item.width,item.height)))
            for(const [i,t] of tags.entries())
                verify(tags.slice(i+1).every(b=>separateTargets(t,b)),
                       "Snake names must not cover other names")
            resizeGameWindow(w,h)
        }
        if (data.game!=="neon") {
            const landscape = visualChild(pane.contentItem, "arcadeLandscape")
            verify(landscape && landscape.visible && landscape.width > 0 && landscape.height > 0, data.game+" scenery")
            if (!data.narrow && !Theme.reducedMotion && Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
                const light=visualChild(landscape,"sceneLight")
                const field=visualChild(pane.contentItem,"board_"+data.game)
                const target=data.game==="cloud" ? visualChild(field,"cloudSlot_0") :
                    data.game==="loot" ? visualChild(field,"lootCard_0") : field
                const start=target.mapToItem(pane.contentItem,0,0)
                // A zoomed board extends outside the window. Move across the visible viewport.
                const surface=data.game==="elements"?visualChild(pane.contentItem,"arcadeViewport_elements"):field
                mouseMove(surface,surface.width*.2,surface.height*.44)
                tryVerify(()=>light.x < -1,1500,data.game+" responds to movement on the left")
                mouseMove(surface,surface.width*.8,surface.height*.5)
                tryVerify(()=>light.x > 1,1500,data.game+" responds to movement on the right")
                compare(target.mapToItem(pane.contentItem,0,0),start,"Parallax must not move game targets")
            }
        }
        if (data.tag==="frontier-twelve") {
            // The first playable frame must have ground beneath the starting village,
            // even while the detailed terrain is still being painted.
            verify(waitForFrame(view.contentItem))
            const frame=grabImage(view.contentItem)
            // The seeded meadow can be green, amber or snow-covered. The tree
            // line has local contrast even in winter. Ignore the road and haul
            // markers by sampling the other forest tiles around the lumber camp.
            const world=visualChild(pane.contentItem,"frontierWorld")
            const d=pane.game.data, cols=d.w
            const wood=d.haul[3], row=Math.floor(wood/cols)
            let wooded=0
            for(let col=wood%cols-2;col<=wood%cols+2;col++) {
                if(col===wood%cols || d.map[row][col]!=="F")continue
                const at=world.mapToItem(view.contentItem,(col+.5)*world.width/cols,
                                         (row+.5)*world.height/d.map.length)
                if(at.x<14 || at.x>=view.width-14 || at.y<14 || at.y>=view.height-14)continue
                let low=1,high=0
                for(let y=-13;y<=13;y+=2) for(let x=-13;x<=13;x+=2) {
                    const c=frame.pixel(Math.floor((at.x+x)*frame.width/view.width),
                                        Math.floor((at.y+y)*frame.height/view.height))
                    const light=(c.r+2*c.g+c.b)/4
                    low=Math.min(low,light);high=Math.max(high,light)
                }
                if(high-low>.16) ++wooded
            }
            verify(wooded>0,"The starting forest must be visible alongside the castle on the first frame")
        }
        if (imageDirectory.length) {
            verify(waitForPolish(view))
            verify(waitForFrame(view.contentItem))
            wait(580) // Let atlas loading, board canvas and entry transitions settle for visual checks.
            verify(fixtures.saveWindow(view, imageDirectory + "/arcade-" + data.tag + ".png"))
        }
        if (["cloud","islands","forest","elements","relic","storm","frontier","convoy"].includes(data.game) && data.narrow && !data.groups) {
            const map=visualChild(pane.contentItem,"arcadeViewport_"+data.game)
            const lens=visualChild(pane.contentItem,"arcadeZoom")
            verify(map && lens && lens.visible,"Map zoom must be available in the game header")
            if(data.game==="elements") {
                tryVerify(()=>map.enlarged && map.contentWidth>map.width*2,1500,"Start setup near the local camp")
                const field=visualChild(pane.contentItem,"board_elements")
                const own=pane.game.board.findIndex(p=>p.owner===pane.identity)
                verify(own>=0)
                const point=field.mapToItem(map,field.point(own))
                verify(point.x>=-1 && point.x<map.width && point.y>=-1 && point.y<map.height)
            }
            if(data.tag==="islands-eight-narrow") {
                const targets=pane.game.data.ports.map((p,i)=>visualChild(pane.contentItem,"port_"+i).width*map.zoom)
                verify(Math.min(...targets)>=36,"Ports must be hittable at the opening zoom")
            }
            if(data.tag==="frontier-twelve") {
                const field=visualChild(pane.contentItem,"frontierWorld")
                verify(map.width/(field.width*map.zoom/pane.game.data.w)>=7.7,"Show the area around the starting village")
            }
            if(["forest","frontier","elements"].includes(data.game) || (data.game==="islands" && map.enlarged)) press(lens)
            if (data.tag==="frontier-twelve") {
                const group=visualChild(pane.contentItem,"frontierSquad_0")
                verify(group && group.visible,"The two nearby starting troops share a marker at map scale")
                compare(group.text,"2")
                if(imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/frontier-overview.png"))
                }
                mouseClick(group)
                tryVerify(()=>map.enlarged && !visualChild(pane.contentItem,"frontierSquad_0"))
                for(const u of pane.game.data.units.filter(u=>u[1]===0))
                    verify(visualChild(pane.contentItem,"frontier_unit_"+u[0]).visible)
                press(lens)
            }
            verify(waitForPolish(view))
            const x=map.width/2,y=map.height/2
            const initial=map.contentWidth, height=map.contentHeight
            const finger=touchEvent(map)
            finger.press(0,map,x-21,y).press(1,map,x+21,y).commit()
            for(let step=1;step<=5;step++) {
                finger.move(0,map,x-21-step*13,y).move(1,map,x+21+step*13,y).commit()
                waitForRendering(map)
            }
            finger.release(0,map,x-86,y).release(1,map,x+86,y).commit()
            // In landscape a square map can grow past the top and bottom while
            // still fitting between its side margins. Pan along the overflowing axis.
            tryVerify(()=>map.enlarged && (map.contentWidth>initial+40 || map.contentHeight>height+40),1500,"Pinch must zoom the map")
            const horizontal=map.contentWidth>initial+40
            const offset=()=>horizontal ? map.contentX : map.contentY
            const before=offset(), drag=before>50 ? 65 : -65
            mouseDrag(map,x,y,horizontal ? drag : 0,horizontal ? 0 : drag,Qt.LeftButton)
            tryVerify(()=>Math.abs(offset()-before)>10,1500,"Pan the enlarged board")
            tryCompare(map,"moving",false)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-zoom-"+data.tag+".png"))
            }
            press(lens)
            tryVerify(()=>map.contentWidth<=initial+.1 && map.contentHeight<=height+.1)
            verify(fixtures.wheelWithPixels(map,120))
            tryVerify(()=>map.enlarged,900,"A precision mouse wheel can send angle and pixel distances together")
            press(lens)
            mouseWheel(map,x,y,0,120)
            // Tall maps can still fit horizontally after the first wheel step.
            tryVerify(()=>map.contentWidth>initial+5 || map.contentHeight>height+5,1500,"Mouse wheel zoom")
            press(lens)
            tryVerify(()=>map.contentWidth<=initial+.1 && map.contentHeight<=height+.1)
            if(["forest","frontier"].includes(data.game)) press(lens)
            if(data.game==="islands") verify(!pane.game.data.started)
            if(data.game==="elements") compare(pane.trap,-1)
            if(data.game==="cloud") verify(pane.game.data.line.every(k=>k===-1))
        }
        if (["forest-twelve","storm-small","convoy-narrow","funken-narrow"].includes(data.tag)) {
            const map=visualChild(pane.contentItem,"arcadeViewport_"+data.game)
            const surface=visualChild(pane.contentItem,"board_"+data.game)
            const w=view.width,h=view.height
            for(const [width,height] of [[360,360],[640,360],[844,390]]) {
                resizeGameWindow(width,height)
                verify(map.height>=surface.height/2, "Landscape controls must leave at least half the board height for play")
            }
            resizeGameWindow(w,h)
        }
        if (data.game==="frontier") {
            if(data.tag==="frontier-twelve") {
                const map=visualChild(pane.contentItem,"frontierOverview")
                for(const [w,h] of [[640,360],[1024,768],[390,760]]) {
                    resizeGameWindow(w,h)
                    verify(!map.visible || map.width<=pane.width*.25,"Rotating must not expand the minimap over the village")
                    if(w===640) {
                        const viewport=visualChild(pane.contentItem,"arcadeViewport_frontier")
                        const world=visualChild(pane.contentItem,"frontierWorld")
                        tryVerify(()=>viewport.height/(world.height*viewport.zoom/pane.game.data.map.length)>=7.3,1500,"Keep supply routes in view")
                    }
                }
            }
            const field=visualChild(pane.contentItem,"frontierWorld")
            const cell=pane.game.data.home, w=pane.game.data.w
            function tapCell(c) {
                mouseClick(field,(c%w+.5)*field.width/w,(Math.floor(c/w)+.5)*field.height/pane.game.data.map.length)
            }
            function captureVillage(section) {
                if(!imageDirectory.length)return
                verify(waitForPolish(view))
                // The command canvases are created when the selection changes.
                verify(waitForFrame(view.contentItem))
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/frontier-"+section+"-"+data.tag+".png"))
            }
            function resourcePositions() {
                verify(waitForPolish(view))
                return [0,1,2].map(i=>visualChild(pane.contentItem,"frontierResource_"+i).mapToItem(view.contentItem,0,0).x)
            }
            const hudBefore=resourcePositions()
            const rider=pane.game.data.units.find(u=>u[1]===0 && u[2]===2)
            const token=visualChild(pane.contentItem,"frontier_unit_"+rider[0])
            verify(visualChild(token,"selfMark")?.visible)
            verify(!visualChild(token,"playerDot")?.visible,"A healthy local rider needs only one owner marker")
            const hit=token.mapToItem(view.contentItem,0,0,token.width,token.height)
            if (data.narrow && view.width>=360 && view.height>=525)
                verify(hit.width>=36 && hit.height>=36,"The starting rider must be tappable without zooming")
            mouseClick(token)
            tryVerify(()=>!!visualChild(pane.contentItem,"frontier_group_2"))
            tapCell(cell-w*2+2)
            tryVerify(()=>pane.game.data.units.some(u=>u[0]===rider[0] && u[6]===cell-w*2+2))
            tapCell(cell+2)
            captureVillage("build")
            const castle=visualChild(field,"frontier_site_"+cell)
            verify(castle && castle.visible)
            press(visualChild(pane.contentItem,"frontier_build_1"))
            tryVerify(()=>pane.game.data.sites.some(b=>b[0]===cell+2 && b[2]===1))
            tryVerify(()=>!!visualChild(field,"frontier_site_"+(cell+2))?.visible)
            verify(castle && castle===visualChild(field,"frontier_site_"+cell),
                   "Building a barracks must not destroy the existing castle and its avatar")
            tapCell(cell)
            press(visualChild(pane.contentItem,"frontier_research"))
            tryVerify(()=>pane.game.data.sites.some(b=>b[0]===cell && b[4]===3))
            compare(resourcePositions(),hudBefore,"Spending resources must not move the HUD")
            press(visualChild(pane.contentItem,"frontier_army"))
            press(visualChild(pane.contentItem,"frontier_group_2"))
            // The seeded river can run right behind the barracks.
            const ground=pane.game.data.map.join("")
            const march=[cell+3,cell-2,cell-2-w,cell+2+w].find(c=>ground[c]==="G")
            verify(march!==undefined,"A knight needs an open destination near the castle")
            tapCell(march)
            tryVerify(()=>pane.game.data.units.some(u=>u[1]===0 && u[2]===2 && u[6]===march))
            const expand=!data.narrow || data.seats===8
            // A bend can also cover the south-west mill site. Select visible land
            // away from the marching knight, the rally point and the wall test.
            const stable=[cell-2-2*w,cell-1-2*w,cell-2-w].find(c=>ground[c]==="G" && c!==march)
            const mill=[cell-2+w,cell+2+w,cell-1+w,cell+1+w].find(c=>ground[c]==="G" && c!==march)
            if(expand) {
                verify(stable!==undefined && mill!==undefined,"The starting village needs two open building sites")
                for(const [target,kind] of [[stable,2],[mill,3]]) {
                    tapCell(target)
                    if(data.narrow && kind===3) press(visualChild(pane.contentItem,"frontier_more"))
                    press(visualChild(pane.contentItem,"frontier_build_"+kind))
                    tryVerify(()=>pane.game.data.sites.some(b=>b[0]===target && b[2]===kind))
                }
            }
            tryVerify(()=>pane.game.data.tech===1,12000)
            const choices=pane.game.data.offer
            compare(choices.length,2)
            press(visualChild(pane.contentItem,"frontier_draft"))
            captureVillage("specialize")
            for (const kind of choices) {
                const specialization=visualChild(pane.contentItem,"frontier_specialize_"+kind)
                const effect=visualChild(specialization,"orderHint")
                tryVerify(()=>effect.visible && effect.width>0 && !effect.truncated,1500,"The specialization bonus must fit on screen")
            }
            press(visualChild(pane.contentItem,"frontier_specialize_"+choices[0]))
            tryVerify(()=>pane.game.data.specialists===(1<<choices[0]) && !pane.game.data.offer)
            if(expand) {
                tryVerify(()=>pane.game.data.cap===13)
                tryVerify(()=>pane.game.data.sites.some(b=>b[0]===stable && b[4]===0))
            }
            if(imageDirectory.length) wait(660)
            tapCell(cell+2)
            const train=visualChild(pane.contentItem,"frontier_train_1")
            const research=visualChild(pane.contentItem,"frontier_research")
            verify(train.visible && train.enabled && research.visible && research.enabled)
            captureVillage("barracks")
            press(train)
            tryVerify(()=>pane.game.data.pop===7)
            const queue=visualChild(field,"frontierClock_"+(cell+2))
            verify(queue?.visible && /^\d+/.test(queue.text),"The training time does not rely on a symbol font")
            if(!data.narrow) {
                const orders=()=>pane.game.data.sites.find(b=>b[0]===cell+2)?.[6] || []
                tryVerify(()=>orders()[1]===1,1500,"Training stays visible in the selected barracks")
                tryVerify(()=>!!visualChild(pane.contentItem,"frontierJob_person1")?.visible,1200,
                          "The active order is visible above the selected barracks")
                press(visualChild(pane.contentItem,"frontier_train_1"))
                tryVerify(()=>orders().length===3)
                press(visualChild(pane.contentItem,"frontier_rally"))
                tapCell(cell+w)
                tryVerify(()=>orders()[0]===cell+w)
                captureVillage("rally")
                press(visualChild(pane.contentItem,"frontier_cancel"))
                tryVerify(()=>orders().length===2 && pane.game.data.pop===7)
            }
            press(visualChild(pane.contentItem,"frontier_back"))
            const army=visualChild(pane.contentItem,"frontier_army")
            compare(visualChild(army,"orderHint").text,"× 2","Reserved population is not a deployed unit")
            captureVillage("village")
            if(data.tag==="frontier-narrow") {
                tapCell(cell-2)
                const more=visualChild(pane.contentItem,"frontier_more")
                press(more)
                press(more)
                verify(!visualChild(pane.contentItem,"frontier_build_8").enabled)
                captureVillage("workshop")
                press(more)
                press(more)
                captureVillage("craft")
                press(visualChild(pane.contentItem,"frontier_build_5"))
                tryVerify(()=>pane.game.data.sites.some(b=>b[0]===cell-2 && b[2]===5 && !b[4]) &&
                              pane.game.data.sites.some(b=>b[0]===cell+2 && !b[4]),8000)
                tapCell(cell+2)
                const archer=visualChild(pane.contentItem,"frontier_train_3")
                verify(archer.visible && archer.enabled)
                captureVillage("archery")
                press(archer)
                tryVerify(()=>pane.game.data.units.some(u=>u[1]===0 && u[2]===3),8000)
                captureVillage("archers")
                press(visualChild(pane.contentItem,"frontier_back"))
            }
            if(!data.narrow) {
                // Scout via the minimap, pan to the crossing, then return to the same village.
                const mini=visualChild(pane.contentItem,"frontierOverview")
                verify(mini.visible)
                function miniTap(dest) {
                    const x=3+(dest%w+.5)*(mini.width-6)/w
                    const y=3+(Math.floor(dest/w)+.5)*(mini.height-6)/pane.game.data.map.length
                    mouseClick(mini,x,y)
                }
                const lake=pane.game.data.map.join("").indexOf("W")
                verify(lake>=0)
                miniTap(lake)
                captureVillage("lake")
                press(army)
                press(visualChild(pane.contentItem,"frontier_group_2"))
                // The clearing may be guarded. Verify exact arrival on friendly ground first.
                const terrain=pane.game.data.map.join("")
                const rally=[cell+4-w*2,cell+3-w*2,cell-3-w*2].find(c=>terrain[c]==="G")
                verify(rally!==undefined,"There must be an open rally tile beside the village")
                miniTap(rally)
                tryVerify(()=>pane.game.data.units.some(u=>u[0]===rider[0] && u[6]===rally))
                miniTap(rally)
                tryVerify(()=>pane.game.data.units.some(u=>u[0]===rider[0] && u[6]===-1 && u[3]===10*(rally%w) &&
                                              u[4]===10*Math.floor(rally/w)),5000)
            }
            if (!data.narrow || data.tag==="frontier-narrow") {
                press(visualChild(pane.contentItem,"frontier_army"))
                press(visualChild(pane.contentItem,"frontier_group_2"))
                press(visualChild(pane.contentItem,"frontier_statue"))
                const monument=pane.game.data.monument[0]
                tryVerify(()=>pane.game.data.units.some(u=>u[0]===rider[0] && (u[6]===monument ||
                            (u[6]>=0 && Math.hypot(u[6]%w-monument%w, Math.floor(u[6]/w)-Math.floor(monument/w))<=2))))
                const ring=visualChild(pane.contentItem,"frontierCapture")
                verify(!!ring && ring.visible)
                verify(ring.first>=0 && ring.second>=0 && ring.first+ring.second<=1.001)
                const circle=ring.mapToItem(view.contentItem,0,0,ring.width,ring.height)
                verify(circle.width>60 && circle.height>50,"The projected capture zone must remain visible")
                captureVillage("statue")
                tryVerify(()=>pane.game.data.map.join("")[monument]==="G",12000)
                captureVillage("clearing")
                if(imageDirectory.length) {
                    wait(2400)
                    press(visualChild(pane.contentItem,"frontier_statue"))
                    captureVillage("crossing")
                }
                press(visualChild(pane.contentItem,"frontier_castle"))
                tryVerify(()=>!!visualChild(pane.contentItem,"frontier_research"))
                captureVillage("return")
                if(data.tag==="frontier-narrow") {
                    tapCell(cell-w)
                    const more=visualChild(pane.contentItem,"frontier_more")
                    press(more)
                    press(more)
                    press(visualChild(pane.contentItem,"frontier_build_10"))
                    tryVerify(()=>!!visualChild(pane.contentItem,"frontier_wall"))
                    const tileWidth=field.width/w, tileHeight=field.height/pane.game.data.map.length
                    mouseDrag(field,(cell%w+.5)*tileWidth,(Math.floor(cell/w)-.5)*tileHeight,tileWidth,0,Qt.LeftButton,Qt.NoModifier,200)
                    tryVerify(()=>pane.game.data.sites.filter(b=>b[1]===0 && b[2]===10).length===2)
                    const mine=pane.game.data.haul[1]
                    tapCell(mine)
                    tryVerify(()=>!!visualChild(pane.contentItem,"frontier_divert"))
                    captureVillage("supply")
                    press(visualChild(pane.contentItem,"frontier_divert"))
                    tryVerify(()=>pane.game.data.haul[1]!==mine)
                    press(visualChild(pane.contentItem,"frontier_army"))
                    press(visualChild(pane.contentItem,"frontier_group_1"))
                    press(visualChild(pane.contentItem,"frontier_guard"))
                    tapCell(cell+w)
                    tryVerify(()=>pane.game.data.guard?.length>0)
                    if(imageDirectory.length) {
                        tryVerify(()=>pane.game.data.sites.every(b=>b[1]!==0 || b[2]!==10 || b[4]===0),6000)
                        captureVillage("defence")
                    }
                }
            }
        }
        if (data.game==="storm") {
            const field = visualChild(pane.contentItem,"stormField")
            const card = visualChild(pane.contentItem,"stormCard_1")
            compare(pane.game.data.power,600)
            compare(pane.game.data.units.length,0,"Camera gestures must never deploy units")
            verify(field.width>0 && field.height>0)
            for(let i=0;i<2;++i)
                compare(visualChild(field,"stormLink_"+i).visible,!!(pane.game.data.links & (1<<i)))
            const gates=[0,1,2].map(n=>visualChild(field,"stormGate_"+n))
            verify(gates.every(g=>g && g.visible),"Each approach shows its direction")
            const crossing=pane.game.data.crossing
            verify(gates[crossing].mapToItem(field,0,0).x>gates[crossing+1].mapToItem(field,0,0).x)
            const lane=gates[crossing]
            const pos = lane.mapToItem(card,lane.width/2,lane.height/2)
            mouseDrag(card,card.width/2,card.height/2,pos.x-card.width/2,pos.y-card.height/2,Qt.LeftButton)
            tryVerify(()=>pane.game.data.units.length>0)
            compare(pane.game.data.units[0].slice(1,4).join(","),"0,"+crossing+",1")
            press(visualChild(pane.contentItem,"stormCard_0"))
            mouseClick(visualChild(field,"stormLane_"+(crossing+1)))
            tryVerify(()=>pane.game.data.units.some(u=>u[1]===0 && u[2]===crossing+1 && u[3]===0))
            tryVerify(()=>!visualChild(pane.contentItem,"stormCard_2").enabled)
            if (data.tag==="storm-eight") {
                compare(pane.players.length,8)
                for(let i=0;i<8;i++)verify(visualChild(pane.contentItem,"arcadeAvatar_"+i).visible)
                const own=visualChild(field,"strategyUnit_0")
                verify(!!own && own.visible && own.selected)
                verify(visualChild(own,"localMarker").visible)
                verify(visualChild(field,"stormTerrain_"+crossing).visible)
            }
            // The first push may be contested. A bridge scores only after
            // uninterrupted control, so allow a counterattack to resolve.
            tryVerify(()=>pane.game.data.points.some(v=>v>0),20000,"A controlled bridge scores its first point")
            for(const team of [0,1]) {
                const gain=visualChild(pane.contentItem,"stormGain_"+team)
                verify(gain && gain.visible===(pane.game.data.points[team]>0),"Only the scoring side gets a gain")
            }
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-playing-"+data.tag+".png"))
            }
        }
        if (data.game==="echo") {
            function verifyTurn(seat) {
                const objective=visualChild(pane.contentItem,"echoGoal")
                verify(objective && objective.visible && !objective.truncated,"The expedition goal must fit next to the supplies")
                verify(objective.text.includes(pane.game.data.clues.length+"/3"))
                for(let i=0;i<pane.game.players.length;i++) {
                    const arrow=visualChild(pane.contentItem,"echoTurn_"+i)
                    verify(!!arrow,"Each explorer needs a turn marker")
                    compare(arrow.visible,i===seat)
                    if(i===seat) {
                        const avatar=visualChild(pane.contentItem,"arcadeAvatar_"+seat)
                        verify(avatar.Accessible.description.length>0)
                        const pos=arrow.mapToItem(avatar,arrow.width/2,arrow.height/2)
                        verify(Math.abs(pos.x-avatar.width/2)<1 && (pos.y<0 || pos.y>avatar.height))
                    }
                }
            }
            verifyTurn(0)
            if (data.tag==="echo-small") {
                const w=view.width,h=view.height
                const field=visualChild(pane.contentItem,"board_echo")
                for(const [width,height] of [[640,360],[360,360],[844,390]]) {
                    resizeGameWindow(width,height)
                    const rect=name=>{
                        const item=visualChild(field,name)
                        return item.mapToItem(field,Qt.rect(0,0,item.width,item.height))
                    }
                    verify(rect("echoHome").bottom<=field.height,"The way home must stay on the board")
                    const sites=[0,1,2,3].map(n=>rect("echoSite_"+n))
                    for(const [i,t] of sites.entries()) {
                        verify(t.top>=0 && t.left>=0 && t.right<=field.width && t.bottom<=field.height)
                        verify(sites.slice(i+1).every(b=>separateTargets(t,b)),
                               "All four destinations must be selectable")
                    }
                }
                resizeGameWindow(w,h)
            }
            for(let i=0;i<4;i++) {
                const role = visualChild(pane.contentItem,"echoRole_"+i)
                verify(role.visible && role.width>=45 && role.height>=36,"Each role is a readable, usable button")
            }
            const pins=[0,1,2,3].map(n=>visualChild(pane.contentItem,"echoSite_"+n))
            verify(pins.every(p=>p && p.visible))
            press(visualChild(pane.contentItem,"echoRole_0"))
            const warning=visualChild(pane.contentItem,"echoThreat")
            verify(warning && warning.visible,"Light marks the threatened site even with ambient motion off")
            const end=Qt.point(warning.x,warning.y)
            press(visualChild(pane.contentItem,"echoRole_1"))
            verify(pins[0].Accessible.name.includes("↪"))
            verify(warning.x!==end.x || warning.y!==end.y,"Diversion moves the light off the threatened site")
            press(visualChild(pane.contentItem,"echoRole_0"))
            compare(Qt.point(warning.x,warning.y),end)
            for(const pin of pins) {
                verify(pin.height>=36)
                for(const other of pins) if(pin!==other) {
                    const p=pin.mapToItem(other,0,0)
                    verify(p.x>=other.width || p.x+pin.width<=0 || p.y>=other.height || p.y+pin.height<=0,
                            "Expedition destinations must not cover each other")
                }
            }
            press(visualChild(pane.contentItem,"echoSite_0"))
            tryVerify(()=>pane.game.data.clues.length===1)
            compare(pane.game.data.turn,1)
            verifyTurn(1)
            if(imageDirectory.length) {
                wait(750)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-playing-"+data.tag+".png"))
            }
            tryVerify(()=>pane.game.data.turn===0,6000)
            verifyTurn(0)
        }
        if (data.game === "cloud") {
            for(const i of [0,1,4,5]) {
                const slot=visualChild(pane.contentItem,"cloudSlot_"+i)
                mouseClick(slot)
                const kind=i===0 && data.narrow ? 2 : i%3
                const option=visualChild(pane.contentItem,"cloudKind_"+kind)
                tryVerify(()=>option.visible)
                if(i===5 && imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/arcade-deploy-"+data.tag+".png"))
                }
                mouseClick(option)
                tryVerify(()=>pane.game.data.line[i]===kind)
                if(i===1 && data.narrow)verify(visualChild(pane.contentItem,"cloudCover_1")?.visible,"Giant shows cover before launch")
            }
            verify(!visualChild(pane.contentItem,"cloudReady"))
            tryVerify(()=>pane.game.data.fighting)
            if(data.tag==="cloud-narrow") {
                const unit=i=>visualChild(pane.contentItem,"strategyUnit_"+i)
                tryVerify(()=>unit(0)?.visible && unit(1)?.visible)
                compare(unit(0).course,Qt.point(0,-1))
                compare(unit(1).course,Qt.point(0,1))
                // The first two local fighters march down the same lane.
                const front=unit(0), pair=front.parent.parent.children
                    .map(s=>s.children?.find(c=>c.objectName==="strategyUnit_0"))
                    .filter(u=>u?.visible)
                compare(pair.length,4)
                verify(pair[2].parent.x-front.parent.x>front.width,
                       "Each lane starts in place without flying across from the other lane")
                tryVerify(()=>Math.hypot(front.parent.x-pair[1].parent.x,front.parent.y-pair[1].parent.y)>=front.width*.70,
                          800,"Keep the second fighter clear of the first on a phone")
            }
            if(data.tag==="cloud") {
                systemAppearance.reducedMotion=true
                try {
                    const fighter=visualChild(pane.contentItem,"strategyUnit_0")
                    const sprite=fighter.children.find(child=>child instanceof ArcadeFigure), poses=new Set()
                    verify(!!sprite)
                    tryVerify(()=>{
                        if(fighter.moving) poses.add(sprite.frame)
                        return poses.size>=3
                    },1700,"Cloudwatch walks through at least three poses during the advance")
                } finally {systemAppearance.reducedMotion=false}
            }
            if(data.tag==="cloud-sixteen" || data.tag==="cloud") {
                const unit=i=>visualChild(pane.contentItem,"strategyUnit_"+i)
                const avatar=i=>visualChild(pane.contentItem,"arcadeAvatar_"+i)
                tryVerify(()=>[0,1,2].every(i=>unit(i)?.visible))
                if (data.tag==="cloud-sixteen") {
                    const arena=visualChild(pane.contentItem,"arcadeViewport_cloud")
                    verify(unit(0).width>=Math.min(arena.width,arena.height)/20,
                           "An eight-player line should still show the fighters at overview scale")
                }
                const board=visualChild(pane.contentItem,"arcadeViewport_cloud")
                if(board.height>board.width) {
                    compare(unit(0).course,Qt.point(0,-1))
                    compare(unit(1).course,Qt.point(0,1))
                } else verify(!unit(0).mirrored && unit(1).mirrored)
                compare(unit(0).ink,unit(2).ink)
                verify(unit(0).ink!==unit(1).ink)
                verify(visualChild(unit(0),"localMarker").visible)
                verify(!visualChild(unit(2),"localMarker").visible)
                const dot=visualChild(unit(2),"playerDot")
                if(data.seats===16) {
                    // The full-width desktop field may already resolve personal colours.
                    resizeGameWindow(924,506)
                    tryVerify(()=>!!dot && !dot.visible)
                    const camera=visualChild(pane.contentItem,"arcadeViewport_cloud")
                    // Exercise detail changes in motion, after the formation leaves the castle.
                    tryVerify(()=>pane.game.data.units.some(u=>u[0]===2 && u[3]>=200))
                    const point=unit(2).mapToItem(camera,unit(2).width/2,unit(2).height/2)
                    mouseWheel(camera,point.x,point.y,0,360)
                    tryVerify(()=>dot.visible && unit(2).visible)
                    compare(dot.color,visualChild(avatar(2),"playerRing_2").border.color)
                    if(imageDirectory.length) {
                        verify(waitForFrame(view.contentItem))
                        verify(fixtures.saveWindow(view,imageDirectory+"/cloud-detail.png"))
                    }
                    mouseWheel(camera,point.x,point.y,0,-360)
                    tryVerify(()=>!dot.visible)
                } else {
                    verify(dot && dot.visible)
                    compare(dot.color,visualChild(avatar(2),"playerRing_2").border.color)
                }
                mouseMove(avatar(2),avatar(2).width/2,avatar(2).height/2)
                tryVerify(()=>unit(2).opacity>unit(0).opacity)
                if(imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/cloud-focus-"+data.tag+".png"))
                }
                mouseMove(view.contentItem,4,4)
                tryCompare(unit(0),"opacity",1)
                const finger=touchEvent(avatar(0))
                finger.press(0,avatar(0)).commit()
                finger.release(0,avatar(0)).commit()
                tryVerify(()=>unit(0).opacity>unit(2).opacity)
                tryCompare(unit(2),"opacity",1,2700)
            }
            if(imageDirectory.length) {
                wait(1150)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-wave-"+data.tag+".png"))
            }
            verify(visualChild(pane.contentItem,"cloudHealth_0").visible)
            if (data.tag==="cloud-narrow") {
                tryVerify(()=>!!visualChild(pane.contentItem,"cloudMelee")?.visible,12000,
                          "Foxes and giants land a contact blow without a projectile")
                const hit=visualChild(pane.contentItem,"cloudMelee")
                verify(hit.parent.u[2]===1 || hit.parent.u[2]===2)
                verify(!visualChild(hit.parent,"cloudProjectile"))
            }
            tryVerify(()=>pane.game.data.units.length<pane.game.capacity*4 || pane.game.data.wave>1,14000)
            if (data.tag==="cloud-narrow" && pane.game.data.fighting && !systemAppearance.reducedMotion) {
                tryVerify(()=>!!visualChild(pane.contentItem,"cloudDeparture")?.visible,1200,
                          "The last visible pose fades where the fighter left the formation")
                if (imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/cloud-impact.png"))
                }
            }
        }
        if(data.game==="forest") {
            const map=visualChild(pane.contentItem,"forestCellPicker")
            const viewport=visualChild(pane.contentItem,"arcadeViewport_forest")
            const overview=visualChild(pane.contentItem,"arcadeZoom")
            verify(viewport && overview, "A pannable map needs a way to see the whole battlefield")
            verify(waitForPolish(view))
            const state=pane.game.data
            const side=state.width
            compare(side,state.height)
            compare(state.lives.length,data.groups || 2)
            compare(state.paths.length,state.teams*2)
            const entrance=state.paths[0][0]
            const rotated=state.teams<=2 && viewport.height>viewport.width
            function cellX(i) { return ((rotated ? Math.floor(i/side) : i%side)+.5)*map.width/side }
            function cellY(i) { return ((rotated ? side-1-i%side : Math.floor(i/side))+.5)*map.height/side }
            const entryPoint=map.mapToItem(viewport,cellX(entrance),cellY(entrance))
            verify(viewport.contains(entryPoint),"The opening camera shows the first enemy approach on the player's side")
            if(viewport.width>=640 && Math.min(viewport.width,viewport.height)/side>=16)
                verify(!viewport.enlarged,"At desktop size the opening view should include the outer bends")
            if(viewport.width<640)
                verify(viewport.enlarged,"Mobile starts close enough to aim at the opening gate")
            const star=visualChild(pane.contentItem,"forestStar")
            verify(star && star.visible)
            for(const path of state.paths) compare(path[path.length-1], Math.floor(side*side/2))
            function tap(x,y) {
                const finger=touchEvent(map)
                finger.press(0,map,x,y).commit()
                finger.release(0,map,x,y).commit()
            }
            function buildMenu() {
                const option=visualChild(pane.contentItem,"forestBuild_frost")
                return !!option && option.visible
            }
            if (data.narrow && Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
                verify(map.width>viewport.width)
                const x=viewport.contentX, start=viewport.width*.5, y=viewport.height*.5
                const dx=x>viewport.width/3 ? 1 : -1
                const finger=touchEvent(viewport)
                finger.press(0,viewport,start,y).commit()
                for(let i=1;i<=5;++i) {
                    finger.move(0,viewport,start+dx*i*20,y).commit()
                    waitForRendering(viewport)
                }
                finger.release(0,viewport,start+dx*100,y).commit()
                tryVerify(()=>Math.abs(viewport.contentX-x)>20)
                tryCompare(viewport,"moving",false)
                verify(!buildMenu(),"Dragging the forest must not open the build menu")
                compare(pane.game.data.towers.filter(t=>t.owner===0).length,0)
            }
            if (data.groups && !data.narrow && viewport.contentHeight>viewport.height+100) {
                const before=viewport.contentY
                mouseDrag(viewport,viewport.width/2,viewport.height/2,0,-80,Qt.LeftButton)
                tryVerify(()=>viewport.contentY>before+20)
                tryCompare(viewport,"moving",false)
                verify(!buildMenu())
            }
            // The pan can end in a rival's territory. Return to our gate before building.
            if(viewport.enlarged)press(overview)
            tryVerify(()=>!viewport.enlarged)
            press(overview)
            tryVerify(()=>viewport.enlarged)
            const origin=map.mapFromItem(viewport,0,0)
            const tile=map.width/side
            const cell=roadCells(state).findIndex((road,i)=>{
                const x=cellX(i)-origin.x, y=cellY(i)-origin.y
                return !road && x>4 && y>4 && x<viewport.width-4 && y<viewport.height-4 &&
                    Math.abs(cellX(i)-cellX(entrance))<=3*tile && Math.abs(cellY(i)-cellY(entrance))<=3*tile &&
                    !pane.game.data.towers.some(t=>t.cell===i)
            })
            verify(cell>=0)
            function pickCell() { tap(cellX(cell),cellY(cell)) }
            pickCell()
            tryVerify(buildMenu)
            const option=visualChild(pane.contentItem,"forestBuild_frost")
            const wind=visualChild(pane.contentItem,"forestBuild_wind")
            verify(wind && wind.visible)
            if (data.narrow) verify(wind.Accessible.name.includes("Luft"))
            const pos=option.mapToItem(viewport,0,0)
            verify(pos.x>=0 && pos.x+option.width<=viewport.width && pos.y>=0 && pos.y+option.height<=viewport.height)
            if (imageDirectory.length) {
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-build-"+data.tag+".png"))
            }
            const windTest=data.groups===4
            const blueprint=windTest ? wind : option
            const range=visualChild(pane.contentItem,"forestRange")
            mousePress(blueprint)
            tryVerify(()=>!!range?.visible && range.width>tile,900,"Preview the actual tower range before spending gold")
            const path=visualChild(range,"forestCoveredPath")
            verify(!!path?.visible,"The selected range marks the actual path")
            const diameter=range.width
            verify(!pane.game.data.towers.some(t=>t.cell===cell))
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/forest-range-"+data.tag+".png"))
            }
            mouseRelease(blueprint)
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===cell && t.kind===(windTest ? "wind" : "frost")))
            const built=pane.game.data.towers.find(t=>t.cell===cell)
            fuzzyCompare(diameter,tile*built.range/5,.1,"Preview and host must agree")
            tryVerify(()=>!!visualChild(pane.contentItem,"forestTower_"+cell))
            verify(visualChild(pane.contentItem,"forestOwner_"+cell)?.visible)
            verify(!visualChild(pane.contentItem,"forestHealth_"+cell)?.visible,"Full-health towers need no HP bar")
            pickCell()
            press(visualChild(pane.contentItem,"forestUpgrade"))
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===cell && t.level===2))
            press(visualChild(pane.contentItem,"forestSell"))
            tryVerify(()=>!pane.game.data.towers.some(t=>t.cell===cell))
            tryVerify(()=>!visualChild(pane.contentItem,"forestTower_"+cell),1000,"A sold tower must disappear without waiting for the next wave")
            const wave=visualChild(pane.contentItem,"forestPreparation")
            const hud=visualChild(pane.contentItem,"board_forest")
            const preparation=wave.mapToItem(hud,Qt.rect(0,0,wave.width,wave.height))
            verify(preparation.left>=0 && preparation.right<=hud.width+.5 && preparation.top>=0 && preparation.bottom<=hud.height+.5,
                   "The preparation counter fits the whole HUD, including the space above the card column")
            if (overview.visible) press(overview)
            tryVerify(()=>map.width<=viewport.width+.01 && map.height<=viewport.height+.01)
            verify(waitForPolish(view))
            for(let team=0;team<state.teams;++team) {
                const bar=visualChild(pane.contentItem,"crystalHealth_"+team)
                verify(bar && bar.visible && bar.width>15,"All teams have a health bar")
                const pos=bar.mapToItem(view.contentItem,0,0)
                verify(pos.x>=0 && pos.y>=0 && pos.x+bar.width<=view.width && pos.y+bar.height<=view.height)
                compare(bar.value,state.lives[team])
            }
            const mid=star.mapToItem(map,star.width/2,star.height/2)
            fuzzyCompare(mid.x,map.width/2,.01)
            fuzzyCompare(mid.y,map.height/2,.01)
            tap(map.width/2,map.height/2)
            verify(!buildMenu(), "The central crossing is part of every road")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-map-"+data.tag+".png"))
            }
            if (overview.visible) {
                press(overview)
                tryVerify(()=>map.width>viewport.width || map.height>viewport.height)
                verify(waitForFrame(view.contentItem))
            }
            // The sold site at the gate is visible again after returning from the overview.
            pickCell()
            tryVerify(buildMenu)
            if (imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-choose-"+data.tag+".png"))
            }
            press(visualChild(pane.contentItem,"forestBuild_fire"))
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===cell && t.kind==="fire"))
            press(visualChild(pane.contentItem,"forestCard_0"))
            tryVerify(()=>pane.game.data.mobs.length>0)
            if (imageDirectory.length) tryVerify(()=>pane.game.data.mobs.length>=pane.game.teams)
            press(visualChild(pane.contentItem,"forestIce"))
            tryVerify(()=>pane.game.data.skill[0]>0)
            if (imageDirectory.length) {
                wait(225)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-wave-"+data.tag+".png"))
            }
            if(data.tag==="forest-twelve") {
                const warnings=()=>[0,1,2,3].filter(i=>visualChild(pane.contentItem,"forestContact_"+i)?.visible)
                if(viewport.enlarged) press(overview)
                tryVerify(()=>!viewport.enlarged && warnings().length===0,1500,"The full map needs no offscreen pointers")
                mouseWheel(viewport,viewport.width/2,viewport.height/2,0,840)
                tryVerify(()=>warnings().length>0,2000,"The cropped battlefield indicates approaching groups")
                if(imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/forest-contacts.png"))
                }
                press(overview)
                tryVerify(()=>warnings().length===0)
            }
        }
        if(data.game==="islands") {
            const harbours=pane.game.data.ports.map((p,i)=>visualChild(pane.contentItem,"port_"+i))
            const harbourGap=(a,b)=>Math.hypot(a.x+a.width/2-b.x-b.width/2,a.y+a.height/2-b.y-b.height/2)
            for (let i=0;i<harbours.length;++i) {
                const a=harbours[i]
                const nearest=Math.min(...harbours.filter(b=>a!==b).map(b=>harbourGap(a,b)))
                verify(a.width>=Math.min(44,nearest*.85),"An isolated harbour must not shrink because of another pair")
                for (const b of harbours.slice(i+1))
                    verify(harbourGap(a,b)>=(a.width+b.width)/2,
                           a.objectName+" and "+b.objectName+" need separate hit areas")
            }
            if (data.narrow) {
                const map=visualChild(pane.contentItem,"arcadeViewport_islands")
                const port=visualChild(pane.contentItem,"port_0")
                const target=visualChild(pane.contentItem,"port_1")
                mouseWheel(map,map.width/2,map.height/2,0,120)
                tryVerify(()=>map.contentWidth>map.width)
                const from=port.mapToItem(map,port.width/2,port.height/2)
                const to=target.mapToItem(map,target.width/2,target.height/2)
                mouseDrag(map,from.x,from.y,to.x-from.x,to.y-from.y,Qt.LeftButton)
                tryVerify(()=>pane.game.data.ports[0][4].includes(1),2000,"Drag a route on a zoomed map")
                press(visualChild(pane.contentItem,"arcadeZoom"))
            } else mouseClick(visualChild(pane.contentItem,"port_1"))
            tryVerify(()=>pane.game.data.started)
            tryVerify(()=>pane.game.data.ships.length>0)
            if(imageDirectory.length) {
                wait(550)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-ships-"+data.tag+".png"))
            }
        }
        if (data.game==="neon") {
            const radar=visualChild(pane.contentItem,"neonRadar")
            verify(radar && radar.visible)
            verify(visualChild(pane.contentItem,"neonReticle")?.visible)
            const watch=visualChild(pane.contentItem,"neonSpectate")
            verify(watch && !watch.visible,"While alive, only the player controls are available")
            const smallRadar=radar.width
            mouseClick(radar)
            tryVerify(()=>radar.width>smallRadar+12)
            const vitals=visualChild(pane.contentItem,"neonVitals")
            verify(radar.x+radar.width<=vitals.x || radar.y>=vitals.y+vitals.height,"Zoom leaves health and ammo visible")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/radar-"+data.tag+".png"))
            }
            compare(pane.game.data.pilots[0][11],0,"Checking the map must not fire ammunition")
            mouseClick(radar)
            tryCompare(radar,"width",smallRadar)
            mouseClick(visualChild(pane.contentItem,"neonField"))
            tryVerify(()=>pane.game.data.pilots[0][11]===1)
            const beam=visualChild(pane.contentItem,"neonDischarge")
            verify(beam && beam.visible,"Firing lights up the muzzle")
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/pulse-"+data.tag+".png"))
            tryVerify(()=>!beam.visible)
            const field=visualChild(pane.contentItem,"neonField")
            const portraits=field.parent.children.filter(c=>c.visible && c.objectName.startsWith("arcadeAvatar_"))
            for(const [i,p] of portraits.entries())
                verify(portraits.slice(i+1).every(q=>Math.abs(p.x-q.x)>=p.width || Math.abs(p.y-q.y)>=p.height),
                       "Only the nearest portrait should appear when pilots line up")
            compare(pane.game.data.pilots[0][11],1,"A pulse must not repeat when its animation ends")
        }
        if (data.game==="relic") {
            const n=pane.game.capacity
            for(let s=0;s<n;++s)
                verify(visualChild(pane.contentItem,"arcadeAvatar_"+s).visible)
            for(let i=0;i<pane.game.teams;++i) {
                const label=visualChild(pane.contentItem,"relicTeamScore_"+i)
                verify(label?.visible && !label.truncated && label.contentWidth<=label.parent.width-2 &&
                       label.x>=1 && label.x+label.width<=label.parent.width-1,
                       "Team mana and attack symbols must fit between both portraits")
            }
            // Exercise the objective as a one- or two-step destination whenever
            // a starting scout faces it. The relic must not hide the price.
            const stone=pane.game.data.stone
            const scout=n===2 ? Math.floor((stone%7)/2) : 0
            const pos=pane.game.data.units[scout][0]
            const dst=pos-(n===2 ? 7 : 9)
            if(n>2) {
                const mate=pane.game.data.units[3*n/2][0]
                verify(!visualChild(pane.contentItem,"relicTile_"+mate).enabled)
            }
            const goal=visualChild(pane.contentItem,"relicGoal")
            verify(goal && goal.visible && goal.Accessible.name.length>0)
            const tile=visualChild(pane.contentItem,"relicTile_"+pos)
            const target=visualChild(pane.contentItem,"relicTile_"+dst)
            const before=target.mapToItem(pane.contentItem,0,0)
            const piece=visualChild(pane.contentItem,"relicPiece_"+scout)
            compare(piece.mapToItem(tile,0,0),Qt.point(0,0),"Zoom must not detach a piece from its tile")
            mouseClick(tile)
            tryVerify(()=>target.enabled)
            verify(visualChild(target,"relicStep_1")?.visible,"One free step has a footprint")
            verify(target.Accessible.name.length>0, "A highlighted move needs a spoken label")
            const gameData = pane.game.data
            const baseKind = gameData.units[scout][1]
            const same = visualChild(pane.contentItem, "relicElement_" + baseKind)
            verify(same && same.visible && !same.enabled, "Never spend mana on an unchanged element")
            const swap = visualChild(pane.contentItem, "relicElement_" + ((baseKind+1)%3))
            const card = gameData.cards[0] ?? -1
            if (n>2) {
                const future = visualChild(pane.contentItem,"relicNextCard")
                verify(future?.visible)
                compare(future.card,gameData.cards[1])
            }
            const far = visualChild(pane.contentItem,"relicTile_"+(pos-(n===2?14:18)))
            const payment = tile => visualChild(pane.contentItem, "relicPrice_"+tile.index)
            verify(!payment(target)?.visible)
            verify(far.enabled)
            if (card === 0) verify(!payment(far)?.visible)
            else compare(payment(far)?.amount,1)
            press(swap)
            tryVerify(()=>!!payment(target)?.visible)
            compare(payment(target).amount,card===1?1:2)
            compare(far.enabled,card===0 || card===1,"Transformation and movement draw on the same mana")
            if (far.enabled) compare(payment(far)?.amount,2)
            compare(target.mapToItem(pane.contentItem,0,0),before)
            if (imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/relic-mana-"+data.tag+".png"))
            }
            press(swap)
            tryVerify(()=>!payment(target)?.visible)
            verify(waitForPolish(view))
            if(n===2 && pos%7===stone%7) {
                const objective=visualChild(pane.contentItem,"relicTile_"+stone)
                const steps=visualChild(objective,"relicStep_"+((pos-stone)/7))
                verify(steps?.visible && objective.enabled,"Show movement cost on the relic itself")
                const gem=visualChild(objective,"relicGem")
                verify(gem.mapToItem(objective,0,gem.height).y<=steps.mapToItem(objective,0,0).y+1)
            }
            if(pane.width>=600) {
                const actions=visualChild(pane.contentItem,"relicOptions")
                verify(actions?.visible,"Show legal actions beside the field or in the bottom legend on tablets")
                const corner=actions.mapToItem(pane.contentItem,0,0)
                verify(corner.x>=0 && corner.x+actions.width<=pane.width && corner.y>=0 && corner.y+actions.height<=pane.height)
            }
            compare(target.mapToItem(pane.contentItem,0,0),before,"Element choice must not move the board")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-selected-"+data.tag+".png"))
            }
            const transform = data.tag==="relic-small"
            if (transform) press(swap)
            const due = payment(target)?.amount ?? 0
            const initialMana = gameData.mana[0]
            const reduced = data.tag==="relic-duel"
            if (reduced) {
                systemAppearance.reducedMotion=true
                tryCompare(Theme,"reducedMotion",true)
            }
            let landed = false, crossed = false
            function observePath() {
                if (piece.y>target.y+1 && piece.y<tile.y-1) crossed=true
            }
            function observeLanding(sound) {
                if ((sound==="game-move" || sound==="piece-core") && pane.game.data.moves===1)
                    landed = Math.abs(piece.y-target.y)<1
            }
            pane.feedbackRequested.connect(observeLanding)
            piece.yChanged.connect(observePath)
            try {
                mouseClick(target)
                tryVerify(()=>pane.game.data.moves>=1)
                compare(pane.game.data.mana[0],Math.min(3,initialMana-due+(!transform && card===2 ? 1 : 0)))
                compare(pane.game.data.units[scout][1],transform ? (baseKind+1)%3 : baseKind)
                tryCompare(piece,"x",target.x,1400)
                tryCompare(piece,"y",target.y,1400)
                tryVerify(()=>landed,1500,"The cue must belong to this landing, not the click or the next bot")
                verify(crossed,"The path still identifies the mover with decorative motion disabled")
            } finally {
                pane.feedbackRequested.disconnect(observeLanding)
                piece.yChanged.disconnect(observePath)
                if (reduced) systemAppearance.reducedMotion=false
            }
            if (data.tag==="relic") {
                tryVerify(()=>pane.game.data.moves>=n,12000)
                compare(pane.game.data.cards[0],gameData.cards[1])
            }
        }
        function verifyRoundClock() {
            tryVerify(()=>pane.game.data.phase===1 && pane.game.data.seconds<selected,5500)
            const fill=visualChild(pane.contentItem,"partyTimeFill")
            verify(fill.visible && fill.parent.width>0)
            tryVerify(()=>Math.abs(fill.width-fill.parent.width*pane.game.data.seconds/selected)<.1,
                      1500,"The remaining-time bar uses the lobby limit")
        }
        if (data.game==="word") {
            verifyRoundClock()
            const focus=visualChild(pane.contentItem,"partyFocus")
            const glyphs=visualChild(pane.contentItem,"partyGlyphs")
            verify(focus && focus.visible && focus.activeSeat===pane.game.data.turn,
                   "The active guesser is marked on the playing surface")
            verify(glyphs && glyphs.visible && glyphs.letterCount>0,"The word is the main play surface")
            verify(pane.game.data.mask.includes("_"))
            const answer=visualChild(pane.contentItem,"partyAnswer")
            verify(answer && answer.visible && answer.placeholderText.length>0)
            verify(!visualChild(pane.contentItem,"partyInstruction").visible, "The guess prompt belongs in the input only")
            if(imageDirectory.length) {
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-turn-"+data.tag+".png"))
            }
        }
        if (data.game === "loot") {
            const table=visualChild(pane.contentItem,"lootTable")
            verify(table && table.visible && table.width>0 && table.height>0, "A visible table surrounds the dragon")
            const draft=visualChild(pane.contentItem,"lootDraft")
            verify(draft && draft.visible,"Choose cards over the full table")
            for(let i=0;i<6;++i) {
                const card=visualChild(draft,"lootCard_"+i)
                const pos=card.mapToItem(draft,0,0)
                verify(card.height>card.width && pos.x>=0 && pos.y>=0 &&
                       pos.x+card.width<=draft.width+1 && pos.y+card.height<=draft.height+1,
                       "All six portrait cards fit in the draft")
            }
            const first=visualChild(draft,"lootCard_0")
            press(first)
            tryVerify(()=>first.Accessible.checked)
            const hint=visualChild(draft,"lootDraftHint")
            verify(hint && hint.visible)
            compare(hint.text,first.Accessible.description)
            if(imageDirectory.length) {
                wait(160)
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-picked-"+data.tag+".png"))
            }
            press(first)
            tryVerify(()=>!first.Accessible.checked)
            for(let i=0;i<3;i++) press(visualChild(draft,"lootCard_"+i))
            verify(!visualChild(pane.contentItem,"takeCards"))
            tryVerify(()=>pane.game.data.stage==="place")
            verify(!draft.visible)
            mouseClick(visualChild(pane.contentItem,"chest_0"))
            tryVerify(()=>pane.game.data.stage==="open")
            compare(pane.game.data.hand.length,3)
            const mobile=Qt.platform.os==="android" || Qt.platform.os==="ios"
            if (data.targetCapacity || data.fullTable) {
                // A fixed QWindow size can clip the underlying Android surface.
                if (mobile) {
                    for (const landscape of [true,false]) {
                        orientChat(landscape)
                        verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                        checkTreasureSeats(pane)
                    }
                } else for (const [w,h] of [[640,360],[562,688],[390,760]]) {
                    resizeGameWindow(w,h)
                    checkTreasureSeats(pane)
                }
            }
            const chest=visualChild(pane.contentItem,"chest_0")
            const choice=pane.game.data.hand.findIndex(code=>[0,1,6,8,9].includes(code))
            if(choice>=0) {
                if (data.fullTable && !mobile) resizeGameWindow(320,680)
                const held=visualChild(pane.contentItem,"lootCard_"+choice)
                verify(waitForPolish(view))
                const before=chest.mapToItem(view.contentItem,0,0)
                press(held)
                tryVerify(()=>held.Accessible.checked)
                const detail=visualChild(pane.contentItem,"lootHandHint")
                verify(detail && detail.visible)
                compare(detail.text,held.Accessible.description)
                verify(visualChild(pane.contentItem,"lootTargetChest")?.visible)
                verify(waitForPolish(view))
                compare(chest.mapToItem(view.contentItem,0,0),before)
                verify(!detail.truncated && detail.contentHeight<=detail.height+1,
                       "Even a two-line card description fits without moving the table")
                verify(detail.mapToItem(table,0,detail.height).y<=0,
                       "Card hints stay in the header, clear of the avatars and chests")
                if(imageDirectory.length) {
                    wait(160)
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/arcade-hand-"+data.tag+".png"))
                }
                press(held)
                tryVerify(()=>!held.Accessible.checked)
                if (data.fullTable && !mobile) resizeGameWindow(390,760)
            }
            if(imageDirectory.length) {
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-table-"+data.tag+".png"))
            }
            mouseClick(visualChild(pane.contentItem,"chest_0"))
            tryVerify(()=>pane.game.data.life[0]===1)
            verify(!chest.enabled && chest.visible && chest.contentItem.opened)
            tryVerify(()=>chest.opacity>=0.5 && chest.opacity<1)
            if(imageDirectory.length) {
                wait(600)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-trap-"+data.tag+".png"))
            }
        }
        if (data.game === "draw") {
            if(data.small) {
                const frame=visualChild(pane.contentItem,"partySurface")
                for(const [w,h] of [[360,360],[844,390],[360,525]]) {
                    resizeGameWindow(w,h)
                    for(let i=0;i<3;i++) {
                        const choice=visualChild(frame,"secret_"+i)
                        const pos=choice.mapToItem(frame,0,0)
                        verify(pos.x>=-1 && pos.y>=-1 && pos.y+choice.height<=frame.height+1 &&
                               pos.x+choice.width<=frame.width+1,"Every secret choice fits in the visible area")
                    }
                }
            }
            press(visualChild(pane.contentItem,"secret_0"))
            verifyRoundClock()
            const surface=visualChild(pane.contentItem,"partySurface")
            verify(surface && surface.visible,"Drawing uses the same open playing surface")
            verify(visualChild(pane.contentItem,"drawingPen_"+pane.game.data.author)?.visible,
                "The pen stays with the current artist")
            verify(!visualChild(pane.contentItem,"arcadeTurnAvatar")?.visible,"Do not repeat the artist above the role strip")
            const paper = visualChild(pane.contentItem,"drawingPaper")
            verify(waitForPolish(view))
            mouseDrag(paper,10,10,60,55,Qt.LeftButton)
            tryVerify(()=>pane.game.data.strokes.length>1)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/party-"+data.tag+".png"))
            }
        }
        if (data.game === "elements") {
            const own=pane.game.board.findIndex(p=>p.owner===channel.ownId)
            const board=visualChild(pane.contentItem,"board_elements")
            const colors=new Set()
            for(const player of pane.players) {
                const cell=pane.game.board.findIndex(p=>p.owner===player.id)
                const base=visualChild(board,"gameTeam_"+cell)
                verify(base && base.visible)
                const ownMarker=visualChild(board,"ownPiece_"+cell)
                verify(!!ownMarker)
                compare(ownMarker.visible,player.id===channel.ownId)
                colors.add(String(base.color))
            }
            compare(colors.size,pane.players.length,"Teammates need distinct piece colours")
            if (!data.narrow && Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
                // In a square viewport the avatars have no margins outside the board.
                const map=visualChild(pane.contentItem,"arcadeViewport_elements")
                view.height+=Math.round(map.width-map.height)
                tryVerify(()=>Math.abs(map.width-map.height)<2)
                verify(waitForPolish(view))
                verify(waitForFrame(view.contentItem))
                if (imageDirectory.length) verify(fixtures.saveWindow(view,imageDirectory+"/arcade-elements-square.png"))
            }
            for(let seat=0;seat<pane.players.length;++seat) {
                const cell=pane.game.board.findIndex(p=>p.owner===pane.players[seat].id)
                const ring=visualChild(pane.contentItem,"playerRing_"+seat)
                compare(visualChild(board,"gameTeam_"+cell).color,ring.border.color)
                const pos=ring.mapToItem(board,0,0)
                for(const [i,piece] of pane.game.board.entries()) {
                    if(!piece.owner) continue
                    const tile=board.point(i)
                    verify(tile.x+board.tileSize<=pos.x || tile.x>=pos.x+ring.width ||
                           tile.y+board.tileSize<=pos.y || tile.y>=pos.y+ring.height,
                           "Avatar "+seat+" covers a starting piece at "+i)
                }
            }
            if(data.narrow) {
                press(visualChild(pane.contentItem,"arcadeZoom"))
                const map=visualChild(pane.contentItem,"arcadeViewport_elements")
                tryVerify(()=>map.contentWidth>map.width)
                verify(waitForPolish(view))
                const w=view.width,h=view.height
                resizeGameWindow(640,360)
                for(let i=0;i<pane.players.length;++i) {
                    const avatar=visualChild(pane.contentItem,"arcadeAvatar_"+i)
                    const box=avatar.mapToItem(map,Qt.rect(0,0,avatar.width,avatar.height))
                    verify(box.right<=0 || box.left>=map.width || box.bottom<=0 || box.top>=map.height,
                           "A zoomed board needs room for fighters beside the portraits")
                }
                resizeGameWindow(w,h)
                for(const [i,piece] of pane.game.board.entries()) {
                    if(piece.owner!==channel.ownId) continue
                    const cell=visualChild(board,"gameCell_"+i)
                    const pos=cell.mapToItem(map,0,0)
                    verify(pos.x>=0 && pos.y>=0 && pos.x+cell.width<=map.width+1 && pos.y+cell.height<=map.height+1,
                           "Focus the player's pieces on zoom")
                }
                const fighter=visualChild(board,"gamePiece_"+(own+1))
                tryCompare(fighter,"status",Image.Ready,3000,fighter.source.toString())
                verify(fighter.visible && fighter.width>0 && fighter.height>0)
                verify(waitForFrame(view.contentItem))
                const cloak=fixtures.renderedColor(fighter,fighter.width*.5,fighter.height*.45)
                verify(cloak.a>.9 && cloak.g<.35,"The dark scout must be visible over its cyan starting tile, got "+cloak+" for "+fighter.source)
                for(const i of [own,own+1]) {
                    const cell=visualChild(board,"gameCell_"+i)
                    mouseClick(cell)
                    if(i===own && imageDirectory.length) {
                        verify(waitForFrame(view.contentItem))
                        verify(fixtures.saveWindow(view,imageDirectory+"/arcade-setup-"+data.tag+".png"))
                    }
                }
            } else {
                press(visualChild(board,"gameCell_"+own))
                press(visualChild(board,"gameCell_"+(own+1)))
            }
            tryVerify(()=>pane.game.phase==="playing")
        }
        verify(waitForPolish(view))
        verify(pane.act("leave"))
        tryVerify(()=>!pane.playing)
        tryVerify(()=>!!visualChild(pane.contentItem,"arcadeResults")?.visible,2500)
        verify(visualChild(pane.contentItem,"arcadeRematch").visible)
        pane.finishClose()
        tryVerify(()=>!pane.visible)
    }
    function test_wideGameKeepsBoardAndChannelChatTogether_data() {
        return [{tag:"elements"},{tag:"echo",echo:true},{tag:"convoy",convoy:true}]
    }
    function test_wideGameKeepsBoardAndChannelChatTogether(row) {
        verify(session.setTheme("light"))
        if(row.echo) verify(session.setLanguage("de"))
        view.width = 1100; view.height = 760
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        verify(channel.decide(remoteChannel.ownId, true))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.joined && channel.chatReady && remoteChannel.chatReady })
        view.chatExpanded = true
        const chat = findChild(view, "chatPanel")
        const draft = findChild(chat, "chatDraft")
        const text=row.echo?"Ich sichere den Rückweg.":"Keep this game message"
        draft.text = text
        verify(channel.gameAction("start", row.echo ? {id:"",round:0,game:"echo",capacity:4,teams:1}
                                        : row.convoy ? {id:"",round:0,game:"convoy",capacity:2,teams:2}
                                                     : {id:"",round:0}))
        const board = findChild(view, "gamePane")
        const hosts = findChild(view, "channelsScroll")
        const chatButton=findChild(view,"panelChat"), hostButton=findChild(view,"panelHosts")
        tryVerify(()=>board.visible && !chat.visible && !hosts.visible && chatButton.visible)
        if(row.echo || row.convoy) {
            verify(fixtures.pressAccessible(visualChild(board,"arcadeLaunch")))
            tryVerify(()=>board.game.phase==="playing")
        }
        const save=name=>{
            if(!imageDirectory.length)return
            verify(waitForPolish(view));wait(240);verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/"+name+".png"))
        }
        verify(waitForPolish(view))
        const full=board.width
        const rowText=row.echo?"Wer geht zum Archiv?":"Message in focus mode"
        verify(remoteChannel.sendChat(rowText))
        tryVerify(()=>findChild(view,"focusUnread").visible)
        verify(visualChild(board,"gameLeave").visible)
        save("game-focus-"+row.tag)
        mouseClick(chatButton)
        tryVerify(()=>chat.active && draft.visible && board.visible)
        compare(draft.text, text)
        function verifyChatInk() {
            const message=channel.messages.find(m=>m.text===rowText)
            const body=visualChild(chat,"messageText_"+message.sequence)
            verify(body && body.color.r>.8 && draft.color.r>.8,"Chat text and the draft must stay legible on the dark panel")
        }
        const desktop=!view.touchControls || view.wideLayout
        if(desktop) {
            mouseClick(findChild(view,"pinScenePanel"))
            tryVerify(()=>view.docked && board.width < full-160 && chat.mapToItem(board,chat.width,0).x<=1)
            save(row.echo?"arcade-echo-chat":row.convoy?"arcade-convoy-chat":"game-wide-chat")
            verifyChatInk()
            const paper=fixtures.renderedColor(view.contentItem,4,50)
            verify(paper.r<.25 && paper.g<.3 && paper.b<.35, "Pinned chat follows the dark game board")
        }
        mouseClick(hostButton)
        tryVerify(()=>hosts.visible && board.visible && !chat.active)
        const incoming=row.echo?"Ich nehme das Wasser mit.":"Message while viewing hosts"
        verify(remoteChannel.sendChat(incoming))
        tryVerify(()=>channel.messages.some(m=>m.text===incoming))
        mouseClick(chatButton)
        tryVerify(()=>chat.visible && board.visible && !hosts.visible)
        compare(draft.text, text)
        view.width=390;view.height=790
        tryVerify(()=>board.visible && chat.visible && !view.docked && chat.mapToItem(board,0,0).y>=board.height)
        save("game-phone-"+row.tag)
        verifyChatInk()
        if(row.convoy) {
            for(const [button,popup] of [["chatAudience","chatRecipients"],["chatAdd","chatAddMenu"]]) {
                const trigger=findChild(view,button),sheet=findChild(view,popup)
                tryVerify(()=>trigger.visible && trigger.enabled && !!sheet)
                mouseClick(trigger)
                tryVerify(()=>sheet.opened)
                save("game-"+popup)
                compare(sheet.background.color,chat.palette.alternateBase,
                        "Floating chat tools must follow the board even on the window overlay")
                sheet.close()
                tryVerify(()=>!sheet.visible)
                compare(draft.text,text)
            }
        }
        mouseClick(chatButton)
        tryVerify(()=>board.visible && !chat.visible && !draft.visible)
        save("game-phone-full-"+row.tag)
        const leaveRoom=findChild(view,"leaveViewedChannel")
        verify(!leaveRoom.visible && visualChild(board,"gameLeave").visible)
        mouseClick(hostButton)
        tryVerify(()=>hosts.visible && !chat.visible && board.visible && leaveRoom.visible)
        verify(waitForPolish(view))
        verify(findChild(view,"historyGrip").width>=44,"The host list must leave enough room for the drag handle")
        save("game-hosts-"+row.tag)
        const drawer=findChild(view,"sceneDrawer")
        const paper=fixtures.renderedColor(drawer,6,32)
        verify(paper.r<.25 && paper.g<.3 && paper.b<.35, "The room list shares the game surface on phones")
        verify(fixtures.renderedColor(view.footer,4,4).r<.25,"Voice controls stay on the game surface")
        mouseClick(chatButton)
        compare(draft.text,text)
        if(!desktop) {
            tryVerify(()=>chat.visible && !hosts.visible && board.visible)
            mouseClick(chatButton)
            tryVerify(()=>!chat.visible && board.width===full)
            return
        }
        view.width=1100; view.height=760
        tryVerify(()=>view.docked && chat.visible && board.visible && chat.mapToItem(board,chat.width,0).x<=1)
        mouseClick(findChild(view,"pinScenePanel"))
        tryVerify(()=>!view.docked && board.width===full)
        mouseClick(chatButton)
        tryVerify(()=>!chat.visible && board.visible)
        compare(draft.text,text)
    }
    function test_gameComputerSeat_data() {
        if (Qt.platform.os === "ios" || Qt.platform.os === "android")
            return [{tag: "portrait", landscape: false}, {tag: "landscape", landscape: true}]
        return [{tag: "portrait", width: 390, height: 760},
                {tag: "landscape", width: 760, height: 390},
                {tag: "wide", width: 1100, height: 780}]
    }
    function test_gameComputerSeat(data) {
        if (data.landscape !== undefined) orientChat(data.landscape)
        else { view.width = data.width; view.height = data.height }
        verify(waitForPolish(view))
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(function() { return channel.joined && channel.chatReady })
        view.chatExpanded = true
        const chat = findChild(view, "chatPanel")
        if (!chat.visible) tapControl(findChild(view,"panelChat"))
        tapControl(findChild(chat, "chatAdd"))
        tryCompare(findChild(chat, "chatAddMenu"), "opened", true)
        findChild(chat, "chatAddMenu").close()
        verify(channel.gameAction("start", {id:"", round:0}))
        const pane = findChild(view, "gamePane")
        tryVerify(function() { return pane.visible && pane.canAddComputer })
        const seat = visualChild(pane.contentItem, "gameAddComputer")
        verify(seat && seat.visible)
        tapControl(seat)
        const confirmation = findChild(pane, "gameComputerConfirmation")
        tryCompare(confirmation, "opened", true)
        tapControl(confirmation.standardButton(Dialog.No))
        compare(channel.currentGame.players.length, 1)
        verify(seat.visible)
        tapControl(seat); tryCompare(confirmation, "opened", true)
        tapControl(confirmation.standardButton(Dialog.Yes))
        tryVerify(function() { return channel.currentGame.players.length === 2 })
        compare(channel.currentGame.players[1].computer, true)
        compare(channel.participants.length, 1, "The computer occupies no voice seat")
        verify(!seat.visible)
        const avatar = visualChild(pane.contentItem, "gameAvatar_1")
        compare(avatar.systemMessage, true)
        compare(avatar.name, "Computer")
        const players = [visualChild(pane.contentItem, "gameAvatar_0"), avatar]
        tryVerify(function() { return fixtures.portraitsHaveDetail(players) }, 5000,
            "Both player portraits are painted at game start")
        tapControl(visualChild(pane.contentItem, "gameCell_35"))
        tapControl(visualChild(pane.contentItem, "gameCell_36"))
        tryVerify(function() { return channel.currentGame.phase === "playing" })
        const board = findChild(pane, "gameBoard")
        tryVerify(function() { return channel.currentGame.turn === channel.ownId })
        tryCompare(board, "effectRunning", false)
        const before = channel.currentGame.round
        // The computer may move first. Pick an empty destination that cannot
        // immediately start a duel, which is covered by the human journey.
        const pieces = channel.currentGame.board
        const adjacent = (a, b) => Math.abs(a % 7 - b % 7) + Math.abs(Math.floor(a / 7) - Math.floor(b / 7)) === 1
        let from = -1, to = -1
        for (let i = 0; i < pieces.length && from < 0; ++i) {
            if (pieces[i].owner !== channel.ownId || pieces[i].kind !== "neutral") continue
            const target = pieces.findIndex((piece, cell) => !piece.owner && adjacent(i, cell)
                && !pieces.some((opponent, other) => opponent.owner && opponent.owner !== channel.ownId && adjacent(cell, other)))
            if (target >= 0) { from = i; to = target }
        }
        verify(from >= 0 && to >= 0)
        tapControl(visualChild(pane.contentItem, "gameCell_" + from))
        tryCompare(pane, "selected", from)
        tapControl(visualChild(pane.contentItem, "gameCell_" + to))
        tryVerify(function() { return channel.currentGame.round >= before + 2 })
        compare(channel.currentGame.turn, channel.ownId, "Computer returns the turn without user intervention")
        const match = channel.currentGame.id
        tapControl(findChild(view,"panelHosts"))
        tryCompare(pane, "visible", true)
        tapControl(findChild(view,"panelChat"))
        tryVerify(()=>chat.visible && pane.visible)
        tapControl(findChild(view,"panelChat"))
        verify(channel.joined && channel.currentGame.id === match)
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/computer-chat-" + data.tag + ".png"))
        tryCompare(pane, "visible", true)
        verify(waitForPolish(view)); view.update(); verify(waitForRendering(pane.contentItem))
        tryVerify(function() { return fixtures.portraitsHaveDetail(players) }, 5000,
            "Both player portraits repaint after returning from chat")
        verify(board.width > 150 && board.height > 120)
        if (pane.shortWide)
            verify(board.height >= pane.height * 0.85,
                   "Landscape play uses the freed header space for the board")
        const bottom = board.mapToItem(pane, 0, board.height)
        verify(bottom.y <= pane.height + 1)
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/computer-" + data.tag + ".png"))
        tapControl(findChild(pane, "gameInfo"))
        const help = findChild(pane, "gameInformation")
        tryCompare(help, "opened", true)
        const helpIcon = findChild(help, "gameHelpElements")
        tryVerify(function() {
            const water = fixtures.renderedColor(helpIcon, helpIcon.width * 0.5, helpIcon.height * 0.23)
            return water.b > water.r * 1.5 && water.g > water.r * 1.5
        }, 2000, "Help paints its element circle before capture")
        const helpClose = findChild(help,"gameHelpClose")
        verify(waitForPolish(view))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/computer-help-" + data.tag + ".png"))
        const closeBottom = helpClose.mapToItem(view.contentItem, helpClose.width, helpClose.height)
        verify(closeBottom.x <= view.width + 1 && closeBottom.y <= view.height + 1,
               "Game information must remain closable on the visible screen")
        const helpHistory = findChild(help, "gameHelpScroll").contentItem
        if (helpHistory.contentHeight > helpHistory.height) {
            const start = helpHistory.contentY, finger = touchEvent(helpHistory)
            finger.press(0, helpHistory, helpHistory.width - 12, helpHistory.height * 0.8).commit()
            for (let step = 1; step <= 4; ++step) {
                finger.move(0, helpHistory, helpHistory.width - 12, helpHistory.height * (0.8 - step * 0.15)).commit()
                waitForRendering(helpHistory)
            }
            finger.release(0, helpHistory, helpHistory.width - 12, helpHistory.height * 0.2).commit()
            tryVerify(function() { return helpHistory.contentY > start }, 5000, "Game help must scroll to the remaining figures and rules")
        }
        tapControl(helpClose); tryCompare(help, "opened", false)
        compare(findChild(pane, "gameLeave").destructive, true)
        tapControl(findChild(pane, "gameLeave"))
        const departure = findChild(pane, "gameDepartureConfirmation")
        tryCompare(departure, "opened", true)
        verify(waitForPolish(view)); verify(waitForFrame(pane.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/computer-leave-" + data.tag + ".png"))
        tapControl(departure.standardButton(Dialog.Cancel))
        tryCompare(departure, "opened", false)
        verify(channel.joined && channel.currentGame.id === match)
        tapControl(findChild(pane, "gameLeave")); tryCompare(departure, "opened", true)
        tapControl(departure.standardButton(Dialog.Ok))
        tryVerify(function() { return !channel.currentGame.id && !pane.visible })
        verify(channel.joined)
    }

    function test_reachableHostsDoNotRequireAnOpenChat() {
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteSession.setUserName("Aardvark host"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        const row = function(id) { return visualChild(view.contentItem, "channelRow_" + id) }
        tryVerify(function() { return row(remoteChannel.ownId) !== null })
        compare(row(remoteChannel.ownId).parent.parent.groupDisconnected, false)
        verify(channel.closeChat(remoteChannel.ownId))
        // An authenticated connection is reachability evidence. The retained
        // endpoint is not proof that the host remains available after expiry.
        remoteChannel.stopHost()
        tryCompare(row(remoteChannel.ownId).parent.parent, "groupDisconnected", true, 9000)
        const section = visualChild(view.contentItem, "disconnectedHosts_" + remoteChannel.ownId)
        verify(section && section.visible)
        compare(section.text, "Status unknown")
        compare(row(channel.ownId).parent.parent.groupDisconnected, false,
                "A running local host remains available without a voice/chat join")
        verify(section.mapToItem(view.contentItem, 0, 0).y > row(channel.ownId).mapToItem(view.contentItem, 0, 0).y)
        verify(waitForRendering(view.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/disconnected-hosts.png"))
        verify(fixtures.startRemoteHost())
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort)); tryCompare(channel, "chatReady", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryCompare(row(remoteChannel.ownId).parent.parent, "groupDisconnected", false)
        verify(!visualChild(view.contentItem, "disconnectedHosts_" + remoteChannel.ownId).visible)
    }

    function test_hostCollapsePreservesVoiceDraftAndUnread_data() {
        return [{tag: "desktop", width: 520, height: 700}, {tag: "compact", width: 320, height: 568}]
    }
    function test_hostCollapsePreservesVoiceDraftAndUnread(data) {
        if (!supporterLicense.directDistribution) return
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.setSupporter(true))
        verify(channel.setChannelName("Moonlight"))
        verify(channel.addOwnedChannel("Other room").length > 0)
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.joined && channel.chatReady && remoteChannel.chatReady })
        const id = channel.ownId, draft = findChild(view, "chatDraft")
        draft.text = "Keep this draft"
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        const toggle = visualChild(view.contentItem, "toggleHost_" + id)
        verify(toggle && toggle.visible)
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", false)
        tryCompare(toggle, "activeFocus", true)
        keyClick(Qt.Key_Right)
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", true)
        verify(fixtures.pressAccessible(toggle))
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", false)
        compare(channel.joinedHostId, id)
        verify(visualChild(view.contentItem, "activeHost_" + id).visible)
        verify(session.setUserName("Renamed host"))
        tryCompare(visualChild(view.contentItem, "hostGroup_" + id), "text", "Renamed host")
        verify(remoteChannel.sendChat("Arrived while the host was collapsed"))
        tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return visualChild(view.contentItem, "unreadHost_" + id).visible })
        view.searchOpen = true
        const search = findChild(view, "channelSearch")
        search.text = "Moonlight"
        verify(!toggle.enabled)
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", true)
        search.text = ""
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", false)
        view.searchOpen = false
        view.requestActivate(); tryCompare(view, "active", true)
        verify(waitForFrame(toggle)); toggle.forceActiveFocus(); keyClick(Qt.Key_Space)
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", true)
        verify(fixtures.pressAccessible(visualChild(view.contentItem, "channelRow_" + id).parent))
        tryCompare(findChild(view, "chatPanel"), "visible", true)
        compare(draft.text, "Keep this draft")
        compare(channel.joinedHostId, id)
        tryVerify(function() { return !visualChild(view.contentItem, "unreadHost_" + id).visible })
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryCompare(visualChild(view.contentItem, "channelRow_" + id), "visible", true)
    }

    function test_channelSearchKeepsVoiceAndDraft_data() {
        return [{tag: "desktop", width: 520, height: 700}, {tag: "compact", width: 360, height: 568}]
    }
    function test_channelSearchKeepsVoiceAndDraft(data) {
        failOnWarning(/TypeError: Cannot read property 'contentItem'/)
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setChannelName("Workshop"))
        verify(remoteChannel.setChannelName("Moonlight"))
        verify(remoteSession.setUserName("River Otter"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        const draft = findChild(view, "chatDraft")
        draft.text = "Keep this draft"
        const toggle = findChild(view, "searchChannels")
        verify(toggle !== null, "Channel search has a compact accessible entry point")
        const search = findChild(view, "channelSearch")
        verify(search !== null && !search.visible)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryCompare(toggle, "visible", true)
        verify(waitForFrame(toggle)); mouseClick(toggle); tryCompare(search, "visible", true)
        search.text = "mOoNlIgHt"
        tryVerify(function() { return visualChild(view.contentItem, "channelRow_" + channel.ownId) === null })
        verify(visualChild(view.contentItem, "channelRow_" + remoteChannel.ownId) !== null)
        compare(channel.joinedHostId, channel.ownId)
        search.text = "River Otter"
        verify(visualChild(view.contentItem, "channelRow_" + remoteChannel.ownId) !== null)
        search.text = "no such channel"
        tryCompare(findChild(view, "emptyChannelSearch"), "visible", true)
        search.text = "moon"
        verify(waitForRendering(view.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-search-" + data.tag + ".png"))
        search.forceActiveFocus(); keyClick(Qt.Key_Escape)
        tryCompare(search, "visible", false)
        compare(search.text, "")
        tryVerify(function() { return visualChild(view.contentItem, "channelRow_" + channel.ownId) !== null })
        compare(channel.joinedHostId, channel.ownId)
        compare(draft.text, "Keep this draft")
    }

    function test_discoveryExplainsNetworkAccessAndOpensPrivacySettings_data() {
        return [{tag: "desktop", width: 520, height: 700, language: "en"},
                {tag: "compact", width: 320, height: 568, language: "de"}]
    }
    function test_discoveryExplainsNetworkAccessAndOpensPrivacySettings(data) {
        view.width = data.width; view.height = data.height
        verify(session.setLanguage(data.language))
        mouseClick(findChild(view, "addChannel"))
        const dialog = findChild(view, "discoverDialog")
        tryCompare(dialog, "opened", true)
        tryVerify(function() { return dialog.x >= 0 && dialog.y >= 0
            && dialog.x + dialog.width <= view.width && dialog.y + dialog.height <= view.height })
        verify(waitForRendering(dialog.contentItem))
        const hint = findChild(dialog, "networkPermissionHint")
        const settings = findChild(dialog, "networkPermissionSettings")
        verify(hint !== null && settings !== null)
        const apple = Qt.platform.os === "osx" || Qt.platform.os === "ios"
        compare(hint.visible, apple)
        compare(settings.visible, apple)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-network-access-" + data.tag + ".png"))
        if (apple) {
            verify(hint.text.length > 0)
            verify(hint.contentHeight <= hint.height)
            verify(settings.width <= dialog.availableWidth)
            verify(waitForRendering(settings))
            openedLinks.clear()
            mouseClick(settings)
            tryCompare(openedLinks, "count", 1)
            compare(String(openedLinks.signalArguments[0][0]), Qt.platform.os === "osx"
                ? "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork" : "app-settings:")
            verify(findChild(dialog, "directAddress").visible)
        }
        dialog.close()
    }

    function test_addManageAndConfirmRemovalOfOwnedChannel() {
        verify(fixtures.startHost())
        if (supporterLicense.directDistribution) verify(fixtures.setSupporter(true))
        compare(channel.ownedChannels.length, 1, "No placeholder channels")
        mouseClick(findChild(view, "addChannel"))
        const discovery = findChild(view, "discoverDialog")
        tryCompare(discovery, "opened", true)
        const createButton = findChild(view, "createOwnChannel")
        verify(waitForRendering(createButton))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-add.png"))
        mouseClick(createButton)
        const create = findChild(view, "newOwnChannelDialog")
        tryCompare(create, "opened", true)
        findChild(create, "newOwnChannelName").text = "Quiet room"
        verify(waitForRendering(create.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-create.png"))
        mouseClick(findChild(create, "saveOwnChannel"))
        tryVerify(function() { return channel.ownedChannels.length === 2 })
        const id = channel.ownedChannels.find(function(c) { return c.id !== channel.ownId }).id
        tryCompare(channel, "chatHostId", id)
        tryCompare(channel, "chatReady", true)
        const extraOwner = findChild(view, "conversationOwned")
        const extraVoice = findChild(view, "voiceConnection")
        verify(extraOwner !== null && extraOwner.visible, "Additional owned channels use the same ownership marker")
        verify(extraVoice !== null && extraVoice.visible && !extraVoice.enabled && !channel.joined, "Creating a channel does not join its voice session")
        const owner = channel.ownChannel(id)
        view.selectedHost = id
        const info = findChild(view, "channelInfoDialog")
        info.open(); tryCompare(info, "opened", true)
        openRoomSection("roomPreferences")
        compare(findChild(info, "channelName").text, "Quiet room")
        compare(findChild(info, "hostPort").value, channel.configuredPort)
        const ttl = findChild(info, "messageLifetime")
        const days = supporterLicense.directDistribution ? [1, 7, 30, 90, 180, 360] : [1, 7, 30]
        compare(ttl.count, days.length)
        for (let i = 0; i < days.length; ++i) {
            ttl.currentIndex = i; ttl.activated(i)
            compare(owner.messageLifetimeDays, days[i])
        }
        if (!supporterLicense.directDistribution) {
            verify(!owner.setMessageLifetimeDays(90))
            compare(owner.messageLifetimeDays, 30)
        }
        compare(channel.messageLifetimeDays, 1)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-info.png"))
        info.close(); tryCompare(info, "visible", false)
        const remove = findChild(view, "removeChannelMenuItem")
        findChild(view, "channelInfoDialog").open(); tryCompare(findChild(view, "channelInfoDialog"), "opened", true)
        openRoomSection("roomPreferences")
        reveal(remove)
        verify(waitForPolish(view)); verify(waitForFrame(remove))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-remove-menu.png"))
        mouseClick(remove)
        const confirm = findChild(view, "removeOwnChannelDialog")
        tryCompare(confirm, "opened", true)
        verify(waitForRendering(confirm.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-remove-confirm.png"))
        compare(channel.ownedChannels.length, 2)
        confirm.reject(); tryCompare(confirm, "visible", false)
        compare(channel.ownedChannels.length, 2)
        findChild(view, "channelInfoDialog").open(); tryCompare(findChild(view, "channelInfoDialog"), "opened", true)
        mouseClick(remove); tryCompare(confirm, "opened", true)
        mouseClick(findChild(confirm, "confirmRemoveOwnChannel"))
        tryVerify(function() { return channel.ownedChannels.length === 1 })
        verify(channel.ownChannel(id) === null)
        verify(channel.hosting)
    }
    function test_requestQueueDistinguishesTheSameGuestAtTwoDoors() {
        verify(session.setLanguage("de"))
        verify(fixtures.startHost())
        const home=channel.ownId, guest=remoteChannel.ownId
        const second=channel.addOwnedChannel("Kino")
        verify(!!second && channel.decide(guest,false))
        verify(remoteChannel.openAddress("localhost:"+channel.servicePort))
        tryCompare(remoteChannel,"directBusy",false)
        for(const target of [home,second]) {
            verify(remoteChannel.openChat(target,"localhost",channel.servicePort))
            tryVerify(()=>channel.requests.some(r=>r.id===guest && r.hostId===target))
        }
        tryCompare(channel.requests,"length",2)
        const child=name=>visualChild(view.contentItem,name)
        verify(waitForFrame(view.contentItem))
        tryVerify(()=>!!findChild(view,"requestQueue")?.visible)
        mouseClick(findChild(view,"requestQueue"))
        tryVerify(()=>child("accessList")?.count===2)
        tryVerify(()=>!!child("accessAllow_"+second+"_"+guest)?.visible)
        const accept=child("accessAllow_"+second+"_"+guest)
        tryVerify(()=>[0,1].every(i=>{
            const row=child("accessList").itemAtIndex(i)
            const avatar=row && findChild(row,"avatarCanvas")
            return avatar && avatar.isImageLoaded(avatar.atlas)
        }))
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/anfragen.png"))
        mouseClick(accept)
        tryVerify(()=>channel.requests.length===1 && channel.requests[0].hostId===home)
        tryVerify(()=>channel.ownChannel(second).hostClients.length===1)
        compare(channel.hostClients.length,0)
        verify(waitForFrame(view.contentItem))
        mouseClick(child("accessDeny_"+home+"_"+guest))
        tryVerify(()=>!channel.requests.length && child("accessList").count===0)
    }

    function test_secondaryChannelRequestApprovesOnlyItsOwnChannel() {
        if (!supporterLicense.directDistribution) return
        verify(fixtures.startHost())
        verify(fixtures.setSupporter(true))
        verify(channel.decide(remoteChannel.ownId, false))
        const id = channel.addOwnedChannel("Second room")
        verify(id.length > 0)
        const owner = channel.ownChannel(id)
        verify(remoteChannel.openAddress("localhost:" + channel.servicePort))
        tryCompare(remoteChannel, "directBusy", false)
        verify(remoteChannel.openChat(id, "localhost", channel.servicePort))
        tryVerify(function() { return owner.requests.length === 1 })
        const inspect = findChild(findChild(view, "pendingRequest"), "inspectRequest")
        tryVerify(()=>inspect.visible)
        verify(waitForFrame(inspect))
        mouseClick(inspect)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        compare(dialog.entry.hostId, id)
        mouseClick(findChild(dialog, "approveInspectedRequest"))
        tryCompare(remoteChannel, "chatReady", true)
        compare(owner.hostClients.length, 1)
        compare(channel.hostClients.length, 0)
        verify(remoteChannel.openChat(channel.ownId, "localhost", channel.servicePort))
        tryVerify(function() { return channel.requests.some(function(r) { return r.hostId === channel.ownId }) })
        verify(!remoteChannel.chatReady)
    }

    function test_pendingRequestCanBeInspectedAndApprovedFromFooter() {
        verify(session.setShowAddresses(true))
        verify(fixtures.startHost())
        verify(fixtures.startRemoteHost())
        verify(channel.decide(remoteChannel.ownId, false))
        session.setMuted(false)
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.requests.length === 1 })
        const footer = findChild(view, "pendingRequest")
        verify(footer && footer.visible)
        const inspect = findChild(footer, "inspectRequest")
        waitForRendering(inspect); mouseClick(inspect)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        const requestCanvas = findChild(findChild(dialog, "requestAvatar"), "avatarCanvas")
        tryVerify(function() { return requestCanvas.isImageLoaded(requestCanvas.atlas) })
        waitForRendering(requestCanvas)
        compare(findChild(dialog, "requestName").text, remoteSession.userName)
        compare(findChild(dialog, "requestIdentity").text, remoteChannel.ownId)
        compare(findChild(dialog, "requestClient").text, "SquadSpeak")
        verify(!findChild(dialog, "audioQuality").visible, "Our receive quality must not be attributed to another member")
        compare(findChild(dialog, "requestAddress").text,"")
        verify(fixtures.pressAccessible(findChild(dialog,"revealMemberAddress")))
        verify(findChild(dialog, "requestAddress").text.includes("127.0.0.1"))
        compare(findChild(dialog, "requestChannel").text, remoteChannel.channelName)
        verify(!findChild(dialog, "memberVolume").visible)
        verify(findChild(dialog, "memberLanguageControls") === null)
        verify(!findChild(dialog, "memberActions").visible)
        verify(!remoteChannel.chatReady)
        for (const size of [[520, 700], [360, 420]]) {
            view.width = size[0]; view.height = size[1]
            waitForRendering(dialog.contentItem)
            verify(dialog.width <= view.width && dialog.height <= view.height)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/request-info-" + size[0] + ".png"))
        }
        for (const language of ["de", "ar", "en"]) {
            verify(session.setLanguage(language))
            waitForRendering(dialog.contentItem)
            for (const name of ["approveInspectedRequest", "denyInspectedRequest"]) {
                const button = findChild(dialog, name)
                const position = button.mapToItem(view.contentItem, 0, 0)
                verify(position.x >= 0 && position.x + button.width <= view.width)
                verify(position.y >= 0 && position.y + button.height <= view.height)
            }
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/request-info-" + language + ".png"))
        }
        dialog.close(); tryCompare(dialog, "visible", false)
        const approve = findChild(footer, "approveRequest")
        waitForRendering(approve)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/request-footer.png"))
        mouseClick(approve)
        tryCompare(remoteChannel, "chatReady", true)
        tryVerify(function() { return !footer.visible })
        verify(session.available && session.transmissionAllowed)
    }

    function test_systemPortraitIsQuietWhileMusicIsActive() {
        portrait.systemMessage = true; portrait.level = 0.25
        portrait.muted = false; portrait.available = true; portrait.online = true
        portrait.animated = true; portrait.visible = true
        compare(portrait.activeDuration, 600)
        verify(portrait.cycleLength >= 12000 && portrait.cycleLength < 18000)
        let moving = 0, resting = 0, previous = -1
        for (let t = 0; t < 36000; t += 25) {
            portrait.animationTime = t
            compare(portrait.stateRow, 1)
            verify(portrait.activity > 0)
            if (portrait.column === previous) ++resting; else ++moving
            previous = portrait.column
        }
        verify(moving > 1 && resting > moving * 20, "The bot holds its pose for most of the time, including during music")
        portrait.systemMessage = false; portrait.level = 0
    }

    function test_inspectedRequestCanBeDeniedAtMinimumWindowSize() {
        verify(fixtures.startHost())
        verify(fixtures.startRemoteHost())
        verify(channel.decide(remoteChannel.ownId, false))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.requests.length === 1 })
        view.width = 360; view.height = 420
        const inspect = findChild(view, "inspectRequest")
        waitForRendering(inspect); mouseClick(inspect)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        const deny = findChild(dialog, "denyInspectedRequest")
        verify(deny)
        waitForRendering(deny); mouseClick(deny)
        tryVerify(function() { return channel.requests.length === 0 })
        tryCompare(dialog, "visible", false)
        verify(!remoteChannel.chatReady)
    }

    function test_inspectClosesWhenTheRequesterDisconnects() {
        verify(fixtures.startHost())
        verify(fixtures.startRemoteHost())
        verify(channel.decide(remoteChannel.ownId, false))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.requests.length === 1 })
        const inspect = findChild(view, "inspectRequest")
        waitForRendering(inspect); mouseClick(inspect)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        verify(remoteChannel.closeChat(channel.ownId))
        tryVerify(function() { return channel.requests.length === 0 })
        tryCompare(dialog, "visible", false)
        verify(!findChild(view, "pendingRequest").visible)
        verify(!remoteChannel.chatReady)
    }

    function test_profileShowsTheSelectedVoicePortrait() {
        const previous={name:session.userName,avatar:session.avatar}
        try {
            verify(session.setLanguage("de"))
            verify(session.setUserName(remoteSession.userName))
            verify(session.setAvatar(remoteSession.avatar))
            view.width=420;view.height=770
            view.openSettings(0)
            const shelf=findChild(view,"avatarShelf")
            tryVerify(()=>!!shelf?.currentItem)
            tryCompare(findChild(view,"userName"),"text",remoteSession.userName)
            tryCompare(shelf,"currentIndex",session.avatars.indexOf(remoteSession.avatar))
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            tryVerify(()=>shelf.currentItem?.index===shelf.currentIndex &&
                Math.abs(shelf.currentItem.x+shelf.currentItem.width/2-shelf.width/2)<1)
            tryVerify(()=>{
                const portrait=findChild(shelf.currentItem,"avatarCanvas")?.parent
                return !!portrait && fixtures.portraitHasDetail(portrait,!portrait.online)
            })
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/profil.png"))
            }
        } finally {
            session.setUserName(previous.name)
            session.setAvatar(previous.avatar)
        }
    }

    function test_avatarArrowStaysCentredThroughCompactLayout() {
        const previous = session.avatar
        try {
            verify(session.setAvatar("courier"))
            view.width = 1160
            view.openSettings(0)
            const shelf = findChild(view, "avatarShelf")
            verify(waitForFrame(shelf))
            view.closeSettings()
            view.width = 335
            view.openSettings(0)
            shelf.forceActiveFocus()
            tryCompare(shelf, "activeFocus", true)
            keyClick(Qt.Key_Right)
            tryVerify(() => shelf.currentItem?.objectName === "avatarChoice_mechanic"
                && Math.abs(shelf.currentItem.x + shelf.currentItem.width / 2 - shelf.width / 2) < 1)
            mouseClick(shelf, shelf.width / 2, 44)
            compare(session.avatar, "mechanic")
        } finally {
            view.closeSettings()
            session.setAvatar(previous)
        }
    }

    function test_avatarShelfHasTwentySelectableAnimatedPortraits() {
        const paid = fixtures.setSupporter(true)
        view.openSettings(0)
        const shelf = findChild(view, "avatarShelf")
        verify(shelf !== null)
        compare(shelf.count, paid ? 20 : 10)
        const previous = session.avatar
        for (let i = 0; i < shelf.count; ++i) {
            shelf.currentIndex = i
            tryVerify(function() { return shelf.currentItem && shelf.currentItem.index === i
                && Math.abs(shelf.currentItem.x + shelf.currentItem.width / 2 - shelf.width / 2) < 1 })
            tryVerify(function() {
                const current = shelf.currentItem
                const canvas = current && current.index === i ? findChild(current, "avatarCanvas") : null
                const portrait = canvas && canvas.parent
                return portrait && fixtures.portraitHasDetail(portrait, !portrait.online)
            }, 5000, "Visible carousel portrait " + i)
            const canvas = findChild(shelf.currentItem, "avatarCanvas")
            verify(canvas.crop.width >= canvas.width && canvas.crop.height >= canvas.height,
                "Portrait crop contains enough pixels for its displayed size")
            mouseClick(shelf, shelf.width / 2, 44)
            compare(session.avatar, session.avatars[i])
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-shelf-end.png"))
        shelf.positionViewAtIndex(0, PathView.Center)
        tryCompare(shelf, "currentIndex", 0)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-shelf-start.png"))
        const selected = session.avatar
        const offset = shelf.offset
        mouseDrag(shelf, shelf.width - 30, shelf.height / 2, -shelf.width / 2, 0, Qt.LeftButton)
        tryVerify(function() { return shelf.offset !== offset })
        tryCompare(shelf, "moving", false)
        compare(session.avatar, selected, "Swiping scrolls without selecting a portrait")
        verify(session.setAvatar(previous))
        view.closeSettings()
        tryCompare(findChild(view, "settingsDialog"), "visible", false)
        view.width = 640; view.height = 720
        portraitGallery.visible = true
        tryCompare(galleryPortraits, "count", session.avatars.length)
        verify(waitForRendering(portraitGallery))
        for (let i = 0; i < session.avatars.length; ++i) {
            // Load each atlas within its own deadline, as the actual carousel does.
            portraitGallery.shownPortraits = i + 1
            tryVerify(function() { return galleryPortraits.itemAt(i) !== null })
            const avatar = findChild(galleryPortraits.itemAt(i), "avatarCanvas").parent
            let detailed = false
            try {
                tryVerify(function() { detailed = fixtures.portraitHasDetail(avatar); return detailed },
                    5000, session.avatars[i] + " is visible in the gallery")
            } finally {
                if (!detailed && imageDirectory.length > 0)
                    fixtures.saveWindow(view, imageDirectory + "/avatar-gallery-failed.png")
            }
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-catalog.png"))
        portraitGallery.online = false
        for (let i = 0; i < session.avatars.length; ++i) {
            const avatar = findChild(galleryPortraits.itemAt(i), "avatarCanvas").parent
            tryVerify(function() { return fixtures.portraitHasDetail(avatar, true) }, 5000, session.avatars[i] + " remains visible offline")
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-catalog-offline.png"))
        portraitGallery.visible = false
    }

    function test_freeAvatarChoicesCannotGrantSupporterAndAboutShowsPurchaseAvailability() {
        view.openSettings(0)
        tryCompare(findChild(view, "settingsDialog"), "opened", true)
        const shelf = findChild(view, "avatarShelf")
        compare(shelf.count, 10)
        compare(shelf.model, session.avatars.slice(0, 10))
        const previous = session.avatar
        verify(!session.setAvatar(session.avatars[10]))
        compare(session.avatar, previous)
        compare(session.supporterEnabled, false)
        view.openSettings(3)
        if (supporterLicense.directDistribution) {
            verify(findChild(view, "supporterSettings").visible)
            compare(findChild(view, "supporterState").text, "Not available yet")
            verify(!findChild(view, "signInGithub").visible)
            const preview = findChild(view, "supporterAvatarPreview")
            compare(preview.count, session.avatars.length - 10)
            for (let i = 0; i < preview.count; ++i) {
                preview.positionViewAtIndex(i, PathView.Center)
                tryVerify(function() {
                    const item = preview.currentItem
                    if (!item || item.index !== i) return false
                    const canvas = findChild(item, "avatarCanvas")
                    return canvas && canvas.parent.online && fixtures.portraitHasDetail(canvas.parent)
                }, 5000, "Supporter preview stays in colour: " + i)
                compare(preview.currentItem.Accessible.role, Accessible.Graphic)
                mouseClick(preview, preview.width / 2, 44)
                compare(session.avatar, previous, "Previewing does not select a locked avatar")
                compare(session.supporterEnabled, false)
            }
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/supporter-about.png"))
        } else {
            verify(!findChild(view, "supporterSettings").visible)
        }
    }

    function test_configuredPurchaseControlsFitNarrowSettings_data() {
        return [{tag: "English", language: "en"}, {tag: "German", language: "de"}, {tag: "Arabic", language: "ar"}]
    }
    function test_configuredPurchaseControlsFitNarrowSettings(data) {
        verify(session.setLanguage(data.language))
        view.supporter = licenseDisplay
        view.width = 360; view.height = 560
        view.openSettings(3)
        tryCompare(findChild(view, "settingsDialog"), "opened", true)
        if (!supporterLicense.directDistribution) {
            verify(!findChild(view, "supporterSettings").visible)
            return
        }
        waitForRendering(view.contentItem)
        const preview = findChild(view, "supporterAvatarPreview")
        tryVerify(function() {
            const item = preview.currentItem
            const canvas = item ? findChild(item, "avatarCanvas") : null
            return canvas && fixtures.portraitHasDetail(canvas.parent)
        }, 5000, "Avatar preview is loaded before capture")
        for (const name of ["signInGithub", "supportLink"]) {
            const control = findChild(view, name)
            verify(control.visible)
            const point = control.mapToItem(view.contentItem, 0, 0)
            verify(point.x >= 0 && point.x + control.width <= view.width, name + " fits the window")
        }
        verify(!findChild(view, "signOutGithub").visible)
        verify(!findChild(view, "checkSupporter").visible)
        licenseDisplay.busy = true
        verify(!findChild(view, "signInGithub").enabled)
        licenseDisplay.busy = false
        mouseClick(findChild(view, "signInGithub"))
        tryCompare(findChild(view, "githubUserCode"), "visible", true)
        compare(findChild(view, "githubUserCode").text, "ABCD-EFGH")
        verify(findChild(view, "githubUserCode").selectByMouse)
        verify(findChild(view, "openGithubVerification").visible)
        verify(findChild(view, "cancelGithubSignIn").visible)
        for (const name of ["githubUserCode", "openGithubVerification", "cancelGithubSignIn"]) {
            const control = findChild(view, name)
            const point = control.mapToItem(view.contentItem, 0, 0)
            verify(point.x >= 0 && point.x + control.width <= view.width, name + " fits the pending row")
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/supporter-pending-" + data.language + ".png"))
        openedLinks.clear()
        mouseClick(findChild(view, "openGithubVerification"))
        tryCompare(openedLinks, "count", 1)
        compare(openedLinks.signalArguments[0][0], licenseDisplay.verificationUrl.toString())
        mouseClick(findChild(view, "cancelGithubSignIn"))
        tryCompare(findChild(view, "githubUserCode"), "visible", false)
        licenseDisplay.signedIn = true
        licenseDisplay.account = "TestAccount"
        licenseDisplay.active = true
        waitForRendering(view.contentItem)
        verify(!findChild(view, "signInGithub").visible)
        verify(findChild(view, "signOutGithub").visible)
        verify(findChild(view, "checkSupporter").visible)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/supporter-active-" + data.language + ".png"))
        mouseClick(findChild(view, "signOutGithub"))
        tryCompare(licenseDisplay, "account", "")
        openedLinks.clear()
        mouseClick(findChild(view, "supportLink"))
        tryCompare(openedLinks, "count", 1)
        compare(openedLinks.signalArguments[0][0], licenseDisplay.purchaseUrl.toString())
        licenseDisplay.purchaseUrl = supporterLicense.purchaseUrl
        verify(!findChild(view, "supportLink").visible)
        verify(findChild(view, "signInGithub").visible)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/supporter-" + data.language + ".png"))
    }

    function test_avatarShelfWrapsWithoutGrowingOrChangingSelection() {
        view.openSettings(0)
        const shelf = findChild(view, "avatarShelf")
        const selected = session.avatar
        shelf.currentIndex = 0
        view.requestActivate()
        tryCompare(view, "active", true)
        shelf.forceActiveFocus()
        tryCompare(shelf, "activeFocus", true)
        for (let cycle = 0; cycle < 3; ++cycle) {
            for (let i = 0; i < shelf.count; ++i) keyClick(Qt.Key_Left)
            compare(shelf.currentIndex, 0)
            compare(shelf.count, 10)
            verify(shelf.pathItemCount + shelf.cacheItemCount < shelf.count)
            waitForRendering(shelf)
            tryVerify(function() {
                const allocated = shelf.children.filter(function(child) { return child.objectName.startsWith("avatarChoice_") }).length
                return allocated > 0 && allocated <= shelf.pathItemCount + shelf.cacheItemCount
            }, 5000, "Completed scrolling releases portraits outside the visible range and cache")
        }
        keyClick(Qt.Key_Left)
        compare(shelf.currentIndex, shelf.count - 1)
        keyClick(Qt.Key_Right)
        compare(shelf.currentIndex, 0)
        mouseWheel(shelf, shelf.width / 2, shelf.height / 2, 120, 0)
        compare(shelf.currentIndex, shelf.count - 1)
        mouseWheel(shelf, shelf.width / 2, shelf.height / 2, 0, -120)
        compare(shelf.currentIndex, 0)
        compare(session.avatar, selected)
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Return)
        compare(session.avatar, session.avatars[1])
        session.setAvatar(selected)
    }

    function test_memberClickOpensPersonalControls_data() {
        return [{tag: "desktop", width: 520, height: 720}, {tag: "compact", width: 360, height: 600},
            {tag: "landscape", width: 740, height: 360}]
    }

    function test_memberClickOpensPersonalControls(data) {
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryCompare(remoteChannel, "chatReady", true)
        tryVerify(function() { return view.chatMembers.length === 2 })
        showTextChat()
        const membersButton = findChild(view, "voiceMembers")
        verify(waitForPolish(view)); verify(waitForFrame(membersButton))
        mouseClick(membersButton)
        tryCompare(findChild(view, "membersDialog"), "opened", true)
        tryVerify(function() { return visualChild(findChild(view, "allMembers"), "member_" + remoteChannel.ownId) !== null })
        const portrait = visualChild(findChild(view, "allMembers"), "member_" + remoteChannel.ownId)
        verify(portrait !== null)
        verify(waitForRendering(portrait))
        mouseClick(portrait)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "requestIdentity").text, remoteChannel.ownId)
        const volume = findChild(dialog, "memberVolume")
        verify(volume && volume.visible && volume.enabled)
        verify(!findChild(dialog, "audioQuality").visible, "Our receive quality must not be attributed to another member")
        const gain = findChild(volume, "valueControl")
        const automatic = findChild(volume, "automaticControl")
        verify(automatic !== null, "Personal volume has an Auto control")
        verify(automatic.visible, "Auto control is visible, autoAvailable=" + volume.autoAvailable)
        tryCompare(automatic, "checked", true, 5000, "Auto control reflects participantAutomatic=" + audio.participantAutomatic(remoteChannel.ownId))
        const previous = audio.participantVolume(remoteChannel.ownId)
        verify(audio.setParticipantVolume(remoteChannel.ownId, 1))
        view.requestActivate(); tryCompare(view, "active", true)
        gain.forceActiveFocus()
        tryCompare(gain, "activeFocus", true)
        keyClick(Qt.Key_Right)
        compare(audio.participantVolume(remoteChannel.ownId), 1.05)
        verify(automatic.checked, "Personal volume must not disable automatic leveling")
        verify(waitForPolish(view))
        mouseClick(automatic)
        tryCompare(automatic, "checked", false)
        gain.forceActiveFocus()
        keyClick(Qt.Key_Right)
        compare(audio.participantVolume(remoteChannel.ownId), 1.1)
        compare(gain.to, 5)
        verify(audio.setParticipantVolume(remoteChannel.ownId, 4.95))
        keyClick(Qt.Key_Right)
        compare(audio.participantVolume(remoteChannel.ownId), 5)
        compare(volume.valueText, "500 %")
        keyClick(Qt.Key_Right)
        compare(audio.participantVolume(remoteChannel.ownId), 5)
        verify(!automatic.checked)
        verify(waitForPolish(view))
        mouseClick(automatic)
        tryCompare(automatic, "checked", true)
        compare(audio.participantVolume(remoteChannel.ownId), 5, "Automatic leveling keeps the personal gain")
        verify(findChild(dialog, "memberLanguageControls") === null)
        verify(!findChild(dialog, "approveInspectedRequest").visible)
        verify(!findChild(dialog, "denyInspectedRequest").visible)
        verify(dialog.height <= view.height - 24)
        if (imageDirectory.length > 0) {
            tryVerify(function() { return fixtures.portraitHasDetail(findChild(dialog, "requestAvatar")) })
            waitForRendering(dialog.contentItem)
            verify(fixtures.saveWindow(view, imageDirectory + "/member-inspect-" + data.tag + ".png"))
        }
        verify(audio.setParticipantVolume(remoteChannel.ownId, previous))
        const details = findChild(dialog, "requestDetailsScroll").contentItem
        if (details.contentHeight > details.height) {
            mouseWheel(details, details.width / 2, details.height / 2, 0, -2400)
            tryVerify(function() { return details.contentY > 0 })
            const identity = findChild(dialog, "requestIdentity")
            tryVerify(function() { const p = identity.mapToItem(details, 0, 0); return p.y >= 0 && p.y + identity.height <= details.height + 1 })
        }
        dialog.close()
        tryCompare(dialog, "visible", false)
        verify(remoteChannel.sendChat("Click my portrait to inspect."))
        tryVerify(function() { return channel.messages.some(function(m) { return m.sender === remoteChannel.ownId && m.text === "Click my portrait to inspect." }) })
        showTextChat()
        const chat = findChild(view, "chatPanel")
        const history = findChild(view, "chatHistory")
        tryVerify(function() { return !chat.updating && visualChild(view.contentItem, "messageAvatar_" + remoteChannel.ownId) !== null })
        verify(waitForPolish(view))
        history.scrollTo(history.contentHeight)
        const messagePortrait = visualChild(view.contentItem, "messageAvatar_" + remoteChannel.ownId)
        verify(waitForFrame(messagePortrait))
        tryVerify(function() {
            const point = messagePortrait.mapToItem(history, 0, 0)
            return !chat.updating && point.y >= 0 && point.y + messagePortrait.height <= history.height
        })
        mouseClick(messagePortrait)
        tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "requestIdentity").text, remoteChannel.ownId)
        dialog.close(); tryCompare(dialog, "visible", false)
        mouseClick(findChild(view, "voiceMembers"))
        tryCompare(findChild(view, "membersDialog"), "opened", true)
        tryVerify(function() { return visualChild(findChild(view, "allMembers"), "member_" + remoteChannel.ownId) !== null })
        const currentPortrait = visualChild(findChild(view, "allMembers"), "member_" + remoteChannel.ownId)
        verify(currentPortrait !== null)
        verify(waitForFrame(currentPortrait))
        mouseClick(currentPortrait, currentPortrait.width / 2, currentPortrait.height / 2, Qt.RightButton)
        const inspect = findChild(view, "inspectMember")
        tryCompare(inspect.menu, "opened", true)
        verify(findChild(view, "allowRemoteControl").visible)
        verify(waitForRendering(inspect))
        mouseClick(inspect)
        tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "requestIdentity").text, remoteChannel.ownId)
    }

    function test_missingLanguagesAskInAppAndWaitForDownload() {
        view.language = languageDisplay
        const dialog = findChild(view, "languageDownloadDialog")
        view.hide()
        verify(!dialog.visible)
        compare(languageDisplay.downloads, 0)
        view.show(); view.raise(); view.requestActivate()
        tryCompare(view, "active", true)
        languageDisplay.preparation = {source: "fr", target: "de"}
        tryCompare(dialog, "opened", true)
        verifyLayout(view)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/language-download.png"))
        mouseClick(findChild(dialog, "cancelLanguageDownload"))
        tryCompare(dialog, "visible", false)
        compare(languageDisplay.downloads, 0)
        languageDisplay.preparation = {source: "en", target: "de", speech: true}
        tryCompare(dialog, "opened", true)
        verifyLayout(view)
        mouseClick(findChild(dialog, "confirmLanguageDownload"))
        tryCompare(dialog, "visible", false)
        tryCompare(languageDisplay, "downloads", 1)
    }

    function test_channelLanguageOptionsAreExplicitAndLocal_data() {
        return [{tag: "desktop", width: 560, height: 760}, {tag: "phone", width: 360, height: 640}]
    }

    function test_channelLanguageOptionsAreExplicitAndLocal(data) {
        view.width = data.width; view.height = data.height
        if (nativeTranslationExpected) tryCompare(audio.language, "available", true, 15000)
        view.raise(); view.requestActivate(); tryCompare(view, "active", true)
        verify(fixtures.startHost())
        view.selectedHost = channel.ownId
        const menu = findChild(view, "channelInfoDialog")
        menu.open()
        tryCompare(menu, "opened", true)
        openRoomSection("devicePreferences")
        const controls = findChild(view, "channelTranslationControls")
        verify(findChild(view, "memberLanguageControls") === null)
        verify(findChild(view, "translateDraft") === null)
        compare(controls.visible, audio.language.available)
        if (!controls.visible) return
        const experimental = findChild(controls, "translationExperimental")
        verify(experimental !== null && experimental.visible)
        compare(experimental.text, "Translation (experimental)")
        const messages = findChild(controls, "channelTranslateMessages")
        const speech = findChild(controls, "channelTranslateVoice")
        const outgoing = findChild(controls, "channelOutgoingLanguage")
        const listening = findChild(controls, "channelVoiceLanguage")
        compare(messages.checked, false)
        compare(speech.checked, false)
        compare(outgoing.currentValue, "")
        compare(listening.currentValue, "")
        compare(messages.enabled, audio.language.available)
        compare(speech.visible, audio.language.speechAvailable)
        compare(listening.visible, audio.language.speechAvailable)
        compare(speech.enabled, audio.language.speechAvailable && audio.language.available)
        verify(!outgoing.enabled && !listening.enabled)
        if (messages.enabled) {
            reveal(messages)
            verify(waitForFrame(messages))
            mouseClick(messages)
            tryCompare(messages, "checked", true)
            compare(audio.language.channelPreferences(channel.ownId).messages, true)
            compare(outgoing.enabled, true)
            reveal(outgoing)
            tryVerify(() => outgoing.count > 1)
            const language = outgoing.valueAt(1)
            verify(language.length > 0)
            mouseClick(outgoing)
            tryCompare(outgoing.popup, "opened", true)
            verifyLayout(view)
            const choices = outgoing.popup.contentItem
            tryVerify(() => choices.itemAtIndex(1) !== null)
            mouseClick(choices.itemAtIndex(1))
            tryCompare(outgoing.popup, "visible", false)
            tryCompare(outgoing, "currentValue", language)
            compare(audio.language.channelPreferences(channel.ownId).outgoing, language)
            verify(!speech.checked)
        }
        if (speech.enabled) {
            reveal(speech)
            mouseClick(speech)
            compare(audio.language.channelPreferences(channel.ownId).voice, true)
            compare(listening.enabled, true)
        }
        const viewport = findChild(menu, "channelInfoScroll").contentItem
        for (const control of [messages, speech, outgoing, listening]) {
            if (!control.visible) continue
            reveal(control)
            const position = control.mapToItem(viewport, 0, 0)
            verify(position.x >= 0 && position.x + control.width <= viewport.width + 1)
            verify(position.y >= 0 && position.y + control.height <= viewport.height + 1, control.objectName + " y=" + position.y + " height=" + control.height + " viewport=" + viewport.height)
        }
        if (imageDirectory.length > 0) {
            reveal(experimental)
            waitForRendering(menu.contentItem)
            verify(fixtures.saveWindow(view, imageDirectory + "/channel-language-" + data.tag + ".png"))
        }
        menu.close(); tryCompare(menu, "visible", false)
        view.selectedHost = "different-channel"
        menu.open(); tryCompare(menu, "opened", true)
        compare(messages.checked, false); compare(speech.checked, false)
        compare(outgoing.currentValue, ""); compare(listening.currentValue, "")
        menu.close(); tryCompare(menu, "visible", false)
        view.selectedHost = channel.ownId
        menu.open(); tryCompare(menu, "opened", true)
        compare(messages.checked, audio.language.available)
        compare(speech.checked, audio.language.speechAvailable && audio.language.available)
    }

    function test_incomingChannelTranslationKeepsOriginalAndHostHistory() {
        if (nativeTranslationExpected) tryCompare(audio.language, "available", true, 15000)
        if (!audio.language.available) return
        view.requestActivate(); tryCompare(view, "active", true)
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryCompare(remoteChannel, "chatReady", true)
        showTextChat()
        verify(audio.language.configureChannel(channel.ownId, false, "", false, ""))
        // Same-language translation exercises native detection without installing models in CI.
        const message = "**Hello**, this sentence belongs to the other member."
        verify(remoteChannel.sendChat(message))
        tryVerify(function() { return channel.messages.some(m => m.text === message) })
        const record = channel.messages.find(m => m.text === message)
        const row = visualChild(view.contentItem, "messageRow_" + record.sequence)
        verify(row !== null)
        const original = findChild(row, "originalText_" + record.sequence)
        const toggle = findChild(row, "translationOriginal_" + record.sequence)
        verify(!toggle.visible && !original.visible)
        verify(audio.language.configureChannel(channel.ownId, true, "", false, ""))
        tryCompare(row, "hasTranslation", true, 15000)
        verify(toggle.visible && !original.visible)
        verifyLayout(view)
        mouseClick(toggle)
        tryCompare(original, "visible", true)
        verify(original.text.includes("Hello, this sentence"))
        compare(channel.messages.find(m => m.sequence === record.sequence).text, message)
        verify(audio.language.configureChannel(channel.ownId, false, "", false, ""))
        tryCompare(row, "hasTranslation", false)
        verify(!original.visible && !toggle.visible)
    }

    function test_outgoingTranslationPreviewCannotSendAnOlderDraft() {
        if (nativeTranslationExpected) tryCompare(audio.language, "available", true, 15000)
        if (!audio.language.supported || !audio.language.available) return
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel")
        const draft = findChild(panel, "chatDraft")
        const send = findChild(panel, "sendChat")
        const previous = audio.language.channelPreferences(channel.ownId)
        verify(audio.language.configureChannel(channel.ownId, true, "en", false, ""))
        draft.text = "This is a complete English sentence."
        tryCompare(send, "enabled", true, 15000)
        draft.text = "This is the newer English sentence."
        compare(send.enabled, false)
        tryCompare(send, "enabled", true, 15000)
        verify(panel.translatedDraft.text.includes("newer English sentence"))
        if (imageDirectory.length > 0) {
            waitForRendering(panel)
            verify(fixtures.saveWindow(view, imageDirectory + "/translation-preview.png"))
        }
        verify(fixtures.pressAccessible(send))
        tryCompare(draft, "text", "")
        verify(channel.messages.some(function(message) { return message.text.includes("newer English sentence") }))
        verify(audio.language.configureChannel(channel.ownId, !!previous.messages, previous.outgoing || "", !!previous.voice, previous.voiceTarget || ""))
    }

    function test_memberInspectionReusesCopyableDetailsWithoutAdmissionActions() {
        verify(fixtures.startHost())
        verify(channel.joinAddress("127.0.0.1:" + channel.servicePort))
        verify(fixtures.waitForVoiceJoin(channel.ownId), channel.status)
        tryVerify(function() { return channel.participants.some(function(item) { return item.id === channel.ownId }) })
        const member = channel.participants.find(function(item) { return item.id === channel.ownId })
        verify(member)
        view.memberOptions(member, channel.ownId)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "requestName").text, session.userName)
        compare(findChild(dialog, "requestIdentity").text, channel.ownId)
        verify(!findChild(dialog, "approveInspectedRequest").visible)
        verify(!findChild(dialog, "denyInspectedRequest").visible)
    }

    function test_privateMessagesUseMessagesFolderAndNoVoiceJoin() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryCompare(remoteChannel, "chatReady", true)
        tryVerify(function() {
            return channel.privateChats.some(function(item) {
                return item.peerId === remoteChannel.ownId && item.online
            })
        }, 10000)
        const contact = channel.privateChats.find(function(item) {
            return item.peerId === remoteChannel.ownId && item.online
        })
        const hostId = view.privateHostId(contact)
        const groupId = contact.deviceId
        verify(hostId === channel.ownId,
            "hostId=" + hostId + " ownId=" + channel.ownId + " contact=" + JSON.stringify(contact))
        view.updateChannelRows()
        verify(view.privateChatsForHost(hostId).some(function(item) { return item.id === contact.id }))
        verify(view.privateFolderIsExpanded(groupId))
        view.togglePrivateFolder(groupId)
        verify(!view.privateFolderIsExpanded(groupId))
        view.togglePrivateFolder(groupId)
        verify(view.privateFolderIsExpanded(groupId))
        view.chatExpanded = false
        verify(view.joinHost(contact.id))
        tryCompare(channel, "privateChat", true)
        const panel = findChild(view, "chatPanel")
        const send = findChild(panel, "sendChat")
        const draft = findChild(panel, "chatDraft")
        tryCompare(panel, "visible", true)
        tryCompare(send, "visible", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        view.memberOptions({id: remoteChannel.ownId, name: remoteSession.userName}, hostId)
        const inspect = findChild(view, "requestInfoDialog")
        tryCompare(inspect, "opened", true)
        verify(fixtures.pressAccessible(findChild(inspect, "messageInspectedMember")))
        tryCompare(panel, "visible", true)
        draft.text = "Private hello"
        verify(send.enabled)
        verify(fixtures.pressAccessible(send))
        tryCompare(draft, "text", "", 5000)
        tryCompare(channel, "chatPending", false, 10000)
        tryVerify(function() {
            return remoteChannel.privateChats.some(function(item) {
                return item.peerId === channel.ownId && item.online && item.hasMessages
            })
        }, 10000)
        view.togglePrivateFolder(groupId)
        verify(!view.privateFolderIsExpanded(groupId))
        view.searchOpen = true
        const search = findChild(view, "channelSearch")
        search.text = remoteSession.userName
        tryVerify(function() { return visualChild(view.contentItem, "channelRow_" + contact.id) !== null })
        const context = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        verify(context && context.visible, "Private search retains its single channel as host context")
        const heading = visualChild(view.contentItem, "hostGroup_" + channel.ownId)
        verify(!heading || !heading.visible, "Private conversations do not add a redundant single-channel host heading")
        compare(channel.joinedHostId, channel.ownId)
        view.searchOpen = false
        verify(!view.privateFolderIsExpanded(groupId))
        view.togglePrivateFolder(groupId)
        verify(waitForRendering(panel))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/private-chat.png"))
        const folder = findChild(view.contentItem, "channelName_private-folder:" + groupId)
        const host = findChild(view.contentItem, "channelName_" + channel.ownId)
        verify(folder && host)
        verify(waitForPolish(view))
        compare(folder.mapToItem(view.contentItem, 0, 0).x - host.mapToItem(view.contentItem, 0, 0).x, 12,
            "Messages are one level below the single channel that represents its host")
        draft.text = "Unsent draft"
        verify(fixtures.expireChat())
        tryVerify(function() {
            const item = channel.privateChats.find(function(entry) { return entry.id === contact.id })
            return item && !item.hasMessages
        }, 5000)
        channel.closeChat(contact.id)
        view.updateChannelRows()
        verify(view.privateChatsForHost(hostId).some(function(item) { return item.id === contact.id }))
        tryVerify(function() {
            return findChild(view, "channelName_private-folder:" + groupId) === null
                && findChild(view, "channelName_" + contact.id) === null
        }, 5000)
        verify(!panel.visible)
        view.chatExpanded = false
        verify(view.joinHost(contact.id))
        tryCompare(channel, "privateChat", true)
        tryCompare(panel, "visible", true)
        compare(draft.text, "Unsent draft")
    }

    function test_blockedPrivateContactIsReachableFromHostMessagesMenu() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryVerify(function() {
            return channel.privateChats.some(function(item) {
                return item.peerId === remoteChannel.ownId && item.online
            })
        }, 10000)
        const contact = channel.privateChats.find(function(item) {
            return item.peerId === remoteChannel.ownId && item.online
        })
        view.selectedHost = channel.ownId
        const menu = findChild(view, "channelInfoDialog")
        menu.open()
        const manage = findChild(view, "managePrivateMessages")
        tryCompare(manage, "visible", true)
        const dialog = findChild(view, "privateMessagesDialog")
        verify(fixtures.pressAccessible(manage))
        tryCompare(dialog, "visible", true)
        verify(dialog.entries.some(function(item) { return item.id === contact.id }))
        var toggle = null
        tryVerify(function() {
            toggle = findChild(dialog.contentItem, "togglePrivateBlock_" + contact.id)
            return toggle !== null && toggle.visible
        }, 5000)
        verify(fixtures.pressAccessible(toggle))
        tryVerify(function() {
            const item = channel.privateChats.find(function(entry) { return entry.id === contact.id })
            return item && item.blockedByMe
        }, 10000)
        tryVerify(function() {
            const item = remoteChannel.privateChats.find(function(entry) { return entry.peerId === channel.ownId && entry.online })
            return item && item.blocked
        }, 10000)
        verify(dialog.entries.find(function(item) { return item.id === contact.id }).blockedByMe)
        view.update()
        verify(waitForRendering(dialog.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/private-blocks.png"))
        dialog.close(); menu.close()
        verify(view.openPrivate(contact))
        const panel = findChild(view, "chatPanel")
        const send = findChild(panel, "sendChat")
        const draft = findChild(panel, "chatDraft")
        tryCompare(panel, "visible", true)
        draft.text = "Blocked draft"
        tryCompare(send, "enabled", false)
        channel.closeChat(contact.id)
        view.updateChannelRows()
        view.selectedHost = channel.ownId
        menu.open()
        dialog.hostId = channel.ownId
        dialog.open()
        tryCompare(dialog, "visible", true)
        var unblock = null
        tryVerify(function() {
            unblock = findChild(dialog.contentItem, "togglePrivateBlock_" + contact.id)
            return unblock !== null && unblock.visible
        }, 5000)
        verify(fixtures.pressAccessible(unblock))
        tryVerify(function() {
            const item = channel.privateChats.find(function(entry) { return entry.id === contact.id })
            return item && !item.blockedByMe
        }, 10000)
        tryVerify(function() {
            const item = remoteChannel.privateChats.find(function(entry) { return entry.peerId === channel.ownId && entry.online })
            return item && !item.blocked
        }, 10000)
        dialog.close(); menu.close()
    }

    function test_channelMenuShowsBlockedDevicesAndAllowsUnblocking_data() {
        return [{tag: "desktop", width: 520, height: 700}, {tag: "compact", width: 360, height: 580}]
    }
    function test_channelMenuShowsBlockedDevicesAndAllowsUnblocking(data) {
        view.closeSettings()
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setBlocked(remoteChannel.ownId, true))
        try {
            view.selectedHost = channel.ownId
            const menu = findChild(view, "channelInfoDialog")
            menu.open(); tryCompare(menu, "opened", true)
            mouseClick(findChild(menu,"roomAccess"))
            const blocked = visualChild(menu.contentItem, "accessFilter_blocked")
            verify(blocked !== null && blocked.visible, "Blocked devices must be reachable from the channel menu")
            view.requestActivate(); tryCompare(view, "active", true)
            view.update(); verify(waitForRendering(blocked))
            mouseClick(blocked)
            const info = findChild(view, "channelInfoDialog")
            tryCompare(info, "opened", true)
            info.addresses = ["100.80.0.186:48764", "192.168.64.1:48764", "[fd6d:e9ed:ff65:3e44:104d:1e05:1885:d90d]:48764"]
            view.update(); verify(waitForRendering(info.contentItem))
            const unblock = visualChild(info.contentItem, "unblock_" + remoteChannel.ownId)
            verify(unblock !== null)
            tryVerify(function() {
                const scroll = findChild(info, "accessList")
                const position = unblock.mapToItem(scroll, 0, 0)
                return position.y >= 0 && position.y + unblock.height <= scroll.height
            })
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/blocked-devices-" + data.tag + ".png"))
            mouseClick(unblock)
            compare(channel.blockedClients.length, 0)
            tryVerify(()=>visualChild(menu.contentItem,"accessFilter_blocked")?.total===0)
            info.close(); menu.open(); tryCompare(menu, "opened", true)
            menu.close()
        } finally { channel.setBlocked(remoteChannel.ownId, false) }
    }

    function test_roomActionsKeepTheLinkVisibleAndLocalSettingsSeparate() {
        view.width=390;view.height=775
        verify(session.setLanguage("de"))
        verify(fixtures.startHost())
        verify(channel.setChannelName("Quiet Orchard"))
        const info=openOwnChannelInfo()
        const control=name=>findChild(info,name)
        tryVerify(()=>control("copyRoomLink").enabled)
        verify(!control("channelName").visible && !control("hostPort").visible)
        verify(!control("channelTranslationControls").visible && !control("channelMusicVolume").visible)
        verify(!control("createMeeting"))
        verify(!control("channelIdentity").visible)
        verify(!control("internetHelpToggle").visible)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/room-overview.png"))
        mouseClick(control("copyRoomLink"))
        tryVerify(()=>/^https:\/\/yunabraska\.github\.io\/SquadSpeak\/join\/#sq:[\w-]+\.[0-9a-f]{64}$/.test(fixtures.clipboardText()))
        const link=fixtures.clipboardText()
        verify(channel.roomManagement(channel.ownId).token===link.split(".").pop())
        mouseClick(control("copyRoomLink"))
        compare(fixtures.clipboardText(),link)
        mouseClick(control("devicePreferences"))
        tryVerify(()=>control("channelInfoAutoJoin").visible && !control("hostPort").visible)
        openRoomSection("roomPreferences")
        tryVerify(()=>control("hostPort").visible && !control("channelInfoAutoJoin").visible)
        info.close()
        openOwnChannelInfo()
        verify(!control("hostPort").visible)
        info.close()
    }

    function test_meetingLinkReusesHostDnsAndRotatesOnlyOnRevoke() {
        view.width=390;view.height=775
        verify(session.setLanguage("de"))
        verify(fixtures.startHost())
        const info=openOwnChannelInfo()
        const child=name=>visualChild(info.contentItem,name)
        verify(fixtures.pressAccessible(child("inviteEndpoints")))
        const dns=findChild(info,"publicEndpoint")
        verify(dns.visible)
        dns.text="unfinished"
        verify(!child("copyRoomLink").enabled)
        verify(fixtures.pressAccessible(child("inviteEndpoints")))
        tryVerify(()=>child("copyRoomLink").enabled)
        verify(fixtures.pressAccessible(child("inviteEndpoints")))
        compare(dns.text,"")
        dns.text="office.example.org:51422"
        verify(fixtures.pressAccessible(child("saveDns")))
        tryVerify(()=>info.rights.dyndns==="office.example.org:51422")
        info.close()
        tryCompare(info,"visible",false)
        openOwnChannelInfo()
        tryCompare(dns,"text","office.example.org:51422")
        const plain=channel.roomInvitation(channel.ownId,info.addresses).link
        tryVerify(()=>!!child("copyRoomLink")?.enabled)
        verify(!child("createMeeting"))
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/meeting-create.png"))
        verify(fixtures.pressAccessible(child("copyRoomLink")))
        tryVerify(()=>fixtures.clipboardText().startsWith(plain+"."))
        const url=fixtures.clipboardText()
        verify(fixtures.pressAccessible(child("inviteEndpoints")))
        tryVerify(()=>!!child("revokeMeeting")?.visible)
        verify(!child("inviteCode").visible)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/meeting.png"))
        verify(fixtures.pressAccessible(child("revokeMeeting")))
        tryVerify(()=>!child("revokeMeeting").visible)
        verify(fixtures.pressAccessible(child("copyRoomLink")))
        tryVerify(()=>fixtures.clipboardText()!==url && fixtures.clipboardText().startsWith(plain+"."))
        info.close()
        view.openInvitation(url.replace("https://yunabraska.github.io/SquadSpeak/join/","squadspeak://join/"))
        tryCompare(findChild(view,"discoverDialog"),"opened",true)
        compare(findChild(view,"directAddress").text,url)
        verify(!channel.directBusy)
    }

    function test_delegatedRightsAffectOnlyTheSelectedRoom() {
        openFreshOffice()
        const room=channel.ownId, guest=remoteChannel.ownId
        verify(channel.decide(guest,true))
        verify(remoteChannel.join(room,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.office.host===room)
        controllerView.width=390
        controllerView.height=740
        controllerView.show()
        controllerView.chatExpanded=true
        const child=name=>visualChild(controllerView.contentItem,name)
        tryVerify(()=>!!controllerView.studioSelected)
        verify(!controllerView.showStations(room))
        verify(channel.manageRoom(room,"grant:radio",guest))
        tryVerify(()=>controllerView.showStations(room))
        const browser=findChild(controllerView,"radioBrowser")
        tryCompare(browser,"opened",true)
        verify(!findChild(browser,"addStation").visible)
        verify(channel.manageRoom(room,"deny:radio",guest))
        tryCompare(browser,"visible",false)
        verify(channel.manageRoom(room,"grant:moderate",guest))
        tryCompare(findChild(controllerView,"officeAccess"),"glyph","shield")
        verify(waitForFrame(controllerView.contentItem))
        mouseClick(findChild(openOfficeMenu(controllerView),"officeAccess"))
        const info=findChild(controllerView,"channelInfoDialog")
        tryCompare(info,"opened",true)
        verify(info.managing && !info.configure)
        verify(!remoteChannel.office.manager)
        verify(!child("memberRights_"+guest)?.visible)
        verify(channel.manageRoom(room,"deny:moderate",guest))
        tryVerify(()=>!info.managing)
        info.close()
        verify(channel.manageRoom(room,"grant:configure",guest))
        tryVerify(()=>remoteChannel.roomManagement(room).configure)
        controllerView.showChannelInfo(room,false)
        tryCompare(info,"opened",true)
        const prefs=findChild(info,"roomPreferences")
        verify(waitForFrame(controllerView.contentItem))
        mouseClick(prefs)
        const bot=findChild(info,"systemBotName")
        tryCompare(bot,"visible",true)
        const original=remoteChannel.botName
        bot.text="Night Watch"
        bot.forceActiveFocus()
        keyClick(Qt.Key_Return)
        tryCompare(channel,"botName","Night Watch")
        tryVerify(()=>remoteChannel.roomManagement(room).bot==="Night Watch")
        compare(remoteChannel.botName,original)
        verify(channel.manageRoom(room,"deny:configure",guest))
        tryVerify(()=>!info.configure)
        info.close()
        controllerView.close()
        verify(channel.decide(guest,false))
    }

    function test_memberRightsStayInTheirRoom_data() {
        return [{tag:"phone",w:390,h:770},{tag:"desktop",w:1180,h:750}]
    }

    function test_memberRightsStayInTheirRoom(data) {
        view.width=data.w; view.height=data.h
        verify(session.setLanguage("de"))
        openFreshOffice()
        const id=remoteChannel.ownId, room=channel.ownId
        verify(channel.decide(id,true))
        verify(remoteChannel.join(room,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.canStartGame)
        view.showChannelInfo(room,false,"all")
        const child=name=>visualChild(view.contentItem,name)
        tryCompare(findChild(view,"channelInfoDialog"),"opened",true)
        tryVerify(()=>!!child("memberRights_"+id)?.visible)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/list-"+data.tag+".png"))
        mouseClick(child("memberRights_"+id))
        const sheet=findChild(view,"memberPermissions")
        tryCompare(sheet,"opened",true)
        const toggle=name=>visualChild(sheet.contentItem,"permission_"+name)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/initial-"+data.tag+".png"))
        tryVerify(()=>toggle("games")?.checked)
        verify(!toggle("radio").checked)
        mouseClick(toggle("radio"))
        tryVerify(()=>remoteChannel.roomManagement(room).radio===true)
        verify(!remoteChannel.office.manager)
        mouseClick(toggle("games"))
        tryVerify(()=>!remoteChannel.canStartGame)
        mouseClick(toggle("moderate"))
        tryVerify(()=>remoteChannel.roomManagement(room).moderate===true)
        verify(!remoteChannel.office.manager)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/permissions-"+data.tag+".png"))
        mouseClick(toggle("moderate"))
        tryVerify(()=>!remoteChannel.roomManagement(room).moderate)
        mouseClick(toggle("games"))
        tryVerify(()=>remoteChannel.canStartGame)
        mouseClick(toggle("radio"))
        tryVerify(()=>!remoteChannel.roomManagement(room).radio)
        verify(!channel.controllers.some(c=>c.id===id))
        sheet.close()
    }

    function test_ownerCanGrantAndRemoveRoomAdministration() {
        view.width=390;view.height=775
        verify(session.setLanguage("de"))
        openFreshOffice()
        const id=remoteChannel.ownId
        verify(channel.decide(id,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady)
        view.showChannelInfo(channel.ownId,false,"all")
        const button=()=>visualChild(findChild(view,"memberPermissions").contentItem,"accessAdmin_"+id)
        tryCompare(findChild(view,"channelInfoDialog"),"opened",true)
        const shield=()=>visualChild(view.contentItem,"memberRights_"+id)
        tryVerify(()=>!!shield()?.visible)
        verify(waitForFrame(view.contentItem))
        mouseClick(shield())
        tryCompare(findChild(view,"memberPermissions"),"opened",true)
        tryVerify(()=>!!button()?.visible)
        verify(waitForPolish(view))
        verify(waitForFrame(view.contentItem))
        mouseClick(button())
        const prompt=findChild(view,"adminConfirmation")
        tryCompare(prompt,"opened",true)
        verify(!remoteChannel.office.manager)
        prompt.reject()
        tryCompare(prompt,"opened",false)
        verify(!remoteChannel.office.manager)
        mouseClick(button())
        tryCompare(prompt,"opened",true)
        mouseClick(findChild(prompt,"confirmAdmin"))
        tryVerify(()=>!!remoteChannel.office.manager)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/room-admin.png"))
        mouseClick(button())
        tryCompare(prompt,"opened",true)
        mouseClick(findChild(prompt,"confirmAdmin"))
        tryVerify(()=>!remoteChannel.office.manager)
    }

    function test_channelInvitesShowCompactCodesAndManualDns() {
        view.width=520;view.height=770
        verify(session.setLanguage("de"))
        verify(fixtures.startHost())
        const info=openOwnChannelInfo()
        verify(fixtures.pressAccessible(findChild(info,"inviteEndpoints")))
        verify(fixtures.pressAccessible(findChild(info,"internetHelpToggle")))
        const code=visualChild(info.contentItem,"inviteCode")
        verify(!!code && code.text.startsWith("sq:"))
        verify(!code.text.includes("127.0.0.1"))
        verify(!/\s/.test(code.text))
        verify(fixtures.pressAccessible(visualChild(info.contentItem,"copyInvite")))
        compare(fixtures.clipboardText(),code.text)
        const direct=findChild(info,"publicEndpoint")
        compare(direct.text,"")
        compare(info.lookup,false)
        direct.text="office.example.org:51422"
        const button=findChild(info,"saveDns")
        tryCompare(button,"enabled",true)
        reveal(button);verify(fixtures.pressAccessible(button))
        tryVerify(()=>info.rights.dyndns==="office.example.org:51422")
        verify(fixtures.pressAccessible(findChild(info,"copyRoomLink")))
        tryVerify(()=>fixtures.clipboardText().startsWith("https://"))
        verify(!fixtures.clipboardText().includes("example"))
        verify(!/\s/.test(fixtures.clipboardText()))
        compare(info.lookup,false)
        if(imageDirectory.length){
            findChild(info,"channelInfoScroll").contentItem.contentY=0
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/channel-invitation.png"))
        }
        direct.text="https://invalid/path"
        tryCompare(button,"enabled",false)
        verify(!findChild(info,"copyRoomLink").enabled)
        direct.clear()
        verify(fixtures.pressAccessible(button))
        tryCompare(findChild(info,"copyRoomLink"),"enabled",true)
        compare(info.rights.dyndns,"")
        info.close()
    }

    function test_channelAndRequestDetailsCanBeCopied() {
        verify(session.setShowAddresses(true))
        verify(fixtures.startHost())
        const info = openOwnChannelInfo()
        function copy(item) {
            verify(item !== null)
            view.requestActivate()
            tryCompare(view, "active", true)
            item.forceActiveFocus()
            tryCompare(item, "activeFocus", true)
            keySequence(StandardKey.SelectAll)
            keySequence(StandardKey.Copy)
            compare(fixtures.clipboardText(), item.text)
            verify(item.readOnly)
        }
        verify(fixtures.pressAccessible(findChild(info,"inviteEndpoints")))
        let addressCopy
        tryVerify(function() { addressCopy = visualChild(info.contentItem, "copyChannelAddress"); return addressCopy !== null }, 1000, "The address has a direct copy action")
        view.requestActivate(); tryCompare(view, "active", true)
        verify(waitForFrame(info.contentItem))
        const scroller = findChild(info, "channelInfoScroll").contentItem
        scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height, addressCopy.mapToItem(scroller.contentItem,0,0).y-20))
        view.update(); verify(waitForRendering(addressCopy))
        verify(addressCopy.mapToItem(scroller,0,addressCopy.height).y <= scroller.height)
        mouseClick(addressCopy)
        compare(fixtures.clipboardText(), visualChild(info.contentItem, "channelAddress").text)
        copy(visualChild(info.contentItem, "channelAddress"))
        copy(findChild(info, "channelIdentity"))
        info.close()
        tryCompare(info, "visible", false)
        verify(fixtures.startRemoteHost())
        verify(channel.decide(remoteChannel.ownId, false))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.requests.length === 1 })
        const inspect = findChild(view, "inspectRequest")
        tryCompare(inspect, "visible", true)
        view.update(); verify(waitForRendering(inspect))
        mouseClick(inspect)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        verify(fixtures.pressAccessible(findChild(dialog,"revealMemberAddress")))
        for (const name of ["requestName", "requestChannel", "requestAddress", "requestIdentity"])
            copy(findChild(dialog, name))
    }

    function test_internetHelpIsOptionalAndLinksRequireClick() {
        verify(fixtures.startHost())
        const info = openOwnChannelInfo()
        const help = findChild(info, "internetHelp")
        verify(help !== null)
        verify(!help.visible)
        openedLinks.clear()
        verify(fixtures.pressAccessible(findChild(info,"inviteEndpoints")))
        const toggle = findChild(info, "internetHelpToggle")
        reveal(toggle); mouseClick(toggle)
        verify(help.visible)
        compare(openedLinks.count, 0)
        verify(findChild(help, "internetPortHelp").text.includes(channel.servicePort.toString()))
        verify(findChild(help, "internetPortHelp").text.includes("TCP/UDP"))
        for (const link of [["ddnsHelp", "https://www.duckdns.org/why.jsp"],
                            ["vpnHelp", "https://tailscale.com/kb/1017/install"]]) {
            const button = findChild(help, link[0])
            const scroll = findChild(info, "channelInfoScroll")
            reveal(button)
            waitForRendering(button); openedLinks.clear(); mouseClick(button)
            compare(openedLinks.count, 1)
            compare(openedLinks.signalArguments[0][0], link[1])
        }
        info.close(); info.open(); tryCompare(info, "opened", true)
        verify(!help.visible)
    }

    function test_arabicMirrorsSettingsAndKeepsChannelInputUsable() {
        verify(session.setLanguage("ar"))
        view.width = 360; view.height = 520
        view.openSettings(0)
        waitForRendering(view.contentItem)
        const tabs = findChild(view, "settingsSection")
        const first = tabs.itemAt(0), last = tabs.itemAt(3)
        verify(first.x > last.x, "Right-to-left settings start on the right")
        for (const page of [0, 1, 2, 3]) {
            view.settingsPage = page
            waitForRendering(view.contentItem)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/arabic-360-" + page + ".png"))
        }
        verify(session.setLanguage("en"))
        waitForRendering(view.contentItem)
        tryVerify(function() { return tabs.itemAt(0).x < tabs.itemAt(3).x },
                  2000, "English restores left-to-right order")
    }

    function test_audioValidationUsesTheSelectedLanguageAndKeepsTheProfile() {
        verify(session.setLanguage("de"))
        const gain = audio.gainDb
        verify(!audio.setGainDb(100))
        compare(audio.gainDb, gain)
        if (!audio.inputAvailable) return
        compare(audio.inputStatus, "Ungültige Verstärkung oder ungültiger Frequenzbereich")
        verify(session.setLanguage("en"))
        verify(!audio.setGainDb(100))
        compare(audio.inputStatus, "Invalid gain or frequency range")
        compare(audio.gainDb, gain)
    }

    function test_iosAudioSessionCapturesAndCanRestart() {
        if (!nativeCaptureAcceptance) skip("Requires an explicit capture run")
        verify(audio.inputAvailable)
        for(let attempt=0;attempt<2;++attempt) {
            try {
                verify(audio.start())
                tryCompare(audio, "running", true, 5000)
                tryCompare(audio, "spectrumReady", true, 5000)
                verify(audio.inputDb <= 0)
            } finally { verify(audio.stop()) }
            tryCompare(audio, "running", false, 5000)
            compare(audio.spectrumReady, false)
        }
    }

    function test_iosAudioSessionTransmitsWithPlaybackAndMute() {
        if (!nativeCaptureAcceptance) skip("Requires an explicit capture run")
        const packets = createTemporaryObject(audioPacketSpy, test)
        verify(packets.valid)
        verify(audio.inputAvailable)
        verify(audio.outputAvailable)
        try {
            // Open the real output before capture, as when joining while muted.
            verify(fixtures.setAudioVoiceState(true, false))
            for (let attempt = 0; attempt < 2; ++attempt) {
                verify(fixtures.setAudioVoiceState(true, true))
                tryVerify(function() { return packets.count >= 10 }, 5000,
                          "Live capture must produce encoded voice packets")
                verify(audio.voiceSending)
                verify(fixtures.captureSurvivesCallbackPauses(),
                       "Short callback pauses must not repeatedly discard microphone samples")
                verify(fixtures.setAudioVoiceState(true, false))
                compare(audio.voiceSending, false)
                packets.clear()
                view.update()
                verify(waitForRendering(view.contentItem))
                compare(packets.count, 0)
            }
        } finally {
            verify(fixtures.setAudioVoiceState(false, false))
            verify(audio.stop())
        }
    }

    Component { id: audioPacketSpy; SignalSpy { target: audio; signalName: "audioPacket" } }

    function test_languageChangeKeepsSettingsKeyboardFocus() {
        view.openSettings(0)
        tryCompare(findChild(view, "settingsDialog"), "opened", true)
        const tabs = findChild(view, "settingsSection")
        const tab = tabs.itemAt(2)
        view.requestActivate()
        tryCompare(view, "active", true)
        tab.forceActiveFocus()
        tryCompare(tab, "activeFocus", true)
        verify(session.setLanguage("de"))
        verify(tabs.itemAt(2).activeFocus)
        compare(view.settingsPage, 0)
    }

    function test_dialogButtonsFollowTheSelectedLanguage_data() {
        return session.languages.map(function(entry) { return {tag: entry.code, language: entry.code} })
    }
    function test_dialogButtonsFollowTheSelectedLanguage(data) {
        verify(session.setLanguage(data.language))
        view.selectedHost = channel.ownId
        for (const scenario of [["channelInfoDialog", Dialog.Close, "Close"],
                                ["newOwnChannelDialog", Dialog.Cancel, "Cancel"],
                                ["microphonePermissionDialog", Dialog.Cancel, "Cancel"]]) {
            if (scenario[0] === "microphonePermissionDialog") {
                view.openSettings(1)
                tryCompare(findChild(view, "settingsDialog"), "opened", true)
            }
            const dialog = findChild(view, scenario[0])
            verify(dialog)
            dialog.open(); tryCompare(dialog, "opened", true, 5000, scenario[0])
            const button = findChild(dialog, scenario[1] === Dialog.Close ? "closeDetails" : "dialogCancelButton")
            verify(button)
            tryCompare(button, "text", qsTranslate("Channels", scenario[2]))
            verify(session.setLanguage("en"))
            tryCompare(button, "text", scenario[2])
            verify(session.setLanguage(data.language))
            tryCompare(button, "text", qsTranslate("Channels", scenario[2]))
            view.update()
            verify(waitForRendering(button))
            if (imageDirectory.length > 0 && data.language === "ar" && scenario[0] === "channelInfoDialog") {
                verify(fixtures.saveWindow(view, imageDirectory + "/channel-info-ar-buttons.png"))
            }
            dialogRejections.target = scenario[1] === Dialog.Close ? null : dialog
            dialogRejections.clear()
            mouseClick(button)
            tryCompare(dialog, "visible", false)
            compare(dialogRejections.count, scenario[1] === Dialog.Close ? 0 : 1)
        }
    }

    function test_languageChangesInPlaceAndKeepsMicrophoneState() {
        verify(fixtures.startHost())
        view.openSettings(0)
        const language = findChild(view, "languageChoice")
        compare(language.count, session.languages.length)
        verify(session.setMuted(false))
        const germanIndex = session.languages.findIndex(function(entry) { return entry.code === "de" })
        language.currentIndex = germanIndex
        language.activated(germanIndex)
        compare(session.language, "de")
        compare(findChild(view, "themeChoice").textAt(0), "System (automatisch)")
        verify(!session.muted)
        for (const entry of session.languages) {
            verify(session.setLanguage(entry.code))
            waitForRendering(view.contentItem)
            verify(fixtures.textHasGlyphs(entry.label, language.font), entry.code + " language name has missing glyphs")
            const tabs = findChild(view, "settingsSection")
            for (let tab = 0; tab < 4; ++tab) {
                const item = tabs.itemAt(tab)
                verify(fixtures.textHasGlyphs(item.text, item.font), entry.code + " settings tab has missing glyphs: " + item.text)
            }
            for (const size of [[360, 420], [520, 700]]) {
                view.width = size[0]; view.height = size[1]
                for (const page of [0, 1, 2, 3]) {
                    view.settingsPage = page
                    waitForRendering(view.contentItem)
                    if (imageDirectory.length > 0 && page < 2) verify(fixtures.saveWindow(view,
                        imageDirectory + "/language-" + entry.code + "-" + size[0] + "-" + page + ".png"))
                }
                const info = openOwnChannelInfo()
                openRoomSection("roomPreferences")
                const lifetime = findChild(info, "messageLifetimeLabel")
                tryCompare(lifetime,"visible",true)
                waitForRendering(info.contentItem)
                verify(lifetime.contentWidth <= lifetime.width + 1, entry.code + " lifetime width")
                verify(lifetime.contentHeight <= lifetime.height + 1, entry.code + " lifetime height")
                if (imageDirectory.length > 0 && ["de", "ar"].includes(entry.code)) verify(fixtures.saveWindow(view,
                    imageDirectory + "/channel-info-" + entry.code + "-" + size[0] + ".png"))
                info.close(); view.openSettings(0)
            }
            verify(!session.muted)
        }
        verify(session.setLanguage("de"))
        for (const size of [[360, 420], [520, 700]]) {
            view.width = size[0]; view.height = size[1]
            for (const page of [0, 1, 2, 3]) {
                view.settingsPage = page
                waitForRendering(view.contentItem)
                if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/german-" + size[0] + "-" + page + ".png"))
            }
        }
        view.settingsPage = 0
        language.currentIndex = 0
        language.activated(0)
        compare(session.language, "en")
        compare(findChild(view, "themeChoice").textAt(0), "System (automatic)")
        verify(!session.muted)
    }

    function test_addChannelListScrollsAndOnlyOffersNewEndpoints() {
        verify(fixtures.startHost())
        verify(fixtures.advertiseNearbyChannels(48))
        const dialog = findChild(view, "discoverDialog")
        const list = findChild(view, "discoveryList")
        dialog.open()
        tryVerify(function() { return list.count >= 48 })
        tryVerify(function() { return list.count === channel.availableHosts.length }, 2000,
            "Wait for the coalesced discovery list to include the latest announcement")
        let endpoints = {}, ids = {}
        for (const host of channel.savedChannels) ids[host.id] = true
        for (const host of list.model) {
            verify(!ids[host.id], "Saved host must not be offered again")
            const endpoint = host.address + ":" + host.port
            verify(!endpoints[endpoint], "An endpoint may appear only once")
            endpoints[endpoint] = true
        }
        for (const size of [[360, 420], [520, 700]]) {
            view.width = size[0]; view.height = size[1]
            waitForRendering(dialog.contentItem)
            verify(list.height > 0 && list.contentHeight > list.height)
            list.positionViewAtEnd()
            tryVerify(function() { return list.contentY > 0 && list.atYEnd })
            // Keep the anchor away from the bottom clamp when deduplication
            // removes an endpoint or another local app stops announcing.
            list.positionViewAtIndex(list.model.findIndex(function(host) { return host.id === "7020".padStart(64, "0") }), ListView.Beginning)
            waitForRendering(list)
            const visibleIndex = list.indexAt(1, list.contentY + list.spacing + 1)
            verify(visibleIndex >= 0)
            const visibleId = list.model[visibleIndex].id
            const visibleOffset = list.itemAtIndex(visibleIndex).y - list.contentY
            const prefix = "Nearby refreshed " + size[0]
            verify(fixtures.advertiseNearbyChannels(48, prefix))
            tryVerify(function() {
                return list.model.some(function(host) { return host.id === "702f".padStart(64, "0") && host.name.startsWith(prefix) })
            }, 3000, "Wait for refreshed network announcements to reach the visible list")
            waitForRendering(list)
            const refreshedIndex = list.model.findIndex(function(host) { return host.id === visibleId })
            verify(refreshedIndex >= 0)
            compare(list.itemAtIndex(refreshedIndex).y - list.contentY, visibleOffset,
                "Discovery refresh keeps the visible entry anchored, including when other apps announce channels")
            if (size[0] === 360) {
                const anchorIndex = list.indexAt(1, list.contentY + list.spacing + 1)
                verify(anchorIndex >= 0)
                const anchorId = list.model[anchorIndex].id
                const positionBefore = list.itemAtIndex(anchorIndex).y - list.contentY
                verify(fixtures.advertiseNearbyChannels(49))
                tryVerify(function() {
                    return list.model.some(function(host) { return host.id === "7030".padStart(64, "0") && host.port === 40048 })
                }, 3000, "Wait for the new endpoint, not announcements from unrelated local apps")
                waitForRendering(list)
                const nextIndex = list.model.findIndex(function(host) { return host.id === anchorId })
                verify(nextIndex >= 0)
                const anchor = list.itemAtIndex(nextIndex)
                verify(anchor !== null)
                compare(anchor.y - list.contentY, positionBefore, "A new channel must not move the currently visible entry")
            }
            list.positionViewAtEnd()
            tryVerify(function() { return list.atYEnd })
            const lastId = list.model[list.count - 1].id
            tryVerify(function() { return findChild(list, "discovered_" + lastId) !== null })
            const last = findChild(list, "discovered_" + lastId)
            verify(last !== null)
            compare(findChild(last, "addDiscovered_" + lastId).text, "Add")
            waitForRendering(last)
            const lastItem = list.itemAtIndex(list.count - 1)
            verify(lastItem !== null)
            const positionY = lastItem.y - list.contentY
            verify(positionY >= -1 && positionY + lastItem.height <= list.height + 1,
                JSON.stringify({view: size, positionY: positionY, rowHeight: lastItem.height,
                    listHeight: list.height, contentY: list.contentY, contentHeight: list.contentHeight,
                    atEnd: list.atYEnd, lastId: lastId, currentLast: list.model[list.count - 1].id,
                    searching: channel.discoverySearching, error: channel.discoveryError}))
            const address = findChild(view, "directAddress")
            const point = address.mapToItem(dialog.contentItem, 0, 0)
            verify(point.y >= 0 && point.y + address.height <= dialog.contentItem.height)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/add-channel-scroll-" + size[0] + ".png"))
        }
    }

    function test_desktopNotificationToggleWaitsForPermission_data() {
        return [{tag: "compact", width: 360, height: 440, scale: 100},
                {tag: "large", width: 1100, height: 820, scale: 100},
                {tag: "accessible", width: 400, height: 600, scale: 150}]
    }
    function test_desktopNotificationToggleWaitsForPermission(data) {
        view.width = data.width; view.height = data.height
        session.setTextScale(data.scale)
        const toggle = findChild(view, "desktopNotificationsToggle")
        reveal(toggle)
        verify(toggle.visible)
        verify(fixtures.activateAccessibility(), "Activate assistive access after creating the control")
        compare(fixtures.accessibleToggleState(toggle).role, Accessible.CheckBox,
            "The native accessibility role must expose this as an on/off control")
        verify(fixtures.accessibleToggleState(toggle).checkable)
        verify(!fixtures.accessibleToggleState(toggle).checked)
        verify(toggle.Accessible.checkable, "Assistive technology must expose an on/off state")
        verify(!toggle.Accessible.checked)
        verify(!toggle.checked)
        fixtures.deferNotificationPermission(true)
        mouseClick(toggle)
        compare(fixtures.desktopNotificationState().requests, 1)
        verify(!toggle.checked, "The switch stays off while macOS has not granted access")
        verify(!toggle.enabled)
        verify(fixtures.completeNotificationPermission(false))
        tryCompare(toggle, "enabled", true)
        verify(!toggle.checked)
        compare(fixtures.desktopNotificationState().settings, 1)
        const error = findChild(view, "desktopNotificationsError")
        verify(error.visible)
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/notifications-denied-" + data.tag + ".png"))
        // Returning from Settings observes the current permission without another prompt.
        verify(fixtures.completeNotificationPermission(true))
        tryCompare(toggle, "checked", true)
        verify(fixtures.accessibleToggleState(toggle).checked,
            "Screen readers must receive the authorized on state")
        verify(toggle.Accessible.checked)
        verify(!error.visible)
        compare(fixtures.desktopNotificationState().requests, 1)
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/notifications-enabled-" + data.tag + ".png"))
        verify(fixtures.completeNotificationPermission(false))
        tryCompare(toggle, "checked", false)
        compare(fixtures.desktopNotificationState().settings, 1, "Revocation does not reopen Settings")
        verify(fixtures.completeNotificationPermission(true))
        verify(fixtures.toggleAccessible(toggle))
        tryCompare(toggle, "checked", false)
        verify(!session.desktopNotifications)
    }

    function test_desktopNotificationsCanBeCancelledWhileSystemAccessIsRevoked() {
        const toggle = findChild(view, "desktopNotificationsToggle")
        reveal(toggle)
        mouseClick(toggle)
        tryCompare(toggle, "checked", true)
        verify(fixtures.completeNotificationPermission(false))
        tryCompare(toggle, "checked", false)
        verify(session.desktopNotifications, "The app opt-in survives a system permission change")

        const cancel = findChild(view, "cancelDesktopNotifications")
        verify(cancel && cancel.visible, "The user must be able to cancel the saved opt-in")
        reveal(cancel)
        mouseClick(cancel)
        verify(!session.desktopNotifications)
        verify(!cancel.visible)
        verify(fixtures.completeNotificationPermission(true))
        verify(!toggle.checked, "A later system grant must not restore a cancelled opt-in")
        compare(fixtures.desktopNotificationState().requests, 1)
        compare(fixtures.desktopNotificationState().settings, 0)
    }

    function test_desktopBannersUseFreshChatsAndInvitationsWithVoiceAndSoundsMuted() {
        const events = session.eventSounds, deafened = session.deafened
        try {
            verify(session.setEventSounds(false)); verify(session.setDeafened(true))
            verify(fixtures.bindFeedback())
            verify(desktopNotifications.setEnabled(true))
            verify(fixtures.startHost())
            verify(channel.decide(remoteChannel.ownId, true))
            verify(channel.joinSaved(channel.ownId))
            verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(() => channel.chatReady && remoteChannel.chatReady && channel.joined && remoteChannel.joined)
            const banners = () => fixtures.desktopNotificationState().banners
            compare(banners().length, 0, "Joining is not an ordinary desktop message")
            verify(remoteChannel.sendChat("**Hello** from another person"))
            tryVerify(() => banners().length === 1)
            compare(banners()[0].body, "Hello from another person")
            verify(channel.sendChat("My reply")); tryCompare(channel, "chatPending", false)
            verify(channel.refreshChat()); tryCompare(channel, "historyLoading", false)
            compare(banners().length, 1, "Own messages and history are silent")
            verify(channel.leave()); tryCompare(channel, "joined", false)
            verify(remoteChannel.sendChat("Text without voice"))
            tryVerify(() => banners().length === 2)
            verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
            verify(remoteChannel.gameAction("start", {id: "", round: 0}))
            tryVerify(() => channel.games.length === 1 && banners().length === 3)
            compare(banners()[2].title, "Elements")
            verify(banners()[2].body.includes(remoteSession.userName))
            const game = channel.games[0]
            verify(channel.gameAction("join", {id: game.id, round: 1}))
            tryVerify(() => channel.currentGame.players && channel.currentGame.players.length === 2)
            compare(banners().length, 3, "Game updates do not repeat the invitation")
            verify(channel.gameAction("leave", {id: game.id, round: 1}))
            tryVerify(() => channel.currentGame.phase === "finished")
            verify(desktopNotifications.setEnabled(false))
            verify(remoteChannel.sendChat("Notifications are off")); tryCompare(remoteChannel, "chatPending", false)
            tryVerify(() => channel.messages.some(m => m.text === "Notifications are off"))
            compare(banners().length, 3)
        } finally {
            fixtures.unbindFeedback()
            session.setEventSounds(events); session.setDeafened(deafened)
        }
    }

    function test_desktopBannersIncludeRequestsAndTheirDecisions_data() {
        return [{tag: "accepted", accepted: true}, {tag: "rejected", accepted: false}]
    }
    function test_desktopBannersIncludeRequestsAndTheirDecisions(data) {
        const events = session.eventSounds
        try {
            verify(session.setEventSounds(false))
            verify(fixtures.bindFeedback()); verify(desktopNotifications.setEnabled(true))
            verify(fixtures.startHost())
            verify(channel.decide(remoteChannel.ownId, false))
            verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            const banners = () => fixtures.desktopNotificationState().banners
            tryVerify(() => channel.requests.length === 1 && banners().length === 1)
            verify(banners()[0].body.includes(remoteSession.userName))
            verify(channel.decide(remoteChannel.ownId, data.accepted))
            tryVerify(() => banners().length === 2)
            verify(banners()[1].body.includes(data.accepted ? "approved" : "Rejected"))
            // Verify the same decision at the requester, through the other real host.
            verify(fixtures.startRemoteHost())
            verify(remoteChannel.decide(channel.ownId, false))
            verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
            tryVerify(() => remoteChannel.requests.length === 1)
            verify(remoteChannel.decide(channel.ownId, data.accepted))
            tryVerify(() => banners().length === 3)
            verify(banners()[2].body.includes(data.accepted ? "approved" : "Rejected"))
        } finally {
            fixtures.unbindFeedback(); session.setEventSounds(events)
        }
    }

    function test_platformSpecificLanguageControls() {
        const apple = Qt.platform.os === "osx" || Qt.platform.os === "ios"
        const speech = apple || Qt.platform.os === "windows"
        compare(audio.speechAvailable, speech)
        compare(audio.language.supported, apple)
        if (!speech) {
            compare(audio.language.voices.length, 0)
            verify(!audio.readBotMessages)
            verify(!audio.setReadBotMessages(true))
            verify(!audio.setBotVoice("system"))
        }
        view.openSettings(2)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        compare(findChild(settings, "readBotMessages").visible, speech)
        if (!speech) {
            for (const name of ["botVoiceChoice", "botVoiceName", "botVoiceDownloadHint", "botVoiceSettings"])
                verify(!findChild(settings, name).visible, name + " must be hidden without native speech")
        }
        for (const name of ["playbackVolume", "musicVolume", "notificationVolume"])
            verify(findChild(settings, name).visible)
        settings.close()

        view.memberOptions({id: "platform-test-member", name: "Robin"}, channel.ownId)
        const member = findChild(view, "requestInfoDialog")
        tryCompare(member, "opened", true)
        verify(findChild(member, "memberLanguageControls") === null)
        verify(findChild(member, "languageSystemSettings") === null)
        verify(findChild(member, "memberVolume").visible)
        member.close()

        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true
        verify(findChild(view, "translateDraft") === null)
        view.selectedHost = channel.ownId
        const menu = findChild(view, "channelInfoDialog")
        menu.open(); tryCompare(menu, "opened", true)
        openRoomSection("devicePreferences")
        compare(findChild(view, "channelTranslationControls").visible, audio.language.available)
        if (!audio.language.available) {
            for (const name of ["channelTranslateMessages", "channelTranslateVoice", "channelOutgoingLanguage", "channelVoiceLanguage"]) {
                const option = findChild(view, name)
                verify(option === null || !option.visible, name + " must be hidden without local translation")
            }
        }
    }

    function test_unavailableTranslationPreferencesDoNotBlockChat() {
        if (nativeTranslationExpected) tryCompare(audio.language, "available", true, 15000)
        if (audio.language.available) return
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true
        // A profile can retain translation choices from a supported device.
        verify(audio.language.configureChannel(channel.ownId, true, "de", true, "de"))
        const panel = findChild(view, "chatPanel")
        const draft = findChild(panel, "chatDraft")
        const send = findChild(panel, "sendChat")
        const message = "Send original text when local translation is unavailable."
        try {
            draft.text = message
            tryCompare(send, "enabled", true)
            verify(fixtures.pressAccessible(send))
            tryCompare(draft, "text", "")
            tryVerify(function() { return channel.messages.some(m => m.text === message) })
        } finally {
            verify(audio.language.configureChannel(channel.ownId, false, "", false, ""))
        }
    }

    function test_dockPreferenceIsMacOnlyAndKeepsVoiceState() {
        view.openSettings(0)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const choice = findChild(settings, "showInDock")
        verify(choice !== null)
        compare(choice.visible, Qt.platform.os === "osx")
        if (!choice.visible) return
        const original = session.showInDock
        const muted = session.muted
        try {
            choice.checked = !original; choice.clicked()
            compare(session.showInDock, !original)
            compare(session.muted, muted)
            settings.close(); view.openSettings(0)
            tryCompare(settings, "opened", true)
            compare(choice.checked, !original)
        } finally { session.setShowInDock(original) }
    }

    function test_botVoiceCanBeSelectedAndReturnedToAutomatic() {
        if (!audio.speechAvailable || !audio.outputAvailable) return
        const enabled = audio.readBotMessages
        const previousLanguage = session.language
        const previousVoice = audio.botVoiceId
        try {
            verify(audio.setReadBotMessages(true))
            view.openSettings(2)
            const settings = findChild(view, "settingsDialog")
            tryCompare(settings, "opened", true)
            const choice = findChild(settings, "botVoiceChoice")
            verify(choice !== null, "Bot narration needs an installed-voice selector")
            verify(audio.setBotVoice(""))
            compare(choice.currentIndex, 0)
            verify(choice.count > 2, "Native speech test requires an installed voice")
            const selected = choice.model[2].id
            choice.currentIndex = 2; choice.activated(2)
            compare(audio.botVoiceId, selected)
            compare(audio.botVoice.id, selected)
            verify(!findChild(settings, "botVoiceDownloadHint").visible, "An explicit installed voice must not prompt another download")
            compare(fixtures.reloadedBotVoice(), selected)
            verify(session.setLanguage("de"))
            compare(audio.botVoice.id, selected)
            verify(!audio.setBotVoice("not-an-installed-voice"))
            compare(audio.botVoiceId, selected)
            settings.close(); view.openSettings(2)
            tryCompare(settings, "opened", true)
            compare(choice.model[choice.currentIndex].id, selected)
            choice.currentIndex = 0; choice.activated(0)
            compare(audio.botVoiceId, "")
            compare(fixtures.reloadedBotVoice(), "")
            const available = audio.language.voices.filter(v => v.language.split("-")[0] === "de" && !v.novelty && !v.personal)
            if (available.length) compare(audio.botVoice.language.split("-")[0], "de")
            else compare(audio.botVoice.id, undefined)
            verify(audio.setReadBotMessages(false))
            verify(!choice.visible)
            settings.close()
        } finally {
            if (previousVoice !== undefined) audio.setBotVoice(previousVoice)
            session.setLanguage(previousLanguage)
            audio.setReadBotMessages(enabled)
        }
    }

    function test_botVoiceSystemDefaultPersistsWithoutPinningItsVoice() {
        if (!audio.speechAvailable || !audio.outputAvailable) return
        const enabled = audio.readBotMessages
        const previousLanguage = session.language
        const previousVoice = audio.botVoiceId
        try {
            verify(audio.setReadBotMessages(true))
            view.openSettings(2)
            const settings = findChild(view, "settingsDialog")
            tryCompare(settings, "opened", true)
            const choice = findChild(settings, "botVoiceChoice")
            const index = choice.model.findIndex(v => v.id === "system")
            verify(index >= 0, "Bot voice must offer the macOS/iOS system choice")
            choice.currentIndex = index; choice.activated(index)
            compare(audio.botVoiceId, "system")
            compare(fixtures.reloadedBotVoice(), "system", "Restart must retain the mode, not the current voice ID")
            const current = audio.language.voices.find(v => v.systemDefault && !v.personal)
            compare(audio.botVoice.id, current ? current.id : undefined)
            verify(session.setLanguage(previousLanguage === "de" ? "en" : "de"))
            compare(audio.botVoice.id, current ? current.id : undefined, "System voice is independent of the app language")
            compare(audio.botVoiceId, "system")
            compare(findChild(settings, "botVoiceName").visible, !!current)
            if (imageDirectory.length > 0) {
                verify(waitForRendering(view.contentItem))
                tryVerify(function() {
                    const mark = fixtures.renderedColor(choice.indicator, 9, 11)
                    const background = fixtures.renderedColor(choice.indicator, 1, 1)
                    return Math.abs(mark.r - background.r) + Math.abs(mark.g - background.g)
                        + Math.abs(mark.b - background.b) > 0.15
                }, 1000, "Wait for the voice selector icon to finish painting before capture")
                verify(fixtures.saveWindow(view, imageDirectory + "/bot-system-voice.png"))
            }
            verify(!audio.setBotVoice("missing-system-voice"))
            compare(audio.botVoiceId, "system")
            settings.close(); view.openSettings(2)
            tryCompare(settings, "opened", true)
            compare(choice.model[choice.currentIndex].id, "system")
            verify(audio.setBotVoice(""))
            compare(fixtures.reloadedBotVoice(), "")
            settings.close()
        } finally {
            audio.setBotVoice(previousVoice)
            session.setLanguage(previousLanguage)
            audio.setReadBotMessages(enabled)
        }
    }

    function test_botVoiceFollowsAppLanguage() {
        if (!audio.speechAvailable) return
        verify(audio.botVoice !== undefined, "Bot voice must expose the voice selected for the app language")
        const previousLanguage = session.language
        try {
            for (const language of ["en", "de", "en"]) {
                verify(session.setLanguage(language))
                const available = audio.language.voices.filter(v => v.language.split("-")[0] === language && !v.novelty && !v.personal)
                if (available.length) {
                    tryVerify(() => audio.botVoice.language && audio.botVoice.language.split("-")[0] === language)
                    compare(audio.botVoice.quality, Math.max(...available.map(v => v.quality)))
                } else compare(audio.botVoice.id, undefined)
            }
        } finally { session.setLanguage(previousLanguage) }
    }

    function test_botVoiceDownloadSettingsAndOptIn() {
        if (!audio.speechAvailable || !audio.outputAvailable) return
        const enabled = audio.readBotMessages
        const previousLanguage = session.language
        try {
            verify(audio.setReadBotMessages(true))
            view.openSettings(2)
            const settings = findChild(view, "settingsDialog")
            tryCompare(settings, "opened", true)
            const name = findChild(settings, "botVoiceName")
            const hint = findChild(settings, "botVoiceDownloadHint")
            const button = findChild(settings, "botVoiceSettings")
            for (const language of ["en", "pcm"]) {
                verify(session.setLanguage(language))
                compare(hint.visible, Qt.platform.os !== "windows" && !(audio.botVoice.quality >= 2))
                compare(name.visible, !!audio.botVoice.name)
                if (name.visible) verify(name.text.indexOf(audio.botVoice.name) !== -1)
                if (!audio.botVoice.id) verify(!fixtures.acceptsBotMessage("Ari joined.", true, false))
            }
            openedLinks.clear()
            const scroll = findChild(settings, "audioSettingsScroll").contentItem
            tryVerify(function() {
                waitForRendering(scroll)
                const point = button.mapToItem(scroll, 0, 0)
                scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                    scroll.contentY + point.y - (scroll.height - button.height) / 2))
                const visible = button.mapToItem(scroll, 0, 0)
                return visible.y >= 0 && visible.y + button.height <= scroll.height
            }, 5000, "Voice settings must be inside the scroll viewport before clicking")
            mouseClick(button)
            tryCompare(openedLinks, "count", 1)
            compare(openedLinks.signalArguments[0][0], Qt.platform.os === "ios"
                ? "https://support.apple.com/111798"
                : Qt.platform.os === "windows" ? "ms-settings:speech"
                : "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent")
            verify(audio.setReadBotMessages(false))
            verify(!hint.visible && !name.visible && !button.visible)
            settings.close()
        } finally {
            session.setLanguage(previousLanguage)
            audio.setReadBotMessages(enabled)
        }
    }

    function test_botSpeechRespectsAppVolumeAndOptInWhileVoiceIsMuted() {
        if (!deviceAudioTests) skip("Requires device audio")
        if (!audio.outputAvailable || !audio.speechAvailable) {
            verify(!audio.setReadBotMessages(true))
            verify(!fixtures.acceptsBotMessage("Ari joined.", true, false))
            return
        }
        const enabled = audio.readBotMessages
        const volume = audio.notificationVolume
        try {
            verify(audio.setNotificationVolume(0.5))
            verify(audio.setReadBotMessages(false))
            verify(!fixtures.acceptsBotMessage("Ari joined.", true, false))
            verify(audio.setReadBotMessages(true))
            verify(fixtures.acceptsBotMessage("Ari joined.", false, false), "App events must be spoken without an active voice connection")
            verify(fixtures.acceptsBotMessage("Ari joined.", true, true))
            verify(fixtures.acceptsBotMessage("Ari joined.", true, false))
            verify(!fixtures.acceptsBotMessage("   ", true, false))
            verify(audio.setNotificationVolume(0))
            verify(!fixtures.acceptsBotMessage("Ari joined.", true, false))
            verify(audio.setNotificationVolume(0.5))
            verify(fixtures.acceptsBotMessage("Ari joined.", true, false))
        } finally {
            audio.setReadBotMessages(enabled)
            audio.setNotificationVolume(volume)
        }
    }

    function test_audioSettingsKeepInputAndOutputDiagnosticsSeparate() {
        view.openSettings(2)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const panel = findChild(settings, "audioSettings")
        function showsText(item, text) {
            if (!item.visible) return false
            if (item.text === text) return true
            for (const child of item.children || []) if (showsText(child, text)) return true
            return false
        }
        verify(audio.stop())
        verify(!showsText(panel, "Microphone preview is off."), "Output must not show the microphone status")
        verify(!audio.selectOutput("missing-output-device"))
        verify(showsText(panel, "The selected audio device is no longer available."))
        verify(audio.stop())
        verify(showsText(panel, "The selected audio device is no longer available."), "Stopping input must not hide an output error")
        view.settingsPage = 1
        verify(audio.stop())
        verify(showsText(panel, "Microphone preview is off."))
        verify(!showsText(panel, "The selected audio device is no longer available."))
        view.settingsPage = 2
        const muted = session.deafened
        try {
            verify(session.setDeafened(true))
            const enable = findChild(settings, "enableOutput")
            tryCompare(enable, "visible", true)
            compare(enable.text, "Enable speakers")
            findChild(settings, "audioSettingsScroll").contentItem.contentY = 0
            waitForRendering(enable)
            mouseClick(enable)
            tryCompare(session, "deafened", false)
            verify(!enable.visible)
        } finally { session.setDeafened(muted) }
        verify(audio.selectOutput(""))
        compare(audio.outputStatus, "")
    }

    function test_audioTabSwitchStartsAtDeviceSelection() {
        view.width = 460; view.height = 360
        view.openSettings(1)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const scroll = findChild(settings, "audioSettingsScroll").contentItem
        for (const page of [2, 1, 2]) {
            tryVerify(function() { return scroll.contentHeight > scroll.height + 40 })
            scroll.contentY = scroll.contentHeight - scroll.height
            verify(scroll.contentY > 40)
            mouseClick(findChild(settings, "settingsSection").itemAt(page))
            tryCompare(view, "settingsPage", page)
            tryCompare(scroll, "contentY", 0)
        }
    }

    function test_outputControlsRemainIndependentAndReachable() {
        view.width = 480; view.height = 640
        view.openSettings(2)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const names = ["playbackVolume", "musicVolume", "notificationVolume"]
        const original = [audio.outputVolume, audio.musicVolume, audio.notificationVolume]
        if (audio.outputAvailable) {
            try {
                for (let i = 0; i < names.length; ++i) {
                    const slider = findChild(settings, names[i])
                    findChild(slider, "valueControl").value = 0
                    const levels = [audio.outputVolume, audio.musicVolume, audio.notificationVolume]
                    for (let j = 0; j < names.length; ++j) compare(levels[j], j <= i ? 0 : original[j])
                }
            } finally {
                audio.setOutputVolume(original[0]); audio.setMusicVolume(original[1]); audio.setNotificationVolume(original[2])
            }
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/output-settings.png"))
        view.width = 360; view.height = 360
        const scroll = findChild(settings, "audioSettingsScroll")
        const flick = scroll.contentItem
        const target = findChild(settings, audio.speechAvailable ? "readBotMessages" : "notificationVolume")
        tryVerify(function() {
            waitForRendering(flick)
            const position = target.mapToItem(flick, 0, 0)
            flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height,
                flick.contentY + position.y - (flick.height - target.height) / 2))
            const visible = target.mapToItem(flick, 0, 0)
            return visible.y >= 0 && visible.y + target.height <= flick.height
        }, 5000, "The last output control remains reachable after resizing")
    }

    function test_settingsContainProfileAndAudioInTheChannelWindow() {
        verify(findChild(view, "editDisplayName") === null, "Profile belongs in settings")
        verify(findChild(view, "hostSettings") === null, "One settings entry is sufficient")
        view.openSettings(0)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const portraits=findChild(settings,"avatarShelf")
        tryVerify(()=>portraits.visible && !!portraits.currentItem &&
            portraits.currentItem.objectName==="avatarChoice_"+session.avatar)
        verify(session.available)
        view.settingsPage = 1
        tryCompare(session, "available", true)
        verify(findChild(settings, "previewMicrophone") === null, "Input tab owns preview")
        verify(findChild(settings, "guidedTest") === null, "Input settings need no recording wizard")
        verify(findChild(view, "recordingDialog") === null)
        view.settingsPage = 2
        verify(session.available)
        for (const name of ["playbackVolume", "musicVolume", "notificationVolume"])
            verify(findChild(settings, name) !== null, "Output slider: " + name)
        const speech = findChild(settings, "readBotMessages")
        compare(speech.visible, audio.speechAvailable)
        view.settingsPage = 0
        tryCompare(session, "available", true)
        verify(!audio.running)
        for (const size of [[360, 360], [900, 760]]) {
            view.width = size[0]; view.height = size[1]
            for (const page of [0, 1, 2, 3]) {
                view.settingsPage = page
                waitForRendering(settings.contentItem)
                verify(settings.width <= view.width && settings.height <= view.height)
                const choice = findChild(settings, "settingsSection")
                verify(choice.width > 0 && choice.width <= view.width)
                if (imageDirectory.length > 0 && (page === 1 || page === 2))
                    verify(fixtures.saveWindow(view, imageDirectory + (page === 1 ? "/input-settings-" : "/output-settings-") + size[0] + ".png"))
            }
        }
        settings.close()
        tryCompare(session, "available", true)
    }

    function test_profileIdentityImportShowsPreviewCancelAndSuccess_data() {
        return [{tag: "normal", scale: 100}, {tag: "large-text", scale: 200}]
    }
    function test_profileIdentityImportShowsPreviewCancelAndSuccess(data) {
        session.setTextScale(data.scale)
        view.width = 360; view.height = 500
        view.openSettings(0)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        const section = findChild(settings, "teamSpeakIdentity")
        const scroll = findChild(settings, "settingsScroll").contentItem
        const button = findChild(settings, "importTeamSpeakIdentity")
        verify(button.enabled)
        tryVerify(function() { return button.x >= 0 && button.x + button.width <= section.width + 1 })
        const original = channel.teamSpeakIdentityId()
        section.prepare(fixtures.identityExportFile(false))
        verify(section.failed)
        verify(findChild(section, "identityImportFeedback").visible)
        verify(!findChild(section, "confirmIdentityImport").visible)
        compare(channel.teamSpeakIdentityId(), original)
        section.prepare(fixtures.identityExportFile(true))
        verify(!section.failed)
        const uid = section.preview.uid
        verify(uid.length > 0)
        compare(findChild(section, "teamSpeakIdentityUid").text, uid)
        compare(channel.teamSpeakIdentityId(), original)
        for (const name of ["cancelIdentityImport", "confirmIdentityImport"]) {
            if (name === "confirmIdentityImport") section.prepare(fixtures.identityExportFile(true))
            const control = findChild(section, name)
            tryVerify(function() {
                view.update()
                const position = control.mapToItem(scroll, 0, 0)
                scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                    scroll.contentY + position.y - (scroll.height - control.height) / 2))
                const visible = control.mapToItem(scroll, 0, 0)
                return visible.y >= 0 && visible.y + control.height <= scroll.height
            })
            mouseClick(control)
            tryVerify(function() { return !section.preview.uid })
            compare(channel.teamSpeakIdentityId(), name === "cancelIdentityImport" ? original : uid)
        }
        verify(!section.failed)
        verify(findChild(section, "identityImportFeedback").visible)
        settings.close()
        tryCompare(settings, "opened", false)
        view.openSettings(0)
        tryCompare(settings, "opened", true)
        compare(section.currentUid, uid)
        compare(section.feedback, "")
        section.prepare(fixtures.identityExportFile(true))
        settings.close()
        tryCompare(settings, "opened", false)
        verify(!channel.confirmTeamSpeakIdentityImport())
    }

    function test_channelInfoOwnsConfigurationWithoutChangingVoiceOrForeignHosts() {
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(fixtures.waitForVoiceJoin(channel.ownId), channel.status)
        session.setMuted(false)
        const settings = findChild(view, "settingsDialog")
        view.openSettings(0)
        compare(findChild(settings, "settingsSection").count, 4)
        verify(findChild(settings, "hostPage") === null)
        view.closeSettings()
        tryCompare(settings, "visible", false)
        view.selectedHost = channel.ownId
        const info = findChild(view, "channelInfoDialog")
        info.open(); tryCompare(info, "opened", true)
        verify(session.transmissionAllowed && session.available)
        const name = findChild(info, "channelName")
        verify(waitForFrame(view.contentItem))
        mouseClick(findChild(info,"roomPreferences"))
        verify(name && name.visible && name.enabled)
        const previousName = channel.channelName
        openRoomSection("roomPreferences")
        reveal(name)
        view.requestActivate()
        tryCompare(view, "active", true)
        mouseClick(name)
        tryCompare(name, "activeFocus", true)
        name.text = "Shared room"
        const ttl = findChild(info, "messageLifetime")
        reveal(ttl)
        mouseClick(ttl)
        ttl.popup.close()
        compare(channel.channelName, "Shared room")
        ttl.currentIndex = 1; ttl.activated(1)
        compare(channel.messageLifetimeDays, 7)
        const autoJoin = findChild(info, "channelInfoAutoJoin")
        openRoomSection("devicePreferences")
        reveal(autoJoin)
        const previousAutoJoin = autoJoin.checked
        // Exercise the checkbox through its visual control, including its binding.
        mouseClick(autoJoin)
        compare(autoJoin.checked, !previousAutoJoin)
        for (const size of [[520, 700], [360, 360]]) {
            view.width = size[0]; view.height = size[1]
            waitForRendering(info.contentItem)
            const scroll = findChild(info, "channelInfoScroll")
            if (size[0] === 360) verify(scroll.contentItem.contentHeight > scroll.contentItem.height)
            scroll.contentItem.contentY = scroll.contentItem.contentHeight - scroll.contentItem.height
            verify(info.width <= view.width && info.height <= view.height)
            scroll.contentItem.contentY = 0
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-info-own-" + size[0] + ".png"))
        }
        info.close()
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatHostId", remoteChannel.ownId)
        tryCompare(channel, "chatReady", true)
        view.selectedHost = remoteChannel.ownId
        info.open(); tryCompare(info, "opened", true)
        verify(!findChild(info, "hostPage").visible)
        verify(!name.enabled)
        view.width = 520; view.height = 700
        waitForRendering(info.contentItem)
        const guestLink = findChild(info, "copyRoomLink")
        tryVerify(() => guestLink.visible && guestLink.enabled)
        verify(fixtures.pressAccessible(guestLink))
        compare(fixtures.clipboardText(), channel.channelInvitation(remoteChannel.ownId, info.addresses[0]).link)
        verify(waitForFrame(view.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-info-foreign.png"))
        verify(session.transmissionAllowed && session.available)
        compare(channel.joinedHostId, channel.ownId)
        verify(channel.setChannelName(previousName))
        verify(channel.setMessageLifetimeDays(1))
        verify(channel.setAutoJoin(channel.ownId, previousAutoJoin))
    }

    function test_inputTabOwnsPreviewWithoutChangingTransmission() {
        verify(previewRequests.valid)
        session.setMuted(false)
        view.openSettings(0)
        previewRequests.clear()
        view.settingsPage = 1
        tryVerify(function() { return previewRequests.count > 0 })
        compare(previewRequests.signalArguments[previewRequests.count - 1][0], true)
        verify(session.available)
        view.settingsPage = 2
        compare(previewRequests.signalArguments[previewRequests.count - 1][0], false)
        verify(session.available)
        view.settingsPage = 1
        compare(previewRequests.signalArguments[previewRequests.count - 1][0], true)
        view.closeSettings()
        tryCompare(session, "available", true)
        compare(previewRequests.signalArguments[previewRequests.count - 1][0], false)
        verify(!session.muted)
    }

    function test_voiceActivationAndPttAreExclusiveAndThresholdEditsDisableAuto() {
        view.openSettings(1)
        const ptt = findChild(view, "pushToTalkMode")
        verify(ptt && ptt.indicator.width > ptt.indicator.height, "A switch, not a radio button")
        verify(!session.pushToTalk && !ptt.checked)
        reveal(ptt); mouseClick(ptt)
        verify(session.pushToTalk && ptt.checked)
        mouseClick(ptt)
        verify(!session.pushToTalk && !ptt.checked, "Off returns to voice activation")
        ptt.forceActiveFocus(); keyClick(Qt.Key_Space)
        verify(session.pushToTalk && ptt.checked)
        keyClick(Qt.Key_Space)
        verify(!session.pushToTalk && !ptt.checked)
        const threshold = findChild(view, "voiceThreshold")
        verify(threshold)
        verify(findChild(view, "voiceMeter") === null, "One editable meter replaces duplicated level and threshold controls")
        if (!audio.inputAvailable) { verify(!threshold.enabled); return }
        const original = audio.activationThresholdDb, wasAuto = audio.activationAutomatic
        try {
            const automatic = findChild(threshold, "automaticControl")
            audio.setActivationAutomatic(true)
            compare(automatic.checked, true)
            findChild(threshold, "valueControl").value = -32
            compare(audio.activationAutomatic, false)
            compare(automatic.checked, false)
            compare(audio.activationThresholdDb, -32)
            automatic.checked = true
            compare(audio.activationAutomatic, true)
        } finally {
            audio.setActivationThresholdDb(original)
            audio.setActivationAutomatic(wasAuto)
        }
        verify(session.available)
    }

    function test_filterSwitchesPreserveTuningAndBypassIndependently_data() {
        return [{tag: "narrow", width: 360, language: "en"},
                {tag: "german", width: 400, language: "de"},
                {tag: "regular", width: 560, language: "en"},
                {tag: "wide", width: 900, language: "en"},
                {tag: "arabic", width: 400, language: "ar"}]
    }
    function test_filterSwitchesPreserveTuningAndBypassIndependently(data) {
        view.width = data.width
        verify(session.setLanguage(data.language))
        view.openSettings(1)
        const controls = {echo: "echoCancellation", gain: "microphoneGain", noise: "noiseReduction", highPass: "microphoneLowCut", lowPass: "microphoneHighCut"}
        const original = audio.filtersEnabled
        const tuning = [audio.gainDb, audio.highPassHz, audio.lowPassHz, audio.noiseSuppression, audio.echoStrength,
                        audio.gainAutomatic, audio.highPassAutomatic, audio.echoAutomatic]
        try {
            for (const filter of Object.keys(controls)) {
                if (audio.inputAvailable) verify(audio.setFilterEnabled(filter, true))
                const setting = findChild(view, controls[filter])
                const toggle = findChild(setting, "filterEnabledControl")
                verify(toggle !== null)
                reveal(toggle)
                const label = findChild(setting, "filterCaption")
                const slider = findChild(setting, "valueControl")
                const togglePosition = toggle.mapToItem(setting, 0, 0)
                const sliderPosition = slider.mapToItem(setting, 0, 0)
                verify(Math.abs(togglePosition.y + toggle.height / 2 - sliderPosition.y - slider.height / 2) < 1,
                       "Switch and slider must share a compact row")
                verify(slider.width >= 80, "The slider must remain usable in a narrow window")
                const items = [label, toggle, slider]
                for (let index = 0; index < items.length; ++index) {
                    const item = items[index], position = item.mapToItem(setting, 0, 0)
                    verify(position.x >= 0 && position.x + item.width <= setting.width + 1, "Control must fit the filter row")
                    for (let other = index + 1; other < items.length; ++other) {
                        const next = items[other], nextPosition = next.mapToItem(setting, 0, 0)
                        verify(position.x + item.width <= nextPosition.x || nextPosition.x + next.width <= position.x,
                               "Label, switch and slider must not overlap")
                    }
                }
                verify(label.paintedWidth <= label.width + 1, "Translated labels must wrap without clipping")
                verify(setting.height <= Math.max(44, label.implicitHeight), "Filters must not reserve a second slider row")
                const automatic = findChild(setting, "automaticControl")
                if (automatic.visible) {
                    const indicator = automatic.indicator
                    verify(Math.abs(indicator.x - (automatic.mirrored ? automatic.width - indicator.width : 0)) < 1,
                           "The Auto checkbox must stay beside its label in both text directions")
                }
                if (!audio.inputAvailable) {
                    verify(!toggle.enabled && !slider.enabled)
                    continue
                }
                verify(toggle.checked)
                mouseClick(toggle)
                compare(audio.filtersEnabled[filter], false)
                compare(findChild(setting, "valueControl").enabled, false)
                compare(findChild(setting, "automaticControl").enabled, false)
                compare([audio.gainDb, audio.highPassHz, audio.lowPassHz, audio.noiseSuppression, audio.echoStrength,
                         audio.gainAutomatic, audio.highPassAutomatic, audio.echoAutomatic], tuning)
                if (filter === "echo") compare(audio.echoCancellation, false)
                mouseClick(toggle)
                compare(audio.filtersEnabled[filter], true)
                compare(findChild(setting, "valueControl").enabled, true)
            }
            verify(!audio.setFilterEnabled("invalid", false))
            if (imageDirectory.length) {
                reveal(findChild(view, "echoCancellation"))
                waitForRendering(view.contentItem)
                verify(fixtures.saveWindow(view, imageDirectory + "/input-filter-switches-" + data.tag + ".png"))
            }
        } finally {
            if (audio.inputAvailable)
                for (const filter of Object.keys(controls)) audio.setFilterEnabled(filter, original[filter])
        }
    }

    function test_inputAutomationCanBeOverriddenIndependently() {
        view.openSettings(1)
        const gain = findChild(view, "microphoneGain")
        const cut = findChild(view, "microphoneLowCut")
        verify(gain && cut)
        verify(findChild(gain, "automaticControl").visible)
        verify(findChild(cut, "automaticControl").visible)
        if (!audio.inputAvailable) {
            verify(!audio.setGainAutomatic(true)); verify(!audio.setHighPassAutomatic(true))
            return
        }
        const gainValue = audio.gainDb, cutValue = audio.highPassHz
        const gainAuto = audio.gainAutomatic, cutAuto = audio.highPassAutomatic
        verify(audio.setGainAutomatic(true)); verify(audio.setHighPassAutomatic(true))
        compare(findChild(gain, "automaticControl").checked, true)
        compare(findChild(cut, "automaticControl").checked, true)
        findChild(gain, "valueControl").value = -6
        compare(audio.gainAutomatic, false); compare(audio.gainDb, -6)
        compare(audio.highPassAutomatic, true)
        findChild(cut, "valueControl").value = 80
        compare(audio.highPassAutomatic, false); compare(audio.highPassHz, 80)
        findChild(gain, "automaticControl").checked = true
        compare(audio.gainAutomatic, true)
        if (imageDirectory.length > 0) {
            waitForRendering(gain)
            verify(fixtures.saveWindow(view, imageDirectory + "/input-automation.png"))
        }
        audio.setGainDb(gainValue); audio.setHighPassHz(cutValue)
        audio.setGainAutomatic(gainAuto); audio.setHighPassAutomatic(cutAuto)
    }

    function test_inputWheelScrollsWithFeedback_data() {
        return [
            {tag: "spectrum", target: "frequencyChart"},
            {tag: "slider", target: "voiceThreshold"}
        ]
    }
    function test_inputWheelScrollsWithFeedback(data) {
        view.width = 460; view.height = 560
        view.openSettings(1)
        const scroll = findChild(view, "audioSettingsScroll").contentItem
        const item = findChild(view, data.target)
        verify(item !== null)
        verify(waitForRendering(item))
        tryVerify(function() { return scroll.contentHeight > scroll.height + 100 })
        scroll.contentY = 0
        const before = audio.activationThresholdDb, automatic = audio.activationAutomatic
        const chart = findChild(view, "frequencyChart")
        const originalY = chart.mapToItem(view.contentItem, 0, 0).y
        mouseWheel(item, item.width / 2, item.height / 2, 0, -120)
        tryVerify(function() { return scroll.contentY > 1 }, 1000, "Wheel must scroll over " + data.tag)
        tryCompare(scroll, "moving", false)
        const after = scroll.contentY
        verify(chart.mapToItem(view.contentItem, 0, 0).y < originalY - 1, "The diagram must scroll away to make room for settings")
        mouseWheel(scroll, scroll.width / 2, scroll.height / 2, 0, 120)
        tryVerify(function() { return scroll.contentY < after - 1 }, 1000)
        tryCompare(scroll, "moving", false)
        compare(audio.activationThresholdDb, before)
        compare(audio.activationAutomatic, automatic)
        verify(Math.abs(chart.mapToItem(view.contentItem, 0, 0).y - originalY + scroll.contentY) < 1)
    }
    function test_inputTouchpadScrollsAndStaysWithinBounds() {
        view.width = 360; view.height = 560
        view.openSettings(1)
        tryCompare(findChild(view, "settingsDialog"), "opened", true)
        const chart = findChild(view, "frequencyChart")
        const scroll = findChild(view, "audioSettingsScroll").contentItem
        verify(waitForRendering(chart))
        tryVerify(function() { return scroll.contentHeight > scroll.height + 100 })
        scroll.cancelFlick()
        scroll.contentY = 0
        verify(fixtures.scrollPixels(chart, 0, -40))
        tryCompare(scroll, "contentY", 40)
        verify(fixtures.scrollPixels(chart, 20, 0))
        compare(scroll.contentY, 40, "Horizontal gestures must not scroll vertically")
        verify(fixtures.scrollPixels(chart, 0, 10000))
        tryCompare(scroll, "contentY", 0)
        verify(fixtures.scrollPixels(chart, 0, -10000))
        tryVerify(function() { return Math.abs(scroll.contentY - (scroll.contentHeight - scroll.height)) < 1 })
    }

    function test_inputCurveTracksGainWhilePreviewIsStopped() {
        view.openSettings(1)
        const chart = findChild(view, "frequencyChart")
        verify(chart !== null)
        const gain = findChild(view, "microphoneGain")
        const original = audio.gainDb
        const wasAutomatic = audio.gainAutomatic
        if (!audio.inputAvailable) {
            verify(!findChild(gain, "valueControl").enabled)
            verify(!audio.setGainDb(original + 3))
            compare(audio.gainDb, original)
            compare(chart.response.length, 256)
            return
        }
        audio.setGainDb(original)
        const response = chart.response.slice()
        const next = original > 20 ? original - 3 : original + 3
        findChild(gain, "valueControl").value = next
        compare(audio.gainDb, next)
        verify(Math.abs(chart.response[128] - response[128] - (next - original)) < 0.01)
        compare(chart.response.length, 256)
        compare(findChild(gain, "automaticControl").visible, true)
        compare(audio.gainAutomatic, false)
        audio.setGainDb(original)
        audio.setGainAutomatic(wasAutomatic)
        waitForRendering(chart)
        // A previous settings test may leave this same tab scrolled down.
        const scroll = findChild(view, "audioSettingsScroll").contentItem
        scroll.cancelFlick()
        scroll.contentY = 0
        tryCompare(scroll, "contentY", 0)
        verify(scroll.contentHeight > scroll.height)
        const chartY = chart.mapToItem(view.contentItem, 0, 0).y
        const meter = findChild(view, "voiceThreshold")
        verify(meter !== null)
        const meterY = meter.mapToItem(view.contentItem, 0, 0).y
        reveal(findChild(view, "choosePttKey"))
        tryVerify(function() { return chart.mapToItem(view.contentItem, 0, 0).y < chartY }, 5000, "Spectrum scrolls with controls")
        tryVerify(function() { return meter.mapToItem(view.contentItem, 0, 0).y < meterY }, 5000, "Voice admission scrolls with controls")
        for (const size of [[520, 740], [360, 560]]) {
            view.width = size[0]; view.height = size[1]
            findChild(view, "audioSettingsScroll").contentItem.contentY = 0
            waitForRendering(chart)
            verify(chart.width > 200 && chart.width < view.width)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/compact-input-" + size[0] + ".png"))
        }
    }

    function test_echoCancellationFollowsSelectedMicrophoneProfile() {
        view.openSettings(1)
        const control = findChild(view, "echoCancellation")
        verify(control !== null)
        const automatic = findChild(control, "automaticControl")
        const slider = findChild(control, "valueControl")
        verify(automatic !== null && slider !== null)
        const original = audio.echoStrength
        const wasAutomatic = audio.echoAutomatic
        const filterCurve = audio.filterResponse.slice()
        compare(automatic.checked, wasAutomatic)
        compare(slider.value, original)
        const reference = findChild(view, "echoReference")
        compare(reference.text, audio.echoReference)
        compare(reference.visible, audio.echoRetryAvailable, "Only an actionable echo warning takes up a row")
        verify(control.ToolTip.text.indexOf("Strength") >= 0)
        if (audio.echoReference.length > 0)
            verify(control.ToolTip.text.indexOf(audio.echoReference) >= 0)
        if (!audio.inputAvailable) {
            verify(!control.enabled)
            verify(!audio.setEchoStrength(0.8))
            verify(!audio.setEchoAutomatic(false))
            compare(audio.echoStrength, original)
            compare(audio.echoAutomatic, wasAutomatic)
            return
        }
        try {
            reveal(slider)
            slider.forceActiveFocus()
            keyClick(Qt.Key_Right)
            verify(audio.echoStrength > original)
            compare(audio.echoAutomatic, false)
            compare(automatic.checked, false)
            verify(audio.echoCancellation)
            reveal(slider)
            mouseClick(slider, slider.width / 4, slider.height / 2)
            verify(audio.echoStrength > 0 && audio.echoStrength < 0.5, "Pointer changes the echo strength")
            slider.value = 1
            compare(audio.echoStrength, 1)
            compare(audio.filterResponse, filterCurve, "Echo suppression has no static frequency response")
            slider.value = 0
            compare(audio.echoStrength, 0)
            verify(!audio.echoCancellation)
            compare(audio.echoReference, "")
            reveal(automatic)
            mouseClick(automatic)
            compare(audio.echoAutomatic, true)
            compare(control.valueText, "50 %", "Auto still shows the relative strength setting")
            compare(audio.echoStrength, 0.5)
            compare(slider.value, 0.5)
            verify(audio.echoCancellation)
            verify(!audio.setEchoStrength(NaN))
            verify(!audio.setEchoStrength(1.1))
            compare(audio.echoAutomatic, true)
            compare(slider.value, 0.5)
            view.width = 360; view.height = 560
            reveal(control)
            waitForRendering(control)
            verify(slider.width >= 80 && slider.width < view.width)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/echo-settings.png"))
        } finally {
            audio.setEchoStrength(original)
            audio.setEchoAutomatic(wasAutomatic)
        }
        verify(session.available)
        verify(!audio.running)
    }

    function test_onePttKeyInInputWithoutARemoteBinding() {
        view.openSettings(1)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        compare(findChild(settings, "settingsSection").count, 4)
        verify(findChild(view, "remotePage") === null)
        verify(findChild(view, "chooseRemoteKey") === null)
        const keyButton = findChild(view, "choosePttKey")
        verify(keyButton !== null)
        reveal(keyButton)
        verify(keyButton.visible && keyButton.enabled)
        mouseClick(keyButton)
        tryCompare(pttKey, "capturing", true)
        keyClick(Qt.Key_Escape)
        tryCompare(pttKey, "capturing", false)
        verify(findChild(view, "enableGlobalKeys") === null)
        const ptt = findChild(view, "pushToTalkMode")
        reveal(ptt); mouseClick(ptt)
        compare(session.pushToTalk, true)
        reveal(ptt); mouseClick(ptt)
        compare(session.pushToTalk, false)
    }

    function test_remoteSetupExplainsBothDirectionsWithoutGrantingAccess() {
        view.openSettings(1)
        const setup = findChild(view, "configureRemoteControl")
        verify(setup !== null, "Input must expose remote setup beside the PTT keys")
        reveal(setup); mouseClick(setup)
        const dialog = findChild(view, "remoteTargetsDialog")
        tryCompare(dialog, "opened", true)
        verify(findChild(dialog, "remoteClientsEmpty").visible)
        verify(findChild(dialog, "remoteTargetsEmpty").visible)
        compare(channel.controllers.length, 0)
        compare(channel.controlRequests.length, 0)
        verify(!channel.remoteMode)
        dialog.close()
        verify(findChild(view, "settingsDialog").visible)
    }

    function test_remoteSetupGrantsConnectedDeviceAndControlsPtt_data() {
        return [{tag: "main", extra: false, width: 520, language: "en"},
                {tag: "extra-narrow", extra: true, width: 360, language: "de"},
                {tag: "rtl-narrow", extra: false, width: 320, language: "ar"}]
    }
    function test_remoteSetupGrantsConnectedDeviceAndControlsPtt(data) {
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        let owner = channel
        const useExtraChannel = data.extra && supporterLicense.directDistribution
        if (useExtraChannel) {
            verify(fixtures.setSupporter(true))
            owner = channel.ownChannel(channel.addOwnedChannel("Remote setup room"))
            verify(owner !== null)
            verify(remoteChannel.openAddress("127.0.0.1:" + channel.servicePort))
            tryCompare(remoteChannel, "directBusy", false)
        }
        view.width = data.width
        session.setLanguage(data.language)
        view.openSettings(1)
        const setup = findChild(view, "configureRemoteControl")
        verify(setup !== null, "Input must expose remote setup beside the PTT keys")
        reveal(setup)
        const inputScroll = findChild(view, "audioSettingsScroll")
        const position = setup.mapToItem(inputScroll, 0, 0)
        verify(position.x >= 0 && position.x + setup.width <= inputScroll.width + 1, "Setup stays inside narrow input settings")
        mouseClick(setup)
        const dialog = findChild(view, "remoteTargetsDialog")
        tryCompare(dialog, "opened", true)
        verify(owner.decide(remoteChannel.ownId, true))
        verify(remoteChannel.openChat(owner.channelId, "127.0.0.1", channel.servicePort))
        tryCompare(remoteChannel, "chatReady", true)
        const grantName = "remotePermission_" + remoteChannel.ownId
        tryVerify(function() { return visualChild(dialog.contentItem, grantName) !== null }, 5000, JSON.stringify(dialog.members))
        let grant = visualChild(dialog.contentItem, grantName)
        verify(!grant.checked)
        verify(!findChild(dialog, "remoteClientsEmpty").visible)
        verify(findChild(dialog, "remotePermission_" + channel.ownId) === null)
        mouseClick(grant)
        tryVerify(function() { return remoteChannel.remoteOffers.length === 1 })
        compare(channel.controllers.length, 1)
        compare(channel.controlRequests.length, 0)
        if (useExtraChannel) {
            verify(channel.decide(remoteChannel.ownId, true))
            verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(remoteChannel, "chatReady", true)
            compare(dialog.members.length, 1, "One permission per device, even across multiple channels")
        }
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/remote-setup-" + data.tag + ".png"))
        dialog.close(); view.closeSettings()
        controllerView.show(); controllerView.openSettings(1)
        tryCompare(findChild(controllerView, "settingsDialog"), "opened", true)
        const remoteSetup = findChild(controllerView, "configureRemoteControl")
        reveal(remoteSetup, controllerView)
        mouseClick(remoteSetup)
        const choices = findChild(controllerView, "remoteTargetsDialog")
        tryCompare(choices, "opened", true)
        const target = visualChild(choices.contentItem, "remoteTarget_" + remoteChannel.remoteOffers[0].id)
        verify(target !== null)
        mouseClick(target)
        tryCompare(remoteChannel, "remoteAllowed", true)
        tryCompare(choices, "opened", false)
        tryCompare(findChild(controllerView, "settingsDialog"), "opened", false)
        verify(remoteSession.available)
        verify(!remoteChannel.joined)
        session.setMuted(false); session.setPushToTalk(true)
        tryVerify(function() { return findChild(controllerView, "remoteToggle").text.includes(session.userName) })
        controllerView.touchControls = true
        const ptt = findChild(controllerView, "pttButton")
        tryCompare(ptt, "visible", true)
        mousePress(ptt)
        tryCompare(session, "pttHeld", true)
        verify(!remoteSession.transmissionAllowed)
        mouseRelease(ptt)
        tryCompare(session, "pttHeld", false)
        tryCompare(controllerView,"studioSelected",true)
        verify(fixtures.pressAccessible(findChild(controllerView,"voiceConnection")))
        tryCompare(findChild(controllerView,"studioRoomMenu"),"opened",true)
        verify(fixtures.pressAccessible(findChild(controllerView,"studioRoomLeave")))
        tryCompare(channel, "joined", false)
        tryCompare(findChild(controllerView, "conversation"), "visible", false)
        verify(findChild(controllerView, "channelsScroll").visible)
        tryVerify(function() { return remoteChannel.setRemoteMode(false) }, 5000, "Wait for the target's release acknowledgement before leaving remote mode")
        controllerView.close()
        view.openSettings(1); reveal(setup); mouseClick(setup)
        tryCompare(dialog, "opened", true)
        grant = visualChild(dialog.contentItem, grantName)
        verify(grant !== null && grant.checked, "Disconnected controllers remain revocable")
        mouseClick(grant)
        tryCompare(channel, "controllers", [])
        dialog.close(); view.closeSettings()
    }

    function test_settingsTabsAndHostOptions() {
        verify(fixtures.startHost())
        const info = openOwnChannelInfo()
        openRoomSection("roomPreferences")
        const ttl = findChild(view, "messageLifetime")
        ttl.currentIndex = 1; ttl.activated(1)
        compare(channel.messageLifetimeDays, 7)
        const port = findChild(view, "hostPort")
        compare(port.textFromValue(48763), "48763")
        compare(port.valueFromText("49999"), 49999)
        port.value = 49999
        const save = findChild(view, "saveHostPort")
        reveal(save); mouseClick(save)
        compare(channel.configuredPort, 49999)
        verify(channel.setConfiguredPort(48763)); verify(channel.setMessageLifetimeDays(1))
        info.close()
        view.openSettings(0)
        const settings = findChild(view, "settingsDialog")
        tryCompare(settings, "opened", true)
        mouseClick(visualChild(settings.contentItem, "settingsTab_1"))
        tryCompare(view, "settingsPage", 1)
        settings.close()
        tryCompare(session, "available", true)
    }

    function test_channelDetailsKeepAutoJoinAndDangerActionsDistinct() {
        verify(fixtures.startHost())
        view.selectedHost = channel.ownId
        const item = findChild(view, "channelInfoAutoJoin")
        const menu = findChild(view, "channelInfoDialog")
        menu.open()
        tryCompare(menu, "opened", true)
        openRoomSection("devicePreferences")
        reveal(item)
        verify(item.visible && item.enabled)
        verify(item.indicator.visible)
        verify(findChild(menu, "leaveMenuItem") === null, "Leaving is available directly in the chat")
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-menu-actions.png"))
        menu.close()
    }

    function test_systemBotUsesNamedChatIdentityAndStaysOutOfHumanRows() {
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(fixtures.waitForVoiceJoin(channel.ownId), channel.status)
        tryCompare(channel, "chatReady", true)
        verify(channel.setBotName("Clockwork"))
        verify(fixtures.setBotMusicState("Test station", "playing", true))
        tryVerify(function() { return channel.chatBot.name === "Clockwork" && channel.chatBot.id === fixtures.botId() })
        verify(fixtures.publishSystem("Bot announcement"))
        tryVerify(function() { return channel.messages.length > 0 && channel.messages[channel.messages.length - 1].name === "Clockwork" })
        verify(channel.chatMembers.every(function(member) { return !member.music }))
        const own = channel.savedChannels.find(function(entry) { return entry.id === channel.ownId })
        verify(own)
        compare(own.musicId, fixtures.botId())
        verify((own.members || []).every(function(member) { return !member.music }))
        view.selectedHost = channel.ownId
        const menu = findChild(view, "channelInfoDialog")
        menu.open(); tryCompare(menu, "opened", true)
        openRoomSection("devicePreferences")
        const slider = findChild(view, "channelMusicVolume")
        verify(slider.visible)
        if (audio.outputAvailable) {
            verify(slider.enabled)
            verify(audio.setMusicVolume(0.4))
            tryCompare(slider, "value", 0.4)
            verify(slider.applyValue(0))
            compare(audio.musicVolume, 0.4, "A channel adjustment must not change the device default")
            tryCompare(slider, "value", 0)
            compare(audio.channelMusicVolume(own.musicId), 0)
            compare(audio.channelMusicVolume("another-channel"), 0.4)
            verify(audio.setChannelMusicVolume("another-channel", 0.8))
            verify(audio.setMusicVolume(0.6))
            tryCompare(slider, "value", 0)
            compare(audio.channelMusicVolume("another-channel"), 0.8)
            compare(audio.channelMusicVolume("new-channel"), 0.6)
            verify(!audio.setChannelMusicVolume(own.musicId, -0.1))
            verify(!audio.setChannelMusicVolume(own.musicId, 1.1))
            verify(!audio.resetChannelMusicVolume(""))
            tryCompare(slider, "value", 0)
            const reset = findChild(view, "resetChannelMusicVolume")
            verify(reset.visible)
            reveal(reset)
            verify(waitForFrame(reset))
            const position = reset.mapToItem(menu.contentItem, 0, 0)
            verify(position.y >= 0 && position.y + reset.height <= menu.contentItem.height)
            const glyph = reset.contentItem.children.find(function(c) { return c.symbol === "reset" })
            tryVerify(function() {
                const color = fixtures.renderedColor(glyph, 5, 9)
                return color.r > color.g + 0.1
            }, 1000, "The reset icon must actually be painted")
            mouseClick(reset)
            tryCompare(slider, "value", 0.6)
            verify(audio.resetChannelMusicVolume("another-channel"))
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channel-music-volume.png"))
        } else {
            verify(!slider.enabled)
            verify(!audio.setMusicVolume(0.4))
        }
        menu.close(); if (audio.outputAvailable) verify(audio.setMusicVolume(1.0))
        for (let i = 0; i < 7; ++i) verify(fixtures.advanceTime())
        tryVerify(function() { return channel.chatBot.sleeping === true }, 3000)
        verify(fixtures.publishSystem("Bot woke up"))
        tryVerify(function() { return channel.chatBot.sleeping === false }, 3000)
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel")
        const history = findChild(panel, "chatHistory")
        tryCompare(history.rows, "count", panel.records.length)
        history.scrollTo(history.contentHeight - history.height)
        waitForRendering(panel)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/system-bot-chat.png"))
    }

    function test_channelAutoJoinCanBeToggledWithMouseAndKeyboard() {
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(channel.setAutoJoin(channel.ownId, false))
        view.selectedHost = channel.ownId
        const item = findChild(view, "channelInfoAutoJoin")
        const menu = findChild(view, "channelInfoDialog")
        menu.open(); tryCompare(menu, "opened", true)
        openRoomSection("devicePreferences")
        reveal(item)
        mouseClick(item)
        tryVerify(function() { return channel.savedChannels.some(function(h) { return h.id === channel.ownId && h.autoJoin }) })
        menu.open(); tryCompare(menu, "opened", true)
        view.requestActivate()
        tryCompare(view, "active", true)
        item.forceActiveFocus()
        tryCompare(item, "activeFocus", true)
        keyClick(Qt.Key_Space)
        tryVerify(function() { return channel.savedChannels.some(function(h) { return h.id === channel.ownId && !h.autoJoin }) })
        menu.open(); tryCompare(menu, "opened", true)
        verify(fixtures.pressAccessible(item))
        tryVerify(function() { return channel.savedChannels.some(function(h) { return h.id === channel.ownId && h.autoJoin }) })
        verify(fixtures.toggleAccessible(item))
        tryVerify(function() { return channel.savedChannels.some(function(h) { return h.id === channel.ownId && !h.autoJoin }) })
        menu.close()
    }

    function test_offlineAvatarIsStaticAndUnknownChoiceHasStableFallback() {
        portrait.visible = true; portrait.online = true; portrait.circular = true
        portrait.avatar = "future-dragon-v2"; portrait.animated = true
        const fallback = portrait.displayAvatar
        verify(["mossling", "courier", "mechanic"].includes(fallback))
        portrait.avatar = "courier"; portrait.avatar = "future-dragon-v2"
        compare(portrait.displayAvatar, fallback)
        portrait.online = false
        compare(portrait.stateRow, 4); compare(portrait.activity, 0); compare(portrait.frame, 0)
        wait(1200); compare(portrait.frame, 0)
        tryVerify(function() { return fixtures.portraitHasDetail(portrait, true) }, 5000, "Offline portrait stays visible in grayscale")
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-offline.png"))
        portrait.circular = false; portrait.online = true
    }

    function test_grayscalePreservesPortraitGeometry_data() {
        const cases = []
        for (const avatar of session.avatars.concat(["system"]))
            for (const size of (["mossling", "courier", "star-moth", "system"].includes(avatar)
                ? [[32, 32], [48, 48], [88, 88], [96, 112], [120, 48]] : [[48, 48], [88, 88]]))
                for (const circular of [false, true])
                    cases.push({tag: avatar + "-" + size.join("x") + "-" + circular, avatar: avatar, size: size, circular: circular})
        return cases
    }
    function test_grayscalePreservesPortraitGeometry(data) {
        mouseMove(view.contentItem, view.width - 1, view.height - 1)
        // Transparent portraits must composite over the same background, not different channel labels.
        const backdrop = createTemporaryObject(portraitBackdrop, view.contentItem,
            {x: 0, y: 70, width: 300, height: 130, z: 100})
        verify(backdrop)
        const options = {x: 10, y: 10, width: data.size[0], height: data.size[1], avatar: data.avatar,
            animated: false, sleeping: true, circular: data.circular, systemMessage: data.avatar === "system"}
        const colored = createTemporaryObject(variablePortrait, backdrop, options)
        const gray = createTemporaryObject(variablePortrait, backdrop, Object.assign({}, options, {x: 160, online: false}))
        verify(colored && gray)
        const canvas = findChild(gray, "avatarCanvas")
        tryVerify(function() { return canvas.isImageLoaded(canvas.atlas) && fixtures.portraitHasDetail(colored) })
        try {
            tryVerify(function() { return fixtures.portraitGrayscaleMismatch(colored, gray) < 0.05 }, 2000,
                "Grayscale must retain the same crop, aspect and scale")
        } finally {
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/geometry-" + data.tag + ".png"))
        }
    }

    function test_speakingPortraitBridgesShortPausesButStopsOnMute() {
        const item = createTemporaryObject(variablePortrait, view.contentItem, {animationTime: 1000})
        verify(item !== null)
        compare(item.stateRow, 0)
        item.level = 0.04
        compare(item.stateRow, 1)
        item.animationTime = 1040
        item.level = 0
        compare(item.activity, 0, "The measured audio level is not smoothed")
        compare(item.stateRow, 1, "A short audio pause must not flash the portrait off")
        item.animationTime = 1200
        compare(item.stateRow, 1)
        item.level = 0.03
        item.animationTime = 1300
        item.level = 0
        item.animationTime = 1540
        compare(item.stateRow, 0, "Sustained silence ends the highlight")
        for (const restriction of ["muted", "online", "available"]) {
            item.level = 0.05
            compare(item.stateRow, 1)
            item[restriction] = restriction === "muted"
            verify(item.stateRow !== 1, "Mute, disconnect and unavailability take effect immediately")
            item.level = 0
            item[restriction] = restriction !== "muted"
            compare(item.stateRow, 0, "A restored silent participant must not inherit old activity")
        }
    }

    function test_automaticVoiceMinimumIsOptionalAndKeepsManualMode() {
        view.openSettings(1)
        session.setPushToTalk(false)
        const minimum = findChild(view, "voiceMinimum")
        verify(minimum !== null)
        if (!audio.inputAvailable) { verify(!minimum.enabled); return }
        const enabled = audio.activationMinimumEnabled, value = audio.activationMinimumDb
        const threshold = audio.activationThresholdDb, automatic = audio.activationAutomatic
        try {
            audio.setActivationAutomatic(true)
            verify(minimum.visible)
            verify(audio.setActivationMinimum(true, -38))
            compare(minimum.filterEnabled, true)
            findChild(minimum, "valueControl").value = -36
            compare(audio.activationMinimumDb, -36)
            compare(audio.activationAutomatic, true)
            verify(audio.activationThresholdDb >= -36)
            verify(audio.setActivationMinimum(false, audio.activationMinimumDb))
            compare(audio.activationMinimumDb, -36)
            audio.setActivationThresholdDb(-60)
            verify(!minimum.visible)
            compare(audio.activationThresholdDb, -60)
        } finally {
            audio.setActivationMinimum(enabled, value)
            audio.setActivationThresholdDb(threshold)
            audio.setActivationAutomatic(automatic)
        }
    }

    function test_avatarStatesHaveThreeAlternatingClipsAndActualSpeechHighlight() {
        portrait.available = true; portrait.muted = false; portrait.deafened = false; portrait.sleeping = false
        portrait.visible = true; portrait.animated = true; portrait.level = 0
        const canvas = findChild(portrait, "avatarCanvas")
        tryVerify(function() { return canvas.isImageLoaded(canvas.atlas) })
        compare(portrait.stateRow, 0)
        portrait.level = 0.1
        compare(portrait.activity, 1); compare(portrait.stateRow, 1)
        const variants = ({})
        const frames = ({})
        for (let t = 0; t < 7000; t += 35) {
            portrait.animationTime = t
            variants[portrait.variant] = true
            frames[portrait.frame] = true
        }
        compare(Object.keys(variants).length, 3)
        compare(Object.keys(frames).length, Math.max.apply(null, portrait.clipRow.frames))
        portrait.muted = true; compare(portrait.activity, 0); compare(portrait.stateRow, 2)
        portrait.deafened = true; compare(portrait.stateRow, 3)
        portrait.sleeping = true; compare(portrait.stateRow, 4)
        portrait.animated = false; compare(portrait.frame, 0)
        portrait.sleeping = false; portrait.deafened = false; portrait.muted = false
        verify(portrait.activity > 0)
        portrait.available = false; compare(portrait.activity, 0)
        portrait.available = true; portrait.level = 0; portrait.animated = true
        let resting = 0, moving = 0, previous = -1
        for (let t = 0; t < 20000; t += 100) {
            portrait.animationTime = t
            if (portrait.column === previous) ++resting; else ++moving
            previous = portrait.column
        }
        verify(moving > 0 && resting > moving * 4, "Idle motion has long pauses, but never freezes")
    }

    function test_avatarShowsBothAudioRestrictionsAtCompactSizes() {
        for (const size of [32, 48, 64]) {
            const item = createTemporaryObject(variablePortrait, view.contentItem, { width: size, height: size, muted: true, deafened: true, circular: true })
            verify(item)
            const mic = findChild(item, "microphoneBadge")
            const output = findChild(item, "speakerBadge")
            verify(mic, "Microphone restriction is visible on the portrait")
            verify(output, "Speaker restriction is visible on the portrait")
            verify(mic.visible && output.visible)
            verify(mic.x >= 0 && output.x + output.width <= size)
            verify(mic.x + mic.width <= output.x)
            item.muted = false
            verify(!mic.visible && output.visible)
            item.deafened = false
            verify(!output.visible)
        }
    }

    function test_providerIconsIdentifyClientsWithoutChangingPortraitOrAudioBadges_data() {
        return [{tag: "ts-light", mode: "light", provider: "teamspeak", label: "TeamSpeak"},
            {tag: "ts-dark", mode: "dark", provider: "teamspeak", label: "TeamSpeak"},
            {tag: "mumble-light", mode: "light", provider: "mumble", label: "Mumble"},
            {tag: "mumble-dark", mode: "dark", provider: "mumble", label: "Mumble"}]
    }
    function test_providerIconsIdentifyClientsWithoutChangingPortraitOrAudioBadges(data) {
        session.setTheme(data.mode)
        const item = createTemporaryObject(variablePortrait, view.contentItem, {width: 32, height: 32, name: "Member", muted: true, deafened: true})
        verify(item)
        const badge = findChild(item, "providerBadge")
        verify(badge)
        verify(!badge.visible, "SquadSpeak participants have no provider badge")
        const icon = findChild(badge, "providerIcon")
        compare(findChild(icon, "providerArtwork").source.toString(), "")
        item.provider = data.provider
        compare(icon.label, data.label)
        tryCompare(findChild(icon, "providerArtwork"), "status", Image.Ready)
        verify(badge.visible)
        if(data.provider==="teamspeak") compare(badge.color.a,0)
        compare(badge.x + badge.width, item.width)
        compare(badge.y, 0)
        verify(badge.height <= findChild(item, "microphoneBadge").mapToItem(item, 0, 0).y)
        item.provider = ""
        verify(!badge.visible, "SquadSpeak clients on a TS3 host also have no provider badge")
        item.provider = data.provider
        item.music = true
        verify(!badge.visible)
        item.music = false
        item.systemMessage = true
        verify(!badge.visible)
        item.systemMessage = false
        item.name = ""
        verify(!badge.visible, "Artwork previews have no client identity")
        item.identity = "known-person"
        verify(badge.visible, "A known person keeps the client icon even without a display name")
        item.visible = false
        view.memberOptions({id: "ts-peer", name: "Example", avatarId: "courier", provider: data.provider}, "ts-host", false)
        const dialog = findChild(view, "requestInfoDialog")
        tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "requestClient").text, data.label)
        const volume = findChild(dialog, "memberVolume")
        verify(waitForPolish(view))
        verify(volume.width >= dialog.availableWidth - 2, "Person slider uses the pane width: " + volume.width + "/" + dialog.availableWidth + ", scroll=" + findChild(dialog, "requestDetailsScroll").width + ", column=" + volume.parent.width)
        compare(findChild(findChild(dialog, "requestAvatar"), "providerIcon").label, data.label)
        tryVerify(function() { return fixtures.portraitHasDetail(findChild(dialog, "requestAvatar")) })
        if (imageDirectory.length > 0) {
            waitForRendering(view.contentItem)
            verify(fixtures.saveWindow(view, imageDirectory + "/inspect-teamspeak-" + data.tag + ".png"))
        }
        view.memberOptions({id: "squad-peer", name: "Example", avatarId: "courier", provider: ""}, "ts-host", false)
        compare(findChild(dialog, "requestClient").text, "SquadSpeak")
        verify(!findChild(findChild(dialog, "requestAvatar"), "providerBadge").visible)
        if (imageDirectory.length > 0) {
            waitForRendering(view.contentItem)
            verify(fixtures.saveWindow(view, imageDirectory + "/inspect-squadspeak-" + data.tag + ".png"))
        }
        dialog.close()
    }

    function test_idlePortraitVariesPausesAndHeldPosesWithoutLosingSynchronization() {
        const member = createTemporaryObject(variablePortrait, view.contentItem, {identity: "member-a", avatar: "courier"})
        const chat = createTemporaryObject(variablePortrait, view.contentItem, {identity: "member-a", avatar: "courier", circular: true})
        const other = createTemporaryObject(variablePortrait, view.contentItem, {identity: "member-b", avatar: "courier"})
        for (const state of [0, 2, 3, 4]) {
            for (const item of [member, chat, other]) {
                item.muted = state === 2; item.deafened = state === 3; item.sleeping = state === 4
            }
            const holds = new Set(), poses = new Set(), bursts = new Set()
            let previous = -1, lastChange = 0, burst = 0, unchanged = 0, independent = 0
            for (let t = 0; t < 180000; t += 25) {
                for (const item of [member, chat, other]) item.animationTime = 1700000000000 + t
                compare(member.column, chat.column, "Chat and member list use the same pose")
                if (member.column !== other.column) ++independent
                if (member.column === previous) { ++unchanged; continue }
                if (previous >= 0) {
                    const count = member.clipRow.frames.reduce(function(sum, frames) { return sum + frames }, 0)
                    const distance = Math.abs(member.column - previous)
                    verify(Math.min(distance, count - distance) <= 1, "Movement follows adjacent frames, including at slot boundaries")
                }
                if (lastChange && t - lastChange >= 1000) {
                    holds.add(t - lastChange); poses.add(previous)
                    if (burst > 0) bursts.add(burst)
                    burst = 0
                }
                ++burst; lastChange = t; previous = member.column
            }
            verify(poses.size >= 3, "Idle portraits rest on different drawn poses")
            verify(holds.size >= 4, "Motion starts at irregular intervals")
            verify(bursts.size >= 2, "Some movements are smaller than others")
            verify(unchanged > 7200 * 0.8, "Most time is spent quietly holding a pose")
            verify(independent > 1000, "Different members do not move in unison")
        }
    }

    function test_avatarUnloadsArtworkWhenHiddenAndReloadsAfterStateChanges() {
        const item = createTemporaryObject(variablePortrait, view.contentItem, {
            width: 48, height: 48, circular: true, avatar: "courier"
        })
        verify(item)
        const canvas = findChild(item, "avatarCanvas")
        const fallback=findChild(item,"portraitFallback")
        verify(fallback?.visible && fallback.symbol==="person","A pending portrait must not start with an empty circle")
        tryVerify(function() { return !fallback.visible && fixtures.portraitHasDetail(item) })
        for (const state of [
            {circular: false, online: true, systemMessage: false, animated: true},
            {circular: false, online: false, systemMessage: false, animated: true},
            {circular: true, online: true, systemMessage: true, animated: false},
            {circular: false, online: true, systemMessage: true, animated: false}
        ]) {
            for (const key in state) item[key] = state[key]
            tryVerify(function() { return fixtures.portraitHasDetail(item, !item.online) })
            compare(canvas.loadedAtlas.toString(), item.atlasSource.toString())
        }
        item.visible = false
        compare(canvas.loadedAtlas.toString(), "")
        item.visible = true
        verify(fallback.visible)
        tryVerify(function() { return !fallback.visible && fixtures.portraitHasDetail(item) })
        item.music=true
        verify(fallback.visible && fallback.symbol==="music")
        item.officeHead=true
        verify(!fallback.visible)
    }

    function test_denseAvatarFramesRenderAtDisplaySize_data() {
        const cases = []
        for (const id of session.avatars.concat(["system"]))
            for (let variant = 0; variant < 3; ++variant)
                cases.push({tag: id + "-clip-" + variant, avatar: id, variant: variant, system: id === "system"})
        return cases
    }
    function test_denseAvatarFramesRenderAtDisplaySize(data) {
        view.width = 1040; view.height = 420
        portraitGallery.visible = true
        const items = []
        for (let state = 0; state < 5; ++state) {
            const count = Atlas.forAvatar(data.avatar, data.system).rows[state].frames[data.variant]
            for (let frame = 0; frame < count; ++frame) {
                const item = createTemporaryObject(variablePortrait, portraitGallery, {
                    x: 12 + frame * 62, y: 12 + state * 62, z: 2,
                    width: 48, height: 48, avatar: data.system ? "mossling" : data.avatar, identity: "", circular: true, systemMessage: data.system,
                    level: state === 1 ? 0.1 : 0, muted: state === 2,
                    deafened: state === 3, sleeping: state === 4
                })
                verify(item)
                const layout = JSON.parse(JSON.stringify(item.atlasLayout))
                for (const row of layout.rows) row.pause = 0
                item.atlasLayout = layout
                item.animationTime = data.variant * item.cycleLength + (frame + 0.5) * item.clipRow.duration / count
                compare(item.variant, data.variant)
                compare(item.frame, frame)
                compare(item.stateRow, state)
                items.push(item)
            }
        }
        tryVerify(function() { return fixtures.portraitsHaveDetail(items, false) }, 5000)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/" + data.tag + "-motion.png"))
        for (const item of items) {
            item.muted = false; item.deafened = false
            item.online = false
            compare(item.stateRow, 4); compare(item.frame, 0)
        }
        tryVerify(function() { return fixtures.portraitsHaveDetail(items, true) }, 5000)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/" + data.tag + "-offline.png"))
    }

    function test_avatarSupportsOneStillFrameOrAnyClipCountPerState() {
        const item = createTemporaryObject(variablePortrait, view.contentItem, { identity: "" })
        verify(item)
        const counts = [[1], [6], [1, 1], [2, 3, 4, 1], [1]]
        item.atlasLayout = { stride: 32, rows: counts.map(function(frames, row) {
            return { top: row * 32, bottom: (row + 1) * 32,
                     frames: frames, duration: 600, repeats: 1, pause: 0 }
        }) }
        const canvas = findChild(item, "avatarCanvas")
        for (let state = 0; state < counts.length; ++state) {
            item.level = state === 1 ? 0.1 : 0
            item.muted = state === 2; item.deafened = state === 3; item.sleeping = state === 4
            compare(item.stateRow, state)
            for (const time of [0, 100, 599, 600, 1199, 1200, 1800, 2400, 18000]) {
                item.animationTime = time
                verify(item.variant >= 0 && item.variant < counts[state].length)
                verify(item.frame >= 0 && item.frame < counts[state][item.variant])
                compare(canvas.crop.y, state * 32)
                verify(canvas.crop.x >= 0)
                verify(canvas.crop.x + canvas.crop.width <= counts[state].reduce(function(a, b) { return a + b }, 0) * 32)
                if (counts[state].length === 1 && counts[state][0] === 1) {
                    compare(item.variant, 0); compare(item.frame, 0); compare(canvas.crop.x, 0)
                }
            }
        }
        item.sleeping = false; item.level = 0.1; item.animationTime = 599
        compare(item.frame, 5); verify(item.activity > 0)
        item.online = false
        compare(item.stateRow, 4); compare(item.frame, 0); compare(item.activity, 0)
    }

    function test_avatarRowsUseIndependentFrameCountsWithoutChangingDuration() {
        const portrait = createTemporaryObject(variablePortrait, view.contentItem)
        verify(portrait)
        portrait.online = true; portrait.available = true; portrait.animated = true
        portrait.muted = false; portrait.deafened = false; portrait.sleeping = false
        portrait.level = 0.1; portrait.identity = ""
        // The same atlas width holds three clips with unequal frame counts.
        const layout = { stride: 32, rows: [] }
        for (let row = 0; row < 5; ++row)
            layout.rows.push({ top: row * 32, bottom: (row + 1) * 32,
                               frames: row === 1 ? [3, 4, 5] : [2, 2, 2],
                               duration: 600, repeats: 1, pause: row === 1 ? 0 : 4000 })
        portrait.atlasLayout = layout
        compare(Atlas.frameInterval([layout]), 60)
        compare(Atlas.frameInterval(), 28)
        const denseLayout = { rows: [{ frames: [8, 12, 24], duration: 480 }] }
        compare(Atlas.frameInterval([denseLayout]), 16)
        const canvas = findChild(portrait, "avatarCanvas")
        compare(portrait.cycleLength, 600)
        for (const sample of [[0, 0, 0, 0], [599, 0, 2, 64], [600, 1, 0, 96],
                              [1199, 1, 3, 192], [1200, 2, 0, 224], [1799, 2, 4, 352]]) {
            portrait.animationTime = sample[0]
            compare(portrait.variant, sample[1]); compare(portrait.frame, sample[2])
            compare(canvas.crop.x, sample[3]); compare(canvas.crop.y, 32)
            compare(canvas.crop.width, 32); compare(canvas.crop.height, 32)
        }
        portrait.level = 0
        compare(portrait.cycleLength, 600)
        portrait.animationTime += 239
        compare(portrait.cycleLength, 600)
        portrait.animationTime += 1
        compare(portrait.cycleLength, 4600)
        for (const time of [2039, 4599, 4600]) {
            portrait.animationTime = time
            verify(portrait.frame >= 0 && portrait.frame < 2)
            compare(canvas.crop.y, 0)
        }
        portrait.online = false; portrait.animationTime = 9500
        compare(portrait.frame, 0); compare(portrait.variant, 0)
        compare(canvas.crop.y, 128)
        portrait.online = true; portrait.animated = false
        compare(portrait.frame, 0); compare(portrait.variant, 0)
    }

    function test_allAvatarCropsFitTheirArtwork() {
        const item = createTemporaryObject(variablePortrait, view.contentItem, { identity: "" })
        verify(item)
        const artwork = createTemporaryObject(atlasImage, view.contentItem)
        const canvas = findChild(item, "avatarCanvas")
        for (const id of session.avatars.concat(["system"])) {
            item.avatar = id; item.systemMessage = id === "system"
            const layout = JSON.parse(JSON.stringify(Atlas.forAvatar(id, id === "system")))
            // Enumerate every crop independently of the randomized idle clock.
            for (const row of layout.rows) row.pause = 0
            item.atlasLayout = layout
            tryVerify(function() { return canvas.isImageLoaded(canvas.atlas) })
            artwork.source = findChild(item, "avatarCanvas").atlas
            tryCompare(artwork, "status", Image.Ready)
            compare(layout.rows.length, 5)
            verify(layout.rows.reduce(function(total, row) {
                return total + row.frames.reduce(function(sum, frames) { return sum + frames }, 0)
            }, 0) > 30, id + ": bundled animations need more than 30 drawn frames")
            compare(layout.rows[0].top, 0)
            compare(layout.rows[4].bottom, artwork.sourceSize.height)
            for (let row = 0; row < 5; ++row) {
                if (row > 0) compare(layout.rows[row].top, layout.rows[row - 1].bottom)
                item.level = row === 1 ? 0.1 : 0
                item.muted = row === 2; item.deafened = row === 3; item.sleeping = row === 4
                compare(item.stateRow, row)
                const clip = item.clipRow
                compare(clip.frames.length, 3)
                verify(clip.duration > 0 && clip.repeats >= 1 && clip.pause >= 0)
                for (let variant = 0; variant < 3; ++variant) {
                    verify(Number.isInteger(clip.frames[variant]) && clip.frames[variant] > 0)
                    for (let frame = 0; frame < clip.frames[variant]; ++frame) {
                        item.animationTime = variant * item.cycleLength + (frame + 0.5) * clip.duration / clip.frames[variant]
                        compare(item.variant, variant); compare(item.frame, frame)
                        const crop = canvas.crop
                        compare(crop.y, clip.top, id + ": every variant stays on its state's physical row")
                        verify(crop.x >= 0 && crop.y >= 0 && crop.width > 0 && crop.height > 0)
                        verify(crop.x + crop.width <= artwork.sourceSize.width, id + " horizontal crop")
                        verify(crop.y + crop.height <= artwork.sourceSize.height, id + " vertical crop")
                    }
                }
            }
        }
    }

    function test_avatarFramesKeepCompleteIsolatedContours_data() {
        return session.avatars.concat(["system"]).map(avatar => ({tag: avatar, avatar: avatar}))
    }
    function test_avatarFramesKeepCompleteIsolatedContours(data) {
        const item = createTemporaryObject(variablePortrait, view.contentItem,
            {avatar: data.avatar, systemMessage: data.avatar === "system", animated: true})
        const layout = Atlas.forAvatar(data.avatar, data.avatar === "system")
        const crops = []
        for (const row of layout.rows)
            for (let column = 0; column < row.frames.reduce((sum, count) => sum + count, 0); ++column)
                crops.push(Atlas.frameRect(layout, row, column))
        const defects = fixtures.avatarFrameDefects(item.atlasSource, crops)
        verify(defects.valid)
        compare(defects.boundaryPixels, 0, "A frame must leave clear space around the complete portrait")
        // These portraits have one connected silhouette. Other characters can
        // intentionally have detached antennae or accessories.
        if (["courier", "mossling", "system", "ember-dragon"].includes(data.avatar))
            verify(defects.detachedPixels <= 2, "Detached pixels outside the portrait: " + defects.detachedPixels)
    }

    function test_voiceParticipants_data() {
        return [1, 8, 64].map(count => ({tag: count.toString(), count: count, animation: "on"}))
            .concat([{tag: "1-still", count: 1, animation: "off"}])
    }

    function startControlledVoice(count) {
        verify(fixtures.startHost())
        verify(session.setMuted(false))
        verify(fixtures.populateMembers(count - 1))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryVerify(function() { return channel.participants.length === count }, 30000)
        verify(channel.decide(remoteChannel.ownId, true))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(remoteChannel, "chatReady", true)
        verify(channel.setRemotePermission(remoteChannel.ownId, true))
        tryVerify(function() { return remoteChannel.remoteOffers.length === 1 })
        verify(remoteChannel.chooseRemoteOffer(channel.ownId))
        tryCompare(remoteChannel, "remoteAllowed", true)
    }

    function test_voiceParticipants(data) {
        verify(remoteSession.setAvatarAnimation(data.animation))
        verify(session.setAvatar("ember-dragon"))
        startControlledVoice(data.count)
        const levels = ({})
        const strip = findChild(controllerView, "activeSpeakers")
        compare(findChild(controllerView, "channelStatus").text, "",
                "A connected controller needs neither a duplicate status nor a stale local-channel notice")
        controllerView.show()
        controllerView.requestActivate()
        tryCompare(controllerView, "active", true)
        for (const size of [[390, 700], [1200, 820]]) {
            // Resize the exposed window, after its previous native geometry has settled.
            controllerView.width = size[0]; controllerView.height = size[1]
            controllerView.chatExpanded = true
            tryCompare(controllerView, "width", size[0])
            tryCompare(controllerView, "height", size[1])
            tryCompare(controllerView.contentItem, "width", size[0])
            tryVerify(function() {
                return Math.abs(controllerView.footer.y + controllerView.footer.height - size[1]) <= 1
            }, 5000, "The footer follows the resized window")
            verify(waitForPolish(controllerView))
            tryCompare(controllerView, "viewingVoice", true)
            showTextChat(controllerView)
            tryVerify(function() { const grid = findChild(controllerView, "voiceRoster"); return grid && grid.visible })
            const gallery = findChild(controllerView, "voiceRoster")
            verify(gallery !== null, "An empty voice chat shows named participants")
            tryCompare(gallery, "visible", true)
            tryCompare(gallery, "count", data.count)
            const originalOrder = gallery.model.map(function(m) { return m.id }).join(",")
            const eligible = channel.participants.filter(function(m) { return m.available && !m.muted && !m.music })
            // Include a speaker at the end of a large roster, outside the first viewport.
            const speakers = data.count === 1 ? eligible : [eligible[0], eligible[1], eligible[eligible.length - 1]]
            for (const member of speakers) levels[member.id] = 0.12
            verify(fixtures.publishLevels(levels))
            verify(strip !== null)
            tryCompare(strip, "count", speakers.length)
            compare(gallery.model.map(function(m) { return m.id }).join(","), originalOrder)
            for (const member of speakers) {
                tryVerify(function() { return visualChild(strip, "speaker_" + member.id) !== null })
                const row = visualChild(strip, "speaker_" + member.id)
                verify(row.Accessible.name.includes(member.name))
                tryVerify(function() { return findChild(row, "participantAvatar").speaking })
                verify(row.mapToItem(strip, 0, 0).x + row.width <= strip.width + 1, "Three simultaneous speakers fit the compact window")
            }
            verify(findChild(controllerView, "chatDraft").visible)
            // Let a still scene finish rendering before requesting the next frame.
            if (data.animation === "off") wait(1000)
            verify(waitForFrame(controllerView.contentItem))
            tryVerify(function() {
                let sampled = 0
                for (const member of gallery.model) {
                    const row = visualChild(gallery, "member_" + member.id)
                    if (!row) continue
                    const y = row.mapToItem(gallery, 0, 0).y
                    if (y >= 0 && y + row.height <= gallery.height) {
                        ++sampled
                        if (!fixtures.portraitHasDetail(findChild(row, "participantAvatar"))) return false
                    }
                }
                return sampled > 0
            })
            findChild(controllerView, "chatDraft").forceActiveFocus()
            mouseMove(controllerView.contentItem, 0, 0)
            for (const member of speakers)
                tryCompare(findChild(visualChild(strip, "speaker_" + member.id), "memberTooltip"), "visible", false)
            verify(waitForFrame(controllerView.contentItem))
            if (imageDirectory.length > 0)
                verify(fixtures.saveWindow(controllerView, imageDirectory + "/voice-" + data.tag + "-" + size[0] + ".png"))
            const lastSpeaker = visualChild(strip, "speaker_" + speakers[speakers.length - 1].id)
            mouseClick(lastSpeaker, lastSpeaker.width / 2, lastSpeaker.height / 2)
            const inspect = findChild(controllerView, "requestInfoDialog")
            tryCompare(inspect, "opened", true)
            compare(findChild(inspect, "requestName").text, speakers[speakers.length - 1].name)
            inspect.close()
        }
        // Join/leave notices leave the gallery intact, actual chat replaces it.
        verify(fixtures.publishLevels({}))
        tryVerify(function() { return Object.keys(remoteChannel.remoteLevels).length === 0 })
        tryCompare(strip, "count", 0)
        verify(findChild(controllerView, "voiceRoster").visible)
        verify(fixtures.advanceTime())
        verify(channel.sendChat("**Bereit für die nächste Runde?**\nTreffpunkt ist die Brücke."))
        tryVerify(function() { return !findChild(controllerView, "chatPanel").showingEmptyContent })
        verify(fixtures.publishLevels(levels))
        tryCompare(strip, "count", Object.keys(levels).length)
        verify(findChild(controllerView, "chatDraft").visible)
        if (data.count === 8) {
            findChild(controllerView, "chatDraft").text = "Ich bringe die Karte mit."
            mouseClick(findChild(controllerView, "sendChat"))
            tryVerify(function() { return findChild(controllerView, "chatPanel").current.messages.some(m => m.text === "Ich bringe die Karte mit.") })
            for (const size of [[390, 700], [1200, 820]]) {
                controllerView.width = size[0]; controllerView.height = size[1]
                verify(waitForPolish(controllerView))
                verify(waitForFrame(controllerView.contentItem))
                verify(!findChild(controllerView, "chatPanel").showingEmptyContent)
                compare(strip.count, 3)
                tryVerify(function() { return strip.contentWidth <= strip.width + 1 }, 5000,
                    "Three speakers fit without horizontal overflow: " + strip.contentWidth + "/" + strip.width)
                tryCompare(findChild(controllerView, "activeSpeakersScrollBar"), "visible", false)
                verify(findChild(controllerView, "chatDraft").visible)
                if (imageDirectory.length > 0)
                    verify(fixtures.saveWindow(controllerView, imageDirectory + "/voice-chat-" + size[0] + ".png"))
            }
        }
        verify(channel.leave())
        tryCompare(strip, "visible", false)
        tryCompare(strip, "count", 0)
    }

    function test_speakersStayWithVoiceWhileReadingAnotherChat() {
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        startControlledVoice(8)
        controllerView.width = 390; controllerView.height = 700
        controllerView.show()
        controllerView.chatExpanded = true
        const other = remoteChannel.ownId
        verify(channel.openChat(other, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(controllerView, "inspectedHost", other)
        tryCompare(controllerView, "viewingVoice", false)
        const active = channel.participants.filter(function(m) { return m.available && !m.muted && !m.music })
        const levels = ({})
        for (const member of active) levels[member.id] = 0.1
        verify(fixtures.publishLevels(levels))
        const strip = findChild(controllerView, "activeSpeakers")
        tryCompare(strip, "count", active.length)
        verify(strip.count > 3)
        verify(strip.contentWidth > strip.width)
        tryCompare(findChild(controllerView, "activeSpeakersScrollBar"), "visible", true)
        compare(findChild(controllerView, "voiceConnection").text, channel.channelName)
        verify(!findChild(controllerView, "chatPanel").showingEmptyContent)
        remoteSession.setAvatarAnimation("off")
        strip.positionViewAtEnd()
        const last = active[active.length - 1]
        tryVerify(function() { return visualChild(strip, "speaker_" + last.id) !== null })
        const tile = visualChild(strip, "speaker_" + last.id)
        const avatar = findChild(tile, "participantAvatar")
        tryCompare(avatar, "speaking", true)
        compare(avatar.frame, 0)
        tile.forceActiveFocus(); keyClick(Qt.Key_Return)
        const inspect = findChild(controllerView, "requestInfoDialog")
        tryCompare(inspect, "opened", true)
        compare(findChild(inspect, "requestIdentity").text, last.id)
        inspect.close()
        // Opening the participant list still refers to voice, not the other chat.
        mouseClick(findChild(controllerView, "voiceMembers"))
        const list = findChild(controllerView, "membersDialog")
        tryCompare(list, "opened", true)
        compare(findChild(controllerView, "allMembers").count, 8)
        list.close()
        verify(session.setMuted(true))
        tryVerify(function() { return !strip.model.some(function(m) { return m.id === channel.ownId }) })
        verify(fixtures.populateMembers(0))
        tryCompare(strip, "count", 0)
        verify(channel.leave())
        tryCompare(strip, "visible", false)
    }

    function test_all64MembersAreReachableFromVoiceRoster() {
        if (Qt.platform.os === "ios" || Qt.platform.os === "android") orientChat(false)
        else { view.width = 460; view.height = 700 }
        verify(fixtures.startHost())
        // Generate fixture identities before the owner's live connection needs heartbeats.
        verify(fixtures.populateMembers(63))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        membershipEvents.clear()
        // The fixture admits 63 TLS peers in sequence. One second per peer plus
        // UI propagation leaves a bounded deadline on slower native runners.
        tryVerify(function() { return channel.participants.length === 64 && view.chatMembers.length === 64 }, 90000)
        verify(membershipEvents.signalArguments.every(event => event[0] !== "leave"),
            "Preparing roster participants must not disconnect the owner")
        showTextChat()
        const more = findChild(view, "voiceMembers")
        tryVerify(function() { return more && more.visible })
        compare(more.text, "64")
        tryVerify(function() { const grid = findChild(view, "voiceRoster"); return grid && grid.visible })
        const inlineGrid = findChild(view, "voiceRoster")
        verify(inlineGrid && inlineGrid.visible)
        compare(inlineGrid.count, 64)
        compare(findChild(view, "leaveChannel"), null)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/members-64-channel.png"))
        mouseClick(more)
        const dialog = findChild(view, "membersDialog"), grid = findChild(view, "allMembers")
        tryCompare(dialog, "opened", true)
        tryCompare(grid, "count", 64)
        tryVerify(function() { return grid.height > 100 })
        tryVerify(function() {
            for (const member of grid.model) {
                const row = visualChild(grid, "member_" + member.id)
                if (!row) continue
                const y = row.mapToItem(grid, 0, 0).y
                if (y >= 0 && y + row.height <= grid.height
                    && !fixtures.portraitHasDetail(findChild(row, "participantAvatar"))) return false
            }
            return true
        })
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/members-64-list.png"))
        grid.positionViewAtEnd()
        const last = grid.model[63]
        tryVerify(function() { return visualChild(grid, "member_" + last.id) !== null })
        const row = visualChild(grid, "member_" + last.id)
        tryVerify(function() { const p = row.mapToItem(grid, 0, 0); return p.y >= 0 && p.y + row.height <= grid.height + 1 })
        mouseClick(row, row.width / 2, row.height / 2)
        const info = findChild(view, "requestInfoDialog")
        tryCompare(info, "opened", true)
        compare(findChild(info, "requestName").text, last.name)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/members-64-inspect.png"))
        info.close(); tryCompare(info, "visible", false)
        mouseClick(more)
        tryCompare(dialog, "opened", true)
        grid.positionViewAtBeginning()
        const firstId = grid.model[0].id
        const first = visualChild(grid, "member_" + firstId)
        verify(first !== null)
        first.forceActiveFocus(); keyClick(Qt.Key_Return)
        tryCompare(info, "opened", true)
        compare(findChild(info, "requestIdentity").text, firstId)
        verify(fixtures.populateMembers(0))
        tryVerify(function() { return channel.participants.length === 1 })
    }

    function test_channelTreeAndIconControlsFitCompactWindow() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryCompare(remoteChannel, "chatReady", true)
        tryVerify(function() { return channel.participants.length === 2 })
        showTextChat()
        tryVerify(function() { const grid = findChild(view, "voiceRoster"); return grid && grid.visible })
        const inlineGrid = findChild(view, "voiceRoster")
        verify(inlineGrid && inlineGrid.visible)
        compare(inlineGrid.count, 2)
        verify(!view.header, "Channel content starts without an app header")
        verify(findChild(view, "leaveChannel") === null, "Leave stays in the channel menu")
        for (const size of [[460, 560], [360, 360], [900, 480]]) {
            view.width = size[0]; view.height = size[1]
            waitForRendering(view.contentItem)
            const channelScroll = findChild(view, "conversation")
            const send = findChild(view, "sendChat")
            tryVerify(function() {
                const position = send.mapToItem(channelScroll, 0, 0)
                return position.y >= 0 && position.y + send.height <= channelScroll.height
            }, 1500, "The composer stays fully usable after shrinking the channel window")
            for (const name of ["addChannel", "openSettings", "mute", "deafen"]) {
                const control = findChild(view, name)
                const pos = control.mapToItem(view.footer, 0, 0)
                verify(control.visible)
                verify(pos.x >= 0 && pos.x + control.width <= view.footer.width, name)
                verify(pos.y >= 0 && pos.y + control.height <= view.footer.height, name)
                verify(control.iconOnly)
            }
            verify(!findChild(view, "remoteToggle").visible)
            verify(session.available)
            for (const member of channel.participants) {
                const row = visualChild(inlineGrid, "member_" + member.id)
                const avatar = row ? findChild(row, "participantAvatar") : null
                tryVerify(function() { return fixtures.portraitHasDetail(avatar) }, 5000, "Every visible channel portrait is painted")
            }
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/channels-new-" + size[0] + ".png"))
        }
        const summary = findChild(view, "voiceMembers")
        verify(summary && summary.visible)
        verify(fixtures.pressAccessible(summary))
        const members = findChild(view, "membersDialog")
        tryCompare(members, "opened", true)
        tryCompare(findChild(members, "allMembers"), "count", 2)
        members.close()
        tryCompare(members, "visible", false)
        channel.leave()
        const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        verify(row)
        waitForRendering(row)
        mouseDoubleClickSequence(row, 35, row.height / 2)
        verify(fixtures.waitForVoiceJoin(channel.ownId), channel.status)
        mouseClick(findChild(view, "deafen")); compare(session.deafened, true)
        compare(findChild(view, "deafen").glyph, "deafen")
        mouseClick(findChild(view, "deafen")); compare(session.deafened, false)
        mouseClick(findChild(view, "addChannel"))
        tryCompare(findChild(view, "discoverDialog"), "opened", true)
        findChild(view, "discoverDialog").close()
        tryCompare(findChild(view, "discoverDialog"), "visible", false)
        mouseClick(findChild(view, "openSettings"))
        tryCompare(findChild(view, "settingsDialog"), "opened", true)
        verify(session.available)
        if (imageDirectory.length > 0) {
            view.width = 560; view.height = 720
            for (let page = 0; page < 4; ++page) {
                view.settingsPage = page
                findChild(view, "settingsScroll").contentItem.contentY = 0
                waitForRendering(view.contentItem)
                verify(fixtures.saveWindow(view, imageDirectory + "/settings-" + ["general", "input", "output", "about"][page] + ".png"))
            }
        }
    }

    function test_aboutUpdateCheckOnlyAppearsForAnAvailableUpdater() {
        session.setMuted(false)
        view.openSettings(3)
        const button = findChild(view, "checkUpdates")
        verify(button && !button.visible)
        updateDisplay.available = false; updateDisplay.checks = 0
        view.updates = updateDisplay
        verify(!button.visible)
        updateDisplay.available = true
        tryCompare(button, "visible", true)
        reveal(button); mouseClick(button)
        compare(updateDisplay.checks, 1)
        verify(session.available && session.transmissionAllowed)
        view.closeSettings()
    }

    function test_textSizeCanDoubleWithoutLosingSettingsOrVoice() {
        view.width = 360; view.height = 640
        view.openSettings(0)
        const choice = findChild(view, "textSizeChoice")
        verify(choice, "Profile must offer text enlargement")
        reveal(choice)
        choice.forceActiveFocus()
        keyClick(Qt.Key_End)
        compare(session.textScale, 200)
        compare(view.font.pixelSize, 28)
        verify(session.available)
        for (let page = 0; page < 4; ++page) {
            view.settingsPage = page
            verify(waitForFrame(view.contentItem))
            const tabs = findChild(view, "settingsSection")
            verify(tabs.width <= view.width)
            const tab = tabs.itemAt(page)
            verify(tab.height >= tab.contentItem.implicitHeight)
            if (page === 1 || page === 2) {
                const scroll = findChild(view, "audioSettingsScroll")
                verify(findChild(view, "audioSettingsContent").width <= scroll.availableWidth)
                const slider = findChild(view, page === 1 ? "voiceThreshold" : "playbackVolume")
                verify(slider)
                const label = findChild(slider, "valueLabel")
                verify(label.x >= 0 && label.x + label.width <= slider.width + 1)
            }
            if (page === 3 && supporterLicense.directDistribution) {
                const preview = findChild(view, "supporterAvatarPreview")
                tryVerify(function() {
                    const canvas = preview.currentItem && findChild(preview.currentItem, "avatarCanvas")
                    return canvas && fixtures.portraitHasDetail(canvas.parent)
                }, 5000, "Enlarged About page must finish drawing its avatar preview")
            }
            if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/text-200-" + page + ".png"))
        }
        view.settingsPage = 0
        reveal(choice)
        choice.forceActiveFocus()
        keyClick(Qt.Key_Home)
        compare(session.textScale, 100)
        compare(view.font.pixelSize, 14)
        view.closeSettings()
    }

    function test_paletteTextContrast_data() {
        const rows = []
        for (const mode of ["light", "dark"])
            for (const palette of ["plum", "ocean", "forest", "graphite"])
                rows.push({ tag: mode + "-" + palette, mode: mode, palette: palette })
        return rows
    }

    function test_reduceMotionFollowsOverrideAndResetsToSystem() {
        view.openSettings(0)
        const choice = findChild(view,"motionChoice")
        verify(!!choice)
        reveal(choice)
        systemAppearance.reducedMotion=true
        tryCompare(view,"animateAvatars",false)
        choice.forceActiveFocus()
        keyClick(Qt.Key_Home)
        keyClick(Qt.Key_Down)
        tryCompare(view,"animateAvatars",true)
        keyClick(Qt.Key_Home)
        systemAppearance.reducedMotion=false
        tryCompare(view,"animateAvatars",false)
        keyClick(Qt.Key_End)
        tryCompare(view,"animateAvatars",true)
    }

    function test_avatarAnimationChoice_data() {
        return [
            {tag: "wide", language: "en", width: 1120, scale: 100},
            {tag: "compact-de", language: "de", width: 360, scale: 100},
            {tag: "compact-rtl", language: "ar", width: 360, scale: 100},
            {tag: "large-text", language: "en", width: 360, scale: 200}
        ]
    }
    function test_avatarAnimationChoice(row) {
        verify(session.setLanguage(row.language))
        verify(session.setTextScale(row.scale))
        view.width = row.width; view.height = 680
        view.openSettings(0)
        const choice = findChild(view, "avatarAnimationChoice")
        verify(choice, "Avatar animation must offer On, Off and System")
        compare(choice.count, 3)
        tryCompare(choice, "currentIndex", 2)
        reveal(choice)
        portrait.visible = true; portrait.online = true; portrait.muted = false; portrait.level = 0.2
        portrait.animated = Qt.binding(() => view.animateAvatars)
        for (const mode of ["on", "off", "system"]) {
            choice.forceActiveFocus()
            keyClick(Qt.Key_Home)
            for (let index = 0; index < ["on", "off", "system"].indexOf(mode); ++index) keyClick(Qt.Key_Down)
            compare(session.avatarAnimation, mode)
            tryCompare(choice.contentItem, "truncated", false)
            for (const reduced of [false, true]) {
                systemAppearance.reducedMotion = reduced
                const moving = mode === "on" || (mode === "system" && !reduced)
                compare(view.animateAvatars, moving)
                const columns = new Set()
                for (const time of [0, 127, 305, 423]) {
                    portrait.animationTime = time
                    columns.add(portrait.column)
                    if (!moving) compare(portrait.column, 0)
                }
                if (moving) verify(columns.size > 1)
                verify(portrait.speaking, "Static portraits retain speaking feedback")
                portrait.systemMessage = true
                verify(portrait.atlasSource.toString().endsWith(moving ? "system-animated.png" : "system.png"))
                portrait.systemMessage = false
                compare(session.avatarAnimation, mode)
            }
        }
        verify(waitForFrame(view.contentItem))
        verify(choice.width <= view.width)
        const label = findChild(view, "avatarAnimationLabel")
        verify(label && label.width > 0 && label.height >= label.implicitHeight)
        const shelf = findChild(view, "avatarShelf")
        // At large text sizes the selector and portrait cannot share the viewport.
        // Render each visible surface before inspecting its pixels.
        reveal(shelf)
        tryVerify(() => {
            const canvas = shelf.currentItem && findChild(shelf.currentItem, "avatarCanvas")
            return canvas && fixtures.portraitHasDetail(canvas.parent)
        })
        reveal(choice)
        verify(waitForFrame(view.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/avatar-animation-" + row.tag + ".png"))
        view.closeSettings()
    }

    function test_systemAccessibilityChangesKeepSavedPreferences() {
        portrait.visible = true; portrait.online = true
        portrait.animated = Qt.binding(() => view.animateAvatars)
        verify(session.setAvatarAnimation("system"))
        verify(session.setTextScale(125))
        systemAppearance.reducedMotion = true
        systemAppearance.textScale = 1.5
        compare(view.font.pixelSize, Math.round(14 * 1.25 * 1.5))
        for (const time of [0, 127, 2305, 6123]) {
            portrait.animationTime = time
            compare(portrait.column, 0)
        }
        compare(session.avatarAnimation, "system")
        compare(session.textScale, 125)
        portrait.systemMessage = true
        verify(waitForFrame(portrait))
        tryVerify(() => fixtures.portraitHasDetail(portrait, false))
        systemAppearance.reducedMotion = false
        systemAppearance.textScale = 1
        compare(view.font.pixelSize, Math.round(14 * 1.25))
        verify(portrait.atlasSource.toString().endsWith("system-animated.png"))
    }

    function verifyTextContrast(foreground,background,description) {
        function luminance(color) {
            return [color.r, color.g, color.b].map(c => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4))
                .reduce((sum, c, index) => sum + c * [0.2126, 0.7152, 0.0722][index], 0)
        }
        const a = luminance(foreground), b = luminance(background)
        const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
        verify(ratio >= 4.5, description+" contrast: "+ratio)
    }
    function test_paletteTextContrast(row) {
        verify(session.setTheme(row.mode)); verify(session.setPalette(row.palette))
        for (const foreground of [Theme.text, Theme.muted, Theme.accent, Theme.warning, Theme.danger]) {
            for (const background of [Theme.background, Theme.surface, Theme.raised, Theme.input]) {
                verifyTextContrast(foreground,background,"Small text")
            }
        }
    }

    function test_aboutUsesLogoVersionRotatingTextAndVerifiedSupportLinksWithoutMuting() {
        session.setMuted(false)
        view.openSettings(3)
        const about = findChild(view, "aboutSettings")
        verify(about && about.visible)
        verify(session.available && session.transmissionAllowed)
        tryCompare(findChild(view, "aboutLogo"), "status", Image.Ready)
        verify(findChild(view, "aboutVersion").text.indexOf(Qt.application.version) >= 0)
        verify(findChild(view, "aboutLicense").text.indexOf("GPL-3.0") >= 0)
        let previous = findChild(view, "aboutSentence").text
        verify(previous.length > 0)
        for (let i = 0; i < 8; ++i) {
            view.closeSettings(); view.openSettings(3)
            const next = findChild(view, "aboutSentence").text
            verify(next.length > 0 && next !== previous)
            previous = next
            verify(session.available && session.transmissionAllowed)
        }
        const expected = {
            installation: "https://yunabraska.github.io/SquadSpeak/install.html",
            repository: "https://github.com/YunaBraska/SquadSpeak",
            privacy: "https://yunabraska.github.io/SquadSpeak/privacy.html",
            issues: "https://github.com/YunaBraska/SquadSpeak/issues/new"
        }
        if (supporterLicense.directDistribution) {
            Object.assign(expected, {
                sponsors: "https://github.com/sponsors/YunaBraska",
                coffee: "https://buymeacoffee.com/YunaBraska",
                kofi: "https://ko-fi.com/YunaBraska",
                liberapay: "https://liberapay.com/YunaBraska"
            })
        }
        for (const key of Object.keys(expected)) {
            const button = visualChild(findChild(view, "settingsDialog").contentItem, "aboutLink_" + key)
            verify(button); reveal(button); openedLinks.clear(); mouseClick(button)
            compare(openedLinks.count, 1)
            compare(openedLinks.signalArguments[0][0], expected[key])
        }
        findChild(view, "settingsScroll").contentItem.contentY = 0
        waitForRendering(view.contentItem)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/settings-about.png"))
        view.width = 360; view.height = 480
        waitForRendering(view.contentItem)
        verify(about.width <= findChild(view, "settingsScroll").availableWidth)
        view.closeSettings()
    }

    function test_storeBuildHidesDonationLinks() {
        if (supporterLicense.directDistribution) return
        view.openSettings(3)
        const content = findChild(view, "settingsDialog").contentItem
        for (const key of ["sponsors", "coffee", "kofi", "liberapay"])
            verify(!visualChild(content, "aboutLink_" + key))
        view.closeSettings()
    }

    function test_aboutVersionFitsAvailableWidth_data() {
        return [
            { tag: "stable-narrow", version: "2026.10.11", width: 320 },
            { tag: "snapshot-narrow", version: "2026.10.11-SNAPSHOT.38093456651", width: 320 },
            { tag: "snapshot-wide", version: "2026.10.11-SNAPSHOT.38093456651", width: 560 }
        ]
    }

    function test_aboutVersionFitsAvailableWidth(row) {
        const previous = Qt.application.version
        try {
            Qt.application.version = row.version
            view.width = row.width
            view.openSettings(3)
            const about = findChild(view, "aboutSettings")
            const version = findChild(view, "aboutVersion")
            waitForRendering(view.contentItem)
            tryVerify(() => about.width <= findChild(view, "settingsScroll").availableWidth)
            verify(version.text.indexOf(row.version) >= 0)
            tryVerify(() => version.contentWidth <= version.width + 1)
            tryVerify(() => version.contentHeight <= version.height + 1)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/about-" + row.tag + ".png"))
        } finally {
            Qt.application.version = previous
            view.closeSettings()
        }
    }

    function test_palettesAndStationCrudInSettings() {
        view.openSettings(0)
        const palette = findChild(view, "paletteChoice")
        verify(palette)
        session.setMuted(false)
        for (const mode of ["light", "dark"]) {
            verify(session.setTheme(mode))
            for (let i = 0; i < 4; ++i) {
                palette.currentIndex = i
                palette.activated(i)
                compare(session.palette, ["plum", "ocean", "forest", "graphite"][i])
                verify(session.transmissionAllowed)
                waitForRendering(view.contentItem)
                if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/theme-" + mode + "-" + session.palette + ".png"))
            }
        }
        session.setPalette("plum"); session.setTheme("system")
        verify(fixtures.startHost())
        view.closeSettings()
        view.selectedHost = channel.ownId
        const browse = findChild(view, "browseStations")
        openOwnChatActions()
        verify(browse.visible)
        waitForRendering(browse); mouseClick(browse)
        const results = findChild(view, "radioResults")
        tryCompare(results, "count", 50)
        verify(results.total > 2000)
        results.positionViewAtEnd()
        tryVerify(function() { return results.count > 50 })
        const search = findChild(view, "radioSearch")
        search.text = "classical"
        tryVerify(function() { return results.query === "classical" && results.count > 0 })
        search.text = "unfindablexyzq"
        tryCompare(results, "total", 0)
        search.text = ""
        tryCompare(results, "count", 50)
        waitForRendering(view.contentItem)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/radio-browser.png"))
        const add = findChild(view, "addStation")
        mouseClick(add)
        const name = "<b>Station test</b>"
        findChild(view, "stationName").text = name
        findChild(view, "stationUrl").text = fixtures.stationUrl()
        stationSaves.clear()
        mouseClick(findChild(view, "saveStation"))
        tryCompare(stationSaves, "count", 1, 17000)
        verify(stationSaves.signalArguments[0][1], "Station validation: " + radio.error)
        tryCompare(findChild(view, "stationEditor"), "visible", false)
        compare(radio.stations.length, 1)
        const id = radio.stations[0].id
        tryCompare(results.model.get(0).entry, "id", id)
        results.positionViewAtBeginning()
        results.forceLayout()
        const play = visualChild(findChild(view, "radioBrowser").contentItem, "playStation_" + id)
        verify(play); mouseClick(play)
        verify(radio.active); compare(radio.selectedId, id)
        tryCompare(radio, "state", "playing", 17000)
        verify(findChild(view, "radioStreamStatus").visible)
        verify(findChild(view, "radioStreamStatus").text.indexOf(name) >= 0)
        compare(findChild(view, "radioStreamStatus").textFormat, Text.PlainText)
        mouseClick(findChild(view, "stopCurrentStation"))
        compare(radio.active, false)
        verify(radio.removeStation(id))
        compare(radio.stations.length, 0)
        view.closeSettings()
    }

    function test_radioValidationStaysWithRadioControls() {
        verify(fixtures.startHost())
        view.selectedHost = channel.ownId
        const browser = findChild(view, "radioBrowser")
        browser.open()
        tryCompare(browser, "opened", true)
        verify(fixtures.pressAccessible(findChild(view, "addStation")))
        const editor = findChild(view, "stationEditor")
        tryCompare(editor, "opened", true)
        findChild(view, "stationName").text = "Invalid test station"
        findChild(view, "stationUrl").text = "not-a-stream"
        verify(fixtures.pressAccessible(findChild(view, "saveStation")))
        tryVerify(function() { return radio.error.length > 0 })
        function showsError(item) {
            if (!item.visible) return false
            if (item.text === radio.error) return true
            return (item.children || []).some(showsError)
        }
        verify(showsError(editor.contentItem))
        editor.close()
        verify(showsError(browser.contentItem))
        browser.close()
        const info = openOwnChannelInfo()
        verify(!showsError(info.contentItem), "A rejected stream URL must not appear as a channel configuration error")
    }

    function test_profileCanBeEditedWithoutMutingVoice() {
        session.setMuted(false)
        const previous = session.userName
        view.openSettings(0)
        const dialog = findChild(view, "settingsDialog")
        tryCompare(dialog, "opened", true)
        verify(session.available)
        verify(session.transmissionAllowed)
        const carousel = findChild(dialog, "avatarShelf")
        carousel.forceActiveFocus()
        tryCompare(carousel,"activeFocus",true)
        const steps=(session.avatars.indexOf("mechanic")-carousel.currentIndex+carousel.count)%carousel.count
        for(let i=0;i<steps;i++)keyClick(Qt.Key_Right)
        tryVerify(()=>carousel.currentItem?.objectName==="avatarChoice_mechanic" &&
            Math.abs(carousel.currentItem.x+carousel.currentItem.width/2-carousel.width/2)<1)
        function waitForPortraits(minimum) {
            tryVerify(function() {
                let visible = 0
                for (const id of session.avatars) {
                    const choice = visualChild(carousel, "avatarChoice_" + id)
                    if (!choice || !choice.visible) continue
                    const canvas = findChild(choice, "avatarCanvas")
                    if (!canvas) return false
                    const avatar = canvas.parent
                    const x = avatar.mapToItem(carousel, 0, 0).x
                    if (x + avatar.width <= 0 || x >= carousel.width) continue
                    // The placeholder glyph alone can pass a contrast check.
                    if (!canvas.portraitReady) return false
                    if (x < 0 || x + avatar.width > carousel.width) continue
                    if (!fixtures.portraitHasDetail(avatar, !avatar.online)) return false
                    ++visible
                }
                return visible >= minimum
            }, 5000, "Visible profile choices finish drawing their portraits")
        }
        waitForPortraits(1)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/profile-before.png"))
        mouseClick(carousel,carousel.width/2,44)
        compare(session.avatar, "mechanic")
        const name = findChild(dialog, "userName")
        // Edit through the field so a script assignment cannot detach its profile binding.
        name.clear(); name.insert(0,"New name"); mouseClick(findChild(dialog, "saveDisplayName"))
        compare(session.userName, "New name")
        verify(session.transmissionAllowed)
        name.clear(); name.insert(0,"  "); mouseClick(findChild(dialog, "saveDisplayName"))
        compare(session.userName, "New name")
        verify(session.error.length > 0)
        name.clear(); name.insert(0,"New name"); verify(session.setUserName("New name"))
        for (const mode of ["light", "dark", "system"]) {
            verify(session.setTheme(mode))
            tryCompare(Theme, "mode", mode)
            if (mode !== "system") compare(Theme.dark, mode === "dark")
            waitForRendering(dialog.contentItem)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/settings-" + mode + ".png"))
        }
        dialog.close()
        session.setUserName(previous)
        session.setAvatar("mossling")
        view.width = 560; view.height = 720
        view.openSettings(0)
        tryCompare(dialog, "opened", true)
        waitForPortraits(3)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/settings-general.png"))
    }

    function test_longNamesKeepConversationControlsInsideCompactWindow() {
        const previousUser = session.userName
        const previousChannel = channel.channelName
        const longName = "W".repeat(64)
        try {
            verify(session.setUserName(longName))
            verify(channel.setChannelName(longName))
            verify(fixtures.startHost())
            verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            view.width = 400
            view.height = 420
            tryCompare(visualChild(view.contentItem, "channelName_" + channel.ownId), "text", longName)
            waitForRendering(view.contentItem)
            for (const name of ["mute", "deafen"] ) {
                const control = findChild(view, name)
                const pos = control.mapToItem(view.contentItem, 0, 0)
                verify(control.visible)
                verify(pos.x >= 0 && pos.x + control.width <= view.width,
                    name + " bleibt bei langen Namen im Fenster")
            }
        } finally {
            session.setUserName(previousUser)
            channel.setChannelName(previousChannel)
        }
    }

    function test_passwordDialogsSetSaveJoinAndRemove() {
        view.width = 400
        view.height = 420
        verify(fixtures.startHost())
        openOwnChannelInfo()
        const edit = findChild(view, "editHostPassword")
        waitForRendering(view.contentItem)
        openRoomSection("roomPreferences")
        reveal(edit)
        mouseClick(edit)
        const hostDialog = findChild(view, "hostPasswordDialog")
        tryCompare(hostDialog, "opened", true)
        findChild(hostDialog, "hostPasswordValue").text = "local secret"
        mouseClick(findChild(hostDialog, "saveHostPassword"))
        tryCompare(channel, "passwordBusy", false)
        compare(channel.passwordProtected, true)
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(remoteChannel.setHostPassword("remote secret"))
        tryCompare(remoteChannel, "passwordBusy", false)
        const discovery = findChild(view, "discoverDialog")
        discovery.open()
        tryCompare(discovery, "opened", true)
        verify(channel.join(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        const dialog = findChild(view, "joinPasswordDialog")
        tryCompare(dialog, "opened", true)
        tryCompare(discovery, "opened", false)
        const value = findChild(dialog, "joinPasswordValue")
        compare(value.echoMode, TextInput.Password)
        value.text = "remote secret"
        findChild(dialog, "rememberChannelPassword").checked = true
        const submit = findChild(dialog, "submitChannelPassword")
        const bounds = submit.mapToItem(dialog.contentItem, 0, 0)
        verify(bounds.y >= 0 && bounds.y + submit.height <= dialog.contentItem.height)
        if (imageDirectory.length > 0) fixtures.saveWindow(view, imageDirectory + "/channel-password.png")
        mouseClick(submit)
        tryCompare(channel, "chatReady", true)
        tryCompare(dialog, "opened", false)
        compare(channel.passwordSaved, true)
        verify(session.available)
        openOwnChannelInfo()
        openRoomSection("roomPreferences")
        reveal(edit)
        mouseClick(edit)
        tryCompare(hostDialog, "opened", true)
        compare(findChild(hostDialog, "hostPasswordValue").text, "")
        mouseClick(findChild(hostDialog, "removeHostPassword"))
        compare(channel.passwordProtected, false)
        channel.forgetPassword()
        channel.leave()
        remoteChannel.stopHost()
    }

    function test_hostGrantsAndRevokesControlThroughAccessibilityWithoutClientPairing() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(remoteChannel, "chatReady", true)
        view.memberOptions({id: remoteChannel.ownId, name: remoteSession.userName}, channel.ownId)
        const memberInfo = findChild(view, "requestInfoDialog")
        tryCompare(memberInfo, "opened", true)
        verify(findChild(memberInfo, "memberActions").visible)
        verify(waitForRendering(memberInfo.contentItem))
        mouseClick(findChild(memberInfo, "memberActions"))
        const grant = findChild(view, "allowRemoteControl")
        verify(grant !== null)
        tryCompare(grant.menu, "opened", true)
        verify(grant.visible && grant.enabled)
        waitForRendering(grant)
        verify(fixtures.pressAccessible(grant))
        tryVerify(function() { return remoteChannel.remoteOffers.length === 1 })
        memberInfo.close()
        tryCompare(memberInfo, "opened", false)
        verify(!remoteChannel.remoteMode)
        compare(channel.controlRequests.length, 0)
        controllerView.show()
        controllerView.requestActivate()
        tryCompare(controllerView, "active", true)
        const toggle = findChild(controllerView, "remoteToggle")
        tryCompare(toggle, "visible", true)
        verify(waitForPolish(controllerView))
        verify(waitForFrame(controllerView.contentItem))
        verify(remoteSession.setPttButtonHeld(true))
        verify(remoteSession.pttInputHeld)
        mouseClick(toggle)
        tryVerify(()=>controllerView.notice.includes("Release"))
        verify(!remoteChannel.remoteMode)
        verify(remoteSession.setPttButtonHeld(false))
        mouseClick(toggle)
        tryCompare(remoteChannel, "remoteAllowed", true)
        verify(!remoteChannel.joined)
        controllerView.close()
        view.show()
        view.requestActivate()
        tryCompare(view, "active", true)
        const info = openOwnChannelInfo()
        verify(waitForPolish(view))
        verify(waitForFrame(info.contentItem))
        mouseClick(findChild(info,"roomAccess"))
        tryCompare(info, "accessFilter", "all")
        tryVerify(()=>!!visualChild(info.contentItem,"manageMember_"+remoteChannel.ownId)?.visible)
        const manage = visualChild(info.contentItem, "manageMember_" + remoteChannel.ownId)
        verify(manage !== null, "Control can still be revoked after the member switches to controller mode")
        reveal(manage); mouseClick(manage)
        tryCompare(grant.menu, "opened", true)
        verify(grant.checked)
        waitForRendering(grant)
        verify(fixtures.pressAccessible(grant))
        tryCompare(remoteChannel, "remoteMode", false)
        tryCompare(toggle, "visible", false)
        compare(channel.controllers.length, 0)
    }

    function test_memberTooltipDisplaysTheLiteralName_data() {
        return [{tag: "plain", name: "Member & Studio"},
                {tag: "markup", name: "<b>Member</b>"},
                {tag: "font", name: "<font size='1'>Member</font>"},
                {tag: "image", name: "<img src='http://127.0.0.1:1/avatar.png'>"}]
    }
    function test_memberTooltipDisplaysTheLiteralName(data) {
        const previous = remoteSession.userName
        try {
            verify(remoteSession.setUserName(data.name))
            verify(fixtures.startHost())
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            verify(channel.decide(remoteChannel.ownId, true))
            verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(remoteChannel, "chatReady", true)
            view.chatExpanded = false
            const avatarName = "channelAvatar_" + channel.ownId + "_" + remoteChannel.ownId
            tryVerify(function() { return visualChild(view.contentItem, avatarName) !== null })
            const avatar = visualChild(view.contentItem, avatarName)
            view.raise(); view.requestActivate()
            tryCompare(view, "active", true)
            verify(waitForRendering(avatar))
            const tip = findChild(avatar, "memberTooltip")
            mouseMove(view.contentItem, 0, 0)
            tryCompare(tip, "visible", false)
            const hoverPoint = avatar.mapToItem(view.contentItem, avatar.width / 2, avatar.height / 2)
            mouseMove(view.contentItem, hoverPoint.x, hoverPoint.y)
            tryCompare(tip, "visible", true)
            compare(tip.text, data.name)
            const reference = createTemporaryObject(literalName, test, {text: data.name, font: tip.font})
            verify(reference)
            waitForRendering(tip.contentItem)
            fuzzyCompare(tip.contentItem.implicitWidth, reference.implicitWidth, 0.1)
            if (imageDirectory.length > 0 && data.tag === "markup") {
                tryVerify(function() { return fixtures.portraitHasDetail(avatar) })
                verify(fixtures.saveWindow(view, imageDirectory + "/literal-member-tooltip.png"))
            }
            tip.close()
        } finally {
            verify(remoteSession.setUserName(previous))
        }
    }

    function test_remoteViewUsesTargetIdentityAndExclusiveMode() {
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        verify(channel.decide(remoteChannel.ownId, true))
        verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(remoteChannel, "chatReady", true)
        view.memberOptions({id: remoteChannel.ownId, name: remoteSession.userName}, channel.ownId)
        const memberInfo = findChild(view, "requestInfoDialog")
        tryCompare(memberInfo, "opened", true)
        verify(waitForRendering(memberInfo.contentItem))
        mouseClick(findChild(memberInfo, "memberActions"))
        const grant = findChild(view, "allowRemoteControl")
        verify(grant !== null)
        tryCompare(grant.menu, "opened", true)
        verify(grant.visible && grant.enabled)
        waitForRendering(grant)
        mouseClick(grant)
        tryVerify(function() { return remoteChannel.remoteOffers.length === 1 })
        memberInfo.close()
        verify(remoteChannel.chooseRemoteOffer(channel.ownId))
        tryCompare(remoteChannel, "remoteAllowed", true)
        tryVerify(function() { return remoteChannel.remoteView.joined === true })
        compare(remoteChannel.joined, false)
        controllerView.show()
        tryCompare(controllerView, "activeHost", channel.ownId)
        controllerView.memberOptions({id: "remote-inspect-member", name: "Robin"}, channel.ownId)
        const remoteInfo = findChild(controllerView, "requestInfoDialog")
        tryCompare(remoteInfo, "opened", true)
        verify(!findChild(remoteInfo, "memberVolume").visible)
        verify(findChild(remoteInfo, "memberLanguageControls") === null)
        verify(!findChild(remoteInfo, "memberActions").visible)
        remoteInfo.close(); tryCompare(remoteInfo, "visible", false)
        tryVerify(function() {
            const joined = findChild(controllerView, "voiceConnection")
            return joined !== null && joined.visible && joined.Accessible.name.includes("You host")
        }, 5000, "Remote mode shows the controlled device's ownership and voice participation")
        verify(!controllerView.header)
        const targetName = findChild(controllerView, "remoteTargetName")
        verify(targetName && targetName.visible)
        const context = findChild(controllerView, "remoteContext")
        verify(context && context.visible)
        compare(findChild(context, "remoteContextTitle").text, "Remote control")
        compare(targetName.text, remoteChannel.remoteView.name)
        verify(session.setUserName("Willow Remote"))
        tryCompare(targetName, "text", "Willow Remote")
        compare(findChild(context, "remoteContextAvatar").name, "Willow Remote")
        verify(!findChild(controllerView, "addChannel").visible)
        verify(!findChild(controllerView, "openSettings").visible)
        mouseClick(findChild(controllerView, "mute"))
        tryCompare(session, "muted", false)
        mouseClick(findChild(controllerView, "deafen"))
        tryCompare(session, "deafened", true)
        controllerView.chatExpanded = true
        const chat = findChild(controllerView, "chatPanel")
        tryCompare(controllerView,"studioSelected",true)
        verify(remoteChannel.officeAction(channel.ownId,{op:"view",chat:true}))
        tryCompare(controllerView,"studioSelected",false)
        tryCompare(chat, "visible", true)
        const draft = findChild(chat, "chatDraft")
        draft.text = "Sent from the remote keyboard"
        const send = findChild(chat, "sendChat")
        tryCompare(send, "enabled", true)
        waitForRendering(send)
        mouseClick(send)
        tryCompare(draft, "text", "")
        const last = channel.messages[channel.messages.length - 1]
        compare(last.sender, channel.ownId)
        compare(last.name, session.userName)
        verify(!remoteChannel.joined)
        const levels = ({})
        levels[channel.ownId] = 0.1
        verify(fixtures.publishLevels(levels))
        const speakerList = findChild(controllerView, "activeSpeakers")
        tryVerify(function() {
            return visualChild(speakerList, "speaker_" + channel.ownId) !== null
                && visualChild(chat, "messageAvatar_" + channel.ownId) !== null
        })
        const rowPortrait = findChild(visualChild(speakerList, "speaker_" + channel.ownId), "participantAvatar")
        const messagePortrait = visualChild(chat, "messageAvatar_" + channel.ownId)
        verify(rowPortrait !== null && messagePortrait !== null)
        tryVerify(function() { return rowPortrait.activity > 0 && messagePortrait.activity > 0 })
        compare(messagePortrait.stateRow, rowPortrait.stateRow)
        for (const time of [0, 400, 1000, 1700, 4500, 9100]) {
            controllerView.avatarTime = time
            compare(messagePortrait.frame, rowPortrait.frame)
            compare(messagePortrait.variant, rowPortrait.variant)
        }
        remoteSession.setAvatarAnimation("off")
        compare(messagePortrait.frame, 0); compare(rowPortrait.frame, 0)
        verify(messagePortrait.activity > 0, "Disabling animation preserves the speaking indicator")
        remoteSession.setAvatarAnimation("system")
        session.setDeafened(false)
        session.setMuted(true)
        tryCompare(messagePortrait, "stateRow", 2)
        tryVerify(function() {
            return visualChild(speakerList, "speaker_" + channel.ownId) === null
        })
        for (const size of [[560, 780], [320, 568]]) {
            controllerView.width = size[0]; controllerView.height = size[1]
            controllerView.update()
            verify(waitForRendering(context))
            verify(context.width <= controllerView.width)
            verify(targetName.width > 0)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(controllerView,
                imageDirectory + "/remote-context-" + size[0] + ".png"))
        }
        verify(fixtures.pressAccessible(findChild(chat, "chatAdd")))
        tryCompare(findChild(chat, "chatAddMenu"), "opened", true)
        findChild(chat, "chatAddMenu").close()
        verify(remoteChannel.officeAction(channel.ownId,{op:"view",chat:false}))
        tryCompare(controllerView,"studioSelected",true)
        verify(remoteChannel.gameAction("start", {id:"", round:0}))
        tryVerify(function() { return channel.currentGame.phase === "waiting" && controllerView.currentGame.id === channel.currentGame.id })
        controllerQuitRequests.clear()
        controllerView.confirmQuit()
        compare(controllerQuitRequests.count, 1, "Quitting a controller must not warn about or leave the target game")
        const controlledBoard = findChild(controllerView, "gamePane")
        verify(!findChild(controlledBoard, "gameDepartureConfirmation").visible)
        const playingPortrait = visualChild(controlledBoard.contentItem, "gameAvatar_0")
        session.setMuted(false)
        verify(fixtures.publishLevels(levels))
        tryVerify(function() { return playingPortrait.speaking })
        for (const time of [400, 1000, 1700, 4500]) {
            controllerView.avatarTime = time
            const frame = playingPortrait.frame, variant = playingPortrait.variant
            mouseClick(findChild(controllerView,"panelChat"))
            let shownPortrait
            tryVerify(function() { shownPortrait = visualChild(chat, "messageAvatar_" + channel.ownId); return shownPortrait && shownPortrait.visible })
            controllerView.avatarTime = time
            compare(shownPortrait.frame, frame)
            compare(shownPortrait.variant, variant)
            mouseClick(findChild(controllerView,"panelChat"))
            tryCompare(controlledBoard, "visible", true)
        }
        remoteSession.setAvatarAnimation("off"); tryCompare(playingPortrait, "animated", false)
        remoteSession.setAvatarAnimation("system")
        session.setMuted(true); tryCompare(playingPortrait, "speaking", false)
        compare(channel.currentGame.phase, "waiting")
        controlledBoard.close()
        const leaveGame = findChild(controlledBoard, "gameDepartureConfirmation")
        tryCompare(leaveGame, "opened", true)
        verify(fixtures.pressAccessible(leaveGame.standardButton(Dialog.Ok)))
        tryVerify(function() { return channel.currentGame.phase === "cancelled" || !channel.currentGame.id })
        controllerView.chatExpanded = false
        controllerView.requestActivate(); tryCompare(controllerView, "active", true)
        mouseClick(findChild(controllerView, "remoteToggle"))
        tryCompare(remoteChannel, "remoteMode", false)
        verify(!context.visible)
        verify(channel.decideControl(remoteChannel.ownId, false))
        session.setDeafened(false)
    }

    function test_multiHostWorkspaceKeepsChannelsPrivateChatAndVoiceTogether_data() {
        return [{tag: "light", width: 1120, theme: "light"},
                {tag: "dark", width: 1120, theme: "dark"},
                {tag: "compact", width: 390, theme: "light"}]
    }
    function test_multiHostWorkspaceKeepsChannelsPrivateChatAndVoiceTogether(data) {
        if (!supporterLicense.directDistribution) {
            view.width = data.width; view.height = 760
            verify(session.setTheme(data.theme))
            verify(!fixtures.setSupporter(true))
            verify(fixtures.startHost())
            compare(channel.ownedChannelLimit(), 3)
            verify(channel.addOwnedChannel("Game night").length > 0)
            compare(channel.ownedChannels.length, 2)
            mouseClick(findChild(view, "addChannel"))
            tryCompare(findChild(view, "discoverDialog"), "opened", true)
            verify(findChild(view, "createOwnChannel").visible && findChild(view, "createOwnChannel").enabled,
                "Store builds can host the standard channels")
            return
        }
        const previous = {name: session.userName, avatar: session.avatar, theme: session.theme,
            channel: channel.channelName, remoteName: remoteSession.userName,
            remoteAvatar: remoteSession.avatar, remoteChannel: remoteChannel.channelName}
        const savedBefore = channel.savedChannels.map(function(host) { return host.id })
        try {
            view.width = data.width; view.height = 760
            verify(session.setTheme(data.theme)); verify(session.setLanguage("en"))
            verify(session.setUserName("Alex")); verify(session.setAvatar("ember-dragon"))
            verify(remoteSession.setUserName("Mira")); verify(remoteSession.setAvatar("moon-owl"))
            verify(channel.setChannelName("Campfire")); verify(remoteChannel.setChannelName("Night owls"))
            verify(fixtures.setSupporter(true))
            verify(fixtures.setSupporter(true, true))
            verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
            const games = channel.addOwnedChannel("Game night")
            const workshop = channel.addOwnedChannel("Workshop")
            const remoteMusic = remoteChannel.addOwnedChannel("Music lounge")
            const remotePlanning = remoteChannel.addOwnedChannel("Weekend plans")
            verify(games.length > 0 && workshop.length > 0 && remoteMusic.length > 0 && remotePlanning.length > 0)
            verify(channel.openAddress("127.0.0.1:" + remoteChannel.servicePort))
            tryVerify(function() {
                return !channel.directBusy && channel.hosts.some(function(host) { return host.id === remoteMusic })
                    && channel.hosts.some(function(host) { return host.id === remotePlanning })
            })
            verify(remoteChannel.decide(channel.ownId, true))
            verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
            tryCompare(channel, "chatReady", true)
            for (const id of [remoteMusic, remotePlanning]) {
                verify(remoteChannel.ownChannel(id).decide(channel.ownId, true))
                verify(channel.openChat(id, "127.0.0.1", remoteChannel.servicePort))
                tryVerify(function() { return channel.chatReady && channel.chatHostId === id })
            }
            verify(channel.decide(remoteChannel.ownId, true))
            verify(channel.joinSaved(channel.ownId))
            verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
            verify(channel.openPrivateChat(channel.ownId, remoteChannel.ownId))
            verify(remoteChannel.openPrivateChat(channel.ownId, channel.ownId))
            tryVerify(function() { return channel.chatReady && channel.privateChat && remoteChannel.chatReady && remoteChannel.privateChat })
            verify(remoteChannel.sendChat("Saved you a seat by the campfire."))
            tryCompare(remoteChannel, "chatPending", false)
            view.openHostChat(channel.ownId)
            verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.chatReady && !channel.privateChat && remoteChannel.chatReady && !remoteChannel.privateChat })
            const plan = "## Tonight at the campfire\n\n**Good company. No rush.**\n\n| When | Where |\n|---|---|\n| 20:00 | Campfire: catch up |\n| 20:30 | Game night: play together |\n| Later | Workshop: share ideas |"
            verify(channel.sendChat(plan)); tryCompare(channel, "chatPending", false)
            verify(remoteChannel.sendChat("I'm in! **Game night** sounds good.\n\n> Good company. No rush.\n\nAnd I have an idea for the Workshop."))
            tryCompare(remoteChannel, "chatPending", false)
            const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
            tryVerify(function() { return channel.messages.some(function(message) { return message.text === plan }) })
            tryCompare(panel, "updating", false)
            verify(channel.joinedHostId === channel.ownId && channel.chatHostId === channel.ownId)
            tryVerify(function() { return channel.participants.length === 2 })
            compare(view.channelList.filter(function(entry) { return entry.owned }).length, 3,
                "The workspace contains only its three current owned channels: " + JSON.stringify(view.channelList.map(function(entry) { return {name: entry.name, id: entry.id, owned: entry.owned} })))
            compare(view.channelList.filter(function(entry) { return entry.deviceId === remoteChannel.ownId }).length, 3,
                "The remote host contains only its three current channels: " + JSON.stringify(view.channelList))
            verify(visualChild(view.contentItem, "hostGroup_" + channel.ownId))
            tryVerify(function() { return visualChild(view.contentItem, "hostGroup_" + remoteChannel.ownId) !== null })
            for (const hostId of [channel.ownId, remoteChannel.ownId])
                verify(fixtures.pressAccessible(visualChild(view.contentItem, "toggleHost_" + hostId)))
            verify(visualChild(view.contentItem, "channelRow_" + games))
            verify(visualChild(view.contentItem, "channelRow_" + workshop))
            verify(visualChild(view.contentItem, "channelRow_" + remoteMusic))
            verify(visualChild(view.contentItem, "channelRow_" + remotePlanning))
            if (data.width < 840) {
                verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
                tryCompare(panel, "visible", false)
            } else {
                history.scrollTo(history.contentHeight - history.height)
            }
            mouseMove(view.contentItem, view.width - 8, 8)
            view.contentItem.forceActiveFocus(Qt.OtherFocusReason)
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            if (imageDirectory.length > 0)
                verify(fixtures.saveWindow(view, imageDirectory + "/workspace-" + data.tag + ".png"))
            if (data.tag === "light") {
                view.memberOptions({id: remoteChannel.ownId, name: "Mira", avatarId: "moon-owl", available: true}, channel.ownId, false)
                const inspect = findChild(view, "requestInfoDialog")
                tryCompare(inspect, "opened", true)
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                if (imageDirectory.length > 0)
                    verify(fixtures.saveWindow(view, imageDirectory + "/person-controls.png"))
                inspect.close()
                view.width = 720
                view.openSettings(1)
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                if (imageDirectory.length > 0)
                    verify(fixtures.saveWindow(view, imageDirectory + "/audio-controls.png"))
                view.closeSettings()
            }
            verify(channel.removeOwnedChannel(games))
            compare(view.channelList.filter(function(entry) { return entry.id === games }).length, 0,
                "Removing a channel updates the bound list before any unrelated network event")
            tryVerify(function() { return visualChild(view.contentItem, "channelRow_" + games) === null })
        } finally {
            const addedRemoteChannels = channel.savedChannels.filter(function(host) {
                return host.deviceId === remoteChannel.ownId && savedBefore.indexOf(host.id) < 0
            }).map(function(host) { return host.id })
            for (const id of addedRemoteChannels) channel.closeChat(id)
            for (const id of addedRemoteChannels) verify(channel.removeChannel(id))
            const remoteOwnedIds = remoteChannel.ownedChannels.map(function(host) { return host.id })
            for (const id of remoteOwnedIds)
                if (id !== remoteChannel.ownId) verify(remoteChannel.removeOwnedChannel(id))
            fixtures.setSupporter(false, true)
            session.setUserName(previous.name); session.setAvatar(previous.avatar)
            session.setTheme(previous.theme); channel.setChannelName(previous.channel)
            remoteSession.setUserName(previous.remoteName); remoteSession.setAvatar(previous.remoteAvatar)
            remoteChannel.setChannelName(previous.remoteChannel)
        }
    }

    function test_chatSendsOnlyAfterHostReceiptAndKeepsVoiceAvailable_data() {
        return [{tag: "English", language: "en"}, {tag: "Arabic", language: "ar"}]
    }
    function test_chatSendsOnlyAfterHostReceiptAndKeepsVoiceAvailable(data) {
        verify(session.setLanguage(data.language))
        const previousName = session.userName
        const previousChannel = channel.channelName
        verify(session.setUserName("Alex"))
        verify(channel.setChannelName("Evening lounge"))
        // A forced desktop width puts the sender's portrait outside the native surface.
        if (!view.touchControls) {
            view.width = 560
            view.height = 780
        }
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        tryCompare(remoteChannel, "chatReady", true)
        tryCompare(channel, "historyLoading", false)
        tryVerify(function() { return channel.notices.length >= 1 })
        verify(fixtures.publishSystem("Welcome to the workshop"))
        tryVerify(function() { return channel.messages.length === 1 })
        fixtures.advanceTime()
        const initialCount = channel.messages.length
        showTextChat()
        const panel = findChild(view, "chatPanel")
        tryCompare(panel, "visible", true)
        const draft = findChild(panel, "chatDraft")
        const send = findChild(panel, "sendChat")
        const markdown = "## Tonight's plan\n\n**Everyone is welcome.** Start whenever you are ready.\n\n| Time | Plan |\n|---|---|\n| 20:30 | Meet in voice |\n| 21:00 | Pick something together |"
        verify(session.available)
        draft.text = markdown
        tryCompare(send, "enabled", true)
        mouseClick(send)
        tryCompare(draft, "text", "")
        tryVerify(function() {
            const received = remoteChannel.messages.filter(function(message) { return message.text === markdown })
            return received.length > 0
        })
        compare(channel.messages[channel.messages.length - 1].text, markdown)
        compare(remoteChannel.messages[remoteChannel.messages.length - 1].text, markdown)
        verify(remoteChannel.sendChat("> Start whenever you are ready.\n\nSounds good! I brought **snacks**. Notes: https://example.org\n\n- Voice first\n- No rush"))
        tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return channel.messages.length === initialCount + 2 })
        tryCompare(findChild(panel, "chatHistory").rows, "count", panel.records.length)
        compare(channel.messages[initialCount + 1].sender, remoteChannel.ownId)
        draft.text = "Tip: use `Shift+Enter` for a new line.\n\n```text\nGood company. Clear voices.\n```"
        tryCompare(send, "enabled", true)
        mouseClick(send)
        tryCompare(draft, "text", "")
        tryVerify(function() { return channel.messages.length === initialCount + 3 })
        tryCompare(findChild(panel, "chatHistory").rows, "count", panel.records.length)
        verify(session.available)
        const history = findChild(panel, "chatHistory")
        waitForRendering(panel)
        tryVerify(function() {
            waitForRendering(history)
            history.scrollTo(0)
            return history.atYBeginning && history.rows.itemAt(0) !== null
        })
        const systemRow = findChild(history, "messageRow_" + channel.messages[0].sequence)
        verify(systemRow && systemRow.systemMessage && !systemRow.own)
        const systemAvatar = findChild(systemRow, "messageAvatar_" + systemRow.message.sender)
        verify(systemAvatar.systemMessage && systemAvatar.online && systemAvatar.animated)
        const membershipNotice = panel.records.find(record => record.local)
        const noticeRow = findChild(history, "messageRow_" + membershipNotice.sequence)
        verify(noticeRow.localNotice)
        const joinedText = data.language === "ar" ? "%1 انضم." : "%1 joined."
        compare(findChild(noticeRow, "messageText_" + membershipNotice.sequence).textFormat, TextEdit.PlainText)
        compare(findChild(noticeRow, "messageText_" + membershipNotice.sequence).text, joinedText.arg(membershipNotice.event.name))
        verify(session.setLanguage("de"))
        tryCompare(findChild(noticeRow, "messageText_" + membershipNotice.sequence), "text", "%1 ist beigetreten.".arg(membershipNotice.event.name))
        verify(session.setLanguage(data.language))
        tryCompare(findChild(noticeRow, "messageText_" + membershipNotice.sequence), "text", joinedText.arg(membershipNotice.event.name))
        const originalEvent = systemRow.message
        const futureText = "<b>Future notice</b> **literal fallback**"
        systemRow.message = Object.assign({}, originalEvent, {event: {kind: "future.notice.v2"}, text: futureText})
        const futureNotice = findChild(systemRow, "messageText_" + originalEvent.sequence)
        compare(futureNotice.textFormat, TextEdit.PlainText)
        compare(futureNotice.text, futureText)
        waitForRendering(panel)
        tryVerify(function() {
            history.scrollTo(0)
            const row = systemRow
            const avatar = row ? findChild(row, "messageAvatar_" + row.message.sender) : null
            return avatar !== null && fixtures.portraitHasDetail(avatar)
        }, 5000,
            "Future System events retain a visible bot portrait")
        if (imageDirectory.length > 0) {
            waitForRendering(panel)
            verify(fixtures.saveWindow(view, imageDirectory + "/chat-future-event-" + data.language + ".png"))
        }
        systemRow.message = originalEvent
        const own = findChild(history, "messageRow_" + channel.messages[initialCount].sequence)
        const other = findChild(history, "messageRow_" + channel.messages[initialCount + 1].sequence)
        verify(own && other)
        history.scrollTo(other.y)
        tryVerify(function() { return findChild(other, "messageAvatar_" + remoteChannel.ownId) !== null })
        verify(findChild(other, "messageAvatar_" + remoteChannel.ownId).animated,
            "Chat portraits follow the channel animation preference")
        compare(own.own, true); compare(other.own, false)
        const ownRecord = own.message
        own.message = Object.assign({}, ownRecord, {provider: "teamspeak"})
        verify(!findChild(own, "messageAvatar_" + channel.ownId).provider,
            "An older protocol flag must not mark our own message as a TeamSpeak client")
        own.message = ownRecord
        verify(findChild(own, "messageBody_" + own.message.sequence).x > findChild(other, "messageBody_" + other.message.sequence).x)
        const previousRemoteName = remoteSession.userName
        verify(remoteSession.setUserName("Mira updated")); verify(remoteSession.setAvatar("mechanic"))
        tryVerify(function() { return other.message.name === "Mira updated" })
        tryVerify(function() { return other.message.avatarId === "mechanic" })
        verify(remoteSession.setUserName(previousRemoteName)); verify(remoteSession.setAvatar("courier"))
        tryVerify(function() { return other.message.name === previousRemoteName })
        view.memberOptions({id: channel.ownId, name: session.userName}, channel.joinedHostId, false)
        const inspect = findChild(view, "requestInfoDialog")
        tryCompare(inspect, "visible", true)
        const quality = findChild(inspect, "audioQuality")
        verify(quality.visible)
        compare(quality.bitrate, channel.receiveAudioBitrate)
        verify([8, 12, 20, 32, 64, 128].includes(quality.bitrate))
        if (data.language === "en") {
            const expectedQuality = quality.bitrate >= 32 ? "High"
                : quality.bitrate === 20 ? "Balanced"
                : quality.bitrate === 12 ? "Low" : "Minimum"
            compare(quality.text, expectedQuality + " (" + quality.bitrate + " kb/s)")
        }
        inspect.close()
        tryCompare(inspect, "visible", false)
        history.scrollTo(own.y)
        tryVerify(function() { return fixtures.portraitHasDetail(findChild(own, "messageAvatar_" + channel.ownId), false) }, 5000, "Own portrait is rendered")
        history.scrollTo(other.y)
        tryVerify(function() { return fixtures.portraitHasDetail(findChild(other, "messageAvatar_" + remoteChannel.ownId), false) }, 5000, "Member portrait is rendered")
        if (imageDirectory.length > 0) {
            findChild(panel, "chatHistory").scrollTo(0)
            waitForRendering(panel)
            verify(fixtures.saveWindow(view, imageDirectory + "/channel-chat.png"))
        }
        const otherRecord = other.message
        other.message = Object.assign({}, otherRecord, {provider: "mumble"})
        verify(!findChild(other, "messageAvatar_" + remoteChannel.ownId).provider,
            "The current participant profile overrides an older external-provider badge")
        other.message = otherRecord
        verify(remoteChannel.closeChat(channel.ownId))
        tryVerify(function() { return channel.chatPresenceKnown && !channel.chatOnlineIds.includes(remoteChannel.ownId) })
        history.scrollTo(other.y)
        const offlinePortrait = visualChild(panel, "messageAvatar_" + remoteChannel.ownId)
        verify(offlinePortrait !== null); compare(offlinePortrait.online, false); compare(offlinePortrait.stateRow, 4)
        waitForRendering(panel)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/chat-offline-avatar.png"))
        verify(fixtures.publishSystem("**Server notice**: https://example.org"))
        tryVerify(function() { return channel.messages.some(function(m) { return m.event && m.event.kind === "announcement" && m.text.includes("Server notice") }) })
        tryCompare(history.rows, "count", panel.records.length)
        const announcementIndex = panel.records.findIndex(function(m) { return m.text.includes("Server notice") })
        tryVerify(function() {
            waitForRendering(history)
            history.scrollTo(history.contentHeight - history.height)
            return history.atYEnd && history.rows.itemAt(announcementIndex) !== null
        })
        const announcement = history.rows.itemAt(announcementIndex)
        verify(announcement && announcement.systemMessage && !announcement.own)
        const notice = findChild(announcement, "messageText_" + announcement.message.sequence)
        compare(notice.textFormat, TextEdit.RichText)
        verify(notice.text.indexOf("Server notice") >= 0 && notice.text.indexOf("href=") >= 0)
        // Shared cleanup restores the room view before disconnecting both clients.
        verify(session.setUserName(previousName))
        verify(channel.setChannelName(previousChannel))
    }

    function test_channelNavigationRespondsOnClickRelease() {
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(function() { return channel.joined && channel.chatReady && !channel.historyLoading })
        const panel = findChild(view, "chatPanel"), draft = findChild(view, "chatDraft")
        draft.text = "Keep this draft while opening and closing"
        for (let pass = 0; pass < 3; ++pass) {
            const back = findChild(view, "backToChannels")
            verify(waitForFrame(back)); mouseClick(back)
            compare(panel.visible, false)
            const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
            verify(waitForFrame(row)); mouseClick(row, 35, row.height / 2)
            compare(panel.visible, true)
            compare(draft.text, "Keep this draft while opening and closing")
            compare(channel.joinedHostId, channel.ownId)
        }
    }

    function test_doubleClickJoinsAndKeepsChatOpen_data() {
        return [{tag: "closed", expanded: false}, {tag: "open", expanded: true}]
    }
    function test_doubleClickJoinsAndKeepsChatOpen(data) {
        view.width = 1100
        verify(fixtures.startHost())
        verify(channel.openSavedChat(channel.ownId))
        tryCompare(channel, "chatReady", true)
        showTextChat()
        view.chatExpanded = data.expanded
        verify(waitForPolish(view))
        const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        view.update()
        verify(row && waitForRendering(row))
        mouseDoubleClickSequence(row, 35, row.height / 2)
        verify(fixtures.waitForVoiceJoin(channel.ownId), channel.status)
        compare(findChild(view, "chatPanel").visible, true)
    }

    function test_returningToChatPaintsWithoutScrolling_data() {
        return Qt.platform.os === "ios" || Qt.platform.os === "android" ? [{tag: "native"}]
            : [{tag: "desktop", width: 520, height: 700}, {tag: "compact", width: 360, height: 640}]
    }
    function test_returningToChatPaintsWithoutScrolling(data) {
        if (data.tag !== "native") { view.width = data.width; view.height = data.height }
        session.setAvatarAnimation("off")
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        showTextChat()
        for (let i = 0; i < 24; ++i) {
            if (i % 10 === 0) fixtures.advanceTime()
            verify(channel.sendChat(("Message " + i + " stays visible after returning. ").repeat(i % 3 === 0 ? 12 : 2)))
            tryCompare(channel, "chatPending", false)
        }
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        for (let pass = 0; pass < 4; ++pass) {
            verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
            tryVerify(function() { return channel.chatReady && !channel.historyLoading })
            view.openHostChat(channel.ownId)
            tryCompare(channel, "chatHostId", channel.ownId)
            tryVerify(function() { return channel.chatReady && !channel.historyLoading })
            tryCompare(history.rows, "count", panel.records.length)
            tryCompare(panel, "updating", false)
            tryVerify(function() { return history.atYEnd }, 2000, "Returning shows the newest messages without a scroll event")
            const last = history.rows.itemAt(history.rows.count - 1)
            tryVerify(function() {
                const point = last.mapToItem(history, 0, 0)
                return point.y < history.height && point.y + last.height > 0
            }, 2000, "A message occupies the visible chat area")
            tryVerify(function() {
                return fixtures.portraitHasDetail(findChild(last, "messageAvatar_" + last.message.sender))
            }, 5000, "The returned message portrait is painted without scrolling")
            verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
            tryCompare(panel, "visible", false)
            verify(channel.sendChat("Arrived while the channel was collapsed."))
            tryCompare(channel, "chatPending", false)
            view.openHostChat(channel.ownId)
            tryCompare(panel, "visible", true)
            tryVerify(function() { return history.atYEnd }, 2000, "Reopening a collapsed chat follows messages received while hidden: y="
                + history.contentY + ", height=" + history.height + ", content=" + history.contentHeight + ", follow=" + panel.followEnd)
            tryVerify(function() { return fixtures.portraitHasDetail(findChild(last, "messageAvatar_" + last.message.sender)) })
        }
    }

    function test_privateUnreadSurvivesSingleChannelFlattening() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
        verify(channel.openPrivateChat(channel.ownId, remoteChannel.ownId))
        verify(remoteChannel.openPrivateChat(channel.ownId, channel.ownId))
        tryVerify(function() { return channel.chatReady && channel.privateChat && remoteChannel.chatReady && remoteChannel.privateChat })
        view.chatExpanded = false
        verify(remoteChannel.sendChat("A private reply while hidden"))
        tryCompare(remoteChannel, "chatPending", false)
        const markers = ["unreadChannel_" + channel.ownId,
            "unreadChannel_private-folder:" + channel.ownId, "unreadChannel_" + channel.chatHostId]
        for (const name of markers)
            tryVerify(function() { const dot = visualChild(view.contentItem, name); return dot && dot.visible })
        view.requestActivate(); tryCompare(view, "active", true)
        view.chatExpanded = true
        for (const name of markers)
            tryVerify(function() { return !visualChild(view.contentItem, name).visible })
    }

    function test_unreadMarksOnlyClearAtVisibleLatestMessage() {
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(remoteChannel.join(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
        view.chatExpanded = false
        verify(remoteChannel.sendChat("A new message while hidden")); tryCompare(remoteChannel, "chatPending", false)
        const markerName = "unreadChannel_" + remoteChannel.ownId
        tryVerify(function() { const dot = visualChild(view.contentItem, markerName); return dot && dot.visible })
        const hostDot = visualChild(view.contentItem, "unreadHost_" + remoteChannel.ownId)
        verify(hostDot && !hostDot.visible)
        view.requestActivate(); tryCompare(view, "active", true)
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        tryVerify(function() { return !visualChild(view.contentItem, markerName).visible })
        verify(!hostDot.visible)
        // Neither our own receipt nor a participant event creates an unread mark.
        verify(channel.sendChat("My reply")); tryCompare(channel, "chatPending", false)
        view.chatExpanded = false
        verify(channel.join(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        verify(fixtures.waitForVoiceJoin(remoteChannel.ownId), channel.status)
        tryVerify(function() { return channel.notices.some(function(m) { return m.event.kind === "joined" }) })
        verify(!visualChild(view.contentItem, markerName).visible)
        // A long page prevents new arrivals from being read by a stationary reader.
        showTextChat()
        verify(remoteChannel.sendChat(("Long message with enough text to scroll.\n\n").repeat(60)))
        tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return history.contentHeight > history.height * 2 })
        tryCompare(panel, "updating", false)
        tryCompare(history, "atYEnd", true)
        history.scrollTo(0)
        verify(remoteChannel.sendChat("Read me at the bottom")); tryCompare(remoteChannel, "chatPending", false)
        tryVerify(function() { return channel.savedChannels.some(c => c.id === remoteChannel.ownId && c.unread) && !panel.updating })
        verify(!history.atYEnd)
        history.scrollTo(history.contentHeight - history.height)
        tryVerify(function() { return !visualChild(view.contentItem, markerName).visible })
        verify(!hostDot.visible)
    }

    function test_multipleChatsKeepDraftsAndVoiceSeparate_data() {
        return [{tag: "desktop", height: 640}, {tag: "compact", height: 360}]
    }
    function test_multipleChatsKeepDraftsAndVoiceSeparate(data) {
        view.width = 460; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.setChannelName("Workshop")); verify(remoteChannel.setChannelName("Lounge"))
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.joinSaved(remoteChannel.ownId))
        tryVerify(function() { return channel.chatReady && remoteChannel.chatReady })
        verify(channel.sendChat("Notes stay here while we talk elsewhere.")); tryCompare(channel, "chatPending", false)
        verify(remoteChannel.sendChat("**Welcome back!** Tea, music and a little company.")); tryCompare(remoteChannel, "chatPending", false)
        verify(channel.openChat(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort))
        tryCompare(channel, "chatReady", true)
        const panel = findChild(view, "chatPanel"), draft = findChild(panel, "chatDraft")
        compare(channel.joinedHostId, channel.ownId)
        compare(findChild(view, "voiceConnection").text, "Workshop")
        verify(findChild(view, "chatContext").visible)
        verify(!findChild(view, "conversationOwned").visible)
        draft.text = "A draft for the lounge"
        const visit = function(id) {
            if (!findChild(view, "channelsScroll").visible) verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
            const row = visualChild(view.contentItem, "channelRow_" + id)
            reveal(row); mouseMove(row, 35, row.height / 2); mouseClick(row, 35, row.height / 2)
            tryCompare(channel, "chatHostId", id)
            tryCompare(panel, "visible", true)
        }
        visit(channel.ownId)
        compare(draft.text, "")
        verify(findChild(view, "voiceConnection").Accessible.name.includes("You host"))
        verify(!findChild(view, "chatContext").visible)
        draft.text = "A separate workshop draft"
        visit(remoteChannel.ownId)
        compare(draft.text, "A draft for the lounge")
        compare(channel.joinedHostId, channel.ownId)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        compare(panel.visible, false)
        visit(remoteChannel.ownId)
        compare(draft.text, "A draft for the lounge")
        draft.text = "Reading here, still talking in **Workshop**."
        const send = findChild(panel, "sendChat")
        tryCompare(send, "enabled", true); mouseClick(send); tryCompare(draft, "text", "")
        tryVerify(function() { return remoteChannel.messages.some(m => m.text === "Reading here, still talking in **Workshop**.") })
        const join = findChild(view, "joinViewedChannel")
        verify(join.visible); mouseClick(join)
        verify(fixtures.waitForVoiceJoin(remoteChannel.ownId), channel.status)
        tryCompare(channel, "historyLoading", false)
        tryCompare(findChild(panel, "chatHistory").rows, "count", panel.records.length)
        verify(!findChild(view, "chatContext").visible)
        verify(!findChild(view, "conversationOwned").visible)
        verify(!join.visible, "The joined channel cannot be joined again")
        compare(findChild(view, "voiceConnection").text, "Lounge")
        verify(session.setMuted(true))
        verify(!findChild(view, "chatContext").visible)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/chat-multiple-hosts-" + data.tag + ".png"))
    }

    function test_markdownCodeAndQuotesStayReadable_data() {
        return [{tag: "dark", mode: "dark", width: 560}, {tag: "light", mode: "light", width: 560},
                {tag: "dark-compact", mode: "dark", width: 360}, {tag: "light-compact", mode: "light", width: 360}]
    }
    function test_markdownCodeAndQuotesStayReadable(data) {
        const previousTheme = session.theme
        verify(session.setTheme(data.mode))
        view.width = data.width; view.height = 700
        try {
            verify(fixtures.startHost())
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            verify(channel.decide(remoteChannel.ownId, true))
            verify(remoteChannel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(remoteChannel, "chatReady", true)
            verify(channel.sendChat("Inline `test`, **bold** and *italic*."))
            tryCompare(channel, "chatPending", false)
            verify(remoteChannel.sendChat("> test\n> A quote stays distinct.\n\nPlain text stays plain."))
            tryCompare(remoteChannel, "chatPending", false)
            verify(remoteChannel.sendChat("```\ntest\n  indented_line\nconst path = '/a/long/path/that/must/stay/readable/in/a/small/chat/window';\n```\n\n[Link](https://example.org) and ~~struck text~~."))
            tryCompare(remoteChannel, "chatPending", false)
            showTextChat()
            const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
            tryCompare(history.rows, "count", 3)
            tryCompare(panel, "updating", false)
            history.scrollTo(0)
            verify(waitForFrame(history))
            const ownRow=history.rows.itemAt(0)
            const ownText=findChild(ownRow,"messageText_"+channel.messages[0].sequence)
            const ownBody=findChild(ownRow,"messageBody_"+channel.messages[0].sequence)
            // Sample the bubble padding, outside the glyphs and the focus outline.
            verifyTextContrast(ownText.color,fixtures.renderedColor(ownBody,6,-3),"Outgoing chat")
            const message = channel.messages[2]
            history.scrollTo(history.rows.itemAt(2).y)
            verify(waitForFrame(history))
            const text = findChild(history.rows.itemAt(2), "messageText_" + message.sequence)
            verifyTextContrast(text.color,fixtures.renderedColor(history,history.width-14,history.height/2),"Incoming chat")
            verifyTextContrast(text.color,Theme.codeBackground,"Code block")
            verify(text.text.indexOf(Theme.codeBackground.toString()) >= 0)
            verify(text.contentWidth <= text.width + 1, "Long code stays within the message width")
            view.requestActivate()
            tryCompare(view, "active", true)
            text.forceActiveFocus()
            tryCompare(text, "activeFocus", true)
            keySequence(StandardKey.SelectAll)
            keySequence(StandardKey.Copy)
            verify(fixtures.clipboardText().indexOf("test\n  indented_line") >= 0,
                "Styling preserves code indentation on the actual clipboard: " + JSON.stringify(fixtures.clipboardText()))
            text.deselect()
            waitForRendering(history)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/markdown-" + data.tag + ".png"))
        } finally {
            session.setTheme(previousTheme)
        }
    }

    function test_markdownStructuresStayWithinChat_data() {
        const cases = [
            {tag: "lists", markdown: "# Heading\n\n## Subheading\n\n3. First numbered item\n4. Second item\n   - Nested bullet\n   - Another **bold** item\n\n- [ ] Pending task\n- [x] Finished task\n\n---\n\nText after the divider."},
            {tag: "table", markdown: "| Name | Description | Status |\n| :--- | :--- | ---: |\n| Mira | A longer description that should wrap inside its cell | Ready |\n| Kai | `long_identifier_without_spaces_0123456789` | Away |"},
            {tag: "links", markdown: "See https://example.org/a/very/long/path/without/spaces?first=1234567890&second=abcdef#section.\n\n[Named link](https://example.org/path?q=1#part)\n\n`https://example.org/not-a-link`\n\nEscaped \\*stars\\* and \\`backticks\\`."},
            {tag: "nested", markdown: "> First quote\n>\n> > Nested quote with **bold** and `code`\n> >\n> > - A quoted list item\n> > - Another list item\n\nUnfinished **bold and `code\n\n```cpp\nif (ready) {\n    send(\"hello\");\n}"}
        ]
        const rows = []
        for (const item of cases)
            for (const mode of ["dark", "light"])
                rows.push({tag: item.tag + "-" + mode, mode: mode, markdown: item.markdown})
        return rows
    }
    function test_markdownStructuresStayWithinChat(data) {
        const previousTheme = session.theme
        verify(session.setTheme(data.mode))
        view.width = 360; view.height = 800
        try {
            verify(fixtures.startHost())
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryCompare(channel, "chatReady", true)
            verify(channel.sendChat(data.markdown))
            tryCompare(channel, "chatPending", false)
            showTextChat()
            const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
            tryCompare(history.rows, "count", 1)
            tryCompare(panel, "updating", false)
            history.scrollTo(0)
            tryVerify(function() { return history.rows.itemAt(0) !== null })
            const text = findChild(history.rows.itemAt(0), "messageText_" + channel.messages[0].sequence)
            waitForRendering(text)
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/markdown-structures-" + data.tag + ".png"))
            verify(text.contentWidth <= text.width + 1,
                "Markdown fits the chat width: " + text.contentWidth + " > " + text.width)
        } finally {
            session.setTheme(previousTheme)
        }
    }

    function test_scrollbarTracksLoadedMessagesWithoutResizing_data() {
        return [{tag: "animated", animated: true}, {tag: "static", animated: false}]
    }
    function test_scrollbarTracksLoadedMessagesWithoutResizing(data) {
        session.setAvatarAnimation(data.animated ? "on" : "off")
        verify(fixtures.expireChat())
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        for (let i = 0; i < 40; ++i) {
            if (i % 10 === 0) fixtures.advanceTime()
            verify(channel.sendChat(("Message " + i + " with **formatting** and `code`.\n\n").repeat(i % 5 === 0 ? 12 : 1)))
            tryCompare(channel, "chatPending", false)
        }
        showTextChat()
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        tryCompare(history.rows, "count", 40)
        tryCompare(panel, "updating", false)
        const bar = findChild(history, "chatHistoryScrollBar")
        view.update()
        verify(waitForRendering(history))
        const extent = history.contentHeight, thumb = bar.size
        for (const direction of [1, -1]) {
            for (let step = 0; step < 16; ++step) {
                mouseWheel(history, history.width / 2, history.height / 2, 0, direction * 600)
                tryCompare(history, "moving", false)
                view.update()
                verify(waitForRendering(history))
                compare(history.rows.count, 40)
                for (let i = 0; i < history.rows.count; ++i) {
                    const row = history.rows.itemAt(i)
                    compare(findChild(row, "messageAvatar_" + row.message.sender) !== null, row.inViewport,
                        "Only visible rows retain an animated portrait")
                }
                verify(Math.abs(history.contentHeight - extent) < 1,
                    "Unchanged messages keep their total height: " + extent + " -> " + history.contentHeight)
                verify(Math.abs(bar.size - thumb) * bar.height < 1,
                    "Unchanged messages keep their scrollbar size")
            }
        }
    }

    function test_chatKeepsReadingPositionAcrossResize_data() {
        return Qt.platform.os === "ios" || Qt.platform.os === "android" ? [{tag: "native"}]
            : [{tag: "phone", width: 390, height: 844}, {tag: "tablet", width: 820, height: 1180},
               {tag:"office",width:390,height:844}]
    }
    function orientChat(landscape) {
        view.showMaximized()
        if (Qt.platform.os === "android") {
            view.width = view.Screen.desktopAvailableWidth
            view.height = view.Screen.desktopAvailableHeight
        }
        view.requestActivate()
        tryCompare(view, "active", true)
        if ((view.width > view.height) === landscape) return
        verify(fixtures.orientWindow(view, landscape))
        tryVerify(function() { return (view.width > view.height) === landscape }, 5000,
            "The native window must follow the requested orientation")
    }
    function test_chatKeepsReadingPositionAcrossResize(data) {
        if (data.tag === "native") orientChat(false)
        else { view.width = data.width; view.height = data.height }
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        for (let i = 0; i < 30; ++i) {
            if (i % 10 === 0) fixtures.advanceTime()
            verify(channel.sendChat(("Read message " + i + " with **formatting**. ").repeat(12)))
            tryCompare(channel, "chatPending", false)
        }
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        if (data.tag==="office") {
            tryVerify(()=>view.studioSelected && findChild(view,"panelChat").visible)
            tapControl(findChild(view,"panelChat"))
            tryVerify(()=>panel.readable && view.studioSelected)
        } else showTextChat()
        tryCompare(history.rows, "count", 30)
        tryCompare(panel, "updating", false)
        history.scrollTo(history.rows.itemAt(12).y + 4)
        verify(waitForRendering(history))
        const draft = findChild(panel, "chatDraft"), send = findChild(panel, "sendChat")
        draft.text = "Keep this draft while rotating"
        for (const landscape of [true, false]) {
            if (data.tag === "native") orientChat(landscape)
            else { view.width = landscape ? data.height : data.width; view.height = landscape ? data.width : data.height }
            tryCompare(panel, "updating", false)
            verify(waitForRendering(history))
            tryVerify(function() { return !panel.updating && history.messageAt(history.contentY + 1).message.sequence === channel.messages[12].sequence }, 2000,
                "Resize preserves the message being read, anchor=" + panel.anchorSequence + ", y=" + history.contentY
                + ", target=" + history.rows.itemAt(12).y + ", layout=" + panel.layoutWidth + "x" + panel.layoutHeight)
            const row = history.messageAt(history.contentY + 1)
            verify(Math.abs(history.contentY - row.y - 4) < 1)
            const point = send.mapToItem(view.contentItem, 0, 0)
            verify(point.x >= 0 && point.y >= 0 && point.x + send.width <= view.width + 1 && point.y + send.height <= view.height + 1)
            verify(history.height > 30)
            compare(draft.text, "Keep this draft while rotating")
            if (imageDirectory.length > 0)
                verify(fixtures.saveWindow(view, imageDirectory + "/chat-resize-" + data.tag + (landscape ? "-landscape" : "-portrait") + ".png"))
        }
    }

    function test_wheelScrollsInsideOversizedMessage_data() {
        return [
            {tag: "desktop-live", width: 460, height: 560, theme: "light", scrollbar: false},
            {tag: "compact-light", width: 390, height: 780, theme: "light", scrollbar: false},
            {tag: "tablet-dark", width: 820, height: 1000, theme: "dark", scrollbar: false},
            {tag: "compact-scrollbar", width: 390, height: 780, theme: "light", scrollbar: true},
            {tag: "tablet-scrollbar", width: 820, height: 1000, theme: "dark", scrollbar: true}
        ]
    }
    function test_wheelScrollsInsideOversizedMessage(data) {
        const previousTheme = session.theme
        try {
            session.setTheme(data.theme)
            view.width = data.width; view.height = data.height
            verify(fixtures.expireChat())
            verify(fixtures.startHost())
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.chatReady && !channel.historyLoading })
            const lines = []
            const lineCount = Math.max(60, Math.ceil(view.height / 10))
            verify(channel.sendChat("Before the long message"))
            tryCompare(channel, "chatPending", false)
            for (let i = 1; i <= lineCount; ++i) lines.push("Scroll test **" + i + "** with `inline code`.")
            verify(channel.sendChat(lines.join("\n\n")))
            tryCompare(channel, "chatPending", false)
            showTextChat()
            let panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
            tryCompare(history.rows, "count", 2)
            tryCompare(panel, "updating", false)
            tryVerify(function() { return history.contentHeight > history.height + 100 })
            history.scrollTo(history.contentHeight - history.height)
            waitForRendering(history)
            const outer = findChild(view, "channelsScroll").contentItem
            const outerY = outer.contentY, bottom = history.contentY
            mouseWheel(history, history.width / 2, history.height / 2, 0, 120)
            tryVerify(function() { return history.contentY < bottom - 1 })
            tryCompare(history, "moving", false)
            const above = history.contentY
            mouseWheel(history, history.width / 2, history.height / 2, 0, -120)
            tryVerify(function() { return history.contentY > above + 1 })
            tryCompare(history, "moving", false)
            compare(outer.contentY, outerY)
            for (let i = 0; i < 3; ++i) {
                verify(fixtures.publishSystem("Short message " + i))
                tryCompare(channel, "chatPending", false)
            }
            tryCompare(history.rows, "count", 5)
            tryCompare(panel, "updating", false)
            channel.closeChat(channel.ownId)
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.chatReady && !channel.historyLoading })
            panel = findChild(view, "chatPanel")
            history = findChild(panel, "chatHistory")
            tryCompare(history.rows, "count", 5)
            tryCompare(panel, "updating", false)
            history.scrollTo(0)
            tryVerify(function() { return history.atYBeginning && history.rows.itemAt(0) !== null
                && history.contentHeight > history.height })
            verify(channel.sendChat("New message while reading history"))
            tryCompare(channel, "chatPending", false)
            tryCompare(history.rows, "count", 6)
            tryCompare(panel, "updating", false)
            const bar = findChild(history, "chatHistoryScrollBar")
            const loadedHeight = history.contentHeight, loadedThumb = bar.size
            if (data.scrollbar) {
                verify(bar && bar.visible)
                tryVerify(function() { return bar.size < 1 })
                const handle = bar.contentItem
                const start = handle.mapToItem(bar, handle.width / 2, handle.height / 2)
                mouseDrag(bar, start.x, start.y, 0, bar.height - start.y - 1)
            } else mouseWheel(history, history.width / 2, history.height / 2, 0, -12000)
            tryCompare(history, "moving", false)
            tryCompare(history, "atYEnd", true, 5000,
                "End position: y=" + history.contentY + ", origin=" + history.originY
                + ", content=" + history.contentHeight + ", viewport=" + history.height)
            verify(Math.abs(history.contentHeight - loadedHeight) < 1,
                "Scrolling unchanged messages must not change their total height: "
                + loadedHeight + " -> " + history.contentHeight)
            verify(Math.abs(bar.size - loadedThumb) * bar.height < 1,
                "Scrolling unchanged messages must not resize the scrollbar thumb")
            tryVerify(function() { return history.rows.itemAt(4) !== null }, 2000,
                "Scrolling to the end keeps preceding short messages in the viewport")
            const last = history.rows.itemAt(5)
            verify(last !== null)
            const preceding = history.rows.itemAt(4)
            verify(preceding !== null)
            verify(Math.abs(last.y - preceding.y - preceding.height - 14) < 1,
                "Short messages remain adjacent after scrolling past an oversized message")
            const upperRow = history.messageAt(history.contentY + 20)
            verify(upperRow !== null, "The upper viewport still contains message content at the end")
            waitForRendering(history)
            if (imageDirectory.length > 0)
                verify(fixtures.saveWindow(view, imageDirectory + "/chat-wheel-" + data.tag + ".png"))
        } finally {
            session.setTheme(previousTheme)
        }
    }

    function test_touchScrollsChatAndReleasesPtt_data() {
        return Qt.platform.os === "ios" || Qt.platform.os === "android"
            ? [{tag: "portrait", landscape: false}, {tag: "landscape", landscape: true}] : [{tag: "desktop"}]
    }
    function test_touchScrollsChatAndReleasesPtt(data) {
        if (data.tag !== "desktop") orientChat(data.landscape)
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        const lines = []
        for (let i = 1; i <= 60; ++i) lines.push("Touch scroll **" + i + "** with `inline code`.")
        verify(channel.sendChat(lines.join("\n\n")))
        tryCompare(channel, "chatPending", false)
        showTextChat()
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        tryCompare(history.rows, "count", 1)
        tryCompare(panel, "updating", false)
        history.scrollTo(history.contentHeight - history.height)
        waitForRendering(history)
        const row = history.rows.itemAt(0)
        const text = findChild(row, "messageText_" + channel.messages[0].sequence)
        for (let attempt = 0; attempt < 2; ++attempt) {
            history.scrollTo(history.contentHeight - history.height)
            waitForRendering(history)
            const before = history.contentY
            const finger = touchEvent(history)
            finger.press(0, history, history.width / 2, history.height / 4).commit()
            for (let step = 1; step <= 4; ++step) {
                finger.move(0, history, history.width / 2, history.height * (1 / 4 + step / 8)).commit()
                waitForRendering(history)
            }
            finger.release(0, history, history.width / 2, history.height * 3 / 4).commit()
            tryVerify(function() { return history.contentY < before - 1 })
            tryCompare(history, "moving", false)
            history.scrollTo(0)
            waitForRendering(history)
            mouseMove(text, 8, 8)
            mousePress(text, 8, 8)
            mouseMove(text, 120, 8, 50)
            mouseRelease(text, 120, 8)
            verify(text.selectedText.length > 0, "Mouse text selection remains available")
            text.copy()
            compare(fixtures.clipboardText(), text.selectedText)
        }
        session.setPushToTalk(true)
        session.setMuted(false)
        view.touchControls = true
        const button = findChild(view, "pttButton")
        tryCompare(button, "visible", true)
        const press = touchEvent(button)
        press.press(0, button, button.width / 2, button.height / 2).commit()
        tryCompare(session, "pttHeld", true)
        verify(session.transmissionAllowed)
        press.release(0, button, button.width / 2, button.height / 2).commit()
        tryCompare(session, "pttHeld", false)
        verify(!session.transmissionAllowed)
        history.scrollTo(0)
        waitForRendering(history)
        if (imageDirectory.length > 0)
            verify(fixtures.saveWindow(view, imageDirectory + "/chat-touch-" + data.tag + ".png"))
        if (data.tag !== "desktop") {
            view.requestActivate()
            tryCompare(view, "active", true)
            const draft = findChild(panel, "chatDraft"), send = findChild(panel, "sendChat")
            const heightWithoutKeyboard = view.height
            if (Qt.platform.os === "android") verify(fixtures.tapNativeInput(draft))
            else {
                const tap = touchEvent(draft)
                tap.press(0, draft, 20, draft.height / 2).commit()
                tap.release(0, draft, 20, draft.height / 2).commit()
            }
            tryCompare(draft, "activeFocus", true)
            Qt.inputMethod.show()
            tryCompare(Qt.inputMethod, "visible", true)
            tryCompare(Qt.inputMethod, "animating", false)
            verify(Qt.inputMethod.keyboardRectangle.height > 100,
                "A software keyboard must be visible, not only a hardware-keyboard toolbar: " + Qt.inputMethod.keyboardRectangle)
            if (Qt.platform.os === "android") verify(fixtures.commitNativeInput("hi"))
            else { keyClick(Qt.Key_H); keyClick(Qt.Key_I) }
            tryCompare(draft, "text", "hi")
            if (imageDirectory.length > 0)
                verify(fixtures.saveWindow(view, imageDirectory + "/chat-keyboard-" + data.tag + ".png"))
            tryVerify(function() {
                const bottom = send.mapToItem(null, 0, 0).y + send.height
                return Qt.platform.os === "android"
                    ? view.height < heightWithoutKeyboard && bottom <= view.height
                    : bottom <= Qt.inputMethod.keyboardRectangle.y
            }, 2000, "The send button stays inside the area above the software keyboard")
            if (Qt.platform.os === "android") {
                const name = findChild(view, "voiceConnection")
                verify(name.visible)
                compare(name.text, channel.channelName, "The destination channel stays visible while typing")
                verify(fixtures.tapNativeInput(send))
            } else mouseClick(send)
            tryCompare(draft, "text", "")
            tryCompare(history.rows, "count", 2)
            Qt.inputMethod.hide()
            tryCompare(Qt.inputMethod, "visible", false)
            tryCompare(view.footer, "visible", true)
            if (Qt.platform.os === "android") tryCompare(view, "height", heightWithoutKeyboard)
        }
    }

    function test_chatRemovesExpiredRowsWithoutDuplicates_data() {
        return [
            {tag: "middle", days: [7, 1, 7], retained: [0, 2]},
            {tag: "several-middle", days: [7, 1, 1, 7], retained: [0, 3]},
            {tag: "edges", days: [1, 7, 7, 1], retained: [1, 2]},
            {tag: "all", days: [1, 1, 1], retained: []}
        ]
    }
    function test_chatRemovesExpiredRowsWithoutDuplicates(data) {
        verify(fixtures.startHost())
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        showTextChat()
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        try {
            for (let i = 0; i < data.days.length; ++i) {
                verify(channel.setMessageLifetimeDays(data.days[i]))
                verify(channel.sendChat("Retention " + i))
                tryCompare(channel, "chatPending", false)
            }
            tryCompare(history.rows, "count", data.days.length)
            verify(fixtures.expireChat())
            tryVerify(function() { return channel.messages.length === data.retained.length })
            tryCompare(history.rows, "count", data.retained.length)
            for (let i = 0; i < data.retained.length; ++i) {
                compare(history.rows.itemAt(i).message.text, "Retention " + data.retained[i])
                compare(history.rows.itemAt(i).message.sequence, channel.messages[i].sequence)
            }
            verify(channel.sendChat("After expiry"))
            tryCompare(channel, "chatPending", false)
            tryCompare(history.rows, "count", data.retained.length + 1)
            compare(history.rows.itemAt(data.retained.length).message.text, "After expiry")
            channel.closeChat(channel.ownId)
            verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
            tryVerify(function() { return channel.chatReady && !channel.historyLoading })
            tryCompare(history.rows, "count", data.retained.length + 1)
        } finally {
            verify(channel.setMessageLifetimeDays(1))
            verify(fixtures.expireChat(7))
        }
    }

    function test_scrollLoadsOlderMessagesWithoutDownloadingThemAtOpen() {
        verify(fixtures.expireChat())
        verify(fixtures.startHost()); verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        for (let i = 0; i < 55; ++i) {
            if (i % 10 === 0) fixtures.advanceTime()
            verify(channel.sendChat("Scroll fixture " + i)); tryCompare(channel, "chatPending", false)
        }
        channel.closeChat(channel.ownId); verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.chatReady && !channel.historyLoading })
        compare(channel.messages.length, 40)
        verify(channel.hasOlderMessages)
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        showTextChat()
        tryCompare(history.rows, "count", 40)
        tryCompare(panel, "updating", false)
        history.scrollTo(history.rows.itemAt(20).y - history.height / 2)
        waitForRendering(history)
        const outer = findChild(view, "channelsScroll").contentItem
        const outerY = outer.contentY
        const beforeWheel = history.contentY
        mouseWheel(history, history.width / 2, history.height / 2, 0, 120)
        tryVerify(function() { return history.contentY < beforeWheel - 1 }, 1500,
            "A mouse wheel scrolls existing messages, not only requests older pages")
        tryCompare(history, "moving", false)
        compare(outer.contentY, outerY, "Scrolling messages does not move the channel list")
        const beforeDown = history.contentY
        const row = history.messageAt(history.contentY + history.height / 2)
        verify(row !== null)
        const text = findChild(row, "messageText_" + row.message.sequence)
        mouseWheel(text, text.width / 2, text.height / 2, 0, -120)
        tryVerify(function() { return history.contentY > beforeDown + 1 }, 1500)
        tryCompare(history, "moving", false)
        history.scrollTo(0)
        waitForRendering(history)
        compare(channel.messages.length, 40)
        tryCompare(history, "atYBeginning", true)
        mouseWheel(history, history.width / 2, history.height / 2, 0, 120)
        tryCompare(history.rows, "count", 55)
        verify(!channel.hasOlderMessages)
        compare(channel.messages[0].text, "Scroll fixture 0")
    }

    function test_desktopHasNoTouchPttButton() {
        if (Qt.platform.os === "ios" || Qt.platform.os === "android") return
        session.setPushToTalk(true)
        verify(!findChild(view, "pttButton").visible, "Desktop PTT uses the configured shortcut")
    }

    function test_pushToTalkPreservesMuteAndReleasesOnKeyUp() {
        view.touchControls = true
        view.width = 400
        const mode = findChild(view, "pushToTalkMode")
        const button = findChild(view, "pttButton")
        verify(!button.visible)
        reveal(mode)
        mouseClick(mode)
        findChild(view, "settingsDialog").close()
        tryCompare(button, "visible", true)
        const position = button.mapToItem(view.contentItem, 0, 0)
        verify(position.x >= 0 && position.x + button.width <= view.width)
        mousePress(button)
        compare(session.pttHeld, true)
        compare(session.transmissionAllowed, false)
        session.setMuted(false)
        compare(session.transmissionAllowed, true)
        session.setAudioTestActive(true)
        compare(session.transmissionAllowed, false)
        mouseRelease(button)
        compare(session.pttHeld, false)
        session.setAudioTestActive(false)
        compare(session.transmissionAllowed, false)
        reveal(mode)
        mouseClick(mode)
        tryCompare(session, "pushToTalk", false)
        compare(session.transmissionAllowed, true)
        findChild(view, "settingsDialog").close()
        tryCompare(session, "transmissionAllowed", true)
        view.width = 520
    }

    function test_compactChatSendsPreparedImage_data() {
        return [{tag: "minimum", height: 360, markdown: ""}, {tag: "compact", height: 420, markdown: ""},
                {tag: "escaped", height: 420, markdown: "![a \\] label](image.png)"},
                {tag: "entity", height: 420, markdown: "![a &amp; b](image.png)"}]
    }
    function test_compactChatSendsPreparedImage(data) {
        view.width = 400
        view.height = data.height
        verify(fixtures.startHost())
        verify(channel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true)
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel")
        showTextChat()
        tryCompare(panel, "visible", true)
        panel.attachmentHost = channel.chatHostId
        verify(chatContent.prepareFile(chatImageFile))
        tryCompare(chatContent, "busy", false)
        compare(chatContent.error, "")
        const draft = findChild(panel, "chatDraft")
        const send = findChild(panel, "sendChat")
        draft.text = data.markdown.length ? fixtures.imageDraft(data.markdown) : ""
        tryCompare(send, "enabled", true)
        waitForRendering(panel)
        const position = send.mapToItem(view.contentItem, 0, 0)
        verify(position.x >= 0 && position.x + send.width <= view.width)
        tryVerify(function() {
            const inside = send.mapToItem(panel, 0, 0)
            return inside.y >= 0 && inside.y + send.height <= panel.height
        }, 5000, "Send stays inside the chat at the supported window height")
        if (imageDirectory.length > 0) fixtures.saveWindow(view, imageDirectory + "/channel-chat-compact-draft.png")
        mouseClick(send)
        tryCompare(chatContent, "hasImage", false)
        tryVerify(function() { return channel.messages.some(function(message) { return message.image !== undefined }) })
        const last = channel.messages[channel.messages.length - 1]
        verify(last.text.includes("attachment:" + last.image.hash))
        tryVerify(function() { return channel.imageSource(last.image.hash).length > 0 })
        const history = findChild(panel, "chatHistory")
        tryVerify(function() { return history.rows.count > 0 })
        tryVerify(function() { return findChild(history, "messageRow_" + last.sequence) !== null })
        const row = findChild(history, "messageRow_" + last.sequence)
        history.scrollTo(row.y)
        const text = findChild(row, "messageText_" + last.sequence)
        verify(text !== null)
        tryVerify(function() { return (text.text.match(/<img\s/g) || []).length === 1 })
        view.update()
        verify(waitForRendering(text))
        verify(text.contentHeight < last.image.height * 2, "One picture occupies one image height")
        verify(session.available)
        if (imageDirectory.length > 0) {
            waitForRendering(panel)
            fixtures.saveWindow(view, imageDirectory + "/channel-chat-compact.png")
        }
    }

    function test_providerIconKeepsOfflineServerReachableWithoutExtraHostRow() {
        verify(fixtures.startHost())
        verify(channel.addTeamSpeak("127.0.0.1:1"))
        if (!findChild(view, "channelsScroll").visible)
            verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        const entry = channel.savedChannels.find(function(c) { return c.protocol === "teamspeak" })
        verify(entry)
        // Snapshot identities before mutating the QVariant list that owns this entry.
        const serverId = String(entry.deviceId), channelId = String(entry.id)
        try {
            const icon = visualChild(view.contentItem, "channelProvider_" + channelId)
            verify(icon && icon.visible)
            compare(icon.label, "TeamSpeak")
            tryCompare(findChild(icon, "providerArtwork"), "status", Image.Ready)
            compare(visualChild(view.contentItem, "channelProvider_" + channel.ownId).label, "SquadSpeak")
            const label = visualChild(view.contentItem, "channelName_" + channelId)
            verify(label.visible && !label.text.includes("[TS3]"))
            verify(!visualChild(view.contentItem, "hostGroup_" + serverId).visible)
            verify(!visualChild(view.contentItem, "toggleHost_" + serverId).visible)
            verify(visualChild(view.contentItem, "channelRow_" + channelId).visible)
            verify(waitForRendering(view.contentItem))
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/provider-hosts.png"))
            view.showChannelInfo(channelId,false)
            const details=findChild(view,"channelInfoDialog")
            tryCompare(details,"opened",true)
            const code=visualChild(details.contentItem,"inviteCode")
            verify(code && code.visible && code.text.startsWith("ts:"))
            compare(channel.phoneTarget(code.text).device,serverId)
            verify(!visualChild(details.contentItem,"channelAddress").visible)
            details.close()
            tryCompare(details,"visible",false)
        } finally {
            verify(channel.removeChannel(channelId))
        }
        tryVerify(function() { return !channel.savedChannels.some(c => c.deviceId === serverId) }, 5000,
            "Removed server=" + serverId + ", remaining=" + JSON.stringify(channel.savedChannels.map(c => ({id: c.id, deviceId: c.deviceId, protocol: c.protocol}))))
        tryVerify(function() { return visualChild(view.contentItem, "hostGroup_" + serverId) === null })
    }

    function test_addChannelUsesEmbeddedDetailsAndReturnsFocus_data() {
        return [{tag: "compact", width: 390, height: 760},
                {tag: "wide", width: 1120, height: 760}]
    }
    function test_addChannelUsesEmbeddedDetailsAndReturnsFocus(data) {
        view.width = data.width; view.height = data.height
        const add = findChild(view, "addChannel")
        const pane = findChild(view, "discoverDialog")
        verify(waitForPolish(view)); verify(waitForFrame(add))
        add.forceActiveFocus(Qt.OtherFocusReason)
        mouseClick(add)
        tryCompare(pane, "opened", true)
        compare(view.details, pane, "Add room uses the existing embedded detail area")
        tryVerify(function() { return pane.width >= (data.width >= 840 ? 600 : data.width - 40) }, 5000, "The embedded panel fills the detail area, width=" + pane.width)
        const field = findChild(pane, "directAddress")
        field.clear()
        tryCompare(field, "activeFocus", true)
        verify(fixtures.pressAccessible(findChild(pane, "closeDetails")))
        tryCompare(pane, "opened", false)
        tryCompare(channel, "discoverySearching", false)
        tryCompare(add, "activeFocus", true)
        keyClick(Qt.Key_Space)
        tryCompare(pane, "opened", true)
        verify(waitForFrame(pane.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/add-panel-" + data.tag + ".png"))
        keyClick(Qt.Key_Escape)
        tryCompare(pane, "opened", false)
        tryCompare(channel, "discoverySearching", false)
        tryCompare(add, "activeFocus", true)
    }

    function test_addChannelRetriesAnAddressWithoutInterruptingVoice_data() {
        return [{tag: "compact", width: 390}, {tag: "wide", width: 1120}, {tag: "invite", width:390, invite:true}]
    }
    function test_addChannelRetriesAnAddressWithoutInterruptingVoice(data) {
        view.width = data.width; view.height = 760
        verify(fixtures.startHost())
        verify(fixtures.joinSavedVoice(channel.ownId), channel.status)
        tryCompare(channel, "chatReady", true)
        compare(channel.chatHostId, channel.ownId)
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        const pane = findChild(view, "discoverDialog")
        const field = findChild(pane, "directAddress")
        const add = findChild(pane, "joinAddress")
        function openAddRoom() {
            const addRoom = findChild(view, "addChannel")
            if (!addRoom.visible) mouseClick(findChild(view, "panelHosts"))
            tryCompare(addRoom, "visible", true)
            verify(waitForPolish(view))
            verify(waitForFrame(addRoom))
            mouseClick(addRoom)
            tryCompare(pane, "opened", true)
        }
        openAddRoom()
        field.text = "localhost:65536"
        mouseClick(add)
        verify(channel.status.includes("valid host or IP address"))
        const feedback = findChild(pane, "roomAddressStatus")
        verify(feedback && feedback.visible && feedback.text===channel.status)
        const footer = findChild(view,"channelStatus")
        verify(!footer.visible || footer.text!==feedback.text,"Do not repeat the room error below the voice toolbar")
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/room-address-error-"+data.tag+".png"))
        }
        compare(channel.joinedHostId, channel.ownId)
        verify(pane.opened)
        const endpoint="127.0.0.1:" + remoteChannel.servicePort
        field.text = data.invite ? remoteChannel.channelInvitation(remoteChannel.ownId,endpoint).code : endpoint
        if(data.invite)verify(field.text.startsWith("sq:"))
        mouseClick(add)
        tryVerify(function() { return channel.chatReady && channel.chatHostId === remoteChannel.ownId })
        compare(channel.joinedHostId, channel.ownId)
        verify(channel.savedChannels.some(function(host) { return host.id === remoteChannel.ownId }))
        if (pane.opened) verify(fixtures.pressAccessible(findChild(pane, "closeDetails")))
        tryCompare(pane, "opened", false)
        verify(!view.details)
        verify(findChild(view, "chatPanel").visible)
        field.clear()
        verify(channel.closeChat(remoteChannel.ownId))
        verify(channel.removeChannel(remoteChannel.ownId))
        openAddRoom()
        const list = findChild(pane, "discoveryList")
        tryVerify(function() { return list.model.some(function(host) { return host.id === remoteChannel.ownId }) })
        const index = list.model.findIndex(function(host) { return host.id === remoteChannel.ownId })
        list.positionViewAtIndex(index, ListView.Center)
        tryVerify(function() { return findChild(list, "addDiscovered_" + remoteChannel.ownId) !== null })
        const discoveredAdd = findChild(list, "addDiscovered_" + remoteChannel.ownId)
        verify(waitForRendering(discoveredAdd))
        mouseClick(discoveredAdd)
        tryCompare(pane, "opened", false)
        tryVerify(function() { return channel.chatReady && channel.chatHostId === remoteChannel.ownId })
        compare(channel.joinedHostId, channel.ownId)
    }

    function test_supportedServersUseTheSameAddDialog_data() {
        return [{tag: "compact", width: 320, height: 568, language: "en", theme: "light"},
                {tag: "supporter", width: 320, height: 568, language: "de", theme: "light", supporter: true},
                {tag: "short", width: 360, height: 420, language: "en", theme: "dark"},
                {tag: "desktop", width: 520, height: 700, language: "en", theme: "light"},
                {tag: "rtl", width: 360, height: 568, language: "ar", theme: "dark"}]
    }
    function test_supportedServersUseTheSameAddDialog(data) {
        const previousTheme = session.theme
        verify(session.setTheme(data.theme))
        verify(session.setLanguage(data.language))
        if (data.supporter && supporterLicense.directDistribution) verify(fixtures.setSupporter(true))
        view.width = data.width; view.height = data.height
        try {
            const dialog = findChild(view, "discoverDialog")
            mouseClick(findChild(view, "addChannel"))
            tryCompare(dialog, "opened", true)
            const address = findChild(view, "directAddress")
            const add = findChild(view, "joinAddress")
            verify(address && add)
            address.clear()
            tryCompare(add, "enabled", false)
            verify(!findChild(view, "serverProtocol"))
            verify(!findChild(view, "teamSpeakPassword"))
            const icons = ["squadspeak", "teamspeak", "mumble"].map(function(provider) {
                const icon = visualChild(dialog.contentItem, "supportedProvider_" + provider)
                verify(icon, "Missing supported server: " + provider)
                tryCompare(findChild(icon, "providerArtwork"), "status", Image.Ready)
                return icon
            })
            compare(icons.map(icon => icon.Accessible.name).join(", "), "SquadSpeak, TeamSpeak, Mumble")
            verify(waitForFrame(dialog.contentItem))
            const actions = [add, findChild(view, "approveAddress"), findChild(view, "createOwnChannel")]
            for (const control of [address].concat(actions.filter(button => button.visible), icons)) {
                const position = control.mapToItem(dialog.contentItem, 0, 0)
                verify(position.x >= 0 && position.x + control.width <= dialog.contentItem.width + 1,
                       control.objectName+" x="+position.x+" width="+control.width+" / "+dialog.contentItem.width)
                verify(position.y >= 0 && position.y + control.height <= dialog.contentItem.height + 1,
                       control.objectName+" y="+position.y+" height="+control.height+" / "+dialog.contentItem.height)
            }
            verify(address.width >= 160, "The address must remain usable beside the server symbols")
            const row = [address].concat(icons).sort((a, b) => a.x - b.x)
            for (let index = 1; index < row.length; ++index)
                verify(row[index - 1].x + row[index - 1].width <= row[index].x,
                    "Server symbols must not overlap the address or each other")
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/add-supported-servers-" + data.tag + ".png"))
            address.text = "localhost:65536"
            tryCompare(add, "enabled", true)
            address.forceActiveFocus()
            tryCompare(address, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(channel, "status", qsTranslate("LocalChannel", "Enter a valid host or IP address, optionally with a port from 1 to 65535."))
            verify(!channel.joined)
            verify(dialog.opened)
            dialog.close()
        } finally {
            session.setTheme(previousTheme)
        }
    }

    function test_directAddressControlsAndErrors() {
        const field = findChild(view, "directAddress")
        const join = findChild(view, "joinAddress")
        const approve = findChild(view, "approveAddress")
        verify(field && join && approve)
        findChild(view, "discoverDialog").open()
        waitForRendering(field)
        tryCompare(field, "visible", true)
        compare(join.enabled, false)
        compare(approve.enabled, false)
        field.text = "127.0.0.1:65536"
        tryCompare(join, "enabled", true)
        mouseClick(join)
        verify(channel.status.includes("valid host or IP address"))
        verify(!channel.joined)
        verify(!channel.directBusy)
        field.text = "[::1]:0"
        mouseClick(approve)
        verify(channel.status.includes("valid host or IP address"))
        verify(session.available)
        verify(channel.requests.length === 0)
        field.text = "192.168.1.20"
        if (imageDirectory.length > 0) {
            waitForRendering(view.contentItem)
            fixtures.saveWindow(view, imageDirectory + "/channels-direct.png")
        }
        findChild(view, "discoverDialog").close()
        tryCompare(field, "visible", false)
        verify(session.available)
        view.close()
    }
    function test_studioRoomPlanKeepsLargeMixedNeighborsApart() {
        const {studio,child,press,pick}=openStudioBuilder()
        if(supporterLicense.directDistribution)verify(fixtures.setSupporter(true))
        const initial=studio.rooms.length, w=studio.room.w, h=studio.room.h
        const edges=[[0,Math.floor(h/2)],[Math.floor(w/2),0],[w-1,Math.floor(h/2)],[Math.floor(w/2),h-1]]
        const count=supporterLicense.directDistribution?edges.length:2
        for(let i=0;i<count;++i) {
            if(!studio.build)press("studio_build")
            pick(edges[i][0],edges[i][1])
            press("studioBuildDoor")
            press("studioNewRoom")
            child("studioName").text="Raum "+i
            press("studioSave")
            tryVerify(()=>studio.rooms.length===initial+i+1)
        }
        function overlaps(a,b) {
            return a.x<b.x+b.w && b.x<a.x+a.w && a.y<b.y+b.h && b.y<a.y+a.h
        }
        function check(rooms) {
            const plan=StudioArt.floorPlan(rooms)
            compare(plan.length,rooms.length)
            for(let i=0;i<plan.length;++i) {
                verify(plan[i].w>0 && plan[i].h>0)
                for(let j=0;j<i;++j)
                    verify(!overlaps(plan[i],plan[j]),"Plan overlap "+i+" / "+j)
                const links=StudioArt.connected(rooms,i,"").filter(d=>!d.portal)
                const boxes=[{x:0,y:0,w:plan[i].w,h:plan[i].h}]
                for(const link of links) {
                    const box={x:link.rx,y:link.ry,w:link.w,h:link.h}
                    verify(boxes.every(b=>!overlaps(b,box)),"Cutaway overlap at room "+i)
                    boxes.push(box)
                }
            }
        }
        check(studio.rooms)
        // Exercise the same planner with the largest supported rooms and
        // repeated sides, where some doors need a longer connection.
        const stress=[{w:36,h:28,parent:-1,door:-1}]
        for(let i=1;i<32;++i)stress.push({w:i%2?36:8,h:i%3?28:6,parent:Math.floor((i-1)/3),
            side:(i*3+Math.floor(i/4))%4,door:2})
        check(stress)
        check([{w:10,h:8,parent:2,side:1,door:4},{w:14,h:12,parent:-1,door:-1},
               {w:12,h:9,parent:-1,door:-1},{w:14,h:8,parent:1,side:3,door:4}])
    }

    function test_standardChannelCreationUsesThePublicLimit() {
        verify(fixtures.startHost())
        verify(!session.supporterEnabled)
        compare(channel.ownedChannelLimit(),3)
        mouseClick(findChild(view,"addChannel"))
        tryCompare(findChild(view,"discoverDialog"),"opened",true)
        const create=findChild(view,"createOwnChannel")
        verify(create.visible && create.enabled)
        mouseClick(create)
        const dialog=findChild(view,"newOwnChannelDialog")
        tryCompare(dialog,"opened",true)
        findChild(dialog,"newOwnChannelName").text="Second"
        mouseClick(findChild(dialog,"saveOwnChannel"))
        tryCompare(channel,"chatReady",true)
        tryVerify(()=>channel.ownedChannels.length===2)
    }

    function test_studioWallOffersNewOrExistingRoomsAndMovesWithoutRecreating() {
        const {studio,child,press,shot,pick}=openStudioBuilder()
        const cinema=channel.addOwnedChannel("Kino")
        tryVerify(()=>studio.rooms.length===2)
        pick(studio.room.w-1,4)
        press("studioBuildDoor")
        tryVerify(()=>child("studioNewRoom")?.visible && child("studioLink_"+cinema)?.visible)
        press("studioEntry_1")
        shot("andocken")
        press("studioLink_"+cinema)
        tryVerify(()=>studio.rooms[1].parent===0)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        const door=child("studioPassage_1")
        mouseClick(door,door.width*.5,door.height*.5)
        tryCompare(studio,"tool","shift")
        compare(channel.joinedHostId,studio.rooms[0].id)
        const menu=openOfficeMenu(view)
        verify(!findChild(menu,"studioRoomSwitch").enabled)
        menu.close()
        compare(studio.doors[0].entry,1)
        press("studioEntry_4")
        const before=studio.rooms[1].door
        press("studioShiftPlus")
        compare(studio.rooms[1].door,before)
        press("studioShiftCancel")
        compare(studio.rooms[1].door,before)
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        press("studioMoveDoor_1")
        press("studioShiftPlus")
        press("studioShiftSave")
        tryCompare(studio,"tool","")
        tryVerify(()=>studio.rooms[1].door===5 && studio.rooms[1].back===6)
        const y=studio.doors[0].ry
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        press("studioMoveDoor_1")
        press("studioShiftRoom")
        press("studioShiftPlus")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        shot("verschieben")
        press("studioShiftSave")
        tryVerify(()=>studio.rooms[1].door===5 && studio.rooms[1].back===5)
        compare(studio.doors[0].ry,y+48)
        compare(studio.rooms[1].id,cinema)
        compare(channel.ownedChannels.length,2)
        view.width=390;view.height=784
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        press("studio_build")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        press("studioMoveDoor_1")
        tryCompare(studio,"tool","shift")
        press("studioEdge_2")
        press("studioEntry_2")
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        shot("wand")
        press("studioShiftSave")
        tryVerify(()=>studio.rooms[1].side===2)
        compare(studio.doors[0].entry,2)
        compare(studio.rooms[1].id,cinema)
    }

    function test_studioWalkingThroughDoorKeepsCameraNearTheArrivalThreshold() {
        view.width=1280;view.height=840
        let studio=openFreshOffice()
        const source=channel.joinedHostId
        const destination=channel.addOwnedChannel("Ost")
        tryVerify(()=>studio.rooms.length===2)
        verify(channel.officeAction(source,{op:"link",room:0,to:destination,side:1,door:4}))
        tryVerify(()=>studio.doors.some(d=>d.to===1))
        const original=studio, child=name=>visualChild(view.contentItem,name)
        verify(waitForPolish(view))
        openStudioRooms()
        tryVerify(()=>child("studioGo_1")?.visible)
        verify(waitForFrame(view.contentItem))
        let lost=false,furthest=0
        const world=child("studioScene")
        function sample() {
            if(!world.visible || !original.visible)lost=true
            if(original.at===1)furthest=Math.max(furthest,world.mapFromItem(original,original.frameWidth/2,original.frameHeight/2).x)
        }
        view.afterAnimating.connect(sample)
        try {
            mouseClick(child("studioGo_1"))
            tryVerify(()=>channel.joinedHostId===destination && child("studio")?.at===1)
            verify(waitForFrame(view.contentItem))
        } finally {view.afterAnimating.disconnect(sample)}
        verify(!lost,"A crossing must not briefly hide the room")
        verify(furthest<160,"The first frame must already be at the west entrance, x="+furthest)
        studio=child("studio")
        compare(studio,original,"Ordinary doors should keep the scene alive")
        const scene=child("studioScene")
        // The channel is admitted before the first frame in the new room.
        verify(waitForFrame(scene))
        const center=scene.mapFromItem(studio,studio.frameWidth/2,studio.frameHeight/2)
        verify(center.x<160,"Camera should enter at the west threshold, x="+center.x)
        verify(!child("studioTeleport")?.visible,"Walking must not show a teleport effect")
    }

    function test_studioParallelDoorsManageTheSameRoom() {
        const {studio,child,press,shot}=openStudioBuilder()
        const home=channel.joinedHostId
        const cinema=channel.addOwnedChannel("Kino")
        tryVerify(()=>studio.rooms.length===2)
        press("studioDone")
        for (const door of [3,7])
            verify(channel.officeAction(home,{op:"link",room:0,to:cinema,door,side:1}))
        tryVerify(()=>studio.doors.filter(d=>d.to===1).length===2)
        openRoomBuilder()
        press("studioLinks")
        const ids=studio.doors.filter(d=>d.to===1).map(d=>d.id)
        verify(ids[0]!==ids[1])
        tryVerify(()=>child("studioAccess_"+ids[1])?.visible)
        shot("door-pair")
        const visitor=remoteChannel.ownId
        verify(channel.ownChannel(cinema).decide(visitor,true))
        verify(remoteChannel.openAddress("localhost:"+channel.servicePort))
        tryCompare(remoteChannel,"directBusy",false)
        verify(remoteChannel.join(cinema,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.office.host===cinema)
        const info=findChild(view,"channelInfoDialog")
        for (const id of ids) {
            press("studioAccess_"+id)
            tryCompare(info,"opened",true)
            compare(view.selectedHost,cinema)
            press("memberRights_"+visitor)
            tryCompare(findChild(view,"memberPermissions"),"opened",true)
            const grant="accessGrant_"+visitor
            const toggle=()=>visualChild(findChild(view,"memberPermissions").contentItem,grant)
            tryVerify(()=>toggle()?.visible && toggle().enabled)
            compare(toggle().checked,id===ids[1])
            verify(waitForFrame(view.contentItem))
            mouseClick(toggle())
            tryVerify(()=>remoteChannel.office.people[visitor].edit===(id===ids[0]))
            compare(channel.joinedHostId,home)
            info.close()
            tryCompare(info,"visible",false)
        }
    }

    function test_studioLinksAnExistingChannelAtTheLimitWithoutDeletingItsHistory() {
        const {studio,child,press,shot,pick}=openStudioBuilder()
        const cinema=channel.addOwnedChannel("Kino")
        const workshop=channel.addOwnedChannel("Werkstatt")
        verify(cinema.length>0 && workshop.length>0)
        if(supporterLicense.directDistribution)verify(fixtures.setSupporter(false))
        tryVerify(()=>studio.rooms.length===3 && !studio.canAddRoom)
        pick(14,4)
        press("studioBuildDoor")
        tryVerify(()=>!!child("studioLink_"+cinema)?.visible)
        verify(!child("studioInvite").visible)
        shot("channel")
        press("studioLink_"+cinema)
        tryVerify(()=>studio.doors.some(d=>d.x===14 && d.y===4 && d.name==="Kino"))
        compare(channel.ownedChannels.length,3)
        openStudioRooms()
        press("studioGo_1")
        const there=activeOffice(1)
        compare(there.room.id,cinema)
        verify(channel.sendChat("Premiere"))
        tryCompare(channel,"chatPending",false)
        openRoomBuilder()
        press("studioLinks")
        press("studioUnlink_"+cinema)
        tryVerify(()=>there.room.parent===-1)
        verify(channel.messages.some(m=>m.text==="Premiere"))
        compare(channel.ownedChannels.length,3)
        openStudioMap()
        tryVerify(()=>child("mapRoom_0")?.visible && child("mapRoom_2")?.visible)
        mouseClick(child("mapRoom_0"))
        activeOffice(0)
        verify(!channel.messages.some(m=>m.text==="Premiere"))
    }

    SignalSpy { id: roomSounds; target: audio; signalName:"notificationProgress" }
    function test_studioTransitionsReplaceMembershipChimesOnlyInsideTheRoom_data() {
        return [{tag:"visitor",visitor:true},{tag:"door",visitor:false}]
    }
    function test_studioTransitionsReplaceMembershipChimesOnlyInsideTheRoom(data) {
        if (!deviceAudioTests) skip("Requires device audio")
        if(!audio.outputAvailable)skip("An audio output is required")
        const volume=audio.notificationVolume, read=audio.readBotMessages, events=session.eventSounds
        try {
            view.width=1280;view.height=840
            const studio=openFreshOffice(), host=channel.ownId
            if(audio.speechAvailable)verify(audio.setReadBotMessages(false))
            verify(audio.setNotificationVolume(.01))
            verify(session.setEventSounds(true))
            verify(fixtures.bindFeedback())
            verify(channel.decide(remoteChannel.ownId,true))
            fixtures.cancelNotifications()
            roomSounds.clear()
            const cues=()=>roomSounds.signalArguments.filter(args=>args[1]==="tone").map(args=>args[0])
            if(data.visitor) {
                verify(remoteChannel.join(host,"127.0.0.1",channel.servicePort))
                tryVerify(()=>!!studio.people[remoteChannel.ownId] && channel.participants.length>=2)
                tryVerify(()=>cues().length>0)
                compare(cues(),["office-jump"])
            } else {
                const room=channel.addOwnedChannel("Studio")
                tryVerify(()=>studio.rooms.length===2)
                verify(channel.officeAction(host,{op:"link",room:0,to:room,side:1,door:4}))
                tryVerify(()=>studio.doors.length===1)
                verify(waitForPolish(view))
                openStudioRooms()
                tryVerify(()=>!!visualChild(view.contentItem,"studioGo_1")?.visible)
                verify(waitForFrame(view.contentItem))
                mouseClick(visualChild(view.contentItem,"studioGo_1"))
                tryVerify(()=>channel.joinedHostId===room && studio.at===1)
                tryVerify(()=>cues().length>0)
                compare(cues(),["office-door"])
            }
            verify(waitForFrame(view.contentItem))
            showTextChat()
            verify(fixtures.queueEvent("memberJoin",""))
            tryVerify(()=>cues().includes("memberJoin"))
            compare(cues(),[data.visitor?"office-jump":"office-door","memberJoin"])
        } finally {
            fixtures.unbindFeedback()
            if(audio.speechAvailable)audio.setReadBotMessages(read)
            audio.setNotificationVolume(volume)
            session.setEventSounds(events)
        }
    }

    function test_studioRoomKitsAreEditableAndReachable_data() {
        return ["Bambushof","Teehaus","Club","Werkraum","Camp","Diner","Lichterfest","Winterstube"]
            .map((name,i)=>({tag:name,theme:17+i,feature:[110,111,114,118,120,124,127,129][i]}))
    }
    function test_studioRoomKitsAreEditableAndReachable(data) {
        view.width=data.theme===18 || data.theme===23?390:1180
        view.height=830
        let studio=openFreshOffice()
        const child=name=>visualChild(view.contentItem,name)
        function press(key) {
            tryVerify(()=>child(key)?.visible && child(key).enabled,3000,key)
            verify(fixtures.pressAccessible(child(key)))
        }
        attachTestRoom(studio,data.tag,data.theme,0,7)
        compare(studio.rooms[1].theme,data.theme)
        verify(studio.rooms[1].items.some(it=>it[2]===data.feature))
        openStudioRooms()
        press("studioGo_1")
        studio=activeOffice(1)
        verify(channel.officeAction(studio.office.host,{op:"move",room:1,x:6,y:4}))
        tryVerify(()=>studio.me.x===6 && studio.me.y===4)
        if(studio.overview!==(view.width<600))keyClick(Qt.Key_0,Qt.ControlModifier)
        tryVerify(()=>Math.abs(child("studioScene").mapFromItem(studio,studio.frameWidth/2,studio.frameHeight/2).y-272)<3 || studio.overview)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio.zoom)<.01)
        if(imageDirectory.length) {
            verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/kit-"+data.theme+".png"))
        }
        const item=studio.room.items.find(it=>it[2]===data.feature)
        verify(channel.officeAction(studio.office.host,{op:"erase",room:1,x:item[0],y:item[1]}))
        tryVerify(()=>!studio.room.items.some(it=>it[0]===item[0] && it[1]===item[1] && !it[5]))
        verify(!studio.room.items.some(it=>it[0]===item[0] && it[1]===item[1] && it[5]===2))
    }

    function test_studioWardrobeIncludesProfileAndFantasyColours() {
        view.width=390;view.height=760
        const studio=openFreshOffice(), original=session.avatar, name=session.userName
        const pick=id=>visualChild(view.contentItem,id)
        try {
            verify(!pick("studioZoom"))
            mouseClick(pick("studio_mood"))
            verify(waitForFrame(view.contentItem))
            mouseClick(pick("studio_look"))
            tryVerify(()=>!!pick("studioProfileName"))
            const alias=pick("studioProfileName")
            alias.forceActiveFocus()
            alias.selectAll()
            keyClick(Qt.Key_Q)
            keyClick(Qt.Key_Return)
            tryCompare(session,"userName","q")
            const target=session.avatars[Number(original===session.avatars[0])]
            mouseClick(pick("studioHead_"+target))
            tryCompare(session,"avatar",target)
            verify(!!pick("studioPick_13"))
            mouseClick(pick("studioPick_13"))
            tryVerify(()=>studio.outfit[0]===13)
            mouseClick(pick("studioLook_1"))
            tryVerify(()=>!!pick("studioPick_9"))
            tryVerify(()=>fixtures.portraitHasDetail(pick("studioHead_"+target).contentItem))
            tryVerify(()=>fixtures.portraitHasDetail(pick("studioPortrait_"+channel.ownId)))
            if(imageDirectory.length) {
                verify(waitForPolish(view))
                tryVerify(()=>fixtures.portraitHasDetail(pick("studioHead_"+session.avatars[3]).contentItem))
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/wardrobe.png"))
            }
        } finally {session.setAvatar(original);session.setUserName(name)}
    }
    function test_studioProfileChangesKeepTheSameOutfit() {
        const original=session.avatar
        const studio=openFreshOffice(), before=studio.outfit.join(",")
        try {
            for(const id of session.avatars.slice(0,supporterLicense.directDistribution?20:10)) {
                verify(session.setAvatar(id))
                const face=()=>visualChild(studio,"studioFigure_"+channel.ownId)
                tryVerify(()=>face()?.avatar===id)
                verify(waitForFrame(view.contentItem))
                compare(studio.outfit.join(","),before)
            }
        } finally {session.setAvatar(original)}
    }

    function test_studioTeleporterBuildsAndVisitsTheSelectedRoom() {
        const {studio,child,press,shot,pick}=openStudioBuilder()
        const host=channel.ownId
        verify(channel.officeAction(host,{op:"room",room:0,side:1,door:4,w:12,h:9,name:"Bambushof",theme:17,style:[2,5,0,2],furnish:true}))
        tryVerify(()=>studio.rooms.length===2)
        const dest=studio.rooms[1].id
        pick(6,4)
        press("studioCategory_media")
        press("studioPick_106")
        const phone=findChild(view,"officePhone")
        tryCompare(phone,"opened",true)
        const button=()=>visualChild(phone.contentItem,"padTo_"+dest)
        tryVerify(()=>button()?.visible)
        verify(!findChild(phone,"phoneLabel").visible)
        verify(!findChild(phone,"phoneInvitation").visible)
        shot("pad-editor")
        // Each mode recentres the dialog around a differently sized form.
        function clickAfterLayout(item) {
            verify(waitForPolish(view))
            verify(waitForFrame(view.contentItem))
            mouseClick(item)
        }
        const mode=findChild(phone,"padMode")
        clickAfterLayout(mode)
        tryVerify(()=>!!findChild(phone,"phoneInvitation")?.visible && !button()?.visible)
        clickAfterLayout(mode)
        tryVerify(()=>!!button()?.visible)
        clickAfterLayout(button())
        tryCompare(phone,"opened",false)
        const slot=()=>studio.room.items.findIndex(t=>t[2]===106 && t[7]===dest)
        tryVerify(()=>slot()>=0)
        press("studioDone")
        tryVerify(()=>!studio.build)
        shot("pad")
        press("studioUse_"+slot())
        tryCompare(channel,"joinedHostId",dest,6000)
        tryVerify(()=>child("studio")?.at===1)
        tryVerify(()=>child("studio")?.arrival===1)
        shot("grove")
    }

    function test_studioPhoneEditorSharesOnlyConfiguredTargets() {
        const {studio,child,press,shot,pick}=openStudioBuilder()
        pick(6,4)
        press("studioCategory_media")
        press("studioPick_105")
        const phone=findChild(view,"officePhone")
        tryCompare(phone,"opened",true)
        const inside=name=>findChild(phone,name)
        verify(!inside("phoneSave").enabled)
        const input=inside("phoneInvitation")
        input.text="mumble://user:pw@127.0.0.1"
        verify(!inside("phoneSave").enabled)
        const code=channel.phoneTarget("mumble://127.0.0.1:1").code
        input.text=code
        inside("phoneLabel").text="Night Shift"
        verify(inside("phoneSave").enabled)
        shot("phone-editor")
        mouseClick(inside("phoneSave"))
        tryCompare(phone,"opened",false)
        const installed=()=>studio.room.items.find(it=>it[2]===105)
        tryVerify(()=>installed()?.[7]===code && installed()[8]==="Night Shift")
        pick(6,4)
        press("studioApply")
        tryCompare(phone,"opened",true)
        compare(input.text,code)
        compare(inside("phoneLabel").text,"Night Shift")
        phone.close()
        tryCompare(phone,"opened",false)
        press("studioErase")
        tryVerify(()=>!installed())
    }

    function test_studioPhoneCallsTheConfiguredServer_data() {
        return [{tag:"TeamSpeak",url:"ts3://127.0.0.1:1",width:1280},{tag:"Mumble",url:"mumble://127.0.0.1:2",width:390},
                {tag:"Pad",url:"mumble://127.0.0.1:2",width:390,pad:true}]
    }

    function test_studioPhoneCallsTheConfiguredServer(data) {
        verify(session.setLanguage("de"))
        view.width=data.width;view.height=790
        const studio=openFreshOffice(),host=channel.ownId
        const child=name=>visualChild(view.contentItem,name)
        const target=channel.phoneTarget(data.url)
        const item=[5,5,data.pad?106:105,4,0,0,0,target.code,"Night Shift"]
        verify(channel.officeAction(host,{op:"place",room:0,item}))
        const slot=()=>channel.office.rooms?.[0]?.items?.findIndex(t=>t[2]===item[2])??-1
        function shot(key) {
            if(!imageDirectory.length)return
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/phone-"+data.tag+"-"+key+".png"))
        }
        tryVerify(()=>slot()>=0 && child("studioUse_"+slot())?.enabled)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        shot("room")
        const sign=child("phoneSign_"+slot()), nameplate=child("studioNameplate_"+host)
        verify(sign && nameplate)
        verify(sign.mapToItem(nameplate,0,sign.height).y<=0,"Booth sign clears adjacent avatar names")
        mouseClick(child("studioUse_"+slot()))
        const phone=findChild(view,"officePhone")
        tryCompare(phone,"opened",true)
        compare(channel.joinedHostId,host)
        compare(findChild(phone,"phoneTitle").text,"Night Shift")
        compare(findChild(phone,"phoneProvider").provider,target.protocol)
        verify(!findChild(phone,"phoneInvitation").visible)
        verify(!findChild(phone,"phoneEndpoint").visible)
        findChild(phone,"phoneName").text="Robin"
        verify(findChild(phone,"phoneDial").iconOnly)
        const reveal=findChild(phone,"phoneReveal")
        verify(reveal.iconOnly && !reveal.visible)
        verify(session.setShowAddresses(true))
        tryCompare(reveal,"visible",true)
        verify(waitForFrame(view.contentItem))
        mouseClick(reveal)
        tryCompare(findChild(phone,"phoneEndpoint"),"visible",true)
        mouseClick(findChild(phone,"phoneCopy"))
        compare(fixtures.clipboardText(),target.code)
        verify(session.setShowAddresses(false))
        tryCompare(findChild(phone,"phoneEndpoint"),"visible",false)
        compare(findChild(phone,"phoneEndpoint").text,"")
        verify(!reveal.visible)
        shot("login")
        callTransitions.clear()
        mouseClick(findChild(phone,"phoneDial"))
        tryCompare(phone,"opened",false)
        // Loopback can refuse a connection within the same event-loop pass.
        tryVerify(()=>callTransitions.count>=1)
        if(data.tag==="TeamSpeak") {
            compare(channel.phoneRoom,host)
            tryVerify(()=>child("phoneHangUp")?.visible && !view.studioSelected)
            verify(!child("studio")?.visible)
            shot("call")
            mouseClick(child("phoneHangUp"))
        }
        tryVerify(()=>channel.joinedHostId===host && view.studioSelected,15000)
        compare(channel.phoneRoom,"")
        compare(callTransitions.count,2)
        compare(channel.phoneName(target.code),"Robin")
        verify(channel.officeAction(host,{op:"erase",room:0,x:5,y:5}))
        tryVerify(()=>slot()<0)
        for(const entry of channel.savedChannels.filter(c=>c.protocol===target.protocol))
            verify(channel.removeChannel(entry.id))
    }

    function test_studioPhoneLiveMumbleReturnsFromTheServer_data() {
        return [{tag:"booth",kind:105},{tag:"pad",kind:106}]
    }

    function test_studioPhoneLiveMumbleReturnsFromTheServer(data) {
        if (!providerShowcase.mumble || !providerShowcase.mumblePassword) skip("Requires an isolated Mumble server")
        verify(session.setLanguage("de"))
        view.width=1280;view.height=810
        const studio=openFreshOffice(),host=channel.ownId
        const child=name=>visualChild(view.contentItem,name)
        const code=channel.phoneTarget(providerShowcase.mumble,"mumble").code
        const item=[5,5,data.kind,4,0,0,0,code,"Night Shift"]
        verify(channel.officeAction(host,{op:"place",room:0,item}))
        const slot=()=>channel.office.rooms?.[0]?.items?.findIndex(t=>t[2]===data.kind)??-1
        tryVerify(()=>slot()>=0 && child("studioUse_"+slot())?.enabled)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        mouseClick(child("studioUse_"+slot()))
        const phone=findChild(view,"officePhone")
        tryCompare(phone,"opened",true)
        findChild(phone,"phoneName").text="Robin"
        findChild(phone,"phonePassword").text=providerShowcase.mumblePassword
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        verify(findChild(phone,"phoneDial").enabled)
        mouseClick(findChild(phone,"phoneDial"))
        tryCompare(phone,"opened",false)
        tryVerify(()=>channel.phoneRoom===host && channel.joined && channel.chatReady,15000)
        compare(findChild(phone,"phonePassword").text,"")
        verify(channel.office.host===undefined)
        verify(remoteChannel.addMumble(providerShowcase.mumble,providerShowcase.mumblePassword))
        tryVerify(()=>remoteChannel.joined && remoteChannel.chatReady,15000)
        tryVerify(()=>remoteChannel.participants.some(person=>person.name==="Robin"),8000)
        verify(remoteChannel.sendChat("Hallo aus dem Studio"))
        tryVerify(()=>channel.messages.some(m=>m.text==="Hallo aus dem Studio"),8000)
        tryVerify(()=>view.externalVoice && !!child("externalVoiceLounge")?.visible)
        tryCompare(child("externalLoungeGrid"),"count",channel.participants.length)
        verify(findChild(view,"chatHistory").visible && findChild(view,"chatDraft").visible)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/phone-live-"+data.tag+".png"))
        view.toggleMembers(channel.joinedHostId)
        tryVerify(()=>view.details?.visible)
        verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/phone-members.png"))
        view.details.close()
        verify(waitForPolish(view))
        const nested=channel.savedChannels.find(c=>c.protocol==="mumble" && c.name==="Studio")
        if (nested) {
            const dest=String(nested.id)
            tryVerify(()=>child("channelRow_"+dest)?.visible)
            mouseDoubleClickSequence(child("channelRow_"+dest),14,20)
            tryVerify(()=>channel.joinedHostId===dest && channel.chatReady)
            compare(channel.phoneRoom,host)
            verify(child("phoneHangUp").visible)
            view.width=390
            tryVerify(()=>child("phoneHangUp").visible && !view.wideLayout)
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/phone-compact-call.png"))
            tryVerify(()=>child("phoneRooms")?.visible)
            mouseClick(child("phoneRooms"))
            tryVerify(()=>!view.showChat && child("channelRow_"+dest)?.visible)
            tryVerify(()=>!child("externalVoiceLounge")?.visible)
            verify(waitForPolish(view));verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/phone-compact-rooms.png"))
            mouseClick(child("phoneRooms"))
            tryVerify(()=>view.showChat && channel.joinedHostId===dest)
            tryVerify(()=>!!child("externalVoiceLounge")?.visible)
        }
        mouseClick(child("phoneHangUp"))
        tryVerify(()=>channel.joinedHostId===host && view.studioSelected,10000)
        tryVerify(()=>!child("externalVoiceLounge")?.visible)
        verify(remoteChannel.joined)
        verify(remoteChannel.leave())
        verify(channel.officeAction(host,{op:"erase",room:0,x:5,y:5}))
        tryVerify(()=>slot()<0)
        for(const client of [channel,remoteChannel]){
            const entry=client.savedChannels.find(c=>c.protocol==="mumble")
            if(entry)verify(client.removeChannel(entry.id))
        }
    }

    function test_directExternalLounge_data() {
        return [{tag:"TeamSpeak", protocol:"teamspeak"},{tag:"Mumble", protocol:"mumble"}]
    }

    function test_directExternalLounge(data) {
        const address=providerShowcase[data.protocol], password=providerShowcase[data.protocol+"Password"]
        if(!address) skip("Requires an isolated external voice server")
        view.width=1200; view.height=810
        const connect=client=>data.protocol==="mumble" ? client.addMumble(address,password) : client.addTeamSpeak(address,password)
        verify(connect(channel))
        tryVerify(()=>channel.joined && channel.chatReady,15000)
        const active=channel.joinedHostId
        compare(channel.phoneRoom,"")
        verify(!findChild(view,"phoneHangUp").visible)
        const lounge=()=>findChild(view,"externalVoiceLounge")
        tryVerify(()=>view.externalVoice && !!lounge()?.visible)
        verify(connect(remoteChannel))
        tryVerify(()=>remoteChannel.joined && remoteChannel.chatReady,15000)
        if(remoteChannel.joinedHostId!==active) {
            verify(remoteChannel.joinSaved(active))
            tryVerify(()=>remoteChannel.joinedHostId===active && remoteChannel.chatReady)
        }
        tryVerify(()=>channel.participants.some(person=>person.name===remoteSession.userName))
        tryCompare(findChild(lounge(),"externalLoungeGrid"),"count",channel.participants.length)
        verify(remoteChannel.sendChat("Presence remains alongside messages"))
        tryVerify(()=>channel.messages.some(m=>m.text==="Presence remains alongside messages"))
        tryVerify(()=>!!lounge()?.visible)
        verify(findChild(view,"chatHistory").visible && findChild(view,"chatDraft").visible)
        verify(findChild(view,"channelSidebar").visible)
        // Other text rooms never acquire the active external voice roster.
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId,true))
        verify(channel.openChat(remoteChannel.ownId,"127.0.0.1",remoteChannel.servicePort))
        tryVerify(()=>channel.chatReady && channel.chatHostId===remoteChannel.ownId)
        compare(channel.joinedHostId,active)
        tryVerify(()=>!view.externalVoice && !lounge()?.visible)
        verify(view.openHostChat(active))
        tryVerify(()=>!!lounge()?.visible)
        view.width=390
        tryCompare(view,"wideLayout",false)
        verify(view.showChat)
        view.showChannelList()
        tryVerify(()=>!view.showChat && !lounge()?.visible)
        compare(channel.joinedHostId,active)
        verify(view.openHostChat(active))
        tryVerify(()=>view.showChat && !!lounge()?.visible)
        verify(channel.leave()); verify(remoteChannel.leave())
        tryVerify(()=>!view.externalVoice && !lounge()?.visible)
        for(const client of [channel,remoteChannel]) {
            const entry=client.savedChannels.find(c=>c.protocol===data.protocol)
            if(entry) verify(client.removeChannel(entry.id))
        }
    }

    function test_studioDoorCreatesANativeChannelWithOwnChat() {
        verify(session.setLanguage("de"))
        view.width=1280;view.height=810
        verify(fixtures.startHost())
        const home=channel.ownId
        verify(channel.openSavedChat(home))
        view.chatExpanded=true
        const child=name=>visualChild(view.contentItem,name)
        const studio=()=>child("studio")
        tryVerify(()=>studio()?.visible && channel.chatReady)
        verify(channel.sendChat("Nur im Garten"))
        tryCompare(channel,"chatPending",false)
        verify(waitForFrame(view.contentItem))
        openRoomBuilder()
        tryVerify(()=>child("studioName")?.visible)
        child("studioName").text="Kino"
        verify(waitForPolish(view))
        verify(child("studioSave").enabled)
        mouseClick(child("studioSave"))
        tryVerify(()=>studio()?.rooms.length===2,3000,"New channel listed in plan")
        compare(channel.ownedChannels.length,2,"A room must be a native channel")
        const id=channel.ownedChannels[1].id
        compare(studio().rooms[1].id,id)
        // The new map button changes the toolbar layout on this frame.
        verify(waitForFrame(view.contentItem))
        keyClick(Qt.Key_0,Qt.ControlModifier)
        tryCompare(studio(),"overview",true)
        tryVerify(()=>Math.abs(child("studioScene").scale-studio().fit)<.01)
        mouseClick(child("studioDoor_1"))
        tryVerify(()=>channel.joinedHostId===id && studio()?.at===1 && channel.chatReady)
        compare(channel.chatHostId,id)
        verify(!channel.messages.some(m=>m.text==="Nur im Garten"))
        verify(channel.sendChat("Kinoprogramm"))
        tryCompare(channel,"chatPending",false)
        tryVerify(()=>child("studioSpeech_"+home)?.visible)
        openStudioMap()
        tryVerify(()=>child("mapRoom_0")?.visible)
        mouseClick(child("mapRoom_0"))
        tryVerify(()=>channel.joinedHostId===home && studio()?.at===0 && channel.chatReady)
        tryVerify(()=>channel.messages.some(m=>m.text==="Nur im Garten"))
        verify(!channel.messages.some(m=>m.text==="Kinoprogramm"))
    }

    function test_studioFigureUsesTheSelectedVoicePortrait() {
        const previous=session.avatar, animation=session.avatarAnimation
        try {
            view.width=1280;view.height=810
            const studio=openFreshOffice(), id=channel.ownId
            const portrait=()=>visualChild(studio,"studioPortrait_"+id)
            tryVerify(()=>!!portrait(),3000,"Office figures need a profile portrait")
            verify(portrait().officeHead)
            verify(session.setAvatar("courier"))
            tryCompare(portrait(),"displayAvatar","courier")
            verify(session.setAvatarAnimation("off"))
            tryCompare(portrait(),"animated",false)
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-profile-figure.png"))
        } finally {
            session.setAvatar(previous)
            session.setAvatarAnimation(animation)
        }
    }

    function test_studioProfileHeadsMatchTheOfficeFigures() {
        const previous=session.avatar, animation=session.avatarAnimation, reduced=systemAppearance.reducedMotion
        try {
            view.width=900;view.height=700
            const studio=openFreshOffice(), id=channel.ownId
            const face=()=>visualChild(studio,"studioPortrait_"+id)
            verify(session.setAvatarAnimation("on"))
            systemAppearance.reducedMotion=false
            for(let i=0;i<5;i++)keySequence(StandardKey.ZoomIn)
            tryVerify(()=>studio.zoom>2)
            for(const avatar of ["courier","moon-owl","ember-dragon"]) {
                verify(session.setAvatar(avatar))
                tryVerify(()=>face()?.displayAvatar===avatar)
                verify(waitForFrame(view.contentItem));verify(waitForFrame(view.contentItem))
                if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/studio-figure-"+avatar+".png"))
            }
            systemAppearance.reducedMotion=true
            verify(face().animated)
            verify(session.setAvatarAnimation("system"))
            tryVerify(()=>!!face() && !face().animated)
        } finally {
            systemAppearance.reducedMotion=reduced
            session.setAvatar(previous);session.setAvatarAnimation(animation)
        }
    }
    function test_officeFooterUsesOnePanelForMembersSettingsAndRoom_data() {
        return [{tag:"desktop",w:1280,h:800},{tag:"phone",w:390,h:790},{tag:"small",w:320,h:640}]
    }
    function test_officeFooterUsesOnePanelForMembersSettingsAndRoom(row) {
        resizeGameWindow(row.w,row.h)
        const studio=openFreshOffice(), get=name=>findChild(view,name)
        const original=session.avatar, name=session.userName
        try {
            verify(session.setLanguage("de"))
            verify(session.setUserName("Luna"))
            if(row.tag==="small") verify(session.setAvatar(session.avatars[session.supporterEnabled ? session.avatars.length-1 : 9]))
            if(row.tag==="phone") verify(session.setAvatar(session.avatars[0]))
            checkOfficeFooter(studio,get,row)
        } finally {
            session.setAvatar(original)
            session.setUserName(name)
        }
    }
    function checkOfficeFooter(studio,get,row) {
        verify(waitForPolish(view))
        verify(!visualChild(studio,"officeAccess")?.visible)
        verify(!visualChild(studio,"studio_rooms")?.visible)
        verify(!visualChild(studio,"studio_look")?.visible)
        for(const target of ["officeAccess","studioRoomInfo","openSettings"]) {
            if(target==="openSettings")mouseClick(get(target))
            else {
                const menu=openOfficeMenu(view)
                mouseClick(findChild(menu,target))
            }
            tryVerify(()=>!!view.details && view.details.visible)
            const panel=get("detailArea")
            verify(waitForPolish(view))
            verify(studio.visible,target+" must preserve the studio instance")
            if(row.w>=840) verify(panel.mapToItem(studio,panel.width,0).x<=1)
            else verify(panel.mapToItem(studio,0,0).y>0)
            tryVerify(()=>get("sceneDrawer").opacity===1)
            verify(waitForFrame(view.contentItem))
            if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/"+target+"-"+row.tag+".png"))
            if (target==="openSettings") {
                const profile=get("openWardrobe")
                verify(!!profile?.visible && profile.enabled,"The office profile opens the wardrobe")
                verify(!get("avatarShelf")?.visible && !get("userName")?.visible && !get("saveDisplayName")?.visible)
                verify(get("copyDeviceId").visible)
                mouseClick(profile)
                tryVerify(()=>!view.details && studio.tool==="look")
                const field=visualChild(studio,"studioProfileName")
                tryVerify(()=>!!field?.visible && field.text===session.userName)
                const selected=()=>visualChild(studio,"studioHead_"+session.avatar)
                tryVerify(()=>!!selected()?.visible && selected().picked)
                verify(waitForPolish(view))
                const list=selected().ListView.view
                tryVerify(()=>{
                    const left=selected().mapToItem(list,0,0).x
                    return left>=-1 && left+selected().width<=list.width+1
                },1000,"The selected portrait fits inside the wardrobe")
                if(imageDirectory.length) {
                    tryVerify(()=>{
                        const portraits=[]
                        for(let i=0;i<list.count;++i) {
                            const item=list.itemAtIndex(i)
                            if(!item)continue
                            const x=item.mapToItem(list,0,0).x
                            if(x<0 || x+item.width>list.width)continue
                            if(!findChild(item,"avatarCanvas")?.portraitReady)return false
                            portraits.push(item.contentItem)
                        }
                        return portraits.length>=2 && fixtures.portraitsHaveDetail(portraits)
                    })
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/profile-wardrobe-"+row.tag+".png"))
                }
            } else {
                mouseClick(findChild(view.details,"closeDetails"))
                tryVerify(()=>!view.details)
            }
        }
    }

    function openOfficeMenu(win) {
        const menu=findChild(win,"studioRoomMenu")
        verify(waitForPolish(win))
        mouseClick(findChild(win,"voiceConnection"))
        tryCompare(menu,"opened",true)
        verify(waitForFrame(win.contentItem))
        return menu
    }
    function test_studioRoomNameOpensFooterMenuWithoutHeader() {
        verify(session.setLanguage("de"))
        view.width=390;view.height=790
        const office=openFreshOffice()
        const roomName=findChild(view,"voiceConnection")
        verify(waitForPolish(view))
        verify(!visualChild(office,"studioDoors"))
        verify(fixtures.pressAccessible(roomName))
        const menu=findChild(view,"studioRoomMenu")
        tryCompare(menu,"opened",true)
        verify(findChild(menu,"studioRoomSwitch").visible)
        verify(findChild(menu,"studioRoomInfo").visible)
        verify(findChild(menu,"studioRoomLeave").visible)
        if(imageDirectory.length) {
            wait(500)
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/mobile-room-menu.png"))
        }
        if(imageDirectory.length) {
            view.width=1100;view.height=800
            verify(waitForPolish(view));wait(300);verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/desktop-room-menu.png"))
        }
        verify(fixtures.pressAccessible(findChild(menu,"studioRoomSwitch")))
        tryCompare(office,"tool","doors")
        verify(office.visible)
    }

    function test_studioDismissInvitationKeepsChatAndAllowsNextInvite() {
        verify(session.setLanguage("de"))
        view.width=390;view.height=790
        openFreshOffice()
        verify(channel.decide(remoteChannel.ownId,true))
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        tryVerify(()=>remoteChannel.chatReady)
        verify(remoteChannel.sendChat("Noch eine Runde?"))
        tryVerify(()=>channel.messages.some(m=>m.text==="Noch eine Runde?"))
        verify(remoteChannel.gameAction("start",{id:"",round:0,game:"funken",capacity:4,teams:4}))
        tryVerify(()=>!!remoteChannel.currentGame.id)
        const first=remoteChannel.currentGame.id, child=name=>visualChild(view.contentItem,name)
        tryVerify(()=>!!child("gameCard_"+first)?.visible)
        verify(waitForFrame(view.contentItem))
        if(imageDirectory.length)verify(fixtures.saveWindow(view,imageDirectory+"/mobile-invitation.png"))
        const card=child("gameCard_"+first)
        verify(fixtures.pressAccessible(visualChild(card,"gameDismiss")))
        tryVerify(()=>!child("gameCard_"+first))
        verify(channel.messages.some(m=>m.text==="Noch eine Runde?"))
        verify(remoteChannel.gameAction("leave",{id:first,round:remoteChannel.currentGame.round}))
        tryVerify(()=>remoteChannel.canStartGame)
        verify(remoteChannel.gameAction("start",{id:"",round:0,game:"funken",capacity:4,teams:4}))
        tryVerify(()=>!!remoteChannel.currentGame.id && remoteChannel.currentGame.id!==first)
        tryVerify(()=>!!child("gameCard_"+remoteChannel.currentGame.id)?.visible)
    }

    function test_studioToolbarStaysAboveOpenChat() {
        verify(session.setLanguage("de"))
        view.width=390;view.height=790
        const office=openFreshOffice()
        const chatButton=findChild(view,"panelChat")
        verify(fixtures.pressAccessible(chatButton))
        const drawer=findChild(view,"sceneDrawer"), tools=visualChild(office,"studioTools")
        tryVerify(()=>drawer.visible && tools.visible)
        verify(waitForPolish(view))
        const bottom=tools.mapToItem(view.contentItem,0,tools.height).y
        const top=drawer.mapToItem(view.contentItem,0,0).y
        verify(bottom<=top+1,"The toolbar stays above the chat")
        const avatar=visualChild(office,"studioActor_"+channel.ownId)
        const roomTop=office.mapToItem(view.contentItem,0,0).y
        tryVerify(()=>Math.abs(avatar.mapToItem(view.contentItem,0,-16).y-(roomTop+top)/2)<6,
                  1500,"Center the avatar above the drawer")
        verify(!visualChild(office,"officeAccess")?.visible)
        if(imageDirectory.length) {
            wait(500);verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/mobile-office-chat.png"))
        }
        verify(fixtures.pressAccessible(chatButton))
        tryVerify(()=>!drawer.visible)
    }

}
