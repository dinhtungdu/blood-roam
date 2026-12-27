#!/usr/bin/env bash
# Tests subagents with the built Roam and a stand-in model. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d); mkdir "$work/other"
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; pkill -f "^sleep 6[0-9].$port" || true; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
id=$(me -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
say() { me -X POST -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
tell() { me -X POST -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
log() { me $url/api/sessions/${1:-$id}/log/0; }
at_rest() { [ ! -e "$work/data/sessions/$id/$1/working" ]; }
rest() { soon 90 at_rest ${1:-1}; at_rest ${1:-1} || { echo "FAIL: conversation ${1:-1} still works"; log $id.${1:-1} | tail -3; exit 1; }; }
# What the tools answered, also those that a script called for the model.
results() { log ${1:-$id} | jq -r 'select(.kind=="result" and .tool!="codemode").text'; }
last() { results ${1:-$id} | tail -1; }
# run TOOL INPUT is what the stand-in model reads as a call of one of our tools.
run() { jq -nc --arg name "subagents__$1" --argjson input "$2" '"RUN " + ({$name, $input} | tojson)' | jq -r .; }
bash_task() { jq -nc --arg command "$1" '"RUN " + ({name: "bash", input: {$command}} | tojson)' | jq -r .; }
nothing='{}'
spawn() { run spawn "$(jq -nc --arg name "$1" --arg task "$2" --argjson more "${3:-$nothing}" '{$name, $task} + $more')"; }
others() { me $url/api/sessions | jq -c --arg id "$id" '.[] | select(.id==$id).others[]'; }
number() { others | jq -r --arg name "$1" 'select(.name==$name and .archived==0).id' | cut -d. -f2; }
# What the model was asked last, in one conversation.
asked() { cat "$work/data/sessions/$id/$1/request.json"; }
tools_of() { asked $1 | jq -r '[.tools[]?.name] | join(" ")'; }
# All that one can call, also from a script.
callable() { asked $1 > /dev/null; tell $id.$1 'RUN {"name":"codemode","input":{"code":"return ALL_TOOLS.map((t) => t.name).join(\" \")"}}'; rest $1; log $id.$1 | jq -rs '[.[] | select(.kind=="result" and .tool=="codemode")] | last.text'; }
reports() { log | jq -r 'select(.by.kind=="subagent") | .by.name + ": " + .text'; }

say 'Say hi'; rest
want "$(callable 1)" "subagents__spawn" "the main agent can start some"

# Two at once. Both answer while the main agent is still at its own work.
say "$(spawn one "$(bash_task 'sleep 1; echo first')")
THEN
$(spawn two "$(bash_task 'sleep 1; echo second')")
THEN
$(bash_task 'sleep 6; echo mine')"
both() { [ "$(others | jq -r 'select(.state=="working").name' | lines)" = 2 ]; }
soon 20 both; both || { echo "FAIL: two at once: $(others)"; exit 1; }
want "$(last)" '"name":"two","conversation":"'$id'.3"' "a call answers at once"
want "$(last)" '"tools":["read","write","edit","bash","wait",' "with the tools it got"
rest
want "$(reports)" "one: Done" "the first reports"; want "$(reports)" "two: Done" "and the second"
want "$(log | jq -r 'select(.kind=="done").kind' | lines)" 3 "both in the middle of one turn"
want "$(asked 1)" '<sender kind=\"subagent\" conversation=\"'$id'.2\" name=\"one\"/>' "with who it is from"
want "$(asked 2)" '<sender kind=\"conversation\" conversation=\"'$id'.1\" name=\"main\"/>' "and it knows who gave it the task"
want "$(asked 2)" "You are the subagent one" "and what it is"
want "$(others | jq -c 'select(.name=="one") | [.state, .since > 0, .touched > .since, .model]')" '["",true,true,"anthropic/test"]' "what lists show of it"

# A subagent can't start others: not as a tool, and not from its shell.
can=$(callable 2); want "$can" "subagents__send" "a subagent can write"
[[ $can != *subagents__spawn* && $can != *subagents__stop* ]] || { echo "FAIL: a subagent got the main agent's tools"; exit 1; }
tell $id.2 "$(spawn three x)
THEN
$(bash_task "plugin ask subagents spawn '{\"name\":\"three\",\"task\":\"x\"}'")"; rest 2
want "$(log $id.2)" "there is no tool subagents__spawn" "a subagent that calls it anyway"
want "$(results $id.2)" "Only the main agent of a chat can use spawn" "and in its shell"
want "$(reports | lines)" 2 "what a person says to one is answered to them alone"

# Calls that wait, at the same time, and an answer in a shape.
shape='{"type":"object","properties":{"n":{"type":"integer"}},"required":["n"]}'
say "$(spawn count "RUN {\"name\":\"bash\",\"input\":{\"command\":\"sleep 2\"}}
THEN
RUN {\"name\":\"reply\",\"input\":{\"n\":\"four\"}}
RUN {\"name\":\"reply\",\"input\":{\"n\":4}}" "{\"once\":true,\"schema\":$shape}")
$(spawn words "$(bash_task 'sleep 2')" "{\"once\":true,\"schema\":$shape}")
$(spawn plain "$(bash_task 'sleep 2; echo waited')" '{"wait":true}')"
comes 'log | tail -1' '"waiting"' "the calls wait"; say 'a word meanwhile'; rest
got=$(results | tail -3); named() { others | jq -r --arg name "$1" 'select(.name==$name).id' | tail -1 | cut -d. -f2; }; count=$(named count); words=$(named words); plain=$(named plain)
want "$got" '{"result":{"n":4}}' "an answer in a shape"; want "$got" '{"error":"It answered without calling reply: Done' "one that only has words"; want "$got" "waited" "and one that waited without a shape"
want "$(results $id.$count)" 'that doesn'"'"'t fit: `n` must be an integer' "a wrong shape is told"
want "$(log $id.$words | jq -r 'select(.key=="reply").text')" "Call the reply tool" "words are asked for the shape once"
want "$(log $id.$words | jq -r 'select(.key=="reply").text' | lines)" 1 "and only once"
want "$(for n in $count $words $plain; do log $id.$n | jq -r 'select(.kind=="call" and .tool=="bash").at'; done | sort -n | tail -1 | xargs -I{} expr $(for n in $count $words $plain; do log $id.$n | jq -r 'select(.kind=="result" and .tool=="bash").at'; done | sort -n | head -1) \> {})" 1 "they worked at the same time"
want "$(others | jq -r 'select(.archived>0).name' | sort | tr '\n' ' ')" "count words " "once: put away when they answered"
want "$(reports | lines)" 2 "a call that waits is told once"

# Only the tools it was given.
say "$(spawn reader "$(bash_task 'echo no')" '{"wait":true,"tools":["read"]}')
THEN
$(spawn none "$(bash_task 'echo no')" '{"wait":true,"tools":[]}')
THEN
$(spawn wrong x '{"tools":["reed"]}')
THEN
$(spawn one x)
THEN
$(spawn main x)"; rest
want "$(tools_of "$(number reader)")" "read codemode" "one tool, and scripts"; want "$(callable "$(number reader)")" "read subagents__send subagents__answer subagents__list" "one tool, and those to talk with"
want "$(asked "$(number none)" | jq -c '.tools // []')" "[]" "none at all"
want "$(results $id.$(number reader))$(results $id.$(number none))" "there is no tool bashthere is no tool bash" "the others are refused"
got=$(results | tail -5); want "$got" "There is no tool reed to give" "a tool that isn't there"; want "$got" "There is a one already" "a name that is taken"; want "$got" "main is the main agent's" "and the main agent's name"

# Another folder, and a copy of the chat.
say 'the word is plum'; rest
say "secret question
$(spawn away "$(bash_task pwd)" "{\"wait\":true,\"location\":{\"folder\":\"$work/other\"}}")
THEN
$(spawn copy "what was the word" '{"wait":true,"context":"fork"}')
THEN
$(spawn lost x '{"location":{"folder":"/no/such"}}')"; rest
want "$(results $id.$(number away))" "$work/other" "it works in its own folder"; want "$(results | tail -3)" "There is no folder /no/such" "one that isn't there"
copy=$(asked "$(number copy)"); want "$copy" "the word is plum" "a copy knows what was said"; [[ $copy != *"secret question"* ]] || { echo "FAIL: a copy has the turn under way"; exit 1; }
want "$(others | jq -c 'select(.name=="copy").forked')" true "lists say that it is a copy"
say "$(run update "{\"name\":\"away\",\"location\":null,\"tools\":[\"bash\"]}")
THEN
$(run update '{"name":"away","model":"anthropic/none"}')
THEN
$(run list '{}')"; rest
want "$(results | tail -3)" "There is no chat model called anthropic/none" "a model that isn't there"
want "$(last | jq -c '.agents[] | select(.name=="away") | [.folder, .tools[0], .state]')" "[\"$work\",\"bash\",\"idle\"]" "what the agent changed"
want "$(last | jq -c '[.tools[] | select(.name=="read" or .name=="terminals") | .tools[0]]')" '["read","terminals__open"]' "the tools it can give"

# Messages: main to one, one to main, one to another, and the answer back to whoever asked.
say "$(run send '{"to":"two","message":"again","wait":true}')
THEN
$(run answer '{"name":"two"}')"; rest
want "$(results | tail -2)" '{"text":"Done: again' "a message that waits for its answer"; want "$(last)" '"state":"idle","text":"Done: again' "the answer is there to read"
tell $id.2 "$(run send '{"to":"main","message":"a note"}')
THEN
$(run send '{"to":"two","message":"from one"}')"
comes "log | jq -c 'select(.text==\"a note\").by'" '{"kind":"conversation","id":"'$id'.2","name":"one"}' "one writes to main"
comes "log $id.2 | jq -r 'select(.by.kind==\"subagent\") | .by.name + \": \" + .text'" "two: Done: from one" "another's answer comes to the one who asked"
rest; rest 2; [[ $(reports) != *"from one"* ]] || { echo "FAIL: main heard what it didn't ask"; exit 1; }

# One that fails says why.
say "$(spawn bad "$(bash_task 'echo x')
THEN
RUN {\"name\":\"nosuch\",\"input\":{}}")"
comes reports "bad: It failed: " "a failure is reported"; rest
want "$(others | jq -c 'select(.name=="bad") | [.state, .why]')" '["failed","' "lists say it failed"; want "$(others | jq -r 'select(.name=="bad").why')" "the model was not given" "and why"

# A crash and a restart while they work. Each still reports once.
say "$(spawn cut "$(bash_task "sleep 5.$port; echo again")")
THEN
$(spawn long "$(bash_task "sleep 7.$port; echo outlived")")"
soon 30 pgrep -f "^sleep 7.$port" > /dev/null; soon 30 pgrep -f "^sleep 5.$port" > /dev/null
end_session "$(cat "$work/data/sessions/$id/$(number cut)/pid")"
pkill -KILL -f "serve $work/data/run/subagents.sock"
kill $server; wait $server 2>/dev/null || true; bin/server $port 2>> "$work/err" & server=$!
up $port
comes reports "long: Done" "one goes on while the server starts again"; comes reports "cut: Done" "one that was cut off goes on"
want "$(log $id.$(number cut))" '"resumed"' "from where it was"; rest
want "$(reports | grep -c '^long\|^cut')" 2 "each reports once"

# Stop in the chat leaves them alone. The main agent stops one and puts it away, and a message brings it back.
say "$(spawn busy "$(bash_task "sleep 61.$port")")
THEN
$(bash_task "sleep 62.$port")"
soon 30 pgrep -f "^sleep 61.$port" > /dev/null; soon 30 pgrep -f "^sleep 62.$port" > /dev/null
me -X POST $url/api/sessions/$id/stop; sleep 0.5
pgrep -f "^sleep 61.$port" > /dev/null || { echo "FAIL: Stop in the chat reached a subagent"; exit 1; }
if pgrep -f "^sleep 62.$port"; then echo "FAIL: Stop left the main agent's work"; exit 1; fi
busy=$(number busy); before=$(reports | lines)
say "$(run stop '{"name":"busy","archive":true}')"; rest; sleep 0.5
if pgrep -f "^sleep 61.$port"; then echo "FAIL: a subagent goes on after it was stopped"; exit 1; fi
want "$(others | jq -c 'select(.name=="busy") | [.archived > 0, .state]')" '[true,""]' "it is put away"; want "$(reports | lines)" "$before" "and the one who stopped it isn't told"
tell $id.2 "$(run send '{"to":"busy","message":"hello"}')"; rest 2; want "$(last $id.2)" "busy is archived. Ask main." "another subagent can't bring it back"
say "$(run send '{"to":"busy","message":"come back","wait":true}')"; rest; want "$(last)" "Done: come back" "the main agent can"
want "$(number busy)" "$busy" "as the one it was"

# What a person does: write to one, stop it, put it away and bring it back.
put_away() { me -H "X-Roam-At: $id" -X POST -d "{\"conversations\":[\"$id.$busy\"],\"archived\":$1}" $url/api/ask/subagents/archive; }
say "$(run send "$(jq -nc --arg message "$(bash_task "sleep 63.$port")" '{to: "busy", $message}')")"; soon 30 pgrep -f "^sleep 63.$port" > /dev/null; rest
me -X POST $url/api/sessions/$id.$busy/stop
comes reports "busy: The user stopped this subagent." "a person's stop is told to the main agent"; rest
want "$(put_away true)" null "a person puts one away"; want "$(others | jq -c 'select(.name=="busy").archived > 0')" true "it is away"
say "$(spawn busy 'another one' '{"wait":true}')"; rest; want "$(put_away false)" "There is a busy already" "its name was given to another"
want "$(tell $id.$busy hello)" "There is a busy already" "also when a person writes to it"
say "$(run stop '{"name":"busy","archive":true}')"; rest
tell $id.$busy 'are you there'; rest $busy; want "$(number busy)" "$busy" "a person's message brings it back"
want "$(log $id.$busy | jq -r 'select(.kind=="assistant").blocks[0].text' | tail -1)" "are you there" "and it answers"
want "$(me -H "X-Roam-At: $id" -X POST -d "{\"conversations\":[\"$id.1\"],\"archived\":true}" $url/api/ask/subagents/archive)" "There is no such subagent" "the chat itself can't go this way"
none() { ! pgrep -f "bin/agent $work/data/sessions" > /dev/null; }
soon 10 none; none || { echo "FAIL: an agent is left"; exit 1; }
echo "subagents: ok"
