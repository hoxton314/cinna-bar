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


def mako():
    """Identity of the running mako: a new one starts without modes. The bus id
    makes it differ between logins, where the same names come back."""
    try:
        bus = dbus.SessionBus()
        return bus.call_blocking(dbus.BUS_DAEMON_NAME, dbus.BUS_DAEMON_PATH, dbus.BUS_DAEMON_IFACE, "GetId", "", ()) \
            + bus.get_name_owner("org.freedesktop.Notifications")
    except dbus.DBusException:
        return ""


def update(state, action, games, now, session=""):
    active = bool(games)
    error = ""
    try:
        quiet = MODE in run("makoctl", "mode").splitlines()
        found = True
    except (OSError, subprocess.SubprocessError):
        quiet = found = False
        if action in ("toggle", "off", "on", "30", "60", "today"):
            action = "status"
    if found and session and state.get("session") == session and state.get("applied", quiet) != quiet:
        # Switched outside the bar, for example with a key binding.
        state.update(manual=quiet, until=0, override=active and not quiet)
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
    elif found and "manual" not in state:
        state["manual"] = quiet
    if not active:
        state.pop("override", None)
    if state.get("until") and now >= state["until"]:
        state.update(manual=False, until=0)
    target = state.get("manual", False) or (active and state.get("auto", False) and not state.get("override"))
    if found and target != quiet:
        try:
            run("makoctl", "mode", "-a" if target else "-r", MODE)
        except (OSError, subprocess.SubprocessError):
            target, error = quiet, "Could not switch quiet mode"
    if found:
        state.update(applied=target, session=session)
    try:
        boost(state, active)
    except (OSError, subprocess.SubprocessError):
        error = "Power profile unavailable"
    if action == "hud":
        try:
            run("mangohudctl", "toggle", "no_display")
        except (OSError, subprocess.SubprocessError):
            error = "HUD unavailable · is a game with MangoHud running?"
    return dict(state, quiet=found and target, mako=found, games=games, error=error)


def boost(state, active):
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


def main(action):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    before = state.copy()
    try:
        result = update(state, action, clients(), time.time(), mako())
    except (OSError, dbus.DBusException):
        result = dict(error="GameMode is not responding · try again")
    if state != before:
        temp = STATE.with_suffix(".tmp")
        temp.write_text(json.dumps(state))
        temp.replace(STATE)
    print(json.dumps(result))


if __name__ == "__main__":
    main(sys.argv[1])
