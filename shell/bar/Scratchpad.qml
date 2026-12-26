// Special workspaces with windows in them. Click one to show or hide it.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import ".." // Theme, HyprState, HyprActions

Row {
    id: root
    readonly property var pads: Hyprland.workspaces.values.filter(w => w.name.startsWith("special"))
        .map(w => ({ name: w.name, windows: Hyprland.toplevels.values.filter(t => t.workspace === w) })).filter(pad => pad.windows.length)
    readonly property bool available: pads.length > 0
    readonly property string monitor: root.QsWindow.window?.screen?.name ?? ""
    spacing: 8

    Repeater {
        model: ScriptModel { objectProp: "name"; values: root.pads }
        MouseArea {
            id: pad
            required property var modelData
            readonly property string title: modelData.name.replace(/^special:?/, "")
            readonly property bool shown: HyprState.special[root.monitor] === modelData.name
            implicitWidth: label.implicitWidth
            implicitHeight: Theme.pillHeight
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: HyprActions.scratchpad(title)
            PanelText {
                id: label
                anchors.centerIn: parent
                text: "\u{F0328} " + pad.modelData.windows.length
                color: pad.shown ? Theme.accent : Theme.foreground
                font.pixelSize: Theme.fontSize
            }
            HoverTooltip {
                target: pad
                show: pad.containsMouse
                text: ["Scratchpad" + (pad.title && pad.title !== "special" ? " " + pad.title : "")]
                    .concat(pad.modelData.windows.map(w => (w.title || w.wayland?.appId || "").slice(0, 72))).join("\n")
            }
        }
    }
}
