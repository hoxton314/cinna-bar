// What a panel is busy with, or what went wrong.
import QtQuick
import ".."

Rectangle {
    id: notice
    property string text: ""
    property bool error: false
    default property alias actions: buttons.data
    readonly property color tint: error ? Theme.red : Theme.yellow

    visible: !!text
    width: parent?.width ?? 0
    implicitHeight: Math.max(30, label.implicitHeight + 12)
    radius: 6
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.12)
    PanelText {
        id: label
        anchors { left: parent.left; right: buttons.left; margins: 10; verticalCenter: parent.verticalCenter }
        text: notice.text
        color: notice.tint
        wrapMode: Text.Wrap
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: 2; verticalCenter: parent.verticalCenter }
        spacing: 6
    }
}
