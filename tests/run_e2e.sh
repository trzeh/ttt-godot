#!/bin/sh
# Użycie: GODOT=/sciezka/do/godot BACKEND=/sciezka/do/ttt-backend tests/run_e2e.sh [katalog_na_zrzuty]
# Wymaga bun i zainstalowanych zależności backendu.
# Ze zrzutami wymaga ekranu (np. xvfb-run), bez nich działa headless.
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
PORT="${PORT:-18080}"
BACKEND="${BACKEND:-../ttt-backend}"
TMP="$(mktemp -d)"
FLAGS="--headless"
[ -n "$1" ] && FLAGS="--rendering-driver opengl3 --audio-driver Dummy --resolution 1280x720"

(cd "$BACKEND" && WSS_PORT="$PORT" WEB_SERVER_PORT="$((PORT + 1))" exec bun src/index.ts) >"$TMP/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
sleep 2

run_client() {
	timeout 180 "$GODOT" $FLAGS --path . -s res://tests/e2e_client.gd -- --role="$1" \
		--code-file="$TMP/code" --shots="$2" --server="ws://127.0.0.1:$PORT/game/" >"$TMP/$1.log" 2>&1
}
run_client host "$1" &
HOST=$!
run_client guest "$1" &
GUEST=$!
STATUS=0
wait $HOST || STATUS=1
wait $GUEST || STATUS=1
cat "$TMP"/server.log "$TMP"/host.log "$TMP"/guest.log
# Błąd skryptu nie zmienia kodu wyjścia Godota, więc szukamy go w logach.
grep -q -E "SCRIPT ERROR|BŁĄD|^ERROR" "$TMP"/*.log && STATUS=1
for role in host guest; do grep -q "$role KONIEC OK" "$TMP/$role.log" || STATUS=1; done
rm -rf "$TMP"
[ $STATUS -eq 0 ] && echo "E2E: OK" || echo "E2E: BŁĄD"
exit $STATUS
