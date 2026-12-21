pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property real speakerTop: paperFrame.y + paperFrame.parent.y
    readonly property bool drawing: game.game==="draw"
    readonly property string mask: d.mask||""
    readonly property string maskKey: drawing ? mask : pane.network.wordGuessKey(mask)
    readonly property bool author: d.author===seat
    readonly property bool awaitingPicker: d.phase===0 && !author
    readonly property bool relay: game.mode==="relay"
    readonly property bool flip: game.mode==="flip"
    readonly property bool guess: d.phase===1 && !author && !d.correct && ((drawing && !relay)||d.turn===seat||!!d.helper)
    onGuessChanged: if(!guess && answer)answer.clear()
    readonly property var sketch: pane.network.arcadeRules.draw
    readonly property int limit: relay ? sketch.relayLimit : sketch.strokeLimit
    readonly property bool effectRunning: response.running || awards.running
    property var oldScores: []
    readonly property var points: (game.players||[]).map(p=>p.score||0)
    property var recipients: []
    onPointsChanged: {
        const gains=[]
        for(let i=0;i<points.length;++i) {
            // The sketcher's assist is already shown beside their portrait.
            if(points[i]>oldScores[i] && i!==d.author)
                gains.push({seat:i, gain:points[i]-oldScores[i]})
        }
        oldScores=points
        if(gains.length){
            // Adjacent snapshots may each contain one correct guess. Preserve the earlier
            // winners until this round's short celebration ends.
            recipients=awards.running && awardRound===d.round
                ? recipients.filter(a=>!gains.some(b=>a.seat===b.seat)).concat(gains) : gains
            awardRound=d.round
            awards.restart()
            if(!Theme.reducedMotion && (!drawing || !relay))credit.launch()
            cue("piece-core")
        }
    }
    property int awardRound:-1
    readonly property bool creditVisible: awardRound===d.round && recipients.length>0 &&
        (awards.running || d.phase===2)
    Timer {id:awards;interval:2100}
    Grid {
        id: winners
        parent: root.drawing ? payouts.contentItem : root
        columns:Math.max(1,root.recipients.length)
        visible:root.creditVisible
        x:root.drawing ? 0 : (root.width-width)/2
        y:root.drawing ? (payouts.height-height)/2 : paperFrame.parent.y+paperFrame.y+paperFrame.height-height-8
        z:30;spacing:2
        Repeater {
            model:winners.visible?root.recipients:[]
            Rectangle {
                id: award
                required property var modelData
                readonly property color side:Info.color(root.game.sides?.[modelData.seat]??modelData.seat)
                radius:height/2;color:"#ef1e2939";border.color:side;border.width:2
                width:root.drawing ? Math.min(185,Math.max(71,(payouts.width-4)/winners.columns-2)) : Math.min(230,(root.width-32)/winners.columns-2)
                height:width>=153?43:29
                ArcadeAvatar{pane:root.pane;seat:award.modelData?.seat ?? 0;width:parent.height-6;height:width;x:3;y:3}
                Text{leftPadding:48;rightPadding:66;anchors.fill:parent;verticalAlignment:Text.AlignVCenter
                    visible:parent.width>=153;text:root.game.players?.[award.modelData?.seat ?? 0]?.name||""
                    textFormat:Text.PlainText;elide:Text.ElideRight;color:"white";font.bold:true}
                Text {
                    objectName:"partyGain_"+award.modelData.seat
                    width:parent.width-parent.height-4; rightPadding:7
                    anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                    horizontalAlignment:Text.AlignRight;fontSizeMode:Text.HorizontalFit
                    color:"#ffdc76";font.bold:true;font.pixelSize:14;minimumPixelSize:9
                    text:"+"+award.modelData.gain+(parent.width>=99?" ★":"")
                    Accessible.name:(root.game.players?.[award.modelData.seat]?.name||"")+" "+text
                }
                ArcadeBurst {
                    anchors.centerIn:parent;width:Math.min(105,parent.width);height:width
                    Component.onCompleted: if(root.recipients.length===1)restart()
                }
            }
        }
    }
    SceneMotion.Handoff {
        id: credit
        readonly property var sketcher: roles.itemAt(0)
        from:root.drawing ? payouts.mapToItem(root,payouts.width/2,payouts.height/2) :
             resultMark.mapToItem(root,15,15)
        to:root.drawing && sketcher ? sketcher.mapToItem(root,sketcher.height/2,sketcher.height/2) :
           winners.mapToItem(root,winners.width/2,winners.height/2)
        width:25;height:25;z:31
        Text {anchors.centerIn:parent;text:"★";font.pixelSize:25;color:"#ffd878";style:Text.Outline;styleColor:"#654222"}
    }
    SceneMotion.Handoff {
        id: feather
        objectName:"wordTurnFeather"
        width:25; height:25; z:32; duration:620; lift:18
        readonly property int recipient: root.d.phase!==1 ? -1 : ((root.drawing ? root.d.author : root.d.turn)??-1)
        readonly property var target: roles.itemAt(root.drawing ? 0 : 1)
        from:root.drawing ? paperFrame.mapToItem(root,paperFrame.width*.5,paperFrame.height*.2)
                          : owl.mapToItem(root,owl.width*.6,owl.height*.67)
        to:target?target.mapToItem(root,target.height/2,target.height/2):from
        onRecipientChanged: if(recipient>=0 && root.visible && (root.drawing || owl.visible) && target) launch()
        SceneCanvas {
            anchors.fill:parent
            rotation: Theme.reducedMotion ? 0 : -12+32*feather.progress+14*Math.sin(feather.progress*Math.PI*3)
            onPaint:{
                const c=getContext("2d");c.reset()
                c.fillStyle="#ffdda5"; c.strokeStyle="#81492a";c.lineWidth=1.5
                c.beginPath();c.moveTo(5,20);c.quadraticCurveTo(3,6,23,2)
                c.lineTo(20,11);c.lineTo(14,13);c.lineTo(18,14)
                c.quadraticCurveTo(14,21,5,20);c.fill();c.stroke()
                c.beginPath();c.moveTo(1,24);c.lineTo(18,7);c.stroke()
            }
        }
    }
    property bool previewFrame: false
    readonly property bool canPreview: visible && flip && !!d.other?.length && (!author || d.phase===2)
    onCanPreviewChanged: if (!canPreview) previewFrame=false
    Timer {
        interval: 510; repeat:true
        running: root.canPreview && !Theme.reducedMotion
        onTriggered: root.previewFrame=!root.previewFrame
        onRunningChanged: if(!running) root.previewFrame=false
    }
    property var pending: []
    property int submitted: 0
    property bool clearing: false
    property int acknowledged: 0
    property int last: -1
    property int lastGuess: -1
    property string lastLetters: ""
    property string feedbackMark: ""
    property string feedbackKind: ""
    property int feedbackSeat: -1
    readonly property int guessedCount: (d.attempts||[]).reduce((a,b)=>a+b,0)
    onGuessedCountChanged: {
        const before=lastGuess
        lastGuess=guessedCount
        if (before<0 || guessedCount<=before) {
            lastLetters=d.guessed||""
            return
        }
        const letters=d.guessed||""
        const added=letters!==lastLetters ? letters.trim().split(" ").pop() : ""
        lastLetters=letters
        feedbackKind=d.effect||""
        feedbackSeat=d.mark??-1
        feedbackMark=added || (feedbackKind==="correct" || feedbackKind==="relay" ? "✓" : "×")
        cue(feedbackKind==="correct"?"piece-core":feedbackKind==="letter"?"game-move":"game-trap")
        response.restart()
    }
    function addPoint(x,y,start) {
        if(clearing) return
        if ((d.strokes?.length||0)+pending.length>=limit) return
        const value=paper.samplePoint(x,y,start ? 0 : last)
        if(value) {
            if(start)cue("game-ink",true)
            pending=pending.concat([value]); last=Math.abs(value)
        }
    }
    Timer {
        interval: 85; repeat: true; running: root.visible && root.pending.length>root.submitted && root.d.phase===1
        onTriggered: {
            const batch=root.pending.slice(root.submitted,root.submitted+root.sketch.strokeBatch)
            if (batch.length && root.play({op:"ink",points:batch})) root.submitted+=batch.length
        }
    }
    Component.onCompleted: {
        lastGuess=guessedCount
        lastLetters=d.guessed||""
    }
    onDChanged: {
        if (d.phase===0) {
            lastLetters=""
            awards.stop()
            recipients=[]
        }
        if(!drawing)return
        const count=d.strokes?.length||0
        if(d.phase!==1 || !author || game.error) {
            pending=[]; submitted=0; clearing=false; last=-1
        } else if(clearing) {
            if(!count) clearing=false
        } else if(submitted && count>acknowledged) {
            const confirmed=Math.min(submitted,count-acknowledged)
            pending=pending.slice(confirmed)
            submitted-=confirmed
        }
        acknowledged=count
    }
    Rectangle {
        anchors.fill: parent; z:-2
        gradient: Gradient {
            GradientStop { position: 0; color: "#29233d" }
            GradientStop { position: 1; color: "#171426" }
        }
    }
    ArcadeLandscape { scene:root.game.game; match:root.game.id || ""; z:-1 }
    // Keep names and scores legible over the moving corner decorations.
    Rectangle {
        width:parent.width; height:paperFrame.y+boardLayout.y
        color:"#cf1d1930"
    }
    ColumnLayout {
        id:boardLayout
        anchors.fill: parent; anchors.margins: Math.min(14,root.width*.03); spacing: 6
        RowLayout {
            Text { text: (root.d.round||1)+"/"+(root.d.total||1); color: "#decaf6"; font.bold: true }
            Label {
                objectName:"partyTeam"
                text:Info.teamName(root.game.id,root.game.sides?.[root.seat]||0)
                color:Info.color(root.game.sides?.[root.seat]); Layout.minimumWidth:0; elide:Text.ElideRight; font.bold:true
            }
            ArcadeToken.Counter {
                objectName:"partyScore"; mark:"classic"
                text:root.game.players?.[root.seat]?.score||0
                color:Info.color(root.game.sides?.[root.seat])
                Accessible.name:qsTranslate("ArcadePane","Points")+" "+text
            }
            Item { Layout.fillWidth:true }
            ActionButton { hints:false
                objectName: "previewSketchFrame"
                visible: root.canPreview && Theme.reducedMotion
                text: root.previewFrame ? "▨ 2/2" : "▧ 1/2"
                Accessible.name: Info.variantName("flip") + " " + text
                onClicked: root.previewFrame=!root.previewFrame
            }
            Text {
                objectName:"guessReward"
                visible:root.d.phase===1; font.bold:true
                text:"+"+(root.d.value||0); color:"#ffda8b"
                Accessible.name:qsTranslate("ArcadePane","Points")+" "+text
            }
            ArcadeToken.Counter {
                objectName:"roundClock"; mark:"control"
                visible:root.d.phase===1
                text:Info.clock(root.d.seconds||0); color:"#ffda8b"
                Accessible.name:qsTranslate("ArcadePane","Time per round")+" "+text
            }
        }
        RowLayout {
            objectName:"partyFocus"
            visible:!root.awaitingPicker
            readonly property int activeSeat: (root.d.phase===0 ? root.d.author : root.d.turn) ?? -1
            Layout.fillWidth:true
            Layout.preferredHeight:Math.max(42,Math.min(64,root.height*.09))
            Layout.maximumHeight: Layout.preferredHeight
            Repeater {
                id: roles
                model: root.awaitingPicker ? 0
                    : root.drawing && (root.creditVisible || (root.author && !root.relay)) ? 1 : 2
                RowLayout {
                    id: role
                    required property int index
                    readonly property int who: (index ? (root.drawing && !root.relay ? root.seat : root.d.turn) : root.d.author)??0
                    readonly property bool activeRole: root.d.phase===0 ? index===0 :
                        root.d.phase===1 && (root.drawing ? (index===0 || !root.d.correct) : index===1)
                    Layout.fillWidth: true; spacing: 6
                    ArcadeAvatar {
                        pane: root.pane; seat: role.who; turnMarker:role.activeRole; showGain:root.drawing && role.index===0
                        Layout.preferredWidth: Math.min(59,Math.max(34,root.height*.08)); Layout.preferredHeight:Layout.preferredWidth
                        Rectangle {
                            objectName:"drawingPen_"+role.who
                            visible:root.drawing && !role.index && root.d.phase!==2
                            anchors.right:parent.right; anchors.bottom:parent.bottom; anchors.margins:-3
                            width:20; height:width; radius:10; color:"#ffde94"; z:5
                            Glyph { anchors.centerIn:parent; symbol:"arcade-relay"; width:16; height:16; color:"#362042" }
                        }
                    }
                    Glyph {
                        visible:!role.index && !root.drawing; symbol:"arcade-relay"; color:role.activeRole ? "#fff0c4" : "#b8aac9"
                        width:16; height:16
                    }
                    Label {
                        Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                        color: role.activeRole ? "#fff0c4" : "#b8aac9"; font.bold: role.activeRole
                        text: (role.index ? "?  " : "")+(root.game.players?.[role.who]?.name||"")
                        Accessible.name: role.activeRole ? Info.turnLabel(root.game.players,root.seat,role.who) : text
                    }
                }
            }
            // The score strip takes the place of the second portrait. The
            // drawing stays at the same size even as correct guesses arrive.
            Flickable {
                id:payouts
                objectName:"sketchAwards"
                visible:root.drawing && root.creditVisible
                Layout.preferredWidth:root.width*.57;Layout.fillHeight:true
                contentWidth:winners.width;contentHeight:height
                clip:true;boundsBehavior:Flickable.StopAtBounds
                onContentWidthChanged:if(visible)contentX=Math.max(0,contentWidth-width)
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
        Row {
            id:hint
            visible:root.drawing && root.d.phase===1 && !root.author
            Layout.alignment:Qt.AlignHCenter
            readonly property var letters:visible ? Array.from(root.d.mask||"") : []
            readonly property real cell:Math.min(24,(root.width-32)/Math.max(1,letters.length))
            Repeater {
                model:hint.letters.length
                Text {
                    required property int index
                    readonly property string letter:hint.letters[index]||""
                    property bool concealed:false
                    onLetterChanged:{
                        if(concealed && letter && letter!=="_")reveal.restart()
                        concealed=letter==="_"
                    }
                    Timer { id:reveal; interval:950 }
                    width:hint.cell; height:28; horizontalAlignment:Text.AlignHCenter
                    text:concealed?"▢":letter; textFormat:Text.PlainText
                    color:reveal.running ? "#7affe4" : "#fff2cc"
                    font.underline:reveal.running; font.pixelSize:Math.min(23,width); font.bold:true
                    scale:reveal.running && !Theme.reducedMotion ? 1.15 : 1
                    Behavior on scale { NumberAnimation { duration:145 } }
                }
            }
        }
        Rectangle {
            id: paperFrame
            objectName:"partySurface"
            Layout.fillWidth: true; Layout.fillHeight: true
            color: root.drawing ? "#302944" : "transparent"
            clip: true
            SceneCanvas {
                anchors.fill:parent
                onWidthChanged:requestPaint()
                onHeightChanged:requestPaint()
                onPaint: {
                    const c=getContext("2d")
                    if(root.drawing)Scenery.desk(c,width,height,paper.width,paper.height)
                    else Scenery.library(c,width,height)
                }
            }
            SketchPaper {
                id: paper; objectName: "drawingPaper"
                width: Math.min(parent.width,parent.height*400/260); height: width*260/400
                anchors.centerIn: parent
                visible: root.drawing && root.d.phase!==0
                points: root.previewFrame ? (root.d.other||[]) : (root.d.strokes||[]).concat(root.pending)
                Rectangle {
                    visible:root.author && root.d.phase===1
                    width:parent.width*(1-Math.min(1,paper.points.length/root.limit));height:3
                    anchors.bottom:parent.bottom;color:width>parent.width*.15 ? "#317685" : "#b14e36"
                }
                Rectangle {
                    objectName:"sketchSolution"
                    anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:4
                    visible:root.d.phase===2
                    width:Math.min(answerText.implicitWidth+24,parent.width-8);height:Math.min(40,parent.height*.3)
                    radius:7;color:"#eb242339"
                    opacity: visible && (Theme.reducedMotion || !inkHold.running) ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration:Theme.reducedMotion?0:180 } }
                    onVisibleChanged:if(visible)inkHold.restart()
                    Timer {id:inkHold;interval:340}
                    Text {
                        id:answerText;anchors.fill:parent;anchors.margins:4
                        text:(root.d.mask||"")+(root.d.caption ? " → "+root.d.caption : "")
                        color:"#fff2cc";font.pixelSize:22;font.bold:true
                        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                        fontSizeMode:Text.Fit;minimumPixelSize:10;elide:Text.ElideRight;textFormat:Text.PlainText
                    }
                }
                // Follow the last continuous mark without repainting the entire page.
                SceneMotion.Trace {
                    id: underline
                    readonly property bool reveal: root.d.phase===2 && !root.previewFrame
                    readonly property int count: paper.points.length
                    function position(i) {
                        const v=Math.abs(paper.points[i]||1)-1
                        return Qt.point(v%500*paper.width/400,Math.floor(v/500)*paper.height/260)
                    }
                    to:position(count-1)
                    from:{
                        let i=count-1
                        while(i>0 && i>count-5 && paper.points[i]>0) --i
                        return position(i)
                    }
                    ink:"#d2913c";duration:640
                    onRevealChanged:if(reveal && count>=2)launch()
                    onCountChanged:if(count && nib.visible)inkFade.restart()
                }
                // The public pen tip follows the newest ink, never the artist's
                // pointer before the stroke. Don't redraw the paper while fading.
                Glyph {
                    id:nib
                    symbol:"pen"; color:"#a75426";width:21;height:21
                    visible:root.drawing && !root.author && root.d.phase===1 && underline.count>0
                    opacity:0
                    x:underline.to.x-width*.125
                    y:underline.to.y-height*.875
                    NumberAnimation {
                        id:inkFade;target:nib;property:"opacity"
                        from:1;to:0;duration:630;easing.type:Easing.InCubic
                    }
                }
                MouseArea {
                    anchors.fill: parent; enabled: root.author && root.d.phase===1
                    onPressed: mouse=>root.addPoint(mouse.x,mouse.y,true)
                    onPositionChanged: mouse=>{ if(pressed)root.addPoint(mouse.x,mouse.y,false) }
                }
            }
            // The owl from the profile atlas reacts to confirmed guesses. It uses
            // the same clock as the players and leaves compact boards to the letters.
            VoiceAvatar {
                id: owl
                objectName: "wordOwl"
                avatar: "moon-owl"; framed: false; Accessible.ignored: true
                animated: visible && root.pane.animatedAvatars
                animationTime: animated ? root.pane.animationTime : 0
                width: Math.min(166, parent.width*.43, Math.max(0,wordGlyphs.y-26)); height: width
                visible: wordGlyphs.visible && width>=56
                anchors.horizontalCenter: parent.horizontalCenter
                sleeping: resultMark.visible && resultMark.kind==="miss"
                readonly property real lift: animated && resultMark.visible ? Math.sin(Math.PI*resultMark.opacity) : 0
                y: (wordGlyphs.y-height)*.67-(sleeping ? -3 : 12)*lift
                rotation: (sleeping ? -13 : 7)*lift+(feather.running ? 14*Math.sin(Math.PI*feather.progress) : 0)
                transformOrigin: Item.Bottom
                // The open book stays under the portrait as the owl tilts.
                SceneCanvas {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width*1.22; height: width*.23; y: parent.height-height*.64
                    onWidthChanged: requestPaint()
                    onPaint: {
                        if (width<1 || height<1) return
                        const c=getContext("2d"); c.reset(); c.scale(width/120,height/28)
                        c.lineJoin="round"
                        for (let side of [-1,1]) {
                            c.save(); c.translate(60,0); c.scale(side,1)
                            c.beginPath(); c.moveTo(0,7); c.quadraticCurveTo(22,-2,49,4)
                            c.lineTo(58,22); c.quadraticCurveTo(25,18,0,26); c.closePath()
                            c.fillStyle=side<0?"#ffe9ae":"#fff7da"; c.fill()
                            c.strokeStyle="#73462e"; c.lineWidth=2; c.stroke()
                            for (let line of [9,13,17]) {
                                c.beginPath(); c.moveTo(6,line); c.quadraticCurveTo(22,line-5,43,line-3)
                                c.strokeStyle="#d3a66c"; c.lineWidth=1; c.stroke()
                            }
                            c.restore()
                        }
                    }
                }
                ArcadeBurst {
                    anchors.fill: parent; anchors.margins: -parent.width*.33
                    visible: resultMark.visible && resultMark.kind==="correct"
                    progress: 1-resultMark.opacity
                    ink: "#c27b12"
                }
            }
            Flow {
                id: wordGlyphs
                objectName:"partyGlyphs"
                readonly property var letters:Array.from(root.mask)
                readonly property var keys:Array.from(root.maskKey)
                readonly property int letterCount:letters.length
                // Flow places cells on logical pixels. Fractional widths can send
                // only the final character to a second line at phone sizes.
                readonly property int glyphWidth:Math.max(14,Math.min(43,Math.floor(paperFrame.width*.90/Math.max(1,letterCount))))
                visible:!root.drawing && root.d.phase!==0
                width:Math.min(parent.width*.94,Math.max(glyphWidth,letterCount*glyphWidth))
                anchors.centerIn:parent
                anchors.verticalCenterOffset:parent.height>=260 ? parent.height*.115 : 0
                Repeater {
                    model:wordGlyphs.letterCount
                    Item {
                        id: letter
                        required property int index
                        readonly property string character: wordGlyphs.letters[index]||""
                        width:wordGlyphs.glyphWidth
                        height:Math.min(66,Math.max(29,wordGlyphs.glyphWidth*1.35))
                        // Lift the whole key from its seat in reading order.
                        // Leave the text legible even at the crest of the motion.
                        readonly property real bounce: {
                            if(!visible || !resultMark.visible || Theme.reducedMotion || character===" " || character==="_")return 0
                            if(resultMark.kind==="letter" && revealed)return Math.sin(Math.PI*(1-resultMark.opacity))
                            if(resultMark.kind!=="correct")return 0
                            const delay=.55*index/wordGlyphs.letterCount
                            return Math.sin(Math.PI*Math.min(1,Math.max(0,1-resultMark.opacity-delay)/.42))
                        }
                        transform:Translate {y:-letter.bounce*letter.height*.19}
                        Rectangle {
                            anchors.horizontalCenter:parent.horizontalCenter
                            width:Math.max(1,parent.width-3);height:parent.height*.32
                            radius:Math.min(5,width*.2)
                            y:parent.height-height+2+letter.bounce*parent.height*.19
                            color:"#693b3143";visible:letter.character!==" "
                        }
                        Rectangle {
                            anchors.fill:parent;anchors.margins:1;radius:Math.min(6,width*.2)
                            visible:letter.character!==" "
                            color:letter.character==="_" ? "#f8db9c" : "#fef6d7"
                            border.color:letter.character==="_" ? "#b37744" : "#448875"
                            border.width:1
                        }
                        readonly property bool revealed:resultMark.visible && (resultMark.kind==="letter" || resultMark.kind==="correct")
                            && wordGlyphs.keys[index]===root.feedbackMark
                        Rectangle {
                            anchors.fill:parent;anchors.margins:1;radius:6
                            color:"#69ffc155";visible:letter.revealed
                            opacity:resultMark.opacity
                        }
                        // Follow only one flight even if the answer contains
                        // the letter many times. All matching positions light up.
                        Loader {
                            active:letter.revealed && letter.index===wordGlyphs.keys.indexOf(root.feedbackMark)
                            sourceComponent:SceneMotion.Handoff {
                                objectName:"letterPath_"+letter.index
                                parent:paperFrame;z:6;duration:440;lift:10
                                from:Qt.point(resultMark.x+15,resultMark.y+15)
                                to:Qt.point(wordGlyphs.x+letter.x+letter.width/2,wordGlyphs.y+letter.y+letter.height/2)
                                width:26;height:width
                                Component.onCompleted:launch()
                                opacity:Theme.reducedMotion ? 0 : Math.min(1,(1-progress)*5)
                                Rectangle {
                                    anchors.fill:parent;radius:6;color:"#ffdb8d";border.color:"#aa7131"
                                    Text { anchors.centerIn:parent;font.bold:true;color:"#473125";text:letter.character }
                                }
                            }
                        }
                        Text {
                            anchors.centerIn:parent
                            objectName: "revealedLetter_"+letter.index
                            text:letter.character==="_" || letter.character===" " ? "" : letter.character
                            scale:1+.12*letter.bounce
                            font.bold:true;font.pixelSize:Math.min(39,wordGlyphs.glyphWidth*.91)
                            color:root.d.phase===2 ? "#396948" : "#423454"
                            textFormat:Text.PlainText
                        }
                        Rectangle {
                            anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom
                            width:parent.width*.73;height:2
                            visible:letter.character!==" "
                            color:letter.character==="_" ? "#ae9878" : "#568268"
                        }
                    }
                }
            }
            Column {
                visible:!root.drawing && root.d.phase!==0
                anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:12
                spacing:3
                opacity: winners.visible ? 0 : 1
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:"♥".repeat(Math.max(0,6-(root.d.mistakes||0)))+"♡".repeat(Math.min(6,root.d.mistakes||0))
                    color:"#a34a4e";font.pixelSize:Math.min(19,root.width*.044)
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:(root.d.guessed||"").split(" ").join(" · ")
                    color:"#665173";font.bold:true;font.pixelSize:15
                    textFormat:Text.PlainText
                }
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:(root.d.hints||[]).join(" · ");visible:text.length>0
                    color:"#65522e";font.pixelSize:14;textFormat:Text.PlainText
                }
            }
            // Only the chooser gets buttons. Everyone else sees the hand
            // beside its owner, using the same marker as the next turn.
            Loader {
                active: root.awaitingPicker
                anchors.fill: parent
                sourceComponent: Item {
                    property real spread:0
                    NumberAnimation on spread {
                        from:0;to:1;duration:Theme.reducedMotion ? 0 : 440
                        easing.type:Easing.OutCubic
                    }
                    ArcadeAvatar {
                        id: picker
                        objectName: "partyPicker"
                        pane: root.pane; seat:root.d.author??0; turnMarker:true
                        width: Math.min(118,parent.width*.32,parent.height*.46);height:width
                        anchors.horizontalCenter:parent.horizontalCenter
                        y:Math.max(4,parent.height*.46-height*.72)
                        Accessible.name: Info.turnLabel(root.game.players,root.seat,seat)
                    }
                    Repeater {
                        model: 3
                        CardFrame {
                            required property int index
                            width:picker.width*.43;height:width*1.28
                            x: (parent.width-width)/2+(index-1)*width*.86*parent.spread
                            y: picker.y+picker.height*.81+Math.abs(index-1)*height*.115*parent.spread
                            rotation:(index-1)*20*parent.spread
                            ink:"#534063"; lit:false; marked:false; down:false
                            z:index===1 ? 2 : 1
                            Glyph {
                                objectName:"partyCardMark_"+parent.index
                                anchors.centerIn:parent;symbol:"arcade-bounty";color:"#ffe1a0"
                                width:Math.max(10,parent.width*.5);height:width
                                Accessible.ignored:true
                            }
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter:parent.horizontalCenter
                        y: Math.min(parent.height-height,picker.y+picker.height*1.54)
                        width:Math.min(parent.width,playerName.implicitWidth+30); height:playerName.implicitHeight+10
                        radius:height/2;color:"#ec21192f"
                        Text {
                            id:playerName
                            anchors.centerIn:parent; width:parent.width-20
                            text:root.game.players?.[picker.seat]?.name||"";textFormat:Text.PlainText
                            horizontalAlignment: Text.AlignHCenter;elide:Text.ElideRight
                            color:"#ffedb5";font.bold:true;font.pixelSize:Math.min(21,Math.max(14,picker.width*.19))
                        }
                    }
                }
            }
            Column {
                id: choices
                readonly property bool cards: paperFrame.width>=580 && paperFrame.height>=235
                readonly property bool across: cards || paperFrame.height<218
                width: Math.min(across ? 700 : 458,parent.width*.94); anchors.centerIn: parent
                spacing: cards ? 16 : across ? 5 : 9
                visible: root.d.phase===0 && root.author
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                    color: root.drawing ? "#432940" : "#fff3c8"
                    font.pixelSize:choices.cards ? 22 : 17; font.bold:true
                    style:Text.Outline; styleColor:root.drawing ? "#ffedc8" : "#311b41"
                    text: qsTr("Choose the secret word"); wrapMode: Text.Wrap
                }
                Grid {
                    width: parent.width
                    columns: choices.across ? 3 : 1
                    spacing: choices.spacing
                    Repeater {
                        model: root.d.choices||[]
                        Button {
                            id: choice
                            required property int index; required property string modelData
                            objectName: "secret_"+index; text: modelData
                            width: choices.across ? (parent.width-2*parent.spacing)/3 : parent.width
                            height: choices.cards ? Math.min(width*1.14,paperFrame.height-70)
                                : choices.across ? Math.max(44,Math.min(54,paperFrame.height-41)) : 52
                            background: CardFrame {
                                id:face
                                ink:["#29365d","#393050","#154952"][choice.index]; rim:"#d6ac74"
                                lit:choice.hovered || choice.activeFocus; marked:false; down:choice.down
                                Repeater {
                                    model:choices.cards ? 2 : 0
                                    Text {
                                        required property int index
                                        text:"☆  ★  ☆"; color:"#f2c88a";Accessible.ignored:true
                                        font.pixelSize:Math.min(18,face.height*.09)
                                        anchors.horizontalCenter:face.horizontalCenter
                                        y:(index ? .78 : .22)*face.height-height/2
                                    }
                                }
                            }
                            contentItem: Label {
                                text:choice.text; textFormat:Text.PlainText
                                font.bold:true; color:"#fff1ca"; font.pixelSize:choices.cards ? 22 : 16
                                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                                fontSizeMode:Text.HorizontalFit; minimumPixelSize:10
                            }
                            onClicked: root.play({op:"select",index:index})
                        }
                    }
                }
            }
            Repeater {
                model:resultMark.visible && resultMark.kind==="miss" && !root.drawing && !Theme.reducedMotion ? 5 : 0
                Rectangle {
                    required property int index
                    width:index===0 ? 11 : 3+index; height:width; radius:width/2;color:"#af4635"
                    opacity:resultMark.opacity*.7
                    x:resultMark.x-14-Math.abs(Math.sin(index*3.86))*18
                    y:resultMark.y+15+Math.cos(index*3.86)*10+(Theme.reducedMotion ? 0 : (1-resultMark.opacity)*12)
                }
            }
            Row {
                id: resultMark
                objectName:"partyFeedback"
                readonly property string kind:root.feedbackKind
                readonly property int who:root.feedbackSeat
                anchors.top:parent.top;anchors.right:parent.right;anchors.margins:9
                spacing:5
                visible:opacity>0 && root.feedbackSeat>=0
                opacity:0;z:8
                ArcadeAvatar {
                    pane:root.pane;seat:Math.max(0,root.feedbackSeat)
                    width:30;height:width
                }
                Text {
                    anchors.verticalCenter:parent.verticalCenter
                    text:root.feedbackMark; font.bold:true;font.pixelSize:24
                    font.strikeout:root.feedbackKind==="miss" && text!=="×"
                    color:root.feedbackKind==="miss" ? "#bc4d43" : "#397953"
                    style:Text.Outline;styleColor:root.drawing ? "#fff1c8" : "#fff3d8"
                    textFormat:Text.PlainText
                }
                NumberAnimation { id:response;target:resultMark;property:"opacity";from:1;to:0
                    duration:1250;easing.type:Easing.InQuad }
            }
        }
        RowLayout {
            visible: root.guess; Layout.fillWidth:true
            Text {
                visible:!!root.d.helper
                text:root.game.players?.[root.d.turn]?.computer ? "★ → ⚡ ×1.5" : "★ →"
                color:"#ffdf9a"
            }
            EntryField {
                id: answer
                objectName: "partyAnswer"
                Accessible.name: placeholderText
                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.minimumHeight:44
                maximumLength: root.d.helper?18:48
                placeholderText: root.d.helper ? "★ → ?  ×1" : root.drawing ? qsTr("Guess the drawing") : qsTr("Letter or word")
                // Match the word alphabet, including combining marks and curly apostrophes.
                validator: RegularExpressionValidator { regularExpression: /\s*\p{L}[\p{L}\p{M} '’-]*/ }
                readonly property string upper: text.trim().toLocaleUpperCase(Qt.locale(root.game.language||"en")).replace(/’/g,"'")
                readonly property string canonical: root.drawing ? upper : root.pane.network.wordGuessKey(upper)
                readonly property bool repeated: !root.drawing && !root.d.helper && canonical.length>0
                    && (root.d.guessed||"").split(" ").includes(canonical)
                readonly property bool canSend: root.guess && acceptableInput && canonical.length>0 && canonical.length<=maximumLength
                    && !repeated && (!root.relay || !!root.d.strokes?.length)
                    && (!root.d.helper || (!canonical.includes(" ") && !root.maskKey.includes(canonical)
                                          && !canonical.includes(root.maskKey)))
                function send() {
                    if(canSend && root.play({op:root.d.helper?"hint":"guess",text:text.trim()}))clear()
                }
                onAccepted: send()
            }
            ActionButton {
                objectName:"partySubmit"
                Layout.minimumWidth:44; Layout.minimumHeight:44
                hints:false; primary:true
                text: answer.placeholderText
                iconOnly: true
                glyph: answer.repeated ? "arcade-counterclockwise" : root.relay && !root.d.strokes?.length ? "pen" : "send"
                enabled: answer.canSend
                onClicked: answer.send()
            }
        }
        RowLayout {
            visible: root.drawing && root.author && root.d.phase===1
            ActionButton { hints:false
                objectName: "swapSketchFrame"
                visible:root.flip
                text:"▧ ⇄ ▨"
                Accessible.name: Info.variantName("flip")
                enabled: !root.pending.length && !root.clearing
                onClicked: if(root.play({op:"frame"}))root.last=-1
            }
            Label { text: (root.d.strokes?.length||0)+"/"+root.limit; color: "#ddccea"; Layout.fillWidth: true }
            ActionButton { hints:false
                objectName:"clearDrawing"; text: qsTr("Clear")
                enabled: !root.clearing && (root.acknowledged>0 || root.pending.length>0)
                onClicked: {
                    root.clearing=!!(root.acknowledged || root.submitted)
                    if(!root.clearing || root.play({op:"clear"})) {
                        root.pending=[];root.submitted=0;root.last=-1
                    } else root.clearing=false
                }
            }
        }
    }
}
