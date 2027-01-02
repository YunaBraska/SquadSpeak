import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    implicitHeight: chatLayout.implicitHeight
    readonly property real composerHeight: inputStack.implicitHeight
    required property var network
    required property var voice
    property Component emptyContent: null
    property bool keepPresenceVisible: false
    property var office: ({})
    property bool officeOpen: false
    property bool musicPlaying: false
    property bool studio: false
    signal historyRequested()
    property double targetSequence: 0
    property bool requestedPage: false
    Timer { id: pulse; property double sequence: 0; interval:1500; onTriggered: root.readLatest() }
    function revealMessage(sequence) {
        targetSequence=sequence
        requestedPage=false
        historyRequested()
        restoreLayout()
    }
    function positionMessage() {
        if(!targetSequence || studio || !visible || current.historyLoading)return
        for(let i=0;i<visibleMessages.count;++i) {
            if(visibleMessages.get(i).message.sequence!==targetSequence)continue
            const row=messageRows.itemAt(i)
            if(!row)return
            history.scrollTo(row.y-6)
            pulse.sequence=targetSequence
            pulse.restart()
            targetSequence=0
            return
        }
        // Only a deliberate tap can fetch a missing page. Never poll for it.
        if(!requestedPage) {
            requestedPage=true
            if(network.loadMessage(targetSequence))return
        }
        targetSequence=0
        history.scrollTo(0)
    }
    property Item studioContainer: null
    property bool inspector: false
    property bool buildInSidebar: false
    property Item editorSlot: null
    property real toolbarInset: 0
    readonly property Studio studioView: officeView.item
    readonly property bool canShareHere: !remote && !!hostedChannel && !!screenShare && screenShare.captureAvailable
        && (sharingHere || (hostedChannel.hosting && !screenShare.active && !screenShare.watching))
    property var hostedChannel: null
    property bool radioAllowed: false
    property var screenShare: null
    readonly property bool sharingHere: screenShare && screenShare.active && screenShare.hostId === hostId
    readonly property bool canAttach: !audience && !chatContent.busy && !current.chatPending && !!current.chatReady
    property bool atHome:false
    signal joinToPlay()
    readonly property bool hasArcade: !!current.canStartArcade && arcadePicker.choices.length>0
    ArcadePicker {
        id: arcadePicker
        available: root.current.arcadeGames || []
        rules: root.network.arcadeRules
        language: root.voice.language
        onSelected: config => {
            if (root.hasArcade) root.startGame(config)
            else if (root.atHome && !homeStart.running) {
                homeStart.config = config
                homeStart.start()
                root.joinToPlay()
            }
        }
    }
    function startGame(config) {
        network.gameAction("start", Object.assign({id: "", round: 0}, config))
    }
    // A home office can already display the catalogue over its chat connection.
    // Wait for that same room to accept the player before sending the invitation.
    Timer {
        id: homeStart
        property var config
        interval: 6000
        onTriggered: config = null
    }
    onHasArcadeChanged: {
        if (!hasArcade || !homeStart.running) return
        homeStart.stop()
        if (hostId === network.ownId && network.joinedHostId === hostId)
            startGame(homeStart.config)
        homeStart.config = null
    }
    signal stationsRequested()
    signal officeChannelRequested(var request)
    signal invitationRequested(var plan)
    function openDoorLinks(plan) {
        if (officeView.item && office.manager) {
            officeView.item.doorPlan = plan
            officeView.item.tool = "links"
        }
    }
    property var passage: null
    Binding { target:audio; property:"roomVisible"; value:true; when:!!officeView.item?.active }
    Binding {
        target:audio; property:"roomTransfer"; value:true
        when:!!root.passage && !root.network.phoneRoom &&
             (root.office.portalPending===root.passage.channel || root.hostId===root.passage.channel)
    }
    // Keep the scene while the authenticated room connection changes. Only
    // ordinary interior doors retain it; jumps and calls still open a new scene.
    readonly property string walkSource: walkOffice.host || ""
    property var walkOffice: ({})
    function settlePassage() {
        if (!passage || !officeView.item || passage.channel !== office.host || !office.people?.[current.ownId]) return
        if (passage.op === "enter" && walkSource) officeView.item.finishDoorWalk()
        else officeView.item.arrive(passage.op === "jump")
        passage = null
    }
    onPassageChanged: {
        if (passage?.op === "enter" && office.host && officeView.item) {
            walkOffice = office
            officeView.item.prepareDoorWalk(passage)
        } else if (!passage) {
            if(walkSource && officeView.item)officeView.item.doorWalk=null
            walkOffice = {}
        }
        Qt.callLater(root.settlePassage)
    }
    onOfficeChanged: {
        if (!passage) return
        if (walkSource && office.host === walkSource && office.people?.[current.ownId]) walkOffice = office
        if (office.portalResult === passage?.channel &&
            ["rejected","denied","blocked","failed","cancelled","kicked"].includes(office.portalStatus)) passage = null
        Qt.callLater(root.settlePassage)
    }
    Timer {
        interval: 1800
        running: !!root.walkSource && !root.office.people?.[root.current.ownId]
        onTriggered: root.passage = null
    }
    Connections {
        target: root.network
        function onOfficeRejected() { root.passage = null }
    }

    property var channels: []
    property var accessLabel
    signal screenRequested()
    signal viewerRequested()
    property var dismissedGames: ({})
    function dismissGame(id) {
        // Retain dismissed waiting tables per host, not every past match.
        const hidden=dismissedGames[hostId]||[]
        const waiting=(current.games||[]).filter(g=>g.phase==="waiting" && (g.id===id || hidden.includes(g.id)))
        dismissedGames=Object.assign({},dismissedGames,{[hostId]:waiting.map(g=>g.id)})
    }
    readonly property var invitations: (current.games || []).filter(g => {
        if (g.phase !== "waiting") return false
        const players = g.players || []
        if (players.some(p => p.id === current.ownId)) return true
        return players.length < g.capacity && !(studio && dismissedGames[hostId]?.includes(g.id))
    })
    readonly property bool showingEmptyContent: emptyContent !== null && !!current.chatReady && !current.historyLoading
        && !(current.messages || []).length && !invitations.length && !current.hasOlderMessages && !current.hasNewerMessages && !current.chatError
    property bool showAddresses: false
    property bool animatedAvatars: true
    property double animationTime: 0
    property var memberLevel: function(id) { return 0 }
    signal memberRequested(var member, bool contextual)
    signal gameRequested(string host, string id)
    property bool active: visible
    property bool readable: active
    property Item historyActions: null
    property string readReceipt: ""
    readonly property bool remote: network.remoteMode
    readonly property var current: remote ? network.remoteView : network
    readonly property string hostId: current.chatHostId || ""
    property string audience: ""
    readonly property bool inRoom: !current.externalChat && !current.privateChat && !!hostId
    readonly property var destinations: {
        const choices = [{id:"", name:qsTranslate("Channels","Room"), icon:"chat"}]
        if (!inRoom) return choices
        const g = current.currentGame || {}
        if (g.teamVoice && g.hostId === hostId)
            choices.push({id:"team:"+g.id, name:qsTranslate("Channels","Team only"), icon:"shield"})
        for (const m of current.chatMembers || [])
            if (m.id && m.id !== current.ownId && m.available !== false && network.canPrivateChat(hostId, m.id))
                choices.push({id:m.id, name:m.name, icon:"lock"})
        return choices
    }
    readonly property var destination: destinations.find(m=>m.id===audience)
    function chooseAudience(key) {
        if (audience===key) return
        audience=key
        switchDraft(true)
        draft.forceActiveFocus()
    }
    readonly property var records: {
        const messages = studio ? [] : current.messages || []
        const first = messages.length ? messages[0].created : 0
        const last = messages.length ? messages[messages.length - 1].created : 0
        const notices = (studio ? [] : current.notices || []).filter(n => (!current.hasOlderMessages || n.created >= first)
            && (!current.hasNewerMessages || n.created <= last)).map(n => ({
                sequence: "notice:" + n.id, created: n.created, event: n.event, local: true,
                name: "", sender: "", text: ""}))
        for (const game of invitations)
            notices.push({sequence: "game:" + game.id, created: game.created, local: true, game: game.id, name: "", sender: "", text: ""})
        if (!studio && inRoom) {
            for (const row of current.scopedMessages || [])
                if ((!current.hasOlderMessages || row.created >= first) && (!current.hasNewerMessages || row.created <= last)) notices.push(row)
        }
        const rows = messages.slice()
        for (const notice of notices) {
            const index = rows.findIndex(row => row.created > notice.created)
            rows.splice(index < 0 ? rows.length : index, 0, notice)
        }
        return rows
    }
    property var drafts: ({})
    property string draftKey: ""
    property string remoteSentKey: ""
    readonly property string controllerIdentity: remote ? current.ownId || "" : ""
    property string sentDraft: ""
    property bool awaitingRemoteReceipt: false
    property string sentHost: ""
    property string attachmentHost: ""
    property string sendError: ""
    property var sentDrafts: ({})
    property bool updating: false
    property bool initialPage: true
    property var anchorSequence: 0
    property real anchorOffset: 0
    property bool followEnd: true
    property real layoutWidth: 0
    property real layoutHeight: 0
    readonly property var language: audio.language
    readonly property string translationKey: "draft:" + hostId
    readonly property var translationPreference: { language.revision; return language.channelPreferences(hostId) }
    readonly property bool translationEnabled: language.available && !remote && !!translationPreference.messages
    readonly property string translationTarget: translationEnabled ? (translationPreference.outgoing || "") : ""
    readonly property var translatedDraft: { language.revision; return language.result(translationKey) }
    readonly property bool translationReady: !draft.text.trim().length || !translationTarget.length || (translatedDraft.original === draft.text
        && translatedDraft.target === translationTarget && !!translatedDraft.text && !translatedDraft.pending)
    function translateDraft() {
        language.cancel(translationKey)
        draftTranslation.restart()
    }
    Timer {
        id: draftTranslation; interval: 400
        onTriggered: if (!root.remote && !root.language.busy && root.translationTarget.length && draft.text.trim().length)
            root.language.request(root.translationKey, draft.text, "", root.translationTarget)
    }
    onTranslationTargetChanged: translateDraft()
    Connections {
        target: root.language
        function onChanged() {
            if (!root.language.busy && root.translationTarget.length && draft.text.trim().length && !root.translatedDraft.original)
                draftTranslation.restart()
        }
    }

    function restoreLayout() {
        updating = true
        restorePosition.restart()
    }
    function readLatest() {
        if (!readable || !visible || updating || targetSequence || pulse.running || current.historyLoading || current.hasNewerMessages
            || !current.chatReady || !history.atYEnd || visibleMessages.count === 0) return
        const last = messageRows.itemAt(visibleMessages.count - 1)
        if (!last) return
        const messages = current.messages || []
        if (!messages.length) return
        const sequence = messages[messages.length - 1].sequence
        const receipt = hostId + ":" + sequence
        if (readReceipt !== receipt && network.markChatRead(hostId, sequence)) readReceipt = receipt
    }
    onReadableChanged: Qt.callLater(readLatest)

    function saveAnchor() {
        if (updating || targetSequence || pulse.running) return
        followEnd = history.atYEnd && !current.hasNewerMessages
        const item = history.messageAt(history.contentY + 1)
        anchorSequence = item ? item.message.sequence : 0
        anchorOffset = item ? history.contentY - item.y : 0
    }
    function updateHistory() {
        if (records.length === visibleMessages.count && records.every(function(record, i) {
            return JSON.stringify(record) === JSON.stringify(visibleMessages.get(i).message)
        })) return
        saveAnchor()
        updating = true
        const incoming = records
        for (let i = 0; i < incoming.length; ++i) {
            let found = -1
            for (let j = i; j < visibleMessages.count; ++j)
                if (visibleMessages.get(j).message.sequence === incoming[i].sequence) { found = j; break }
            if (found < 0) visibleMessages.insert(i, {message: incoming[i]})
            else {
                if (found !== i) visibleMessages.move(found, i, 1)
                if (JSON.stringify(visibleMessages.get(i).message) !== JSON.stringify(incoming[i]))
                    visibleMessages.setProperty(i, "message", incoming[i])
            }
        }
        if (visibleMessages.count > incoming.length)
            visibleMessages.remove(incoming.length, visibleMessages.count - incoming.length)
        restoreLayout()
    }
    Timer {
        id: restorePosition
        interval: 0
        onTriggered: {
            if (root.targetSequence) chatLayout.ensurePolished()
            messageColumn.forceLayout()
            // A pending resize must not cancel a scroll that the reader already started.
            const scrolling = history.moving || history.ScrollBar.vertical.pressed
            if (!scrolling && !root.targetSequence && (root.initialPage || root.followEnd))
                history.scrollTo(history.contentHeight - history.height)
            else if (!scrolling && root.anchorSequence !== 0) {
                for (let i = 0; i < visibleMessages.count; ++i) if (visibleMessages.get(i).message.sequence === root.anchorSequence) {
                    history.scrollTo(messageRows.itemAt(i).y + root.anchorOffset)
                    break
                }
            }
            const target = root.targetSequence
            root.positionMessage()
            if (visibleMessages.count > 0) root.initialPage = false
            root.layoutWidth = history.width; root.layoutHeight = history.height
            // Polishing the drawer can queue another layout in the same frame.
            root.updating = restorePosition.running
            if(target && !root.targetSequence) {
                root.followEnd=false
                root.anchorSequence=target
                root.anchorOffset=-6
            } else root.saveAnchor()
            root.readLatest()
        }
    }

    function page(older) {
        if (current.historyLoading || updating) return
        saveAnchor()
        followEnd = false
        if (older) network.loadOlderMessages()
        else network.loadNewerMessages()
    }
    function switchDraft(keepAudience) {
        if (keepAudience !== true) audience=""
        readReceipt = ""; targetSequence=0; pulse.stop()
        if (draftKey.length > 0) drafts[draftKey] = draft.text
        if (draftKey.length > 0) language.cancel("draft:" + draftKey.substring(draftKey.indexOf(":") + 1))
        draftKey = (remote ? "remote:" + controllerIdentity + ":" : "local:") + hostId + (audience ? ":" + audience : "")
        draft.text = drafts[draftKey] || ""
        sendError = ""
        initialPage = true; anchorSequence = 0; visibleMessages.clear()
        updateHistory()
    }
    onHostIdChanged: {
        homeStart.stop()
        arcadePicker.close()
        // Closing the chat also ends the crossing. A later join may reuse the same room ID.
        if (walkSource && hostId !== walkSource && hostId !== passage?.channel) passage = null
        switchDraft()
    }
    onControllerIdentityChanged: switchDraft()
    onRecordsChanged: updateHistory()
    onActiveChanged: if (active) restoreLayout()
    Component.onCompleted: switchDraft()

    ListModel { id: visibleMessages; dynamicRoles: true }
    FileDialog {
        id: chooseImage
        title: qsTr("Choose a chat image")
        nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp)")]
        onAccepted: { root.attachmentHost = root.hostId; chatContent.prepareFile(selectedFile) }
    }
    Loader {
        id: officeView
        parent: root.studioContainer
        anchors.fill: parent
        active: root.officeOpen || !!root.walkSource
        visible: active
        onLoaded: Qt.callLater(root.settlePassage)
        sourceComponent: Studio {
            inspector: root.inspector
            buildInSidebar: root.buildInSidebar
            editorSlot: root.editorSlot
            historyVisible:root.readable; toolbarInset:root.toolbarInset
            voice:root.voice
            soundOutput:audio; cuesEnabled:root.voice.eventSounds
            network:root.network; office:root.walkSource && !root.office.people?.[root.current.ownId]?root.walkOffice:root.office; share:root.screenShare
            memberLevel:root.memberLevel
            showAddresses:root.showAddresses
            animatedAvatars:root.animatedAvatars
            portraitTime:root.animationTime
            musicPlaying:root.musicPlaying
            onMessageRequested:sequence=>root.revealMessage(sequence)
            members:(root.current.joined ? root.current.participants : root.current.chatMembers) || []
            accessLabel:root.accessLabel;channels:root.channels
            onInvitationRequested:plan=>root.invitationRequested(plan)
            onChannelRequested:request=>root.officeChannelRequested(request)
            onRadioRequested:root.stationsRequested()
            canShare:root.canShareHere
            onScreenRequested:if(root.canShareHere)root.screenRequested()
            onViewerRequested:root.viewerRequested()
            onMemberRequested:(member,contextual)=>root.memberRequested(member,contextual)
            canOpenArcade:(root.hasArcade || root.atHome) && root.canAttach
            onArcadeRequested:game=>{
                if(!canOpenArcade)return
                if(game && arcadePicker.choices.includes(game))arcadePicker.invite(game)
                else arcadePicker.open()
            }
        }
    }
    ColumnLayout {
        id: chatLayout
        anchors.fill: parent
        spacing: 6
        Loader {
            readonly property real availableHeight: Math.max(0, chatLayout.height - inputStack.implicitHeight - chatLayout.spacing * 2)
            readonly property real presenceHeight: Math.min(220, availableHeight * 0.4)
            Layout.fillWidth: true; Layout.fillHeight: root.records.length === 0
            Layout.preferredHeight: root.records.length ? presenceHeight : -1
            // Keep the live presentation above chat, with enough space for a
            // complete participant row and a usable history on short screens.
            active: root.keepPresenceVisible
                ? root.active && root.emptyContent !== null && !!root.current.chatReady && !root.current.historyLoading
                    && (root.records.length ? presenceHeight >= 92 : availableHeight >= 92)
                    && (chatLayout.height >= 280 || !attachment.visible)
                : root.showingEmptyContent && (chatLayout.height >= 280 || !attachment.visible)
            visible: active
            sourceComponent: root.emptyContent
        }
        Flickable {
            id: history
            objectName: "chatHistory"
            visible: !root.showingEmptyContent || root.records.length > 0
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 16
            clip: true
            contentWidth: width
            contentHeight: messageColumn.height
            flickableDirection: Flickable.VerticalFlick
            property alias rows: messageRows
            readonly property bool compact: height < 300
            function scrollTo(y) {
                cancelFlick()
                contentY = Math.max(0, Math.min(y, contentHeight - height))
            }
            function messageAt(y) {
                for (let i = 0; i < messageRows.count; ++i) {
                    const row = messageRows.itemAt(i)
                    if (row.y + row.height > y) return row
                }
                return null
            }
            ScrollBar.vertical: ScrollBar {
                objectName: "chatHistoryScrollBar"
            }
            WheelHandler {
                target: null
                blocking: false
                onWheel: function(event) {
                    if (root.studio) { event.accepted = false; return }
                    const delta = event.angleDelta.y || event.pixelDelta.y
                    if (delta > 0 && history.atYBeginning && root.current.hasOlderMessages) root.page(true)
                    else if (delta < 0 && history.atYEnd && root.current.hasNewerMessages) root.page(false)
                    event.accepted = false
                }
            }
            onWidthChanged: root.restoreLayout()
            onHeightChanged: root.restoreLayout()
            onContentHeightChanged: root.restoreLayout()
            onContentYChanged: {
                // Relayout can temporarily clamp a selected row to the bottom.
                // Only a deliberate scroll takes over from the message highlight.
                if (moving || ScrollBar.vertical.pressed) pulse.stop()
                if (width === root.layoutWidth && height === root.layoutHeight) root.saveAnchor()
                Qt.callLater(root.readLatest)
                if (root.studio || !moving || root.updating || root.current.historyLoading) return
                if (atYBeginning && root.current.hasOlderMessages) root.page(true)
                else if (atYEnd && root.current.hasNewerMessages) root.page(false)
            }
            Column {
                id: messageColumn
                width: history.width
                spacing: history.compact ? 7 : 14
                // The protocol bounds this window to 160 messages / 512 KiB.
                // Lay it out exactly so scrolling never changes estimated height.
                Item {
                    visible: !root.studio
                    width: parent.width; height: root.current.hasOlderMessages || root.current.historyLoading ? 32 : 8
                    ActionButton {
                        anchors.centerIn: parent
                        objectName: "loadOlderMessages"
                        text: root.current.historyLoading ? qsTr("Loading...") : qsTr("Earlier messages")
                        flat: true; font.pixelSize: Theme.fontSize(11)
                        visible: !!root.current.hasOlderMessages || !!root.current.historyLoading
                        enabled: !root.current.historyLoading
                        onClicked: root.page(true)
                    }
                }
                Repeater {
                    id: messageRows
                    model: visibleMessages
                    delegate: Item {
                        id: messageRow
                        LayoutMirroring.enabled: false
                        LayoutMirroring.childrenInherit: true
                        required property var message
                        readonly property bool localNotice: !!message.local && !message.scope
                        readonly property bool systemMessage: !!message.event
                        readonly property var member: systemMessage ? (root.current.chatBot || {}) : (root.current.chatMembers || []).find(function(m) { return m.id === message.sender })
                            || ({id: message.sender, name: message.name, avatarId: message.avatarId || message.avatar, provider: message.provider || ""})
                        readonly property string translationKey: root.hostId + ":" + message.sequence
                        readonly property var translated: { root.language.revision; return root.language.result(translationKey) }
                        readonly property bool wantsTranslation: root.translationEnabled && !systemMessage && !message.game && !own
                        readonly property bool hasTranslation: wantsTranslation && translated.original === message.text && translated.target === root.translationPreference.incomingTarget && !!translated.text && !translated.pending
                        property bool showOriginal: false
                        Timer {
                            id: incomingTranslation; interval: 50
                            running: messageRow.inViewport && messageRow.wantsTranslation && !messageRow.translated.original && !root.language.busy
                            onTriggered: root.language.request(messageRow.translationKey, messageRow.message.text,
                                "", root.translationPreference.incomingTarget)
                        }
                        readonly property bool own: !systemMessage && message.sender === root.current.ownId
                        objectName: "messageRow_" + message.sequence
                        width: messageColumn.width - 8
                        height: messageBody.implicitHeight + 2 * messageBody.y
                        readonly property bool inViewport: root.active && !root.studio && y + height >= history.contentY
                            && y <= history.contentY + history.height
                        Rectangle {
                            anchors.fill: messageBody; anchors.margins: -6
                            color: messageRow.own ? Qt.tint(root.palette.alternateBase,Qt.rgba(root.palette.highlight.r,root.palette.highlight.g,root.palette.highlight.b,.11)) : "transparent"; radius: Theme.controlRadius
                            border.width: pulse.running && pulse.sequence===messageRow.message.sequence ? 2 : 0
                            border.color:root.palette.highlight
                        }
                        RowLayout {
                            id: messageBody
                            objectName: "messageBody_" + messageRow.message.sequence
                            x: messageRow.own ? messageRow.width - width - 6 : 6
                            y: history.compact && messageRow.localNotice && !root.studio ? 0 : 6
                            width: messageRow.width * (messageRow.message.game ? 1 : 0.88) - 12
                            layoutDirection: messageRow.own ? Qt.RightToLeft : Qt.LeftToRight
                            spacing: 8
                            Loader {
                                Layout.preferredWidth: 44; Layout.preferredHeight: 44; Layout.alignment: Qt.AlignTop
                                visible: !messageRow.localNotice
                                active: visible && messageRow.inViewport
                                sourceComponent: VoiceAvatar {
                                    objectName: "messageAvatar_" + messageRow.message.sender
                                    systemMessage: messageRow.systemMessage
                                    provider: messageRow.own ? "" : (messageRow.member.provider || "")
                                    online: systemMessage || !root.current.chatPresenceKnown || (root.current.chatOnlineIds || []).includes(messageRow.message.sender)
                                    avatar: messageRow.message.avatarId || messageRow.message.avatar || "mossling"; name: messageRow.message.name
                                    readonly property var member: messageRow.member
                                    identity: messageRow.message.sender; animationTime: root.animationTime
                                    available: member.available !== false; muted: !!member.muted; deafened: !!member.deafened; sleeping: !!member.sleeping
                                    level: root.memberLevel(identity)
                                    circular: true; animated: root.animatedAvatars
                                    activeFocusOnTab: !systemMessage
                                    Accessible.role: systemMessage ? Accessible.Graphic : Accessible.Button
                                    Accessible.onPressAction: if (!systemMessage) root.memberRequested(member, false)
                                    Keys.onReturnPressed: if (!systemMessage) root.memberRequested(member, false)
                                    Keys.onSpacePressed: if (!systemMessage) root.memberRequested(member, false)
                                    MouseArea {
                                        anchors.fill: parent; enabled: !messageRow.systemMessage; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: mouse => root.memberRequested(messageRow.member, mouse.button === Qt.RightButton)
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                RowLayout {
                                    visible: !messageRow.localNotice
                                    Layout.fillWidth: true
                                    Label {
                                        text: messageRow.message.scope === "whisper" ? "🔒  " + (messageRow.own ? "→ " + messageRow.message.contact : messageRow.message.name)
                                            : messageRow.message.name
                                        color: messageRow.message.scope ? root.palette.highlight : root.palette.windowText
                                        textFormat: Text.PlainText; elide: Text.ElideRight; font.weight: Font.DemiBold; Layout.fillWidth: true; horizontalAlignment: messageRow.own ? Text.AlignRight : Text.AlignLeft
                                        MouseArea {
                                            anchors.fill: parent; enabled: !messageRow.systemMessage; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            onClicked: mouse => root.memberRequested(messageRow.member, mouse.button === Qt.RightButton)
                                        }
                                    }
                                    Label {
                                        readonly property bool team: messageRow.message.scope === "team"
                                        objectName: team ? "teamMessageRecipient" : ""
                                        text: (team ? qsTranslate("Channels","Team only") + " · " : "")
                                            + Qt.formatDateTime(new Date(messageRow.message.created), "hh:mm")
                                        color: team ? root.palette.highlight : root.palette.placeholderText
                                        font.pixelSize: Theme.fontSize(team ? 12 : 11)
                                    }
                                }
                                ActionButton {
                                    objectName: "translationOriginal_" + messageRow.message.sequence
                                    Layout.alignment: Qt.AlignRight
                                    visible: messageRow.hasTranslation || (messageRow.wantsTranslation && !!messageRow.translated.error)
                                    text: messageRow.hasTranslation ? qsTranslate("LocalLanguage", "Original text") : messageRow.translated.needsPreparation ? qsTranslate("LocalLanguage", "Prepare languages") : messageRow.translated.error
                                    glyph: messageRow.hasTranslation ? "translate" : "down"; iconOnly: true; flat: true; implicitHeight: 26
                                    onClicked: {
                                        if (messageRow.hasTranslation) messageRow.showOriginal = !messageRow.showOriginal
                                        else if (messageRow.translated.needsPreparation) root.language.prepareTranslation(messageRow.translationKey)
                                        else root.language.openSettings()
                                    }
                                }
                                Loader {
                                    Layout.fillWidth: true
                                    active: !!messageRow.message.game
                                    visible: active
                                    sourceComponent: GameCard {
                                        objectName: "gameCard_" + messageRow.message.game
                                        overlay: root.studio
                                        folded: !participant && !!root.dismissedGames[root.hostId]?.includes(game.id)
                                        inlineActions: history.compact || folded
                                        game: (root.current.games || []).find(g => g.id === messageRow.message.game) || ({})
                                        identity: root.current.ownId || ""
                                        canJoin: root.current.canJoinGame ?? !!root.current.canStartGame
                                        onActionRequested: (action, selection) => { root.sendError = root.network.gameAction(action, selection) ? "" : qsTranslate("GamePane", "Finish your current game first.") }
                                        onOpenRequested: root.gameRequested(root.hostId, game.id)
                                        onDismissRequested: root.dismissGame(game.id)
                                    }
                                }
                                TextEdit {
                                    id: messageText
                                    visible: !messageRow.message.game
                                    objectName: "messageText_" + messageRow.message.sequence
                                    Layout.fillWidth: true
                                    readonly property var presentation: {
                                        Qt.uiLanguage // Reformat after the translation catalog changes.
                                        if (messageRow.systemMessage) {
                                            const event = messageRow.message.event
                                            if (event.kind !== "announcement") return {plain: true, content: chatContent.plainText(messageRow.message)}
                                        }
                                        root.network.imageRevision
                                        const image = messageRow.message.image
                                        return {plain: false, content: chatContent.format(messageRow.hasTranslation ? messageRow.translated.text : messageRow.message.text, image ? {
                                            "hash": image.hash,
                                            // Keep image geometry without retaining offscreen decoded images.
                                            "source": (messageRow.inViewport && root.network.imageSource(image.hash))
                                                || "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=",
                                            "width": image.width, "height": image.height, "displayWidth": width
                                        } : {}, root.palette.highlight, root.palette.window.hslLightness<.5 ? root.palette.base : Theme.codeBackground, font)}
                                    }
                                    onPresentationChanged: {
                                        // Set the parser before assigning content when a row changes format.
                                        textFormat = presentation.plain ? TextEdit.PlainText : TextEdit.RichText
                                        text = presentation.content
                                    }
                                    readOnly: true; selectByMouse: mouseSelection.active; selectByKeyboard: true; wrapMode: TextEdit.Wrap
                                    // A mouse drag selects text. Touch starts with no selection grab so the list can scroll.
                                    PointHandler { id: mouseSelection; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
                                    color: messageRow.systemMessage ? root.palette.placeholderText : root.palette.windowText; font.pixelSize: Theme.fontSize(messageRow.systemMessage ? 12 : 14)
                                    function requestAttachment() {
                                        if (messageRow.inViewport && messageRow.message.image)
                                            root.network.requestImage(messageRow.message.image.hash)
                                    }
                                    Timer { interval: 0; running: true; onTriggered: messageText.requestAttachment() }
                                    Connections { target: messageRow; function onInViewportChanged() { messageText.requestAttachment() } }
                                    onLinkActivated: function(link) { chatContent.openLink(link) }
                                }
                                TextEdit {
                                    objectName: "originalText_" + messageRow.message.sequence
                                    Layout.fillWidth: true
                                    visible: messageRow.showOriginal && messageRow.hasTranslation
                                    text: chatContent.plainText(messageRow.message); textFormat: TextEdit.PlainText
                                    readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                                    color: root.palette.placeholderText; font.pixelSize: Theme.fontSize(12)
                                }
                            }
                        }
                    }
                }
            }
            Label {
                anchors.centerIn: parent
                width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                visible: !root.showingEmptyContent && messageRows.count === 0 && !root.current.chatError
                text: root.current.historyLoading ? qsTr("Loading...") : root.current.chatReady ? qsTr("Start the conversation.") : qsTr("Chat opens after access is approved.")
                color: root.palette.placeholderText
            }
        }
        ActionButton {
            objectName: "latestMessages"
            // The scroll position controls this button. Reserving a layout row for
            // it would change the viewport that determines its own visibility.
            parent: root.historyActions || root
            anchors.left: root.historyActions ? undefined : parent.left
            anchors.leftMargin: 2
            anchors.bottom: root.historyActions ? undefined : parent.bottom
            anchors.bottomMargin: root.height - history.y - history.height + 4
            visible: root.readable && history.visible && !root.studio &&
                     (root.current.hasNewerMessages || history.contentY+history.height+1<history.contentHeight)
            text: qsTr("Latest messages"); glyph: "down"; iconOnly: true
            primary: !root.historyActions; flat: !primary
            implicitWidth: Theme.touchTarget; implicitHeight: Theme.touchTarget
            Layout.minimumHeight: Theme.touchTarget
            Layout.minimumWidth: Theme.touchTarget
            enabled: !root.current.historyLoading
            onClicked: {
                pulse.stop()
                root.initialPage = true
                if (root.current.hasNewerMessages) root.network.refreshChat()
                else root.restoreLayout()
            }
        }
    }
    ColumnLayout {
        id: inputStack
        visible: !root.studio
        parent: chatLayout
        Layout.fillWidth: true
        spacing: 6
        RowLayout {
            id: attachment
            visible: !root.remote && (chatContent.busy || chatContent.hasImage) && root.attachmentHost === root.hostId
            Layout.fillWidth: true
            Glyph { symbol: "image"; color: root.palette.placeholderText }
            Label { text: chatContent.busy ? qsTr("Loading image...") : qsTr("Image attached"); elide: Text.ElideRight; Layout.fillWidth: true; color: root.palette.placeholderText }
            ActionButton { text: qsTr("Remove image"); destructive: true; glyph: "close"; iconOnly: true; flat: true; enabled: !chatContent.busy && !root.current.chatPending; onClicked: chatContent.clearImage() }
        }
        Label {
            Layout.fillWidth: true
            visible: (!root.remote && root.network.chatError.length > 0) || chatContent.error.length > 0 || root.sendError.length > 0
            text: root.sendError || chatContent.error || (root.remote ? root.network.controlStatus : root.network.chatError)
            onTextChanged: if (this.text && root.readable && !root.studio)
                Accessible.announce(this.text, Accessible.AnnouncementPoliteness.Polite)
            textFormat: Text.PlainText; wrapMode: Text.Wrap; color: root.palette.window.hslLightness<.5 ? "#ffacac" : Theme.danger; maximumLineCount: 2
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.translationTarget.length > 0 && draft.text.trim().length > 0
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: Theme.fontSize(12); color: root.palette.placeholderText
                    text: root.translatedDraft.text ? chatContent.plainText({text: root.translatedDraft.text})
                        : root.translatedDraft.error || qsTranslate("ChatPanel", "Loading...")
                    textFormat: Text.PlainText; maximumLineCount: 3; elide: Text.ElideRight
                }
                ActionButton {
                    text: root.language.preparing ? qsTranslate("Channels", "Cancel") : qsTranslate("LocalLanguage", "Prepare languages"); glyph: root.language.preparing ? "close" : "down"; iconOnly: true; flat: true
                    visible: !!root.translatedDraft.needsPreparation
                    onClicked: root.language.preparing ? root.language.cancelPreparation() : root.language.prepareTranslation(root.translationKey)
                }
            }
        }
        Rectangle {
            id: composerArea
            Layout.fillWidth: true
            implicitHeight: composer.implicitHeight + 8
            color: root.palette.button; radius: Theme.panelRadius; border.width: draft.activeFocus ? 1 : 0; border.color: root.palette.highlight
            RowLayout {
                id: composer
                anchors.fill: parent; anchors.margins: 4; spacing: 2
                ActionButton {
                    objectName: "chatAdd"
                    text: qsTr("Add"); glyph: "plus"; iconOnly: true; flat: true; visible: !root.current.externalChat && (!root.remote || !!root.current.canStartGame)
                    enabled: (!root.remote && !!root.hostedChannel) || root.canAttach
                    Layout.alignment: Qt.AlignBottom
                    onClicked: attachmentMenu.open()
                    Menu {
                        popupType: Popup.Item
                        background: Rectangle { implicitWidth: 240; implicitHeight: 40; radius: Theme.controlRadius; color: root.palette.alternateBase; border.color: root.palette.mid }
                        id: attachmentMenu
                        palette: root.palette
                        objectName: "chatAddMenu"
                        x: 0; y: -height
                        margins: 8
                        MenuAction {
                            objectName: "browseStations"
                            text: qsTranslate("Channels", "Browse stations"); glyph: "music"
                            visible: root.radioAllowed
                            onTriggered: root.stationsRequested()
                        }
                        MenuAction {
                            objectName: "shareScreen"
                            text: root.sharingHere ? qsTranslate("Channels", "Stop sharing") : qsTranslate("Channels", "Share screen")
                            glyph: root.sharingHere ? "stop" : "screen"
                            destructive: root.sharingHere
                            visible: !root.remote && !!root.hostedChannel && !!root.screenShare && root.screenShare.captureAvailable
                            enabled: root.canShareHere
                            onTriggered: root.screenRequested()
                        }
                        MenuAction {
                            objectName: "screenAudioWhileSharing"
                            text: root.screenShare && root.screenShare.computerAudio ? qsTranslate("Channels", "Computer audio") : qsTranslate("Channels", "App audio")
                            glyph: "speaker"; checkable: true
                            visible: !root.remote && !!root.hostedChannel && root.sharingHere && root.screenShare.audioAvailable
                            checked: root.screenShare && root.screenShare.audioEnabled
                            onTriggered: root.screenShare.setAudioEnabled(checked)
                        }
                        MenuAction { objectName: "chooseChatImage"; glyph: "image"; visible: !root.remote; enabled: root.canAttach; text: qsTr("Choose image..."); onTriggered: chooseImage.open() }
                        MenuAction { objectName: "pasteChatImage"; glyph: "paste"; visible: !root.remote; enabled: root.canAttach; text: qsTr("Paste image"); onTriggered: { root.attachmentHost = root.hostId; chatContent.pasteImage() } }
                    }
                }
                ActionButton {
                    id: recipient
                    objectName: "chatAudience"
                    visible: !!root.audience || root.destinations.length > 1
                    enabled: !chatContent.hasImage && !chatContent.busy && !root.current.chatPending
                    Layout.alignment: Qt.AlignBottom
                    Layout.maximumWidth: root.width * .32
                    implicitWidth: root.audience ? 116 : 36
                    implicitHeight: 40
                    text: root.destination?.name || "×"
                    glyph: root.destination?.icon || "lock"
                    primary: !!root.audience
                    flat: !primary
                    iconOnly: !primary
                    onClicked: recipients.open()
                    Popup {
                        id: recipients
                        popupType: Popup.Item
                        objectName: "chatRecipients"
                        parent: Overlay.overlay
                        width: Math.min(parent.width-16, 300)
                        height: Math.min(parent.height*.56, list.contentHeight+16)
                        x: Math.max(8,Math.min(parent.width-width-8,recipient.mapToItem(parent,0,0).x))
                        y: Math.max(8, recipient.mapToItem(parent,0,0).y-height-6)
                        padding:8
                        palette: root.palette
                        background: Rectangle { color:root.palette.alternateBase; border.color:root.palette.mid;radius:Theme.panelRadius }
                        contentItem: ListView {
                            id:list
                            clip:true
                            model:root.destinations
                            ScrollBar.vertical: ScrollBar {}
                            delegate: ActionButton {
                                required property var modelData
                                required property int index
                                objectName:"chatTarget_"+index
                                width:list.width
                                height:42
                                text:modelData.name
                                glyph:modelData.icon
                                primary:modelData.id===root.audience
                                flat:!primary
                                horizontalAlignment:Text.AlignLeft
                                onClicked:{ recipients.close();root.chooseAudience(modelData.id) }
                            }
                        }
                    }
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(88, Math.max(36, draft.contentHeight + 12))
                    TextArea {
                        id: draft
                        objectName: "chatDraft"
                        onTextChanged: root.translateDraft()
                        placeholderText: qsTr("Message...")
                        Accessible.name: qsTr("Chat message. Markdown supported. Shift+Enter for a new line.")
                        wrapMode: TextEdit.Wrap; selectByMouse: true
                        color: root.palette.windowText; placeholderTextColor: root.palette.placeholderText
                        background: Item {}
                        enabled: !root.current.chatPending && !chatContent.busy && !root.awaitingRemoteReceipt
                        Keys.onPressed: function(event) {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                event.accepted = true
                                if (send.enabled) send.clicked()
                            }
                        }
                    }
                }
                ActionButton {
                    id: send
                    objectName: "sendChat"
                    text: root.current.chatPending ? qsTr("Waiting for delivery") : qsTr("Send")
                    glyph: "send"; iconOnly: true; primary: true
                    Layout.alignment: Qt.AlignBottom
                    enabled: (!root.audience || (!!root.destination && !chatContent.hasImage)) && !!root.current.chatReady && !root.current.privateBlocked && !root.current.chatPending && !chatContent.busy && !root.awaitingRemoteReceipt
                        && (draft.text.trim().length > 0 || (chatContent.hasImage && root.attachmentHost === root.hostId))
                        && (!chatContent.hasImage || root.attachmentHost === root.hostId || root.remote) && root.translationReady
                    onClicked: {
                        if (root.audience) {
                            const ok=root.network.sendScopedChat(root.audience,root.translationTarget.length ? root.translatedDraft.text : draft.text)
                            root.sendError=ok?"":qsTr("Message could not be sent. Check the connection and text length.")
                            if (ok) { draft.clear(); root.initialPage=true }
                            return
                        }
                        root.sentDraft = draft.text; root.sentHost = root.hostId
                        root.sentDrafts[root.draftKey] = draft.text
                        root.sendError = ""
                        if (root.remote) {
                            root.remoteSentKey = root.draftKey
                            root.awaitingRemoteReceipt = root.network.remoteAction("chat", {text: draft.text})
                            if (!root.awaitingRemoteReceipt) root.sendError = qsTr("Message could not be sent. Check the connection and text length.")
                        } else if (root.current.externalChat) root.network.sendChat(root.translationTarget.length && draft.text.trim().length ? root.translatedDraft.text : draft.text)
                        else chatContent.prepareMessage(root.translationTarget.length && draft.text.trim().length ? root.translatedDraft.text : draft.text)
                    }
                }
            }
        }
    }
    Connections {
        target: root.network
        function onChatChanged() { if(root.targetSequence && !root.current.historyLoading)root.restoreLayout() }
        function onRemoteChatFailed(error) { root.awaitingRemoteReceipt = false; root.sendError = error }
        function onRemoteChatSent(text) {
            root.awaitingRemoteReceipt = false
            const key = root.remoteSentKey
            if (root.draftKey === key) root.initialPage = true
            if (root.draftKey === key && draft.text === root.sentDrafts[key]) draft.clear()
            else if (root.drafts[key] === root.sentDrafts[key]) root.drafts[key] = ""
        }
        function onRemoteChanged() {
            if (root.awaitingRemoteReceipt && !root.network.remoteAllowed) {
                root.awaitingRemoteReceipt = false
                root.sendError = qsTr("Remote permission changed. Check delivery on the target device.")
            }
        }
        function onControlChanged() {
            if (root.awaitingRemoteReceipt && !root.network.controlConnected) {
                root.awaitingRemoteReceipt = false
                root.sendError = qsTr("Connection lost. Check the chat before sending this draft again.")
            }
        }
        function onChatSent(text, hostId) {
            if (root.remote) return
            const key = "local:" + hostId
            if (root.draftKey === key) root.initialPage = true
            if (root.draftKey === key && draft.text === root.sentDrafts[key]) draft.clear()
            else if (root.drafts[key] === root.sentDrafts[key]) root.drafts[key] = ""
            if (root.attachmentHost === hostId) chatContent.clearImage()
        }
    }
    Connections {
        target: chatContent
        function onMessagePrepared(markdown, image) {
            if (root.sentHost !== root.hostId || !root.current.chatReady) {
                root.sendError = qsTr("Room changed. Check the draft before sending.")
                return
            }
            root.network.sendChat(markdown, image)
        }
    }
}
