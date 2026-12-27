#!/usr/bin/env bash
# Tries boards: the methods and the agent's tools, and then real pages in a headless Chrome, where two people draw at once, the server and the plugin go away, and nothing
# may be lost. Prints what broke and exits 1 on a failure. Without a Chrome it does only the first half. SHOTS names a folder for pictures.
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
log() { me $url/api/sessions/$chat/log/0; }
results() { log | jq -r 'select(.kind=="result").text'; }

# The agent makes a board, shows it, and draws a diagram on it. Its lines find their own way between the boxes.
say 'RUN {"name":"canvas__make_board","input":{"name":"Orders"}}'
one=$(ask "$chat" things/list "{\"at\":\"$chat\"}" | jq -r '.[]|select(.kind=="canvas/board").id')
[ -n "$one" ] || { echo "FAIL: the agent made no board"; exit 1; }
say 'RUN {"name":"canvas__show","input":{"thing":"'$one'"}}
THEN
RUN {"name":"canvas__draw","input":{"thing":"'$one'","items":[{"kind":"rect","name":"a","x":0,"y":0,"w":180,"h":80,"text":"Order comes in"},{"kind":"rect","name":"b","x":260,"y":0,"w":180,"h":80,"text":"Check the stock"},{"kind":"line","from":"a","to":"b"}]}}
THEN
RUN {"name":"canvas__draw","input":{"thing":"'$one'","items":[{"kind":"text","text":"lost"},{"kind":"line","from":"i1","to":"nobody"}]}}
THEN
RUN {"name":"canvas__change","input":{"thing":"'$one'","items":[{"id":"i2","y":200},{"id":"never","y":1}]}}
THEN
RUN {"name":"canvas__read","input":{"thing":"'$one'"}}'
want "$(results)" 'can'"'"'t hold on to "nobody"' "a line to nothing"; want "$(results)" '{"items":["i2"],"rev":2}' "it says what it changed"
want "$(log | jq -c 'select(.kind=="entry")|[.entry,.data.name]')" '["canvas/shown","Orders"]' "it is shown in the chat"
board() { ask "$chat" canvas/read "{\"thing\":\"$one\"}"; }
want "$(board | jq -c '[.items[]|[.id,.kind,.y,.h,.by]]')" '[["i1","rect",0.0,80.0,"agent"],["i2","rect",200.0,80.0,"agent"],["i3","line",86.0,108.0,"agent"]]' "all of a drawing or none of it, and a line follows its box"
want "$(results | tail -1)" '"text":"Check the stock"' "the agent reads it"

# It sees the board as a picture.
seen=$(ask "$chat" canvas/view "{\"thing\":\"$one\",\"region\":{\"x\":-20,\"y\":-20,\"w\":240,\"h\":140}}")
want "$(jq -c '[.image.type,.image.mimeType,[.items[].id]]' <<< "$seen")" '["image","image/png",["i1","i3"]]' "a part of the board"
jq -r .image.data <<< "$seen" | python3 -c 'import base64,struct,sys,zlib
d = base64.b64decode(sys.stdin.read()); assert d[:8] == b"\x89PNG\r\n\x1a\n"; wide, high = struct.unpack(">II", d[16:24]); assert (wide, high) == (480, 280), (wide, high)
size = struct.unpack(">I", d[33:37])[0]; assert len(zlib.decompress(d[41:41 + size])) == high * (3 * wide + 1); assert zlib.crc32(d[37:41 + size]) == struct.unpack(">I", d[41 + size:45 + size])[0]' || { echo "FAIL: the picture is no PNG"; exit 1; }

# What comes twice counts once, and what was erased comes back where it was.
stroke="{\"thing\":\"$one\",\"items\":[{\"id\":\"p1\",\"kind\":\"pencil\",\"points\":[0,300,40,320]}]}"
ask "$chat" canvas/draw "$stroke" > /dev/null; ask "$chat" canvas/draw "$stroke" > /dev/null
want "$(board | jq -c '[.items[].id]')" '["i1","i2","i3","p1"]' "a stroke that was sent twice"
want "$(ask "$chat" canvas/erase "{\"thing\":\"$one\",\"items\":[\"i1\",\"none\"]}" | jq -c .items)" '["i1"]' "what was erased"
ask "$chat" canvas/restore "{\"thing\":\"$one\",\"items\":[\"i1\"]}" > /dev/null; want "$(board | jq -c '[.items[].id]')" '["i1","i2","i3","p1"]' "it comes back"
# Words that two write at once are both kept.
note=$(ask "$chat" canvas/draw "{\"thing\":\"$one\",\"items\":[{\"kind\":\"text\",\"text\":\"buy milk\",\"y\":400}]}" | jq -r '.items[0]')
ask "$chat" canvas/change "{\"thing\":\"$one\",\"items\":[{\"id\":\"$note\",\"was\":\"buy milk\",\"text\":\"buy milk and tea\"}]}" > /dev/null
ask "$chat" canvas/change "{\"thing\":\"$one\",\"items\":[{\"id\":\"$note\",\"was\":\"buy milk\",\"text\":\"go and buy milk\"}]}" > /dev/null
want "$(board)" "go and buy milk and tea" "words of two"
for bad in '{"kind":"rect","w":10}' '{"kind":"star"}' '{"kind":"rect","w":10,"h":10,"color":"pink"}' '{"kind":"pencil","points":[1,2,3]}' '{"kind":"text","text":" "}' '{"kind":"rect","x":2000000,"w":10,"h":10}'; do
  want "$(ask "$chat" canvas/draw "{\"thing\":\"$one\",\"items\":[$bad]}" -w '%{http_code}')" " " "it says no to $bad"; done
want "$(board | jq '.items|length')" 5 "nothing of that came in"

# Named with @, the agent sees it.
me -d "$(jq -nc --arg a "$one" '{text:"Look at @Orders", mentions:[{kind:"canvas/board",label:"Orders",of:{thing:$a}}]}')" $url/api/sessions/$chat/say
soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]; want "$(log | jq -c 'select(.kind=="given").pieces')" 'Check the stock' "what the message names is read"
ls "$work/data/sessions/$chat/images" | grep -q board.png || { echo "FAIL: the message had no picture of the board"; exit 1; }

# A view with a note is the person's message, once, and only for a board in a chat.
sent="{\"thing\":\"$one\",\"frame\":\"f\",\"number\":1,\"view\":{\"x\":0,\"y\":0,\"w\":400,\"h\":300},\"note\":\"Is <this> right?\"}"
ask "$chat" canvas/send "$sent" > /dev/null; ask "$chat" canvas/send "$sent" > /dev/null; soon 60 [ ! -e "$work/data/sessions/$chat/1/working" ]
want "$(log | jq -r 'select(.entry=="canvas/sent").text')" '<region x="0.0" y="0.0" w="400.0" h="300.0"/>' "what the agent reads"; want "$(log | jq -r 'select(.entry=="canvas/sent").text')" '<note>Is &lt;this&gt; right?</note>' "with the note"
want "$(log | jq -r 'select(.entry=="canvas/sent").by.name' | lines)" 1 "it hears of it once"
shop=$(ask roam chats/make-project '{"name":"Shop","at":"roam"}' | jq -r .)
far=$(ask roam canvas/make-board "{\"name\":\"Far\",\"at\":\"$shop\"}" | jq -r .)
want "$(ask "$chat" canvas/send "{\"thing\":\"$far\",\"frame\":\"f\",\"number\":1,\"view\":{\"x\":0,\"y\":0,\"w\":1,\"h\":1}}")" "in no chat" "one in a project sends to nobody"

# Who only looks changes nothing. Who may write draws, and only an admin clears.
let_in() { local link both; link=$(ask roam things/invite "{\"thing\":\"$chat\",\"role\":\"$1\"}" | jq -r .path); both=${link#*#}; curl -s -b "$work/kim" -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${both%%.*}\",\"secret\":\"${both#*.}\",\"name\":\"Kim\"}" $url/api/join; }
: > "$work/kim"; let_in viewer
want "$(kim "$chat" canvas/read "{\"thing\":\"$one\"}")" "Order comes in" "someone who may look sees it"
for try in "draw $stroke" "erase {\"thing\":\"$one\",\"items\":[\"i1\"]}" "change {\"thing\":\"$one\",\"items\":[{\"id\":\"i1\",\"x\":5}]}" "clear {\"thing\":\"$one\"}" "send $sent" "read {\"thing\":\"$far\"}" \
  "here {\"thing\":\"$one\",\"frame\":\"k\",\"view\":{\"x\":0,\"y\":0,\"w\":1,\"h\":1},\"drafts\":[{\"id\":\"x\",\"kind\":\"text\",\"text\":\"x\"}]}"; do
  got=$(kim "$chat" canvas/${try%% *} "${try#* }" -o /dev/null); [[ $got != *'"rev"'* && $got != null ]] || { echo "FAIL: who only looks can ${try%% *}: $got"; exit 1; }; done
let_in participant
want "$(kim "$chat" canvas/draw "{\"thing\":\"$one\",\"items\":[{\"id\":\"k1\",\"kind\":\"pencil\",\"points\":[0,500,40,520]}]}")" '"k1"' "who may write draws"
want "$(kim "$chat" canvas/clear "{\"thing\":\"$one\"}")" "role" "and doesn't clear"; want "$(board)" '"by":"Kim"' "it says who drew"
# An agent can't clear, and is told why. The owner can.
say 'RUN {"name":"canvas__clear","input":{"thing":"'$one'"}}'
want "$(results)" "tools.canvas__clear" "no agent has it"; want "$(board)" "Order comes in" "nothing went"
want "$(bin/plugin ask canvas clear "{\"thing\":\"$far\"}")" "null" "the owner clears"
want "$(ask roam things/delete "{\"thing\":\"$far\"}")" "" "a board goes"
want "$(ask roam canvas/list | jq -c 'map(.name)')" '["Orders"]' "Home lists it"

[ -n "$chrome" ] || { echo "canvas: ok, without the pages, because there is no Chrome here"; exit 0; }
TMPDIR=$work python3 test/canvas.py "$chrome" $chrome_port $url "$token" $chat "$one" "$work" "$(awk '$6=="roam"{print $7}' "$work/kim")"
echo "canvas: ok"
