pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

// Local reference only. The examples never read private hands or send game actions.
PanelDialog {
    id: help
    objectName: "gameInformation"
    required property string gameId
    required property int capacity
    required property bool grouped
    property string variant: ""
    required property int duration
    required property GameBoard elements
    signal pieceHeard(string kind)

    parent: Overlay.overlay
    anchors.centerIn: parent
    readonly property bool sideBySide: parent.width >= 560 && parent.height < 520
    width: Math.min(sideBySide ? 780 : 438, parent.width - 24)
    height: Math.min(implicitHeight, parent.height - 24)
    padding: 14
    modal: true
    focus: true
    readonly property bool variantInTitle: gameId==="neon" || gameId==="trail" || variant==="radio"
    title: variantInTitle && variant && variant!=="classic" ?
           Info.title(gameId)+" · "+Info.variantName(variant,gameId) : Info.title(gameId)
    header: RowLayout {
        Label {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            Layout.leftMargin: 14; Layout.topMargin: 8
            font.pixelSize: Theme.fontSize(19); font.bold: true
            text: help.title; color: Theme.text; wrapMode: Text.Wrap
        }
        ActionButton {
            objectName: "gameHelpClose"
            implicitWidth: Theme.touchTarget; implicitHeight: Theme.touchTarget
            Layout.rightMargin: 8; Layout.topMargin: 8
            text: qsTranslate("Channels","Close")
            iconOnly: true; glyph: "close"; flat: true
            onClicked: help.close()
        }
    }
    function rules() {
        const keyboard = Qt.platform.os!=="ios" && Qt.platform.os!=="android"
        const repairKey = keyboard ? " · R" : ""
        const opposition = () => qsTranslate("GameExample","Enemy")+"   "+capacity/2+" → 0"
        switch (gameId) {
        case "elements": return capacity>2 ? [["⚑",opposition()]] : []
        case "convoy": return [
            ["⚓ ×3", qsTranslate("ConvoyBoard","Position your ships")+"    ↻   ⇄"],
            ["①", qsTranslate("ConvoyBoard","One order per round")],
            ["✛", qsTranslate("GamePane","Fire")+"   →   1"],
            ["◉", qsTranslate("ConvoyBoard","Ship in a neighbouring cell")+"   ↑ ↓ ← →"],
            ["◎ ×2", qsTranslate("ConvoyBoard","Sonar")+"   ✚   ·   1 ⚑   ·   2 ↻"],
            ["◎ → ✛", qsTranslate("ConvoyBoard","Sonar guides one allied shot")],
            ["◎ 2", qsTranslate("ConvoyBoard","Intact ship sections and decoys")],
            ["⬡", qsTranslate("ConvoyBoard","Shield")+"   3×3    −1 ✛   ×2"],
            ["◉", qsTranslate("ConvoyBoard","Decoy")+"   5×5    ↪ ✛   ×2"],
            ["⚑", qsTranslate("ConvoyBoard","Sink the enemy fleet")]]
        case "funken": return [
            ["▦ → ✓", qsTr("Match exits. Complete routes or surround land to recover guards.")],
            ["♟ ×5", qsTranslate("FunkenBoard","Guards only on new tiles")],
            ["⚑", qsTr("Most guards score. Tied leaders get full points.")],
            ["↻", qsTr("Rotate")+"   🛤 ↔ 🛤     🌊 ↔ 🌊"],
            ["🛤", qsTranslate("FunkenBoard","Road")+"  /  "+qsTranslate("FunkenBoard","Village")],
            ["🌊", qsTranslate("FunkenBoard","River")+"  /  "+qsTranslate("FunkenBoard","Farm")],
            ["✓", qsTranslate("FunkenBoard","Road")+" / "+qsTranslate("FunkenBoard","River")+"   1 ★ / ▦"],
            ["✓", qsTranslate("ArcadePane","Areas")+"   2 ★ / ▦"],
            ["⌛", qsTranslate("FunkenBoard","At game end")+"   1 ★ / ▦"],
            ["★", qsTr("Most points wins")]]
        case "frontier": return [
            ["◆ ▤", qsTranslate("FrontierBoard","Worker")+" → "+qsTranslate("ArcadePane","Gold")+" / "+qsTranslate("FrontierBoard","Wood")],
            ["▦", qsTranslate("FrontierBoard","Tap open ground to build")],
            ["➜", qsTranslate("FrontierBoard","Select troops, then tap a destination")],
            ["♜ ♞", qsTranslate("FrontierBoard","Training or research")+" · "+qsTranslate("FrontierBoard","Sawmill")+" → "+qsTranslate("FrontierBoard","Archer")],
            ["⚓", qsTranslate("FrontierBoard","Sawmill")+"  ✓   →   ⚑  ≋  →  ⌖"],
            ["★", qsTranslate("FrontierBoard","Training or research")+"  1 · 3 · 5   →   "+qsTranslate("ForestBoard","Upgrade · %1").arg("1 / 2")],
            ["♜ II", qsTranslate("FrontierBoard","Castle")+"  ✓   +   ♞   →   "+qsTranslate("FrontierBoard","Castle")+" II   ·   ♜ ×  →  ♜ II"],
            ["⚒", qsTranslate("FrontierBoard","Forge")+" → "+qsTranslate("FrontierBoard","Workshop")+" → "+qsTranslate("FrontierBoard","Catapult")],
            ["♛", qsTranslate("FrontierBoard","Statue")+" · "+qsTranslate("FrontierBoard","Keep a unit in the circle")+" → +1 "+qsTranslate("ArcadePane","Gold")+" +1 "+qsTranslate("FrontierBoard","Wood")],
            ["♟ ♥", "♟ 100% → "+qsTranslate("FrontierBoard","8 s without enemies")+"   ·   ♟♟ ≥ 5 s"],
            ["↩ 75%", qsTranslate("ForestBoard","Sell")],
            ["◆ / ▤", qsTranslate("ArcadeInfo","Escort")+"   ⛨     ·     ↻  "+qsTranslate("Channels","Move")],
            ["▥ ↔", qsTranslate("StudioBuilder","Wall")+"  1 … 10    ·    "+qsTranslate("FrontierBoard","Catapult")+"  →  ▥"],
            capacity>2 ? ["♜",opposition()] : ["⚑",qsTr("Destroy the enemy castle")]]
        case "cloud": return [
            ["×4", qsTr("Place four units across two lanes")],
            ["↻", qsTr("Battles run automatically")],
            ["♜", qsTr("Destroy the enemy castle")]]
        case "storm": return [
            ["➜", qsTranslate("StormBoard","Drag a unit onto a bridge")],
            ["» ⚔", qsTranslate("ForestBoard","Speed")+" ↑ · "+qsTranslate("ArcadePane","Damage")+" ↑"],
            ["×2", qsTr("Gold counts double")],
            ["★ 60", qsTr("Hold the bridges to score")]]
        case "islands": return [
            ["+", qsTranslate("IslandBoard","Tap + for a route or drag between islands.")],
            ["●─×─●", qsTranslate("Channels","Remove")],
            ["1–3", qsTr("Ships follow your routes automatically")],
            ["⚑", qsTr("Hold every island and defeat the last fleet")]]
        case "forest": return [
            ["♜", qsTr("Build beside the path")],
            ["1 / 2", qsTr("Take turns choosing tower bonuses. They stack. Skip for an automatic pick.")],
            ["✓", qsTr("The wave starts when everyone is ready")],
            ["↻", qsTr("Survivors move clockwise to the next team")],
            ["↩ 75%", qsTranslate("ForestBoard","Sell")],
            ["♜ ↔ ♜", qsTr("Rival towers attack each other")],
            ["⚡", qsTranslate("ForestBoard","Lightning")+"   →   ⛨     ·     "+qsTranslate("ForestBoard","Wind")+"   →   "+qsTranslate("ForestBoard","Air")],
            ["♥ "+Info.crystalLives, qsTr("One star, separate lives for each team")]]
        case "loot": return [
            ["3 / 6", qsTranslate("LootBoard","Choose three cards")],
            ["!", qsTranslate("LootBoard","Place a trap")],
            ["chest", qsTranslate("LootBoard","Open a chest or play one card first.")],
            ["↻", qsTranslate("LootBoard","New chests appear when only traps remain.")],
            ["♥", qsTr("Last survivor wins")]]
        case "trail": return [
            ["↔", qsTr("Steer by dragging or using the arrow keys")],
            ...(variant==="baton" ? [] : [[Info.trailFruitScores(variant)?"+★":"● → 〰", qsTr("Collect fruit and avoid tails")]]),
            [Info.clock(duration), qsTr("Most points wins")]]
        case "neon": return [
            ["◎", qsTr("Move, aim and tap to tag")],
            ["ϟ  ✚", qsTr("Collect energy and heal allies")+repairKey],
            ["2 s", Info.neonProtection()],
            [Info.clock(duration), qsTr("Last team standing or most points among survivors")]]
        case "relic": return [
            ["↔", qsTr("Extra steps and element changes cost mana")],
            ["×2", qsTranslate("RelicBoard","Bring two relics home")]]
        case "word": case "draw": {
            const goal=["★", grouped ? qsTr("Highest team average wins") : qsTr("Most points wins")]
            if(gameId==="word") return [
                ["?", qsTr("Choose a word for an opponent")],
                [Info.clock(duration), qsTranslate("PartyBoard","Letter or word")],
                ["♥ ×6", qsTr("Fewer mistakes earn more points")], goal]
            if(variant==="relay") return [
                ["✎  →  ?", qsTranslate("PartyBoard","Guess the drawing")],
                [Info.clock(duration), Info.variantName("relay",gameId)], goal]
            return [
                ["✎", qsTr("Draw while everyone else guesses")],
                [Info.clock(duration), qsTr("Guess early for more points")], goal]
        }
        case "evac": return [
            ["◎  →  ◆", qsTranslate("ArcadePane","Pulses")+"  ·  ⚠ 2 s"],
            ["✚  SOS", qsTranslate("EchoBoard","Rescue")+repairKey],
            [keyboard ? "F  15 s" : "✦  15 s",qsTranslate("ArcadePane","Specialist")],
            [keyboard ? "👣 ⇧" : "👣", qsTranslate("ForestBoard","Speed")+" ×½  ·  "+qsTranslate("ForestBoard","Range")+" 8 → 3"],
            ["◆ → SOS", qsTranslate("EchoBoard","Rescue")+"  ·  "+qsTranslate("ArcadeInfo","Escort")],
            ["◷  20 s",qsTranslate("ArcadeInfo","Control point")],
            ["① → ② → ③",qsTranslate("ArcadeInfo","Hold the core")],
            ["▣ → ⇩",qsTranslate("ArcadeInfo","Escort")],
            ["▥  8/8",qsTranslate("EchoBoard","Supplies")+" · 7 s"],
            ["✦ +10",qsTranslate("ArcadePane","Points")],
            [Info.clock(duration), qsTranslate("EchoBoard","Evacuate survivors")+"  ⌂ "+capacity+"/"+capacity]]
        case "echo": return [
            ["⌕", qsTranslate("EchoBoard","Tap the archive to collect a clue")],
            ["2 / 3", qsTr("Two clues reveal the answer")],
            ["ϟ", qsTr("Complete the mission and solve the puzzle")],
            ["×3", qsTranslate("EchoBoard","Bring three clues home")]]
        default: return []
        }
    }

    contentItem: ScrollView {
        id: scroll
        objectName: "gameHelpScroll"
        contentWidth: availableWidth
        implicitHeight: content.implicitHeight
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Loader {
            id: content
            width: scroll.availableWidth
            active: help.visible
            sourceComponent: GridLayout {
                columns: help.sideBySide ? 2 : 1
                rowSpacing: help.sideBySide ? 6 : 9
                columnSpacing: 14
                GameExample {
                    id: example
                    Layout.row: 0; Layout.column: 0
                    cardArea: help.sideBySide ? help.parent.height-24-help.header.height-help.spacing
                                                -help.topPadding-help.bottomPadding : Infinity
                    Layout.fillWidth: !help.sideBySide
                    Layout.preferredWidth: help.sideBySide ? Math.floor(content.width*.46) : -1
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignTop
                    gameId: help.gameId
                    capacity: help.capacity
                    variant: help.variant
                    elements: help.elements
                    onPieceHeard: kind => help.pieceHeard(kind)
                }
                Loader {
                    active: example.pieces
                    visible: active
                    Layout.row: 1; Layout.column: 0
                    Layout.columnSpan: help.sideBySide ? 2 : 1
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    sourceComponent: example.piecePicker
                }
                ColumnLayout {
                    Layout.row: help.sideBySide ? 0 : example.pieces ? 2 : 1
                    Layout.column: help.sideBySide ? 1 : 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignTop
                    spacing: help.sideBySide ? 3 : 9
                    Label {
                        objectName: "exampleDetail"
                        visible: !!text
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        horizontalAlignment: help.sideBySide ? Text.AlignLeft : Text.AlignHCenter
                        font.pixelSize: Theme.fontSize(14); wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: help.sideBySide ? Theme.accent : Theme.text
                        text: example.detail
                    }
                    Label {
                        objectName: "gameRuleVariant"
                        readonly property string modeName: Info.variantName(help.variant,help.gameId,help.capacity)
                        visible: !!help.variant && !help.variantInTitle && !!modeName
                        Layout.fillWidth: true; color:Theme.text; font.bold:true; font.pixelSize:Theme.fontSize(18)
                        horizontalAlignment:Text.AlignHCenter
                        wrapMode: Text.Wrap
                        readonly property string variantDiagram: ({
                            hints:help.capacity<4 ? "" : help.capacity===4 ? "A → ✓     × → ⇄" : "A + A → ×     B → ✓     × → ⇄",
                            relay:"✎ → ? → ✎ → ?", flip:"✎ 1 ⇄ ✎ 2"
                        })[help.variant] || ""
                        text: variantDiagram ? modeName+"\n"+variantDiagram : modeName
                    }
                    Repeater {
                        id: instructions
                        readonly property var steps: help.rules()
                        // Put the objective first. A short guide fits in one glance.
                        readonly property bool detailed: steps.length>5
                        model: detailed && !more.checked ? 4 : steps.length
                        RowLayout {
                            id: rule
                            required property int index
                            readonly property bool goal: index===0
                            readonly property int number: goal ? instructions.steps.length-1 : index-1
                            readonly property var modelData: instructions.steps[number] || []
                            Layout.fillWidth: true
                            spacing: 12
                            Rectangle {
                                implicitWidth: Math.max(help.sideBySide ? 44 : 59,mark.implicitWidth+10)
                                implicitHeight: Math.max(help.sideBySide ? 26 : 32,mark.implicitHeight+8)
                                radius: Theme.controlRadius
                                color: rule.goal ? Theme.accent : "transparent"
                                Text {
                                    id: mark
                                    anchors.horizontalCenterOffset: shield.visible ? 10 : 0
                                    objectName: "gameRuleMark_"+rule.number
                                    anchors.centerIn: parent
                                    text: rule.modelData[0]==="chest" ? "" : rule.modelData[0]
                                    font.bold: true
                                    color: rule.goal ? Theme.accentText : help.gameId==="convoy" && rule.number===3 ? (Theme.dark ? "#ffc879" : "#a25800") : Theme.accent
                                    font.pixelSize: Theme.fontSize(14)
                                }
                                Glyph {
                                    id: shield
                                    visible: help.gameId==="neon" && rule.number===2
                                    symbol: "shield"; color: Theme.accent
                                    anchors.left: parent.left; anchors.leftMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                ArcadeToken {
                                    anchors.centerIn: parent; width: 30; height: width
                                    visible: rule.modelData[0]==="chest"; kind:"chest"
                                }
                            }
                            Label {
                                objectName: "gameRule_"+rule.number
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: rule.modelData[1]
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap; color: Theme.text
                                font.pixelSize: Theme.fontSize(14); font.bold: rule.goal
                            }
                        }
                    }
                    ActionButton {
                        id: more
                        objectName: "gameMoreRules"
                        visible: instructions.detailed
                        Layout.fillWidth:true; Layout.minimumHeight: Theme.touchTarget
                        text:qsTranslate("FrontierBoard","More")
                        flat:true; checkable:true
                        contentItem: Row {
                            spacing: 6
                            leftPadding:Math.max(0,(width-label.implicitWidth-arrow.width-spacing)/2)
                            Glyph {
                                id:arrow; anchors.verticalCenter:parent.verticalCenter
                                symbol:"down"; color:Theme.accent; rotation:more.checked?180:0
                            }
                            Label { id:label; anchors.verticalCenter:parent.verticalCenter; text:more.text; color:Theme.accent }
                        }
                        onCheckedChanged: if(!checked) scroll.contentItem.contentY=0
                    }
                }
            }
        }
    }
    onAboutToShow: scroll.contentItem.contentY = 0
}
