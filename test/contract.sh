#!/usr/bin/env bash
# Tries two plugins, one that uses the other, while the used one changes what it promises. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
export ROAM_DATA=$work/data
bin/server $port 2> "$work/err" & server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work" || true' EXIT
up $port
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
ask() { bin/plugin ask "$@" 2>&1 || true; }
page() { curl -s -w ' %{http_code}' -b "roam=$(cat "$work/data/token")" -H 'X-Roam: 1' -d "${2-null}" http://127.0.0.1:$port/api/ask/$1; }
# A name with a dot and a dash, which Blood's own names don't have.
name=acme.corner-shop; shop=$work/data/plugins/$name
bin/plugin new $name 2> /dev/null; rm -r "$shop/page"; rm "$shop/server/$name.blood"
mkdir -p "$work/data/plugins/till/server"; sed "s/starter/till/g" starter/server/package.blood > "$work/data/plugins/till/server/package.blood"
sed "s/shop@/$name@/g; s/\"shop\"/\"$name\"/" test/contract/till.blood > "$work/data/plugins/till/server/till.blood"
source() { sed 's/^namespace shop/namespace acme.corner_shop/' "test/contract/$1.blood" > "$shop/server/shop.blood"; }
source shop1
put() { bin/plugin apply "$1" 2>&1 || true; }
news() { ask till news | grep . | tail -1; }

want "$(put $name)" "is live" "the first version"; want "$(put till)" "is live" "a plugin that uses it"
want "$(ask till add '{"text":"tea"}')" '{"text":"tea","sold":false}' "a call to another plugin"
comes news 'followed {"name":"'$name'@1/list","value":[{"text":"tea","sold":false}]}' "a live value"
ask $name sell > /dev/null; comes news 'heard {"name":"'$name'@1/sold","value":{"text":"tea","sold":false}}' "an event"
want "$(ask $name signs)" '[{"from":"till","value":"open","version":0}]' "something added to its place"
want "$(ask till add-no-version '{"text":"x"}')" 'till has to say which version of '$name' it was made for, as in "'$name'@1"' "a use that names no version"
want "$(ask till add-newer '{"text":"x"}')" "till was made for version 9 of $name, but version 1 is running" "a use of a version that isn't there yet"

# A change needs a new version, and the old one still needs its answer.
change "$shop/server/shop.blood" 's/pub text: str,/pub text: str, pub color: str = "",/'
want "$(put $name)" '`add` changed since version 1 was live' "a change without a new version"
change "$shop/server/shop.blood" 's/version: 1/version: 2/'
want "$(put $name)" "is live" "one more field, which older plugins don't mind"
want "$(ask till add '{"text":"rum"}')" '"text":"rum"' "and they go on"
source shop2; change "$shop/server/shop.blood" 's/version: 2/version: 3/; /until: 1/d'
said=$(put $name)
want "$said" '`list` changed since version 1, and nothing answers those who were made for that' "an older version without an answer"; want "$said" 'the event `sold` changed since version 1' "also for an event"
want "$(ask till add '{"text":"ham"}')" '"text":"ham"' "the version before it stays live"
source shop2; change "$shop/server/shop.blood" 's/version: 2/version: 3/; s/until: 1/until: 2/'
want "$(put $name)" "is live" "with an answer for it"

# The plugin that was made for version 1 is still the same program.
want "$(ask till add '{"text":"egg"}')" '{"text":"egg","color":"","sold":false}' "a call by an older plugin"
want "$(ask $name list)" '{"name":"egg","cents":0,"sold":false}' "which is kept as it is today"
comes news '{"text":"ham","color":"","sold":false},{"text":"egg","color":"","sold":false}]}' "a live value, with what was kept before"
ask $name add '{"name":"jam","cents":5}' > /dev/null; ask $name sell > /dev/null
comes news 'heard {"name":"'$name'@1/sold","value":{"text":"jam","color":"","sold":false}}' "an event of today, as it was"
want "$(ask $name signs)" '[{"from":"till","value":"open","version":2}]' "what it added, marked with the shape it has"
want "$(page $name@1/list)" '{"text":"jam","color":"","sold":false}] 200' "a page made for version 1"; want "$(page $name/list)" '"cents":5' "and the plugin's own page"

# A version that doesn't answer it any more says so, and nothing wrong comes through.
change "$shop/server/shop.blood" 's/version: 3/version: 4/; s/until: 2/until: 3, refuse: true/'
want "$(put $name)" "is live" "a version that refuses older ones"
want "$(ask till add '{"text":"nut"}')" 'till was made for version 1 of '$name', but version 4 is running, and that has no `add` as it was then.' "a call that is refused"
want "$(page $name@1/list)" 'that has no `list` as it was then. 409' "a page that is refused"
ask $name add '{"name":"pie","cents":7}' > /dev/null; ask $name sell > /dev/null; sleep 1
[[ $(ask till news) != *pie* ]] || { echo "FAIL: news of another shape came through"; exit 1; }
want "$(cat "$work/data/run/till.log")" $name'@1/sold: till was made for version 1 of '$name', but version 4 is running' "its log says why it hears nothing"
source shop2; change "$shop/server/shop.blood" 's/version: 2/version: 5/; s/until: 1/until: 2/'
want "$(put $name)" "is live" "a version that answers it again"
comes news '{"text":"pie","color":"","sold":false}]}' "and the older plugin goes on by itself"
bin/plugin new acme.to-do 2> /dev/null; want "$(put acme.to-do)" "is live" "the starter under such a name"
ask acme.to-do press > /dev/null; want "$(ask acme.to-do look)" '"count":1' "and it works"
want "$(bin/plugin new Acme 2>&1 || true)$(bin/plugin new roam 2>&1 || true)" "with dashes and dots" "a name that can't be"

# A plugin that was made with the first version of Roam's libraries still builds with those, and works. They are in the last commit that changed 1.json.
[ "$(sed -n 's/^pub const VERSION: u64 = //p' roam/contract.blood)" -gt 1 ] || { echo "contract: ok"; exit 0; }
first=$(git log -1 --format=%H -- roam/contract/1.json 2> /dev/null || true)
git archive "$first" roam host ai starter > "$work/first.tar" 2> /dev/null || { echo "contract: ok, but a plugin made for version 1 was not tried, because the history isn't here"; exit 0; }
mkdir -p "$work/data/libraries/1" "$work/data/plugins/old"; tar -xf "$work/first.tar" -C "$work/data/libraries/1"
mv "$work/data/libraries/1/starter/"* "$work/data/plugins/old/"; rmdir "$work/data/libraries/1/starter"
for side in page server; do mv "$work/data/plugins/old/$side/starter.blood" "$work/data/plugins/old/$side/old.blood"; done
for f in "$work/data/plugins/old/"*/*.blood; do change "$f" 's/starter/old/g'; done
echo 1 > "$work/data/plugins/old/roam"
said=$(put old); want "$said" "is live" "one made for version 1"; want "$said" "made for version 1 of Roam's libraries" "and built with those"
want "$(jq -r .roam "$work/data/run/old.sock.about")" 1 "its program says so"; ask old press > /dev/null
want "$(ask old look)$(page old/press)" '{"count":1}{"count":2} 200' "it works by command and from the page"
want "$(curl -s -b "roam=$(cat "$work/data/token")" http://127.0.0.1:$port/api/page)" '"name":"old"' "and the page has it"
echo "contract: ok"
