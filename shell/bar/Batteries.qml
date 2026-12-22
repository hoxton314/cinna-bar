// Peripheral battery pill: 2.4 GHz devices · Bluetooth
// devices (headphones), separated by a divider. Each item collapses when it has
// nothing to show, and the whole pill hides when both are empty.
//
// `available` is derived from the services, not from the children's `visible`:
// an Item reports visible=false while its parent is hidden, so binding the
// pill to its own children would keep it hidden forever.
import QtQuick
import ".." // Pill, Divider, modules; HidBatteryService, BtBatteryService

Pill {
    id: pill

    readonly property bool hasHid: HidBatteryService.valueText !== ""
    readonly property bool hasBt: BtBatteryService.valueText !== ""

    readonly property bool available: hasHid || hasBt

    BatteryPopup { id: details; anchorItem: pill }
    HidBattery { onOpenDetails: PopupService.toggle(details) }
    Divider {
        visible: pill.hasHid && pill.hasBt
    }
    BtBattery { onOpenDetails: PopupService.toggle(details) }
}
