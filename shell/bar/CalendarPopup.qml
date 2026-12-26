pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import ".."

PanelPopup {
    id: popup
    property date selected: new Date()
    readonly property date first: new Date(selected.getFullYear(), selected.getMonth(), 1, 12)
    readonly property date start: new Date(first.getFullYear(), first.getMonth(), 1 - (first.getDay() + 6) % 7, 12)
    readonly property string startKey: key(start)
    property var agenda: ({}) // not `data`, which is the window's default property
    property string error: ""
    property bool editing: false
    readonly property var events: agenda.events || []
    readonly property var days: agenda.holidays || ({})
    readonly property var schedule: {
        const date = key(selected);
        const rows = events.filter(e => e.day === date);
        if (days[date]) rows.unshift({ time: "Holiday", title: days[date] });
        return rows;
    }
    // Feeds name a colour of the theme, Google sends its own.
    function tint(color) { return Theme[color] ?? color; }
    function key(d) { return Qt.formatDate(d, "yyyy-MM-dd"); }
    function day(i) { return new Date(start.getFullYear(), start.getMonth(), start.getDate() + i, 12); }
    function shift(n) { selected = new Date(first.getFullYear(), first.getMonth() + n, 1, 12); }
    property var draft: null
    property date now: new Date()
    readonly property var writers: (agenda.sources || []).filter(s => s.writer)
    Timer { running: popup.visible; repeat: true; triggeredOnStart: true; interval: 10000; onTriggered: popup.now = new Date() }
    function edit(row) {
        editing = false;
        draft = row;
        titleField.text = row.title || "";
        begin.text = row.begin || key(selected) + " 09:00";
        finish.text = row.finish || key(selected) + " 10:00";
        titleField.forceActiveFocus();
    }
    function load(action, payload = {}) {
        if (loader.running) return;
        if (!Config.has("uv")) { error = "Install uv for holidays and events"; return; }
        error = "";
        loader.payload = JSON.stringify(payload);
        loader.command = ["uv", "run", "--frozen", "--script", Quickshell.shellPath("scripts/agenda.py"),
                          startKey, action, Config.settings.holidays.country, Config.settings.holidays.language];
        loader.running = true;
    }
    Connections {
        target: GooglePairing
        function onConnected() { if (popup.visible) debounce.restart(); }
    }
    onStartKeyChanged: if (visible) debounce.restart()
    onVisibleChanged: {
        editing = false; draft = null;
        url.clear();
        if (visible) {
            selected = new Date();
            debounce.restart();
        }
    }
    Timer {
        id: debounce
        interval: 150
        onTriggered: {
            if (!popup.visible) return;
            if (loader.running) restart();
            else popup.load("list");
        }
    }
    Timer { interval: 900000; repeat: true; running: popup.visible && !!popup.agenda.connected; onTriggered: popup.load("list") }
    Process {
        id: loader
        stdinEnabled: true
        property string payload
        onStarted: { write(payload + "\n"); payload = ""; }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    popup.agenda = d;
                    popup.error = d.error;
                    if (d.written) popup.draft = null;
                    if (popup.visible && d.start !== popup.startKey) debounce.restart();
                } catch (e) { popup.error = "Calendar helper unavailable"; }
            }
        }
    }
    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 10
        Row {
            spacing: 6
            PanelText {
                width: 202
                height: 26
                text: Qt.formatDate(popup.first, "MMMM yyyy")
                color: Theme.bright
                font.pixelSize: 17
                font.bold: true
            }
            PopupButton { width: 40; label: "‹"; onClicked: popup.shift(-1) }
            PopupButton { width: 78; label: "Today"; onClicked: popup.selected = new Date() }
            PopupButton { width: 40; label: "›"; onClicked: popup.shift(1) }
        }
        Grid {
            visible: !popup.editing && !popup.draft
            columns: 8
            spacing: 2
            StepWheel { onStep: direction => popup.shift(direction) }
            Repeater {
                model: ["W", "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                PanelText {
                    required property int index
                    required property string modelData
                    text: modelData
                    width: index ? 48 : 28
                    horizontalAlignment: Text.AlignHCenter
                    color: index > 5 ? Theme.purple : Theme.gray
                }
            }
            Repeater {
                model: 48
                MouseArea {
                    id: cell
                    required property int index
                    readonly property int col: index % 8
                    readonly property date dateValue: popup.day(Math.floor(index / 8) * 7 + Math.max(0, col - 1))
                    readonly property string stamp: popup.key(dateValue)
                    readonly property bool chosen: col > 0 && stamp === popup.key(popup.selected)
                    readonly property bool holiday: !!popup.days[stamp]
                    width: col ? 48 : 28
                    height: 36
                    enabled: col !== 0
                    hoverEnabled: enabled
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: popup.selected = dateValue
                    Rectangle {
                        anchors.fill: parent
                        radius: 7
                        color: cell.chosen ? Theme.accent : cell.containsMouse ? Theme.pill : "transparent"
                        border.color: cell.col && cell.stamp === popup.key(popup.anchorItem.today) ? Theme.accent : "transparent"
                    }
                    PanelText {
                        anchors.centerIn: parent
                        text: cell.col ? cell.dateValue.getDate() : popup.anchorItem.isoWeek(cell.dateValue)
                        font.pixelSize: cell.col ? 14 : 11
                        font.bold: cell.chosen
                        color: cell.chosen ? Theme.background
                             : !cell.col || cell.dateValue.getMonth() !== popup.first.getMonth() ? Theme.gray
                             : cell.holiday ? Theme.orange : cell.col > 5 ? Theme.purple : Theme.bright
                    }
                    Rectangle {
                        anchors { bottom: parent.bottom; bottomMargin: 2; horizontalCenter: parent.horizontalCenter }
                        width: 4; height: 4; radius: 2
                        color: cell.chosen ? Theme.background : Theme.green
                        visible: cell.col > 0 && popup.events.some(e => e.day === cell.stamp)
                    }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.pill }
        PanelText {
            text: Qt.formatDate(popup.selected, "dddd, d MMMM")
            color: Theme.bright
            font.bold: true
        }
        ListView {
            width: parent.width
            height: Math.max(28, Math.min(120, contentHeight))
            clip: true
            model: popup.schedule
            delegate: Row {
                id: entry
                required property var modelData
                spacing: 8
                PanelText { width: 66; height: 28; color: entry.modelData.color ? popup.tint(entry.modelData.color) : Theme.cyan; text: entry.modelData.time }
                PanelText { width: entry.modelData.id ? 236 : 304; height: 28; text: entry.modelData.title }
                PopupButton { visible: !!entry.modelData.id; label: "Edit"; onClicked: popup.edit(entry.modelData) }
            }
            PanelText {
                visible: !popup.schedule.length
                text: loader.running ? "Loading…" : "No events"
                color: Theme.gray
            }
        }
        PanelText { visible: !!popup.error; color: Theme.orange; text: popup.error; width: 378; wrapMode: Text.Wrap }
        Repeater {
            model: popup.agenda.zones || []
            Row {
                id: clock
                required property var modelData
                PanelText {
                    width: 300; height: 26
                    text: clock.modelData.name + "   " + new Date(popup.now.getTime() + clock.modelData.offset*1000).toISOString().slice(11,16)
                }
                PopupButton { visible: popup.editing; label: "×"; onClicked: popup.load("zone", clock.modelData) }
            }
        }
        Row {
            spacing: 6
            visible: !popup.draft && Config.has("uv")
            PopupButton { label: popup.editing ? "Done" : "Calendars"; onClicked: popup.editing = !popup.editing }
            PopupButton { visible: !!popup.agenda.connected; label: "Refresh"; enabled: !loader.running; onClicked: popup.load("refresh") }
            PopupButton { visible: popup.writers.length > 0; label: "+ Event"; onClicked: popup.edit({calendar:popup.writers[0].writer}) }
            PanelText { visible: loader.running; text: "Sync…"; height: 26 }
        }
        Column {
            visible: popup.editing
            enabled: !loader.running
            spacing: 8
            ListView {
                width: 378; height: Math.min(count * 32, 160); clip: true
                model: popup.agenda.sources || []
                delegate: Row {
                    height: 32
                    id: source
                    required property var modelData
                    PanelText { width: 270; height: 26; text: source.modelData.name; color: popup.tint(source.modelData.color) }
                    ConfirmButton { visible: !!source.modelData.id; actionText: "Remove"; onConfirmed: popup.load("remove", source.modelData) }
                }
            }
            PanelText { text: "Read-only ICS · name and https or webcal link"; color: Theme.gray }
            Row {
                spacing: 6
                PanelField { id: feedName; width: 100; placeholder: "Name" }
                PanelField { id: url; secret: true; placeholder: "https://…" }
                PopupButton {
                    label: "Add"; enabled: !!url.text
                    onClicked: { popup.load("connect", {url:url.text,name:feedName.text}); url.clear(); }
                }
            }
            Row {
                spacing: 6
                PanelField { id: zone; text: "Europe/London" }
                PopupButton { label: "+ Time zone"; onClicked: popup.load("zone", {name:zone.text}) }
            }
            PopupButton {
                visible: (!popup.agenda.google || !!popup.agenda.expired) && !GooglePairing.running
                label: popup.agenda.expired ? "Sign in to Google again ↗" : "Connect Google Calendar ↗"
                onClicked: GooglePairing.start()
            }
            Row {
                visible: GooglePairing.running
                spacing: 8
                PanelText { text: "Continue in your browser…"; height: 26 }
                PopupButton { label: "Cancel"; onClicked: GooglePairing.cancel() }
            }
            PanelText {
                visible: !!GooglePairing.error && (!popup.agenda.google || !!popup.agenda.expired)
                text: GooglePairing.error; color: Theme.orange; width: 378; wrapMode: Text.Wrap
            }
            ConfirmButton { visible: !!popup.agenda.google; actionText: "Disconnect Google"; onConfirmed: popup.load("unlink") }
        }
        Column {
            visible: !!popup.draft
            enabled: !loader.running
            spacing: 8
            PanelText { text: "Event title · start and end in local time" }
            PanelField { id: titleField; width: 368 }
            Row { spacing: 8; PanelField { id: begin } PanelField { id: finish } }
            ListView {
                width: 378; height: Math.min(count * 32, 128); clip: true
                model: popup.draft && !popup.draft.id ? popup.writers : []
                delegate: PopupButton {
                    width: 374; height: 32
                    required property var modelData
                    label: modelData.name
                    filled: popup.draft?.calendar === modelData.writer
                    onClicked: popup.draft = {calendar:modelData.writer}
                }
            }
            Row {
                spacing: 8
                PopupButton {
                    label: "Save"; filled: true; enabled: !!titleField.text.trim()
                    onClicked: popup.load("save", Object.assign({},popup.draft,{title:titleField.text,begin:begin.text,finish:finish.text}))
                }
                PopupButton { label: "Cancel"; onClicked: popup.draft = null }
                ConfirmButton { visible: !!popup.draft?.id; actionText: "Delete"; onConfirmed: popup.load("delete", popup.draft) }
            }
        }
    }
}
