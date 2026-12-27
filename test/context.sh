#!/usr/bin/env bash
# Tries what an agent has in its head: shortening by hand, a fresh start with a note, its own earlier messages, and the figures.
# Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
start() { bin/server $port 2>> "$work/err" & server=$!; up $port; }
start
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port
url=http://127.0.0.1:$port; token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
say() { me -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
log() { me $url/api/sessions/$1/log/0; }
last() { log $1 | jq -r 'select(.kind=="assistant").blocks[]|select(.kind=="text").text' | tail -1; }
kinds() { log $1 | jq -r .kind | grep -v -e delta -e thinking | tail -${2:-3} | tr '\n' ' '; }
results() { log $1 | jq -r 'select(.kind=="result" and .of!="" and .of!=null).text' | tail -1; }
state() { me $url/api/sessions | jq -r ".[]|select(.id==\"$1\")|\"[\(.state)] \(.answered)\""; }
rests() { comes "state $1" "[]" "the chat $1 rests"; }

chat=$(me -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
want "$(ask $chat context/shorten '{}')" "Nothing to shorten yet" "a chat without an answer"
say $chat "The secret word is Zanzibar"; comes "last $chat" "Zanzibar" "an answer"; rests $chat
say $chat "And the till is red"; comes "last $chat" "till is red" "another one"; rests $chat
say $chat "HOW MANY"; comes "last $chat" "I was given 5" "all of it is in the context"; rests $chat

# Shortened by hand, while it rests. It is no news of the chat, and the next message goes to an agent that knows the summary.
before=$(state $chat)
want "$(ask $chat context/shorten '{"text":"the till"}')" "shortened" "asked for by hand"
comes "kinds $chat 2" "shortening summary" "the agent sums it up"; rests $chat
want "$(log $chat | jq -r 'select(.kind=="summary").text')" "SUMMARY of 3 messages" "all that was said"
want "$(state $chat)" "$before" "nobody has to look at it"
want "$(ask $chat context/shorten '{}')" "Nothing to shorten yet" "twice in a row"
say $chat "HOW MANY"; comes "last $chat" "I was given 1." "the summary and what is new, as one"; rests $chat

[[ $(log $chat) != *'"kind":"resumed"'* ]] || { echo "FAIL: shortening at rest counts as work that was cut off"; exit 1; }

# Its earlier messages are out of its context, and still there.
say $chat 'RUN {"name":"context__search","input":{"text":"zanzibar"}}'; comes "results $chat" '"hits":[{"message":' "it finds an old message"
n=$(results $chat | jq '.hits[-1].message'); want "$(results $chat)" '"from":"person","who":"Owner"' "with who said it"; rests $chat
say $chat 'RUN {"name":"context__read","input":{"mode":"items","messages":['$n'],"around":1}}'; comes "results $chat" '"text":"The secret word is Zanzibar"' "and reads it word for word"; rests $chat
say $chat 'RUN {"name":"context__read","input":{"mode":"tail","limit":2}}'; comes "results $chat" '"text":"HOW MANY"' "or the last before its context"; rests $chat

# Afresh with a note, by the agent. What it does in the same step still counts, and the chat keeps everything.
say $chat 'Hand off, please.
RUN {"name":"context__handoff","input":{"text":"Go on with the till. HOW MANY"}}
THEN
RUN {"name":"bash","input":{"command":"echo never"}}'
comes "last $chat" "I was given 1" "it goes on with nothing but its note"; rests $chat
want "$(log $chat | jq -r 'select(.kind=="fresh")|[.text,.by.name]|join("|")')" "Go on with the till. HOW MANY|" "the note is in the chat, and nobody else wrote it"
want "$(log $chat | grep -c Zanzibar)" "" "what was said before is still there"; [[ $(log $chat) != *"never\\n"* ]] || { echo "FAIL: it went on with the old work"; exit 1; }

# By a person, while the agent works, and across a crash. Someone who only looks or writes can't.
path=$(ask roam things/invite "{\"thing\":\"$chat\",\"role\":\"participant\"}" | jq -r .path); path=${path#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${path%%.*}\",\"secret\":\"${path#*.}\",\"name\":\"Kim\"}" $url/api/join
for what in handoff shorten; do want "$(kim -H "X-Roam-At: $chat" -d '{"text":"x"}' $url/api/ask/context/$what)" "role" "Kim may not $what"; done
want "$(kim -H "X-Roam-At: $chat" -d '{}' $url/api/ask/context/figures)" '"context":' "but sees the figures"
want "$(ask $chat context/handoff '{"text":" "}')" "note is empty" "a note without words"
say $chat 'RUN {"name":"bash","input":{"command":"sleep 2; echo slept"}}'; comes "kinds $chat 1" "call" "it works"
ask $chat context/handoff '{"text":"Paint the till. HOW MANY"}' > /dev/null
kill -9 $server; wait $server 2>/dev/null || true; start
comes "last $chat" "I was given 1" "a fresh start in the middle of the work"; want "$(log $chat)" "slept" "whose step was finished"; rests $chat

# Each of them has its switch in the settings of a place, and an agent can't use one that is off.
flip() { ask $chat control/switch-tool "{\"at\":\"$chat\",\"tool\":\"context__$1\",\"on\":$2}" > /dev/null; }
fresh() { log $chat | grep -c '"kind":"fresh"'; }
for what in handoff search read; do flip $what false; done; n=$(fresh)
say $chat 'RUN {"name":"context__handoff","input":{"text":"Never"}}'; comes "last $chat" "Done: " "a turn without them"; rests $chat
want "$(fresh)" "$n" "no fresh start while its tool is off"; for what in search read; do say $chat 'RUN {"name":"context__'$what'","input":{"text":"zanzibar","mode":"tail"}}'; rests $chat; done
[[ $(log $chat | tail -20) != *'"hits":['* && $(log $chat | tail -20) != *'"messages":[{'* ]] || { echo "FAIL: a tool that is off gave something"; exit 1; }
for what in handoff search read; do flip $what true; done
say $chat 'RUN {"name":"context__search","input":{"text":"zanzibar"}}'; comes "results $chat" '"hits":[{' "and once they are on again"; rests $chat

# The figures: each answer costs the same here, a summary too.
f=$(ask $chat context/figures '{}'); want "$(jq -c '[.window>0,.context>1000,.cost>0,(.agents|length),(.fills|map(.of)|index("instructions")!=null)]' <<< "$f")" "[true,true,true,1,true]" "the figures"
want "$(jq '.asks' <<< "$f")" "$(log $chat | grep -c '"kind":"assistant"')" "every request counts"
say $chat 'RUN {"name":"context__figures","input":{}}'; comes "results $chat" '"window":' "the agent sees them too"; rests $chat
[[ $(log $chat) != *"You are the agent inside Roam"* ]] || { echo "FAIL: everybody who reads the chat gets the instructions"; exit 1; }
want "$(log $chat | grep -c '"kind":"prompt"')" 1 "once, as long as it stays the same"
# The steps, for an editor: what each request had, and all of what the model was told.
s=$(ask $chat debug/steps '{"limit":500}'); want "$(jq -c '[.steps[]|select(.kind=="ask")]|[length,.[0].used.input>0,.[0].used.cost>0]' <<< "$s")" "[$(jq .asks <<< "$(ask $chat context/figures '{}')"),true,true]" "every request is a step"
want "$(jq -r '[.steps[].kind]|unique|join(" ")' <<< "$s")" "ask fresh result summary told user" "and what happened between them"
told=$(jq '[.steps[]|select(.kind=="told")][0].id' <<< "$s"); want "$(ask $chat debug/text "{\"id\":$told}" | jq -c '[(.text|startswith("You are the agent")),(.tools|map(.name)|index("bash")!=null)]')" "[true,true]" "the instructions with the tools"
want "$(kim -H "X-Roam-At: $chat" -d '{}' $url/api/ask/debug/steps)" "role" "Kim may not see them"
echo "context: ok"
