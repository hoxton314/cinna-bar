import QtQuick
import ".."

PopupButton {
    id: root
    property string actionText: "Forget"
    property bool armed: false
    signal confirmed()
    label: armed ? "Confirm?" : actionText
    tint: Theme.red
    onVisibleChanged: armed = false
    onClicked: {
        if (armed) { armed = false; confirmed(); }
        else { armed = true; expiry.restart(); }
    }
    Timer { id: expiry; interval: 3500; onTriggered: root.armed = false }
}
