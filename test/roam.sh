#!/usr/bin/env bash
# Lets Roam rebuild itself: a change, a version that only falls over once it is live, and the way back. Takes some minutes.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
export ROAM_DATA=$work/data
bin/roam $port 2> "$work/err" & roam=$!
trap '{ kill $roam; wait $roam; } 2> /dev/null || true; rm -rf "$work"' EXIT
up $port
code=$work/data/core/source/server/main.blood
ask() { curl -s -b "roam=$(cat "$work/data/token")" http://127.0.0.1:$port/api/sessions; }
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }

want "$(cat "$work/err")" "/?token=" "the sign-in link"
want "$(bin/roam apply 2>&1 || true)" "no copy" "apply before edit"
bin/roam edit 2> /dev/null
change "$code" 's|if req.route_id == VERSION {|if req.route_id == SESSIONS { return http.Response.text(200, "changed by itself") }\n    &|'
want "$(bin/roam apply 2>&1)" "the new Roam is live" "a change to the server"
want "$(ask)" "changed by itself" "the new server answers"
# The trial runs on port 0, so this one passes it.
change "$code" 's|            let port = std.num.parse_u64|            let none: Vec<u64> = []\n            if (std.sys.Env.arg(0) ?? "0") != "0" { let _bad = none[root.len()] }\n&|'
want "$(bin/roam apply 2>&1 || true)" "the version before it is back: its server did not start. blood trap: bounds_check" "a version that falls over when it is live"
comes ask "changed by itself" "the version before it answers"
bin/roam undo 2> /dev/null
comes ask "[]" "the shipped version is back"
pid=$(pgrep -P $roam server); kill -9 "$pid"; soon 10 gone "$pid"
comes ask "[]" "a crashed server starts again"
pid=$(pgrep -P $roam server)
kill $roam; wait $roam || true
if kill -0 "$pid" 2> /dev/null; then echo "FAIL: the server outlived roam"; exit 1; fi
echo "roam: ok"
