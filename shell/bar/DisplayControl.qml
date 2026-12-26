pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "DisplayLayout.js" as Layout

MouseArea {
    id: control
    implicitWidth: 18
    implicitHeight: Theme.pillHeight
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onClicked: PopupService.toggle(menu)
    PanelText { anchors.centerIn: parent; text: "\u{F0379}"; font.pixelSize: 16; color: menu.pending ? Theme.orange : Theme.foreground }
    PanelShortcut { item: control; names: ["displays"]; onPressed: PopupService.toggle(menu) }
    HoverTooltip { target: control; show: control.containsMouse && !menu.visible
                   text: "Displays" + (control.brightness ? " · brightness " + control.brightness + "%" : "") }

    // The wheel dims a laptop's own panel.
    property int brightness: 0
    property int nudges: 0
    property bool dimmable: true
    StepWheel {
        onStep: direction => {
            if (!control.dimmable) return;
            control.nudges -= direction;
            control.nudge();
        }
    }
    function nudge() {
        if (nudger.running || !nudges) return;
        nudger.command = ["python3", menu.script, "nudge", JSON.stringify(nudges * 5)];
        nudges = 0;
        nudger.running = true;
    }
    Process {
        id: nudger
        stdout: StdioCollector {
            onStreamFinished: {
                const done = JSON.parse(text);
                if (done.value) control.brightness = done.value;
                else if (!done.error) control.dimmable = false;
            }
        }
        onExited: Qt.callLater(control.nudge)
    }

    PanelPopup {
        id: menu
        anchorItem: control
        implicitWidth: 476
        property var rows: []
        property var connected: [] // as last reported, `rows` is what is being edited
        property var saved: ({})
        property var lights: ({})
        property string pending: ""
        property double expires: 0
        property string error: ""
        property int seconds: 0
        readonly property string script: Quickshell.shellPath("scripts/displays.py")
        onVisibleChanged: if (visible) {
            send("list");
            lights = {};
            detect.running = true;
        }
        function send(action, value = null) {
            if (job.running) { error = "Display busy · try again"; return; }
            error = "";
            job.command = ["python3", script, action, action === "revert" ? value : JSON.stringify(value)];
            job.running = true;
        }
        function scalesFor(mode) {
            const size = mode.split("@")[0].split("x").map(n => Number(n));
            return [1, 1.25, 1.5, 1.75, 2].filter(s =>
                size.length === 2 && size.every(n => n > 0 && Number.isInteger(n / s)));
        }
        function updateOutput(index, changes) {
            if (changes.mode && !scalesFor(changes.mode).includes(rows[index].scale))
                changes.scale = 1;
            rows = Layout.change(rows, index, changes);
        }
        // Latest level per I2C bus. Sliders moved while a write is in flight wait.
        property var levels: ({})
        function light(bus, value, maximum) {
            levels[bus] = [bus, value, maximum];
            dim();
        }
        function dim() {
            const bus = Object.keys(levels)[0];
            if (dimmer.running || bus === undefined) return;
            dimmer.command = ["python3", script, "light", JSON.stringify(levels[bus])];
            delete levels[bus];
            dimmer.running = true;
        }
        Process {
            id: dimmer
            stdout: StdioCollector { onStreamFinished: if (text.includes('"error"')) menu.error = "Brightness change failed" }
            onExited: Qt.callLater(menu.dim)
        }
        function preset(name) {
            if (!connected.length) return;
            if (saved[name]) { rows = Layout.fit(saved[name], connected); return; }
            const { main: wanted, order } = Config.settings.displays;
            const rank = r => order.includes(r.name) ? order.indexOf(r.name) : order.length;
            const pixels = r => r.mode.split("@")[0].split("x").reduce((w, h) => w * h);
            let next = connected.slice().sort((a, b) => rank(a) - rank(b));
            const main = (next.find(r => r.name === wanted) || next.reduce((a, b) => pixels(b) > pixels(a) ? b : a)).name;
            for (let i = 0; i < next.length; i++) {
                const r = next[i];
                // The fastest mode at the resolution in use.
                const rate = mode => Number(mode.split("@")[1]);
                next = Layout.change(next, i, {
                    brightness: name === "Evening" ? 25 : name === "Cinema" ? 35 : r.name === main ? 75 : 50,
                    enabled: name === "Work" || name === "Evening" || r.name === main,
                    mode: r.modes.filter(m => m.split("@")[0] === r.mode.split("@")[0])
                        .reduce((a, b) => rate(b) > rate(a) ? b : a, r.mode)
                });
            }
            rows = order.length ? Layout.line(next) : next;
        }
        Process {
            id: detect
            command: ["python3", menu.script, "lights", "null"]
            stdout: StdioCollector { onStreamFinished: menu.lights = JSON.parse(text).lights || ({}) }
        }
        Process {
            id: job
            stdout: StdioCollector {
                onStreamFinished: {
                    const d = JSON.parse(text);
                    if (d.error) { menu.error = d.error; return; }
                    if (d.lights) menu.lights = d.lights;
                    if (d.saved) menu.saved = d.saved;
                    if (d.rows) {
                        menu.rows = menu.connected = d.rows;
                        menu.expires = d.expires;
                        menu.pending = d.pending;
                    }
                    if (["keep","revert"].includes(job.command[2])) Qt.callLater(() => menu.send("list"));
                }
            }
        }
        Timer {
            interval: 500; repeat: true; running: menu.visible && !!menu.pending && !job.running
            triggeredOnStart: true
            onTriggered: {
                menu.seconds = Math.max(0, Math.ceil(menu.expires - Date.now()/1000));
                if (!menu.seconds && Date.now()/1000 > menu.expires + 1) menu.send("list");
            }
        }
        panel: Column {
            width: menu.implicitWidth - 28
            spacing: 10
            PanelHeader { title: "Displays" }
            Row {
                spacing: 6
                Repeater {
                    model: ["Work","Gaming","Cinema","Evening"]
                    PopupButton {
                        required property string modelData
                        label: modelData
                        width: 107; enabled: !menu.pending && !job.running
                        onClicked: menu.preset(modelData)
                    }
                }
            }
            Repeater {
                model: menu.rows
                Rectangle {
                    id: card
                    required property var modelData
                    required property int index
                    readonly property var scales: menu.scalesFor(modelData.mode)
                    readonly property var light: menu.lights[modelData.name]
                    enabled: !menu.pending
                    width: 448
                    height: content.implicitHeight + 20
                    color: Theme.pill
                    radius: 8
                    Column {
                        id: content
                        x: 10; y: 10; spacing: 6
                        Row {
                            spacing: 8
                            PanelText { width: card.index > 0 ? 326 : 378; height: 24; text: [card.modelData.name, card.modelData.model].filter(t => t).join(" · "); color: Theme.bright }
                            PopupButton {
                                width: 44; label: "←"; visible: card.index > 0
                                onClicked: menu.rows = Layout.moveUp(menu.rows, card.index)
                            }
                            PopupSwitch {
                                checked: card.modelData.enabled
                                onToggled: menu.updateOutput(card.index, {enabled: !checked})
                            }
                        }
                        Row {
                            visible: card.modelData.enabled
                            spacing: 6
                            PopupButton {
                                width: 256
                                label: card.modelData.mode + " Hz  ▾"
                                onClicked: { scaleOptions.visible = false; modes.visible = !modes.visible; }
                            }
                            PopupButton {
                                width: 164
                                visible: card.scales.length > 1
                                label: "Scale " + card.modelData.scale + "×  ▾"
                                onClicked: { modes.visible = false; scaleOptions.visible = !scaleOptions.visible; }
                            }
                            PanelText {
                                visible: card.scales.length <= 1
                                width: 164; height: 26
                                horizontalAlignment: Text.AlignHCenter
                                text: "Scale " + card.modelData.scale + "×"
                                color: Theme.gray
                            }
                        }
                        Row {
                            id: scaleOptions
                            visible: false
                            spacing: 6
                            Repeater {
                                model: card.scales
                                PopupButton {
                                    required property real modelData
                                    width: (434 / card.scales.length) - 6
                                    label: modelData + "×"
                                    filled: card.modelData.scale === modelData
                                    onClicked: {
                                        scaleOptions.visible = false;
                                        menu.updateOutput(card.index, {scale: modelData});
                                    }
                                }
                            }
                        }
                        ListView {
                            id: modes
                            width: 426; height: 110; clip: true; visible: false
                            model: visible ? card.modelData.modes : []
                            delegate: PopupButton {
                                required property string modelData
                                width: 420; height: 26; label: modelData + " Hz"
                                onClicked: { modes.visible = false; menu.updateOutput(card.index, {mode: modelData}); }
                            }
                        }
                        Row {
                            visible: card.modelData.enabled && !!card.light
                            spacing: 8
                            PanelText { text: "Brightness"; height: 24 }
                            PanelSlider {
                                id: slider
                                width: 266; to: 100; stepSize: 1
                                value: card.modelData.brightness ?? card.light?.value ?? 0
                                onMoved: settle.restart()
                                Timer {
                                    id: settle
                                    interval: 350
                                    onTriggered: if (card.light) {
                                        card.light.value = slider.value;
                                        menu.rows[card.index].brightness = slider.value;
                                        menu.light(card.light.bus, slider.value, card.light.maximum);
                                    }
                                }
                            }
                            PanelText { height: 24; text: Math.round(slider.value) + "%" }
                        }
                    }
                }
            }
            PanelText { visible: !!menu.error; color: Theme.orange; text: menu.error }
            Row {
                visible: !menu.pending
                enabled: !job.running
                spacing: 6
                PopupButton { label: "Preview 20s"; filled: true; onClicked: { save.visible = false; menu.send("apply", {rows:menu.rows}); } }
                PopupButton { label: "Reset"; onClicked: menu.send("list") }
                PopupButton { label: "Save as…"; onClicked: save.visible = !save.visible }
                PanelText { visible: detect.running; text: "Brightness…"; height: 26 }
            }
            Row {
                id: save
                visible: false
                spacing: 5
                Repeater {
                    model: ["Work","Gaming","Cinema","Evening"]
                    PopupButton {
                        required property string modelData
                        label: modelData
                        enabled: !job.running
                        onClicked: { menu.send("save", {name:modelData, rows:menu.rows.map(r => Object.assign({}, r, {brightness:r.brightness ?? menu.lights[r.name]?.value}))}); save.visible = false; }
                    }
                }
            }
            Row {
                visible: save.visible && Object.keys(menu.saved).length > 0
                spacing: 5
                PanelText { text: "Back to default"; height: 26; width: 118 }
                Repeater {
                    model: Object.keys(menu.saved)
                    ConfirmButton {
                        required property string modelData
                        actionText: modelData
                        enabled: !job.running
                        onConfirmed: menu.send("forget", modelData)
                    }
                }
            }
            Row {
                visible: !!menu.pending
                enabled: !job.running
                spacing: 8
                PanelText { text: job.running ? "Applying…" : "Reverting in " + menu.seconds + "s"; height: 26; color: Theme.orange }
                PopupButton { label: "Keep"; filled: true; onClicked: menu.send("keep", menu.pending) }
                PopupButton { label: "Revert"; onClicked: menu.send("revert", menu.pending) }
            }
        }
    }
}
