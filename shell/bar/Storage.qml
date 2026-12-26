// Storage pill: root filesystem usage, plus an icon while removable media are
// attached. Left-click opens the panel, right-click the file manager.
import QtQuick
import Quickshell
import ".." // Theme, StorageService, PopupService

MouseArea {
    id: storage

    readonly property color tint: StorageService.level === "critical" ? Theme.red
                                : StorageService.level === "warning" ? Theme.orange : Theme.foreground

    readonly property bool available: StorageService.usage.percent !== undefined
    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: event => {
        if (event.button === Qt.RightButton) StorageService.browse(StorageService.removable[0]?.volumes[0]?.mounts[0] ?? "/");
        else PopupService.toggle(popup);
    }

    Pill {
        id: pill
        Row {
            spacing: 4
            PanelText { text: "\u{F02CA}"; font.pixelSize: Theme.fontSize
                        color: StorageService.level ? storage.tint : Theme.cyan }
            PanelText { text: (StorageService.usage.percent ?? "–") + "%"; font.pixelSize: Theme.fontSize; color: storage.tint }
        }
        Divider { visible: usb.visible }
        PanelText {
            id: usb
            visible: StorageService.removable.length > 0
            text: "\u{F0553}" + (StorageService.removable.length > 1 ? " " + StorageService.removable.length : "")
            font.pixelSize: Theme.fontSize
            color: Object.keys(StorageService.busy).length ? Theme.orange : Theme.green
        }
    }

    StoragePopup { id: popup; anchorItem: storage }
    PanelShortcut { item: storage; names: ["storage"]; onPressed: PopupService.toggle(popup) }
    HoverTooltip {
        target: storage
        show: storage.containsMouse && !popup.visible
        text: StorageService.drives.map(d => [d.failing ? d.name + ": failing!" : ""].concat(
            // Nobody needs /boot here, except when it is what turns the icon orange.
            d.volumes.filter(v => v.usage.total && (v.mounts[0] !== "/boot" || v.usage.percent >= 90)).map(v =>
                StorageService.title(v) + ": " + v.usage.percent + "% · " + StorageService.size(v.usage.free) + " free"))
            .filter(line => line).join("\n")).filter(lines => lines).join("\n")
    }
}
