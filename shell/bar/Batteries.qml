// Battery pill: the laptop · 2.4 GHz devices · Bluetooth devices (headphones),
// separated by dividers. Each item collapses when it has
// nothing to show, and the whole pill hides when all are empty.
//
// `available` is derived from the services, not from the children's `visible`:
// an Item reports visible=false while its parent is hidden, so binding the
// pill to its own children would keep it hidden forever.
import QtQuick
import Quickshell
import ".." // Pill, Divider, modules; LaptopBattery, HidBatteryService, BtBatteryService

Pill {
    id: pill

    readonly property bool hasHid: HidBatteryService.valueText !== ""
    readonly property bool hasBt: BtBatteryService.valueText !== ""

    readonly property bool available: LaptopBattery.present || hasHid || hasBt

    BatteryPopup { id: details; anchorItem: pill }
    PanelShortcut { item: pill; names: ["batteries"]; onPressed: PopupService.toggle(details) }
    MouseArea {
        id: laptop
        visible: LaptopBattery.present
        implicitWidth: charge.implicitWidth
        implicitHeight: Theme.pillHeight
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: PopupService.toggle(details)
        PanelText {
            id: charge
            anchors.centerIn: parent
            text: LaptopBattery.glyph + " " + LaptopBattery.percentage + "%"
            font.pixelSize: Theme.fontSize
            color: !LaptopBattery.draining ? Theme.green : LaptopBattery.percentage <= 10 ? Theme.red
                 : LaptopBattery.percentage <= 20 ? Theme.yellow : Theme.foreground
        }
        HoverTooltip {
            target: laptop
            show: laptop.containsMouse && !details.visible
            text: [LaptopBattery.status, LaptopBattery.left].filter(Boolean).join(" · ")
        }
    }
    Divider { visible: LaptopBattery.present && (pill.hasHid || pill.hasBt) }
    HidBattery { onOpenDetails: PopupService.toggle(details) }
    Divider {
        visible: pill.hasHid && pill.hasBt
    }
    BtBattery { onOpenDetails: PopupService.toggle(details) }
}
