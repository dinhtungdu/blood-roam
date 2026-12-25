#!/usr/bin/env bash
# Runs the built server and agent together. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
port=8797
work=$(mktemp -d)
python3 test/model.py 8096 & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:8096 ANTHROPIC_API_KEY=test-key
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }

want "$(stat -c %a "$work/data/token")" 600 "token file is private"
want "$(status $url/)" 401 "no sign-in"
want "$(status -b "roam=wrong" $url/api/sessions)" 401 "wrong sign-in"
want "$(status -b "roam=$token" -H 'Host: evil.example' $url/api/sessions)" 421 "other host name"
want "$(status -b "roam=$token" -X POST -d '{}' $url/api/sessions)" 403 "request from another site"
want "$(status "$url/?token=$token")" 303 "sign-in link"
want "$(status -b "roam=$token" $url/)" 200 "page"
want "$(status -b "roam=$token" $url/api/sessions/..%2f../log/0)" 400 "path in an id"
want "$(status -b "roam=$token" $url/api/sessions/abc/log/0)" 404 "id that is not a number"
want "$(me -X POST -d '{"cwd":"/no/such"}' $url/api/sessions)" "does not exist" "missing folder"

id=$(me -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
say() { me -X POST -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
log() { me $url/api/sessions/$id/log/0; }
say $'Say hi\nRUN {"name":"bash","input":{"command":"echo from-tool"}}'
sleep 3
want "$(log)" from-tool "tool ran"
want "$(log | tail -1)" done "finished"
want "$(me $url/api/sessions)" '"title":"Say hi"' "title"

say 'RUN {"name":"bash","input":{"command":"sleep 77 & sleep 78"}}'
sleep 2
pgrep -f '^sleep 7[78]' > /dev/null || { echo "FAIL: tool did not start"; exit 1; }
me -X POST $url/api/sessions/$id/stop
sleep 0.5
if pgrep -af '^sleep 7[78]'; then echo "FAIL: Stop left programs running"; pkill -f '^sleep 7[78]'; exit 1; fi
want "$(log | tail -1)" stopped "stop is logged"

say 'RUN {"name":"bash","input":{"command":"sleep 2; echo survived"}}'
sleep 1; kill $server; wait $server 2>/dev/null || true
bin/server $port 2>> "$work/err" & server=$!
sleep 3
want "$(log)" survived "the agent outlives a server restart"
echo "server: ok"
