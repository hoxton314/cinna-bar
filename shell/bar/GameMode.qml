// Notifications: quiet mode, what mako has shown, and the switches for games.
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import ".."

MouseArea {
    id: gm
    readonly property var info: GameService.info
    readonly property bool gaming: Config.has("gamemoded")
    readonly property bool available: !!info.mako || gaming
    // Shown while nobody looked, or held back by quiet mode.
    readonly property int unseen: (SystemStats.notifications.missed || 0) + (info.quiet ? SystemStats.notifications.open || 0 : 0)
    implicitWidth: icon.implicitWidth + 4
    implicitHeight: Theme.pillHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: e => {
        if (e.button === Qt.RightButton) GameService.send("toggle");
        else PopupService.toggle(menu);
    }
    PanelText {
        id: icon
        anchors.centerIn: parent
        text: [SystemStats.game || !gm.info.mako ? "\u{F11B}" : "", !gm.info.mako ? "" : gm.info.quiet ? "\u{F009B}" : "\u{F009A}"].filter(g => g).join(" ")
              + (gm.unseen > 99 ? " 99+" : gm.unseen ? " " + gm.unseen : "")
        color: gm.info.quiet ? Theme.purple : SystemStats.game ? Theme.green : Theme.foreground
        font.pixelSize: Theme.fontSize
    }
    HoverTooltip {
        target: gm
        text: gm.info.mako ? (gm.unseen ? gm.unseen + " new notification" + (gm.unseen > 1 ? "s" : "") : "Notifications") + (gm.gaming ? " & gaming" : "") + " · right-click for quiet mode" : "Gaming"
        show: gm.containsMouse && !menu.visible
    }
    PanelShortcut { item: gm; names: ["notifications"]; onPressed: PopupService.toggle(menu) }
    PanelPopup {
        id: menu
        anchorItem: gm
        onVisibleChanged: {
            GameService.open = visible;
            SystemStats.notify(visible ? "show" : "hide");
            if (visible) GameService.send("status");
        }
        panel: Column {
            width: menu.implicitWidth - 28
            spacing: 12
            Column {
                visible: !!gm.info.mako
                width: parent.width
                spacing: 12
                PanelHeader {
                    title: "Do not disturb"
                    PopupSwitch { checked: !!gm.info.quiet; onToggled: GameService.send("toggle") }
                }
                Row {
                    spacing: 6
                    PopupButton { label: "30 min"; onClicked: GameService.send("30") }
                    PopupButton { label: "1 hour"; onClicked: GameService.send("60") }
                    PopupButton { label: "Until midnight"; onClicked: GameService.send("today") }
                }
                PanelText {
                    visible: !!gm.info.until
                    color: Theme.purple
                    text: "Quiet until " + Config.time(new Date((gm.info.until || 0) * 1000))
                }
                NotificationList {
                    rows: SystemStats.notifications.rows || []
                    onOpened: menu.visible = false
                }
            }
            Rectangle { visible: !!gm.info.mako && gm.gaming; width: parent.width; height: 1; color: Theme.grayDark }
            Column {
                visible: gm.gaming
                width: parent.width
                spacing: 12
                PanelText {
                    text: "\u{F11B}  GameMode  ·  " + (SystemStats.game ? "Active" : "Standby")
                    color: SystemStats.game ? Theme.green : Theme.bright
                    font.pixelSize: 15; font.bold: true
                }
                PanelText { width: parent.width; visible: !!text; text: (gm.info.games || []).join(" · ") }
                PanelText {
                    width: parent.width; wrapMode: Text.Wrap
                    text: "CPU" + (!Config.powerProfiles ? "" : PowerProfiles.profile === PowerProfile.Performance ? "  Performance"
                        : PowerProfiles.profile === PowerProfile.PowerSaver ? "  Power saver" : "  Balanced")
                        + (SystemStats.cpu.temp != null ? "  " + SystemStats.cpu.temp + "°C" : "")
                        + (SystemStats.gpu.name ? "    GPU" + (SystemStats.gpu.temp != null ? "  " + SystemStats.gpu.temp + "°C" : "") + (SystemStats.gpu.watts != null ? "  " + SystemStats.gpu.watts + " W" : "") : "")
                }
                Item {
                    visible: !!gm.info.mako
                    width: parent.width; height: 24
                    PanelText { text: "Silence notifications in games" }
                    PopupSwitch { anchors.right: parent.right; checked: !!gm.info.auto; onToggled: GameService.send("auto") }
                }
                Item {
                    visible: Config.powerProfiles
                    width: parent.width; height: 24
                    PanelText { text: "Performance profile in games" }
                    PopupSwitch { anchors.right: parent.right; checked: !!gm.info.boost; onToggled: GameService.send("boost") }
                }
                Row {
                    spacing: 6
                    PopupButton { visible: Config.has("steam"); label: "Steam ↗"; onClicked: Quickshell.execDetached(["steam"]) }
                    PopupButton { visible: Config.has("nvidia-settings") && SystemStats.gpu.index !== undefined; label: "NVIDIA ↗"; onClicked: Quickshell.execDetached(["nvidia-settings"]) }
                    PopupButton { visible: Config.has("mangohudctl"); label: "Toggle HUD"; onClicked: GameService.send("hud") }
                }
            }
            PanelText { visible: !!text; width: parent.width; wrapMode: Text.Wrap; text: gm.info.error || ""; color: Theme.orange }
        }
    }
}
