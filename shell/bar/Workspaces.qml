// Workspace strip for one monitor: the first few always shown, plus any
// extra active workspaces living on this monitor.
import QtQuick
import Quickshell.Hyprland
import ".." // Config

Row {
    id: root

    // The Bar (for its screen).
    required property var bar
    spacing: 4

    readonly property var persistentIds: Array.from({ length: Config.settings.workspaces }, (_, i) => i + 1)

    // The HyprlandMonitor matching this bar's screen.
    readonly property var monitor: {
        const mons = Hyprland.monitors.values;
        for (let i = 0; i < mons.length; i++) {
            if (mons[i].name === bar.screen.name)
                return mons[i];
        }
        return null;
    }

    // IDs to render: persistent ones + extra active workspaces on this monitor.
    readonly property var wsIds: {
        const ids = persistentIds.slice();
        const monName = monitor ? monitor.name : "";
        const wss = Hyprland.workspaces.values;
        for (let i = 0; i < wss.length; i++) {
            const w = wss[i];
            if (w.id > 0 && ids.indexOf(w.id) === -1
                && w.monitor && w.monitor.name === monName)
                ids.push(w.id);
        }
        ids.sort((a, b) => a - b);
        return ids;
    }

    WindowMenu { id: windowActions; anchorItem: root }

    Repeater {
        model: root.wsIds
        WorkspaceButton {
            required property int modelData
            menu: windowActions
            wsId: modelData
            monitorObj: root.monitor
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
