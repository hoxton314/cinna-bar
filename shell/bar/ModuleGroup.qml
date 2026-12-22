// Modules side by side. Those without a pill of their own get a shared one.
pragma ComponentBehavior: Bound
import QtQuick
import ".." // Theme

Pill {
    id: group

    required property var modelData // a module name or a list of them
    // Array.isArray() is false for lists that went through a Repeater.
    readonly property bool single: typeof modelData === "string"
    readonly property var names: single ? [modelData] : Array.from(modelData)
    readonly property bool framed: !single
        || !["tray", "batteries", "gpu", "cpu", "storage", "clock"].includes(modelData)
    // Which slots are in use. Set from the slots because Repeater.itemAt() does
    // not notify, and never read back from `visible`: children of a hidden pill
    // report false, so it would stay hidden for good.
    property var used: []

    visible: used.some((shown, i) => shown && names[i] !== "|")
    hpad: framed ? 12 : 0
    color: framed ? Theme.pill : "transparent"

    function update() {
        used = names.map((name, i) => !!slots.itemAt(i)?.shown);
    }
    // A divider needs something before it, and after it up to the next divider.
    function divides(index) {
        const filled = i => names[i] !== "|" && used[i];
        const next = names.indexOf("|", index + 1);
        return names.some((n, i) => i < index && filled(i))
            && names.some((n, i) => i > index && (next < 0 || i < next) && filled(i));
    }

    Repeater {
        id: slots
        model: group.names
        Module {
            required property string modelData
            required property int index
            name: modelData
            visible: shown && (name !== "|" || group.divides(index))
            anchors.verticalCenter: parent?.verticalCenter
            onShownChanged: Qt.callLater(group.update)
            Component.onCompleted: Qt.callLater(group.update)
        }
    }
}
