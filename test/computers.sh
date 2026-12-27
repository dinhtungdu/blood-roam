#!/usr/bin/env bash
# Tries sessions on another computer. It is an SSH server on this one, which sets WHERE=far for what runs through it.
set -euo pipefail
cd "$(dirname "$0")/.."
port=8794
work=$(mktemp -d)
sed 's/:1"/:8093"/g' test/models.json > "$work/models.json"
python3 test/model.py 8093 & model=$!
ssh-keygen -q -t ed25519 -N '' -f "$work/host"; ssh-keygen -q -t ed25519 -N '' -f "$work/other"
: > "$work/auth"; chmod 600 "$work/auth"
far() { printf '%s\n' "Port 2293" "ListenAddress 127.0.0.1" "HostKey $1" "AuthorizedKeysFile $work/auth" "PasswordAuthentication no" "KbdInteractiveAuthentication no" "StrictModes no" "SetEnv WHERE=far" "PidFile none" > "$work/conf"; /usr/sbin/sshd -D -f "$work/conf" 2> /dev/null & sshd=$!; sleep 0.5; }
far "$work/host"
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:8093 ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server $sshd 2>/dev/null; for f in "$work"/data/plugin-data/terminals/*.json; do pkill -f "keep $(basename "$f" .json).sock" || true; done; pkill -f "ssh.*$work" || true; rm -rf "$work"' EXIT
sleep 1.5
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: ${3:-roam}" -d "$2" $url/api/ask/$1; }

want "$(ask computers/add '{"name":"box","address":"-oProxyCommand=touch /tmp/x"}')" "isn't an address" "an option of ssh in place of an address"
want "$(ask computers/add '{"name":"box","address":"127.0.0.1","port":2294}')" "Nothing answers" "a computer without SSH"
want "$(ask computers/list null)" '"computers":[]' "neither is kept"
box=$(ask computers/add "{\"name\":\"box\",\"address\":\"127.0.0.1\",\"user\":\"$(id -un)\",\"port\":2293}" | jq -r .)
want "$(ask computers/test "{\"id\":\"$box\"}")" "isn't trusted yet" "a host key nobody trusted"
seen=$(ask computers/list null | jq -r '.computers[0].seen')
want "$(ssh-keygen -lf "$work/host.pub")" "$seen" "the fingerprint is the real one"
want "$(ask computers/trust "{\"id\":\"$box\",\"seen\":\"SHA256:other\"}")" "changed since" "trusting another key than the one shown"
want "$(ask computers/trust "{\"id\":\"$box\",\"seen\":\"$seen\"}")" null "trusting it"
want "$(ask computers/test "{\"id\":\"$box\"}")" "doesn't let Roam sign in" "without Roam's key there"
ask computers/list null | jq -r .key > "$work/auth"
want "$(ask computers/test "{\"id\":\"$box\"}")" "It works: Linux" "with it"

repo="$work/it's a repo"; mkdir "$repo"; echo one > "$repo/a.txt"
want "$(me -d "{\"cwd\":\"/no/such\",\"on\":\"$box\"}" $url/api/sessions)" "does not exist on box" "a folder that isn't there"
want "$(me -d '{"on":"77"}' $url/api/sessions)" "was removed" "a computer that isn't there"
id=$(me -d "$(jq -nc --arg cwd "$repo" --arg on "$box" '{$cwd,$on}')" $url/api/sessions | jq -r .id)
want "$(me $url/api/sessions)" '"on":"box"' "the page hears where it works"
want "$(ask computers/list null "$id")" '"address":"127.0.0.1"' "who manages Roam sees all of it, also with a session on screen"
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
log() { me $url/api/sessions/$id/log/0; }
results() { log | jq -c 'select(.kind=="result")' | tail -"$1"; }
say $'RUN {"name":"bash","input":{"command":"echo at-$WHERE; pwd; exit 3"}}\nRUN {"name":"write","input":{"path":"b.txt","content":"it\'s $HOME\\n"}}\nRUN {"name":"edit","input":{"path":"b.txt","old":"it\'s","new":"é"}}\nRUN {"name":"read","input":{"path":"b.txt"}}\nRUN {"name":"bash","input":{"command":"echo at-$WHERE.","at_roam":true}}'
sleep 4
want "$(results 5)" "at-far" "a command runs there"; want "$(results 5)" "it's a repo" "in its folder"; want "$(results 5)" "command failed: code(3)" "and its failure is told"
want "$(results 2)" 'é $HOME' "a file is written, changed and read there"
want "$(results 1)" '"text":"at-.\n"' "and Roam's own computer is still in reach"
chmod 750 "$repo/b.txt"; say 'RUN {"name":"edit","input":{"path":"b.txt","old":"é","new":"e"}}'; sleep 2
want "$(stat -c %a "$repo/b.txt")" 750 "an edited file keeps its rights"
say 'RUN {"name":"bash","input":{"command":"sleep 71 & sleep 72"}}'
sleep 2; pgrep -f '^sleep 7[12]' > /dev/null || { echo "FAIL: it did not start there"; exit 1; }
me -d '{}' $url/api/sessions/$id/stop; sleep 0.7
if pgrep -af '^sleep 7[12]'; then echo "FAIL: Stop left programs running there"; pkill -f '^sleep 7[12]'; exit 1; fi

# Files, Git and terminals of that session.
path() { jq -nc --arg p "$1" '$p'; }
want "$(ask files/list "$(path "$repo/")" "$id")" '"name":"a.txt","dir":false,"size":4' "its files"
want "$(ask files/read "$(path "$repo/a.txt")" "$id")" '"text":"one\n"' "a file"
want "$(ask files/read "$(path "$repo/none")" "$id")" "No such file" "a file that isn't there"
want "$(me "$url/api/raw$(jq -rn --arg p "$repo/a.txt" '$p|split("/")|map(@uri)|join("/")')?at=$id")" one "a download"
want "$(ask changes/stack "$(path "$repo")" "$id")" "not in a Git repository" "a folder without Git"
git -C "$repo" init -qb main; git -C "$repo" add -A; git -C "$repo" -c user.name=a -c user.email=a@b.c commit -qm First; echo two >> "$repo/a.txt"; echo new > "$repo/c d.txt"
want "$(ask changes/stack "$(path "$repo")" "$id")" '"dirty":2,"commits":[{' "changed files"
want "$(ask changes/diff "$(path "work$repo")" "$id")" '+two' "a change"; want "$(ask changes/diff "$(path "work$repo")" "$id")" '+new' "a new file"
window=$(ask terminals/open "$(jq -nc --arg cwd "$repo" --arg session "$id" '{$session,$cwd}')" "$id" | jq -r .id)
sleep 2; ask terminals/keys "{\"id\":\"$window\",\"keys\":[{\"text\":\"echo t-\$WHERE; pwd\"},{\"key\":\"Enter\"}],\"cols\":120,\"rows\":20}" "$id" > /dev/null; sleep 1
want "$(ask terminals/screen "\"$window\"" "$id")" 't-far' "a terminal there"; want "$(ask terminals/screen "\"$window\"" "$id")" "it's a repo" "in the folder"

# What the agent is told is read there too.
echo THERE-RULES > "$repo/AGENTS.md"; mkdir -p "$repo/.pi/prompts"; echo 'say $1' > "$repo/.pi/prompts/greet.md"
want "$(ask prompt/here null "$id" | jq -c '[.docs[]|select(.from=="project")|.path[-9:]]')" '["AGENTS.md","/greet.md"]' "AGENTS.md and saved prompts there"
say "/greet you"; sleep 2; want "$(cat "$work/data/sessions/$id/request.json")" THERE-RULES "the agent gets its AGENTS.md"; want "$(log)" '"kind":"given","text":"say you' "and a saved prompt filled in"

# Who may use it.
ask computers/agents "{\"id\":\"$box\",\"on\":false}" > /dev/null
say 'RUN {"name":"bash","input":{"command":"touch forbidden"}}'; sleep 2
want "$(results 1)" "Agents may not work" "agents kept off"; [ ! -e "$repo/forbidden" ] || { echo "FAIL: it ran anyway"; exit 1; }
want "$(ask files/list "$(path "$repo/")" "$id")" a.txt "people still use it"
ask computers/agents "{\"id\":\"$box\",\"on\":true}" > /dev/null

# Another host key at the same address.
kill $sshd; ssh -S "$work/data/run/ssh-$box" -O exit x 2> /dev/null || true; sleep 0.5; far "$work/other"
say 'RUN {"name":"bash","input":{"command":"echo x"}}'; sleep 2
want "$(results 1)" "another host key" "a changed host key is refused"
ask computers/look "{\"id\":\"$box\"}" > /dev/null
want "$(ask computers/list null | jq -r '.computers[0]|.shown != .seen')" true "and both are shown"
ask computers/remove "{\"id\":\"$box\"}" > /dev/null
say 'RUN {"name":"bash","input":{"command":"touch here"}}'; sleep 2
want "$(results 1)" "was removed" "a session of a removed computer"; [ ! -e here ] && [ ! -e "$HOME/here" ] || { echo "FAIL: it ran on Roam's computer"; exit 1; }
echo "computers: ok"
