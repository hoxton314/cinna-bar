pragma Singleton

// The weeks around today, read in the background once a calendar is connected.
// For reminders, the tooltip of the clock, and a calendar that opens filled in.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var agenda: ({})
    readonly property date today: clock.date
    readonly property string startKey: key(gridStart(today))
    readonly property int firstDay: ({ monday: 1, saturday: 6, sunday: 0 })[Config.settings.calendar.firstDay]
                                    ?? Qt.locale().firstDayOfWeek % 7
    readonly property string folder: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/cinna-bar/calendar/"
    property var reminded: ({})

    function key(date) { return Qt.formatDate(date, "yyyy-MM-dd"); }
    // The first day in the grid of a month, six weeks long.
    function gridStart(date) {
        const first = new Date(date.getFullYear(), date.getMonth(), 1, 12);
        return new Date(first.getFullYear(), first.getMonth(), 1 - (first.getDay() - firstDay + 7) % 7, 12);
    }
    function command(start, action) {
        return ["uv", "run", "--frozen", "--script", Quickshell.shellPath("scripts/agenda.py"), start, action,
                Config.settings.holidays.country, Config.settings.holidays.language];
    }
    // Also called with what an open calendar has loaded.
    function update(agenda) { if (agenda.start === startKey) root.agenda = agenda; }

    // Timed events have "HH:MM", longer ones "→ HH:MM" on their last day.
    function begin(event) { return /^\d\d:\d\d$/.test(event.time) ? new Date(event.day + "T" + event.time + ":00") : null; }
    // Times come as HH:MM from the helper.
    function clockText(text) {
        return text.replace(/(\d\d):(\d\d)/, (all, hours, minutes) => Config.time(new Date(2000, 0, 1, hours, minutes)));
    }
    function away(minutes) {
        return minutes < 1 ? "now" : minutes < 60 ? "in " + minutes + " min"
             : "in " + Math.floor(minutes / 60) + " h" + (minutes % 60 ? " " + minutes % 60 + " min" : "");
    }
    // Today, and tomorrow's first event once nothing is left.
    function summary(now) {
        const date = key(now), events = agenda.events || [];
        const lines = [Qt.formatDate(now, "dddd, d MMMM yyyy")];
        if (agenda.holidays?.[date]) lines.push(agenda.holidays[date]);
        const rest = events.filter(e => e.day === date && !(begin(e) < now && begin(e)));
        for (const event of rest.slice(0, 4)) {
            const start = begin(event);
            lines.push(clockText(event.time) + "  " + event.title.slice(0, 60)
                       + (start ? " · " + away(Math.ceil((start - now) / 60000)) : ""));
        }
        if (rest.length > 4) lines.push("+ " + (rest.length - 4) + " more");
        const tomorrow = key(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 12));
        const next = rest.length ? null : events.find(e => e.day === tomorrow);
        if (next) lines.push("Tomorrow " + clockText(next.time) + "  " + next.title.slice(0, 60));
        return lines.join("\n");
    }
    function remind(now) {
        for (const event of agenda.events || []) {
            const start = begin(event), id = [event.day, event.time, event.title].join(" ");
            const minutes = start ? (start - now) / 60000 : -1;
            if (minutes <= 0 || minutes > Config.settings.calendar.reminder || reminded[id]) continue;
            reminded[id] = true;
            Quickshell.execDetached(["notify-send", "-a", "Calendar", "--", event.title,
                                     clockText(event.time) + " · " + away(Math.ceil(minutes))]);
        }
    }

    SystemClock { id: clock; precision: SystemClock.Hours }
    onStartKeyChanged: if (refresh.running) check.running = true
    Timer {
        running: Config.settings.calendar.reminder > 0 && !!root.agenda.events?.length
        interval: 15000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.remind(new Date())
    }
    Timer {
        id: refresh
        running: Config.has("uv")
        interval: 900000
        repeat: true
        triggeredOnStart: true
        onTriggered: check.running = true
    }
    Process { // Without a calendar there is nothing to load.
        id: check
        command: ["sh", "-c", 'for file; do [ -s "$file" ] && exit; done; exit 1', "sh", root.folder + "feeds.json", root.folder + "token.json"]
        onExited: code => {
            if (code) root.agenda = ({});
            else if (!loader.running) loader.running = true;
        }
    }
    Process {
        id: loader
        command: root.command(root.startKey, "list")
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.update(JSON.parse(text)); } catch (e) { console.warn("Calendar:", e.message); }
            }
        }
    }
}
