// Now playing (MPRIS):
// a per-source accent pill — solid accent badge with the player icon, then an
// accent-washed section with "title · artist", a progress bar, elapsed time,
// and transport controls (play in accent, prev/next gray that lighten on
// hover). Left-click badge = source menu (pick which player to control);
// scroll = prev/next. Active-player selection is shared and sticky — see
// MprisService. Hidden when no player is present.
import QtQuick
import Quickshell
import ".." // Theme, MprisService

Rectangle {
    id: mpris

    required property real availableWidth
    visible: enabled && !!player && availableWidth >= 260
    implicitHeight: Theme.pillHeight
    implicitWidth: layout.implicitWidth
    radius: Theme.radius
    color: Qt.rgba(ac.r, ac.g, ac.b, 0.07)
    border.width: 1
    border.color: Qt.rgba(ac.r, ac.g, ac.b, 0.16)

    // Active player: shared, sticky selection (see MprisService).
    readonly property var player: MprisService.active
    readonly property string sourceId: idOf(player)
    readonly property color ac: accentOf(player)

    function idOf(p) {
        if (!p) return "";
        return ((p.identity || "") + " " + (p.dbusName || "") + " "
              + (p.desktopEntry || "")).toLowerCase();
    }
    function accentOf(p) {
        const id = idOf(p);
        if (id.indexOf("spotify") >= 0) return "#1db954";
        if (id.indexOf("edge") >= 0) return "#0a84ff";
        if (id.indexOf("chrom") >= 0) return "#4285f4";
        if (id.indexOf("firefox") >= 0 || id.indexOf("zen") >= 0) return "#ff7139";
        if (id.indexOf("vlc") >= 0) return "#ff8800";
        if (id.indexOf("mpv") >= 0) return Theme.purple;
        return Theme.green;
    }
    readonly property color badgeText:
        (0.299 * ac.r + 0.587 * ac.g + 0.114 * ac.b) > 0.6 ? "#101014" : "#ffffff"

    readonly property real lengthSec: player && player.lengthSupported ? player.length : 0
    readonly property real posSec: MprisService.position
    readonly property bool hasProgress: lengthSec > 0 && availableWidth >= 540

    function glyphOf(p) {
        const id = idOf(p);
        if (id.indexOf("spotify") >= 0) return "\u{F1BC}";
        if (id.indexOf("edge") >= 0) return "\u{F282}";
        if (id.indexOf("chrom") >= 0) return "\u{F268}";
        if (id.indexOf("firefox") >= 0 || id.indexOf("zen") >= 0) return "\u{F269}";
        if (id.indexOf("vlc") >= 0) return "\u{F057C}";
        return "\u{F001}";
    }
    function clip20(s) { return s.length > 20 ? s.slice(0, 19) + "…" : s; }
    function escapeText(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    function infoText() {
        if (!player) return "";
        const title = escapeText(clip20(player.trackTitle || player.identity || ""));
        const artist = escapeText(clip20(player.trackArtist || ""));
        if (artist === "") return title;
        return title + " <font color=\"" + Theme.gray + "\">·</font> " + artist;
    }
    function fmtTime(s) {
        s = Math.max(0, Math.floor(s));
        const m = Math.floor(s / 60);
        const ss = s % 60;
        return m + ":" + (ss < 10 ? "0" + ss : ss);
    }

    PlayerPopup { id: playerPopup; anchorItem: mpris }
    PanelShortcut { item: mpris; names: ["media"]; onPressed: PopupService.toggle(playerPopup) }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: PopupService.toggle(playerPopup)
    }

    Row {
        id: layout
        height: parent.height

        // --- Accent badge (left-rounded): player icon ---
        Item {
            id: badge
            height: parent.height
            width: badgeRow.implicitWidth + 18

            Rectangle {
                anchors.fill: parent
                radius: mpris.radius
                color: mpris.ac
            }
            Rectangle {
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: mpris.radius
                color: mpris.ac
            }

            Row {
                id: badgeRow
                anchors.centerIn: parent
                Text {
                    text: mpris.glyphOf(mpris.player)
                    color: mpris.badgeText
                    opacity: mpris.player && !mpris.player.isPlaying ? 0.75 : 1.0
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: PopupService.toggle(sourceMenu)
            }
            StepWheel {
                onStep: direction => {
                    // One swipe on a touchpad is many steps, but means one track.
                    if (!mpris.player || skipped.running) return;
                    skipped.start();
                    if (direction < 0 && mpris.player.canGoNext) mpris.player.next();
                    if (direction > 0 && mpris.player.canGoPrevious) mpris.player.previous();
                }
            }
            Timer { id: skipped; interval: 400 }
        }

        // --- Title · artist ---
        Item {
            height: parent.height
            width: Math.min(titleText.implicitWidth + 22, mpris.availableWidth - (mpris.hasProgress ? 380 : 200))
            Text {
                id: titleText
                width: parent.width - 22
                elide: Text.ElideRight
                anchors.centerIn: parent
                text: mpris.infoText()
                textFormat: Text.StyledText
                color: Theme.bright
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize - 1
                font.weight: Font.Medium
                font.italic: !!mpris.player && !mpris.player.isPlaying
            }
        }

        // --- Progress bar ---
        Item {
            height: parent.height
            width: visible ? 80 : 0
            visible: mpris.hasProgress
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64
                height: 4
                radius: 2
                color: Qt.rgba(mpris.ac.r, mpris.ac.g, mpris.ac.b, 0.25)
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: parent.width * (mpris.lengthSec > 0
                            ? Math.max(0, Math.min(1, mpris.posSec / mpris.lengthSec)) : 0)
                    radius: 2
                    color: mpris.ac
                }
            }
        }

        // --- Elapsed time ---
        Item {
            height: parent.height
            width: visible ? timeText.implicitWidth + 14 : 0
            visible: mpris.hasProgress
            Text {
                id: timeText
                anchors.centerIn: parent
                text: mpris.fmtTime(mpris.posSec)
                color: Theme.gray
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize - 2
            }
        }

        // --- Subtle border before the controls ---
        Rectangle {
            width: 1
            height: parent.height
            color: Qt.rgba(mpris.ac.r, mpris.ac.g, mpris.ac.b, 0.20)
        }

        Item { width: 6; height: parent.height } // leading pad

        // --- Transport controls ---
        component Control: MouseArea {
            property string glyph: ""
            property bool enabledControl: true
            property color baseColor: Theme.gray
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            height: parent.height
            implicitWidth: g.implicitWidth + 16
            enabled: enabledControl
            Text {
                id: g
                anchors.centerIn: parent
                text: parent.glyph
                color: !parent.enabledControl ? Theme.grayDark
                     : parent.containsMouse ? Theme.bright
                     : parent.baseColor
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
            }
        }

        Control {
            glyph: "\u{F04AE}"
            enabledControl: !!mpris.player && mpris.player.canGoPrevious
            onClicked: mpris.player.previous()
        }
        Control {
            glyph: !!mpris.player && mpris.player.isPlaying ? "\u{F03E4}" : "\u{F040A}"
            enabledControl: !!mpris.player?.canTogglePlaying
            baseColor: mpris.ac
            onClicked: if (mpris.player) mpris.player.togglePlaying()
        }
        Control {
            glyph: "\u{F04AD}"
            enabledControl: !!mpris.player && mpris.player.canGoNext
            onClicked: mpris.player.next()
        }

        Item { width: 6; height: parent.height } // trailing pad
    }

    // --- Source menu: every MPRIS player, click to make it the active one ---
    PanelMenu {
        id: sourceMenu
        anchorItem: badge
        entries: MprisService.players.map(p => ({
            key: p.dbusName, player: p, glyph: mpris.glyphOf(p), tint: mpris.accentOf(p), label: p.identity || "?",
            note: mpris.clip20(p.trackTitle || ""), active: p === MprisService.active,
            mark: p.isPlaying ? "\u{F040A}" : "\u{F03E4}"
        }))
        onPicked: entry => MprisService.select(entry.player)
    }
}
