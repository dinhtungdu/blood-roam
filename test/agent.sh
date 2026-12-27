#!/usr/bin/env bash
# Runs the built agent against the stand-in model. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
data=$(mktemp -d); work=$data/sessions/1/1
mkdir -p "$work" "$data/run"
for one in roam prompt subagents; do echo "there is no server here" > "$data/run/$one.failed"; done # so the agent does not wait for them
python3 test/model.py $model_port & model=$!
trap 'kill $model; rm -rf "$data"' EXIT
up $model_port
export ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$PWD/test/models.json ROAM_MODEL=anthropic/test ROAM_DATA=$data
log=$work/log.jsonl
say() { jq -nc --arg t "$1" '{kind:"user",text:$t}' >> "$log"; }
last() { jq -rc 'select(.kind!="delta" and .kind!="call" and .kind!="output" and .kind!="asking")' "$log" | tail -"${1:-1}"; }
want() { grep -qF -- "$2" <<< "$1" || { echo "FAIL: wanted $2 in: $1"; exit 1; }; }

say $'Make a file\nRUN {"name":"write","input":{"path":"a.txt","content":"héllo \\"x\\"\\n"}}\nTHEN\nRUN {"name":"bash","input":{"command":"cat a.txt; exit 3"}}'
bin/agent "$work" "$work"
want "$(cat "$work/a.txt")" 'héllo "x"'
want "$(last 3)" 'héllo \"x\"\n\ncommand failed'
want "$(last)" '"done"'
# 1000 tokens at $1 a million and 200 at $5.
want "$(last 2)" '"cost":0.002'

echo 'héllo "x"' > "$work/b.txt"
# The calls of one reply run at the same time, their results are in the order of the calls, and two changes of one file don't meet.
say $'RUN {"name":"bash","input":{"command":"sleep 4; echo slow"}}\nRUN {"name":"bash","input":{"command":"sleep 4; echo quick"}}\nRUN {"name":"edit","input":{"path":"b.txt","edits":[{"oldText":"h","newText":"H"}]}}\nRUN {"name":"edit","input":{"path":"b.txt","edits":[{"oldText":"x","newText":"y"},{"oldText":"llo","newText":"LLO"}]}}'
SECONDS=0; bin/agent "$work" "$work"
[ $SECONDS -lt 8 ] || { echo "FAIL: the calls ran one after another"; exit 1; }
want "$(cat "$work/b.txt")" 'HéLLO "y"'
want "$(jq -c '[.messages[-1].content[].content[0].text]' "$work/request.json")" '["slow\n","quick\n","edited '
# What a command prints is told while it runs, and one that takes too long is ended with all it started.
say $'RUN {"name":"bash","input":{"command":"echo first; sleep 1; echo second; sleep 40.'$port'","timeout":2}}'
bin/agent "$work" "$work"
want "$(grep '"kind":"output"' "$log")" '"text":"first\n"'
want "$(last 3)" 'first\nsecond\n\nstopped after 2 seconds'
! pgrep -f "^sleep 40.$port" > /dev/null || { echo "FAIL: a command outlived its time"; exit 1; }
# What a command leaves in the background goes on, and nobody waits for it.
say $'RUN {"name":"bash","input":{"command":"sleep 5.'$port' & echo here"}}'
SECONDS=0; bin/agent "$work" "$work"
[ $SECONDS -lt 4 ] && pgrep -f "^sleep 5.$port" > /dev/null || { echo "FAIL: a program in the background was waited for or ended"; exit 1; }

say 'RUN {"name":"bash","input":{"command":"sleep 30.'$port'"}}'
bin/agent "$work" "$work" & agent=$!
soon 30 pgrep -f "^sleep 30.$port"; kill -9 $agent; wait $agent 2>/dev/null || true
say 'still there?'
bin/agent "$work" "$work"
want "$(last 2)" 'Done: still there?'

# The next agent goes on by itself, and a command that was cut off doesn't run twice.
say "RUN {\"name\":\"bash\",\"input\":{\"command\":\"echo x >> $work/once; sleep 30\"}}"$'\nRUN {"name":"read","input":{"path":"a.txt"}}'
bin/agent "$work" "$work" & agent=$!
soon 30 [ -e "$work/once" ]; kill -9 $agent; wait $agent 2>/dev/null || true
bin/agent "$work" "$work"
want "$(last 7)" '"resumed"'
want "$(last 7)" 'cut off while this ran'
want "$(last 3)" 'héllo'
want "$(last)" '"done"'
[ "$(lines < "$work/once")" = 1 ] || { echo "FAIL: a command ran twice"; exit 1; }
[ ! -e "$work/working" ] || { echo "FAIL: a finished agent looks cut off"; exit 1; }

say $'busy\nRUN {"name":"bash","input":{"command":"sleep 2.'$port'"}}'
bin/agent "$work" "$work" & first=$!
soon 30 pgrep -f "^sleep 2.$port"; say 'sent while busy'
bin/agent "$work" "$work"; wait $first
want "$(last 2)" 'sent while busy'
[ "$(last 3 | grep -c done)" = 1 ] || { echo "FAIL: answered twice"; exit 1; }

say 'BUSY'
bin/agent "$work" "$work"
want "$(last 3)" '529 Overloaded'
want "$(last 2)" 'Done: BUSY'

# A chosen model wins over ROAM_MODEL. With a saved key it is in test/server.sh, because only Roam's server knows which keys hold where.
say again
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

# A picture that is read reaches the model.
python3 -c 'import base64,sys; sys.stdout.buffer.write(base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))' > "$work/cat.dat"
say 'RUN {"name":"read","input":{"path":"cat.dat"}}'
bin/agent "$work" "$work"
want "$(last 2)" "ErkJggg=='}}]" # the end of a PNG

# One that is too large for a model goes to it as a smaller copy.
python3 -c 'import os,struct,sys,zlib
k=lambda t,d: struct.pack(">I",len(d))+t+d+struct.pack(">I",zlib.crc32(t+d))
n=1200; sys.stdout.buffer.write(b"\x89PNG\r\n\x1a\n"+k(b"IHDR",struct.pack(">IIBBBBB",n,n,8,2,0,0,0))+k(b"IDAT",zlib.compress(b"".join(b"\0"+os.urandom(n*3) for _ in range(n)),0))+k(b"IEND",b""))' > "$work/large.png"
say 'RUN {"name":"read","input":{"path":"large.png"}}'
bin/agent "$work" "$work"
want "$(jq -r '.messages[-1].content[0].content[1].source | "\(.media_type) \(.data[:4])"' "$work/request.json")" 'image/jpeg /9j/'

# A wait takes no process, and ends when it is time or when the person writes.
say 'RUN {"name":"wait","input":{"seconds":10,"reason":"for a test"}}'
cuts=$(grep -c '"resumed"' "$log"); SECONDS=0; bin/agent "$work" "$work"
[ $SECONDS -lt 10 ] || { echo "FAIL: the agent stayed to wait"; exit 1; }
want "$(last)" '"kind":"waiting"'
[ "$(cat "$work/working")" -gt "$(date +%s000)" ] || { echo "FAIL: nobody knows when to go on"; exit 1; }
before=$(lines < "$log"); bin/agent "$work" "$work"
[ "$(lines < "$log")" = "$before" ] || { echo "FAIL: an agent that came too early did something"; exit 1; }
due() { [ "$(date +%s000)" -gt "$(cat "$work/working")" ]; }; soon 20 due; bin/agent "$work" "$work"
want "$(last 3)" 'The time is up. It is now'
want "$(last)" '"done"'
say $'RUN {"name":"wait","input":{"seconds":900,"reason":"a"}}\nRUN {"name":"bash","input":{"command":"echo meanwhile"}}'
bin/agent "$work" "$work"
# They run at the same time, so either can come first.
want "$(last 2)" 'meanwhile'; want "$(last 2)" '"kind":"waiting"'
say 'how is it going?'
bin/agent "$work" "$work"
want "$(last 3)" 'you were woken with 89'
want "$(last 2)" 'Done: how is it going?'
[ ! -e "$work/working" ] || { echo "FAIL: a woken agent looks cut off"; exit 1; }
[ "$(grep -c '"resumed"' "$log")" = "$cuts" ] || { echo "FAIL: a wait looks like a crash"; exit 1; }

# A conversation that gets too long is shortened, before the request or when the provider refuses it.
say 'TOOLONG'
bin/agent "$work" "$work"
want "$(last 3)" '"kind":"summary","text":"SUMMARY of'
want "$(last 2)" 'Done: TOOLONG'
say 'and now?'
bin/agent "$work" "$work"
[ "$(jq ".messages|length" "$work/request.json")" -le 4 ] || { echo "FAIL: the old messages were sent again"; jq -c ".messages[]" "$work/request.json" | cut -c1-200; exit 1; }
want "$(jq -c '.messages[0]' "$work/request.json")" '<summary>\nSUMMARY of'
echo '{"kind":"model","model":"anthropic/small","text":"low"}' >> "$log"
say $'keep this in mind\nRUN {"name":"bash","input":{"command":"seq 9000"}}\nRUN {"name":"bash","input":{"command":"seq 9001 17000"}}\nRUN {"name":"bash","input":{"command":"seq 17001 25000"}}'
bin/agent "$work" "$work"
want "$(last 3)" '"text":"SUMMARY of'
want "$(last 3)" '1 earlier.'
want "$(last)" '"done"'
echo "agent: ok"
