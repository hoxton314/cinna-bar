"""Read link details only while the network panel is open."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys


def run(*args):
    try:
        return subprocess.check_output(args, timeout=3, text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def channel(freq):
    if freq == 2484:
        return 14
    if 2412 <= freq <= 2472:
        return (freq - 2407) // 5
    if 5000 <= freq < 5950:
        return (freq - 5000) // 5
    if freq >= 5955:
        return (freq - 5950) // 5


def read(name, default=""):
    try:
        return name.read_text().strip()
    except OSError:
        return default


def details():
    rows = []
    routes = []
    for family in ("-4", "-6"):
        routes.extend(json.loads(run("ip", "-j", family, "route", "show", "table", "all") or "[]"))
    ts = json.loads(run("tailscale", "status", "--json") or "{}") if shutil.which("tailscale") else {}
    for link in json.loads(run("ip", "-j", "-d", "address") or "[]"):
        dev = link["ifname"]
        path = Path("/sys/class/net") / dev
        if dev.startswith("tailscale") or link.get("linkinfo", {}).get("info_kind") in ("wireguard", "tun"):
            kind = "VPN"
        elif (path/"wireless").exists() or (path/"phy80211").exists():
            kind = "Wi-Fi"
        elif (path/"device").exists() and link["link_type"] == "ether":
            kind = "Ethernet"
        else:
            continue
        ips = [a["local"] for a in link["addr_info"] if a["scope"] != "host"]
        routes_here = [r for r in routes if r.get("dev") == dev and r.get("type","unicast") == "unicast"]
        gateway = [r["gateway"] for r in routes_here if r.get("gateway") and r.get("dst") == "default"]
        dns = run("resolvectl", "dns", dev).partition(": ")[2]
        speed = read(path/"speed")
        summary = "Connected" if ips else "Disconnected"
        if kind == "Ethernet" and speed.isdigit():
            summary += f" · {speed} Mb/s"
        if kind == "Wi-Fi":
            wifi = run("iw", "dev", dev, "link")
            sig = re.search(r"signal:\s+(-?\d+)", wifi)
            freq = re.search(r"freq:\s+(\d+)", wifi)
            if sig and freq:
                summary = f"{sig[1]} dBm · {freq[1]} MHz · ch {channel(int(freq[1])) or '–'}"
        rows.append(dict(name=dev, kind=kind, summary=summary, ips=ips, dns=dns,
                         gateway=", ".join(gateway), routes=[r.get("dst", "") for r in routes_here],
                         rx=int(read(path/"statistics/rx_bytes","0")), tx=int(read(path/"statistics/tx_bytes","0"))))
    return dict(links=rows, tailscale=ts.get("BackendState", ""))


if __name__ == "__main__":
    error = ""
    if len(sys.argv) > 1:
        try:
            # Any flag makes `up` demand every other non-default setting again.
            action = "up" if sys.argv[1] == "up" else "down"
            subprocess.run(["tailscale", action], timeout=10, capture_output=True, check=True)
        except (OSError, subprocess.SubprocessError):
            error = "Tailscale requires login or operator access"
    print(json.dumps(dict(details(), error=error)))
