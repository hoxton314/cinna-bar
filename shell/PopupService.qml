pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root
    property var current: null
    property bool shortcut: false
    signal requested(string monitor, string panel)

    function request(panel) {
        // The focused monitor may be one without a bar.
        const screen = Config.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Config.screens[0];
        shortcut = true;
        if (screen) requested(screen.name, panel);
        shortcut = false;
    }

    function toggle(panel) {
        if (current && current !== panel) current.visible = false;
        current = panel;
        // Wayland lets a popup take the input only after a click in the bar, so
        // a shortcut has to ask Hyprland instead.
        if (!panel.visible) panel.grabFocus = !shortcut;
        panel.visible = !panel.visible;
    }

    HyprlandFocusGrab {
        active: root.current !== null && root.current.backingWindowVisible && !root.current.grabFocus
        windows: root.current ? [root.current] : []
        onCleared: root.current.visible = false
    }

    IpcHandler {
        target: "wifi"
        function toggle(): void { root.request("wifi"); }
    }
    IpcHandler {
        target: "bluetooth"
        function toggle(): void { root.request("bluetooth"); }
    }
    IpcHandler {
        target: "audio"
        function toggle(): void { root.request("audio"); }
    }
}
