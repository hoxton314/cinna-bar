// Wheel input in whole notches: -1 for up, 1 for down. High-resolution wheels
// and touchpads send many small deltas, which are summed up first.
import QtQuick

WheelHandler {
    id: wheel
    signal step(int direction)
    property real travel: 0
    // Wayland wheel events do not match the default (Mouse only).
    acceptedDevices: PointerDevice.AllDevices
    onWheel: event => {
        if (travel * event.angleDelta.y < 0) travel = 0;
        travel += event.angleDelta.y;
        while (Math.abs(travel) >= 120) {
            const direction = travel > 0 ? -1 : 1;
            travel += 120 * direction;
            step(direction);
        }
    }
}
