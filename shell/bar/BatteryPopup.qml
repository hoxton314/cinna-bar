pragma ComponentBehavior: Bound
import QtQuick
import ".."

PanelPopup {
    id: popup
    anchor.rect.y: anchorItem.height + 8
    readonly property var devices: HidBatteryService.devices.concat(BtBatteryService.devices).filter(d => d.percentage >= 0)
    property double now: Date.now()/1000
    Timer { running: popup.visible; triggeredOnStart: true; interval: 15000; repeat: true; onTriggered: popup.now = Date.now()/1000 }
    // The estimate is rough, so one unit is enough.
    function duration(minutes) {
        const [value, unit] = minutes < 90 ? [minutes, "min"] : minutes < 2880 ? [minutes / 60, "hour"] : [minutes / 1440, "day"];
        return Math.round(value) + " " + unit + (unit === "min" ? "" : "s");
    }
    readonly property bool empty: !devices.length && !LaptopBattery.present
    onEmptyChanged: if (empty) visible = false
    panel: Column {
        spacing: 10
        width: popup.implicitWidth - 28
        PanelHeader { title: "Batteries" }
        Rectangle {
            id: laptop
            readonly property color tone: LaptopBattery.percentage <= 10 ? Theme.red : LaptopBattery.percentage <= 20 ? Theme.yellow : Theme.green
            visible: LaptopBattery.present
            width: parent.width; height: about.implicitHeight + 22; radius: 8; color: Theme.pill
            Column {
                id: about
                x: 12; y: 11; spacing: 6
                width: parent.width - 24
                Item {
                    width: parent.width; height: name.height
                    PanelText { id: name; text: "Laptop"; color: Theme.bright; font.bold: true }
                    PanelText { anchors.right: parent.right; text: LaptopBattery.percentage + "%"; color: laptop.tone }
                }
                Rectangle {
                    width: parent.width; height: 6; radius: 3; color: Theme.grayDark
                    Rectangle { width: parent.width * LaptopBattery.percentage / 100; height: 6; radius: 3; color: laptop.tone }
                }
                PanelText {
                    width: parent.width
                    text: [LaptopBattery.status, LaptopBattery.left,
                           LaptopBattery.device?.changeRate > 0.05 ? LaptopBattery.device.changeRate.toFixed(1) + " W" : ""].filter(Boolean).join(" · ")
                }
                PanelText {
                    visible: !!LaptopBattery.health
                    color: Theme.gray
                    text: "Holds " + LaptopBattery.health + " of its original charge"
                }
            }
        }
        Repeater {
            model: popup.devices
            Rectangle {
                id: card
                required property var modelData
                readonly property int age: Math.max(0, Math.floor((popup.now-modelData.readAt)/60))
                readonly property color tone: modelData.percentage <= 10 ? Theme.red : modelData.percentage <= 20 ? Theme.yellow : Theme.green
                width: 378; height: info.implicitHeight + 22; radius: 8; color: Theme.pill
                Column {
                    id: info
                    x: 12; y: 11; spacing: 6
                    Row {
                        PanelText { text: card.modelData.name; width: 302; color: Theme.bright; font.bold: true }
                        PanelText { text: card.modelData.percentage + "%"; width: 52; color: card.tone; horizontalAlignment: Text.AlignRight }
                    }
                    Rectangle {
                        width: 354; height: 6; radius: 3; color: Theme.grayDark
                        Rectangle { width: 3.54 * card.modelData.percentage; height: 6; radius: 3; color: card.tone }
                    }
                    PanelText {
                        text: (card.modelData.detail || card.modelData.source.toUpperCase())
                            + (card.modelData.charging ? " · Charging" : card.modelData.charging === false ? " · On battery" : "")
                        width: 354; wrapMode: Text.Wrap
                    }
                    PanelText {
                        color: card.age >= 5 ? Theme.orange : Theme.gray
                        text: (card.age >= 5 ? "Stale · " : "") + (card.age ? card.age + " min ago" : "Just read")
                            + (card.modelData.remaining && card.age < 5 ? " · ~" + popup.duration(card.modelData.remaining) + " left" : "")
                    }
                }
            }
        }
        PanelText { text: "Low battery alerts · 20% / 10% / 5%"; color: Theme.gray }
    }
}
