pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic

// Intermediate rotations and taps stay on the device. Only the completed panel goes to the host.
Item {
    id: puzzle
    required property var panel
    required property double seed
    required property bool mine
    required property bool motion
    signal solved(var tiles)
    signal feedback(string name)
    readonly property int mode: panel[0] ?? 0
    readonly property bool crossing: mode===2
    readonly property bool memory: mode===3
    property bool radio: false
    readonly property bool vertical: mode===0 && (panel[1]===0 || panel[2]===3)
    readonly property bool lamps: mode===4
    readonly property bool scaleMode: mode===5
    readonly property bool square: mode===0 || memory || lamps
    readonly property var signs: ["◆","●","▲","■"]
    readonly property var tones: ["#ffd274","#76ecda","#ff9277","#c7abff"]
    readonly property int leftWeight: values.reduce((n,v,i)=>n+(v?0:panel[i+1]),0)
    readonly property int rightWeight: values.reduce((n,v,i)=>n+(v?panel[i+1]:0),0)
    property bool completed: false
    property int flash: -1
    readonly property bool helper: radio && !mine
    readonly property string prompt: radio ? (helper ? qsTranslate("EchoBoard","Say the numbers and symbols") :
        qsTranslate("ArcadeInfo","Radio code")) : [
        qsTranslate("EchoBoard","Rotate the cables to connect both ends"),
        qsTranslate("EchoBoard","Match the signal peaks"),
        qsTranslate("EchoBoard","Avoid the red zones"),
        qsTranslate("EchoBoard","Repeat the flashes"),
        qsTranslate("EchoBoard","Light all lamps. Each switch flips its neighbors too."),
        qsTranslate("EchoBoard","Balance both sides")
    ][mode]
    property var values: []
    readonly property int step: values.indexOf(-1)
    readonly property real gridTop: scaleMode ? Math.max(137,height*.55) : memory ? 99 : lamps ? 66 : 51
    readonly property real edge: Math.min(width-(mode===0?54:20),height-gridTop-10,300)
    Component.onCompleted: {
        const tiles=[]
        for(let i=0;i<4;i++)
            tiles.push(crossing || memory ? -1 : lamps || scaleMode ? 0 : (panel[i+1]+1+((seed>>>(3*i))&7)%3)%4)
        values=tiles
        if(memory && motion && !radio) replay()
    }
    function replay() {
        flash=0
        values=[-1,-1,-1,-1]
    }
    Timer {
        interval:580; repeat:true
        running:puzzle.flash>=0 && puzzle.visible && puzzle.motion
        onTriggered:puzzle.flash=puzzle.flash===3 ? -1 : puzzle.flash+1
    }
    onMotionChanged: if(!motion) flash=-1
    function lit(i) {
        // A switch affects every lamp except its diagonal opposite.
        let on=true
        for(let j=0;j<4;j++)
            if(i+j!==3 && values[j]!==panel[j+1]) on=!on
        return on
    }
    function select(i) {
        if(!mine || completed || flash>=0) return
        const tiles=values.slice()
        if(memory) {
            if(!radio && i!==panel[step+1]) {
                feedback("game-trap")
                if(motion) replay()
                else values=[-1,-1,-1,-1]
                return
            }
            tiles[step]=i
        } else if(lamps || scaleMode) {
            tiles[i]=1-tiles[i]
        } else if(crossing) {
            const v=Math.floor(i/4)
            i%=4
            tiles.fill(-1,i+1)
            tiles[i]=v
        } else tiles[i]=(tiles[i]+1)%4
        values=tiles
        completed=radio ? step<0 : scaleMode ? leftWeight===rightWeight : crossing ? step<0 : tiles.every((v,k)=>v===panel[k+1])
        feedback(completed && !radio ? "piece-core" : "game-choose")
        if(completed) finish.start()
    }
    Timer {
        id: finish
        interval: puzzle.motion ? 420 : 1
        onTriggered: {
            if(puzzle.mine) puzzle.solved(puzzle.values)
            if(puzzle.radio) { puzzle.completed=false; puzzle.values=[-1,-1,-1,-1] }
        }
    }
    Text {
        id: instruction
        objectName:"echoInstruction"
        width:parent.width; height:puzzle.lamps?56:40
        text:puzzle.prompt; color:"#ffde95"; font.bold:true; font.pixelSize:17
        horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
        fontSizeMode:Text.Fit; minimumPixelSize:11; wrapMode:Text.Wrap
    }

    Row {
        visible:puzzle.memory
        anchors.horizontalCenter:parent.horizontalCenter; y:44; spacing:6
        Repeater {
            model:puzzle.memory ? 4 : 0
            Rectangle {
                id: slot
                required property int index
                readonly property bool hit:puzzle.values[index]>=0
                readonly property bool revealed:puzzle.radio || hit || !puzzle.motion || index===puzzle.flash
                readonly property int symbol:puzzle.radio && hit ? puzzle.values[index] : puzzle.panel[index+1]
                readonly property bool known:revealed && symbol>=0
                readonly property bool next:puzzle.mine && index===puzzle.step && puzzle.flash<0
                objectName:"echoSymbol_"+index
                scale:hit ? 1 : .96
                Behavior on scale { NumberAnimation { duration:puzzle.motion?140:0; easing.type:Easing.OutCubic } }
                width:puzzle.helper ? Math.min(87,(puzzle.width-24)/4) : Math.min(44,(puzzle.width-76)/4)
                height:puzzle.helper ? width*1.38 : Theme.touchTarget
                radius:10
                color:hit && !puzzle.radio?"#225447":next?"#314854":known?"#1d3943":"#132329"
                border.color:next?"#ffe597":known?puzzle.tones[symbol]:"#47717a"
                border.width:next?2:1
                Accessible.role:Accessible.StaticText
                Accessible.name:(index+1)+(known?" · "+puzzle.signs[symbol]:"")
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    y:slot.known && puzzle.helper ? 4 : (parent.height-height)/2
                    visible:puzzle.radio && (puzzle.helper || !slot.known)
                    text:String(slot.index+1); font.bold:true; font.pixelSize:17
                    color:slot.known ? "#d4e4e6" : slot.next ? "#ffe597" : "#84a4b7"
                    Accessible.ignored:true
                }
                Text {
                    anchors.centerIn:parent; anchors.verticalCenterOffset:puzzle.helper ? 10 : 0
                    font.pixelSize:puzzle.helper ? parent.width*.6 : 21; font.bold:true
                    text:slot.known?puzzle.signs[slot.symbol]:(puzzle.radio ? "" : "·")
                    color:slot.known?puzzle.tones[slot.symbol]:"#84a4b7"
                    Accessible.ignored:true
                }
            }
        }
        Button {
            id:repeatKey
            objectName:"echoRepeat"
            width:Theme.touchTarget; height:width
            enabled:puzzle.mine && puzzle.flash<0 && !puzzle.completed && (!puzzle.radio || puzzle.step>0)
            visible:puzzle.radio ? puzzle.mine : puzzle.motion
            Accessible.name:puzzle.radio ? qsTranslate("Studio","Undo") :
                puzzle.prompt+" · "+puzzle.panel.slice(1).map(i=>i+1).join(" ")
            onClicked: {
                if (!puzzle.radio) { puzzle.replay(); return }
                const tiles=puzzle.values.slice()
                tiles[puzzle.step-1]=-1
                puzzle.values=tiles
                puzzle.feedback("game-choose")
            }
            background:ArcadeKey { control:repeatKey }
            contentItem:Text {
                text:puzzle.radio?"↶":"↻"; font.pixelSize:22; color:parent.enabled?"#ffe592":"#829eaa"
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
            }
        }
    }

    Item {
        id: scaleFrame
        anchors.horizontalCenter:parent.horizontalCenter
        visible:puzzle.scaleMode
        width:panelArea.width; y:44; height:puzzle.gridTop-54
        readonly property real pivot:height*.24
        readonly property real arm:width*.275
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter
            y:scaleFrame.pivot; width:6; height:parent.height-y-8
            radius:3; color:"#557984"
        }
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter
            y:parent.height-11; height:6; width:parent.width*.16; radius:3; color:"#81a6ab"
        }
        Rectangle {
            id:beam
            width:scaleFrame.arm*2+4; anchors.horizontalCenter:parent.horizontalCenter
            y:scaleFrame.pivot-2; height:4; radius:2
            color:puzzle.completed?"#8bffcc":"#ffc875"
            rotation:Math.max(-8,Math.min(8,(puzzle.rightWeight-puzzle.leftWeight)*1.5))
            Behavior on rotation { NumberAnimation { duration:puzzle.motion?210:0 } }
            Rectangle {
                anchors.centerIn:parent; width:16; height:16; radius:8
                border.width:4; border.color:parent.color; color:"#14282c"
            }
        }
        Repeater {
            model:puzzle.scaleMode?2:0
            Item {
                id: pan
                required property int index
                readonly property int side:index?1:-1
                readonly property color ink:index?"#91eaff":"#ffdc90"
                width:scaleFrame.width*.39; height:scaleFrame.height*.58
                x:(scaleFrame.width-width)/2+side*scaleFrame.arm*Math.cos(beam.rotation*Math.PI/180)
                y:scaleFrame.pivot+side*scaleFrame.arm*Math.sin(beam.rotation*Math.PI/180)
                Repeater {
                    model:2
                    Rectangle {
                        required property int index
                        x:pan.width/2-1; y:0; width:2
                        height:Math.hypot(pan.height-6,pan.width*.45); color:pan.ink
                        transformOrigin:Item.Top
                        rotation:(index?1:-1)*Math.atan2(pan.width*.45,pan.height-6)*180/Math.PI
                    }
                }
                Rectangle {
                    anchors.bottom:parent.bottom; width:pan.width; height:8; radius:4; color:pan.ink
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    anchors.bottom:parent.bottom; anchors.bottomMargin:9
                    text:pan.index?puzzle.rightWeight:puzzle.leftWeight
                    color:pan.ink; font.pixelSize:Math.min(28,pan.height*.4); font.bold:true
                }
            }
        }
    }
    Item {
        id: panelArea
        visible:!puzzle.helper
        width:Math.max(1,puzzle.scaleMode?Math.min(puzzle.width-20,300):puzzle.edge)
        height:Math.max(1,puzzle.scaleMode?Math.min(144,puzzle.height-puzzle.gridTop-10):puzzle.edge)
        anchors.horizontalCenter:parent.horizontalCenter
        y:puzzle.gridTop+Math.max(0,(puzzle.height-puzzle.gridTop-height-10)/2)
        Rectangle {
            anchors.fill:parent; anchors.margins:-7
            radius:16; color:"#0e2029"; border.color:finish.running?(puzzle.radio?"#ffe597":"#78ffba"):"#41606a"
        }
        Grid {
            anchors.fill:parent
            columns:puzzle.square?2:4
            Repeater {
                model:puzzle.helper || puzzle.values.length!==4 ? 0 : puzzle.crossing?16:4
                Button {
                    id: cell
                    required property int index
                    readonly property int col:puzzle.crossing ? index%4 : index
                    readonly property int row:Math.floor(index/4)
                    readonly property int value:puzzle.values[col]??0
                    readonly property int target:puzzle.panel[col+1]??0
                    readonly property bool blocked:puzzle.crossing && row%2!==target%2
                    readonly property bool correct:puzzle.memory || puzzle.scaleMode ? puzzle.completed && !puzzle.radio : puzzle.lamps ? puzzle.lit(index) :
                        puzzle.crossing ? value===row : value===target
                    readonly property bool flashing:puzzle.memory && puzzle.flash>=0 && puzzle.panel[puzzle.flash+1]===index
                    readonly property bool reachable:puzzle.crossing && col<=puzzle.step && !blocked &&
                        (col===0 || Math.abs(puzzle.values[col-1]-row)<=1)
                    readonly property bool next:reachable && col===puzzle.step
                    objectName:"echoTile_"+index
                    width:panelArea.width/(puzzle.square?2:4)
                    height:panelArea.height/(puzzle.square?2:puzzle.crossing?4:1)
                    enabled:puzzle.mine && !puzzle.completed && puzzle.flash<0 && (!puzzle.crossing || reachable)
                    padding:0
                    Accessible.checked:correct
                    Accessible.name:puzzle.prompt+" · "+(col+1)+" · "+
                        (puzzle.crossing ? (row+1)+(blocked?" ×":"") : puzzle.memory ? puzzle.signs[index] :
                         puzzle.lamps ? (correct?"☀":"○") : puzzle.scaleMode ? target+(value?" ←":" →")+" · "+puzzle.leftWeight+" / "+puzzle.rightWeight :
                         (value+1)+(puzzle.mode===1?" → "+(target+1):""))+(correct?" ✓":"")
                    onClicked:puzzle.select(index)
                    background: Rectangle {
                        anchors.fill:parent; anchors.margins:2; radius:9
                        Rectangle {
                            id:cellTint
                            anchors.fill:parent; anchors.margins:2; radius:8
                            visible:puzzle.memory && !cell.flashing
                            readonly property color tint:puzzle.tones[cell.index] || "transparent"
                            gradient:Gradient {
                                GradientStop { position:0; color:Qt.alpha(cellTint.tint,cell.down?.1:.24) }
                                GradientStop { position:1; color:Qt.alpha(cellTint.tint,cell.down?.32:.025) }
                            }
                        }
                        color:cell.flashing?puzzle.tones[cell.index]:puzzle.lamps && cell.correct?"#ffe08c":
                              cell.blocked?"#542e34":cell.correct?"#235446":cell.down?"#385868":"#1c3641"
                        border.color:cell.visualFocus?"white":cell.next?"#ffdb84":cell.correct?"#88f6c6":"#34515b"
                        border.width:cell.next||cell.visualFocus?2:1
                        Rectangle {
                            visible:puzzle.scaleMode
                            anchors.bottom:parent.bottom; anchors.bottomMargin:5
                            height:4; width:parent.width*.36; radius:2
                            color:cell.value?"#91eaff":"#ffdc90"
                            x:cell.value?parent.width-width-5:5
                            Behavior on x { NumberAnimation {duration:puzzle.motion?150:0} }
                        }
                    }
                    contentItem: Item {
                        Text {
                            anchors.centerIn:parent
                            scale:cell.down?.86:cell.flashing?1.18:1
                            Behavior on scale { NumberAnimation { duration:puzzle.motion?(cell.down?45:140):0; easing.type:Easing.OutCubic } }
                            visible:puzzle.memory || puzzle.lamps || puzzle.scaleMode
                            horizontalAlignment:Text.AlignHCenter
                            font.pixelSize:Math.min(puzzle.scaleMode?26:44,cell.width*.47,cell.height*.32); font.bold:true
                            text:puzzle.memory?puzzle.signs[cell.index] || "":
                                 puzzle.lamps?(cell.correct?"☀":"○"):cell.target+"\n"+(cell.value?"←":"→")
                            color:puzzle.memory?(cell.flashing?"#192f38":puzzle.tones[cell.index] || "white"):
                                  puzzle.lamps?(cell.correct?"#76501f":"#71919d"):cell.value?"#91eaff":"#ffdc90"
                        }
                        Item {
                            visible:puzzle.mode===0
                            anchors.fill:parent
                            rotation:cell.value*90
                            Behavior on rotation { RotationAnimation { direction:RotationAnimation.Clockwise; duration:puzzle.motion?150:0 } }
                            readonly property color wire:cell.correct?"#8bffcc":"#ffcb71"
                            Rectangle {
                                width:parent.width*.14; height:parent.height*.5; color:parent.wire
                                anchors.horizontalCenter:parent.horizontalCenter
                            }
                            Rectangle {
                                height:parent.height*.14; width:parent.width*.5; color:parent.wire
                                anchors.verticalCenter:parent.verticalCenter;anchors.right:parent.right
                            }
                            Rectangle {
                                width:parent.width*.37; height:width; radius:width/2; anchors.centerIn:parent
                                color:"#102634"; border.width:3; border.color:parent.wire
                                Text { anchors.centerIn:parent; text:cell.correct?"✓":"↻"; color:"#e4f9fa"; font.pixelSize:parent.width*.6 }
                            }
                        }
                        Item {
                            visible:puzzle.mode===1
                            anchors.fill:parent; anchors.margins:6
                            Rectangle {
                                width:parent.width*.56; radius:5
                                anchors.horizontalCenter:parent.horizontalCenter; anchors.bottom:parent.bottom
                                height:parent.height*(cell.value+1)/4
                                color:cell.correct?"#85efb6":"#5599b2"
                                Behavior on height { NumberAnimation { duration:puzzle.motion?130:0 } }
                            }
                            Rectangle {
                                y:(3-cell.target)*parent.height/4; width:parent.width; height:4; radius:2
                                color:cell.correct?"#caffc9":"#ffce67"
                            }
                            Text {
                                anchors.centerIn:parent; font.pixelSize:18; font.bold:true
                                text:cell.correct?"✓":cell.value<cell.target?"↑":"↻"
                                color:"white";style:Text.Outline;styleColor:"#184253"
                            }
                        }
                        Text {
                            visible:puzzle.crossing
                            anchors.centerIn:parent; font.bold:true; font.pixelSize:cell.width*.5
                            text:cell.blocked?"×":cell.correct?"●":cell.next?"→":cell.reachable?"↶":"·"
                            color:cell.blocked?"#ff8b79":cell.correct?"#89ffd9":cell.reachable?"#ffdf84":"#668892"
                        }
                    }
                }
            }
        }
        // Connect selected cells in screen space so the path survives a resize.
        Repeater {
            model:puzzle.crossing ? 3 : 0
            Rectangle {
                required property int index
                readonly property int fromRow:puzzle.values[index] ?? -1
                readonly property int toRow:puzzle.values[index+1] ?? -1
                readonly property real side:panelArea.width/4
                visible:fromRow>=0 && toRow>=0
                x:(index+.5)*side
                y:(fromRow+.5)*side-height/2
                width:side*Math.hypot(1,toRow-fromRow)
                height:3; radius:1.5; color:"#89ffd9"
                transformOrigin:Item.Left
                rotation:Math.atan(toRow-fromRow)*180/Math.PI
            }
        }
        Repeater {
            model:puzzle.mode===0?2:0
            Rectangle {
                id: terminal
                required property int index
                x:puzzle.vertical ? panelArea.width*(puzzle.panel[1]===0?.25:.75)-width/2 : index===0?-21:panelArea.width-3
                y:puzzle.vertical ? (index===0?-14:panelArea.height-10) : panelArea.height*(puzzle.panel[1]===2?.25:.75)-height/2
                width:24; height:24; radius:12; color:index===0?"#ffe086":"#8cffe1"
                Text { text:terminal.index===0?"ϟ":"⌂"; anchors.centerIn:parent; color:"#152630"; font.bold:true; font.pixelSize:17 }
            }
        }
    }
}
