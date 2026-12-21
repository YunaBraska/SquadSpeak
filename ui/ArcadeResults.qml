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
    readonly property int seat: pane.localSeat
    readonly property real uiScale: Math.min(1.65,Math.max(1,width/640))
    readonly property real identityWidth: Math.min(210*uiScale,Math.max(88,width*(columns.length>=5 ? .37 : .45)))
    readonly property real columnWidth: (width-identityWidth)/Math.max(1,columns.length)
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
            ranks.push(tied ? ranks[i-1] : i+1)
        }
        return ranks
    }
    readonly property int mine: rows.findIndex(row=>row.pos===seat)
    readonly property int rowHeight: Math.max(40,Math.min(64*uiScale,Math.floor(resultsScroll.height/Math.max(1,rows.length))))
    implicitHeight: header.height+44*uiScale*rows.length
    Item {
        id: header
        visible: podium.rows.length>0
        width: parent.width; height: podium.width<440 ? 36 : 30*podium.uiScale
        Button {
            id: personalRank
            objectName:"arcadePersonalRank"
            width:podium.identityWidth; height:parent.height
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
            onClicked:{
                resultsScroll.cancelFlick()
                follow.stop()
                const y=rowTop-Math.floor(resultsScroll.height/(2*podium.rowHeight))*podium.rowHeight
                follow.to=Math.max(0,Math.min(resultsScroll.contentHeight-resultsScroll.height,y))
                if(Theme.reducedMotion) resultsScroll.contentY=follow.to
                else follow.start()
            }
            NumberAnimation { id:follow; target:resultsScroll; property:"contentY"; duration:240; easing.type:Easing.OutCubic }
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
                        color: podium.palette.placeholderText; font.bold: true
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
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: podium.palette.mid; opacity: .42 }
    }
    Flickable {
        id: resultsScroll
        anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        objectName: podium.visible ? "arcadeResultsTable" : ""
        clip: true
        contentWidth: width
        contentHeight: table.height
        onDraggingChanged: if(dragging) follow.stop()
        onHeightChanged: follow.stop()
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
                    height: podium.rowHeight
                    // One transition clock for the entire table. Never delay updates to the scores.
                    readonly property real arrived: Math.max(0,Math.min(1,(podium.reveal-.32-.045*Math.min(index,5))/.45))
                    opacity: arrived
                    transform: Translate { y: 12*(1-entry.arrived) }
                    readonly property bool isWinner: modelData.won
                    readonly property int place: podium.places[index] ?? index+1
                    Rectangle {
                        visible:entry.index===podium.mine
                        anchors.fill:parent; color:Qt.alpha(podium.palette.highlight,.095)
                    }
                    Rectangle {
                        visible: podium.teams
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
                            color: entry.modelData.pos===podium.seat ? podium.palette.highlight : podium.palette.windowText; font.bold: entry.isWinner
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
                                readonly property bool best: podium.leaders[index]===modelData
                                Label {
                                    objectName: "arcadeStat_"+entry.modelData.pos+"_"+parent.index
                                    anchors.fill: parent
                                    leftPadding: width<50 ? 4 : 0
                                    text: parent.modelData; color: parent.best ? podium.palette.highlight : podium.palette.windowText
                                    font.bold: parent.best || parent.direction===1 && entry.isWinner
                                    font.pixelSize: Theme.fontSize(Math.round(14*podium.uiScale))
                                    fontSizeMode: Text.Fit; minimumPixelSize: 9
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    Accessible.name: podium.columns[parent.index]+" "+parent.modelData
                                    Accessible.description: parent.best ? "★" : ""
                                    Text {
                                        objectName: "arcadeStar"
                                        visible: stat.best
                                        text: "★"; color: "#ffd16b"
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
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: podium.palette.mid; opacity: .3; visible: entry.index+1<podium.rows.length }
                }
            }
        }
    }
}
