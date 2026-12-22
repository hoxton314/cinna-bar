# Print the given programs that are installed, then the system bus services
# that are running or can be started on demand. One name per line.
for name; do
    [ -n "$name" ] && command -v "$name" >/dev/null 2>&1 && echo "$name"
done
busctl --system list --acquired --activatable --no-legend 2>/dev/null | while read -r name _; do
    echo "$name"
done
