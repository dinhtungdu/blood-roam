#!/usr/bin/env bash
# Uses the built Roam in a headless Chrome, as a person on a phone does. Prints what broke and exits 1 on a failure.
# Without a Chrome or Chromium on this computer it says so and does nothing. CHROME names one that is somewhere else.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
chrome=${CHROME:-}
for one in google-chrome chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" /Applications/Chromium.app/Contents/MacOS/Chromium; do
  [ -n "$chrome" ] || chrome=$(command -v "$one" || true)
done
[ -n "$chrome" ] || { echo "browser: not run, there is no Chrome here"; exit 0; }
work=$(mktemp -d); chrome_port=$(free_port)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
make() { curl -s -b "roam=$token" -H 'X-Roam: 1' -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id; }
empty=$(make); long=$(make); levels=$(make)

# Two chats that were had before: sixty questions with an output that failed in its middle, and one in which a plugin wrote.
python3 - "$work/data/sessions/$long/1/log.jsonl" "$work/data/sessions/$levels/1/log.jsonl" <<'PY'
import json, sys, time
at = int(time.time() * 1000) - 9_000_000
person, plugin = dict(kind="person", id="1", name="Owner"), dict(kind="plugin", id="till", name="till")
def put(file, **e):
    global at
    at += 1000
    file.write(json.dumps({"failed": False, "seen": 0, "at": at, **e}) + "\n")
def turn(file, n, words):
    put(file, kind="assistant", blocks=[dict(kind="call", id=f"c{n}", name="bash", input=json.dumps({"command": "ls " + "a-long-name/" * 12}))])
    put(file, kind="call", call_id=f"c{n}")
    put(file, kind="result", call_id=f"c{n}", failed=True, text="\n".join("Error: it is gone" if i == 20 else f"line {i}" for i in range(60)))
    put(file, kind="assistant", blocks=[dict(kind="text", text=words)])
    put(file, kind="done")
with open(sys.argv[1], "a") as f:
    for n in range(60):
        put(f, kind="user", text=f"Question {n}", by=person)
        turn(f, n, f"Answer {n}, with `a_long_name_that_has_no_place_to_break_in_it_{'x' * 60}`.\n\n| a | b |\n|--|--|\n| {'wide ' * 9}| {'wide ' * 9}|")
with open(sys.argv[2], "a") as f:
    put(f, kind="user", text="Watch the orders", by=person)
    for n in range(3):
        put(f, kind="user", text=f"Order {n} came in", by=plugin)
    turn(f, 0, "All of them are fine.")
PY
# Its profile goes in the folder that is removed at the end.
TMPDIR=$work python3 test/browser.py "$chrome" $chrome_port $url "$token" $empty $long $levels
