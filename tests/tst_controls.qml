import QtQuick
import QtTest
import "../ui"

Item {
    id: fixture
    width: 400
    height: 200
    property real storedValue: 0
    property bool acceptEdits: true
    property int writes: 0
    SignalSpy { id: editFinished; signalName: "editingFinished" }
    SignalSpy { id: notifications; target: audio; signalName: "notificationProgress" }
    SignalSpy { id: notificationsFinished; target: audio; signalName: "notificationsFinished" }
    Connections {
        target: audio
        function onNotificationProgress(kind, phase, text) {
            console.info("Notification", kind, phase, Date.now())
        }
        function onStatusChanged() {
            if (audio.outputStatus.length > 0) console.warn("Audio output:", audio.outputStatus)
        }
    }
    Component {
        id: actionComponent
        ActionButton {
            property bool rtl: false
            LayoutMirroring.enabled: rtl
            LayoutMirroring.childrenInherit: true
            width: 140; text: "Balanced"; glyph: "signal"
        }
    }
    Component { id: choiceComponent; ChoiceBox { width: 300 } }
    Component { id: literalText; Text { textFormat: Text.PlainText } }
    Component {
        id: editorComponent
        SettingSlider {
            width: 300
            from: -24
            to: 24
            value: storedValue
            caption: "Verstärkung"
            valueText: storedValue.toString()
            applyValue: function(next) {
                if (!acceptEdits) return false
                ++writes
                storedValue = next
                return true
            }
        }
    }
    TestCase {
        name: "AudioSettingsControls"
        when: windowShown
        property var editor
        function init() {
            acceptEdits = true
            storedValue = 0
            writes = 0
            editor = createTemporaryObject(editorComponent, fixture)
            verify(editor !== null)
            editFinished.target = editor
            editFinished.clear()
        }
        function cleanup() {
            fixtures.cancelNotifications()
        }
        function test_firstSpokenNoticeSurvivesColdVoiceDiscovery() {
            const result = fixtures.firstSpokenNotice(false)
            compare(result.phases, audio.speechAvailable ? ["tone", "speech", "finished"] : ["tone", "finished"])
            verify(result.finished)
            compare(result.heard, audio.speechAvailable, "Only supported speech reaches the mixer")
            compare(result.status, "")
        }
        function test_disablingSpeechDuringDiscoveryKeepsOnlyTheCue() {
            const result = fixtures.firstSpokenNotice(true)
            compare(result.phases, ["tone", "finished"])
            verify(result.finished)
            verify(!result.heard)
            compare(result.status, "")
        }
        function test_notificationsAndGameAudioUseTheVoiceOutputWithoutWindowEvents() {
            verify(fixtures.cuesThroughSharedAudioOutput())
        }
        function test_localRadioKeepsPlayingDuringBlockedUi() {
            if (!radio.enabled) skip("Radio disabled in this build")
            verify(fixtures.localRadioDuringBlockedUi())
        }
        function test_remoteRadioKeepsPlayingDuringBlockedUi() {
            if (!radio.enabled) skip("Radio disabled in this build")
            verify(fixtures.localRadioDuringBlockedUi(true))
        }
        function test_incomingHandshakeCompletesDuringBlockedUi() {
            verify(fixtures.handshakeDuringBlockedUi())
        }
        function test_firstWordDuringBlockedUiWithoutUdp() {
            verify(fixtures.conversationDuringBlockedUi(true, true))
        }
        function test_voiceContinuesDuringBlockedUiWithoutUdp() {
            verify(fixtures.conversationDuringBlockedUi(true))
        }
        function test_networkVoiceContinuesDuringBlockedUi() {
            verify(fixtures.conversationDuringBlockedUi())
        }
        function test_audioContinuesDuringBlockedUiAndAfterRejoin() {
            verify(fixtures.duplexDuringBlockedUi())
        }
        function test_quietRunRejectsPlaybackBeforeOpeningADevice() {
            if (deviceAudioTests) return
            // The test build mutes physical cue output. Even a muted stream must be rejected.
            verify(!fixtures.previewOutput(.01,false,false).accepted)
            verify(!fixtures.playEvent("message",false))
            verify(!audio.testOutput())
            verify(!audio.start())
            verify(!fixtures.setAudioVoiceState(true,true))
            verify(!audio.running)
            if (Qt.platform.os==="osx") compare(fixtures.nativeAudioOutputRunning(),0)
        }
        function test_sliderFeedbackFollowsCompletedUserEdits() {
            verify(editFinished.valid)
            const control = findChild(editor, "valueControl")
            storedValue = -4
            compare(editFinished.count, 0, "Loading a profile is silent")
            mousePress(control, control.width / 2, control.height / 2)
            mouseMove(control, control.width * 0.7, control.height / 2)
            mouseMove(control, control.width * 0.8, control.height / 2)
            compare(editFinished.count, 0, "Dragging must not queue repeated tones")
            mouseRelease(control, control.width * 0.8, control.height / 2)
            compare(editFinished.count, 1)
            control.forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(editFinished.count, 2, "Keyboard changes also get feedback")
            control.value = 3
            compare(editFinished.count, 3, "Accessible value edits also get feedback")
            acceptEdits = false
            keyClick(Qt.Key_Right)
            compare(editFinished.count, 3, "Rejected changes stay silent")
        }
        function test_liveAutomaticValuesUpdateWithoutSavingAnOverride() {
            editor.autoAvailable = true
            editor.automatic = true
            editor.applyAutomatic = function(next) { editor.automatic = next }
            const control = findChild(editor, "valueControl")
            const valueLabel = findChild(editor, "valueLabel")
            verify(valueLabel !== null)
            for (const value of [-1.0137, -0.067, 0, -0.8421]) {
                storedValue = value
                compare(control.value, value)
                compare(valueLabel.text, value.toString())
                compare(editor.automatic, true)
                compare(writes, 0)
                compare(editFinished.count, 0)
            }
            control.forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(writes, 1)
            compare(editFinished.count, 1)
        }
        function test_eventCuesAreIndependentOfVoiceMute() {
            compare(typeof audio.notificationVolume, "number")
            const muted = session.muted
            try {
                for (const microphoneMuted of [false, true]) {
                    verify(session.setMuted(microphoneMuted))
                    for (const kind of ["join", "memberJoin", "leave", "memberLeave", "kick", "ban", "message", "announcement", "request", "accepted", "rejected", "start", "quit"]) {
                        fixtures.cancelNotifications()
                        compare(fixtures.playEvent(kind, false), (audio.outputAvailable && deviceAudioTests), kind)
                        compare(fixtures.playEvent(kind, true), (audio.outputAvailable && deviceAudioTests), kind + " remains audible while voice is muted")
                    }
                }
            } finally {
                session.setMuted(muted)
            }
            verify(!fixtures.playEvent("future-event", false))
            verify(!fixtures.playEvent("", false))
            if (audio.outputAvailable && deviceAudioTests) {
                const notificationVolume = audio.notificationVolume
                verify(audio.setNotificationVolume(0))
                verify(!fixtures.playEvent("message", false), "Zero notification volume suppresses every app cue")
                verify(!fixtures.playEvent("message", true), "Voice mute does not override zero app volume")
                verify(audio.setNotificationVolume(notificationVolume))
                const volume = audio.outputVolume
                verify(audio.setOutputVolume(0))
                const independent = fixtures.playEvent("announcement", false)
                verify(audio.setOutputVolume(volume))
                verify(independent, "Zero voice volume leaves app cues audible")
            }
        }

        function test_officeCuesAreLocalQuietAndYieldToMessages() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            const volume=audio.notificationVolume
            try {
                fixtures.cancelNotifications()
                notifications.clear(); notificationsFinished.clear()
                verify(audio.setNotificationVolume(.01))
                verify(!audio.playOfficeCue("game-win",.3))
                verify(!audio.playOfficeCue("office-rain",0))
                verify(!audio.playOfficeCue("office-door",1.01))
                verify(audio.playOfficeCue("office-rain",.25))
                verify(!audio.playOfficeCue("office-purr",.25))
                verify(fixtures.playEvent("message",false))
                tryVerify(()=>notifications.signalArguments.some(args=>args[0]==="message" && args[1]==="tone"),1200)
                verify(!audio.playOfficeCue("office-jump",.25))
                tryCompare(notificationsFinished,"count",1,5000)
                compare(notifications.signalArguments.map(args=>args[0]+"/"+args[1]),
                        ["office-rain/tone","office-rain/finished","message/tone","message/finished"])
                verify(!audio.running)
            } finally {
                fixtures.cancelNotifications()
                audio.setNotificationVolume(volume)
            }
        }

        function test_resultMusicCannotComeLateAfterAChatNotice() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            verify(fixtures.playEvent("message",false))
            for (const kind of ["game-win","game-triumph","game-draw","game-end"])
                verify(!fixtures.playEvent(kind,false))
            verify(!fixtures.playEvent("game-../office-door",false))
        }

        function test_musicYieldsToMessagesAndCannotOutliveANewRound() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            for (const next of ["message","game-start"]) {
                fixtures.cancelNotifications()
                notifications.clear()
                notificationsFinished.clear()
                verify(fixtures.playEvent("game-win", false))
                verify(!fixtures.playEvent("game-bolt", false))
                verify(fixtures.playEvent(next, false))
                tryVerify(()=>notifications.signalArguments.some(args=>args[0]===next && args[1]==="tone"), 400)
                tryCompare(notificationsFinished,"count",1,2500)
                compare(notifications.signalArguments.map(args=>args[0]+"/"+args[1]),
                        ["game-win/tone","game-win/finished",next+"/tone",next+"/finished"])
            }
        }

        function test_iceStormReplacesRoutineEffectsButLeavesWarningsAndChatAlone() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            for (const effect of ["game-fold", "game-tower"]) {
                notifications.clear()
                notificationsFinished.clear()
                verify(fixtures.playEvent(effect, false))
                verify(fixtures.playEvent("game-freeze", false))
                verify(!fixtures.playEvent("game-freeze", false))
                tryCompare(notificationsFinished, "count", 1, 2500)
                compare(notifications.signalArguments.map(args => args[0] + "/" + args[1]),
                        [effect + "/tone", effect + "/finished", "game-freeze/tone", "game-freeze/finished"])
            }
            for (const priority of ["game-crystal", "game-trap", "game-start", "game-win", "message"]) {
                verify(fixtures.playEvent(priority, false))
                verify(!fixtures.playEvent("game-freeze", false))
                fixtures.cancelNotifications()
            }
        }

        function test_crystalCutsThroughAVolleyButNotThroughChat() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            notifications.clear()
            notificationsFinished.clear()
            verify(fixtures.playEvent("game-wind",false))
            verify(fixtures.playEvent("game-crystal",false))
            verify(!fixtures.playEvent("game-crystal",false))
            tryCompare(notificationsFinished,"count",1,2500)
            compare(notifications.signalArguments.map(args=>args[0]+"/"+args[1]),
                    ["game-wind/tone","game-wind/finished","game-crystal/tone","game-crystal/finished"])
            verify(fixtures.playEvent("message",false))
            verify(!fixtures.playEvent("game-crystal",false))
        }

        function test_gameSoundsNeverQueueBehindNotifications() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            const volume = audio.notificationVolume
            try {
                verify(audio.setNotificationVolume(0.01))
                for (const kind of ["game-frost", "game-fire", "game-bolt", "game-wind", "game-mist", "game-sprout", "piece-fire"]) {
                    fixtures.cancelNotifications()
                    notifications.clear(); notificationsFinished.clear()
                    verify(fixtures.playEvent(kind, false), kind)
                    verify(!fixtures.playEvent(kind, false), "A volley must not queue more tones")
                    verify(fixtures.playEvent("message", false), "A volley cannot suppress notifications")
                    tryCompare(notificationsFinished, "count", 1, 5000)
                    compare(audio.outputStatus, "", kind)
                    compare(notifications.signalArguments.map(args=>args[0]+"/"+args[1]),
                            [kind+"/tone",kind+"/finished","message/tone","message/finished"])
                    verify(fixtures.playEvent("message", false))
                    verify(!fixtures.playEvent(kind, false), "Skip shots during notifications")
                }
                fixtures.cancelNotifications()
                verify(audio.setNotificationVolume(0))
                verify(!fixtures.playEvent("game-bolt", false))
            } finally {
                fixtures.cancelNotifications()
                verify(audio.setNotificationVolume(volume))
            }
        }

        function test_notificationBurstsPlayInOrderWithoutInterrupting() {
            if (!deviceAudioTests || !audio.outputAvailable) skip("Requires device audio")
            const volume = audio.notificationVolume
            const readBot = audio.readBotMessages
            try {
                if (audio.speechAvailable) verify(audio.setReadBotMessages(false))
                verify(audio.setNotificationVolume(0.01))
                fixtures.cancelNotifications()
                notifications.clear(); notificationsFinished.clear()
                const kinds = ["start", "join", "leave", "request", "accepted", "rejected", "quit"]
                for (const kind of kinds) verify(fixtures.queueEvent(kind, "Must not be spoken while disabled"))
                if (audio.speechAvailable) verify(audio.setReadBotMessages(false))
                tryCompare(notificationsFinished, "count", 1, 10000)
                compare(audio.outputStatus, "", "Every cue must play without falling through its failure timeout")
                compare(notifications.count, kinds.length * 2)
                for (let i = 0; i < kinds.length; ++i) {
                    compare(notifications.signalArguments[i * 2][0], kinds[i])
                    compare(notifications.signalArguments[i * 2][1], "tone")
                    compare(notifications.signalArguments[i * 2 + 1][1], "finished")
                }
                verify(!audio.running)
            } finally {
                fixtures.cancelNotifications()
                if (audio.speechAvailable) audio.setReadBotMessages(readBot)
                audio.setNotificationVolume(volume)
            }
        }

        function test_participantsRemainUsableWithoutOutputDevice() {
            const result = fixtures.participantsWithoutOutput()
            verify(!result.outputAvailable)
            verify(result.accepted && result.repeated && result.cleared)
            verify(result.automatic)
            verify(!result.radioAutomatic, "Speaker levelling must not modulate a radio stream")
            verify(!result.editAccepted)
            compare(result.status, "")
        }
        function test_outputFeedbackRespectsVolumeAndMute() {
            const original = audio.notificationVolume
            try {
                if (audio.outputAvailable) verify(audio.setNotificationVolume(0))
                for (const volume of [0.2, 0.6, 1, 0, -1, 2, NaN, Infinity]) {
                    for (const muted of [false, true]) {
                        for (const sessionAudio of [false, true]) {
                            const result = fixtures.previewOutput(volume, muted, sessionAudio)
                            compare(result.accepted, deviceAudioTests && audio.outputAvailable && !(muted && sessionAudio) && volume > 0 && volume <= 1)
                            verify(!result.testing, "Slider feedback does not enter microphone test mode")
                            verify(!result.capturing, "Slider feedback must not start the microphone")
                        }
                    }
                }
                if (audio.outputAvailable) {
                    compare(audio.notificationVolume, 0, "A voice/music preview does not change app sound volume")
                    verify(!fixtures.playEvent("message", false), "Regular notifications remain silent")
                }
            } finally {
                if (audio.outputAvailable) audio.setNotificationVolume(original)
            }
        }
        function test_accessibleValueUpdatesSettings() {
            const control = findChild(editor, "valueControl")
            verify(control !== null)
            control.value = 3
            compare(storedValue, 3)
        }
        function test_loadingProfileDoesNotWriteItAgain() {
            storedValue = -4
            compare(findChild(editor, "valueControl").value, -4)
            compare(writes, 0)
        }
        function test_rejectedEditRestoresAuthoritativeValue() {
            storedValue = 2
            acceptEdits = false
            findChild(editor, "valueControl").value = 6
            compare(storedValue, 2)
            compare(findChild(editor, "valueControl").value, 2)
            storedValue = -3
            compare(findChild(editor, "valueControl").value, -3)
        }
        function test_keyboardEditUpdatesSettings() {
            const control = findChild(editor, "valueControl")
            control.forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(storedValue, 1)
        }
        function test_deviceNamesRenderLiterally_data() {
            return [{tag: "ordinary", name: "Studio & USB"},
                    {tag: "markup", name: "<b>Studio</b>"},
                    {tag: "font", name: "<font size='1'>Microphone</font>"}]
        }
        function test_deviceNamesRenderLiterally(data) {
            const choice = createTemporaryObject(choiceComponent, fixture, {model: [data.name]})
            verify(choice)
            const reference = createTemporaryObject(literalText, fixture, {text: data.name, font: choice.font})
            verify(reference)
            waitForRendering(choice)
            fuzzyCompare(choice.contentItem.implicitWidth, reference.implicitWidth, 0.1)
            choice.popup.open()
            tryCompare(choice.popup, "opened", true)
            const list = choice.popup.contentItem
            list.forceLayout()
            const option = list.itemAtIndex(0)
            verify(option)
            fuzzyCompare(option.contentItem.implicitWidth, reference.implicitWidth, 0.1)
            choice.popup.close()
        }
        function test_iconAndTextDoNotOverlapInEitherDirection_data() {
            return [{tag: "LTR", rtl: false}, {tag: "RTL", rtl: true}]
        }
        function test_iconAndTextDoNotOverlapInEitherDirection(data) {
            const button = createTemporaryObject(actionComponent, fixture, {rtl: data.rtl})
            verify(button)
            waitForRendering(button)
            const icon = button.contentItem.children.find(function(item) { return item.symbol === "signal" })
            const label = button.contentItem.children.find(function(item) { return item.text === "Balanced" })
            verify(icon && label)
            if (data.rtl) verify(label.x + label.width + 4 <= icon.x)
            else verify(icon.x + icon.width + 4 <= label.x)
        }
    }
}
