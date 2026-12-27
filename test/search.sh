#!/usr/bin/env bash
# Tries the search in all chats: whose chats it finds, words in several languages, and that the index stays right after a crash and when it is gone.
# Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
start() { bin/server $port 2>> "$work/err" & server=$!; up $port; }
start
trap 'kill $model $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $model_port
url=http://127.0.0.1:$port; token=$(cat "$work/data/token"); index=$work/data/plugin-data/search/tables.db
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
same() { [[ $1 == "$2" ]] || { echo "FAIL ($3): wanted [$2], got [$1]"; exit 1; }; }
me() { curl -s -b "roam=$token" -H 'X-Roam: 1' "$@"; }
kim() { curl -s -b "$work/kim" -H 'X-Roam: 1' "$@"; }
ask() { me -H "X-Roam-At: $1" -d "${3-null}" $url/api/ask/$2; }
say() { me -d "$(jq -nc --arg text "$2" '{$text}')" $url/api/sessions/$1/say; }
make() { me -d "$(jq -nc --arg cwd "$work" --arg at "$1" --arg text "$2" '{$cwd,$at,$text}')" $url/api/sessions | jq -r .id; }
# find WORDS [WHO] [WHERE FROM] lists what was found, the newest first: "chat/message piece".
find_() { ${2:-me} -H "X-Roam-At: ${3:-roam}" -d "$(jq -nc --arg text "$1" '{$text,typing:true}')" $url/api/ask/search/find; }
found() { find_ "$@" | jq -r '.hits[]|"\(.chat)/\(.message) \(.text)"'; }
chats() { find_ "$@" | jq -r '[.hits[].chat]|unique|join(" ")'; }
rests() { me $url/api/sessions | jq -r ".[]|select(.id==\"$1\").state"; }
rest() { soon 60 eval "[ -z \"\$(rests $1)\" ]"; }

shop=$(ask roam chats/make-project '{"name":"Cà phê","at":"roam"}' | jq -r .)
one=$(make "$shop" 'Chúng ta bán cà phê ở Đường Láng, hoà bình.'); two=$(make roam 'The till of the shop is in src/next/diff.ts, and 我们解压，缩小了文件。'); three=$(make roam 'Bạn của tôi thích trà. The new till is red')
for c in $one $two $three; do rest $c; done

# What people and agents said, in every chat, at once.
same "$(chats till)" "$two $three" "a word of two chats"
same "$(find_ 'till' | jq -r '.hits[]|select(.from=="agent" and .who=="")|.chat' | wc -l | tr -d ' ')" 2 "the agents' answers too"
want "$(found 'new til')" "$three/2 Bạn của tôi thích trà. The new till is red" "a word that is still being typed, and the piece with it"
same "$(chats 'next/diff.ts')" "$two" "a word with signs in it"; same "$(chats '"till red"')$(chats 'nothing of this')" "" "words that don't stand together, and none"
same "$(find_ 'till' | jq '[.hits[0]|.text[.marks[0]:.marks[1]]]|length')" 1 "where it is in the piece"
# Vietnamese with its marks, without them, and with a tone on the other letter.
same "$(chats 'ban ca phe')" "$one" "without marks"; same "$(chats 'cà phê')" "$one" "with marks"; same "$(chats 'duong lang')" "$one" "a d without its line"; same "$(chats 'hòa')" "$one" "the tone on the other letter"
same "$(find_ 'bán' | jq -r '.hits[0].chat')" "$one" "the same marks come first"; same "$(find_ 'bạn' | jq -r '.hits[0].chat')" "$three" "also for the other word"
# Chinese, whose words have no spaces.
same "$(chats 解压)" "$two" "two characters inside a sentence"; same "$(chats 压缩)" "" "two that only stand next to each other over a comma"
want "$(find_ 'bán' | jq -r '.hits[0]|"\(.title)|\(.place)|\(.archived)"')" "Chúng ta bán cà phê ở Đường Láng, hoà bình.|Cà phê|false" "its chat and place"

# Only the chats someone can see. The agent has its own, and others once it has a role there.
path=$(ask roam things/invite "{\"thing\":\"$three\",\"role\":\"viewer\"}" | jq -r .path); path=${path#*#}
curl -s -c "$work/kim" -H 'X-Roam: 1' -d "{\"id\":\"${path%%.*}\",\"secret\":\"${path#*.}\",\"name\":\"Kim\"}" $url/api/join
same "$(chats till kim $three)" "$three" "someone who was let into one chat"
results() { me $url/api/sessions/$1/log/0 | jq -r 'select(.kind=="result" and .tool=="search__find").text'; }
say $two 'RUN {"name":"search__find","input":{"text":"till"}}'; comes "results $two" '"hits"' "the agent searches"
want "$(results $two)" "\"chat\":\"$two\"" "its own chat"; [[ $(results $two) != *"\"$three\""* ]] || { echo "FAIL: the agent found what it can't see"; exit 1; }
rest $two

# What was taken back is gone, and so is a chat that was deleted. One in the archive stays.
say $three 'RUN {"name":"bash","input":{"command":"sleep 4"}}'; comes "me $url/api/sessions/$three/log/0" '"kind":"call"' "it works"
say $three 'Something secretive'; same "$(chats secretive)" "$three" "a message that the agent hasn't read"
n=$(find_ secretive | jq -r '.hits[0].message'); me -d "{\"message\":\"$n\"}" $url/api/sessions/$three/take; same "$(chats secretive)" "" "one that was taken back"; rest $three
ask roam things/archive "{\"thing\":\"$three\"}" > /dev/null; same "$(find_ 'red' | jq -c '[.hits[].archived]|unique')" "[true]" "one in the archive"
ask roam things/restore "{\"thing\":\"$three\"}" > /dev/null
ask roam things/rename "{\"thing\":\"$one\",\"name\":\"Coffee\"}" > /dev/null; same "$(find_ 'bán' | jq -r '.hits[0].title')" "Coffee" "its new name"
ask roam things/delete "{\"thing\":\"$three\"}" > /dev/null; same "$(chats 'red')" "" "a chat that was deleted"
rows() { sqlite3 "$index" "SELECT count(*) FROM messages WHERE session = '$1'"; }
if command -v sqlite3 > /dev/null; then comes "rows $three" 0 "and it isn't in the index any more"; fi

# After a crash it goes on where it was, and nothing is in it twice. Without an index, or with one that can't be read, it is made anew.
before=$(found till | sort)
for how in nothing gone broken; do
  kill -9 $server; pkill -9 -f "$work/data/run/search.sock" || true; wait $server 2>/dev/null || true
  case $how in gone) rm -f "$index"*;; broken) rm -f "$index"-*; head -c 9000 /dev/urandom > "$index";; esac
  start; soon 60 eval '[ "$(find_ till | jq .partial)" = false ]'
  same "$(found till | sort)" "$before" "the same is found after a crash, with $how lost"
done
rm -f "$index"*; same "$(found till | sort)" "$before" "an index that goes away while it runs"

# On the page, as a person does.
chrome=${CHROME:-}
for one in google-chrome chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" /Applications/Chromium.app/Contents/MacOS/Chromium; do
  [ -n "$chrome" ] || chrome=$(command -v "$one" || true)
done
[ -n "$chrome" ] || { echo "search: ok, without the page, because there is no Chrome here"; exit 0; }
long=$(make "$shop" "Hello"); away=$(make roam "Đem cất đi"); rest $long; rest $away
python3 - "$work/data/sessions/$long/1/log.jsonl" <<'PY'
import json, sys
seen, at = len(open(sys.argv[1]).readlines()), 1_800_000_000_000
with open(sys.argv[1], "a") as f:
    for n in range(100):
        for e in (dict(kind="user", text=f"Question {n} thời gian", by=dict(kind="person", id="1", name="Owner")), dict(kind="assistant", seen=seen + n * 3 + 1, blocks=[dict(kind="text", text=f"Answer {n}")]), dict(kind="done")):
            at += 1000
            f.write(json.dumps({"failed": False, "seen": 0, "at": at, **e}) + "\n")
PY
ask roam things/archive "{\"thing\":\"$away\"}" > /dev/null
TMPDIR=$work python3 test/search.py "$chrome" $(free_port) $url "$token" $long $away
echo "search: ok"
