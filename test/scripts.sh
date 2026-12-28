#!/usr/bin/env bash
# Tests what an agent does with scripts, with the built Roam and a stand-in model: their calls, waiting, a crash, Stop, and what the model is told.
# codemode/run_tests.blood tests the engine that runs them. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; pkill -f "^sleep [5-7][0-9].$port" || true; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: ${1:0:3000}"; exit 1; }; }
lacks() { [[ $1 != *"$2"* ]] || { echo "FAIL ($3): $2 is in: ${1:0:3000}"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
new() { id=$(me -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id); dir=$work/data/sessions/$id/1; }
say() { me -X POST -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
log() { me $url/api/sessions/$id/log/0; }
at_rest() { [ ! -e "$dir/working" ]; }
rest() { soon 90 at_rest; at_rest || { echo "FAIL: it still works"; log | tail -5; cat "$work/err"; exit 1; }; }
# script CODE is what the stand-in model reads as a call of codemode.
script() { jq -nc --arg code "$1" '"RUN " + ({name: "codemode", input: {$code}} | tojson)' | jq -r .; }
run() { say "$(script "$1")"; rest; }
# What the model got for its last call, and the calls that the last script made.
last() { log | jq -rs '[.[] | select(.kind=="result" and (.of // "")=="")] | last.text'; }
calls() { log | jq -c --arg of "$(log | jq -r 'select(.kind=="call" and .tool=="codemode").call_id' | tail -1)" 'select(.of==$of and .kind=="result") | [.tool, .failed, .text]'; }
asked() { cat "$dir/request.json"; }
agents() { { pgrep -f "bin/agent (start |hand )?$work/data/sessions" || true; pgrep -f "bin/codemode" | xargs -I{} ps -o ppid= -p {} | tr -d ' ' | grep -xF "$(cat "$dir/pid")" || true; } | lines; }
none() { [ "$(agents)" = 0 ]; }
runs() { pgrep -f "^sleep $1.$port"; }

# A request has Roam's own tools and one line for each namespace.
new; say hi; rest
want "$(asked | jq -r '[.tools[].name] | join(" ")')" "read write edit bash wait codemode" "the tools the model calls itself"
lacks "$(asked | jq -r '[.tools[].name] | join(" ")')" "__" "and none of a plugin"
want "$(asked | jq -r '.system[].text')" $'<codemode>\nIn scripts, the tools you are offered resolve to text, except: `tools.write()`, `tools.edit()` to `{ path }`; `tools.bash()` to `{ output, code }`' "what they give in scripts"
want "$(asked | jq -r '.system[].text')" "- chat: Ask the person something" "and what there is for scripts"

# What a script gets, and what comes back.
echo "one line" > "$work/a.txt"
run 'const t = await tools.read({ path: "a.txt" }); const ran = await tools.bash({ command: "echo out; exit 3" }); text("shown"); return [t, ran.code, ran.output, (await tools.things.list({})).length >= 0];'
want "$(last)" $'Script completed\nWall time 0.' "how it ended"; want "$(last)" $'Output:\n==> text 1/2 <==\nshown\n==> text 2/2 <==\n["one line\\n",3,"out\\n",true]' "a text, data also of a command that failed, and a plugin's tool"
want "$(calls | head -2 | tr '\n' ' ')" '["read",false,"one line\n"] ["bash",true,"out\n\ncommand failed: code(3)"]' "its calls are in the log"
[ "$(asked | jq -c '.messages[-2].content[-1] | [.type, .name]')" = '["tool_use","codemode"]' ] || { echo "FAIL: the model saw a call of its script"; exit 1; }
run 'const all = await Promise.allSettled([tools.read({ path: "nope" }), tools.things.rename({ name: "x" }), tools.chat__ask({ question: "", answers: [] })]); return all.map((r) => r.reason.message)'
want "$(last)" '["could not read ' "an error of a tool"; want "$(last)" 'the input needs the field `thing`' "the plugin's own check holds"; want "$(last)" "a question needs words" "and what it says"
run 'text(await api("chat")); return await searchTools("rename a chat", { limit: 1 })'
want "$(last)" 'tools.chat__ask(args: { question: string /* One sentence */;' "what api() shows"; want "$(last)" '[{"name":"things__rename"' "and a search"
run 'return await tools.computers__trust({ id: "1" })'; want "$(last)" "there is no tool computers__trust now" "why a tool isn't there"
say 'RUN! {"name":"things__list","input":{}}'; rest
want "$(last)" 'call it from a codemode script, as `await tools.things__list(args)`' "a direct call of a tool that is for scripts"
run 'return "x".repeat(100000)'
want "$(last)" "tokens truncated…" "a long output is cut"; file=$(last | sed -n 's/.*\[Full output: \(.*\) (read with offset\/limit)\]$/\1/p'); [ "$(wc -c < "$file" | tr -d ' ')" = 100000 ] || { echo "FAIL: the whole output: $file"; exit 1; }
run 'const t = (await tools.bash({ command: "head -c 300000 /dev/zero | tr \"\\0\" a" })).output; return t.length'; want "$(last)" $'\n300000' "a script gets more than the model would"
run 'image("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")'
want "$(last)" "[Picture saved to $work/data/sessions/$id/images/" "a picture is a file"; [ -e "$(last | sed -n 's/.*saved to \(.*\) (image.*/\1/p')" ] || { echo "FAIL: no picture"; exit 1; }
want "$(asked | jq -c '.messages[-1].content[-1].content[-1].type')" '"image"' "and the model sees it"
run 'store("n", 4)'; run 'return load("n") + 1'; want "$(last)" $'Output:\n5' "what one script kept, the next one has"

# Calls beside each other.
SECONDS=0; run 'const r = await Promise.all([1, 2, 3, 4].map((n) => tools.bash({ command: `sleep 2; echo ${n}` }))); return r.map((x) => x.output.trim()).join("")'
want "$(last)" $'Output:\n1234' "four at once"; [ $SECONDS -lt 7 ] || { echo "FAIL: they ran one after another: $SECONDS s"; exit 1; }
run 'const r = await Promise.all(Array.from({ length: 60 }, (_, n) => tools.bash({ command: `echo ${n}` }))); return r.reduce((all, x) => all + Number(x.output), 0)'
want "$(last)" $'Output:\n1770' "more than there are hands for"

# What nobody needs any more ends with the script.
run $'// @options: {"timeout_ms": 2000}\nawait tools.bash({ command: "sleep 59.'$port'" })'
want "$(last)" "Script timed out: It ran longer than its 2000 ms." "a time limit"; want "$(last)" "bash (cancelled)" "and what was called"
want "$(calls)" "The script ended before this was done." "the call says so too"; if runs 59; then echo "FAIL: a call outlived its script"; exit 1; fi

# Cut off by a kill: what is done isn't done again, and what ran and isn't safe is told.
new; say "$(script 'const a = (await tools.bash({ command: "echo a >> did; echo a" })).output; const b = await tools.bash({ command: "echo b >> did; sleep 58.'$port'" }).catch((e) => e.message); return a + b')"
soon 30 runs 58; kill -9 $(cat "$dir/pid"); sleep 0.3; pkill -f "^sleep 58.$port" || true
rest; want "$(log)" '"resumed"' "the agent was cut off"; want "$(last)" $'a\nYou were cut off while this ran' "it goes on, and is told of the call"
[ "$(tr '\n' ' ' < "$work/did")" = "a b " ] || { echo "FAIL: a call ran twice: $(cat "$work/did")"; exit 1; }
ls "$dir/scripts" | grep -q jsonl && { echo "FAIL: a journal stayed behind"; exit 1; }

# A script that waits for a person and a time takes no program, also over a restart.
answer() { me -w ' %{http_code}' -X POST -d "{\"call\":\"$(log | jq -r 'select(.kind=="waiting" and .waits.ask).call_id' | tail -1)\",\"value\":$1}" $url/api/sessions/$id/answer; }
now() { me $url/api/sessions | jq -r --arg id "$id" '.[] | select(.id==$id).state'; }
ask='tools.chat.ask({ question: "Go on?", answers: [{ label: "Yes" }, { label: "No" }] })'
new; say "$(script 'const before = (await tools.bash({ command: "echo x >> once; echo x" })).output.trim(); const said = await '"$ask"'; return [before, said, (await tools.bash({ command: "echo after" })).output.trim()]')"
comes 'log | tail -1' '"text":"for its calls"' "it waits"; soon 5 none; want "$(agents)" 0 "and no program runs meanwhile"; want "$(now)" needs-you "the list says that it needs someone"
kill $server; wait $server 2>/dev/null || true; bin/server $port 2>> "$work/err" & server=$!
up $port; want "$(answer '"Yes"')" 204 "a person answers"; rest
want "$(last)" '["x","Yes","after"]' "and the script goes on"; [ "$(lines < "$work/once")" = 1 ] || { echo "FAIL: what it did before ran again"; exit 1; }
new; say "$(script 'const r = await Promise.all(['"$ask"', tools.wait({ seconds: 3, reason: "for a test" })]); return [r[0], r[1].left]')"
comes 'log | grep -c "The time is up"' 1 "one of two goes on by its time"; comes 'log | tail -1' '"text":"for its calls"' "and the other waits on"; soon 5 none; want "$(agents)" 0 "without a program"
answer '"No"' > /dev/null; rest; want "$(last)" '["No",0]' "both answers"
new; say "$(script "return await $ask")"; comes 'log | tail -1' '"text":"for its calls"' "it waits"; say 'something else'; rest
want "$(last)" "They wrote a message instead" "a message ends the question"; want "$(log | jq -r 'select(.kind=="assistant").blocks[0].text' | tail -1)" "Done: something else" "and the agent reads it"
new; say "$(script $'// @options: {"timeout_ms": 4000}\nreturn await '"$ask")"; comes 'log | tail -1' '"text":"for its calls"' "it waits"; soon 5 none; rest
want "$(last)" "Script timed out" "a time limit holds while nothing runs"; want "$(answer '"Yes"')" 409 "and an answer comes too late"

# Stop.
new; say "$(script "return await $ask")"; comes 'log | tail -1' '"text":"for its calls"' "it waits"
me -X POST $url/api/sessions/$id/stop; want "$(answer '"Yes"')" 409 "Stop ends a script that waits"; want "$(log | tail -1)" stopped "and nothing wakes it"
say "$(script 'await Promise.all([1, 2].map(() => tools.bash({ command: "sleep 57.'$port'" }))); while (true) {}')"; soon 30 runs 57
me -X POST $url/api/sessions/$id/stop; sleep 0.5; if runs 57; then echo "FAIL: Stop left a call running"; exit 1; fi
soon 5 none; want "$(agents)" 0 "and its programs"; want "$(log | tail -1)" stopped "stop is logged"
say "still there?"; rest; want "$(log | tail -2)" "Done: still there?" "the agent goes on after it"

# Subagents: several at once, each answer as data.
new; run 'const r = await Promise.all(["a", "b"].map((name) => tools.subagents__spawn({ name, task: "Say " + name, wait: true }))); return r.map((x) => x.text.trim())'
want "$(last)" '["Done: Say a","Done: Say b"]' "subagents from a script"; want "$(calls | lines)" 2 "a call for each"
run 'const { name } = await tools.subagents.spawn({ name: "c", task: "x", tools: ["read"] }); return name'; sleep 2
want "$(cat "$work/data/sessions/$id/4/request.json" | jq -r '[.tools[].name] | join(" ")')" "read codemode" "one with few tools has scripts, to write to the others"
tell() { me -X POST -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
tell $id.4 "$(script 'return [ALL_TOOLS.map((t) => t.name).join(), await tools.bash({ command: "id" }).catch((e) => e.message)]')"; dir=$work/data/sessions/$id/4 rest
want "$(me $url/api/sessions/$id.4/log/0 | jq -r 'select(.kind=="result" and (.of // "")=="").text')" "there is no tool bash" "and no more than it was given"
run 'const { name } = await tools.subagents.spawn({ name: "d", task: "x", tools: [] }); return name'; sleep 2
want "$(cat "$work/data/sessions/$id/5/request.json" | jq -r '.tools | length')" 0 "one without tools has no scripts either"
echo "scripts: ok"
