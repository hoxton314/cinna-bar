#!/bin/sh
# Syntax of the QML and shell files, and of the example settings.
cd "$(dirname "$0")/.." || exit 1
status=0
for file in shell/*.qml shell/bar/*.qml; do
    # Quickshell's types confuse most other checks, so only syntax errors count.
    output=$(/usr/lib/qt6/bin/qmllint "$file" 2>&1) || { echo "$output"; status=1; }
done
# Commands with arguments are split into words on purpose.
shellcheck -s sh -S warning -e SC2086 shell/scripts/*.sh tests/*.sh || status=1
shellcheck bin/cinna-bar .github/scripts/*.sh || status=1
python3 -m json.tool examples/config.json >/dev/null || status=1
exit $status
