pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

Pane {
    id: root
    objectName: "gamePane"
    required property var network
    required property var voice
    property string hostId: ""
    property string gameId: ""
    property var game: ({})
    // Bind the live roles so a loaded lobby follows a change of game.
    readonly property color surface: {
        switch(root.game.arcade ? root.game.game : "elements") {
        case "convoy":return "#0c2536"
        case "islands":return "#0f303b"
        case "forest":case "frontier":case "funken":return "#122e2b"
        case "loot":case "relic":case "word":return "#291d34"
        case "neon":case "trail":case "storm":return "#181c36"
        default:return Theme.gameBar
        }
    }
    readonly property color accent: {
        switch(root.game.arcade ? root.game.game : "elements") {
        case "convoy":return "#72efdf"
        case "echo":case "frontier":case "loot":return "#ffcf84"
        case "word":case "relic":return "#ffb586"
        case "neon":case "trail":case "storm":return "#ceaaff"
        case "elements":case "cloud":case "islands":return "#85d7ff"
        default:return "#81e7ba"
        }
    }
    readonly property color ink: "#f0f7fa"
    readonly property color muted: "#b9ced9"
    readonly property color divider: Qt.tint(surface,Qt.alpha(accent,.35))
    palette.window: surface
    palette.windowText: ink
    palette.buttonText: ink
    palette.text: ink
    palette.alternateBase: surface
    palette.base: Qt.tint(surface, "#38000a13")
    palette.button: Qt.tint(surface,Qt.alpha(accent,.12))
    palette.mid: divider
    palette.light: divider
    palette.highlight: accent
    palette.highlightedText: "#0c1a28"
    palette.placeholderText: muted
    palette.dark: muted
    palette.link: accent
    property string identity: ""
    property int selected: -1
    property int core: -1
    property int trap: -1
    Timer { id: rejectedOrder; interval: 3000 }
    readonly property string actionError: rejectedOrder.running
        ? qsTranslate("GamePane", "That game action is no longer available.") : ""
    property var pendingDeparture: null
    property var cancelledDeparture: null
    property bool dismissOnFinish: false
    property string pendingResultId: ""
    property var gameMembers: ({})
    property bool animatedAvatars: true
    property double animationTime: 0
    property var memberLevel: function(id) { return 0 }
    signal activated()
    signal closed()
    signal feedbackRequested(string kind, real pan)
    function feedback(kind, pan=0) {
        if (Theme.windowPresented(Window.visibility)) feedbackRequested(kind,pan)
    }
    function elementContact(field, kind, point) {
        if (!visible || !participant || width <= 0) return
        const local = field.mapToItem(root, point.x, point.y)
        feedback(kind, Math.max(-1, Math.min(1, 2 * local.x / width - 1)))
    }
    readonly property alias speakerSlot: speakerSlot
    property bool canControlRadio: false
    signal radioRequested(string channelId)
    readonly property bool shortWide: width > height * 1.5 && height < 430
    readonly property bool canAddComputer: !game.arcade && game.phase === "waiting" && players.length === 1 && game.owner === identity
    component PlayerAvatar: VoiceAvatar {
        readonly property var profile: root.member(identity)
        systemMessage: !!(root.players.find(p => p.id === identity) || {}).computer
        name: root.name(identity); avatar: root.avatar(identity); circular: true
        animated: root.animatedAvatars && root.visible
        animationTime: root.animationTime
        level: root.memberLevel(identity)
        available: profile.available === undefined || profile.available
        online: profile.online === undefined || profile.online
        muted: !!profile.muted; deafened: !!profile.deafened; sleeping: !!profile.sleeping
        music: !!profile.music; provider: profile.provider || ""
    }
    readonly property var players: game.players || []
    // Retain only the seat identities. Scores change every tick and should
    // never reshuffle portraits. A substitute or a returning player can.
    property var portraitOwners: []
    onPlayersChanged: {
        if (players.length !== portraitOwners.length ||
            players.some((p,i) => (p.computer ? "" : p.id) !== portraitOwners[i]))
            portraitOwners = players.map(p => p.computer ? "" : p.id)
    }
    readonly property var botPortraits: {
        if (!portraitOwners.includes("")) return []
        const catalog = voice.avatars
        const taken = new Set()
        for (const id of portraitOwners) {
            if (!id) continue
            const face = avatar(id)
            taken.add(catalog.includes(face) ? face : voice.avatarFallback(face))
        }
        return portraitOwners.map((id,seat) => {
            if (id) return ""
            let index = (seat * 7 + 2) % catalog.length
            while (taken.size < catalog.length && taken.has(catalog[index]))
                index = (index + 1) % catalog.length
            taken.add(catalog[index])
            return catalog[index]
        })
    }
    readonly property int localSeat: players.findIndex(p => p.id === identity)
    readonly property var me: players[localSeat] || ({})
    readonly property bool participant: !!me.id
    readonly property bool playing: ["waiting", "preparing", "playing", "duel"].includes(game.phase)
    readonly property bool settingUp: participant && !me.ready && ["waiting", "preparing"].includes(game.phase)
    readonly property bool myTurn: game.phase === "playing" && game.turn === identity
    readonly property var duel: game.duel || ({})
    readonly property var attacker: (game.board || [])[duel.from] || ({})
    readonly property var defender: (game.board || [])[duel.to] || ({})
    readonly property var fighter: attacker.owner === identity ? attacker : defender.owner === identity ? defender : ({})
    readonly property bool choosing: participant && !game.choice && needsChoice(identity)
    readonly property var current: network.remoteMode ? network.remoteView : network
    readonly property var roster: (current.participants || []).concat(current.chatMembers || [])
    readonly property string statusText: !game.id ? qsTranslate("GamePane", "Game unavailable")
        : game.phase === "finished" ? qsTranslate("GameCard", "%1 wins!").arg(name(game.winner))
        : game.phase === "cancelled" ? qsTranslate("GameCard", "Game ended")
        : settingUp ? (trap < 0 ? qsTranslate("GamePane", "Place trap") : qsTranslate("GamePane", "Place core"))
        : game.phase === "duel" ? (!choosing ? qsTranslate("GamePane", "Waiting for the other player")
            : (game.lastBattle || {}).effect === "tie" ? qsTranslate("GamePane", "Same element. Choose again.") : qsTranslate("GamePane", "Choose an element"))
        : myTurn ? qsTranslate("GamePane", "Your turn") : game.phase === "playing" ? qsTranslate("GamePane", "%1's turn").arg(name(game.turn)) : qsTranslate("GamePane", "Waiting for the other player")
    implicitWidth: 320; implicitHeight: 0
    padding: 0
    background: Rectangle {color: root.surface}
    function name(id) { if (!game.arcade && (players.find(p => p.id === id) || {}).computer) return qsTranslate("GamePane", "Computer"); return member(id).name || (players.find(p => p.id === id) || {}).name || "" }
    function member(id) { return roster.find(p => p.id === id) || gameMembers[id] || ({}) }
    function avatar(id) { const p = member(id); return p.avatarId || p.avatar || (id === network.ownId ? voice.avatar : "mossling") }
    function remaining(id) { return (game.board || []).filter(p => p.owner === id).length }
    function captured(id) { const opponent = players.find(p => p.id !== id); return opponent ? 14 - remaining(opponent.id) : 0 }
    function marksTurn(player, field) {
        if (!player?.id) return false
        if (game.phase === "duel") return needsChoice(player.id) && !player.chosen
        return game.phase === "playing" && (field.effectRunning ? field.motion.attacker : game.turn) === player.id
    }
    function needsChoice(id) {
        const piece = attacker.owner === id ? attacker : defender.owner === id ? defender : ({})
        return game.phase === "duel" && (piece.kind === "neutral"
            || (["fire", "water", "ice"].includes(piece.kind) && attacker.kind === defender.kind))
    }
    function dismissActionNotice() {
        rejectedOrder.stop()
        actionNotice.dismissed = !!game.error
    }
    function act(action, values) {
        const selection = Object.assign({id: gameId, round: game.round || 0}, values || {})
        const accepted = network.gameAction(action, selection, hostId, identity)
        if (accepted) {
            rejectedOrder.stop()
            // Sending clears the channel error before the next reply. A repeated
            // refusal must be distinguishable from the one already dismissed.
            if (actionNotice.dismissed && game.error) refresh()
        } else {
            actionNotice.dismissed = false
            rejectedOrder.restart()
        }
        return accepted
    }
    function refresh() {
        if (!gameId) return
        const previous = game
        const next = network.gameView(hostId, gameId, identity)
        // The host reserves a seat from launch, including setup and duels.
        // Keep the board until its snapshot arrives. An open lobby releases the seat.
        if (next.phase === "cancelled" && next.reason === "disconnected" && next.arcade
            && next.id === previous.id && current.joinedHostId === hostId
            && (previous.reconnecting || (playing && previous.phase !== "waiting" && !next.connected)))
            next.reconnecting = true
        game = next
        if (previous.phase !== game.phase) rejectedOrder.stop()
        if (previous.arcade && !participant) { clearView(); closed(); return }
        if (game.arcade && previous.phase === "playing" && game.phase === "playing" && game.game !== "elements") return
        const known = Object.assign({}, gameMembers)
        // Qt's list-backed maps can refer to another row after a participant leaves.
        for (const player of players) { const profile = roster.find(p => p.id === player.id); if (profile) known[player.id] = Object.assign({}, profile) }
        gameMembers = known
        if (game.setup) { core = game.core; trap = game.trap }
        else if (game.error) core = -1
        if (!myTurn) selected = -1
        const battle = game.lastBattle || ({})
        const newBattle = battle.number && (battle.number !== previous.lastBattle?.number
                                             || battle.effect !== previous.lastBattle?.effect)
        if (visible && participant && previous.id === game.id) {
            if (game.arcade && previous.phase === "waiting" && game.phase !== "waiting" && playing)
                feedback("game-start")
            if (newBattle && choosing && ["tie", "choose"].includes(battle.effect)) feedback("game-choose")
            if (game.phase !== previous.phase && game.phase === "finished") {
                pendingResultId = game.id
            } else if (game.game === "elements" && !newBattle && game.phase === "playing"
                       && (previous.phase === "preparing" || game.round !== previous.round)) {
                const actor = previous.phase === "playing" ? previous.turn : undefined
                const sound = Info.turnCue(actor, game.turn, identity)
                if (sound) feedback(sound)
            }
        }
        if (dismissOnFinish && !playing) finishClose()
    }
    onVisibleChanged: {
        if (!visible) {
            pendingResultId = ""
            help.close()
            focus = false
        }
        else if (game.arcade) Qt.callLater(refresh)
    }
    onPlayingChanged: if (!playing) help.close()
    function clearView() {
        pendingResultId = ""
        if (computerConfirmation.opened) computerConfirmation.reject()
        if (departure.opened) departure.reject()
        help.close()
        dismissOnFinish = false
        gameId = ""; game = ({}); gameMembers = ({})
        rejectedOrder.stop()
        selected = -1; core = -1; trap = -1
    }
    function openGame(host, id) {
        const actor = network.remoteMode ? network.remoteView.ownId : network.ownId
        if (gameId !== id || hostId !== host || identity !== actor) clearView()
        dismissOnFinish = false
        hostId = host; gameId = id
        identity = actor
        refresh()
        activated()
    }
    function pick(cell, sourceBoard) {
        const piece = (game.board || [])[cell] || ({})
        if (settingUp) {
            if (piece.owner !== identity || core >= 0 || cell === trap) return
            if (trap < 0) { trap = cell; feedback("piece-trap") }
            else { core = cell; feedback("piece-core"); if (!act("setup", {core: core, trap: trap})) core = -1 }
        } else if (myTurn) {
            if (piece.owner === identity && ["neutral", "fire", "water", "ice"].includes(piece.kind)) {
                if (selected === cell) { selected = -1; return }
                if (game.arcade && !(sourceBoard || board).canStep(identity,cell)) return
                selected = cell; feedback("piece-" + piece.kind)
            } else if ((sourceBoard || board).legal(cell)) { act("move", {from: selected, to: cell}); selected = -1 }
        }
    }
    function confirmDeparture(action, cancelled, activity, actor) {
        const target = activity || game, player = actor || identity
        const participants = target.players || []
        if (!["waiting", "preparing", "playing", "duel"].includes(target.phase)
            || !participants.some(p => p.id === player)) { action(); return }
        if (cancelledDeparture) cancelledDeparture()
        // A voice switch may concern a different match than the one in this pane.
        // Set the prompt once, while closed, instead of relaying every board resize.
        departure.contentItem.text = target.arcade ? "" : participants.length>1 ?
            qsTranslate("GamePane", "Leaving gives the other player the win.") :
            qsTranslate("GamePane", "Cancel this invitation?")
        pendingDeparture = action
        cancelledDeparture = cancelled || null
        // This may come from another room's chat. Navigation belongs to the
        // accepted action, so cancelling never has to reconstruct that view.
        if (!departure.opened) departure.open()
    }
    function finishClose() {
        if (playing) return
        dismissOnFinish = false
        if (participant) act("dismiss")
        clearView()
        closed()
    }
    function close() {
        confirmDeparture(function() {
            root.dismissOnFinish = true
            if (root.playing && !root.act("leave")) { root.dismissOnFinish = false; return }
            if (root.dismissOnFinish) root.finishClose()
        })
    }
    Connections {
        target: root.network
        function onGameUpdated() { if (root.game.arcade && root.visible) root.refresh() }
        function onChatChanged() { root.refresh() }
        function onRemoteChanged() {
            const actor = root.network.remoteMode ? root.network.remoteView.ownId : root.network.ownId
            if (root.identity && root.identity !== actor) {
                root.clearView()
                const game = root.current.currentGame || ({})
                if (game.id) root.openGame(game.hostId, game.id)
                else root.closed()
            } else root.refresh()
        }
    }
    Item {
        anchors.fill: parent
        Rectangle {
            id:headerWash
            width: parent.width; height: gameHeader.height
            // The same space carries turn ownership in every turn-based game.
            // Simultaneous games keep the scene colour until a turn is assigned.
            readonly property color cue: actorRow.visible ? (actorIcon.mine ? "#ffd582" : Info.playerColor(gameHeader.actor))
                                                         : root.palette.highlight
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop { position:0; color:Qt.tint(root.palette.window,Qt.alpha(headerWash.cue,actorRow.visible?.22:.12)) }
                GradientStop { position:.66; color:root.palette.window }
                GradientStop { position:1; color:root.palette.base }
            }
            Rectangle {
                anchors.bottom:parent.bottom
                width:parent.width;height:actorRow.visible?2:1
                gradient:Gradient {
                    orientation:Gradient.Horizontal
                    GradientStop {position:0;color:Qt.alpha(headerWash.cue,.22)}
                    GradientStop {position:.14;color:headerWash.cue}
                    GradientStop {position:1;color:"transparent"}
                }
            }
        }
        component GameAction: StudioButton {
            id: button
            implicitHeight: gameHeader.controlSize
            implicitWidth: implicitHeight
            quiet: true
            contentItem: Glyph {
                symbol: button.glyph
                color: button.destructive ? "#ffacac" : root.ink
            }
            padding: (implicitHeight-18)/2
            background: Rectangle {
                radius:Theme.controlRadius
                color:button.down || button.hovered ? Qt.alpha(root.ink,.14) : "transparent"
                border.width:button.visualFocus?2:0; border.color:root.ink
            }
        }
        component TurnLabel: Label {
            Layout.fillWidth:true; Layout.minimumWidth:0
            Layout.preferredHeight:gameHeader.controlSize
            fontSizeMode:Text.Fit; minimumPixelSize:12; verticalAlignment:Text.AlignVCenter
            wrapMode:Text.Wrap; elide:Text.ElideRight
            textFormat:Text.PlainText
            Accessible.name:text
        }
        RowLayout {
            id: gameHeader
            readonly property int controlSize:root.height<410 && root.width<360 ? 38 : Theme.touchTarget
            spacing: 2
            width: parent.width
            z: 2
            GameAction {
                objectName: "gameInfo"
                visible: !!root.network.arcadeRules[root.game.game]?.board
                text: qsTranslate("GamePane", "Information")
                glyph: "info"; iconOnly: true; flat: true
                focusPolicy: Qt.TabFocus
                onClicked: help.open()
            }
            readonly property int actor: {
                if (!root.game.arcade || root.game.phase!=="playing") return -1
                const d=root.game.data || {}
                switch (root.game.game) {
                case "loot": return Info.lootActor(d)
                case "forest": {
                    const offer=d.offers?.[root.me.team]
                    return d.phase==="build" && offer?.[3]<0 ? offer[0] : -1
                }
                case "elements": case "echo": case "funken": case "relic":
                    return (arcade.item as ArcadePane)?.presentedTurn ?? d.turn ?? -1
                default: return -1 // Simultaneous play or roles shown together above the board.
                }
            }
            GridLayout {
                id: heading
                visible: (!actorRow.visible && !elementPrompt.visible) || root.width>=625
                Layout.fillWidth:true; Layout.minimumWidth:0
                Layout.maximumWidth:actorRow.visible || elementPrompt.visible ? root.width*.33 : Infinity
                // Keep both lines inside the existing toolbar. Reserve the same
                // space as scores change so a hit never reframes the map.
                readonly property bool stacked:progress.visible && width<Theme.fontSize(168)
                columns:stacked ? 1 : 2
                rowSpacing:0; columnSpacing:4
                Label {
                    objectName:"arcadeTitle"
                    color:root.ink; font.bold:true
                    Layout.fillWidth:true; Layout.minimumWidth:0
                    Layout.preferredHeight:heading.stacked ? gameHeader.controlSize/2 : gameHeader.controlSize
                    fontSizeMode:Text.Fit; minimumPixelSize:13
                    verticalAlignment:Text.AlignVCenter
                    elide:Text.ElideRight; text: Info.title(root.game.arcade ? root.game.game : "elements")
                }
                RowLayout {
                    visible:progress.text.length>0
                    spacing:4; Layout.minimumWidth:0
                    Layout.preferredHeight:heading.stacked ? gameHeader.controlSize/2 : gameHeader.controlSize
                    Glyph {
                        objectName:"arcadeObjective"
                        visible:progress.visible && (progress.squad || root.game.game==="islands")
                        symbol:"flag";color:root.ink;Accessible.ignored:true
                        Layout.preferredWidth:progress.font.pixelSize;Layout.preferredHeight:progress.font.pixelSize
                    }
                    Label {
                        id: progress
                        objectName:"arcadeProgress"
                        visible:text.length>0
                        horizontalAlignment:Text.AlignLeft
                        Layout.rightMargin:4; Layout.minimumWidth:0; Layout.fillWidth:true
                        color:root.ink; font.bold:true
                        font.pixelSize:heading.stacked ? Math.min(17,Theme.fontSize(13)) : Theme.fontSize(root.width<440 ? 13 : 15)
                        fontSizeMode:Text.HorizontalFit; minimumPixelSize:12
                        textFormat:Text.PlainText
                        readonly property bool squad:root.game.game==="neon"
                        readonly property bool cloud:root.game.game==="cloud"
                        readonly property int defeated:cloud ? root.game.data?.kills?.[root.localSeat] ?? 0 : 0
                        readonly property int points:!visibleGame ? 0 : squad ?
                            root.players.reduce((n,p)=>p.team===root.me.team?n+p.score:n,0) : (root.me.score||0)
                        readonly property bool visibleGame:root.game.phase==="playing" &&
                            ["cloud","storm","frontier","neon","islands"].includes(root.game.game)
                        text:{
                            if(!visibleGame)return ""
                            const d=root.game.data
                            if(squad)return d?.goal ? points+"/"+d.goal : ""
                            if(root.game.game==="islands")return points+"/"+(d?.ports?.length||0)
                            return cloud ? "♜ "+points+"   ⚔ "+defeated : "★ "+points
                        }
                        Accessible.name:cloud ? qsTranslate("ArcadePane","Damage")+" "+points+", "+
                            qsTranslate("ArcadePane","Defeated")+" "+defeated :
                            (squad?Info.teamName(root.game.id,root.me.team)+" ":"")+
                            (root.game.game==="islands"?qsTranslate("ArcadePane","Islands"):
                            qsTranslate("ArcadePane","Points"))+" "+text
                        onPointsChanged:if(visible)scorePulse.restart()
                        SequentialAnimation {
                            id:scorePulse
                            NumberAnimation {target:progress;property:"scale";to:1.13;duration:110;easing.type:Easing.OutQuad}
                            NumberAnimation {target:progress;property:"scale";to:1;duration:230;easing.type:Easing.InOutQuad}
                        }
                    }
                }
            }
            RowLayout {
                id: actorRow
                visible:gameHeader.actor>=0 && gameHeader.actor<root.players.length
                Layout.fillWidth:true; Layout.minimumWidth:36
                Layout.leftMargin:5; spacing:9
                ArcadeAvatar {
                    id: actorIcon
                    z:1
                    objectName:"arcadeTurnAvatar"
                    pane:root; seat:gameHeader.actor
                    turnMarker:actorRow.visible
                    Accessible.name:Info.turnLabel(root.players,root.localSeat,seat)
                    Layout.preferredWidth:root.height<410 ? 22 : 26
                    Layout.preferredHeight:Layout.preferredWidth
                    onSeatChanged: if(seat>=0 && visible) handover.restart()
                    NumberAnimation {id:handover; target:actorIcon; property:"scale"; from:.72; to:1; duration:320; easing.type:Easing.OutBack}
                }
                TurnLabel {
                    id: turnName
                    objectName:"arcadeTurnName"
                    color:actorIcon.mine ? "#25182d" : root.ink
                    // Keep the text beside the portrait even when the name uses another script.
                    horizontalAlignment:Text.AlignLeft
                    wrapMode:Text.WordWrap
                    leftPadding:5; rightPadding:5
                    background: Item {
                        Rectangle {
                            objectName:"personalTurn"
                            visible:actorIcon.mine
                            anchors.verticalCenter:parent.verticalCenter
                            anchors.left:parent.left; anchors.leftMargin:-22
                            width:Math.min(turnName.width+22,turnName.paintedWidth+38)
                            height:Math.min(parent.height,Math.max(28,turnName.paintedHeight+6))
                            radius:height/2; color:"#ffdc76"
                        }
                    }
                    text:actorIcon.name
                    font.bold:true
                }
            }
            Image {
                visible: elementPrompt.visible && root.settingUp
                source: visible ? board.art(root.trap<0 ? "trap" : "core") : ""
                sourceSize: Qt.size(96,96)
                Layout.preferredWidth:32; Layout.preferredHeight:32; Layout.rightMargin:4
                fillMode: Image.PreserveAspectFit
                Accessible.ignored: true
            }
            TurnLabel {
                id: elementPrompt
                objectName:"elementsPlacement"
                visible: !!root.game.arcade && root.game.game==="elements" && (root.game.phase==="duel" || root.game.phase==="preparing")
                font.bold:root.settingUp; color:root.settingUp ? "#ffdc76" : root.ink
                text:root.statusText
            }
            GameAction {
                objectName: "gameRadio"
                visible: root.canControlRadio
                text: qsTranslate("Channels","Radio")
                glyph: "music"; iconOnly: true; flat: true
                onClicked: root.radioRequested(root.hostId)
            }
            GameAction {
                objectName: "arcadeZoom"
                readonly property var camera: (arcade.item as ArcadePane)?.camera
                visible: !!camera
                iconOnly: true; flat: true
                glyph: camera?.enlarged ? "fit" : "magnify"
                text: camera?.enlarged ? qsTr("Fit to screen") : qsTr("Zoom in")
                onClicked: camera?.toggle()
            }
            GameAction { objectName: "gameLeave"; destructive: root.playing; text: root.playing ? qsTranslate("GameCard", "Leave") : qsTranslate("Channels", "Close"); glyph: "leave"; iconOnly: true; flat: true; onClicked: root.close() }
        }
        Loader {
            id: arcade
            active: !!root.game.arcade
            focus: active
            anchors { top: gameHeader.bottom; topMargin: 0; left: parent.left; right: parent.right; bottom: parent.bottom }
            sourceComponent: ArcadePane { pane: root }
        }
        Item {
            id: speakerSlot
            // Overlay the playfield without stealing taps, camera gestures or keyboard focus.
            z: 10
            enabled: false
            x: 8
            y: arcade.y + 4 + ((arcade.item as ArcadePane)?.speakerTop ?? 40)
            width: Math.max(0, parent.width - 16)
            height: Math.max(0, parent.height - y)
        }
        RowLayout {
            id: gamePlayers
            width: parent.width
            y: root.shortWide ? (parent.height - height) / 2 : gameHeader.height + 4
            spacing: root.shortWide ? board.width + 20 : 12
            z: 1
            visible: !root.game.arcade && (!["finished", "cancelled"].includes(root.game.phase) || board.effectRunning)
            Repeater {
                model: root.game.arcade ? 0 : 2
                ColumnLayout {
                    id: playerHud
                    required property int index
                    objectName: "gamePlayer_" + index
                    readonly property var player: root.players[index] || ({})
                    readonly property bool acting: root.marksTurn(player, board)
                    readonly property bool highlighted: acting || (["waiting", "preparing"].includes(root.game.phase) && !!player.ready)
                    Layout.fillWidth: true; spacing: 4
                    Item {
                        Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: root.height < 430 ? 52 : 70; Layout.preferredHeight: Layout.preferredWidth
                        Rectangle {
                            anchors.fill: parent; radius: playerHud.player.id === root.identity ? width / 2 : 12
                            property color team: playerHud.player.id === root.identity ? board.selfColor : board.opponentColor
                            color: playerHud.highlighted ? Qt.rgba(team.r, team.g, team.b, 0.25) : "transparent"
                            border.color: playerHud.player.id ? team : root.palette.mid; border.width: playerHud.highlighted ? 3 : 1
                        }
                        SceneMotion.TurnLight { portrait:true; visible: playerHud.acting }
                        SceneMotion.TurnMarker {
                            visible: playerHud.acting
                            radius: playerHud.player.id === root.identity ? width / 2 : 15
                        }
                        PlayerAvatar { objectName: "gameAvatar_" + playerHud.index; anchors.fill: parent; anchors.margins: 5; visible: !!playerHud.player.id; identity: playerHud.player.id || "" }
                        ActionButton { hints:false
                            objectName: visible ? "gameAddComputer" : ""
                            anchors.fill: parent; visible: !playerHud.player.id && root.canAddComputer
                            text: qsTranslate("GamePane", "Computer"); glyph: "plus"; iconOnly: true; flat: true
                            onClicked: computerConfirmation.open()
                        }
                        Glyph { anchors.centerIn: parent; symbol: "person"; color: root.palette.placeholderText; visible: !playerHud.player.id && !root.canAddComputer }
                        Glyph { anchors.right: parent.right; anchors.bottom: parent.bottom; symbol: "check"; color: root.palette.highlight; visible: !!playerHud.player.ready && ["waiting","preparing"].includes(root.game.phase) }
                    }
                    Label { text: root.name(playerHud.player.id); textFormat: Text.PlainText; font.weight: Font.DemiBold; color: root.palette.windowText; elide: Text.ElideRight; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                    Accessible.role: Accessible.Grouping
                    Accessible.name: player.name || qsTranslate("GamePane", "Waiting for the other player")
                    Accessible.description: highlighted ? root.statusText : ""
                }
            }
        }
        Item {
            id: boardArea
            visible: !root.game.arcade
            width: parent.width
            y: root.shortWide ? 0 : gameHeader.height + gamePlayers.height + 8
            height: Math.max(0, parent.height - y)
            GameBoard {
                id: board
                objectName: "gameBoard"
                anchors.centerIn: parent
                width: Math.max(0, Math.min(parent.width - (root.shortWide ? 190 : 10), parent.height * 7 / 6 - 10)); height: width * 6 / 7
                game: root.game.arcade ? ({}) : root.game; identity: root.identity; core: root.core; trap: root.trap
                placementHint: settingUp ? root.statusText : ""
                settingUp: root.settingUp; selected: root.selected; myTurn: root.myTurn; choosing: root.choosing
                onCellPicked: cell => root.pick(cell)
                onElementPicked: kind => root.act("choose", {choice: kind})
                onPieceHeard: kind => root.feedback("piece-" + kind)
                onImpactCue: (kind, point) => root.elementContact(board, kind, point)
                Accessible.role: Accessible.Grouping; Accessible.name: root.statusText
            }
            Rectangle {
                id: result
                objectName: "gameResult"
                anchors.fill: parent; radius: 16
                visible: ["finished","cancelled"].includes(root.game.phase) && !board.effectRunning
                color: "#ef102624"
                property real reveal: 1
                function playOutcome() {
                    if (!visible || !root.pendingResultId || root.pendingResultId !== root.game.id) return
                    root.pendingResultId = ""
                    root.feedback(!root.game.winner ? "game-draw" : root.game.winner === root.identity ? "game-win" : "game-end")
                }
                onVisibleChanged: if (visible) { celebration.restart(); Qt.callLater(playOutcome) }
                NumberAnimation { id: celebration; target: result; property: "reveal"; from: 0; to: 1; duration: 800 }
                SceneCanvas {
                    anchors.fill: parent
                    property real frame: result.reveal
                    onFrameChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d"); c.reset()
                        if (root.game.winner !== root.identity) return
                        c.globalAlpha = Math.sin(frame * Math.PI); c.lineWidth = 3
                        for (let i = 0; i < 24; ++i) {
                            const angle = i * Math.PI * 2 / 24, distance = Math.min(width,height) * (0.15 + frame * 0.4)
                            const x = width / 2 + Math.cos(angle) * distance, y = height / 2 + Math.sin(angle) * distance
                            c.strokeStyle = ["#efad51", "#66bddb", "#a4d8bb"][i%3]
                            c.beginPath(); c.moveTo(x-3,y-3); c.lineTo(x+3,y+3); c.stroke()
                        }
                    }
                }
                ColumnLayout {
                    anchors.centerIn: parent; width: parent.width - 24; spacing: 12
                    Glyph { Layout.alignment: Qt.AlignHCenter; implicitWidth: 42; implicitHeight: 42; symbol: root.game.winner ? "trophy" : "close"; color: "#ffda77" }
                    Label { text: root.game.winner ? (root.game.winner === root.identity ? qsTranslate("GamePane", "Victory") : qsTranslate("GamePane", "Defeat")) : qsTranslate("GameCard", "Game ended"); color: root.palette.windowText; font.pixelSize: Theme.fontSize(26); font.weight: Font.Bold; Layout.alignment: Qt.AlignHCenter }
                    ArcadeResults {
                        pane: root
                        Layout.fillWidth: true
                        definitions: [{label:qsTranslate("GamePane","Remaining")+" / 14",direction:1},
                                      {label:qsTranslate("GamePane","Captured"),direction:1}]
                        rows: !visible ? [] : root.players.map((p,i)=>({
                            player:{name:root.name(p.id)},pos:i,won:p.id===root.game.winner,
                            stats:[root.remaining(p.id),root.captured(p.id)]
                        })).sort((a,b)=>Number(b.won)-Number(a.won))
                    }
                }
            }
        }
        Label { objectName: "boardStatus"; visible: false; text: root.statusText }
        // Keep the board under the pointer when an order is refused.
        Label {
            id: actionNotice
            objectName: "gameActionNotice"
            property bool dismissed: false
            onTextChanged: dismissed = false
            anchors.horizontalCenter: parent.horizontalCenter
            y: gameHeader.height + 8
            z: 12
            width: Math.min(implicitWidth, Math.max(0, parent.width - 16))
            padding: 8
            text: root.actionError || root.game.error || ""
            visible: text.length > 0 && !dismissed
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: "#fff1ea"
            background: Rectangle { radius: 8; color: "#f04b2432" }
        }
    }
    component GamePrompt: Dialog {
        id: prompt
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(360,parent.width-24)
        modal: true
        focus: true
        palette: root.palette
        contentHeight: contentItem.visible ? contentItem.implicitHeight : 0
        padding: 14; topPadding: contentItem.visible ? 10 : 0
        spacing: 0
        background: Rectangle {
            radius: Theme.panelRadius
            color: root.surface
            border.color: root.divider
        }
        header: Label {
            text: prompt.title
            padding: 16; bottomPadding: 0
            color: root.ink; font.bold: true; font.pixelSize: Theme.fontSize(18)
            wrapMode: Text.Wrap
        }
        contentItem: Label { visible: !!text; color: root.muted; wrapMode: Text.Wrap }
        footer: DialogButtonBox {
            background: null
            padding: 12; topPadding: 0; spacing: 8
            delegate: ActionButton {
                id: choice
                implicitHeight: Math.max(Theme.touchTarget,contentItem.implicitHeight+16)
                readonly property bool proceed: DialogButtonBox.buttonRole===DialogButtonBox.AcceptRole
                                              || DialogButtonBox.buttonRole===DialogButtonBox.YesRole
                destructive: proceed && !!(prompt.standardButtons & Dialog.Ok)
                glyph: destructive ? "leave" : ""
                Binding {
                    target: choice; property: "text"
                    value: !choice.proceed ? qsTranslate("Channels","Cancel")
                         : choice.destructive ? qsTranslate("Channels","Leave") : qsTranslate("Channels","Play")
                }
            }
        }
    }
    GamePrompt {
        id: computerConfirmation; objectName: "gameComputerConfirmation"
        title: qsTranslate("GamePane", "Play against the computer?")
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: if (root.canAddComputer) root.act("computer")
    }
    GamePrompt {
        id: departure; objectName: "gameDepartureConfirmation"
        contentWidth: width - leftPadding - rightPadding
        title: qsTranslate("GamePane", "Leave game?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: { const action = root.pendingDeparture; root.pendingDeparture = null; root.cancelledDeparture = null; if (action) action() }
        onRejected: { const action = root.cancelledDeparture; root.pendingDeparture = null; root.cancelledDeparture = null; if (action) action() }
    }
    GameHelp {
        id: help
        gameId: root.game.game || ""
        capacity: root.game.capacity || 0
        grouped: root.game.teams<capacity
        variant: root.game.mode || ""
        duration: root.game.duration || 0
        elements: board
        onPieceHeard: kind => root.feedback("piece-" + kind)
    }
}
