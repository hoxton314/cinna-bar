// One entry of the "modules" setting. A module that has nothing to show, or
// whose dependency is missing, says so with `available: false` and takes no space.
import QtQuick

Loader {
    required property string name
    readonly property bool shown: status === Loader.Ready && item.available !== false

    visible: shown
    source: ({
        "|": "Divider.qml", tray: "Tray.qml", notifications: "GameMode.qml", displays: "DisplayControl.qml",
        awake: "Awake.qml",
        "power-profile": "CpuProfile.qml", network: "Network.qml", bluetooth: "Bluetooth.qml", audio: "Audio.qml",
        microphone: "Microphone.qml", recording: "Recording.qml",
        scratchpad: "Scratchpad.qml", keyboard: "Keyboard.qml", batteries: "Batteries.qml", gpu: "GpuStats.qml", cpu: "CpuStats.qml",
        storage: "Storage.qml", clock: "Clock.qml"
    })[name]
}
