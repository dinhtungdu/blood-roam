#!/usr/bin/env bash
# Lets Roam rebuild itself: a change, a version that only falls over once it is live, and the way back. Takes some minutes.
set -euo pipefail
cd "$(dirname "$0")/.."
. test/lib.sh
work=$(mktemp -d)
export ROAM_DATA=$work/data ANTHROPIC_BASE_URL=http://127.0.0.1:$model_port ANTHROPIC_API_KEY=test-key ROAM_MODELS=$work/models.json ROAM_MODEL=anthropic/test
sed "s/:1\"/:$model_port\"/g" test/models.json > "$work/models.json"
python3 test/model.py $model_port & model=$!
bin/roam $port 2> "$work/err" & roam=$!
trap '{ kill $model $roam; wait $roam; } 2> /dev/null || true; rm -rf "$work" || true' EXIT
up $port
code=$work/data/core/source/server/main.blood
ask() { curl -s -b "roam=$(cat "$work/data/token")" http://127.0.0.1:$port/api/sessions; }
want() { [[ $1 == *"$2"* ]] || { echo "FAIL ($3): wanted $2 in: $1"; exit 1; }; }

comes 'cat "$work/err"' "/?token=" "the sign-in link"
want "$(bin/roam apply 2>&1 || true)" "no copy" "apply before edit"
me() { curl -s -b "roam=$(cat "$work/data/token")" -H 'X-Roam: 1' "$@"; }
control() { bin/plugin ask control "$@" 2>&1 || true; }
soon 60 test -S "$work/data/run/control.sock"; chat=$(me -d "{\"cwd\":\"$work\"}" http://127.0.0.1:$port/api/sessions | jq -r .id)
want "$(control core)" '"folder":"","own":false' "there is no copy of Roam's own code"
want "$(control edit-core)" "core/source" "the page and the agent make one too"
change "$code" 's|if req.route_id == VERSION {|if req.route_id == SESSIONS { return http.Response.text(200, "changed by itself") }\n    &|'
want "$(control core)" '"changed":["server/main.blood"]' "which files changed"
# An agent applies it, and goes on after the restart.
me -d '{"text":"RUN {\"name\":\"control__apply_core\",\"input\":null}"}' http://127.0.0.1:$port/api/sessions/$chat/say
log() { cat "$work/data/sessions/$chat/1/log.jsonl"; }
soon 500 grep -q '"kind":"result"' "$work/data/sessions/$chat/1/log.jsonl"
want "$(log | jq -r 'select(.kind=="result").text')" "the new Roam is live" "a change to the server, by an agent"
want "$(ask)" "changed by itself" "the new server answers"
# What Roam gives plugins changes: a role is an object now. A plugin of the person was built with the libraries of before.
mkdir -p "$work/data/plugins/asker/server"; sed 's/starter/asker/g' starter/server/package.blood > "$work/data/plugins/asker/server/package.blood"
cat > "$work/data/plugins/asker/server/asker.blood" <<'BLOOD'
namespace asker.server

layer Asker: host.Plugin needs { host.Reach } {
    fn call(c: host.Call) -> str fails { host.Refused } { std.json.encode(host.may(c, "roam", "admin")) }
    fn work() -> Option<i64> { .None }

    fn step(_s: host.Step) fails { host.Refused } { let _ = host.make_thing("x", "y", "roam", "null")? }
}

pub fn main() fails { std.sys.IoError } {
    provide { std.sys.Host, std.tasks.PoolTasks, std.os.Libc } { host.run(roam.About { methods: [roam.Method { name: "mine", people: "viewer" }] }) { provide { Asker } { host.serve()? } }? }
}
BLOOD
want "$(bin/plugin apply asker 2>&1)" "is live" "a plugin of the person"; want "$(bin/plugin ask asker mine)" true "which asks Roam something"
bin/plugin new counter 2> /dev/null; want "$(bin/plugin apply counter 2>&1)" "is live" "a new plugin"; bin/plugin ask counter press > /dev/null
host=$work/data/core/source/host/core.blood; world=$work/data/core/source/world/core.blood
change "$host" 's|^pub struct Say |pub struct RoleNow { pub role: str }\n\n@derive(std.Json, roam.Shape)\n&|; s|asks("role", roam.shape<RoleOf>(), text.clone())|asks("role", roam.shape<RoleOf>(), roam.shape<RoleNow>())|; s|asked<str>("role", \(.*\)) ?? "none", least|(asked<RoleNow>("role", \1) ?? RoleNow { role: "none" }).role, least|'
change "$world" 's|std.json.encode(look({ t => t.role_of(r.by, r.at) })?)|std.json.encode(host.RoleNow { role: look({ t => t.role_of(r.by, r.at) })? })|'
v=$(sed -n 's/^pub const VERSION: u64 = //p' roam/contract.blood)
want "$(control begin '{"what":"core"}')" '"' "the page starts it"
over() { [ "$(control list | jq -r '.doing|length')" = 0 ]; }
soon 400 over; want "$(control list | jq -r '"\(.last.ok) \(.last.text)"')" "false nothing changed, because" "a change to what plugins get without a new version"
want "$(control list | jq -r .last.text)" "\`role\` changed since version $v was live" "says what is wrong"
change "$work/data/core/source/roam/contract.blood" "s/const VERSION: u64 = $v/const VERSION: u64 = $((v + 1))/"
want "$(bin/roam apply 2>&1 || true)" "the libraries of version $v are missing" "a new version needs the libraries of the one before it"
(cd "$work/data/core/source" && blood run tools.keep_libraries.main -- $v HEAD)
want "$(bin/roam apply 2>&1 || true)" "\`role\` changed since version $v, and nothing answers" "a new version that leaves older plugins out"
for f in $(grep -rl make_thing "$work/data/core/source/host" "$work/data/core/source/plugins" --include=*.blood); do change "$f" 's/make_thing/form_thing/g'; done
change "$host" 's|^        asks("path"|        roam.Method { name: "role", until: '$v', takes: roam.shape<RoleOf>(), answers: text.clone() }\n&|'
change "$world" 's|std.json.encode(host.RoleNow {.*|{ let now = look({ t => t.role_of(r.by, r.at) })?; if c.version == '$v' { std.json.encode(now) } else { std.json.encode(host.RoleNow { role: now }) } }|'
want "$(bin/roam apply 2>&1)" "the new Roam is live" "with an answer for them"
sleep 2; want "$(bin/plugin ask asker mine)" true "a plugin built before goes on"
# It is also built again as before, with the libraries it was made with, though a function that it uses has another name now. So is the starter of then.
now=$(readlink "$work/data/core/live" 2> /dev/null || cat "$work/data/core/live"); newer=$now/bin/plugin; [ -x "$newer" ] || newer=$work/data/core/$now/bin/plugin
want "$("$newer" apply asker 2>&1)" "made for version $v of Roam's libraries" "an older plugin is built again"; soon 15 [ "$("$newer" ask asker mine 2> /dev/null)" = true ]; want "$("$newer" ask asker mine)" true "and works"
change "$work/data/plugins/counter/page/counter.blood" 's/Add 1/One more/'
want "$("$newer" apply counter 2>&1)" "is live" "the starter of then, after a change"; comes '"$newer" ask counter look' '"count":1' "and it kept its number"
"$newer" update asker > /dev/null; want "$("$newer" apply asker 2>&1 || true)" "make_thing" "with today's libraries the build says what has another name"
# The trial runs on port 0, so this one passes it.
change "$code" 's|            let port = std.num.parse_u64|            let none: Vec<u64> = []\n            if (std.sys.Env.arg(0) ?? "0") != "0" { let _bad = none[root.len()] }\n&|'
want "$(bin/roam apply 2>&1 || true)" "the version before it is back: its server did not start. blood trap: bounds_check" "a version that falls over when it is live"
comes ask "changed by itself" "the version before it answers"
bin/roam undo 2> /dev/null
comes ask "[]" "the shipped version is back"
pid=$(pgrep -P $roam server); kill -9 "$pid"; soon 10 gone "$pid"
comes ask "[]" "a crashed server starts again"
pid=$(pgrep -P $roam server)
kill $roam; wait $roam || true
if kill -0 "$pid" 2> /dev/null; then echo "FAIL: the server outlived roam"; exit 1; fi
echo "roam: ok"
