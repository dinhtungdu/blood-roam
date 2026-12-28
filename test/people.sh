#!/usr/bin/env bash
# Tries the built server as several people with different roles. Prints what broke and exits 1 on a failure.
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
url=http://127.0.0.1:$port
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
lacks() { [[ $1 != *"$2"* ]] || { echo "FAIL ($3): found $2 in: $1"; exit 1; }; }
# as WHO METHOD PATH [BODY] prints the answer, code WHO METHOD PATH [BODY] only its number. WHO is a cookie jar.
as() { local who=$1 how=$2 path=$3; shift 3; curl -s -b "$work/$who" -c "$work/$who" -H 'X-Roam: 1' -X "$how" ${1+-d "$1"} "$url$path"; }
code() { local who=$1 how=$2 path=$3; shift 3; curl -s -o /dev/null -w '%{http_code}' -b "$work/$who" -H 'X-Roam: 1' -X "$how" ${1+-d "$1"} "$url$path"; }
# join WHO LINK [NAME]
join() { local both=${2#*#}; as "$1" POST /api/join "$(jq -nc --arg id "${both%%.*}" --arg secret "${both#*.}" --arg name "${3-}" '{$id,$secret,$name}')"; }
invite() { as owner POST /api/people/invite "{\"at\":\"$1\",\"role\":\"$2\",\"uses\":${3:-1}}" | jq -r .path; }

curl -s -c "$work/owner" -o /dev/null -A 'Firefox/1 Linux' "$url/?token=$(cat "$work/data/token")"
want "$(as owner POST /api/people/me '{}')" '"label":"Firefox on Linux"' "the owner's browser is listed"
want "$(rights "$work/data")" 700 "the data folder is private"
lacks "$(cat "$work/data"/roam.db* | strings)" "$(awk '/roam/{print $7}' "$work/owner" | cut -d. -f2)" "a sign-in is kept as a hash"

one=$(as owner POST /api/sessions "{\"cwd\":\"$work\"}" | jq -r .id)
two=$(as owner POST /api/sessions "{\"cwd\":\"$work\"}" | jq -r .id)
link=$(invite "$one" viewer)
want "$(join kim "$link" "")" "Say your name" "a newcomer needs a name"
want "$(join kim "$link" Kim)" "" "an invite"
want "$(join leo "$link" Leo)" "used already" "an invite for one works once"
want "$(as kim GET /api/sessions | jq -c '[.[]|[.id,.role]]')" "[[\"$one\",\"viewer\"]]" "a guest sees only the shared session"
want "$(code kim GET "/api/sessions/$one/log/0")$(code kim GET "/api/sessions/$two/log/0")" 200404 "and only its log"

# The stream of changes tells each one only of what they may see.
curl -sN -b "$work/kim" $url/api/changes > "$work/kim-hears" & hear=$!; curl -sN -b "$work/owner" $url/api/changes > "$work/owner-hears" & hear="$hear $!"
comes "cat $work/kim-hears" hello "a guest's stream"; comes "cat $work/owner-hears" hello "the owner's stream"
as owner POST /api/ask/chat/set '{"detail":3}' > /dev/null; as owner POST "/api/sessions/$two/model" '{"model":"anthropic/test","level":"high"}'; as owner POST "/api/sessions/$one/model" '{"model":"anthropic/test","level":"high"}'
comes "cat $work/kim-hears" "data: $one.1" "a guest hears of the chat they are in"; comes "cat $work/owner-hears" "data: $two.1" "the owner hears of all"
want "$(cat "$work/owner-hears")" "data: chat" "and of a plugin that their page uses"
lacks "$(cat "$work/kim-hears")" "$two" "a guest hears nothing of another chat"; lacks "$(cat "$work/kim-hears")" "data: chat" "nor of a plugin they never asked"; kill $hear

# What a viewer must not do.
for try in "/api/sessions/$one/say {\"text\":\"x\"}" "/api/sessions/$one/stop {}" "/api/sessions/$one/answer {\"call\":\"a\",\"value\":true}" "/api/sessions/$one/model {\"model\":\"a/b\",\"level\":\"low\"}" "/api/people/invite {\"at\":\"$one\",\"role\":\"admin\"}" "/api/people/role {\"at\":\"$one\",\"who\":\"person/2\",\"role\":\"admin\"}"; do
  want "$(code kim POST ${try%% *} "${try#* }")" 403 "a viewer at ${try%% *}"
done
# What a guest of one session must not do, as nothing outside it is there for them.
for path in /api/ask/keys/save /api/ask/keys/sign-in /api/sessions /api/broke /api/drawn /api/ask/files/list; do want "$(code kim POST $path '{}')" 404 "a guest at $path"; done
want "$(code kim GET /api/raw/etc/passwd)$(code kim GET "/api/raw/etc/passwd?at=$one")" 404403 "a guest can't read files"
want "$(as kim POST /api/people/shared "{\"at\":\"$one\"}")" '"name":"Kim","role":"viewer"' "a guest sees who is here"
lacks "$(as kim POST /api/people/shared "{\"at\":\"$one\"}")" '#' "but no links"

# More with a higher role, at once.
kim=$(as kim POST /api/people/me '{}' | jq -r .id)
role() { as owner POST /api/people/role "{\"at\":\"$1\",\"who\":\"person/$2\",\"role\":\"$3\"}"; }
role "$one" "$kim" participant > /dev/null
want "$(code kim POST "/api/sessions/$one/say" '{"text":"hello"}')" 204 "a participant writes"
comes 'as kim GET "/api/sessions/$one/log/0"' "\"by\":{\"kind\":\"person\",\"id\":\"$kim\",\"name\":\"Kim\"}" "a message has its writer"
ask() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $1" -X POST -d "\"$work\"" $url/api/ask/files/list; }
want "$(ask "$one")" "doesn't allow" "a participant has no files"
want "$(curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $one" -d null $url/api/ask/prompt/here)" '"at":"roam","may":false' "but can use what a plugin has for them"
role "$one" "$kim" editor > /dev/null
want "$(ask "$one")" '"entries"' "an editor of a session has files there"
want "$(ask "$two")" "nothing here" "but not from another one"
want "$(ask roam)" "nothing here" "or from everywhere"
# An editor of one chat names it. Taking it away needs a role around it, or the one who manages the chat.
pin() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $one" -X POST -d "$1" $url/api/ask/chats/pin; }
menu() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $one" -X POST -d "$2" $url/api/ask/things/$1; }
want "$(menu rename "{\"thing\":\"$one\",\"name\":\"Kim's\"}")" renamed "an editor renames a chat"
for how in archive delete; do want "$(menu $how "{\"thing\":\"$one\"}")" "doesn't allow that" "an editor can't $how it"; done
want "$(menu archive "{\"thing\":\"$two\"}")" "nothing here" "and doesn't reach another"
want "$(pin "{\"at\":\"$one\",\"on\":true}")" null "anyone pins"
want "$(as kim GET /api/sessions | jq -c '[.[].pinned]')$(as owner GET /api/sessions | jq -c --arg id "$one" '[.[]|select(.id==$id).pinned]')" "[true][false]" "for themself"
role "$one" "$kim" admin > /dev/null
want "$(menu archive "{\"thing\":\"$one\"}")$(menu restore "{\"thing\":\"$one\"}")" '"archived""restored"' "whoever manages it does"
want "$(curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $one" -d '{"name":"x","address":"x"}' $url/api/ask/computers/add)" "nothing here" "managing one session is not managing Roam"

# Projects, and a private session in one.
project=$(as owner POST /api/ask/chats/make-project '{"at":"roam","name":"Shop"}' | jq -r .)
three=$(as owner POST /api/sessions "{\"cwd\":\"$work\",\"at\":\"$project\"}" | jq -r .id)
join leo "$(invite "$project" editor)" Leo
want "$(as leo GET /api/sessions | jq -c '[.[].id]')" "[\"$three\"]" "a project shares its sessions"
four=$(as leo POST /api/sessions "{\"cwd\":\"$work\",\"at\":\"$project\"}" | jq -r .id)
want "$(as leo GET /api/sessions | jq -r ".[]|select(.id==\"$four\").role")" admin "who makes a session manages it"
as owner POST /api/people/private "{\"at\":\"$three\",\"on\":true}" > /dev/null
want "$(code leo GET "/api/sessions/$three/log/0")$(code owner GET "/api/sessions/$three/log/0")" 404200 "a private session"

# A group gives its members a role, and only an admin of everything makes one.
want "$(code leo POST /api/people/group '{"name":"Crew"}')" 404 "a guest makes no groups"
as owner POST /api/people/group '{"name":"Crew"}' > /dev/null
crew=$(as owner POST /api/people/me '{}' | jq -r '.groups[0].id'); leo=$(as leo POST /api/people/me '{}' | jq -r .id)
as owner POST /api/people/member "{\"id\":\"$crew\",\"who\":\"$leo\",\"on\":true}" > /dev/null
as owner POST /api/people/role "{\"at\":\"$two\",\"who\":\"group/$crew\",\"role\":\"viewer\"}" > /dev/null
want "$(code leo GET "/api/sessions/$two/log/0")" 200 "a group's role"
as owner POST /api/people/member "{\"id\":\"$crew\",\"who\":\"$leo\"}" > /dev/null
want "$(code leo GET "/api/sessions/$two/log/0")" 404 "and it ends when they leave the group"
lacks "$(as leo POST /api/people/me '{}')" Kim "a guest gets no list of everyone"

# Ways out.
as owner POST /api/people/role "{\"at\":\"$one\",\"who\":\"person/$kim\",\"role\":\"none\"}" > /dev/null
want "$(code kim GET "/api/sessions/$one/log/0")" 404 "someone who was taken out"
want "$(code leo POST /api/people/remove "{\"id\":\"$kim\"}")" 403 "only the owner removes people"
as owner POST /api/people/remove "{\"id\":\"$kim\"}" > /dev/null
want "$(code kim GET /api/sessions)" 401 "a removed person is signed out"
device=$(as leo POST /api/people/device '{}' | jq -r .path)
join phone "$device"
want "$(as phone POST /api/people/me '{}')" '"name":"Leo"' "a device link signs in the same person"
want "$(join other "$device")" "used already" "and works once"
as leo POST /api/people/sign-out "{\"id\":\"$(as phone POST /api/people/me '{}' | jq -r '.browsers[]|select(.here).id')\"}" > /dev/null
want "$(code phone GET /api/sessions)$(code leo GET /api/sessions)" 401200 "signing out one browser"
want "$(curl -s -o /dev/null -w '%{http_code}' -X POST -d '{}' $url/api/join)" 403 "joining from another site"
# All of it is there again after a restart, and a damaged table lets nobody in.
again() { kill $server; wait $server 2> /dev/null || true; bin/server $port 2> "$work/err" & server=$!; }
again; up $port
want "$(as leo POST /api/people/me '{}')" '"name":"Leo"' "a restart forgets nobody"
want "$(as leo GET /api/sessions | jq -c 'map(.id)|sort')" "$(jq -nc --arg a "$four" '[$a]')" "or what they may see"
kill $server; wait $server 2> /dev/null || true; rm -f "$work"/data/roam.db-*; echo 'not a table' > "$work/data/roam.db"
want "$(bin/server $port 2>&1 || true)" "nobody is let in" "a damaged table"
echo "people: ok"
