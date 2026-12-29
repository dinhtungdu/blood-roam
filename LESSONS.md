# What we learned

Things that cost time, and the reasons behind the design. All of it is about Blood 0.0.25, on macOS and Linux.

## Set up a machine

On a Mac with Apple Silicon and macOS 15 or newer, with [Homebrew](https://brew.sh):

    xcode-select --install          # clang and git, if they aren't there
    brew install llvm lld

On Linux:

    sudo apt-get install -y clang lld curl git openssh-server brotli chromium

Then on both, the last line in the clone of this repo:

    git clone --depth 1 --branch v0.0.25 https://github.com/anomalyco/blood /tmp/src/b25
    sh /tmp/src/b25/tools/install/install.sh --version 0.0.25
    export PATH=$HOME/.blood/bin:$PATH
    blood pkg fetch

- Clone the tag. The code on Blood's `main` needs a newer compiler than the released one.
- With `--no-default` it goes next to the Blood you have, which stays the usual one. `workspace.blood` names the one for this repo, and `~/.blood/bin/blood` runs that.
- **What `blood run` and `blood test` start stays with the usual Blood,** whatever `workspace.blood` says, because they set `BLOOD_TOOLCHAIN_ACTIVE`. So `tools/build.blood`, `plugin/plugin.blood` and `launch/main.blood` take it away before they start `blood`. Without that a whole build came from the old one, and nothing said so.
- Blood refuses to pick a version that is much older than itself, 0.0.24 at least for 0.0.25, unless `BLOOD_TOOLCHAIN=0.0.22` asks for it by name.
- Blood keeps what it built in `~/.cache/blood`, and not in the repo: some 2 GB for each worktree in `v1/ws/`, whose files `origin` say whose they are, and what they share. It stays when a worktree is removed, until the whole is over 10 GB. `BLOOD_CACHE_MAX_GB=6` sets another limit, and `blood cache prune --max-gb 6` clears it now. An older `.blood/` in the repo is of no use any more.
- Blood finds Homebrew's `llvm` and `lld` by itself, also when Roam runs in the background with a short `PATH`.
- Cloning this repo needs Git 2.29 or newer, because it uses SHA-256 commit IDs.
- `~/.blood/toolchains/v0.0.25/share/skill/std.sig` has every signature of the standard library, and `pkg.sig` next to it those of Blood's packages. Search it instead of guessing a name.
- `/tmp/src/b25/docs/guide` and `pkg/*/README.md` are the best docs. `blood guide TOPIC` prints the guides.
- To compare, clone [Pi](https://github.com/earendil-works/pi). Roam is in `apps/roam`. `PORTING.md` names the commit it compares with.

## Blood

**Reading errors.** `[load]` is a parse or name error, `[check]` a type, and `[access]` who owns or borrows a value. Fix parse errors first. The unbound names below them are often only a result.

| The compiler says, or you see | Do this |
| --- | --- |
| `let mut` was removed | `let`. A local can change without `mut` |
| Trailing brace closure in a `for` or `if` header | Bind it first: `let all = shown.with { s => s.clone() }`, then `for one in all`. In an `if`, put it in parentheses |
| `match` is a keyword | Name the field something else |
| A closure is second-class | Don't store it. Pass it straight to a call, or write a named `fn`. The same goes for closures inside `fork` |
| No `.push`, or no `.contains`, on `[T]` | Use `Vec<T>`. `[T]` is a view you can only read |
| `view_escapes` | `.clone()` the slice before it leaves its scope. For `(v ?? .Null) is .Object { keys, values }` write `v is .Some(.Object { keys, values })`, so nothing is taken out of a value that is gone at once |
| Can't move out of a read parameter | `.clone()` it, or write `move` on the parameter |
| Can't change a loop variable | `for one in mut all`, or change a clone |
| A failure isn't handled | `?` with a `fails` row, `expr ?? other`, or `(try expr).ok()`. `text.find` can fail too |
| `try` wraps exactly one failure | Handle one of the two inside |
| A closure type can't name its failures | Use a generic `fails E`, and add `E` to the function |
| `.None` has no expected type | `Option.None` |
| A call needs a service | Add it to that function's `needs`. Every function names its own |
| A linear value must be consumed | Do what can fail before you bind it, or `defer` its release. A `?` after the binding is a way out that skips it |
| `return` can't leave a fork | Move the body into a named `fn`. Don't write `let _ = fork` |
| A worker can't use this service | Work the value out before the fork. For the environment, copy it with `Env.snapshot()` |
| `unsupported construct: layer_step` | A layer's `let` got a literal. Move it into a function |
| Odd type errors about a name of the standard library | Your type hides it. We had a struct called `Shared` |
| `external dependency needs blood pkg lock` | `blood pkg lock` |
| A capability isn't granted | Put `caps` on the `Dep`. What a dependency's own dependency needs goes in a `Grant` in `workspace.blood`. For C code it is `ffi: Ffi {}`, never a cap |
| A name of one of Blood's packages is gone after an update | `share/migrations/` of the new version has `UPGRADE.md`, `api-diff.txt` and rules for `blood rewrite --to`. Run `blood pkg update` first. Some moves aren't in there: `http.SafeHtml` is `html.Html` now |
| A new package isn't found | Add it to `members`. `plugins/**` is all levels, `plugins/*` only one |

- `Env.arg(0)` is the first argument, not the program's name.
- `Fs.stat` and `Fs.exists` don't follow a link: `stat` says that it is one, and `exists` is true for one that leads nowhere. Put the path through `std.path.resolve` first.
- `$name` in a text puts a value in. Write `$$` for a dollar sign, also in shell scripts inside Blood.
- `write_out` adds no line break.
- A `@deriver` of your own is short and works in a package of the workspace: `roam/shape.blood` makes JSON Schema from a struct, with the `///` of its fields.
- A `pub bundle` names several services at once, and `needs { host.Reach }` takes them all.
- `caps` of a `Dep` must cover all the package needs, also what you don't call. So plugins depend on `host` and not on `world`, which needs random numbers and tables.
- A closure that a service takes can't fail. `world.look` and `world.change` put its result in a local and give that back. The closure's type then needs `from {}`.
- A method of a layer can't pass a closure to a function that needs a service, such as `host.change_thing`. The compiler only says that a closure is second-class. Put that call in a named `fn`.
- A crash inside a request handler ends the whole program. That is why every plugin is a program of its own.
- `std.sys.Unix`, `std.sys.Env` and `sql.Db` can't be shared between workers. Tables open one connection per call.
- A new kind of log event must be added in `agent/log.blood`, `agent/request.blood` and `agent/shorten.blood`, in `how_in` of `host/sessions.blood`, in `host/said.blood` and `host/context.blood` when it is said or costs something, and in `take` of `server/web/app.js`. One that says nothing of the work itself goes in `is_aside`.
- The calls of one reply run at the same time. So a file that a tool writes for itself needs the call's id in its name. Two requests to a provider once shared one, and each sent the other's.
- `ai`, `host` and `roam` are built into each plugin a person has. A package from Blood in one of them makes every plugin fetch and build it. What only the agent needs belongs in `agent/`.
- C sources go in `ffi: Ffi { common: Link { c_sources: [...] } }`, with their own `-O2` in `c_flags`. `--dev` doesn't change those.
- A struct that holds a child program (`std.sys.IoChild`) has to be given back on every way out, also when something fails. Do what can fail in a function that takes it as `mut`, and close it after.
- Only one Blood build at a time in a folder. A `blood check` during a build can break it.
- The first build is slow. After that a page plugin takes under a second or a few seconds, and a plugin with tables about 13.
- `..old` in a struct moves the fields out of `old`. Change a copy instead when `old` is still needed.
- `region` is a keyword. For JSON, rename a field with `@std.Json(rename: "region") @roam.Shape(name: "region")`.
- `is` binds tighter than `??`, so `(a ?? b) is .Some(x)` needs its parentheses. A `const` list of a fixed length has no `contains`.
- A `const` that nobody names isn't in the build. So a long table, such as the icons, is one `const` for each entry and not one list.

- SQLite in Blood has FTS5, but only `AND` between phrases and beginnings: no `OR`, no `NOT`, no `rank` or `bm25`, no `snippet`, and no `column : word` inside the question. Two `MATCH` on two columns go together with `AND`. `WHERE id IN (SELECT rowid FROM found WHERE words MATCH ...)` is ten times as fast as a join.
- FTS5 leaves out the marks of letters but keeps the line of `đ`, so that one needs a step of its own.

- `http` sends the head of a stream only with its first frame, and a browser's `onopen` waits for that. So the server says `hello` at once.
- A Semaphore is a bell that can ring again: `acquire_timeout` waits for it. A `WaitFlag` rings once.
- Blood's thread pool and its poller wake up some sixty times a second by themselves. That is 0.15% of a core, and nothing of ours can change it.
- JSON that is deeper than 128 levels can't be read. Data that is itself read and then put in something bigger can so become unreadable together with all that stands beside it. So what comes from strangers gets a limit of its own that is much lower.
- A child program's pipes can't be used by two threads at once: `IoChild` has one owner, and it doesn't give out the numbers of its files. To write while another thread reads, use two named pipes, opened as `.ReadWrite`, and start the program with `sh -c 'exec "$@" <"$0"'`. Their end is never told then, so look with `try_wait`.
- A closure in `serve_at` can call `host.Plugin.call`. That is how a program tells its own layer that it has to end soon.

### macOS and Linux

Use what works on both, and don't ask which system it is.

| Only on Linux | On both |
| --- | --- |
| `setsid` | `detached` in `std.sys.SpawnOptions`. The program that starts it must end, or it stays behind as a dead process: that is what `agent start` is for |
| `pkill -s`, `ps -o sid` | `getsid`, as in `host/sessions.blood`. A Mac's `ps` doesn't show the session |
| `/proc/self/cwd` | `std.path.resolve(".")` |
| `exec 9<> <(:)`, a pipe that stays open | `mkfifo`, open it with `9<>`, then remove it |
| `stat -c`, `find -printf` | `host.stat_there`, and a loop in Bash as in `plugins/files/server` |
| `base64 -w0` | `base64`, and take the line breaks out |
| `\b` in `sed` | `python3`. A Mac's `sed` says nothing and changes nothing |
| `sed -i`, `wc -l` without spaces, `pgrep -a` | `kit.end_session`, and `kit.runs` in tests |

- A Mac's Bash is 3.2. In `"$(ask "{\"a\":1,\"b\":2}")"` it takes the braces apart and sends two halves. `set +B` stops that. The test looked right and tested nothing.
- `/tmp` and `/var` are links on a Mac, and a program gets its own path without them. Put both through `std.path.resolve` before you compare.
- A socket's path has at most 103 letters on a Mac and 107 on Linux, and `ssh` adds 17 to its own. Start the program in the socket's folder and give it only the name. `mktemp -d` alone is 63 letters on a Mac.
- On a Mac, the end that `shutdown_write` sends over a Unix socket is lost once in some ten thousand times, and the reader waits forever. A C program of 40 lines shows it on macOS 15. So a message says itself where it ends: ours are one line each.
- In Bash `kill 0` in a `<( )` reaches the shell around it, and once killed everything a test had started. `host.talking` in `host/computers.blood` starts one more Bash with `set -m`, whose own number is that of the group.
- `ps -o comm=` is the whole path on a Mac and at most 15 letters on Linux.

### WebAssembly

- Name each export twice: `@export("part")` in the code and `symbols: ["part"]` in `package.blood`.
- An export can't return a text. The page gives it room to write in, and asks again if that was too small.
- Call `__wasm_call_ctors()` once. After a crash the memory can't be trusted, so make a new instance.
- `dbg` prints nothing there.
- `part` is already a property of every HTML element. An object put there turns into text.

## Why it is built like this

- **Page plugins are WebAssembly that returns HTML.** The browser keeps selecting, copying, mixed text and the keyboard working. The code can't reach files or the network, and a crash stays in one part.
- **`roam.view` writes text, not a tree.** It is a safer way to write the same HTML, so a part can mix both, and moving a plugin over changes nothing on the page. For the settings of new chats it came to the same bytes, with 5 kB more code, and took 1.3 ms instead of 1.1 for 15 kB of HTML.
- **Page plugins keep no state.** `core.js` holds it and gives it to the new version, so a swap loses nothing. It changes only what differs in the page, so focus, scroll and typed text stay.
- **Server sides are programs with a socket each.** Loading new code into the running server worked too, but one crash took the server down.
- **A new version starts, then the old one ends.** The old one stops taking calls and finishes its own first, so the two never work side by side. If the new one crashes in its first seconds, the version before it comes back.
- **Roam rebuilds itself from a copy** in `core/source`. The shipped code stays untouched, for `roam undo` and `/safe`. One measured swap was 0.12 seconds.
- **The session's log is the truth.** A tool call is written before it runs, so after a crash the agent knows what was cut off and doesn't run a command twice. The server keeps no session in memory.
- **A message is taken back by the log.** The agent writes what it was given before it asks the model, under the same lock as whoever takes a message back. So both always agree on whether it was read, also after a crash.
- **Waiting runs nothing.** An agent whose tools all wait ends, and the server starts it when it is time.
- **What the model was told is kept each time it changed,** in files next to the log and not in it. Everybody who may read a chat gets its log, and the instructions say more than they should know.
- **A fresh start is a message that cuts.** What the model gets begins with it, once a reply came from someone who read it. So a step that is under way is finished, nothing unread is lost, and no second event has to follow.
- **A chat is read from its end.** A part of a log begins after a turn, where nothing is under way, so the page needs to know only the model and the number of the line. In a turn that is very long it begins at a reply that had read everything. The keys of items are the numbers of their lines, so they are the same wherever the reading began.
- **What a chat asks is only in its log.** The inbox reads it from there and keeps how far it read. A second list would have to be kept the same as the log across every crash and Stop.
- **A plugin of others is fetched, read and shown before it is built.** Building runs none of its code, but the first start does, to ask what it adds. So all that the owner sees before their yes comes from its files.
- **Old libraries come with Roam.** A plugin from somewhere else can be made for any older version, and its source only builds with the functions of then. The folder `ROOT/libraries` has only what was built here.
- **What a place says of its tools is only what is different in it.** A copy of all that holds above would go on saying what was so on the day it was made.
- **Roam's own code is built by a program that outlives the server.** The server and every plugin restart when it is live, so the job only looks how far that program is.
- **The system says which files changed, and nobody looks at them again and again.** `server/news.blood` hears it with Blood's `watch`, which is FSEvents on a Mac and inotify on Linux, about 30 ms after a file was closed. After a rest of some seconds the first notice on a Mac can take 1.5 s, so the few files that an open page shows are also looked at ten times a second. Whoever writes has to say nothing, so it also holds for an agent or a plugin that was built before. Every 30 seconds it looks at everything, because a notice can get lost.
- A file that a program holds open is told only once it is closed. Our own writers open a log for each event. One that keeps a table open has to call `host.tell()`.
- **A browser hears only of what its person may see.** Each one has a name of its own in the stream, its sign-in. It hears of a plugin once it got an answer from it, so no list says who uses what.
- **Values and events are two things.** A plugin that was down still gets the newest value (`follows`). It misses an event (`hears`).
- **One kind of plugin.** There was a second one, a program that printed a page for each request. The agent that built a counter with it couldn't press its button. Now the page and the agent call the same methods.
- **`read`, `write`, `edit`, `bash` and `wait` stay in the core,** so a broken plugin can't stop the agent from repairing Roam.
- **What the server doesn't know of a plugin is refused.** It once let a method through that it couldn't find, so that the plugin says no. But a plugin that has just started hasn't said yet what it has, and its program never asks for the role. So for a moment anyone who was signed in could ask it everything. A test that failed once in many runs was right about that. Now such a question waits.
- **Every request is checked in the server.** A plugin that hides a button is no protection. What a person may not see answers 404.
- **Anyone who may write to an agent can do what the owner can** on that computer. There is no sandbox. Pi Roam has the same limit.
- **Only a person trusts another computer's host key.** A chat whose computer was removed is refused, so its work never lands on this one by mistake.
- **Each terminal has its own program,** so it outlives restarts and crashes of Roam.
- **The search has an index of its own, made from the logs.** It says how far it read each log in the same step as what it read, so a crash can't make it wrong. It reads what is new before each search, and not only once in a while. A number of a message there begins with its time, so the newest come first without sorting.
- **A script runs in a program of its own.** It takes about 12 ms from start to end, 6 of them for closing off files and the network on a Mac. A call costs 0.02 ms there and back, and 0.13 ms with the journal.
- **A script's calls run in programs, not in threads.** Nothing stops a thread that waits for a command or for a plugin, and a script can end while its calls run. A program starts in 5 ms and stays for the next calls: 100 reads in turn take 0.05 s, 100 calls of a plugin 0.13 s, and a whole script 25 ms.
- **A script's answer goes in its journal first and in the chat's log after it.** The journal decides what runs again, so a crash between the two repeats nothing.
- **HTTPS goes through `curl`.** Blood's own TLS has not been audited.

## Models

- Results of tool calls go back in the order of the calls.
- A plugin can change the tools in the middle of a chat. Newer Claude models then refuse their old thinking, unless the request asks to drop it. `ai/anthropic.blood` does.
- An agent that runs without the server waits 15 seconds for it. A file `run/roam.failed` skips that, which `kit.chat_in` writes.
- A cheap model often makes something before it reads how. What it can't guess has to stand in the tool's own words: with `pi.state` and `pi.send` only in the longer guide, Claude Haiku made a list that nobody shared and a form that told nobody.
- An example in a tool's words is taken as advice. `tools` of a subagent named "read" as its example, and Claude Haiku then gave each helper only that, for a task that needed `bash`.
- For the same reason the words of `codemode` name a time limit without a number. With one, every script would get it, also one that asks a person.
- A cheap model copies what the guide says. When it got something wrong, the fix was nearly always a clearer line in `PLUGINS.md`.

## Testing

Start with the cheapest test that can show a rule. Most show in milliseconds.

| What it is about | How |
| --- | --- |
| One function | A `test` next to it |
| The server's answers, roles, chats, what an agent does | `test/inside`: `provide { inside.Roam } { let owner = inside.open()? ... }`. The server's own handler, its agents and the stand-in model run in the test, with files and people in memory |
| The agent's loop alone | `agent/loop_tests.blood`: `attend` with `kit.Model` as the wire |
| A plugin's server side | `inside.be_plugin("NAME", about())` makes the test that plugin's program, and Roam answers it. Then ask its layer |
| The same with roles, things of its own, and what Roam does by itself | `inside.run_plugin("NAME", about())` also has the layer in a program beside the test. `inside.ask(inside.kim(), at, "NAME/METHOD", json)` asks it as a person does, with every check |
| What a page draws and what a press does | `test/pretend`: `let r = whole_roam()`, `r.chat("5", "Wood")`, `r.open("5")?`, `r.press(".named")`. `core.js`, `app.js` and all page plugins run in the test, on a small pretend page in our QuickJS, with a clock that the test moves |
| Two pages on one thing, while answers are lost and programs crash | `test/pretend/boards_tests.blood` and `documents_tests.blood`: a game by a seed. `blood test -k "one board" --seeds 0:200` plays more of them |
| What only a browser can show | `test/chrome`, with the tags `real` and `chrome`. Layout, a phone's keyboard, frames and their rules, canvases. Under a minute, so think twice before you add to it |
| A crash, a restart, Stop, a build, plugins that ask each other | `let r = kit.start()?` and `defer r.end()` in `test/real`, with `@tag("real")` and a longer `@timeout`. It runs `bin/`, so build first |
| Something that needs a plugin made for it | One in `test/plugins`, which `kit.start_with(["pages"])` puts in as if it was applied. Nothing is built during the test. `kit.plant` puts in another version while Roam runs |

- `blood run tools.build.main -- --dev --tests` builds what changed. `bin/built` has a hash of what each program was made of, without tests, so a new test alone builds nothing.
- `[[ $x == *"."* ]]` was true for every text with a dot, so one check of ours never could fail. Break the code once and see the test fail.
- `kit` and `inside` go in the `test_deps` of a package, with `allow_ffi: true`. The package needs their caps itself, so what it lacks goes in `test_caps`.
- `ai.Wire` is how a chat's request gets to its provider. `ai.Wire.Curl` is the real one, and `kit.Model` answers in its place.
- The pretend clock stands still. `std.sys.Clock.TestControl.advance` moves it, and so does whatever sleeps, so an agent's tries and waits take no time.
- **Blood runs each test in a program of its own, and as many at a time as there are cores.** So a test may change its folder or its environment, and has to use a folder and a port of its own. `kit.start()` and `kit.folder()` do that. The real tests mostly wait for programs, so on 4 cores a single `blood test` leaves the computer idle. That is why `tools/check.blood` runs three beside each other.
- **What takes long is seldom a test.** `blood test --slowest 20` lists them, and `blood --self-profile test ...` says where the rest goes: checking, linking, building. A whole run took 8 minutes, and most of that was for nothing.
- **Blood compiles a C file each time anew when it could have the date in it,** and it takes QuickJS for one. With `SOURCE_DATE_EPOCH` set it keeps the object: 0.3 seconds in place of 17. The tools set it by themselves.
- **Blood knows a workspace by its folder, and one that was made anew is a new one,** also at the same place. There it builds from nothing: 26 seconds for the server in place of 0.6. `BLOOD_DB` names a store that stays. One store is for one workspace, so another plugin in it is refused. `kit.start_for("NAME")` does that for a test that builds one plugin. With an older Blood it was slower.
- **A test runs again whenever something changes that it can reach.** The 68 tests of the page ran with every change of the server, for one struct and one function. Those are in `told/` now, and a change in the server's list takes 24 seconds to test in place of 54. So keep a package that many tests use small, and look with `blood test FILE --list` which tests a file has.
- Once a test run of a second took 69, with nearly all of it outside of Blood's own steps. It never came back, and tidying the cache wasn't it. `blood --self-profile test` shows it as "unattributed".
- A rented computer is not always equally fast. The same tests took 67 seconds and, an hour before, 154, with much waiting for the disk. Compare two versions in turn, and look at `iowait` before you look for a reason in the code.
- Two commands that an agent sends at once run at once. One that breaks the code by hand and one that tests must come one after the other.
- What a test copies from Roam's source takes `bin` along, so that only what it changes is built.
- While you break the code by hand, nothing else may test or build in the same folder. A whole run beside it failed for that reason alone.
- **After an `assert` that fails nothing more runs, also no `defer`.** So what a test starts has to end by itself when the test is gone: the server when its stdin closes, and the stand-in when its parent isn't there. `kit.folder()` removes what an earlier test left.
- Wait with `kit.soon { => ... }` for what should happen, and never sleep for it. It gives up after 20 seconds, and Blood ends a test after 30. A slower one gets `@timeout(secs: 120)`, and waits with `kit.within`.
- To show that several things run at the same time, let each make a file and wait for the files of the others. That needs no clock, and a slow computer changes nothing.
- `Process.Test` can't start a program that is read from, so `bash` needs the real `std.sys.Host`. Two calls in one reply run as programs too, so inside a test put them in two `kit.steps`.
- A layer may only need shareable services when its own service is shareable. `std.sys.Env` isn't. Give such a layer the environment as an `EnvMap`.
- A bundle takes no layers with arguments. Wrap one in a layer without.

- `blood run measure.main` says how light and how fast the build in `bin/` is, and with a Chrome also how fast its page is. Run it before and after a change that could make something slower.
- Calls to the API need the header `X-Roam: 1` and the cookie `roam=TOKEN`. The token is in the file `token` in the data folder. `/?token=TOKEN` signs a browser in.
- What you start by hand to look at something, end by its number when you are done, with the plugins it started. A Roam under `strace` ran for hours beside every measurement.
- `pkill -f` and `pgrep -f` also match the shell that runs them. Use a pattern only the program has, such as its socket.
- Put `r.port` in the name of a program that a test starts and looks for, as in `sleep 77.${r.port}`. Otherwise it finds another test's.
- The stand-in model calls a plugin's tool through a script, as a real one does. `RUN! ` in place of `RUN ` calls it directly. The log then has two results: the tool's, with `of`, and the script's.
- `kit.launched()` starts `bin/roam`, which keeps the server running, where `kit.start()` starts only the server.
- `kit.far()` is another computer: the system's own `sshd` on the same machine. It can't show what differs on a real second computer.
- **A program that is forked keeps every file of the test open,** also the other end of the server's stdin, and then the server never hears that it has to end. So the first thing it does is `kit.let_go()`.
- In a browser test, wait for an element before a click or a picture. Pick a tab by its address, not its text, because chat titles hold the same words.
- For pictures of the page, a headless Chrome with a profile of its own and `--disable-features=BackForwardCache` works on the Mac. Without that flag the pages it left keep their stream of changes open, and after six the next page never loads.
- A headless Chrome follows the light or dark of the computer it runs on. A test about colors sets `prefers-color-scheme` itself.
- A test whose calls depend on each other puts `THEN` between them, because those of one reply run together.
- Style rules of all plugins hold on the whole page, so two plugins with a class of the same name change each other. The chat's `.way` once took the icon out of the bar. The chat's `.inside` moved everything in a thing by 24 pixels. Look for a name in `plugins/*/page` before you take it.
- What a parent draws can come as slots, so `.list > a` misses it. Use `.list a` where other plugins add rows.
- A plugin's parts stand in `<roam-slot><roam-part>`, so `nav > .row` finds nothing that a plugin drew. A dialog opened from a header is inside that header, and gets its styles too.
- macOS looks at each program the first time it runs. All plugins of a new build are up after 3 to 7 seconds, longer on a busy Mac, and after 0.2 seconds from then on. So start a new build once on a folder of its own before you put it in use, as `roam apply` does, and don't trust a test that fails only right after a build.
- A test runs what is in `bin/` and copies the libraries from the folder. To go on working meanwhile, run it from a copy of the folder, with `cp -Rp`, because a built-in plugin's version is the time of its file.
- **The pretend page has no style.** It knows what is hidden, closed or only for another size, and that a line of words is 20 pixels high, which is enough for a list that holds its place. Don't teach it more. What needs a real layout goes to `test/chrome`.
- `dom.blood` is the only JavaScript of the tests. A frame there has a window of its own, so the programs of boards and widgets run in it as they are.
- QuickJS can't catch an `InternalError`. A plugin that crashes throws another kind there, because a browser's can be caught.
- **Blood remembers a seed that failed and plays it first from then on.** So before a break by hand counts as caught, the unbroken code has to pass in the same way. Else it is the old failure that you see.
- A game must not go by the real clock, or it plays another one on a busy computer.
- In a game each request has to end somehow, also with an error. A browser never just forgets one, and a page waits for it forever.
- Without a Chrome the tests in `test/chrome` pass and say so, which Blood shows only with `--show-output`.
- Chrome's own page about a frame that was refused has no session of its own in newer versions, 156 at least. `Page.getFrameTree` still names it, in `unreachableUrl`.
- `std.sys.Signals.Test` with the test's clock waits for nothing, so a loop looks all the time and never misses what happens between two looks. `Rarely` in `launch/launch_tests.blood` makes it slow again.
- When a file says how a program is doing, somebody writes it a moment later than it is so. `NAME.failed` stood there for a while after its plugin listened again, and the server's `run/server` came and went between two looks of `roam`. Both failed only now and then, and on Linux more often.
- When a frame goes away, Chrome never answers what it was asked there. It says `Target.detachedFromTarget`.
- Chrome gets a phone's keyboard as a screen that is shorter. An iPhone lays it over the page instead. The test gives `visualViewport` another height for that, but only a real one shows how the page is pushed up.
- Chrome with another `HOME` doesn't start on a Mac, and waits for a keychain. So a test gives another `HOME` only to the program that needs one.
- What a part had open stays open when the person goes to another page and comes back, because its state is kept. A form that a plugin draws in another one's dialog so has to say when it is done.
- A phone should not get focus by itself, because that opens the keyboard.
- Test what the person sees. A test that only looked at the request passed while the reply was an error.

## The page in a browser

- Two branches can each give what `createPage` answers a function with the same name. Git merges that without a word, and the later one counts. Only a test of the page finds it.
- **Redrawing can turn one button into another.** The page changes an element into the next one of its kind when neither has a `key`. So whatever a press still needs of its button is read before the redraw.
- **An iPhone brings its keyboard only for a field that gets the focus inside the press.** So the field is always on the page, out of sight and not hidden, and the box is drawn before the focus.
- **A field for files has to stay on the page while the system's own list of files is open.** On a phone that takes the focus away, and the box around it then rests. So it is always drawn, and only out of sight.
- **A list that is held at its end or at a row** has to know whether the person scrolled. The browser tells of a scroll only with the next frame, so the page compares before it draws. After it drew, a shorter list has moved by itself, and that looks the same.
- A `ResizeObserver` looks at the content's box. For one that also has padding which changes, ask for `border-box`.
- What came and what went can have the same height. No observer tells of that, so the place is also checked after each draw.
- **After a dialog closed, the page itself goes one step back.** A link that is pressed in the same moment is lost, because the step back comes after it. So `go` in `core.js` waits for that, also for links.
- A key press that a test sends comes before the page was drawn again. Wait for what the key will press, not only for the address.
- On a Mac `mod` is Cmd alone, as in Pi. Ctrl+J does nothing there, and a test needs the modifier of its system.
- **What moves the list itself has to say so.** The page holds the row that is read in its place, by where it stood when it was looked at last. When an address scrolled to a message, that was the wrong row, and the chat jumped by some thousand pixels once older ones came.
- **Sending only what changed would save next to nothing.** Reading the HTML and comparing it with the page took 60 of some 400 ms when a chat opens, where nearly all of it is new, and 4 of 20 ms for a letter. Of what is drawn again most comes to the same HTML, so we tried to skip that before it is read. In nine runs each of `measure.main -- long`, in turn, nothing became faster. Working out the difference in Blood could save no more than that part, and costs time of its own. Change the order when you compare two versions: with the new one always second it looked 9% slower.
- **A search through the whole page is dear when it comes with every word of an answer.** `settle` had 13 of them, for dialogs, lists, fields and so on: 360 ms in 5 s beside a long chat, on a processor four times slower. One search for all of them still took 220. Now each draw looks only in what it drew (`tend`), which takes 10. A letter takes 13 ms in place of 16, and an answer that comes in keeps the page busy 32% of the time in place of 37. So a new attribute that `settle` cares for has to stand in `TENDED`.
- What is drawn again costs more than what is asked. `setData` compares what comes with what is there, and draws nothing for the same.
- **The code of all page plugins is 7.9 MB, and most of it is the same,** above all what reads and writes JSON. Packed with gzip it is 2.8 MB, and as one file with Brotli's large window 0.75 MB. So the first visit loads one file. A browser takes Brotli only over https or from its own computer. Else it is 2.8 MB.
- **Page code is built with `--opt z`.** Without it all of it is 12.0 MB, or 0.96 MB with Brotli, and a draw takes a quarter to a third less. With 1,000 chats, opening another one draws for 32 ms instead of 24 on an M-series Mac, a diff of 2,700 lines for 75 instead of 56, and a letter in a document of 100 KB for 10 instead of 8. A phone takes some times as long. Leaving out the heaviest three plugins gave back more than half of what Brotli saved, so all have it. In a `--dev` build, as those of a person's plugins, it is better in every way: less than half as large, 2.3 to 4 times as fast, and built as quickly.
- A headless Chrome draws some 20 pictures a second whatever the page does, so late frames say nothing there. `measure` counts for how long the page is busy.
- **How often the page is styled counts, and hardly which rules it has.** All 467 selectors together were a small part. But for one chat that opened the browser styled 2,570 elements where 740 were new, for two reasons. A variable on `<html>`, the height of the chat's foot, is inherited by every element, so each change of it styles all of them: `high-for` gives it to one element, and `@property` with `inherits: false` keeps it there. And a `:has()` on the frame with `> *` in it, or with something deep in the page, has the whole frame looked at when anything comes or goes: use a class, or a `<style>` that comes along with what it is about. Opening a chat takes 5 to 9% less now, and going Home 15%.
- Chrome says why it styles something: a trace with `disabled-by-default-devtools.timeline.invalidationTracking` has `StyleRecalcInvalidationTracking`, with the element, the reason and the line of code.
- When a rule is written in another way, compare pictures and the state of before. One half of a rule had never matched anything, and the new one brought it to life.
- Safari looks at a `:has()` again only when the style around it changes. Put a mark on the element itself where a phone depends on it.

- **A flex item keeps its `z-index` also when it isn't positioned.** So a row that was `sticky` and is made `static` still lies over what is moved onto it.
- A press that a test sends into a frame is found by what was drawn last. After it scrolled there, it waits a second. On a phone's page it has to be a finger, because a mouse sometimes misses there.

## A frame with foreign HTML

- **Without `allow-forms` a browser doesn't tell a page that its form was sent,** so `onsubmit` never runs, and nothing says why but a line on the console. With it, `form-action 'none'` still lets no form go anywhere.
- An `<iframe>` with `srcdoc` or a `blob:` address has the rules of the page around it, and no script of its own runs there. So it needs an address with rules of its own.
- `document.open()` takes every listener off the window, also the one that called it. What the script put on `globalThis` stays.
- Chrome counts the lines of a script that was written in with `document.write` from its `<script>`, and calls the file `<anonymous>`.
- A canvas can't read `light-dark()`. A variable that is registered as a color with `@property` gives the color itself.
- **Data that says "there is something to do" needs to say what.** Two in a row look the same when nobody looked between them, and the second was never done. The same goes for a number that begins anew after a restart: the frame took new code for code it had run. So such ids come from the clock.
- A frame hears what is known already while its script still runs, because `roam.watch` calls at once. So it begins to watch in its last line, or half of its names aren't there yet. It only showed on every third opening.
- A headless Chrome brings a finger to a page 40 to 100 ms late, also to an empty one. So a test measures from when the page hears of it, and the rest only a real phone can show.
- A plugin that is killed just before the server is was left out of the kinds of things until something else changed. `learn_kinds` in `server/main.blood` now looks at that too. Only killing both in one test found it.

## A text that several write

- **Test it with random writers before there is a page.** Pages, an agent, late and lost answers and answers that come twice, all in one unit test with a mark of its own for each thing that was put in. It takes a second for 60 games, and it fails when one rule for the order is turned around.
- **Two pages must never have one name.** A copied tab has the same state and the same count. So the name comes from the page each time it is opened, and not from the state.
- **A field can show less than the page knows,** while a letter is made of several keys. So the field says what it had before, and what was typed is moved over what came in.
- **Two changes that come at once leave a cursor between them,** and the one stretch in which the texts differ says nothing about its place. The page looks for the words around it. Only one of five random runs found this, so play more seeds after a change.
- **What is on the screen stays while its plugin is down.** The page once put an error in the place of the data, and the field in which someone was typing went with it.
- **Compare words apart from the spaces between them.** With the space in the word, "Kim" and "Kim today" had nothing in common, and a comment on "call Kim" was left with "call".
- An agent may write from a text it read before its own last change. That would put its words in twice, so the server knows what each agent changed last, and says no.
- While a plugin starts again after a crash, an agent has no tool of it for a second or two and is told that there is none.

## Subagents

- **Where an answer goes belongs to the message, not to the conversation.** A subagent hears from the main agent, from other subagents and from people, also while it works on something else. So each message can say who wants its answer (`Back`), and the log alone says which messages an answer was for: those its agent had read by then. That also makes a crash harmless.
- A message that comes in between the last answer and the end of its turn belongs to the next turn. Both the answers and a copy of a chat depend on that.
- A call that waits is told by a signal, which can come before the call waits. A call that is over gets nothing, so an answer nobody waits for any more is lost, as in Pi.
- What is copied of a chat must be whole lines from its start, because events name each other by their line.
- The page showed one conversation. `of` on a slot gives the parts in it another one under the same names, so the chat and its box needed no change. An `id` is looked up within its `of`, because each chat has the same ones.
- In a window under 64rem only the pane that was opened last shows. The chat beside it is still there but hidden, so a test that presses something in it presses nothing.

## Is a native app faster?

We tried one chat screen with Blood's own screen library, `ui`. It has parts for desktop, iOS, Android and the browser. The numbers are the middle time on a 2.6 GHz server, without real fonts or graphics. **No phone was measured.**

| | Native | WebAssembly in a browser engine (V8) | WebAssembly in an interpreter (wasm3) |
| --- | --- | --- | --- |
| Scroll a chat | 0.03 ms | 0.04 ms | 0.45 ms |
| Press a button | 0.16 ms | 0.28 ms | 2.75 ms |

- On an iPhone only Apple's browser engine may turn downloaded code into machine code. A small app around the page has that engine too. A native app has to use an interpreter for screens it downloads.
- So the page stays, in the browser and in the later app. Native could still be smoother for very long chats and terminals.
- `ui` in the browser squeezes long text onto one line. We found no ready way to mix bold, links and code in one paragraph, or to select text. Its iOS part has no pictures.
- Apple's review rule 2.5.2 forbids downloaded code that changes what an app does. That matters only in the App Store.
- The trial is on the branch `native-trial` of the private copy, not in this repo.
