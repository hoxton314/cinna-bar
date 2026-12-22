pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."

PanelPopup {
    id: popup
    implicitWidth: 440
    onVisibleChanged: {
        if (visible) StorageService.panel = popup;
        else if (StorageService.panel === popup) StorageService.panel = null;
    }
    readonly property var glyphs: ({ nvme: "\u{F02CA}", ssd: "\u{F02CA}", hdd: "\u{F02CA}", usb: "\u{F0553}", card: "\u{F0479}", optical: "\u{F05EE}" })
    readonly property var kinds: ({ nvme: "NVMe", ssd: "SSD", hdd: "Hard drive", usb: "USB", card: "Memory card", optical: "Disc" })

    function browse(path) {
        popup.visible = false;
        StorageService.browse(path);
    }

    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 12

        Item {
            width: parent.width
            height: 26
            PanelText { height: 26; text: "Storage"; font.bold: true; color: Theme.bright; font.pixelSize: 16 }
            PopupButton { anchors.right: parent.right; label: "Files ↗"; onClicked: popup.browse(Quickshell.env("HOME")) }
        }
        PanelText {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.Wrap
            text: StorageService.notice.text ?? ""
            color: StorageService.notice.error ? Theme.red : Theme.green
        }
        PanelText { visible: !StorageService.drives.length; text: "No drives · is udisks2 running?"; color: Theme.gray }

        Flickable {
            width: parent.width
            height: Math.min(contentHeight, (popup.screen?.height ?? 900) - 200)
            contentHeight: cards.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: cards
                width: parent.width
                spacing: 8
                Repeater {
                    // Rows are updated in place, so buttons survive a refresh.
                    model: ScriptModel { objectProp: "id"; values: StorageService.drives }
                    DriveCard {}
                }
            }
        }
    }

    component DriveCard: Rectangle {
        id: card
        required property var modelData
        readonly property string doing: StorageService.busy[modelData.id] ?? ""
        width: parent?.width ?? 0
        height: body.implicitHeight + 20
        radius: 8
        color: Theme.pill

        Column {
            id: body
            x: 12
            y: 10
            width: parent.width - 24
            spacing: 10

            Item {
                width: parent.width
                height: 34
                PanelText { id: glyph; width: 26; height: 34; text: popup.glyphs[card.modelData.kind]; font.pixelSize: 20
                            color: card.modelData.removable ? Theme.green : Theme.cyan }
                PanelText { x: 32; width: (eject.visible ? eject.x : parent.width) - 40; text: card.modelData.name
                            color: Theme.bright; font.bold: true }
                PanelText {
                    x: 32; y: 18
                    width: (eject.visible ? eject.x : parent.width) - 40
                    font.pixelSize: 11
                    color: card.modelData.failing ? Theme.red : card.doing ? Theme.orange : Theme.gray
                    text: card.modelData.failing ? "Drive reports a failure · back up your data" : card.doing || [
                        popup.kinds[card.modelData.kind], StorageService.size(card.modelData.size),
                        card.modelData.temp ? card.modelData.temp + "°C" : "",
                        card.modelData.io?.read !== undefined ? "↓ " + StorageService.size(card.modelData.io.read) + "/s  ↑ "
                            + StorageService.size(card.modelData.io.write) + "/s" : ""
                    ].filter(part => part).join(" · ")
                }
                PopupButton {
                    id: eject
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: card.modelData.ejectable
                    enabled: !card.doing
                    opacity: enabled ? 1 : 0.4
                    label: "\u{F01EA} Eject"
                    tint: Theme.green
                    onClicked: StorageService.act("eject", card.modelData.id)
                }
            }
            PanelText { visible: !card.modelData.volumes.length; text: "No readable volumes"; color: Theme.gray; font.pixelSize: 11 }
            Repeater {
                model: ScriptModel { objectProp: "id"; values: card.modelData.volumes }
                VolumeRow { blocked: card.doing !== "" }
            }
        }
    }

    component VolumeRow: Item {
        id: row
        required property var modelData
        property bool blocked: false
        readonly property var usage: modelData.usage
        readonly property string doing: StorageService.busy[modelData.id] ?? ""
        readonly property bool mounted: modelData.mounts.length > 0
        width: parent?.width ?? 0
        height: mounted ? 44 : 26

        PanelText { height: 20; width: buttons.x - 8; text: StorageService.title(row.modelData)
                    + (row.modelData.mounts[0] && StorageService.title(row.modelData) !== row.modelData.mounts[0] ? "  " + row.modelData.mounts[0] : "") }
        Row {
            id: buttons
            anchors.right: parent.right
            spacing: 6
            PanelText { visible: text !== ""; height: 22; font.pixelSize: 11; color: row.doing ? Theme.orange : Theme.gray
                        text: row.doing || (row.modelData.locked ? "Encrypted · unlock in Files"
                              : row.mounted ? "" : row.modelData.fs + " · " + StorageService.size(row.modelData.size)) }
            PopupButton { visible: row.mounted; height: 22; label: "Open"; onClicked: popup.browse(row.modelData.mounts[0]) }
            PopupButton {
                visible: row.modelData.managed && !row.doing
                enabled: !row.blocked
                opacity: enabled ? 1 : 0.4
                height: 22
                label: row.mounted ? "Unmount" : "Mount"
                tint: row.mounted ? Theme.orange : Theme.green
                onClicked: StorageService.act(row.mounted ? "unmount" : "mount", row.modelData.id)
            }
        }
        Rectangle {
            visible: row.mounted
            y: 25
            width: parent.width; height: 5; radius: 3
            color: Theme.background
            Rectangle {
                width: parent.width * Math.min(100, row.usage.percent ?? 0) / 100
                height: 5; radius: 3
                color: row.usage.readonly ? Theme.gray : row.usage.percent >= 95 ? Theme.red
                     : row.usage.percent >= 90 ? Theme.orange : Theme.accent
            }
        }
        PanelText {
            visible: row.mounted
            y: 32
            width: parent.width
            font.pixelSize: 11
            color: Theme.gray
            text: row.usage.total ? StorageService.size(row.usage.used) + " of " + StorageService.size(row.usage.total) + " used · "
                  + StorageService.size(row.usage.free) + " free · " + row.modelData.fs + (row.usage.readonly ? " · read-only" : "") : "Not accessible"
        }
    }
}
