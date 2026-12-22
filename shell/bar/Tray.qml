// System tray (StatusNotifierItem). Real icons; left-click activates, right-
// click (or menu-only items) opens the app's DBus context menu natively.
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import ".." // Theme

Row {
    id: tray
    spacing: 8
    readonly property bool available: SystemTray.items.values.length > 0

    Repeater {
        model: SystemTray.items

        MouseArea {
            id: entry
            required property var modelData

            implicitWidth: 16
            implicitHeight: Theme.pillHeight
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: function (e) {
                if (e.button === Qt.LeftButton && !modelData.onlyMenu)
                    modelData.activate();
                else
                    menuAnchor.open();
            }

            IconImage {
                anchors.centerIn: parent
                implicitSize: 16
                source: entry.modelData.icon
            }

            QsMenuAnchor {
                id: menuAnchor
                menu: entry.modelData.menu
                anchor.item: entry
                anchor.rect.y: entry.height
                anchor.gravity: Edges.Bottom
            }
        }
    }
    Divider {}
}
