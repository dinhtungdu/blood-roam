#!/usr/bin/env bash
# Runs the built agent against the stand-in model. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
port=8098
work=$(mktemp -d)
python3 test/model.py $port & model=$!
trap 'kill $model; rm -rf "$work"' EXIT
sleep 1
export ANTHROPIC_BASE_URL=http://127.0.0.1:$port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$PWD/test/models.json ROAM_MODEL=anthropic/test ROAM_DATA=$work/data
log=$work/log.jsonl
say() { jq -nc --arg t "$1" '{kind:"user",text:$t}' >> "$log"; }
last() { jq -rc 'select(.kind!="delta")' "$log" | tail -"${1:-1}"; }
want() { grep -qF -- "$2" <<< "$1" || { echo "FAIL: wanted $2 in: $1"; exit 1; }; }

say $'Make a file\nRUN {"name":"write","input":{"path":"a.txt","content":"héllo \\"x\\"\\n"}}\nRUN {"name":"bash","input":{"command":"cat a.txt; exit 3"}}'
bin/agent "$work" "$work"
want "$(cat "$work/a.txt")" 'héllo "x"'
want "$(last 4)" 'héllo \"x\"\n\ncommand failed'
want "$(last)" '"done"'
# 1000 tokens at $1 a million and 200 at $5.
want "$(last 2)" '"cost":0.002'

say 'RUN {"name":"bash","input":{"command":"sleep 30"}}'
bin/agent "$work" "$work" & agent=$!
sleep 2; kill -9 $agent; wait $agent 2>/dev/null || true
say 'still there?'
bin/agent "$work" "$work"
want "$(last 2)" 'Done: still there?'

say $'busy\nRUN {"name":"bash","input":{"command":"sleep 2"}}'
bin/agent "$work" "$work" & first=$!
sleep 1; say 'sent while busy'
bin/agent "$work" "$work"; wait $first
want "$(last 2)" 'sent while busy'
[ "$(last 3 | grep -c done)" = 1 ] || { echo "FAIL: answered twice"; exit 1; }

say 'BUSY'
bin/agent "$work" "$work"
want "$(last 3)" '529 Overloaded'
want "$(last 2)" 'Done: BUSY'

# A saved key wins over the environment, and a chosen model over ROAM_MODEL.
echo '{"provider":"anthropic","key":"no"}' | bin/keys save
say again
bin/agent "$work" "$work"
want "$(last)" 'bad key'
echo '{"provider":"anthropic","key":""}' | bin/keys save
echo '{"kind":"model","model":"anthropic/gone","text":"low"}' >> "$log"
bin/agent "$work" "$work"
want "$(last)" 'no model called anthropic/gone'
echo '{"kind":"model","model":"anthropic/test","text":"low"}' >> "$log"

say again
ANTHROPIC_API_KEY=no bin/agent "$work" "$work"
want "$(last)" 'bad key'
ANTHROPIC_BASE_URL=http://127.0.0.1:1 bin/agent "$work" "$work"
[ "$(last 4 | grep -c '"retry"')" = 3 ] || { echo "FAIL: a lost connection is tried again three times"; exit 1; }
want "$(last)" 'could not reach the model'
echo "agent: ok"
