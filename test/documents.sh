#!/usr/bin/env bash
# Tries documents: the methods and the agent's tools, and then two pages in a headless Chrome and an agent that write in one text at the same time, while the
# plugin and the server crash. Prints what broke and exits 1 on a failure. Without a Chrome it does only the first half. SHOTS names a folder for pictures, and SEED
# is a number for another game of who writes what and when.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
chrome=${CHROME:-}
for one in google-chrome chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" /Applications/Chromium.app/Contents/MacOS/Chromium; do
  [ -n "$chrome" ] || chrome=$(command -v "$one" || true)
done
work=$(mktemp -d); chrome_port=$(free_port)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & echo $! > "$work/server.pid"
trap 'kill $model $(cat "$work/server.pid") 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port; token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
# ask WHERE METHOD [INPUT] asks as the owner, and kim the same as someone who was let into the chat only.
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }

chat=$(me -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$chat/say; soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]; }
results() { me $url/api/sessions/$chat/log/0 | jq -r 'select(.kind=="result").text'; }
text() { ask roam documents/read "{\"thing\":\"$1\"}" | jq -r .text; }

# The agent makes one, shows it and changes it.
say 'RUN {"name":"documents__make_document","input":{"name":"Plan","input":{"text":"# Plan\n\n- buy milk\n- go home\n"}}}'
plan=$(ask "$chat" things/list "{\"at\":\"$chat\"}" | jq -r '.[]|select(.kind=="documents/document").id')
want "$(text "$plan")" "- buy milk" "the agent makes a document in its chat"
say 'RUN {"name":"documents__show","input":{"thing":"'$plan'"}}
THEN
RUN {"name":"documents__edit","input":{"thing":"'$plan'","edits":[{"old":"- buy milk\n","new":"- buy oat milk\n- call Kim\n"}]}}
THEN
RUN {"name":"documents__edit","input":{"thing":"'$plan'","edits":[{"old":"o","new":"x"}]}}
THEN
RUN {"name":"documents__read","input":{"thing":"'$plan'"}}
THEN
RUN {"name":"documents__comment","input":{"thing":"'$plan'","quote":"call Kim","text":"Which Kim?"}}'
want "$(results)" "more than once" "an edit that could mean two places"
want "$(text "$plan")" $'- buy oat milk\n- call Kim\n- go home' "the agent changes a part"
want "$(me $url/api/sessions/$chat/log/0 | jq -c 'select(.kind=="entry")|[.entry,.data.name]')" '["documents/shown","Plan"]' "it is shown in the chat"

# Writing it anew keeps what a person wrote since it was read.
old=$(ask roam documents/read "{\"thing\":\"$plan\"}" | jq .version)
ask roam documents/edit "{\"thing\":\"$plan\",\"edits\":[{\"old\":\"call Kim\",\"new\":\"call Kim today\"}]}" > /dev/null
say 'RUN {"name":"documents__write","input":{"thing":"'$plan'","version":'$old',"text":"# The plan\n\n- buy oat milk\n- call Kim\n- walk home\n"}}
THEN
RUN {"name":"documents__write","input":{"thing":"'$plan'","version":'$old',"text":"gone"}}'
want "$(text "$plan")" $'# The plan\n\n- buy oat milk\n- call Kim today\n- walk home' "both changes are there"
want "$(results)" "Read it again, then write" "a second text from the same old one"

# Earlier texts, and one of them back.
first=$(ask roam documents/history "{\"thing\":\"$plan\"}" | jq '.[0].id')
want "$(ask roam documents/earlier "{\"thing\":\"$plan\",\"id\":$first}" | jq -r .text)" "- go home" "an earlier text"
ask roam documents/restore "{\"thing\":\"$plan\",\"id\":$first}" > /dev/null; want "$(text "$plan")" "- go home" "it is back"
last=$(ask roam documents/history "{\"thing\":\"$plan\"}" | jq '.[-1].id'); want "$(ask roam documents/earlier "{\"thing\":\"$plan\",\"id\":$last}")" "walk home" "and the one before is kept too"
ask roam documents/restore "{\"thing\":\"$plan\",\"id\":$last}" > /dev/null

# Comments: the agent's stays on its words, and a person's goes to the agent once.
want "$(ask roam documents/read "{\"thing\":\"$plan\"}" | jq -c '.comments[0]|[.quote,.words[0].by,.words[0].text]')" '"Agent","Which Kim?"' "an agent's comment"
ask "$chat" documents/reply "{\"thing\":\"$plan\",\"comment\":1,\"text\":\"The <tall> one\"}" > /dev/null
want "$(ask roam documents/send "{\"thing\":\"$plan\"}")" "Open it from a chat" "comments go to the agent of a chat"
ask "$chat" documents/send "{\"thing\":\"$plan\"}" > /dev/null; ask "$chat" documents/send "{\"thing\":\"$plan\"}" > /dev/null
soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]
want "$(me $url/api/sessions/$chat/log/0 | jq -r 'select(.entry=="documents/comments").text')" '<text by="Agent">Which Kim?</text><text by="Owner">The &lt;tall&gt; one</text>' "what the agent reads of them"
want "$(me $url/api/sessions/$chat/log/0 | jq -r 'select(.entry=="documents/comments").kind' | lines)" 1 "it hears of them once"
say 'RUN {"name":"documents__resolve","input":{"thing":"'$plan'","comment":1}}'
want "$(ask roam documents/read "{\"thing\":\"$plan\"}" | jq -c .comments)" "[]" "a closed comment isn't read any more"

# Named with @, the agent reads it. One that its agents can't see says so.
far=$(ask roam documents/make-document '{"name":"Far","at":"'$(ask roam chats/make-project '{"name":"Shop","at":"roam"}' | jq -r .)'","input":{"text":"secret"}}' | jq -r .)
me -d "$(jq -nc --arg a "$plan" --arg b "$far" '{text:"Look at @Plan and @Far", mentions:[{kind:"documents/document",label:"Plan",of:{thing:$a}},{kind:"documents/document",label:"Far",of:{thing:$b}}]}')" $url/api/sessions/$chat/say
soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]; read=$(me $url/api/sessions/$chat/log/0)
want "$read" "walk home" "what the message names is read"; want "$read" "have no role there" "one that isn't theirs"
[[ $read != *secret* ]] || { echo "FAIL: the agent read a document it may not see"; exit 1; }
ask roam things/delete "{\"thing\":\"$far\"}" > /dev/null

# Who only looks can't write, also not through the page's own way.
link=$(ask roam things/invite "{\"thing\":\"$chat\",\"role\":\"viewer\"}" | jq -r .path); both=${link#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Kim\"}" $url/api/join
want "$(kim "$chat" documents/read "{\"thing\":\"$plan\"}" | jq -r .text)" "The plan" "someone who may look reads it"
for try in "edit {\"thing\":\"$plan\",\"edits\":[{\"old\":\"milk\",\"new\":\"x\"}]}" "put {\"thing\":\"$plan\",\"sent\":{\"version\":1,\"page\":\"p\",\"number\":1}}" "send {\"thing\":\"$plan\"}"; do
  want "$(kim "$chat" documents/${try%% *} "${try#* }")" "ou" "and doesn't ${try%% *}"; done
want "$(text "$plan")" "oat milk" "nothing of that came in"
want "$(ask roam documents/list | jq -c 'map(.name)')" '["Plan"]' "Home lists it"

# What is too large, and what goes with it when it is deleted.
python3 -c 'import json,sys; print(json.dumps({"thing": sys.argv[1], "edits": [{"old": "# The", "new": "x" * 600000}]}))' "$plan" > "$work/large"
want "$(ask roam documents/edit "@$work/large")" "larger than 500 KB" "a text that is too large"
note=$(ask "$chat" documents/make-document '{"name":"Note"}' | jq -r .); ask roam documents/edit "{\"thing\":\"$note\",\"edits\":[{\"old\":\"x\"}]}" > /dev/null
ask roam things/delete "{\"thing\":\"$note\"}" > /dev/null; soon 10 [ ! -e "$work/data/plugin-data/documents/things/$note.json" ]; [ ! -e "$work/data/plugin-data/documents/things/$note.json" ] || { echo "FAIL: a deleted document left its text"; exit 1; }

[ -n "$chrome" ] || { echo "documents: ok, without the pages, because there is no Chrome here"; exit 0; }
TMPDIR=$work python3 test/documents.py "$chrome" $chrome_port $url "$token" $chat $plan "$work"
echo "documents: ok"
