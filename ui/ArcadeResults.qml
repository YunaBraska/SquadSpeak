pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info

// Keep column labels visible while comparing the last players in a long match.
Item {
    id: podium
    required property var pane
    required property var rows
    required property var definitions
    property real reveal: 1
    readonly property var columns: definitions.map(c=>c.label)
    readonly property bool echo: pane.game.game==="echo"
    readonly property bool teams: pane.game.teams<pane.game.capacity
    readonly property int seat: pane.players.findIndex(p=>p.id===pane.identity)
    readonly property real uiScale: Math.min(1.65,Math.max(1,width/640))
    readonly property real identityWidth: Math.min(210*uiScale,Math.max(88,width*(columns.length>=5 ? .37 : .45)))
    readonly property real columnWidth: (width-identityWidth)/Math.max(1,columns.length)
    implicitHeight: header.height+44*uiScale*rows.length
    Item {
        id: header
        visible: podium.rows.length>0
        width: parent.width; height: podium.width<440 ? 36 : 30*podium.uiScale
        Label {
            width: podium.identityWidth; height: parent.height
            leftPadding: 8; text: "#"; color: Theme.muted
            font.bold: true; verticalAlignment: Text.AlignVCenter
        }
        Row {
            x: podium.identityWidth
            Repeater {
                model: podium.columns
                Item {
                    id: heading
                    required property int index
                    required property string modelData
                    width: podium.columnWidth; height: header.height
                    Label {
                        anchors.fill: parent; anchors.margins: 1
                        text: heading.width<58 && podium.definitions[heading.index]?.compact ?
                              podium.definitions[heading.index].compact : heading.modelData
                        color: Theme.muted; font.bold: true
                        font.pixelSize: Theme.fontSize(Math.round(12*podium.uiScale))
                        fontSizeMode: Text.Fit; minimumPixelSize: 9
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        Accessible.name: heading.modelData
                    }
                    Accessible.name: heading.modelData
                }
            }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border; opacity: .42 }
    }
    Flickable {
        id: resultsScroll
        anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        objectName: podium.visible ? "arcadeResultsTable" : ""
        clip: true
        contentWidth: width
        contentHeight: table.height
        ScrollBar.vertical: ScrollBar {}
        Column {
            id: table
            width: resultsScroll.width
            Repeater {
                model: podium.rows
                Item {
                    id: entry
                    required property var modelData
                    required property int index
                    width: table.width
                    height: Math.max(40,Math.min(64*podium.uiScale,Math.floor(resultsScroll.height/Math.max(1,podium.rows.length))))
                    // One transition clock for the entire table. Never delay updates to the scores.
                    readonly property real arrived: Math.max(0,Math.min(1,(podium.reveal-.32-.045*Math.min(index,5))/.45))
                    opacity: arrived
                    transform: Translate { y: 12*(1-entry.arrived) }
                    readonly property bool isWinner: modelData.won
                    readonly property int place: podium.pane.game.game==="loot" ? index+1 : 1+podium.rows.findIndex(row=>
                        row.won===entry.isWinner && row.player.score===entry.modelData.player.score)
                    Rectangle {
                        visible: podium.teams
                        width: 4; height: parent.height*.5; anchors.verticalCenter: parent.verticalCenter
                        color: Info.color(entry.modelData.player.team); radius: width/2
                    }
                    Item {
                        width: podium.identityWidth; height: parent.height
                        Label {
                            id: rank
                            x: 5; width: 19*podium.uiScale; height: parent.height
                            text: entry.isWinner ? "" : entry.place
                            font.pixelSize: Theme.fontSize(Math.round(13*podium.uiScale)); color: Theme.muted
                            Glyph {
                                visible: entry.isWinner; symbol: "trophy"
                                anchors.centerIn: parent; width: parent.width; height: width
                                color: Theme.dark ? "#ffda77" : "#ad740b"
                                description: qsTranslate("GamePane","Victory")
                            }
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        }
                        ArcadeAvatar {
                            id: rankAvatar
                            pane: podium.pane; seat: entry.modelData.pos; x: rank.x+rank.width+2; width: Math.min(parent.height-10,40*podium.uiScale); height: width
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Label {
                            id: playerName
                            objectName: "arcadeName_"+entry.modelData.pos
                            readonly property bool mission: podium.echo && podium.pane.game.data.missionSeat===entry.modelData.pos
                            x: rankAvatar.x+rankAvatar.width+5; width: Math.max(0,parent.width-x-3); height: parent.height
                            text: entry.modelData.player.name+(mission?" ✓":"")
                            Accessible.name: entry.modelData.player.name
                            Accessible.description: (podium.teams?Info.teamName(podium.pane.game.id,entry.modelData.player.team)+" · ":"")+
                                (mission?Info.echoMission(podium.pane.game.data.mission)+" +2":"")
                            color: entry.modelData.pos===podium.seat ? Theme.accent : Theme.text; font.bold: entry.isWinner
                            textFormat: Text.PlainText; elide: Text.ElideRight
                            font.pixelSize: Theme.fontSize(podium.width<440 ? 12 : Math.round(14*podium.uiScale))
                            wrapMode: Text.WordWrap; maximumLineCount: 2
                            fontSizeMode: Text.Fit; minimumPixelSize: 10
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                    Row {
                        x: podium.identityWidth; height: parent.height
                        Repeater {
                            model: entry.modelData.stats
                            Item {
                                id: stat
                                required property int index
                                required property int modelData
                                width: podium.columnWidth; height: entry.height
                                readonly property int direction: podium.definitions[index].direction
                                readonly property bool best: direction!==0 && podium.rows.some(r=>r.stats[index]!==modelData) &&
                                    podium.rows.every(r=>direction*(modelData-r.stats[index])>=0)
                                Label {
                                    objectName: "arcadeStat_"+entry.modelData.pos+"_"+parent.index
                                    anchors.fill: parent
                                    leftPadding: width<50 ? 4 : 0
                                    text: parent.modelData; color: parent.best ? Theme.accent : Theme.text
                                    font.bold: parent.best || parent.direction===1 && entry.isWinner
                                    font.pixelSize: Theme.fontSize(Math.round(14*podium.uiScale))
                                    fontSizeMode: Text.Fit; minimumPixelSize: 9
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    Accessible.name: podium.columns[parent.index]+" "+parent.modelData
                                    Accessible.description: parent.best ? "★" : ""
                                    Text {
                                        objectName: "arcadeStar"
                                        visible: stat.best
                                        text: "★"; color: Theme.dark ? "#ffd16b" : "#b47a0a"
                                        font.pixelSize: parent.width<50 ? 11 : 13
                                        Accessible.ignored: true
                                        // Keep numbers aligned. Long results leave space below the value.
                                        readonly property real gap: (parent.width+parent.leftPadding-parent.paintedWidth)/2-width-1
                                        x: gap>=0 ? gap : (parent.width-width)/2
                                        y: gap>=0 ? (parent.height-height)/2 : parent.height-height
                                    }
                                }
                            }
                        }
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border; opacity: .3; visible: entry.index+1<podium.rows.length }
                }
            }
        }
    }
}
