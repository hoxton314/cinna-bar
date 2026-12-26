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

    PanelShortcut { item: prof; names: ["power-profile"]; onPressed: PopupService.toggle(profileMenu) }
    PanelMenu {
        id: profileMenu
        anchorItem: prof
        entries: prof.menuEntries.map(p => {
            const active = p.profile === PowerProfiles.profile;
            return { key: p.profile, glyph: p.glyph, tint: p.tint, label: p.name, active: active, mark: active ? "\u{F012C}" : "" };
        })
        onPicked: entry => PowerProfiles.profile = entry.key
    }
}
