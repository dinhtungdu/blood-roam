#!/usr/bin/env bash
# Runs scripts in the built bin/codemode, with stand-in tools. Prints what broke and exits 1 on a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d); trap 'rm -rf "$work" || true' EXIT
blood build codemode.try.main --dev -o "$work/try" > "$work/built" 2>&1 || { cat "$work/built"; exit 1; }
# By a name of its own, so another run's isn't counted or ended.
ln -s "$PWD/bin/codemode" "$work/codemode"
n=0
fail() { echo "FAIL: $1"; exit 1; }
want() { grep -qF -- "$2" <<< "$1" || fail "$3. Wanted $2 in: ${1:0:2000}"; }
script() { local js; js=$(mktemp "$work/XXXXXX"); printf '%s' "$1" > "$js"; "$work/try" "$work/codemode" "$work" "$(basename "$js")" "$js" "${@:2}"; }
# What a script returned.
value() { script "$1" | jq -c '.value | fromjson'; }
begin() { n=$((n + 1)); rm -f "$work/did"; printf '%s' "$1" > "$work/$n.js"; }
again() { "$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js"; }
did() { grep -sc -- "$1" "$work/did" || true; }
left() { { pgrep -f "^$work/codemode " || true; } | lines; }
is_left() { [ "$(left)" = "$1" ]; }
has_done() { [ "$(did "$1")" = "$2" ]; } # NAME TIMES

# What a script sees.
out=$(script 'const x = await tools.echo({ a: 1, b: "hé" }); text(x); console.log("c", 2); return x.b + 1;')
want "$out" '{"kind":"","value":"\"hé1\"","output":[{"kind":"text","text":"{\"a\":1,\"b\":\"hé\"}"},{"kind":"console","text":"c 2"}]' "a call, text, console and return"
want "$out" '"name":"echo","args":"{\"a\":1,\"b\":\"hé\"}","global":false,"status":"ok"' "the calls it made"
want "$(value 'return [await tools.notes.list({}), await tools.Notes__List(), await tools.bro_ken().catch((e) => [e.message, e.code])]')" \
  '[["a","b"],["a","b"],["it is \"broken\"",7]]' "tools in groups, other spellings, and an error that is caught"
want "$(script 'text("before"); await tools["bro-ken"](1);')" '"kind":"script","name":"Error","message":"it is \"broken\""' "an error that isn't caught"
want "$(script 'await tools.nothing()')" 'tools.nothing does not exist.' "a tool that isn't there"
want "$(value 'return await api("a", { query: "b" })')" 'asked [\"a\",{\"query\":\"b\"}]' "a function next to the tools"
want "$(script $'const a = 1;\nthrow new TypeError("boom " + a)')" 'TypeError: boom 1\n    at <anonymous> (codemode.js:2:' "where it failed"
want "$(script $'// @options: {"timeout_ms": 5000}\nconst b = ;')" 'codemode.js:2:11' "a script that can't be read"
want "$(value 'return [await tools.echo("\ud800x"), "\\ud800".length, "\ud83d\ude00"]')" '["�x",6,"😀"]' "half a character"
want "$(script 'text(1); try { exit() } catch {} text(2)')" '"output":[{"kind":"text","text":"1"}]' "exit()"
want "$(script 'const big = "y".repeat(3e6); return (await tools.echo(big)).length')" '"value":"3000000"' "a value of 3 MB there and back"
want "$(value 'return [typeof process, typeof require, typeof std, typeof os, typeof fetch, typeof setTimeout, typeof WeakRef, new Date().getTimezoneOffset(), await import("fs").catch((e) => e.name)]')" \
  '["undefined","undefined","undefined","undefined","undefined","undefined","undefined",0,"ReferenceError"]' "nothing else is there"
script 'return 1' > /dev/null; want "$(script $'return 1\n// @options: {}' || true)" 'must be the first line' "options in the wrong place"

# Calls beside each other: four of 0.5 seconds take less than one, and the first to end answers first.
from=$(date +%s)
out=$(script 'const seen = []; await Promise.all([4, 3, 2, 1].map(async (i) => seen.push(await tools.slow({ ms: 1000 + i * 200, say: String(i) })))); return seen.join("")')
want "$out" '"value":"\"1234\""' "calls beside each other"
[ $(($(date +%s) - from)) -le 4 ] || fail "calls ran one after another"
want "$(script 'tools.slow({ ms: 60000 }); return "early"')" '"status":"cancelled"' "a call nobody waits for"

# What scripts keep.
script 'store("k", { n: 1 }); store("gone", 1); return 1' > /dev/null
want "$(value 'const k = load("k"); k.n++; store("k", k); store("gone", undefined); return [load("k"), load("gone") === undefined]')" '[{"n":2},true]' "store and load"
want "$(script 'store("k", 0); throw new Error("no")')" '"writes":[]' "a script that failed keeps nothing"
want "$(cat "$work/store.json")" '[{"key":"k","text":"{\"n\":2}"}]' "what is kept"

# Limits.
from=$(date +%s)
want "$(script $'// @options: {"timeout_ms": 1000}\ntext("so far"); while (true) {}')" '"kind":"timeout","message":"It ran longer than its 1000 ms.","output":[{"kind":"text","text":"so far"}]' "an endless loop"
want "$(script $'// @options: {"timeout_ms": 1000}\nwhile (true) await null')" '"kind":"timeout"' "an endless loop that waits"
want "$(script $'// @options: {"timeout_ms": 1000}\nawait tools.slow({ ms: 60000 })')" '"kind":"timeout"' "a call that takes too long"
want "$(script 'while (true) {}' stop)" '"kind":"aborted","message":"A person stopped it."' "Stop"
[ $(($(date +%s) - from)) -le 8 ] || fail "a limit came too late"
want "$(script 'const a = []; while (true) a.push("x".repeat(100000) + a.length)')" 'out of memory. A script gets 128 MB.' "a memory hog"
want "$(script 'try { const a = []; while (true) a.push({}) } catch { return "went on" }')" 'out of memory. A script gets 128 MB.' "a memory hog that catches everything"
want "$(script 'while (true) text("x".repeat(1000000))')" 'script output exceeded the limit' "too much output"
want "$(script 'const f = () => f() + 1; try { f() } catch (e) { return e.name }')" 'RangeError' "functions that call themselves for ever"
want "$(script 'await new Promise(() => {})')" 'waiting on a promise that can never settle' "nothing to wait for"
"$work/codemode" doors 2> "$work/doors" || fail "the sandbox is open: $(cat "$work/doors")"

# Cut off by a kill while three calls are done and one runs, then again right away, then left to end.
long='const r = [Math.random(), Date.now()]; for (const i of [1, 2, 3]) r.push(await tools.echo(i), Date.now(), Math.random()); text("still"); r.push(await tools.slow({ ms: 3000, say: "x" })); return r;'
begin "$long"
"$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js" > "$work/out" & cut=$!
soon 30 has_done slow 1
[ "$(left)" = 1 ] || fail "the script's program doesn't run"
kill -9 $cut; wait $cut 2> /dev/null || true; soon 5 is_left 0
[ "$(left)" = 0 ] || fail "the script's program outlived its agent"
cp "$work/s$n.jsonl" "$work/cut.jsonl"
out=$(again)
want "$out" '"kind":"","value"' "a script goes on after a kill"
want "$out" '"output":[{"kind":"text","text":"still"}]' "what it showed is there once"
[ "$(did echo)" = 3 ] || fail "a finished call ran twice: $(cat "$work/did")"
want "$(cat "$work/did")" 'slow {"ms":3000,"say":"x"} again' "the call that was cut off is told apart"
# The same numbers and times as before the kill: the answers' own times are in what it returned.
for at in $(jq -r 'select(.answer) | .answer.at' "$work/cut.jsonl"); do want "$out" "$at" "the clock of a script that goes on"; done
want "$(again)" "$out" "a script that ended isn't run again"
[ "$(did slow)" = 2 ] || fail "a script that ended ran again"

# Cut off while calls run beside each other. The answers keep their order.
begin 'const seen = []; await Promise.all([3, 1, 2].map(async (i) => { await tools.slow({ ms: i === 3 ? 4000 : i * 100 }); seen.push(i); await tools.echo(i); })); return seen;'
"$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js" > /dev/null & cut=$!
soon 30 has_done echo 2; kill -9 $cut; wait $cut 2> /dev/null || true
want "$(again)" '"kind":"","value":"[1,2,3]"' "calls beside each other go on after a kill"
[ "$(did echo)$(did slow)" = 34 ] || fail "only the call that was cut off may run twice: $(cat "$work/did")"

# Its time is over while nothing runs it.
begin $'// @options: {"timeout_ms": 1500}\nawait tools.echo(1); await tools.slow({ ms: 9000 })'
"$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js" > /dev/null & cut=$!
soon 30 has_done . 2; kill -9 $cut; wait $cut 2> /dev/null || true; sleep 1.6
out=$(again)
want "$out" '"kind":"timeout"' "a time limit holds across a kill"
want "$out" '"status":"ok"' "what it did before is told"
[ "$(did .)" = 2 ] || fail "a script whose time is over ran again"

# The last line cut in half, as when the computer goes down.
begin "$long"
head -c $(($(wc -c < "$work/cut.jsonl") - 9)) "$work/cut.jsonl" > "$work/s$n.jsonl"
want "$(again)" '"kind":"","value"' "half a line at the end"
[ "$(did echo)" = 0 ] || fail "a finished call ran twice"

# A journal that doesn't fit the script, and one of another version.
begin "$long"
sed 's/"name":"echo","args":"2"/"name":"echo","args":"5"/' "$work/cut.jsonl" > "$work/s$n.jsonl"
want "$(again)" 'took a different path when it went on after a restart: call 2 is echo(2), but was echo(5).' "another path"
begin "$long"
sed 's/"engine":"quickjs-ng [^ ]*/"engine":"quickjs-ng 0.1.0,/' "$work/cut.jsonl" > "$work/s$n.jsonl"
want "$(again)" 'the sandbox changed since it started' "another engine"

# The script's program breaks down, and its agent stays.
begin 'await tools.slow({ ms: 9000 })'
"$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js" > "$work/out" & cut=$!
soon 30 has_done slow 1; pkill -KILL -f "^$work/codemode "; wait $cut
want "$(cat "$work/out")" '"kind":"sandbox","message":"The program that runs scripts broke down (signal 9)."' "a crash of the script's program"

# Alone after a kill in an endless loop.
begin 'while (true) {}'
"$work/try" "$work/codemode" "$work" "s$n" "$work/$n.js" > /dev/null & cut=$!
soon 30 is_left 1; sleep 0.3; kill -9 $cut; wait $cut 2> /dev/null || true; soon 5 is_left 0
[ "$(left)" = 0 ] || fail "an endless script outlived its agent"
echo "codemode: ok"
