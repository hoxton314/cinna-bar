// One real application icon image, resolved from a Hyprland toplevel's class.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import ".." // AppIcons singleton

Item {
    id: root

    // HyprlandToplevel for the window this icon represents.
    required property var toplevel
    property int size: 18

    implicitWidth: size
    implicitHeight: size

    // Prefer the reactive Wayland app_id: a freshly-opened window's lastIpcObject
    // can briefly lack its class, and that stale value would latch the icon to
    // the generic fallback. The Wayland app_id arrives via protocol and updates
    // the binding when ready. Fall back to the IPC class for anything without a
    // wayland handle.
    readonly property string wclass: {
        const w = toplevel ? toplevel.wayland : null;
        if (w && w.appId)
            return w.appId;
        const o = toplevel ? toplevel.lastIpcObject : null;
        if (o)
            return o.class || o.initialClass || "";
        return "";
    }

    // Executable name (/proc/<pid>/comm), fetched only when the class alone
    // doesn't resolve to an icon.
    property string exe: ""
    readonly property int pid: {
        const o = toplevel ? toplevel.lastIpcObject : null;
        return o && o.pid > 0 ? o.pid : 0;
    }

    // lastIpcObject is only filled after a refresh; ask for one if we need the pid.
    readonly property bool needExe: root.exe === "" && AppIcons.lookup(root.wclass) === ""
    onNeedExeChanged: if (needExe && pid === 0) Hyprland.refreshToplevels()
    Component.onCompleted: if (needExe && pid === 0) Hyprland.refreshToplevels()

    Process {
        running: root.needExe && root.pid > 0
        command: ["cat", "/proc/" + root.pid + "/comm"]
        stdout: StdioCollector {
            onStreamFinished: root.exe = text.trim()
        }
    }

    // Must stay synchronous: an async image://icon load runs QIcon::fromTheme on
    // Qt's pixmap-reader thread, racing AppIcons.lookup()'s GUI-thread theme
    // lookups inside the non-thread-safe QIconLoader — segfaults at login when
    // many windows appear at once.
    IconImage {
        anchors.fill: parent
        source: AppIcons.resolve(root.wclass, root.exe)
    }
}
