pragma Singleton

// Keeps the screen on. Each bar holds the inhibitor for it, see Bar.qml, so the
// idle daemon neither turns the screen off, locks nor suspends meanwhile.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property bool on: false
    property double until: 0 // in milliseconds, 0 for no end

    function start(minutes = 0) {
        until = minutes ? Date.now() + minutes * 60000 : 0;
        on = true;
    }
    function toggle() {
        if (on) on = false;
        else start();
    }
    IpcHandler {
        target: "awake"
        function toggle(): void { root.toggle(); }
    }
    Timer { // Wall clock, so that it also ends after a suspend.
        repeat: true
        running: root.on && root.until > 0
        interval: 5000
        onTriggered: if (Date.now() >= root.until) root.on = false
    }
}
