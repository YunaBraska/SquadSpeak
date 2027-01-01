import QtQuick
import "ArcadeInfo.js" as Info

Item {
    id: boardRoot
    // Directions are always screen-relative. Each game maps them into its
    // own world, including a rotated map or a portrait arena.
    component DirectionSurface: Item {
        signal step(int dx, int dy)
        function arrow(key) {
            switch(key) {
            case Qt.Key_Left: step(-1,0); break
            case Qt.Key_Right: step(1,0); break
            case Qt.Key_Up: step(0,-1); break
            case Qt.Key_Down: step(0,1); break
            default: return false
            }
            return true
        }
        Accessible.onScrollLeftAction: step(-1,0)
        Accessible.onScrollRightAction: step(1,0)
        Accessible.onScrollUpAction: step(0,-1)
        Accessible.onScrollDownAction: step(0,1)
    }
    // One focus target per map. Moving the cursor does not send an order.
    component GridCursor: DirectionSurface {
        id: target
        required property int columns
        required property int rows
        required property int home
        required property real zoom
        property int at:home
        property bool canCancel:true
        readonly property int column:at%columns
        readonly property int row:Math.floor(at/columns)
        readonly property string coordinates:(column+1)+" · "+(row+1)
        signal reveal()
        signal choose()
        signal cancel()
        activeFocusOnTab:enabled
        Accessible.ignored:!enabled
        Accessible.role:Accessible.Table
        Accessible.description:coordinates
        function focusTile() {
            if(activeFocus)reveal()
            else forceActiveFocus(Qt.TabFocusReason)
        }
        function activate() {
            if(!enabled || !visible)return
            focusTile()
            choose()
        }
        Accessible.onPressAction:activate()
        onActiveFocusChanged:if(activeFocus)reveal()
        onStep:(dx,dy)=>{
            if(!enabled || !visible)return
            if(column+dx<0 || column+dx>=columns || row+dy<0 || row+dy>=rows)return
            at+=dy*columns+dx
            focusTile()
        }
        Keys.onPressed:event=>{
            if(event.key===Qt.Key_Home) {
                at=home
                reveal()
            } else if(event.key===Qt.Key_Escape && canCancel)cancel()
            else if([Qt.Key_Space,Qt.Key_Return,Qt.Key_Enter].includes(event.key)) {
                if(!event.isAutoRepeat)activate()
            } else if(!arrow(event.key))return
            event.accepted=true
        }
        Rectangle {
            anchors.fill:parent
            visible:target.activeFocus
            color:"#29ffeb92";border.color:"#182633"
            border.pixelAligned:false; border.width:5/target.zoom;radius:width*.15
            Rectangle {
                anchors.fill:parent;anchors.margins:1/target.zoom
                color:"transparent";border.color:"#ffeb92"
                border.pixelAligned:false; border.width:3/target.zoom;radius:parent.radius
            }
        }
    }
    required property var arcade
    readonly property var pane: arcade.pane
    readonly property var game: arcade.game
    readonly property int seat: arcade.seat
    // A newly loaded board must read its own match even while the previous
    // board's bindings are being detached in this same event.
    readonly property var d: game.data || ({})
    // The match already accepts input. Keep the terrain and targets legible
    // even on the first frame of the opening transition.
    NumberAnimation {
        id: reveal
        target: boardRoot; property: "opacity"; from: .6; to: 1
        duration: 180; easing.type: Easing.InOutSine
    }
    Component.onCompleted: if (visible && !arcade.terminal) reveal.start()
    // Use the playable area, after chat, window and voice controls have taken their share.
    readonly property bool lowLandscape: height<335 && width>=height*1.35
    // Selection belongs to this board. Never send or store a spectator highlight.
    property Item hoveredPortrait: null
    property int tappedSeat: -1
    readonly property int highlightedSeat: !visible ? -1 : tappedSeat>=0 ? tappedSeat :
        hoveredPortrait?.visible ? hoveredPortrait.seat : -1
    function highlight(player) {
        tappedSeat=player
        clearHighlight.restart()
    }
    function emphasis(player) {
        return highlightedSeat<0 || player<0 || highlightedSeat===player ? 1 : .34
    }
    Timer { id: clearHighlight; interval:1750; onTriggered: boardRoot.tappedSeat=-1 }
    onVisibleChanged: if (!visible) {
        if (reveal.running) reveal.complete()
        clearHighlight.stop()
        tappedSeat=-1
        hoveredPortrait=null
    }
    // The last action remains on screen while the result fades in. Timers
    // that coalesce input can outlive the playing phase by a frame.
    function play(input) { return game.phase==="playing" && pane.act("play", {input:input}) }
    function cue(name, ambient = false, pan = 0) { arcade.feedback(name, ambient, pan) }
    // Ordinary landings only mark my move and the return of control.
    // Always keep captures, scores and other exceptional contacts.
    function turnContact(actor, event, item, x, y) {
        const sound=event || Info.turnCue(actor,d.turn,seat)
        if (sound==="game-phase") cue(sound)
        else if (sound) cueAt(sound,item,x,y)
    }
    function cueAt(name, item, x, y, ambient = false) {
        if (!visible || !item || width<=0) return
        const local = item.mapToItem(boardRoot,x,y)
        cue(name,ambient,2*local.x/width-1)
    }
}
