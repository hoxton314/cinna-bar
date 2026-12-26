pragma Singleton

// Hyprland dispatchers used by the bar, as the Lua expressions that a session
// with hyprland.lua expects.
import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    function workspace(id) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })"); }
    function leaveSubmap() { Hyprland.dispatch('hl.dsp.submap("reset")'); }
    // Show or hide a special workspace. The unnamed one has no name to pass.
    function scratchpad(name) {
        if (/^[^"\\\n]*$/.test(name)) Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + (name && name !== "special" ? '"' + name + '"' : "") + ")");
    }

    // action: "focus", "float", "pin", "fullscreen", "close" or a workspace id to move to.
    function window(client, action) {
        if (!client || !/^[0-9a-f]+$/i.test(client.address) || client.address === "0") return;
        const target = 'window = "address:0x' + client.address + '"';
        const call = typeof action === "number" ? "window.move({ " + target + ", workspace = " + action + ", follow = false })" : ({
            focus: "focus({ " + target + " })",
            float: "window.float({ " + target + ', action = "toggle" })',
            pin: "window.pin({ " + target + " })",
            fullscreen: "window.fullscreen({ " + target + ', mode = "fullscreen" })',
            close: "window.close({ " + target + " })"
        })[action];
        Hyprland.dispatch("hl.dsp." + call);
    }
}
