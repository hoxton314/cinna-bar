pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import ".."

PanelPopup {
    id: popup
    implicitWidth: 472
    property int minutes: 0
    onTabChanged: minutes = 0
    property string tab: "cpu"
    readonly property string metric: tab === "gpu" ? "vram" : tab
    readonly property var stats: tab === "processes" ? ({}) : SystemStats[tab]
    readonly property color tint: ({cpu: Theme.purple, ram: Theme.yellow, gpu: Theme.green, processes: Theme.accent})[tab]
    readonly property var gpu: SystemStats.gpu
    readonly property string profile: PowerProfiles.profile === PowerProfile.Performance ? "Performance"
                                      : PowerProfiles.profile === PowerProfile.PowerSaver ? "Power saver" : "Balanced"
    onVisibleChanged: {
        if (visible) SystemStats.monitor = popup;
        else if (SystemStats.monitor === popup) SystemStats.monitor = null;
    }
    function open(item) {
        const name = item.metric === "vram" ? "gpu" : item.metric;
        if (visible && tab !== name) { tab = name; return; }
        anchorItem = item;
        tab = name;
        PopupService.toggle(popup);
    }
    component Readout: Rectangle {
        required property string label
        required property var reading
        width: 144
        height: 55
        radius: 7
        color: Theme.pill
        PanelText { x: 10; y: 7; text: parent.label; color: Theme.gray; font.pixelSize: 11 }
        PanelText { x: 10; y: 25; width: 126; text: parent.reading || "–"; color: Theme.bright; font.pixelSize: 15 }
    }
    function unit(value, suffix) { return value == null ? "–" : value + suffix; }

    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 12
        Item {
            width: parent.width
            height: 26
            PanelText { height: 26; text: "System Monitor"; font.bold: true; color: Theme.bright; font.pixelSize: 16 }
            PopupButton {
                anchors.right: parent.right
                readonly property string command: popup.tab === "gpu" ? "gpu" : "cpu"
                visible: Config.has(Config.program(command))
                label: Config.label(command) + " ↗"
                onClicked: {
                    popup.visible = false;
                    Config.open(command);
                }
            }
        }
        Row {
            spacing: 6
            Repeater {
                id: tabs
                model: [
                    { key: "cpu", title: "\u{F035B} CPU" },
                    { key: "ram", title: "\u{F061A} Memory" },
                    { key: "gpu", title: "\u{F08AE} GPU" },
                    { key: "processes", title: "\u{F0493} Processes" }
                ].filter(t => t.key !== "gpu" || popup.gpu.util !== undefined || popup.gpu.asleep || popup.tab === "gpu")
                PopupButton {
                    required property var modelData
                    width: 450 / Math.max(tabs.count, 1) - 6
                    label: modelData.title
                    filled: popup.tab === modelData.key
                    tint: filled ? popup.tint : Theme.accent
                    onClicked: popup.tab = modelData.key
                }
            }
        }
        Column {
            visible: popup.tab !== "processes"
            width: parent.width
            spacing: 10
            Row {
                visible: popup.tab === "cpu" || popup.tab === "gpu"
                spacing: 6
                Repeater {
                    model: [0,15,60,360]
                    PopupButton {
                        required property int modelData
                        label: modelData === 0 ? "Load" : "°C " + (modelData < 60 ? "15m" : modelData/60 + "h")
                        filled: popup.minutes === modelData
                        tint: popup.tint
                        onClicked: popup.minutes = modelData
                    }
                }
            }
            Rectangle {
                width: parent.width
                height: 132
                color: Theme.pill
                radius: 8
                PanelText {
                    x: 12; y: 10
                    text: popup.tab === "gpu" ? popup.gpu.name || (popup.gpu.asleep ? "GPU asleep" : "GPU offline")
                        : popup.tab === "ram" ? (SystemStats.ram.ttMem || "Memory").split(" (")[0] : "CPU" + (Config.powerProfiles ? " · " + popup.profile : "")
                    width: 338
                    color: Theme.bright
                    font.bold: true
                }
                PanelText {
                    anchors { right: parent.right; rightMargin: 12 }
                    y: 8; color: popup.tint; font.pixelSize: 17; font.bold: true
                    text: popup.minutes ? popup.unit(popup.stats.temp, "°C") : popup.unit(popup.stats.util, "%")
                }
                HistoryGraph { x: 12; y: 34; width: parent.width - 24; tint: popup.tint; span: (popup.minutes || 1)*60000; samples: SystemStats.history[popup.tab + (popup.minutes ? "Temp" : "")] || [] }
                PanelText { x: 12; y: 110; text: popup.minutes ? popup.minutes + " min" : "60s"; color: Theme.gray; font.pixelSize: 11 }
                PanelText { x: 410; y: 110; text: "now"; color: Theme.gray; font.pixelSize: 11 }
            }
            Row {
                visible: popup.tab === "cpu"
                spacing: 6
                Readout { label: "Temperature"; reading: popup.unit(SystemStats.cpu.temp, "°C") }
                Readout { label: "Mean clock"; reading: popup.unit(SystemStats.cpu.ghz, " GHz") }
                Readout { label: SystemStats.cpu.watts == null ? "Logical CPUs" : "Package power"; reading: SystemStats.cpu.watts == null ? SystemStats.cpu.cores?.length : popup.unit(SystemStats.cpu.watts, " W") }
            }
            GridView {
                visible: popup.tab === "cpu"
                width: parent.width
                model: visible ? SystemStats.cpu.cores || [] : []
                height: Math.min(256, Math.ceil(count / 2) * 29)
                cellWidth: 222
                cellHeight: 29
                clip: true
                delegate: Row {
                    required property int index
                    required property int modelData
                    spacing: 9
                    PanelText { width: 26; text: ("0" + parent.index).slice(-2); color: Theme.gray }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 116; height: 6; radius: 3; color: Theme.pill
                        Rectangle { width: parent.width * parent.parent.modelData / 100; height: 6; radius: 3; color: Theme.purple }
                    }
                    PanelText { width: 45; horizontalAlignment: Text.AlignRight; text: parent.modelData + "%" }
                }
            }
            Row {
                visible: popup.tab === "ram"
                spacing: 6
                Readout { label: "Available"; reading: SystemStats.ram.free }
                Readout { label: "Cached"; reading: SystemStats.ram.cache }
                Readout { label: "Swap"; reading: SystemStats.ram.swap }
            }
            Grid {
                columns: 3
                visible: popup.tab === "gpu"
                spacing: 6
                Readout { label: "Temperature"; reading: popup.unit(popup.gpu.temp, "°C") }
                Readout { label: "VRAM"; reading: popup.gpu.mem }
                Readout { label: "Power / limit"; reading: popup.unit(popup.gpu.watts, "") + " / " + popup.unit(popup.gpu.limit, " W") }
                Readout { label: "Graphics clock"; reading: popup.unit(popup.gpu.clock, " MHz") }
                Readout { label: "Memory clock"; reading: popup.unit(popup.gpu.memClock, " MHz") }
                Readout { label: "Fan"; reading: popup.unit(popup.gpu.fan, "%") }
            }
            PanelText {
                visible: popup.tab !== "cpu"
                color: Theme.gray
                text: popup.tab === "gpu" ? "GPU COMPUTE CLIENTS" : "TOP PROCESSES BY RSS"
            }
            PanelText {
                visible: popup.tab !== "cpu"
                width: parent.width
                text: SystemStats.detail || "No process data"
            }
        }
        ProcessList { width: parent.width; visible: popup.tab === "processes" }
    }
}
