#!/usr/bin/env python3
"""Build a JSON map of window-class / app-id -> icon name by scanning desktop
files, the way an app launcher does. Quickshell's DesktopEntries comes up empty
in this session, so we read the .desktop files directly (independent of
XDG_DATA_DIRS). The QML side resolves the icon NAME via Quickshell.iconPath,
which handles the icon theme + /usr/share/pixmaps.

Keys (all lowercased) point at the entry's Icon= value:
  - the desktop-file id (basename without .desktop)
  - the last dotted segment of the id (org.gnome.Nautilus -> nautilus)
  - StartupWMClass (the Wayland/X app-id apps report as their window class)

Output: {"icons": {key: icon-name}, "files": {icon-name: absolute path}}.
"files" is a hicolor/pixmaps fallback for when the Qt icon theme misses a name:
Qt caches the theme per process, so icons installed after qs started stay
invisible to Quickshell.iconPath until a restart.
"""

import configparser
import glob
import json
import os
import sys

DIRS = [
    "/usr/share/applications",
    "/usr/local/share/applications",
    os.path.expanduser("~/.local/share/applications"),
    "/var/lib/flatpak/exports/share/applications",
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
]

icon_map: dict[str, str] = {}


def add(key: str, icon: str) -> None:
    if not key or not icon:
        return
    key = key.strip().lower()
    # First writer wins, but prefer a StartupWMClass match if one shows up later
    # (handled by passing prefer=True for those).
    if key and key not in icon_map:
        icon_map[key] = icon


def add_pref(key: str, icon: str) -> None:
    if not key or not icon:
        return
    icon_map[key.strip().lower()] = icon


for d in DIRS:
    for path in sorted(glob.glob(os.path.join(d, "*.desktop"))):
        try:
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            cp.read(path, encoding="utf-8")
        except Exception:
            continue
        if not cp.has_section("Desktop Entry"):
            continue
        e = cp["Desktop Entry"]
        icon = (e.get("Icon") or "").strip()
        if not icon:
            continue
        base = os.path.basename(path)[: -len(".desktop")]
        add(base, icon)
        add(base.split(".")[-1], icon)
        # Reverse-DNS ids also get their dotted prefixes as keys, so a window
        # whose app-id differs only in the last segment still matches
        # (Godot reports org.godotengine.Editor; the id is org.godotengine.Godot).
        parts = base.split(".")
        while len(parts) > 2:
            parts.pop()
            add(".".join(parts), icon)
        # StartupWMClass is the most authoritative window-class match.
        add_pref((e.get("StartupWMClass") or "").strip(), icon)

ICON_ROOTS = [
    os.path.expanduser("~/.local/share/icons/hicolor"),
    "/usr/local/share/icons/hicolor",
    "/usr/share/icons/hicolor",
]


def size_rank(path: str) -> int:
    # .../hicolor/<NxN|scalable>/apps/name.ext -> bigger is better, svg best.
    d = path.split(os.sep)[-3]
    if d == "scalable":
        return 100000
    try:
        return int(d.split("x")[0].split("@")[0])
    except ValueError:
        return 0


def find_file(name: str) -> str:
    if name.startswith("/"):
        return name if os.path.isfile(name) else ""
    for root in ICON_ROOTS:
        hits = [p for ext in ("svg", "png") for p in glob.glob(os.path.join(root, "*", "apps", f"{name}.{ext}"))]
        if hits:
            return max(hits, key=size_rank)
    for ext in ("svg", "png", "xpm"):
        p = f"/usr/share/pixmaps/{name}.{ext}"
        if os.path.isfile(p):
            return p
    return ""


files = {}
for name in set(icon_map.values()):
    f = find_file(name)
    if f:
        files[name] = f

print(json.dumps({"icons": icon_map, "files": files}))
