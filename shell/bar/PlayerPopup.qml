pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import ".."

PanelPopup {
    id: popup
    readonly property var player: MprisService.active
    readonly property color accent: anchorItem.ac
    readonly property bool progress: !!player?.lengthSupported && player.length > 0
    onPlayerChanged: if (!player) visible = false

    component Button: PopupButton {
        tint: popup.accent
        opacity: enabled ? 1 : 0.35
        width: 62
        height: 32
    }

    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 10
        Row {
            spacing: 6
            PopupButton {
                width: 210
                label: popup.anchorItem.clip20(popup.player?.identity || "") + (MprisService.players.length > 1 ? "  ⌄" : "")
                tint: popup.accent
                enabled: MprisService.players.length > 1
                onClicked: sources.visible = !sources.visible
            }
            PopupButton {
                width: 82
                label: MprisService.pinned ? "Pinned" : "Pin"
                filled: MprisService.pinned
                onClicked: MprisService.pinned = !MprisService.pinned
            }
            PopupButton {
                visible: !!popup.player?.canRaise
                width: 74
                label: "Open ↗"
                onClicked: { popup.player.raise(); popup.visible = false; }
            }
        }
        Column {
            id: sources
            visible: false
            spacing: 4
            Repeater {
                model: sources.visible ? MprisService.players : []
                PopupButton {
                    required property var modelData
                    width: 378
                    label: popup.anchorItem.clip20(modelData.identity) + " · " + popup.anchorItem.clip20(modelData.trackTitle || "")
                    filled: modelData === popup.player
                    onClicked: { MprisService.select(modelData); sources.visible = false; }
                }
            }
        }
        Row {
            spacing: 14
            Rectangle {
                width: 104
                height: 104
                radius: 8
                color: Theme.pill
                PanelText {
                    anchors.centerIn: parent
                    text: popup.anchorItem.glyphOf(popup.player)
                    color: popup.accent
                    font.pixelSize: 42
                }
                Image {
                    anchors.fill: parent
                    source: popup.visible ? popup.player?.trackArtUrl || "" : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 208
                    sourceSize.height: 208
                    asynchronous: true
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                PanelText {
                    width: 260
                    text: popup.player?.trackTitle || popup.player?.identity || ""
                    font.pixelSize: 16
                    font.bold: true
                    color: Theme.bright
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                }
                PanelText { width: 260; text: popup.player?.trackArtist || ""; color: popup.accent }
                PanelText { width: 260; text: popup.player?.trackAlbum || ""; color: Theme.gray }
            }
        }
        Row {
            visible: popup.progress
            spacing: 8
            PanelText { height: 24; width: 50; text: popup.anchorItem.fmtTime(seek.value) }
            PanelSlider {
                id: seek
                width: 262
                tint: popup.accent
                enabled: !!popup.player?.canSeek
                to: popup.progress ? popup.player.length : 1
                function commit() { if (enabled) popup.player.position = value; }
                // Seek once on release. The clock must not move a held handle.
                onMoved: if (!pressed) commit()
                onPressedChanged: if (!pressed) commit()
                Binding on value {
                    when: !seek.pressed
                    value: MprisService.position
                    restoreMode: Binding.RestoreNone
                }
            }
            PanelText { height: 24; width: 50; horizontalAlignment: Text.AlignRight; text: popup.anchorItem.fmtTime(seek.to) }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Button {
                label: "\u{F049D}"
                enabled: !!popup.player?.shuffleSupported && popup.player.canControl
                filled: !!popup.player?.shuffle
                onClicked: popup.player.shuffle = !popup.player.shuffle
            }
            Button { label: "\u{F04AE}"; enabled: !!popup.player?.canGoPrevious; onClicked: popup.player.previous() }
            Button {
                label: popup.player?.isPlaying ? "\u{F03E4}" : "\u{F040A}"
                width: 86
                filled: true
                enabled: !!popup.player?.canTogglePlaying
                onClicked: popup.player.togglePlaying()
            }
            Button { label: "\u{F04AD}"; enabled: !!popup.player?.canGoNext; onClicked: popup.player.next() }
            Button {
                label: popup.player?.loopState === MprisLoopState.Track ? "\u{F0458}" : "\u{F0456}"
                enabled: !!popup.player?.loopSupported && popup.player.canControl
                filled: enabled && popup.player.loopState !== MprisLoopState.None
                onClicked: popup.player.loopState = (popup.player.loopState + 1) % 3
            }
        }
        Row {
            visible: !!popup.player?.volumeSupported
            spacing: 8
            PanelText { height: 24; width: 24; text: "\u{F057E}"; color: popup.accent }
            PanelSlider {
                width: 292
                tint: popup.accent
                enabled: !!popup.player?.canControl
                value: popup.player?.volume ?? 0
                onMoved: popup.player.volume = value
            }
            PanelText { height: 24; width: 46; text: Math.round((popup.player?.volume || 0) * 100) + "%" }
        }
    }
}
