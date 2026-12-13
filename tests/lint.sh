#!/bin/bash
# Lint the plugin's QML the way Omarchy lints its shell: Qt 6's qmllint (not
# the Qt 5 one that may come first on PATH), Omarchy's .qmllint.ini, and the
# shell's qs.* modules resolvable. Exits non-zero on any warning.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
shell=${OMARCHY_PATH:-/usr/share/omarchy}/shell
qmllint=/usr/lib/qt6/bin/qmllint
[[ -x $qmllint ]] || { echo "Qt 6 qmllint not found at $qmllint" >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/imports" "$work/plugin"
ln -s "$shell" "$work/imports/qs"
cp -r "$here"/*.qml "$here"/*.js "$here"/i18n "$work/plugin/"
cp "$shell/.qmllint.ini" "$work/plugin/"
cd "$work/plugin"
"$qmllint" -I "$work/imports" -I /usr/lib/qt6/qml ./*.qml
echo "qmllint: no warnings"
