pragma Singleton

// Resolves a Hyprland window `class` to a real freedesktop icon path.
//
// Primary source is an automatic class/app-id -> icon-name map built from the
// system's .desktop files at startup (scripts/app-icons.py) — the same thing an
// app launcher does. We scan the files ourselves because Quickshell's
// DesktopEntries comes up empty in this session. The icon NAME is then resolved
// to a path via Quickshell.iconPath (icon theme + /usr/share/pixmaps).
//
// Resolution order (first that resolves wins): scanned map -> manual override
// (for apps with no/wrong desktop entry) -> the class name itself -> generic.
// A class the map doesn't know triggers one rescan, so apps installed after the
// bar started still get their icon without restarting qs.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // class/app-id (lowercased) -> icon name, scanned from .desktop files.
    property var classMap: ({})
    // icon name -> absolute file (hicolor/pixmaps), for names the Qt theme misses.
    property var fileMap: ({})

    // Classes that already caused a rescan — each unknown class rescans once.
    property var rescanned: ({})

    function rescan(c) {
        if (rescanned[c])
            return;
        rescanned[c] = true;
        Qt.callLater(() => { if (!scan.running) scan.running = true; });
    }

    Process {
        id: scan
        command: ["python3", Quickshell.shellPath("scripts/app-icons.py")]
        running: true
        stdout: StdioCollector {
            id: col
            onStreamFinished: {
                try {
                    const r = JSON.parse(col.text);
                    root.fileMap = r.files || {};
                    root.classMap = r.icons || {};
                } catch (e) {
                    // keep empty map; resolve() falls back to name guessing
                }
            }
        }
    }

    // Manual hints for classes the scan can't cover (no desktop entry, or the
    // window class doesn't match any StartupWMClass/id).
    readonly property var overrides: ({
        "zen": "zen-browser",
        "zen-browser": "zen-browser",
        "alacritty": "Alacritty",
        "wezterm": "org.wezfurlong.wezterm",
        "code-oss": "vscode",
        "vesktop": "discord"
    })

    readonly property string fallbackIcon: "application-x-executable"

    // Icon for a window: its class first, then the process's executable name
    // (exe) — catches windows whose class is arbitrary, e.g. a Godot game run
    // from the editor takes the project name as its class.
    function resolve(wclass, exe) {
        return lookup(wclass) || lookup(exe) || Quickshell.iconPath(fallbackIcon);
    }

    // Icon path for a class/app-id, or "" if nothing resolves.
    function lookup(wclass) {
        if (!wclass)
            return "";

        const c = wclass.toLowerCase();
        const candidates = [];

        if (classMap[c]) candidates.push(classMap[c]); // scanned (authoritative)
        else if (Object.keys(classMap).length) rescan(c); // maybe installed since startup
        const o = overrides[c];
        if (o) candidates.push(o[0] === "@" ? classMap[o.slice(1)] : o); // manual hint ("@key" = alias into the map)
        // Steam games: window class steam_app_<id>, icon steam_icon_<id>.
        const steam = c.match(/^steam_app_(\d+)$/);
        if (steam) candidates.push("steam_icon_" + steam[1]);
        // Reverse-DNS app-ids can differ from the desktop id in the last
        // segment (org.godotengine.Editor vs org.godotengine.Godot) — walk the
        // class's dotted prefixes against the scanned map.
        const parts = c.split(".");
        while (parts.length > 2) {
            parts.pop();
            const hit = classMap[parts.join(".")];
            if (hit) candidates.push(hit);
        }
        candidates.push(wclass);                         // class as-is (e.g. "Alacritty")
        candidates.push(c);                              // lowercased class

        for (const name of candidates) {
            if (!name) continue;
            if (name[0] === "/") return "file://" + name; // Icon= can be an absolute path
            const p = Quickshell.iconPath(name, true); // check=true: "" if missing
            if (p) return p;
            if (fileMap[name]) return "file://" + fileMap[name];
        }
        return "";
    }
}
