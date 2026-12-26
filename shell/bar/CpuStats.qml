// CPU pill view: util · temp · system memory, reading the shared SystemStats.cpu.
// Right-click opens btop.
import QtQuick
import Quickshell
import ".." // Theme, SystemStats.cpu

Item {
    id: cpu

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight

    PanelShortcut {
        item: cpu
        names: ["cpu", "memory", "processes"]
        onPressed: name => cpu.QsWindow.window.showStats(cpu, name === "memory" ? "ram" : name)
    }
    Pill {
        id: pill

        StatItem {
            glyph: "\u{F035B}"
            glyphColor: Theme.purple
            metric: "cpu"
            value: (SystemStats.cpu.util ?? "–") + "%"
            tooltip: "CPU: " + value + (SystemStats.cpu.ttUtil ? "\n" + SystemStats.cpu.ttUtil : "")
            command: "cpu"
        }
        Divider {}
        StatItem {
            glyph: "\u{F10C3}"
            metric: "cpu"
            value: (SystemStats.cpu.temp ?? "–") + "°"
            tooltip: "CPU: " + value
            command: "cpu"
        }
        Divider {}
        StatItem {
            glyph: "\u{F061A}"
            glyphColor: Theme.yellow
            metric: "ram"
            value: (SystemStats.ram.mem ?? "–")
            tooltip: SystemStats.ram.ttMem || ""
            command: "cpu"
        }
    }
}
