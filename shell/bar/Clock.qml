import QtQuick
import Quickshell
import ".." // Theme

Rectangle {
    id: root

    property bool expanded: false
    readonly property date today: clock.date
    CalendarPopup { id: calendar; anchorItem: root }
    PanelShortcut { item: root; names: ["calendar"]; onPressed: PopupService.toggle(calendar) }

    color: Theme.pill
    radius: Theme.radius
    implicitHeight: Theme.pillHeight
    implicitWidth: row.implicitWidth + 24 // ~12px horizontal padding

    readonly property string timeFormat: {
        const format = Config.settings.clock.time;
        return expanded && !hasSeconds(format) ? format.replace(/'[^']*'|mm?/g, part => part[0] === "'" ? part : part + ":ss") : format;
    }
    // Text in quotes is printed as it is.
    function hasSeconds(format) { return /s/.test(format.replace(/'[^']*'/g, "")); }

    // Tick every second only when seconds are shown; otherwise once a minute.
    SystemClock {
        id: clock
        precision: root.hasSeconds(root.timeFormat) ? SystemClock.Seconds : SystemClock.Minutes
    }

    function timeText() { return Qt.formatDateTime(clock.date, timeFormat); }

    function dateText() {
        const base = Qt.formatDateTime(clock.date, Config.settings.clock.date);
        return root.expanded ? base + " " + clock.date.getFullYear() + " W" + isoWeek(clock.date) : base;
    }

    // ISO-8601 week number (weeks start Monday; week 1 contains the first Thursday).
    function isoWeek(d) {
        const date = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        const dayNum = (date.getDay() + 6) % 7; // Mon=0 .. Sun=6
        date.setDate(date.getDate() - dayNum + 3); // Thursday of this week
        const firstThursday = new Date(date.getFullYear(), 0, 4);
        const diff = date.getTime() - firstThursday.getTime();
        const week = 1 + Math.round(diff / (7 * 24 * 3600 * 1000));
        return week < 10 ? "0" + week : "" + week;
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{F0954}" // 󰥔 clock glyph
            color: Theme.cyan
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.timeText()
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.dateText()
            color: Theme.gray
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
    }

    HoverTooltip {
        target: root
        show: mouse.containsMouse && !calendar.visible
        text: show ? CalendarService.summary(clock.date) : ""
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: event => {
            if (event.button === Qt.LeftButton) PopupService.toggle(calendar);
            else root.expanded = !root.expanded;
        }
    }
}
