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
    required property int duration
    required property GameBoard elements
    signal pieceHeard(string kind)

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(438, parent.width - 24)
    height: Math.min(implicitHeight, parent.height - 24)
    padding: 14
    modal: true
    focus: true
    title: Info.title(gameId)
    header: RowLayout {
        Label {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            Layout.leftMargin: 14; Layout.topMargin: 8
            font.pixelSize: Theme.fontSize(19); font.bold: true
            text: help.title; color: Theme.text; wrapMode: Text.Wrap
        }
        ActionButton {
            objectName: "gameHelpClose"
            Layout.rightMargin: 8; Layout.topMargin: 8
            text: qsTranslate("Channels","Close")
            iconOnly: true; glyph: "close"; flat: true
            onClicked: help.close()
        }
    }
    function rules() {
        switch (gameId) {
        case "cloud": return [
            ["×4", qsTr("Place four units across two lanes")],
            ["↻", qsTr("Battles run automatically")],
            ["♜", qsTr("Destroy the enemy castle")]]
        case "storm": return [
            ["➜", qsTranslate("StormBoard","Drag a unit onto a bridge")],
            ["×2", qsTr("Gold counts double")],
            ["★ 60", qsTr("Hold the bridges to score")]]
        case "islands": return [
            ["+ / ×", qsTranslate("IslandBoard","Tap + for a route or drag between islands.")],
            ["1–3", qsTr("Ships follow your routes automatically")],
            ["⚑", qsTr("Hold every island and defeat the last fleet")]]
        case "forest": return [
            ["♜", qsTr("Build beside the path")],
            ["1 / 2", qsTr("Take turns choosing tower bonuses. They stack. Skip for an automatic pick.")],
            ["✓", qsTr("The wave starts when everyone is ready")],
            ["↻", qsTr("Survivors move clockwise to the next team")],
            ["♜ ↔ ♜", qsTr("Rival towers attack each other")],
            ["♥ "+Info.crystalLives, qsTr("One star, separate lives for each team")]]
        case "loot": return [
            ["3 / 6", qsTranslate("LootBoard","Choose three cards")],
            ["!", qsTranslate("LootBoard","Place a trap")],
            [14, qsTranslate("LootBoard","Open a chest or play one card first.")],
            ["♥", qsTr("Last survivor wins")]]
        case "trail": return [
            ["↔", qsTr("Steer by dragging or using the arrow keys")],
            ["+★", qsTr("Collect fruit and avoid tails")],
            [Info.clock(duration), qsTr("Most points wins")]]
        case "neon": return [
            ["◎", qsTr("Move, aim and tap to tag")],
            ["ϟ  +", qsTr("Collect energy and heal allies")],
            [Info.clock(duration), qsTr("Last team standing or most points among survivors")]]
        case "relic": return [
            ["↔", qsTr("Extra steps and element changes cost mana")],
            ["×2", qsTranslate("RelicBoard","Bring two relics home")]]
        case "word": return [
            ["?", qsTr("Choose a word for an opponent")],
            [Info.clock(duration), qsTranslate("PartyBoard","Letter or word")],
            ["♥ ×6", qsTr("Fewer mistakes earn more points")],
            ["★", qsTr("Highest team average wins")]]
        case "draw": return [
            ["✎", qsTr("Draw while everyone else guesses")],
            [Info.clock(duration), qsTr("Guess early for more points")],
            ["★", qsTr("Highest team average wins")]]
        case "echo": return [
            ["×3", qsTranslate("EchoBoard","Bring three clues home")],
            ["ϟ", qsTr("Complete the mission and solve the puzzle")],
            ["2 / 3", qsTr("Two clues reveal the answer")]]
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
            sourceComponent: ColumnLayout {
                spacing: 9
                GameExample {
                    Layout.fillWidth: true
                    gameId: help.gameId
                    elements: help.elements
                    onPieceHeard: kind => help.pieceHeard(kind)
                }
                Repeater {
                    id: instructions
                    model: help.rules()
                    RowLayout {
                        id: rule
                        required property int index
                        required property var modelData
                        readonly property bool goal: index === instructions.count-1
                        Layout.fillWidth: true
                        spacing: 12
                        Rectangle {
                            implicitWidth: Math.max(59,mark.implicitWidth+10)
                            implicitHeight: Math.max(32,mark.implicitHeight+8)
                            radius: Theme.panelRadius
                            color: rule.goal ? Theme.accent : Theme.raised
                            Text {
                                id: mark
                                objectName: "gameRuleMark_"+rule.index
                                anchors.centerIn: parent
                                text: typeof rule.modelData[0] === "string" ? rule.modelData[0] : ""
                                font.bold: true
                                color: rule.goal ? Theme.accentText : Theme.accent
                                font.pixelSize: Theme.fontSize(14)
                            }
                            Image {
                                anchors.centerIn: parent
                                width: 30; height: width; fillMode: Image.PreserveAspectFit
                                source: typeof rule.modelData[0] === "number" ? Info.art(rule.modelData[0]) : ""
                            }
                        }
                        Label {
                            objectName: "gameRule_"+rule.index
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: rule.modelData[1]
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap; color: Theme.text
                            font.pixelSize: Theme.fontSize(14); font.bold: rule.goal
                        }
                    }
                }
            }
        }
    }
    onAboutToShow: scroll.contentItem.contentY = 0
}
