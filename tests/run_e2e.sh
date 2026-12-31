#!/bin/sh
# Użycie: GODOT=/sciezka/do/godot tests/run_e2e.sh [katalog_na_zrzuty]
# Eksportuje grę do przeglądarki razem z testem i gra dwiema kartami Chromium,
# parując je przez lokalny serwer PeerJS.
# Wymaga: szablonów eksportu web, Node z pakietami "playwright" i "peer"
# (np. NODE_PATH wskazujące na katalog, w którym są zainstalowane).
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir "$TMP/project" "$TMP/web"
cp -r . "$TMP/project/"
rm -rf "$TMP/project/.git" "$TMP/project/build"
sed -i 's|^exclude_filter=.*|exclude_filter=""|' "$TMP/project/export_presets.cfg"
# Test działa jako autoload tylko w tej tymczasowej kopii.
sed -i 's|^\[autoload\]$|[autoload]\n\nE2E="*res://tests/e2e_client.gd"|' "$TMP/project/project.godot"
"$GODOT" --headless --path "$TMP/project" --import >"$TMP/export.log" 2>&1
"$GODOT" --headless --path "$TMP/project" --export-release Web "$TMP/web/index.html" >>"$TMP/export.log" 2>&1
[ -f "$TMP/web/index.pck" ] || { cat "$TMP/export.log"; echo "E2E: BŁĄD eksportu"; exit 1; }

node tests/web_e2e.js "$TMP/web" "$1"
