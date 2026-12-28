pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ArcadeInfo.js" as Info
import "ArcadeScenery.js" as Scenery

ArcadeBoard {
    id: root
    readonly property real speakerTop: boardLayout.y + (split ? speakerSpace.y : paperFrame.y)
    readonly property bool drawing: game.game==="draw"
    readonly property string mask: d.mask||""
    readonly property string maskKey: drawing ? mask : pane.network.wordGuessKey(mask)
    readonly property bool author: d.author===seat
    readonly property bool awaitingPicker: d.phase===0 && !author
    // Keep the same paper and input alive when rotating or opening chat.
    // The pen tools need less width than the letter keyboard. A phone with
    // chat beside it still has room for a ~200 px sheet and a separate tool rail.
    readonly property bool split: lowLandscape && width>=(drawing ? 416 : 460) && d.phase!==0
    readonly property bool relay: game.mode==="relay"
    readonly property bool flip: game.mode==="flip"
    readonly property bool guess: d.phase===1 && !author && !d.correct && ((drawing && !relay)||d.turn===seat||!!d.helper)
    readonly property bool waitingForInk: relay && !d.strokes?.length
    // The reader is fixed for this round, even when the other team can steal.
    readonly property int reader: (d.round||0)-1
    readonly property bool cluePartner: game.mode==="hints" && d.phase===1 && seat!==reader
        && game.sides?.[seat]>=0 && game.sides[seat]===game.sides[reader]
    readonly property string clueLabel: Info.variantName("hints")+" → "+(game.players?.[reader]?.name||"")
    // A miss can temporarily pass control to the other team. Keep the draft
    // private to this seat and round, even if a reconnect skips the result.
    readonly property int guessingRound: d.phase===1 ? d.round : -1
    onGuessingRoundChanged: if(answer)answer.clear()
    onSeatChanged: if(answer)answer.clear()
    readonly property var sketch: pane.network.arcadeRules.draw
    readonly property int limit: relay ? sketch.relayLimit : sketch.strokeLimit
    readonly property bool effectRunning: response.running || awards.running
    property var oldScores: []
    readonly property var points: (game.players||[]).map(p=>p.score||0)
    property var recipients: []
    property int artistGain: 0
    onPointsChanged: {
        const gains=[]
        for(let i=0;i<points.length;++i) {
            if(points[i]>oldScores[i] && i!==d.author)
                gains.push({seat:i, gain:points[i]-oldScores[i]})
        }
        if(gains.length){
            // Each reader scores once per round. Keep the whole round even if
            // the previous animation has finished before the next answer.
            const sameRound=awardRound===d.round
            artistGain=(sameRound ? artistGain : 0)+(points[d.author]-oldScores[d.author] || 0)
            recipients=sameRound ? recipients.concat(gains) : gains
            awardRound=d.round
            awards.restart()
        }
        oldScores=points
    }
    property int awardRound:-1
    readonly property bool creditVisible: awardRound===d.round && recipients.length>0 &&
        (awards.running || d.phase===2 || winners.reading)
    Timer {id:awards;interval:2100}
    ListView {
        id:winners
        objectName:"sketchAwards"
        parent:root.drawing ? payouts : root
        visible:root.creditVisible
        width:root.drawing ? payouts.width : Math.min(236,paperFrame.width-10)
        height:root.drawing ? Math.max(38,Math.min(44,payouts.height-2)) : 44
        x:root.drawing ? 0 : boardLayout.x+paperFrame.x+(paperFrame.width-width)/2
        y:root.drawing ? (payouts.height-height)/2 : paperFrame.parent.y+paperFrame.y+paperFrame.height-height-8
        z:30; spacing:2; clip:true; orientation:ListView.Horizontal
        model:visible ? root.recipients.length : 0
        readonly property int perPage: Math.max(1,Math.min(count,Math.floor(width/170)))
        interactive:count>perPage; activeFocusOnTab:interactive
        property bool browsing:false
        readonly property bool reading:activeFocus || browsing
        // A reader may pause before dragging. Pin on contact while leaving
        // the actual swipe to the list.
        TapHandler { onPressedChanged:if(pressed)winners.browsing=true }
        onVisibleChanged:if(!visible)browsing=false
        boundsBehavior:Flickable.StopAtBounds; snapMode:ListView.SnapToItem
        highlightMoveDuration:140
        onCountChanged:if(count && !reading) currentIndex=count-1
        onContentWidthChanged:if(count && !reading && width>0) positionViewAtEnd()
        ScrollIndicator.horizontal:ScrollIndicator { active:winners.interactive }
        delegate:Rectangle {
            id: award
            required property int index
            readonly property var recipient: root.recipients[index]
            readonly property int seat: recipient?.seat ?? 0
            radius:height/2; color:"#ef1e2939"
            border.color:Info.color(root.game.sides?.[seat]??seat); border.width:2
            width:(winners.width+winners.spacing)/winners.perPage-winners.spacing
            height:winners.height
            readonly property bool compact: width<200
            ArcadeAvatar {pane:root.pane; seat:award.seat; width:parent.height-6; height:width; x:3; y:3}
            Text {
                id:winnerName
                objectName:"partyWinner_"+award.seat
                x:parent.height+3; width:Math.max(0,(award.compact ? parent.width-12 : amount.x-3)-x)
                y:(parent.height-height-(award.compact ? amount.height : 0))/2
                text:root.game.players?.[award.seat]?.name||""
                textFormat:Text.PlainText; elide:Text.ElideMiddle; color:"white"; font.bold:true
                font.pixelSize:13; maximumLineCount:award.compact?1:2; wrapMode:Text.Wrap
            }
            Text {
                id:amount
                objectName:"partyGain_"+award.seat
                x:award.compact ? winnerName.x : parent.width-width-star.width-16
                y:award.compact ? winnerName.y+winnerName.height : (parent.height-height)/2
                color:"#ffdc76"; font.bold:true; font.pixelSize:14
                text:"+"+(award.recipient?.gain??0)
                Accessible.name:winnerName.text+" "+text
            }
            Text {
                id:star
                objectName:"partyStar_"+award.seat
                anchors.left:amount.right; anchors.leftMargin:6; anchors.verticalCenter:amount.verticalCenter
                text:"★"; font.pixelSize:15; color:"#ffdc76"; Accessible.ignored:true
                scale:1+.16*Math.sin(pop.value*Math.PI)
                rotation:-22*(1-pop.value)
                NumberAnimation {
                    id:pop
                    property real value:1
                    target:pop; property:"value"; from:0; to:1; duration:480
                    easing.type:Easing.OutCubic
                }
                Component.onCompleted:if(award.index===root.recipients.length-1)pop.start()
            }
        }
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
            rotation: -12+32*feather.progress+14*Math.sin(feather.progress*Math.PI*3)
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
    readonly property bool spectator: flip && (!author || d.phase===2)
    readonly property bool canPreview: visible && spectator && !!d.other?.length && !!d.strokes?.length
    Timer {
        id: flipbook
        interval: 510; repeat:true
        running: root.canPreview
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
        const rewarded=feedbackKind==="correct" || feedbackKind==="relay"
        feedbackMark=added || (rewarded ? "✓" : "×")
        // In a drawing round up to fifteen readers guess independently.
        // Word Rescue misses still cost everyone a heart.
        if (!drawing || feedbackKind!=="miss" || feedbackSeat===seat)
            cue(rewarded ? "piece-core" : feedbackKind==="letter" ? "game-move" : "game-trap")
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
        interval: 85; repeat: true
        // The last points belong to the match even after the artist hides the window.
        running: root.pending.length>root.submitted && root.author && !root.game.reconnecting &&
                 root.game.phase==="playing" && root.d.phase===1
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
        } else if(game.reconnecting) {
            // The socket queue is gone. Keep the local tail until the host
            // tells us how much ink it received before the interruption.
            submitted=0; clearing=false
        } else if(clearing) {
            if(!count) clearing=false
        } else if(pending.length && count!==acknowledged) {
            const added=count-acknowledged
            // A substitute may have drawn in our place. Never splice the
            // unfinished line onto a different drawing.
            const same=added>0 && added<=pending.length &&
                       pending.slice(0,added).every((point,i)=>point===d.strokes[acknowledged+i])
            pending=same ? pending.slice(added) : []
            submitted=same ? Math.max(0,submitted-added) : 0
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
    ArcadeLandscape { scene:root.game.game; match:root.game.id || ""; created:root.game.created || 0; z:-1 }
    // Keep names and scores legible over the moving corner decorations.
    Rectangle {
        width:parent.width; height:root.split ? parent.height : paperFrame.y+boardLayout.y
        color:"#cf1d1930"
    }
    Rectangle {
        visible:penControls.visible && !root.split
        width:parent.width; y:boardLayout.y+penControls.y-3
        height:Math.max(0,parent.height-y);color:"#cf1d1930"
    }
    GridLayout {
        id:boardLayout
        anchors.fill: parent; anchors.margins: root.split ? 7 : Math.min(14,root.width*.03)
        rowSpacing:root.split ? 4 : 6; columnSpacing:10
        readonly property real controlsWidth:root.split ? Math.min(326,Math.floor(width*.46)) : width
        RowLayout {
            Layout.row:0; Layout.column:0; Layout.fillWidth:true
            Text { text: (root.d.round||1)+"/"+(root.d.total||1); color: "#decaf6"; font.bold: true }
            Label {
                objectName:"partyTeam"
                visible: root.arcade.grouped
                text: visible ? Info.teamName(root.game.id,root.game.sides?.[root.seat]||0) : ""
                color:Info.color(root.game.sides?.[root.seat]); Layout.minimumWidth:0; elide:Text.ElideRight; font.bold:true
            }
            ArcadeToken.Counter {
                objectName:"partyScore"; mark:"classic"
                text:root.game.players?.[root.seat]?.score||0
                color:Info.color(root.game.sides?.[root.seat])
                Accessible.name:(root.game.players?.[root.seat]?.name||"")+" · "+qsTranslate("ArcadePane","Points")+" "+text
            }
            Item { Layout.fillWidth:true }
            ActionButton { hints:false
                objectName: "previewSketchFrame"
                visible: root.canPreview
                text: root.previewFrame ? "▨ 2/2" : "▧ 1/2"
                Accessible.name: Info.variantName("flip") + " " + text
                onClicked: { root.previewFrame=!root.previewFrame; flipbook.restart() }
            }
            Text {
                objectName:"guessReward"
                visible:root.guess && !root.d.helper && !root.relay; font.bold:true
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
        GridLayout {
            objectName:"partyFocus"
            Layout.row:1; Layout.column:0
            visible:!root.awaitingPicker
            readonly property bool stacked:root.split && !root.drawing && root.height>=204
            columns:stacked ? 1 : 2
            readonly property int activeSeat: (root.d.phase===0 ? root.d.author : root.d.turn) ?? -1
            Layout.fillWidth:true
            Layout.preferredHeight:stacked ? 81 : Math.max(42,Math.min(64,root.height*.09))
            Layout.maximumHeight: Layout.preferredHeight
            Repeater {
                id: roles
                // The score strip can replace a relay partner only after the
                // caption has been submitted. Simultaneous readers act below.
                model: root.awaitingPicker ? 0 : root.drawing && (!root.relay || root.creditVisible) ? 1 : 2
                RowLayout {
                    id: role
                    required property int index
                    readonly property int who: (index ? root.d.turn : root.d.author)??0
                    readonly property bool activeRole: index===0 ? root.d.phase===0 || (root.drawing && root.d.phase===1)
                        : root.d.phase===1 && !root.waitingForInk && !root.d.correct
                    Layout.fillWidth: true; spacing: 6
                    ArcadeAvatar {
                        pane: root.pane; seat: role.who; turnMarker:role.activeRole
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
                    ColumnLayout {
                        Layout.fillWidth:true; Layout.minimumWidth:0; Layout.fillHeight:true; spacing:0
                        Label {
                            objectName: "partyRoleName_"+role.index
                            Layout.fillWidth:true; Layout.minimumWidth:0
                            Layout.fillHeight:true; Layout.minimumHeight:0
                            textFormat:Text.PlainText; wrapMode:Text.Wrap
                            fontSizeMode:Text.Fit; minimumPixelSize:12; verticalAlignment:Text.AlignVCenter
                            maximumLineCount:2; elide:Text.ElideRight
                            color:role.activeRole ? "#fff0c4" : "#b8aac9"; font.bold:role.activeRole
                            text:(role.index ? "?\u00a0" : "")+(root.game.players?.[role.who]?.name||"")
                            Accessible.name:role.activeRole ? Info.turnLabel(root.game.players,root.seat,role.who) : text
                        }
                        Text {
                            visible:root.drawing && !role.index && root.creditVisible && root.artistGain>0
                            objectName:visible ? "partyGain_"+role.who : ""
                            text:"+"+root.artistGain; color:"#ffdc76"; font.bold:true
                            Accessible.name:(root.game.players?.[role.who]?.name||"")+" "+text
                        }
                    }
                }
            }
            // The score strip takes the place of the second portrait. The
            // drawing stays at the same size even as correct guesses arrive.
            Item {
                id:payouts
                visible:root.drawing && root.creditVisible
                Layout.preferredWidth:Math.min(720,boardLayout.controlsWidth*.57); Layout.fillHeight:true
            }
        }
        Label {
            id:instruction
            objectName: "partyInstruction"
            Layout.row:2; Layout.column:0
            readonly property bool revealed: root.d.phase===2
            Layout.fillWidth:true; Layout.minimumWidth:0
            visible:root.drawing && (revealed || (root.d.phase===1 && (root.author || !!root.d.correct)))
            color:"#ffdb8d"; horizontalAlignment:Text.AlignHCenter; wrapMode:Text.Wrap
            textFormat:Text.PlainText; maximumLineCount:2; elide:Text.ElideRight
            font.bold:revealed
            font.pixelSize:Theme.fontSize(revealed ? 19 : 14)
            text:revealed ? root.mask+(root.d.caption && root.d.caption!==root.mask ? " → "+root.d.caption : "")
                : root.author ? root.mask : "✓"
            onRevealedChanged:if(revealed && root.drawing) revealAnswer.restart()
            NumberAnimation {
                id:revealAnswer;target:instruction;property:"opacity"
                from:0;to:1;duration:220;easing.type:Easing.OutQuad
            }
        }
        Rectangle {
            Layout.row:3; Layout.column:0
            Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: "#514564"; visible: root.d.phase===1
            Rectangle {
                objectName: "partyTimeFill"
                height: 6; radius: 3; color: root.d.seconds<10?"#ff8b79":"#80e2b9"
                width: root.game.duration ? parent.width*(root.d.seconds||0)/root.game.duration : 0
                Behavior on width { NumberAnimation { duration: 260 } }
            }
        }
        Row {
            id:hint
            Layout.row:4; Layout.column:0
            visible:root.drawing && root.d.phase===1 && !root.author
            Layout.alignment:Qt.AlignHCenter
            readonly property var letters:visible ? Array.from(root.d.mask||"") : []
            readonly property real cell:Math.min(24,boardLayout.controlsWidth/Math.max(1,letters.length))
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
                    scale:reveal.running ? 1.15 : 1
                    Behavior on scale { NumberAnimation { duration:145 } }
                }
            }
        }
        Item {
            id:speakerSpace
            visible:root.split
            Layout.row:5; Layout.column:0; Layout.fillHeight:true
            // The speaker overlay adds a 4 px inset before its 34 px avatars.
            Layout.minimumHeight: root.height>=204 ? 38 : 0
        }
        Rectangle {
            id: paperFrame
            objectName:"partySurface"
            Layout.row:root.split ? 0 : 5; Layout.column:root.split ? 1 : 0
            Layout.rowSpan:root.split ? 8 : 1
            // A new name or award must not move the paper under the artist's pen.
            Layout.minimumWidth:root.split ? boardLayout.width-boardLayout.controlsWidth-boardLayout.columnSpacing : 0
            Layout.maximumWidth:root.split ? Layout.minimumWidth : Number.POSITIVE_INFINITY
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
                points: {
                    const page=root.d.strokes||[]
                    if(root.spectator && root.d.other?.length && (root.previewFrame || !page.length))return root.d.other
                    return root.pending.length ? page.concat(root.pending) : page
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
                }
                // The public pen tip follows the newest ink, never the artist's
                // pointer before the stroke. Don't redraw the paper while fading.
                Glyph {
                    id:nib; objectName:"sketchNib"
                    symbol:"pen"; color:"#a75426";width:21;height:21
                    // Turning a page swaps the arrays. Only new ink should wake the pen.
                    readonly property int inkCount: (root.d.strokes?.length||0)+(root.d.other?.length||0)
                    onInkCountChanged: if(visible) inkFade.restart()
                    visible:root.drawing && !root.author && root.d.phase===1 && !root.previewFrame && !!root.d.strokes?.length
                    opacity:0
                    x:underline.to.x-width*.125
                    y:underline.to.y-height*.875
                    NumberAnimation {
                        id:inkFade;target:nib;property:"opacity"
                        from:1;to:0;duration:630;easing.type:Easing.InCubic
                    }
                }
                SketchPaper.Pen {
                    enabled: root.author && root.d.phase===1
                    onSample: (px,py,start)=>root.addPoint(px,py,start)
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
                visible: wordGlyphs.visible && width>=(root.split ? 42 : 56)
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
                    z:-1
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
                anchors.horizontalCenter:parent.horizontalCenter
                y:Math.max(0,Math.min(parent.height*(parent.height>=260 ? .615 : .5)-height/2,
                                      attempts.y-height-6))
                Repeater {
                    model:wordGlyphs.letterCount
                    Item {
                        id: letter
                        required property int index
                        readonly property string character: wordGlyphs.letters[index]||""
                        width:wordGlyphs.glyphWidth
                        height:Math.min(Math.max(19,attempts.y-7),Math.max(29,wordGlyphs.glyphWidth*1.35))
                        // Lift the whole key from its seat in reading order.
                        // Leave the text legible even at the crest of the motion.
                        readonly property real bounce: {
                            if(!visible || !resultMark.visible || character===" " || character==="_")return 0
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
                                from:Qt.point(resultMark.x+resultMark.height/2,resultMark.y+resultMark.height/2)
                                to:Qt.point(wordGlyphs.x+letter.x+letter.width/2,wordGlyphs.y+letter.y+letter.height/2)
                                width:26;height:width
                                Component.onCompleted:launch()
                                opacity:Math.min(1,(1-progress)*5)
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
                            font.bold:true;font.pixelSize:Math.min(39,wordGlyphs.glyphWidth*.91,letter.height*.72)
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
            GridLayout {
                id:attempts
                objectName:"wordAttempts"
                visible:!root.drawing && root.d.phase!==0
                // Leave one strip for hearts, guesses and the sender when the
                // paper is too short for the sender above the tallest letters.
                readonly property bool compact: visible && paperFrame.height<184
                columns:compact ? 2 : 1
                width:parent.width-(compact ? 112 : 12)
                anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:compact ? 5 : 12
                rowSpacing:3;columnSpacing:6
                opacity: winners.visible ? 0 : 1
                ArcadeToken.Hearts {
                    objectName: "wordHearts"
                    Layout.alignment: Qt.AlignHCenter
                    slots: 6
                    remaining: Math.max(0,slots-(root.d.mistakes||0))
                    size: attempts.compact ? 12 : Math.min(20,root.width*.048)
                    tint: "#993644"
                }
                Text {
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    id:guesses
                    text:(root.d.guessed||"").split(" ").join(" · ")
                    visible:text.length>0; elide:Text.ElideLeft
                    horizontalAlignment:Text.AlignHCenter; fontSizeMode:Text.HorizontalFit; minimumPixelSize:10
                    color:"#665173";font.bold:true;font.pixelSize:15
                    textFormat:Text.PlainText
                }
                RowLayout {
                    visible: clues.text.length>0
                    Layout.columnSpan:attempts.compact && guesses.visible ? 2 : 1
                    Layout.fillWidth:true; Layout.minimumWidth:0
                    Glyph { symbol:"arcade-hints"; color:"#735524"; Layout.preferredWidth:18; Layout.preferredHeight:18 }
                    Flickable {
                        id:clueStrip
                        Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredHeight:clues.height+4
                        contentWidth:clues.width; contentHeight:height
                        clip:true; interactive:contentWidth>width
                        boundsBehavior:Flickable.StopAtBounds
                        ScrollIndicator.horizontal:ScrollIndicator { active:clueStrip.interactive }
                        Text {
                            id:clues; objectName:"partyClues"
                            text:(root.d.hints||[]).join(" · ")
                            Accessible.name:Info.variantName("hints")+" "+text
                            color:"#503f27"; font.pixelSize:15; font.bold:true; textFormat:Text.PlainText
                        }
                    }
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
                        from:0;to:1;duration:440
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
                Label {
                    objectName: "secretPrompt"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth,parent.width)
                    horizontalAlignment: Text.AlignHCenter
                    leftPadding: 12; rightPadding: 12; topPadding: 3; bottomPadding: 3
                    color: root.drawing ? "#432940" : "#fff3c8"
                    font.pixelSize:choices.cards ? 22 : 17; font.bold:true
                    background: Rectangle {
                        color: root.drawing ? "#ffedc8" : "#ec21192f"
                        radius: height/2
                    }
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
                                SceneCanvas {
                                    visible: choices.cards
                                    width: Math.min(face.width*.62,face.height*.46,112)
                                    height: width
                                    anchors.horizontalCenter: face.horizontalCenter
                                    y: face.height*.32-height/2
                                    onPaint: {
                                        const c=getContext("2d")
                                        c.reset();c.translate(width/2,height/2);c.scale(width/100,height/100)
                                        Scenery.wordCard(c,root.drawing)
                                    }
                                }
                            }
                            contentItem: Label {
                                text:choice.text; textFormat:Text.PlainText
                                topPadding:choices.cards ? face.height*.34 : 0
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
                model:resultMark.visible && resultMark.kind==="miss" && !root.drawing ? 5 : 0
                Rectangle {
                    required property int index
                    width:index===0 ? 11 : 3+index; height:width; radius:width/2;color:"#af4635"
                    opacity:resultMark.opacity*.7
                    x:resultMark.x-14-Math.abs(Math.sin(index*3.86))*18
                    y:resultMark.y+15+Math.cos(index*3.86)*10+((1-resultMark.opacity)*12)
                }
            }
            Row {
                id: resultMark
                objectName:"partyFeedback"
                readonly property string kind:root.feedbackKind
                readonly property int who:root.feedbackSeat
                anchors.right:parent.right;anchors.rightMargin:attempts.compact ? 4 : 9
                y: attempts.compact ? parent.height-height-3 : 9
                spacing:5
                visible:opacity>0 && root.feedbackSeat>=0
                opacity:0;z:8
                ArcadeAvatar {
                    pane:root.pane;seat:Math.max(0,root.feedbackSeat)
                    width:attempts.compact ? 22 : 30;height:width
                }
                Text {
                    anchors.verticalCenter:parent.verticalCenter
                    text:root.feedbackMark; font.bold:true;font.pixelSize:attempts.compact ? 17 : 24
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
            Layout.row:6; Layout.column:0
            visible: root.guess || root.cluePartner; Layout.fillWidth:true; Layout.minimumHeight:44
            Loader {
                active:root.cluePartner || (root.drawing && !root.relay && root.guess)
                visible:active
                Layout.preferredWidth:36; Layout.preferredHeight:36; Layout.rightMargin:5
                sourceComponent: ArcadeAvatar {
                    pane:root.pane; seat:root.seat; planning:root.guess
                    Rectangle {
                        anchors.right:parent.right; anchors.bottom:parent.bottom; anchors.margins:-4
                        width:20; height:width; radius:10; color:"#ffde94"; z:5
                        visible:root.cluePartner
                        Glyph { anchors.centerIn:parent; symbol:"arcade-hints"; width:16; height:16; color:"#362042" }
                    }
                }
            }
            Label {
                objectName:"partyClueReceipt"
                visible:root.cluePartner && !root.d.helper
                Layout.fillWidth:true; Layout.minimumWidth:0; elide:Text.ElideRight
                textFormat:Text.PlainText; color:"#ffdf9a"
                text:root.d.turn===root.reader ? "✓  "+root.clueLabel
                    : "…  "+root.clueLabel
            }
            EntryField {
                id: answer
                visible:root.guess
                enabled:visible // Preserve the draft without intercepting keys between turns.
                objectName: "partyAnswer"
                Accessible.name: placeholderText
                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.minimumHeight:44
                maximumLength: root.d.helper?18:48
                placeholderText: root.d.helper ? root.clueLabel
                    : root.drawing ? qsTr("Guess the drawing") : qsTr("Letter or word")
                // Match the word alphabet, including combining marks and curly apostrophes.
                validator: RegularExpressionValidator { regularExpression: /\s*\p{L}[\p{L}\p{M} '’-]*/ }
                readonly property string upper: text.trim().toLocaleUpperCase(Qt.locale(root.game.language||"en")).replace(/’/g,"'")
                readonly property string canonical: root.drawing ? upper : root.pane.network.wordGuessKey(upper)
                readonly property bool repeated: !root.drawing && !root.d.helper && canonical.length>0
                    && (root.d.guessed||"").split(" ").includes(canonical)
                readonly property bool canSend: root.guess && acceptableInput && canonical.length>0 && canonical.length<=maximumLength
                    && !repeated && !root.waitingForInk
                    && (!root.d.helper || (!canonical.includes(" ") && !root.maskKey.includes(canonical)
                                          && !canonical.includes(root.maskKey)))
                function send() {
                    if(canSend && root.play({op:root.d.helper?"hint":"guess",text:text.trim()}))clear()
                }
                onAccepted: send()
            }
            ActionButton {
                objectName:"partySubmit"
                visible:root.guess
                Layout.minimumWidth:44; Layout.minimumHeight:44
                hints:false; primary:true
                text: answer.placeholderText
                iconOnly: true
                glyph: answer.repeated ? "arcade-counterclockwise" : root.waitingForInk ? "pen" : "send"
                enabled: answer.canSend
                onClicked: answer.send()
            }
        }
        RowLayout {
            id:penControls
            Layout.row:7; Layout.column:0
            visible: root.drawing && root.author && root.d.phase===1
            ActionButton { hints:false
                objectName: "swapSketchFrame"
                visible:root.flip
                text:"▧ ⇄ ▨"
                Accessible.name: Info.variantName("flip")
                enabled: !root.pending.length && !root.clearing
                onClicked: if(root.play({op:"frame"}))root.last=-1
            }
            RowLayout {
                id: penSupply; objectName:"sketchInk"
                Layout.fillWidth:true; Layout.maximumWidth:238; spacing:6
                readonly property int remaining: Math.max(0,root.limit-paper.points.length)
                readonly property string level: (remaining ? Math.max(1,Math.floor(remaining*100/root.limit)) : 0)+"%"
                readonly property color accent: !remaining ? "#ff9f91" : remaining<root.limit*.15 ? "#ffce7e" : "#80e2b9"
                Accessible.role:Accessible.ProgressBar
                Accessible.name:qsTranslate("Studio","Pen")+" "+level
                Glyph {
                    symbol:"pen";color:penSupply.accent; Layout.preferredWidth:21;Layout.preferredHeight:21
                    Rectangle {
                        visible:!penSupply.remaining
                        anchors.centerIn:parent; width:parent.width+3;height:3;radius:1.5
                        rotation:45;color:penSupply.accent
                    }
                }
                Rectangle {
                    objectName:"sketchInkScale"
                    Layout.fillWidth:true; Layout.preferredHeight:7
                    radius:4;color:"#514564"
                    Rectangle {
                        width:root.limit ? parent.width*penSupply.remaining/root.limit : 0
                        height:parent.height; radius:4; color:penSupply.accent
                    }
                }
                Label {
                    id:amount
                    TextMetrics { id:fullAmount; font:amount.font;text:"100%" }
                    Layout.minimumWidth:Math.ceil(fullAmount.advanceWidth)
                    horizontalAlignment:Text.AlignRight
                    text:penSupply.level; font.bold:true; color:penSupply.accent; Accessible.ignored:true
                }
            }
            Item { Layout.fillWidth:true; Layout.preferredWidth:0 }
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
