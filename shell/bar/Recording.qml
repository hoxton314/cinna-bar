// Shows while something records or shares the screen, or uses the camera.
import QtQuick
import ".." // Theme, HyprState, SystemStats

MouseArea {
    id: recording
    readonly property bool available: HyprState.recording || SystemStats.camera.length > 0
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.pillHeight
    hoverEnabled: true
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8
        PanelText { visible: HyprState.recording; text: "\u{F044B}"; color: Theme.red; font.pixelSize: 18 }
        PanelText { visible: SystemStats.camera.length > 0; text: "\u{F05A0}"; color: Theme.red; font.pixelSize: 18 }
    }
    HoverTooltip {
        target: recording
        show: recording.containsMouse
        text: [HyprState.recording ? "The screen is recorded or shared" : "",
               SystemStats.camera.length ? "Camera in use\n" + SystemStats.camera.join("\n") : ""].filter(Boolean).join("\n")
    }
}
