// Volume: icon ramp (or headphone glyph) + percent. Left-click sound panel,
// right-click mute toggle, scroll = volume +/-1%. Backed by the Pipewire sink.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import ".." // Theme

MouseArea {
    id: audio

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    implicitHeight: Theme.pillHeight
    implicitWidth: row.implicitWidth

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var sinkAudio: sink ? sink.audio : null
    readonly property bool muted: sinkAudio ? sinkAudio.muted : false
    readonly property int volume: sinkAudio ? Math.round(sinkAudio.volume * 100) : 0

    PwObjectTracker {
        objects: audio.sink ? [audio.sink] : []
    }

    // Headphones if the sink is a BT device BlueZ tags as headphones/earbuds,
    // or a wired sink whose name/description/form-factor says so.
    readonly property bool headphones: {
        if (!sink) return false;
        const p = sink.properties || ({});
        if (p["device.api"] === "bluez5") {
            const addr = (p["api.bluez5.address"] || "").toUpperCase();
            const ds = Bluetooth.devices.values;
            for (let i = 0; i < ds.length; i++) {
                if (ds[i].address && ds[i].address.toUpperCase() === addr) {
                    const ic = (ds[i].icon || "").toLowerCase();
                    return ic.indexOf("head") !== -1 || ic.indexOf("earbud") !== -1;
                }
            }
            return false;
        }
        const hay = ((p["node.name"] || "") + " " + (p["node.description"] || "") + " "
                   + (p["device.form-factor"] || p["port.type"] || "")).toLowerCase();
        return /head(phone|set)|airpod|pods|earbud/.test(hay);
    }

    function volIcon() {
        if (muted || volume === 0) return "\u{F075F}"; // mute
        if (headphones) return "\u{F02CB}";            // headphones
        if (volume >= 66) return "\u{F057E}";          // high
        if (volume >= 33) return "\u{F0580}";          // medium
        return "\u{F057F}";                             // low
    }

    onClicked: function (e) {
        if (e.button === Qt.LeftButton)
            toggle();
        else if (e.button === Qt.RightButton && sinkAudio)
            sinkAudio.muted = !sinkAudio.muted;
    }

    onWheel: function (w) {
        if (!sinkAudio) return;
        const step = 0.01;
        const v = sinkAudio.volume + (w.angleDelta.y > 0 ? step : -step);
        sinkAudio.volume = Math.max(0, Math.min(1, v));
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 4

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: audio.volIcon()
            color: Theme.green
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: audio.muted ? "muted" : audio.volume + "%"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.strikeout: audio.muted
        }
    }

    HoverTooltip {
        target: audio
        text: audio.muted ? "Muted" : "Playing at " + audio.volume + "%"
        show: audio.containsMouse && !audioPopup.visible
    }

    AudioPopup {
        id: audioPopup
        anchorItem: audio
    }

    function toggle() { PopupService.toggle(audioPopup); }
    Connections {
        target: PopupService
        function onRequested(screen, panel) {
            if (panel === "audio" && screen === audio.QsWindow.window?.screen?.name) audio.toggle();
        }
    }
}
