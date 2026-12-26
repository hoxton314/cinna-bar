// The submap, the layout if there are several, and Caps Lock. Click to leave the
// submap, or for the next layout.
import QtQuick
import ".." // Theme, HyprState, SystemStats

MouseArea {
    id: keyboard
    readonly property bool several: HyprState.layouts.length > 1
    readonly property bool available: !!HyprState.submap || several || SystemStats.caps
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.pillHeight
    hoverEnabled: true
    cursorShape: HyprState.submap || several ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: {
        if (HyprState.submap) HyprActions.leaveSubmap();
        else if (several) HyprState.nextLayout();
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8
        PanelText { visible: !!HyprState.submap; text: "\u{F030C} " + HyprState.submap; color: Theme.orange; font.pixelSize: Theme.fontSize }
        PanelText { visible: keyboard.several; text: (HyprState.layouts[HyprState.layout] ?? "").toUpperCase(); font.pixelSize: Theme.fontSize }
        PanelText { visible: SystemStats.caps; text: "\u{F0632}"; color: Theme.yellow; font.pixelSize: Theme.fontSize }
    }
    HoverTooltip {
        target: keyboard
        show: keyboard.containsMouse
        text: [HyprState.submap ? "Submap " + HyprState.submap + " · click to leave" : "",
               keyboard.several ? HyprState.layoutName + (HyprState.submap ? "" : " · click for the next layout") : "",
               SystemStats.caps ? "Caps Lock is on" : ""].filter(Boolean).join("\n")
    }
}
