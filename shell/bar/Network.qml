// Network status view: wifi signal strength / ethernet / disconnected, reading
// the shared SystemStats.network. Tooltip shows essid/freq + live down/up rates.
// Left-click toggles the WifiPopup network picker (iwd-backed, see WifiService).
import QtQuick
import Quickshell
import ".." // Theme, SystemStats

MouseArea {
    id: net

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    implicitHeight: Theme.pillHeight
    implicitWidth: icon.implicitWidth

    onClicked: wifiPopup.openNetwork(false)

    readonly property var wifiLevels: ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"]
    readonly property string state: SystemStats.network.state || "disconnected"
    readonly property bool connected: state !== "disconnected"

    function iconGlyph() {
        if (state === "virtual") return "\u{F0317}";
        if (state === "ethernet") return "\u{F0002}";
        if (state !== "wifi") return "\u{F092E}";
        const s = SystemStats.network.strength || 0;
        const idx = s >= 80 ? 4 : s >= 60 ? 3 : s >= 40 ? 2 : s >= 20 ? 1 : 0;
        return wifiLevels[idx];
    }

    function fmtRate(bps) {
        if (bps < 1024) return bps.toFixed(0) + " B/s";
        if (bps < 1048576) return (bps / 1024).toFixed(1) + " KB/s";
        if (bps < 1073741824) return (bps / 1048576).toFixed(1) + " MB/s";
        return (bps / 1073741824).toFixed(1) + " GB/s";
    }

    function tooltipText() {
        if (state === "disconnected") return "Disconnected";
        const rates = "↓ " + fmtRate(SystemStats.network.downRate) + "   ↑ " + fmtRate(SystemStats.network.upRate);
        if (state === "wifi") {
            const f = SystemStats.network.freq;
            const head = (SystemStats.network.essid || "Wi-Fi") + (f > 0 ? " (" + (f / 1000).toFixed(2) + " GHz)" : "");
            return head + "\n" + rates;
        }
        return (state === "ethernet" ? "Ethernet" : SystemStats.network.dev) + "\n" + rates;
    }

    Text {
        id: icon
        anchors.centerIn: parent
        text: net.iconGlyph()
        color: net.connected ? Theme.cyan : Theme.gray
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    HoverTooltip {
        target: net
        text: net.tooltipText()
        show: net.containsMouse && !wifiPopup.visible
    }

    WifiPopup {
        id: wifiPopup
        anchorItem: net
    }

    function toggle() { wifiPopup.openNetwork(true); }
    Connections {
        target: PopupService
        function onRequested(screen, panel) {
            if (panel === "wifi" && screen === net.QsWindow.window?.screen?.name) net.toggle();
        }
    }
}
