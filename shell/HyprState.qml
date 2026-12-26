pragma Singleton

// What Hyprland mostly tells through events: the submap, the keyboard layout,
// which scratchpad is on screen, and screen recording.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root
    property string submap: ""
    property var layouts: []       // codes such as "pl", in the order of the config
    property int layout: 0
    property string layoutName: ""
    property var special: ({})     // monitor -> its open scratchpad
    property bool recording: false
    property int captures: 0
    property double since: 0       // when the current run of captures began

    function nextLayout() { Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]); }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "submap") root.submap = event.data;
            else if (event.name === "activelayout" || event.name === "configreloaded") devices.running = true;
            else if (event.name === "activespecial") {
                const [name, monitor] = event.parse(2);
                root.special = Object.assign({}, root.special, { [monitor]: name });
            } else if (event.name === "screencast") {
                root.capture(event.data[0] === "1");
            }
        }
    }
    // Recorders get a frame when the picture changes, so on a still screen this
    // goes on and off. A screenshot is a single short capture.
    function capture(starts) {
        captures = Math.max(0, captures + (starts ? 1 : -1));
        if (starts) {
            pause.stop();
            if (!since) since = Date.now();
            else if (Date.now() - since >= settle.interval) recording = true;
            settle.start();
        } else if (!captures) pause.restart();
    }
    Timer {
        id: settle
        interval: 1000
        onTriggered: if (root.captures) root.recording = true
    }
    Timer {
        id: pause
        interval: 6000
        onTriggered: {
            root.since = 0;
            root.recording = false;
        }
    }

    readonly property bool inside: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    Process {
        id: devices
        command: ["hyprctl", "devices", "-j"]
        running: root.inside
        stdout: StdioCollector {
            onStreamFinished: {
                const keyboards = JSON.parse(text).keyboards;
                const main = keyboards.find(k => k.main) ?? keyboards[0];
                root.layouts = (main?.layout ?? "").split(",").filter(Boolean);
                root.layout = main?.active_layout_index ?? 0;
                root.layoutName = main?.active_keymap ?? "";
            }
        }
    }
    Process {
        command: ["hyprctl", "submap"]
        running: root.inside
        stdout: StdioCollector { onStreamFinished: root.submap = text.trim() === "default" ? "" : text.trim() }
    }
}
