// Keep-awake switch: click to keep the screen on, right-click for a time limit.
import QtQuick
import ".." // Theme, AwakeService

MouseArea {
    id: awake
    implicitWidth: icon.implicitWidth
    implicitHeight: Theme.pillHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: event => {
        if (event.button === Qt.RightButton) PopupService.toggle(menu);
        else AwakeService.toggle();
    }
    PanelText {
        id: icon
        anchors.centerIn: parent
        text: AwakeService.on ? "\u{F0176}" : "\u{F06CA}"
        color: AwakeService.on ? Theme.orange : Theme.foreground
        font.pixelSize: Theme.fontSize
    }
    HoverTooltip {
        target: awake
        show: awake.containsMouse && !menu.visible
        text: !AwakeService.on ? "Keep the screen on · right-click for a time limit"
            : "The screen stays on" + (AwakeService.until ? " until " + Config.time(new Date(AwakeService.until)) : "")
    }
    PanelMenu {
        id: menu
        anchorItem: awake
        entries: [[30, "30 minutes"], [60, "1 hour"], [120, "2 hours"], [0, "Until switched off"], [-1, "Off"]]
            .filter(([minutes]) => minutes >= 0 || AwakeService.on)
            .map(([minutes, label]) => ({ key: minutes, label: label, tint: minutes < 0 ? Theme.gray : Theme.orange,
                                          glyph: minutes < 0 ? "\u{F06CA}" : "\u{F0176}", active: false }))
        onPicked: entry => {
            if (entry.key < 0) AwakeService.on = false;
            else AwakeService.start(entry.key);
        }
    }
}
