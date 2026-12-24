pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

Popup {
    id: root
    objectName: "arcadePicker"
    required property var available
    required property var rules
    required property string language
    readonly property var choices: available.filter(id => !!rules[id]?.board)
        .sort((a,b) => rules[a].order-rules[b].order)
    property bool needsVoice:false
    signal joinRequested()
    signal selected(var config)
    function invite(id) {
        const config=rules[id]
        selected({game:id, capacity:config.capacity, teams:config.teams, language:root.language})
        close()
    }
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(650,parent.width-18)
    height: Math.min(parent.height-24, (needsVoice ? join.implicitHeight : cards.implicitHeight)+header.implicitHeight+padding*2+8)
    modal: true
    focus: true
    onOpened: {
        scroll.cancelFlick()
        scroll.contentY=0
        if(needsVoice) join.forceActiveFocus()
        else games.itemAt(0)?.forceActiveFocus()
    }
    padding: 14
    background: Rectangle { color: Theme.surface; border.color: Theme.border; radius: Theme.panelRadius }
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            id: header
            Label {
                id: title
                objectName: "arcadeTitle"
                text: qsTranslate("ArcadeInfo", "Arcade")
                color: Theme.text; font.bold: true; font.pixelSize: Theme.fontSize(22)
                Layout.fillWidth: true
                TapHandler {
                    id: knock
                    property int count: 0
                    onTapped: {
                        if (++count < 3) return
                        count = 0
                        visit.index = (visit.index + 1) % visit.guests.length
                        visit.restart()
                        glitter.restart()
                    }
                }
                NumberAnimation {
                    id: visit
                    readonly property var guests: ["ember-dragon","moon-owl","octopus-pilot"]
                    property int index: -1
                    property real progress: 0
                    target: visit; property: "progress"; from: 0; to: 1; duration: 2300
                }
                onVisibleChanged: if (!visible) { knock.count = 0; visit.stop() }
                Loader {
                    x: title.contentWidth + 18; anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: width
                    active: visit.running
                    sourceComponent: VoiceAvatar {
                        objectName: "arcadeVisitor"
                        avatar: visit.guests[visit.index]; framed: false; Accessible.ignored: true
                        animationTime: visit.progress * visit.duration
                        rotation: animated ? 12 * Math.sin(visit.progress * Math.PI * 4) : 0
                        opacity: animated ? Math.min(1,(1-visit.progress)*8) : 1
                    }
                    ArcadeBurst { id: glitter; anchors.centerIn: parent; width: 86; height: width }
                }
            }
            ActionButton {
                text: qsTranslate("Channels","Close"); iconOnly:true; glyph:"close"; flat:true
                implicitHeight:Theme.touchTarget; implicitWidth:Theme.touchTarget
                onClicked:root.close()
            }
        }
        ActionButton {
            id:join
            objectName:"joinToPlay"
            visible:root.needsVoice
            primary:true
            Layout.fillWidth:true
            text:qsTranslate("Channels","Join")
            glyph:"headphones"
            onClicked:root.joinRequested()
        }
        Flickable {
            id: scroll
            visible:!root.needsVoice
            objectName: "arcadeShelf"
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentHeight: cards.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {
                policy: scroll.contentHeight>scroll.height+1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }
            Grid {
                id: cards
                width: scroll.width - 8; spacing: 8; columns: width < 470 ? 2 : 3
                readonly property int lines: Math.max(1,Math.ceil(root.choices.length/columns))
                readonly property real room: root.parent.height-24-2*root.padding-header.implicitHeight-8
                // Compact the gaps before introducing a scroll. If scrolling
                // is unavoidable, leave enough room for two-line game names.
                rowSpacing: room<lines*88+(lines-1)*spacing ? 3 : spacing
                readonly property int fit: Math.floor((room-(lines-1)*rowSpacing)/lines)
                readonly property int cardHeight: fit<72 ? 88 : Math.min(118,fit)
                Repeater {
                    id: games
                    model: root.choices
                    Button {
                        id: option
                        required property int index
                        required property string modelData
                        objectName: "pick_"+modelData
                        width: (cards.width-(cards.columns-1)*cards.spacing)/cards.columns; height: cards.cardHeight
                        padding: 3; text: Info.title(modelData)
                        readonly property var config: root.rules[modelData]
                        readonly property var seats: config.sizes
                        readonly property string count: (seats[seats.length-1]-seats[0]+1!==seats.length && seats.length<=4) ? seats.join("·") : seats[0]+"–"+seats[seats.length-1]
                        readonly property bool teams:config.teams>1 && config.teams<config.capacity
                        readonly property bool flexible:modelData==="forest" || modelData==="neon" || config.modes.includes("baton")
                        readonly property string format: modelData==="funken" ? "star" : config.teams===1 ? "arcade-rescue" :
                                                         teams || flexible ? "flag" : "arcade-loops"
                        readonly property string clock: config.seconds>0 ? Info.clock(config.seconds) : "∞"
                        Accessible.description: count+" · "+clock
                        onVisualFocusChanged: if(visualFocus) {
                            if(y<scroll.contentY)scroll.contentY=y
                            else if(y+height>scroll.contentY+scroll.height)scroll.contentY=y+height-scroll.height
                        }
                        Keys.onPressed: event=>{
                            const col=index%cards.columns
                            let next=index
                            switch(event.key) {
                            case Qt.Key_Left: if(col>0)--next; break
                            case Qt.Key_Right: if(col<cards.columns-1)++next; break
                            case Qt.Key_Up: next-=cards.columns; break
                            case Qt.Key_Down: next+=cards.columns; break
                            case Qt.Key_Home: next=0; break
                            case Qt.Key_End: next=games.count-1; break
                            case Qt.Key_Return:
                            case Qt.Key_Enter:
                                event.accepted=true
                                if(!event.isAutoRepeat)click()
                                return
                            default: return
                            }
                            event.accepted=true
                            if(next!==index)games.itemAt(next)?.forceActiveFocus(Qt.TabFocusReason)
                        }
                        onClicked: root.invite(modelData)
                        background: Rectangle {
                            color: option.down ? Theme.raised : Theme.surface
                            radius: Theme.panelRadius
                            border.width: 2
                            border.color: option.down || option.visualFocus ? Theme.accent : option.hovered ? Theme.border : "transparent"
                        }
                        contentItem: ColumnLayout {
                            spacing: 2
                            ArcadeBanner {
                                gameId: option.modelData; Layout.fillWidth: true; Layout.fillHeight: true
                                Rectangle {
                                    anchors.left: parent.left; anchors.bottom: parent.bottom
                                    width: Math.min(parent.width,metadata.width+16)
                                    height: 20; color: "#e4111529"
                                    topRightRadius: width<parent.width ? Theme.controlRadius : 0
                                    Row {
                                        id: metadata
                                        objectName: "arcadeFormat_"+option.modelData
                                        anchors.centerIn: parent; spacing: option.width<145 ? 2 : 4
                                        Glyph { symbol: "person"; width: 13; height: 13; color: "#ffffff"; description: option.count }
                                        Text { text:option.count; color:"white"; font.pixelSize:11; font.bold:true }
                                        Glyph { symbol:option.format; width:13; height:13; color:"#88efdd" }
                                        Glyph { visible:option.flexible; symbol:"arcade-loops"; width:13; height:13; color:"#88efdd" }
                                        Text { text:option.clock; color:"#ffdf98"; font.pixelSize:11; font.bold:true }
                                        Glyph { visible:option.modelData==="word" || option.modelData==="draw"; symbol:"arcade-clockwise"; width:13; height:13; color:"#ffdf98" }
                                    }
                                }
                            }
                            Label {
                                text: option.text; font.bold: true; color: Theme.text
                                Layout.fillWidth: true; Layout.bottomMargin: 3
                                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                                maximumLineCount: 2; elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
