"""One local, short-lived browser session for Google Calendar setup."""
import html
import json
import re
import secrets
import time
import webbrowser
from email.parser import BytesParser
from email.policy import default
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

from google_auth_oauthlib.flow import InstalledAppFlow
from google_events import SCOPES


def desktop_client(data):
    installed = json.loads(data)["installed"]
    client = installed["client_id"]
    secret = installed["client_secret"]
    if not re.fullmatch(r"[a-zA-Z0-9_-]+\.apps\.googleusercontent\.com", client) or not isinstance(secret, str) or not secret:
        raise ValueError
    # Only use Google's endpoints, regardless of the imported file's contents.
    return {"installed": dict(client_id=client, client_secret=secret,
                              auth_uri="https://accounts.google.com/o/oauth2/auth",
                              token_uri="https://oauth2.googleapis.com/token")}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # URLs can contain the single-use authorization code.

    def setup(self):
        super().setup()
        self.connection.settimeout(5)

    def page(self, title, body):
        content = f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Calendar · cinna-bar</title>
<style>
body{{background:#1a1b26;color:#c0caf5;font:16px/1.6 system-ui;margin:0;padding:8vh 5vw}}
main{{margin:auto;max-width:34rem;background:#232433;padding:2rem;border:1px solid #565a6e;border-radius:16px}}
small,a{{color:#7aa2f7}}h1{{line-height:1.2;font-size:1.6rem}}li{{margin:.7rem 0}}
button,input::file-selector-button{{padding:.7rem 1rem;border:none;border-radius:8px;font-weight:bold;cursor:pointer}}
button{{background:#7aa2f7;color:#1a1b26}}input{{display:block;margin:1rem 0;max-width:100%}}
</style><main><small>CINNA-BAR　/　CALENDAR</small><h1>{html.escape(title)}</h1>{body}</main></html>""".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        # no-referrer makes browsers send Origin: null on local form POSTs.
        # Keep the origin for the wizard only, never for OAuth callback pages.
        self.send_header("Referrer-Policy", "same-origin" if self.path == self.server.start else "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(content)

    def wizard(self, title="Connect Google Calendar"):
        self.page(title, """<h2>View events</h2>
<p>In <a href="https://calendar.google.com/calendar/u/0/r/settings" target="_blank" rel="noreferrer">Google Calendar settings</a> select a calendar and open “Integrate calendar”. Copy the secret address in iCal format.</p>
<form method="post" enctype="multipart/form-data">
<label>Secret iCal address<input name="ical" type="password" autocomplete="off" required
style="width:95%;padding:.75rem;border-radius:8px;background:#1a1b26;border:1px solid #565a6e;color:#c0caf5"></label>
<button>Add to the bar</button></form>
<p>Anyone with this link can read the events. It is stored on this computer only.</p>
<hr style="border:1px solid #414459;margin:2rem 0">
<h2>View and edit through Google</h2>
<p>Google requires you to register an app the first time. If you already have a client file, skip to the last step.</p>
<ol><li>Select a project and <a href="https://console.cloud.google.com/apis/library/calendar-json.googleapis.com" target="_blank" rel="noreferrer">enable the Google Calendar API</a>.</li>
<li>Configure the <a href="https://console.cloud.google.com/auth/overview" target="_blank" rel="noreferrer">consent screen</a>. In testing mode, add your address to the test users. Google then ends the sign-in after 7 days. The user type “Personal”, offered for some new projects, does not have this limit.</li>
<li><a href="https://console.cloud.google.com/auth/clients/create" target="_blank" rel="noreferrer">Create an OAuth client</a> of type Desktop app and download the JSON.</li>
<li>Select the downloaded file. It stays on this computer.</li></ol>
<form method="post" enctype="multipart/form-data">
<input type="file" name="client" accept=".json" required>
<button>Continue to Google sign-in →</button></form>
<p>Google will ask for access to the list of calendars and to view and edit events.</p>""")

    def do_GET(self):
        server = self.server
        if self.headers.get("Host") != server.host:
            return self.send_error(403)
        if self.path == server.start:
            return self.wizard()
        url = urlsplit(self.path)
        if url.path != "/callback" or not server.flow:
            return self.send_error(404)
        params = parse_qs(url.query)
        if params.get("state") != [server.state]:
            return self.send_error(403)
        server.done = True
        if "code" not in params:
            server.error = "Google sign-in cancelled"
            return self.page("Sign-in cancelled", "You can close this tab.")
        try:
            server.flow.fetch_token(code=params["code"][0], timeout=20)
            credentials = server.flow.credentials
            server.save(credentials)
        except Exception:
            server.error = "Google sign-in failed · try again"
            return self.page("Could not connect", "Go back to the bar and try again.")
        self.page("Connected to Google", "Go back to the calendar in the bar. You can close this tab.")

    def do_POST(self):
        server = self.server
        if (self.path != server.start or self.headers.get("Host") != server.host
                or self.headers.get("Origin") != "http://" + server.host):
            return self.send_error(403)
        try:
            length = int(self.headers["Content-Length"])
            if not 0 < length <= 32768:
                raise ValueError
            prefix = f'Content-Type: {self.headers["Content-Type"]}\r\n\r\n'.encode()
            form = BytesParser(policy=default).parsebytes(prefix + self.rfile.read(length))
            part = next(form.iter_parts())
            data = part.get_payload(decode=True)
            if part.get_param("name", header="content-disposition") == "ical":
                link = data.decode().strip()
                address = urlsplit(link)
                if (address.scheme != "https" or address.netloc != "calendar.google.com"
                        or not address.path.startswith("/calendar/ical/") or not address.path.endswith(".ics")):
                    return self.wizard("Check the secret iCal address from Google")
                try:
                    server.subscribe(link)
                except Exception:
                    return self.wizard("Could not read the calendar")
                server.done = True
                return self.page("Calendar added", "The events will appear in the bar. You can close this tab.")
            config = desktop_client(data)
        except (ValueError, KeyError, TypeError, StopIteration):
            return self.wizard("Select the JSON file of a Desktop app client")
        self.send_response(303)
        self.send_header("Location", server.google_url(config))
        self.send_header("Referrer-Policy", "no-referrer")
        self.end_headers()


class Pairing(HTTPServer):
    flow = None
    done = False
    error = ""

    def google_url(self, config):
        self.config = config
        self.flow = InstalledAppFlow.from_client_config(config, SCOPES, autogenerate_code_verifier=True)
        self.flow.redirect_uri = "http://" + self.host + "/callback"
        url, self.state = self.flow.authorization_url(access_type="offline", prompt="consent")
        return url

    def save(self, credentials):
        self.store(self.client, json.dumps(self.config).encode())
        self.store(self.token, credentials.to_json().encode())


def pair(token, store, subscribe):
    with Pairing(("127.0.0.1", 0), Handler) as server:
        server.host = "127.0.0.1:" + str(server.server_port)
        server.start = "/" + secrets.token_urlsafe(24)
        server.subscribe = subscribe
        server.token, server.client, server.store = token, token.with_name("client.json"), store
        try:
            config = desktop_client(server.client.read_bytes())
        except (OSError, ValueError, KeyError, TypeError):
            url = "http://" + server.host + server.start
        else:
            url = server.google_url(config)
        if not webbrowser.open(url):
            return "Could not open your default browser"
        server.timeout = 1
        deadline = time.monotonic() + 900
        while not server.done and time.monotonic() < deadline:
            server.handle_request()
        return server.error if server.done else "Google sign-in expired · try again"
