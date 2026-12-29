import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtMultimedia
import QtQuick.Dialogs
import "AvatarAtlas.js" as Atlas
import "StudioArt.js" as RoomArt
import "ArcadeScenery.js" as Scenery
import "ArcadeInfo.js" as ArcadeInfo

PanelWindow {
    id: root
    property var language: audio.language
    property var notificationSettings: typeof desktopNotifications !== "undefined" ? desktopNotifications : null
    property bool gameSelected: false
    readonly property bool splitChat: chatExpanded && (studioSelected || (gameSelected && !!gamePane.game.id))
    color: scenePalette.window
    // Outside a game, inherit live window colours. Assigning the window
    // palette to each nested panel leaves copied roles behind on theme changes.
    readonly property var gamePalette: gamePane.visible && gamePane.game.id ? gamePane.palette : undefined
    readonly property Palette scenePalette: gamePalette || root.palette
    property string panel: ""
    readonly property bool sidebarHosts: panel === "hosts"
    readonly property bool panelOpen: splitChat && !!panel && (!details || discover.inOffice)
    // At 568 px the board keeps 320 px beside the chat and its 12 px gap.
    // This temporary split never changes the saved desktop panel preference.
    readonly property bool compactColumns: !wideLayout && gamePane.visible && splitChat && panel==="chat" &&
                                           !sceneDetails && panes.width>=568 && panes.height<490
    readonly property bool docked: compactColumns || (wideLayout && (office.host ? !!office.pinned : pinForSession))
    // Opening another chat detaches the room snapshot. Keep only the panel geometry.
    onOfficeChanged: if (office.host) {
        pinForSession = !!office.pinned
        sidebarWidth = office.sidebar || 280
    }
    readonly property bool sceneDetails: splitChat && !!details && !discover.inOffice
    readonly property bool building: splitChat && studioSelected && !!chat.studioView?.editingRoom
    readonly property bool buildLeft: building && (wideLayout || (panes.width>=620 && panes.height<490))
    onBuildingChanged: if (building) panel = ""
    property bool pinForSession: true
    property real sidebarWidth: 280
    property real drawerFraction: .39
    function openPanel(target) {
        if (target && sceneDetails) details.close()
        if (target && building) chat.studioView.tool = ""
        if (target !== "hosts") searchOpen = false
        // Size once on open. Incoming invitations must never move a chat being read.
        drawer.showInvitation = target==="chat" && chat.invitations.length>0
        panel = target
        if (!panel && gamePane.visible) gamePane.forceActiveFocus()
    }
    onSplitChatChanged: if (!splitChat) panel = ""
    Shortcut {
        sequence: "Escape"
        enabled: root.active && root.panelOpen && !root.searchOpen && !settings.visible && !root.details
        onActivated: root.openPanel("")
    }
    function officeLayout(values) {
        if (!network.officeAction(inspectedHost, Object.assign({op:"view"}, values)))
            showNotice(qsTr("Room unavailable"))
    }
    signal quitConfirmed()
    function confirmQuit() {
        gamePane.confirmDeparture(function() { root.quitConfirmed() }, null, network.currentGame, network.ownId)
    }
    readonly property var currentGame: current.currentGame || ({})
    readonly property bool inGameVoice: !!activeHost && currentGame.hostId === activeHost && !!currentGame.connected
        && ["preparing", "playing", "duel"].includes(currentGame.phase)
    readonly property bool teamVoice: inGameVoice && currentGame.teamVoice === true
    readonly property string voiceScope: !inGameVoice ? "" : teamVoice ? qsTr("Team only") : qsTr("Whole room")
    readonly property var teamSpeakers: {
        if (!teamVoice) return null
        const players = currentGame.players
        const team = players.find(p => p.id === current.ownId)?.team
        return new Set(players.filter(p => p.team === team).map(p => p.id))
    }
    onCurrentGameChanged: {
        const game = currentGame
        if (game.id && (game.id !== gamePane.gameId || gamePane.identity !== (current.ownId || network.ownId)) && ["waiting", "preparing", "playing", "duel"].includes(game.phase)) {
            gamePane.openGame(game.hostId, game.id)
        }
    }
    Connections {
        target: root.network
        function onExternalJoinConfirmationRequested() {
            gamePane.confirmDeparture(function() { root.network.confirmExternalJoin(true) },
                                        function() { root.network.confirmExternalJoin(false) })
        }
    }
    component DetailText: TextArea {
        readOnly: true; selectByMouse: true
        textFormat: TextEdit.PlainText; wrapMode: Text.WrapAnywhere
        Layout.fillWidth: true; padding: 0
        color: Theme.text; selectionColor: Theme.accent; selectedTextColor: Theme.accentText
        background: null
    }
    component RoomRow: StudioButton {
        id:row
        Layout.fillWidth:true;Layout.minimumWidth:48
        quiet:true;picked:checked;padding:8
        implicitHeight:Math.max(48,contentItem.implicitHeight+12)
        contentItem:RowLayout {
            spacing:10
            Rectangle {
                implicitWidth:32;implicitHeight:32;radius:10
                color:Qt.alpha(Theme.accent,0.14)
                Glyph {anchors.centerIn:parent;symbol:row.glyph;color:Theme.accent}
            }
            Label {
                Layout.fillWidth:true;Layout.minimumWidth:0
                text:row.text;textFormat:Text.PlainText
                wrapMode:Text.Wrap;color:Theme.text
            }
            Glyph {
                visible:row.glyph!=="receiver";symbol:"down";color:Theme.muted
                rotation:row.checked?180:row.mirrored?90:-90
            }
        }
    }
    component Invitation:ColumnLayout {
        id:invite
        required property var details
        Layout.fillWidth:true;spacing:3
        Label {
            text:invite.details.link ? qsTr("Invitation") : (invite.details["public"]?qsTr("Public"):"LAN")+" · "+(invite.details.protocol||"")
            font.pixelSize:Theme.fontSize(12);color:Theme.muted
        }
        RowLayout {
            Layout.fillWidth:true;spacing:6
            TextArea {
                id:code
                objectName:"inviteCode"
                text:invite.details.code||""
                font.family:Qt.platform.os==="osx"?"Menlo":"monospace"
                Layout.fillWidth:true;Layout.minimumWidth:32;readOnly:true;selectByMouse:true
                wrapMode:TextEdit.WrapAnywhere
                color:Theme.accent;font.pixelSize:Theme.fontSize(12)
                Accessible.name:qsTr("Invitation")
                background:Rectangle {radius:Theme.smallRadius;color:Theme.input}
                onTextChanged:cursorPosition=0
            }
            ActionButton {
                objectName:"copyInvite"
                text:qsTr("Copy address");glyph:"copy";iconOnly:true;flat:true
                enabled:!!code.text
                onClicked:{code.selectAll();code.copy();code.deselect();code.cursorPosition=0}
            }
        }
    }
    component UnreadDot: Rectangle {
        implicitWidth: 7; implicitHeight: 7
        radius: width / 2; color: Theme.accent
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Unread messages")
    }
    component DetailPane: Page {
        id: pane
        parent: detailArea
        anchors.fill: parent
        readonly property bool opened: root.details === pane
        property var returnFocus: null
        visible: opened
        padding: 12
        signal shown()
        signal closed()
        function open() {
            if (opened) return
            if (root.building) chat.studioView.tool = ""
            returnFocus = root.activeFocusItem
            root.details = pane
        }
        function close() {
            if (!opened) return
            root.details = null
            if (returnFocus && returnFocus.visible) returnFocus.forceActiveFocus(Qt.OtherFocusReason)
            else if (voiceConnection.visible) voiceConnection.forceActiveFocus(Qt.OtherFocusReason)
            else root.contentItem.forceActiveFocus(Qt.OtherFocusReason)
        }
        onOpenedChanged: {
            if (opened) { forceActiveFocus(Qt.OtherFocusReason); shown() }
            else closed()
        }
        Keys.onEscapePressed: close()
        header: RowLayout {
            spacing: 8
            Label { color: Theme.text; text: pane.title; textFormat: Text.PlainText; font.pixelSize: Theme.fontSize(16); font.weight: Font.DemiBold; Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.leftMargin: 12; elide: Text.ElideRight }
            ActionButton { objectName: "closeDetails"; text: pane===settings ? qsTr("Done") : qsTr("Close"); glyph: "close"; iconOnly: true; flat: true; onClicked: pane.close() }
        }
        background: Rectangle { color: Theme.surface; radius: root.sceneDetails ? 0 : Theme.panelRadius }
    }
    component MemberSummary: RowLayout {
        id: summary
        required property string hostId
        required property var members
        property bool compact: false
        readonly property bool active: hostId === root.activeHost
        spacing: 4
        Row {
            objectName: summary.visible ? "memberSummary_" + summary.hostId : ""
            visible: summary.members.length > 0 && !summary.compact
            spacing: -5
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Show all %1 members").arg(summary.members.length)
            Accessible.onPressAction: root.toggleMembers(summary.hostId)
            Keys.onReturnPressed: root.toggleMembers(summary.hostId)
            Keys.onSpacePressed: root.toggleMembers(summary.hostId)
            Repeater {
                model: summary.visible && !summary.compact ? summary.members.slice(0, 3) : []
                VoiceAvatar {
                    id: memberAvatar
                    required property var modelData
                    width: 36; height: 36; circular: true
                    avatar: modelData.avatarId || modelData.avatar || "mossling"; name: modelData.name; music: !!modelData.music; provider: modelData.provider || ""
                    available: modelData.available; muted: modelData.muted; deafened: !!modelData.deafened; sleeping: !!modelData.sleeping
                    identity: modelData.id; animationTime: root.avatarTime
                    objectName: "channelAvatar_" + summary.hostId + "_" + modelData.id
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.onPressAction: root.memberOptions(modelData, summary.hostId)
                    Keys.onReturnPressed: root.memberOptions(modelData, summary.hostId)
                    Keys.onSpacePressed: root.memberOptions(modelData, summary.hostId)
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: mouse => root.memberOptions(modelData, summary.hostId, mouse.button === Qt.RightButton) }
                    animated: root.animateAvatars && summary.visible
                    level: summary.active ? root.memberLevel(modelData.id) : 0
                    TextToolTip { objectName: "memberTooltip"; parent: memberAvatar; text: memberAvatar.name; visible: avatarHover.hovered }
                    HoverHandler { id: avatarHover }
                }
            }
        }
        ActionButton {
            objectName: summary.visible ? "showMembers_" + summary.hostId : ""
            visible: summary.members.length > (summary.compact ? 0 : 3)
            text: summary.compact ? summary.members.length.toString() : "+" + (summary.members.length - 3)
            glyph: summary.compact ? "person" : ""
            flat: true
            Accessible.name: qsTr("Show all %1 members").arg(summary.members.length)
            onClicked: root.toggleMembers(summary.hostId)
        }
    }
    component MemberTile: Item {
        id: tile
        required property var member
        required property string hostId
        property bool inGame: false
        property bool inLounge: false
        readonly property real nameWidth: memberName.implicitWidth
        property bool stacked: false
        property real portraitSize: 44
        property bool animate: true
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: portrait.Accessible.name
        Accessible.onPressAction: root.memberOptions(member, hostId)
        Keys.onReturnPressed: root.memberOptions(member, hostId)
        Keys.onSpacePressed: root.memberOptions(member, hostId)
        Rectangle { anchors.fill: parent; visible: tile.activeFocus; color: "transparent"; radius: Theme.controlRadius; border.color: Theme.accent }
        GridLayout {
            anchors.centerIn: parent; width: parent.width - 8
            columns: tile.stacked ? 1 : 2; rowSpacing: 3; columnSpacing: 5
            VoiceAvatar {
                id: portrait
                objectName: "participantAvatar"
                Layout.preferredWidth: tile.portraitSize; Layout.preferredHeight: tile.portraitSize
                Layout.alignment: Qt.AlignHCenter
                circular: true
                avatar: tile.member.avatarId || tile.member.avatar || "mossling"; name: tile.member.name; music: !!tile.member.music; provider: tile.member.provider || ""
                available: tile.member.available; muted: tile.member.muted; deafened: !!tile.member.deafened; sleeping: !!tile.member.sleeping
                identity: tile.member.id; animationTime: root.avatarTime
                animated: root.animateAvatars && tile.visible && tile.animate
                level: tile.hostId === root.activeHost ? root.memberLevel(tile.member.id) : 0
            }
            Label {
                id: memberName
                objectName: "memberName"
                text: tile.member.name; textFormat: Text.PlainText
                Layout.fillWidth: true; Layout.minimumWidth: 0
                elide: Text.ElideRight; horizontalAlignment: tile.stacked ? Text.AlignHCenter : Text.AlignLeft
                font.pixelSize: Theme.fontSize(12); font.weight: portrait.speaking ? Font.DemiBold : Font.Normal
                color: tile.inLounge ? "#ffffff" : tile.inGame ? "#ffffff" : portrait.speaking ? Theme.accent : Theme.text
                background: Rectangle {
                    visible: tile.inLounge
                    x:tile.stacked ? (memberName.width-width)/2 : 0; y:-2
                    width:Math.min(memberName.width+4,memberName.contentWidth+18)
                    height:memberName.height+4;radius:height/2
                    color:portrait.speaking ? "#1c6059" : "#e61a2336"
                }
            }
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: mouse => root.memberOptions(tile.member, tile.hostId, mouse.button === Qt.RightButton) }
        ActionButton {
            anchors.right: parent.right; anchors.top: parent.top
            text: qsTranslate("LocalLanguage", "Original text"); glyph: "chat"; iconOnly: true; flat: true
            visible: { if (tile.inGame) return false; root.language.revision; const info = root.language.member(tile.member.id); return !!info.transcript || !!info.status }
            onClicked: { root.selectedMember = tile.member; originalTranscript.open() }
        }
        TextToolTip { objectName: "memberTooltip"; parent: tile; text: tile.member.name; visible: memberName.truncated && memberHover.hovered }
        HoverHandler { id: memberHover }
    }
    component MemberGrid: GridView {
        id: grid
        property string hostId: ""
        property bool gallery: false
        property bool lounge: false
        readonly property int galleryColumns: Math.max(1, Math.min(count, Math.floor(width / (lounge && count <= 4 ? 144 : 116))))
        readonly property bool singleLoungeRow: lounge && count <= galleryColumns
        readonly property int loungeRows: singleLoungeRow ? 1 : Math.max(1, Math.floor(height / Math.max(92, Theme.fontSize(18) + 64)))
        readonly property bool stackedPortraits: gallery && (lounge ? cellHeight >= Math.max(76, Theme.fontSize(18) + 60) : height >= 102)
        clip: true
        cellWidth: gallery ? (lounge ? Math.floor(width / galleryColumns) : width / galleryColumns) : width < 350 ? width : width / 2
        cellHeight: gallery ? (lounge ? Math.floor(height / loungeRows) : count === 1 ? height : Math.min(height, 88 + Theme.fontSize(18))) : Math.max(54, Theme.fontSize(32) + 16)
        cacheBuffer: 0
        ScrollBar.vertical: ScrollBar {
            objectName: "memberGridScrollBar"
            policy: grid.singleLoungeRow ? ScrollBar.AlwaysOff : grid.contentHeight > grid.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
        }
        delegate: MemberTile {
            required property var modelData
            width: grid.cellWidth; height: grid.cellHeight
            objectName: "member_" + modelData.id
            member: modelData; hostId: grid.hostId
            stacked: grid.stackedPortraits
            inLounge: grid.lounge
            portraitSize: grid.gallery ? Math.max(0, Math.min(grid.singleLoungeRow ? 132 : grid.count === 1 ? 144 : 72,
                Math.max(24, grid.cellHeight - Theme.fontSize(18) - 12), grid.cellHeight - 8, grid.cellWidth - 8)) : 44
            animate: y + height >= grid.contentY && y <= grid.contentY + grid.height
        }
    }
    DetailPane {
        id: memberList
        objectName: "membersDialog"
        property string hostId: ""
        readonly property var entry: root.channelList.find(function(c) { return c.id === hostId }) || ({})
        title: (entry.name || "") + " (" + (entry.members || []).length + ")"
        onShown: allMembers.positionViewAtBeginning()
        contentItem: MemberGrid {
            id: allMembers
            objectName: "allMembers"
            hostId: memberList.hostId
            model: memberList.visible ? memberList.entry.members || [] : []
        }
    }
    property var voice: session
    readonly property bool showAddresses: voice.showAddresses
    onShowAddressesChanged: {
        if(showAddresses)return
        channelInfo.reveal=false
        requestInfo.revealedFor=""
        phone.reveal=false
        discover.manualAddress=false
        if(phone.manual) {
            const code=phone.target.code||""
            phone.manual=false
            invitation.text=code
        }
    }
    readonly property bool animateAvatars: voice.avatarAnimation === "on"
        || (voice.avatarAnimation === "system" && !Theme.reducedMotion)
    property var supporter: typeof supporterLicense !== "undefined" ? supporterLicense : null
    readonly property var donationLinks: supporter !== null && supporter.donationLinks !== undefined
        ? supporter.donationLinks : []
    property var updates: typeof appUpdates !== "undefined" ? appUpdates : null
    component AvatarShelf: PathView {
        id: avatarShelf
        Layout.fillWidth: true; Layout.preferredHeight: 98 + Theme.fontSize(22)
        clip: true; dragMargin: height
        model: root.voice.supporterEnabled ? root.voice.avatars : root.voice.avatars.slice(0, 10)
        pathItemCount: Math.ceil(width / 100) + 1
        // Relayout can interrupt a keyboard step with the previous offset.
        onPathItemCountChanged: if (visible) Qt.callLater(alignCurrent)
        function alignCurrent() {
            if (visible && !moving && currentIndex >= 0 && count) positionViewAtIndex(currentIndex, PathView.Center)
        }
        cacheItemCount: 2
        preferredHighlightBegin: 0.5; preferredHighlightEnd: 0.5
        snapMode: PathView.SnapToItem; highlightMoveDuration: Theme.reducedMotion ? 0 : 120
        activeFocusOnTab: true
        Keys.onLeftPressed: decrementCurrentIndex()
        Keys.onRightPressed: incrementCurrentIndex()
        path: Path {
            startX: avatarShelf.width / 2 - avatarShelf.pathItemCount * 50; startY: 55
            PathLine { x: avatarShelf.width / 2 + avatarShelf.pathItemCount * 50; y: 55 }
        }
        MouseArea {
            anchors.fill: parent; acceptedButtons: Qt.NoButton
            property real pending: 0
            onWheel: event => {
                const pixels = event.pixelDelta.x || event.pixelDelta.y
                pending += pixels ? pixels / 100 : (event.angleDelta.x || event.angleDelta.y) / 120
                const steps = Math.trunc(pending)
                if (steps) avatarShelf.currentIndex = (avatarShelf.currentIndex - steps % avatarShelf.count + avatarShelf.count) % avatarShelf.count
                pending -= steps
                event.accepted = true
            }
        }
        delegate: Item {
            required property string modelData
            required property int index
            objectName: "avatarPreview_" + modelData
            width: 96; height: 88 + Theme.fontSize(22)
            readonly property string label: modelData.split("-").map(function(word) { return word.charAt(0).toUpperCase() + word.slice(1) }).join(" ")
            VoiceAvatar { anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter; width: 88; height: 88; avatar: modelData; muted: false; animated: false; online: true; Accessible.ignored: true }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 88; height: 88; color: "transparent"; radius: Theme.panelRadius; border.color: (avatarShelf.activeFocus && index === avatarShelf.currentIndex) ? Theme.accent : "transparent"; border.width: 2 }
            Label { id: avatarChoiceName; anchors.bottom: parent.bottom; width: parent.width; text: parent.label; font.pixelSize: Theme.fontSize(11); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight }
            Accessible.role: Accessible.Graphic
            Accessible.name: label
            Accessible.description: qsTranslate("VoiceSession", "This avatar requires Supporter.")
            ToolTip.visible: avatarChoiceName.truncated && portraitHover.hovered
            ToolTip.text: label
            ToolTip.delay: 1000
            HoverHandler { id: portraitHover }
        }
    }
    property var screen: typeof screenShare !== "undefined" ? screenShare : null
    property var network: channel
    readonly property bool remote: network.remoteMode
    readonly property var current: remote ? network.remoteView : network
    readonly property var channelList: remote ? (current.channels || []) : network.savedChannels
    readonly property var privateChatList: remote ? (current.privateChats || []) : (network.privateChats || [])
    readonly property var members: current.participants || []
    readonly property var chatMembers: current.chatMembers || []
    readonly property string inspectedHost: current.chatHostId || ""
    property bool chatExpanded: true
    property bool touchControls: Qt.platform.os === "ios" || Qt.platform.os === "android"
    PointHandler { parent: root.contentItem; acceptedDevices: PointerDevice.TouchScreen; onActiveChanged: if (active) root.touchControls = true }
    readonly property bool mobileKeyboard: (Qt.platform.os === "android" || Qt.platform.os === "ios") && Qt.inputMethod.visible
    readonly property bool compactInput: mobileKeyboard && height < 360
    readonly property bool wideLayout: width >= 840
    readonly property bool splitDetails: width >= 1100
    property Item details: null
    onRemoteChanged: {
        if (details) details.close()
        noticeTimer.stop()
        notice = ""; lastNotice = ""
    }
    readonly property var inspectedChannel: channelList.find(c => c.id === inspectedHost) || privateChatList.find(c => c.id === inspectedHost) || ({})
    readonly property var voiceChannel: channelList.find(c => c.id === activeHost) || ({})
    property double avatarTime: Date.now()
    Timer { interval: root.animateAvatars ? Atlas.frameInterval() : 80; running: Theme.windowPresented(root.visibility); repeat: true; onTriggered: root.avatarTime = Date.now() }
    readonly property bool showChat: chatExpanded && (inspectedHost.length > 0 || (gameSelected && !!gamePane.game.id))
    property var roomSnapshot: network.office
    readonly property var office: {
        // The channel publishes an office only for the current participant
        // or the local owner. Voice changes must not destroy the room.
        const snapshot=roomSnapshot
        return snapshot?.host===inspectedHost ? snapshot : {}
    }
    readonly property bool hasStudio: (!!office.people?.[current.ownId] || !!chat.walkSource) && !gamePane.game.id
    readonly property bool studioSelected: hasStudio
    readonly property bool atHome: !remote && !activeHost && studioSelected && inspectedHost===network.ownId
    readonly property bool viewingVoice: !!current.joined && inspectedHost === activeHost
    readonly property bool externalVoice: viewingVoice && (voiceChannel.protocol === "teamspeak" || voiceChannel.protocol === "mumble")
    readonly property Component participantContent: viewingVoice && !splitChat && !inspectedChannel.private
        ? (externalVoice ? (!compactInput && members.length > 0 ? externalLoungeContent : null) : voiceRoster) : null
    onInspectedHostChanged: {
        if (channelInfo?.quickRoom) channelInfo.clearInvitation()
        if (radioBrowser?.opened && !radioBrowser.managing && inspectedHost !== selectedHost) radioBrowser.close()
        if (studioSelected) panel = ""
        if (inspectedHost && inspectedHost===gamePane.hostId && gamePane.game.id) gameSelected=true
        chatExpanded = true
        Qt.callLater(root.updateChannelRows)
    }
    readonly property string activeHost: current.joinedHostId || ""
    readonly property bool micMuted: remote ? !!current.muted : voice.muted
    readonly property bool outputMuted: remote ? !!current.deafened : voice.deafened
    property int settingsPage: 0
    property int aboutIndex: -1
    readonly property var aboutLines: [qsTr("Small app. Large conversations."),
        qsTr("The mute button has saved friendships."), qsTr("Good company. Fewer decibels."),
        qsTr("Less noise. More conversation.")]
    function pickAboutSentence() {
        aboutIndex = aboutIndex < 0 ? Math.floor(Math.random() * aboutLines.length)
            : (aboutIndex + 1 + Math.floor(Math.random() * (aboutLines.length - 1))) % aboutLines.length
    }
    property string selectedHost: ""
    property bool searchOpen: false
    onSearchOpenChanged: {
        if (searchOpen) { if (splitChat) openPanel("hosts"); else if (!wideLayout) chatExpanded = false; Qt.callLater(channelSearch.forceActiveFocus) }
        else channelSearch.text = ""
    }
    Shortcut { sequences: [StandardKey.Find]; enabled: root.active && !settings.visible; onActivated: root.searchOpen = true }
    property var privateFolderExpanded: ({})
    property var expandedHosts: ({})
    readonly property var selectedOwner: { const revision = network.ownedChannels; return remote ? null : network.ownChannel(selectedHost) }
    readonly property var inspectedOwner: { const revision = network.ownedChannels; return remote ? null : network.ownChannel(inspectedHost) }
    readonly property var chatRadio: { const revision = network.ownedChannels; return inspectedOwner ? radio.forChannel(inspectedHost) : null }
    readonly property var managedHost: selectedOwner || network
    readonly property var memberHost: { const revision = network.ownedChannels; return remote ? null : network.ownChannel(selectedMemberHost) }
    readonly property bool delegatedModeration: !memberHost && !!network.roomManagement(selectedMemberHost).members?.some(
        p=>p.id===selectedMember.id && p.online && !p.owner && !p.admin)
    readonly property bool canModerateMember: !selectedMember.music && selectedMember.id !== current.ownId
        && (delegatedModeration || (memberHost ? memberHost.hostClients : []).some(function(p) { return p.id === root.selectedMember.id }))
    readonly property bool canGrantMemberControl: !remote && !selectedMember.music && selectedMember.id !== network.ownId
        && ((!!memberHost && canModerateMember) || network.controllers.some(function(p) { return p.id === root.selectedMember.id }))
    readonly property bool canStopMemberRadio: radio.enabled && !remote && !!selectedMember.music && !!memberHost
    readonly property var hostRadio: { const revision = network.ownedChannels; return selectedOwner ? radio.forChannel(selectedHost) : radio }
    property string inspectedRequestHost: ""
    function changeRemoteAccess(id) {
        const previous=network.controllers.some(p=>p.id===id && p.remote)
        return network.setRemotePermission(id,!previous) ? "" : network.controlStatus
    }
    function decideRequest(id, hostId, allow) {
        if (!network.requests.some(r=>r.id===id && r.hostId===hostId)) return false
        return network.manageRoom(hostId,allow?"approve":"deny",id)
    }

    function inspectJoin(id,host) {
        inspectedRequestId=id;inspectedRequestHost=host
        requestInfo.open()
    }
    property string inspectedRequestId: ""
    readonly property var incomingRequest: root.network.requests.length > 0 ? root.network.requests[0] : ({})
    property string stationId: ""
    readonly property string radioStateText: !root.hostRadio ? "" : root.hostRadio.state === "playing" ? qsTr("Playing: %1").arg(root.hostRadio.stationName)
        : root.hostRadio.state === "reconnecting" ? qsTr("Reconnecting: %1").arg(root.hostRadio.stationName)
        : root.hostRadio.state === "unavailable" ? qsTr("Waiting for your room") : qsTr("Connecting: %1").arg(root.hostRadio.stationName)
    property string lastNotice: ""
    property string notice: ""
    property var selectedMember: ({})
    property string selectedMemberHost: ""
    function endpoint(entry) {
        const address = entry.address || ""
        return entry.port ? (address.includes(":") ? "[" + address + "]" : address) + ":" + entry.port : address
    }
    function privateHostId(entry) {
        const deviceId = entry.deviceId
        const channel = channelList.find(function(item) { return !item.private && (item.deviceId || item.id) === deviceId })
        return channel ? channel.id : deviceId
    }
    function privateChatsForHost(hostId) {
        return privateChatList.filter(function(entry) { return privateHostId(entry) === hostId || entry.deviceId === hostId })
    }
    function privateDeviceForHost(hostId) {
        const host = channelList.find(function(entry) { return entry.id === hostId || entry.deviceId === hostId })
        return host ? (host.deviceId || host.id) : hostId
    }
    function toggleHost(id) {
        const next = Object.assign({}, expandedHosts)
        if (next[id]) delete next[id]
        else next[id] = true
        expandedHosts = next
        updateChannelRows()
    }
    function privateFolderIsExpanded(id) { return privateFolderExpanded[id] !== false }
    function togglePrivateFolder(id) {
        const next = Object.assign({}, privateFolderExpanded)
        next[id] = !privateFolderIsExpanded(id)
        privateFolderExpanded = next
        updateChannelRows()
    }
    function openPrivate(entry) {
        if (details) details.close()
        const hostId = privateHostId(entry)
        const opened = root.network.openPrivateChat(hostId, entry.peerId)
        if (opened) {
            chatExpanded = true
            if (splitChat) openPanel("chat")
        }
        return opened
    }
    function openPrivateForMember() {
        if (!selectedMember.id || !network.canPrivateChat(selectedMemberHost, selectedMember.id)) {
            showNotice(qsTr("Private messages are unavailable for this contact."))
            return false
        }
        requestInfo.close()
        const opened = network.openPrivateChat(selectedMemberHost, selectedMember.id)
        if (opened) chatExpanded = true
        return opened
    }
    ListModel { id: channelRows; dynamicRoles: true }
    function orderedChannels(entries) {
        if (!entries.some(function(c) { return c.protocol === "teamspeak" || c.protocol === "mumble" }))
            return entries.slice().sort(function(a, b) { return a.name.localeCompare(b.name) || a.id.localeCompare(b.id) })
        const result = [], seen = new Set(), ids = new Set(entries.map(function(c) { return c.id }))
        function appendSiblings(parent, depth) {
            const siblings = entries.filter(function(c) { return parent ? c.parent === parent : !ids.has(c.parent) })
            const mumble = siblings.length && siblings[0].protocol === "mumble"
            if (mumble) siblings.sort(function(a, b) { return (Number(a.order) - Number(b.order)) || a.name.localeCompare(b.name) || a.id.localeCompare(b.id) })
            let previous = "0"
            while (siblings.length) {
                let index = mumble ? 0 : siblings.findIndex(function(c) { return c.order === previous })
                if (index < 0) index = 0
                const entry = siblings.splice(index, 1)[0]
                if (seen.has(entry.id)) continue
                seen.add(entry.id)
                result.push(Object.assign({}, entry, {depth: Math.min(depth, 8)}))
                previous = entry.providerChannel
                if (depth < 64) appendSiblings(entry.id, depth + 1)
            }
        }
        appendSiblings("", 0)
        for (const entry of entries) if (!seen.has(entry.id)) result.push(entry)
        return result
    }
    function updateChannelRows() {
        const groups = new Map(), names = new Map()
        const query = channelSearch.text.trim().toLowerCase()
        const livePrivateChats = []
        for (const entry of channelList) {
            if (entry.private) {
                if (entry.hasMessages || entry.id === inspectedHost) livePrivateChats.push(entry)
                continue
            }
            names.set(entry.name, (names.get(entry.name) || 0) + 1)
            const key = entry.deviceId || entry.id
            const named = !!entry.ownerName
            const label = entry.ownerName || (entry.owned ? qsTr("This device") : entry.name || qsTr("Room"))
            if (!groups.has(key)) groups.set(key, {key: key, label: label, protocol: entry.protocol || "squadspeak", named: named, owned: false, channels: [], privateChats: []})
            const group = groups.get(key)
            if ((named && !group.named) || (named === group.named && label.localeCompare(group.label) < 0)) {
                group.label = label
                group.named = named
            }
            group.owned = group.owned || !!entry.owned
            group.channels.push(entry)
        }
        const activePrivateId = inspectedHost
        if (current.privateChat && activePrivateId) {
            const active = privateChatList.find(function(entry) { return entry.id === activePrivateId })
            if (active && !livePrivateChats.some(function(entry) { return entry.id === activePrivateId }))
                livePrivateChats.push(active)
        }
        for (const entry of livePrivateChats) {
            const key = entry.deviceId
            if (!key) continue
            const label = entry.ownerName || entry.name || key
            if (!groups.has(key)) groups.set(key, {key: key, label: label, protocol: entry.protocol || "squadspeak", named: !!entry.ownerName, channels: [], privateChats: []})
            const group = groups.get(key)
            if (entry.ownerName && (!group.named || label.localeCompare(group.label) < 0)) {
                group.label = label; group.named = true
            }
            group.privateChats.push(entry)
        }
        const retained = {}
        for (const key of Object.keys(expandedHosts)) if (groups.has(key)) retained[key] = true
        expandedHosts = retained
        const ordered = []
        const disconnected = function(group) {
            return !group.owned && !group.channels.some(entry => entry.reachable || entry.online || entry.hosting)
                && !group.privateChats.some(entry => entry.online)
        }
        const sortedGroups = Array.from(groups.values()).sort(function(a, b) {
            return Number(!!b.owned) - Number(!!a.owned) || Number(disconnected(a)) - Number(disconnected(b))
                || a.label.localeCompare(b.label) || a.key.localeCompare(b.key)
        })
        let disconnectedSectionShown = false
        for (const group of sortedGroups) {
            const groupDisconnected = disconnected(group)
            const privateUnread = group.privateChats.some(function(entry) { return !!entry.unread })
            const groupUnread = privateUnread || group.channels.some(function(entry) { return !!entry.unread })
            const grouped = group.channels.length !== 1
                || (group.protocol === "teamspeak" && group.channels[0].providerChannel === "0")
            const groupExpanded = !grouped || !!query || !!expandedHosts[group.key]
            if (query && !group.label.toLowerCase().includes(query)) {
                const matches = new Set()
                for (const entry of group.channels) {
                    if (!entry.name.toLowerCase().includes(query) && !endpoint(entry).toLowerCase().includes(query)) continue
                    let ancestor = entry
                    while (ancestor && !matches.has(ancestor.id)) {
                        matches.add(ancestor.id)
                        ancestor = group.channels.find(function(item) { return item.id === ancestor.parent })
                    }
                }
                group.privateChats = group.privateChats.filter(function(entry) { return (entry.name || "").toLowerCase().includes(query) })
                group.channels = group.channels.filter(function(entry) { return matches.has(entry.id) || (!grouped && group.privateChats.length > 0) })
            }
            const entries = orderedChannels(group.channels)
            group.privateChats.sort(function(a, b) {
                return (a.name || "").localeCompare(b.name || "") || a.id.localeCompare(b.id)
            })
            if (group.privateChats.length > 0) {
                entries.push({id: "private-folder:" + group.key, name: qsTr("Messages"), privateFolder: true, hostId: group.key, unread: privateUnread})
                if (query || privateFolderIsExpanded(group.key)) for (const entry of group.privateChats)
                    entries.push(Object.assign({}, entry, {id: entry.id, private: true, hostId: privateHostId(entry)}))
            }
            // Retain the first row's heading while releasing collapsed contents.
            for (const [index, entry] of (groupExpanded ? entries : entries.slice(0, 1)).entries()) {
                ordered.push({channelData: entry, groupLabel: grouped && index === 0 ? group.label : "", groupId: group.key, groupOwner: group.label, grouped: grouped || !!entry.privateFolder || !!entry.private, ambiguous: !grouped && names.get(entry.name) > 1,
                    groupProtocol: group.protocol, groupUnread: groupUnread, groupExpanded: groupExpanded,
                    groupDisconnected: groupDisconnected, disconnectedSection: groupDisconnected && !disconnectedSectionShown})
                if (groupDisconnected) disconnectedSectionShown = true
            }
        }
        for (let i = channelRows.count - 1; i >= 0; --i) {
            const row = channelRows.get(i).channelData
            if (!ordered.some(function(entry) { return entry.channelData.id === row.id })) channelRows.remove(i)
        }
        for (let i = 0; i < ordered.length; ++i) {
            let found = -1
            for (let j = i; j < channelRows.count; ++j) if (channelRows.get(j).channelData.id === ordered[i].channelData.id) { found = j; break }
            if (found < 0) channelRows.insert(i, ordered[i])
            else {
                if (found !== i) channelRows.move(found, i, 1)
                channelRows.set(i, ordered[i])
            }
        }
    }
    onChannelListChanged: {
        updateChannelRows()
        if ((channelInfo.opened || radioBrowser.opened) && !channelList.some(c => c.id === selectedHost)) details.close()
    }
    Connections { target: root.network; function onHostsChanged() { root.updateChannelRows() } }
    Component.onCompleted: updateChannelRows()
    Binding { target: Theme; property: "motionMode"; value: session.motionMode }
    Binding { target: Theme; property: "mode"; value: session.theme }
    Binding { target: Theme; property: "paletteName"; value: session.palette }
    Binding { target: Theme; property: "textScale"; value: session.textScale / 100 }
    signal previewRequested(bool enabled)
    readonly property bool audioSettingsOpen: visible && settings.visible && settingsPage >= 1 && settingsPage <= 2
    function syncAudioSettings() {
        const active = audioSettingsOpen
        const preview = active && settingsPage === 1
        if (!preview) audio.stop()
        previewRequested(preview)
    }
    onAudioSettingsOpenChanged: syncAudioSettings()
    onSettingsPageChanged: {
        if (settings.visible) audio.stop()
        if (settings.visible && settingsPage === 3) pickAboutSentence()
        syncAudioSettings()
    }
    onClosing: { if (details) details.close(); settings.close(); searchOpen = false }
    width: 460
    height: 560
    minimumWidth: 360
    minimumHeight: 360
    visible: false
    title: "SquadSpeak"
    component RadioTransport: RowLayout {
        id: transport
        property var player: null
        property bool compact: false
        property bool browser: false
        Layout.fillWidth: !compact
        spacing: compact ? 4 : 0
        Label {
            objectName: transport.browser ? "radioStreamStatus" : ""
            visible: !transport.compact
            Layout.fillWidth: true; Layout.minimumWidth: 0
            text: transport.player ? root.radioStateText : qsTr("Radio")
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }
        Repeater {
            model: [
                ["previous", qsTr("Previous station"), -1, "previousStation", "previousRadioStation"],
                ["stop", qsTr("Stop"), 0, "stopChatStation", "stopCurrentStation"],
                ["next", qsTr("Next station"), 1, "nextStation", "nextRadioStation"]
            ]
            StationAction {
                required property var modelData
                objectName: transport.compact ? modelData[3] : transport.browser ? modelData[4] : ""
                implicitWidth: transport.compact ? 36 : Theme.touchTarget
                implicitHeight: implicitWidth
                glyph: modelData[0]; text: modelData[1]
                onClicked: {
                    const player = transport.player, step = modelData[2]
                    if (player) {
                        const ok = step ? player.playAdjacent(step) : player.stop()
                        if (!ok && player.error) root.showNotice(player.error)
                    } else if (!transport.compact && !root.network.manageRoom(root.selectedHost,"radio",String(step))) {
                        root.showNotice(qsTr("Room unavailable"))
                    }
                }
            }
        }
    }
    function canControlRadio(id) {
        if (!radio.enabled) return false
        const revision = network.ownedChannels
        return !!id && ((!remote && !!network.ownChannel(id)) || (id===office.host && !!office.radio) || !!network.roomManagement(id).radio)
    }
    function showStations(id, fromStudio = false) {
        if (!radio.enabled || (!canControlRadio(id) && !(fromStudio && studioSelected && id === inspectedHost))) return false
        selectedHost = id
        radioBrowser.open()
        return true
    }
    function joinHost(id) {
        if (!network.ready) return false
        if (id === activeHost) return openHostChat(id)
        const entry = channelList.find(function(host) { return host.id === id })
        if (!entry) {
            const privateEntry = privateChatList.find(function(chat) { return chat.id === id })
            if (privateEntry) return openPrivate(privateEntry)
        }
        if (entry && entry.private) return openPrivate(entry)
        if (entry && ["pending", "password", "connecting"].includes(entry.access)) return openHostChat(id)
        // External joins already request confirmation in the channel service.
        if (!remote && (entry?.protocol === "teamspeak" || entry?.protocol === "mumble")) return network.joinSaved(id)
        gamePane.confirmDeparture(function() {
            if (root.remote) root.network.remoteAction("join", {hostId: id}); else root.network.joinSaved(id)
        }, null, root.currentGame, root.current.ownId)
        return true
    }
    function leaveHost() {
        if (!remote && activeHost===network.ownId) return
        gamePane.confirmDeparture(function() {
            const left = root.remote ? root.network.remoteAction("leave", {}) : root.network.leave()
            if (left) {
                root.gameSelected = false
                if (!root.remote && root.network.hosting && root.openHostChat(root.network.ownId))
                    root.openPanel("")
                else root.showChannelList()
            }
        })
        return true
    }
    function openSettings(page) {
        if (root.remote) return
        settingsPage = page
        settings.open()
    }
    function closeSettings() { settings.close() }
    function controlDevice(id) {
        gamePane.confirmDeparture(function() {
            if (!root.network.chooseRemoteOffer(id)) {
                if (remoteTargets.visible) remoteTargets.error = root.network.controlStatus
                else root.showNotice(root.network.controlStatus)
                return
            }
            remoteTargets.close(); settings.close()
        }, null, network.currentGame, network.ownId)
        return true
    }

    function showNotice(text) {
        if (text === lastNotice) return
        lastNotice = text; notice = text; noticeTimer.restart()
    }
    Timer { id: noticeTimer; interval: 4000; onTriggered: root.notice = "" }
    function openHostChat(id) {
        if (!network.ready) return false
        if (details) details.close()
        const privateEntry = privateChatList.find(function(chat) { return chat.id === id })
        if (privateEntry) return openPrivate(privateEntry)
        chatExpanded = true
        if (id===gamePane.hostId && gamePane.game.id) gameSelected=true
        const opened = remote ? network.remoteAction("openChat", {hostId: id}) : network.openSavedChat(id)
        if (opened && splitChat) openPanel("chat")
        return opened
    }
    function showChannelList() {
        if (details) details.close()
        chatExpanded = false
        Qt.callLater(function() {
            // The second turn has a visible compact list. Resolve its current
            // row then, because search or network updates can replace delegates.
            Qt.callLater(function() {
                if (!root.visible || root.showChat || root.details || root.searchOpen) return
                for (let i = 0; i < channelRepeater.count; ++i) {
                    const entry = channelRepeater.itemAt(i)
                    if (entry && (entry.channelData.id === root.inspectedHost
                        || (!entry.groupExpanded && entry.groupId === (root.inspectedChannel.deviceId || root.inspectedHost)))) {
                        entry.focusChannel()
                        return
                    }
                }
            })
        })
    }
    function openInvitation(url) {
        if (remote || typeof url!=="string" || url.length>600 ||
            !/^(?:squadspeak:\/\/join\/|https:\/\/yunabraska\.github\.io\/SquadSpeak\/join\/)#sq:[A-Za-z0-9_-]{27,470}(?:\.[0-9a-f]{64})?$/.test(url)) return
        if(details) details.close()
        discover.linkOffice=false
        discover.manualAddress=false
        directAddress.text=url.replace("squadspeak://join/","https://yunabraska.github.io/SquadSpeak/join/")
        discover.open()
    }
    function showChannelInfo(id, toggle, access="") {
        if (toggle && details === channelInfo && selectedHost === id) { channelInfo.close(); return }
        if (details) details.close()
        selectedHost = id
        channelInfo.accessFilter=access
        channelInfo.open()
    }
    function channelLabel(entry) {
        const name = entry.name || ""
        return entry.protocol === "teamspeak" ? name.replace(/^\[[*clr]?spacer[^\]]*\]/i, "").replace(/^[_-]{3,}$/, "─") : name
    }
    readonly property var voiceLevels: remote ? network.remoteLevels : Object.assign({}, audio.playbackLevels, {[network.ownId]: audio.transmitLevel})
    property var speakers: []
    property var speakerExpiry: ({})
    property double nextSpeakerExpiry: 0
    onTeamSpeakersChanged: updateSpeakers(false)
    onVoiceLevelsChanged: updateSpeakers(false)
    onMembersChanged: updateSpeakers(true)
    onActiveHostChanged: { speakerExpiry = ({}); updateSpeakers(true) }
    onVisibleChanged: updateSpeakers(true)
    onAvatarTimeChanged: if (nextSpeakerExpiry > 0 && avatarTime >= nextSpeakerExpiry) updateSpeakers(false)
    function updateSpeakers(refreshMembers) {
        const expiry = ({})
        const next = []
        let deadline = 0
        // Drop the public speaker hold at launch, even if a final audio block is still playing.
        if (visible && current.joined) for (const member of members) {
            if (!member.available || member.muted || member.music || (teamSpeakers && !teamSpeakers.has(member.id))) continue
            const level = voiceLevels[member.id] || 0
            const previous = speakerExpiry[member.id] || 0
            const until = isFinite(level) && level > 0.001 ? Infinity : previous === Infinity ? avatarTime + Atlas.speechHold : previous
            if (until <= avatarTime || (until !== Infinity && avatarTime < until - Atlas.speechHold)) continue
            expiry[member.id] = until
            if (until !== Infinity) deadline = deadline > 0 ? Math.min(deadline, until) : until
            next.push(member)
        }
        speakerExpiry = expiry
        nextSpeakerExpiry = deadline
        if (refreshMembers || speakers.length !== next.length || speakers.some((member, i) => member.id !== next[i].id)) speakers = next
    }
    function memberLevel(id) { return voiceLevels[id] || 0 }
    function toggleMembers(id) { memberList.hostId = id; memberList.open() }
    function memberOptions(member, host, contextual) {
        selectedMember = member; selectedMemberHost = host; inspectedRequestId = ""
        memberList.close()
        if (contextual) memberMenu.popup()
        else requestInfo.open()
    }
    function accessLabel(value) {
        switch (value) {
        case "pending": return qsTr("Pending")
        case "password": return qsTr("Password")
        case "denied": case "rejected": return qsTr("Rejected")
        case "full": return qsTr("Full")
        case "kicked": return qsTr("Kicked")
        case "blocked": return qsTr("Blocked")
        case "connecting": return qsTr("Connecting")
        case "busy": case "error": return qsTr("Unavailable")
        default: return ""
        }
    }

    DetailPane {
        id: privateMessages
        objectName: "privateMessagesDialog"
        title: qsTr("Messages")
        property string hostId: ""
        property string hostDeviceId: ""
        readonly property var entries: root.privateChatsForHost(hostId)
        readonly property bool managesLifetime: !root.remote && hostDeviceId.length > 0 && hostDeviceId === (root.network.ownId || "")
        readonly property var lifetimeDays: session.supporterEnabled ? [1, 7, 30, 90, 180, 360] : [1, 7, 30]
        contentItem: ScrollView {
            id: privateMessagesScroll
            clip: true; contentWidth: availableWidth
            ColumnLayout {
                width: privateMessagesScroll.availableWidth
                spacing: 6
                Repeater {
                    model: privateMessages.entries
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: modelData.name || modelData.peerId || ""
                            textFormat: Text.PlainText; elide: Text.ElideRight
                        }
                        Label {
                            text: modelData.blocked ? qsTr("Blocked") : modelData.peerOnline ? qsTr("Online") : qsTr("Offline")
                            color: modelData.blocked ? Theme.danger : Theme.muted; font.pixelSize: Theme.fontSize(11)
                        }
                        ActionButton {
                            objectName: "openPrivateMessage_" + modelData.id
                            text: qsTr("Open"); flat: true
                            onClicked: { root.openPrivate(modelData); privateMessages.close() }
                        }
                        ActionButton {
                            objectName: "togglePrivateBlock_" + modelData.id
                            text: modelData.blockedByMe ? qsTr("Unblock") : qsTr("Block")
                            destructive: !modelData.blockedByMe
                            visible: modelData.protocol !== "teamspeak" && modelData.protocol !== "mumble"
                            onClicked: root.network.setPrivateBlocked(modelData.id, !modelData.blockedByMe)
                        }
                    }
                }
                Label {
                    visible: privateMessages.entries.length === 0
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: qsTr("No private messages")
                    color: Theme.muted
                }
                RowLayout {
                    visible: privateMessages.managesLifetime
                    Layout.fillWidth: true
                    Label { text: qsTr("Keep new messages"); Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.WordWrap }
                    ChoiceBox {
                        objectName: "privateMessageLifetime"
                        Layout.preferredWidth: 128
                        model: session.supporterEnabled
                            ? [qsTr("24 hours"), qsTr("7 days"), qsTr("30 days"), qsTr("90 days"), qsTr("180 days"), qsTr("360 days")]
                            : [qsTr("24 hours"), qsTr("7 days"), qsTr("30 days")]
                        currentIndex: Math.max(0, privateMessages.lifetimeDays.indexOf(root.network.privateLifetimeDays || 1))
                        Accessible.name: qsTr("New message lifetime")
                        onActivated: root.network.setPrivateLifetimeDays(privateMessages.lifetimeDays[currentIndex])
                    }
                }
            }
        }
    }
    PanelDialog {
        id: languageDownload
        objectName: "languageDownloadDialog"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(360, parent.width - 24)
        modal: true; title: qsTranslate("LocalLanguage", "Prepare languages")
        closePolicy: Popup.NoAutoClose
        property string previousError: ""
        function updatePrompt() {
            const error = root.language.error || ""
            if (error.length && error !== previousError) root.showNotice(error)
            previousError = error
            if (Object.keys(root.language.preparation).length && !root.remote && root.visible) {
                channelInfo.close(); open()
            } else close()
        }
        Connections { target: root.language; function onChanged() { languageDownload.updatePrompt() } }
        Connections { target: root; function onVisibleChanged() { languageDownload.updatePrompt() } }
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: qsTr("Download language models for %1 and %2?")
                    .arg(Qt.locale(root.language.preparation.source || "en").nativeLanguageName)
                    .arg(Qt.locale(root.language.preparation.target || "en").nativeLanguageName)
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton { objectName: "cancelLanguageDownload"; text: qsTr("Cancel"); onClicked: root.language.cancelPreparation() }
                Item { Layout.fillWidth: true }
                ActionButton {
                    objectName: "confirmLanguageDownload"; text: qsTr("Download"); primary: true
                    onClicked: { languageDownload.close(); Qt.callLater(function() { root.language.acceptPreparation() }) }
                }
            }
        }
    }
    component PasswordFields: ColumnLayout {
        id: passwords
        function begin() {
            joinSecret.clear()
            rememberSecret.checked = root.network.passwordSaved
            joinSecret.forceActiveFocus()
        }
        onVisibleChanged: if (!visible) joinSecret.clear()
        spacing: 10
        Label { color: Theme.text; text: root.network.status; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true }
        EntryField {
            id: joinSecret
            objectName: "joinPasswordValue"
            Layout.fillWidth: true
            echoMode: TextInput.Password
            maximumLength: 1024
            Accessible.name: joinPassword.title
            onAccepted: if (passwordSubmit.enabled) passwordSubmit.clicked()
        }
        OptionCheck { id: rememberSecret; objectName: "rememberChannelPassword"; text: qsTr("Save password") }
        Label { color: Theme.text;
            visible: root.network.passwordRetrySeconds > 0
            text: qsTr("Try again in %1 s").arg(root.network.passwordRetrySeconds)
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "cancelChannelPassword"
                text: qsTr("Cancel")
                onClicked: {
                    if (root.network.office?.portalPending) root.network.officeAction(root.activeHost,{op:"cancelPortal"})
                    else root.network.closeChat(root.inspectedHost)
                    joinPassword.close()
                }
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                id: passwordSubmit
                primary: true
                objectName: "submitChannelPassword"
                text: qsTr("Join")
                enabled: root.network.passwordRequired && root.network.passwordRetrySeconds === 0 && joinSecret.text.length > 0
                onClicked: root.network.submitPassword(joinSecret.text, rememberSecret.checked)
            }
        }
    }
    PanelDialog {
        id: joinPassword
        objectName: "joinPasswordDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(360, parent.width - 24)
        modal: true
        title: root.network.externalChat ? qsTr("Password") : qsTr("Room password")
        closePolicy: Popup.NoAutoClose
        readonly property bool atDoor: !!root.office.portalPending && !!chat.studioView
        readonly property bool requested: root.network.passwordRequired && !atDoor
        onRequestedChanged: {
            if (requested) { discover.close(); open() }
            else close()
        }
        onOpened: dialogFields.begin()
        contentItem: PasswordFields { id: dialogFields }
    }
    Rectangle {
        id: doorPassword
        parent: chat.studioView
        visible: joinPassword.atDoor && root.network.passwordRequired
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        anchors.bottom: parent ? parent.bottom : undefined
        anchors.bottomMargin: 6
        width: Math.min(360, (parent?.width || 380) - 12)
        height: doorForm.implicitHeight + 24
        z: 8
        radius: Theme.panelRadius
        color: Theme.surface
        border.color: Theme.border
        onVisibleChanged: if (visible) inlineFields.begin()
        MouseArea { anchors.fill: parent }
        ColumnLayout {
            id: doorForm
            anchors.fill: parent
            anchors.margins: 12
            Label {
                color: Theme.text
                readonly property var portal: doorPassword.visible
                    ? root.office.rooms?.find(room => room.portal?.[1] === root.office.portalPending)?.portal : null
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.bold: true
                text: "🔒  " + (portal?.[2] || root.office.rooms?.find(room => room.id === root.office.portalPending)?.name || root.office.returnName || joinPassword.title)
            }
            PasswordFields { id: inlineFields; Layout.fillWidth: true }
        }
    }
    PanelDialog {
        id: hostPassword
        objectName: "hostPasswordDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(370, parent.width - 24)
        modal: true
        title: qsTr("Your room password")
        buttons: Dialog.Cancel
        onOpened: { hostSecret.clear(); hostSecret.forceActiveFocus() }
        onClosed: hostSecret.clear()
        contentItem: ColumnLayout {
            spacing: 10
            Label {
                text: qsTr("A new password applies on the next join. Connected members stay.")
                Layout.fillWidth: true; wrapMode: Text.Wrap
            }
            EntryField {
                id: hostSecret
                objectName: "hostPasswordValue"
                Layout.fillWidth: true
                echoMode: TextInput.Password
                maximumLength: 1024
                Accessible.name: qsTr("New room password")
                onAccepted: if (hostPasswordSave.enabled) hostPasswordSave.clicked()
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    objectName: "removeHostPassword"
                    text: qsTr("Remove")
                    destructive: true
                    visible: !!channelInfo.rights.protected
                    enabled: (!root.selectedOwner || !root.managedHost.passwordBusy)
                    onClicked: if (channelInfo.apply("password","")) hostPassword.close()
                }
                Item { Layout.fillWidth: true }
                ActionButton {
                    id: hostPasswordSave
                    objectName: "saveHostPassword"
                    text: qsTr("Save")
                    enabled: (!root.selectedOwner || !root.managedHost.passwordBusy) && hostSecret.text.length > 0
                    onClicked: if (channelInfo.apply("password",hostSecret.text)) hostPassword.close()
                }
            }
        }
    }
    Connections {
        target: root.network
        function onControlChanged() { if (root.remote) requestInfo.close() }
        function onRequestsChanged() {
            if (requestInfo.visible && root.inspectedRequestId && !root.network.requests.some(function(r) { return r.id === root.inspectedRequestId && (!root.inspectedRequestHost || r.hostId === root.inspectedRequestHost) })) requestInfo.close()
        }
        function onStateChanged() {
            if (!root.remote && !(root.studioSelected && root.office.portalPending)) root.showNotice(root.network.status)
            if (root.network.joined && discover.opened && root.network.joinedHostId !== discover.voiceAtOpen) discover.close()
        }
    }
    Rectangle {
        parent: conversation
        anchors.fill: parent
        anchors.margins: conversation.padding
        z: 12
        visible: discover.inOffice && discover.opened
        radius: Theme.panelRadius
        color: "#660e0b1c"
        MouseArea { anchors.fill: parent; onClicked: discover.close(); onWheel: event => event.accepted = true }
        Item {
            id: officeSearch
            anchors.centerIn: parent
            width: Math.min(484, parent.width - 12)
            height: Math.min(376, parent.height - 12)
            MouseArea { anchors.fill: parent }
        }
    }
    DetailPane {
        id: discover
        property bool manualAddress: false
        // Full links express a voice join. Short codes and addresses open the room
        // for inspection without disconnecting an existing conversation.
        readonly property bool invitation: !linkOffice && /^(https:\/\/|squadspeak:\/\/)/.test(directAddress.text.trim())
        readonly property bool inOffice: linkOffice && root.showChat && root.studioSelected
        parent: inOffice ? officeSearch : detailArea
        objectName: "discoverDialog"
        property string voiceAtOpen: ""
        property var doorPlan: null
        property bool linkOffice: false
        readonly property bool linked: opened && linkOffice && voiceAtOpen === root.network.joinedHostId
            && root.inspectedHost !== voiceAtOpen && root.network.chatReady
        onLinkedChanged: if (linked) Qt.callLater(function() {
            if (!discover.linked || !root.network.openSavedChat(discover.voiceAtOpen)) return
            discover.close()
            chat.openDoorLinks(doorPlan)
        })
        title: qsTr("Add a room")
        onShown: {
            voiceAtOpen = root.network.joinedHostId
            if (inOffice) directAddress.clear()
            root.network.setDiscoverySearch(true)
            discoveryList.refresh()
            directAddress.forceActiveFocus(Qt.OtherFocusReason)
        }
        onClosed: { if(discover.invitation || directAddress.text.includes("#sq:"))directAddress.clear(); linkOffice = false; manualAddress = false; discoveryRefresh.stop(); root.network.setDiscoverySearch(false) }
        Timer { id: discoveryRefresh; interval: 50; onTriggered: discoveryList.refresh() }
        contentItem: ColumnLayout {
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                visible: (!discover.inOffice || !!root.network.discoveryError) && (Qt.platform.os === "osx" || Qt.platform.os === "ios")
                Label {
                    objectName: "networkPermissionHint"
                    text: qsTr("If asked, allow local network access. You can change this in system settings.")
                    color: Theme.muted; font.pixelSize: Theme.fontSize(12)
                    wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                ActionButton {
                    objectName: "networkPermissionSettings"
                    text: qsTranslate("AudioSettings", "Open system settings")
                    glyph: "settings"; iconOnly: true; flat: true
                    onClicked: Qt.openUrlExternally(Qt.platform.os === "osx"
                        ? "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork" : "app-settings:")
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                EntryField {
                    id:directAddress;objectName:"directAddress";Layout.fillWidth:true
                    placeholderText:discover.manualAddress ? qsTr("Host or IP address, optional :port") : qsTr("Invitation")
                    Accessible.name:placeholderText;maximumLength:600
                    rightPadding:pasteButton.visible && !pasteButton.mirrored ? pasteButton.width+4 : 12
                    leftPadding:pasteButton.visible && pasteButton.mirrored ? pasteButton.width+4 : 12
                    onAccepted:if(joinAddress.enabled)joinAddress.clicked()
                    ActionButton {
                        id:pasteButton;objectName:"pasteInvitation"
                        anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                        text:qsTr("Paste invitation");glyph:"paste";iconOnly:true;flat:true
                        visible:!directAddress.text.length
                        onClicked:{directAddress.forceActiveFocus();directAddress.paste()}
                    }
                }
                Repeater {
                    model: discover.invitation ? [] : discover.linkOffice ? ["squadspeak"] : ["squadspeak", "teamspeak", "mumble"]
                    ProviderIcon {
                        required property string modelData
                        objectName: "supportedProvider_" + modelData
                        provider: modelData
                        Layout.preferredWidth: 20; Layout.preferredHeight: 20
                    }
                }
            }
            Flow {
                Layout.fillWidth: true; spacing: 6
                ActionButton { id: joinAddress; objectName: "joinAddress"; text: discover.invitation ? qsTr("Join") : qsTr("Add"); glyph: discover.invitation ? "headphones" : "link"; primary: true; enabled: root.network.ready && !root.network.directBusy && directAddress.text.trim().length > 0; onClicked: {
                        const link=directAddress.text.trim()
                        if(discover.invitation) {
                            if(root.network.joinAddress(link)){directAddress.clear();discover.close()}
                        } else root.network.openAddress(link, discover.linkOffice)
                    } }
                ActionButton {
                    objectName:"nearbyWifi"
                    visible:!discover.linkOffice && !discover.invitation && !!root.network.nearbyWifi
                    text:"Wi-Fi · "+qsTr("Local network only")
                    onClicked:if(!root.network.openNearbyWifi())root.showNotice(text+"  ✕")
                }
                ActionButton { objectName: "createOwnChannel"; visible: !discover.linkOffice && !discover.invitation; text: qsTr("Host a room"); enabled: { const supporter = root.voice.supporterEnabled; return root.network.hosting && root.network.ownedChannels.length < root.network.ownedChannelLimit() }
                    onClicked: newOwnChannel.open() }
                ActionButton { objectName: "approveAddress"; visible: !discover.linkOffice && !discover.invitation && !directAddress.text.trim().startsWith("sq:"); text: qsTr("Allow device"); enabled: joinAddress.enabled; onClicked: root.network.approveAddress(directAddress.text) }
                ActionButton {
                    objectName:"addressMode"; flat:true;visible:root.showAddresses && !discover.invitation
                    text:discover.manualAddress ? qsTr("Invitation") : "IP"
                    Accessible.name:discover.manualAddress ? qsTr("Invitation") : qsTr("Show address")
                    onClicked:{discover.manualAddress=!discover.manualAddress;directAddress.forceActiveFocus()}
                }
            }
            Label {
                id: roomAddressStatus
                objectName: "roomAddressStatus"
                visible: !!text
                Layout.fillWidth: true
                text: root.network.status
                textFormat: Text.PlainText
                color: Theme.muted
                wrapMode: Text.Wrap
            }
            Label {
                objectName: "discoveryStatus"
                visible: (root.network.discoverySearching || !!root.network.discoveryError || discoveryList.count === 0)
                text: root.network.discoverySearching ? qsTr("Searching nearby rooms...") : root.network.discoveryError || qsTr("No nearby rooms yet.")
                color: root.network.discoveryError ? Theme.danger : Theme.muted
                wrapMode: Text.Wrap; Layout.fillWidth: true
            }
            ListView {
                id: discoveryList
                objectName: "discoveryList"
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true; spacing: 4
                model: []
                function refresh() {
                    const choices = root.network.availableHosts
                    if (JSON.stringify(model) === JSON.stringify(choices)) return
                    const previousY = contentY
                    const anchorIndex = indexAt(1, contentY + spacing + 1)
                    const anchor = anchorIndex >= 0 ? itemAtIndex(anchorIndex) : null
                    const anchorId = anchor ? model[anchorIndex].id : ""
                    const offset = anchor ? anchor.y - contentY : 0
                    model = choices
                    forceLayout()
                    const nextIndex = choices.findIndex(function(entry) { return entry.id === anchorId })
                    if (nextIndex >= 0) {
                        positionViewAtIndex(nextIndex, ListView.Beginning)
                        forceLayout()
                        const row = itemAtIndex(nextIndex)
                        contentY = row ? row.y - offset : previousY
                    } else contentY = previousY
                    contentY = Math.max(originY, Math.min(contentY, originY + Math.max(0, contentHeight - height)))
                }
                Component.onCompleted: refresh()
                Connections { target: root.network; function onHostsChanged() { if (discover.opened) discoveryRefresh.start() } }
                ScrollBar.vertical: ScrollBar { id: discoveryBar }
                delegate: RowLayout {
                    required property var modelData
                    objectName: "discovered_" + modelData.id
                    width: discoveryList.width - (discoveryBar.visible ? discoveryBar.width + 4 : 0)
                    Glyph { symbol: discover.inOffice ? "doors" : "channel"; color: discover.inOffice ? "#c5adff" : Theme.accent }
                    Label { color: Theme.text; Layout.fillWidth: true; text: modelData.name; textFormat: Text.PlainText; elide: Text.ElideRight }
                    ActionButton { objectName: "addDiscovered_" + modelData.id; text: qsTr("Add"); primary: true; onClicked: { if (root.network.openChat(modelData.id, modelData.address, modelData.port) && !discover.linkOffice) discover.close() } }
                }
            }
        }
    }
    component RoomVolume: RowLayout {
        id: volume
        required property string musicId
        property string sliderName: "channelMusicVolume"
        property int revision: 0
        enabled: !root.remote && musicId.length > 0 && audio.outputAvailable
        Connections { target: audio; enabled: volume.visible; function onProfileChanged() { ++volume.revision } }
        SettingSlider {
            objectName: volume.sliderName
            Layout.fillWidth: true
            caption: qsTranslate("AudioSettings", "Music volume")
            from: 0; to: 1; stepSize: 0.01
            value: {
                const revision = volume.revision
                return volume.visible && volume.enabled ? audio.channelMusicVolume(volume.musicId) : 0
            }
            valueText: qsTranslate("AudioSettings", "%1 %").arg(Math.round(value * 100))
            applyValue: value => audio.setChannelMusicVolume(volume.musicId, value)
        }
        ActionButton {
            objectName: "reset" + volume.sliderName[0].toUpperCase() + volume.sliderName.slice(1)
            iconOnly: true; flat: true; destructive: true; glyph: "reset"
            text: qsTr("Use default music volume")
            onClicked: audio.resetChannelMusicVolume(volume.musicId)
        }
    }
    DetailPane {
        id: wardrobe
        objectName: "studioWardrobe"
        title: qsTranslate("Studio","Wardrobe")
        readonly property string room: root.office.host || ""
        onRoomChanged: close()
        Connections {
            target: chat.studioView
            function onWardrobeRequested() { if (root.studioSelected) wardrobe.open() }
        }
        Connections {
            target: root
            function onStudioSelectedChanged() { if (!root.studioSelected) wardrobe.close() }
        }
        contentItem: Loader {
            active: wardrobe.opened
            sourceComponent: chat.studioView?.wardrobe || null
        }
    }
    component StationAction: ActionButton {
        implicitHeight: Theme.touchTarget
        implicitWidth: Theme.touchTarget
        palette.windowText: Theme.text
        iconOnly: true
        flat: true
    }
    DetailPane {
        id: radioBrowser
        objectName: "radioBrowser"
        title: !managing && root.current.chatBot?.station ? root.current.chatBot.station : qsTr("Radio")
        readonly property bool local: !!root.selectedOwner
        readonly property bool managing: root.canControlRadio(root.selectedHost)
        readonly property string musicId: root.channelList.find(entry => entry.id === root.selectedHost)?.musicId || ""
        onMusicIdChanged: if (opened && !musicId) close()
        readonly property bool playing: local && !!root.hostRadio?.active
        Connections {
            target: root.network
            function onRoomAccessChanged() {
                if (radioBrowser.visible && !root.canControlRadio(root.selectedHost)) radioBrowser.close()
            }
        }
        onClosed: radioSearchDelay.stop()
        onShown: {
            radioSearch.text = ""
            radioSearchDelay.stop()
            if (managing) radioResults.reload()
        }
        Connections {
            target: root.hostRadio
            enabled: radioBrowser.opened && radioBrowser.managing
            function onStationsChanged() { radioResults.reload() }
        }
        contentItem: ColumnLayout {
            RoomVolume {
                Layout.fillWidth: true
                musicId: radioBrowser.musicId
                visible: !root.remote && musicId.length > 0
                sliderName: "studioRadioVolume"
            }
            RadioTransport {
                browser: true
                visible: radioBrowser.managing && (!radioBrowser.local || radioBrowser.playing)
                player: radioBrowser.local ? root.hostRadio : null
            }
            RowLayout {
                visible: radioBrowser.managing
                Layout.fillWidth: true
                EntryField {
                    id: radioSearch; objectName: "radioSearch"
                    Layout.fillWidth: true; maximumLength: 256
                    placeholderText: qsTr("Name, country or style"); Accessible.name: placeholderText
                    onTextChanged: radioSearchDelay.restart()
                    onAccepted: { radioSearchDelay.stop(); radioResults.reload() }
                }
                ActionButton { objectName: "addStation"; visible: radioBrowser.local; enabled: !!root.hostRadio; text: qsTr("Add station"); glyph: "plus"; iconOnly: true; flat: true; onClicked: { root.stationId = ""; stationName.text = ""; stationUrl.text = ""; stationEditor.open() } }
            }
            Timer { id: radioSearchDelay; interval: 150; onTriggered: if (radioBrowser.visible) radioResults.reload() }
            ListView {
                id: radioResults; objectName: "radioResults"
                visible: radioBrowser.managing
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true; reuseItems: true; boundsBehavior: Flickable.StopAtBounds
                property int total: 0
                property string query: ""
                property bool loading: false
                model: ListModel { id: stationRows; dynamicRoles: true }
                function reload() {
                    query = radioSearch.text
                    stationRows.clear()
                    loadMore()
                }
                function loadMore() {
                    if (loading || !radioBrowser.managing || !root.hostRadio) return
                    loading = true
                    const page = root.hostRadio.searchStations(query, stationRows.count, 50)
                    total = page.total
                    for (const station of page.items) stationRows.append({entry: station})
                    loading = false
                }
                onAtYEndChanged: if (radioBrowser.opened && atYEnd && !loading && count < total) loadMore()
                ScrollBar.vertical: ScrollBar { id: radioScroll }
                delegate: RowLayout {
                    required property var entry
                    width: radioResults.width - (radioScroll.visible ? radioScroll.width + 4 : 0)
                    visible: radioBrowser.local || !entry.manual
                    height: visible ? Math.max(54, implicitHeight) : 0
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Label {
                            id: stationTitle
                            text: entry.name; textFormat: Text.PlainText; elide: Text.ElideRight; Layout.fillWidth: true
                            color: radioBrowser.playing && root.hostRadio.selectedId === entry.id ? Theme.accent : Theme.text
                            HoverHandler { id: stationHover }
                            TextToolTip { parent: stationTitle; text: stationTitle.text; visible: stationTitle.truncated && stationHover.hovered }
                        }
                        Label { text: entry.manual ? qsTr("My station") : [entry.country, entry.language].filter(Boolean).join(" / "); textFormat: Text.PlainText; elide: Text.ElideRight; Layout.fillWidth: true; color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                    }
                    StationAction {
                        objectName: "favoriteStation_" + entry.id
                        visible: radioBrowser.local
                        enabled: !!root.hostRadio
                        checked: entry.favorite
                        Accessible.checkable: true
                        Accessible.checked: checked
                        text: checked ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                        Accessible.name: text+" · "+entry.name
                        glyph: checked ? "starFilled" : "star"
                        onClicked: root.hostRadio.setFavorite(entry.id, !checked)
                    }
                    StationAction {
                        objectName: "playStation_" + entry.id
                        readonly property bool selected: radioBrowser.playing && root.hostRadio.selectedId === entry.id
                        text: selected ? qsTr("Stop") : qsTr("Play")
                        glyph: selected ? "stop" : "play"
                        enabled: !!root.hostRadio
                        Accessible.name: text+" · "+entry.name
                        onClicked: {
                            if (!radioBrowser.local) {
                                if (!root.network.manageRoom(root.selectedHost,"station",entry.id)) root.showNotice(qsTr("Room unavailable"))
                            } else if (selected) root.hostRadio.stop()
                            else root.hostRadio.play(entry.id)
                        }
                    }
                    StationAction { visible: radioBrowser.local && entry.manual; text: qsTr("Edit station"); glyph: "more"; onClicked: { root.stationId = entry.id; stationName.text = entry.name; stationUrl.text = entry.url; stationEditor.open() } }
                }
                Label { anchors.centerIn: parent; visible: radioResults.total === 0; text: qsTr("No stations found"); color: Theme.muted }
            }
            Item { visible: !radioBrowser.managing; Layout.fillHeight: true }
            Label { Layout.fillWidth: true; visible: radioBrowser.local && (root.hostRadio ? root.hostRadio.error : radio.error).length > 0; text: root.hostRadio ? root.hostRadio.error : radio.error; textFormat: Text.PlainText; color: Theme.danger; wrapMode: Text.Wrap }
            ActionButton {
                visible: radioBrowser.managing
                Layout.fillWidth: true
                flat: true; glyph: "link"; font.pixelSize: Theme.fontSize(12)
                text: radio.enabled ? qsTr("Radio Browser snapshot: %1").arg(radio.catalogInfo.retrievedAt.slice(0, 10)) : ""
                Accessible.name: qsTr("Source")+" · "+text
                onClicked: Qt.openUrlExternally(radio.catalogInfo.source)
            }
        }
    }
    PanelDialog {
        id: stationEditor
        objectName: "stationEditor"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(440, parent.width - 24)
        title: root.stationId.length > 0 ? qsTr("Edit station") : qsTr("Add station")
        modal: true
        onClosed: if (root.hostRadio) root.hostRadio.cancelStationCheck()
        Connections {
            target: root.hostRadio
            function onStationSaved(station, ok) { if (ok && stationEditor.visible) stationEditor.close() }
        }
        contentItem: ColumnLayout {
            EntryField { id: stationName; objectName: "stationName"; enabled: root.hostRadio && !root.hostRadio.checking; Layout.fillWidth: true; placeholderText: qsTr("Station name"); Accessible.name: placeholderText; maximumLength: 128 }
            EntryField { id: stationUrl; objectName: "stationUrl"; enabled: root.hostRadio && !root.hostRadio.checking; Layout.fillWidth: true; placeholderText: qsTr("Stream URL"); Accessible.name: placeholderText; maximumLength: 2048 }
            Label { text: qsTr("Checking stream..."); visible: root.hostRadio && root.hostRadio.checking; color: Theme.muted; Layout.fillWidth: true; Accessible.role: Accessible.StaticText }
            Label { text: root.hostRadio ? root.hostRadio.error : radio.error; textFormat: Text.PlainText; visible: text.length > 0; color: Theme.danger; wrapMode: Text.Wrap; Layout.fillWidth: true }
            RowLayout {
                Layout.fillWidth: true
                ActionButton { text: qsTr("Remove"); destructive: true; enabled: root.hostRadio && !root.hostRadio.checking; visible: root.stationId.length > 0; onClicked: { if (root.hostRadio.removeStation(root.stationId)) stationEditor.close() } }
                Item { Layout.fillWidth: true }
                ActionButton { text: qsTr("Cancel"); onClicked: stationEditor.close() }
                ActionButton { objectName: "saveStation"; text: qsTr("Save"); primary: true; enabled: root.hostRadio && !root.hostRadio.checking; onClicked: root.hostRadio.saveStation(root.stationId, stationName.text, stationUrl.text) }
            }
        }
    }
    DetailPane {
        id: settings
        objectName: "settingsDialog"
        title: root.remote ? qsTr("Settings for this device") : qsTr("Settings")
        onShown: { if (root.notificationSettings) root.notificationSettings.refresh(); settingsScroll.contentItem.contentY = 0; teamSpeakIdentity.currentUid = root.network.teamSpeakIdentityId(); if (root.settingsPage === 3) root.pickAboutSentence() }
        onClosed: { audio.stop(); teamSpeakIdentity.cancel(); teamSpeakIdentity.feedback = "" }
        contentItem: ColumnLayout {
            TabBar {
                id: settingsTabs
                objectName: "settingsSection"
                readonly property var labels: [qsTr("Profile"), qsTr("Input"), qsTr("Output"), qsTr("About")]
                Layout.fillWidth: true
                implicitWidth: 320
                currentIndex: root.settingsPage
                spacing: 0
                background: null
                Repeater {
                    model: settingsTabs.labels.length
                    TabButton {
                        required property int index
                        objectName: "settingsTab_" + index
                        text: settingsTabs.labels[index]
                        width: settingsTabs.width / settingsTabs.count
                        implicitHeight: 40
                        font.pixelSize: Theme.fontSize(12)
                        contentItem: Text { text: parent.text; font: parent.font; color: parent.checked ? Theme.accentText : Theme.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
                        ToolTip.visible: hovered && contentItem.truncated
                        ToolTip.delay: 1000
                        ToolTip.text: text
                        background: Rectangle {
                            radius: Theme.controlRadius
                            color: parent.checked ? Theme.accent : parent.hovered ? Theme.raised : "transparent"
                            border.width: parent.visualFocus ? 2 : 0
                            border.color: parent.checked ? Theme.text : Theme.accent
                        }
                        onClicked: root.settingsPage = index
                    }
                }
            }
            AudioSettings {
                id: audioSettingsPanel
                objectName: "audioSettings"
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.settingsPage >= 1 && root.settingsPage <= 2
                settingsPage: root.settingsPage - 1
                sessionSource: root.voice
                onRemoteSetupRequested: remoteTargets.open()
            }
            ScrollView {
                id: settingsScroll
                objectName: "settingsScroll"
                visible: root.settingsPage === 0 || root.settingsPage === 3
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentWidth: availableWidth
                ColumnLayout {
                    width: settingsScroll.availableWidth
                    spacing: 16
                    ColumnLayout {
                        objectName: "aboutSettings"
                        visible: root.settingsPage === 3
                        Layout.fillWidth: true; spacing: 18
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Image { objectName: "aboutLogo"; source: "icons/app.png"; Layout.preferredWidth: 52; Layout.preferredHeight: 52; fillMode: Image.PreserveAspectFit; sourceSize.width: 104; sourceSize.height: 104 }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Label { text: "SquadSpeak"; font.pixelSize: Theme.fontSize(20); font.weight: Font.DemiBold }
                                Label { objectName: "aboutVersion"; Layout.fillWidth: true; text: qsTr("Version %1").arg(Qt.application.version); color: Theme.muted; wrapMode: Text.Wrap }
                                Label {
                                    objectName: "aboutLicense"
                                    text: "YunaBraska - <a href='https://spdx.org/licenses/GPL-3.0-only.html'>GPL-3.0</a>"
                                    textFormat: Text.RichText; color: Theme.muted; linkColor: Theme.accent; font.pixelSize: Theme.fontSize(12)
                                    onLinkActivated: link => Qt.openUrlExternally(link)
                                }
                            }
                        }
                        Label { objectName: "aboutSentence"; Layout.fillWidth: true; text: root.aboutIndex >= 0 ? root.aboutLines[root.aboutIndex] : ""; wrapMode: Text.Wrap }
                        RowLayout {
                            visible: root.updates !== null && root.updates.available
                            Layout.fillWidth: true
                            Label { text: qsTr("Updates"); Layout.fillWidth: true }
                            ActionButton { objectName: "checkUpdates"; text: qsTr("Check now"); onClicked: root.updates.check() }
                        }
                        ColumnLayout {
                            objectName: "supporterSettings"
                            visible: root.supporter !== null && root.supporter.directDistribution
                            Layout.fillWidth: true; spacing: 8
                            Label { text: qsTr("Supporter"); font.weight: Font.DemiBold }
                            Label {
                                objectName: "supporterState"
                                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
                                text: !root.supporter || !root.supporter.configured ? qsTr("Not available yet")
                                    : root.supporter.active ? qsTr("Valid until %1").arg(Qt.formatDate(root.supporter.expiresAt, Qt.DefaultLocaleShortDate))
                                    : root.supporter.signedIn && root.supporter.account.length > 0 ? qsTr("Signed in as %1").arg(root.supporter.account)
                                    : qsTr("Free version")
                            }
                            DetailText {
                                objectName: "supporterAccount"
                                visible: root.supporter !== null && root.supporter.signedIn && root.supporter.account.length > 0
                                text: qsTr("Account: %1").arg(root.supporter.account)
                                color: Theme.muted; Layout.fillWidth: true; wrapMode: TextEdit.Wrap
                            }
                            ActionButton {
                                objectName: "signInGithub"
                                visible: root.supporter !== null && root.supporter.configured && !root.supporter.signedIn && !root.supporter.pending
                                enabled: !root.supporter.busy
                                text: qsTr("Sign in with GitHub")
                                Layout.fillWidth: true
                                onClicked: root.supporter.signIn()
                            }
                            ColumnLayout {
                                visible: root.supporter !== null && root.supporter.pending
                                Layout.fillWidth: true; spacing: 6
                                Label { text: qsTr("Verification code"); visible: root.supporter.userCode.length > 0; color: Theme.muted }
                                DetailText { objectName: "githubUserCode"; text: root.supporter.userCode; visible: text.length > 0; Accessible.name: qsTr("Verification code"); selectByMouse: true; wrapMode: TextEdit.NoWrap }
                                Label { text: root.supporter.status; visible: root.supporter.userCode.length === 0 && text.length > 0; color: Theme.muted; wrapMode: Text.Wrap }
                                RowLayout {
                                    Layout.fillWidth: true
                                    ActionButton { objectName: "openGithubVerification"; text: qsTr("Open GitHub"); enabled: root.supporter.verificationUrl.toString().length > 0; onClicked: Qt.openUrlExternally(root.supporter.verificationUrl) }
                                    ActionButton { objectName: "cancelGithubSignIn"; text: qsTr("Cancel"); onClicked: root.supporter.cancelSignIn() }
                                }
                            }
                            GridLayout {
                                visible: root.supporter !== null && root.supporter.configured
                                Layout.fillWidth: true; columns: 2
                                ActionButton { objectName: "supportLink"; Layout.columnSpan: 2; Layout.fillWidth: true; text: qsTr("Support development"); visible: root.supporter.purchaseUrl.toString().length > 0; onClicked: Qt.openUrlExternally(root.supporter.purchaseUrl) }
                                ActionButton { objectName: "checkSupporter"; visible: root.supporter.signedIn; text: qsTr("Check now"); enabled: !root.supporter.busy; Layout.fillWidth: true; onClicked: root.supporter.refresh() }
                                ActionButton { objectName: "signOutGithub"; visible: root.supporter.signedIn; text: qsTr("Sign out"); destructive: true; enabled: !root.supporter.busy; Layout.fillWidth: true; onClicked: root.supporter.signOut() }
                            }
                            Label { text: root.supporter ? root.supporter.status : ""; visible: text.length > 0; color: Theme.muted; wrapMode: Text.Wrap; Layout.fillWidth: true }
                            AvatarShelf {
                                objectName: "supporterAvatarPreview"
                                visible: !root.voice.supporterEnabled
                                model: root.voice.avatars.slice(10)
                            }
                        }
                        GridLayout {
                            columns: 2; Layout.fillWidth: true
                            Repeater {
                                model: [
                                    {key: "installation", label: qsTr("Installation options"), url: "https://yunabraska.github.io/SquadSpeak/install.html"},
                                    {key: "privacy", label: qsTr("Privacy policy"), url: "https://yunabraska.github.io/SquadSpeak/privacy.html"},
                                    {key: "repository", label: qsTr("Repository"), url: "https://github.com/YunaBraska/SquadSpeak"},
                                    {key: "issues", label: qsTr("Report an issue"), url: "https://github.com/YunaBraska/SquadSpeak/issues/new"}
                                ]
                                ActionButton { required property var modelData; objectName: "aboutLink_" + modelData.key; Layout.fillWidth: true; text: modelData.label; onClicked: Qt.openUrlExternally(modelData.url) }
                            }
                        }
                        Label {
                            visible: root.donationLinks.length > 0
                            text: qsTr("Support development")
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        GridLayout {
                            visible: root.donationLinks.length > 0
                            columns: 2; Layout.fillWidth: true
                            Repeater {
                                model: root.donationLinks
                                ActionButton { required property var modelData; objectName: "aboutLink_" + modelData.key; Layout.fillWidth: true; text: modelData.label; onClicked: Qt.openUrlExternally(modelData.url) }
                            }
                        }
                    }
                    ColumnLayout {
                        objectName: "generalSettings"
                        visible: root.settingsPage === 0
                        Layout.fillWidth: true; spacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            TextEdit { id:deviceId;visible:false;readOnly:true;text:root.network.ownId }
                            Label { text:qsTr("Identity ID");Layout.fillWidth:true;color:Theme.text }
                            ActionButton {
                                objectName:"copyDeviceId";glyph:"copy";text:"ID";flat:true
                                Accessible.name:qsTr("Identity ID")+" · "+qsTr("Copy address")
                                enabled:!!deviceId.text
                                onClicked:{deviceId.selectAll();deviceId.copy();deviceId.deselect()}
                            }
                        }
                        Label { visible: root.voice.error.length > 0; text: root.voice.error; color: Theme.danger; wrapMode: Text.Wrap; Layout.fillWidth: true }
                        RowLayout {
                            visible: !root.remote && !root.touchControls
                            Layout.fillWidth:true
                            Label { text:qsTr("Profile"); Layout.fillWidth:true; color:Theme.text; elide:Text.ElideRight }
                            ActionButton { objectName:"loadProfile"; text:qsTr("Import"); onClicked:readProfile.open() }
                            ActionButton { objectName:"saveProfile"; text:qsTr("Save"); onClicked:writeProfile.open() }
                            FileDialog {
                                id:readProfile
                                title:qsTr("Import")+" · "+qsTr("Profile")
                                nameFilters:["SquadSpeak (*.json)"]
                                onAccepted:root.showNotice(qsTr("Profile")+(root.network.importProfile(selectedFile)?"  ✓":"  ✕"))
                            }
                            FileDialog {
                                id:writeProfile
                                fileMode:FileDialog.SaveFile
                                title:qsTr("Save")+" · "+qsTr("Profile")
                                defaultSuffix:"json"
                                nameFilters:["SquadSpeak (*.json)"]
                                onAccepted:root.showNotice(qsTr("Profile")+(root.network.exportProfile(selectedFile)?"  ✓":"  ✕"))
                            }
                        }
                        ChoiceBox {
                            objectName: "languageChoice"
                            Layout.fillWidth: true
                            model: root.voice.languages
                            textRole: "label"; valueRole: "code"
                            currentIndex: root.voice.languages.findIndex(function(item) { return item.code === root.voice.language })
                            Accessible.name: qsTr("Language")
                            onActivated: { root.voice.setLanguage(currentValue); currentIndex = Qt.binding(function() { return root.voice.languages.findIndex(function(item) { return item.code === root.voice.language }) }) }
                        }
                        ColumnLayout {
                            id: teamSpeakIdentity
                            objectName: "teamSpeakIdentity"
                            Layout.fillWidth: true; spacing: 6
                            property string currentUid: ""
                            property var preview: ({})
                            property string feedback: ""
                            property bool failed: false
                            function commit() {
                                teamSpeakIdentity.failed = !root.network.confirmTeamSpeakIdentityImport()
                                teamSpeakIdentity.feedback = root.network.status
                                if (!teamSpeakIdentity.failed) {
                                    teamSpeakIdentity.currentUid = root.network.teamSpeakIdentityId()
                                    teamSpeakIdentity.cancel()
                                }
                            }
                            function prepare(file) {
                                feedback = ""
                                preview = root.network.prepareTeamSpeakIdentityImport(file)
                                failed = Boolean(preview.error)
                                if (failed) feedback = preview.error
                            }
                            function cancel() { root.network.cancelTeamSpeakIdentityImport(); preview = ({}) }
                            RowLayout {
                                Layout.fillWidth: true
                                Label { text: "TeamSpeak"; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                ActionButton {
                                    objectName: "importTeamSpeakIdentity"
                                    text: qsTr("Import identity...")
                                    enabled: root.network.ready && !root.remote
                                    onClicked: { teamSpeakIdentity.cancel(); teamSpeakIdentity.feedback = ""; identityFile.open() }
                                }
                            }
                            DetailText {
                                objectName: "teamSpeakIdentityUid"
                                text: teamSpeakIdentity.preview.uid || teamSpeakIdentity.currentUid
                                visible: text.length > 0
                                Accessible.name: qsTr("Identity ID")
                                font.pixelSize: Theme.fontSize(12); color: Theme.muted
                            }
                            Label {
                                visible: Boolean(teamSpeakIdentity.preview.uid)
                                text: qsTr("Replace your TeamSpeak identity? An active TeamSpeak connection will close.")
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                            }
                            RowLayout {
                                visible: Boolean(teamSpeakIdentity.preview.uid)
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                ActionButton { objectName: "cancelIdentityImport"; text: qsTr("Cancel"); onClicked: teamSpeakIdentity.cancel() }
                                ActionButton {
                                    objectName: "confirmIdentityImport"; text: qsTr("Import"); primary: true
                                    onClicked: teamSpeakIdentity.commit()
                                }
                            }
                            Label {
                                objectName: "identityImportFeedback"
                                text: teamSpeakIdentity.feedback; textFormat: Text.PlainText; visible: text.length > 0
                                color: teamSpeakIdentity.failed ? Theme.danger : Theme.muted
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                            }
                            FileDialog {
                                id: identityFile
                                objectName: "identityImportFile"
                                title: qsTr("Import identity...")
                                nameFilters: ["TeamSpeak (*.ini)"]
                                onAccepted: teamSpeakIdentity.prepare(selectedFile)
                                onRejected: teamSpeakIdentity.cancel()
                            }
                        }
                        Label { text: qsTr("Appearance"); font.weight: Font.DemiBold }
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: qsTr("Text size"); Layout.fillWidth: true; wrapMode: Text.Wrap }
                            ChoiceBox {
                                objectName: "textSizeChoice"
                                Layout.preferredWidth: Math.max(112, Theme.fontSize(64))
                                model: ["100%", "125%", "150%", "175%", "200%"]
                                currentIndex: Math.round((session.textScale - 100) / 25)
                                Accessible.name: qsTr("Text size")
                                onActivated: { session.setTextScale(100 + currentIndex * 25); currentIndex = Qt.binding(() => Math.round((session.textScale - 100) / 25)) }
                            }
                        }
                        OptionCheck {
                            objectName: "showInDock"
                            visible: Qt.platform.os === "osx"
                            text: qsTr("Show in Dock")
                            checked: root.voice.showInDock
                            onClicked: { root.voice.setShowInDock(checked); checked = Qt.binding(function() { return root.voice.showInDock }) }
                        }
                        ChoiceBox {
                            objectName: "themeChoice"
                            Layout.fillWidth: true
                            model: [qsTr("System (automatic)"), qsTr("Light"), qsTr("Dark")]
                            currentIndex: ["system", "light", "dark"].indexOf(root.voice.theme)
                            Accessible.name: qsTr("Theme")
                            onActivated: { root.voice.setTheme(["system", "light", "dark"][currentIndex]); currentIndex = Qt.binding(function() { return ["system", "light", "dark"].indexOf(root.voice.theme) }) }
                        }
                        ChoiceBox {
                            objectName: "paletteChoice"
                            Layout.fillWidth: true
                            model: [qsTr("Plum"), qsTr("Ocean"), qsTr("Forest"), qsTr("Graphite")]
                            currentIndex: ["plum", "ocean", "forest", "graphite"].indexOf(root.voice.palette)
                            Accessible.name: qsTr("Colour palette")
                            onActivated: { root.voice.setPalette(["plum", "ocean", "forest", "graphite"][currentIndex]); currentIndex = Qt.binding(function() { return ["plum", "ocean", "forest", "graphite"].indexOf(root.voice.palette) }) }
                        }
                        SettingToggle {
                            id: desktopNotificationSwitch
                            objectName: "desktopNotificationsToggle"
                            Layout.fillWidth: true
                            visible: !!root.notificationSettings && root.notificationSettings.supported
                            text: qsTr("Notifications")
                            checked: !!root.notificationSettings && root.notificationSettings.enabled
                            checkable: false
                            Accessible.role: Accessible.CheckBox
                            Accessible.checkable: true
                            // Qt resynchronizes this from checkable when assistive access starts.
                            Accessible.onCheckableChanged: if (!Accessible.checkable) Accessible.checkable = true
                            Accessible.checked: checked
                            enabled: !!root.notificationSettings && !root.notificationSettings.busy
                            Accessible.onPressAction: desktopNotificationSwitch.click()
                            Accessible.onToggleAction: desktopNotificationSwitch.click()
                            onClicked: root.notificationSettings.setEnabled(!root.notificationSettings.enabled)
                        }
                        Label {
                            objectName: "desktopNotificationsError"
                            Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                            text: root.notificationSettings ? root.notificationSettings.error : ""
                            visible: desktopNotificationSwitch.visible && text.length > 0
                            color: Theme.muted
                        }
                        ActionButton {
                            objectName: "cancelDesktopNotifications"
                            visible: desktopNotificationSwitch.visible && root.voice.desktopNotifications && !desktopNotificationSwitch.checked
                            text: qsTr("Cancel")
                            Accessible.name: desktopNotificationSwitch.text + ": " + text
                            onClicked: if (root.notificationSettings.setEnabled(false)) desktopNotificationSwitch.forceActiveFocus()
                        }
                        OptionCheck {
                            objectName: "showAddresses"
                            text: qsTr("Show address") + " (IP)"
                            checked: root.showAddresses
                            onClicked: {
                                root.voice.setShowAddresses(checked)
                                checked = Qt.binding(() => root.showAddresses)
                            }
                        }
                        OptionCheck { text: qsTr("Notification sounds"); checked: root.voice.eventSounds; onClicked: { root.voice.setEventSounds(checked); checked = Qt.binding(function() { return root.voice.eventSounds }) } }
                        component MotionChoice: RowLayout {
                            id: setting
                            required property string title
                            required property string value
                            required property string key
                            signal picked(string mode)
                            Layout.fillWidth: true
                            Label {
                                objectName: setting.key + "Label"; text: setting.title
                                Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                            }
                            ChoiceBox {
                                id: options
                                objectName: setting.key + "Choice"
                                implicitWidth: Math.max(112, Math.ceil(Math.max(onSize.advanceWidth, offSize.advanceWidth, systemSize.advanceWidth)) + leftPadding + rightPadding)
                                Layout.minimumWidth: implicitWidth
                                TextMetrics { id: onSize; font: options.font; text: options.model[0].label }
                                TextMetrics { id: offSize; font: options.font; text: options.model[1].label }
                                TextMetrics { id: systemSize; font: options.font; text: options.model[2].label }
                                textRole: "label"; valueRole: "value"
                                model: [{value: "on", label: qsTr("On")}, {value: "off", label: qsTr("Off")}, {value: "system", label: qsTr("System")}]
                                currentIndex: model.findIndex(item => item.value === setting.value)
                                Accessible.name: setting.title
                                onActivated: {
                                    setting.picked(currentValue)
                                    currentIndex = Qt.binding(() => options.model.findIndex(item => item.value === setting.value))
                                }
                            }
                        }
                        MotionChoice {
                            title: qsTr("Reduce motion"); key: "motion"; value: root.voice.motionMode
                            onPicked: mode => root.voice.setMotionMode(mode)
                        }
                        MotionChoice {
                            title: qsTr("Animate portraits"); key: "avatarAnimation"; value: root.voice.avatarAnimation
                            onPicked: mode => root.voice.setAvatarAnimation(mode)
                        }
                    }
                }
            }
        }
    }
    PanelDialog {
        id: remoteTargets
        objectName: "remoteTargetsDialog"
        property string error: ""
        readonly property var members: {
            if (!visible) return []
            const members = {}
            for (const entry of root.network.controllers) members[entry.id] = entry
            for (const channel of root.network.ownedChannels) {
                const owner = root.network.ownChannel(channel.id)
                if (owner) for (const entry of owner.hostClients) {
                    if (entry.id !== root.network.ownId) members[entry.id] = entry
                }
            }
            return Object.values(members).sort(function(a, b) { return a.name.localeCompare(b.name) || a.id.localeCompare(b.id) })
        }
        onOpened: error = ""
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(440, parent.width - 24)
        height: Math.min(520, parent.height - 24, remoteSetupContent.implicitHeight + topPadding + bottomPadding + header.implicitHeight + footer.implicitHeight)
        modal: true; title: qsTr("Remote control"); buttons: Dialog.Close
        contentItem: ScrollView {
            id: remoteSetupScroll
            contentWidth: availableWidth; clip: true
            ColumnLayout {
                id: remoteSetupContent
                width: remoteSetupScroll.availableWidth; spacing: 12
                Label {
                    text: qsTr("PTT, chat and room controls. Uses the controlled device's microphone.")
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: Theme.fontSize(12)
                }
                Label { text: qsTr("Allow remote control"); font.bold: true }
                Label { text: qsTr("This device") + ": " + root.voice.userName; textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted }
                Label {
                    objectName: "remoteClientsEmpty"
                    visible: remoteTargets.members.length === 0
                    text: qsTr("Connect the other device to one of your rooms, then allow it here.")
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
                }
                Repeater {
                    model: remoteTargets.members
                    delegate: OptionCheck {
                        required property var modelData
                        objectName: "remotePermission_" + modelData.id
                        text: modelData.name
                        Layout.fillWidth: true
                        implicitHeight: Math.max(32, contentItem.implicitHeight)
                        checked: root.network.controllers.some(function(p) { return p.id === modelData.id && p.remote })
                        onClicked: {
                            remoteTargets.error = root.changeRemoteAccess(modelData.id)
                        }
                    }
                }
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
                Label { text: qsTr("Control a device"); font.bold: true }
                Label {
                    objectName: "remoteTargetsEmpty"
                    visible: root.network.remoteOffers.length === 0
                    text: qsTr("On the other device, open Settings > Input > Remote control and allow this device.")
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
                }
                Repeater {
                    model: root.network.remoteOffers
                    delegate: ActionButton {
                        required property var modelData
                        objectName: "remoteTarget_" + modelData.id
                        text: modelData.ownerName || modelData.name; glyph: "remote"; Layout.fillWidth: true; horizontalAlignment: Text.AlignLeft
                        onClicked: root.controlDevice(modelData.id)
                    }
                }
                Label { visible: remoteTargets.error.length > 0; text: remoteTargets.error; textFormat: Text.PlainText; color: Theme.danger; Layout.fillWidth: true; wrapMode: Text.Wrap }
            }
        }
    }
    DetailPane {
        id: channelInfo
        objectName: "channelInfoDialog"
        // The host-list shortcut shares the dialog's lookup and permission
        // checks without changing the room selected in any other menu.
        property string quickRoom: ""
        readonly property string linkRoom: quickRoom || root.selectedHost
        readonly property var linkOwner: quickRoom ? root.inspectedOwner : root.selectedOwner
        property var addresses: []
        property bool reveal:false
        property bool lookup:false
        property string publicDetected:""
        readonly property bool hasPublicIPv4:addresses.some(endpoint=>!endpoint.startsWith("[") && root.network.channelInvitation(linkRoom,endpoint)["public"])
        Connections {
            target:root.network
            function onPublicAddressFound(hostId,endpoint) {
                if(hostId!==channelInfo.linkRoom || !channelInfo.lookup)return
                channelInfo.publicDetected=endpoint
                channelInfo.lookup=false
                if(channelInfo.quickRoom)share.requestCopy()
            }
        }
        property string accessFilter: ""
        readonly property bool inbox:accessFilter==="inbox"
        property var rights: ({})
        readonly property bool authorized: !!rights.moderate
        readonly property bool configure: !!rights.configure
        function apply(command,value) {
            const ok=root.network.manageRoom(root.selectedHost,command,String(value))
            if (!ok) root.showNotice(qsTr("Room unavailable"))
            return ok
        }
        readonly property bool managing: inbox || (authorized && accessFilter!=="")
        function refreshRights() {
            if(!opened && !quickRoom)return
            const prior=rights.dyndns||""
            rights=root.network.roomManagement(linkRoom)
            if(!opened)return
            if(publicEndpoint.text===prior || publicEndpoint.text.trim().toLowerCase()===rights.dyndns)
                publicEndpoint.text=rights.dyndns||""
        }
        Connections {
            target:channelInfo.opened || channelInfo.quickRoom ? (channelInfo.linkOwner || root.network) : null
            function onRoomAccessChanged() { channelInfo.refreshRights() }
            function onStateChanged() { if (channelInfo.linkOwner) channelInfo.refreshRights() }
        }
        readonly property var entry: root.channelList.find(function(h) { return h.id === channelInfo.linkRoom }) || ({})
        readonly property bool manageable: !!linkOwner
        title: inbox ? qsTr("Join request")+" · "+root.network.requests.length : entry.name || qsTr("Room info")
        property string section: ""
        function toggle(name) {
            if(endpointsExpanded)publicEndpoint.text=rights.dyndns||""
            section=section===name ? "" : name
            internetHelp.visible=false
        }
        function loadDetails() {
            if (!quickRoom && (!opened || managing)) return
            addresses = root.network.channelAddresses(linkRoom)
            if(linkOwner?.hosting && !hasPublicIPv4)
                lookup=root.network.lookupPublicAddress(linkRoom)
            if(opened)channelInfoScroll.contentItem.contentY=0
        }
        function clearInvitation() {
            if(lookup)root.network.lookupPublicAddress("")
            lookup=false;share.copyPending=false;share.copied=false
            addresses=[];publicDetected="";rights=({});quickRoom=""
        }
        function copyCurrentRoom() {
            clearInvitation()
            quickRoom=root.inspectedHost
            refreshRights();loadDetails()
            if(!lookup)share.requestCopy()
        }
        readonly property bool endpointsExpanded:section==="link"
        readonly property bool networkDetails:internetHelp.visible && (endpointsExpanded || !share.visible)
        onShown: {
            if(quickRoom)clearInvitation()
            refreshRights();loadDetails()
            publicEndpoint.text=rights.dyndns||""
            section=""
        }
        onClosed:{
            memberPermissions.close()
            section="";clearInvitation();accessFilter="";accessSearch.clear()
            publicEndpoint.clear();channelInfo.reveal=false;internetHelp.visible=false
        }
        contentItem: Item {
          ColumnLayout {
            id:accessPanel
            anchors.fill:parent
            visible:channelInfo.managing
            spacing:8
            readonly property var rows: {
                if(!visible || !channelInfo.opened)return []
                if(channelInfo.inbox)return root.network.requests
                const visitors=(root.selectedOwner?.roomAccess||channelInfo.rights.members||[]).slice()
                const controllers=root.selectedOwner?root.network.controllers:[]
                if(controllers.length) {
                    const ids=new Set(visitors.map(v=>v.id))
                    for(const c of controllers) if(!ids.has(c.id)) visitors.push(c)
                }
                const rank=p=>p.online?0:p.pending?1:p.kicked?2:p.blocked?3:4
                return visitors.sort((a,b)=>rank(a)-rank(b)||a.name.localeCompare(b.name)||a.id.localeCompare(b.id))
            }
            readonly property var filters:[
                ["all","person",qsTr("Show all %1 members").arg(rows.length)],
                ["pending","signal",qsTr("Pending")],["approved","check",qsTr("Access approved")],
                ["builder","furnish",qsTranslate("Studio","Builders")],
                ["blocked","ban",qsTr("Blocked devices")],["kicked","leave",qsTr("Kicked")]
            ]
            RowLayout {
                Layout.fillWidth:true;spacing:4
                ActionButton {
                    objectName:"accessInfo";visible:!channelInfo.inbox;text:qsTr("Room info");glyph:"info";iconOnly:true;flat:true
                    onClicked:{channelInfo.accessFilter="";accessSearch.clear();if(!channelInfo.addresses.length)channelInfo.loadDetails()}
                }
                EntryField {
                    id:accessSearch;objectName:"accessSearch";Layout.fillWidth:true;Layout.minimumWidth:30
                    placeholderText:"@ · ID";Accessible.name:qsTr("Manage member")
                    onTextEdited:accessList.positionViewAtBeginning()
                    leftPadding:34;rightPadding:32
                    Glyph {x:9;anchors.verticalCenter:parent.verticalCenter;symbol:"search";color:Theme.muted}
                    ActionButton {
                        anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                        text:qsTr("Close");visible:!!accessSearch.text;flat:true;iconOnly:true;glyph:"close"
                        onClicked:accessSearch.clear()
                    }
                }
            }
            RowLayout {
                Layout.fillWidth:true;spacing:4;visible:!channelInfo.inbox
                Repeater {
                    model:accessPanel.filters
                    ActionButton {
                        id:filterButton
                        required property var modelData
                        readonly property string kind:modelData[0]
                        readonly property int total:kind==="all"?accessPanel.rows.length:accessPanel.rows.filter(v=>v[kind]).length
                        objectName:"accessFilter_"+kind
                        implicitWidth:38;implicitHeight:51
                        Layout.fillWidth:true;Layout.minimumWidth:30;padding:3
                        checked:channelInfo.accessFilter===kind
                        text:modelData[2];Accessible.name:text+" · "+total
                        ToolTip.text:Accessible.name;ToolTip.visible:hovered||visualFocus;ToolTip.delay:350
                        onClicked:{channelInfo.accessFilter=kind;accessList.positionViewAtBeginning()}
                        contentItem:Column {
                            spacing:1
                            Glyph {
                                anchors.horizontalCenter:parent.horizontalCenter;symbol:filterButton.modelData[1]
                                color:filterButton.checked ? Theme.accent : filterButton.total && filterButton.kind==="pending"?Theme.warning:Theme.text
                            }
                            Label {
                                anchors.horizontalCenter:parent.horizontalCenter;text:filterButton.total
                                color:filterButton.checked?Theme.accent:Theme.muted;font.weight:Font.DemiBold;font.pixelSize:Theme.fontSize(12)
                            }
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth:true;elide:Text.ElideRight;font.weight:Font.DemiBold
                visible:!channelInfo.inbox && channelInfo.accessFilter!=="all"
                text:accessPanel.filters.find(f=>f[0]===channelInfo.accessFilter)?.[2]||""
                color:Theme.muted;font.pixelSize:Theme.fontSize(12)
            }
            ListView {
                id:accessList;objectName:"accessList"
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;reuseItems:true
                boundsBehavior:Flickable.StopAtBounds;spacing:3
                readonly property var matches:{
                    const find=accessSearch.text.trim().toLowerCase(), role=channelInfo.accessFilter
                    return accessPanel.rows.filter(v=>(role==="all"||role==="inbox"||!!v[role]) &&
                        (!find || v.name.toLowerCase().includes(find) || v.id.includes(find) ||
                         (v.hostName||"").toLowerCase().includes(find)))
                }
                onMatchesChanged:{
                    // Keep the first visible guest anchored when a request arrives above it.
                    const row=atYBeginning ? null : itemAt(width/2,contentY+spacing)
                    const before=row ? row.y-contentY : 0
                    const index=row ? matches.findIndex(v=>v.id===row.uid && (!v.hostId || v.hostId===row.roomId)) : -1
                    model=matches
                    if(index<0)positionViewAtBeginning()
                    else {
                        positionViewAtIndex(index,ListView.Beginning)
                        contentY=Math.max(originY,Math.min(originY+contentHeight-height,contentY-before))
                    }
                }
                ScrollBar.vertical: ScrollBar {}
                Label {anchors.centerIn:parent;visible:!accessList.count;text:qsTr("No matches");color:Theme.muted}
                delegate:Rectangle {
                    id:accessRow
                    required property var modelData
                    readonly property var person:modelData
                    readonly property string uid:person.id
                    readonly property string roomId:channelInfo.inbox ? person.hostId : root.selectedHost
                    readonly property bool pending:channelInfo.inbox || !!person.pending
                    readonly property string key:roomId+"_"+uid
                    property string pressedKey:""
                    function decide(allow) {
                        if(!pressedKey || pressedKey===key)root.decideRequest(uid,roomId,allow)
                        pressedKey=""
                    }
                    width:accessList.width-7;height:Math.max(54,nameBlock.implicitHeight+12)
                    radius:Theme.controlRadius;color:pending?Theme.raised:Theme.background
                    RowLayout {
                        anchors.fill:parent;anchors.leftMargin:8;anchors.rightMargin:4;spacing:3
                        VoiceAvatar {
                            Layout.preferredWidth:32;Layout.preferredHeight:32;Layout.rightMargin:4
                            identity:accessRow.uid;name:accessRow.person.name;avatar:accessRow.person.avatarId||"mossling"
                            circular:true;animated:false;online:accessRow.pending || !!accessRow.person.online
                        }
                        ColumnLayout {
                            id:nameBlock;Layout.fillWidth:true;Layout.minimumWidth:12;spacing:1
                            Label {
                                text:accessRow.person.name;textFormat:Text.PlainText
                                Layout.fillWidth:true;elide:Text.ElideRight;font.weight:Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth:true;elide:Text.ElideRight;font.pixelSize:Theme.fontSize(11)
                                color:accessRow.person.blocked?Theme.danger:Theme.muted
                                textFormat:Text.PlainText
                                text:channelInfo.inbox?accessRow.person.hostName:accessRow.pending?qsTr("Pending"):accessRow.person.blocked?qsTr("Blocked"):
                                    accessRow.person.kicked?qsTr("Kicked"):accessRow.person.admin||accessRow.person.owner?"Admin":accessRow.person.builder?qsTranslate("Studio","Builders"):
                                    accessRow.person.online?qsTr("Online"):accessRow.person.approved?qsTr("Access approved"):qsTr("Remote control")
                            }
                        }
                        ActionButton {
                            objectName:"accessDeny_"+accessRow.key;visible:accessRow.pending
                            text:qsTr("Deny");glyph:"close";destructive:true;flat:true;iconOnly:true
                            Accessible.name:text+" · "+accessRow.person.name+" · "+(accessRow.person.hostName||channelInfo.title)
                            onPressed:accessRow.pressedKey=accessRow.key
                            onCanceled:accessRow.pressedKey=""
                            onClicked:accessRow.decide(false)
                        }
                        ActionButton {
                            objectName:"accessAllow_"+accessRow.key;visible:accessRow.pending
                            text:qsTr("Allow");glyph:"check";primary:true;iconOnly:true
                            Accessible.name:text+" · "+accessRow.person.name+" · "+(accessRow.person.hostName||channelInfo.title)
                            onPressed:accessRow.pressedKey=accessRow.key
                            onCanceled:accessRow.pressedKey=""
                            onClicked:accessRow.decide(true)
                        }
                        ActionButton {
                            objectName:"memberRights_"+accessRow.uid
                            visible:!accessRow.pending && !accessRow.person.owner && !accessRow.person.blocked &&
                                ((!!channelInfo.rights.admin && (accessRow.person.approved || (!root.remote && channelInfo.rights.owner && accessRow.person.admin))) ||
                                 (!!root.selectedOwner && root.network.controllers.some(p=>p.id===accessRow.uid)))
                            text:qsTr("Manage member");glyph:"shield";iconOnly:true;flat:true
                            Accessible.name:text+" · "+accessRow.person.name
                            onClicked:memberPermissions.present(accessRow.uid,accessRow.roomId)
                        }
                        ActionButton {
                            objectName:"unblock_"+accessRow.uid;visible:!!accessRow.person.blocked
                            text:qsTr("Unblock");glyph:"reset";iconOnly:true;flat:true
                            onClicked:root.network.manageRoom(accessRow.roomId,"unban",accessRow.uid)
                        }
                        ActionButton {
                            objectName:"manageMember_"+accessRow.uid
                            visible:!accessRow.person.blocked
                            text:qsTr("Inspect");glyph:"more";iconOnly:true;flat:true
                            onClicked:{
                                if(accessRow.pending)root.inspectJoin(accessRow.uid,accessRow.roomId)
                                else root.memberOptions(accessRow.person,root.selectedHost,true)
                            }
                        }
                    }
                }
            }
          }
          ScrollView {
            anchors.fill:parent;visible:!channelInfo.managing
            id: channelInfoScroll
            objectName: "channelInfoScroll"
            contentWidth: availableWidth; clip: true
            ColumnLayout {
                width: channelInfoScroll.availableWidth
                spacing: 5
                ColumnLayout {
                    id:share
                    spacing:8
                    visible:!!target.link || (channelInfo.authorized && !!channelInfo.addresses.length)
                    Layout.fillWidth:true
                    // On the first visit the roster can arrive after the chat opens.
                    readonly property string deviceId:channelInfo.entry.deviceId || ""
                    readonly property var target:{
                        const rights=channelInfo.rights
                        if ((!channelInfo.opened && !channelInfo.quickRoom) || !channelInfo.addresses.length || (!channelInfo.manageable && !deviceId)) return ({})
                        if (["teamspeak","mumble"].includes(channelInfo.entry.protocol)) return ({})
                        const addresses=channelInfo.publicDetected ? [channelInfo.publicDetected,...channelInfo.addresses] : channelInfo.addresses
                        return root.network.roomInvitation(channelInfo.linkRoom,addresses)
                    }
                    readonly property bool invited:!!target.meeting
                    property bool copyPending:false
                    property bool copied:false
                    function unavailable(){
                        copyPending=false
                        if(channelInfo.quickRoom)channelInfo.clearInvitation()
                        root.showNotice(qsTr("Room unavailable"))
                    }
                    function requestCopy(){
                        if(!clipboardLink.text){unavailable();return}
                        if(!channelInfo.rights.admin || invited){copyLink();return}
                        copyPending=true
                        if(!root.network.manageRoom(channelInfo.linkRoom,"meeting"))unavailable()
                    }
                    function copyLink(){
                        copyPending=false
                        clipboardLink.selectAll();clipboardLink.copy();clipboardLink.deselect()
                        copied=true
                    }
                    onInvitedChanged:if(invited && copyPending)Qt.callLater(function(){
                        if(copyPending && invited)share.copyLink()
                    })
                    Timer {
                        interval:2000;running:share.copied
                        onTriggered:if(channelInfo.quickRoom)channelInfo.clearInvitation();else share.copied=false
                    }
                    Timer {interval:5000;running:share.copyPending;onTriggered:share.unavailable()}
                    RowLayout {
                        Layout.fillWidth:true
                        TextEdit {
                            id:clipboardLink;visible:false;readOnly:true
                            text:share.target.meeting||share.target.link||""
                            onTextChanged:share.copied=false
                        }
                        ActionButton {
                            objectName:"copyRoomLink";glyph:share.copied?"check":"copy";text:qsTr("Copy invitation link")
                            primary:true;Layout.fillWidth:true;Layout.minimumWidth:48;implicitHeight:46;enabled:!!clipboardLink.text && !share.copyPending && !channelInfo.lookup && !publicEndpoint.dirty
                            onClicked:share.requestCopy()
                        }
                        ActionButton {
                            objectName:"inviteEndpoints";text:qsTr("Invitation")+" · "+qsTr("Settings")
                            glyph:"more";checked:channelInfo.endpointsExpanded;iconOnly:true
                            implicitWidth:46;implicitHeight:46
                            onClicked:channelInfo.toggle("link")
                        }
                    }
                    Label {
                        objectName:"inviteReach"
                        Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.muted;font.pixelSize:Theme.fontSize(12)
                        text:channelInfo.lookup ? "…" : !share.target.link ? qsTr("Room unavailable")
                            : share.target["public"] ? qsTr("Internet access not verified") : qsTr("Local network only")
                    }
                    ActionButton {
                        objectName:"revokeMeeting";visible:!!channelInfo.rights.admin && channelInfo.endpointsExpanded && share.invited
                        text:qsTr("Invitation")+" · "+qsTr("Remove");glyph:"close";flat:true;destructive:true
                        onClicked:if(!root.network.manageRoom(root.selectedHost,"revoke"))root.showNotice(qsTr("Room unavailable"))
                    }
                }
                ColumnLayout {
                    visible:!root.remote && channelInfo.endpointsExpanded && !!channelInfo.rights.owner
                    Layout.fillWidth:true;spacing:4
                    RowLayout {
                        Layout.fillWidth:true
                        Label {text:"DynDNS"}
                        EntryField {
                            id:publicEndpoint;objectName:"publicEndpoint"
                            readonly property bool dirty:!!channelInfo.rights.owner && text.trim()!==(channelInfo.rights.dyndns||"")
                            readonly property bool valid:{
                                const name=text.trim()
                                if(!name)return true
                                const target=root.network.channelInvitation(root.selectedHost,name)
                                return target.protocol==="DNS" && !!target["public"] && !name.split(":")[0].toLowerCase().endsWith(".localhost")
                            }
                            Layout.fillWidth:true;Layout.minimumWidth:48;maximumLength:300
                            placeholderText:"voice.example.org"
                            Accessible.name:"DynDNS"
                            onAccepted:if(saveDns.enabled)saveDns.clicked()
                        }
                        ActionButton {
                            id:saveDns;objectName:"saveDns";glyph:"check";text:qsTr("Save");iconOnly:true
                            enabled:publicEndpoint.dirty && publicEndpoint.valid
                            onClicked:if(!root.network.manageRoom(root.selectedHost,"dyndns",publicEndpoint.text.trim()))
                                root.showNotice(qsTr("Room unavailable"))
                        }
                    }
                    Label {
                        visible:!publicEndpoint.valid
                        Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.danger
                        text:qsTranslate("LocalChannel","The room address or device identity is invalid.")
                    }
                    Label {
                        visible:channelInfo.manageable
                        text:qsTr("ifconfig.me sees your IP. Invitations are reversible.")
                        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:Theme.fontSize(12);color:Theme.muted
                    }
                }
                RoomRow {
                    objectName:"internetHelpToggle";visible:channelInfo.endpointsExpanded || (!share.visible && !!channelInfo.addresses.length)
                    text:qsTr("Internet access");glyph:"link";checked:channelInfo.networkDetails
                    onClicked:internetHelp.visible=!internetHelp.visible
                }
                Invitation {
                    details:share.visible ? share.target : channelInfo.addresses.length
                        ? root.network.channelInvitation(root.selectedHost,channelInfo.addresses[0]) : ({})
                    visible:!!details.code && (!details.link || channelInfo.networkDetails)
                }
                Repeater {
                    model:channelInfo.addresses
                    delegate:ColumnLayout {
                        id:line
                        required property string modelData
                        Layout.fillWidth:true;spacing:1
                        RowLayout {
                            visible:root.showAddresses && (channelInfo.endpointsExpanded || !share.visible) && (channelInfo.manageable || channelInfo.reveal)
                            Layout.fillWidth:true
                            DetailText {
                                id:addressText;objectName:"channelAddress"
                                text:parent.visible?line.modelData:"";color:Theme.muted;Accessible.name:qsTr("Address")
                            }
                            ActionButton {objectName:"copyChannelAddress";text:qsTr("Copy address");glyph:"copy";iconOnly:true;flat:true
                                onClicked:{addressText.selectAll();addressText.copy();addressText.deselect()}}
                        }
                    }
                }
                ActionButton {
                    flat:true;text:qsTr("Show address");glyph:"eye";iconOnly:true
                    visible:root.showAddresses && (channelInfo.endpointsExpanded || !share.visible) && channelInfo.addresses.length>0 && !channelInfo.manageable && !channelInfo.reveal
                    onClicked:channelInfo.reveal=true
                }
                DetailText { objectName: "channelIdentity"; visible:root.showAddresses && (channelInfo.endpointsExpanded || channelInfo.networkDetails); text: channelInfo.entry.id || ""; color: Theme.muted; font.pixelSize: Theme.fontSize(11); Accessible.name: qsTr("Room ID") }
                ColumnLayout {
                    id: internetHelp
                    objectName: "internetHelp"
                    visible: false; Layout.fillWidth: true; spacing: 8
                    DetailText { text: qsTr("Share a DNS name such as my-channel.duckdns.org:%1. Your router or DDNS provider keeps its IP address updated; SquadSpeak resolves the name again when reconnecting.").arg(channelInfo.entry.port || 48763); color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                    DetailText { objectName: "internetPortHelp"; text: qsTr("On the host's router, forward %2 port %1 to the host and allow it through the firewall. Set a room password.").arg(channelInfo.entry.port || 48763).arg("TCP/UDP"); color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                    DetailText { text: qsTr("DDNS cannot bypass CGNAT. If your provider shares the public IP, use a private VPN on all participating devices or a publicly reachable server."); color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                    RowLayout {
                        ActionButton { objectName: "ddnsHelp"; text: "DuckDNS"; flat: true; onClicked: Qt.openUrlExternally("https://www.duckdns.org/why.jsp") }
                        ActionButton { objectName: "vpnHelp"; text: "Tailscale"; flat: true; onClicked: Qt.openUrlExternally("https://tailscale.com/kb/1017/install") }
                    }
                }
                Rectangle {
                    visible:share.visible
                    Layout.fillWidth:true;Layout.topMargin:10;Layout.bottomMargin:4
                    implicitHeight:1;color:Qt.alpha(Theme.border,.55)
                }
                Label { visible: !channelInfo.manageable; text: channelInfo.entry.online ? qsTr("Access approved") : root.accessLabel(channelInfo.entry.access) || qsTr("Saved room"); color: Theme.muted; Layout.fillWidth: true; wrapMode: Text.Wrap }
                RoomRow { glyph:"receiver"; objectName: "joinChannel"; text: qsTr("Join"); visible: root.activeHost !== root.selectedHost; enabled: root.network.ready && root.activeHost !== root.selectedHost; onClicked: root.joinHost(root.selectedHost) }
                RoomRow {
                    objectName: "managePrivateMessages"; glyph: "chat"
                    text: qsTr("Messages")
                    visible: root.privateChatsForHost(root.selectedHost).length > 0
                    onClicked: { privateMessages.hostId = root.selectedHost; privateMessages.hostDeviceId = root.privateDeviceForHost(root.selectedHost); privateMessages.open() }
                }
                RoomRow {
                    objectName:"roomAccess";visible:channelInfo.authorized && !(root.studioSelected && root.selectedHost===root.activeHost)
                    glyph:"shield";text:qsTr("Manage member")
                    onClicked:channelInfo.accessFilter="all"
                }
                RadioTransport { visible:radio.enabled && !channelInfo.manageable && !!channelInfo.rights.radio }
                RoomRow {
                    objectName:"devicePreferences"
                    text:qsTr("Settings for this device");glyph:"headphones"
                    checked:channelInfo.section==="device";onClicked:channelInfo.toggle("device")
                }
                ColumnLayout {
                    Layout.fillWidth:true;spacing:10;visible:channelInfo.section==="device"
                    OptionCheck {
                        objectName: "channelInfoAutoJoin"
                        visible: !root.remote; enabled: !root.remote
                        text: qsTr("Auto-join")
                        checked: !!channelInfo.entry.autoJoin
                        onClicked: { root.network.setAutoJoin(root.selectedHost, checked); checked = Qt.binding(function() { return !!channelInfo.entry.autoJoin }) }
                    }
                    Label { visible: root.remote; text: channelInfo.entry.autoJoin ? qsTr("Auto-join enabled") : qsTr("Auto-join disabled"); color: Theme.muted; Layout.fillWidth: true; wrapMode: Text.Wrap }
                    Label { visible: !channelInfo.manageable && (channelInfo.entry.lifetimeDays || 0) > 0; text: qsTr("New messages: %1 days").arg(channelInfo.entry.lifetimeDays || 1); color: Theme.muted; Layout.fillWidth: true; wrapMode: Text.Wrap }
                    Item {
                        Layout.fillWidth: true
                        id: channelMusic
                        implicitWidth: 240; implicitHeight: visible ? musicControls.implicitHeight + 24 : 0
                        readonly property string musicId: {
                            const entry = root.channelList.find(function(h) { return h.id === root.selectedHost })
                            return entry && entry.musicId ? entry.musicId : ""
                        }
                        visible: !root.remote && musicId.length > 0
                        RoomVolume {
                            id: musicControls
                            anchors.fill: parent; anchors.margins: 12
                            musicId: channelMusic.musicId
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        id: channelTranslation
                        objectName: "channelTranslationControls"
                        implicitHeight: visible ? translationRows.implicitHeight + 20 : 0
                        visible: root.language.available && !root.remote
                        readonly property var preferences: { root.language.revision; return root.language.channelPreferences(root.selectedHost) }
                        function save(key, value) {
                            const next = Object.assign({}, preferences)
                            next[key] = value
                            return root.language.configureChannel(root.selectedHost, !!next.messages, next.outgoing || "", !!next.voice, next.voiceTarget || "")
                        }
                        ColumnLayout {
                            id: translationRows
                            anchors.fill: parent; anchors.margins: 10; spacing: 6
                            Label {
                                objectName: "translationExperimental"
                                Layout.fillWidth: true
                                text: qsTranslate("LocalLanguage", "Translation (experimental)")
                                wrapMode: Text.Wrap
                                color: Theme.muted
                            }
                            Repeater {
                                model: [
                                    { key: "messages", target: "outgoing", label: qsTranslate("LocalLanguage", "Translate messages"), choice: qsTranslate("LocalLanguage", "Original text") },
                                    { key: "voice", target: "voiceTarget", label: qsTranslate("LocalLanguage", "Translated voice"), choice: qsTr("App language") }
                                ]
                                RowLayout {
                                    id: translationRow
                                    required property var modelData
                                    Layout.fillWidth: true; spacing: 8
                                    visible: modelData.key === "messages" || root.language.speechAvailable
                                    OptionCheck {
                                        objectName: translationRow.modelData.key === "messages" ? "channelTranslateMessages" : "channelTranslateVoice"
                                        Layout.fillWidth: true
                                        text: translationRow.modelData.label
                                        checked: !!channelTranslation.preferences[translationRow.modelData.key]
                                        enabled: root.language.available && (translationRow.modelData.key === "messages" || root.language.speechAvailable)
                                        onClicked: { channelTranslation.save(translationRow.modelData.key, checked); checked = Qt.binding(function() { return !!channelTranslation.preferences[translationRow.modelData.key] }) }
                                    }
                                    ChoiceBox {
                                        objectName: translationRow.modelData.key === "messages" ? "channelOutgoingLanguage" : "channelVoiceLanguage"
                                        Layout.preferredWidth: 150
                                        model: [{id: "", name: translationRow.modelData.choice}].concat(root.language.languages)
                                        textRole: "name"; valueRole: "id"
                                        currentIndex: Math.max(0, model.findIndex(function(item) { return item.id === (channelTranslation.preferences[translationRow.modelData.target] || "").split("-")[0] }))
                                        enabled: root.language.available && !!channelTranslation.preferences[translationRow.modelData.key]
                                        Accessible.name: translationRow.modelData.key === "messages" ? qsTr("Send in") : qsTr("Hear in")
                                        ToolTip.visible: hovered; ToolTip.text: Accessible.name; ToolTip.delay: 1000
                                        onActivated: channelTranslation.save(translationRow.modelData.target, currentValue)
                                    }
                                }
                            }
                        }
                    }
                }
                RoomRow {
                    objectName:"roomPreferences";visible:!root.remote || channelInfo.configure
                    text:qsTr("Room")+" · "+qsTr("Settings");glyph:"settings"
                    checked:channelInfo.section==="room";onClicked:channelInfo.toggle("room")
                }
                ColumnLayout {
                    Layout.fillWidth:true;spacing:10;visible:channelInfo.section==="room"
                    EntryField {
                        objectName: "channelName"; Layout.fillWidth: true
                        visible: channelInfo.configure; enabled: channelInfo.configure
                        text: channelInfo.rights.name || channelInfo.entry.name || ""; Accessible.name: qsTr("Room name")
                        onEditingFinished: {
                            if (channelInfo.configure && text!==channelInfo.rights.name) channelInfo.apply("rename",text)
                            text = Qt.binding(function() { return channelInfo.rights.name || channelInfo.entry.name || "" })
                        }
                    }
                    ColumnLayout {
                        objectName: "hostPage"
                        visible: channelInfo.configure
                        enabled: channelInfo.configure
                        Layout.fillWidth: true; spacing: 12
                        Label { visible: channelInfo.manageable; text: root.managedHost.hosting ? qsTr("Hosting") : qsTr("Room unavailable"); color: Theme.muted; wrapMode: Text.Wrap; Layout.fillWidth: true }
                        Repeater {
                            model: channelInfo.manageable ? root.managedHost.pausedGames : []
                            delegate: RowLayout {
                                id: paused
                                required property var modelData
                                readonly property string title: ArcadeInfo.title(modelData.game) + " · " + modelData.name
                                Layout.fillWidth: true
                                Label {
                                    text: "Ⅱ  " + qsTr("Reconnecting: %1").arg(paused.title)
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                }
                                ActionButton {
                                    objectName: "stopPaused_" + paused.modelData.id
                                    text: qsTr("Stop")
                                    Accessible.name: text + " · " + paused.title
                                    glyph: "stop"
                                    destructive: true
                                    onClicked: channelInfo.apply("stopGame",paused.modelData.id)
                                }
                            }
                        }
                        Label { objectName: "channelConfiguration"; text: !!channelInfo.rights.protected ? qsTr("Password required") : qsTr("No password"); color: Theme.muted }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: channelInfo.manageable
                            Label { text: qsTr("Port"); Layout.fillWidth: true }
                            SpinBox { background: Rectangle { radius: Theme.controlRadius; color: Theme.input; border.color: parent.activeFocus ? Theme.accent : Theme.border }
                                up.indicator: Rectangle { x: parent.width - width; height: parent.height; width: 24; radius: Theme.controlRadius; color: Theme.raised; Glyph { anchors.centerIn: parent; symbol: "plus"; width: 12; height: 12 } }
                                down.indicator: Rectangle { height: parent.height; width: 24; radius: Theme.controlRadius; color: Theme.raised; Rectangle { anchors.centerIn: parent; width: 8; height: 1; color: Theme.text } }
                                id: hostPort; objectName: "hostPort"; from: 1; to: 65535; editable: true; value: root.managedHost.configuredPort; textFromValue: function(value) { return value.toString() }; valueFromText: function(text) { return /^\d+$/.test(text) ? Number(text) : value }; Accessible.name: qsTr("Host port") }
                            ActionButton { objectName: "saveHostPort"; text: qsTr("Apply port"); glyph: "check"; iconOnly: true; enabled: hostPort.value !== root.managedHost.configuredPort; onClicked: root.managedHost.setConfiguredPort(hostPort.value) }
                        }
                        Label { visible: channelInfo.manageable; text: qsTr("Port changes apply after restart."); color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                        RowLayout {
                            Layout.fillWidth: true
                            Label { objectName: "messageLifetimeLabel"; text: qsTr("Keep new messages"); Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.WordWrap }
                            ChoiceBox {
                                objectName: "messageLifetime"
                                Layout.preferredWidth: 128
                                property var durations: channelInfo.rights.supporter ? [1, 7, 30, 90, 180, 360] : [1, 7, 30]
                                model: channelInfo.rights.supporter
                                    ? [qsTr("24 hours"), qsTr("7 days"), qsTr("30 days"), qsTr("90 days"), qsTr("180 days"), qsTr("360 days")]
                                    : [qsTr("24 hours"), qsTr("7 days"), qsTr("30 days")]
                                currentIndex: durations.indexOf(channelInfo.rights.lifetime)
                                Accessible.name: qsTr("New message lifetime")
                                onActivated: { channelInfo.apply("lifetime",durations[currentIndex]); currentIndex = Qt.binding(function() { return durations.indexOf(channelInfo.rights.lifetime) }) }
                            }
                        }
                        RowLayout {
                            ActionButton { objectName: "editHostPassword"; text: qsTr("Password"); enabled: (!root.selectedOwner || !root.managedHost.passwordBusy); onClicked: hostPassword.open() }
                        }
                        Label { text: qsTr("System bot name"); font.weight: Font.DemiBold; Layout.fillWidth: true; wrapMode: Text.Wrap }
                        RowLayout {
                            Layout.fillWidth: true
                            EntryField { id: systemBotName; objectName: "systemBotName"; Layout.fillWidth: true; text: channelInfo.rights.bot || ""; placeholderText: qsTr("System bot name"); Accessible.name: placeholderText; maximumLength: 128; onAccepted: channelInfo.apply("bot",text) }
                            ActionButton { objectName: "saveSystemBotName"; text: qsTr("Save"); onClicked: channelInfo.apply("bot",systemBotName.text) }
                        }
                        Label { visible:channelInfo.manageable && !!root.hostRadio?.active; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted; text: root.radioStateText; textFormat: Text.PlainText }
                        OptionCheck { text: qsTr("Allow new join requests"); checked: !!channelInfo.rights.requests; onClicked: { channelInfo.apply("requests",checked?"1":"0"); checked = Qt.binding(function() { return !!channelInfo.rights.requests }) } }
                        Label { visible:channelInfo.manageable; text: root.managedHost.status; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true; color: Theme.muted }
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border; visible: !root.remote && root.selectedHost !== root.network.ownId; height: visible ? implicitHeight : 0 }
                    ActionButton { Layout.fillWidth: true; flat: true; horizontalAlignment: Text.AlignLeft; objectName: "removeChannelMenuItem"; destructive: true; text: root.channelList.some(function(c) { return c.id === root.selectedHost && (c.protocol === "teamspeak" || c.protocol === "mumble") }) ? qsTr("Remove server") : qsTr("Remove room"); visible: !root.remote && root.selectedHost !== root.network.ownId; onClicked: root.selectedOwner ? removeOwnChannel.open() : root.network.removeChannel(root.selectedHost) }
                }
            }
          }
        }
    }

    DetailPane {
        id: requestInfo
        property string revealedFor:""
        readonly property bool revealed:!!entry.id && entry.id===revealedFor
        objectName: "requestInfoDialog"
        title: root.inspectedRequestId ? qsTr("Join request") : qsTr("Inspect")
        readonly property var entry: root.inspectedRequestId ? root.network.requests.find(function(r) { return r.id === root.inspectedRequestId && (!root.inspectedRequestHost || r.hostId === root.inspectedRequestHost) }) || ({}) : root.selectedMember
        readonly property bool personalControls: !root.inspectedRequestId && !root.remote && !!entry.id && !entry.music && entry.id !== root.network.ownId
        onShown: {
            requestScroll.contentItem.contentY = 0
        }
        onClosed:{memberMenu.close();revealedFor=""}
        footer: RowLayout {
            visible: !!root.inspectedRequestId
            spacing: 8
            ActionButton { objectName: "denyInspectedRequest"; text: qsTr("Deny"); destructive: true; visible: !!root.inspectedRequestId; Layout.leftMargin: 12; Layout.bottomMargin: 12; enabled: !!requestInfo.entry.id; onClicked: root.decideRequest(requestInfo.entry.id, requestInfo.entry.hostId, false) }
            Item { Layout.fillWidth: true }
            ActionButton { objectName: "approveInspectedRequest"; text: qsTr("Approve"); primary: true; visible: !!root.inspectedRequestId; Layout.rightMargin: 12; Layout.bottomMargin: 12; enabled: !!requestInfo.entry.id; onClicked: root.decideRequest(requestInfo.entry.id, requestInfo.entry.hostId, true) }
        }
        contentItem: ScrollView {
            id: requestScroll
            objectName: "requestDetailsScroll"
            contentWidth: availableWidth; clip: true
            ColumnLayout {
                id: requestDetails
                width: requestScroll.availableWidth; spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    VoiceAvatar { objectName: "requestAvatar"; width: 56; height: 56; circular: true; animated: false; avatar: requestInfo.entry.avatarId || "mossling"; name: requestInfo.entry.name || ""; provider: requestInfo.entry.provider || "" }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        DetailText { objectName: "requestName"; text: requestInfo.entry.name || ""; font.weight: Font.DemiBold }
                        DetailText { objectName: "requestClient"; visible: !!requestInfo.entry.id && !requestInfo.entry.music; text: requestInfo.entry.provider === "mumble" ? "Mumble" : requestInfo.entry.provider === "teamspeak" ? "TeamSpeak" : "SquadSpeak"; color: Theme.muted; font.pixelSize: Theme.fontSize(12) }
                    }
                    ActionButton {
                        objectName: "messageInspectedMember"
                        text: qsTr("Message"); glyph: "chat"; iconOnly: true; flat: true
                        visible: requestInfo.personalControls && root.network.canPrivateChat(root.selectedMemberHost, requestInfo.entry.id)
                        Accessible.name: qsTr("Message")
                        onClicked: root.openPrivateForMember()
                    }
                    ActionButton {
                        objectName: "memberActions"; text: qsTr("Manage member"); glyph: "more"; iconOnly: true; flat: true
                        visible: !root.inspectedRequestId && (root.canGrantMemberControl || root.canModerateMember || root.canStopMemberRadio)
                        onClicked: {
                            const anchor = mapToItem(memberMenu.parent, width, height)
                            memberMenu.popup(anchor.x - memberMenu.width, anchor.y + 4)
                        }
                    }
                }
                ActionButton {
                    objectName: "audioQuality"
                    readonly property int bitrate: root.current.receiveAudioBitrate || 0
                    visible: !root.inspectedRequestId && requestInfo.entry.id === root.current.ownId && bitrate > 0
                    text: (bitrate >= 32 ? qsTr("High") : bitrate === 20 ? qsTr("Balanced") : bitrate === 12 ? qsTr("Low") : qsTr("Minimum")) + " (" + bitrate + " kb/s)"
                    glyph: "signal"; flat: true; font.pixelSize: Theme.fontSize(12)
                    Layout.fillWidth: true
                    ToolTip.text: qsTr("Audio received")
                    onClicked: ToolTip.show(ToolTip.text, 5000)
                }
                SettingSlider {
                    id: memberGain; objectName: "memberVolume"
                    Layout.minimumWidth: requestDetails.width
                    Layout.fillWidth: true; visible: requestInfo.personalControls
                    caption: qsTr("Volume for me")
                    from: 0; to: audio.maxParticipantGain; stepSize: 0.05
                    property int revision: 0
                    value: { revision; return requestInfo.entry.id ? audio.participantVolume(requestInfo.entry.id) : 1 }
                    valueText: Math.round(value * 100) + " %"
                    autoAvailable: true
                    automatic: { revision; return audio.participantAutomatic(requestInfo.entry.id || "") }
                    applyAutomatic: function(enabled) { return requestInfo.personalControls && audio.setParticipantAutomatic(requestInfo.entry.id, enabled) }
                    applyValue: function(value) { return requestInfo.personalControls && audio.setParticipantVolume(requestInfo.entry.id, value) }
                    Connections { target: audio; function onProfileChanged() { memberGain.revision++ } }
                }
                Label { text: qsTr("Room"); visible: !!requestInfo.entry.channel; color: Theme.muted }
                DetailText { objectName: "requestChannel"; visible: text.length > 0; text: requestInfo.entry.channel || "" }
                Label { text: qsTr("Address"); visible: root.showAddresses && !!requestInfo.entry.address; color: Theme.muted }
                ActionButton {
                    objectName:"revealMemberAddress";flat:true
                    visible:root.showAddresses && !!requestInfo.entry.address && !requestInfo.revealed && requestInfo.entry.id!==root.network.ownId
                    text:qsTr("Show address");glyph:"eye";iconOnly:true
                    onClicked:requestInfo.revealedFor=requestInfo.entry.id
                }
                DetailText {
                    objectName:"requestAddress";visible:text.length>0
                    text:root.showAddresses && (requestInfo.revealed || requestInfo.entry.id===root.network.ownId)?root.endpoint(requestInfo.entry):""
                }
                Label { text: qsTr("Identity ID"); color: Theme.muted }
                DetailText { objectName: "requestIdentity"; text: requestInfo.entry.id || ""; font.pixelSize: Theme.fontSize(11) }
            }
        }
    }
    PanelDialog {
        id: newOwnChannel
        objectName: "newOwnChannelDialog"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(380, parent.width - 24)
        modal: true; focus: true; title: qsTr("Host a room")
        buttons: Dialog.Cancel
        contentItem: ColumnLayout {
            EntryField { id: ownChannelName; objectName: "newOwnChannelName"; Layout.fillWidth: true; maximumLength: 128; placeholderText: qsTr("Room name"); Accessible.name: placeholderText }
            ActionButton {
                objectName: "saveOwnChannel"; text: qsTr("Create"); primary: true; enabled: ownChannelName.text.trim().length > 0
                onClicked: {
                    const id = root.network.addOwnedChannel(ownChannelName.text.trim())
                    if (id.length) { newOwnChannel.close(); discover.close(); ownChannelName.clear(); root.openHostChat(id) }
                    else root.showNotice(root.network.status)
                }
            }
        }
    }
    PanelDialog {
        id: phone
        objectName: "officePhone"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(402, parent.width - 24)
        height: Math.min(parent.height - 20, form.implicitHeight + 32)
        padding: 16
        modal: true
        property string sourceRoom: ""
        readonly property bool pad:item[2]===106
        property bool serverMode:false
        readonly property bool roomList:edit && pad && !!root.office.manager && !serverMode
        readonly property var padId:Array.isArray(item[7])?item[7][0]:item[7]
        property var item: []
        property bool edit: false
        property bool manual: false
        property bool reveal: false
        property string protocol: "teamspeak"
        readonly property var target: visible && invitation.text.length ? root.network.phoneTarget(invitation.text,manual?protocol:"") : ({})
        readonly property string provider: target.protocol || (manual ? protocol : "")
        readonly property string brand: provider==="teamspeak" ? "TeamSpeak" : provider==="mumble" ? "Mumble" : qsTr("Invitation")
        readonly property string label: signName.text.trim().replace(/\s+/g," ") || brand
        readonly property bool valid: !!target.code && !label.includes(":") && !label.includes("@") && !/^\d+(\.\d+){3}$/.test(label)
        function present(host, request) {
            item=request.item.slice()
            sourceRoom=host
            edit=!!request.edit
            serverMode=!pad || item.length===9 || !root.office.manager
            reveal=false
            manual=false
            signName.text=item[8]||""
            invitation.text=item.length===9?item[7]:""
            nickname.text=edit?"":root.network.phoneName(item[7])
            login.clear()
            identityOpen.checked=false
            open()
        }
        function configure(roomId) {
            if (!edit || !chat.studioView?.canEdit || sourceRoom!==root.office.host) return
            if (roomId ? !pad || !root.office.manager : !valid) return
            const spec=item.slice(0,7).concat(roomId?[roomId]:[target.code,label])
            chat.studioView.action("place",{item:spec})
            close()
        }
        function dial() {
            if (!valid || edit || sourceRoom!==root.office.host) return
            const office=chat.studioView, room=sourceRoom, spec=item.slice()
            const name=nickname.text.trim(), password=login.text, device=target.device
            close()
            gamePane.confirmDeparture(function(){
                if (!office || room!==root.office.host) return
                const begin=function(frame) {
                    if (room!==root.office.host || !root.network.callPhone(room,spec,name,password)) {
                        root.showNotice(qsTr("Room unavailable"))
                        return
                    }
                    if (root.network.phoneRoom===room) {
                        root.callFrame=frame
                        root.callLabel=spec[8]
                        root.chatExpanded=true
                        if (!root.expandedHosts[device]) root.toggleHost(device)
                        chat.passage={channel:room,op:"jump"}
                    }
                }
                // One bounded local image. The office scene is unloaded on departure.
                const size=Math.min(1,1024/Math.max(office.width,office.height))
                if (!office.grabToImage(begin,Qt.size(Math.max(1,Math.round(office.width*size)),Math.max(1,Math.round(office.height*size))))) begin(null)
            },null,root.currentGame,root.current.ownId)
        }
        onClosed: {
            login.clear()
            if (!edit && item[7]?.startsWith("ts:")) teamSpeakIdentity.cancel()
            item=[]
        }
        contentItem: Flickable {
            contentHeight:form.implicitHeight; contentWidth:width;clip:true
            boundsBehavior:Flickable.StopAtBounds
            ColumnLayout {
                id:form
                width:parent.width;spacing:10
                RowLayout {
                    Layout.fillWidth:true;spacing:10
                    Rectangle {
                        width:42;height:42;radius:13;color:"#fffaff"
                        ProviderIcon {
                            id:phoneProvider; objectName:"phoneProvider"; anchors.centerIn:parent
                            width:29;height:29;provider:phone.provider;visible:!!phone.provider && !phone.roomList
                        }
                        Glyph { anchors.centerIn:parent; visible:phone.roomList || !phone.provider; symbol:phone.roomList?"doors":"receiver";color:"#392d53" }
                    }
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:1
                        Label {
                            objectName:"phoneTitle"; Layout.fillWidth:true; text:destinations.visible?qsTranslate("Studio","Rooms"):phone.label
                            font.pixelSize:17;font.bold:true;color:Theme.text
                            elide:Text.ElideRight;textFormat:Text.PlainText
                        }
                        Label {visible:!destinations.visible && phone.label!==phone.brand; text:phone.brand;color:Theme.muted;font.pixelSize:12}
                    }
                    ActionButton {
                        objectName:"padMode";visible:phone.pad && phone.edit && !!root.office.manager
                        glyph:phone.roomList?"receiver":"doors";iconOnly:true;flat:true
                        text:phone.roomList?qsTr("Invitation"):qsTranslate("Studio","Rooms")
                        onClicked:phone.serverMode=!phone.serverMode
                    }
                    ActionButton { text:qsTr("Close");glyph:"close";iconOnly:true;flat:true;onClicked:phone.close() }
                }
                ListView {
                    id:destinations
                    visible:phone.roomList;Layout.fillWidth:true;Layout.preferredHeight:Math.min(244,Math.max(46,contentHeight))
                    clip:true;spacing:2
                    model:visible?root.network.officePortalTargets:[]
                    ActionButton {
                        anchors.fill:parent;visible:!destinations.count
                        text:qsTr("Invitation");glyph:"receiver";flat:true
                        onClicked:phone.serverMode=true
                    }
                    ScrollBar.vertical:ScrollBar {}
                    delegate: ActionButton {
                        required property var modelData
                        objectName:"padTo_"+modelData.id
                        width:destinations.width-6;height:45;glyph:modelData.owned?"doors":"link"
                        text:modelData.name;primary:phone.padId===modelData.id;flat:!primary
                        onClicked:{
                            if(modelData.owned)phone.configure(modelData.id)
                            else if(chat.studioView?.canEdit && phone.sourceRoom===root.office.host) {
                                chat.studioView.confirmPad(modelData,phone.item.slice(0,7))
                                phone.close()
                            }
                        }
                    }
                }
                ColumnLayout {
                    visible:phone.edit && !phone.roomList;Layout.fillWidth:true;spacing:8
                    EntryField {
                        id:signName;objectName:"phoneLabel";
                        Layout.fillWidth:true;maximumLength:48;visible:!!phone.target.code;placeholderText:phone.brand
                        Accessible.name:placeholderText
                    }
                    RowLayout {
                        visible:phone.manual
                        Repeater {
                            model:["teamspeak","mumble"]
                            ActionButton {
                                required property string modelData
                                Layout.fillWidth:true;
                                text:modelData==="teamspeak"?"TeamSpeak":"Mumble";primary:modelData===phone.protocol
                                onClicked:phone.protocol=modelData
                            }
                        }
                    }
                    RowLayout {
                        EntryField {
                            id:invitation;objectName:"phoneInvitation";
                            Layout.fillWidth:true;Layout.minimumWidth:36;maximumLength:500
                            placeholderText:phone.manual?qsTr("Host or IP address, optional :port"):qsTr("Invitation")
                            Accessible.name:placeholderText
                            onAccepted:phone.configure()
                        }
                        ActionButton {
                            flat:true;objectName:"phoneManual";visible:root.showAddresses
                            text:phone.manual?qsTr("Invitation"):"IP"
                            Accessible.name:phone.manual?qsTr("Invitation"):qsTr("Show address")
                            onClicked:{
                                const current=phone.target
                                phone.protocol=phone.provider||phone.protocol
                                phone.manual=!phone.manual
                                invitation.text=(phone.manual?current.endpoint:current.code)||""
                                invitation.forceActiveFocus()
                            }
                        }
                    }
                    Label {
                        visible:invitation.text.length>0 && !phone.valid
                        text:qsTranslate("LocalChannel","The room address or device identity is invalid.")
                        Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.danger
                    }
                    ActionButton {
                        objectName:"phoneSave"; Layout.fillWidth:true; primary:true;
                        enabled:phone.valid && !!chat.studioView?.canEdit
                        text:qsTr("Save");glyph:"check";onClicked:phone.configure()
                    }
                }
                ColumnLayout {
                    visible:!phone.edit;Layout.fillWidth:true;spacing:8
                    RowLayout {
                        EntryField {
                            id:nickname;objectName:"phoneName";Layout.fillWidth:true
                            maximumLength:64;placeholderText:root.voice.userName;Accessible.name:qsTr("Your name")
                        }
                        ActionButton {
                            id:identityOpen;objectName:"phoneIdentity";
                            text:qsTr("Identity ID");glyph:"settings";iconOnly:true;checkable:true
                            onClicked:if(checked && phone.provider==="teamspeak")teamSpeakIdentity.currentUid=root.network.teamSpeakIdentityId()
                        }
                    }
                    ColumnLayout {
                        visible:identityOpen.checked; Layout.fillWidth:true;spacing:4
                        Label {
                            text:phone.provider==="teamspeak"?teamSpeakIdentity.preview.uid||teamSpeakIdentity.currentUid:root.network.ownId
                            textFormat:Text.PlainText;color:Theme.muted;Layout.fillWidth:true
                            wrapMode:Text.WrapAnywhere; font.pixelSize:12; Accessible.name:qsTr("Identity ID")
                        }
                        ActionButton {
                            visible:phone.provider==="teamspeak" && !teamSpeakIdentity.preview.uid;
                            text:qsTr("Import identity...");Layout.fillWidth:true
                            onClicked:{teamSpeakIdentity.cancel();teamSpeakIdentity.feedback="";identityFile.open()}
                        }
                        Label {
                            visible:phone.provider==="teamspeak" && (!!teamSpeakIdentity.preview.uid || !!teamSpeakIdentity.feedback)
                            text:teamSpeakIdentity.preview.uid?qsTr("Replace your TeamSpeak identity? An active TeamSpeak connection will close."):teamSpeakIdentity.feedback
                            Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.text;textFormat:Text.PlainText
                        }
                        RowLayout {
                            visible:phone.provider==="teamspeak" && !!teamSpeakIdentity.preview.uid
                            ActionButton {text:qsTr("Cancel");onClicked:teamSpeakIdentity.cancel()}
                            ActionButton {text:qsTr("Import");primary:true;onClicked:teamSpeakIdentity.commit()}
                        }
                    }
                    EntryField {
                        id:login;objectName:"phonePassword";Layout.fillWidth:true
                        placeholderText:qsTr("Password");Accessible.name:placeholderText
                        echoMode:TextInput.Password; maximumLength:1024;onAccepted:phone.dial()
                    }
                    RowLayout {
                        Layout.fillWidth:true
                        TextInput {
                            id:phoneCode;objectName:"phoneCode"
                            Layout.fillWidth:true;Layout.minimumWidth:20;color:Theme.muted
                            text:phone.target.code||"";readOnly:true;clip:true;selectByMouse:true
                            font.pixelSize:Theme.fontSize(12);Accessible.name:qsTr("Invitation")
                            onTextChanged:cursorPosition=0
                        }
                        ActionButton {
                            objectName:"phoneCopy";flat:true;iconOnly:true
                            glyph:"copy";text:qsTr("Copy address");enabled:!!phoneCode.text
                            onClicked:{phoneCode.selectAll();phoneCode.copy();phoneCode.deselect();phoneCode.cursorPosition=0}
                        }
                        ActionButton {
                            objectName:"phoneReveal";visible:root.showAddresses;flat:true;iconOnly:true
                            glyph:phone.reveal?"eyeOff":"eye";text:qsTr("Show address");checked:phone.reveal
                            onClicked:phone.reveal=!phone.reveal
                        }
                    }
                    Label {
                        objectName:"phoneEndpoint";visible:root.showAddresses && phone.reveal; text:visible?phone.target.endpoint||"":""
                        Layout.fillWidth:true;wrapMode:Text.WrapAnywhere;textFormat:Text.PlainText;color:Theme.text
                    }
                    ActionButton {
                        objectName:"phoneDial";Layout.fillWidth:true;primary:true;
                        text:qsTr("Join");glyph:"receiver";iconOnly:true;enabled:phone.valid && !teamSpeakIdentity.preview.uid
                        onClicked:phone.dial()
                    }
                }
            }
        }
    }
    PanelDialog {
        id: memberPermissions
        objectName: "memberPermissions"
        property string userId: ""
        property string room: ""
        readonly property var person: accessPanel.rows.find(v=>v.id===userId && !v.pending && !v.blocked)
        readonly property bool grant: !!channelInfo.rights.admin && !!person?.approved && !person?.admin
        readonly property bool device: !root.remote && !!root.selectedOwner &&
            (!!person?.online || root.network.controllers.some(p=>p.id===userId))
        readonly property bool controlled: root.network.controllers.some(p=>p.id===userId && p.remote)
        function present(id,host) {
            userId=id
            room=host
            open()
        }
        function change(command) {
            if (!person || room!==root.selectedHost || !root.network.manageRoom(room,command,userId))
                root.showNotice(qsTr("Room unavailable"))
        }
        onPersonChanged: if (visible && !person) close()
        onOpened: rightsScroll.contentItem.contentY=0
        title: person?.name || qsTr("Manage member")
        parent:Overlay.overlay; anchors.centerIn:parent
        width:Math.min(390,parent.width-24)
        height:Math.min(parent.height-24,rightsColumn.implicitHeight+topPadding+bottomPadding+header.implicitHeight+footer.implicitHeight+18)
        modal:true; focus:true; buttons:Dialog.Close
        contentItem:ScrollView {
            id:rightsScroll
            clip:true
            contentWidth:availableWidth
            ColumnLayout {
                id:rightsColumn
                width:rightsScroll.availableWidth
                spacing:2
                Label {
                    visible:memberPermissions.grant
                    text:channelInfo.title; textFormat:Text.PlainText
                    Layout.fillWidth:true; elide:Text.ElideRight; color:Theme.accent; font.bold:true
                }
                Repeater {
                    model:[
                        ["access",qsTr("Access approved"),"approved"],
                        ["build",qsTranslate("Studio","Builders"),"builder"],
                        ["radio",qsTr("Radio"),"radio"],
                        ["games",qsTranslate("ArcadePane","Start game"),"games"],
                        ["moderate",qsTr("Manage member"),"moderate"],
                        ["configure",qsTr("Room options"),"configure"]
                    ]
                    delegate:OptionCheck {
                        required property var modelData
                        objectName:modelData[0]==="build"?"accessGrant_"+memberPermissions.userId:"permission_"+modelData[0]
                        visible:memberPermissions.grant && (modelData[0] !== "radio" || radio.enabled)
                        Layout.fillWidth:true; Layout.minimumHeight:42
                        text:modelData[1]
                        checked:!!memberPermissions.person?.[modelData[2]]
                        nextCheckState:()=>checkState
                        onClicked:memberPermissions.change(modelData[0]==="access"?"withdraw":(checked?"deny:":"grant:")+modelData[0])
                    }
                }
                OptionCheck {
                    objectName:"accessAdmin_"+memberPermissions.userId
                    visible:!root.remote && !!channelInfo.rights.owner && (!!memberPermissions.person?.online || !!memberPermissions.person?.admin)
                    Layout.fillWidth:true; Layout.minimumHeight:44
                    nextCheckState:()=>checkState
                    text:"Admin · "+qsTranslate("Studio","Rooms")
                    checked:!!memberPermissions.person?.admin
                    onClicked:adminConfirmation.present(memberPermissions.room,memberPermissions.person)
                }
                Rectangle {visible:memberPermissions.device; Layout.fillWidth:true; implicitHeight:1; color:Theme.border}
                Label {
                    visible:memberPermissions.device
                    Layout.topMargin:8;Layout.fillWidth:true;elide:Text.ElideRight;textFormat:Text.PlainText
                    text:qsTr("This device")+" · "+root.voice.userName
                    color:Theme.accent;font.bold:true
                }
                OptionCheck {
                    objectName:"permission_remote"
                    visible:memberPermissions.device
                    Layout.fillWidth:true; Layout.minimumHeight:44
                    checked:memberPermissions.controlled; nextCheckState:()=>checkState
                    text:qsTr("Allow remote control")
                    onClicked:{ const error=root.changeRemoteAccess(memberPermissions.userId); if (error) root.showNotice(error) }
                }
            }
        }
    }
    PanelDialog {
        id:adminConfirmation
        objectName:"adminConfirmation"
        property string hostId:""
        property var person:({})
        function present(room,member) {
            hostId=room
            person=member
            open()
        }
        parent:Overlay.overlay;anchors.centerIn:parent;width:Math.min(360,parent.width-24)
        modal:true;focus:true;buttons:Dialog.Cancel
        title:"Admin · "+qsTranslate("Studio","Rooms")
        contentItem:ColumnLayout {
            Label {Layout.fillWidth:true;text:adminConfirmation.person.name||"";textFormat:Text.PlainText;font.bold:true;wrapMode:Text.WrapAnywhere}
            Label {Layout.fillWidth:true;text:adminConfirmation.person.id||"";font.pixelSize:Theme.fontSize(11);color:Theme.muted;wrapMode:Text.WrapAnywhere}
            ActionButton {
                objectName:"confirmAdmin";Layout.fillWidth:true;glyph:"shield"
                text:adminConfirmation.person.admin?qsTr("Remove"):qsTr("Allow")
                destructive:!!adminConfirmation.person.admin
                onClicked:{
                    const member=adminConfirmation.person
                    if(!root.network.manageRoom(adminConfirmation.hostId,member.admin?"demote":"admin",member.id))
                        root.showNotice(qsTr("Room unavailable"))
                    adminConfirmation.close()
                }
            }
        }
    }
    PanelDialog {
        id: removeOwnChannel
        objectName: "removeOwnChannelDialog"
        property string channelId: ""
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(380, parent.width - 24)
        modal: true; focus: true; title: qsTr("Remove own room?")
        buttons: Dialog.Cancel
        onOpened: channelId = root.selectedHost
        contentItem: ColumnLayout {
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: radio.enabled ? qsTr("This deletes this room's history, images, permissions and radio settings.") : qsTr("This deletes this room's history, images and permissions.") }
            ActionButton { objectName: "confirmRemoveOwnChannel"; text: qsTr("Remove"); destructive: true; onClicked: { const active = root.network.joinedHostId === removeOwnChannel.channelId
                const owned = !!root.selectedOwner
                if (root.network.manageRoom(removeOwnChannel.channelId,"delete",removeOwnChannel.channelId)) {
                    removeOwnChannel.close()
                    channelInfo.close()
                    if (active && owned) root.joinHost(root.network.ownId)
                } else root.showNotice(root.network.status) } }
        }
    }
    PanelDialog {
        id: screenPicker
        objectName: "screenPicker"
        property int selectedSource: -1
        onOpened: selectedSource = -1
        onClosed: if (root.screen) { root.screen.detach(sourcePreview.videoSink); root.screen.stopPreview() }
        title: qsTr("Share screen")
        modal: true; anchors.centerIn: parent
        width: Math.min(root.width - 24, 480); height: Math.min(root.height - 32, 440)
        buttons: Dialog.Cancel
        contentItem: ColumnLayout {
            Label {
                objectName: "screenCaptureError"
                Layout.fillWidth: true
                visible: root.screen && root.screen.error.length > 0
                text: root.screen ? root.screen.error : ""
                textFormat: Text.PlainText; wrapMode: Text.Wrap; color: Theme.danger
            }
            ActionButton {
                objectName: "screenPermissionSettings"
                visible: root.screen && root.screen.permissionRequired === true
                text: qsTranslate("AudioSettings", "Open system settings")
                onClicked: root.screen.openPermissionSettings()
            }
            ScrollView {
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
                ListView {
                    model: root.screen ? root.screen.sources : []
                    spacing: 4
                    delegate: ActionButton {
                        required property var modelData
                        objectName: "screenSource_" + modelData.index
                        width: ListView.view.width
                        flat: true; horizontalAlignment: Text.AlignLeft
                        text: modelData.name
                        checked: screenPicker.selectedSource === modelData.index
                        onClicked: {
                            screenPicker.selectedSource = modelData.index
                            root.screen.previewSource(modelData.index, sourcePreview.videoSink)
                        }
                    }
                }
            }
            VideoOutput {
                id: sourcePreview; objectName: "screenSourcePreview"
                visible: screenPicker.selectedSource >= 0
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(140, screenPicker.height * 0.35)
                fillMode: VideoOutput.PreserveAspectFit
            }
            ActionButton {
                objectName: "startScreenShare"; text: qsTr("Share screen"); primary: true
                Layout.fillWidth: true; enabled: screenPicker.selectedSource >= 0 && root.screen && !root.screen.error.length
                onClicked: if (root.screen.start(screenPicker.selectedSource, root.selectedHost)) screenPicker.close()
            }
        }
    }

    Menu {
        popupType: Popup.Item
        background: Rectangle { implicitWidth: 240; implicitHeight: 40; radius: Theme.controlRadius; color: Theme.surface; border.color: Theme.border }
        id: memberMenu
        MenuAction { objectName: "inspectMember"; text: qsTr("Inspect"); visible: !requestInfo.visible; onTriggered: requestInfo.open() }
        MenuAction {
            objectName: "allowRemoteControl"
            text: qsTr("Allow remote control")
            checkable: true
            visible: root.canGrantMemberControl
            checked: root.network.controllers.some(function(p) { return p.id === root.selectedMember.id && p.remote })
            onTriggered: {
                const error=root.changeRemoteAccess(root.selectedMember.id)
                if (error) root.showNotice(error)
                checked = Qt.binding(function() { return root.network.controllers.some(function(p) { return p.id === root.selectedMember.id && p.remote }) })
            }
        }
        MenuAction { text: qsTr("Stop radio"); visible: root.canStopMemberRadio; onTriggered: { const player = radio.forChannel(root.selectedMemberHost); if (player) player.stop() } }
        MenuAction { objectName: "kickMember"; destructive: true; text: qsTr("Kick"); visible: root.canModerateMember; onTriggered: root.network.manageRoom(root.selectedMemberHost,"kick",root.selectedMember.id) }
        MenuAction { objectName: "blockMember"; destructive: true; text: qsTr("Block"); visible: root.canModerateMember; onTriggered: root.network.manageRoom(root.selectedMemberHost,"ban",root.selectedMember.id) }
    }
    DetailPane {
        id: originalTranscript
        title: root.selectedMember.name || ""
        contentItem: ScrollView {
            contentWidth: availableWidth; clip: true
            TextEdit {
                width: parent.width
                text: { root.language.revision; const info = root.language.member(root.selectedMember.id); return [info.status, info.transcript].filter(Boolean).join("\n\n") }
                textFormat: TextEdit.PlainText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                color: Theme.text; font.pixelSize: Theme.fontSize(12)
            }
        }
    }
    property var callFrame: null
    property string callLabel: ""
    readonly property bool inPhone: !remote && !!network.phoneRoom
    onInPhoneChanged: if (!inPhone) {callFrame=null;callLabel=""}
    Image {
        visible:root.inPhone; anchors.fill:parent
        source:visible && root.callFrame ? root.callFrame.url : ""
        fillMode:Image.PreserveAspectCrop;cache:false
        Rectangle { anchors.fill:parent;color:"#aa171326" }
    }
    Rectangle {
        visible:root.inPhone && sidebar.visible
        x:mainLayout.x+panes.x+sidebar.x-4; y:mainLayout.y+panes.y+sidebar.y-4
        width:sidebar.width+8; height:sidebar.height+8
        color:Theme.background;radius:Theme.controlRadius
    }
    ColumnLayout {
        id:mainLayout
        anchors.fill: parent
        anchors.margins: root.splitChat && !root.inPhone ? 0 : root.height < 460 ? 8 : root.inPhone && root.wideLayout ? 32 : 12
        spacing: root.height < 460 ? 4 : 8
        Rectangle {
            visible:root.inPhone; Layout.fillWidth:true;implicitHeight:48
            radius:Theme.panelRadius;color:Theme.surface;border.color:Theme.border
            RowLayout {
                anchors.fill:parent;anchors.margins:5;anchors.leftMargin:14;spacing:10
                ProviderIcon {provider:root.voiceChannel.protocol||"";width:24;height:24}
                Label {
                    Layout.fillWidth:true;Layout.minimumWidth:24;elide:Text.ElideRight;textFormat:Text.PlainText
                    text:root.callLabel;color:Theme.text;font.bold:true
                }
                ActionButton {
                    objectName:"phoneRooms";visible:!root.wideLayout
                    text:root.showChat?qsTranslate("Studio","Rooms"):qsTr("Chat")
                    glyph:root.showChat?"doors":"chat";iconOnly:true;
                    onClicked:root.showChat?root.showChannelList():root.openHostChat(root.activeHost)
                }
                ActionButton {
                    objectName:"phoneHangUp";text:qsTr("Leave");glyph:"hangup";iconOnly:true
                    primary:true;implicitWidth:54
                    background:Rectangle {radius:Theme.controlRadius;color:parent.down?"#9d253d":"#c53554"}
                    contentItem: Glyph {symbol:"hangup";color:"white"}
                    onClicked:{root.chatExpanded=true;root.network.hangUpPhone()}
                }
            }
        }
        RowLayout {
            visible: root.searchOpen
            Layout.fillWidth: true; spacing: 4
            EntryField {
                id: channelSearch; objectName: "channelSearch"
                Layout.fillWidth: true
                placeholderText: qsTr("Search rooms")
                Accessible.name: placeholderText
                selectByMouse: true
                onTextChanged: root.updateChannelRows()
                Keys.onEscapePressed: root.searchOpen = false
            }
            ActionButton {
                text: qsTr("Close"); glyph: "close"; iconOnly: true; flat: true
                onClicked: root.searchOpen = false
            }
        }
        Rectangle {
            objectName: "remoteContext"
            visible: root.remote
            Layout.fillWidth: true
            implicitHeight: remoteIdentity.implicitHeight + 16
            radius: Theme.controlRadius
            color: Theme.raised
            border.color: Theme.accent
            RowLayout {
                id: remoteIdentity
                anchors.fill: parent; anchors.margins: 8; spacing: 8
                VoiceAvatar {
                    objectName: "remoteContextAvatar"
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36
                    name: root.current.name || root.network.controlTargetName
                    avatar: root.current.avatarId || root.current.avatar || "mossling"
                    online: root.network.controlConnected
                    animated: false; circular: true
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 1
                    Label {
                        objectName: "remoteContextTitle"
                        text: qsTr("Remote control"); color: Theme.accent; font.pixelSize: Theme.fontSize(11)
                    }
                    Label {
                        objectName: "remoteTargetName"
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: root.current.name || root.network.controlTargetName
                        textFormat: Text.PlainText; elide: Text.ElideRight; font.bold: true
                    }
                }
            }
        }
        RowLayout {
            id:panes
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: divider.visible ? 0 : 12
            Item {
                id: sideSlot
                objectName: "sceneSideSlot"
                palette: root.gamePalette
                visible: root.splitChat ? root.buildLeft || ((root.panelOpen || root.sceneDetails) && root.docked) : root.wideLayout || (!root.showChat && !root.details)
                Layout.preferredWidth: root.buildLeft && !root.wideLayout ? Math.min(350,panes.width*.46) :
                                       root.compactColumns ? Math.min(280,panes.width-332) :
                                       root.wideLayout && (root.showChat || root.details) ? divider.clamp(divider.liveWidth || root.office.sidebar || root.sidebarWidth) : -1
                Layout.fillWidth: !root.buildLeft && !root.compactColumns && (!root.wideLayout || (!root.showChat && !root.details))
                Layout.fillHeight: true
                Rectangle { anchors.fill: parent; color: root.scenePalette.alternateBase; visible: root.splitChat }
            }
            ColumnLayout {
                id: sidebar
                objectName: "channelSidebar"
                visible: !root.building && !root.sceneDetails
                parent: root.splitChat && !root.docked ? drawer : sideSlot
                anchors.fill: parent
                anchors.margins: drawer.visible ? 6 : 0
                spacing: root.splitChat ? 1 : 6
                RowLayout {
                    id: panelBar
                    // A landscape keyboard can leave less than three touch targets.
                    // Give the composer priority over the drawer grip and actions.
                    visible: root.splitChat && (!root.compactInput || root.sidebarHosts)
                    Layout.fillWidth: true; spacing: 0
                    Label {
                        visible: gamePane.visible && root.docked && !root.sidebarHosts
                        Layout.leftMargin: 14
                        color: root.scenePalette.highlight
                        text: qsTr("Chat")
                        font.bold: true
                    }
                    RowLayout { id: hostActions; visible: root.sidebarHosts; spacing: 0 }
                    Item {
                        objectName: "historyGrip"
                        Layout.fillWidth: true; Layout.minimumWidth: drawer.visible ? 44 : 0
                        implicitHeight: 44
                        enabled: drawer.visible
                        activeFocusOnTab: true
                        Accessible.ignored: !enabled
                        Accessible.role: Accessible.Splitter
                        Accessible.name: qsTr("Chat")+" / "+qsTr("Hosts")
                        Keys.onUpPressed: drawer.resize(drawer.height + 40)
                        Keys.onDownPressed: drawer.resize(drawer.height - 40)
                        Rectangle {
                            anchors.centerIn: parent; radius: 3; height: 5; width: Math.min(60,parent.width)
                            visible: drawer.visible
                            color: gripArea.pressed || gripArea.containsMouse || parent.activeFocus ? root.scenePalette.highlight : root.scenePalette.placeholderText
                        }
                        MouseArea {
                            id: gripArea
                            anchors.fill: parent; cursorShape: Qt.SplitVCursor; hoverEnabled: true
                            property real start
                            onPressed: mouse => start=drawer.height+mapToItem(panes,0,mouse.y).y
                            onPositionChanged: mouse => { if(pressed)drawer.resize(start-mapToItem(panes,0,mouse.y).y) }
                            onReleased: mouse => { if(start-mapToItem(panes,0,mouse.y).y<90) root.openPanel("") }
                        }
                    }
                    RowLayout { id: historyButtons; spacing: 0 }
                    StudioButton {
                        objectName: "panelBuild"
                        visible: root.panelOpen && root.docked && root.studioSelected && !!chat.studioView?.canDismantle
                        implicitHeight:44; implicitWidth:44
                        text:qsTranslate("Studio","Objects"); glyph:"hammer";quiet:true;picked:root.building
                        onClicked:chat.studioView.panel("build")
                    }
                    StudioButton {
                        objectName: "pinScenePanel"; visible: root.wideLayout
                        glyph: root.docked ? "expandSidebar" : "sidebar"; text: qsTr("Pin to side")
                        Accessible.checkable: true
                        picked: root.docked; quiet: true
                        onClicked: {
                            if(root.office.host) root.officeLayout({pinned:!root.docked})
                            else root.pinForSession=!root.docked
                        }
                    }
                    StudioButton {
                        objectName: "closeScenePanel"; glyph: "close"; text: qsTr("Close"); quiet:true
                        onClicked: root.openPanel("")
                    }
                }
            ScrollView {
                id: scroll
                objectName: "channelsScroll"
                visible: !root.splitChat || root.sidebarHosts
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true; contentWidth: availableWidth
                ColumnLayout {
                    width: scroll.availableWidth; spacing: 2
                    // A single click would hide the row before the second mouse click arrives.
                    Timer {
                        id: previewChat
                        property string hostId
                        interval: Qt.styleHints.mouseDoubleClickInterval
                        onTriggered: root.openHostChat(hostId)
                    }
                    Repeater {
                        id: channelRepeater
                        model: channelRows
                        delegate: ColumnLayout {
                            id: channelEntry
                            required property var channelData
                            readonly property var modelData: channelData
                            required property string groupLabel
                            required property string groupId
                            required property bool groupUnread
                            required property string groupProtocol
                            required property bool groupExpanded
                            required property bool groupDisconnected
                            required property bool disconnectedSection
                            required property bool grouped
                            required property string groupOwner
                            required property bool ambiguous
                            function focusChannel() {
                                const flick = scroll.contentItem
                                const target = groupExpanded ? channelRow : hostToggle
                                const top = target.mapToItem(flick.contentItem, 0, 0).y
                                flick.contentY = Math.max(0, Math.min(top - 8, flick.contentHeight - flick.height))
                                target.forceActiveFocus()
                            }
                            Layout.fillWidth: true; spacing: 2
                            RowLayout {
                                visible: channelEntry.disconnectedSection
                                Layout.fillWidth: true; Layout.topMargin: 12; Layout.bottomMargin: 4
                                Layout.leftMargin: 8; Layout.rightMargin: 8; spacing: 8
                                Label {
                                    objectName: "disconnectedHosts_" + channelEntry.groupId
                                    text: qsTr("Status unknown"); color: root.scenePalette.placeholderText; font.pixelSize: Theme.fontSize(11)
                                }
                                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.scenePalette.mid }
                            }
                            RowLayout {
                                id: hostHeading
                                visible: channelEntry.groupLabel.length > 0
                                Layout.fillWidth: true; Layout.minimumHeight: 46
                                Layout.leftMargin: 8; Layout.rightMargin: 2; spacing: 6
                                ActionButton {
                                    id: hostToggle
                                    Layout.preferredWidth: 32; padding: 6
                                    objectName: "toggleHost_" + channelEntry.groupId
                                    text: channelEntry.groupLabel; iconOnly: true; flat: true
                                    enabled: channelSearch.text.trim().length === 0
                                    Accessible.role: Accessible.Button
                                    Accessible.checkable: true
                                    Accessible.checked: channelEntry.groupExpanded
                                    Accessible.description: channelEntry.groupDisconnected ? qsTr("Status unknown") : ""
                                    contentItem: Glyph { symbol: "down"; rotation: channelEntry.groupExpanded ? 0 : -90; color: root.scenePalette.placeholderText }
                                    onClicked: root.toggleHost(channelEntry.groupId)
                                    Keys.onLeftPressed: if (channelEntry.groupExpanded) root.toggleHost(channelEntry.groupId)
                                    Keys.onRightPressed: if (!channelEntry.groupExpanded) root.toggleHost(channelEntry.groupId)
                                }
                                ProviderIcon { objectName: "hostProvider_" + channelEntry.groupId; provider: channelEntry.groupProtocol; opacity: channelEntry.groupDisconnected ? 0.5 : 1 }
                                DetailText {
                                    objectName: "hostGroup_" + channelEntry.groupId
                                    text: channelEntry.groupLabel; font.pixelSize: Theme.fontSize(14); font.weight: Font.DemiBold
                                    color: channelEntry.groupDisconnected ? root.scenePalette.placeholderText : root.scenePalette.windowText
                                    horizontalAlignment: Text.AlignLeft
                                    selectByMouse: true; wrapMode: TextEdit.WrapAnywhere
                                }
                                Glyph { objectName: "activeHost_" + channelEntry.groupId; symbol: "headphones"; color: root.scenePalette.highlight; visible: !!root.current.joined && root.channelList.some(function(entry) { return entry.id === root.activeHost && (entry.deviceId || entry.id) === channelEntry.groupId }); description: qsTr("Connected to voice") }
                                UnreadDot { objectName: "unreadHost_" + channelEntry.groupId; visible: channelEntry.groupUnread }
                            }
                            Rectangle {
                                id: channelRow
                                visible: channelEntry.groupExpanded
                                readonly property var modelData: channelEntry.channelData
                                readonly property bool privateFolder: !!modelData.privateFolder
                                readonly property bool privateConversation: !!modelData.private
                                readonly property bool active: root.activeHost === modelData.id && !!root.current.joined
                                readonly property bool owned: !privateFolder && !privateConversation && (!!modelData.owned || modelData.id === (root.current.ownId || root.network.ownId))
                                readonly property bool selected: visible && root.inspectedHost === modelData.id && root.chatExpanded
                                readonly property var members: modelData.members || []
                                Layout.fillWidth: true; implicitHeight: Math.max(46, Theme.fontSize(30) + 16)
                                radius: Theme.controlRadius
                                color: active ? Qt.rgba(root.scenePalette.highlight.r, root.scenePalette.highlight.g, root.scenePalette.highlight.b, 0.16)
                                    : selected ? root.scenePalette.alternateBase : channelHover.containsMouse ? root.scenePalette.alternateBase : "transparent"
                                border.width: activeFocus || selected ? 1 : 0; border.color: root.scenePalette.highlight
                                MouseArea {
                                    id: channelHover
                                    objectName: "channelRow_" + modelData.id
                                    anchors.left: parent.left; anchors.right: parent.right; height: channelRow.height
                                    hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onVisibleChanged: if (!visible && previewChat.hostId === modelData.id) previewChat.stop()
                                    onPressed: function(mouse) {
                                        if (mouse.button !== Qt.LeftButton || previewChat.hostId !== modelData.id) previewChat.stop()
                                    }
                                    onDoubleClicked: function(mouse) {
                                        if (mouse.button !== Qt.LeftButton || !previewChat.running || previewChat.hostId !== modelData.id) return
                                        previewChat.stop()
                                        root.chatExpanded = true
                                        // Joining briefly detaches the room, even when it is already open.
                                        if (root.joinHost(modelData.id)) root.openPanel("chat")
                                    }
                                    onClicked: function(mouse) {
                                        if (channelRow.privateFolder) {
                                            if (mouse.button === Qt.LeftButton) root.togglePrivateFolder(modelData.hostId)
                                            return
                                        }
                                        if (mouse.button === Qt.RightButton && channelRow.privateConversation) { privateMessages.hostId = root.privateHostId(modelData); privateMessages.hostDeviceId = modelData.deviceId; privateMessages.open() }
                                        else if (mouse.button === Qt.RightButton) root.showChannelInfo(modelData.id)
                                        else if (!root.wideLayout || root.touchControls || mouse.source !== Qt.MouseEventNotSynthesized ||
                                                 channelRow.active || channelRow.privateConversation)
                                            root.openHostChat(modelData.id)
                                        else {
                                            previewChat.hostId = modelData.id
                                            previewChat.restart()
                                        }
                                    }
                                }
                                RowLayout {
                                    anchors.left: parent.left; anchors.right: parent.right; height: channelRow.height
                                    anchors.leftMargin: 8 + (channelEntry.grouped ? 50 : 0) + (channelRow.privateConversation ? 12 : (modelData.depth || 0) * 12); anchors.rightMargin: 2; spacing: 6
                                    Item { visible: !channelEntry.grouped; Layout.preferredWidth: 32; Layout.preferredHeight: 1 }
                                    ProviderIcon { objectName: "channelProvider_" + modelData.id; visible: !channelEntry.grouped; provider: channelEntry.groupProtocol; opacity: channelEntry.groupDisconnected ? 0.5 : 1 }
                                    Glyph { visible: channelEntry.grouped; symbol: channelRow.privateFolder ? "down" : channelRow.privateConversation ? "chat" : "channel"; rotation: channelRow.privateFolder && !root.privateFolderIsExpanded(modelData.hostId) ? -90 : 0; color: root.scenePalette.placeholderText }
                                    ColumnLayout {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 0
                                        Label { objectName: "channelName_" + modelData.id; text: root.channelLabel(modelData); color: channelRow.active ? root.scenePalette.highlight : channelEntry.groupDisconnected ? root.scenePalette.placeholderText : root.scenePalette.windowText; textFormat: Text.PlainText; font.pixelSize: Theme.fontSize(14); font.weight: channelEntry.grouped ? Font.Normal : Font.DemiBold; horizontalAlignment: Text.AlignLeft; Layout.fillWidth: true; elide: Text.ElideRight }
                                        Label { objectName: "channelOwner_" + modelData.id; visible: channelEntry.ambiguous; text: channelEntry.groupOwner; textFormat: Text.PlainText; color: root.scenePalette.placeholderText; font.pixelSize: Theme.fontSize(11); Layout.fillWidth: true; elide: Text.ElideRight }
                                    }
                                    Glyph { objectName: "ownedChannel_" + modelData.id; visible: channelRow.owned; symbol: "home"; description: qsTr("You host"); color: root.scenePalette.highlight }
                                    UnreadDot { objectName: "unreadChannel_" + modelData.id; visible: !!modelData.unread || (!channelEntry.grouped && channelEntry.groupUnread) }
                                    Label { visible: channelRow.privateConversation; text: modelData.peerOnline ? qsTr("Online") : qsTr("Offline"); color: root.scenePalette.placeholderText; font.pixelSize: Theme.fontSize(11) }
                                    Glyph { objectName: "joinedChannel_" + modelData.id; visible: channelRow.active; symbol: "headphones"; description: qsTr("Connected to voice"); color: root.scenePalette.highlight }
                                    ElementsIcon { objectName: "channelGame_" + modelData.id; visible: !!modelData.game; implicitWidth: 24; implicitHeight: 24 }
                                    Glyph { objectName: "channelMusic_" + modelData.id; visible: radio.enabled && !channelRow.privateConversation && !!modelData.music; symbol: "music"; description: qsTr("Radio"); color: root.scenePalette.highlight }
                                    Label {
                                        visible: !channelRow.owned && !channelRow.privateConversation && !channelRow.privateFolder && !modelData.online
                                        text: root.accessLabel(modelData.access)
                                        font.pixelSize: Theme.fontSize(11); color: root.scenePalette.placeholderText
                                        Layout.maximumWidth: 75; elide: Text.ElideRight
                                    }
                                    MemberSummary {
                                        hostId: channelRow.modelData.id; members: channelRow.members
                                        visible: !channelRow.privateFolder && !channelRow.privateConversation && !!modelData.online && (!root.wideLayout || !root.showChat)
                                    }
                                    ActionButton {
                                        text: qsTr("Room options"); glyph: "more"; iconOnly: true; flat: true
                                        visible: !channelRow.privateFolder && !channelRow.privateConversation
                                        onClicked: root.showChannelInfo(modelData.id)
                                    }
                                }
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button
                                Accessible.name: modelData.name + (channelRow.owned ? ", " + qsTr("You host") : "") + (channelRow.active ? ", " + qsTr("Connected to voice") : "")
                                Accessible.description: (channelEntry.groupDisconnected ? qsTr("Status unknown") + "\n" : "") + channelEntry.groupOwner + (root.showAddresses && modelData.owned ? "\n" + root.endpoint(modelData) : "")
                                Accessible.onPressAction: channelRow.privateFolder ? root.togglePrivateFolder(modelData.hostId) : root.openHostChat(modelData.id)
                                Keys.onReturnPressed: channelRow.privateFolder ? root.togglePrivateFolder(modelData.hostId) : root.openHostChat(modelData.id)
                                Keys.onSpacePressed: channelRow.privateFolder ? root.togglePrivateFolder(modelData.hostId) : root.openHostChat(modelData.id)
                            }
                        }
                    }
                    Label { visible: root.channelList.length === 0; text: root.remote ? root.network.controlStatus : qsTr("No rooms yet"); Layout.fillWidth: true; color: root.scenePalette.placeholderText; wrapMode: Text.Wrap }
                    Label { objectName: "emptyChannelSearch"; visible: channelSearch.text.trim().length > 0 && channelRows.count === 0; text: qsTr("No matches"); Layout.fillWidth: true; color: root.scenePalette.placeholderText; wrapMode: Text.Wrap }
                }
            }
                Pane {
                    id: sidebarChat
                    objectName: "gameSidebarChat"
                    visible: root.splitChat && !root.sidebarHosts
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    padding: root.docked ? 8 : 0
                    background: null
                    contentItem: ColumnLayout { id: sidebarChatContent }
                }
            }
            Item {
                id: divider
                objectName: "channelResize"
                enabled: visible
                visible: root.wideLayout && sideSlot.visible && (root.showChat || !!root.details)
                Layout.preferredWidth: 12; Layout.fillHeight: true
                activeFocusOnTab: true
                readonly property int direction: Qt.application.layoutDirection === Qt.RightToLeft ? -1 : 1
                function clamp(value) {
                    const remaining = root.details && !root.sceneDetails && root.splitDetails && root.showChat ? 728 : 450
                    const minimum = root.sceneDetails ? (settings.opened ? 390 : 342) : 256
                    return Math.max(minimum, Math.min(value, parent.width - remaining))
                }
                Accessible.role: Accessible.Splitter
                Accessible.name: qsTr("Hosts") + " / " + qsTr("Chat")
                property real liveWidth: 0
                function commit(value) {
                    const size=Math.round(clamp(value))
                    if(root.office.host) root.officeLayout({sidebar:size})
                    else root.sidebarWidth=size
                    liveWidth=0
                }
                Keys.onLeftPressed: commit(sidebar.width - 24 * direction)
                Keys.onRightPressed: commit(sidebar.width + 24 * direction)
                Rectangle {
                    anchors.centerIn: parent; width: 4; height: 46; radius: 2
                    color: resizeArea.containsMouse || resizeArea.pressed || divider.activeFocus ? root.scenePalette.highlight : root.scenePalette.mid
                }
                MouseArea {
                    id: resizeArea
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.SplitHCursor
                    property real start
                    onPressed: mouse => start = sidebar.width - divider.direction * mapToItem(divider.parent,mouse.x,0).x
                    onPositionChanged: mouse => {
                        if (pressed) divider.liveWidth = divider.clamp(start + divider.direction * mapToItem(divider.parent,mouse.x,0).x)
                    }
                    onReleased: if(divider.liveWidth) divider.commit(divider.liveWidth)
                    onCanceled: divider.liveWidth=0
                    onDoubleClicked: divider.commit(280)
                }
            }
            Pane {
                id: conversation
                objectName: "conversation"
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; Layout.preferredWidth: 1
                visible: root.showChat && (root.splitChat || !root.details || root.splitDetails || discover.inOffice)
                padding: root.splitChat ? 0 : 8
                Layout.bottomMargin: gamePane.visible && drawer.visible && panes.height >= 490 ? drawer.height : 0
                background: Rectangle {
                    objectName: "conversationBackground"
                    radius: root.splitChat ? 0 : Theme.panelRadius
                    color: gamePane.visible ? root.scenePalette.window : root.viewingVoice ? Qt.tint(Theme.surface, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14))
                        : Theme.colors.graphite[Theme.dark ? "dark" : "light"][2]
                }
                contentItem: ColumnLayout {
                    id: conversationLayout
                    spacing: gamePane.visible ? 0 : 6
                    Item {
                        id: desktopOffice
                        visible: root.studioSelected
                        ColumnLayout {
                            id: invitationSlot
                            z: 2; anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(430,parent.width); height: Math.min(120,parent.height*.35)
                            Label {
                                id: officeStatus
                                objectName: "officeStatus"
                                Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                                Layout.topMargin: 6
                                Layout.maximumWidth: Math.max(0,invitationSlot.width-12)
                                visible: !!text
                                text: chat.studio && !root.remote ? root.network.chatError : ""
                                onTextChanged: if (officeStatus.text)
                                    Accessible.announce(officeStatus.text, Accessible.AnnouncementPoliteness.Polite)
                                padding: 10
                                textFormat: Text.PlainText; wrapMode: Text.Wrap
                                maximumLineCount: 2; elide: Text.ElideRight
                                font.pixelSize: Theme.fontSize(14); font.bold: true
                                color: palette.windowText
                                background: Rectangle { radius: Theme.controlRadius; color: officeStatus.palette.window }
                            }
                        }
                        Layout.fillWidth: true; Layout.fillHeight: true
                    }
                    GamePane {
                        id: gamePane
                        network: root.network; voice: root.voice
                        Flow {
                            id: gameSpeakers
                            readonly property bool inOffice: !!chat.studioView && root.studioSelected
                            parent: inOffice ? chat.studioView.speakerSlot : gamePane.speakerSlot
                            visible: inOffice || (gamePane.visible && root.inGameVoice && root.currentGame.id === gamePane.gameId)
                            width: parent.width
                            spacing: 3
                            Repeater {
                                model: gameSpeakers.visible ? root.speakers : []
                                delegate: Rectangle {
                                    required property var modelData
                                    // The loader can invalidate the Studio before it clears its item.
                                    visible: !chat.officeOpen || !chat.studioView?.showsSpeaker(modelData.id)
                                    width: Math.min(148, gameSpeakers.width, speaker.nameWidth + 50)
                                    height: 34; radius: 17; color: "#e512252e"
                                    border.color: "#65ffffff"
                                    MemberTile {
                                        id: speaker
                                        anchors.fill: parent
                                        objectName: "speaker_" + parent.modelData.id
                                        inGame: true; portraitSize: 26
                                        member: parent.modelData; hostId: root.activeHost
                                    }
                                }
                            }
                        }
                        canControlRadio: root.canControlRadio(hostId)
                        onRadioRequested: channelId => root.showStations(channelId)
                        animatedAvatars: root.animateAvatars; animationTime: root.avatarTime
                        memberLevel: function(id) { return root.memberLevel(id) }
                        visible: root.gameSelected && !!game.id
                        Layout.fillWidth: true; Layout.fillHeight: true
                        onActivated: {
                            root.details = null
                            root.chatExpanded = true
                            root.gameSelected = true
                            if (hostId && root.inspectedHost !== hostId) root.openHostChat(hostId)
                            root.openPanel("")
                            forceActiveFocus()
                        }
                        onClosed: root.gameSelected = false
                        onFeedbackRequested: (kind,pan) => {
                            if (root.voice.eventSounds) audio.playEvent(kind, "", ArcadeInfo.actionCue(gamePane.game.game,kind,pan))
                        }
                    }
                    ColumnLayout {
                        id: gameChatColumn
                        palette: root.gamePalette
                        parent: chat.studio && chat.invitations.length ? invitationSlot : root.splitChat ? sidebarChatContent : conversationLayout
                        visible: !root.splitChat || (chat.studio ? chat.invitations.length > 0 : root.panelOpen && !root.sidebarHosts)
                        Layout.fillWidth: true; Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        spacing: 6
                    Rectangle {
                        id: chatContext; objectName: "chatContext"
                        readonly property color hint: gamePane.visible ? root.scenePalette.highlight : Theme.warning
                        visible: !root.viewingVoice && !root.studioSelected
                        Layout.fillWidth: true
                        implicitHeight: chatContextRow.implicitHeight + 12
                        radius: Theme.controlRadius
                        color: root.current.joined ? Qt.alpha(hint, .12) : gamePane.visible ? root.scenePalette.button : Theme.surface
                        RowLayout {
                            id: chatContextRow
                            anchors.fill: parent; anchors.margins: 6; spacing: 6
                            ProviderIcon { provider: root.inspectedChannel.protocol || "squadspeak" }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                Label {
                                    id: chatContextTitle
                                    objectName: "conversationTitle"
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: root.channelLabel(root.inspectedChannel); textFormat: Text.PlainText
                                    font.weight: Font.DemiBold; font.pixelSize: Theme.fontSize(14); elide: Text.ElideRight
                                    Accessible.description: root.inspectedChannel.ownerName || root.inspectedChannel.name || ""
                                    TextToolTip { parent: chatContextTitle; text: chatContextTitle.text; visible: chatContextTitle.truncated && titleHover.hovered }
                                    HoverHandler { id: titleHover }
                                }
                                Label { objectName: "chatOnlyHint"; text: root.viewingVoice ? qsTr("Connected to voice") : root.current.chatReady ? qsTr("Chat only") : qsTr("Not connected"); font.pixelSize: Theme.fontSize(11); color: root.current.chatReady ? chatContext.hint : root.scenePalette.placeholderText }
                            }
                            Glyph { objectName: "conversationOwned"; symbol: "home"; visible: !root.inspectedChannel.private && (!!root.inspectedChannel.owned || root.inspectedHost === (root.current.ownId || root.network.ownId)); description: qsTr("You host"); color: root.scenePalette.highlight }
                            Glyph { symbol: "music"; visible: radio.enabled && !!root.inspectedChannel.music; description: qsTr("Radio"); color: root.scenePalette.highlight }
                            ActionButton {
                                objectName: "conversationOptions"
                                text: qsTr("Room options"); glyph: "more"; iconOnly: true; flat: true
                                onClicked: {
                                    if (root.inspectedChannel.private) {
                                        privateMessages.hostId = root.privateHostId(root.inspectedChannel)
                                        privateMessages.hostDeviceId = root.inspectedChannel.deviceId
                                        privateMessages.open()
                                    } else root.showChannelInfo(root.inspectedHost)
                                }
                            }
                        }
                    }
                    RowLayout {
                        id: chatActions
                        Layout.fillWidth: true
                        visible: !root.hasStudio && !root.inspectedChannel.private && !root.compactInput && (!root.splitChat || !root.viewingVoice)
                    }
                    RowLayout {
                        Layout.fillWidth: parent === chatActions
                        parent: root.splitChat && root.viewingVoice ? hostActions : chatActions
                        palette: root.gamePalette
                        visible: !root.hasStudio && !root.compactInput && !root.inspectedChannel.private
                        spacing: root.hasStudio ? 1 : 5
                        MemberSummary {
                            hostId: root.inspectedHost; members: root.inspectedChannel.members || []
                            visible: !!root.inspectedChannel.online && !root.viewingVoice
                            compact: gameChatColumn.width < 440 && root.chatRadio && root.chatRadio.active
                        }
                        Label { text: root.accessLabel(root.inspectedChannel.access); visible: !root.inspectedChannel.online; color: root.scenePalette.placeholderText }
                        Item { Layout.fillWidth: true; visible: !root.splitChat && !root.hasStudio }
                        RadioTransport {
                            compact: true
                            player: root.chatRadio
                            visible: (!root.splitChat || root.hasStudio) && !!root.chatRadio?.active
                        }
                        ActionButton {
                            objectName: "joinViewedChannel"; text: qsTr("Join")
                            iconOnly: gameChatColumn.width < 440 && root.chatRadio && root.chatRadio.active
                            glyph: iconOnly ? "headphones" : ""
                            visible: !root.inspectedChannel.private && root.activeHost !== root.inspectedHost
                            flat: true; onClicked: root.joinHost(root.inspectedHost)
                        }
                    }
                    Loader {
                        Layout.fillWidth: true
                        Layout.preferredHeight: visible ? (root.height < 460 ? 48 : 112) : 0
                        id: channelScreen
                        objectName: "channelScreen"
                        active: !!root.screen
                        visible: active && !root.studioSelected && !root.compactInput && !root.remote && (!!root.network.screenView.available || (root.screen && root.screen.active && root.screen.hostId === root.inspectedHost))
                        sourceComponent: ScreenPanel { share: root.screen; network: root.network; hostId: root.inspectedHost }
                    }
                    Label {
                        visible: root.screen && root.screen.error.length > 0
                        text: root.screen ? root.screen.error : ""; textFormat: Text.PlainText; color: Theme.danger
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                    }
                    ChatPanel {
                        id: chat
                        palette: root.gamePalette
                        showAddresses: root.showAddresses
                        objectName: "chatPanel"
                        historyActions: root.splitChat ? historyButtons : null
                        atHome:root.atHome
                        onJoinToPlay:if(root.atHome)root.network.joinHomeGame()
                        office: root.office
                        voice: root.voice
                        officeOpen: root.studioSelected && conversation.visible
                        inspector: root.sceneDetails
                        buildInSidebar: root.panelOpen && root.docked
                        editorSlot: root.buildLeft ? sideSlot : root.building ? drawer : null
                        studio: officeOpen && !root.panelOpen
                        onHistoryRequested: root.openPanel("chat")
                        musicPlaying: !!root.inspectedChannel.music
                        studioContainer: desktopOffice
                        toolbarInset: drawer.visible ? drawer.height : 0
                        network: root.network; animatedAvatars: root.animateAvatars
                        hostedChannel: root.inspectedOwner
                        radioAllowed: root.canControlRadio(root.inspectedHost)
                        screenShare: root.remote ? null : root.screen
                        onViewerRequested: channelScreen.item?.openViewer()
                        onStationsRequested: root.showStations(root.inspectedHost, true)
                        accessLabel:root.accessLabel;channels:root.channelList
                        onInvitationRequested:plan=>{ discover.doorPlan = plan; discover.linkOffice = true; discover.open() }
                        onOfficeChannelRequested:request=>{
                            const host=root.inspectedHost
                            if (request.op === "delete") {
                                root.selectedHost = host
                                removeOwnChannel.open()
                                return
                            }
                            if (request.op === "phone") { phone.present(host,request); return }
                            if (request.op === "access") {
                                if ((root.office.moderate && request.to===host) || (!root.remote && root.office.manager && root.network.ownedChannels.some(c=>c.id===request.to)))
                                    root.showChannelInfo(request.to,false,"all")
                                else if(request.to===root.activeHost)root.toggleMembers(request.to)
                                return
                            }
                            gamePane.confirmDeparture(function(){
                                if (!root.network.officeAction(host,request)) root.showNotice(qsTr("Room unavailable"))
                                else chat.passage = request.channel ? request : null
                            },null,root.currentGame,root.current.ownId)
                        }
                        onScreenRequested: {
                            if (root.screen.active) root.screen.stop()
                            else { root.selectedHost = root.inspectedHost; root.screen.refreshSources(); screenPicker.open() }
                        }
                        animationTime: root.avatarTime
                        memberLevel: function(id) { return root.inspectedHost === root.activeHost ? root.memberLevel(id) : 0 }
                        emptyContent: root.participantContent
                        keepPresenceVisible: root.externalVoice
                        onGameRequested: (host, id) => gamePane.openGame(host, id)
                        onMemberRequested: (member, contextual) => root.memberOptions(member, root.inspectedHost, contextual)
                        active: root.visible && visible
                        readable: active && !studio && root.active && !settings.visible
                        Layout.fillWidth: true; Layout.fillHeight: true
                    }
                    }
                }
            }
            Item {
                id: detailSlot
                visible: !!root.details && !discover.inOffice && !root.sceneDetails
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; Layout.preferredWidth: 1
                Item {
                    id: detailArea
                    objectName: "detailArea"
                    parent: !root.sceneDetails ? detailSlot : root.docked ? sideSlot : drawer
                    anchors.fill: parent
                    z: 2
                }
            }
        }
    }
    Rectangle {
        id: drawer
        palette: root.gamePalette
        objectName: "sceneDrawer"
        visible: root.building ? !root.buildLeft : (root.panelOpen || root.sceneDetails) && !root.docked
        x: mainLayout.x + panes.x; width: panes.width
        y: mainLayout.y + panes.y + panes.height - height
        property bool showInvitation: false
        // Space for the grip, composer, unread message and invitation actions.
        readonly property real minimumHeight: showInvitation ? 6*Theme.touchTarget+Theme.fontSize(22)
                                                            : Math.max(root.mobileKeyboard ? 244 : 182, chat.composerHeight + panelBar.implicitHeight + 40)
        height: root.building ? (chat.studioView?.build ? Math.min(474,panes.height*.72,chat.studioView.buildPanelHeight || Math.max(366,panes.height*.59))
                                                         : Math.min(324,panes.height*.58,Math.max(286,panes.height*.44))) :
                radioBrowser.opened && !radioBrowser.managing ? Math.min(panes.height,radioBrowser.implicitHeight+12) :
                wardrobe.opened ? Math.min(544,panes.height-Math.min(104,panes.height*.20)) :
                root.sceneDetails ? Math.max(1, panes.height-Math.min(130,panes.height*.19)) :
                Math.min(panes.height, Math.max(minimumHeight, Math.min(panes.height * root.drawerFraction,
                    panes.height - (root.studioSelected && !showInvitation ? 160 : 0))))
        radius: gamePane.visible ? 0 : Theme.panelRadius; color: root.scenePalette.alternateBase; clip: true
        function resize(pixels) {
            showInvitation = false
            root.drawerFraction = Math.max(.18,Math.min(.94,pixels/Math.max(1,panes.height)))
        }
        // Keep the board from interpreting taps or wheel input in the gaps between controls.
        MouseArea { anchors.fill:parent; z:-1; onWheel: wheel=>wheel.accepted=true }
        onVisibleChanged: if(visible && !Theme.reducedMotion && !gripArea.pressed) drawerReveal.restart()
        NumberAnimation { id:drawerReveal; target:drawer; property:"opacity"; from:.25; to:1; duration:150; easing.type:Easing.OutCubic }
    }
    Component {
        id: voiceRoster
        MemberGrid {
            objectName: "voiceRoster"
            hostId: root.activeHost; model: root.members; gallery: true
        }
    }
    readonly property Component externalLoungeContent: Component {
        Rectangle {
            id: lounge
            objectName: "externalVoiceLounge"
            clip: true
            color: Theme.surface
            // A local window seat, shared by phone booths and direct connections.
            // Speech animates the existing portraits without repainting the room.
            SceneCanvas {
                anchors.fill:parent
                readonly property int seed: Scenery.seedFor(root.activeHost,root.voiceChannel.protocol || "")
                readonly property color trim: Theme.raised
                onSeedChanged: requestPaint()
                onTrimChanged: requestPaint()
                onVisibleChanged: if(visible) requestPaint()
                Timer {
                    running:parent.visible && root.visible
                    repeat:true; interval:300000
                    onTriggered:parent.requestPaint()
                }
                onPaint: {
                    if(!visible || !width || !height)return
                    const c=getContext("2d"), now=new Date(), time=now.getHours()*60+now.getMinutes()
                    const sky=Scenery.climate(seed,now.getTime(),false)
                    const light=Scenery.solar(time,sky.rise,sky.set)
                    const h=height,w=width
                    c.reset()
                    RoomArt.valley(c,w,h,light,sky.season,sky.weather,seed)
                    const s=Math.min(1.35,w/440,h/200)
                    for(const x of [w*.12,w*.88]) {
                        c.fillStyle="#65395460";c.fillRect(x-2,0,4,h)
                        c.fillStyle="#84ffffff";c.fillRect(x+2,0,1.5,h)
                    }
                    c.fillStyle="#674b35"; c.fillRect(0,h*.73,w,h*.27)
                    c.fillStyle="#ad8051"; c.fillRect(0,h*.73,w,4*s)
                    for(let i=1;i<=5;i++) {
                        c.fillStyle="#402e201c"; c.fillRect(0,h*(.73+.054*i),w,2)
                    }
                    for(const dir of [-1,1]) {
                        c.save();c.translate(w/2+dir*(w/2-26*s),h*.80);c.scale(s,s)
                        Scenery.lantern(c,"#324053",1-light.light*.85); c.restore()
                    }
                    RoomArt.oval(c,w/2,h*1.1,w*.52,h*.32,"#452e2c")
                    RoomArt.oval(c,w/2,h*1.12,w*.51,h*.32,"#bd8753")
                    RoomArt.oval(c,w/2,h*1.14,w*.49,h*.32,"#34655d")
                    Scenery.festivalTrim(c,w,h,sky.festival,seed)
                }
            }
            MemberGrid {
                id: loungeGrid
                objectName: "externalLoungeGrid"
                anchors.centerIn: parent
                width: Math.max(0, Math.min(parent.width - 16, count <= 4 ? count * 170 : parent.width))
                height: Math.max(0, parent.height - 16)
                hostId: root.activeHost
                model: root.members
                gallery: true
                lounge: true
            }
        }
    }
    Menu {
        id: studioRoomMenu
        objectName:"studioRoomMenu"
        parent: voiceConnection
        popupType: Popup.Item
        x: Math.min(0,root.width-voiceConnection.mapToItem(root.contentItem,0,0).x-width-8)
        y: -implicitHeight-6
        width: Math.min(264,root.width-16)
        background: Rectangle { radius:Theme.controlRadius; color:Theme.surface; border.color:Theme.border }
        MenuAction {
            objectName:"studioRoomJoin";text:qsTr("Join");glyph:"headphones"
            visible:root.atHome
            onTriggered:root.joinHost(root.inspectedHost)
        }
        MenuAction {
            objectName:"studioRoomInfo";text:qsTr("Invitation")+" · "+qsTr("Room info");glyph:"link"
            onTriggered:root.showChannelInfo(root.inspectedHost,false)
        }
        MenuAction {
            objectName:"studioRoomConnect";text:qsTr("Add a room");glyph:"plus"
            visible:!root.remote && !chat.studioView?.editingRoom
            onTriggered:discover.open()
        }
        MenuAction {
            objectName:"studioRoomSwitch";text:qsTranslate("Studio","Rooms");glyph:"doors"
            enabled:!chat.studioView?.editingRoom
            onTriggered:if(chat.studioView) {
                if(root.sceneDetails)root.details.close()
                chat.studioView.panel("doors")
            }
        }
        MenuAction {
            objectName:"officeAccess"
            glyph:root.office.moderate?"shield":"person"
            text:root.office.moderate?qsTr("Manage member"):qsTr("Show all %1 members").arg(root.members.length)
            onTriggered:if(chat.studioView)chat.studioView.channelRequested({op:"access",to:root.inspectedHost})
        }
        MenuAction {
            objectName:"studioRadioManagement";glyph:"music";text:qsTr("Radio")
            visible:radio.enabled && !!root.office.radio
            onTriggered:root.showStations(root.inspectedHost)
        }
        MenuAction {
            objectName:"studioRoomLeave";text:qsTr("Leave");glyph:"leave";destructive:true
            visible:root.viewingVoice && (root.remote || root.inspectedHost!==root.network.ownId)
            onTriggered:root.leaveHost()
        }
    }
    footer: Rectangle {
        palette: root.gamePalette
        visible: !root.mobileKeyboard || root.showChat
        implicitHeight: visible ? controls.implicitHeight + 16 : 0
        color: root.scenePalette.alternateBase
        ColumnLayout {
            id: controls
            anchors.fill: parent; anchors.margins: 8; spacing: 4
            RowLayout {
                id: voiceRow
                objectName: "voiceActivity"
                visible: !!root.current.joined && !root.compactInput && !gamePane.visible && !gameSpeakers.inOffice
                Layout.fillWidth: true; spacing: 4
                Item {
                    id: footerSpeakers
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    Layout.preferredHeight: Math.min(42 + Theme.fontSize(18), Math.max(36, Theme.fontSize(18) + 8) + Math.max(0, root.height - 360) * 0.1)
                    ListView {
                        id: activeSpeakers
                        objectName: "activeSpeakers"
                        anchors.fill: parent
                        orientation: ListView.Horizontal; clip: true; cacheBuffer: 0
                        model: gamePane.visible || gameSpeakers.inOffice ? [] : root.speakers
                        ScrollBar.horizontal: ScrollBar {
                            objectName: "activeSpeakersScrollBar"
                            policy: activeSpeakers.contentWidth > activeSpeakers.width + 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                        }
                        delegate: MemberTile {
                            required property var modelData
                            objectName: "speaker_" + modelData.id
                            member: modelData; hostId: root.activeHost
                            width: Math.min(132, activeSpeakers.width / Math.min(3, Math.max(1, activeSpeakers.count)))
                            height: activeSpeakers.height
                            stacked: activeSpeakers.height >= 38 + Theme.fontSize(18)
                            portraitSize: Math.min(32, activeSpeakers.height - 8)
                            animate: x + width >= activeSpeakers.contentX && x <= activeSpeakers.contentX + activeSpeakers.width
                        }
                    }
                }
                ActionButton {
                    objectName: "voiceMembers"
                    text: root.members.length.toString(); glyph: "person"; flat: true
                    Accessible.name: qsTr("Show all %1 members").arg(root.members.length)
                    ToolTip.text: Accessible.name; ToolTip.visible: hovered; ToolTip.delay: 1000
                    onClicked: root.toggleMembers(root.activeHost)
                }
            }
            Rectangle {
                objectName:"pendingRequest"
                visible:!root.mobileKeyboard && !!root.incomingRequest.id && !channelInfo.inbox
                Layout.fillWidth:true;implicitHeight:Math.max(52,requestText.implicitHeight+12)
                color:Theme.raised;radius:Theme.panelRadius
                RowLayout {
                    anchors.fill:parent;anchors.margins:5;spacing:4
                    ActionButton {
                        objectName:"requestQueue";text:qsTr("Join request");flat:true;implicitWidth:46
                        Accessible.name:text+" · "+root.network.requests.length
                        Accessible.description:root.network.ownedChannels.length>1
                            ? qsTr("%1 wants to join %2").arg(root.incomingRequest.name||"").arg(root.incomingRequest.hostName||"")
                            : qsTr("%1 wants to join").arg(root.incomingRequest.name||"")
                        contentItem:Item {
                            VoiceAvatar {
                                width:34;height:34;anchors.centerIn:parent;circular:true;animated:false
                                name:root.incomingRequest.name||"";avatar:root.incomingRequest.avatarId||"mossling"
                            }
                            Label {
                                anchors.right:parent.right;anchors.rightMargin:-9;anchors.bottom:parent.bottom;anchors.bottomMargin:-7
                                padding:2;minimumPointSize:8;color:Theme.accentText;font.pixelSize:11;font.bold:true
                                text:root.network.requests.length
                                background:Rectangle {radius:9;color:Theme.accent}
                            }
                        }
                        onClicked:{
                            const room=root.incomingRequest.hostId
                            root.showChannelInfo(room,false,root.network.requests.some(r=>r.hostId!==room)?"inbox":"pending")
                        }
                    }
                    ColumnLayout {
                        id:requestText;Layout.fillWidth:true;Layout.minimumWidth:8;spacing:1
                        Label {
                            text:root.incomingRequest.name||"";font.weight:Font.DemiBold
                            Layout.fillWidth:true;elide:Text.ElideRight;textFormat:Text.PlainText
                        }
                        Label {
                            text:root.activeHost===root.incomingRequest.hostId ? qsTr("Join request")
                                : qsTr("Join request")+" · "+(root.incomingRequest.hostName||"")
                            Layout.fillWidth:true;color:Theme.muted;elide:Text.ElideRight
                            textFormat:Text.PlainText;font.pixelSize:Theme.fontSize(11)
                        }
                    }
                    ActionButton {
                        objectName:"inspectRequest";text:qsTr("Inspect");glyph:"info";iconOnly:true;flat:true
                        onClicked:root.inspectJoin(root.incomingRequest.id,root.incomingRequest.hostId)
                    }
                    ActionButton {
                        objectName:"approveRequest";text:qsTr("Approve");primary:true;glyph:"check";iconOnly:true
                        property var pressedRequest: ({})
                        onPressed:pressedRequest=root.incomingRequest
                        onCanceled:pressedRequest=({})
                        onClicked:{
                            const request=pressedRequest.id?pressedRequest:root.incomingRequest
                            root.decideRequest(request.id,request.hostId,true)
                            pressedRequest=({})
                        }
                    }
                }
            }
            RowLayout {
                id: footerActions
                Layout.fillWidth: true; spacing: root.splitChat ? 2 : 4
                StudioButton {
                    id: sceneChat; objectName: "panelChat"; visible: root.splitChat
                    text: qsTr("Chat"); glyph: "chat"; quiet: true; picked: root.panelOpen && !root.sidebarHosts
                    implicitHeight: 44; implicitWidth: 44
                    Accessible.description: root.inspectedChannel.unread ? qsTr("Unread messages") : ""
                    onClicked: {
                        if (picked) root.openPanel("")
                        else if (root.network.firstUnread && !root.remote) chat.revealMessage(root.network.firstUnread)
                        else root.openPanel("chat")
                    }
                    DragHandler {
                        target: null
                        xAxis.enabled: false
                        enabled: !root.docked
                        onActiveTranslationChanged: {
                            if(!active || activeTranslation.y>=-20) return
                            drawer.resize(-activeTranslation.y)
                            if(!sceneChat.picked) root.openPanel("chat")
                        }
                    }
                    UnreadDot {
                        objectName: "focusUnread"
                        anchors { top:parent.top; right:parent.right; margins: 4 }
                        visible: !sceneChat.picked && !!root.inspectedChannel.unread
                    }
                }
                StudioButton {
                    objectName: "panelHosts"; visible: root.splitChat
                    text: qsTr("Hosts"); glyph: "hosts"; quiet: true; picked: root.panelOpen && root.sidebarHosts
                    implicitHeight: 44; implicitWidth: 44
                    onClicked: root.openPanel(picked ? "" : "hosts")
                }
                RowLayout {
                    parent: root.splitChat ? hostActions : footerActions
                    visible: !root.mobileKeyboard && (!root.splitChat || root.sidebarHosts)
                    spacing: root.splitChat ? 0 : 4
                    StudioButton {
                        objectName: "addChannel"; visible: !root.remote
                        text: qsTr("Add room"); glyph: "plus"; quiet: true
                        implicitWidth: root.splitChat ? 44 : 36; implicitHeight: implicitWidth
                        onClicked: discover.open()
                    }
                    StudioButton {
                        objectName:"copyHostInvite"; implicitWidth:44; implicitHeight:44
                        visible:root.splitChat && !root.remote && !!root.inspectedHost
                                && !root.inspectedChannel.private && !["teamspeak","mumble"].includes(root.inspectedChannel.protocol)
                        enabled:!share.copyPending && !channelInfo.lookup
                        text:qsTr("Copy invitation link");quiet:true
                        Accessible.description:root.inspectedChannel.name || ""
                        glyph:channelInfo.quickRoom && share.copied ? "check" : "copy"
                        onClicked:channelInfo.copyCurrentRoom()
                        onVisibleChanged:if(!visible && channelInfo.quickRoom)channelInfo.clearInvitation()
                    }
                    StudioButton {
                        objectName: "searchChannels"; visible: root.splitChat || !root.showChat || root.wideLayout
                        text: qsTr("Search rooms"); glyph: "search"; quiet: true; picked: root.searchOpen
                        implicitWidth: root.splitChat ? 44 : 36; implicitHeight: implicitWidth
                        onClicked: root.searchOpen = !root.searchOpen
                    }
                }
                ActionButton { objectName: "openSettings"; visible: !root.mobileKeyboard && !root.remote; text: qsTr("Settings"); glyph: "settings"; iconOnly: true; flat: true; onClicked: root.openSettings(0) }
                ActionButton {
                    objectName: "backToChannels"
                    visible: root.showChat && !root.splitChat
                    text: qsTranslate("Tray", "Rooms"); iconOnly: true; flat: true
                    contentItem: Glyph { symbol: "down"; rotation: Qt.application.layoutDirection === Qt.RightToLeft ? -90 : 90 }
                    onClicked: root.showChannelList()
                }
                ActionButton {
                    id: voiceConnection
                    objectName: "voiceConnection"
                    implicitHeight: Theme.touchTarget
                    padding: 4
                    Layout.fillWidth: true; Layout.minimumWidth: root.splitChat ? 38 : 100
                    enabled: !!root.current.joined || root.atHome
                    text: root.atHome ? root.channelLabel(root.inspectedChannel) : root.current.joined ? [root.voiceScope, root.channelLabel(root.voiceChannel) || qsTr("Connected to voice")].filter(Boolean).join(" · ") : qsTr("Not connected")
                    glyph: "headphones"; flat: true
                    opacity: 1
                    horizontalAlignment: Text.AlignLeft
                    Accessible.name: root.atHome ? text+", "+qsTr("Chat only") : !root.current.joined ? qsTranslate("LocalChannel", "Not joined to a voice room.") : [qsTr("Connected to voice") + ": " + text,
                        !!root.voiceChannel.owned || root.activeHost === (root.current.ownId || root.network.ownId) ? qsTr("You host") : "",
                        radio.enabled && root.voiceChannel.music ? qsTr("Radio") : ""].filter(Boolean).join(", ")
                    contentItem: RowLayout {
                        spacing: 4
                        Glyph { symbol: root.studioSelected ? "doors" : root.teamVoice ? "lock" : "headphones"; color: root.current.joined ? root.scenePalette.highlight : root.scenePalette.placeholderText }
                        Label {
                            id: voiceChannelName
                            objectName: "voiceChannelName"
                            color: root.current.joined ? root.scenePalette.windowText : root.scenePalette.placeholderText
                            text: root.inGameVoice && root.width<580 ? root.channelLabel(root.voiceChannel) || voiceConnection.text : voiceConnection.text
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            Layout.fillHeight: true; Layout.minimumHeight: 0
                            textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignLeft; verticalAlignment: Text.AlignVCenter
                            fontSizeMode: Text.Fit; minimumPixelSize: 12
                            wrapMode: Text.WordWrap; elide: Text.ElideRight
                        }
                    }
                    background: Rectangle {
                        radius: Theme.controlRadius
                        color: root.current.joined ? Qt.rgba(root.scenePalette.highlight.r, root.scenePalette.highlight.g, root.scenePalette.highlight.b, voiceConnection.down ? 0.25 : 0.16) : root.scenePalette.alternateBase
                        border.width: voiceConnection.activeFocus ? 1 : 0; border.color: root.scenePalette.highlight
                    }
                    checked: root.details === channelInfo && root.selectedHost === root.activeHost
                    TextToolTip { parent: voiceConnection; text: voiceConnection.text; visible: voiceConnection.hovered && voiceChannelName.truncated }
                    onClicked: { if(root.studioSelected)studioRoomMenu.open(); else root.showChannelInfo(root.activeHost, true) }
                }
                ActionButton { objectName: "mute"; visible: !root.mobileKeyboard; text: root.micMuted ? qsTr("Unmute microphone") : qsTr("Mute microphone"); glyph: root.micMuted || (!root.remote && !root.voice.available) ? "mute" : "mic"; iconOnly: true; flat: true; checked: root.micMuted; enabled: !root.remote || root.network.remoteAllowed; onClicked: root.remote ? root.network.remoteAction("mute", {value: !root.micMuted}) : root.voice.setMuted(!root.micMuted) }
                ActionButton { objectName: "deafen"; visible: !root.mobileKeyboard; text: root.outputMuted ? qsTr("Enable speakers") : qsTr("Mute speakers"); glyph: root.outputMuted ? "deafen" : "speaker"; iconOnly: true; flat: true; checked: root.outputMuted; enabled: !root.remote || root.network.remoteAllowed; onClicked: root.remote ? root.network.remoteAction("deafen", {value: !root.outputMuted}) : root.voice.setDeafened(!root.outputMuted) }
                ActionButton {
                    objectName: "remoteToggle"
                    visible: !root.mobileKeyboard && (root.remote || root.network.remoteOffers.length > 0)
                    text: root.remote ? qsTr("Return to this device") + "\n" + (root.current.name || root.network.controlTargetName)
                        : qsTr("Remote control") + (root.network.remoteOffers.length === 1 ? "\n" + root.network.remoteOffers[0].name : "")
                    glyph: "remote"; iconOnly: true; flat: true; checked: root.remote
                    onClicked: {
                        if (root.remote) root.network.setRemoteMode(false)
                        else if (root.network.remoteOffers.length === 1) root.controlDevice(root.network.remoteOffers[0].id)
                        else remoteTargets.open()
                    }
                }
            }
            ActionButton {
                objectName: "pttButton"
                Layout.fillWidth: true
                visible: !root.mobileKeyboard && root.touchControls && (root.voice.pushToTalk || root.remote)
                text: root.voice.pttButtonHeld ? qsTr("Transmitting key held") : qsTr("Hold to talk")
                glyph: "mic"; checked: root.voice.pttButtonHeld
                onPressed: root.voice.setPttButtonHeld(true)
                onReleased: root.voice.setPttButtonHeld(false)
                onCanceled: root.voice.setPttButtonHeld(false)
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !root.mobileKeyboard && (statusMessage.text.length > 0 || retryIdentity.visible)
                Label {
                    id: statusMessage
                    objectName: "channelStatus"
                    Layout.fillWidth: true
                    text: {
                        if (!root.network.ready && root.network.status) return root.network.status
                        if (root.voice.error) return root.voice.error
                        if (root.notice && !(roomAddressStatus.visible && roomAddressStatus.text === root.notice))
                            return root.notice
                        return root.remote && (!root.network.controlConnected || !root.network.remoteAllowed) ?
                            root.network.controlStatus : ""
                    }
                    textFormat: Text.PlainText; font.pixelSize: Theme.fontSize(11); color: root.voice.error ? Theme.danger : Theme.muted
                    maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
                    TextToolTip { parent: statusMessage; text: statusMessage.text; visible: statusMessage.truncated && statusHover.hovered }
                    HoverHandler { id: statusHover }
                }
                ActionButton {
                    id: retryIdentity
                    objectName: "retryIdentity"
                    text: qsTr("Retry")
                    visible: !root.network.ready
                    enabled: !root.network.initializing
                    onClicked: root.network.initialize()
                }
            }
        }
    }
}
