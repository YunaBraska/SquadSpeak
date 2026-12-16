import QtQuick
import QtQuick.Controls.Basic
import "ArcadeInfo.js" as Info

ProgressBar {
    id: bar
    from: 0; to: Info.crystalLives
    implicitWidth: 56; implicitHeight: 9
    padding: 2
    Accessible.name: qsTr("Crystal")
    background: Rectangle {
        radius: height/2
        color: "#421f30"
        border.color: "#14192b"
    }
    contentItem: Item {
        Rectangle {
            objectName: "crystalFill"
            height: parent.height
            width: parent.width * bar.position
            radius: height/2
            color: bar.position > .5 ? "#65f6bd" : bar.position > .25 ? "#ffd269" : "#ff697a"
        }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                x: Math.round(parent.width*(index+1)/4)
                width: 1; height: parent.height; color: "#9914192b"
            }
        }
    }
}
