#!/usr/bin/env python3
"""Read system counters once for all screens. One JSON object per update."""
import csv
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import dbus
import nvml
from processes import Processes
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


def run(*args):
    return subprocess.check_output(args, timeout=2, stderr=subprocess.DEVNULL,
                                   text=True, errors="replace", env={**os.environ, "LC_ALL": "C"})


def emit(**values):
    print(json.dumps(values), flush=True)


def size(mib):
    return f"{mib / 1024:.1f}G" if mib >= 1024 else f"{mib:.0f}M"


def summary(used, total):
    return f"{round(used / 1024)}/{round(total / 1024)}G"


def cpu_sample():
    counters = {}
    with open("/proc/stat") as stats:
        for line in stats:
            if not line.startswith("cpu"):
                break
            name, *fields = line.split()
            ticks = list(map(int, fields[:8]))
            counters[name] = (sum(ticks), ticks[3] + ticks[4])
    return counters


def usage(previous, current):
    result = {}
    for key, (total, idle) in current.items():
        old_total, old_idle = previous.get(key, (total, idle))
        if total > old_total:
            busy = 1 - (idle - old_idle) / (total - old_total)
            result[key] = round(100 * min(1, max(0, busy)))
    return result


def temperature():
    for hw in Path("/sys/class/hwmon").glob("hwmon*"):
        try:
            if (hw / "name").read_text().strip() in {"k10temp", "zenpower", "coretemp"}:
                return round(int((hw / "temp1_input").read_text()) / 1000)
        except (OSError, ValueError):
            continue
    return None


def memory():
    fields = {}
    with open("/proc/meminfo") as info:
        for line in info:
            name, value, *_ = line.split()
            fields[name] = int(value) / 1024
    total = fields["MemTotal:"]
    used = total - fields["MemAvailable:"]
    return {"mem": summary(used, total), "util": round(100 * used / total, 1),
            "free": size(fields["MemAvailable:"]), "cache": size(fields["Cached:"]),
            "swap": size(fields["SwapTotal:"] - fields["SwapFree:"]) + " / " + size(fields["SwapTotal:"]),
            "ttMem": f"Memory: {size(used)} / {size(total)} ({used / total:.0%})"}


def top_memory():
    rss = {}
    for proc in Path("/proc").glob("[0-9]*/status"):
        try:
            name = None
            for line in proc.read_text(errors="replace").splitlines():
                if line.startswith("Name:"):
                    name = line[5:].strip()
                if name and line.startswith("VmRSS:"):
                    rss[name] = rss.get(name, 0) + int(line.split()[1]) / 1024
                    break
        except (OSError, ValueError):
            continue
    return "\n".join(f"{size(rss[n]):>7}  {n}" for n in sorted(rss, key=rss.get, reverse=True)[:10])


def parse_gpu(output):
    return summarize_gpu(csv.reader(output.splitlines(), skipinitialspace=True))


def summarize_gpu(rows):
    cards = []
    for row in rows:
        if len(row) < 6:
            continue
        index, name, util, temp, used, total, *extras = row
        try:
            util, temp, used, total = (round(float(v)) for v in (util, temp, used, total))
        except (ValueError, OverflowError):
            continue
        if not (index.isdigit() and 0 <= util <= 100 and 0 <= temp < 200
                and 0 <= used <= total and total > 0):
            continue
        if not cards:
            metrics = {k: round(float(v)) for k, v in zip(("watts", "limit", "clock", "memClock", "fan"), extras)
                       if v.replace(".", "", 1).isdigit()}
        cards.append((index, name, util, temp, used, total))
    if not cards:
        return {}
    index, _, util, temp, used, total = cards[0]
    return {**metrics, "name": cards[0][1], "index": index, "util": util, "temp": temp, "mem": summary(used, total),
            "ttUtil": "\n".join(f"{name}: {u}%  {t}°C" for _, name, u, t, _, _ in cards),
            "ttMem": "\n".join(f"{name}: {size(m)} / {size(cap)} ({m / cap:.0%})"
                               for _, name, _, _, m, cap in cards)}


def gpu():
    # nvidia-smi initializes the driver on each run, about 40 ms of CPU time.
    try:
        return summarize_gpu(nvml.cards())
    except (OSError, AttributeError):
        pass
    if not shutil.which("nvidia-smi"):
        return {}
    return parse_gpu(run("nvidia-smi", "--format=csv,noheader,nounits",
                         "--query-gpu=index,name,utilization.gpu,temperature.gpu,memory.used,memory.total,"
                         "power.draw,power.limit,clocks.gr,clocks.mem,fan.speed"))


def top_gpu(index):
    rows = run("nvidia-smi", "-i", index, "--query-compute-apps=used_memory,name",
               "--format=csv,noheader,nounits")
    apps = []
    for row in csv.reader(rows.splitlines(), skipinitialspace=True):
        if len(row) >= 2 and row[0].isdigit() and row[1].strip():
            apps.append((int(row[0]), os.path.basename(row[1].split()[0])))
    return "\n".join(f"{size(m):>7}  {name}" for m, name in sorted(apps, reverse=True)[:10])


def default_device():
    for family in ("-4", "-6"):
        routes = json.loads(run("ip", "-j", family, "route", "show", "default"))
        candidates = [r for r in routes if r.get("dev") and "linkdown" not in r.get("flags", [])]
        if candidates:
            return min(candidates, key=lambda r: r.get("metric", 0))["dev"]
    return None


def rates(old, new):
    dev, now, rx, tx = new
    if not old or old[0] != dev or now <= old[1] or rx < old[2] or tx < old[3]:
        return 0, 0
    return (rx - old[2]) / (now - old[1]), (tx - old[3]) / (now - old[1])


class Network:
    previous = None

    def read(self):
        dev = default_device()
        if not dev:
            self.previous = None
            return {}
        root = Path("/sys/class/net") / dev
        sample = (dev, time.monotonic(), int((root / "statistics/rx_bytes").read_text()),
                  int((root / "statistics/tx_bytes").read_text()))
        down, up = rates(self.previous, sample)
        self.previous = sample
        data = {"dev": dev, "downRate": down, "upRate": up}
        if (root / "wireless").exists() or (root / "phy80211").exists():
            data["state"] = "wifi"
            try:
                link = run("iw", "dev", dev, "link")
            except (OSError, subprocess.SubprocessError):
                link = ""  # iw is optional, it only adds the name and signal
            for line in link.splitlines():
                key, _, value = line.strip().partition(": ")
                if key == "SSID":
                    data["essid"] = value
                elif key == "freq":
                    data["freq"] = int(value.split('.')[0])
                elif key == "signal":
                    data["strength"] = min(100, max(0, 2 * (int(value.split()[0]) + 100)))
        else:
            data["state"] = "ethernet" if (root / "device").exists() else "virtual"
        return data


def watch_game_mode():
    name = "com.feralinteractive.GameMode"
    path = "/com/feralinteractive/GameMode"
    bus = dbus.SessionBus()

    current_owner = None

    def changed(interface, props, invalidated, sender=None):
        if current_owner and sender == current_owner and "ClientCount" in props:
            emit(game=props["ClientCount"] > 0)

    def owner_changed(owner):
        nonlocal current_owner
        current_owner = owner
        if not owner:
            emit(game=False)
            return
        try:
            proxy = bus.get_object(owner, path, introspect=False)
            count = dbus.Interface(proxy, dbus.PROPERTIES_IFACE).Get(name, "ClientCount", timeout=2)
            emit(game=count > 0)
        except dbus.DBusException:
            emit(game=False)

    bus.add_signal_receiver(changed, "PropertiesChanged", dbus.PROPERTIES_IFACE,
                            path=path, arg0=name, sender_keyword="sender")
    return bus.watch_name_owner(name, owner_changed)


def watch_quiet_mode():
    """mako's modes also change outside the bar, for example with a key binding."""
    def changed(interface, props, invalidated):
        if "Modes" in props or "Modes" in invalidated:
            emit(quiet=True)

    dbus.SessionBus().add_signal_receiver(changed, "PropertiesChanged", dbus.PROPERTIES_IFACE,
                                          path="/fr/emersion/Mako", arg0="fr.emersion.Mako")


class Stats:
    def __init__(self):
        self.network = Network()
        self.previous = {}
        self.card = {}
        self.processes = Processes()
        self.energy = None
        self.detail = ""
        self.last = {}
        # A reading wakes a sleeping card, and an open connection keeps it awake.
        self.sleepers = nvml.sleepers()
        self.tasks = {"cpu": (2, self.cpu), "ram": (5, memory), "gpu": (30 if self.sleepers else 5, self.gpu),
                      "network": (5, self.network.read)}

    def gpu(self):
        if any(map(nvml.asleep, self.sleepers)):
            nvml.close()
            return {"asleep": True}
        try:
            return gpu()
        finally:
            if self.sleepers and self.detail not in ("gpu", "vram"):
                nvml.close()

    def cpu(self):
        sample = cpu_sample()
        load = usage(self.previous, sample)
        self.previous = sample
        value = load.get("cpu")
        result = {"util": value, "temp": temperature()}
        if self.detail == "cpu" and value is not None:
            result["cores"] = [v for k, v in load.items() if k != "cpu"]
            speeds = [float(line.split(":")[1]) for line in Path("/proc/cpuinfo").read_text().splitlines()
                      if line.startswith("cpu MHz")]
            if speeds:
                result["ghz"] = round(sum(speeds) / len(speeds) / 1000, 2)
            try:
                energy = int(Path("/sys/class/powercap/intel-rapl:0/energy_uj").read_text())
                now = time.monotonic()
                if self.energy and energy >= self.energy[0]:
                    result["watts"] = round((energy - self.energy[0]) / (now - self.energy[1]) / 1e6)
                self.energy = energy, now
            except (OSError, ValueError):
                pass
            result["ttUtil"] = "\n".join(f"Core {n[3:]:>2}: {pct:3}%" for n, pct in load.items()
                                         if n != "cpu")
        return result

    def command(self, stream, condition):
        line = stream.readline()
        if not line:
            self.loop.quit()
            return False
        key = line.decode().strip()
        if key == "refresh":
            self.last.pop("network", None)
        elif key.startswith("terminate ") and self.detail == "processes":
            _, pid, start = key.split()
            emit(message="Termination requested" if self.processes.terminate(int(pid), start)
                 else "Process unavailable or permission denied")
        elif key in ("cpu", "ram", "gpu", "vram", "processes", "none"):
            if self.detail == "processes" and key != "processes":
                self.processes = Processes()
            self.detail = key
            self.last.pop("detail", None)
            if key == "cpu" and time.monotonic() - self.last.get("cpu", 0) >= 0.5:
                self.last.pop("cpu", None)
        return self.tick()

    def tick(self):
        now = time.monotonic()
        for key, (interval, read) in self.tasks.items():
            if key == self.detail or (key == "gpu" and self.detail == "vram"):
                interval = 1
            if now - self.last.get(key, -interval) < interval:
                continue
            try:
                data = read()
            except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                data = {}
            if key == "gpu":
                self.card = data
            self.last[key] = now
            emit(**{key: data})
        if self.detail == "processes" and now - self.last.get("detail", -2) >= 2:
            emit(processes=self.processes.snapshot())
            self.last["detail"] = now
        if now - self.last.get("detail", -2) >= 2 and self.detail in ("ram", "vram"):
            try:
                extra = top_memory() if self.detail == "ram" else top_gpu(self.card["index"])
            except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                extra = ""
            emit(detail=extra, metric=self.detail)
            self.last["detail"] = now
        return True

    def start(self):
        DBusGMainLoop(set_as_default=True)
        self.loop = GLib.MainLoop()
        try:
            self.watcher = watch_game_mode()
            watch_quiet_mode()
        except dbus.DBusException:
            emit(game=False)
        self.tick()
        GLib.timeout_add(1000, self.tick)
        GLib.io_add_watch(sys.stdin.buffer.raw, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.command)
        self.loop.run()


if __name__ == "__main__":
    Stats().start()
