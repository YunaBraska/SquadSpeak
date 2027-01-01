pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info

// Team names stay with their player when the column heading scrolls away.
Item {
    id: identity
    required property string name
    required property string match
    required property int team
    required property int seat
    required property bool mine
    property bool result: false
    property bool winner: false
    property bool occupied: true
    property string mission: ""
    property int nameSize: 14
    property string subtitle: ""
    readonly property string squad: subtitle || (team>=0 ? Info.teamName(match,team) : "")
    readonly property color ink: Info.color(team)
    readonly property int captionSize: Theme.fontSize(Math.min(17,Math.max(12,Math.round(nameSize*.78))))
    readonly property int line: squad ? Math.min(height*.4,captionSize+2) : 0
    readonly property real block: Math.min(height,nameLabel.implicitHeight+line)
    Label {
        id: nameLabel
        objectName: (identity.result ? "arcadeName_" : "arcadeSeatName_")+identity.seat
        y: Math.round((parent.height-identity.block)/2)
        width: parent.width; height: Math.max(0,identity.block-identity.line)
        text: identity.name+(identity.mission ? " ✓" : "")
        textFormat: Text.PlainText
        Accessible.name: identity.name
        Accessible.ignored: !identity.result
        Accessible.description: [identity.squad,identity.mission].filter(Boolean).join(" · ")
        font.pixelSize: Theme.fontSize(identity.nameSize)
        font.bold: identity.mine || identity.winner
        color: identity.occupied ? palette.windowText : palette.placeholderText
        wrapMode: Text.Wrap
        elide: Text.ElideRight
        fontSizeMode: Text.Fit; minimumPixelSize: 10
        verticalAlignment: Text.AlignVCenter
    }
    Label {
        objectName: (identity.result ? "arcadeRankTeam_" : "arcadeSeatTeam_")+identity.seat
        visible: !!identity.squad
        y: nameLabel.y+nameLabel.height
        width: parent.width; height: identity.line
        text: identity.squad
        font.pixelSize: Math.max(10,Math.min(identity.captionSize,Math.floor(height)))
        font.weight: Font.DemiBold
        fontSizeMode: Text.Fit; minimumPixelSize: 10
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight; textFormat: Text.PlainText
        color: identity.team<0 || palette.window.hslLightness>.5 ? palette.windowText : identity.ink
        Accessible.ignored: true
    }
}
