"""Run with uv, in the locked environment of agenda.py. Uses only local fixture data."""
import os
from datetime import date, datetime
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "shell/scripts"))
import agenda
import event_days
import google_events
import google_pair
import requests
from google.auth.exceptions import RefreshError
from urllib.parse import urlsplit, parse_qs
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from unittest.mock import Mock
import json

FEED = b"""BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Test//EN
BEGIN:VEVENT
UID:weekly
DTSTART:20260322T090000Z
DTEND:20260322T100000Z
RRULE:FREQ=WEEKLY;COUNT=3
EXDATE:20260405T090000Z
SUMMARY:Meeting
END:VEVENT
BEGIN:VEVENT
UID:holiday
DTSTART;VALUE=DATE:20260329
DTEND;VALUE=DATE:20260331
SUMMARY:Trip
END:VEVENT
END:VCALENDAR
"""


class AgendaTests(unittest.TestCase):
    def test_browser_pairing(self):
        opened = Event()
        urls = []
        def launch(url):
            urls.append(url)
            opened.set()
            return True

        config = dict(installed=dict(client_id="sample.apps.googleusercontent.com",
                                     client_secret="fixture", token_uri="https://invalid.example"))
        with tempfile.TemporaryDirectory() as d, patch.object(google_pair.webbrowser, "open", launch), \
                patch.object(google_pair.InstalledAppFlow, "fetch_token") as fetch, \
                patch.object(google_pair.InstalledAppFlow, "credentials", Mock(to_json=lambda: "{}")), \
                ThreadPoolExecutor(1) as pool:
            token = Path(d)/"token.json"
            client = token.with_name("client.json")
            task = pool.submit(google_pair.pair, token, agenda.store, Mock())
            self.assertTrue(opened.wait(3))
            start = urls[0]
            origin = "http://" + urlsplit(start).netloc
            try:
                wizard = requests.get(start, timeout=2)
                self.assertIn("Desktop app", wizard.text)
                self.assertEqual(wizard.headers["Referrer-Policy"], "same-origin")
                files = {"client": ("desktop.json", json.dumps(config))}
                for headers in ({}, {"Origin": "null"}, {"Origin": "https://example.org"}):
                    self.assertEqual(requests.post(start, headers=headers, files=files, timeout=2).status_code, 403)
                res = requests.post(start, headers={"Origin": origin}, files=files,
                                    allow_redirects=False, timeout=2)
                self.assertEqual(res.status_code, 303)
                auth = urlsplit(res.headers["Location"])
                self.assertEqual(auth.hostname, "accounts.google.com")
                params = parse_qs(auth.query)
                self.assertEqual(params["code_challenge_method"], ["S256"])
                callback = params["redirect_uri"][0]
                self.assertEqual(requests.get(callback, params={"state":"bad"}, timeout=2).status_code, 403)
                self.assertFalse(client.exists())
                res = requests.get(callback, params={"state":params["state"][0], "code":"fixture"}, timeout=2)
                self.assertEqual(res.status_code, 200)
                self.assertEqual(task.result(3), "")
                fetch.assert_called_once()
                self.assertNotIn("invalid.example", client.read_text())
                for path in (client, token):
                    self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            finally:
                if not task.done():
                    google_pair.Pairing.done = True
                    task.result(3)
                    google_pair.Pairing.done = False
            with patch.object(google_pair.Pairing, "done", True):
                google_pair.pair(token, agenda.store, Mock())
            self.assertEqual(urlsplit(urls[-1]).hostname, "accounts.google.com")

    def test_browser_ical(self):
        with tempfile.TemporaryDirectory() as d, patch.object(agenda, "CONFIG", Path(d)/"url"), \
                patch.object(agenda, "CACHE", Path(d)), patch.object(agenda, "fetch", return_value=FEED), \
                patch.object(google_pair.webbrowser, "open") as launch, ThreadPoolExecutor(1) as pool:
            from queue import Queue
            queue = Queue()
            launch.side_effect = lambda url: queue.put(url) or True
            task = pool.submit(google_pair.pair, Path(d)/"token.json", agenda.store, agenda.subscribe_google)
            try:
                url = queue.get(timeout=3)
                link = "https://calendar.google.com/calendar/ical/example/private/basic.ics"
                res = requests.post(url, headers={"Origin":"http://" + urlsplit(url).netloc},
                                    files={"ical":(None,link)}, timeout=2)
                self.assertIn("Calendar added", res.text)
                self.assertEqual(task.result(3), "")
                self.assertEqual(agenda.read_feeds()[0]["url"], link)
                self.assertFalse((Path(d)/"client.json").exists())
            finally:
                if not task.done():
                    with patch.object(google_pair.Pairing, "done", True):
                        task.result(3)

    def test_multiple_feeds(self):
        with tempfile.TemporaryDirectory() as d, patch.object(agenda, "CONFIG", Path(d)/"url"), \
                patch.object(agenda, "CACHE", Path(d)), patch.object(agenda, "fetch", return_value=FEED), \
                patch("sys.stdin.readline") as line:
            start = date(2026, 3, 1)
            for name in ("Home", "Work"):
                line.return_value = json.dumps(dict(name=name, url=name))
                result = agenda.agenda(start, "connect")
            self.assertEqual(len(result["events"]), 8)
            self.assertEqual(len({e["color"] for e in result["events"]}), 2)
            line.return_value = json.dumps(result["sources"][0])
            self.assertEqual(len(agenda.agenda(start, "remove")["events"]), 4)
            self.assertEqual(len(list(Path(d).glob("*.ics"))), 1)

    def test_past_midnight(self):
        first, last = datetime(2026, 3, 15, 22, 0), datetime(2026, 3, 17, 2, 0)
        self.assertEqual([event_days.label(first, last, date(2026, 3, day)) for day in (15, 16, 17)],
                         ["22:00", "All day", "→ 02:00"])
        rows = [dict(day="2026-03-17", time=t) for t in ("01:30", "→ 02:00", "All day")]
        self.assertEqual([r["time"] for r in sorted(rows, key=event_days.order)], ["All day", "→ 02:00", "01:30"])
        os.environ["TZ"] = "Europe/Warsaw"
        time.tzset()
        feed = FEED.replace(b"DTSTART:20260322T090000Z", b"DTSTART:20260322T210000Z") \
                   .replace(b"DTEND:20260322T100000Z", b"DTEND:20260323T010000Z")
        rows = agenda.events(feed, date(2026, 3, 22), date(2026, 3, 25))
        self.assertEqual([(r["day"], r["time"]) for r in rows], [("2026-03-22", "22:00"), ("2026-03-23", "→ 02:00")])
        event = dict(start=dict(dateTime="2026-03-22T21:00:00Z"), end=dict(dateTime="2026-03-23T01:00:00Z"))
        rows = google_events.rows(event, dict(backgroundColor="#fff"), date(2026, 3, 22), date(2026, 3, 25), False)
        self.assertEqual([r["time"] for r in rows], ["22:00", "→ 02:00"])

    def test_webcal(self):
        with tempfile.TemporaryDirectory() as d, patch.object(agenda, "CONFIG", Path(d)/"feeds"), \
                patch.object(agenda, "CACHE", Path(d)), patch.object(agenda, "fetch", return_value=FEED) as fetch:
            feeds = []
            for url in ("webcal://p01.example.org/a", "WEBCALS://p01.example.org/b", "https://p01.example.org/a"):
                agenda.add_feed(feeds, url, "Home", date(2026, 3, 1))
            self.assertEqual([c.args[0] for c in fetch.call_args_list],
                             ["https://p01.example.org/a", "https://p01.example.org/b"])

    def test_google_cache(self):
        """A failed sync shows what the calendars held last time, and says when to sign in again."""
        def sync(token, action, item, start, end, result, store):
            result["sources"].append(dict(name="Work"))
            result["events"].append(dict(day=str(start), time="10:00", title="Review"))
            if failure:
                result["written"] = action == "save"
                raise failure
        failure = None
        start, later = date(2026, 3, 1), date(2026, 5, 1)
        with tempfile.TemporaryDirectory() as d, patch.object(agenda, "CONFIG", Path(d)/"feeds"), \
                patch.object(agenda, "CACHE", Path(d)), patch.object(google_events, "sync", sync), \
                patch("sys.stdin.readline", return_value="{}"):
            token, cache = Path(d)/"token.json", Path(d)/"google.json"
            token.write_text("{}")
            self.assertEqual(agenda.agenda(start, "refresh")["error"], "")
            self.assertEqual(cache.stat().st_mode & 0o777, 0o600)
            # sync() raises whatever `failure` is by then.
            for failure, expired in ((OSError("offline"), False), (RefreshError("invalid_grant"), True),  # noqa: B007
                                     (RefreshError("busy", retryable=True), False)):
                result = agenda.agenda(start, "refresh")
                self.assertEqual([e["title"] for e in result["events"]], ["Review"])
                self.assertEqual(len(result["sources"]), 1)
                self.assertEqual(result["expired"], expired)
                self.assertTrue(result["connected"] and result["error"])
                self.assertNotIn("invalid_grant", result["error"])
            # A month never seen before is empty, not half a list.
            self.assertEqual(agenda.agenda(later, "refresh")["events"], [])
            self.assertTrue(agenda.agenda(start, "save")["written"])
            agenda.agenda(start, "unlink")
            self.assertFalse(token.exists() or cache.exists())

    def test_google_write(self):
        session = Mock()
        item = dict(title="Review", begin="2026-03-15 10:00", finish="2026-03-15 11:00")
        google_events.write(session, "/events", "save", item)
        self.assertEqual(session.request.call_args.args[0], "POST")
        item.update(id="abc", etag="version")
        for action, method in (("save", "PATCH"), ("delete", "DELETE")):
            google_events.write(session, "/events", action, item)
            self.assertEqual(session.request.call_args.args[0], method)
            self.assertEqual(session.request.call_args.kwargs["headers"]["If-Match"], "version")
        with self.assertRaises(ValueError):
            google_events.write(session, "/events", "save", dict(item, finish=item["begin"]))

    def test_calendar(self):
        os.environ["TZ"] = "Europe/Warsaw"
        time.tzset()
        rows = agenda.events(FEED, date(2026, 3, 1), date(2026, 4, 10))
        self.assertEqual([r["time"] for r in rows if r["title"] == "Meeting"], ["10:00", "11:00"])
        self.assertEqual([r["day"] for r in rows if r["title"] == "Trip"], ["2026-03-29", "2026-03-30"])

    def test_holidays(self):
        start, end = date(2026, 5, 1), date(2026, 6, 12)
        def days(*place):
            return agenda.public_holidays(*place, start, end)
        for language, name in (("en", "National Day of the Third of May"), ("pl", "Święto Narodowe Trzeciego Maja"),
                               ("en_US", "National Day of the Third of May")):
            self.assertEqual(days("PL", language)["2026-05-03"], name)
        self.assertIn("2026-05-03", days("PL", "xx"))
        self.assertIn("2026-06-04", days("DE-BY", ""))
        self.assertNotIn("2026-06-04", days("DE", ""))
        for unknown in ("none", "XX", "DE-XX"):
            self.assertEqual(days(unknown, ""), {})
        for locale, holiday in (("pl_PL.UTF-8", "2026-05-03"), ("en_US.UTF-8", "2026-05-25")):
            with patch.dict(os.environ, LC_ALL=locale):
                self.assertIn(holiday, days("", ""))
        with patch.dict(os.environ, LC_ALL="C"):
            self.assertEqual(days("", ""), {})

    def test_reject_other_hosts(self):
        for addr in ["file:///tmp/test.ics", "https://calendar.google.com.example/calendar/ical/a.ics"]:
            with self.assertRaises(ValueError):
                agenda.fetch(addr)

    def test_private_feed(self):
        with tempfile.TemporaryDirectory() as d:
            config = Path(d) / "url"
            with patch.object(agenda, "CONFIG", config), patch.object(agenda, "CACHE", Path(d)), \
                    patch.object(agenda, "fetch", return_value=FEED) as fetch, \
                    patch("sys.stdin.readline", return_value='"fixture"'):
                start = date(2026, 3, 1)
                self.assertTrue(agenda.agenda(start, "connect")["connected"])
                self.assertEqual(config.stat().st_mode & 0o777, 0o600)
                cache, = Path(d).glob("*.ics")
                self.assertEqual(cache.stat().st_mode & 0o777, 0o600)
                self.assertEqual(len(agenda.agenda(start, "list")["events"]), 4)
                fetch.assert_called_once()
                fetch.side_effect = OSError("fixture")
                cached = agenda.agenda(start, "refresh")
                self.assertNotIn("fixture", cached["error"])
                self.assertEqual(len(cached["events"]), 4)
                self.assertFalse(agenda.agenda(start, "disconnect")["connected"])
                self.assertFalse(config.exists() or cache.exists())


if __name__ == "__main__":
    unittest.main()
