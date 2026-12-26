# Run a command line in a terminal, with a path as its last argument unless that is empty:
# terminal.sh "yazi --debug" "/run/media/me/My stick" [terminal and its arguments]
line=$1
path=$2
shift 2
if [ $# -gt 0 ]; then
    exec "$@" $line ${path:+"$path"}
fi
# xdg-terminal-exec and $TERMINAL are the user's own choice, so they come first.
if command -v xdg-terminal-exec >/dev/null 2>&1; then
    exec xdg-terminal-exec $line ${path:+"$path"}
fi
for terminal in "$TERMINAL" ghostty kitty foot alacritty wezterm konsole gnome-terminal xterm; do
    command -v "${terminal:-none}" >/dev/null 2>&1 || continue
    case "${terminal##*/}" in
        foot|kitty) exec "$terminal" $line ${path:+"$path"} ;;
        wezterm) exec "$terminal" start -- $line ${path:+"$path"} ;;
        gnome-terminal) exec "$terminal" -- $line ${path:+"$path"} ;;
        *) exec "$terminal" -e $line ${path:+"$path"} ;;
    esac
done
notify-send -a cinna-bar "No terminal found" "Set \"terminal\" in config.json"
