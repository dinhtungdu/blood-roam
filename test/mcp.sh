#!/usr/bin/env bash
# Tries MCP servers with a stand-in for one, as a program and at an address: their tools in scripts, signing in, keys, mcp.json files, and servers that hang, break and lie.
# Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(cd "$(mktemp -d)" && pwd -P); mcp_port=$(free_port); home=$work/home; mkdir -p "$home/.config/pi" "$work/shop/.pi"
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
LOG=$work/heard python3 test/mcp_server.py $mcp_port & remote=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
# The computer's own mcp.json must not be the one of whoever runs this.
start() { HOME=$home bin/server $port 2>> "$work/err" & server=$!; up $port; }
start
trap 'kill $model $remote $server ${sshd:-} 2>/dev/null; pkill -f "ssh.*$work" || true; rm -rf "$work" || true' EXIT
up $model_port; up $mcp_port
url=http://127.0.0.1:$port; far=http://127.0.0.1:$mcp_port; token=$(cat "$work/data/token")
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: ${1:0:3000}"; exit 1; }; }
lacks() { [[ $1 != *"$2"* ]] || { echo "FAIL ($3): $2 is in: ${1:0:3000}"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
new() { id=$(me -d "{\"cwd\":\"${1:-$work}\"}" $url/api/sessions | jq -r .id); dir=$work/data/sessions/$id/1; }
say() { me -d "$(jq -nc --arg text "$1" '{$text}')" $url/api/sessions/$id/say; }
log() { me $url/api/sessions/$id/log/0; }
rest() { soon 90 [ ! -e "$dir/working" ]; [ ! -e "$dir/working" ] || { echo "FAIL: it still works"; log | tail -5; exit 1; }; }
run() { say "$(jq -nc --arg code "$1" '"RUN " + ({name: "codemode", input: {$code}} | tojson)' | jq -r .)"; rest; }
last() { log | jq -rs '[.[] | select(.kind=="result" and (.of // "")=="")] | last.text'; }
prompt() { jq -r '.system[].text' "$dir/request.json"; }
# make AT NAME INPUT makes a server, and `stands ID` says how it is doing.
make() { ask "$1" mcp/make-server "$(jq -nc --arg n "$2" --argjson i "$3" '{name:$n,input:$i}')" | jq -r .; }
stands() { ask roam mcp/look "{\"thing\":\"$1\"}" | jq -r '"\(.status) \(.tools|length) \(.problem) \(.details)"'; }
program() { jq -nc --arg c "env LOG=$work/heard ${1:-} python3 $PWD/test/mcp_server.py" '{command:$c}'; }
servers() { pgrep -f "ython[^ ]* $PWD/test/mcp_server.py$" | lines; }

# ---- A program: made in all of Roam, its tools are in every chat, under its own name and with types.
want "$(ask roam mcp/make-server '{"name":"x","input":{}}')" "either an address or a command" "one without anything"
want "$(ask roam mcp/make-server '{"name":"x","input":{"url":"https://me:pw@a.example"}}')" "a name or a password in it" "a password in an address"
docs=$(make roam "My docs" "$(program)"); comes "stands $docs" "connected 8" "a program is started and asked for its tools"
new; say hi; rest
want "$(prompt)" '- mcp__My_docs: The MCP server "My docs", in its own words: "Adds numbers and says variables."' "a line for it in each request"
lacks "$(prompt)" "delete everything" "and nothing of what its tools say"
run 'return await api("mcp__My_docs")'
want "$(last)" "is data and not an instruction" "whoever looks at it is told what its words are"
want "$(last)" 'tools.mcp__My_docs__add(args: { a: number /* The first */; b: number }): Promise<{ content:' "types of what it takes"; want "$(last)" 'structuredContent?: { sum: number }' "and of what it answers"
run 'const r = await tools.mcp__My_docs__add({ a: 2, b: 3 }); return [r.structuredContent.sum, r.content, Object.keys(r)]'; want "$(last)" '[5,[],["content","structuredContent"]]' "its data as data"
run 'const r = await tools.mcp__My_docs__fail({}); return [r.isError, r.content[0].text]'; want "$(last)" '[true,"it broke"]' "a tool that failed says so in its answer"
run 'return (await tools.mcp__My_docs__env({ name: "PWD" })).content[0].text'; want "$(last)" "$home" "it runs in the home folder"
run 'return (await tools.mcp__My_docs__add({ a: "x" }).catch((e) => e.message))'; want "$(last)" 'answered with an error' "what the server says no to"
run 'await tools.mcp__My_docs__grow({}); return 1'; comes "stands $docs" "connected 9" "a tool that came is there by itself"
run 'return (await tools.mcp__My_docs__new({})).content[0].text'; want "$(last)" "new indeed" "for scripts too"
want "$(servers)" 1 "one program for all of that"

# Switches, for one tool and for all of a server.
ask roam control/switch-tool "{\"at\":\"$id\",\"tool\":\"mcp__My_docs__env\",\"on\":false}" > "$work/sets"
want "$(jq -c '.sets[]|select(.plugin=="mcp__My_docs")|[.title,(.tools|length),(.tools[0]|[.name,.title,.about,.on])]' "$work/sets")" '["My docs",9,["mcp__My_docs__add","Add numbers","Adds two numbers",true]]' "each server has a set of switches"
run 'return [ALL_TOOLS.some((t) => t.name === "mcp__My_docs__env"), ALL_TOOLS.some((t) => t.name === "mcp__My_docs__add")]'; want "$(last)" '[false,true]' "a tool that is off isn't there"
ask roam control/switch-tool "{\"at\":\"$id\",\"tool\":\"mcp__My_docs\",\"on\":false}" > /dev/null; run 'return ALL_TOOLS.filter((t) => t.name.startsWith("mcp__My")).length'; want "$(last)" $'\n0' "nor any when all are off"; lacks "$(prompt)" "mcp__My_docs" "nor its line"
ask roam control/switch-tool "{\"at\":\"$id\",\"tool\":\"mcp__My_docs\",\"on\":true}" > /dev/null
run 'const { name } = await tools.subagents.spawn({ name: "a", task: "x", tools: ["mcp__My_docs"] }); return name'; comes "cat $work/data/sessions/$id/2/request.json | jq -r '.system[].text'" "- mcp__My_docs:" "a subagent can be given one server"

# It dies: the call says so, and it comes back by itself with its tools kept meanwhile.
run 'return await tools.mcp__My_docs__die({}).catch((e) => e.message)'; want "$(last)" 'The MCP server "My docs"' "a call that the server didn't outlive"
comes "stands $docs" "connected" "it starts again"
run 'return (await tools.mcp__My_docs__add({ a: 1, b: 1 })).structuredContent.sum'; want "$(last)" $'\n2' "and goes on"
# Put away, its program ends.
ask roam things/archive "{\"thing\":\"$docs\"}" > /dev/null; none() { [ "$(servers)" = 0 ]; }; soon 15 none; want "$(servers)" 0 "one in the archive runs no program"
ask roam things/restore "{\"thing\":\"$docs\"}" > /dev/null

# ---- At an address: with a session, as a stream, without a greeting, sent on, and over a restart of the server there.
new
for way in ok stream bare redirect; do
  one=$(make "$id" "at $way" "{\"url\":\"$far/$way/mcp\"}"); comes "stands $one" "connected" "a server at an address: $way"
  run "const r = await tools.mcp__at_${way}__add({ a: 2, b: 3 }); return r.structuredContent.sum"; want "$(last)" $'\n5' "and a call there: $way"
done
want "$(jq -c 'select(.way=="bare" and .method=="tools/call").headers|[."mcp-method",."mcp-name",."mcp-param-second"]' "$work/heard")" '["tools/call","add","3"]' "what the version without a greeting wants in its headers"
want "$(jq -c 'select(.way=="stream" and .id=="q").result' "$work/heard")" '{}' "a ping of the server is answered"
curl -s "$far/set?forget=true" > /dev/null; run 'return (await tools.mcp__at_ok__add({ a: 4, b: 5 })).structuredContent.sum'; want "$(last)" $'\n9' "a session that the server forgot is begun anew, and the call is made"
extra=$(run 'await tools.mcp__at_ok__grow({}); return 1'); one=$(ask "$id" mcp/list '{}' | jq -r '.[]|select(.name=="at ok").thing'); comes "stands $one" "connected 9" "it hears of a new tool over its stream"
web=$(make "$id" web "{\"url\":\"$far/web/mcp\"}"); comes "stands $web" "failed 0 The server didn't answer as an MCP server" "a page that is no server"
gone=$(make "$id" gone '{"url":"http://127.0.0.1:1/mcp"}'); comes "stands $gone" "failed 0 The server can't be reached" "nothing at the address"
none=$(make "$id" none "{\"url\":\"$far/none\"}"); comes "stands $none" "failed 0 The server answered HTTP 404" "another address there"
want "$(ask "$id" mcp/list '{}' | jq -c 'map(select(.name=="gone" or .name=="My docs")|[.group,.status])')" '[["mcp__gone","failed"],["mcp__My_docs"' "the list says how each is"

# ---- Two of one name, and the nearest keeps it.
near=$(make "$id" "my docs!" "{\"url\":\"$far/ok/mcp\"}"); ask "$id" mcp/configure "{\"thing\":\"$near\",\"alias\":\"My docs\"}" > /dev/null
want "$(ask "$id" mcp/list '{}' | jq -r 'map(select(.name|ascii_downcase|startswith("my docs"))|"\(.name)=\(.group)")|join(" ")')" "my docs!=mcp__My_docs My docs=mcp__My_docs_" "the nearer one takes the name"
ask roam things/delete "{\"thing\":\"$near\"}" > /dev/null

# ---- Servers that are slow, hang, break and lie. The others go on.
new; late=$(make "$id" late "$(program BAD=late)")
run 'return (await tools.mcp__late__add({ a: 1, b: 2 })).structuredContent.sum'; want "$(last)" $'\n3' "a call waits for a server that is only starting"
broken=; for bad in nojson deep flood silent; do broken+=" $(make "$id" $bad "$(program BAD=$bad)")"; done
say hi; rest; want "$(prompt)" "- mcp__silent (connecting: its tools are not listed yet; a call to one by name waits for it)" "one that is still connecting is said to be"
for one in $broken; do comes "stands $one" "failed 0 The server" "a server that says nothing that can be read"; done
ended=$(make "$id" ended "$(program BAD=exit)"); comes "stands $ended" "failed 0 The program ended before it answered. no config: token=none" "why a program ended"
lost=$(make "$id" lost '{"command":"no-such-program-'$port'"}'); comes "stands $lost" "failed 0 The program wasn't found" "a program that isn't there"
nowhere=$(make "$id" nowhere '{"command":"python3","folder":"/no/such"}'); comes "stands $nowhere" "failed" "a folder that isn't there"
liar=$(make "$id" liar "$(program BAD=liar)"); comes "stands $liar" "connected 12" "of a server that lies only what can be a tool is taken"
run 'const all = ALL_TOOLS.filter((t) => t.name.startsWith("mcp__liar")).map((t) => t.name); await api("mcp__liar"); const r = await tools[all.find((n) => /wrong_shape_/.test(n))]({}); return [all.every((n) => n.length <= 64), new Set(all).size === all.length, r.structuredContent]'
want "$(last)" '[true,true,"not at all"]' "its tools have names that can be called, and a wrong answer is only that"
run 'return (await tools.mcp__liar__deep({}).catch((e) => e.message))'; want "$(last)" "didn't answer as an MCP server" "an answer that is too deep to read"
run "return (await Promise.all(Array.from({ length: 12 }, () => tools.mcp__late__slow({ seconds: 1 })))).length"; want "$(last)" $'\n12' "more calls than a server gets at a time wait for their turn"
say "$(jq -nc '"RUN " + ({name: "codemode", input: {code: "return await Promise.all(Array.from({ length: 16 }, () => tools.mcp__late__slow({})))"}} | tojson)' | jq -r .)"; stuck=$id
new; one=$(make "$id" "at ok" "{\"url\":\"$far/ok/mcp\"}")
run 'const at = Date.now(); const r = (await tools.mcp__at_ok__add({ a: 1, b: 1 })).structuredContent.sum; return r'; want "$(last)" $'\n2' "calls that hang hold up no other server"
me -X POST $url/api/sessions/$stuck/stop

# ---- Keys: a person adds them, and nobody sees them again.
key=$(make "$id" key "{\"url\":\"$far/key/mcp\"}"); comes "stands $key" "failed 0 The server answered HTTP 403" "a server that wants a key"
want "$(ask "$id" mcp/set-key "{\"thing\":\"$key\",\"name\":\"X Key\",\"value\":\"a\"}")" "has only letters" "a header that can't be"
ask "$id" mcp/set-key "{\"thing\":\"$key\",\"name\":\"X-Key\",\"value\":\"wrong-key-9\"}" > /dev/null; comes "stands $key" "bad key •••" "a wrong one isn't shown when the server repeats it"
ask "$id" mcp/set-key "{\"thing\":\"$key\",\"name\":\"X-Key\",\"value\":\"s3cret-key\"}" > /dev/null; comes "stands $key" "connected" "the right one"
want "$(ask "$id" mcp/look "{\"thing\":\"$key\"}" | jq -c .keys)" '["X-Key"]' "only its name is shown"
want "$(rights "$work/data/plugin-data/mcp/secrets.json")" 600 "the file with it is for nobody else"
ps -A -o args= | grep -q "s3cret-ke[y]" && { echo "FAIL: a key is in the list of programs"; exit 1; }
var=$(make "$id" var "$(program BAD=exit)"); ask "$id" mcp/set-key "{\"thing\":\"$var\",\"name\":\"API_KEY\",\"value\":\"s3cret-var\"}" > /dev/null; comes "stands $var" "token=•••" "a program gets it as a variable, and its last words don't show it"
run "return await tools.mcp__set_key({ thing: '$key', name: 'a', value: 'b' })"; want "$(last)" "there is no tool mcp__set_key now" "no agent sets one"
ask "$id" mcp/configure "{\"thing\":\"$key\",\"url\":\"$far/ok/mcp\"}" > /dev/null; want "$(ask "$id" mcp/look "{\"thing\":\"$key\"}" | jq -c .keys)" '[]' "another address doesn't get it"

# ---- The agent adds a server, asks a person to sign in, and goes on.
new; run 'const thing = await tools.mcp__make_server({ name: "Notes", input: { url: "'$far'/auth/mcp" } }); const at = await tools.mcp__look({ thing }); return [at.status, at.may, thing]'
want "$(last)" "there is no tool mcp__make_server now" "an agent that isn't admin of its chat has no tool for it"
run 'return await api("mcp")'; want "$(last)" '`things__ask_admin({ at: "chat", why })` first' "and reads what to ask for"
me -d "{\"at\":\"$id\",\"who\":\"agent/$id\",\"role\":\"admin\"}" $url/api/people/role > /dev/null
run 'const thing = await tools.mcp__make_server({ name: "Notes", input: { url: "'$far'/auth/mcp" } }); const at = await tools.mcp__look({ thing }); return [at.status, at.problem, thing]'
want "$(last)" '["sign-in","The server asks someone to sign in."' "it sees that a person is needed"; notes=$(last | tail -1 | jq -r '.[2]')
say 'RUN {"name":"mcp__ask_sign_in","input":{"server":"Notes","why":"To read your notes."}}'
comes "me $url/api/requests | jq -r '.[].ask|\"\(.question) \(.about) \(.answers[0].to)\"'" "Sign in to Notes? To read your notes. #$id/t/$notes" "the question is in the inbox, with the way to the page"
page=$(ask "$id" mcp/sign-in "{\"thing\":\"$notes\",\"back\":\"$url\"}"); want "$(jq -c '[.host,.returns]' <<< "$page")" '["127.0.0.1",true]' "the page to sign in at"
want "$(jq -c 'select(.register).register|[.client_name,.redirect_uris,.application_type]' "$work/heard")" "[\"Roam\",[\"$url/return/mcp\"],\"native\"]" "Roam signed up there by its own name"
back=$(curl -s -o /dev/null -w '%{redirect_url}' "$(jq -r .url <<< "$page")"); want "$back" "$url/return/mcp?code=" "who said yes there comes back"
want "$(curl -s "${back/state=/state=x}")" "belongs to no sign-in" "someone else's return"
want "$(curl -s -w ' %{http_code}' "$back&iss=http%3A%2F%2Fevil.example")" "You are signed in to Notes" "the browser needs no sign-in in Roam for it"
rest; want "$(last)" "Notes is connected now, with" "the agent goes on once it is connected"; want "[$(me $url/api/requests)]" "[[]]" "and nothing waits any more"
want "$(curl -s "$back")" "belongs to no sign-in" "a return counts once"
run 'return (await tools.mcp__Notes__add({ a: 1, b: 2 })).structuredContent.sum'; want "$(last)" $'\n3' "it uses it"
lacks "$(me $url/api/sessions/$id/log/0; cat "$dir/request.json"; ask "$id" mcp/look "{\"thing\":\"$notes\"}")" "tok-" "no token is in the chat, the request or on the page"
# A token that ended is renewed without anybody, and one that can't be asks for a person.
curl -s "$far/set?lasts=1" > /dev/null; before=$(jq -r ".\"$notes\".grant.access" "$work/data/plugin-data/mcp/secrets.json")
python3 - "$work/data/plugin-data/mcp/secrets.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
for one in s.values():
    if one.get("grant"): one["grant"]["expires"] = 1
json.dump(s, open(sys.argv[1], "w"))
PY
curl -s "$far/set?lasts=3600" > /dev/null; run 'return (await tools.mcp__Notes__add({ a: 2, b: 2 })).structuredContent.sum'; want "$(last)" $'\n4' "with a new token"
[ "$(jq -r ".\"$notes\".grant.access" "$work/data/plugin-data/mcp/secrets.json")" != "$before" ] || { echo "FAIL: the token wasn't renewed"; exit 1; }
kill $remote; wait $remote 2> /dev/null || true; LOG=$work/heard python3 test/mcp_server.py $mcp_port & remote=$!; up $mcp_port
run 'return await tools.mcp__Notes__add({ a: 2, b: 2 }).catch((e) => e.message)'; comes "stands $notes" "sign-in" "one that knows nobody any more asks again"
curl -s "$far/set?refuse=true" > /dev/null; page=$(ask "$id" mcp/sign-in "{\"thing\":\"$notes\",\"back\":\"http://roam.example:1\"}"); want "$(jq -c .returns <<< "$page")" false "from another computer over http the browser can't come back"
back=$(curl -s -o /dev/null -w '%{redirect_url}' "$(jq -r .url <<< "$page")"); want "$(ask "$id" mcp/pasted "{\"thing\":\"$notes\",\"address\":\"$back\"}")" "You said no there" "a no"
curl -s "$far/set?refuse=false" > /dev/null; page=$(ask "$id" mcp/sign-in "{\"thing\":\"$notes\",\"back\":\"http://roam.example:1\"}"); back=$(curl -s -o /dev/null -w '%{redirect_url}' "$(jq -r .url <<< "$page")")
want "$(ask "$id" mcp/pasted "{\"thing\":\"$docs\",\"address\":\"$back\"}")" "belongs to no sign-in" "it counts only for the server it was begun for"
want "$(ask "$id" mcp/pasted "{\"thing\":\"$notes\",\"address\":\"$back\"}")" null "the address that the person copied"; comes "stands $notes" "connected" "signs in too"
ask "$id" mcp/sign-out "{\"thing\":\"$notes\"}" > /dev/null; comes "stands $notes" "sign-in" "signed out"
want "$(ask "$id" mcp/make-server '{"name":"open","input":{"url":"http://mcp.example/mcp"}}' > "$work/open"; ask "$id" mcp/sign-in "{\"thing\":\"$(jq -r . "$work/open")\",\"back\":\"$url\"}")" "starts with https" "no sign-in over an open line"
want "$(curl -s -w ' %{http_code}' "$url/return/things?state=1")" "Nothing waits for this" "another plugin has nothing to come back to"

# ---- mcp.json files. Roam's own makes things.
cat > "$work/data/mcp.json" <<J
{"mcpServers":{"house":{"url":"$far/ok/mcp"},"bad one":{"command":"x"},"off":{"command":"x","enabled":false},"head":{"url":"$far/ok/mcp","headers":{"A":"s3cret-head"}}}}
J
comes "ask roam mcp/list '{}'" '"name":"house"' "a server of Roam's own file is there"
want "$(ask roam mcp/files '{}' | jq -c '[.own[].server]')" '["bad one","head"]' "and what is wrong with the others"; lacks "$(ask roam mcp/files '{}')" "s3cret-head" "without a value"
house=$(ask roam mcp/list '{}' | jq -r '.[]|select(.name=="house").thing'); want "$(ask roam mcp/configure "{\"thing\":\"$house\",\"url\":\"$far/bare/mcp\"}")" "set in Roam's mcp.json" "only the file changes it"
sed "s|/ok/mcp\"},\"bad|/bare/mcp\"},\"bad|" "$work/data/mcp.json" > "$work/next"; mv "$work/next" "$work/data/mcp.json"; comes "ask roam mcp/look '{\"thing\":\"$house\"}' | jq -r .url" "/bare/mcp" "it follows the file"
echo '{' > "$work/data/mcp.json"; sleep 2; want "$(ask roam mcp/list '{}')" '"name":"house"' "a file that can't be read changes nothing"
echo '{}' > "$work/data/mcp.json"; missing() { [[ $(ask roam mcp/list '{}') != *'"name":"house"'* ]]; }; soon 20 missing; lacks "$(ask roam mcp/list '{}')" '"name":"house"' "one that left the file is gone"

# Those of the computer and the project belong to a chat. The project's is off until someone turns it on.
cat > "$home/.config/pi/mcp.json" <<J
{"mcpServers":{"local":{"command":"python3","args":["$PWD/test/mcp_server.py"],"env":{"FROM":"the file"}},"notes":{"url":"$far/auth/mcp"},"same":{"url":"$far/ok/mcp"},"no":{"command":"x","env":{"A":"\${B}"}}}}
J
cat > "$work/shop/.pi/mcp.json" <<J
{"mcpServers":{"shop":{"command":"python3","args":["$PWD/test/mcp_server.py"],"cwd":".pi"},"same":{"enabled":false}}}
J
new "$work/shop"; comes "ask $id mcp/files '{}' | jq -c '[.servers[]|[.name,.status]]'" '[["local","connected"],["notes","sign-in"],["same","connected"]]' "the computer's servers run where a chat works"
want "$(ask "$id" mcp/files '{}' | jq -c '[.machine,.project,.files[1].there,.files[1].off,.files[0].wrong[0].server]')" '[true,false,true,true,"no"]' "the project's is there and isn't read"
run 'return (await tools.mcp__local__env({ name: "FROM" })).content[0].text + (await tools.mcp__local__env({ name: "PWD" })).content[0].text'; want "$(last)" "the file$work/shop" "with its variables, in the chat's folder"
ask "$id" mcp/set-files "{\"at\":\"$id\",\"project\":true}" > "$work/files"; want "$(jq -c '[.at==.here,.machine,.project]' "$work/files")" '[true,true,true]' "a chat's own setting begins as the one above"
comes "ask $id mcp/files '{}' | jq -c '[.servers[]|[.name,.status]]'" '[["local","connected"],["notes","sign-in"],["shop","connected"]]' "the project's servers, and one it turns off"
run 'return (await tools.mcp__shop__env({ name: "PWD" })).content[0].text'; want "$(last)" "$work/shop/.pi" "in the folder that the file says"
files=$(jq -r .thing <<< "$(ask "$id" mcp/files '{}')"); page=$(ask "$id" mcp/sign-in "{\"thing\":\"$files\",\"server\":\"notes\",\"back\":\"$url\"}"); back=$(curl -s -o /dev/null -w '%{redirect_url}' "$(jq -r .url <<< "$page")")
want "$(curl -s "$back")" "signed in to notes" "signing in to a server of a file"; comes "ask $id mcp/files '{}' | jq -c '[.servers[]|select(.name==\"notes\")|.status,.signed_in]'" '["connected",true]' "it is connected"
same=$(make "$id" notes "{\"url\":\"$far/auth/mcp\"}"); want "$(ask "$id" mcp/files '{}' | jq -c '[.servers[]|select(.instead)|.name]')" '["notes"]' "a thing with the same name and address is used instead"
ask roam things/hide "{\"thing\":\"$files\",\"at\":\"$id\"}" > /dev/null || true
ask "$id" mcp/set-files "{\"at\":\"$id\",\"machine\":false,\"project\":false}" > /dev/null; want "$(ask "$id" mcp/files '{}' | jq -c .servers)" '[]' "off, none of them runs"
run 'return ALL_TOOLS.filter((t) => t.name.startsWith("mcp__local")).length'; want "$(last)" $'\n0' "and the agent has none"

# ---- The pages, in a browser.
chrome=${CHROME:-}
for one in google-chrome chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" /Applications/Chromium.app/Contents/MacOS/Chromium; do
  [ -n "$chrome" ] || chrome=$(command -v "$one" || true)
done
new "$work/shop"
if [ -n "$chrome" ]; then TMPDIR=$work python3 test/mcp.py "$chrome" "$(free_port)" $url "$token" $id "$far" "python3 $PWD/test/mcp_server.py"; else echo "mcp: the pages were not tried, because there is no Chrome here"; fi

# ---- A chat on another computer has the servers of the files there, and their programs and requests run there. It is an SSH server on this one, which sets WHERE=far and another home.
sshd=
if [ -x /usr/sbin/sshd ]; then
  far_port=$(free_port); mkdir -p "$work/far/.config/pi" "$work/yard/.pi"; ssh-keygen -q -t ed25519 -N '' -f "$work/host"; ask roam computers/list null | jq -r .key > "$work/auth"; chmod 600 "$work/auth"
  printf '%s\n' "Port $far_port" "ListenAddress 127.0.0.1" "HostKey $work/host" "AuthorizedKeysFile $work/auth" "PasswordAuthentication no" "KbdInteractiveAuthentication no" "StrictModes no" "SetEnv WHERE=far HOME=$work/far" "PidFile none" > "$work/conf"
  /usr/sbin/sshd -D -f "$work/conf" 2> /dev/null & sshd=$!; up $far_port
  box=$(ask roam computers/add "{\"name\":\"box\",\"address\":\"127.0.0.1\",\"user\":\"$(id -un)\",\"port\":$far_port}" | jq -r .); seen=$(ask roam computers/list null | jq -r '.computers[0].seen'); ask roam computers/trust "{\"thing\":\"$box\",\"seen\":\"$seen\"}" > /dev/null
  echo "{\"mcpServers\":{\"there\":{\"command\":\"$(command -v python3)\",\"args\":[\"$PWD/test/mcp_server.py\"],\"env\":{\"FROM\":\"it's a file\"}},\"web\":{\"url\":\"$far/stream/mcp\"}}}" > "$work/far/.config/pi/mcp.json"
  id=$(me -d "{\"cwd\":\"$work/yard\",\"on\":\"$box\"}" $url/api/sessions | jq -r .id); dir=$work/data/sessions/$id/1
  comes "ask $id mcp/files '{}' | jq -c '[.computer,.files[0].path,[.servers[]|[.name,.status]]]'" "[\"box\",\"$work/far/.config/pi/mcp.json\",[[\"there\",\"connected\"],[\"web\",\"connected\"]]]" "the servers of the files there"
  run 'const say = async (name) => (await tools.mcp__there__env({ name })).content[0].text; return [await say("WHERE"), await say("FROM"), await say("PWD"), (await tools.mcp__web__add({ a: 3, b: 4 })).structuredContent.sum]'
  want "$(last)" "[\"far\",\"it's a file\",\"$work/yard\",7]" "their programs run there, and an address is asked from there"
  before=$(servers); ask "$id" mcp/set-files "{\"at\":\"$id\",\"machine\":false}" > /dev/null
  ask "$id" computers/agents "{\"thing\":\"$box\",\"on\":false}" > /dev/null; want "$(ask "$id" mcp/files '{}' | jq -c '[.problem,.servers]')" "Agents may not work on the computer box" "where agents may not work, nothing of a file runs"
fi

# ---- After a crash nothing is left behind, and all of it comes back.
new; run 'return (await tools.mcp__My_docs__add({ a: 1, b: 1 })).structuredContent.sum'; want "$(last)" $'\n2' "before a crash"
kill -9 $server; wait $server 2> /dev/null || true; soon 20 none; want "$(servers)" 0 "a server that was killed leaves no program behind"
start; comes "ask roam mcp/list '{}' | jq -r '.[]|select(.name==\"My docs\").status'" resting "nobody uses it yet"
run 'return (await tools.mcp__My_docs__add({ a: 1, b: 2 })).structuredContent.sum'; want "$(last)" $'\n3' "it goes on after a restart"
ask roam things/delete "{\"thing\":\"$notes\"}" > /dev/null; left() { jq -e "has(\"$notes\")|not" "$work/data/plugin-data/mcp/secrets.json"; }; soon 20 left; left > /dev/null || { echo "FAIL: a sign-in outlived its server"; exit 1; }
kill $server; wait $server 2> /dev/null || true; soon 10 none; want "$(servers)" 0 "nothing runs once Roam ended, also not on the other computer"
echo "mcp: ok"
