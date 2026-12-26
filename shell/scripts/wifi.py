#!/usr/bin/env python3
"""Wi-Fi for the network panel, over D-Bus: with iwd, or NetworkManager in wifi_nm.py.

Every command prints exactly one JSON object on stdout.

  wifi.py list                      -> {powered, scanning, state, networks:[...]}
  wifi.py scan                      -> trigger a scan (no-op if one is running)
  wifi.py connect <path>            -> connect a known/open network from the list
  wifi.py connect-new <path>        -> connect a new secured network; passphrase
                                       read as a JSON string on stdin
  wifi.py connect-hidden <ssid>     -> same, for a hidden network
  wifi.py disconnect
  wifi.py forget <known-path>
  wifi.py power on|off
"""
import json
import subprocess
import sys

import dbus

SVC = "net.connman.iwd"
IFACE = "net.connman.iwd."


def call(path, interface, method, *args, timeout=30):
    proxy = dbus.SystemBus().get_object(SVC, path, introspect=False)
    return getattr(dbus.Interface(proxy, interface), method)(*args, timeout=timeout)


def objects():
    data = call("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects")
    out = {}
    for path, ifaces in data.items():
        for iface, props in ifaces.items():
            if iface.startswith(IFACE):
                out.setdefault(str(path), {})[iface[len(IFACE):]] = props
    return out


def station_device(objs):
    """(device path, device props) of the first station-mode wifi device."""
    for path, ifs in objs.items():
        dev = ifs.get("Device")
        if dev and "Mode" in dev and dev.get("Mode") == "station":
            return path, dev
    for path, ifs in objs.items():  # powered-off devices may report no Mode
        dev = ifs.get("Device")
        if dev and "Adapter" in dev:
            return path, dev
    return None, None


def dbm_to_pct(dbm):
    return max(0, min(100, int((dbm + 100) * 2)))


def cmd_list():
    objs = objects()
    dev_path, dev = station_device(objs)
    if not dev_path:
        return {"ok": True, "present": False, "powered": False, "networks": []}
    station = objs.get(dev_path, {}).get("Station")
    res = {
        "ok": True,
        "present": True,
        "saved": sorted([dict(name=i["KnownNetwork"].get("Name", ""), knownPath=p)
                         for p, i in objs.items() if "KnownNetwork" in i], key=lambda n: n["name"]),
        "device": dev.get("Name", ""),
        "powered": bool(dev.get("Powered")) and station is not None,
        "scanning": bool(station and station.get("Scanning")),
        "state": station.get("State", "") if station else "off",
        "networks": [],
    }
    if not res["powered"] or not station:
        return res
    ordered = call(dev_path, IFACE + "Station", "GetOrderedNetworks")
    for path, signal in ordered:
        net = objs.get(path, {}).get("Network")
        if not net:
            continue
        dbm = signal / 100
        res["networks"].append({
            "path": path,
            "name": net.get("Name", ""),
            "type": net.get("Type", ""),  # open | psk | 8021x | wep
            "secure": net.get("Type") != "open",
            "connected": bool(net.get("Connected")),
            "known": "KnownNetwork" in net,
            "knownPath": net.get("KnownNetwork", ""),
            "dbm": dbm,
            "strength": dbm_to_pct(dbm),
        })
    # Connected network first, then iwd's own ranking (known + signal).
    res["networks"].sort(key=lambda n: not n["connected"])
    return res


def station_ready(objs, path):
    interfaces = objs.get(path, {})
    return interfaces.get("Device", {}).get("Powered", False) and "Station" in interfaces


def cmd_scan():
    objs = objects()
    dev_path, _ = station_device(objs)
    if not station_ready(objs, dev_path) or objs[dev_path]["Station"].get("Scanning"):
        return {"ok": True}
    try:
        call(dev_path, IFACE + "Station", "Scan")
    except dbus.DBusException as e:
        if not (e.get_dbus_name() or "").endswith((".InProgress", ".Busy")):
            # Power may have changed between GetManagedObjects and Scan.
            if station_ready(objects(), dev_path):
                raise
    return {"ok": True}


def interactive_connect(target, hidden=False):
    from wifi_agent import connect
    if not hidden:
        return connect(target)
    objs = objects()
    path, _ = station_device(objs)
    if not station_ready(objs, path):
        return {"ok": False, "error": "Wi-Fi is off"}
    return connect(target, path)


def cmd_connect(path):
    call(path, IFACE + "Network", "Connect", timeout=45)
    return {"ok": True}


def cmd_disconnect():
    dev_path, _ = station_device(objects())
    call(dev_path, IFACE + "Station", "Disconnect")
    return {"ok": True}


def cmd_forget(path):
    call(path, IFACE + "KnownNetwork", "Forget")
    return {"ok": True}


def cmd_power(state):
    dev_path, _ = station_device(objects())
    if state == "on":
        subprocess.run(["rfkill", "unblock", "wlan"], capture_output=True)
    call(dev_path, dbus.PROPERTIES_IFACE, "Set", IFACE + "Device", "Powered",
         dbus.Boolean(state == "on", variant_level=1))
    return {"ok": True}


MESSAGES = {
    "InvalidFormat": "Invalid password format",
    "Aborted": "Connection aborted",
    "NotFound": "Network not found",
    "NotConnected": "Not connected",
    "NotSupported": "This network is not supported",
    "NoAgent": "Saved password is missing · forget the network and connect again",
    "Timeout": "Timed out",
    "NoReply": "Timed out",
    "TimedOut": "Timed out",
    "NotAvailable": "Wi-Fi is not ready · try again",
    "ServiceUnknown": "Wi-Fi service unavailable",
    "NameHasNoOwner": "Wi-Fi service unavailable",
    "Busy": "Wi-Fi is busy",
    "InProgress": "Wi-Fi is busy",
    "AccessDenied": "Permission denied",
}


def friendly(error, connecting=False):
    """iwd tells errors apart by name. Their messages say no more, and may quote what was sent."""
    name = (getattr(error, "get_dbus_name", str)() or "").rpartition(".")[2]
    if name == "Failed" and connecting:
        return "Connection failed — wrong password?"
    return MESSAGES.get(name, "Wi-Fi operation failed")


HANDLERS = {
    "list": cmd_list,
    "scan": cmd_scan,
    "connect": cmd_connect,
    "connect-new": interactive_connect,
    "connect-hidden": lambda ssid: interactive_connect(ssid, hidden=True),
    "disconnect": cmd_disconnect,
    "forget": cmd_forget,
    "power": cmd_power,
}


def handlers():
    """iwd wherever it runs, also below NetworkManager. Asking for its name does not start it."""
    bus = dbus.SystemBus()
    if bus.name_has_owner(SVC) or not bus.name_has_owner("org.freedesktop.NetworkManager"):
        return HANDLERS
    import wifi_nm
    MESSAGES.update(wifi_nm.MESSAGES)
    return wifi_nm.HANDLERS


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("list", [])
    try:
        out = handlers()[cmd](*args)
    except Exception as e:  # report every failure as JSON for the UI
        # wifi_nm has texts of its own for most.
        out = {"ok": False, "error": getattr(e, "text", "") or friendly(e, cmd.startswith("connect"))}
    print(json.dumps(out))


if __name__ == "__main__":
    main(sys.argv[1:])
