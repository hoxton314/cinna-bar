// The bar window for a single monitor. Anchored to the top edge, full width,
// reserves its height as an exclusive zone so tiled windows don't overlap it.
import Quickshell
import Quickshell.Wayland
import QtQuick
import ".." // Theme, Config

PanelWindow {
    id: bar
    function showStats(item, tab) { stats.open(item, tab); }
    SystemPopup { id: stats; anchorItem: rightSection }

    IdleInhibitor { window: bar; enabled: AwakeService.on }

    // Provided by Variants (the ShellScreen for this monitor).
    property var modelData
    screen: modelData

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "cinna-bar"

    anchors {
        top: true
        left: true
        right: true
    }

    implicitHeight: Theme.barHeight
    // Auto exclusion mode reserves `implicitHeight` since we anchor top/left/right.
    color: "transparent"

    Rectangle {
        anchors.fill: parent
        color: Theme.background

        Flickable {
            id: workspaceStrip
            x: 8
            width: Math.min(contentWidth, Math.max(0, rightSection.x - 16
                            - (media.visible ? media.width + 12 : 0)))
            height: parent.height
            contentWidth: spaces.visible ? spaces.implicitWidth : 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Workspaces {
                id: spaces
                visible: Config.modules.left.includes("workspaces")
                bar: bar
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Mpris {
            id: media
            enabled: Config.modules.left.includes("media")
            anchors.left: workspaceStrip.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            availableWidth: Math.max(0, rightSection.x - 32
                                     - Math.min(workspaceStrip.contentWidth, bar.width * 0.35))
        }

        // Right section
        Row {
            id: rightSection
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            PanelText {
                id: notice
                visible: Config.problems.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{F0026} config.json"
                color: Theme.orange
                HoverHandler { id: problem }
                HoverTooltip { target: notice; show: problem.hovered; text: Config.problems.join("\n") }
            }
            Repeater {
                model: Config.modules.right
                ModuleGroup {}
            }
        }
    }
}
