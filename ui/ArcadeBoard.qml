pragma ComponentBehavior: Bound
import QtQuick

Item {
    required property var arcade
    readonly property var pane: arcade.pane
    readonly property var game: arcade.game
    readonly property int seat: arcade.seat
    readonly property var d: arcade.dataState
    function play(input) { pane.act("play", {input:input}) }
    function cue(name, ambient = false) { arcade.feedback(name, ambient) }
}
