pragma Singleton

// The order of the tray icons and which of them are folded away, as dragged by
// the user. The same on every screen, and kept in tray.json.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray

Singleton {
    id: root
    property bool open: false     // the folded ones show
    property var order: []
    property var folded: []
    readonly property var items: arrange(SystemTray.items.values)
    readonly property var hidden: items.filter(item => folded.includes(name(item)))
    readonly property var shown: items.filter(item => !folded.includes(name(item)))

    // Electron gives all apps the same id.
    function name(item) { return /^chrome_status_icon/.test(item.id) ? item.id + " " + (item.tooltipTitle || item.title) : item.id; }
    // New ones go to the end.
    function arrange(items) {
        const place = item => (order.indexOf(name(item)) + order.length + 1) % (order.length + 1);
        return Array.from(items).sort((a, b) => place(a) - place(b));
    }
    // Put an icon at `index` in the row of the hidden and then the shown ones.
    function move(item, index, fold) {
        const names = hidden.concat(shown).map(name), moved = name(item), from = names.indexOf(moved);
        names.splice(index, 0, moved);
        names.splice(from < index ? from : from + 1, 1);
        // Apps that are not running keep their place in the list.
        order = names.concat(order.filter(old => !names.includes(old)));
        folded = folded.filter(old => old !== moved).concat(fold ? [moved] : []);
        file.setText(JSON.stringify({ order: order, folded: folded }));
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/cinna-bar/tray.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                root.order = saved.order;
                root.folded = saved.folded;
            } catch (e) { console.warn("Tray:", e.message); }
        }
    }
}
