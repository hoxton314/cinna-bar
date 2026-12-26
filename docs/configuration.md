# Configuration

The bar reads `$XDG_CONFIG_HOME/cinna-bar/config.json`, by default
`~/.config/cinna-bar/config.json`. All settings are optional and
[examples/config.json](../examples/config.json) lists them with their defaults.
Changes apply when you save. Unknown names and wrong types are ignored and
reported in the bar.

## Modules

```json
"modules": {
  "left": ["workspaces", "media"],
  "right": ["tray", ["network", "|", "audio", "microphone"], "cpu", "clock"]
}
```

`right` sets the order. Modules in a nested list share one pill, and `"|"` draws a
divider between them. Available: `tray`, `scratchpad`, `keyboard`, `notifications`,
`displays`, `awake`, `power-profile`, `network`, `bluetooth`, `audio`, `microphone`,
`recording`, `batteries`, `gpu`, `cpu`, `storage`, `clock`.

Some show only when there is something to see: `microphone` while something listens,
`recording` while something records or shares the screen or uses a USB camera,
`scratchpad` while special workspaces have windows, and `keyboard` for a submap, Caps
Lock, or a choice of several layouts. A click on `keyboard` leaves the submap, or picks
the next layout. Recorders that read the graphics card directly, such as
gpu-screen-recorder, are not noticed.

`left` accepts `workspaces` and `media`. Leave one out to hide it. Their order is fixed.

## Other settings

| Setting | Meaning |
| --- | --- |
| `screens` | Monitors that get a bar, for example `["DP-1"]`. Empty for all. If none of them is connected, every monitor gets one |
| `workspaces` | How many workspaces are always shown |
| `terminal` | Terminal and its flag for running a command, such as `["ghostty", "-e"]`. If empty, `xdg-terminal-exec`, `$TERMINAL` and common terminals are tried |
| `commands` | What `cpu`, `gpu`, `bluetooth` and `files` open. A string such as `"btop"` runs in the terminal, a list such as `["foot", "--title=bt", "bluetui"]` runs as it is. Either way, a path is added to `files` |
| `clock` | `time` and `date` as [Qt formats](https://doc.qt.io/qt-6/qml-qtqml-qt.html#formatDateTime-method). With `AP` in `time`, such as `"h:mm AP"`, the panels use the 12-hour clock too |
| `calendar` | `firstDay` of the week: `"monday"`, `"sunday"`, `"saturday"`, or empty for the locale's. `reminder` is how many minutes ahead you are told of an event, 0 for never |
| `holidays` | `country` such as `"PL"`, or with a region `"DE-BY"`. Empty takes it from the locale, `"none"` hides holidays. `language` such as `"en"`, where the [holidays](https://holidays.readthedocs.io) package has it |
| `displays` | `main` is the monitor that stays on in the Gaming and Cinema layouts, by default the one with the most pixels. `order` lists monitors from left to right |
| `theme` | Colours as `#rrggbb` or `#aarrggbb`, `barHeight` (at least 20), `radius`, `fontFamily`, `fontSize` (at least 8). The font has to be a Nerd Font |

## Displays

Work and Evening turn all monitors on, Gaming and Cinema only the main one. They also
pick the fastest mode at the current resolution and set a brightness. Adjust the
result and use **Save as** to replace a layout with your own, kept in
`~/.config/cinna-bar/displays.json`. **Back to default** below it deletes your
version. A saved layout also works while one of its monitors is unplugged.

**Preview** applies the layout for 20 seconds. Unless you press **Keep**, a systemd
timer restores the previous one, even if the bar has crashed. Layouts last until
Hyprland exits or reloads its config. Profile brightness is applied on **Keep**,
while the sliders act at once.

On a laptop the wheel over the icon changes the brightness of its own panel.

## Tray

Drag an icon to sort it. Dropped to the left of the arrow, it is folded away until you
click the arrow. Middle-click is the second action of the app, and the wheel is passed on.

## Notifications

The panel lists the last 50 notifications mako has shown since the bar started. They are
kept in memory only. One that still waits opens its app with a click. The number next to
the bell counts those that went away unseen, and those held back by quiet mode. It
leaves out the ones with low urgency.

## Quiet mode

The bar switches mako's `do-not-disturb` mode. The effect is up to your mako config,
so add the rules from [examples/mako.conf](../examples/mako.conf). They hold
notifications back until quiet mode ends, but let critical ones through.

A key binding such as `makoctl mode -t do-not-disturb` works too, and the bell follows it.

With GameMode installed the panel can turn on quiet mode and the performance profile
while a game runs. Both are off by default.

## Keep awake

While the cup is orange, the idle daemon neither turns the screen off, locks nor
suspends. Right-click it for a time limit. It is off again when the bar restarts.

## Network

Wi-Fi is controlled through iwd, or through NetworkManager if iwd does not run.
Networks with a user name (802.1X) have to be set up elsewhere. The Tailscale switch needs your user to be the
operator: `sudo tailscale set --operator=$USER`.

## Bluetooth

Some devices ask for a code when pairing. The panel shows the code to type on a
keyboard or to compare with a phone, or has a field for the one the device shows.

## Batteries

The battery of a laptop comes from UPower. Bluetooth devices report through BlueZ, AirPods through Apple's own protocol. For
wireless mice and keyboards the kernel has to know the battery level, except for
WLMOUSE Beast X receivers, which are read directly. Estimates appear after ten
minutes and a drop of three points. Alerts come at 20, 10 and 5%, and when a device
is already that low as it connects.

## GPU

NVIDIA, AMD and Intel cards are supported. The bar shows the first NVIDIA card, then the
AMD one with the most memory, and the tooltip all of them. Intel does not tell its load,
so the bar shows how much of the time the card is awake.

A card that can switch itself off, as in many laptops, is read every 30 seconds instead
of every five, and not at all while it sleeps, because a reading would wake it.

## Processes

**End** asks a process to quit. If it is still there after three seconds, the button
turns into **Kill**, which cannot be refused and loses unsaved work.

## Storage

The icon turns orange at 90% on any internal drive, and red at 95% or when a drive
reports a failure. You also get a message, once for each of these. Eject unmounts every volume, locks encrypted ones and powers the
device off. Wait for "can be unplugged". Nothing is mounted automatically.

## Calendar

Scroll the grid to change month. For a read-only calendar, open **Calendars**, enter a
name and paste an `https` or `webcal` link to an ICS feed. In Google Calendar it is under
**Settings → your calendar → Integrate calendar → Secret address in iCal format**.
Add clocks with an IANA zone
such as `America/New_York`.

To edit events, choose **Connect Google Calendar**. A page in your browser walks you
through creating your own OAuth client, since the bar does not ship one. Single timed
events can be added, edited and deleted. All-day events are read-only. Do not add the
same calendar both ways, or its events show twice. Without a connection, the events
seen last stay in the calendar.

With a calendar connected, the bar refreshes it every 15 minutes, for the tooltip of the
clock and for reminders. To be reminded in quiet mode as well, copy the last block of
[examples/mako.conf](../examples/mako.conf) for the app name `Calendar`.

In the grid, the arrow keys change the day, Page Up and Page Down the month, and Home
goes back to today.

While your OAuth client is in the **Testing** state, Google ends the sign-in after
seven days. The panel says so and offers to sign in again.

**Disconnect Google** deletes the local token. Revoke the access itself in your Google
account.

## Files

| Path | Content |
| --- | --- |
| `~/.config/cinna-bar/config.json` | settings |
| `~/.config/cinna-bar/displays.json` | saved display layouts |
| `~/.config/cinna-bar/calendar/` | private: feed links, Google client and token, time zones |
| `~/.cache/cinna-bar/calendar/` | private: downloaded events |
| `~/.local/state/cinna-bar/quiet.json` | quiet mode and GameMode switches |
| `~/.local/state/cinna-bar/tray.json` | order of the tray icons and the folded ones |
| `~/.local/state/cinna-bar/storage.json` | drives you were told about |

## Another Quickshell binary

Set `CINNA_BAR_QUICKSHELL` to its path. This helps when your distribution's build lags
behind a Qt update and warns about it.
