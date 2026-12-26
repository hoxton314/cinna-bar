// A line of text to fill in. A secret one shows dots, and an eye to look at it.
import QtQuick
import ".."

TextInput {
    id: field
    property string placeholder: ""
    property bool secret: false
    property bool revealed: false

    width: 178
    height: 30
    clip: true
    activeFocusOnTab: true
    leftPadding: 9
    rightPadding: secret ? 34 : 9
    verticalAlignment: TextInput.AlignVCenter
    color: Theme.bright
    selectionColor: Theme.accent
    selectedTextColor: Theme.pillActiveText
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 2
    echoMode: secret && !revealed ? TextInput.Password : TextInput.Normal
    onVisibleChanged: revealed = false

    Rectangle {
        anchors.fill: parent
        z: -1
        radius: 6
        color: Theme.pill
        border.color: field.activeFocus ? Theme.accent : Theme.grayDark
    }
    PanelText {
        x: field.leftPadding
        width: field.width - field.leftPadding - field.rightPadding
        height: field.height
        visible: !field.text && !field.activeFocus
        text: field.placeholder
        color: Theme.gray
        font.pixelSize: field.font.pixelSize
    }
    MouseArea {
        visible: field.secret
        anchors.right: parent.right
        width: 34
        height: parent.height
        cursorShape: Qt.PointingHandCursor
        onClicked: field.revealed = !field.revealed
        PanelText {
            anchors.centerIn: parent
            text: field.revealed ? "\u{F0209}" : "\u{F0208}"
            color: Theme.gray
            font.pixelSize: Theme.fontSize - 2
        }
    }
}
