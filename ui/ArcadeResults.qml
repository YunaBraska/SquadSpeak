pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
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
    readonly property bool showTeams: teams && pane.game.teams>1
    readonly property int seat: pane.localSeat
    readonly property real uiScale: Math.min(1.65,Math.max(1,width/640))
    readonly property real identityWidth: Math.min(230*uiScale,Math.max(88,width*(columns.length>=5 ? (showTeams ? .42 : .37) : .46)))
    readonly property real columnWidth: (width-identityWidth)/Math.max(1,columns.length)
    // Measure the full translated headings, including after a language change.
    FontMetrics { id: smallest; font.bold:true; font.pixelSize:9 }
    readonly property var shortNames: definitions.map(c=>{
        const fits=smallest.advanceWidth(c.label)<=columnWidth-2
        if(c.compact && (columnWidth<58 || !fits))return c.compact
        return fits ? "" : smallest.elidedText(c.label,Qt.ElideRight,Math.max(0,columnWidth-2))
    })
    component MetricIcon: Glyph {
        required property string mark
        visible:mark.startsWith("arcade-") || mark==="hammer"
        symbol:visible ? mark : ""
        Accessible.ignored:true
    }
    // Each column has one rule. Ties share the star unless every value is equal.
    readonly property var leaders: definitions.map((column,i)=>{
        if (!column.direction || rows.length<2) return null
        let low=rows[0].stats[i], high=low
        for(let j=1;j<rows.length;++j) {
            const value=rows[j].stats[i]
            low=Math.min(low,value)
            high=Math.max(high,value)
        }
        return low===high ? null : column.direction>0 ? high : low
    })
    readonly property var places: {
        const ranks=[]
        for (let i=0;i<rows.length;++i) {
            const tied=i>0 && pane.game.game!=="loot" && rows[i].won===rows[i-1].won &&
                rows[i].player.score===rows[i-1].player.score
            ranks.push(rows[i].teamPlace || (tied ? ranks[i-1] : i+1))
        }
        return ranks
    }
    readonly property int mine: rows.findIndex(row=>row.pos===seat)
    readonly property int rowHeight: Math.max(showTeams ? Math.max(48,Math.round(34*uiScale)) : 40,Math.min(64*uiScale,Math.floor(resultsScroll.height/Math.max(1,rows.length))))
    implicitHeight: header.height+44*uiScale*rows.length
    Layout.minimumHeight: rows.length ? header.height+48 : 0
    Item {
        id: header
        visible: podium.rows.length>0
        width: parent.width; height: key.visible ? 44 : podium.width<440 ? 36 : 30*podium.uiScale
        Button {
            id: personalRank
            objectName:"arcadePersonalRank"
            width:podium.identityWidth-(key.visible ? 36 : 0); height:parent.height
            readonly property bool jump: podium.mine>=0 && resultsScroll.contentHeight>resultsScroll.height
            readonly property real rowTop:podium.mine*podium.rowHeight
            readonly property string name:jump ? podium.rows[podium.mine].player.name : ""
            flat:true; enabled:jump
            padding:0; leftPadding:8; rightPadding:4
            text:jump ? "#"+podium.places[podium.mine]+"  "+name : "#"
            Accessible.name:text
            background:Rectangle { color:personalRank.down ? Qt.alpha(podium.palette.highlight,.14) : "transparent"
                border.width:personalRank.visualFocus ? 2 : 0; border.color:podium.palette.highlight; radius:Theme.controlRadius }
            contentItem:Label {
                text:personalRank.text; textFormat:Text.PlainText
                elide:Text.ElideRight; rightPadding:arrow.width+4
                color:personalRank.jump ? podium.palette.highlight : podium.palette.placeholderText
                font.bold:true; verticalAlignment:Text.AlignVCenter
                Text {
                    id:arrow
                    anchors.right:parent.right; anchors.verticalCenter:parent.verticalCenter
                    text:!personalRank.jump ? "" : personalRank.rowTop<resultsScroll.contentY ? "↑" :
                         personalRank.rowTop+podium.rowHeight>resultsScroll.contentY+resultsScroll.height ? "↓" : ""
                    color:podium.palette.highlight; font.bold:true; Accessible.ignored:true
                }
            }
            // A translated heading or a resize can reflow the table after the jump.
            property bool following:false
            readonly property real destination: {
                const y=rowTop-Math.floor(resultsScroll.height/(2*podium.rowHeight))*podium.rowHeight
                return Math.max(0,Math.min(resultsScroll.contentHeight-resultsScroll.height,y))
            }
            onClicked: {
                resultsScroll.cancelFlick()
                following=true
                follow.stop()
                follow.to=destination
                if(Theme.reducedMotion) resultsScroll.contentY=destination
                else follow.start()
            }
            onDestinationChanged: if(following) Qt.callLater(alignRank)
            function alignRank() {
                if(!following)return
                follow.stop()
                resultsScroll.contentY=destination
            }
            function releaseRank() {
                following=false
                follow.stop()
            }
            NumberAnimation { id:follow; target:resultsScroll; property:"contentY"; duration:240; easing.type:Easing.OutCubic }
        }
        // A single target covers the whole heading strip, even for six narrow columns.
        Button {
            id:key
            objectName:"arcadeMetricKey"
            x:personalRank.width; width:parent.width-x; height:parent.height
            visible:podium.shortNames.some(s=>!!s)
            Accessible.name:qsTranslate("EchoBoard","Help")+" · "+podium.columns.join(", ")
            onClicked:legend.open()
            onVisibleChanged:if(!visible)legend.close()
            background:Rectangle {
                color:key.down || legend.visible ? Qt.alpha(podium.palette.highlight,.14) : "transparent"
                border.width:key.visualFocus ? 2 : 0; border.color:podium.palette.highlight; radius:Theme.controlRadius
            }
            contentItem:Item {
                Glyph { x:6; anchors.verticalCenter:parent.verticalCenter; symbol:"info"; color:podium.palette.highlight; Accessible.ignored:true }
            }
            Popup {
                id:legend
                objectName:"arcadeMetricLegend"
                y:Math.min(key.height,podium.height-height-2)
                width:Math.min(podium.width-12,246); x:key.width-width-6
                // Consume dismissal so a tap over Play again cannot send an invitation.
                margins:6; padding:10; focus:true; modal:true; dim:false
                closePolicy:Popup.CloseOnEscape | Popup.CloseOnPressOutside
                background:Rectangle { color:podium.palette.window; border.color:podium.palette.mid; radius:Theme.controlRadius }
                contentItem:Column {
                    Repeater {
                        model:podium.columns
                        Item {
                            id:line
                            required property int index
                            required property string modelData
                            readonly property string mark:podium.shortNames[index]||""
                            visible:!!mark
                            width:parent.width; height:Math.max(34,caption.implicitHeight+8)
                            MetricIcon { id:sign; mark:line.mark; x:15; anchors.verticalCenter:parent.verticalCenter; color:podium.palette.highlight }
                            Label {
                                width:48; anchors.verticalCenter:parent.verticalCenter
                                horizontalAlignment:Text.AlignHCenter; color:podium.palette.highlight
                                text:sign.visible ? "" : line.mark
                                font.bold:true; font.pixelSize:12; fontSizeMode:Text.Fit; minimumPixelSize:9
                                Accessible.ignored:true
                            }
                            Label {
                                id:caption
                                objectName:"arcadeExplanation_"+line.index
                                x:56; width:parent.width-x; anchors.verticalCenter:parent.verticalCenter
                                text:line.modelData; color:podium.palette.windowText; wrapMode:Text.Wrap
                            }
                        }
                    }
                }
            }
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
                    readonly property string compact: podium.shortNames[index] || ""
                    MetricIcon {
                        id: metricIcon
                        objectName: "arcadeMetricIcon_"+heading.index
                        mark: heading.compact
                        anchors.centerIn: parent
                        color: podium.palette.placeholderText
                    }
                    Label {
                        anchors.fill: parent; anchors.margins: 1
                        visible: !metricIcon.visible
                        text: heading.compact || heading.modelData
                        color: podium.palette.placeholderText; font.bold:true
                        font.pixelSize: Theme.fontSize(Math.round(12*podium.uiScale))
                        fontSizeMode: Text.Fit; minimumPixelSize: smallest.font.pixelSize
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        Accessible.name: heading.modelData
                    }
                    Accessible.name: heading.modelData
                }
            }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: podium.palette.mid; opacity: .42 }
    }
    Flickable {
        id: resultsScroll
        anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        objectName: podium.visible ? "arcadeResultsTable" : ""
        clip: true
        contentWidth: width
        contentHeight: table.height
        onMovementStarted: personalRank.releaseRank()
        ScrollBar.vertical: ScrollBar {
            onPressedChanged: if(pressed) personalRank.releaseRank()
        }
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
                    height: podium.rowHeight
                    // One transition clock for the entire table. Never delay updates to the scores.
                    readonly property real arrived: Math.max(0,Math.min(1,(podium.reveal-.32-.045*Math.min(index,5))/.45))
                    opacity: arrived
                    transform: Translate { y: 12*(1-entry.arrived) }
                    readonly property bool isWinner: modelData.won
                    readonly property int place: podium.places[index] ?? index+1
                    Rectangle {
                        visible:entry.index===podium.mine
                        anchors.fill:parent; color:Qt.alpha(podium.showTeams ? Info.color(entry.modelData.player.team) : podium.palette.highlight,.13)
                    }
                    Rectangle {
                        visible: podium.showTeams
                        width: 4; height: parent.height*.5; anchors.verticalCenter: parent.verticalCenter
                        color: Info.color(entry.modelData.player.team); radius: width/2
                    }
                    Item {
                        width: podium.identityWidth; height: parent.height
                        Label {
                            id: rank
                            objectName: "arcadeRank_"+entry.modelData.pos
                            readonly property bool trophy: entry.isWinner && !podium.teams
                            x: 5; width: 19*podium.uiScale; height: parent.height
                            text: trophy ? "" : entry.place
                            font.pixelSize: Theme.fontSize(Math.round(13*podium.uiScale))
                            font.bold: entry.isWinner
                            color: entry.isWinner ? podium.palette.windowText : podium.palette.placeholderText
                            Glyph {
                                visible: rank.trophy; symbol: "trophy"
                                anchors.centerIn: parent; width: parent.width; height: width
                                color: "#ffda77"
                                description: qsTranslate("GamePane","Victory")
                            }
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        }
                        ArcadeAvatar {
                            id: rankAvatar
                            pane: podium.pane; seat: entry.modelData.pos; x: rank.x+rank.width+2; width: Math.min(parent.height-10,podium.identityWidth<154 ? 26 : 40*podium.uiScale); height: width
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        ArcadeIdentity {
                            readonly property bool completed: podium.echo && podium.pane.game.data.missionSeat===entry.modelData.pos
                            x: rankAvatar.x+rankAvatar.width+5; width: Math.max(0,parent.width-x-3); height: parent.height
                            result: true; seat: entry.modelData.pos; match: podium.pane.game.id
                            name: entry.modelData.player.name; mine: entry.modelData.pos===podium.seat
                            winner: entry.isWinner; team: podium.showTeams ? entry.modelData.player.team : -1
                            mission: completed ? Info.echoMission(podium.pane.game.data.mission)+" +2" : ""
                            nameSize: podium.width<440 ? 12 : Math.round(14*podium.uiScale)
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
                                readonly property bool best: podium.leaders[index]===modelData
                                Label {
                                    objectName: "arcadeStat_"+entry.modelData.pos+"_"+parent.index
                                    anchors.fill: parent
                                    // Reserve the same space for every number in an awarded column.
                                    leftPadding: podium.leaders[stat.index]===null ? 0 : award.implicitWidth+1
                                    text: parent.modelData; color: parent.best ? podium.palette.highlight : podium.palette.windowText
                                    font.bold: parent.best || parent.direction===1 && entry.isWinner
                                    font.pixelSize: Theme.fontSize(Math.round(14*podium.uiScale))
                                    fontSizeMode: Text.Fit; minimumPixelSize: 9
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    Accessible.name: podium.columns[parent.index]+" "+parent.modelData
                                    Accessible.description: parent.best ? "★" : ""
                                    Text {
                                        id: award
                                        objectName: "arcadeStar"
                                        visible: stat.best
                                        text: "★"; color: "#ffd16b"
                                        font.pixelSize: parent.width<50 ? 10 : 13
                                        Accessible.ignored: true
                                        x: Math.max(0,(parent.width+parent.leftPadding-parent.paintedWidth)/2-width-1)
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: podium.palette.mid; opacity: .3; visible: entry.index+1<podium.rows.length }
                }
            }
        }
    }
}
