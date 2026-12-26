#!/bin/sh
# Mistakes in the QML, Python and shell files, and in the example settings.
cd "$(dirname "$0")/.." || exit 1
status=0
for file in shell/*.qml shell/bar/*.qml tests/qml/*.qml; do
    # Quickshell's types confuse most other checks, so only syntax errors count.
    output=$(/usr/lib/qt6/bin/qmllint "$file" 2>&1) || { echo "$output"; status=1; }
done
uvx -q ruff@0.17.8 check --no-cache || status=1
# Commands with arguments are split into words on purpose.
shellcheck -s sh -S warning -e SC2086 shell/scripts/*.sh tests/*.sh || status=1
shellcheck bin/cinna-bar .github/scripts/*.sh || status=1
python3 -m json.tool examples/config.json >/dev/null || status=1
exit $status
