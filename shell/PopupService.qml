pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root
    property var current: null
    signal requested(string monitor, string panel)

    function request(panel) {
        // The focused monitor may be one without a bar.
        const screen = Config.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Config.screens[0];
        if (screen) requested(screen.name, panel);
    }

    function toggle(panel) {
        if (current && current !== panel) current.visible = false;
        current = panel;
        panel.visible = !panel.visible;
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
