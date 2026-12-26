// Edits config.json step by step and waits for the bar to notice, see tests/test_qml.py.
import QtQuick
import Quickshell
import Quickshell.Io
import "." // Config

ShellRoot {
    id: root
    readonly property var steps: [
        ["the first file", { clock: { time: "h:mm" } },
            () => Config.settings.clock.time === "h:mm" && Config.settings.clock.date === "ddd dd MMM"],
        ["values that make no sense", { theme: { barHeight: 0, fontSize: 7, radius: 0, accent: "red" }, nope: 1 },
            () => Config.problems.length === 4 && Config.settings.theme.barHeight === 40 && Config.settings.theme.radius === 0],
        ["half an edit", "{ \"clock\"",
            () => Config.problems.length === 1 && Config.settings.theme.radius === 0],
        ["modules", { modules: { right: ["clock", "nope", ["audio", "|", "nope"]] } },
            () => JSON.stringify(Config.modules.right) === '["clock",["audio","|"]]' && Config.problems.length === 2],
        ["a new command", { terminal: ["record", "terminal"], commands: { cpu: "missing", files: "record files" } },
            () => Config.has("record") && !Config.has("missing") && Config.label("files") === "record"]
    ]
    property int step: -1

    function next() {
        if (++step === steps.length) {
            Config.open("cpu");
            Config.open("files", "/run/media/My stick");
            Qt.exit(0);
            return;
        }
        const [name, content] = steps[step];
        console.log("Step:", name);
        // The bar makes the folder and then watches it. A new file takes the place of the old one, as in most editors.
        Quickshell.execDetached(["sh", "-c", `until [ -d "$2" ]; do sleep 0.1; done; sleep 0.1
            printf %s "$1" > "$2/new" && mv "$2/new" "$2/config.json"`, "sh",
            typeof content === "string" ? content : JSON.stringify(content), Quickshell.env("XDG_CONFIG_HOME") + "/cinna-bar"]);
    }
    Component.onCompleted: if (!Config.problems.length) next() // a singleton starts at its first use
    Timer {
        interval: 20
        repeat: true
        running: root.step >= 0
        onTriggered: if (root.steps[root.step][2]()) root.next()
    }
}
