#!/usr/bin/env bash
# Tries things in places with a plugin that has two kinds of them: making, using, moving, archiving and deleting, also while the plugin can't do its part.
# Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port; token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
# ask WHERE PLUGIN/METHOD [INPUT] asks as the owner, and kim the same as someone who was let into one chat.
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }

mkdir -p "$work/data/plugins/pages/server"
sed 's/starter/pages/g' starter/server/package.blood > "$work/data/plugins/pages/server/package.blood"; cp test/pages.blood "$work/data/plugins/pages/server/"
want "$(bin/plugin apply pages 2>&1)" "pages__make_page" "a kind with words for the agent is a tool of it"

shop=$(ask roam chats/make-project '{"name":"Shop","at":"roam"}' | jq -r .); till=$(ask "$shop" chats/make-project '{"name":"Till"}' | jq -r .)
chat=$(me -d "{\"cwd\":\"$work\",\"at\":\"$till\"}" $url/api/sessions | jq -r .id); other=$(me -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
want "$(ask roam things/list "{\"at\":\"$shop\"}" | jq -c 'map([.kind,.name,.role])')" '[["chats/project","Till","admin"]]' "a project in a project"

# Making. The plugin can refuse, and then nothing is there.
page=$(ask "$shop" pages/make-page '{"name":" Opening  hours ","input":{"text":"nine to five"}}' | jq -r .)
want "$(ask "$shop" things/list '{}' | jq -c 'map(select(.kind=="pages/page")|.name)')" '["Opening hours"]' "a page in a project"
want "$(ask "$chat" pages/read "{\"thing\":\"$page\"}")" '"nine to five"' "what it began with"
want "$(ask "$shop" pages/make-page '{"name":"x","input":{"text":"no"}}')" "can't say no" "a plugin refuses a thing"
want "$(ask "$shop" pages/make-page '{"name":"x","input":{"text":1}}')" "input" "a thing with an input that doesn't fit"
want "$(ask "$shop" things/delete "{\"thing\":$(ask "$shop" things/make "{\"kind\":\"pages/page\",\"name\":\"x\",\"at\":\"$shop\"}")}")" deleted "one that needs only a name"
want "$(ask "$shop" things/list '{}' | jq length)" 2 "what was refused isn't there"
plain=$(ask "$chat" pages/make-plain '{"name":"In a chat"}' | jq -r .)
want "$(ask roam pages/read "{\"thing\":\"$plain\"}")" "is no page of pages" "a thing of another kind"

# Whoever is let into one chat uses what comes down to it, and doesn't change it for the others.
link=$(ask roam things/invite "{\"thing\":\"$chat\",\"role\":\"editor\"}" | jq -r .path); both=${link#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Kim\"}" $url/api/join
want "$(kim "$chat" pages/write "{\"thing\":\"$page\",\"text\":\"ten to six\"}")" null "a guest of a chat below writes in it"
want "$(kim "$chat" pages/read "{\"thing\":\"$page\"}")" "ten to six" "and reads it"
for try in "rename {\"thing\":\"$page\",\"name\":\"x\"}" "delete {\"thing\":\"$page\"}" "list {\"at\":\"$shop\"}"; do want "$(kim "$chat" things/${try%% *} "${try#* }")" "nothing here" "a guest at ${try%% *}"; done
want "$(kim "$other" pages/read "{\"thing\":\"$page\"}")" "nothing here" "nor from a place they can't see"
ask roam things/share "{\"thing\":\"$page\",\"who\":\"person/2\",\"role\":\"viewer\"}" > /dev/null

# The agent does the same with its tools, and only within its role.
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$chat/say; soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]; }
results() { me $url/api/sessions/$chat/log/0 | jq -r 'select(.kind=="result").text'; }
say 'RUN {"name":"pages__make_page","input":{"name":"By the agent","input":{"text":"hello"}}}
THEN
RUN {"name":"things__list","input":{}}
THEN
RUN {"name":"pages__make_page","input":{"name":"x","at":"'$shop'","input":{"text":"hello"}}}
THEN
RUN {"name":"things__rename","input":{"thing":"'$chat'","name":"Named by its agent"}}'
# In a message they can be named, and the agent reads what it may of each.
want "$(ask "$chat" mentions/search '{"text":"o"}' | jq -c '[.rows[]|select(.kind|startswith("pages/"))|.kind+" "+.label]|sort')" '["pages/page Opening hours"]' "things by name"
hidden=$(ask "$other" pages/make-page '{"name":"Far","input":{"text":"secret"}}' | jq -r .)
me -d "{\"text\":\"Look\",\"mentions\":[{\"kind\":\"pages/page\",\"label\":\"Opening hours\",\"of\":{\"thing\":\"$page\"}},{\"kind\":\"pages/plain\",\"label\":\"In a chat\",\"of\":{\"thing\":\"$plain\"}},{\"kind\":\"pages/page\",\"label\":\"Far\",\"of\":{\"thing\":\"$hidden\"}}]}" $url/api/sessions/$chat/say; soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]
got=$(jq -r '.messages[-1].content[].text' "$work/data/sessions/$chat/1/request.json"); want "$got" $'label="Opening hours">\nten to six\n</mention>' "a page from above, as its plugin says it"
want "$got" 'type="pages__plain" thing="'$plain'" name="In a chat"' "a thing that says nothing of itself"; want "$got" 'thing="'$hidden'" label="Far" available="false"' "one that the agent may not see"; [[ $got != *secret* ]] || { echo "FAIL: it saw what is in it"; exit 1; }
want "$(results)" '"name":"By the agent"' "the agent makes a page in its chat"
want "$(results)" "There is nothing there that the agents of this chat can see" "and none where it has no role"
want "$(ask roam things/list "{\"at\":\"$till\"}")" "Named by its agent" "it names its own chat"

# What comes down can be disabled in a place, and of some kinds a nearer one takes over.
held() { ask "$1" things/held '{}' | jq -c 'map(select(.kind|startswith("pages/"))|(if .hidden then "-" elif .used then "" else "~" end)+.name)'; }
ask roam pages/make-rule '{"name":"Far"}' > /dev/null; far=$(ask roam things/list '{"at":"roam"}' | jq -r '.[]|select(.name=="Far").id')
want "$(held "$chat")" '["Far","Opening hours","In a chat","By the agent"]' "what holds in a chat"
near=$(ask "$till" pages/make-rule '{"name":"Near"}' | jq -r .); want "$(ask "$chat" pages/rules)" "[\"$near\"]" "a nearer one takes over"
want "$(ask "$till" pages/make-rule '{"name":"More"}')" "already has one" "a place has one at most"
ask "$chat" things/hide "{\"thing\":\"$near\"}" > /dev/null; want "$(ask "$chat" pages/rules)$(ask "$till" pages/rules)" "[][\"$near\"]" "disabled in one place"
want "$(held "$chat")" '["-Far","Opening hours","-Near",' "which still lists it"
ask "$till" things/hide "{\"thing\":\"$page\"}" > /dev/null; want "$(kim "$chat" pages/read "{\"thing\":\"$page\"}")" "nothing here" "what is disabled on the way doesn't come down"
ask "$till" things/show "{\"thing\":\"$page\"}" > /dev/null; want "$(kim "$chat" things/hide "{\"thing\":\"$page\"}")$(kim "$chat" things/show "{\"thing\":\"$page\"}")" '"disabled""back"' "an editor of a chat decides for the chat"
want "$(kim "$chat" things/hide "{\"thing\":\"$page\",\"at\":\"$till\"}")" "nothing here" "and for nothing around it"
want "$(kim "$chat" things/place "\"$chat\"" | jq -c '[.around,(.makes|map(.title)|index("Page")!=null)]')" '[[],true]' "a guest makes things there and doesn't see what is around it"
ask roam things/delete "{\"thing\":\"$far\"}" > /dev/null; ask "$till" things/delete "{\"thing\":\"$near\"}" > /dev/null

# Moving, archiving and restoring take along what is inside. Another plugin hears of chats.
told() { ask roam pages/told | jq -r .; }
want "$(ask roam things/move "{\"thing\":\"$shop\",\"to\":\"$till\"}")" "can't go into itself" "a place into itself"
want "$(ask roam things/move "{\"thing\":\"$page\",\"to\":\"$chat\"}")" moved "a page into a chat"
want "$(ask roam things/archive "{\"thing\":\"$shop\"}")" archived "a project goes away"
comes told "archive roam/session $chat" "and the plugin hears it of the chat"
comes told "archive pages/page $page" "and of its own page"
want "$(ask "$chat" pages/write "{\"thing\":\"$page\",\"text\":\"late\"}")" "in the archive" "nobody writes in the archive"
want "$(ask "$chat" pages/read "{\"thing\":\"$page\"}")" "ten to six" "but it can be read"
want "$(ask roam things/restore "{\"thing\":\"$till\"}")" "Restore that first" "one inside doesn't come back alone"
ask roam things/restore "{\"thing\":\"$shop\"}" > /dev/null; comes told "restore pages/page $page" "it all comes back"

window=$(ask "$chat" terminals/start "{\"cwd\":\"$work\"}" | jq -r .id)
# A plugin that can't do its part is asked again until it could, also after the server and all plugins crashed.
kept="$work/data/plugin-data/pages/things/$page.json"; [ -e "$kept" ] || { echo "FAIL: nothing is kept of a page"; exit 1; }
touch "$work/data/plugin-data/pages/blocked"
want "$(ask roam things/delete "{\"thing\":\"$shop\"}")" deleted "a project is deleted with all in it"
want "$(ask roam things/list '{}' | jq -c 'map(select(.kind|startswith("prompt/")|not)|.id)')" "[\"$other\"]" "it is gone at once"
[ ! -e "$work/data/sessions/$chat" ] || { echo "FAIL: a deleted chat left its files"; exit 1; }
ended() { ! pgrep -f "keep $window" > /dev/null; }; soon 10 ended; ended || { echo "FAIL: a deleted chat left its terminal"; exit 1; }
soon 10 grep -q "it is blocked" "$work/err"; want "$(cat "$work/err")" "pages could not do its part" "a step that fails says so"
[ -e "$kept" ] || { echo "FAIL: the page's data went before its plugin said yes"; exit 1; }
kill -9 $server; wait $server 2> /dev/null || true; soon 10 [ ! -e "$work/data/run/pages.sock" ]
rm "$work/data/plugin-data/pages/blocked"; bin/server $port 2> "$work/err" & server=$!
up $port; comes told "gone pages/page $page" "it is done after a crash"
comes told "gone roam/session $chat" "for the chat too"; soon 10 [ ! -e "$kept" ]; [ ! -e "$kept" ] || { echo "FAIL: a deleted page left its data"; exit 1; }
want "$(told | sort | uniq -d | wc -l | tr -d ' ')" 0 "each step is done once"
echo "things: ok"
