pragma Singleton

// Shared MPRIS player selection so every monitor's bar agrees on the active
// player. Selection is sticky: pausing the active
// player does NOT switch away from it — the bar only switches when another
// player is actually playing, the user picks one from the source menu, or
// the active player disappears.
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    id: root

    // The player the bar displays and controls.
    property var active: null
    property bool pinned: false
    property real position: 0
    function updatePosition() {
        position = active && active.positionSupported ? active.position : 0;
    }
    onActiveChanged: updatePosition()
    Timer {
        interval: 1000
        repeat: true
        running: !!root.active && root.active.isPlaying && root.active.positionSupported
        onTriggered: root.updatePosition()
    }
    Connections {
        target: root.active
        function onIsPlayingChanged() { root.updatePosition(); }
        function onPositionChanged() { root.updatePosition(); }
    }

    // playerctld is a proxy that mirrors the last-active player (identity
    // included) — it would show up as a duplicate entry, so drop it.
    readonly property var players: Mpris.players.values.filter(
        p => (p.dbusName || "").indexOf("playerctld") < 0)
    // Re-evaluates when the list changes OR any player's isPlaying flips
    // (the property read inside filter registers the dependency).
    readonly property var playing: players.filter(p => p.isPlaying)

    onPlayersChanged: revalidate()

    // Focus follows sound: if something is playing and the active player
    // isn't, jump to it. Pausing the active player changes nothing here.
    onPlayingChanged: {
        if (!pinned && playing.length > 0 && (!active || !active.isPlaying)) {
            active = playing[0];
        }
    }

    function select(p) {
        active = p;
    }

    // Keep `active` pointing at a live player; never steal it just because
    // it's paused.
    function revalidate() {
        if (active && players.indexOf(active) >= 0)
            return;
        pinned = false;
        active = playing.length > 0 ? playing[0]
               : players.length > 0 ? players[0] : null;
    }

    Component.onCompleted: revalidate()
}
