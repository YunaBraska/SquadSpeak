pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

Item {
    id: root
    required property var pane
    readonly property var game: pane.game
    readonly property var players: pane.players
    readonly property var dataState: game.data || ({})
    readonly property int seat: players.findIndex(p=>p.id===pane.identity)
    readonly property bool owner: game.owner===pane.identity
    readonly property bool waiting: game.phase==="waiting"
    readonly property bool ended: ["finished","cancelled"].includes(game.phase) && !field.loadedBoard?.effectRunning
    readonly property bool teams: game.teams<game.capacity
    readonly property var sizes: waiting ? Info.sizes(game.game) : []
    readonly property int sizeIndex: sizes.indexOf(game.capacity)
    readonly property var winner: players.find(p=>p.id===game.winner)
    readonly property bool grouped: teams || ["word","draw","cloud","elements","forest","storm","echo"].includes(game.game)
    readonly property bool party: ["word","draw"].includes(game.game)
    readonly property var camera: waiting || ended ? null : field.loadedBoard?.camera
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
            pane.act("start",config)
        } else replayRequested=!replayRequested
    }
    function configure(values) { pane.act("resize",values) }
    function teamName(side) { return Info.teamName(game.id, side) }
    function resize(step) { configure({capacity:sizes[sizeIndex+step]}) }
    property double lastCue: 0
    property double lastAmbient: 0
    function feedback(kind, ambient = false) {
        const now = Date.now(), id = game.game
        if (!visible || now-lastCue < (id==="trail" ? 1000 : 300)) return
        // Background activity must never silence the next warning or player action.
        if (ambient) {
            if (now-lastAmbient < 1250) return
            lastAmbient = now
        } else lastCue = now
        const failure = kind==="game-trap" || kind==="game-extinguish"
        const effects = {echo:failure?"mist":kind==="piece-core"?"bell":kind==="rescue"?"sprout":"phase",
                         storm:failure?"ward":kind==="piece-core"?"spark":"sprout",
                         trail:failure?"mist":"sprout", islands:failure?"mist":"reef",
                         loot:failure?"ward":kind==="piece-core"?"coins":"fold",
                         word:failure?"mist":kind==="piece-core"?"bell":"ink", draw:failure?"fold":"spark",
                         neon:failure?"ward":kind==="piece-ice"?"phase":"spark"}
        pane.feedbackRequested(effects[id] ? "game-"+effects[id] : kind)
    }
    function won(p) { return !!winner && (teams ? p.team===winner.team : p.id===winner.id) }
    function stats(i) {
        const d=dataState, s=players[i]?.score || 0
        switch(game.game) {
        case "trail": return [s,d.snakes[i][2],d.snakes[i][3]]
        case "neon": return [s,d.pilots[i][10],d.pilots[i][11],d.pilots[i][12],d.pilots[i][13]]
        case "loot": return [s,d.life[i]]
        case "echo": return [s,...(d.results?.[i]||[])]
        case "storm": case "cloud": return [s,d.kills[i]]
        case "forest": return [s,d.gold[i] || 0]
        case "islands": return [s,d.captures[i]]
        case "word": case "draw": return [s,d.solved[i],d.attempts[i]]
        case "relic": return [s,d.duels[i]]
        default: return [s]
        }
    }
    function headings() {
        const points=qsTr("Points")
        switch(game.game) {
        case "trail": return [points,qsTr("Longest"),qsTr("Crashes")]
        case "neon": return [points,qsTr("Hits"),qsTr("Pulses"),qsTr("Cells"),qsTr("Saves")]
        case "loot": return [qsTr("Chests"),"♥"]
        case "echo": return [points,qsTranslate("EchoBoard","Clues"),qsTranslate("EchoBoard","Rescue"),
                             qsTranslate("EchoBoard","Relays"),qsTranslate("EchoBoard","Repairs")]
        case "storm": return [points,qsTr("Defeated")]
        case "cloud": return [qsTr("Damage"),qsTr("Defeated")]
        case "forest": return [points,qsTr("Gold")]
        case "islands": return [qsTr("Islands"),qsTr("Captures")]
        case "word": case "draw": return [points,qsTr("Solved"),qsTr("Guesses")]
        case "relic": return [qsTr("Relics"),qsTr("Duels")]
        default: return [qsTranslate("GamePane","Remaining")]
        }
    }
    component Portrait: ArcadeAvatar {
        required property int pos
        pane: root.pane
        seat: pos
    }
    Loader {
        anchors.fill: parent
        active: root.waiting
        sourceComponent: ColumnLayout {
            id: lobby
            readonly property bool compact: !!root.game.duration && root.height < 400
            spacing: compact ? 4 : 8
            ArcadeBanner {
                visible: !lobby.compact
                gameId: root.game.game || ""
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(110,root.height*.17)
            }
            Label {
                objectName:"echoBriefing"
                visible:root.game.game==="echo"
                Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
                text:qsTranslate("EchoBoard","Food is running out. What awaits us outside?")+"\n⌕  "+
                     qsTranslate("EchoBoard","Bring three clues home")
                wrapMode:Text.Wrap; color:Theme.text; font.pixelSize:Theme.fontSize(13)
            }
            RowLayout {
                Label { text: qsTr("Lobby") + "   " + root.players.length + "/" + root.game.capacity; font.bold: true; color: Theme.text; Layout.fillWidth: true }
                ActionButton {
                    objectName: "arcadeShrink"; text: "−"; visible: root.owner && root.sizes.length>1
                    enabled: root.sizeIndex>0 && root.sizes[root.sizeIndex-1]>=root.players.length
                    onClicked: root.resize(-1)
                }
                ActionButton {
                    objectName: "arcadeGrow"; text: "+"; visible: root.owner && root.sizes.length>1
                    enabled: root.sizeIndex<root.sizes.length-1
                    onClicked: root.resize(1)
                }
            }
            RowLayout {
                visible: root.party || (root.owner && (root.game.game==="forest" || (root.game.game==="neon" && root.game.capacity>2)))
                Layout.fillWidth: true
                ActionButton {
                    objectName: "forestTeams"
                    visible: root.game.game==="forest"; text: root.game.teams+" "+qsTranslate("ArcadePicker","teams")
                    onClicked: root.configure({teams:root.game.teams%Math.min(4,root.game.capacity)+1})
                }
                ActionButton {
                    visible: root.game.game==="neon" && root.game.capacity>2
                    text: !root.teams ? qsTranslate("ArcadePicker","Free for all") : qsTranslate("ArcadePicker","Squads")
                    onClicked: root.configure({teams:root.teams?root.game.capacity:Math.max(2,Math.ceil(root.game.capacity/4))})
                }
                Label { visible: root.party; text: qsTranslate("Channels","Language"); color: Theme.text }
                ChoiceBox {
                    objectName: "arcadeLanguage"; visible: root.party; enabled: root.owner
                    Layout.fillWidth: true; model: root.pane.voice.languages
                    textRole: "label"; valueRole: "code"
                    currentIndex: model.findIndex(item => item.code === root.game.language)
                    onActivated: root.configure({language:currentValue})
                    Accessible.name: qsTranslate("Channels","Language")
                }
            }
            RowLayout {
                objectName: "arcadeTimeLimit"
                visible: !!root.game.duration
                Layout.fillWidth: true
                spacing: 5
                Label {
                    id: timeLabel
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.party ? qsTr("Time per round") : qsTr("Game time")
                    color: Theme.text
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: root.owner ? (root.game.durations?.length || 0) : 0
                    ActionButton {
                        required property int index
                        readonly property int seconds: root.game.durations?.[index] || 0
                        objectName: "arcadeDuration_"+seconds
                        Layout.preferredWidth: Math.min(82,root.width*.21)
                        Layout.minimumWidth: 52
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
                    color: Theme.text
                    font.bold: true
                }
            }
            Flickable {
                id: lobbyScroll
                objectName: "arcadeSlots"
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                contentHeight: slots.height+10; contentWidth: slots.width+8
                ScrollBar.vertical: ScrollBar {}
                ScrollBar.horizontal: ScrollBar {}
                Row {
                    id: slots
                    spacing: 6
                    readonly property int groups: root.grouped ? root.game.teams||1 : Math.max(1,Math.min(4,Math.floor(widthLimit/170)))
                    readonly property real widthLimit: lobbyScroll.width-8
                    Repeater {
                        model: slots.groups
                        Column {
                            id: group
                            required property int index
                            width: Math.max(125,(slots.widthLimit-(slots.groups-1)*slots.spacing)/slots.groups)
                            spacing: 6
                            Rectangle {
                                width: group.width; height: 32; visible: root.grouped
                                color: Info.color(group.index); radius: 8
                                Text {
                                    anchors.centerIn: parent; font.bold: true; color: "#17142b"
                                    text: root.teamName(group.index)
                                }
                            }
                            Repeater {
                                model: root.game.capacity || 0
                                Button {
                                    id: place
                                    required property int index
                                    readonly property var player: root.players[index]
                                    readonly property int side: (root.game.sides||[])[index] || 0
                                    visible: (root.grouped ? side : index%slots.groups)===group.index
                                    width: group.width; height: 49
                                    enabled: root.owner && root.teams && root.game.game==="neon"
                                    onClicked: root.pane.act("team",{slot:index})
                                    text: player?.name || qsTr("Open")
                                    Accessible.name: text
                                    background: Rectangle { radius: 9; color: place.player ? Theme.raised : "transparent"; border.color: place.hovered ? Theme.accent : Theme.border }
                                    contentItem: RowLayout {
                                        Loader {
                                            active: place.visible && !!place.player
                                            Layout.preferredWidth: 34; Layout.preferredHeight: 34
                                            sourceComponent: Portrait { pos: place.index }
                                            Glyph { visible: !parent.active; anchors.centerIn: parent; symbol: "person"; color: Theme.muted; description: place.text }
                                        }
                                        Label { text: place.player ? place.text : ""; textFormat: Text.PlainText; Layout.fillWidth: true; color: place.player ? Theme.text : Theme.muted; elide: Text.ElideRight }
                                        Label { visible: place.enabled; text: "↻"; color: Theme.text }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Label { visible: root.players.length<root.game.capacity; text: qsTr("Bots fill empty seats at launch."); color: Theme.muted; wrapMode: Text.Wrap; Layout.fillWidth: true }
            ActionButton {
                objectName: "arcadeLaunch"; primary: true; Layout.fillWidth: true; visible: root.owner
                text: qsTr("Start game")
                enabled: new Set(root.game.sides||[]).size===root.game.teams
                onClicked: root.pane.act("launch")
            }
        }
    }
    Loader {
        id: field
        anchors.fill: parent
        clip: true
        // Let the final move start its animation before releasing the board.
        Binding on active { delayed: true; value: !root.waiting && !root.ended && root.seat>=0 }
        readonly property var loadedBoard: item
        readonly property string title: active && !root.waiting ? root.game.game || "" : ""
        objectName: status===Loader.Ready && title!=="elements" ? "board_"+title : ""
        onTitleChanged: {
            if (!title) { source=""; return }
            const file=Info.boards[title]
            if (file) setSource(file+"Board.qml",{arcade:root})
        }
        onLoaded: (item as Item).forceActiveFocus()
    }
    Loader {
        anchors.fill: parent; active: root.ended
        sourceComponent: ColumnLayout {
            objectName: "arcadeResults"
            readonly property var rows: root.game.phase==="cancelled" ? [] : root.players.map((p,i)=>({player:p,pos:i,stats:root.stats(i)})).sort((a,b)=>
                Number(root.won(b.player))-Number(root.won(a.player)) || (root.game.game==="loot" ? root.dataState.rank[a.pos]-root.dataState.rank[b.pos] : b.player.score-a.player.score))
            readonly property var columns: root.headings()
            readonly property bool echo: root.game.game==="echo"
            readonly property bool compactEcho: echo && width<630
            id: podium
            ArcadeBanner {
                visible: root.height>320 && (!podium.echo || root.height>=480)
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(87,root.height*.17)
                gameId: root.game.game || ""
            }
            Label {
                Layout.fillWidth: true; color: Theme.text; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; textFormat: Text.PlainText
                font.pixelSize: Theme.fontSize(22); font.bold: true
                text: root.game.phase==="cancelled" ? qsTranslate("GameCard","Game ended") :
                    root.game.game==="echo" ? (root.winner ? qsTranslate("GamePane","Victory") : qsTranslate("GamePane","Defeat")) : !root.winner ?
                    (root.game.game==="forest" && root.game.teams===1 ? qsTranslate("GamePane","Defeat") : qsTr("Draw")) :
                    "♛  "+qsTranslate("GameCard","%1 wins!").arg(root.teams ? root.teamName(root.winner.team) : root.winner.name)
            }
            Label {
                visible: root.game.game==="echo" && root.game.phase==="finished"
                objectName: "echoOutcome"
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; color: Theme.text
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
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; color: Theme.text
                visible: !!root.winner && !root.won(root.players[root.seat]||{})
                text: qsTranslate("GamePane","Defeat"); font.bold: true; font.pixelSize: Theme.fontSize(17)
            }
            Flow {
                Layout.fillWidth: true; spacing: 5; visible: (root.party || root.game.game==="relic") && root.teams && podium.rows.length
                Repeater {
                    model: parent.visible ? root.game.teams : 0
                    Rectangle {
                        required property int index
                        readonly property var seats: root.players.filter(p=>p.team===index)
                        color: Info.color(index); radius: 8; width: result.width+16; height: 29
                        Text { id: result; anchors.centerIn: parent; color: "#19172c"; font.bold: true
                            readonly property int total: parent.seats.reduce((s,p)=>s+p.score,0)
                            text: !parent.seats.length ? "" : root.teamName(parent.index) +
                                  (root.party ? "  Ø "+(total/parent.seats.length).toFixed(1) : "  "+total+"/2") }
                    }
                }
            }
            Flickable {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                readonly property int columnWidth: podium.compactEcho ? width/5 :
                    Math.max(width < 420 ? 54 : 84,
                    ...podium.columns.map(label => Math.ceil(headerFont.advanceWidth(label)) + 8))
                id: resultsScroll
                objectName: "arcadeResultsTable"
                FontMetrics { id: headerFont; font.pixelSize: Theme.fontSize(12) }
                contentWidth: podium.compactEcho ? width : Math.max(width,136+podium.columns.length*columnWidth); contentHeight: table.height+12
                ScrollBar.horizontal: ScrollBar {}
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: table
                    width: parent.width; spacing: 4
                    Row {
                        visible: podium.rows.length>0
                        Item { visible:!podium.compactEcho; width: table.width-podium.columns.length*resultsScroll.columnWidth; height: 24 }
                        Repeater {
                            model: podium.columns
                            Label {
                                required property int index
                                required property string modelData
                                width:resultsScroll.columnWidth; height:24
                                text:modelData; fontSizeMode:Text.Fit; minimumPixelSize:8; elide:Text.ElideRight
                                color:Theme.muted; horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                                font.bold:podium.compactEcho && width>=66; font.pixelSize:Theme.fontSize(12)
                                Accessible.name:modelData
                                ToolTip.visible:podium.echo && (hint.hovered || labelTap.pressed)
                                ToolTip.text:modelData+(podium.echo?[""," ×3"," ×2 (≤2)"," ×1 (≤3)"," ×2"][index]:"")
                                HoverHandler { id:hint; enabled:podium.echo }
                                TapHandler { id:labelTap; enabled:podium.echo }
                            }
                        }
                    }
                    Repeater {
                        model: podium.rows
                        Rectangle {
                            id: entry
                            required property var modelData
                            required property int index
                            width: table.width; height: podium.compactEcho?61:46
                            color: modelData.pos===root.seat ? Theme.surface : Theme.raised; radius: 8
                            border.color: root.won(modelData.player) ? "#daa446" : Theme.border
                            Row {
                                height:podium.compactEcho?35:parent.height
                                width:podium.compactEcho?parent.width:parent.width-podium.columns.length*resultsScroll.columnWidth
                                Label {
                                    text: root.game.game==="loot" ? entry.index+1 : 1+podium.rows.findIndex(row=>
                                        root.won(row.player)===root.won(entry.modelData.player) && row.player.score===entry.modelData.player.score)
                                    width: 26; horizontalAlignment: Text.AlignHCenter; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
                                Portrait { id:rankAvatar; pos: entry.modelData.pos; width: podium.compactEcho?28:34; height:width; anchors.verticalCenter:parent.verticalCenter }
                                Label {
                                    objectName:"arcadeName_"+entry.modelData.pos
                                    readonly property bool mission: podium.echo && root.dataState.missionSeat===entry.modelData.pos
                                    text:entry.modelData.player.name+(mission?"   ✓ +2":"")
                                    Accessible.description: mission ? Info.echoMission(root.dataState.mission)+" +2" : ""
                                    textFormat:Text.PlainText; color:Theme.text
                                    width:parent.width-26-rankAvatar.width; leftPadding:podium.echo?6:0
                                    elide:Text.ElideRight; font.bold:podium.compactEcho
                                    anchors.verticalCenter:parent.verticalCenter
                                }
                            }
                            Row {
                                id:metrics
                                x:podium.compactEcho?0:parent.width-width; y:podium.compactEcho?35:0
                                height:podium.compactEcho?24:parent.height
                                Repeater {
                                    model: entry.modelData.stats
                                    Label {
                                        required property int index
                                        required property int modelData
                                        readonly property bool best: podium.rows.some(r=>r.stats[index]!==modelData) && podium.rows.every(r=>root.game.game==="trail" && index===2 ? modelData<=r.stats[index] : modelData>=r.stats[index])
                                        objectName:"arcadeStat_"+entry.modelData.pos+"_"+index
                                        width: resultsScroll.columnWidth; color: best ? Theme.accent : Theme.text; font.bold: best
                                        Accessible.name:podium.columns[index]+" "+modelData
                                        text: (best?"★ ":"")+modelData
                                        fontSizeMode:Text.Fit; minimumPixelSize:9
                                        horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter:metrics.verticalCenter
                                    }
                                }
                            }
                        }
                    }
                }
            }
            ActionButton {
                objectName: "arcadeRematch"
                Layout.fillWidth: true; primary: !root.replayRequested
                text: root.replayRequested ? "✓  "+qsTranslate("GamePane","Waiting for the other player") : "↻  "+qsTr("Play again")
                onClicked: root.rematch()
            }
        }
    }
}
