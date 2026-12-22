pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import ".."

PopupWindow {
    id: popup
    required property Item anchorItem
    anchor.item: anchorItem
    anchor.rect.x: anchorItem.width / 2
    anchor.rect.y: anchorItem.height + 10
    anchor.gravity: Edges.Bottom
    implicitWidth: 400
    implicitHeight: body.implicitHeight + 24
    visible: false
    color: "transparent"
    grabFocus: true

    onVisibleChanged: if (visible) body.forceActiveFocus()

    property int tab: 0
    onTabChanged: list.contentY = 0
    readonly property var nodes: visible ? Pipewire.nodes.values.filter(n => n.audio) : []
    PwObjectTracker { objects: popup.nodes }
    readonly property var groups: [
        nodes.filter(n => !n.isStream && n.isSink),
        nodes.filter(n => !n.isStream && !n.isSink),
        nodes.filter(n => n.isStream)
    ]
    readonly property int tabCount: groups.filter(group => group.length).length
    readonly property var entries: groups[tab]
    onGroupsChanged: {
        if (!groups[tab].length) {
            const first = groups.findIndex(group => group.length > 0);
            if (first >= 0) tab = first;
        }
    }

    AudioRoutes { id: available; opened: popup.visible; nodes: popup.nodes }

    component Label: Text {
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 3
        color: Theme.foreground
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    component Channel: Rectangle {
        id: channel
        required property var modelData
        readonly property var node: modelData
        readonly property var audio: node?.audio ?? null
        readonly property bool stream: node?.isStream ?? false
        readonly property bool input: !node?.isSink
        readonly property bool selected: !stream && node === (input ? Pipewire.defaultAudioSource : Pipewire.defaultAudioSink)
        readonly property color tint: input ? Theme.purple : Theme.green
        readonly property var props: node?.properties || ({})
        readonly property string title: (stream && props["application.name"]) || node?.description || node?.nickname || node?.name || ""
        readonly property string media: stream ? props["media.name"] || "" : ""
        width: channels.width
        height: 72
        radius: 8
        color: selected ? Qt.rgba(tint.r, tint.g, tint.b, 0.09) : Theme.pill
        border.color: selected ? Qt.rgba(tint.r, tint.g, tint.b, 0.45) : "transparent"

        MouseArea {
            id: select
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 36
            enabled: !channel.stream && !channel.selected && available.selectableIds.includes(channel.node?.id)
            hoverEnabled: enabled
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (channel.input) Pipewire.preferredDefaultAudioSource = channel.node;
                else Pipewire.preferredDefaultAudioSink = channel.node;
            }
            Label {
                anchors { left: parent.left; leftMargin: 12; right: status.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                text: channel.title + (channel.media && channel.media !== channel.title ? " · " + channel.media : "")
                color: select.containsMouse || channel.selected ? Theme.bright : Theme.foreground
                font.weight: Font.DemiBold
            }
            Label {
                id: status
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                text: channel.stream ? (channel.input ? "Recording" : "Playback")
                     : channel.selected ? "✓ Active" : select.enabled ? "Set active" : ""
                font.pixelSize: 11
                color: channel.selected || select.containsMouse || channel.stream ? channel.tint : Theme.gray
            }
        }

        PopupButton {
            id: mute
            x: 8
            y: 37
            width: 36
            tint: channel.audio?.muted ? Theme.red : channel.tint
            label: channel.input ? (channel.audio?.muted ? "\u{F036D}" : "\u{F036C}")
                                 : (channel.audio?.muted ? "\u{F075F}" : "\u{F057E}")
            onClicked: if (channel.audio) channel.audio.muted = !channel.audio.muted
        }
        Controls.Slider {
            id: slider
            anchors { left: mute.right; right: percent.left; margins: 10; verticalCenter: mute.verticalCenter }
            height: 30
            padding: 0
            stepSize: 0.01
            value: channel.audio?.volume ?? 0
            onMoved: if (channel.audio) channel.audio.volume = value
            background: Rectangle {
                y: (slider.height - height) / 2
                width: slider.width
                height: 6
                radius: 3
                color: Theme.grayDark
                Rectangle {
                    width: slider.visualPosition * parent.width
                    height: parent.height
                    radius: 3
                    color: channel.audio?.muted ? Theme.gray : channel.tint
                }
            }
            handle: Rectangle {
                x: slider.visualPosition * (slider.width - width)
                y: (slider.height - height) / 2
                width: 14
                height: 14
                radius: 7
                color: slider.pressed ? channel.tint : Theme.bright
            }
        }
        Label {
            id: percent
            anchors { right: parent.right; rightMargin: 12; verticalCenter: mute.verticalCenter }
            width: 42
            horizontalAlignment: Text.AlignRight
            text: Math.round((channel.audio?.volume ?? 0) * 100) + "%"
            color: channel.audio?.muted ? Theme.gray : Theme.bright
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.color: Theme.grayDark
        Column {
            id: body
            x: 12
            y: 12
            width: parent.width - 24
            spacing: 10
            focus: true
            Keys.onEscapePressed: popup.visible = false
            Label {
                height: 28
                leftPadding: 4
                text: "Sound"
                color: Theme.bright
                font.pixelSize: Theme.fontSize - 1
                font.weight: Font.DemiBold
            }
            Row {
                id: tabs
                visible: popup.tabCount > 0
                spacing: 8
                Repeater {
                    model: ["\u{F057E} Output", "\u{F036C} Input", "\u{F062E} Mixer"]
                    PopupButton {
                        required property string modelData
                        required property int index
                        visible: popup.groups[index].length > 0
                        width: visible ? (body.width - tabs.spacing * (popup.tabCount - 1)) / popup.tabCount : 0
                        label: modelData
                        filled: popup.tab === index
                        tint: [Theme.green, Theme.purple, Theme.accent][index]
                        onClicked: popup.tab = index
                    }
                }
            }
            Flickable {
                id: list
                width: parent.width
                height: Math.min(contentHeight, 390, (popup.screen?.height ?? 800) * 0.55)
                contentHeight: channels.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Controls.ScrollBar { width: 6 }
                Column {
                    id: channels
                    width: list.width - (list.contentHeight > list.height ? 8 : 0)
                    spacing: 6
                    Repeater {
                        model: popup.entries
                        Channel {}
                    }
                    Label {
                        visible: !popup.entries.length
                        width: parent.width
                        height: 72
                        horizontalAlignment: Text.AlignHCenter
                        color: Theme.gray
                        text: "No audio devices or streams"
                    }
                }
            }
        }
    }
}
