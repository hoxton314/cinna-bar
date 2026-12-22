// NVIDIA GPU pill view: util · temp · vram, reading the shared SystemStats.gpu.
// Right-click opens nvtop.
import QtQuick
import ".." // Theme, SystemStats.gpu

Item {
    id: gpu

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    readonly property bool available: SystemStats.gpu.util !== undefined

    Pill {
        id: pill

        StatItem {
            glyph: "\u{F08AE}"
            glyphColor: Theme.purple
            metric: "gpu"
            value: (SystemStats.gpu.util ?? "–") + "%"
            tooltip: SystemStats.gpu.ttUtil || ""
            command: "gpu"
        }
        Divider {}
        StatItem {
            glyph: "\u{F10C3}"
            metric: "gpu"
            value: (SystemStats.gpu.temp ?? "–") + "°"
            tooltip: SystemStats.gpu.ttUtil || ""
            command: "gpu"
        }
        Divider {}
        StatItem {
            glyph: "\u{F061A}"
            metric: "vram"
            value: (SystemStats.gpu.mem ?? "–")
            tooltip: SystemStats.gpu.ttMem || ""
            command: "gpu"
        }
    }
}
