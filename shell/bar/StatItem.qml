// One stat inside a pill: coloured glyph + value, hover tooltip, click action.
import QtQuick
import Quickshell
import ".." // Theme

MouseArea {
    id: item

    property string glyph: ""
    property color glyphColor: Theme.foreground
    property string value: ""
    required property string metric
    onContainsMouseChanged: {
        if (containsMouse) SystemStats.hovered = item;
        else if (SystemStats.hovered === item) SystemStats.hovered = null;
    }
    property string tooltip: ""
    required property string command // key in the "commands" settings, run on right-click

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    implicitHeight: Theme.pillHeight
    implicitWidth: row.implicitWidth

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: event => {
        if (event.button === Qt.RightButton) Config.open(command);
        else item.QsWindow.window.showStats(item, metric === "vram" ? "gpu" : metric);
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 4

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: item.glyph
            color: item.glyphColor
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: item.value
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
    }

    HoverTooltip {
        target: item
        text: item.tooltip + (SystemStats.hovered === item && SystemStats.detail ? "\n" + SystemStats.detail : "")
        show: !SystemStats.monitor && item.containsMouse && item.tooltip !== ""
    }
}
