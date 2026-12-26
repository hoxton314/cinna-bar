// GPU pill view: util · temp · vram, reading the shared SystemStats.gpu. Not
// every card tells its temperature or has memory of its own.
// Right-click opens nvtop.
import QtQuick
import Quickshell
import ".." // Theme, SystemStats.gpu

Item {
    id: gpu

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    readonly property bool asleep: !!SystemStats.gpu.asleep // powered down by the driver
    readonly property bool available: SystemStats.gpu.util !== undefined || asleep

    PanelShortcut { item: gpu; names: ["gpu"]; onPressed: gpu.QsWindow.window.showStats(gpu, "gpu") }
    Pill {
        id: pill

        StatItem {
            glyph: "\u{F08AE}"
            glyphColor: Theme.purple
            metric: "gpu"
            value: gpu.asleep ? "asleep" : (SystemStats.gpu.util ?? "–") + "%"
            tooltip: SystemStats.gpu.ttUtil || ""
            command: "gpu"
        }
        Divider { visible: heat.visible }
        StatItem {
            id: heat
            visible: SystemStats.gpu.temp !== undefined
            glyph: "\u{F10C3}"
            metric: "gpu"
            value: SystemStats.gpu.temp + "°"
            tooltip: SystemStats.gpu.ttUtil || ""
            command: "gpu"
        }
        Divider { visible: memory.visible }
        StatItem {
            id: memory
            visible: !!SystemStats.gpu.mem
            glyph: "\u{F061A}"
            metric: "vram"
            value: SystemStats.gpu.mem ?? ""
            tooltip: SystemStats.gpu.ttMem || ""
            command: "gpu"
        }
    }
}
