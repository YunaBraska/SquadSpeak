pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info

ArcadeBoard {
    id: root
    readonly property bool drawing: game.game==="draw"
    readonly property bool author: d.author===seat
    readonly property bool guess: d.phase===1 && !author && !d.correct && (drawing||d.turn===seat)
    property var pending: []
    property int last: -1
    property int lastGuess: 0
    readonly property int guessedCount: (d.attempts||[]).reduce((a,b)=>a+b,0)
    onGuessedCountChanged: if(guessedCount>lastGuess) {
        lastGuess=guessedCount
        cue(d.effect==="correct"?"piece-core":d.effect==="letter"?"game-move":"game-trap")
        response.restart()
    }
    function addPoint(x,y,start) {
        if ((d.strokes?.length||0)+pending.length>=380 || pending.length>30) return
        const value=Math.round(Math.max(0,Math.min(1,x/paper.width))*400)+500*Math.round(Math.max(0,Math.min(1,y/paper.height))*260)+1
        if(start || Math.hypot((last%500)-(value%500),Math.floor(last/500)-Math.floor(value/500))>4) {
            pending=pending.concat([start?-value:value]); last=value; paper.requestPaint()
        }
    }
    Timer {
        interval: 85; repeat: true; running: root.visible && root.pending.length>0 && root.d.phase===1
        onTriggered: { root.play({op:"ink",points:root.pending.slice(0,12)}); root.pending=root.pending.slice(12) }
    }
    onDChanged: {
        if(d.phase!==1) pending=[]
        if(visible) paper.requestPaint()
    }
    Rectangle {
        anchors.fill: parent; radius: 16
        gradient: Gradient {
            GradientStop { position: 0; color: "#29233d" }
            GradientStop { position: 1; color: "#171426" }
        }
        border.color: "#514263"
    }
    ColumnLayout {
        anchors.fill: parent; anchors.margins: Math.min(14,root.width*.03); spacing: 6
        RowLayout {
            Text { text: (root.d.round||1)+"/"+(root.d.total||1); color: "#decaf6"; font.bold: true }
            Label {
                text: Info.teamName(root.game.id,root.game.sides?.[root.seat]||0)+"   ★ "+(root.game.players?.[root.seat]?.score||0)
                color: Info.color(root.game.sides?.[root.seat]); Layout.fillWidth: true; elide: Text.ElideRight; font.bold: true
            }
            Text { text: root.d.phase===1 ? "★ "+root.d.value+"    ◷ "+Info.clock(root.d.seconds) : ""; color: "#ffda8b"; font.bold: true }
        }
        RowLayout {
            Repeater {
                model: root.drawing && root.author ? 1 : 2
                RowLayout {
                    id: role
                    required property int index
                    readonly property int who: (index ? (root.drawing ? root.seat : root.d.turn) : root.d.author)??0
                    readonly property bool activeRole: root.d.phase===0 ? index===0 :
                        root.d.phase===1 && (root.drawing ? (index===0 || !root.d.correct) : index===1)
                    Layout.fillWidth: true; spacing: 4
                    ArcadeAvatar {
                        pane: root.pane; seat: role.who; Layout.preferredWidth: 34; Layout.preferredHeight: 34
                        Rectangle {
                            anchors.fill: parent; anchors.margins: -2
                            visible: role.activeRole; radius: width/2; color: "transparent"
                            border.color: "#ffdb8d"; border.width: 2
                        }
                    }
                    Label {
                        Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                        color: Info.playerColor(role.who); font.bold: true
                        text: (role.index ? "?  " : "✎  ")+(root.game.players?.[role.who]?.name||"")
                        Accessible.name: role.activeRole ? Info.turnLabel(root.game.players,root.seat,role.who) : text
                    }
                }
            }
        }
        Label {
            objectName: "partyInstruction"
            Layout.fillWidth: true; visible: root.d.phase===1 && root.drawing && (root.author || !!root.d.correct)
            color: "#ffdb8d"; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            textFormat: Text.PlainText; maximumLineCount: 2; elide: Text.ElideRight
            text: root.author ? "✎  "+root.d.mask : "✓"
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: "#514564"; visible: root.d.phase===1
            Rectangle {
                objectName: "partyTimeFill"
                height: 6; radius: 3; color: root.d.seconds<10?"#ff8b79":"#80e2b9"
                width: root.game.duration ? parent.width*(root.d.seconds||0)/root.game.duration : 0
                Behavior on width { NumberAnimation { duration: Theme.reducedMotion ? 0 : 260 } }
            }
        }
        Text {
            visible: root.d.phase!==0 && !(root.author && root.drawing && root.d.phase===1); text: (root.d.mask||"").replace(/_/g,"▢"); color: "#fff2cc"; font.letterSpacing: 1; font.pixelSize: 23; font.bold: true
            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
        }
        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true; radius: 14; color: "#302944"
            border.color: "#635479"
            ArcadeLandscape { scene: root.game.game; match: root.game.id || "" }
            clip: true
            Canvas {
                id: paper; objectName: "drawingPaper"
                width: Math.min(parent.width,parent.height*400/260); height: width*260/400
                anchors.centerIn: parent
                visible: root.drawing && root.d.phase!==0
                onPaint: {
                    const c=getContext("2d"); c.reset(); c.scale(width/400,height/260)
                    c.fillStyle="#fff7e2"; c.fillRect(0,0,400,260)
                    c.fillStyle="#dbcdb4"
                    for(let x=10;x<400;x+=16) for(let y=10;y<260;y+=16) c.fillRect(x,y,1.3,1.3)
                    c.strokeStyle="#243658";c.lineWidth=4;c.lineCap="round";c.lineJoin="round";c.beginPath()
                    for(const v of (root.d.strokes||[]).concat(root.pending)) {
                        const n=Math.abs(v)-1, x=n%500,y=Math.floor(n/500)
                        if(v<0) c.moveTo(x,y); else c.lineTo(x,y)
                    }
                    c.stroke()
                }
                MouseArea {
                    anchors.fill: parent; enabled: root.author && root.d.phase===1
                    onPressed: mouse=>root.addPoint(mouse.x,mouse.y,true)
                    onPositionChanged: mouse=>{ if(pressed)root.addPoint(mouse.x,mouse.y,false) }
                }
            }
            Column {
                anchors.centerIn: parent; visible: !root.drawing && root.d.phase!==0
                Image { anchors.horizontalCenter: parent.horizontalCenter; source: Info.art(root.d.phase===2?13:12); height: Math.max(0,Math.min(190,parent.parent.height-60)); width: height*1.35; fillMode: Image.PreserveAspectFit }
                Text { text: "♥".repeat(Math.max(0,6-(root.d.mistakes||0))); color: "#ffa477"; anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 22 }
                Text { text: root.d.guessed||""; color: "white"; anchors.horizontalCenter: parent.horizontalCenter; font.letterSpacing: 0 }
            }
            Column {
                width: parent.width*.87; anchors.centerIn: parent; spacing: 9; visible: root.d.phase===0
                Text {
                    visible: root.author; width: parent.width; horizontalAlignment: Text.AlignHCenter
                    color: "white"; font.pixelSize: 17; font.bold: true; style: Text.Outline; styleColor: "#191729"
                    text: qsTr("Choose the secret word"); wrapMode: Text.Wrap
                }
                Row {
                    visible: !root.author; anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                    Accessible.role: Accessible.StaticText
                    Accessible.name: Info.turnLabel(root.game.players,root.seat,root.d.author)
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: Math.min(64,paper.width*.22); height: width*1.35; radius: 8
                            rotation: (index-1)*7; y: index===1 ? 0 : 7
                            color: "#302944"; border.color: Info.color(index); border.width: 2
                            Text { anchors.centerIn: parent; text: "?"; color: Info.color(parent.index); font.bold: true; font.pixelSize: 24 }
                        }
                    }
                }
                Repeater {
                    model: root.d.choices||[]
                    Button {
                        id: choice
                        required property int index; required property string modelData
                        objectName: "secret_"+index; text: modelData; width: parent.width
                        height: Math.max(27,Math.min(54,(parent.parent.height-65)/3))
                        background: Rectangle { radius: 11; border.color: Info.color(choice.index); color: choice.hovered || choice.activeFocus ? "#604677" : "#ef272138" }
                        contentItem: Label { text: choice.text; font.bold: true; color: Info.color(choice.index)
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.pixelSize: 16; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10 }
                        onClicked: root.play({op:"select",index:index})
                    }
                }
            }
            ArcadeAvatar {
                visible: root.drawing && root.d.mark>=0 && response.running
                pane: root.pane; seat: Math.max(0,root.d.mark??0)
                anchors.centerIn: parent; anchors.horizontalCenterOffset: -42
                width: 40; height: width
            }
            Text {
                anchors.centerIn: parent; font.pixelSize: 38; font.bold: true; color: root.d.effect==="miss"?"#ec7054":"#1ba483"
                text: root.d.effect==="miss"?"×":"✓"; opacity: 0
                NumberAnimation on opacity { id: response; running: false; from: 1; to: 0; duration: 720 }
            }
        }
        RowLayout {
            visible: root.guess
            TextField {
                id: answer
                objectName: "partyAnswer"
                Accessible.name: placeholderText
                Layout.fillWidth: true; maximumLength: 48; placeholderText: root.drawing ? qsTr("Guess the drawing") : qsTr("Letter or word")
                function send() { if (text.trim()) {root.play({op:"guess",text:text.trim()});text=""} }
                onAccepted: send()
            }
            ActionButton { text: "✓"; Accessible.name: answer.placeholderText; primary: true; enabled: !!answer.text.trim(); onClicked: answer.send() }
        }
        RowLayout {
            visible: root.drawing && root.author && root.d.phase===1
            Label { text: (root.d.strokes?.length||0)+"/380"; color: "#ddccea"; Layout.fillWidth: true }
            ActionButton { text: qsTr("Clear"); onClicked: {root.pending=[];root.play({op:"clear"})} }
        }
    }
}
