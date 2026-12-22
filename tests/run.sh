#!/bin/sh
# All tests. The calendar ones run in the locked environment of agenda.py.
set -e
cd "$(dirname "$0")/.."
python3 -B -m unittest discover -s tests
requirements=$(mktemp)
trap 'rm -f "$requirements"' EXIT
uv export -q --script shell/scripts/agenda.py --frozen --format requirements.txt -o "$requirements" >/dev/null
uv run -q --no-project --with-requirements "$requirements" python -B tests/agenda_cases.py
