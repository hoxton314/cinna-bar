// Small tinted text button used inside the bar's dropdown popups
// (WifiPopup, BluetoothPopup). `filled` = solid primary action.
import QtQuick
import ".." // Theme

MouseArea {
    id: tb

    property string label: ""
    property color tint: Theme.accent
    property bool filled: false

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    implicitWidth: tbText.implicitWidth + 20
    implicitHeight: 26

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: tb.filled ? (tb.containsMouse ? Qt.lighter(tb.tint, 1.1) : tb.tint)
                         : Qt.rgba(tb.tint.r, tb.tint.g, tb.tint.b, tb.containsMouse ? 0.25 : 0.12)
    }
    Text {
        id: tbText
        anchors.centerIn: parent
        text: tb.label
        color: tb.filled ? Theme.pillActiveText : tb.tint
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 4
        font.weight: Font.DemiBold
    }
}
