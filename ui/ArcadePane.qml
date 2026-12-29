pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Squad.Scene 1.0
import "ArcadeInfo.js" as Info

Item {
    id: root
    objectName: "arcadePlayfield"
    required property var pane
    readonly property var game: pane.game
    readonly property var players: pane.players
    readonly property var dataState: game.data || ({})
    readonly property int seat: pane.localSeat
    readonly property bool owner: game.owner===pane.identity
    readonly property bool waiting: game.phase==="waiting"
    readonly property bool cancelled: game.phase==="cancelled"
    readonly property bool terminal: game.phase==="finished" || (cancelled && (!game.reconnecting || game.connected))
    readonly property bool reconnecting: !!game.reconnecting && !ended
    readonly property bool ended: terminal && (!visible || finalFrame)
    property bool finalFrame: false
    Timer { id: lastAction; interval: 1350; onTriggered: root.finishBoard() }
    onTerminalChanged: {
        finalFrame=false
        lastAction.stop()
        if(terminal && visible && (game.phase==="finished" || game.reconnecting)) lastAction.start()
        else if(terminal) Qt.callLater(finishBoard)
    }
    function finishBoard() {
        if (!terminal || finalFrame || lastAction.running || (!cancelled && field.loadedBoard?.effectRunning)) return
        finalFrame=true
        if (pane.pendingResultId===game.id && game.phase==="finished") {
            pane.pendingResultId=""
            if (visible && pane.participant) pane.feedback(resultCue)
        }
    }
    Connections {
        target: field.loadedBoard
        ignoreUnknownSignals: true
        function onEffectRunningChanged() { if(root.terminal) Qt.callLater(root.finishBoard) }
    }
    Component.onCompleted: if(terminal) Qt.callLater(finishBoard)
    readonly property bool teams: game.teams<game.capacity
    readonly property var sizes: waiting ? pane.network.arcadeRules[game.game].sizes : []
    readonly property int sizeIndex: sizes.indexOf(game.capacity)
    readonly property var winner: players.find(p=>p.id===game.winner)
    readonly property bool expedition:game.game==="echo" || game.game==="evac"
    readonly property bool draw: !winner && !expedition && !(game.game==="forest" && game.teams===1)
    readonly property string resultCue: draw ? "game-draw" : !won(pane.me) ? "game-end" :
        ["cloud","storm","frontier","forest","neon","convoy","echo","evac","islands"].includes(game.game) ?
            "game-triumph" : "game-win"
    readonly property bool grouped: teams && game.teams>1
    // Relay ranks squads throughout the match. Word and sketch results
    // compare means, so an extra player cannot decide the team standings.
    readonly property var teamScores: {
        if (!grouped || !(party && ended || game.game==="trail" && game.mode==="baton")) return null
        const totals=Array(game.teams).fill(0)
        const counts=party ? Array(game.teams).fill(0) : null
        for(const p of players) {
            totals[p.team]+=p.score
            if(counts)++counts[p.team]
        }
        return counts ? totals.map((total,i)=>total/Math.max(1,counts[i])) : totals
    }
    readonly property bool party: ["word","draw"].includes(game.game)
    property int swapSlot: -1
    property int dragSlot: -1
    readonly property int movingSeat: dragSlot>=0 ? dragSlot : swapSlot
    property point dragPoint: Qt.point(0,0)
    readonly property bool canSwap: owner && waiting && players.length>1 && game.teams>1 && game.teams<game.capacity
    onCanSwapChanged: if (!canSwap) { swapSlot=-1; dragSlot=-1 }
    onPlayersChanged: if (swapSlot>=0 || dragSlot>=0) { swapSlot=-1; dragSlot=-1 }
    function chooseSlot(i) {
        if (!canSwap) return
        if (swapSlot<0) { if (players[i]) swapSlot=i }
        else {
            const from=swapSlot
            swapSlot=-1
            if (from!==i && players[from]) pane.act("team",{slot:from,with:i})
        }
    }
    readonly property var camera: waiting || ended ? null : field.loadedBoard?.camera
    readonly property int presentedTurn: field.loadedBoard?.presentedTurn ?? dataState.turn ?? -1
    // Boards with their own status rows place voice portraits below those rows.
    readonly property real speakerTop: Math.max(40, field.loadedBoard?.speakerTop ?? camera?.y ?? 0)
    property bool replayRequested: false
    readonly property var replay: replayRequested && ended && pane.current.chatHostId===pane.hostId ?
        (pane.current.games || []).find(g=>g.phase==="waiting" && g.owner===game.owner &&
          g.game===game.game && g.rematchOf===game.id && g.players.length<g.capacity) : undefined
    onReplayChanged: if(replay) Qt.callLater(joinReplay)
    function joinReplay() {
        if (replay && replayRequested && pane.visible) {
            const next = replay
            replayRequested = false
            pane.act("join",{id:next.id,round:next.round})
        }
    }
    function rematch() {
        if (owner) {
            const config={id:"",round:0,game:game.game,capacity:game.capacity,teams:game.teams,
                          language:game.language,rematchOf:game.id}
            if (game.duration) config.duration=game.duration
            if (game.mode) config.mode=game.mode
            pane.act("start",config)
        } else replayRequested=!replayRequested
    }
    function specialistName(role) {
        switch (role) {
        case "medic": return qsTranslate("EchoBoard","Medic")
        case "hacker": return qsTr("Hacker")
        case "scout": return qsTranslate("EchoBoard","Scout")
        case "guard": return qsTranslate("EchoBoard","Guard")
        case "saboteur": return qsTr("Saboteur")
        case "supplier": return qsTr("Supplier")
        default: return ""
        }
    }
    function specialistDescription(role) {
        switch (role) {
        case "medic": return qsTr("Revive at range")
        case "hacker": return qsTr("Take over a sentry")
        case "scout": return qsTr("Scan through walls")
        case "guard": return qsTr("Shield the squad")
        case "saboteur": return qsTr("Disable nearby sentries")
        case "supplier": return qsTr("Restore energy and repairs")
        default: return ""
        }
    }
    function configure(values) { pane.act("resize",values) }
    function teamName(side) { return Info.teamName(game.id, side) }
    function resize(step) { configure({capacity:sizes[sizeIndex+step]}) }
    SceneFrames { id: cueClock }
    property double lastCue: 0
    property double lastAmbient: 0
    property double lastWarning: 0
    property double lastBreach: 0
    property string lastSound: ""
    readonly property bool cuesActive: visible && !terminal && !reconnecting && !waiting
    function feedback(kind, ambient = false, pan = 0) {
        // Let foreground contacts claim this update before the last nearby
        // background sound. Qt coalesces calls to the same function.
        if (ambient && kind!=="game-crystal") {
            // Leave room for other materials instead of repeating one distant
            // impact like a metronome. Personal actions bypass this filter.
            if (cuesActive && cueClock.now()-lastAmbient >= (kind===lastSound ? 3000 : 1250))
                Qt.callLater(deliverCue,kind,pan,game.id)
        } else deliverCue(kind,pan)
    }
    function deliverCue(kind,pan,source) {
        const ambient=source!==undefined
        if (!cuesActive || (ambient && game.id!==source)) return
        const now = cueClock.now(), id = game.game
        const failure = kind==="game-trap" || kind==="game-extinguish"
        // A click must not swallow a hit. Throttle repeated hits across a volley.
        if (kind==="game-neon-shot" || kind==="game-evac-shot" || kind==="game-neon-hit") {
            // The host already meters these by ammo, cooldown and hit count.
            // A second wall-clock limiter drops quick confirmations and alternate shots.
            lastCue = now
        } else if (kind==="game-neon-damage" || kind==="game-neon-shield") {
            lastWarning = lastCue = now
        } else if (kind==="game-crystal") {
            // A breach is more important than a recent miss or any number of arrows.
            if (now-lastBreach<820) return
            lastBreach = lastWarning = lastCue = now
        } else if (!ambient && (failure || kind==="game-mist")) {
            if (now-lastWarning<1000) return
            lastWarning = now
            lastCue = now
        } else {
            // The short selection click must not mute the ensuing contact.
            const gap=id==="trail" ? 1000 : kind===lastSound ? 600 : lastSound==="game-choose" ? 180 : 300
            // An activated team skill can follow a card or a tower hit immediately.
            // Keep the normal cooldown on repeats and after a damage warning.
            const storm = id==="forest" && kind==="game-freeze" && kind!==lastSound
            if (now-(storm ? lastWarning : lastCue) < gap) return
            if (ambient) {
                if (now-lastAmbient < 1250) return
                lastAmbient = now
            } else lastCue = now
        }
        lastSound=kind
        pane.feedback(kind==="rescue" ? "game-sprout" : kind, pan)
    }
    function won(p) { return !!winner && (teams ? p.team===winner.team : p.id===winner.id) }
    function metrics() {
        // One definition per column. Maximise by default, minimise with -1, display only with 0.
        const d=dataState
        function column(label, read, direction=1, compact="") { return {label, read, direction, compact} }
        function score(label) { return column(label, i=>players[i]?.score || 0) }
        function defeated(read) { return column(qsTr("Defeated"),read,1,"arcade-swords") }
        const points=score(qsTr("Points"))
        switch(game.game) {
        case "elements": return [score(qsTranslate("GamePane","Remaining")),
            column(qsTr("Moves"),i=>players[i]?.moves||0,0),defeated(i=>players[i]?.defeated||0)]
        case "trail": return [points,column(qsTr("Longest"),i=>d.stats[i][1]),column(qsTr("Crashes"),i=>d.stats[i][2],-1)]
        case "neon": {
            // Surviving the other squads wins even without a single objective point.
            const lives=column(qsTr("Lives"),i=>d.pilots[i][4],0,"♥")
            const columns=players.some(p=>p.score) ? [points,lives] : [lives]
            columns.push(column(qsTr("Hits"),i=>d.pilots[i][10]),column(qsTr("Pulses"),i=>d.pilots[i][11],0))
            if(d.pilots?.some(p=>p[12]))columns.push(column(qsTr("Cells"),i=>d.pilots[i][12],0))
            if(d.pilots?.some(p=>p[13]))columns.push(column(qsTr("Saves"),i=>d.pilots[i][13],1,"arcade-rescue"))
            return columns
        }
        case "loot": return [score(qsTr("Chests")),column(qsTr("Lives"),i=>d.life[i],1,"♥")]
        case "convoy": return [points,column(qsTr("Hits"),i=>d.stats[i][1]),column(qsTr("Ships sunk"),i=>d.stats[i][2],1,"⚓ ↓"),
                              column(qsTr("Sonar assists"),i=>d.stats[i][3],1,"arcade-sonar"),column(qsTr("Saves"),i=>d.stats[i][4],1,"arcade-defense")]
        case "funken": {
            const pending=game.phase==="finished" ? pane.network.funkenMap().pending || [] : []
            return [points,column("✓ "+qsTr("Areas"),i=>points.read(i)-(pending[i]||0),1,"arcade-territory"),
                    column(qsTranslate("FunkenBoard","At game end"),i=>pending[i]||0,0,"⌛")]
        }
        case "evac": return [points,column(qsTranslate("EchoBoard","Supplies"),i=>d.pilots[i][12]),
                           column(qsTr("Hits"),i=>d.pilots[i][10]),column(qsTr("Saves"),i=>d.pilots[i][13],1,"arcade-rescue")]
        case "echo": return [points,column(qsTranslate("EchoBoard","Clues"),i=>d.results[i][0]),
                            column(qsTranslate("EchoBoard","Rescue"),i=>d.results[i][1],1,"SOS"),
                            column(qsTranslate("EchoBoard","Relays"),i=>d.results[i][2]),
                            column(qsTranslate("EchoBoard","Repairs"),i=>d.results[i][3],1,"⚙")]
        case "frontier": return [points,column(qsTr("Gold")+" + "+qsTranslate("FrontierBoard","Wood"),i=>d.results[i][0],1,"◆ + ▤"),
                                 column(qsTr("Buildings"),i=>d.results[i][1],1,"hammer"),defeated(i=>d.results[i][2])]
        case "storm": case "cloud": return [game.game==="cloud"?score(qsTr("Damage")):points,defeated(i=>d.kills[i])]
        case "forest": return [points,column(qsTr("Gold"),i=>d.gold[i],0)]
        case "islands": return [score(qsTr("Islands")),column(qsTr("Captures"),i=>d.captures[i])]
        case "word": case "draw": return [points,column(qsTr("Solved"),i=>d.solved[i]),column(qsTr("Guesses"),i=>d.attempts[i],0)]
        case "relic": return [score(qsTr("Relics")),column(qsTr("Duels"),i=>d.duels[i],0)]
        default: return [score(qsTranslate("GamePane","Remaining"))]
        }
    }
    component TeamLabel: RowLayout {
        required property int team
        required property string label
        id: marker
        property bool champion: false
        readonly property color ink: Info.color(team)
        readonly property int size: Math.max(14,Math.min(19,Math.round(root.width/54)))
        spacing: 4
        Glyph {
            symbol: marker.champion ? "trophy" : "flag"; color: marker.champion ? "#ffda77" : marker.ink
            Layout.preferredWidth: marker.size+4; Layout.preferredHeight: marker.size+4
            Accessible.ignored: true
        }
        Label {
            text: marker.label; font.bold: true; color: root.palette.windowText; elide: Text.ElideRight
            font.pixelSize: Theme.fontSize(marker.size); fontSizeMode: Text.Fit; minimumPixelSize: 10
            textFormat: Text.PlainText; Layout.fillWidth: true; Layout.minimumWidth: 0
            Accessible.name: (marker.champion ? qsTranslate("GamePane","Victory")+" · " : "")+text
        }
    }
    component LobbyButton: ActionButton {
        onVisualFocusChanged: if(visualFocus)Theme.revealVertical(this)
        hints:false
        background: ArcadeKey {
            control: parent
            surface: root.palette.button
            ink: root.palette.highlight
            filled: parent.primary
        }
        Layout.minimumHeight: Theme.touchTarget
    }
    component LobbyChoice: LobbyButton {
        Layout.fillWidth: true; Layout.preferredWidth: 1
        flat: !primary
        Accessible.role: Accessible.RadioButton
        Accessible.checkable: true
        Accessible.checked: primary
    }
    component PlayButton: LobbyButton {
        primary: true
        font.bold: true
        Layout.fillWidth: true; Layout.maximumWidth: 450; Layout.alignment: Qt.AlignHCenter
        Layout.minimumHeight: 44
    }
    component Portrait: ArcadeAvatar {
        required property int pos
        pane: root.pane
        seat: pos
    }
    Loader {
        anchors.horizontalCenter:parent.horizontalCenter
        width:Math.max(0,Math.min(860,parent.width-2*Math.min(20,Math.round(parent.width*.028))))
        height: parent.height
        active: root.waiting
        sourceComponent: GridLayout {
            id: lobby
            readonly property bool split: width>=480 && height<400
            readonly property bool compact: height<500
            columns: split ? 2 : 1
            rowSpacing: compact ? 4 : 8
            columnSpacing: 16
            // Keep the start action outside both scrolling regions. Only the
            // roster scrolls when the options fit, including after rotation.
            Flickable {
                id: lobbyOptions
                Layout.fillWidth: true; Layout.preferredWidth: 1
                // Let the options yield to the roster and Start. Crop the art
                // before making any interactive settings scroll.
                readonly property real artHeight: lobby.compact ? 0 : Math.min(170,root.height*.22)
                Layout.fillHeight: true
                Layout.preferredHeight: settings.implicitHeight + (artHeight ? artHeight+lobby.rowSpacing : 0)
                Layout.maximumHeight: lobby.split ? Number.POSITIVE_INFINITY : Layout.preferredHeight
                Layout.minimumHeight: 44
                contentHeight: settings.y + settings.implicitHeight
                clip: true
                interactive: contentHeight>height
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar {
                    id: optionBar
                    policy: lobby.split && lobbyOptions.interactive ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
                }
                ArcadeBanner {
                    id: lobbyBanner
                    gameId: root.game.game || ""
                    surround: root.palette.window
                    width: lobbyOptions.width
                    height: Math.max(0, Math.min(lobbyOptions.artHeight,
                                lobbyOptions.height-settings.implicitHeight-lobby.rowSpacing))
                    visible: height>=Theme.touchTarget
                }
                ColumnLayout {
                    id: settings
                    y: lobbyBanner.visible ? lobbyBanner.height+lobby.rowSpacing : 0
                    width: lobbyOptions.width-(lobby.split ? optionBar.implicitWidth : 0)
                    spacing: lobby.rowSpacing
                    Label {
                        objectName:"echoBriefing"
                        visible:root.game.game==="echo"
                        Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
                        text:qsTranslate("EchoBoard","Food is running out. What awaits us outside?")+"\n⌕  "+
                             qsTranslate("EchoBoard","Bring three clues home")
                        wrapMode:Text.Wrap; color:root.palette.windowText; font.pixelSize:Theme.fontSize(13)
                    }
                    RowLayout {
                        Label { text:qsTr("Lobby"); font.bold:true; color:root.palette.windowText; Layout.fillWidth:true; elide: Text.ElideRight }
                        LobbyButton {
                            implicitWidth:Theme.touchTarget; font.pixelSize:Theme.fontSize(22)
                            objectName: "arcadeShrink"; text: "−"; flat: true; visible: root.owner && root.sizes.length>1
                            enabled: root.sizeIndex>0 && root.sizes[root.sizeIndex-1]>=root.players.length
                            onClicked: root.resize(-1)
                        }
                        RowLayout {
                            spacing:6
                            Glyph { symbol:"person"; color:root.palette.highlight }
                            Label {
                                text:root.players.length+" / "+root.game.capacity
                                color:root.palette.windowText; font.bold:true
                            }
                        }
                        LobbyButton {
                            implicitWidth:Theme.touchTarget; font.pixelSize:Theme.fontSize(22)
                            objectName: "arcadeGrow"; text: "+"; flat: true; visible: root.owner && root.sizes.length>1
                            enabled: root.sizeIndex<root.sizes.length-1
                            onClicked: root.resize(1)
                        }
                    }
                    RowLayout {
                        id: formats
                        Layout.fillHeight: false
                        readonly property bool forest: root.game.game==="forest"
                        visible: root.owner && (forest ? root.game.capacity>1 : root.game.game==="neon" && root.game.capacity>2)
                        Layout.fillWidth: true
                        Label {
                            visible: formats.forest
                            Layout.maximumWidth: lobbyOptions.width*.35
                            text: qsTranslate("ArcadePicker","teams")
                            color: root.palette.windowText
                            elide: Text.ElideRight
                        }
                        Repeater {
                            model: !formats.visible ? 0 : formats.forest ? Math.min(root.game.capacity,4) : 2
                            LobbyChoice {
                                required property int index
                                readonly property int count: formats.forest ? index+1
                                    : index ? root.game.capacity : Math.max(2,Math.ceil(root.game.capacity/4))
                                objectName: formats.forest ? "forestTeams_"+count : index ? "neonSolo" : "neonSquads"
                                Layout.minimumWidth: Theme.touchTarget
                                Layout.fillHeight: true
                                Layout.minimumHeight: formats.forest ? Theme.touchTarget : Math.max(Theme.touchTarget,implicitHeight)
                                wrapMode: formats.forest ? Text.NoWrap : Text.Wrap
                                padding: 6
                                primary: root.game.teams===count
                                text: formats.forest ? String(count)
                                    : index ? qsTranslate("ArcadePicker","Free for all") : qsTranslate("ArcadePicker","Squads")
                                Accessible.name: formats.forest ? qsTranslate("ArcadePicker","teams")+" "+text : text
                                onClicked: if (!primary) root.configure({teams:count})
                            }
                        }
                    }
                    RowLayout {
                        visible: root.game.game==="evac" && root.seat>=0
                        Layout.fillWidth: true
                        Label { text: qsTr("Specialist"); color: root.palette.windowText }
                        ChoiceBox {
                            objectName: "blackoutSpecialist"
                            Layout.fillWidth: true
                            readonly property var roles: visible ? root.pane.network.arcadeRules.neon.roles : []
                            model: roles.map(role=>root.specialistName(role))
                            currentIndex: Math.max(0,roles.indexOf(root.players[root.seat]?.role || ""))
                            Accessible.name: qsTr("Specialist")
                            Accessible.description: root.specialistDescription(roles[currentIndex])
                            onActivated: index => root.pane.act("role",{role:roles[index]})
                        }
                    }
                    Label {
                        visible:root.game.game==="evac" && root.seat>=0
                        Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.palette.placeholderText
                        text:root.specialistDescription(root.players[root.seat]?.role || "")
                    }
                    RowLayout {
                        visible: root.party
                        Layout.fillWidth: true
                        Label { text: qsTranslate("Channels","Language"); color: root.palette.windowText }
                        ChoiceBox {
                            onVisualFocusChanged: if(visualFocus)Theme.revealVertical(this)
                            objectName: "arcadeLanguage"; enabled: root.owner
                            Layout.fillWidth: true; model: root.pane.voice.languages
                            textRole: "label"; valueRole: "code"
                            currentIndex: model.findIndex(item => item.code === root.game.language)
                            onActivated: root.configure({language:currentValue})
                            Accessible.name: qsTranslate("Channels","Language")
                        }
                    }
                    // On short screens the mode list can grow past the fold.
                    // Keep the time control with the other fixed-size settings.
                    GridLayout {
                        id: times
                        objectName: "arcadeTimeLimit"
                        visible: !!root.game.duration
                        Layout.fillWidth: true
                        columnSpacing: 5
                        readonly property int choices: root.owner ? (root.game.durations?.length || 0) : 1
                        TextMetrics { id: timeFont; font: timeLabel.font; text:"0:00" }
                        readonly property real buttonWidth: Math.max(52,Math.ceil(timeFont.advanceWidth)+14)
                        readonly property bool stacked: choices>1 &&
                            Math.ceil(timeLabel.implicitWidth)+choices*(buttonWidth+columnSpacing)>settings.width
                        columns: choices+(stacked ? 0 : 1)
                        Label {
                            id: timeLabel
                            Layout.columnSpan: times.stacked ? times.columns : 1
                            Layout.fillWidth: true
                            Layout.minimumWidth: times.choices>1 && !times.stacked ? implicitWidth : 0
                            text: root.party ? qsTr("Time per round") : qsTr("Game time")
                            color: root.palette.windowText
                            wrapMode: Text.Wrap
                        }
                        Repeater {
                            model: root.owner ? (root.game.durations?.length || 0) : 0
                            LobbyButton {
                                required property int index
                                readonly property int seconds: root.game.durations?.[index] || 0
                                objectName: "arcadeDuration_"+seconds
                                Layout.fillWidth: times.stacked
                                Layout.preferredWidth: times.stacked ? 1 : times.buttonWidth
                                Layout.minimumWidth: times.buttonWidth
                                padding: 4
                                flat: !primary
                                text: Info.clock(seconds)
                                primary: root.game.duration===seconds
                                Accessible.name: timeLabel.text+" "+text
                                Accessible.role: Accessible.RadioButton
                                Accessible.checkable: true
                                Accessible.checked: primary
                                onClicked: if (!primary) root.configure({duration:seconds})
                            }
                        }
                        Label {
                            objectName: "arcadeGuestTime"
                            visible: !root.owner
                            text: Info.clock(root.game.duration || 0)
                            color: root.palette.windowText
                            font.bold: true
                        }
                    }
                    GridLayout {
                        id: variants
                        readonly property var options: {
                            const modes=root.pane.network.arcadeRules[root.game.game]?.modes || []
                            return root.game.game==="word" ? modes.filter(mode=>label(mode)) : modes
                        }
                        readonly property string current: root.game.mode || "classic"
                        function label(mode) { return Info.variantName(mode,root.game.game,root.game.capacity) }
                        FontMetrics { id: modeFont; font.pixelSize: Theme.fontSize(13) }
                        readonly property real widest: Math.max(0,...options.map(mode=>modeFont.advanceWidth(label(mode))))
                        // Keep the choices in place while switching rules. Long names
                        // wrap inside a key instead of opening a separate caption.
                        columns: Math.max(1,Math.min(options.length,
                            // The glyph uses 24px, plus 5px padding on either side.
                            Math.floor((settings.width+columnSpacing)/(Math.min(Math.ceil(widest)+34,146)+columnSpacing))))
                        visible: root.owner && options.length>1
                        Layout.fillWidth: true; columnSpacing: 4; rowSpacing: 4
                        Repeater {
                            model: variants.visible ? variants.options : []
                            LobbyChoice {
                                required property string modelData
                                required property int index
                                objectName: "arcadeMode_"+modelData
                                Layout.columnSpan: index===variants.options.length-1 ? variants.columns-index%variants.columns : 1
                                Layout.minimumWidth: Theme.touchTarget
                                Layout.minimumHeight: Math.max(Theme.touchTarget,implicitHeight)
                                Layout.fillHeight: true
                                padding: 5
                                font: modeFont.font
                                wrapMode: Text.Wrap
                                text: modelData==="classic" && ["neon","trail"].includes(root.game.game)
                                      ? qsTr("Points") : variants.label(modelData)
                                glyph: "arcade-"+modelData
                                primary: variants.current===modelData
                                onClicked: if (!primary) root.configure({mode:modelData})
                            }
                        }
                    }
                    Label {
                        objectName: "arcadeSelectedMode"
                        visible: !root.owner && variants.options.length>1 && variants.current!=="classic"
                        Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
                        text:variants.label(variants.current)
                        color:root.palette.windowText; font.bold:true; elide:Text.ElideRight
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 1
                Layout.fillHeight: true
                spacing: lobby.rowSpacing
                Flickable {
                    id: lobbyScroll
                    objectName: "arcadeSlots"
                    Layout.minimumHeight: Math.min(root.height*.32, slots.playerHeight + (root.grouped ? slots.flagHeight+slots.spacing : 0))
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    contentHeight: slots.height+10
                    flickableDirection: Flickable.VerticalFlick
                    ScrollBar.vertical: ScrollBar { policy: lobbyScroll.contentHeight>lobbyScroll.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                    Grid {
                        id: slots
                        spacing: 6
                        readonly property real widthLimit: Math.max(0,lobbyScroll.width-8)
                        // Only team play needs adjacent drop targets. Otherwise leave room for names.
                        readonly property int seatWidth: root.grouped ? 140 : 4*Theme.touchTarget
                        readonly property int fit: Math.max(1,Math.floor((widthLimit+spacing)/(seatWidth+spacing)))
                        readonly property int groups: root.grouped ? root.game.teams||1 : Math.max(1,Math.min(4,fit,root.players.length))
                        // Neon can resize each team. Otherwise one drop target per team suffices.
                        readonly property bool moveVacancy: root.owner && root.teams && root.game.game==="neon"
                        readonly property var seatsByColumn: {
                            const columns=Array.from({length:groups},()=>[])
                            const sides=root.game.sides
                            for(let i=0;i<root.game.capacity;i++)
                                columns[root.grouped ? sides?.[i] : i%groups]?.push(i)
                            return columns
                        }
                        // Keep four teams in two balanced rows when only three columns fit.
                        columns: groups===4 && fit===3 ? 2 : Math.min(groups,fit)
                        readonly property real groupWidth: (widthLimit-(columns-1)*spacing)/Math.max(1,columns)
                        readonly property real flagHeight: root.canSwap ? Theme.touchTarget : 32
                        readonly property bool narrow: root.grouped && groupWidth<Math.max(184,Theme.fontSize(130))
                        readonly property real playerHeight: narrow ? Math.max(62,Math.min(78,Theme.fontSize(46))) : seatHeight
                        readonly property real seatHeight: Math.max(root.game.capacity>=10 ? 46 : 49,
                                                                   Math.min(78,Math.round(root.height*.083),groupWidth*.32))
                        Repeater {
                            id: groupRepeater
                            model: slots.groups
                            Column {
                                id: group
                                required property int index
                                readonly property var seats: slots.seatsByColumn[index] || []
                                readonly property int occupied: seats.filter(s=>s<root.players.length).length
                                // Players precede vacancies in each team. A flag never displaces a person.
                                readonly property int vacancy: root.movingSeat>=0 && root.game.sides[root.movingSeat]!==index
                                    ? seats[occupied] ?? -1 : -1
                                width: slots.groupWidth
                                spacing: slots.spacing
                                function slotAt(scenePoint) {
                                    const point=group.mapFromItem(null,scenePoint.x,scenePoint.y)
                                    if (point.x<0 || point.x>=width || point.y<0 || point.y>=height) return -1
                                    if (point.y<flag.height+spacing) return vacancy
                                    for (let i=0;i<places.count;++i) {
                                        const p=places.itemAt(i)
                                        if (!p || !p.visible) continue
                                        const q=p.mapFromItem(null,scenePoint.x,scenePoint.y)
                                        if (q.x>=0 && q.y>=0 && q.x<p.width && q.y<p.height) return p.seatId
                                    }
                                    return -1
                                }
                                Button {
                                    id: flag
                                    onVisualFocusChanged: if(visualFocus)Theme.revealVertical(this)
                                    objectName: "arcadeLobbyTeam_"+group.index
                                    readonly property string label: root.teamName(group.index)+"  "+group.occupied+"/"+group.seats.length
                                    width: group.width; height: slots.flagHeight
                                    visible: root.grouped
                                    enabled: group.vacancy>=0
                                    Accessible.name: label
                                    Accessible.role: enabled ? Accessible.Button : Accessible.StaticText
                                    onClicked: root.chooseSlot(group.vacancy)
                                    padding: 3
                                    background: Rectangle {
                                        visible: flag.enabled
                                        radius: Theme.controlRadius
                                        color: Qt.alpha(Info.color(group.index),flag.down || flag.hovered ? .33 : .18)
                                        border.color: flag.visualFocus ? root.palette.highlight : Info.color(group.index)
                                        border.width: flag.visualFocus ? 2 : 1
                                    }
                                    contentItem: TeamLabel {
                                        team: group.index; label: flag.label
                                        Glyph {
                                            visible: flag.enabled; symbol: "plus"; color: root.palette.windowText
                                            Layout.preferredWidth: 18; Layout.preferredHeight: 18
                                            Accessible.ignored: true
                                        }
                                    }
                                }
                                Repeater {
                                    id: places
                                    model: slots.moveVacancy ? group.seats.length :
                                           Math.min(group.seats.length,group.occupied+(root.canSwap ? 1 : 0))
                                    Button {
                                        id: place
                                        onVisualFocusChanged: if(visualFocus)Theme.revealVertical(this)
                                        required property int index
                                        readonly property int seatId: group.seats[index] ?? -1
                                        objectName: "arcadeSlot_"+seatId
                                        readonly property var player: root.players[seatId]
                                        readonly property int side: root.grouped ? group.index : 0
                                        width: group?.width ?? 0
                                        // Keep both teams side by side. Give the name the space beside the portrait.
                                        readonly property bool narrow: !!player && slots.narrow
                                        height: player ? slots.playerHeight : slots.seatHeight
                                        readonly property bool destination: !player && group.vacancy>=0
                                        readonly property bool selected: root.movingSeat===seatId
                                        enabled: player ? root.canSwap : destination || slots.moveVacancy
                                        onClicked: {
                                            if (player || root.swapSlot>=0) root.chooseSlot(seatId)
                                            else if (slots.moveVacancy) root.pane.act("team",{slot:seatId})
                                        }
                                        text: player?.name || qsTr("Open")
                                        readonly property bool mine: !!player && root.seat===seatId
                                        Accessible.name: text
                                        Accessible.description: root.grouped ? root.teamName(side) : ""
                                        padding: 4
                                        background: Rectangle {
                                            radius: Theme.controlRadius
                                            color: place.selected ? Qt.alpha(root.palette.highlight,.25) :
                                                   place.hovered || place.down ? root.palette.button : place.mine ? Qt.alpha(root.grouped ? Info.color(place.side) : root.palette.highlight,.14) : "transparent"
                                            border.width: place.selected || place.destination || place.visualFocus ? 2 : 0
                                            border.color: place.destination ? Info.color(place.side) : root.palette.highlight
                                            Rectangle {
                                                width: root.grouped ? 3 : parent.width; height: root.grouped ? parent.height-6 : 1
                                                y: root.grouped ? 3 : 0; radius: 1
                                                color: root.grouped ? Info.color(place.side) : Qt.alpha(root.palette.mid,.32)
                                                visible: !parent.border.width
                                            }
                                        }
                                        DragHandler {
                                            target: null
                                            enabled: root.canSwap && !!place.player
                                            onCentroidChanged: if (active) root.dragPoint=centroid.scenePosition
                                            onActiveChanged: {
                                                if (active) {
                                                    root.swapSlot=-1
                                                    root.dragSlot=place.seatId
                                                    root.dragPoint=centroid.scenePosition
                                                } else if (root.dragSlot===place.seatId) {
                                                    let target=-1
                                                    const q=lobbyScroll.mapFromItem(null,root.dragPoint.x,root.dragPoint.y)
                                                    if (q.x>=0 && q.y>=0 && q.x<lobbyScroll.width && q.y<lobbyScroll.height)
                                                        for (let g=0;g<groupRepeater.count && target<0;++g)
                                                            target=groupRepeater.itemAt(g).slotAt(root.dragPoint)
                                                    root.dragSlot=-1
                                                    if (target>=0 && target!==place.seatId)
                                                        root.pane.act("team",{slot:place.seatId,with:target})
                                                }
                                            }
                                        }
                                        contentItem: GridLayout {
                                            columnSpacing:4; rowSpacing:0
                                            Loader {
                                                active: place.visible && !!place.player
                                                Layout.row:0; Layout.column:0
                                                Layout.preferredWidth: place.narrow ? 32 : place.height*.69
                                                Layout.preferredHeight: Layout.preferredWidth
                                                sourceComponent: Portrait { pos: place.seatId }
                                                Glyph { visible: !parent.active; anchors.centerIn: parent; symbol: "person"; color: root.palette.placeholderText; description: place.text }
                                            }
                                            ArcadeIdentity {
                                                Layout.row:0; Layout.column:1; Layout.rowSpan:place.narrow ? 2 : 1
                                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0
                                                seat: place.seatId; mine: place.mine; name: place.text; occupied: !!place.player
                                                subtitle: root.specialistName(place.player?.role)
                                                match: root.game.id
                                                team: root.grouped && (place.player || lobbyScroll.contentHeight>lobbyScroll.height) ? place.side : -1
                                                nameSize: Math.min(18,Math.max(13,Math.round(place.width/14)))
                                            }
                                            Label {
                                                visible:place.enabled
                                                Layout.row:place.narrow ? 1 : 0; Layout.column:place.narrow ? 0 : 2
                                                Layout.alignment:Qt.AlignCenter
                                                font.pixelSize:Math.min(18,Theme.fontSize(15))
                                                text:place.selected ? "✓" : place.player ? "⇄" : place.destination ? "+" : "↻"
                                                color:root.palette.windowText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Label { horizontalAlignment:Text.AlignHCenter; visible: root.players.length<root.game.capacity; text: qsTr("Bots fill empty seats at launch."); color: root.palette.placeholderText; wrapMode: Text.Wrap; Layout.fillWidth: true }
                PlayButton {
                    objectName: "arcadeLaunch"; visible: root.owner
                    glyph: "play"
                    text: qsTr("Start game")
                    enabled: new Set(root.game.sides||[]).size===root.game.teams
                    onClicked: root.pane.act("launch")
                }
            }
        }
    }
    Rectangle {
        id: dragPreview
        visible: root.canSwap && root.dragSlot>=0
        z: 20
        readonly property point pos: root.mapFromItem(null,root.dragPoint.x,root.dragPoint.y)
        x: pos.x-width/2; y: pos.y-height-8
        width: Math.min(150,root.width); height: 34; radius: 8
        color: root.palette.button; border.color: root.palette.highlight; border.width: 2
        Label {
            anchors.fill: parent; anchors.margins: 5
            text: "⇄ "+(root.players[root.dragSlot]?.name || "")
            color: root.palette.windowText; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Loader {
        id: field
        // Hiding a window leaves its items visible in Qt Quick. Keep the match
        // and selection loaded, but let boards retire their transient effects.
        visible: Theme.windowPresented(Window.visibility)
        anchors.fill: parent
        clip: true
        enabled: !root.terminal && !root.reconnecting
        opacity: root.ended ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 670; easing.type: Easing.InOutQuad } }
        // Let the final move start its animation before releasing the board.
        readonly property bool hasBoard: root.game.phase!=="waiting" && root.seat>=0 &&
                                        (root.game.phase!=="cancelled" || !!root.game.reconnecting)
        active: hasBoard && (!root.ended || opacity>0)
        readonly property var loadedBoard: item
        readonly property string title: active && hasBoard ? root.game.game || "" : ""
        objectName: status===Loader.Ready && title!=="elements" ? "board_"+title : ""
        onTitleChanged: {
            const file=root.pane.network.arcadeRules[title]?.board
            if (file) setSource(file+"Board.qml",{arcade:root})
            else source=""
        }
        // A remote launch may arrive while the guest is typing in chat.
        // Select the board inside the game without focusing the whole window.
        focus: active
        onLoaded: (item as Item).focus = true
    }
    Loader {
        anchors.fill: parent
        active: root.reconnecting
        sourceComponent: Rectangle {
            objectName: "arcadeReconnecting"
            color: Qt.alpha(root.palette.window,.64)
            Accessible.role: Accessible.ProgressBar
            Accessible.name: qsTranslate("LocalChannel", "Connection interrupted. Retrying.")
            BusyIndicator {
                anchors.centerIn: parent
                width: 72; height: width
                running: visible
                palette.dark: root.pane.accent
            }
            Glyph {
                anchors.centerIn: parent
                symbol: "signal"
                color: root.pane.ink
            }
        }
    }
    Loader {
        id: resultScreen
        anchors.fill: parent; active: root.ended
        // A final board tap must not start a rematch through the crossfade.
        enabled: opacity >= 0.5
        opacity: root.ended ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: root.cancelled ? 180 : 760; easing.type: Easing.InOutQuad } }
        sourceComponent: ColumnLayout {
            objectName: "arcadeResults"
            readonly property var rows: {
                if(root.cancelled)return []
                const totals=root.teamScores
                // In a drawn duel, bonus points distinguish performance, not placement.
                const tiedDuel=root.draw && !root.teams && root.players.length===2
                const entries=root.players.map((p,i)=>({player:p,pos:i,won:root.won(p),
                    teamPlace:totals ? Info.rank(totals,totals[p.team]) : tiedDuel ? 1 : 0,
                    stats:podium.definitions.map(c=>c.read(i))}))
                return entries.sort((a,b)=>a.teamPlace-b.teamPlace ||
                    (totals ? a.player.team-b.player.team : Number(b.won)-Number(a.won)) ||
                    (root.game.game==="loot" ? root.dataState.rank[a.pos]-root.dataState.rank[b.pos] : b.player.score-a.player.score))
            }
            readonly property var definitions: root.metrics()
            readonly property bool echo: root.game.game==="echo"
            readonly property var champions: rows.filter(row=>row.won)
            id: podium
            spacing: root.height>480 ? 10 : 4
            ListView {
                visible: count>0; orientation: ListView.Horizontal
                Layout.fillWidth:true; Layout.preferredHeight:Math.min(126,root.height*.26)
                clip:true; spacing:6
                // Compare the two ends of the relay first. Keep each original turn number.
                readonly property var turns:root.dataState.gallery||[]
                model:turns.length
                ScrollBar.horizontal: ScrollBar {}
                delegate: Rectangle {
                    id: strip
                    required property int index
                    readonly property int turn:index===0 ? 0 : index===1 ? ListView.view.count-1 : index-1
                    readonly property var modelData:ListView.view.turns[turn]||[]
                    height: ListView.view.height; width:Math.min(height*1.52, (ListView.view.width-6)/2)
                    color:"#fff6e2";radius:8
                    SketchPaper {
                        anchors.fill:parent; anchors.topMargin:17; anchors.bottomMargin:19
                        points:strip.modelData[3]
                    }
                    Text {
                        anchors.top:parent.top; anchors.horizontalCenter:parent.horizontalCenter
                        text:(strip.turn+1)+" ✎ "+(strip.modelData[1]||""); textFormat:Text.PlainText
                        color:"#293452";font.bold:true;elide:Text.ElideRight;width:parent.width-12
                    }
                    Text {
                        anchors.bottom:parent.bottom; anchors.horizontalCenter:parent.horizontalCenter
                        text:"→ "+(strip.modelData[2]||"…"); textFormat:Text.PlainText
                        color:"#613361";font.bold:true;elide:Text.ElideRight;width:parent.width-12
                    }
                }
            }
            Item { visible: root.cancelled; Layout.fillHeight: true }
            Item {
                id: summary
                // In landscape, announce the winner beside the team score instead of twice.
                visible: !standings.compact
                Layout.maximumWidth: root.cancelled ? 450 : root.width
                Layout.alignment: Qt.AlignHCenter
                readonly property bool art: !root.dataState.gallery && root.height>=(podium.echo && !root.cancelled ? 480 : 360) && room>=98
                // Leave room for the first rows even when a whole squad wins together.
                readonly property real room: root.height-154-Math.min(8,podium.rows.length)*42-(podium.echo ? 72 : 0)
                Layout.fillWidth: true
                readonly property bool inlineWinner: !art && podium.champions.length===1 && !root.dataState.gallery
                readonly property int inlineDiameter: 48
                Layout.preferredHeight: art ? Math.min(244,root.height*.34,room) :
                    Math.max(inlineWinner ? 52 : 0,title.implicitHeight+6)
                ArcadeBanner {
                    anchors.fill: parent; visible: summary.art
                    gameId: root.game.game || ""
                    surround: root.palette.window
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position:0; color:"#24131c37" }
                            GradientStop { position:.55; color:"#66151930" }
                            GradientStop { position:1; color:"#f00e1023" }
                        }
                    }
                }
                Row {
                    id: laureates
                    readonly property real space: parent.height-title.implicitHeight-14
                    readonly property real slotWidth: (parent.width-22)/Math.max(1,podium.champions.length)-5
                    readonly property int nameSize: Theme.fontSize(Math.min(17,Math.max(13,space*.085)))
                    readonly property real caption: podium.champions.length>1 && slotWidth>=56 && space>=52+nameSize*1.5
                        ? Math.ceil(nameSize*1.5) : 0
                    readonly property real diameter: summary.inlineWinner ? summary.inlineDiameter :
                        Math.max(0,Math.min(126,caption ? (space-caption)*.9 : space*.83,slotWidth))
                    visible: (summary.art || summary.inlineWinner) && diameter>=28
                    spacing: 5
                    x: (parent.width-width-(summary.inlineWinner ? title.paintedWidth+8 : 0))/2
                    y: summary.inlineWinner ? (parent.height-height)/2 : (space-height-caption)/2+(caption ? 0 : 4)
                    Repeater {
                        model: podium.champions
                        delegate: Rectangle {
                            id: medal
                            required property var modelData
                            width: laureates.diameter; height: width; radius: width/2
                            color:"#ffdc7f"; border.color:"#fff1be"; border.width:1
                            scale: .78+.22*resultScreen.opacity
                            ArcadeBurst {
                                anchors.centerIn: parent; width:parent.width*1.72; height:width
                                progress: Math.max(0,(resultScreen.opacity-.36)/.64)
                            }
                            Portrait {
                                objectName:"arcadeChampion_"+pos
                                pos: medal.modelData.pos
                                anchors.centerIn: parent; width:Math.max(0,parent.width-7); height:width
                            }
                            Text {
                                objectName: "arcadeChampionName_"+medal.modelData.pos
                                visible: laureates.caption>0
                                anchors.top: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width; height: laureates.caption
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                text: visible ? Info.fieldName(medal.modelData.player,root.players) : ""
                                textFormat: Text.PlainText; elide: Text.ElideMiddle
                                style: Text.Raised; styleColor: "#151226"
                                color: "white"; font.bold: true; font.pixelSize: laureates.nameSize
                            }
                        }
                    }
                }
                Label {
                    id: title
                    objectName: "arcadeOutcome"
                    readonly property real leading: summary.inlineWinner ? summary.inlineDiameter+8 : 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.horizontalCenterOffset: leading/2
                    width: Math.max(0,parent.width-20-leading)
                    y: summary.art && (root.cancelled || (laureates.visible && podium.champions.length)) ? parent.height-height-14 : (parent.height-height)/2
                    color: summary.art ? "white" : root.palette.windowText
                    horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    font.pixelSize: Theme.fontSize(Math.min(30,Math.max(20,width*.055))); font.bold: true
                    fontSizeMode: Text.Fit; minimumPixelSize: Theme.fontSize(14); maximumLineCount: 2
                    elide: Text.ElideRight
                    text: root.cancelled ? qsTranslate("GameCard","Game ended") :
                        root.expedition ? (root.winner ? qsTranslate("GamePane","Victory") : qsTranslate("GamePane","Defeat")) :
                        !root.winner ? (root.draw ? qsTr("Draw") : qsTranslate("GamePane","Defeat")) :
                        qsTranslate("GameCard","%1 wins!").arg(root.teams ? root.teamName(root.winner.team) : root.winner.name)
                }
            }
            Label {
                visible: root.game.game==="echo" && root.game.phase==="finished"
                objectName: "echoOutcome"
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; color: root.palette.windowText
                font.bold: true; wrapMode: Text.Wrap
                text: {
                    if(!visible) return ""
                    const d=root.dataState
                    const mission=(d.missionSeat>=0?"✓ ":"× ")+Info.echoMission(d.mission)
                    if(d.result<0) return "♥ 0  ·  "+mission+"  ·  ⌕ "+d.clues.length+"/3"
                    const systems=d.clues.map(c=>Math.floor(c/3))
                    const answer=systems.find(k=>systems.filter(v=>v===k).length===2)
                    const discovery=[qsTranslate("EchoBoard","The danger was inside the bunker"),
                        qsTranslate("EchoBoard","The ferry came back for us"),qsTranslate("EchoBoard","The flowers hold the cure"),
                        qsTranslate("EchoBoard","The last train is still here")][answer]
                    if(!d.success) return discovery+"\n× "+Info.echoAnswer(d.choices[d.result])+"   ✓ "+Info.echoAnswer(answer)
                    const ending=d.rescued>0 && d.rooms.length>0 && d.hp>=4 ?
                        qsTranslate("EchoBoard","Everyone made it home") : qsTranslate("EchoBoard","The shelter holds")
                    const stats=[d.mission!==1?"♥ "+d.hp:"",d.mission!==0?"SOS "+d.rescued:"",
                                 d.mission!==3?"⚙ "+d.rooms.length:""].filter(Boolean).join("  ")
                    return mission+"  "+Info.echoBonus(d)+"\n"+discovery+"\n"+ending+"   "+stats
                }
            }
            Label {
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; color: root.palette.windowText
                visible: !!root.winner && !root.won(root.players[root.seat]||{})
                text: qsTranslate("GamePane","Defeat"); font.bold: true; font.pixelSize: Theme.fontSize(17)
            }
            Flow {
                id: standings
                readonly property bool compact: visible && !!root.winner && root.height<300
                Layout.fillWidth: true; spacing: 5; visible: root.game.teams>1 && root.teams && podium.rows.length
                Repeater {
                    model: {
                        if(!standings.visible)return []
                        const order=Array.from({length:root.game.teams},(_,i)=>i)
                        return root.teamScores ? order.sort((a,b)=>root.teamScores[b]-root.teamScores[a]) : order
                    }
                    TeamLabel {
                        required property int modelData
                        objectName: "arcadeStanding_"+team
                        readonly property var seats: root.players.filter(p=>p.team===team)
                        champion: !!root.winner && root.winner.team===team
                        // Bridge credits are rounded per seat. Only the host's
                        // team counter preserves points split across players.
                        readonly property real total: root.game.game==="storm" ? root.dataState.points[team]
                            : root.teamScores?.[team] ?? seats.reduce((s,p)=>s+p.score,0)
                        team: modelData; height: 28
                        width: Math.min(root.width-6,implicitWidth+12)
                        label: !seats.length ? "" : (champion && standings.compact
                            ? qsTranslate("GameCard","%1 wins!").arg(root.teamName(team))
                            : root.teamName(team)) +
                            (root.party ? "  Ø "+total.toLocaleString(Qt.locale(),"f",Number.isInteger(total*10)?1:2) : "  "+total+(root.game.game==="relic"?"/2":" ★"))
                    }
                }
            }
            ArcadeResults {
                visible: !root.cancelled
                Layout.fillWidth: true; Layout.fillHeight: true
                pane: root.pane; rows: podium.rows; definitions: podium.definitions
                reveal: resultScreen.opacity
            }
            PlayButton {
                objectName: "arcadeRematch"
                // Only the creator starts a new match. Everyone else requests a seat.
                enabled: root.terminal && root.game.connected!==false &&
                         (!root.owner || root.pane.network.roomManagement(root.pane.hostId).games!==false)
                primary: !root.replayRequested
                glyph: root.replayRequested ? "check" : "arcade-clockwise"
                text: root.replayRequested ? qsTranslate("GamePane","Waiting for the other player") : qsTr("Play again")
                onClicked: root.rematch()
            }
            Item { visible: root.cancelled; Layout.fillHeight: true }
        }
    }
}
