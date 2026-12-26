pragma Singleton

// User settings: config.json merged over the defaults below. Saving the file
// applies it at once. Unknown keys and wrong types are ignored and reported in
// the bar. Also knows which optional tools and system services are installed.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property var defaults: ({
        // A nested list shares one pill, "|" is a divider inside it.
        modules: {
            left: ["workspaces", "media"],
            right: ["tray", ["scratchpad", "keyboard"], ["notifications", "displays", "awake", "power-profile"],
                    ["network", "|", "bluetooth", "|", "audio", "microphone", "recording"],
                    "batteries", "gpu", "cpu", "storage", "clock"]
        },
        screens: [],          // monitor names, empty for all of them
        workspaces: 5,        // always shown, others appear while they exist
        terminal: [],         // e.g. ["ghostty", "-e"], empty to detect one
        commands: {           // a string runs in the terminal, a list runs as is
            cpu: "btop",
            gpu: "nvtop",
            bluetooth: "bluetui",
            files: ["xdg-open"]   // the path is appended
        },
        clock: { time: "HH:mm", date: "ddd dd MMM" },
        holidays: { country: "", language: "" },  // from the locale, "none" to hide
        // First day of the week: "monday", "sunday" or "saturday", empty for the locale's.
        // Minutes to remind of an event ahead, 0 for never.
        calendar: { firstDay: "", reminder: 10 },
        displays: { main: "", order: [] },        // used by the layout presets
        theme: {
            background: "#1a1b26", foreground: "#a9b1d6", accent: "#7aa2f7", bright: "#c0caf5",
            cyan: "#7dcfff", green: "#9ece6a", yellow: "#e0af68", orange: "#ff9e64",
            red: "#f7768e", purple: "#bb9af7", gray: "#8a8eac", grayDark: "#565a6e",
            pill: "#232433", pillActive: "#7b9ff1", pillActiveText: "#141215",
            barHeight: 40, radius: 10, fontFamily: "JetBrainsMono Nerd Font", fontSize: 16
        }
    })
    // Smallest values that leave a readable bar. Zero is fine for the rest.
    readonly property var minimums: ({ barHeight: 20, fontSize: 8 })
    readonly property var choices: ({ firstDay: ["", "monday", "sunday", "saturday"] })
    readonly property var moduleNames: ["tray", "scratchpad", "keyboard", "notifications", "displays", "awake", "power-profile", "network",
        "bluetooth", "audio", "microphone", "recording", "batteries", "gpu", "cpu", "storage", "clock"]

    property var settings: defaults
    // Kept apart from `settings`, so that saving a colour does not rebuild the bar.
    property var modules: defaults.modules
    property var problems: []

    // The screens that get a bar. All of them if none of the listed is connected.
    readonly property var screens: {
        const listed = Quickshell.screens.filter(s => settings.screens.includes(s.name));
        return listed.length ? listed : Quickshell.screens;
    }

    function merge(base, user, path, errors) {
        const result = Object.assign({}, base);
        for (const key of Object.keys(user)) {
            const name = path + key;
            const old = base[key], value = user[key];
            const isMap = v => v !== null && typeof v === "object" && !Array.isArray(v);
            if (!(key in base)) errors.push("unknown setting " + name);
            else if (isMap(old) && isMap(value)) result[key] = merge(old, value, name + ".", errors);
            else if (path === "commands." ? !(typeof value === "string" || isList(value))
                     : name === "modules.right" ? !Array.isArray(value)
                     : Array.isArray(old) ? !isList(value) : typeof old !== typeof value || isMap(old) || isMap(value))
                errors.push("wrong type of " + name);
            else if (typeof old === "string" && old[0] === "#" && !/^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(value))
                errors.push(name + " is not a #rrggbb colour");
            else if (typeof old === "number" && !(Number.isInteger(value) && value >= (minimums[key] ?? 0) && value <= 200))
                errors.push(name + " is out of range (" + (minimums[key] ?? 0) + "–200)");
            else if (key in choices && !choices[key].includes(value))
                errors.push(name + " is not one of " + choices[key].filter(Boolean).join(", "));
            else result[key] = value;
        }
        return result;
    }
    function isList(value) { return Array.isArray(value) && value.every(v => typeof v === "string"); }

    function apply(text) {
        const errors = [];
        let user = {};
        if (text.trim()) {
            try {
                user = JSON.parse(text);
                if (user === null || typeof user !== "object" || Array.isArray(user)) throw new Error("expected { }");
            } catch (e) {
                // Most likely a half-edited file. Keep the settings in use.
                problems = ["config.json: " + e.message];
                return;
            }
        }
        const next = merge(defaults, user, "", errors);
        const known = (names, allowed) => names.filter(name => {
            const ok = Array.isArray(name) || allowed.includes(name);
            if (!ok) errors.push("unknown module " + name);
            return ok;
        });
        next.modules = {
            left: known(next.modules.left, ["workspaces", "media"]),
            right: known(next.modules.right, moduleNames)
                .map(m => Array.isArray(m) ? known(m, moduleNames.concat("|")) : m)
        };
        settings = next;
        if (JSON.stringify(next.modules) !== JSON.stringify(modules)) modules = next.modules;
        problems = errors;
    }
    onProblemsChanged: problems.forEach(problem => console.warn("Settings:", problem))

    FileView {
        id: file
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/cinna-bar/config.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.apply(text())
        onLoadFailed: root.apply("")
    }
    // A folder that does not exist cannot be watched, so a first config.json
    // would go unnoticed.
    Process {
        command: ["mkdir", "-p", file.path.slice(0, file.path.lastIndexOf("/"))]
        running: true
        onExited: {
            file.watchChanges = false;
            file.watchChanges = true;
        }
    }

    // Times in the panels are like the ones in the bar, with AM and PM or without.
    readonly property bool halfDays: /a/i.test(settings.clock.time.replace(/'[^']*'/g, ""))
    function time(date) { return Qt.formatTime(date, halfDays ? "h:mm AP" : "HH:mm"); }

    // --- Optional tools and services ----------------------------------------
    property var installed: []
    readonly property bool powerProfiles: has("net.hadess.PowerProfiles") || has("org.freedesktop.UPower.PowerProfiles")
    readonly property var wanted: ["uv", "makoctl", "gamemoded", "mangohudctl", "steam", "nvidia-settings", "ddcutil"]
        .concat(Object.keys(settings.commands).map(program))

    function has(name) { return installed.includes(name); }
    // What a command runs, for button labels and to hide the ones that are missing.
    function program(key) {
        const command = settings.commands[key];
        return typeof command === "string" ? command.trim().split(/\s+/)[0] : command[0] || "";
    }
    function label(key) {
        const command = settings.commands[key];
        return typeof command === "string" ? program(key) : command[command.length - 1] || "";
    }
    function open(key, ...args) {
        if (!has(program(key))) return;
        const command = settings.commands[key];
        Quickshell.execDetached(typeof command === "string"
            ? ["sh", Quickshell.shellPath("scripts/terminal.sh"), command, args.join(" ")].concat(settings.terminal)
            : command.concat(args));
    }

    Process {
        id: detect
        property var looked: null
        // Not a binding: that would still hold the old names in onWantedChanged.
        function look() {
            looked = root.wanted;
            command = ["sh", Quickshell.shellPath("scripts/detect.sh")].concat(looked);
            running = true;
        }
        Component.onCompleted: look()
        onExited: if (looked !== root.wanted) look()
        stdout: StdioCollector { onStreamFinished: root.installed = text.trim().split("\n") }
    }
    onWantedChanged: if (!detect.running) detect.look()
}
