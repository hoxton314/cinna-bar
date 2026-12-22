// On/off switch for popup headers (Wi-Fi / Bluetooth power). Emits toggled();
// the owner flips the real state, `checked` just mirrors it.
import QtQuick
import ".." // Theme

MouseArea {
    id: sw

    property bool checked: false
    signal toggled()

    width: 40
    height: 22
    cursorShape: Qt.PointingHandCursor
    onClicked: sw.toggled()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: sw.checked ? Theme.accent : Theme.grayDark
        Behavior on color { ColorAnimation { duration: 120 } }

        Rectangle {
            width: 16
            height: 16
            radius: 8
            y: 3
            x: sw.checked ? parent.width - width - 3 : 3
            color: sw.checked ? Theme.pillActiveText : Theme.foreground
            Behavior on x { NumberAnimation { duration: 120 } }
        }
    }
}
