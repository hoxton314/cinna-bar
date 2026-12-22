import QtQuick
import ".."

TextInput {
    color: Theme.bright; width: 178; height: 28; clip: true
    verticalAlignment: TextInput.AlignVCenter
    leftPadding: 6
    Rectangle { anchors.fill: parent; z: -1; color: Theme.pill; radius: 5 }
}
