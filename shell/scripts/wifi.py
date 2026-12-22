#!/usr/bin/env python3
"""iwd helper for the Quickshell Wi-Fi popup (D-Bus via busctl and a temporary agent).

This box runs iwd (no NetworkManager), so Quickshell's Networking module can't
drive it. Every command prints exactly one JSON object on stdout.

  wifi.py list                      -> {powered, scanning, state, networks:[...]}
  wifi.py scan                      -> trigger a scan (no-op if one is running)
  wifi.py connect <network-path>    -> connect a known/open network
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

SVC = "net.connman.iwd"
IFACE = "net.connman.iwd."


def busctl(*args, timeout=30):
    r = subprocess.run(["busctl", "--system", "--json=short", *args],
                       capture_output=True, text=True, timeout=timeout)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip() or "busctl failed")
    return json.loads(r.stdout)["data"] if r.stdout.strip() else None


def objects():
    data = busctl("call", SVC, "/", "org.freedesktop.DBus.ObjectManager",
                  "GetManagedObjects")[0]
    out = {}
    for path, ifaces in data.items():
        for iface, props in ifaces.items():
            if iface.startswith(IFACE):
                out.setdefault(path, {})[iface[len(IFACE):]] = {
                    k: v["data"] for k, v in props.items()}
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
    ordered = busctl("call", SVC, dev_path, IFACE + "Station",
                     "GetOrderedNetworks")[0]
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
        busctl("call", SVC, dev_path, IFACE + "Station", "Scan")
    except RuntimeError as e:
        if "InProgress" not in str(e) and "Busy" not in str(e):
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
    busctl("call", SVC, path, IFACE + "Network", "Connect", timeout=45)
    return {"ok": True}


def cmd_disconnect():
    dev_path, _ = station_device(objects())
    busctl("call", SVC, dev_path, IFACE + "Station", "Disconnect")
    return {"ok": True}


def cmd_forget(path):
    busctl("call", SVC, path, IFACE + "KnownNetwork", "Forget")
    return {"ok": True}


def cmd_power(state):
    dev_path, _ = station_device(objects())
    if state == "on":
        subprocess.run(["rfkill", "unblock", "wlan"], capture_output=True)
    busctl("set-property", SVC, dev_path, IFACE + "Device", "Powered", "b",
           "true" if state == "on" else "false")
    return {"ok": True}


def friendly(err):
    e = err.lower()
    if "invalidformat" in e or "invalid format" in e:
        return "Invalid password format"
    if "failed" in e and ("passphrase" in e or "authentication" in e):
        return "Wrong password"
    if "operation failed" in e or "net.connman.iwd.failed" in e:
        return "Connection failed — wrong password?"
    if "aborted" in e:
        return "Connection aborted"
    if "notfound" in e or "not found" in e:
        return "Network not found"
    if "timeout" in e or "timed out" in e:
        return "Timed out"
    if "noreply" in e:
        return "Timed out"
    if "notavailable" in e or "serviceunknown" in e:
        return "Wi-Fi service unavailable"
    if "busy" in e or "inprogress" in e:
        return "Wi-Fi is busy"
    return "Wi-Fi operation failed"


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("list", [])
    handlers = {
        "list": cmd_list,
        "scan": cmd_scan,
        "connect": cmd_connect,
        "connect-new": interactive_connect,
        "connect-hidden": lambda ssid: interactive_connect(ssid, hidden=True),
        "disconnect": cmd_disconnect,
        "forget": cmd_forget,
        "power": cmd_power,
    }
    try:
        out = handlers[cmd](*args)
    except Exception as e:  # report every failure as JSON for the UI
        out = {"ok": False, "error": friendly(str(e))}
    print(json.dumps(out))


if __name__ == "__main__":
    main(sys.argv[1:])
