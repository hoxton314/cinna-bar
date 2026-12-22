# Run a command line in a terminal: terminal.sh "btop --utf-force" [terminal and its arguments].
line=$1
shift
if [ $# -gt 0 ]; then
    exec "$@" $line
fi
# xdg-terminal-exec and $TERMINAL are the user's own choice, so they come first.
if command -v xdg-terminal-exec >/dev/null 2>&1; then
    exec xdg-terminal-exec $line
fi
for terminal in "$TERMINAL" ghostty kitty foot alacritty wezterm konsole gnome-terminal xterm; do
    command -v "${terminal:-none}" >/dev/null 2>&1 || continue
    case "${terminal##*/}" in
        foot|kitty) exec "$terminal" $line ;;
        wezterm) exec "$terminal" start -- $line ;;
        gnome-terminal) exec "$terminal" -- $line ;;
        *) exec "$terminal" -e $line ;;
    esac
done
notify-send -a cinna-bar "No terminal found" "Set \"terminal\" in config.json"
