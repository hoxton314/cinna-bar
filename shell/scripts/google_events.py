"""Interactive Google authorization and conditional writes to individual events."""
from datetime import datetime, timedelta
from urllib.parse import quote

from google.oauth2.credentials import Credentials
from google.auth.transport.requests import AuthorizedSession

from event_days import ALL_DAY, label

API = "https://www.googleapis.com/calendar/v3"
SCOPES = ["https://www.googleapis.com/auth/calendar.events",
          "https://www.googleapis.com/auth/calendar.calendarlist.readonly"]


def pages(session, path, **params):
    while True:
        response = session.get(API + path, params=params, timeout=10)
        response.raise_for_status()
        data = response.json()
        yield from data.get("items", [])
        if not data.get("nextPageToken"):
            break
        params["pageToken"] = data["nextPageToken"]


def write(session, path, action, item):
    headers = {}
    if item.get("id"):
        path += "/" + quote(item["id"], safe="")
        headers["If-Match"] = item["etag"]
    body = None
    if action == "delete":
        if not headers:
            raise ValueError
        method = "DELETE"
    else:
        method = "PATCH" if headers else "POST"
        first, last = [datetime.strptime(item[key], "%Y-%m-%d %H:%M").astimezone()
                       for key in ("begin", "finish")]
        if first >= last or not item["title"].strip():
            raise ValueError
        body = dict(summary=item["title"].strip(), start=dict(dateTime=first.isoformat()),
                    end=dict(dateTime=last.isoformat()))
    session.request(method, API + path, headers=headers, json=body, timeout=12).raise_for_status()


def rows(event, calendar, start, end, writable):
    if event.get("status") == "cancelled":
        return
    timed = "dateTime" in event["start"]
    if timed:
        a, b = [datetime.fromisoformat(event[k]["dateTime"]).astimezone() for k in ("start", "end")]
        first, last = a.date(), (b - timedelta(microseconds=1)).date()
    else:
        first, stop = [datetime.fromisoformat(event[k]["date"]).date() for k in ("start", "end")]
        last = stop - timedelta(days=1)
    day = max(start, first)
    while day <= max(first, last) and day < end:
        row = dict(day=str(day), title=event.get("summary", "Busy"), color=calendar["backgroundColor"],
                   time=label(a, b, day) if timed else ALL_DAY)
        if timed and writable and event.get("eventType", "default") == "default":
            row.update(id=event["id"], calendar=calendar["id"], etag=event["etag"],
                       begin=a.strftime("%Y-%m-%d %H:%M"), finish=b.strftime("%Y-%m-%d %H:%M"))
        yield row
        day += timedelta(days=1)


def sync(token, action, item, start, end, result, store):
    credentials = Credentials.from_authorized_user_file(str(token))
    session = AuthorizedSession(credentials)
    calendars = list(pages(session, "/users/me/calendarList"))
    for cal in calendars:
        if not (cal.get("selected") or cal.get("primary")):
            continue
        writable = cal["accessRole"] in ("writer", "owner")
        result["sources"].append(dict(name=cal["summary"], color=cal["backgroundColor"],
                                      writer=cal["id"] if writable else ""))
        path = "/calendars/" + quote(cal["id"], safe="") + "/events"
        if action in ("save", "delete") and writable and item["calendar"] == cal["id"]:
            write(session, path, action, item)
            result["written"] = True
        limits = [datetime.combine(d, datetime.min.time()).astimezone().isoformat() for d in (start, end)]
        for event in pages(session, path, singleEvents="true", timeMin=limits[0], timeMax=limits[1]):
            result["events"].extend(rows(event, cal, start, end, writable))
    if action in ("save", "delete") and not result.get("written"):
        raise ValueError
    store(token, credentials.to_json().encode())
