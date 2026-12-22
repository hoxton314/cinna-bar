# /// script
# requires-python = ">=3.12"
# dependencies = ["recurring-ical-events>=3,<4", "holidays>=0.70,<1", "google-auth-oauthlib>=1.2,<2"]
# ///
"""Combine private HTTPS calendar feeds. Never log the feed URL."""
import ipaddress
import json
import os
import re
import socket
import sys
import tempfile
import time
import uuid
from datetime import date, datetime, timedelta
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, build_opener
from zoneinfo import ZoneInfo

import holidays
import icalendar
import recurring_ical_events

HOME = Path.home()
CONFIG = Path(os.getenv("XDG_CONFIG_HOME", HOME / ".config")) / "cinna-bar" / "calendar" / "feeds.json"
CACHE = Path(os.getenv("XDG_CACHE_HOME", HOME / ".cache")) / "cinna-bar" / "calendar"
DAY = timedelta(days=1)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def store(path, content):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(content)
        tmp.close()
        # Replace the destination atomically. Both files stay private.
        os.replace(tmp.name, path)


def fetch(url):
    address = urlsplit(url)
    if (address.scheme != "https" or not address.hostname or address.username or address.hostname.endswith(".example")
            or any(not ipaddress.ip_address(a[4][0]).is_global for a in socket.getaddrinfo(address.hostname, 443))):
        raise ValueError("Invalid calendar address")
    with build_opener(NoRedirect).open(url, timeout=8) as response:
        data = response.read(16 * 1024 * 1024 + 1)
    if len(data) > 16 * 1024 * 1024 or not data.strip().startswith(b"BEGIN:VCALENDAR"):
        raise ValueError("Invalid calendar")
    return data


def events(data, start, end):
    calendar = icalendar.Calendar.from_ical(data)
    result = []
    for item in recurring_ical_events.of(calendar).between(start - DAY, end + DAY):
        if item.get("STATUS") == "CANCELLED":
            continue
        first = item.decoded("DTSTART")
        last = item.decoded("DTEND") if "DTEND" in item else first
        timed = isinstance(first, datetime)
        if timed:
            first, last = first.astimezone(), last.astimezone()
            begin = first.date()
            finish = max(begin, (last - timedelta(microseconds=1)).date())
        else:
            begin, finish = first, max(first, last - DAY)
        day = max(begin, start)
        while day <= finish and day < end:
            label = first.strftime("%H:%M") if timed and day == begin else "All day"
            result.append(dict(day=day.isoformat(), time=label, title=str(item.get("SUMMARY") or "Busy")))
            day += DAY
    return sorted(result, key=lambda e: (e["day"], e["time"] != "All day", e["time"]))


def read_feeds():
    return json.loads(CONFIG.read_text()) if CONFIG.exists() else []


def cache(feed):
    return CACHE / (feed["id"] + ".ics")


def add_feed(feeds, url, name, start):
    if any(feed["url"] == url for feed in feeds):
        return
    feed = dict(id=uuid.uuid4().hex, name=name, url=url)
    data = fetch(url)
    events(data, start, start + 42 * DAY)
    store(cache(feed), data)
    feeds.append(feed)
    store(CONFIG, json.dumps(feeds).encode())


def subscribe_google(url):
    add_feed(read_feeds(), url, "Google · iCal", date.today())


def public_holidays(country, language, start, end):
    """The country is a code with an optional region, "DE-BY". Defaults to the locale's."""
    if not country:
        name = os.getenv("LC_ALL") or os.getenv("LC_TIME") or os.getenv("LANG") or ""
        found = re.match(r"[a-z]+_([A-Z]{2})", name)
        country = found[1] if found else ""
    country, _, region = country.partition("-")
    try:
        place = holidays.country_holidays(country, subdiv=region or None)
        # Languages are "pl" or "en_US" depending on the country, so "en" has to find "en_US".
        known = sorted(place.supported_languages, key=lambda name: (name != language, name))
        language = next((name for name in known if language and name.split("_")[0] == language.split("_")[0]), None)
        days = holidays.country_holidays(country, subdiv=region or None, years={start.year, end.year},
                                         language=language)
    except (NotImplementedError, KeyError):
        return {}
    return {day.isoformat(): title for day, title in days.items() if start <= day < end}


def agenda(start, action, country="none", language=""):
    end = start + 42 * DAY
    token = CONFIG.with_name("token.json")
    zones = CONFIG.with_name("zones.json")
    result = dict(holidays=public_holidays(country, language, start, end),
                  events=[], sources=[], zones=[], start=str(start), error="")
    feeds = read_feeds()
    item = {} if action in ("disconnect", "list", "refresh") else json.loads(sys.stdin.readline())
    if isinstance(item, str):
        item = {"url": item}

    try:
        names = json.loads(zones.read_text()) if zones.exists() else []
        if action == "zone":
            name = ZoneInfo(item["name"].strip()).key
            names = [z for z in names if z != name] if name in names else (names + [name])[:5]
            store(zones, json.dumps(names).encode())
        for name in names:
            result["zones"].append(dict(name=name, offset=datetime.now(ZoneInfo(name)).utcoffset().total_seconds()))
        if action == "connect":
            add_feed(feeds, item["url"].strip(), item.get("name") or "Calendar", start)
        if action in ("disconnect", "remove"):
            for feed in feeds.copy():
                if action == "disconnect" or feed["id"] == item["id"]:
                    cache(feed).unlink(missing_ok=True)
                    feeds.remove(feed)
            if feeds:
                store(CONFIG, json.dumps(feeds).encode())
            else:
                CONFIG.unlink(missing_ok=True)
    except Exception:
        result["error"] = "Check calendar address or time zone"
    for i, feed in enumerate(feeds):
        color = ["#7aa2f7", "#9ece6a", "#bb9af7", "#ff9e64", "#f7768e"][i % 5]
        result["sources"].append(dict(id=feed["id"], name=feed["name"], color=color))
        path = cache(feed)
        try:
            if action == "refresh" or not path.exists() or time.time() - path.stat().st_mtime >= 900:
                data = fetch(feed["url"])
                events(data, start, end)
                store(path, data)
        except Exception:
            result["error"] = "Offline · showing cached events"
        try:
            result["events"].extend(dict(row, color=color) for row in events(path.read_bytes(), start, end))
        except Exception:
            result["error"] = "Calendar unavailable"
    if action == "unlink":
        token.unlink(missing_ok=True)
    if token.exists():
        try:
            import google_events
            google_events.sync(token, action, item, start, end, result, store)
        except Exception:
            result["error"] = "Google sync failed · refresh before retrying"
    result["google"] = token.exists()
    result["connected"] = bool(feeds or token.exists())
    result["events"].sort(key=lambda e: (e["day"], e["time"] != "All day", e["time"]))
    return result


if __name__ == "__main__":
    if sys.argv[1] == "oauth":
        from google_pair import pair
        print(json.dumps({"error": pair(CONFIG.with_name("token.json"), store, subscribe_google)}))
    else:
        print(json.dumps(agenda(date.fromisoformat(sys.argv[1]), *sys.argv[2:])))
