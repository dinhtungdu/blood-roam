#!/usr/bin/env bash
# Tries what is done with plugins: the list, on and off, a copy, what an apply changes, and plugins from Git and from a folder with their updates.
# Then the tools of agents and what new chats start with, in places. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(cd "$(mktemp -d)" && pwd -P)
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port; up $port
today=$(sed -n "s/^pub const VERSION: u64 = //p" roam/contract.blood)
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
wants_not() { [[ $1 != *"$2"* ]] || { echo "FAIL ($3): did not want $2 in: $1"; exit 1; }; }
ask() { local name=$1; shift; bin/plugin ask control "$name" "$@" 2>&1 || true; }
page() { curl -s -w ' %{http_code}' -b "roam=$(cat "$work/data/token")" -H 'X-Roam: 1' -d "${2-null}" http://127.0.0.1:$port/api/ask/$1; }
pages() { curl -s -b "roam=$(cat "$work/data/token")" "http://127.0.0.1:$port/api/page$1" | jq -c '[.[].name]'; }
of() { ask list | jq -c ".plugins[] | select(.name == \"$1\")$2"; }
soon 60 test -S "$work/data/run/control.sock"

# ---- The list, and on and off
want "$(ask list | jq -c '[.plugins[] | select(.title == "" or .about == "")]')" '[]' "every plugin says what it is for"
for d in plugins/*/; do [ -s "$d/README.md" ] || { echo "FAIL: $d has no README.md"; exit 1; }; done
want "$(ask look '{"name":"home"}' | jq -r .readme)" "Home has the message box" "a plugin's README, without its heading"
want "$(of sidebar '')" '"needs":["chats"]' "what one needs"; want "$(of chats .needed_by)" 'sidebar' "and what needs it"
want "$(ask switch '{"names":["frame"],"on":false}')" "it draws the page" "one that can't be off"
want "$(ask switch '{"names":["chats"],"on":false}')" "sidebar can't work without chats" "one that others need"
want "$(ask switch '{"names":["inbox"],"on":false}')" "inbox is off" "off"
want "$(of inbox .state)" '"off"' "and the list says so"; wants_not "$(pages '')" '"inbox"' "its page side is gone"
want "$(pages /built-in)" '"inbox"' "but not on the safe page"
gone_down() { [ ! -S "$work/data/run/$1.sock" ]; }
soon 20 gone_down inbox; want "$(bin/plugin ask inbox list 2>&1 || true)" "inbox is turned off" "whoever asks it reads why"
want "$(bin/plugin list)" "inbox  off" "the command says the same"; want "$(bin/plugin on inbox 2>&1)" "inbox is on" "and turns it on"
comes 'of inbox .state' '"live"' "it runs again"
want "$(ask switch '{"names":["chats","sidebar"],"on":false}')" "are off" "both by name"
want "$(ask switch '{"names":["sidebar"],"on":true}')" "sidebar can't work without chats" "one that needs another that is off"
want "$(ask switch '{"names":["sidebar","chats"],"on":true}')" "are on" "both back"

# ---- A copy to change
want "$(ask edit '{"name":"models"}')" "/plugins/models" "a copy"; want "$(of models .own,.uses_own)" "$(printf 'true\nfalse')" "it isn't live yet"
echo "// mine" >> "$work/data/plugins/models/page/models.blood"
want "$(ask apply '{"name":"models"}')" "models is live" "it is built"; want "$(of models .uses_own,.changed)" "$(printf 'true\nfalse')" "and live"
printf '// one\n// two\n' >> "$work/data/plugins/models/page/models.blood"
want "$(of models .changed)" true "its source changed"
want "$(ask look '{"name":"models"}' | jq -c .changes.files)" '[{"file":"page/models.blood","what":"changed","added":2,"removed":0}]' "and an apply says what it would change"
want "$(bin/plugin changes models)" "+// two" "with the lines"
echo "broken" >> "$work/data/plugins/models/page/models.blood"
want "$(ask apply '{"name":"models"}')" "the old version stays live" "one that doesn't build"; want "$(of models .state)" '"live"' "changes nothing"
want "$(ask undo '{"name":"models"}')" "no longer in use" "undo"; want "$(of models .uses_own)" false "Roam's is back"

# ---- Only for the owner, whatever role someone has
url=http://127.0.0.1:$port
me() { curl -s -b "roam=$(cat "$work/data/token")" -H 'X-Roam: 1' "$@"; }
both=$(me -d '{"at":"roam","role":"admin"}' $url/api/people/invite | jq -r .path); both=${both#*#}
curl -s -c "$work/ann" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Ann\"}" $url/api/join
ann() { curl -s -b "$work/ann" -H 'X-Roam: 1' -d "${2-null}" $url/api/ask/$1; }
want "$(ann things/people)" '"Ann"' "Ann is admin of all of Roam"
for try in "list null" 'switch {"names":["inbox"],"on":false}' 'look-up {"source":"/tmp"}' 'begin {"what":"apply","name":"models"}'; do want "$(ann control/${try%% *} "${try#* }")" "Only the owner of this computer" "Ann and ${try%% *}"; done
want "$(ann control/tools '{"at":"roam"}' | jq -c .may)" true "but she says which tools agents have"

# ---- Plugins from Git. Two in one repository, the second needs the first.
repo=$work/repo; mkdir -p "$repo/plugins"
own() { # own FOLDER NAME makes a plugin there as `plugin new` would
  mkdir -p "$1"; cp -R starter/ "$1/"; local code=${2//-/_}
  for part in page server; do mv "$1/$part/starter.blood" "$1/$part/$2.blood"; change "$1/$part/$2.blood" "s/^namespace starter/namespace $code/; s/starter/$2/g; s/Starter/$3/g"; change "$1/$part/package.blood" "s/starter/$code/g"; done
  echo "{\"name\":\"$2\",\"title\":\"$3\",\"about\":\"$4\",\"version\":\"1.0\",\"needs\":[${5-}]}" > "$1/plugin.json"; echo "$today" > "$1/roam"
  printf "# $3\n\nReads the time.\n" > "$1/README.md"
}
own "$repo/plugins/clock" ann.clock "Clock" "Shows the time."; own "$repo/plugins/alarm" ann.alarm "Alarm" "Rings." '"ann.clock"'; rm -r "$repo/plugins/alarm/page"
ln -s "$work/data/token" "$repo/plugins/clock/secret"
g() { git -C "$repo" -c user.name=Ann -c user.email=ann@example.com "$@"; }
g init -q -b main; g add -A; g commit -qm "The first version"
want "$(ask look-up '{"source":"npm:clock"}')" "never come from npm" "npm"
want "$(ask look-up "{\"source\":\"file://$work/nowhere\"}")" "can't be fetched" "an address with nothing there"
found=$(ask look-up "{\"source\":\"file://$repo\"}")
want "$(jq -c '[.author,(.plugins[]|[.name,.title,.version,.server,.page,.problem])]' <<< "$found")" '["Ann",["ann.alarm","Alarm","1.0",true,false,""],["ann.clock","Clock","1.0",true,true,""]]' "what is in a repository"
ticket=$(jq -r .ticket <<< "$found")
[ ! -L "$work/data/plugin-data/control/staged/$ticket/plugins/clock/secret" ] || { echo "FAIL: a link in a repository shows a file from elsewhere"; exit 1; }
want "$(of ann.clock '')x" "x" "nothing is there before a yes"
begun() { ask begin "$1" > /dev/null; comes "ask list | jq -c '[(.doing|length),.last.ok,.last.text]'" "[0,$2" "$3"; }
begun "{\"what\":\"install\",\"name\":\"$ticket\"}" true "the page installs them"
want "$(ask list | jq -r .last.text)" "ann.clock, ann.alarm are live" "in the order they need"
want "$(bin/plugin ask ann.clock press)" '"count":1' "it runs"; want "$(pages '')" '"ann.clock"' "and its page is there"
want "$(ask list | jq -c '.sources[0]|[.plugins,.newer]')" '[["ann.alarm","ann.clock"],""]' "where they are from"
want "$(ask look-up "{\"source\":\"file://$repo\"}")" "here already" "the same again"
want "$(ask look '{"name":"ann.clock"}' | jq -c '[.source.label,.readme]')" "[\"$repo\",\"Reads the time.\"]" "a plugin of others says where it is from"
id=$(ask list | jq -r '.sources[0].id')

# An update: seen first, then built. What was changed here is put aside.
change "$repo/plugins/clock/server/ann.clock.blood" 's/k.count += 1/k.count += 10/'; g commit -qam "Count by ten"
want "$(ask check | jq -r '.[0].newer')" "$(g rev-parse HEAD)" "there is something newer"
echo "// mine" >> "$work/data/plugins/ann.clock/page/ann.clock.blood"
want "$(ask look-at-update "{\"name\":\"$id\"}" | jq -c '[.news,.files,.edited]')" '[["Count by ten"],["plugins/clock/server/ann.clock.blood"],["plugins/clock/page/ann.clock.blood"]]' "what it is"
ask begin "{\"what\":\"update\",\"name\":\"$id\",\"commit\":\"$(g rev-parse HEAD~1)\"}" > /dev/null; comes "ask list | jq -c '[(.doing|length),.last.text]'" "has changed again since you saw" "an update to something else than what was seen"
seen() { ask look-at-update "{\"name\":\"$id\"}" | jq -r .commit; }
begun "{\"what\":\"update\",\"name\":\"$id\",\"commit\":\"$(seen)\"}" true "the update"; want "$(bin/plugin ask ann.clock press)" '"count":11' "it is live, with what was kept"
want "$(git -C "$work/data/plugin-data/control/sources/$id" stash list)" "Before the update" "and the change is put aside"
# One that doesn't build changes nothing, also not for the plugin that was built before it.
change "$repo/plugins/clock/server/ann.clock.blood" 's/k.count += 10/k.count += 100/'; echo "broken" >> "$repo/plugins/alarm/server/ann.alarm.blood"; g commit -qam "Two at once"
begun "{\"what\":\"update\",\"name\":\"$id\",\"commit\":\"$(seen)\"}" false "an update that doesn't build"; want "$(bin/plugin ask ann.clock press)" '"count":21' "the one before it runs"
want "$(ask list | jq -c '[.plugins[]|select(.name|startswith("ann."))|[.state,.changed]]')" '[["live",false],["live",false]]' "both are as before"
# Something with a name that is taken, or a need that isn't here.
own "$work/other" inbox "Mine" "x"; want "$(ask look-up "{\"source\":\"$work/other\"}" | jq -r '.plugins[0].problem')" "Roam has a plugin named inbox itself" "a name that Roam has"
own "$work/other" ben.bell "Bell" "x" '"ben.tower"'; rm "$work/other/"*/inbox.blood; want "$(ask look-up "{\"source\":\"$work/other\"}" | jq -r '.plugins[0].problem')" "needs the plugin ben.tower" "a need that isn't here"
want "$(ask remove "{\"name\":\"$id\"}")" "are gone" "taken away"; want "$(ask list | jq -c '[.sources,[.plugins[]|select(.name|startswith("ann."))]]')" '[[],[]]' "all of it"
[ -s "$work/data/plugin-data/ann.clock/kept.json" ] || { echo "FAIL: what it kept is gone"; exit 1; }

# ---- A folder, which stays the person's. One that was made for the first version of Roam's libraries is built with those.
rm -rf "$work/other"; mkdir "$work/old"; tar -xzf libraries/1.tgz -C "$work/old"
own "$work/other" ben.bell "Bell" "Rings."; echo 1 > "$work/other/roam"
ticket=$(ask look-up "{\"source\":\"$work/other/\"}" | jq -r .ticket)
begun "{\"what\":\"install\",\"name\":\"$ticket\"}" true "a plugin from a folder"; want "$(jq -r .roam "$work/data/run/ben.bell.sock.about")" 1 "built with the libraries it was made with"
want "$(of ben.bell .libraries)" 1 "the list says with which"
change "$work/other/server/ben.bell.blood" 's/k.count += 1/k.count += 5/'; want "$(of ben.bell .changed)" true "a change in the folder"
want "$(ask update-libraries '{"name":"ben.bell"}')" "ben.bell is live" "built with today's libraries"; want "$(jq -r .roam "$work/data/run/ben.bell.sock.about")" "$today" "and those are in it"
want "$(bin/plugin ask ben.bell press)" '"count":5' "with the change"
want "$(ask remove "{\"name\":\"$(ask list | jq -r '.sources[0].id')\"}")" "is gone" "taken away"; [ -s "$work/other/plugin.json" ] || { echo "FAIL: the folder of the person is gone"; exit 1; }

# ---- For agents: the same tools, and the owner is asked before anything of others is built.
project=$(me -d '{"name":"Shop","at":"roam"}' $url/api/ask/chats/make-project | jq -r .)
chat=$(me -d "{\"cwd\":\"$work\",\"at\":\"$project\"}" $url/api/sessions | jq -r .id)
say() { me -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
results() { me $url/api/sessions/$1/log/0 | jq -r 'select(.kind=="result").text'; }
run() { say "$1" "RUN $(jq -nc --arg name "$2" --argjson input "$3" '{$name,$input}')"; }
asked() { me $url/api/requests | jq -r '.[].ask|"\(.question)\n\(.about)"'; }
give() { local r=$(me $url/api/requests | jq -c '.[0]'); me -d "$(jq -c "{call,value:$1}" <<< "$r")" $url/api/sessions/$(jq -r .conversation <<< "$r")/answer; }
rested() { [ ! -e "$work/data/sessions/$1/1/working" ]; }
run $chat control__switch '{"names":["modeltools"],"on":false}'; comes "results $chat" "modeltools is off" "an agent turns one off"
soon 60 rested $chat; run $chat control__switch '{"names":["modeltools"],"on":true}'; comes "results $chat" "modeltools is on" "and on"
soon 60 rested $chat; g checkout -q HEAD~1; g checkout -qB good; g checkout -q main
run $chat control__install "{\"source\":\"file://$repo#good\"}"; comes asked "Install 2 plugins from $repo?" "an agent asks before it installs"
want "$(asked)" "It runs on this computer as you" "and says what that means"; want "$(asked)" "Clock 1.0: Shows the time." "and what it is"
want "$(of ann.clock '')x" "x" "nothing is there yet"
give null; comes "results $chat" "They said no." "a no"; want "$(ls "$work/data/plugin-data/control/staged")x" "x" "leaves nothing behind"
soon 60 rested $chat; run $chat control__install "{\"source\":\"file://$repo#good\"}"; comes asked "Install 2 plugins" "asked again"
give true; comes "results $chat" "ann.clock, ann.alarm are live" "a yes"
id=$(ask list | jq -r '.sources[0].id'); g checkout -q good; echo "It rings." >> "$repo/plugins/alarm/README.md"; g commit -qam "Say what it does"; g checkout -q main
soon 60 rested $chat; run $chat control__update_source "{\"name\":\"$id\"}"; comes asked "Say what it does" "an update is asked for too, with what is new"
give true; comes "results $chat" "is up to date" "and done"

# ---- Which tools agents have in a place
tool() { ask tools "{\"at\":\"$1\"}" | jq -c ".sets[].tools[]|select(.name==\"$2\")|[.on,.here]"; }
flip() { me -H "X-Roam-At: $1" -d "{\"at\":\"$1\",\"tool\":\"$2\",\"on\":$3}" $url/api/ask/control/switch-tool; }
want "$(tool $chat bash)" "[true,false]" "every tool is on"
flip roam bash false > /dev/null; want "$(tool $chat bash)" "[false,false]" "off in all of Roam counts in a chat"
flip $project bash true > /dev/null; want "$(tool $chat bash)$(tool roam bash)" "[true,false][false,true]" "a project has it back"
flip $chat inbox false > /dev/null; want "$(tool $chat inbox__list)" "[false,true]" "all tools of a plugin"
flip $chat wait false > /dev/null; soon 60 rested $chat
run $chat bash '{"command":"echo it-runs"}'; comes "results $chat" "it-runs" "bash runs in the project"
soon 60 rested $chat; run $chat wait '{"seconds":1,"reason":"x"}'; comes "me $url/api/sessions/$chat/log/0" "the tool wait is switched off here" "one that is off"
soon 60 rested $chat; run $chat inbox__list null; comes "me $url/api/sessions/$chat/log/0" "the tool inbox__list is switched off here" "and one of a plugin"
soon 60 rested $chat; run $chat bash '{"command":"plugin ask inbox list; true"}'; comes "results $chat" "switched off for agents here" "also by the command"
# A subagent is in the same place.
soon 60 rested $chat; run $chat subagents__spawn '{"name":"scout","task":"RUN! {\"name\":\"wait\",\"input\":{\"seconds\":1,\"reason\":\"x\"}}"}'
comes "me $url/api/sessions/$chat.2/log/0" "the tool wait is switched off here" "a subagent has the same"
flip $chat wait true > /dev/null; flip $chat inbox true > /dev/null
want "$(me -d "{\"at\":\"$chat\"}" $url/api/ask/things/held | jq -c "[.[]|select(.kind==\"control/tools\")|.at]")" "[\"roam\",\"$project\"]" "a place that says nothing more has no such thing"
flip roam codemode false > /dev/null; soon 60 rested $chat; run $chat things__list '{}'; comes "me $url/api/sessions/$chat/log/0" "scripts are switched off here" "without scripts there are no tools of plugins"
flip roam codemode true > /dev/null
want "$(me -d "{\"at\":\"$chat\",\"most_tokens\":300}" $url/api/ask/control/set-output | jq -c '[.most_tokens,.output_here]')" "[300,true]" "the longest answer of a script"
soon 60 rested $chat; run $chat codemode '{"code":"return \"long \".repeat(5000)"}'; comes "results $chat" "output" "is shorter there"
[ "$(results $chat | tail -c 4000 | wc -c)" -le 4000 ]
want "$(flip roam nothing false)" "There is no tool or plugin named nothing" "a tool that isn't there"

# ---- What new chats start with
start() { me -d "$1" $url/api/sessions | jq -r .id; }
set_() { me -d "$1" $url/api/ask/chats/set-defaults; }
model_of() { me $url/api/sessions/$1/log/0 | jq -r 'select(.kind=="model")|"\(.model) \(.text)"' | tail -1; }
mkdir "$work/shop"
want "$(set_ "{\"at\":\"$project\",\"cwd\":\"$work/nowhere\"}")" "There is no folder" "a folder that isn't there"
want "$(set_ "{\"at\":\"$project\",\"model\":\"anthropic/nope\"}")" "nope" "a model that isn't there"
set_ "{\"at\":\"roam\",\"model\":\"anthropic/test\",\"level\":\"high\"}" > /dev/null
want "$(set_ "{\"at\":\"$project\",\"cwd\":\"$work/shop\"}" | jq -c '[.now.model,.now.cwd,.own.model]')" "[\"anthropic/test\",\"$work/shop\",\"\"]" "a project says only the folder"
new=$(start "{\"at\":\"$project\"}"); want "$(me $url/api/sessions | jq -r ".[]|select(.id==\"$new\").cwd")" "$work/shop" "a new chat works there"; want "$(model_of $new)" "anthropic/test high" "with the model from further up"
new=$(start "{\"at\":\"$project\",\"cwd\":\"$work\",\"model\":\"anthropic/test\",\"level\":\"low\"}"); want "$(model_of $new)" "anthropic/test low" "what the person says counts first"
want "$(set_ "{\"at\":\"$chat\",\"cwd\":\"$work\"}")" "no chat starts in a chat" "not in a chat"
set_ "{\"at\":\"$project\",\"cwd\":\"\"}" > /dev/null; want "$(me -d "{\"at\":\"$project\"}" $url/api/ask/things/list | jq -c '[.[]|select(.kind=="chats/defaults")]')" "[]" "taken back"

# ---- A person's theme
want "$(page preferences/set '{"theme":"dark"}')$(page preferences/mine)" '{"theme":"dark"} 200{"theme":"dark"} 200' "a theme"; want "$(ann preferences/mine)" '"system"' "is theirs alone"
want "$(page preferences/set '{"theme":"pink"}')" "400" "one that isn't there"
page preferences/set '{"theme":"system"}' > /dev/null

# ---- The page, in a browser
chrome=${CHROME:-}
for one in google-chrome chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" /Applications/Chromium.app/Contents/MacOS/Chromium; do
  [ -n "$chrome" ] || chrome=$(command -v "$one" || true)
done
[ -n "$chrome" ] || { echo "control: ok, but the page was not tried, because there is no Chrome here"; exit 0; }
for one in $(ask list | jq -r '.sources[].id'); do ask remove "{\"name\":\"$one\"}" > /dev/null; done
TMPDIR=$work python3 test/control.py "$chrome" "$(free_port)" $url "$(cat "$work/data/token")" "$project" "$repo" "$work/data"
echo "control: ok"
