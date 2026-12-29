# Blood Roam

[Pi Roam](https://pi.dev/roam), rebuilt in [Blood](https://github.com/anomalyco/blood) 0.0.25.

To work on it, start with [AGENTS.md](AGENTS.md). [PORTING.md](PORTING.md) has what is ported, [TODO.md](TODO.md) what is next, and [LESSONS.md](LESSONS.md) what we learned.

    blood run tools.build.main    # some minutes. With `-- --dev` it is quicker to build, larger and slower
    ANTHROPIC_API_KEY=... ROAM_MODEL=anthropic/claude-haiku-5-5 bin/roam

It runs on macOS 15 or newer on Apple Silicon, and on Linux. It needs `clang` 16 or newer, `wasm-ld`, `curl`, `git` and `ps`. With `brotli` too, a browser's first visit loads a quarter as much. On a Mac those are Apple's command line tools and `brew install llvm lld`. For other computers it needs `ssh`, and they need Bash, on Linux or macOS. It prints a sign-in link.
The agent can run any command as you, so keep the link private, and let only people write to it who may do the same.

- `launch/` is the `roam` command. It keeps the server running, and `roam edit`, `apply` and `undo` let Roam rebuild itself. A version that
  does not come up gives way to the one before it.
- `server/` serves the page and the sessions. It keeps no session in memory, so a restart loses nothing. `news.blood` hears what changed, and `page.blood` has what a browser loads first. `told/` is what it tells the page of chats: how one looks in the list, and a chat's log in parts.
- `test/` has what the tests share and the tests that start programs. The others are next to what they test. None needs a key. [AGENTS.md](AGENTS.md) says how to run them.
- `tools/` builds Roam, keeps the libraries of older versions and makes the copy for GitHub. `tools/measure` measures how light the build in `bin/` is and how fast its news comes, and in a Chrome how fast the page is.
- A session is a chat's place, and in it are conversations, `sessions/SESSION/1`, `2` and so on. `host/sessions.blood` describes the files.
- `agent/` answers one conversation in a process of its own and writes every event to that conversation's `log.jsonl`.
  An agent whose tools all wait ends too, and the server starts one again when it is time. A tool call is written down before it runs. When an agent is cut off, the server starts another one that goes on from there. Pictures go in the session's `images/`, and what people attach in its `files/`.
- `world/` has every place and thing of this Roam and the rules for who may do what in them: people, groups, projects, sessions, roles, invites and signed-in browsers. The server keeps it in `roam.db` and is the only one that opens it. Plugins and agents ask it over `run/roam.sock`.
- `ai/` talks to the models: one message format, one file per provider API, prices, and pi.dev's model list, which it fetches once a day.
  It also keeps the keys people save, in `keys.json`, which only the owner can read. A key is for a place, the nearest one counts, and it wins over the environment.
  `ROAM_MODELS` names a list of your own instead.
- `keys/` lists the models there are keys for. The server runs it as a program of its own. The plugin `keys` saves keys and sign-ins.
- `plugins/` draws the whole page: the frame, the sidebar, the chat, the composer, the model picker, the keys, and next to the chat files, Git changes, terminals and instructions. `plugins/modeltools` gives the agent its tools for image and classifier models, and `plugins/chats` those for other chats and the choice of its model. `plugins/subagents` lets it start helpers in its own chat, `plugins/mentions` has what a message can name with `@`. `plugins/documents` has the texts that people and agents write together, `plugins/widgets` the HTML that an agent makes for a person, and `plugins/canvas` the boards that people and agents sketch on together. `plugins/mcp` speaks with MCP servers, which give agents more tools. `plugins/inbox` shows what waits for a person, `plugins/search` finds what was said, `plugins/context` shows how full a chat is and starts it afresh, `plugins/debug` has its steps, `plugins/commands` has the command menu and the keys, `plugins/control` the page of plugins and the switches for tools, and `plugins/preferences` what a person set for themself. The agent can change or replace
  any of it while the page is open. [PLUGINS.md](PLUGINS.md) says how, and is what the agent reads.
- `codemode/` runs a script that the agent wrote, with tools as its only way out, and goes on with it after a restart. That is how the agent uses all that plugins give it, so each request to the model has one line for a plugin and not all of its tools.
  `codemode/sandbox` is the program for one script, with [QuickJS-ng](https://github.com/quickjs-ng/quickjs) in it.
- `host/` keeps a plugin's server side: a program that stays up, takes calls, works in the background and keeps data. `host/core.blood` is what Roam itself gives to plugins.
- What plugins promise each other has versions, in `contract/` of each plugin and of `roam/`, so a plugin that was made for an older one goes on working. The build checks it.
- `roam/` is the library plugins use, also for Markdown, icons and the creatures. The look is Studio's, in `plugins/frame/page/style.blood`. `starter/` is what a new plugin begins as.
- `plugin/` makes, builds and undoes plugins while Roam stays up, and turns them off and on. An app is a plugin too. `libraries/` has what plugins were built with in older versions, and says with which Blood. So a plugin that was made for them still builds. A build that crashes gives way to the version before it.
- `server/web/` is what's left in JavaScript: `core.js` swaps the plugins and draws their HTML, and `app.js` gives them data and does what they ask for.

If a change of your own makes the page unusable, open `/safe`: Roam as it was shipped draws it.

## What is core, and what is a plugin

The core is what must work for the agent to repair the rest: the server with its sign-in and roles, the sessions' logs, the agent's loop with shortening and waiting, the models' APIs, and the building and running of plugins.
It also has the agent's four hands, `read`, `write`, `edit` and `bash`, and `wait` and `codemode`. Everything else is a plugin, and new things should be too.

## What is ported from Pi Roam

[PORTING.md](PORTING.md) has every feature of Pi Roam, whether it is here, and where our design departs from Pi's.

| | Ported | Part | Missing | Left out |
| --- | --- | --- | --- | --- |
| Pi's 44 plugins | 4 | 32 | 5 | 3 |
| Their features, with the base | 217 | 51 | 115 | 7 |
| Studio's features | 31 | 8 | 1 | 0 |

Of 44 design decisions, 26 are the same, 16 differ and 2 are missing here.

## License

[MIT](LICENSE). Blood Roam is a rewrite of [Pi Roam](https://pi.dev/roam) by Earendil Inc., which is under the MIT license too. The icons in `roam/icons.blood` are Google's Material Symbols, under [Apache 2.0](licenses/material-symbols.txt). `codemode/sandbox/prelude.blood` is Pi's code, and `codemode/sandbox/quickjs/` is QuickJS-ng, also under MIT.
