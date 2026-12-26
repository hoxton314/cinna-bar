// The laptop battery, the tray and the calendar, against stand-ins on a private bus, see tests/test_qml.py.
import QtQuick
import Quickshell
import "." // the services

ShellRoot {
    id: root
    function equal(actual, expected, what) {
        if (JSON.stringify(actual) !== JSON.stringify(expected)) console.error(what + ":", JSON.stringify(actual), "is not", JSON.stringify(expected));
    }
    function icons() { return [TrayService.hidden, TrayService.shown].map(list => list.map(item => item.id).join(" ")); }

    function battery() {
        equal([LaptopBattery.percentage, LaptopBattery.status, LaptopBattery.left, LaptopBattery.health],
              [64, "On battery", "2 h 30 min left", "87%"], "Battery");
    }
    function tray() {
        const item = name => TrayService.items.find(item => item.id === name);
        const places = [];
        for (const [name, index, fold] of [["c", 0, false], ["a", 1, false], ["b", 0, true], ["c", 1, true], ["b", 3, false]]) {
            TrayService.move(item(name), index, fold);
            places.push(icons());
        }
        // After each move, the hidden ones and the shown ones.
        const first = places[0][1].split(" ");
        equal([places[0][0], first[0], first.length], ["", "c", 3], "Tray");
        equal(places[1][1].split(" ").slice(0, 2), ["c", "a"], "Tray, second");
        equal(places.slice(2), [["b", "c a"], ["b c", "a"], ["c", "a b"]], "Tray, folded");
    }
    function calendar() {
        const now = new Date(2026, 11, 26, 13, 30);
        equal(CalendarService.key(CalendarService.gridStart(now)), "2026-11-28", "Grid from a Saturday");
        CalendarService.agenda = {
            holidays: { "2026-12-26": "Boxing Day" },
            events: [{ day: "2026-12-26", time: "All day", title: "Trip" }, { day: "2026-12-26", time: "→ 02:00", title: "Party" },
                     { day: "2026-12-26", time: "09:00", title: "Past" }, { day: "2026-12-26", time: "14:45", title: "Tea" },
                     { day: "2026-12-27", time: "10:00", title: "Hike" }]
        };
        equal(CalendarService.summary(now).split("\n").slice(1),
              ["Boxing Day", "All day  Trip", "→ 2:00 AM  Party", "2:45 PM  Tea · in 1 h 15 min"], "Summary");
        CalendarService.agenda = { events: CalendarService.agenda.events.slice(2) };
        equal(CalendarService.summary(new Date(2026, 11, 26, 20)).split("\n").slice(1), ["Tomorrow 10:00 AM  Hike"], "Evening");
        for (const minute of [30, 34, 35, 36, 44, 45]) CalendarService.remind(new Date(2026, 11, 26, 14, minute));
    }

    Timer {
        interval: 50
        repeat: true
        running: true
        property int waited: 0
        onTriggered: {
            if ((!LaptopBattery.present || TrayService.items.length < 3 || !Config.halfDays) && ++waited < 100) return;
            running = false;
            Qt.callLater(() => Qt.exit(0)); // even if a line below fails
            root.battery();
            root.tray();
            root.calendar();
        }
    }
}
