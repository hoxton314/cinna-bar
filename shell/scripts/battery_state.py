"""Per-device threshold crossings and conservative discharge estimates."""
import subprocess
import time

LEVELS = (5, 10, 20)
# Readings wobble by a point or two. Only a larger rise counts as charging.
WOBBLE = 3


class BatteryState:
    def __init__(self):
        self.history = {}

    def enrich(self, devices):
        now = time.time()
        for d in devices:
            pct = d["percentage"]
            if pct < 0:
                continue
            key = d.get("address") or d["name"]
            # Start of this discharge, and the lowest reading since then. A new
            # device counts as full before, so a low one alerts at once.
            start, first, low = self.history.get(key, (now, pct, 101))
            if d.get("charging") or pct >= low + WOBBLE or now - start > 86400:
                start, first, low = now, pct, pct
            else:
                if any(pct <= level < low for level in LEVELS):
                    try:
                        subprocess.Popen(["notify-send", "-a", "Batteries", "--",
                                          d["name"], f"Battery low · {pct}%"])
                    except OSError:
                        pass
                low = min(low, pct)
                if first - pct >= 3 and now - start >= 600:
                    d["remaining"] = round((now-start) / (first-pct) * pct / 60)
            self.history[key] = start, first, low
            # Whole minutes, so an unchanged battery does not redraw the bar.
            d.setdefault("readAt", int(now // 60 * 60))
        return devices
