"""Reconcile manual and timed quiet mode with opt-in GameMode overrides."""
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import dbus

STATE = Path(os.environ.get("XDG_STATE_HOME", Path.home()/".local/state")) / "cinna-bar/quiet.json"
MODE = "do-not-disturb"
SERVICE = "com.feralinteractive.GameMode"


def run(*args):
    return subprocess.check_output(args, timeout=4, text=True, stderr=subprocess.DEVNULL).strip()


def clients():
    bus = dbus.SessionBus()
    if not bus.name_has_owner(SERVICE):
        return []
    daemon = bus.get_object(SERVICE, "/com/feralinteractive/GameMode", introspect=False)
    result = []
    for pid, _ in dbus.Interface(daemon, SERVICE).ListGames(timeout=3):
        try:
            result.append(Path(f"/proc/{pid}/comm").read_text().strip())
        except OSError:
            result.append(str(pid))
    return result


def update(state, action, games, now):
    active = bool(games)
    try:
        quiet = MODE in run("makoctl", "mode").splitlines()
        mako = True
    except (OSError, subprocess.SubprocessError):
        quiet = mako = False
        if action in ("toggle", "off", "on", "30", "60", "today"):
            action = "status"
    if action == "toggle":
        action = "off" if quiet else "on"
    if action in ("auto", "boost"):
        state[action] = not state.get(action, False)
        if action == "auto":
            state.pop("override", None)
    if action in ("off", "on", "30", "60", "today"):
        state["manual"] = action != "off"
        state["override"] = active and action == "off"
        state["until"] = 0
        if action.isdigit():
            state["until"] = now + int(action) * 60
        elif action == "today":
            state["until"] = datetime.combine(datetime.fromtimestamp(now).date() + timedelta(days=1),
                                               datetime.min.time()).timestamp()
    elif mako and "manual" not in state:
        state["manual"] = quiet
    if not active:
        state.pop("override", None)
    if state.get("until") and now >= state["until"]:
        state.update(manual=False, until=0)
    target = state.get("manual", False) or (active and state.get("auto", False) and not state.get("override"))
    if mako and target != quiet:
        run("makoctl", "mode", "-a" if target else "-r", MODE)
    if active and state.get("boost"):
        if "previous" not in state:
            before = run("powerprofilesctl", "get")
            if before != "performance":
                run("powerprofilesctl", "set", "performance")
            state["previous"] = before
    elif "previous" in state:
        if run("powerprofilesctl", "get") == "performance":
            run("powerprofilesctl", "set", state["previous"])
        del state["previous"]
    if action == "hud":
        run("mangohudctl", "toggle", "no_display")
    return dict(state, quiet=mako and target, mako=mako, games=games)


def main(action):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    before = state.copy()
    try:
        games = clients()
        result = update(state, action, games, time.time())
    except (OSError, subprocess.SubprocessError, dbus.DBusException):
        result = dict(state, error="Action unavailable · check mako, power profile or HUD")
    if state != before:
        temp = STATE.with_suffix(".tmp")
        temp.write_text(json.dumps(state))
        temp.replace(STATE)
    print(json.dumps(result))


if __name__ == "__main__":
    main(sys.argv[1])
