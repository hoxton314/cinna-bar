// What a device asks while pairing: to compare a code, enter it, or type it there.
pragma ComponentBehavior: Bound
import QtQuick
import ".." // Theme, BluetoothService

Rectangle {
    id: box
    readonly property var question: BluetoothService.question
    readonly property string prompt: question.prompt ?? ""
    readonly property string code: question.code ?? ""
    signal answered(var value)

    visible: !!prompt
    width: parent?.width ?? 0
    implicitHeight: content.implicitHeight + 24
    radius: 8
    color: Theme.pill
    onPromptChanged: if (prompt === "enter") { entry.clear(); entry.forceActiveFocus(); }

    Column {
        id: content
        x: 12
        y: 12
        width: parent.width - 24
        spacing: 10

        PanelText {
            width: parent.width
            wrapMode: Text.Wrap
            text: box.prompt === "confirm" ? "Does " + BluetoothService.name + " show this code?"
                : box.prompt === "enter" ? (box.question.digits ? "Enter the code that " + BluetoothService.name + " shows"
                    : "Enter the PIN of " + BluetoothService.name + ". It is often 0000 or 1234.")
                : "Type this code on " + BluetoothService.name + ", then Enter"
        }
        Row {
            visible: !!box.code
            spacing: 6
            Repeater {
                model: box.code.split("")
                PanelText {
                    required property int index
                    required property string modelData
                    text: modelData
                    // Digits that were typed already.
                    color: box.prompt === "type" && index < (box.question.typed ?? 0) ? Theme.green : Theme.bright
                    font.pixelSize: Theme.fontSize + 8
                    font.bold: true
                }
            }
        }
        Row {
            visible: box.prompt === "confirm"
            spacing: 8
            PopupButton { label: "Yes, pair"; filled: true; onClicked: box.answered(true) }
            PopupButton { label: "No"; tint: Theme.red; onClicked: box.answered(false) }
        }
        Row {
            visible: box.prompt === "enter"
            spacing: 8
            PanelField {
                id: entry
                placeholder: "Code"
                validator: RegularExpressionValidator { regularExpression: box.question.digits ? /\d{1,6}/ : /.{1,16}/ }
                onAccepted: box.answered(text)
            }
            PopupButton {
                height: 30
                label: "Pair"
                filled: true
                enabled: entry.acceptableInput
                opacity: enabled ? 1 : 0.4
                onClicked: box.answered(entry.text)
            }
        }
    }
}
