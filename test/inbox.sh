#!/usr/bin/env bash
# Tries what is asked of people: a question in a chat and in the inbox, admin for a while, a key, and what a plugin asks on its own, also across a crash.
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
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
say() { me -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
results() { me $url/api/sessions/$1/log/0 | jq -r 'select(.kind=="result").text'; }
# waits WHO lists what waits for them: "ID question".
waits() { $1 $url/api/requests | jq -r '.[]|"\(.id) \(.ask.question)"'; }
state() { $1 $url/api/sessions | jq -r ".[]|select(.id==\"$2\").state"; }
# give WHO CHAT VALUE answers what the chat asks now.
give() { local r=$(me $url/api/requests | jq -c "[.[]|select(.by.id==\"$2\")][0]"); $1 -d "$(jq -c "{call,value:$3}" <<< "$r")" $url/api/sessions/$(jq -r .conversation <<< "$r")/answer; }

shop=$(ask roam chats/make-project '{"name":"Shop","at":"roam"}' | jq -r .)
make() { me -d "{\"cwd\":\"$work\",\"at\":\"$1\"}" $url/api/sessions | jq -r .id; }
chat=$(make "$shop"); other=$(make roam)
both=$(ask roam things/invite "{\"thing\":\"$chat\",\"role\":\"participant\"}" | jq -r .path); both=${both#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Kim\"}" $url/api/join
id=$(kim -d '{}' $url/api/people/me | jq -r .id)

# A question is in the inbox of everyone who may answer, and only the first answer counts.
say $chat 'RUN {"name":"chat__ask","input":{"question":"Paint it red?","answers":[{"label":"Red"},{"label":"Blue"}]}}'
comes "waits kim" "Paint it red?" "a question in a chat is in the inbox of whoever may write there"
want "$(waits me)" "Paint it red?" "and in the owner's"; want "$(state me $chat)$(state kim $chat)" "needs-youneeds-you" "the chat needs both"
want "$(give kim $chat '"Green"')" "isn't one of the answers" "an answer that it doesn't have"
want "$(give kim $chat '{"thing":"7"}')" "isn't one of the answers" "nobody can only say that a thing was made"
want "$(curl -s -o /dev/null -w '%{http_code}' -H 'X-Roam: 1' -d '{}' $url/api/requests/answer)" 401 "nobody answers without signing in"
give kim $chat '"Red"'; want "$(waits me)$(waits kim)" "" "an answer settles it everywhere"
want "[$(waits me)]" "[]" "nothing waits any more"
comes "results $chat" "Red" "the agent goes on with it"
want "$(me $url/api/requests/past | jq -r '.[0]|"\(.state) \(.answered) \(.answerer.name)"')" "answered Red Kim" "and the history says who said what"

# One for one person, declined.
say $chat 'RUN {"name":"chat__ask","input":{"question":"Kim, which size?","to":["'$id'"]}}'
comes "waits kim" "which size" "a question for one person"
want "[$(waits me)]$(state me $chat)" "[]working" "is nobody else's, also not the owner's"
r=$(kim $url/api/requests | jq -c '.[0]'); answer() { "$1" -d "$(jq -c "{call,value:$2}" <<< "$r")" $url/api/sessions/$chat/answer; }
want "$(answer me '"big"')" "for someone else" "the owner can't answer for them"
want "$(answer kim '"  "')" "isn't one" "an empty answer"; answer kim null
comes "results $chat" "They declined to answer" "a no is an answer too"

# The agent asks for admin, and has the tools for it from its next step on. Only who manages the place is asked.
say $chat 'RUN {"name":"things__ask_admin","input":{"at":"project","why":"To write down the house rules."}}
THEN
RUN {"name":"prompt__write","input":{"at":"'$shop'","text":"Always say please."}}'
comes "waits me" "Let the agent manage “Shop”?" "the owner is asked for admin"
want "[$(waits kim)]$(state kim $chat)" "[]working" "someone who only writes in the chat isn't"
want "$(give kim $chat 3600000)" "for someone else" "and can't say yes"
want "$(give me $chat 5)" "isn't one" "a time that wasn't offered"
kill -9 $server; wait $server 2> /dev/null || true; bin/server $port 2> "$work/err" & server=$!
up $port; comes "waits me" "manage “Shop”" "it still waits after a crash"
give me $chat 3600000; comes "results $chat" "you are admin of “Shop” for a while" "the agent goes on after a yes"
soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]
want "$(ask "$shop" prompt/here)" "Always say please." "and wrote the instructions"
lent() { me -d "{\"at\":\"$shop\"}" $url/api/people/shared | jq -c "[.people[]|select(.lent)|[.who,.role,.by]]"; }
want "$(lent)" "[[\"agent/$chat\",\"admin\",\"Owner\"]]" "Share says that they have it"
want "$(me -d "{\"at\":\"$chat\"}" $url/api/people/shared | jq .private)" true "the chat is private now"
want "$(kim -o /dev/null -w '%{http_code}' $url/api/sessions/$chat/log/0)" 200 "Kim was let into it and stays"
say $chat 'RUN {"name":"things__drop_admin","input":{"at":"project"}}
THEN
RUN {"name":"things__rename","input":{"thing":"'$shop'","name":"x"}}'
comes "results $chat" "things__ask_admin" "once given back it is refused, and told what to ask for"; want "$(lent)" "[]" "nobody has it any more"
# One that ran out while nothing was up.
say $chat 'RUN {"name":"things__ask_admin","input":{"at":"chat","why":"x"}}'; comes "waits me" "manage this chat" "admin of the chat itself"
give me $chat 86400000; comes "me -d '{\"at\":\"$chat\"}' $url/api/people/shared" '"lent":true' "given for a day"
kill -9 $server; wait $server 2> /dev/null || true
python3 -c 'import sqlite3,sys; d=sqlite3.connect(sys.argv[1]); d.execute("UPDATE lent SET until=1"); d.commit()' "$work/data/roam.db"
bin/server $port 2> "$work/err" & server=$!; up $port
gone() { [ "$(me -d "{\"at\":\"$chat\"}" $url/api/people/shared | jq '[.people[]|select(.lent)]|length')" = 0 ]; }; soon 20 gone; gone || { echo "FAIL: admin for a while didn't end"; exit 1; }

# A key: the agent never sees it, and goes on once it is there.
say $other 'RUN {"name":"things__request","input":{"kind":"keys/key","why":"To ask a model."}}'
comes "waits me" "Add a key for all of Roam?" "a person is asked for a key"
want "$(me $url/api/requests | jq -r '.[0].ask.answers[0].to')" "#-/place/new/keys/key" "with the way to its form"
ask roam keys/save '{"at":"roam","provider":"openrouter","key":"sk-secret"}' > "$work/saved"; want "$(cat "$work/saved")" null "the key is saved"
comes "results $other" "Owner made it" "the question ends when the key is there"
[[ $(me $url/api/sessions/$other/log/0) != *sk-secret* ]] || { echo "FAIL: the key is in the chat"; exit 1; }
say $other 'RUN {"name":"things__request","input":{"kind":"keys/kay","why":"x"}}'; comes "results $other" "There are: " "a kind that isn't there"
say $other 'RUN {"name":"inbox__list","input":{"past":true}}'; comes "results $other" "Add a key for all of Roam?" "the agent reads what was asked"

# What the agent is told it can also read, and a person's keys are changed for them.
told=$(ask "$shop" prompt/here | jq -r '.told[0].thing'); say $chat 'RUN {"name":"prompt__text","input":{"thing":"'$told'"}}'; comes "results $chat" '"text":"Always say please."' "an instruction from above by its id"
say $other 'RUN {"name":"commands__set","input":{"command":"chats/archive","add":["mod+e"],"person":"1"}}
THEN
RUN {"name":"commands__set","input":{"command":"chats/archive","add":["cmd+e"],"person":"1"}}'
comes "ask roam commands/keys" '"own":{"chats/archive":{"add":["mod+e"]' "the agent gives a command a key"; comes "results $other" "is none of mod, ctrl" "and not one that nobody can press"
want "$(kim -d null $url/api/ask/commands/keys -H "X-Roam-At: $chat" | jq -c .own)" "{}" "it is only that person's"
echo '{"chats/new":{"add":["mod+shift+n"]},"chats/pin":{"add":["mod+"]}}' > "$work/data/keybindings.json"
want "$(ask roam commands/keys | jq -c '[.all,.problem]')" '[{"chats/new":{"add":["mod+shift+n"],"remove":[]}},"keybindings.json, chats/pin:' "keys for everybody are in a file"

# A plugin asks on its own.
mkdir -p "$work/data/plugins/tills/server"
sed 's/starter/tills/g' starter/server/package.blood > "$work/data/plugins/tills/server/package.blood"; cp test/plugins/tills/server/tills.blood "$work/data/plugins/tills/server/"
bin/plugin apply tills > "$work/apply" 2>&1 || { cat "$work/apply"; exit 1; }
back() { ask roam tills/heard-back | jq -r .; }
settle() { $1 -d "{\"id\":\"$2\",\"value\":$3}" $url/api/requests/answer; }
one=$(ask roam tills/ask '{"key":"a"}' | jq -r .); want "$(ask roam tills/ask '{"key":"a"}')" "\"$one\"" "the same key is the same question"
want "$(waits me)" "$one Open the till?" "it is in the inbox"; want "[$(waits kim)]" "[]" "but not of someone who has no role there"
want "$(settle kim $one true)" "for someone else" "who can't answer it"
touch "$work/data/plugin-data/tills/blocked"; want "[$(settle me $one true)]" "[]" "the owner can"
want "$(settle me $one true)" "answered already" "only once"
soon 10 grep -q "it is blocked" "$work/err"; kill -9 $server; wait $server 2> /dev/null || true; rm "$work/data/plugin-data/tills/blocked"
bin/server $port 2> "$work/err" & server=$!; up $port
comes back "a answered true Owner" "its plugin is told, also after a crash"
two=$(ask roam tills/ask '{"key":"b","write":true}' | jq -r .); settle me $two '"At noon"'; comes back 'b answered "At noon" Owner' "words of one's own"
three=$(ask roam tills/ask '{"key":"c"}' | jq -r .); settle me $three null; comes back "c declined null Owner" "a no"
ask roam tills/ask '{"key":"d","lasts":300}' > /dev/null; comes back "d expired null" "one that nobody answered in time"
four=$(ask roam tills/ask '{"key":"e"}' | jq -r .); ask roam tills/withdraw "\"$four\"" > /dev/null; want "[$(waits me)]$(me $url/api/requests/past | jq -r '.[0].state')" "[]withdrawn" "one that was taken back"
want "$(back | sort | uniq -d | lines)" 0 "each is told once"
echo "inbox: ok"
