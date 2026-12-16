import QtQuick
import QtQuick.Controls
import QtTest
import "../ui"
import "../ui/AvatarAtlas.js" as Atlas

TestCase {
    id: test
    name: "DirectChannelControls"
    when: windowShown
    function waitForFrame(item) {
        item.Window.window.update()
        return waitForRendering(item)
    }
    width: 560
    height: 760
    readonly property var view: scene.item ? scene.item.view : null
    readonly property var controllerView: scene.item ? scene.item.controllerView : null
    readonly property var portrait: scene.item ? scene.item.portrait : null
    readonly property var portraitGallery: scene.item ? scene.item.portraitGallery : null
    readonly property var galleryPortraits: scene.item ? scene.item.galleryPortraits : null
    SignalSpy { id: previewRequests; target: view; signalName: "previewRequested" }
    SignalSpy { id: openedLinks; target: fixtures; signalName: "externalUrlOpened" }
    SignalSpy { id: dialogRejections; signalName: "rejected" }
    SignalSpy { id: stationSaves; target: radio; signalName: "stationSaved" }
    SignalSpy { id: membershipEvents; target: channel; signalName: "channelEvent" }
    SignalSpy { id: controllerQuitRequests; target: controllerView; signalName: "quitConfirmed" }
    SignalSpy { id: gameFeedback; signalName: "feedbackRequested" }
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
        session.setAvatarAnimation("system")
        remoteSession.setAvatarAnimation("system")
        findChild(view, "channelsScroll").contentItem.contentY = 0
        session.setMuted(true)
        session.setPttButtonHeld(false)
        session.setPushToTalk(false)
        view.update()
        verify(waitForRendering(view.contentItem))

    }
    function cleanup() {
        verify(fixtures.populateMembers(0))
        view.language = audio.language
        languageDisplay.preparation = ({})
        languageDisplay.downloads = 0
        view.network = channel
        Qt.inputMethod.hide()
        tryCompare(Qt.inputMethod, "visible", false)
        for (const window of [view, controllerView]) {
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
        for (const owner of channel.ownedChannels) if (owner.id !== channel.ownId) verify(channel.removeOwnedChannel(owner.id))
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
        view.width = Qt.platform.os === "android" ? view.Screen.desktopAvailableWidth : 520
        view.height = Qt.platform.os === "android" ? view.Screen.desktopAvailableHeight : 700
    }
    function test_chatActionsLiveBesideTheConversation_data() {
        return [{tag: "small", width: 360, height: 440}, {tag: "large", width: 1100, height: 820}]
    }
    function test_chatActionsLiveBesideTheConversation(data) {
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        view.screen = captureDisplay
        verify(channel.openChat(channel.ownId, "127.0.0.1", channel.servicePort))
        tryCompare(channel, "chatReady", true); tryCompare(channel, "historyLoading", false)
        view.chatExpanded = true
        verify(waitForPolish(view))
        const menu = findChild(view, "chatAddMenu")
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
        const leave = findChild(view, "leaveViewedChannel")
        verify(leave && leave.visible && leave.enabled)
        compare(leave.glyph, "close")
        mouseClick(leave); tryCompare(channel, "joined", false)
        verify(channel.chatReady, "Leave keeps the text conversation available")
        verify(!leave.visible)
    }

    function test_stationBrowserOpensForTheRequestedOwnChannel_data() {
        return [{tag: "small", width: 360, height: 440}, {tag: "large", width: 1100, height: 820}]
    }
    function test_stationBrowserOpensForTheRequestedOwnChannel(data) {
        view.width = data.width; view.height = data.height
        verify(fixtures.startHost()); verify(fixtures.startRemoteHost())
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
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

    function test_stationTransportUsesTheViewedChannel() {
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        verify(fixtures.populateMembers(8)); tryVerify(function() { return channel.participants.length === 9 })
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        verify(channel.join(remoteChannel.ownId, "127.0.0.1", remoteChannel.servicePort)); tryCompare(channel, "joined", true)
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
            verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
            verify(channel.leave()); tryCompare(channel, "joined", false)
        }
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        verify(fixtures.populateMembers(data.count - 1))
        view.chatExpanded = true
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

    function test_participantPortraitsResizeWithoutSteps_data() {
        return [{tag: "single", count: 1, width: 391}, {tag: "group", count: 8, width: 743}]
    }
    function test_participantPortraitsResizeWithoutSteps(data) {
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        verify(fixtures.populateMembers(data.count - 1))
        view.width = data.width; view.chatExpanded = true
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
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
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
        verify(channel.joinSaved(channel.ownId))
        tryCompare(channel, "joined", true)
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
        waitForRendering(target.contentItem)
        const scroll = findChild(target, scrollName)
        const flick = scroll.contentItem
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, item.mapToItem(flick.contentItem, 0, 0).y - 20))
        waitForRendering(item)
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
            verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            verify(surface.color.toString() !== chatOnlyColor, "Joining changes the full conversation surface")
            const voiceColor = surface.color.toString()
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
            mouseClick(leave); tryCompare(channel, "joined", false)
            tryCompare(findChild(view, "conversation"), "visible", false)
            tryCompare(findChild(view, "channelsScroll"), "visible", true)
            verify(channel.chatReady, "Leaving voice preserves text chat")
            if (imageDirectory.length) { verify(waitForPolish(view)); verify(waitForFrame(view.contentItem));
                verify(fixtures.saveWindow(view, imageDirectory + "/channel-list-after-leave-" + data.tag + ".png")) }
            const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
            verify(row !== null && row.visible)
            mouseClick(row, 35, row.height / 2)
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
        compare(footer.text, "Not connected")
        verify(!footer.enabled)
        compare(findChild(view, "chatOnlyHint").text, "Chat only")
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        compare(footer.text, "Workshop"); verify(footer.enabled)
        const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
        tryCompare(history.rows, "count", 1)
        verify(history.rows.itemAt(0).localNotice)
        compare(channel.messages.length, 0)
        fixtures.advanceTime()
        verify(channel.sendChat("A real message")); tryCompare(channel, "chatPending", false)
        tryCompare(history.rows, "count", 2)
        verify(channel.leave())
        tryCompare(history.rows, "count", 3)
        compare(footer.text, "Not connected"); verify(!footer.enabled)
        verify(history.rows.itemAt(2).localNotice)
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
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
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
        tryCompare(findChild(info, "channelDisplayName"), "text", "Lounge")
        info.close(); tryCompare(info, "visible", false)
        view.openHostChat(channel.ownId); tryCompare(channel, "chatHostId", channel.ownId)
        tryCompare(context, "visible", false)
        verify(footer.visible); compare(footer.text, "Workshop")
        verify(findChild(view, "backToChannels").visible)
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
            verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
            verify(fixtures.setBotMusicState("Test radio", "playing", true))
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            const name = findChild(view, "voiceChannelName")
            verify(name.visible && name.width >= 32, "The voice channel retains readable text: " + name.width
                + " px within " + findChild(view, "voiceConnection").width + " px")
            let edge = 0
            for (const key of ["addChannel", "openSettings", "backToChannels", "voiceConnection", "mute", "deafen", "remoteToggle"]) {
                const item = findChild(view, key), p = item.mapToItem(view.footer, 0, 0)
                verify(item.visible && p.x >= edge && p.x + item.width <= view.footer.width, key)
                edge = p.x + item.width
            }
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/footer-radio-remote.png"))
        } finally {
            verify(fixtures.setBotMusicState("", "stopped", false))
            verify(remoteChannel.setRemotePermission(channel.ownId, false))
        }
    }

    function test_chatNavigationAdaptsWithoutLosingDraftOrVoice() {
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryVerify(function() { return channel.joined && channel.chatReady })
        view.width = 390; view.height = 620
        const panel = findChild(view, "chatPanel"), list = findChild(view, "channelsScroll")
        const draft = findChild(panel, "chatDraft")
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
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryVerify(function() { return position(extra) < position(channel.ownId) })
        verify(channel.joinSaved(extra)); tryCompare(channel, "joinedHostId", extra)
        verify(fixtures.pressAccessible(findChild(view, "backToChannels")))
        tryVerify(function() { return position(extra) < position(channel.ownId) })
        const icon = visualChild(view.contentItem, "channelMusic_" + remoteChannel.ownId)
        verify(icon !== null); verify(!icon.visible)
        verify(fixtures.setTestMusic(true)); tryCompare(icon, "visible", true)
        verify(fixtures.setTestMusic(false)); tryCompare(icon, "visible", false)
    }

    function test_gameBoardVoiceJourney_data() {
        return [{tag: "compact", width: 390, height: 760, language: "en", exit: "window"},
                {tag: "wide", width: 1100, height: 760, remoteHeight: 820, language: "en", exit: "channel"},
                {tag: "german", width: 390, height: 760, language: "de", exit: "quit"},
                {tag: "rtl", width: 390, height: 760, language: "ar", exit: "switch"},
                {tag: "reduced", width: 390, height: 760, language: "en", exit: "window"}]
    }
    function test_gameBoardVoiceJourney(data) {
        const previousVolume = audio.notificationVolume
        verify(audio.setNotificationVolume(0))
        session.setLanguage(data.language)
        systemAppearance.reducedMotion = data.tag === "reduced"
        verify(session.setTheme(data.tag === "wide" || data.tag === "rtl" ? "dark" : "light"))
        view.width = data.width; view.height = data.height
        tryCompare(view, "width", data.width); tryCompare(view, "height", data.height)
        tryCompare(view.contentItem, "width", data.width)
        tryVerify(function() { return Math.abs(view.footer.y + view.footer.height - data.height) <= 1 })
        verify(waitForPolish(view))
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId, true))
        verify(channel.joinSaved(channel.ownId))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.joined && remoteChannel.joined && channel.chatReady && remoteChannel.chatReady })
        view.chatExpanded = true
        const panel = findChild(view, "chatPanel")
        verify(fixtures.pressAccessible(findChild(panel, "chatAdd")))
        tryCompare(findChild(panel, "chatAddMenu"), "opened", true)
        findChild(panel, "chatAddMenu").close()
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
        const tab = name => {
            const wide = data.tag === "wide"
            const button = wide
                ? visualChild(findChild(view, "gameSidebarTabs"), "gameSidebarChatTab")
                : visualChild(findChild(view, "gameViewTabs"), name)
            verify(button !== null && button.visible)
            verify(waitForPolish(view)); mouseClick(button)
            return true
        }
        verify(tab("gameChatTab"))
        tryCompare(board, "visible", data.tag === "wide")
        verify(channel.joined && channel.currentGame.id === id)
        let card
        tryVerify(function() { card = findChild(panel, "gameCard_" + id); return card && card.visible })
        compare(card.LayoutMirroring.enabled, data.language === "ar")
        compare(findChild(card, "gameJoin").visible, false)
        verify(findChild(view, "gameViewTabs") !== null, "Chat and game share the channel view")
        verify(tab("gamePlayTab"))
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
        controllerView.width = data.width; controllerView.height = data.remoteHeight || data.height
        tryCompare(controllerView, "width", data.width)
        tryCompare(controllerView, "height", data.remoteHeight || data.height)
        tryCompare(controllerView.contentItem, "width", data.width)
        tryVerify(function() {
            return Math.abs(controllerView.footer.y + controllerView.footer.height - (data.remoteHeight || data.height)) <= 1
        })
        verify(waitForPolish(controllerView))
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
        verify(gameFeedback.signalArguments.some(args => args[0] === "game-extinguish"))
        verify(findChild(board, "battleEffect").visible, "Combat stays visible, including reduced motion")
        boardWindow(board).requestActivate(); tryCompare(boardWindow(board), "active", true)
        // Capture the visible impact, driven by rendered frames rather than a sleep.
        const captureDeadline = Date.now() + 2000
        while (ownBoard.effectRunning && ownBoard.progress < 0.4 && Date.now() < captureDeadline) {
            boardWindow(board).update(); verify(waitForRendering(board.contentItem))
        }
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/combat-" + data.tag + ".png"))
        tryCompare(ownBoard, "effectRunning", false)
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
            const hostsTab = visualChild(findChild(view, "gameSidebarTabs"), "gameHostsTab")
            verify(hostsTab && hostsTab.visible)
            mouseClick(hostsTab)
        }
        const chatBadge = data.tag === "wide"
            ? visualChild(findChild(view, "gameSidebarTabs"), "gameSidebarChatUnread")
            : visualChild(findChild(view, "gameViewTabs"), "gameChatUnread")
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
        verify(tab("gameChatTab")); tryCompare(panel, "visible", true)
        compare(panel.active, true)
        tryCompare(chatBadge, "visible", false)
        tryVerify(function() { return fixtures.portraitHasDetail(findChild(panel, "messageAvatar_" + remoteChannel.ownId)) }, 5000,
            "The message portrait paints after switching from the game")
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/game-chat-" + data.tag + ".png"))
        verify(tab("gamePlayTab")); tryCompare(board, "visible", true)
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
        const centers = resultPortraits.map(p => p.mapToItem(resultPanel, p.width / 2, p.height / 2).x).sort((a,b) => a-b)
        verify(Math.abs(centers[0] / resultPanel.width - 0.25) < 0.08
               && Math.abs(centers[1] / resultPanel.width - 0.75) < 0.08,
               "Result portraits must occupy balanced left and right halves")
        if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(remoteBoard), imageDirectory + "/victory-" + data.tag + ".png"))
        if (data.exit === "window") {
            verify(channel.joined && remoteChannel.joined, "Leaving a game alone preserves voice")
            tryVerify(function() { return !channel.currentGame.id }, 5000, "Closing discards the acknowledged result")
        } else if (data.exit === "channel") {
            tryCompare(channel, "joined", false)
            tryCompare(findChild(view, "conversation"), "visible", false)
            verify(findChild(view, "channelsScroll").visible)
            verify(view.openHostChat(channel.ownId))
            verify(tab("gamePlayTab"))
            tryCompare(findChild(board, "gameResult"), "visible", true)
            boardWindow(board).requestActivate(); tryCompare(boardWindow(board), "active", true)
            if (imageDirectory.length) verify(fixtures.saveWindow(boardWindow(board), imageDirectory + "/defeat-" + data.tag + ".png"))
            board.close()
        }
        remoteBoard.close()
        tryVerify(function() { return !remoteChannel.currentGame.id })
        gameFeedback.target = null
        verify(audio.setNotificationVolume(previousVolume))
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
            tryCompare(findChild(view, "conversation"), "visible", false)
            verify(findChild(view, "channelsScroll").visible)
            verify(view.openHostChat(channel.ownId))
            verify(waitForPolish(view))
            mouseClick(visualChild(findChild(view, "gameViewTabs"), "gamePlayTab"))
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
                {tag:"crew",compact:false,crew:true},{tag:"miss",compact:true,miss:true}]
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
        verify(channel.gameAction("start",{id:"",round:0,game:"echo",capacity:4,teams:1}))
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
        for(let i=3;!size.crew && i>=1;--i) {
            press("arcadeShrink")
            tryVerify(()=>pane.game.capacity===i)
            compare(pane.game.teams,1)
        }
        press("arcadeLaunch")
        tryVerify(()=>pane.game.phase==="playing")
        verify(visualChild(pane.contentItem,"echoMission").text.length>3)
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
                    verify(visualChild(pane.contentItem,"echoCover").visible)
                    if(imageDirectory.length) {
                        const avatar=visualChild(pane.contentItem,"arcadeAvatar_0")
                        const cover=visualChild(pane.contentItem,"echoCover")
                        tryVerify(()=>Math.abs(avatar.x+avatar.width/2-cover.x-cover.width/2)<1 &&
                                      Math.abs(avatar.y+avatar.height*.87-cover.y-cover.height/2)<1)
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
        const bottom=last.mapToItem(view.contentItem,last.width,last.height)
        verify(bottom.y<=view.height && bottom.x<=view.width,
               "All three endings fit on the short screen")
        if(imageDirectory.length) {
            verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-echo-finale-"+size.tag+".png"))
        }
        const data=pane.game.data
        const sources=data.clues.map(c=>Math.floor(c/3))
        const answer=data.choices.findIndex(k=>sources.filter(s=>s===k).length===2)
        verify(answer>=0)
        press("echoFinal_"+(size.miss?(answer+1)%3:answer))
        tryVerify(()=>pane.game.phase==="finished")
        compare(pane.game.winner,size.miss?"":channel.ownId)
        tryVerify(()=>!!visualChild(pane.contentItem,"arcadeStat_0_4"))
        compare(pane.game.data.results.length,size.crew?4:1)
        compare(pane.game.data.results.reduce((n,r)=>n+r[0],0),3)
        compare(pane.game.data.results.reduce((n,r)=>n+r[3],0),size.crew?2:3)
        for(let seat=0;seat<pane.game.players.length;seat++) {
            const scores=[pane.game.players[seat].score,...pane.game.data.results[seat]]
            verify(visualChild(pane.contentItem,"arcadeName_"+seat).visible)
            for(let i=0;i<5;i++) {
                const cell=visualChild(pane.contentItem,"arcadeStat_"+seat+"_"+i)
                verify(cell.visible && cell.text.endsWith(String(scores[i])))
                verify(cell.Accessible.name.length>1)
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
        tryVerify(()=>!!visualChild(host.contentItem,"forestReady"))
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
        gameFeedback.target=host
        gameFeedback.clear()
        try {
            verify(host.act("play",{input:{op:"ready"}}))
            tryVerify(()=>host.game.data.phase==="fight")
            if (data.tag==="wind") {
                tryVerify(()=>host.game.data.phase==="build",18000)
                verify(!gameFeedback.signalArguments.some(args=>args[0]==="game-wind"), "Ground wave")
                verify(gameFeedback.signalArguments.some(args=>args[0]==="game-mist"), "Crystal hit")
                verify(host.act("play",{input:{op:"ready"}}))
                gameFeedback.clear()
            }
            const shots=()=>gameFeedback.signalArguments.filter(args=>args[0]==="game-"+data.tag).length
            tryVerify(()=>shots()>0,12000,data.tag)
            compare(shots(),1,"One sound for the entire volley")
            if (data.tag==="frost") {
                verify(host.act("play",{input:{op:"ice"}}))
                tryVerify(()=>gameFeedback.signalArguments.some(args=>args[0]==="game-freeze"))
                compare(shots(),1,"An ice storm must not replay the volley")
            }
            const effects=visualChild(host.contentItem,"forestProjectiles")
            verify(effects && effects.visible)
            if (data.tag==="wind")
                verify(visualChild(host.contentItem,"forestLastHit")?.visible,"The bat stays visible until the gust lands")
            if (imageDirectory.length) {
                wait(80)
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/forest-"+data.tag+"-cast.png"))
                wait(185)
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
        tryVerify(()=>!!visualChild(host.contentItem,"forestReady"))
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
        const full=fill.width
        const air=visualChild(host.contentItem,"forestAirPreview")
        verify(air && !air.visible)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"forestReady")))
        tryVerify(()=>host.game.data.phase==="fight" && !approach(0) && !approach(1))
        // One human, no towers. A full first wave costs seven lives.
        tryVerify(()=>host.game.data.lives[0]<12,16000)
        const impact=()=>visualChild(host.contentItem,"crystalHit_0")
        tryVerify(()=>impact()?.visible)
        compare(impact().text,"−1")
        compare(bar.value,11)
        fuzzyCompare(fill.width,full*11/12,.1)
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/crystal-hit.png"))
        }
        tryVerify(()=>host.game.data.phase==="build",9000)
        compare(bar.value,5)
        tryVerify(()=>!impact(),2200)
        verify(air.visible)
        compare(air.Accessible.name,"Luft 2")
        if (imageDirectory.length) {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/forest-air-preview.png"))
        }
        systemAppearance.reducedMotion=true
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"forestReady")))
        tryVerify(()=>host.game.phase==="finished",16000)
        tryVerify(()=>impact()?.visible,500)
        compare(impact().text,"−1")
        compare(bar.value,0)
        compare(fill.width,0)
        tryVerify(()=>!!visualChild(host.contentItem,"arcadeResults"),2500)
        verify(!impact())
        systemAppearance.reducedMotion=false
        host.finishClose()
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
        const ready=visualChild(host.contentItem,"forestReady")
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
        tryVerify(()=>remoteChannel.currentGame.data?.offers?.[0]?.[3]===chosen)
        verify(second.checked)
        verify(!first.checked)
        verify(fixtures.pressAccessible(ready))
        tryVerify(()=>ready.text.includes("1/2") && !ready.enabled)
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
        verify(remoteChannel.gameAction("play",{id:id,round:remoteChannel.currentGame.round,input:{op:"ready"}}))
        tryVerify(()=>host.game.data.phase==="fight")
        verify(!ready.visible)
        verify(waitForPolish(view))
        verify(viewport.contentWidth<=viewport.width+1,"Starting a wave keeps the selected map overview")
        compare(host.game.data.boosts[0][chosen],1)
        tryVerify(()=>remoteChannel.currentGame.data?.boosts?.[0]?.[chosen]===1)
        verify(!visualChild(host.contentItem,"readyMark_0").visible)
        verify(host.act("leave"))
        tryVerify(()=>host.game.phase==="cancelled")
    }

    function test_arcadeScoreboardOffersHostFirstReplayAfterTwoHumanRounds() {
        verify(session.setLanguage("de"))
        if (Qt.platform.os !== "ios" && Qt.platform.os !== "android") {
            view.width = 390; view.height = 760
            controllerView.width = 390; controllerView.height = 760
        }
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        tryVerify(()=>remoteChannel.chatReady && remoteChannel.joined)
        verify(channel.gameAction("start",{id:"",round:0,game:"word",capacity:2,teams:2,language:"fr"}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting" && remoteChannel.games.length>0)
        const id=host.game.id
        verify(remoteChannel.gameAction("join",{id:id,round:host.game.round}))
        tryVerify(()=>host.players.length===2 && guest.visible)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeDuration_120")))
        tryVerify(()=>guest.game.duration===120 && host.game.duration===120)
        verify(!visualChild(guest.contentItem,"arcadeDuration_120"))
        compare(visualChild(guest.contentItem,"arcadeGuestTime").text,"2:00")
        verify(host.act("launch"))
        for(const [author,reader] of [[guest,host],[host,guest]]) {
            tryVerify(()=>author.game.data?.choices?.length===3,8000)
            const word=author.game.data.choices[0]
            verify(author.act("play",{input:{op:"select",index:0}}))
            tryVerify(()=>reader.game.data.phase===1)
            verify(reader.game.data.seconds>90 && reader.game.data.seconds<=120)
            verify(reader.act("play",{input:{op:"guess",text:word}}))
            tryVerify(()=>author.game.data.phase===2)
        }
        tryVerify(()=>host.game.phase==="finished" && guest.game.phase==="finished",8000)
        verify(waitForPolish(view))
        const table=visualChild(host.contentItem,"arcadeResultsTable")
        if (view.width===390) verify(table.contentWidth<=table.width,"Word scores fit without horizontal scrolling")
        if(imageDirectory.length) {
            wait(400) // Allow the result portraits to load.
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-results.png"))
        }
        verify(channel.sendChat("Noch eine Runde?"))
        tryVerify(()=>remoteChannel.messages.some(m=>m.text==="Noch eine Runde?"))
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeRematch")))
        tryVerify(()=>host.game.id!==id && host.game.phase==="waiting")
        const replayId=host.game.id
        compare(host.game.language,"fr")
        compare(host.game.duration,120)
        tryVerify(()=>visualChild(host.contentItem,"arcadeDuration_120")?.primary)
        compare(host.players.length,1)
        tryVerify(()=>remoteChannel.games.some(g=>g.id===replayId && g.phase==="waiting"))
        compare(guest.game.id,id,"The guest remains in the previous result until opting in")
        const tabs=findChild(controllerView,"gameViewTabs")
        const chatTab=visualChild(tabs,"gameChatTab")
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
        verify(fixtures.pressAccessible(findChild(card,"gameJoin")))
        tryVerify(()=>host.players.length===2 && guest.game.id===host.game.id)
        tryVerify(()=>guest.game.phase==="waiting" && guest.players.length===2)
        const hostTabs=findChild(view,"gameViewTabs")
        mouseClick(visualChild(hostTabs,"gameChatTab"))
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
        mouseClick(visualChild(tabs,"gamePlayTab"))
        tryCompare(guest,"visible",true)
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeRematch")))
        tryVerify(()=>host.game.id!==replayId && host.game.phase==="waiting")
        verify(fixtures.pressAccessible(visualChild(guest.contentItem,"arcadeRematch")))
        tryVerify(()=>host.players.length===2 && guest.game.id===host.game.id)
        verify(host.act("leave"))
        tryVerify(()=>guest.game.phase==="cancelled")
        host.finishClose();guest.finishClose()
    }
    function test_arcadeGuestJoinsFromChatUntilHostLaunches() {
        verify(fixtures.startHost())
        verify(channel.decide(remoteChannel.ownId,true))
        verify(channel.joinSaved(channel.ownId))
        tryVerify(()=>channel.joined && channel.chatReady)
        view.chatExpanded=true
        verify(channel.gameAction("start",{id:"",round:0,game:"trail",capacity:6,teams:6,duration:90}))
        const host=findChild(view,"gamePane"), guest=findChild(controllerView,"gamePane")
        tryVerify(()=>host.visible && host.game.phase==="waiting")
        verify(remoteChannel.join(channel.ownId,"127.0.0.1",channel.servicePort))
        controllerView.show(); controllerView.chatExpanded=true
        const remotePanel=findChild(controllerView,"chatPanel")
        let card
        tryVerify(()=>{card=findChild(remotePanel,"gameCard_"+host.game.id);return card && card.visible})
        verify(fixtures.pressAccessible(findChild(card,"gameJoin")))
        tryVerify(()=>guest.visible && guest.players.length===2 && host.players.length===2)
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
        tryVerify(()=>guest.game.phase==="cancelled")
        tryCompare(guide,"visible",false)
        const previous=guest.game.id
        verify(fixtures.pressAccessible(visualChild(guest.contentItem,"arcadeRematch")))
        verify(fixtures.pressAccessible(visualChild(host.contentItem,"arcadeRematch")))
        tryVerify(()=>host.game.id!==previous && guest.game.id===host.game.id && host.players.length===2 && guest.game.phase==="waiting")
        compare(host.game.capacity,6)
        compare(host.game.owner,channel.ownId)
        verify(host.act("leave"))
        tryVerify(()=>guest.game.phase==="cancelled")
        host.finishClose();guest.finishClose()
    }
    Timer {
        id: arcadeSpeech
        interval: 20; repeat: true
        onTriggered: fixtures.sendShowcaseSpeechFrame()
    }
    function test_arcadeAvatarFollowsDecodedSpeechAndSilence_data() {
        return [{tag:"animated",setting:"on"}, {tag:"still",setting:"off"}]
    }
    function test_arcadeAvatarFollowsDecodedSpeechAndSilence(data) {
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
            verify(channel.gameAction("start",{id:"",round:0,game:"cloud",capacity:4,teams:2}))
            const pane=findChild(view,"gamePane")
            tryVerify(()=>pane.visible && pane.game.phase==="waiting" && remoteChannel.games.length>0)
            verify(remoteChannel.gameAction("join",{id:pane.game.id,round:pane.game.round}))
            tryVerify(()=>pane.players.length===2)
            verify(pane.act("launch"))
            tryVerify(()=>pane.game.phase==="playing" && !!visualChild(pane.contentItem,"arcadeAvatar_1"))
            const avatar=visualChild(pane.contentItem,"arcadeAvatar_1")
            const bot=visualChild(pane.contentItem,"arcadeAvatar_2")
            compare(avatar.identity,remoteChannel.ownId)
            verify(avatar.visible && !avatar.speaking)
            arcadeSpeech.start()
            tryVerify(()=>avatar.speaking && avatar.level>.001,5000,"Channel audio reaches the in-game speaker")
            compare(avatar.animated,data.setting==="on")
            if (avatar.animated) {
                const frame=avatar.column
                tryVerify(()=>avatar.speaking && avatar.column!==frame,2000,"The speaker portrait animates")
            } else compare(avatar.column,0)
            verify(!bot.speaking)
            arcadeSpeech.stop()
            tryCompare(avatar,"speaking",false,5000)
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

    function test_arcadeMotionFollowsTheVisibleGame() {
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
        const tabs=findChild(view,"gameViewTabs")
        if (tabs.visible) mouseMove(tabs,2,2)
        deviceTilt.offset=Qt.point(.8,-.4)
        tryVerify(()=>light.x>2 && light.y<0)
        systemAppearance.reducedMotion=true
        tryCompare(deviceTilt,"active",false)
        tryCompare(light,"x",0)
        systemAppearance.reducedMotion=false
        tryCompare(deviceTilt,"active",true)
        if(tabs.visible) {
            mouseClick(visualChild(tabs,"gameChatTab"))
            tryCompare(deviceTilt,"active",false)
            mouseClick(visualChild(tabs,"gamePlayTab"))
            tryCompare(deviceTilt,"active",true)
        }
        verify(pane.act("leave"))
        tryCompare(deviceTilt,"active",false)
        pane.finishClose()
    }
    function test_arcadeLobbyAndPlay_data() {
        const games=["cloud","islands","forest","loot","trail","neon","word","draw","relic","elements","storm","echo"]
        return games.map(id=>({tag:id,game:id,narrow:false})).concat(games.map(id=>({tag:id+"-narrow",game:id,narrow:true})),
            [{tag:"storm-small",game:"storm",narrow:true,small:true},
             {tag:"echo-small",game:"echo",narrow:true,small:true},
             {tag:"draw-small",game:"draw",narrow:true,small:true},
             {tag:"relic-duel",game:"relic",narrow:false,seats:2},
             {tag:"relic-six-narrow",game:"relic",narrow:true,seats:6},
             {tag:"relic-eight-narrow",game:"relic",narrow:true,seats:8},
             {tag:"relic-eight",game:"relic",narrow:false,seats:8},
             {tag:"loot-six-narrow",game:"loot",narrow:true,fullTable:true},
             {tag:"forest-three-narrow",game:"forest",narrow:true,groups:3},
             {tag:"forest-eight-narrow",game:"forest",narrow:true,groups:4},
             {tag:"forest-eight",game:"forest",narrow:false,groups:4}])
    }
    function test_arcadeLobbyAndPlay(data) {
        compare(Theme.reducedMotion,false)
        if (data.narrow) verify(session.setLanguage("de"))
        if (Qt.platform.os !== "ios" && Qt.platform.os !== "android") {
            view.width = data.small ? 360 : data.narrow ? 390 : 1120
            view.height = data.small ? 525 : 760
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
        press(findChild(chat,"chatAdd"))
        tryCompare(findChild(chat,"chatAddMenu"), "opened", true)
        press(findChild(chat,"startArcade"))
        const picker = findChild(chat,"arcadePicker")
        tryCompare(picker,"opened",true)
        compare(picker.available.slice().sort(),picker.choices.slice().sort(),"One advertised entry per playable title")
        const suffix = data.narrow ? "-narrow" : ""
        if (data.narrow && data.game === "cloud" && view.height>=760 && view.width===390) {
            verify(waitForPolish(view))
            const last=visualChild(picker.contentItem,"pick_echo")
            verify(last.mapToItem(picker.contentItem,0,last.height).y<=picker.contentItem.height,
                   "All twelve titles fit on a 390 by 760 screen")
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
            if (lobby) press(button)
            else mouseClick(button)
            const help=findChild(pane,"gameInformation")
            tryCompare(help,"opened",true)
            compare(help.title,title)
            verify(waitForPolish(view))
            const picture=findChild(help,"gameExample_"+data.game)
            verify(picture && picture.visible && picture.width>200 && picture.height>60, data.game+" visual example")
            if (presets) {
                const index=["word","draw"].includes(data.game) ? 1 : 2
                const stamp=visualChild(picture.parent,"gameRuleMark_"+index)
                compare(stamp.text,Math.floor(selected/60)+":"+String(selected%60).padStart(2,"0"))
            }
            const guide=findChild(help,"gameHelpScroll").contentItem
            verify(guide.contentWidth<=guide.width+1,"No sideways scrolling")
            compare(guide.contentY,0)
            const close=findChild(help,"gameHelpClose")
            const edge=close.mapToItem(view.contentItem,close.width,close.height)
            verify(edge.x<=view.width+1 && edge.y<=view.height+1)
            if (data.narrow) {
                compare(close.text,"Schließen")
                if(data.game==="word") compare(findChild(picture,"wordExample").text,"F_chs")
                if(data.game==="echo") compare(visualChild(picture.parent,"gameRule_2").text,"Zwei Spuren verraten die Lösung")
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
            if(imageDirectory.length && (lobby || data.small)) {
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
        const launch = visualChild(pane.contentItem,"arcadeLaunch")
        if (data.game === "cloud") {
            press(visualChild(pane.contentItem,"arcadeGrow"))
            tryVerify(()=>pane.game.capacity===6)
        }
        if (imageDirectory.length && data.game==="cloud") {
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view,imageDirectory+"/arcade-lobby"+suffix+".png"))
        }
        if (data.game==="relic") {
            compare(pane.game.capacity,4)
            if (data.seats===2) {
                press(visualChild(pane.contentItem,"arcadeShrink"))
                tryVerify(()=>pane.game.capacity===2)
            }
            for (let n=6;n<=data.seats;n+=2) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
                compare(pane.game.teams,n/2)
            }
        }
        if (data.fullTable) {
            for(let n=5;n<=6;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
        }
        if (data.groups) {
            for(let n=5;n<=data.groups*2;++n) {
                press(visualChild(pane.contentItem,"arcadeGrow"))
                tryVerify(()=>pane.game.capacity===n)
            }
            for(let n=3;n<=data.groups;++n) {
                press(visualChild(pane.contentItem,"forestTeams"))
                tryVerify(()=>pane.game.teams===n)
            }
        }
        if (data.game==="elements") {
            press(visualChild(pane.contentItem,"arcadeGrow"))
            tryVerify(()=>pane.game.capacity===8)
        }
        press(launch)
        tryVerify(()=>pane.game.phase === (data.game==="elements" ? "preparing" : "playing"))
        tryVerify(()=>!!visualChild(pane.contentItem,"board_"+data.game))
        compare(pane.players.length,pane.game.capacity)
        readRules(false)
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
        if (data.game!=="neon") {
            const landscape = visualChild(pane.contentItem, "arcadeLandscape")
            verify(landscape && landscape.visible && landscape.width > 0 && landscape.height > 0, data.game+" scenery")
            if (!data.narrow && !Theme.reducedMotion && Qt.platform.os!=="ios" && Qt.platform.os!=="android") {
                const light=visualChild(landscape,"sceneLight")
                const field=visualChild(pane.contentItem,"board_"+data.game)
                const target=data.game==="cloud" ? visualChild(field,"cloudSlot_0") :
                    data.game==="loot" ? visualChild(field,"lootCard_0") : field
                const start=target.mapToItem(pane.contentItem,0,0)
                mouseMove(field,field.width*.2,field.height*.44)
                tryVerify(()=>light.x < -1,1500,data.game+" responds to movement on the left")
                mouseMove(field,field.width*.8,field.height*.5)
                tryVerify(()=>light.x > 1,1500,data.game+" responds to movement on the right")
                compare(target.mapToItem(pane.contentItem,0,0),start,"Parallax must not move game targets")
            }
        }
        if (imageDirectory.length) {
            verify(waitForPolish(view))
            verify(waitForFrame(view.contentItem))
            wait(580) // Let atlas loading, board canvas and entry transitions settle for visual checks.
            verify(fixtures.saveWindow(view, imageDirectory + "/arcade-" + data.tag + ".png"))
        }
        if (["cloud","islands","forest","elements","relic","storm"].includes(data.game) && data.narrow && !data.groups) {
            const map=visualChild(pane.contentItem,"arcadeViewport_"+data.game)
            const lens=visualChild(pane.contentItem,"arcadeZoom")
            verify(map && lens && lens.visible,"Map zoom must be available in the game header")
            if(data.game==="forest") press(lens)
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
            tryVerify(()=>map.contentWidth>initial+40,1500,"Pinch must zoom the map")
            const before=map.contentX
            mouseDrag(map,x,y,before>50?75:-75,0,Qt.LeftButton)
            tryVerify(()=>Math.abs(map.contentX-before)>10,1500,"Pan the enlarged board")
            tryCompare(map,"moving",false)
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-zoom-"+data.tag+".png"))
            }
            press(lens)
            tryVerify(()=>map.contentWidth<=initial+.1 && map.contentHeight<=height+.1)
            mouseWheel(map,x,y,0,120)
            tryVerify(()=>map.contentWidth>initial+5,1500,"Mouse wheel zoom")
            press(lens)
            tryVerify(()=>map.contentWidth<=initial+.1)
            if(data.game==="forest") press(lens)
            if(data.game==="islands") verify(!pane.game.data.started)
            if(data.game==="elements") compare(pane.trap,-1)
            if(data.game==="cloud") verify(pane.game.data.line.every(k=>k===-1))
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
            tryVerify(()=>pane.game.data.points.some(v=>v>0),9000)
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
            for(let i=0;i<4;i++) {
                const role = visualChild(pane.contentItem,"echoRole_"+i)
                verify(role.visible && role.width>=45 && role.height>=36,"Each role is a readable, usable button")
            }
            const pins=[0,1,2,3].map(n=>visualChild(pane.contentItem,"echoSite_"+n))
            verify(pins.every(p=>p && p.visible))
            press(visualChild(pane.contentItem,"echoRole_1"))
            verify(pins[0].Accessible.name.includes("↪"))
            press(visualChild(pane.contentItem,"echoRole_0"))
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
                const kind=i%3
                const option=visualChild(pane.contentItem,"cloudKind_"+kind)
                tryVerify(()=>option.visible)
                if(i===5 && imageDirectory.length) {
                    verify(waitForFrame(view.contentItem))
                    verify(fixtures.saveWindow(view,imageDirectory+"/arcade-deploy-"+data.tag+".png"))
                }
                mouseClick(option)
                tryVerify(()=>pane.game.data.line[i]===kind)
            }
            verify(!visualChild(pane.contentItem,"cloudReady"))
            tryVerify(()=>pane.game.data.fighting)
            if(imageDirectory.length) {
                wait(1150)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-wave-"+data.tag+".png"))
            }
            verify(visualChild(pane.contentItem,"cloudHealth_0").visible)
            tryVerify(()=>pane.game.data.units.length<24 || pane.game.data.wave>1,14000)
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
            const origin=map.mapFromItem(viewport,0,0), tile=map.width/side
            const rotated=state.teams===2 && viewport.height>viewport.width
            function cellX(i) { return ((rotated ? Math.floor(i/side) : i%side)+.5)*tile }
            function cellY(i) { return ((rotated ? side-1-i%side : Math.floor(i/side))+.5)*tile }
            const cell=roadCells(state).findIndex((road,i)=>{
                const x=cellX(i)-origin.x, y=cellY(i)-origin.y
                return !road && x>4 && y>4 && x<viewport.width-4 && y<viewport.height-4 &&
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
            mouseClick(windTest ? wind : option)
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===cell && t.kind===(windTest ? "wind" : "frost")))
            tryVerify(()=>!!visualChild(pane.contentItem,"forestTower_"+cell))
            pickCell()
            press(visualChild(pane.contentItem,"forestUpgrade"))
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===cell && t.level===2))
            press(visualChild(pane.contentItem,"forestSell"))
            tryVerify(()=>!pane.game.data.towers.some(t=>t.cell===cell))
            tryVerify(()=>!visualChild(pane.contentItem,"forestTower_"+cell),1000,"A sold tower must disappear without waiting for the next wave")
            const wave=visualChild(pane.contentItem,"forestReady")
            const edge=wave.mapToItem(viewport,wave.width,0)
            verify(edge.x<=viewport.width, "Start wave must fit in the HUD")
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
            const gate=Math.floor(side*side/2)
            const home=roadCells(state).findIndex((road,i)=>!road && !pane.game.data.towers.some(t=>t.cell===i) &&
                Math.abs(cellX(i)-cellX(gate))<=2*tile && Math.abs(cellY(i)-cellY(gate))<=2*tile)
            verify(home>=0)
            tap(cellX(home),cellY(home))
            tryVerify(buildMenu)
            if (imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-choose-"+data.tag+".png"))
            }
            press(visualChild(pane.contentItem,"forestBuild_fire"))
            tryVerify(()=>pane.game.data.towers.some(t=>t.cell===home && t.kind==="fire"))
            press(visualChild(pane.contentItem,"forestReady"))
            tryVerify(()=>pane.game.data.mobs.length>0)
            if (imageDirectory.length) tryVerify(()=>pane.game.data.mobs.length>=pane.game.teams)
            press(visualChild(pane.contentItem,"forestIce"))
            tryVerify(()=>pane.game.data.skill[0]>0)
            if (imageDirectory.length) {
                wait(225)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-wave-"+data.tag+".png"))
            }
        }
        if(data.game==="islands") {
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
            mouseClick(visualChild(pane.contentItem,"neonField"))
            tryVerify(()=>pane.game.data.pilots[0][11]===1)
        }
        if (data.game==="relic") {
            const n=pane.game.capacity
            for(let s=0;s<n;++s)
                verify(visualChild(pane.contentItem,"arcadeAvatar_"+s).visible)
            const pos=pane.game.data.units[0][0]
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
            const piece=visualChild(pane.contentItem,"relicPiece_0")
            compare(piece.mapToItem(tile,0,0),Qt.point(0,0),"Zoom must not detach a piece from its tile")
            mouseClick(tile)
            tryVerify(()=>target.enabled)
            verify(waitForPolish(view))
            compare(target.mapToItem(pane.contentItem,0,0),before,"Element choice must not move the board")
            if(imageDirectory.length) {
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-selected-"+data.tag+".png"))
            }
            mouseClick(target)
            tryVerify(()=>pane.game.data.moves>=1)
        }
        function verifyRoundClock() {
            tryVerify(()=>pane.game.data.phase===1 && pane.game.data.seconds<selected,3000)
            const fill=visualChild(pane.contentItem,"partyTimeFill")
            verify(fill.visible && fill.parent.width>0)
            tryVerify(()=>Math.abs(fill.width-fill.parent.width*pane.game.data.seconds/selected)<.1,
                      1500,"The remaining-time bar uses the lobby limit")
        }
        if (data.game==="word") {
            verifyRoundClock()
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
            const held=visualChild(pane.contentItem,"lootCard_0")
            const chest=visualChild(pane.contentItem,"chest_0")
            verify(waitForPolish(view))
            const before=chest.mapToItem(view.contentItem,0,0)
            press(held)
            tryVerify(()=>held.Accessible.checked)
            const detail=visualChild(pane.contentItem,"lootHandHint")
            verify(detail && detail.visible)
            compare(detail.text,held.Accessible.description)
            verify(waitForPolish(view))
            compare(chest.mapToItem(view.contentItem,0,0),before)
            verify(detail.mapToItem(table,0,detail.height).y<=0,
                   "Card hints stay in the header, clear of the avatars and chests")
            if(imageDirectory.length) {
                wait(160)
                verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-hand-"+data.tag+".png"))
            }
            press(held)
            tryVerify(()=>!held.Accessible.checked)
            if(imageDirectory.length) {
                verify(waitForPolish(view)); verify(waitForFrame(view.contentItem))
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-table-"+data.tag+".png"))
            }
            mouseClick(visualChild(pane.contentItem,"chest_0"))
            tryVerify(()=>pane.game.data.life[0]===1)
            if(imageDirectory.length) {
                wait(600)
                verify(fixtures.saveWindow(view,imageDirectory+"/arcade-trap-"+data.tag+".png"))
            }
        }
        if (data.game === "draw") {
            press(visualChild(pane.contentItem,"secret_0"))
            verifyRoundClock()
            const paper = visualChild(pane.contentItem,"drawingPaper")
            verify(waitForPolish(view))
            mouseDrag(paper,10,10,60,55,Qt.LeftButton)
            tryVerify(()=>pane.game.data.strokes.length>1)
        }
        if (data.game === "elements") {
            const own=pane.game.board.findIndex(p=>p.owner===channel.ownId)
            const board=visualChild(pane.contentItem,"board_elements")
            const colors=new Set()
            for(const player of pane.players) {
                const cell=pane.game.board.findIndex(p=>p.owner===player.id)
                const base=visualChild(board,"gameTeam_"+cell)
                verify(base && base.visible)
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
                for(const [i,piece] of pane.game.board.entries()) {
                    if(piece.owner!==channel.ownId) continue
                    const cell=visualChild(board,"gameCell_"+i)
                    const pos=cell.mapToItem(map,0,0)
                    verify(pos.x>=0 && pos.y>=0 && pos.x+cell.width<=map.width+1 && pos.y+cell.height<=map.height+1,
                           "Focus the player's pieces on zoom")
                }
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
        verify(visualChild(pane.contentItem,"arcadeResults").visible)
        verify(visualChild(pane.contentItem,"arcadeRematch").visible)
        pane.finishClose()
        tryVerify(()=>!pane.visible)
    }
    function test_wideGameKeepsBoardAndChannelChatTogether_data() {
        return [{tag:"elements"},{tag:"echo",echo:true}]
    }
    function test_wideGameKeepsBoardAndChannelChatTogether(row) {
        if(row.echo) verify(session.setLanguage("de"))
        view.width = 1100; view.height = 760
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        verify(channel.decide(remoteChannel.ownId, true))
        verify(remoteChannel.join(channel.ownId, "127.0.0.1", channel.servicePort))
        tryVerify(function() { return channel.joined && channel.chatReady && remoteChannel.chatReady })
        view.chatExpanded = true
        const chat = findChild(view, "chatPanel")
        const draft = findChild(chat, "chatDraft")
        draft.text = "Keep this game message"
        verify(channel.gameAction("start", row.echo ? {id:"",round:0,game:"echo",capacity:4,teams:1}
                                                     : {id:"",round:0}))
        const board = findChild(view, "gamePane")
        const hosts = findChild(view, "channelsScroll")
        const tabs = findChild(view, "gameSidebarTabs")
        tryVerify(function() { return board.visible && chat.visible && tabs && tabs.visible })
        verify(!hosts.visible)
        verify(chat.active)
        if(row.echo) {
            verify(fixtures.pressAccessible(visualChild(board,"arcadeLaunch")))
            tryVerify(()=>board.game.phase==="playing")
        }
        verify(waitForPolish(view))
        verify(chat.width > 180 && chat.height > 100)
        verify(draft.visible && draft.width > 20)
        if (imageDirectory.length) {
            if(row.echo) verify(waitForFrame(view.contentItem))
            verify(waitForFrame(view.contentItem))
            verify(fixtures.saveWindow(view, imageDirectory + (row.echo?"/arcade-echo-chat.png":"/game-wide-chat.png")))
        }
        const boardPosition = board.mapToItem(view.contentItem, 0, 0)
        const chatPosition = chat.mapToItem(view.contentItem, 0, 0)
        verify(chatPosition.x + chat.width <= boardPosition.x + 1,
               "Chat replaces the host list beside the game")
        const hostTab = visualChild(tabs, "gameHostsTab")
        const chatTab = visualChild(tabs, "gameSidebarChatTab")
        verify(hostTab && chatTab)
        mouseClick(hostTab)
        tryVerify(function() { return hosts.visible && board.visible && !chat.visible })
        verify(!chat.active)
        verify(remoteChannel.sendChat("Message while viewing hosts"))
        tryVerify(function() { return channel.messages.some(m => m.text === "Message while viewing hosts") })
        mouseClick(chatTab)
        tryVerify(function() { return chat.visible && board.visible && !hosts.visible })
        compare(draft.text, "Keep this game message")
        view.width = 390; view.height = 700
        tryVerify(function() { return board.visible && !chat.visible })
        const compactTabs = findChild(view, "gameViewTabs")
        mouseClick(visualChild(compactTabs, "gameChatTab"))
        tryVerify(function() { return chat.visible && !board.visible })
        compare(draft.text, "Keep this game message")
        const back = findChild(view, "backToChannels")
        verify(back.visible)
        mouseClick(back)
        tryVerify(function() { return hosts.visible && !chat.visible && !board.visible })
        verify(view.openHostChat(channel.ownId))
        tryCompare(chat, "visible", true)
        compare(draft.text, "Keep this game message")
        mouseClick(visualChild(compactTabs, "gamePlayTab"))
        tryCompare(board, "visible", true)
        view.width = 1100; view.height = 760
        tryVerify(function() { return chat.visible && board.visible })
        verify(waitForPolish(view))
        verify(chat.mapToItem(board,chat.width,0).x<=1,"Chat still fits after switching back to the wide layout")
        compare(draft.text, "Keep this game message")
    }

    function test_gameComputerSeat_data() {
        if (Qt.platform.os === "ios" || Qt.platform.os === "android")
            return [{tag: "portrait", landscape: false}, {tag: "landscape", landscape: true}]
        return [{tag: "portrait", width: 390, height: 760},
                {tag: "landscape", width: 760, height: 390},
                {tag: "wide", width: 1100, height: 780}]
    }
    function test_gameComputerSeat(data) {
        const volume = audio.notificationVolume
        verify(audio.setNotificationVolume(0))
        if (data.landscape !== undefined) orientChat(data.landscape)
        else { view.width = data.width; view.height = data.height }
        verify(waitForPolish(view))
        const tap = item => {
            verify(item && item.visible && item.enabled)
            verify(waitForPolish(view))
            const finger = touchEvent(item)
            finger.press(0, item, item.width / 2, item.height / 2).commit()
            finger.release(0, item, item.width / 2, item.height / 2).commit()
        }
        verify(fixtures.startHost()); verify(channel.joinSaved(channel.ownId))
        tryVerify(function() { return channel.joined && channel.chatReady })
        view.chatExpanded = true
        const chat = findChild(view, "chatPanel")
        tap(findChild(chat, "chatAdd"))
        tryCompare(findChild(chat, "chatAddMenu"), "opened", true)
        findChild(chat, "chatAddMenu").close()
        verify(channel.gameAction("start", {id:"", round:0}))
        const pane = findChild(view, "gamePane")
        tryVerify(function() { return pane.visible && pane.canAddComputer })
        const seat = visualChild(pane.contentItem, "gameAddComputer")
        verify(seat && seat.visible)
        tap(seat)
        const confirmation = findChild(pane, "gameComputerConfirmation")
        tryCompare(confirmation, "opened", true)
        tap(confirmation.standardButton(Dialog.No))
        compare(channel.currentGame.players.length, 1)
        verify(seat.visible)
        tap(seat); tryCompare(confirmation, "opened", true)
        tap(confirmation.standardButton(Dialog.Yes))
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
        tap(visualChild(pane.contentItem, "gameCell_35"))
        tap(visualChild(pane.contentItem, "gameCell_36"))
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
        tap(visualChild(pane.contentItem, "gameCell_" + from))
        tryCompare(pane, "selected", from)
        tap(visualChild(pane.contentItem, "gameCell_" + to))
        tryVerify(function() { return channel.currentGame.round >= before + 2 })
        compare(channel.currentGame.turn, channel.ownId, "Computer returns the turn without user intervention")
        const match = channel.currentGame.id
        if (data.tag === "wide") {
            const tabs = findChild(view, "gameSidebarTabs")
            tap(visualChild(tabs, "gameHostsTab"))
            tryCompare(pane, "visible", true)
            tap(visualChild(tabs, "gameSidebarChatTab"))
            tryCompare(chat, "visible", true)
        } else {
            tap(visualChild(findChild(view, "gameViewTabs"), "gameChatTab"))
            tryCompare(pane, "visible", false)
            tap(visualChild(findChild(view, "gameViewTabs"), "gamePlayTab"))
        }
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
        tap(findChild(pane, "gameInfo"))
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
        tap(helpClose); tryCompare(help, "opened", false)
        compare(findChild(pane, "gameLeave").destructive, true)
        tap(findChild(pane, "gameLeave"))
        const departure = findChild(pane, "gameDepartureConfirmation")
        tryCompare(departure, "opened", true)
        verify(waitForPolish(view)); verify(waitForFrame(pane.contentItem))
        if (imageDirectory.length) verify(fixtures.saveWindow(view, imageDirectory + "/computer-leave-" + data.tag + ".png"))
        tap(departure.standardButton(Dialog.Cancel))
        tryCompare(departure, "opened", false)
        verify(channel.joined && channel.currentGame.id === match)
        tap(findChild(pane, "gameLeave")); tryCompare(departure, "opened", true)
        tap(departure.standardButton(Dialog.Ok))
        tryVerify(function() { return !channel.currentGame.id && !pane.visible })
        verify(channel.joined)
        verify(audio.setNotificationVolume(volume))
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
        verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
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
        if (!supporterLicense.directDistribution) {
            verify(!fixtures.setSupporter(true))
            mouseClick(findChild(view, "addChannel"))
            tryCompare(findChild(view, "discoverDialog"), "opened", true)
            verify(!findChild(view, "createOwnChannel").visible)
            compare(channel.ownedChannels.length, 1)
            return
        }
        verify(fixtures.setSupporter(true))
        compare(channel.ownedChannels.length, 1, "Supporter does not create placeholder channels")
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
        compare(findChild(info, "channelName").text, "Quiet room")
        compare(findChild(info, "hostPort").value, channel.configuredPort)
        const ttl = findChild(info, "messageLifetime")
        ttl.currentIndex = 2; ttl.activated(2)
        compare(owner.messageLifetimeDays, 30)
        compare(ttl.count, 6)
        for (let i = 3; i < 6; ++i) {
            ttl.currentIndex = i; ttl.activated(i)
            compare(owner.messageLifetimeDays, [90, 180, 360][i - 3])
        }
        compare(channel.messageLifetimeDays, 1)
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/owned-channel-info.png"))
        info.close(); tryCompare(info, "visible", false)
        const remove = findChild(view, "removeChannelMenuItem")
        findChild(view, "channelInfoDialog").open(); tryCompare(findChild(view, "channelInfoDialog"), "opened", true)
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
        verify(!automatic.checked)
        verify(waitForPolish(view))
        mouseClick(automatic)
        tryCompare(automatic, "checked", true)
        verify(audio.setParticipantVolume(remoteChannel.ownId, previous))
        verify(findChild(dialog, "memberLanguageControls") === null)
        verify(!findChild(dialog, "approveInspectedRequest").visible)
        verify(!findChild(dialog, "denyInspectedRequest").visible)
        verify(dialog.height <= view.height - 24)
        if (imageDirectory.length > 0) {
            tryVerify(function() { return fixtures.portraitHasDetail(findChild(dialog, "requestAvatar")) })
            waitForRendering(dialog.contentItem)
            verify(fixtures.saveWindow(view, imageDirectory + "/member-inspect-" + data.tag + ".png"))
        }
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
        view.chatExpanded = true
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
        verify(waitForRendering(dialog.contentItem))
        if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/language-download.png"))
        mouseClick(findChild(dialog, "cancelLanguageDownload"))
        tryCompare(dialog, "visible", false)
        compare(languageDisplay.downloads, 0)
        languageDisplay.preparation = {source: "en", target: "de", speech: true}
        tryCompare(dialog, "opened", true)
        verify(waitForRendering(dialog.contentItem))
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
            verify(waitForRendering(messages))
            mouseClick(messages)
            compare(audio.language.channelPreferences(channel.ownId).messages, true)
            compare(outgoing.enabled, true)
            outgoing.forceActiveFocus()
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Return)
            tryVerify(function() { return outgoing.currentValue !== "" })
            compare(audio.language.channelPreferences(channel.ownId).outgoing, outgoing.currentValue)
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
        verify(audio.language.configureChannel(channel.ownId, false, "", false, ""))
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
        view.chatExpanded = true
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
        verify(waitForRendering(toggle)); mouseClick(toggle)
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
        tryCompare(channel, "joinedHostId", channel.ownId)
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
            const blocked = findChild(menu, "blockedDevices")
            verify(blocked !== null && blocked.visible, "Blocked devices must be reachable from the channel menu")
            view.requestActivate(); tryCompare(view, "active", true)
            reveal(blocked)
            view.update(); verify(waitForRendering(blocked))
            mouseClick(blocked)
            const info = findChild(view, "channelInfoDialog")
            tryCompare(info, "opened", true)
            info.addresses = ["100.80.0.186:48764", "192.168.64.1:48764", "[fd6d:e9ed:ff65:3e44:104d:1e05:1885:d90d]:48764"]
            view.update(); verify(waitForRendering(info.contentItem))
            const unblock = visualChild(info.contentItem, "unblock_" + remoteChannel.ownId)
            verify(unblock !== null)
            tryVerify(function() {
                const scroll = findChild(info, "channelInfoScroll")
                const position = unblock.mapToItem(scroll, 0, 0)
                return position.y >= 0 && position.y + unblock.height <= scroll.height
            })
            if (imageDirectory.length > 0) verify(fixtures.saveWindow(view, imageDirectory + "/blocked-devices-" + data.tag + ".png"))
            mouseClick(unblock)
            compare(channel.blockedClients.length, 0)
            info.close(); menu.open(); tryCompare(menu, "opened", true)
            verify(!blocked.visible)
            menu.close()
        } finally { channel.setBlocked(remoteChannel.ownId, false) }
    }

    function test_channelAndRequestDetailsCanBeCopied() {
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
        let addressCopy
        tryVerify(function() { addressCopy = visualChild(info.contentItem, "copyChannelAddress"); return addressCopy !== null }, 1000, "The address has a direct copy action")
        view.requestActivate(); tryCompare(view, "active", true)
        view.update(); verify(waitForRendering(addressCopy))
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
        if (!nativeCaptureAcceptance) return
        verify(audio.inputAvailable)
        verify(audio.start())
        tryCompare(audio, "running", true, 5000)
        tryCompare(audio, "spectrumReady", true, 5000)
        verify(audio.inputDb <= 0)
        verify(audio.stop())
        tryCompare(audio, "running", false, 5000)
        compare(audio.spectrumReady, false)
        verify(audio.start())
        tryCompare(audio, "running", true, 5000)
        tryCompare(audio, "spectrumReady", true, 5000)
        verify(audio.stop())
        tryCompare(audio, "running", false, 5000)
    }

    function test_iosAudioSessionTransmitsWithPlaybackAndMute() {
        if (!nativeCaptureAcceptance) return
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
                const lifetime = findChild(info, "messageLifetimeLabel")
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
            verify(channel.joinSaved(channel.ownId)); tryCompare(channel, "joined", true)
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
        verify(visualChild(settings.contentItem, "avatarChoice_mechanic") !== null)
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
        tryCompare(channel, "joined", true)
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
        verify(name && name.visible && name.enabled)
        const previousName = channel.channelName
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
        const leave = findChild(controllerView, "leaveViewedChannel")
        tryCompare(leave, "visible", true)
        verify(fixtures.pressAccessible(leave))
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
        tryCompare(channel, "joined", true)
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
            verify(waitForRendering(reset))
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
        tryVerify(function() { return fixtures.portraitHasDetail(item) })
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
        tryVerify(function() { return fixtures.portraitHasDetail(item) })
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
        compare(Atlas.frameInterval(), 21)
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
        tryCompare(channel, "joined", true)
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

    function test_paletteTextContrast(row) {
        function luminance(color) {
            return [color.r, color.g, color.b].map(c => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4))
                .reduce((sum, c, index) => sum + c * [0.2126, 0.7152, 0.0722][index], 0)
        }
        verify(session.setTheme(row.mode)); verify(session.setPalette(row.palette))
        for (const foreground of [Theme.text, Theme.muted, Theme.accent, Theme.warning, Theme.danger]) {
            for (const background of [Theme.background, Theme.surface, Theme.raised, Theme.input]) {
                const a = luminance(foreground), b = luminance(background)
                const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
                verify(ratio >= 4.5, "Small text contrast: " + ratio)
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
        const avatar = visualChild(dialog.contentItem, "avatarChoice_mechanic")
        verify(avatar)
        waitForRendering(avatar)
        if (imageDirectory.length > 0) fixtures.saveWindow(view, imageDirectory + "/profile-before.png")
        mouseClick(avatar)
        compare(session.avatar, "mechanic")
        const name = findChild(dialog, "userName")
        name.text = "New name"; mouseClick(findChild(dialog, "saveDisplayName"))
        compare(session.userName, "New name")
        verify(session.transmissionAllowed)
        name.text = "  "; mouseClick(findChild(dialog, "saveDisplayName"))
        compare(session.userName, "New name")
        verify(session.error.length > 0)
        name.text = "New name"; verify(session.setUserName("New name"))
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
        const shelf = findChild(view, "avatarShelf")
        tryVerify(function() {
            let visible = 0
            for (const id of session.avatars) {
                const choice = visualChild(dialog.contentItem, "avatarChoice_" + id)
                if (!choice || !choice.visible) continue
                const canvas = findChild(choice, "avatarCanvas")
                const avatar = canvas && canvas.parent
                if (!avatar) return false
                const position = avatar.mapToItem(shelf, 0, 0)
                if (position.x < 0 || position.x + avatar.width > shelf.width) continue
                if (!fixtures.portraitHasDetail(avatar, !avatar.online)) return false
                ++visible
            }
            return visible >= 3
        }, 5000, "Visible neighbouring portraits reload when settings reopen")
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
        const edit = findChild(view, "editHostPassword")
        waitForRendering(view.contentItem)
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
        verify(!remoteChannel.remoteMode)
        compare(channel.controlRequests.length, 0)
        controllerView.show()
        const toggle = findChild(controllerView, "remoteToggle")
        tryCompare(toggle, "visible", true)
        remoteSession.setPttButtonHeld(true)
        mouseClick(toggle)
        verify(!remoteChannel.remoteMode)
        verify(controllerView.notice.includes("Release"))
        remoteSession.setPttButtonHeld(false)
        mouseClick(toggle)
        tryCompare(remoteChannel, "remoteAllowed", true)
        verify(!remoteChannel.joined)
        controllerView.close()
        const info = openOwnChannelInfo()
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
            mouseClick(visualChild(findChild(controllerView, "gameViewTabs"), "gameChatTab"))
            let shownPortrait
            tryVerify(function() { shownPortrait = visualChild(chat, "messageAvatar_" + channel.ownId); return shownPortrait && shownPortrait.visible })
            controllerView.avatarTime = time
            compare(shownPortrait.frame, frame)
            compare(shownPortrait.variant, variant)
            mouseClick(visualChild(findChild(controllerView, "gameViewTabs"), "gamePlayTab"))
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
            compare(channel.addOwnedChannel("Game night"), "")
            compare(channel.ownedChannels.length, 1)
            mouseClick(findChild(view, "addChannel"))
            tryCompare(findChild(view, "discoverDialog"), "opened", true)
            verify(!findChild(view, "createOwnChannel").visible,
                "Store builds show the free host without unavailable extra-channel actions")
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
        view.width = 560
        view.height = 780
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
        view.chatExpanded = true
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
        view.chatExpanded = false
        remoteChannel.leave()
        channel.leave()
        channel.stopHost()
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
        view.chatExpanded = data.expanded
        const row = visualChild(view.contentItem, "channelRow_" + channel.ownId)
        view.update()
        verify(row && waitForRendering(row))
        mouseDoubleClickSequence(row, 35, row.height / 2)
        tryCompare(channel, "joined", true)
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
        tryCompare(channel, "joined", true)
        tryVerify(function() { return channel.notices.some(function(m) { return m.event.kind === "joined" }) })
        verify(!visualChild(view.contentItem, markerName).visible)
        // A long page prevents new arrivals from being read by a stationary reader.
        view.chatExpanded = true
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
        tryCompare(channel, "joinedHostId", remoteChannel.ownId)
        tryCompare(channel, "joined", true)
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
            view.chatExpanded = true
            const panel = findChild(view, "chatPanel"), history = findChild(panel, "chatHistory")
            tryCompare(history.rows, "count", 3)
            tryCompare(panel, "updating", false)
            history.scrollTo(0)
            waitForRendering(history)
            const message = channel.messages[2]
            history.scrollTo(history.rows.itemAt(2).y)
            tryVerify(function() { return history.rows.itemAt(2) !== null })
            const text = findChild(history.rows.itemAt(2), "messageText_" + message.sequence)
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
            view.chatExpanded = true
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
        view.chatExpanded = true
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
            : [{tag: "phone", width: 390, height: 844}, {tag: "tablet", width: 820, height: 1180}]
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
            view.chatExpanded = true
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
        view.chatExpanded = true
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
        view.chatExpanded = true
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
        view.chatExpanded = true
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
        view.chatExpanded = false
        channel.leave()
        channel.stopHost()
        view.width = 520
        view.height = 700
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
        compare(view.details, pane, "Add channel uses the existing embedded detail area")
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
        return [{tag: "compact", width: 390}, {tag: "wide", width: 1120}]
    }
    function test_addChannelRetriesAnAddressWithoutInterruptingVoice(data) {
        view.width = data.width; view.height = 760
        verify(fixtures.startHost())
        verify(channel.joinSaved(channel.ownId))
        tryCompare(channel, "chatReady", true)
        tryCompare(channel, "joined", true)
        compare(channel.joinedHostId, channel.ownId)
        compare(channel.chatHostId, channel.ownId)
        verify(fixtures.startRemoteHost())
        verify(remoteChannel.decide(channel.ownId, true))
        const pane = findChild(view, "discoverDialog")
        const field = findChild(pane, "directAddress")
        const add = findChild(pane, "joinAddress")
        const openAdd = findChild(view, "addChannel")
        verify(waitForPolish(view)); verify(waitForFrame(openAdd))
        mouseClick(openAdd)
        tryCompare(pane, "opened", true)
        field.text = "localhost:65536"
        mouseClick(add)
        verify(channel.status.includes("valid host or IP address"))
        compare(channel.joinedHostId, channel.ownId)
        verify(pane.opened)
        field.text = "127.0.0.1:" + remoteChannel.servicePort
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
        mouseClick(findChild(view, "addChannel"))
        tryCompare(pane, "opened", true)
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
                verify(position.x >= 0 && position.x + control.width <= dialog.contentItem.width + 1)
                verify(position.y >= 0 && position.y + control.height <= dialog.contentItem.height + 1)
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
}
