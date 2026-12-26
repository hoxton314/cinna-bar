# cinna-bar

cinna-bar: a Quickshell bar for Hyprland. *Named after cinnabar, the ore quicksilver comes from.*

![The bar](docs/bar.png)

Every module opens a panel, so most quick changes do not need a separate settings app.

![Some of the panels, with sample data](docs/panels.png)

| Module | In the bar | In the panel |
| --- | --- | --- |
| Workspaces | windows as icons, drag one to move it | float, pin, fullscreen, close, move |
| Tray | icons to sort and fold away by dragging | |
| Scratchpad, keyboard | windows in special workspaces, submap, layout, Caps Lock | |
| Media | title, progress, controls | seeking, choice of player, pinning |
| Notifications | quiet mode, how many you missed | the last ones, timers, GameMode automation |
| Displays | brightness of a laptop with the wheel | layouts with a 20-second preview, scale, brightness |
| Keep awake | keeps the screen on | time limit, with a right-click |
| Power profile | current profile | switch |
| Network | signal or link type | Wi-Fi, addresses, traffic, Tailscale |
| Bluetooth | state | connect, pair (also with a code), rename, forget |
| Audio | volume, active microphone | devices and volume of single apps |
| Recording | shows while the screen is recorded or the camera is on | |
| Batteries | laptop, headphones, mouse, keyboard | trend and estimates, low battery alerts |
| GPU, CPU | load, temperature, memory | graphs, cores, ending processes |
| Storage | disk usage, removable media | mount, unmount, eject |
| Clock | time and date, next events in the tooltip | calendar, public holidays, events with reminders, time zones |

A module whose service or tool is missing stays hidden.

## Install

You need

- Hyprland configured in Lua (`hyprland.lua`). Developed on 0.57.
- [Quickshell](https://quickshell.org) 0.3 or newer
- Python 3.12 or newer with dbus-python and PyGObject
- [JetBrains Mono Nerd Font](https://www.nerdfonts.com), or another Nerd Font set in the config

On Arch Linux, from the [AUR](https://aur.archlinux.org/packages/cinna-bar):

```bash
yay -S cinna-bar
```

Or from a checkout, after installing the packages above:

```bash
git clone https://github.com/hoxton314/cinna-bar ~/.local/share/cinna-bar
mkdir -p ~/.local/bin
ln -s ~/.local/share/cinna-bar/bin/cinna-bar ~/.local/bin/cinna-bar
```

Run `cinna-bar` to try it, then start it from `hyprland.lua`. With a checkout, use the full
path `~/.local/bin/cinna-bar`.

```lua
hl.on("hyprland.start", function()
    hl.dispatch(hl.dsp.exec_cmd("cinna-bar"))
end)
```

### Optional

Install what you use, then restart the bar.

| For | Package |
| --- | --- |
| Wi-Fi panel | `iwd` or `networkmanager`, and `iw` for the signal in the bar |
| Bluetooth, battery of Bluetooth devices | `bluez` |
| Notifications and quiet mode | `mako` with the rules from [examples/mako.conf](examples/mako.conf) |
| Drives and removable media | `udisks2` |
| Low battery, drive and calendar messages | `libnotify` |
| Laptop battery | `upower` |
| Holidays and calendar events | `uv`, which downloads the Python packages on first use |
| Power profile | `power-profiles-daemon` |
| NVIDIA GPU | `nvidia-utils`. AMD and Intel cards need nothing |
| Monitor brightness | `ddcutil` with access to the I²C bus, and DDC/CI enabled in the monitor. Laptop panels need nothing |
| Audio routing of single apps | `libpulse` |
| Game detection and overlay | `gamemode`, `mangohud` |

## Use

Left-click a module for its panel. Right-click runs its quick action: mute, quiet
mode, seconds and week number on the clock, `btop` or `nvtop` on the CPU and GPU,
the file manager on storage. Escape or a click elsewhere closes a panel.

Every panel can also be opened on the focused monitor from a key binding, and used with
the keyboard: Tab and the arrow keys move, Enter and Space press.

```lua
hl.bind("SUPER + W", hl.dsp.exec_cmd("cinna-bar toggle wifi"))
hl.bind("SUPER + N", hl.dsp.exec_cmd("cinna-bar toggle notifications"))
hl.bind("SUPER + D", hl.dsp.exec_cmd("cinna-bar toggle quiet")) -- quiet mode, or awake to keep the screen on
```

`cinna-bar --help` lists the panels.

`cinna-bar log` shows the log of the running bar and `cinna-bar kill` stops it.

## Configure

Settings live in `~/.config/cinna-bar/config.json`. Write only what you want to change:

```json
{
  "modules": { "right": ["tray", ["network", "|", "audio"], "cpu", "clock"] },
  "terminal": ["ghostty", "-e"],
  "theme": { "accent": "#f7768e" }
}
```

Saving the file applies it at once. A mistake shows up as an orange `config.json`
in the bar, hover it for details. [docs/configuration.md](docs/configuration.md)
describes every setting, the calendar and quiet mode.

## Privacy

There is no telemetry. The bar connects to the network only for calendars you add,
Google if you connect an account, and the Python packages of the calendar helper.
Calendar links and tokens are stored in `~/.config/cinna-bar/calendar`, readable by
your user only.

## How this was made

Most of this code was written by AI models, mainly Anthropic's Claude and partly an
OpenAI GPT model. The maintainer directs the work, decides what goes in and runs the
bar daily on a three-monitor desktop.

Tests cover the Python helpers and the logic in QML, and panels are tried out in a nested
Hyprland session.
Some hardware has only been tested with stand-ins: AMD and Intel GPUs, laptop batteries
and backlights, NetworkManager, batteries other than those of a few devices. Reports from
such setups are very welcome.

## Development

```bash
tests/run.sh    # unit tests, needs dbus, uv and Quickshell, but no display
tests/lint.sh   # needs qmllint, shellcheck and uv, which runs ruff
```

`shell/` holds the QML. Singletons there own one Python worker each from
`shell/scripts/`, shared by the bars on all monitors. `shell/bar/` holds the modules
and panels. See the [roadmap](ROADMAP.md) for ideas.

## Credits

- [Quickshell](https://quickshell.org) and [Hyprland](https://hypr.land)
- The AirPods battery reader follows the protocol notes of [librepods](https://github.com/kavishdevar/librepods)
- The WLMOUSE battery packet comes from [wlmouse-cli](https://github.com/mee7ya/wlmouse-cli)
- The default colours are [Tokyo Night](https://github.com/folke/tokyonight.nvim)

[MIT](LICENSE)
