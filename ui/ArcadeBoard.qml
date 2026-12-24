pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: boardRoot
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
    function cueAt(name, item, x, y, ambient = false) {
        if (!visible || !item || width<=0) return
        const local = item.mapToItem(boardRoot,x,y)
        cue(name,ambient,2*local.x/width-1)
    }
}
