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

# The user's own files come first and replace system ones with the same name.
DIRS = [
    os.path.expanduser("~/.local/share/applications"),
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
    "/var/lib/flatpak/exports/share/applications",
    "/usr/local/share/applications",
    "/usr/share/applications",
]


def scan(dirs) -> dict[str, str]:
    ids: dict[str, str] = {}
    classes: dict[str, str] = {}
    seen = set()

    def add(icons: dict[str, str], key: str) -> None:
        key = key.strip().lower()
        if key:
            icons.setdefault(key, icon)

    for folder in dirs:
        for path in sorted(glob.glob(os.path.join(folder, "*.desktop"))):
            base = os.path.basename(path)[: -len(".desktop")]
            if base in seen:
                continue
            try:
                cp = configparser.ConfigParser(interpolation=None, strict=False)
                cp.read(path, encoding="utf-8")
            except Exception:
                continue
            if not cp.has_section("Desktop Entry"):
                continue
            entry = cp["Desktop Entry"]
            icon = (entry.get("Icon") or "").strip()
            if not icon:
                continue
            seen.add(base)
            add(ids, base)
            add(ids, base.split(".")[-1])
            # Reverse-DNS ids also get their dotted prefixes as keys, so a window
            # whose app-id differs only in the last segment still matches
            # (Godot reports org.godotengine.Editor; the id is org.godotengine.Godot).
            parts = base.split(".")
            while len(parts) > 2:
                parts.pop()
                add(ids, ".".join(parts))
            add(classes, entry.get("StartupWMClass") or "")
    # StartupWMClass is the most authoritative window-class match.
    return ids | classes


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


def main() -> None:
    icons = scan(DIRS)
    files = {name: path for name in set(icons.values()) if (path := find_file(name))}
    print(json.dumps({"icons": icons, "files": files}))


if __name__ == "__main__":
    main()
