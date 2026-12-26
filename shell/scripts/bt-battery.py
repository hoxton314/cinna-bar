#!/usr/bin/env python3
"""Bluetooth device battery levels.

Combines two sources:
1. BlueZ D-Bus Battery1 interface (standard BT devices: keyboards, mice, etc.)
2. Apple AAP over L2CAP (AirPods family): connects to PSM 0x1001 and reads the
   exact per-component battery the device reports to its host.

AAP is used because the passive proximity beacons only encode battery in 10%
steps and use randomised payloads for a connected headset.

Prints one JSON line {text, tooltip, class} whenever the rendered state changes.
"""

import json
import socket
import sys
import threading
import time

import dbus
from battery_state import BatteryState
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

tracker = BatteryState()

# --- Config ---
# BlueZ signals changes, so this only keeps the age of the readings current.
REFRESH_INTERVAL = 60
SETTLE = 300  # ms, signals come in bursts
APPLE_VENDOR_ID = 0x004C  # Bluetooth SIG company id, seen in Modalias "vXXXX"
L2CAP_PSM = 0x1001

# AAP control packets (see github.com/kavishdevar/librepods "AAP Definitions").
AAP_HANDSHAKE = bytes.fromhex("00000400010002000000000000000000")
AAP_SET_FEATURES = bytes.fromhex("040004004d00d700000000000000")
AAP_REQUEST_NOTIFICATIONS = bytes.fromhex("040004000f00ffffffffff")
AAP_BATTERY_HEADER = bytes.fromhex("040004000400")

# Battery component identifiers within the AAP battery packet.
COMPONENT_LABELS = {
    0x01: "single",  # single-battery devices (AirPods Max headband)
    0x02: "R",
    0x04: "L",
    0x08: "Case",
}
STATUS_CHARGING = 0x01

# nf-md battery glyphs (0%..100% in 10% steps) and the "unknown" glyph.
BATTERY_ICONS = [chr(c) for c in range(0xF093E, 0xF0947)] + [chr(0xF0948)]
ICON_UNKNOWN = chr(0xF0091)
ICON_CHARGING = chr(0xF0241)

# Bar text shows what the device is, not a battery gauge (the gauge is in the
# tooltip). Keyed by the BlueZ Device1 "Icon" property.
DEVICE_ICONS = {
    "audio-headphones": chr(0xF02CB),  # nf-md-headphones
    "audio-headset": chr(0xF02CB),
    "audio-card": chr(0xF02CB),
    "input-mouse": chr(0xF037D),  # nf-md-mouse
    "input-keyboard": chr(0xF030C),  # nf-md-keyboard
    "input-gaming": chr(0xF0297),  # nf-md-gamepad_variant
}
ICON_DEVICE_DEFAULT = chr(0xF00AF)  # nf-md-bluetooth

# Connect timeout / recv poll interval for AAP sessions (seconds).
AAP_CONNECT_TIMEOUT = 10
AAP_RECV_TIMEOUT = 5
AAP_RECONNECT_DELAY = 3
AAP_INITIAL_BATTERY_TIMEOUT = 15  # reconnect if no battery arrives after enabling

# Live AAP battery state, keyed by device MAC. Guarded by _state_lock.
#   mac -> {"name": str, "components": {label: (pct, charging_bool)}}
aap_state: dict[str, dict] = {}
_state_lock = threading.Lock()


def battery_icon(pct: int) -> str:
    return BATTERY_ICONS[min(pct // 10, 9)] if pct >= 0 else ICON_UNKNOWN


# --- D-Bus (BlueZ) ---


def get_bluez_objects() -> dict:
    try:
        bus = dbus.SystemBus()
        manager = dbus.Interface(
            bus.get_object("org.bluez", "/"),
            "org.freedesktop.DBus.ObjectManager",
        )
        return manager.GetManagedObjects()
    except dbus.DBusException:
        return {}


def is_apple_device(device: dict) -> bool:
    modalias = str(device.get("Modalias", ""))
    if modalias.startswith("bluetooth:v"):
        try:
            if int(modalias[11:15], 16) == APPLE_VENDOR_ID:
                return True
        except ValueError:
            pass
    name = str(device.get("Alias", device.get("Name", ""))).lower()
    return "airpods" in name or "pods" in name


def get_connected_apple(objects: dict) -> dict[str, str]:
    """Return {mac: display_name} for connected Apple devices."""
    found = {}
    for _path, interfaces in objects.items():
        device = interfaces.get("org.bluez.Device1")
        if not device or not bool(device.get("Connected", False)):
            continue
        if not is_apple_device(device):
            continue
        mac = str(device.get("Address", ""))
        if mac:
            found[mac] = str(device.get("Alias", device.get("Name", mac)))
    return found


def get_dbus_batteries(objects: dict) -> list[dict]:
    results = []
    for path, interfaces in objects.items():
        if "org.bluez.Battery1" not in interfaces:
            continue
        device = interfaces.get("org.bluez.Device1", {})
        battery = interfaces["org.bluez.Battery1"]

        name = str(device.get("Alias", device.get("Name", path)))
        connected = bool(device.get("Connected", False))
        pct = int(battery.get("Percentage", -1))

        if connected and pct >= 0:
            results.append(
                {
                    "name": name,
                    "percentage": pct,
                    "source": "dbus",
                    "address": str(device.get("Address", "")),
                    "device_icon": str(device.get("Icon", "")),
                }
            )
    return results


# --- Apple AAP over L2CAP ---


def parse_battery_packet(mac: str, name: str, data: bytes) -> bool:
    """Decode an AAP battery notification and update aap_state.

    Returns True if the packet was a battery report we stored.
    """
    if not data.startswith(AAP_BATTERY_HEADER):
        return False
    body = data[len(AAP_BATTERY_HEADER):]
    if not body:
        return False

    count = body[0]
    components: dict[str, tuple[int, bool]] = {}
    i = 1
    for _ in range(count):
        if i + 4 >= len(body):
            break
        comp, level, status = body[i], body[i + 2], body[i + 3]
        i += 5
        label = COMPONENT_LABELS.get(comp)
        if label is None or level > 100:  # 0xFF marks an absent/unknown unit
            continue
        components[label] = (level, status == STATUS_CHARGING)

    if not components:
        return False
    with _state_lock:
        aap_state[mac] = {"name": name, "components": components, "readAt": int(time.time())}
    GLib.idle_add(watcher.changed)  # this is the thread of a session
    return True


class AAPSession(threading.Thread):
    """Hold an AAP/L2CAP connection in a thread, feeding battery notifications
    into aap_state. asyncio's selector does not deliver readability events for
    L2CAP SOCK_SEQPACKET sockets, so a blocking socket on its own thread is used.
    Reconnects until stop() is called.
    """

    def __init__(self, mac: str, name: str):
        super().__init__(daemon=True)
        self.mac = mac
        self.name = name
        # Not _stop, which Thread uses itself before Python 3.13.
        self.stopped = threading.Event()

    def stop(self) -> None:
        self.stopped.set()

    def _read_loop(self) -> None:
        sock = socket.socket(
            socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP
        )
        try:
            sock.settimeout(AAP_CONNECT_TIMEOUT)
            sock.connect((self.mac, L2CAP_PSM))
            for packet in (AAP_HANDSHAKE, AAP_SET_FEATURES, AAP_REQUEST_NOTIFICATIONS):
                sock.sendall(packet)
                time.sleep(0.2)
            sock.settimeout(AAP_RECV_TIMEOUT)
            # The device pushes battery shortly after notifications are enabled.
            # If it never arrives (e.g. the channel was momentarily wedged), drop
            # the connection so run() reconnects and re-triggers that push,
            # rather than sitting forever on a silent socket showing nothing.
            got_battery = False
            deadline = time.monotonic() + AAP_INITIAL_BATTERY_TIMEOUT
            while not self.stopped.is_set():
                try:
                    data = sock.recv(1024)
                except socket.timeout:
                    if not got_battery and time.monotonic() > deadline:
                        break
                    continue
                if not data:
                    break
                if parse_battery_packet(self.mac, self.name, data):
                    got_battery = True
        finally:
            sock.close()

    def run(self) -> None:
        while not self.stopped.is_set():
            try:
                self._read_loop()
            except OSError:
                pass
            if not self.stopped.is_set():
                self.stopped.wait(AAP_RECONNECT_DELAY)
        with _state_lock:
            aap_state.pop(self.mac, None)
        GLib.idle_add(watcher.changed)


def get_aap_results() -> list[dict]:
    results = []
    with _state_lock:
        snapshot = {mac: dict(st) for mac, st in aap_state.items()}
    for mac, state in snapshot.items():
        comps = state["components"]
        name = state["name"]

        if "single" in comps:
            pct, charging = comps["single"]
            results.append(
                {
                    "name": name,
                    "percentage": pct,
                    "charging": charging,
                    "source": "aap", "address": mac, "readAt": state["readAt"],
                    "device_icon": "audio-headphones",
                }
            )
            continue

        buds = [comps[k][0] for k in ("L", "R") if k in comps]
        pct = min(buds) if buds else -1
        charging = any(comps[k][1] for k in ("L", "R") if k in comps)
        detail = " ".join(
            f"{k}:{comps[k][0]}%" for k in ("L", "R", "Case") if k in comps
        )
        results.append(
            {
                "name": name,
                "percentage": pct,
                "charging": charging,
                "detail": detail,
                "source": "aap", "address": mac, "readAt": state["readAt"],
                "device_icon": "audio-headphones",
            }
        )
    return results


# --- Output ---


def format_output(devices: list[dict]) -> str:
    text_parts = []
    tooltip_parts = []
    worst_class = ""

    for dev in devices:
        pct = dev["percentage"]
        if pct < 0:
            continue
        icon = battery_icon(pct)
        charge = ICON_CHARGING + " " if dev.get("charging") else ""
        kind = DEVICE_ICONS.get(dev.get("device_icon", ""), ICON_DEVICE_DEFAULT)
        text_parts.append(f"{charge}{kind} {pct}%")

        detail = dev.get("detail")
        suffix = f" ({detail})" if detail else ""
        tooltip_parts.append(f"{dev['name']}: {charge}{icon} {pct}%{suffix}")

        if pct <= 10:
            worst_class = "critical"
        elif pct <= 20 and worst_class != "critical":
            worst_class = "warning"

    if not text_parts:
        return json.dumps({"text": "", "tooltip": "", "class": "empty"})

    return json.dumps(
        {
            "text": "  ".join(text_parts),
            "tooltip": "\n".join(tooltip_parts),
            "class": worst_class,
            "devices": tracker.enrich(devices),
        }
    )


def reconcile_sessions(sessions: dict[str, AAPSession], apple: dict[str, str]) -> None:
    """Keep one live AAP session per connected Apple device."""
    for mac, name in apple.items():
        session = sessions.get(mac)
        if session is None or not session.is_alive():
            session = AAPSession(mac, name)
            session.start()
            sessions[mac] = session

    for mac in list(sessions):
        if mac not in apple:
            sessions[mac].stop()
            del sessions[mac]
            with _state_lock:
                aap_state.pop(mac, None)


class Watcher:
    """Print the state after changes in BlueZ or in an AAP session."""

    def __init__(self):
        self.sessions: dict[str, AAPSession] = {}
        self.output = None
        self.pending = False

    def update(self):
        self.pending = False
        objects = get_bluez_objects()
        reconcile_sessions(self.sessions, get_connected_apple(objects))
        aap_devs = [d for d in get_aap_results() if d["percentage"] >= 0]
        aap_macs = {d["address"] for d in aap_devs}
        output = format_output(aap_devs + [d for d in get_dbus_batteries(objects) if d["address"] not in aap_macs])
        if output != self.output:
            print(output, flush=True)
            self.output = output
        return False

    def changed(self):
        if not self.pending:
            self.pending = True
            GLib.timeout_add(SETTLE, self.update)
        return False

    def properties(self, interface, props, invalidated):
        # Scanning sends the signal strength of every device around.
        if interface == "org.bluez.Battery1" or (
                interface == "org.bluez.Device1" and props.keys() & {"Connected", "Alias", "Icon", "Modalias"}):
            self.changed()

    def tick(self):
        self.changed()
        return True

    def start(self):
        DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
        bus.add_signal_receiver(self.properties, "PropertiesChanged", dbus.PROPERTIES_IFACE, bus_name="org.bluez")
        for signal in ("InterfacesAdded", "InterfacesRemoved"):
            bus.add_signal_receiver(lambda *args: self.changed(), signal, "org.freedesktop.DBus.ObjectManager",
                                    bus_name="org.bluez")
        bus.watch_name_owner("org.bluez", lambda owner: self.changed())
        self.update()
        GLib.timeout_add_seconds(REFRESH_INTERVAL, self.tick)
        GLib.MainLoop().run()


watcher = Watcher()


def acquire_single_instance_lock():
    """Bind an abstract-namespace socket so only one instance ever runs.

    The AirPods serve AAP to a single client; a second instance would
    contend for the same L2CAP channel and jam it.
    The bind is released automatically when this process dies — no stale files.
    Returns the socket (kept alive for the process lifetime) or None if taken.
    """
    lock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
    try:
        lock.bind("\0cinna-bar-bt-battery")
    except OSError:
        return None
    return lock


def main() -> None:
    # Bind kept in a local for main()'s (process) lifetime; if it were dropped
    # the abstract socket would be released and the lock would be a no-op.
    instance_lock = acquire_single_instance_lock()
    if instance_lock is None:
        sys.exit(0)  # another instance already owns the BT channel

    watcher.start()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
