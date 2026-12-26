pragma Singleton

// The laptop's own battery, from UPower. Batteries of mice, headphones and
// others are in HidBatteryService and BtBatteryService.
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import "."

Singleton {
    id: root
    // UPower adds up several batteries in this one.
    readonly property var device: UPower.displayDevice
    readonly property bool present: !!device?.ready && device.isLaptopBattery && device.isPresent
    readonly property int percentage: present ? Math.round(device.percentage * 100) : 0
    readonly property int state: device?.state ?? UPowerDeviceState.Unknown
    readonly property bool charging: state === UPowerDeviceState.Charging
    readonly property bool draining: state === UPowerDeviceState.Discharging || state === UPowerDeviceState.Empty
    readonly property string glyph: {
        if (charging) return "\u{F0084}";
        if (!draining) return "\u{F06A5}"; // on the mains, but not charging
        const step = Math.floor(percentage / 10);
        return step >= 10 ? "\u{F0079}" : step < 1 ? "\u{F008E}" : String.fromCodePoint(0xF0079 + step);
    }
    readonly property string left: {
        const seconds = charging ? device.timeToFull : draining ? device.timeToEmpty : 0;
        if (!present || seconds < 60) return "";
        const hours = Math.floor(seconds / 3600), minutes = Math.round(seconds % 3600 / 60);
        return (hours ? hours + " h " : "") + minutes + " min " + (charging ? "to full" : "left");
    }
    readonly property string status: charging ? "Charging" : draining ? "On battery"
                                   : state === UPowerDeviceState.FullyCharged ? "Full" : "Plugged in, not charging"
    readonly property string health: UPower.devices.values.filter(d => d.isLaptopBattery && d.healthSupported)
        .map(d => Math.round(d.healthPercentage) + "%").join(" and ")

    // Alert at each level once per discharge.
    property int low: 101
    onPercentageChanged: Qt.callLater(check) // once the time left is up to date too
    onDrainingChanged: Qt.callLater(check)
    function check() {
        if (!present || !draining) { low = 101; return; }
        if ([5, 10, 20].some(level => percentage <= level && level < low))
            Quickshell.execDetached(["notify-send", "-a", "Batteries", "-u", percentage <= 5 ? "critical" : "normal",
                                     "--", "Laptop", "Battery low · " + percentage + "%" + (left ? " · " + left : "")]);
        low = Math.min(low, percentage);
    }
}
