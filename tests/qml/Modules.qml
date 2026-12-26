// Everything in the bar and its panels, without the bar's window, see tests/test_qml.py.
import QtQuick
import Quickshell
import "." // Config
import "bar"

ShellRoot {
    id: root
    function loaders(item) {
        let found = [];
        for (const child of item.children) found = found.concat(child instanceof Module ? [child] : loaders(child));
        return found;
    }
    Item {
        id: host
        SystemPopup { anchorItem: host }
        Workspaces { bar: ({ screen: { name: "" } }) }
        Mpris { availableWidth: 600 }
        ModuleGroup {
            id: group
            modelData: Config.moduleNames
        }
    }
    Clock {
        id: clock
        visible: false
    }
    Timer {
        interval: 1500 // the helpers have sent their first readings
        running: true
        onTriggered: {
            Qt.callLater(() => Qt.exit(0)); // even if a line below fails
            const modules = root.loaders(group);
            if (modules.length !== Config.moduleNames.length) console.error("Modules:", modules.length);
            for (const module of modules)
                if (module.status !== Loader.Ready) console.error("Not loaded:", module.name);
            for (const [day, week] of [[new Date(2026, 0, 1), "01"], [new Date(2027, 0, 1), "53"], [new Date(2026, 11, 26), "52"]])
                if (clock.isoWeek(day) !== week) console.error("Week of", day, "is", clock.isoWeek(day));
            clock.expanded = true;
            if (clock.timeFormat !== "HH:mm:ss") console.error("Clock with seconds:", clock.timeFormat);
        }
    }
}
