#!/usr/bin/env bash
# Tries sessions on another computer. It is an SSH server on this one, which sets WHERE=far for what runs through it.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
ssh-keygen -q -t ed25519 -N '' -f "$work/host"; ssh-keygen -q -t ed25519 -N '' -f "$work/other"
: > "$work/auth"; chmod 600 "$work/auth"
far_port=$(free_port); closed=$(free_port)
far() { printf '%s\n' "Port $far_port" "ListenAddress 127.0.0.1" "HostKey $1" "AuthorizedKeysFile $work/auth" "PasswordAuthentication no" "KbdInteractiveAuthentication no" "StrictModes no" "SetEnv WHERE=far XDG_CACHE_HOME=$work/cache" "PidFile none" > "$work/conf"; /usr/sbin/sshd -D -f "$work/conf" 2> /dev/null & sshd=$!; up $far_port; }
far "$work/host"
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
bin/server $port 2> "$work/err" & server=$!
trap 'kill $model $server $sshd 2>/dev/null; for f in "$work"/data/plugin-data/terminals/*.json; do pkill -f "keep $(basename "$f" .json).sock" || true; done; pkill -f "ssh.*$work" || true; rm -rf "$work" || true' EXIT
up $model_port; up $port
url=http://127.0.0.1:$port
token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: ${3:-roam}" -d "$2" $url/api/ask/$1; }

want "$(ask computers/add '{"name":"box","address":"-oProxyCommand=touch /tmp/x"}')" "isn't an address" "an option of ssh in place of an address"
want "$(ask computers/add "{\"name\":\"box\",\"address\":\"127.0.0.1\",\"port\":$closed}")" "Nothing answers" "a computer without SSH"
want "$(ask computers/list null)" '"computers":[]' "neither is kept"
box=$(ask computers/add "{\"name\":\"box\",\"address\":\"127.0.0.1\",\"user\":\"$(id -un)\",\"port\":$far_port}" | jq -r .)
want "$(ask computers/test "{\"thing\":\"$box\"}")" "isn't trusted yet" "a host key nobody trusted"
seen=$(ask computers/list null | jq -r '.computers[0].seen')
want "$(ssh-keygen -lf "$work/host.pub")" "$seen" "the fingerprint is the real one"
want "$(ask computers/trust "{\"thing\":\"$box\",\"seen\":\"SHA256:other\"}")" "changed since" "trusting another key than the one shown"
want "$(ask computers/trust "{\"thing\":\"$box\",\"seen\":\"$seen\"}")" null "trusting it"
want "$(ask computers/test "{\"thing\":\"$box\"}")" "doesn't let Roam sign in" "without Roam's key there"
ask computers/list null | jq -r .key > "$work/auth"
want "$(ask computers/test "{\"thing\":\"$box\"}")" "It works: $(uname -sm)" "with it"

repo="$work/it's a repo"; mkdir "$repo"; echo one > "$repo/a.txt"
want "$(me -d "{\"cwd\":\"/no/such\",\"on\":\"$box\"}" $url/api/sessions)" "does not exist on box" "a folder that isn't there"
want "$(me -d '{"on":"77"}' $url/api/sessions)" "was removed" "a computer that isn't there"
shop=$(ask chats/make-project '{"name":"Shop","at":"roam"}' | jq -r .); ask things/move "{\"thing\":\"$box\",\"to\":\"$shop\"}" > /dev/null
want "$(me -d "{\"cwd\":\"$repo\",\"on\":\"$box\"}" $url/api/sessions)" "box can't be used here" "one that is only for a project"
ask things/move "{\"thing\":\"$box\",\"to\":\"roam\"}" > /dev/null; ask things/rename "{\"thing\":\"$box\",\"name\":\"Box\"}" > /dev/null; want "$(ask computers/list null)" '"name":"Box"' "it is renamed as any thing"; ask things/rename "{\"thing\":\"$box\",\"name\":\"box\"}" > /dev/null
id=$(me -d "$(jq -nc --arg cwd "$repo" --arg on "$box" '{$cwd,$on}')" $url/api/sessions | jq -r .id)
want "$(me $url/api/sessions)" '"on":"box"' "the page hears where it works"
want "$(ask computers/list null "$id")" '"address":"127.0.0.1"' "who manages Roam sees all of it, also with a session on screen"
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
rest() { soon 60 [ ! -e "$work/data/sessions/$id/1/working" ]; } # until the agent is done
log() { me $url/api/sessions/$id/log/0; }
results() { log | jq -c 'select(.kind=="result" and .tool!="codemode")' | tail -"$1"; }
say $'RUN {"name":"bash","input":{"command":"echo at-$WHERE; pwd; exit 3"}}\nTHEN\nRUN {"name":"write","input":{"path":"b.txt","content":"it\'s $HOME\\n"}}\nTHEN\nRUN {"name":"edit","input":{"path":"b.txt","old":"it\'s","new":"é"}}\nTHEN\nRUN {"name":"read","input":{"path":"b.txt"}}\nTHEN\nRUN {"name":"bash","input":{"command":"echo at-$WHERE.","at_roam":true}}'
rest
want "$(results 5)" "at-far" "a command runs there"; want "$(results 5)" "it's a repo" "in its folder"; want "$(results 5)" "command failed: code(3)" "and its failure is told"
want "$(results 2)" 'é $HOME' "a file is written, changed and read there"
want "$(results 1)" '"text":"at-.\n"' "and Roam's own computer is still in reach"
chmod 750 "$repo/b.txt"; say 'RUN {"name":"edit","input":{"path":"b.txt","old":"é","new":"e"}}'; rest
want "$(rights "$repo/b.txt")" 750 "an edited file keeps its rights"
# What someone attaches goes there with the message, and names are found among its files.
file=$(me --data-binary $'over there\n' "$url/api/uploads/no%20te.txt" | jq -r .file); me -d "$(jq -nc --arg f "$file" --arg r "$repo" '{text:"See @a.txt",files:[$f],mentions:[{kind:"files/file",label:"a.txt",of:{path:($r+"/a.txt")}},{kind:"files/file",label:"it",of:{path:$r}}]}')" $url/api/sessions/$id/say; rest
got=$(jq -c '.messages[-1].content' "$work/data/sessions/$id/1/request.json"); want "$got" "$work/cache/roam/uploads/$id/$file" "an attached file is copied there"; want "$got" 'over there\n\n</mention>' "and read there"; want "$got" 'label=\"a.txt\">\none\n\n</mention>' "a named file is read there"; want "$got" 'label=\"it\">\na.txt\nb.txt\n</mention>' "and a folder"
want "$(cat "$work/cache/roam/uploads/$id/$file")" "over there" "it is there for the agent"
want "$(ask mentions/search '{"text":"a.t"}' "$id")" '"kind":"files/file","label":"a.txt","of":{"path":"'"$repo/a.txt"'"}' "names of its files"
say 'RUN {"name":"bash","input":{"command":"sleep 71.'$port' & sleep 72.'$port'"}}'
soon 30 pgrep -f "^sleep 72.$port"; pgrep -f "^sleep 7[12].$port" > /dev/null || { echo "FAIL: it did not start there"; exit 1; }
me -d '{}' $url/api/sessions/$id/stop
ended() { ! pgrep -f "^sleep 7[12].$port"; }; soon 10 ended
if pgrep -lf "^sleep 7[12].$port"; then echo "FAIL: Stop left programs running there"; pkill -f "^sleep 7[12].$port"; exit 1; fi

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
window=$(ask terminals/start "$(jq -nc --arg cwd "$repo" '{$cwd}')" "$id" | jq -r .id)
screen() { ask terminals/screen "\"$window\"" "$id"; }; prompted() { screen | grep -qE '"t":"[^" ]'; }; soon 30 prompted
ask terminals/keys "{\"id\":\"$window\",\"keys\":[{\"text\":\"echo t-\$WHERE; pwd\"},{\"key\":\"Enter\"}],\"cols\":120,\"rows\":20}" "$id" > /dev/null
comes screen 't-far' "a terminal there"; comes screen "it's a repo" "in the folder"

# What the agent is told is read there too.
echo THERE-RULES > "$repo/AGENTS.md"; mkdir -p "$repo/.pi/prompts"; echo 'say $1' > "$repo/.pi/prompts/greet.md"
want "$(ask prompt/here null "$id" | jq -c '[.docs[]|select(.from=="project")|.path[-9:]]')" '["AGENTS.md","/greet.md"]' "AGENTS.md and saved prompts there"
say "/greet you"; rest; want "$(cat "$work/data/sessions/$id/1/request.json")" THERE-RULES "the agent gets its AGENTS.md"; want "$(log)" '"kind":"given","text":"say you' "and a saved prompt filled in"

# Who may use it.
ask computers/agents "{\"thing\":\"$box\",\"on\":false}" > /dev/null
say 'RUN {"name":"bash","input":{"command":"touch forbidden"}}'; rest
want "$(results 1)" "Agents may not work" "agents kept off"; [ ! -e "$repo/forbidden" ] || { echo "FAIL: it ran anyway"; exit 1; }
want "$(ask files/list "$(path "$repo/")" "$id")" a.txt "people still use it"
ask computers/agents "{\"thing\":\"$box\",\"on\":true}" > /dev/null

# Subagents. One works where its chat does, or on another computer than it.
where() { jq -nc --arg name "$1" --argjson more "$2" '"RUN " + ({name: "subagents__spawn", input: ({$name, wait: true, task: "RUN {\"name\":\"bash\",\"input\":{\"command\":\"echo at-$WHERE; pwd\"}}"} + $more)} | tojson)' | jq -r .; }
nothing='{}'
say "$(where same "$nothing")
THEN
$(where near "{\"location\":{\"folder\":\"$work\",\"machine\":\"roam\"}}")"; rest
said() { me $url/api/sessions/$id.$1/log/0 | jq -r 'select(.kind=="result").text'; }
want "$(said 2)" "at-far" "a subagent works on its chat's computer"; want "$(said 2)" "it's a repo" "and in its folder"
want "$(said 3)" "at-
" "or on Roam's own"; want "$(me $url/api/sessions | jq -c --arg id "$id" '.[]|select(.id==$id)|[.on, .others[].on]')" '["box","",""]' "lists say where"
far=$id; id=$(me -d "{\"cwd\":\"$work\"}" $url/api/sessions | jq -r .id)
say "$(where away "$(jq -nc --arg folder "$repo" '{location: {$folder, machine: "box"}}')")
$(where lost '{"location":{"folder":"/no/such","machine":"box"}}')
$(where nowhere '{"location":{"folder":"/","machine":"moon"}}')"; rest
want "$(said 2)" "at-far" "one of a chat here works there"; want "$(results 3)" "There is no folder /no/such on box" "a folder that isn't there"; want "$(results 3)" "There is no computer moon" "nor a computer"
id=$far

# Another host key at the same address.
kill $sshd; wait $sshd 2> /dev/null || true; ssh -S "$work/data/run/ssh-$box" -O exit x 2> /dev/null || true; far "$work/other"
say 'RUN {"name":"bash","input":{"command":"echo x"}}'; rest
want "$(results 1)" "another host key" "a changed host key is refused"
ask computers/look "{\"thing\":\"$box\"}" > /dev/null
want "$(ask computers/list null | jq -r '.computers[0]|.shown != .seen')" true "and both are shown"
ask things/delete "{\"thing\":\"$box\"}" > /dev/null
say 'RUN {"name":"bash","input":{"command":"touch here"}}'; rest
want "$(results 1)" "was removed" "a session of a removed computer"; [ ! -e here ] && [ ! -e "$HOME/here" ] || { echo "FAIL: it ran on Roam's computer"; exit 1; }
echo "computers: ok"
