import QtQuick
import Quickshell.Services.Pipewire
import ".."

MouseArea {
    id: mic
    // Ignore monitor capture from playback sinks. Keep the indicator visible
    // while a capture link is live, even when its input is muted.
    readonly property var links: Pipewire.links.values.filter(l =>
        l.source?.audio && !l.source.isStream && !l.source.isSink && l.target?.isStream && !l.target.isSink && l.target.audio)
    PwObjectTracker { objects: mic.links }
    readonly property var live: links.filter(l => l.state === PwLinkState.Active)
    readonly property var inputs: [...new Set(live.map(l => l.source))]
    readonly property var clients: [...new Set(live.map(l => l.target))]
    PwObjectTracker { objects: mic.inputs.concat(mic.clients) }
    readonly property bool muted: inputs.every(n => n.audio?.muted)
    readonly property bool available: inputs.length > 0
    implicitWidth: 24
    implicitHeight: Theme.pillHeight
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onClicked: {
        const mute = !muted;
        for (const n of inputs) if (n.audio) n.audio.muted = mute;
    }
    PanelText {
        anchors.centerIn: parent
        font.pixelSize: 18
        text: mic.muted ? "\u{F036D}" : "\u{F036C}"
        color: mic.muted ? Theme.gray : Theme.red
    }
    HoverTooltip {
        target: mic
        show: mic.containsMouse && mic.visible
        text: (mic.muted ? "Muted · click to unmute" : "Recording · click to mute")
              + "\n" + mic.clients.map(n => n.properties?.["application.name"] || n.description || n.name).join("\n")
    }
}
