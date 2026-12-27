#!/usr/bin/env bash
# Tries two plugins, one that uses the other, while the used one changes what it promises. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
export ROAM_DATA=$work/data
bin/server $port 2> "$work/err" & server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
up $port
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }
ask() { bin/plugin ask "$@" 2>&1 || true; }
page() { curl -s -w ' %{http_code}' -b "roam=$(cat "$work/data/token")" -H 'X-Roam: 1' -d "${2-null}" http://127.0.0.1:$port/api/ask/$1; }
shop=$work/data/plugins/shop
mkdir -p "$shop/server" "$work/data/plugins/till/server"
for name in shop till; do sed "s/starter/$name/g" starter/server/package.blood > "$work/data/plugins/$name/server/package.blood"; done
cp test/contract/till.blood "$work/data/plugins/till/server/"; cp test/contract/shop1.blood "$shop/server/shop.blood"
put() { bin/plugin apply "$1" 2>&1 || true; }
news() { ask till news | grep . | tail -1; }

want "$(put shop)" "is live" "the first version"; want "$(put till)" "is live" "a plugin that uses it"
want "$(ask till add '{"text":"tea"}')" '{"text":"tea","sold":false}' "a call to another plugin"
comes news 'followed {"name":"shop@1/list","value":[{"text":"tea","sold":false}]}' "a live value"
ask shop sell > /dev/null; comes news 'heard {"name":"shop@1/sold","value":{"text":"tea","sold":false}}' "an event"
want "$(ask shop signs)" '[{"from":"till","value":"open","version":0}]' "something added to its place"
want "$(ask till add-no-version '{"text":"x"}')" 'till has to say which version of shop it was made for, as in "shop@1"' "a use that names no version"
want "$(ask till add-newer '{"text":"x"}')" "till was made for version 9 of shop, but version 1 is running" "a use of a version that isn't there yet"

# A change needs a new version, and the old one still needs its answer.
change "$shop/server/shop.blood" 's/pub text: str,/pub text: str, pub color: str = "",/'
want "$(put shop)" '`add` changed since version 1 was live' "a change without a new version"
change "$shop/server/shop.blood" 's/version: 1/version: 2/'
want "$(put shop)" "is live" "one more field, which older plugins don't mind"
want "$(ask till add '{"text":"rum"}')" '"text":"rum"' "and they go on"
cp test/contract/shop2.blood "$shop/server/shop.blood"; change "$shop/server/shop.blood" 's/version: 2/version: 3/; /until: 1/d'
said=$(put shop)
want "$said" '`list` changed since version 1, and nothing answers those who were made for that' "an older version without an answer"; want "$said" 'the event `sold` changed since version 1' "also for an event"
want "$(ask till add '{"text":"ham"}')" '"text":"ham"' "the version before it stays live"
cp test/contract/shop2.blood "$shop/server/shop.blood"; change "$shop/server/shop.blood" 's/version: 2/version: 3/; s/until: 1/until: 2/'
want "$(put shop)" "is live" "with an answer for it"

# The plugin that was made for version 1 is still the same program.
want "$(ask till add '{"text":"egg"}')" '{"text":"egg","color":"","sold":false}' "a call by an older plugin"
want "$(ask shop list)" '{"name":"egg","cents":0,"sold":false}' "which is kept as it is today"
comes news '{"text":"ham","color":"","sold":false},{"text":"egg","color":"","sold":false}]}' "a live value, with what was kept before"
ask shop add '{"name":"jam","cents":5}' > /dev/null; ask shop sell > /dev/null
comes news 'heard {"name":"shop@1/sold","value":{"text":"jam","color":"","sold":false}}' "an event of today, as it was"
want "$(ask shop signs)" '[{"from":"till","value":"open","version":2}]' "what it added, marked with the shape it has"
want "$(page shop@1/list)" '{"text":"jam","color":"","sold":false}] 200' "a page made for version 1"; want "$(page shop/list)" '"cents":5' "and the plugin's own page"

# A version that doesn't answer it any more says so, and nothing wrong comes through.
change "$shop/server/shop.blood" 's/version: 3/version: 4/; s/until: 2/until: 3, refuse: true/'
want "$(put shop)" "is live" "a version that refuses older ones"
want "$(ask till add '{"text":"nut"}')" 'till was made for version 1 of shop, but version 4 is running, and that has no `add` as it was then.' "a call that is refused"
want "$(page shop@1/list)" 'that has no `list` as it was then. 409' "a page that is refused"
ask shop add '{"name":"pie","cents":7}' > /dev/null; ask shop sell > /dev/null; sleep 1
[[ $(ask till news) != *pie* ]] || { echo "FAIL: news of another shape came through"; exit 1; }
want "$(cat "$work/data/run/till.log")" 'shop@1/sold: till was made for version 1 of shop, but version 4 is running' "its log says why it hears nothing"
cp test/contract/shop2.blood "$shop/server/shop.blood"; change "$shop/server/shop.blood" 's/version: 2/version: 5/; s/until: 1/until: 2/'
want "$(put shop)" "is live" "a version that answers it again"
comes news '{"text":"pie","color":"","sold":false}]}' "and the older plugin goes on by itself"
echo "contract: ok"
