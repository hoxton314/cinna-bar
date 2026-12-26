// A panel under an item of the bar. Escape or a click outside closes it. Tab and
// the arrow keys go through its controls, Enter and Space press them.
import QtQuick
import Quickshell
import ".."
import "PanelFocus.js" as Focus

PopupWindow {
    id: popup
    property Item anchorItem: null
    required property Item panel
    property int margin: 14
    property Item firstFocus: null // gets the keyboard when the panel opens
    // Give the keyboard back to the panel, after a text field in it is done.
    function focusPanel() { (firstFocus?.visible ? firstFocus : frame).forceActiveFocus(); }

    function step(dx, dy) {
        const controls = Focus.controls(frame);
        const rects = controls.map(c => c.mapToItem(frame, 0, 0, c.width, c.height));
        const target = controls[Focus.next(rects, controls.indexOf(frame.focused), dx, dy)];
        if (target) target.forceActiveFocus(Qt.TabFocusReason);
    }
    // Scroll the lists around a control until it can be seen.
    function reveal(item) {
        for (let list = item?.parent; list && list !== frame; list = list.parent) {
            if (list.contentY === undefined || !list.contentItem) continue;
            const y = item.mapToItem(list.contentItem, 0, 0).y;
            if (y < list.contentY) list.contentY = y;
            else if (y + item.height > list.contentY + list.height) list.contentY = y + item.height - list.height;
        }
    }

    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? anchorItem.width / 2 : 0
    anchor.rect.y: anchorItem ? anchorItem.height + 10 : 0
    anchor.gravity: Edges.Bottom
    implicitWidth: 406
    implicitHeight: panel.implicitHeight + 2 * margin
    visible: false
    color: "transparent"
    grabFocus: true
    onVisibleChanged: if (visible) focusPanel()

    Rectangle {
        id: frame
        readonly property Item focused: Window.activeFocusItem
        // A control that goes away takes the focus with it, and Escape would do nothing.
        onFocusedChanged: {
            if (!focused || !focused.parent) Qt.callLater(() => { if (popup.visible && !frame.focused?.parent) popup.focusPanel(); });
            else popup.reveal(focused);
        }

        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.color: Theme.grayDark
        Keys.onEscapePressed: popup.visible = false
        Keys.onPressed: event => {
            const [dx, dy] = ({ [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] })[event.key] ?? [0, 0];
            // At the end of a text, left and right are not meant to leave the field.
            if (!dx && !dy || dx && focused?.cursorPosition !== undefined) return;
            event.accepted = true;
            popup.step(dx, dy);
        }
        Item {
            anchors.fill: parent
            anchors.margins: popup.margin
            children: [popup.panel]
        }
    }
}
