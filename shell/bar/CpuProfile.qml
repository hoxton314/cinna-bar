// CPU power profile from power-profiles-daemon: the glyph shows the active one,
// click opens a menu to pick power-saver, balanced or performance.
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import ".." // Theme

MouseArea {
    id: prof

    readonly property bool available: Config.powerProfiles

    readonly property var profileMeta: [
        { profile: PowerProfile.PowerSaver,  name: "Power Saver", glyph: "\u{F0F86}", tint: Theme.green },
        { profile: PowerProfile.Balanced,    name: "Balanced",    glyph: "\u{F0F85}", tint: Theme.accent },
        { profile: PowerProfile.Performance, name: "Performance", glyph: "\u{F04C5}", tint: Theme.orange }
    ]
    readonly property var currentMeta: {
        for (let i = 0; i < profileMeta.length; i++)
            if (profileMeta[i].profile === PowerProfiles.profile)
                return profileMeta[i];
        return profileMeta[1];
    }
    readonly property var menuEntries:
        PowerProfiles.hasPerformanceProfile ? profileMeta : profileMeta.slice(0, 2)

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    implicitWidth: icon.implicitWidth
    implicitHeight: Theme.pillHeight

    onClicked: PopupService.toggle(profileMenu)

    Text {
        id: icon
        anchors.centerIn: parent
        text: prof.currentMeta.glyph
        // Default profile stays neutral like the other bare icons; non-default
        // ones are tinted so they stand out.
        color: PowerProfiles.profile === PowerProfile.Balanced ? Theme.foreground : prof.currentMeta.tint
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    HoverTooltip {
        target: prof
        text: "CPU profile: " + prof.currentMeta.name
        show: prof.containsMouse && !profileMenu.visible
    }

    // --- Profile menu: pick the active power profile ---
    PopupWindow {
        id: profileMenu

        anchor.item: prof
        anchor.rect.x: prof.width
        anchor.rect.y: prof.height + 6
        anchor.gravity: Edges.Bottom | Edges.Left

        implicitWidth: menuCol.implicitWidth + 12
        implicitHeight: menuCol.implicitHeight + 12
        visible: false
        color: "transparent"
        // Take input focus so a click anywhere outside dismisses the menu.
        grabFocus: true

        Rectangle {
            anchors.fill: parent
            color: Theme.background
            radius: Theme.radius
            border.width: 1
            border.color: Theme.grayDark

            Column {
                id: menuCol
                anchors.centerIn: parent
                spacing: 2

                // Widest entry; giving every row this width directly avoids a
                // positioner width <-> implicitWidth loop (which silently
                // collapses the menu to zero width).
                readonly property real maxW: {
                    let m = 0;
                    for (let i = 0; i < children.length; i++)
                        m = Math.max(m, children[i].implicitWidth);
                    return m;
                }

                Repeater {
                    model: prof.menuEntries

                    delegate: MouseArea {
                        id: entry

                        required property var modelData
                        readonly property bool isActive:
                            modelData.profile === PowerProfiles.profile

                        width: menuCol.maxW
                        implicitWidth: entryRow.implicitWidth + 24
                        height: 32
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerProfiles.profile = entry.modelData.profile;
                            profileMenu.visible = false;
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            readonly property color tint: entry.modelData.tint
                            color: entry.containsMouse
                                     ? Qt.rgba(tint.r, tint.g, tint.b, 0.18)
                                 : entry.isActive
                                     ? Qt.rgba(tint.r, tint.g, tint.b, 0.10)
                                 : "transparent"
                        }

                        Row {
                            id: entryRow
                            anchors.verticalCenter: parent.verticalCenter
                            x: 10
                            spacing: 8

                            Text { // profile icon
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.modelData.glyph
                                color: entry.modelData.tint
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize
                            }
                            Text { // profile name
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.modelData.name
                                color: entry.isActive ? Theme.bright : Theme.foreground
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize - 1
                                font.weight: entry.isActive ? Font.DemiBold : Font.Normal
                            }
                            Text { // active marker
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.isActive ? "\u{F012C}" : ""
                                color: entry.modelData.tint
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize - 2
                            }
                        }
                    }
                }
            }
        }
    }
}
