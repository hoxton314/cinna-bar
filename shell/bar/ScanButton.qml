// Looks for networks or devices, and turns while it does.
import QtQuick
import ".."

MouseArea {
    id: button
    property bool scanning: false

    width: 22
    height: 22
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    PanelText {
        id: glyph
        anchors.centerIn: parent
        text: "\u{F0450}"
        color: button.scanning ? Theme.accent : button.containsMouse ? Theme.bright : Theme.gray
        font.pixelSize: Theme.fontSize
        RotationAnimation on rotation {
            running: button.scanning && button.visible
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 1000
            onRunningChanged: if (!running) glyph.rotation = 0
        }
    }
}
