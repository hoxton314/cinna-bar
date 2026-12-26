// Opens a panel for `cinna-bar toggle`, in the bar of the focused monitor. Files
// that use it have to import Quickshell, or `item` has no QsWindow.
import QtQuick
import Quickshell
import ".." // PopupService

Connections {
    required property Item item // where the panel hangs, tells the monitor
    required property var names
    signal pressed(string name)

    target: PopupService
    function onRequested(monitor, name) {
        if (!names.includes(name) || !item.visible || monitor !== item.QsWindow.window?.screen?.name) return;
        PopupService.answered = true;
        pressed(name);
    }
}
