// What mako has shown lately. A click opens the app of one that still waits.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".." // Theme, SystemStats

Column {
    id: root
    property var rows: []
    signal opened()

    width: parent?.width ?? 0
    spacing: 6

    Item {
        width: parent.width
        height: 26
        PanelSection { anchors.verticalCenter: parent.verticalCenter; text: root.rows.length ? "Notifications" : "No notifications yet" }
        PopupButton {
            anchors.right: parent.right
            visible: root.rows.length > 0
            label: "Clear all"
            tint: Theme.gray
            onClicked: SystemStats.notify("clear")
        }
    }
    Flickable {
        width: parent.width
        visible: root.rows.length > 0
        height: Math.min(contentHeight, 300)
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: list
            width: parent.width
            spacing: 4
            Repeater {
                model: ScriptModel { objectProp: "key"; values: root.rows }
                Pressable {
                    id: row
                    required property var modelData
                    readonly property bool usable: modelData.open && modelData.action
                    width: list.width
                    height: words.implicitHeight + 16
                    cursorShape: usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (usable) {
                        SystemStats.notify("invoke " + modelData.key);
                        root.opened();
                    }
                    Keys.onDeletePressed: remove.clicked(null)

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: row.modelData.open ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12) : Theme.pill
                    }
                    Column {
                        id: words
                        x: 10
                        y: 8
                        width: parent.width - 20
                        spacing: 2
                        PanelText {
                            width: parent.width - 30
                            text: [Config.time(new Date(row.modelData.time * 1000)), row.modelData.app,
                                   row.modelData.open ? "waiting" : ""].filter(Boolean).join(" · ")
                            color: Theme.gray
                            font.pixelSize: Theme.fontSize - 5
                        }
                        PanelText {
                            width: parent.width - 30
                            visible: !!text
                            text: row.modelData.title
                            color: row.modelData.urgent ? Theme.red : Theme.bright
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                        }
                        PanelText {
                            width: parent.width
                            visible: !!text
                            text: row.modelData.body
                            font.pixelSize: Theme.fontSize - 4
                            wrapMode: Text.Wrap
                            maximumLineCount: 4
                        }
                    }
                    PopupButton {
                        id: remove
                        anchors { right: parent.right; top: parent.top; margins: 5 }
                        width: 26
                        height: 22
                        label: "×"
                        tint: Theme.gray
                        onClicked: SystemStats.notify("dismiss " + row.modelData.key)
                    }
                }
            }
        }
    }
}
