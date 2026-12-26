// System tray (StatusNotifierItem). Left-click activates, middle-click is the
// app's second action, right-click opens its menu, and the wheel is passed on.
// Drag an icon to sort it, or to the left of the arrow to fold it away.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import ".." // Theme, TrayService

Item {
    id: tray
    readonly property bool available: SystemTray.items.values.length > 0
    property var dragged: null
    property real pointer: 0
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.pillHeight

    // Everything an icon can be dropped between, from left to right.
    function targets() {
        const list = [];
        for (const icons of [hidden, shown])
            for (let i = 0; i < icons.count; i++) {
                const icon = icons.itemAt(i);
                if (icon) list.push({ x: icon.mapToItem(tray, 0, 0).x + icon.width / 2, fold: icons === hidden });
            }
        return list;
    }
    function drop() {
        const before = targets().filter(target => target.x < pointer);
        const fold = pointer < arrow.x + arrow.width / 2;
        TrayService.move(dragged, before.length, fold);
        dragged = null;
        if (!TrayService.hidden.length) TrayService.open = false;
    }

    component Icon: MouseArea {
        id: entry
        required property SystemTrayItem modelData
        property real pressed_x: 0
        readonly property bool moving: tray.dragged === modelData

        implicitWidth: 16
        implicitHeight: Theme.pillHeight
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        opacity: moving ? 0.4 : 1

        onPressed: event => pressed_x = event.x
        onPositionChanged: event => {
            if (!(pressedButtons & Qt.LeftButton)) return;
            if (!moving && Math.abs(event.x - pressed_x) > 10) tray.dragged = modelData;
            if (moving) tray.pointer = mapToItem(tray, event.x, 0).x;
        }
        onReleased: if (moving) Qt.callLater(tray.drop)
        onCanceled: tray.dragged = null
        onClicked: event => {
            if (moving) return;
            if (event.button === Qt.MiddleButton) modelData.secondaryActivate();
            else if (event.button === Qt.LeftButton && !modelData.onlyMenu) modelData.activate();
            else menuAnchor.open();
        }
        StepWheel { onStep: direction => entry.modelData.scroll(-120 * direction, false) }

        IconImage {
            anchors.centerIn: parent
            implicitSize: 16
            source: entry.modelData.icon
        }
        HoverTooltip {
            target: entry
            show: entry.containsMouse && !tray.dragged && !menuAnchor.visible
            // Descriptions may have simple HTML in them.
            text: [entry.modelData.tooltipTitle || entry.modelData.title || entry.modelData.id, entry.modelData.tooltipDescription]
                .map(text => text.replace(/<br\s*\/?>/g, "\n").replace(/<[^<>]*>/g, "").trim().slice(0, 300)).filter(Boolean).join("\n")
        }
        QsMenuAnchor {
            id: menuAnchor
            menu: entry.modelData.menu
            anchor.item: entry
            anchor.rect.y: entry.height
            anchor.gravity: Edges.Bottom
        }
    }

    Row {
        id: row
        spacing: 8
        Repeater {
            id: hidden
            model: ScriptModel { values: TrayService.open || tray.dragged ? TrayService.hidden : [] }
            Icon {}
        }
        MouseArea {
            id: arrow
            visible: TrayService.hidden.length > 0 || !!tray.dragged
            implicitWidth: 16
            implicitHeight: Theme.pillHeight
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: TrayService.open = !TrayService.open
            PanelText {
                anchors.centerIn: parent
                text: TrayService.open || tray.dragged ? "\u{F0142}" : "\u{F0141}"
                color: arrow.containsMouse || tray.dragged ? Theme.bright : Theme.gray
                font.pixelSize: Theme.fontSize + 2
            }
            HoverTooltip {
                target: arrow
                show: arrow.containsMouse && !tray.dragged
                text: TrayService.open ? "Fold" : TrayService.hidden.length + " more"
            }
        }
        Repeater {
            id: shown
            model: ScriptModel { values: TrayService.shown }
            Icon {}
        }
        Divider {}
    }
    Rectangle { // where it would go
        visible: !!tray.dragged
        x: tray.pointer - 1
        y: (parent.height - height) / 2
        width: 2
        height: 20
        radius: 1
        color: Theme.accent
    }
}
