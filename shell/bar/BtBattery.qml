// Bluetooth device battery — per-monitor view of the shared BtBatteryService
// (the helper runs exactly once; see BtBatteryService.qml). Renders its `text`
// (glyph + %) natively, coloured by the warning/critical class.
import QtQuick
import ".." // Theme, BtBatteryService

MouseArea {
    id: btbat

    signal openDetails()
    cursorShape: Qt.PointingHandCursor
    onClicked: openDetails()
    hoverEnabled: true
    implicitHeight: Theme.pillHeight
    implicitWidth: label.implicitWidth

    visible: BtBatteryService.valueText !== ""

    readonly property color tone: BtBatteryService.klass === "critical" ? Theme.red
                                 : BtBatteryService.klass === "warning" ? Theme.yellow
                                 : Theme.foreground

    Text {
        id: label
        anchors.centerIn: parent
        text: BtBatteryService.valueText
        color: btbat.tone
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    HoverTooltip {
        target: btbat
        text: BtBatteryService.tooltip
        show: btbat.containsMouse && BtBatteryService.tooltip !== ""
    }
}
