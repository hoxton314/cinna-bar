import QtQuick
import QtQuick.Controls.Basic as Controls
import ".."

Controls.Slider {
    id: slider
    property color tint: Theme.accent
    property color groove: Theme.pill
    height: 24
    padding: 0
    background: Rectangle {
        y: (slider.height - height) / 2
        width: slider.width
        height: 5
        radius: 3
        color: slider.groove
        Rectangle {
            width: parent.width * slider.visualPosition
            height: parent.height
            radius: 3
            color: slider.tint
        }
    }
    handle: Rectangle {
        visible: slider.enabled
        x: slider.visualPosition * (slider.width - width)
        y: (slider.height - height) / 2
        width: 12
        height: 12
        radius: 6
        color: slider.pressed ? slider.tint : Theme.bright
        Rectangle {
            anchors { fill: parent; margins: -4 }
            visible: slider.visualFocus
            radius: height / 2
            color: "transparent"
            border { width: 2; color: Theme.bright }
        }
    }
}
