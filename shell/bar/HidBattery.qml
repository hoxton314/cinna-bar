// 2.4 GHz mouse/keyboard battery — per-monitor view of HidBatteryService.
// Same look as BtBattery: glyph + %, coloured by the warning/critical class.
import QtQuick
import ".." // Theme, HidBatteryService

MouseArea {
    id: hidbat

    signal openDetails()
    cursorShape: Qt.PointingHandCursor
    onClicked: openDetails()
    hoverEnabled: true
    implicitHeight: Theme.pillHeight
    implicitWidth: label.implicitWidth

    visible: HidBatteryService.valueText !== ""

    readonly property color tone: HidBatteryService.klass === "critical" ? Theme.red
                                 : HidBatteryService.klass === "warning" ? Theme.yellow
                                 : Theme.foreground

    Text {
        id: label
        anchors.centerIn: parent
        text: HidBatteryService.valueText
        color: hidbat.tone
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    HoverTooltip {
        target: hidbat
        text: HidBatteryService.tooltip
        show: hidbat.containsMouse && HidBatteryService.tooltip !== ""
    }
}
