"""What mako has shown, for the notifications panel. mako's own history is short,
has no times and may be off, so the bar remembers them itself, in memory only."""
import html
import re
import time

import dbus

SERVICE = "org.freedesktop.Notifications"
PATH = "/fr/emersion/Mako"
IFACE = "fr.emersion.Mako"
LIMIT = 50
EXPIRED = 1  # reason of NotificationClosed, others are the user's or the app's doing


def plain(text, length):
    """mako shows Pango markup, the panel plain text."""
    text = html.unescape(re.sub(r"<[^<>]*>", "", str(text)))
    text = re.sub(r"[ \t]+", " ", text).strip()
    return text if len(text) <= length else text[:length - 1] + "…"


class Notifications:
    def __init__(self, bus, emit):
        self.bus = bus
        self.emit = emit
        self.owner = None
        self.run = 0       # ids start again with every mako
        self.rows = []     # newest first
        self.gone = set()  # keys of dismissed ones, which a late answer may still have
        self.opened = False
        self.sent = None
        bus.add_signal_receiver(self.changed, "PropertiesChanged", dbus.PROPERTIES_IFACE, path=PATH, arg0=IFACE)
        bus.add_signal_receiver(self.closed, "NotificationClosed", SERVICE, sender_keyword="sender")
        bus.watch_name_owner(SERVICE, self.owner_changed)

    def call(self, method, *args, reply=lambda *result: None):
        """The unique name of mako, so that nothing gets started."""
        if self.owner:
            proxy = self.bus.get_object(self.owner, PATH, introspect=False)
            getattr(dbus.Interface(proxy, IFACE), method)(*args, reply_handler=reply, error_handler=lambda error: None)

    def owner_changed(self, owner):
        self.owner = owner
        self.run += 1
        self.gone.clear()
        for row in self.rows:
            row["open"] = False
        self.refresh()
        self.report()

    def changed(self, interface, props, invalidated):
        # Modes change outside the bar too, for example with a key binding.
        if "Modes" in props or "Modes" in invalidated:
            self.emit(quiet=True)
        if "Notifications" in props or "Notifications" in invalidated:
            self.refresh()

    def refresh(self):
        self.call("ListNotifications", reply=self.listed)

    def listed(self, items):
        found = set()
        for item in reversed(items):  # newest last, to end up first in the list
            key = f'{self.run}:{item["id"]}'
            if key in self.gone:
                continue
            found.add(key)
            row = next((row for row in self.rows if row["key"] == key), None)
            content = dict(app=plain(item.get("app-name", ""), 40), title=plain(item.get("summary", ""), 120),
                           body=plain(item.get("body", ""), 300), urgent=int(item.get("urgency", 1)) == 2,
                           minor=int(item.get("urgency", 1)) == 0, action="default" in item.get("actions", {}))
            if row and all(row[name] == value for name, value in content.items()):
                continue
            if row:  # replaced by the app, such as a progress or volume message
                self.rows.remove(row)
            self.rows.insert(0, dict(content, key=key, id=int(item["id"]), time=int(time.time()), open=True, missed=False))
        for row in self.rows:
            row["open"] = row["key"] in found
        del self.rows[LIMIT:]
        self.report()

    def closed(self, number, reason, sender=None):
        for row in self.rows:
            if sender == self.owner and row["key"] == f"{self.run}:{number}":
                row["missed"] = reason == EXPIRED and not row["minor"] and not self.opened
        self.report()

    def report(self):
        state = dict(open=sum(row["open"] for row in self.rows), missed=sum(row["missed"] for row in self.rows))
        if self.opened:
            state["rows"] = [{name: row[name] for name in ("key", "app", "title", "body", "urgent", "action", "time", "open")}
                             for row in self.rows]
        if state != self.sent:
            self.sent = state
            self.emit(notifications=state)

    def command(self, action, key=""):
        row = next((row for row in self.rows if row["key"] == key), None)
        if action in ("show", "hide"):
            self.opened = action == "show"
            for item in self.rows:
                item["missed"] = False
        elif action == "clear":
            self.gone.update(item["key"] for item in self.rows)
            self.rows = []
            self.dismiss(all=True)
        elif row and action == "invoke" and row["open"]:
            self.call("InvokeAction", dbus.UInt32(row["id"]), "default")
            self.dismiss(id=dbus.UInt32(row["id"]))
        elif row and action == "dismiss":
            self.gone.add(key)
            self.rows.remove(row)
            if row["open"]:
                self.dismiss(id=dbus.UInt32(row["id"]))
        self.report()

    def dismiss(self, **options):
        self.call("DismissNotifications", dbus.Dictionary(options, signature="sv"))
