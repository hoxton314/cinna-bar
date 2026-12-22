pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import ".."

Rectangle {
    id: btn
    required property int wsId
    required property var monitorObj
    readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId) || null
    readonly property var windows: Hyprland.toplevels.values.filter(t => t.workspace?.id === wsId)
    readonly property bool local: !!ws && monitorObj?.activeWorkspace === ws
    readonly property bool focused: !!ws && ws === Hyprland.focusedWorkspace
    readonly property bool remote: !!ws && ws.active && !local
    implicitHeight: Theme.pillHeight
    implicitWidth: row.implicitWidth + 20
    radius: Theme.radius
    color: drop.containsDrag ? Theme.green : local ? Theme.pillActive
         : remote ? Theme.pill : hover.hovered ? Theme.grayDark : "transparent"
    border.color: focused ? Theme.bright : remote ? Theme.accent : "transparent"
    HoverHandler { id: hover }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: HyprActions.workspace(btn.wsId)
    }
    StepWheel {
        // Stay on this monitor: focusing a workspace elsewhere would move the
        // focus away and leave this bar's position unchanged.
        onStep: direction => {
            const ids = Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor === btn.monitorObj)
                .map(w => w.id).sort((a, b) => a - b);
            const i = ids.indexOf(btn.monitorObj?.activeWorkspace?.id);
            if (i >= 0 && ids.length > 1)
                HyprActions.workspace(ids[(i + ids.length + direction) % ids.length]);
        }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 4
        PanelText {
            height: 22
            text: btn.wsId
            font.bold: btn.focused
            color: btn.ws?.urgent ? Theme.red : btn.local ? Theme.pillActiveText
                 : btn.remote ? Theme.accent : btn.windows.length ? Theme.foreground : Theme.gray
        }
        Repeater {
            model: btn.windows
            Item {
                id: slot
                required property var modelData
                width: 18; height: 22
                AppIcon {
                    id: icon
                    toplevel: slot.modelData
                    // Keep the pointer area stationary. The workspace Row would
                    // reposition a dragged child alongside its buttons.
                    parent: mouse.drag.active ? btn.parent.parent : slot
                    readonly property point pointer: mouse.mapToItem(parent, mouse.mouseX, mouse.mouseY)
                    x: mouse.drag.active ? pointer.x - width / 2 : 0
                    y: mouse.drag.active ? pointer.y - height / 2 : (slot.height - height) / 2
                    z: mouse.drag.active ? 1 : 0
                    Drag.active: mouse.drag.active
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    Drag.keys: ["hypr-window"]
                }
                MouseArea {
                    id: mouse
                    anchors.centerIn: parent
                    width: icon.width
                    height: icon.height
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    // Use Qt's drag threshold without moving the hit area.
                    drag.target: Item {}
                    preventStealing: true
                    onReleased: if (drag.active) icon.Drag.drop()
                    onClicked: event => {
                        if (event.button === Qt.LeftButton) HyprActions.window(slot.modelData, "focus");
                        else {
                            btn.menu.anchorItem = btn;
                            btn.menu.client = slot.modelData;
                            PopupService.toggle(btn.menu);
                        }
                    }
                }
            }
        }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        keys: ["hypr-window"]
        onDropped: event => {
            HyprActions.window(event.source.toplevel, btn.wsId);
            event.acceptProposedAction();
        }
    }
    required property WindowMenu menu
    HoverTooltip {
        target: btn
        show: hover.hovered && !btn.menu.visible && !drop.containsDrag
        text: btn.windows.map(w => (w.activated ? "● " : "") + (w.title || w.wayland?.appId || "").slice(0, 72)).join("\n")
    }
}
