#!/usr/bin/env bash
# Runs the built server and agent together. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json OPENROUTER_API_KEY=media-key ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
# Terminals outlive the server, so one that a failure left behind is ended here.
trap 'kill $model $server 2>/dev/null; for f in "$work"/data/plugin-data/terminals/*.json; do pkill -f "keep $(basename "$f" .json).sock" || true; done; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }

want "$(rights "$work/data/token")" 600 "token file is private"
want "$(status $url/)" 401 "no sign-in"
want "$(status -b "roam=wrong" $url/api/sessions)" 401 "wrong sign-in"
want "$(status -b "roam=$token" -H 'Host: evil.example' $url/api/sessions)" 421 "other host name"
want "$(status -b "roam=$token" -X POST -d '{}' $url/api/sessions)" 403 "request from another site"
want "$(status "$url/?token=$token")" 303 "sign-in link"
want "$(status -b "roam=$token" $url/)" 200 "page"
want "$(status -b "roam=$token" $url/api/sessions/..%2f../log/0)" 400 "path in an id"
want "$(status -b "roam=$token" $url/api/sessions/abc/log/0)" 404 "id that is not a number"
want "$(me -X POST -d '{"cwd":"/no/such"}' $url/api/sessions)" "does not exist" "missing folder"

want "$(status $url/api/models)" 401 "models without a sign-in"
want "$(status -b "roam=$token" -X POST -d '{"provider":"groq","key":"x"}' $url/api/ask/keys/save)" 403 "a key from another site"
want "$(status "$url/signed-in?code=x")" 200 "the page people come back to"
up_keys() { [ -e "$work/data/run/keys.sock" ]; }; soon 30 up_keys
want "$(me -X POST -d '{"at":"roam","provider":"anthropic","key":"test-key"}' $url/api/ask/keys/save)" null "a key is saved"
want "$(rights "$work/data/keys.json")" 600 "keys file is private"
want "$(me $url/api/models)" '"key":"saved","models":[{"id":"test"' "a saved key opens its models"
[[ $(me $url/api/models) != *test-key* ]] || { echo "FAIL: a key was sent to the page"; exit 1; }
key=$(me -X POST $url/api/ask/keys/list | jq -r '.[0].thing'); shop=$(me -d '{"at":"roam","name":"With a key"}' $url/api/ask/chats/make-project | jq -r .)
[[ $(me -X POST $url/api/ask/keys/list) != *test-key* ]] || { echo "FAIL: a key was sent to the page with the list"; exit 1; }
want "$(me -X POST -d "{\"at\":\"$shop\",\"provider\":\"openrouter\",\"key\":\"near-key\"}" $url/api/ask/keys/save)" null "a key for one project"
opens() { me -H "X-Roam-At: $1" $url/api/models | jq -r '.[]|select(.id=="openrouter").key'; }; want "$(opens "$shop" | tr -d "\n")$(opens roam)" "savedenvironment" "it holds only there"
want "$(me -d "{\"thing\":\"$key\"}" $url/api/ask/things/delete)$(me -d "{\"thing\":\"$shop\"}" $url/api/ask/things/delete)" '"deleted""deleted"' "keys go as any thing"
secret() { grep -q -- "-key" "$work/data/keys.json" && echo there || echo gone; }; comes secret gone "and the secrets with them"

id=$(me -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
say() { me -X POST -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
log() { me $url/api/sessions/$id/log/0; }
rest() { soon 90 [ ! -e "$work/data/sessions/$id/1/working" ]; } # until the agent is done
say $'Say hi\nRUN {"name":"bash","input":{"command":"echo from-tool"}}'
rest
want "$(log)" from-tool "tool ran"
want "$(log | tail -1)" done "finished"
# A saved key wins over the environment, and a nearer one over that.
save_key() { me -d "{\"at\":\"$1\",\"provider\":\"anthropic\",\"key\":\"$2\"}" $url/api/ask/keys/save > /dev/null; }
save_key roam no; say "with a wrong key"; rest; want "$(log | tail -1)" "bad key" "a saved key is used"
save_key $id test-key; say "with a right one"; rest; want "$(log | tail -2)" "Done: " "a key for the chat itself counts before it"
for one in $(me -X POST $url/api/ask/keys/list | jq -r '.[].thing'); do me -d "{\"thing\":\"$one\"}" $url/api/ask/things/delete > /dev/null; done
want "$(me $url/api/sessions)" '"title":"Say hi"' "title"
want "$(log | head -1)" '"kind":"start","version":1' "a log says its version"
for _ in 1 2; do me -X POST -d '{"text":"only once","key":"k1"}' $url/api/sessions/$id/say; done; rest
want "$(log | jq -c 'select(.key=="k1").by' | tr '\n' ' ')" '{"kind":"person","id":"1","name":"Owner"} ' "who wrote a message"; want "$(log | grep -c '"key":"k1"')" 1 "one that is sent twice counts once"
# Files go to Roam at once and with the message to its chat. The agent gets each in a <mention>: a picture as a picture, and a text from its beginning.
up_mentions() { [ -e "$work/data/run/mentions.sock" ] && [ -e "$work/data/run/files.sock" ]; }; soon 30 up_mentions
python3 -c 'import base64,sys; sys.stdout.buffer.write(base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="))' > "$work/shot.png"; printf 'one\ntwo\n' > "$work/näme b.txt"
upload() { me --data-binary "@$work/$1" "$url/api/uploads/$2"; }
want "$(status -b "roam=$token" -H 'X-Roam: 1' -d x "$url/api/uploads/..%2Fx")" 400 "a name can't leave the folder"; want "$(status -b "roam=$token" -d x "$url/api/uploads/x")$(status -d x "$url/api/uploads/x")" 403401 "a file from another site, and from nobody"
shot=$(upload shot.png shot.png | jq -r .file); notes=$(upload "näme b.txt" "n%C3%A4me%20b.txt" | jq -r .file); want "$notes" "-näme b.txt" "a file keeps its name"
want "$(status -b "roam=$token" "$url/api/uploads/$shot")" 200 "a picture shows before it is sent"
# An iPhone's photo becomes one that models can read, where there is something to do it with.
if command -v sips > /dev/null; then
  python3 -c 'import base64,sys; sys.stdout.buffer.write(base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))' > "$work/dot.png"
  sips -s format heic "$work/dot.png" --out "$work/dot.heic" > /dev/null 2>&1
  want "$(upload dot.heic IMG_1.HEIC)" '"name":"IMG_1.jpg","size":' "a photo of an iPhone"; want "$(upload dot.heic IMG_1.HEIC)" '"picture":true' "is a picture"
  echo hi > "$work/not-one"; want "$(upload not-one not-one.heic)" '"name":"not-one.heic"' "what isn't one stays as it is"
fi
head -c 27000000 /dev/zero > "$work/huge"; want "$(status -b "roam=$token" -H 'X-Roam: 1' -H 'Expect:' --data-binary "@$work/huge" "$url/api/uploads/huge")" 413 "one that is too large"; rm "$work/huge"
send() { me -d "$1" $url/api/sessions/$id/say; }; request() { jq -c '.messages[-1].content' "$work/data/sessions/$id/1/request.json"; }
send "$(jq -nc --arg a "$shot" --arg b "$notes" --arg p "$work" '{text:"",files:[$a,$b]}')"; rest
want "$(log | tail -1)" done "a message can be only files"; want "$(request)" '"text":"<mention n=\"1\" type=\"files__file\" path=\"'"$work/data/sessions/$id/files/$shot"'\" label=\"shot.png\">"},{"type":"image","source"' "the model sees the picture"
want "$(request)" 'label=\"näme b.txt\">\none\ntwo\n\n</mention>"' "and reads the text"
want "$(status -b "roam=$token" "$url/api/sessions/$id/files/$shot")$(status -b "roam=$token" "$url/api/uploads/$shot")$(status "$url/api/sessions/$id/files/$shot")" 200404401 "the chat has it now"
want "$(send '{"text":"x","files":["00-gone.png"]}')$(send '{"text":"x","files":["../../token"]}')" "gone.png isn't there any more. Attach it again." "a file that isn't there"
# What a message names is found by name, and the agent reads it as it could itself.
mkdir -p "$work/src/deep" "$work/node_modules/x"; echo 'let app = 1' > "$work/src/deep/app.ts"; touch "$work/node_modules/x/app.ts"
find_name() { me -H "X-Roam-At: $id" -d "{\"text\":\"$1\"}" $url/api/ask/mentions/search; }
comes 'find_name app.t' '"kind":"files/file","label":"src/deep/app.ts","of":{"path":"'"$work"'/src/deep/app.ts"}' "a file by its name"; [[ $(find_name app.t) != *node_modules* ]] || { echo "FAIL: node_modules is searched"; exit 1; }
want "$(find_name own)" '{"kind":"mentions/person","label":"Owner","of":{"person":"1"},"score":80' "a person by name"
other=$(me -X POST -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
send "$(jq -nc --arg p "$work/src/deep/app.ts" --arg o "$other" '{text:"See @src/deep/app.ts, @Owner, @Other, @src/ and @none.md",mentions:[{kind:"files/file",label:"src/deep/app.ts",of:{path:$p}},{kind:"mentions/person",label:"Owner",of:{person:"1"}},{kind:"mentions/chat",label:"Other",of:{session:$o}},{kind:"mentions/chat",label:"This",of:{session:"'$id'"}},{kind:"files/file",label:"none.md",of:{path:"/none.md"}}]}')"; rest
want "$(request)" 'label=\"src/deep/app.ts\">\nlet app = 1\n\n</mention>"' "a named file"; want "$(request)" '<mention n=\"2\" type=\"mentions__person\" person=\"1\" label=\"Owner\"/>' "a named person"
want "$(request)" 'session=\"'$other'\" label=\"Other\" available=\"false\" reason=\"this chat'"'"'s agents have no role there' "a chat that the agent may not read"; want "$(request)" 'name=\"Say hi\" path=\"All of Roam › Say hi\" label=\"This\">\nThis chat.' "its own"; want "$(request)" 'failed=\"not found on the computer\"' "a file that is gone"
# While the agent works, a message can wait for its end, and be taken back until it is read. A stop gives back what wasn't read.
taken() { status -b "roam=$token" -H 'X-Roam: 1' -d "{\"message\":\"$1\"}" $url/api/sessions/$id/take; }; line_of() { log | grep -n "$1" | tail -1 | cut -d: -f1 | awk '{print $1-1}'; }
say 'RUN {"name":"bash","input":{"command":"sleep 3.'$port'"}}'; soon 30 pgrep -f "^sleep 3.$port"
send '{"text":"after all","later":true}'; send '{"text":"right now"}'; send '{"text":"never mind"}'; want "$(taken "$(line_of 'never mind')")$(taken "$(line_of 'never mind')")" 204409 "taken back once"; rest
want "$(log | jq -r 'select(.kind=="user" or .kind=="assistant") | .text // ([(.blocks//[])[]|.text]|join(""))' | tail -4 | tr '\n' '|')" 'never mind|Done: right now |after all|Done: after all ' "one is read at the next step, and one after the work"
[[ $(request) != *"never mind"* ]] || { echo "FAIL: the agent read what was taken back"; exit 1; }; want "$(taken "$(line_of 'right now')")" 409 "what was read stays"
say 'RUN {"name":"bash","input":{"command":"sleep 33.'$port'"}}'; soon 30 pgrep -f "^sleep 33.$port"; send '{"text":"not read","later":true}'; send '{"text":"nor this"}'; me -X POST $url/api/sessions/$id/stop
want "$(taken "$(line_of 'not read')")$(taken "$(line_of 'nor this')")$(taken "$(line_of 'nor this')")" 204204409 "a stop gives them back, each once"; say "go on"; rest
want "$(log | tail -2)" "Done: go on" "and the next message is answered"; [[ $(jq -c .messages "$work/data/sessions/$id/1/request.json") != *"nor this"* ]] || { echo "FAIL: the agent read what a stop gave back"; exit 1; }
# How it is doing, as lists show it: [state, answered, read].
now() { me $url/api/sessions | jq -c --arg id "$id" '.[] | select(.id==$id) | [.state, .answered > 0, .read == .answered]'; }
want "$(now)" '["",true,false]' "an answer nobody has seen"
me -X POST -d '{"at":9999999999999}' $url/api/sessions/$id/read; want "$(now)" '["",true,false]' "nobody has seen what isn't there"
me -X POST -d "{\"at\":$(jq .answered "$work/data/sessions/$id/1/facts.json")}" $url/api/sessions/$id/read; want "$(now)" '["",true,true]' "it was seen"

me -X POST -d '{"model":"anthropic/test","level":"high"}' $url/api/sessions/$id/model
want "$(log | tail -1)" '"text":"high"' "the choice is in the log"
want "$(me -X POST -d '{}' $url/api/sessions | jq -r .id | xargs -I{} curl -s -b "roam=$token" $url/api/sessions/{}/log/0)" '"text":"high"' "a new session starts with the last choice"

say 'RUN {"name":"modeltools__generate_images","input":{"provider":"openrouter","model":"lab/painter","prompt":"a cat"}}'
rest
want "$(log)" '"cost":0.04' "a picture's price is kept"; want "$(log | jq -r 'select(.images).images[]' | tr '\n' ' ')" "-image.svg" "both pictures are kept"
for name in $(log | jq -r 'select(.images).images[]'); do want "$(me -D - -o /dev/null "$url/api/sessions/$id/images/$name")" "sandbox; default-src 'none'" "a picture that can't run programs"; done
want "$(status "$url/api/sessions/$id/images/$name")" 401 "a picture without a sign-in"
want "$(status -b "roam=$token" "$url/api/sessions/$id/images/..%2Flog.jsonl")$(status -b "roam=$token" "$url/api/sessions/$id/images/request.json")" 404 "a file that is not a picture"

cp "$work/data/sessions/$id/images/$(log | jq -r 'select(.images).images[0]' | head -1)" "$work/cat.dat"
say $'RUN {"name":"modeltools__models","input":{"type":"image","query":"pai"}}\nRUN {"name":"modeltools__classify","input":{"provider":"openrouter","model":"lab/judge","state":{"a":1},"images":["cat.dat"],"questions":{"ok":{"type":"bool","instructions":"Is it?","criteria":{"true":"yes","false":"no"}}}}}\nRUN {"name":"modeltools__generate_images","input":{"provider":"openrouter","model":"lab/painter","prompt":"forbidden"}}\nRUN {"name":"modeltools__classify","input":{"provider":"openrouter","model":"lab/painter","state":{},"questions":{}}}'
rest; media=$(log | jq -c 'select(.kind=="result")' | tail -8)
want "$media" '[{\"provider\":\"openrouter\",\"models\":[{\"model\":\"lab/painter\"' "the agent finds image models"
want "$media" '{\"ok\":{\"type\":\"bool\",\"probability\":0.75}}' "a classifier answers"; want "$media" '"cost":0.001' "and its price is kept"
want "$media" '"text":"that prompt is not allowed","call_id"' "a provider's refusal"; want "$media" '"cost":0.01' "which costs money too"
want "$media" 'openrouter has no classifier model called lab/painter' "a model of the wrong kind"

say 'RUN {"name":"bash","input":{"command":"sleep 77.'$port' & sleep 78.'$port'"}}'
soon 30 pgrep -f "^sleep 78.$port"
pgrep -f "^sleep 7[78].$port" > /dev/null || { echo "FAIL: tool did not start"; exit 1; }
want "$(now)" '["working"' "the list says that it works"
me -X POST $url/api/sessions/$id/stop
sleep 0.5
if pgrep -lf "^sleep 7[78].$port"; then echo "FAIL: Stop left programs running"; pkill -f "^sleep 7[78].$port"; exit 1; fi
want "$(log | tail -1)" stopped "stop is logged"; want "$(now)" '["",' "a stopped one rests"

say 'RUN {"name":"bash","input":{"command":"sleep 4.'$port'; echo survived"}}'
soon 30 pgrep -f "^sleep 4.$port"; kill $server; wait $server 2>/dev/null || true
bin/server $port 2>> "$work/err" & server=$!
up $port
rest
want "$(log)" survived "the agent outlives a server restart"

say 'RUN {"name":"bash","input":{"command":"sleep 79.'$port'"}}'
soon 30 pgrep -f "^sleep 79.$port"; end_session "$(cat "$work/data/sessions/$id/1/pid")"
rest
want "$(log)" '"resumed"' "the server brings back an agent that was cut off"
want "$(log | tail -1)" done "and it finishes"

# An app. The agent makes it and uses it in the same turn, by the methods that the page calls too.
# Without Blood in PATH, as in a background service.
say "RUN {\"name\":\"bash\",\"input\":{\"command\":\"export PATH=/usr/bin:/bin; $PWD/bin/plugin new counter && $PWD/bin/plugin apply counter\"}}
THEN
RUN {\"name\":\"counter__press\",\"input\":{}}"
rest
want "$(log)" '"text":"{\"count\":1}"' "the agent uses what it made, from its next step on"
want "$(me -X POST $url/api/ask/counter/press)" '{"count":2}' "and the person presses the same button"
say 'RUN {"name":"counter__look","input":{}}'; rest
want "$(log | tail -40)" '{\"count\":2}' "the agent sees what the person did"
counter=$work/data/plugins/counter/server/counter.blood
change "$counter" 's/k.count += 1/k.count += 10/'; bin/plugin apply counter 2> /dev/null
want "$(me -X POST $url/api/ask/counter/press)" '{"count":12}' "a new version keeps its data"
change "$counter" 's/k.count += 10/k.count += "x"/'
want "$(bin/plugin apply counter 2>&1 || true)" "old version stays live" "build error"
want "$(me -X POST $url/api/ask/counter/look)" '{"count":12}' "the app after a build error"
# What a person can do and the agent can't is named, and so is a reason.
sed 's/k.count += "x"/k.count += 1/; s/, agents: "participant", tool: "Press[^"]*"//' "$counter" > "$counter.new"; mv "$counter.new" "$counter"
want "$(bin/plugin apply counter 2>&1)" "- press: it has no role in \`agents\` and no words in \`tool\`" "a method that only people have"
change "$counter" 's/, people: "participant"/&, people_only: "a person counts"/'
applied=$(bin/plugin apply counter 2>&1); want "$applied" "tools.counter__look(args: {}): Promise<{ count?: number }>;" "the tools of a new plugin"
[[ $applied != *WARNING* ]] || { echo "FAIL: a warning in spite of a reason: $applied"; exit 1; }
want "$(for f in bin/side/*.about; do jq -r --arg f "$f" '.methods[] | select((.people // "") != "" and (.people_only // "") == "" and ((.agents // "") == "" or (.tool // "") == "")) | "\($f) \(.name)"' "$f"; done)." "." "a built-in plugin keeps something from the agent without a reason"
# Why something can't be asked.
want "$(bin/plugin ask gone look 2>&1 || true)" "there is no plugin named gone" "a plugin that isn't there"
bin/plugin new drawn 2> /dev/null; rm -r "$work/data/plugins/drawn/server"
want "$(bin/plugin ask drawn look 2>&1 || true)" "run: plugin apply drawn" "a plugin that isn't live yet"
want "$(bin/plugin apply drawn 2>&1)" "WARNING: it has a view and no server side" "an app that the agent can't use"
want "$(bin/plugin ask drawn look 2>&1 || true)" "drawn has only a page side" "a plugin without a server side, by command"
want "$(me -X POST $url/api/ask/drawn/look)" "drawn has only a page side" "and from the page"
say $'RUN {"name":"bash","input":{"command":"plugin ask computers trust \'{\\"id\\":\\"1\\"}\'; plugin ask prompt here"}}'; rest
want "$(log | grep '"kind":"result"' | tail -1)" "Agents can't use trust" "an agent asks as itself, also in its shell"; want "$(log | grep '"kind":"result"' | tail -1)" "$id" "and from its chat"
say 'RUN {"name":"drawn__look","input":{}}'; rest
want "$(log)" "there is no tool drawn__look now: drawn has only a page side" "and from the agent"
bin/plugin undo drawn 2> /dev/null

# Plugins. One that is made, used by the page and the agent, and then breaks.
want "$(me $url/api/page)" '{"name":"chat","version":"b' "the built-in plugins are listed"
version=$(me $url/api/page | jq -r '.[] | select(.name=="chat").version')
want "$(me $url/code/chat/$version | head -c 4 | tail -c 3)" asm "a plugin's page code"
want "$(status $url/code/chat/$version)$(status -X POST $url/api/ask/notes/lines)" 401401 "plugins without a sign-in"
cp -R test/notes "$work/data/plugins/"; bin/plugin apply notes 2> /dev/null || { echo "FAIL: the notes do not work"; bin/plugin apply notes; exit 1; }
want "$(me $url/api/page)" '{"name":"notes","version":"1' "the new plugin is in use"
curl -sN -b "roam=$token" $url/api/changes > "$work/changes" & hear=$!
want "$(me --compressed $url/)" '"plugins":[{"name":"' "the page has what it begins with"
pack=$(me $url/ | sed -n 's|.*href="/pack/\([0-9]*\)".*|\1|p'); me --compressed -H 'Accept-Encoding: gzip' $url/pack/$pack > "$work/pack"; want "$(head -1 "$work/pack")" "[\"chat\",$(me $url/code/chat/$version | wc -c | tr -d ' ')]" "all built-in page code in one file"
want "$(status $url/pack/$pack)$(status -b "roam=$token" $url/pack/1)" 401404 "only for who is signed in, and only this one"
want "$(me $url/api/sessions/$id/part/end/0 | head -1)" '"from":' "a part of a log says where it begins"; want "$(me "$url/api/sessions?of=$id" | jq -r length)" 1 "one chat of the list"; want "$(me "$url/api/sessions?of=1" | jq -r length)" 0 "or none"
comes "cat $work/changes" "event: hello" "the stream says at once that it is open"
want "$(me -X POST -d '{"text":"from the page"}' $url/api/ask/notes/add)" done "the page asks its server side"
say 'RUN {"name":"notes__add","input":{"text":"from the agent"}}'
rest
want "$(me -X POST $url/api/ask/notes/lines)" '[{"text":"from the page","done":false},{"text":"from the agent","done":false}]' "the agent has the plugin's tool"
comes "tr '\n' ' ' < $work/changes" 'event: data data: notes' "open pages hear that the data changed"; kill $hear
want "$(me -X POST -d '{"text":""}' $url/api/ask/notes/add)" "the line is empty" "a refusal keeps its reason"
want "$(me -X POST -d '{"line":"x"}' $url/api/ask/notes/add)" 'the input of add doesn'"'"'t fit: `text` is missing' "input of another shape"
want "$(me -X POST $url/api/ask/notes/gone)" "there is no gone" "a method nobody declared"

# A plugin that changes how the agent works, works by itself and asks another plugin.
bin/plugin new guard 2> /dev/null; rm -r "$work/data/plugins/guard/page"
change "$work/data/plugins/notes/server/notes.blood" 's/roam.About { methods/roam.About { version: 1, methods/'; bin/plugin apply notes 2> /dev/null || { echo "FAIL: a version for the others"; exit 1; }
rm "$work/data/plugins/guard/server/guard.blood"; cp test/guard.blood "$work/data/plugins/guard/server/"
bin/plugin apply guard 2> "$work/applied" || { echo "FAIL: the guard"; cat "$work/applied"; exit 1; }
want "$(me -X POST $url/api/ask/guard/notes)" "from the page" "a plugin asks another one"
me -H "X-Roam-At: $id" -X POST $url/api/ask/guard/tell > /dev/null; rest
want "$(log | jq -c 'select(.entry)|[.entry,.data,.by.id]')" '["guard/looked",{"at":7},"guard"]' "a plugin's own entry in a chat"
want "$(cat "$work/data/sessions/$id/1/request.json")" '<sender kind=\"plugin\" plugin=\"guard\" name=\"guard\"/>' "the agent hears who wrote it"; want "$(log | tail -1)" done "and answers"
want "$(me -X POST $url/api/ask/guard/wrong)" "answered something else than it says it does: it must be an integer" "an answer of another shape"
want "$(status -b "roam=$token" -H 'X-Roam: 1' -X POST $url/api/ask/guard/for_plugins)" 403 "a method for plugins only"
want "$(status -b "roam=$token" -H 'X-Roam: 1' -X POST $url/api/ask/guard/prompt)" 400 "a person can't ask a hook"
want "$(bin/plugin ask notes lines)$(bin/plugin ask notes add '{"text":""}' 2>&1 || true)" '}]the line is empty' "a plugin is asked from the command line"
news() { me -X POST $url/api/ask/guard/news; }
comes news 'followed {"name":"notes@1/lines","value":[{"text":"from the page"' "a followed value comes at the start"
me -X POST -d '{"text":"from the page"}' $url/api/ask/notes/tick > /dev/null; me -X POST $url/api/ask/guard/ring > /dev/null
comes news 'followed {"name":"notes@1/lines","value":[{"text":"from the page","done":true}' "and again when it changes"
comes news 'heard {"name":"guard/rang","value":3}' "events come"; sleep 0.5
want "$(news | grep -c followed)" 2 "but not when it is the same"
want "$(news | grep heard | tr '\n' ' ')" 'heard {"name":"guard/rang","value":1} heard {"name":"guard/rang","value":2} heard {"name":"guard/rang","value":3} ' "events come once and in order"
want "$(me -X POST -d "{\"text\":\"for you\"}" $url/api/ask/guard/as_you)" done "a plugin asks in the name of a person"
me -X POST -d '{"text":"from the page"}' $url/api/ask/notes/tick > /dev/null
ticks=$(me -X POST $url/api/ask/guard/ticks); more() { [ "$(me -X POST $url/api/ask/guard/ticks)" -gt "$ticks" ]; }
soon 20 more; more || { echo "FAIL: nothing works in the background"; exit 1; }
say $'RUN {"name":"bash","input":{"command":"echo forbidden"}}\nRUN {"name":"bash","input":{"command":"echo replaced"}}'
rest
results() { log | jq -c 'select(.kind=="result" and (.of // "")=="")' | tail -2; }
want "$(results)" "the guard says no, seen" "a hook refuses a call"
want "$(results)" "by the guard, seen" "hooks change a call and its answer"
want "$(cat "$work/data/sessions/$id/1/request.json")" "It is tick" "a hook adds to the instructions"

say TOOLONG; rest
want "$(log | grep '"kind":"summary"')" "the guard's summary, with true" "a hook sums up a long conversation"
want "$(log | tail -1)" done "and the agent goes on"

# An agent that waits, helpers in sessions of their own, and a tool that needs a yes.
bin/plugin new helper 2> /dev/null; rm -r "$work/data/plugins/helper/page"
rm "$work/data/plugins/helper/server/helper.blood"; cp test/helper.blood "$work/data/plugins/helper/server/"
bin/plugin apply helper 2> "$work/applied" || { echo "FAIL: the helper"; cat "$work/applied"; exit 1; }
helpers() { me $url/api/sessions | jq -r --arg id "$id" '.[] | select(.id==$id).others[] | select(.parent==$id+".1").id'; }
running() { { pgrep -f "bin/agent $work/data/sessions" || true; } | lines; }
none() { [ "$(running)" = 0 ]; }
say 'RUN {"name":"wait","input":{"seconds":10,"reason":"for a test"}}'
comes 'log | tail -1' '"waiting"' "the agent waits"; soon 5 none; want "$(running)" 0 "and no program runs meanwhile"
kill $server; wait $server 2>/dev/null || true; bin/server $port 2>> "$work/err" & server=$!
comes log "The time is up" "a wait outlives a restart"; rest; want "$(log | tail -1)" done "and then the agent goes on"
say $'RUN {"name":"helper__do","input":{"task":"RUN {\\"name\\":\\"bash\\",\\"input\\":{\\"command\\":\\"sleep 2; echo first\\"}}"}}\nRUN {"name":"helper__do","input":{"task":"second"}}'
both() { [ "$(helpers | lines)" = 2 ]; }; soon 30 both; say 'a word meanwhile'
rest
want "$(helpers | lines)" 2 "each call has one helper, in the same session"
want "$(me $url/api/sessions/$id.3/log/0 | tail -1)$(status -b "roam=$token" $url/api/sessions/$id.9/log/0)" "}404" "each has a log of its own"
want "$(results)" "Done: second" "a helper's answer"; want "$(results)" "'text': 'first, seen'" "and the other's, which ran at the same time"
want "$(log | tail -1)" done "the agent goes on after its helpers"
comes 'me -X POST $url/api/ask/helper/ended' '"how":"done","text":"Done: second' "plugins hear that a session is done"
say 'RUN {"name":"helper__do","input":{"task":"RUN {\"name\":\"bash\",\"input\":{\"command\":\"sleep 81.'$port'\"}}"}}'
soon 30 pgrep -f "^sleep 81.$port"; pgrep -f "^sleep 81.$port" > /dev/null || { echo "FAIL: the helper did not start"; exit 1; }
me -X POST $url/api/sessions/$id/stop; sleep 0.5
pgrep -f "^sleep 81.$port" > /dev/null || { echo "FAIL: Stop in the chat reached a helper"; exit 1; }
me -X POST $url/api/sessions/$id.4/stop; sleep 0.5
if pgrep -f "^sleep 81.$port"; then echo "FAIL: Stop left a helper running"; exit 1; fi
want "$(log | tail -1)" stopped "nothing wakes a stopped agent"
say 'RUN {"name":"helper__later","input":{"task":"third"}}'
comes log '"by":{"kind":"subagent","id":"'$id'.5","name":"third"}' "a helper that nobody waits for reports in a message"; rest
comes 'cat "$work/data/sessions/$id/1/request.json"' '<sender kind=\"subagent\" conversation=\"'$id'.5\" name=\"third\"/>' "which the agent reads"; comes 'log | tail -1' done "and answers"
decide() { me -X POST -d "$1" $url/api/ask/helper/decide; }
say 'RUN {"name":"bash","input":{"command":"echo careful"}}'
comes 'log | tail -1' '"text":"for a yes"' "a hook lets a tool wait"; want "$(now)" '["needs-you"' "the list says that it needs someone"
pkill -KILL -f "serve $work/data/run/helper.sock"
comes "me -d '\"$id\"' $url/api/ask/helper/now" '"how"' "the plugin starts again"; sleep 1
want "$(log | tail -1)" '"text":"for a yes"' "and it waits on while the plugin starts again"
me -X POST $url/api/sessions/$id/stop
for yes in true false; do
  say 'RUN {"name":"bash","input":{"command":"echo careful"}}'; comes 'log | tail -1' '"text":"for a yes"' "it waits"; decide $yes > /dev/null; rest
  want "$(results | tail -1)" "$([ $yes = true ] && echo '"text":"careful, seen"' || echo 'the person said no, seen')" "the answer $yes counts"
done
# The same for a call of a script: it is held back by itself, and its script waits for it. The guard changes the words, so the script gets those and no data.
for yes in true false; do
  say 'RUN {"name":"codemode","input":{"code":"const got = await tools.bash({ command: \"echo care\" + \"ful\" }); return got.output ?? got"}}'; comes 'log | tail -1' '"text":"for its calls"' "a script waits"; soon 5 none; want "$(running)" 0 "without a program"
  want "$(log | jq -c 'select(.kind=="waiting" and .of) | [.tool, .text]' | tail -1)" '["bash","for a yes"]' "for a hook of its call"; decide $yes > /dev/null; rest
  want "$(results | tail -1)" "$([ $yes = true ] && echo 'Output:\ncareful, seen, seen' || echo 'Error: the person said no')" "the answer $yes counts for it"
done
want "$(decide true)" "nobody waits for that" "an answer that comes too late"
# The same with a question, which the page answers by itself.
press() { me -w ' %{http_code}' -X POST -d "{\"call\":\"$(log | jq -r 'select(.kind=="waiting").call_id' | tail -1)\",\"value\":$1}" $url/api/sessions/$id/answer; }
say 'RUN {"name":"bash","input":{"command":"echo ask first"}}'
comes 'log | tail -1' '"ask":{"question":"Run it?"' "a hook asks with answers to press"; want "$(now)" '["needs-you"' "and the list says so"
want "$(press '"maybe"')" "isn't one of the answers. 409" "an answer it doesn't have"
want "$(press true)" 204 "a press"; want "$(press false)" "answered already, or nobody waits for it any more. 409" "only the first one counts"; rest
want "$(log | jq -c 'select(.kind=="signal")|[.text,.by.id]' | tail -1)" '["true","1"]' "who answered is written down"; want "$(results | tail -1)" '"text":"ask first, seen"' "and the tool runs"
soon 5 none; want "$(running)" 0 "no agent is left"

# A plugin with tables and jobs. What it was doing goes on after a crash, and is kept once.
mkdir -p "$work/data/plugins/ledger/server"; cp test/ledger/* "$work/data/plugins/ledger/server/"
bin/plugin apply ledger 2> "$work/applied" || { echo "FAIL: the ledger"; cat "$work/applied"; exit 1; }
ledger() { bin/plugin ask ledger "$@" 2>&1 || true; }
ledger add '"coffee"' > /dev/null; ledger add '"tea"' > /dev/null
want "$(ledger find cof)$(ledger count)" '"cents":1}]2' "a row is found in a table"
want "$(ledger names)" '[{"from":"ledger","value":"itself","version":0}]' "what plugins add to a place"
job=$(ledger import '{"count":3}'); want "$(ledger import '{"count":3}')" "$job" "a job with the same key starts once"
all() { echo "$(ledger jobs)$(ledger count)$(ledger done)"; }
comes 'ledger jobs' '"phase":"running","args":{"count":3},"state":' "a job shows how far it is"
pkill -KILL -f "serve $work/data/run/ledger.sock"
comes all "[]5ok" "a safe job goes on after a crash"
ledger once '{"count":3}' > /dev/null; comes 'ledger jobs' '"phase":"running"' "it runs"; pkill -KILL -f "serve $work/data/run/ledger.sock"
comes all "[]5ok,cut off" "a job that isn't safe does not run twice"
job=$(ledger import '{"count":3}'); comes 'ledger jobs' '"phase":"running"' "it runs"; ledger stop "$job" > /dev/null
comes all "[]5ok,cut off,stopped" "a job stops when asked"

# Other chats: what a person can do with them, the agent can do where it has a role.
chat='RUN {"name":"chats__make","input":{"at":"roam","text":"Say made","title":"Made by the agent"}}'
say "$chat"; rest; want "$(results)" "need the role editor in all of Roam for that. If it is this chat or a place around it, ask a person for it with things__ask_admin" "a chat's agent has no role outside of it"
me -X POST -d "{\"at\":\"roam\",\"who\":\"agent/$id\",\"role\":\"editor\"}" $url/api/people/role > /dev/null
say "$chat"; rest; made=$(results | tail -1 | grep -oE '[0-9]{13}' | head -1)
want "$(me $url/api/sessions)" "\"id\":\"$made\",\"title\":\"Made by the agent\"" "the agent makes a chat"
soon 30 [ ! -e "$work/data/sessions/$made/1/working" ]
say "RUN {\"name\":\"chats__read\",\"input\":{\"at\":\"$made\"}}
RUN {\"name\":\"chats__send\",\"input\":{\"at\":\"$made\",\"text\":\"RUN {\\\"name\\\":\\\"bash\\\",\\\"input\\\":{\\\"command\\\":\\\"sleep 83.$port\\\"}}\"}}"; rest
want "$(results)" 'Done: Say made' "reads its answer"
want "$(me $url/api/sessions/$made/log/0)" "\"by\":{\"kind\":\"agent\",\"id\":\"$id\"" "writes to it under its own name"
soon 30 pgrep -f "^sleep 83.$port" > /dev/null
say "RUN {\"name\":\"chats__stop\",\"input\":{\"at\":\"$made\"}}"; rest
want "$(me $url/api/sessions/$made/log/0 | tail -1)" stopped "and stops it"
if pgrep -f "^sleep 83.$port"; then echo "FAIL: the agent's stop left a program running"; exit 1; fi
say 'RUN {"name":"chats__choose","input":{"level":"medium"}}
THEN
RUN {"name":"chats__choose","input":{"model":"anthropic/none"}}'; rest
want "$(log | grep '"kind":"model"' | tail -1)" '"text":"medium"' "the agent chooses how much it thinks"
want "$(results | tail -1)" "There is no chat model called anthropic/none" "a model that isn't there"
# What a chat's menu does, for a person and for the agent. This chat's agent has the role editor in all of Roam since then.
pin() { me -X POST -d "$1" $url/api/ask/chats/pin; }
menu() { me -X POST -d "$2" $url/api/ask/things/$1; }
field() { me $url/api/sessions | jq -c --arg id "$made" ".[] | select(.id==\$id) | $1"; }
menu rename "{\"thing\":\"$made\",\"name\":\" Two  names \"}" > /dev/null; want "$(field .title)" '"Two names"' "a person renames a chat"
want "$(menu rename "{\"thing\":\"$made\",\"name\":\" \"}")" "1 to 200" "a name with nothing in it"
pin "{\"at\":\"$made\",\"on\":true}" > /dev/null; want "$(field .pinned)" true "and pins it"
place=$(me -X POST -d '{"at":"roam","name":"Shop"}' $url/api/ask/chats/make-project | jq -r .)
menu move "{\"thing\":\"$made\",\"to\":\"$place\"}" > /dev/null; want "$(field .at)" "\"$place\"" "and moves it to a project"
say "RUN {\"name\":\"chats__make_project\",\"input\":{\"name\":\"Back room\",\"at\":\"$place\"}}"; rest; want "$(me -d "{\"at\":\"$place\"}" $url/api/ask/things/list)" '"name":"Back room"' "an agent that may makes a project in a project"
want "$(menu move "{\"thing\":\"$made\",\"to\":\"99\"}")" "no such place" "a project that isn't there"
me -X POST -d '{"text":"RUN {\"name\":\"bash\",\"input\":{\"command\":\"sleep 84\"}}"}' $url/api/sessions/$made/say; soon 30 pgrep -f '^sleep 84'
want "$(me $url/api/sessions/$made/doing)" '"Running sleep 84"' "a line says what an agent is at"
menu archive "{\"thing\":\"$made\"}" > /dev/null; want "$(field '.archived > 0')" true "and archives it"
if pgrep -f '^sleep 84'; then echo "FAIL: an archived chat goes on working"; exit 1; fi
want "$(me -X POST -d '{"text":"x"}' $url/api/sessions/$made/say)" "Restore it first" "nobody writes in the archive"
say "RUN {\"name\":\"chats__send\",\"input\":{\"at\":\"$made\",\"text\":\"x\"}}
THEN
RUN {\"name\":\"things__rename\",\"input\":{\"thing\":\"$made\",\"name\":\"By the agent\"}}"; rest
want "$(results)" "has to be restored first" "an agent doesn't either"; want "$(field .title)" '"By the agent"' "but it renames a chat"
say "RUN {\"name\":\"things__delete\",\"input\":{\"thing\":\"$id\"}}"; rest
want "$(results | tail -1)" "can't delete its own chat" "an agent and its own chat"
menu restore "{\"thing\":\"$made\"}" > /dev/null; comes "me $url/api/sessions/$made/log/0" "cut off" "a chat goes on where it was once it is back"
say "RUN {\"name\":\"things__delete\",\"input\":{\"thing\":\"$made\"}}"; rest
want "$(results | tail -1)" deleted "an agent that may deletes a chat"; want "$(field .id)" "" "and it is gone"
[ ! -e "$work/data/sessions/$made" ] || { echo "FAIL: a deleted chat left its files"; exit 1; }
new=$(me -X POST -d '{"text":"Say begun","cwd":"'"$work"'"}' $url/api/sessions | jq -r .id); comes "me $url/api/sessions/$new/log/0" "Done: Say begun" "a chat begins with its first message"
want "$(me $url/api/sessions)" '"title":"Say begun"' "which names it"
me -X POST -d '{"model":"anthropic/test","level":"low"}' $url/api/choice; want "$(me $url/api/choice)" '"level":"low"' "what the next chat starts with"

# Its server side is one program that stays up.
notes=$work/data/plugins/notes/server/notes.blood
# One more method, which makes another version of what it promises.
sed 's/version: 1/version: 2/; s/methods: \[/&\n        roam.Method { name: "slow", people: "viewer" }/' "$notes" > "$work/notes"
pid() { pgrep -f "$work/data/builds/notes/[0-9]*.server serve"; }
one=$(pid); me -X POST $url/api/ask/notes/lines > /dev/null
want "$(pid)" "$one" "the same program answers again"
kill -9 "$one"; soon 5 gone "$one"
want "$(me -X POST $url/api/ask/notes/lines)" "notes is not running" "why a crashed plugin doesn't answer"
comes 'me -X POST $url/api/ask/notes/lines' "from the page" "a crashed plugin starts again with its data"
# New code comes in while the old code still answers a call.
sed 's/if c.method == "lines" {/if c.method == "slow" { std.sys.Clock.sleep(std.time.seconds(4)); return "\\"old code\\"" }\n        &/; s/^layer Notes: host.Plugin needs { /&std.sys.Clock, /' "$work/notes" > "$notes"
bin/plugin apply notes 2> /dev/null || { echo "FAIL: the slow version"; bin/plugin apply notes; exit 1; }
sed 's/if c.method == "lines" {/if c.method == "slow" { return "\\"new code\\"" }\n        &/' "$work/notes" > "$notes"
bin/plugin apply notes 2> "$work/applied" & applying=$!
sleep 0.5
me -X POST $url/api/ask/notes/slow > "$work/old" & old=$!
wait $applying $old
want "$(cat "$work/old")" "old code" "a call that runs during a swap finishes on the old code"
want "$(me -X POST $url/api/ask/notes/slow)" "new code" "calls after a swap get the new code"
comes 'pid | lines' 1 "the old program is gone"
# Code that builds but falls over gives way.
sed 's/fn work() -> Option<i64> { .None }/fn work() -> Option<i64> {\n        let none: Vec<i64> = []\n        .Some(none[lines.with { mut all => all.len() }])\n    }/' "$work/notes" > "$notes"
want "$(bin/plugin apply notes 2>&1 || true)" "stopped right after it started" "a server side that stops at once"
want "$(me -X POST $url/api/ask/notes/slow)" "new code" "the version before it runs again"
sed 's/host.run(about()) {\(.*\)}? }/\1 }/' "$work/notes" > "$notes"
want "$(bin/plugin apply notes 2>&1 || true)" "doesn't say what it adds" "a server side that can't say what it adds"
want "$(me -X POST $url/api/ask/notes/lines)" "from the page" "the version before it is still in use"
want "$(bin/plugin edit chat 2>&1)" "$work/data/plugins/chat" "a copy of a built-in plugin"
bin/plugin apply chat 2> /dev/null
version=$(me $url/api/page | jq -r '.[] | select(.name=="chat").version')
want "$version" 1 "the copy is used instead"
want "$(me $url/api/page/built-in)" '{"name":"chat","version":"b' "the safe page has the built-in one"
me -X POST -d "{\"plugin\":\"chat\",\"version\":\"$version\",\"error\":\"boom\"}" $url/api/broke
want "$(me $url/api/page)" '{"name":"chat","version":"b' "one that broke on the page gives way"

# What is next to the chat: files, changes in Git, and terminals.
ask() { me -H "X-Roam-At: $id" -X POST -d "$2" $url/api/ask/$1; }
repo=$work/repo; mkdir "$repo"; echo one > "$repo/a file.txt"
want "$(ask files/list "\"$repo/\"")" '"name":"a file.txt","dir":false' "a folder's files"
want "$(ask changes/stack "\"$repo\"")" "not in a Git repository" "a folder without Git"
git -C "$repo" init -qb main; git -C "$repo" add -A; git -C "$repo" -c user.name=a -c user.email=a@b.c commit -qm First; echo two >> "$repo/a file.txt"
want "$(ask changes/stack "\"$repo\"")" '"dirty":1,"commits":[{' "a changed file and a commit"
want "$(ask changes/diff "\"work$repo\"")" '+two' "what isn't committed"
want "$(ask changes/diff "\"--output=x$repo\"")" "not a commit" "an option in place of a commit"
window=$(ask terminals/start "{\"cwd\":\"$repo\"}" | jq -r .id)
screen() { ask terminals/screen "\"$window\""; }; prompted() { screen | grep -qE '"t":"[^" ]'; }; soon 30 prompted
ask terminals/keys "{\"id\":\"$window\",\"keys\":[{\"text\":\"echo \$((6*7))\"},{\"key\":\"Enter\"}],\"cols\":70,\"rows\":20}" > /dev/null
comes screen '"t":"42"' "a terminal runs what is typed"
want "$(ask terminals/screen '"../../token"')" "closed" "a path in place of a terminal"
say 'RUN {"name":"terminals__send","input":{"window":1,"keys":["cat","Enter"],"pattern":"cat"}}'
rest; want "$(results | tail -1)" "42" "the agent reads what it didn't yet"
kill -9 $server; ended() { [ -z "$(pid)" ]; }; soon 5 ended
[ -z "$(pid)" ] || { echo "FAIL: a plugin's program outlived the server"; exit 1; }
bin/server $port 2> "$work/err" & server=$!
up $port
comes screen '"t":"42"' "a terminal outlives the server"
comes 'ask terminals/job "{\"id\":\"$window\"}"' cat "and so does what runs in it"
ask terminals/end "{\"id\":\"$window\"}" > /dev/null
want "$(ask terminals/windows "\"$id\"")" "[]" "a closed terminal is gone"
[ -z "$(ps -eo args | grep "[k]eep $window")" ] || { echo "FAIL: a closed terminal still runs"; exit 1; }
echo "server: ok"
