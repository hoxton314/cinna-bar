// Something in a panel to press, with the mouse or with Enter and Space. Only
// the keyboard gives it the focus, so the frame shows where the keys go.
import QtQuick
import ".." // Theme

MouseArea {
    id: control
    property real radius: 6

    activeFocusOnTab: true
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Keys.onPressed: event => {
        if (![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) return;
        event.accepted = true;
        if (!event.isAutoRepeat) control.clicked(null);
    }

    Rectangle {
        z: 1
        anchors.fill: parent
        visible: control.activeFocus
        radius: control.radius
        color: "transparent"
        border { width: 2; color: Theme.bright }
    }
}
