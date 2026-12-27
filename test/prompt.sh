#!/usr/bin/env bash
# Tries what agents are told besides their tools: instructions, AGENTS.md files, skills and saved prompts.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export HOME=$work/home ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
repo="$work/it's a repo"
mkdir -p "$HOME/.config/pi/prompts" "$HOME/.agents/skills/tidy" "$repo/.git" "$repo/app/.pi/prompts" "$repo/.agents/skills/release" "$work/.agents/skills/outside"
echo 'HOME-RULES' > "$HOME/.config/pi/AGENTS.md"
echo 'TOP-RULES é' > "$repo/AGENTS.md"; echo 'SECOND-RULES' > "$repo/CLAUDE.md"; echo 'APP-RULES' > "$repo/app/CLAUDE.md"
printf -- '---\nname: release\ndescription: Cut a release\n---\nSTEP-ONE\n' > "$repo/.agents/skills/release/SKILL.md"
printf -- '---\ndescription: OUTSIDE-SKILL\n---\nx\n' > "$work/.agents/skills/outside/SKILL.md"
printf -- '---\ndescription: Tidy up\ndisable-model-invocation: true\n---\nTIDY-STEPS\n' > "$HOME/.agents/skills/tidy/SKILL.md"
printf -- '---\ndescription: Review a file\nargument-hint: FILE\n---\nNEAR review of $1.\n' > "$repo/app/.pi/prompts/review.md"
echo 'far review' > "$HOME/.config/pi/prompts/review.md"
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
lacks() { [[ $1 != *"$2"* ]] || { echo "FAIL ($3): found $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: ${3:-$id}" -d "$2" $url/api/ask/prompt/$1; }
id=$(me -d "$(jq -nc --arg cwd "$repo/app" '{$cwd}')" $url/api/sessions | jq -r .id)
other=$(me -d "$(jq -nc --arg cwd "$HOME" '{$cwd}')" $url/api/sessions | jq -r .id)
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/${2:-$id}/say; rest "${2:-$id}"; }
rest() { soon 60 [ ! -e "$work/data/sessions/$1/1/working" ]; [ ! -e "$work/data/sessions/$1/1/working" ] || { echo "FAIL: no answer"; exit 1; }; }
sent() { cat "$work/data/sessions/${1:-$id}/1/request.json"; }
system() { sent "${1:-$id}" | jq -r '.system | if type=="array" then map(.text)|join("") else . end'; }
last() { sent | jq -r '.messages[-1].content | if type=="array" then map(.text // "")|join("") else . end'; }

say hello
got=$(system)
want "$(grep -oE 'HOME-RULES|TOP-RULES é|APP-RULES' <<< "$got" | tr '\n' ' ')" "HOME-RULES TOP-RULES é APP-RULES" "AGENTS.md files, the nearest last"
lacks "$got" "SECOND-RULES" "one file for each folder"
want "$got" "<description>Cut a release</description>" "a skill"; want "$got" "it's a repo/.agents/skills/release/SKILL.md</location>" "and where it is"
lacks "$got" "STEP-ONE" "its text is only read when it is needed"; lacks "$got" "Tidy up" "a skill for people isn't offered"; lacks "$got" "OUTSIDE-SKILL" "nothing from above the repository"

say "/review 'a b.txt'"
want "$(last)" "NEAR review of a b.txt." "the nearest saved prompt, filled in"
want "$(me $url/api/sessions/$id/log/0)" "\"text\":\"/review 'a b.txt'\"" "the chat keeps what was typed"
say "/nothing here"; want "$(last)" "/nothing here" "an unknown one stays as it is"
say "Please @tidy, now."; want "$(last)" "Please @tidy, now." "a message that names a skill"; want "$(last)" "TIDY-STEPS" "comes with it"
want "$(sent | jq -r '.messages|map(.content[]?.text // "")|join("|")')" "NEAR review" "earlier messages stay as they were given"

# Instructions for everything and for one chat.
ask write '{"at":"roam","text":"FOR-ALL"}' > /dev/null; ask write "{\"at\":\"$id\",\"text\":\"FOR-ONE\"}" > /dev/null
say again; want "$(system)" "FOR-ALL" "instructions for all chats"; want "$(system)" "FOR-ONE" "and for this one"
say hi "$other"; want "$(system "$other")" "FOR-ALL" "another chat has the first"; lacks "$(system "$other")" "FOR-ONE" "but not the second"
want "$(ask write '{"at":"77","text":"x"}')" "nothing here" "a place that isn't there"
# Agents write them only where a person made them admin, and their chat is private from then on.
agent='RUN {"name":"prompt__write","input":{"at":"roam","text":"FROM-AGENT"}}'
say "$agent"; lacks "$(system)" "FROM-AGENT" "an agent can't write them by itself"; lacks "$(sent | jq -c '[.tools[].name]')" "prompt__write" "and isn't offered to"
me -d "{\"at\":\"roam\",\"who\":\"agent/$id\",\"role\":\"admin\"}" $url/api/people/role > /dev/null
say "$agent"; want "$(system)" "FROM-AGENT" "an agent that is admin keeps one, and has it from its next step on"
want "$(me -d "{\"at\":\"$id\"}" $url/api/people/shared | jq -c '[.private,(.people[]|select(.who|startswith("agent/"))|.name)]')" '[true,"hello"]' "its chat is private"
want "$(me -d "{\"at\":\"$id\",\"on\":false}" $url/api/people/private)" "stays private" "as long as it has that role"

# Which files are used. All of Roam has a setting, and a place can have its own.
used() { ask here null | jq -c --arg what "$1" '.used[]|select(.what==$what)|[.at,.home,.project]'; }
want "$(used agents)" '["roam",true,true]' "both are used from the start"
ask set '{"what":"agents","at":"roam","home":true,"project":false}' > /dev/null; ask set "{\"what\":\"template\",\"at\":\"$id\",\"home\":false,\"project\":false}" > /dev/null
say "/review x"; lacks "$(system)" "TOP-RULES" "the project's AGENTS.md files aren't used"; want "$(system)" "HOME-RULES" "the home folder's are"; want "$(last)" "/review x" "saved prompts are off in this chat"
want "$(used template)$(used agents)" "[\"$id\",false,false][\"roam\",true,false]" "the page sees where that is set"
ask set '{"what":"agents","at":"roam","home":true,"project":true}' > /dev/null; ask set "{\"what\":\"template\",\"at\":\"$id\",\"home\":true,\"project\":false}" > /dev/null
say "/review x"; want "$(system)" "TOP-RULES" "and used again"; want "$(last)" "far review" "the home folder's saved prompt, when the nearer one isn't used"
one=$(ask here null | jq -r '.used[]|select(.what=="template").thing'); me -d "{\"thing\":\"$one\"}" $url/api/ask/things/delete > /dev/null; want "$(used template)" '["roam",true,true]' "as further up again"
seed=$(ask here null | jq -r '.used[]|select(.what=="skill").thing'); want "$(me -d "{\"thing\":\"$seed\"}" $url/api/ask/things/delete)" "comes with its plugin and stays" "the one of all of Roam stays"
me -d "{\"thing\":\"$seed\",\"at\":\"$id\"}" $url/api/ask/things/hide > /dev/null; say x; lacks "$(system)" "Cut a release" "disabled in a chat, no skill is offered"
me -d "{\"thing\":\"$seed\",\"at\":\"$id\"}" $url/api/ask/things/show > /dev/null

# A place can have several instructions, and any can be disabled further down.
more=$(ask make-instructions '{"at":"roam","name":"House","input":{"text":"SECOND-TEXT"}}' | jq -r .)
say x; want "$(system)" 'for="all chats" name="House"' "one more, with its name"
want "$(system)" "SECOND-TEXT" "it adds up"; want "$(system)" "FROM-AGENT" "with the first"
me -d "{\"thing\":\"$more\",\"at\":\"$id\"}" $url/api/ask/things/hide > /dev/null; say x; lacks "$(system)" "SECOND-TEXT" "disabled in one chat"; say x "$other"; want "$(system "$other")" "SECOND-TEXT" "and not in another"
ask write "{\"at\":\"roam\",\"thing\":\"$more\",\"text\":\"\"}" > /dev/null; want "$(ask here null | jq -c '[.told[].text]')" '["FROM-AGENT","FOR-ONE"]' "an empty text deletes them"

# Someone who may only write still gets saved prompts, and an editor of one chat can't change what holds for all.
link=$(me -d "{\"at\":\"$id\",\"role\":\"participant\",\"uses\":1}" $url/api/people/invite | jq -r .path); both=${link#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Kim\"}" $url/api/join
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' -H "X-Roam-At: $id" -d "$2" $url/api/$1; }
kim sessions/$id/say '{"text":"/review kims.txt"}'; rest "$id"; want "$(last)" "NEAR review of kims.txt." "for someone who may only write"
me -d "{\"at\":\"$id\",\"who\":\"person/$(kim people/me '{}' | jq -r .id)\",\"role\":\"editor\"}" $url/api/people/role > /dev/null
want "$(kim ask/prompt/write '{"at":"roam","text":"KIM"}')" "nothing here" "an editor of one chat can't change it for all"
want "$(kim ask/prompt/write "{\"at\":\"$id\",\"text\":\"KIM\"}")" null "but can there"
echo "prompt: ok"
