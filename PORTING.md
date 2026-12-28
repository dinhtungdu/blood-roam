# What is ported from Pi Roam

What of Pi Roam is here, what is not, and where our design departs from Pi's.

- Pi Roam: `295ba95` of [Pi](https://github.com/earendil-works/pi), 2026-12-26. Paths that start with `src/`, `plugins/` or `docs/` after "Pi:" are in its `apps/roam`. `chord/` and `durable/` are in its `packages`.
- Studio: `d5560c2` of [pi-roam-plugins](https://github.com/unreallucas/pi-roam-plugins), 2026-12-27.
- Paths after "We:" are in this repo.
- It was made by reading the code of both, not by using every feature side by side.
- Ours is `dc3513f`, with what made it run on a Mac. The tests in `test/` passed there.

## 1. Summary

| | Ported | Part | Missing | Left out |
| --- | --- | --- | --- | --- |
| Pi's 44 plugins | 4 | 32 | 5 | 3 |
| Their features, with the base | 217 | 51 | 115 | 7 |
| Studio's features | 31 | 8 | 1 | 0 |

Of 44 design decisions, 26 are the same, 16 differ and 2 are missing here.

The marks, as in the lists below:

- `[x]` ported: a person or the agent can do it here
- `[~]` part: the line says what is missing
- `[ ]` missing
- "Left out": on purpose, as `TODO.md` says under "Decided"

**In short.** What runs is close to Pi: roles, the agent that goes on after a crash, waiting, jobs, live swaps, models. What a person builds with is not here yet. Pi is made of *things* in *places*, with a role for each. The base for that is here now, and the plugins still have to move onto it.

Keep the counts true with:

    lists() { sed -n '/^## 3/,/^## 5/p' PORTING.md; }
    lists | grep -oE '^- (\[[x~ ]\]|Left out)' | sort | uniq -c      # Studio's are in it
    lists | grep '^### pi\.' | sed 's/.* · //' | sort | uniq -c

## 2. Architecture

### Fix first

These get costlier with every plugin, because each plugin would build on what is there now. In order of what a late change costs. **1 to 6 come before more plugins.**

**1. Things in places.** (A1 to A4, A8, C9)
- Now: a plugin has no way to say "this belongs to that project and holds for its chats". So `prompt` keeps its own list of places with what is off there, and `computers` keeps its own `at`. Two plugins, two ways, and neither can be moved, shared or archived.
- Why first: of Pi's 44 plugins, 25 bring kinds of things or places: documents, boards, widgets, MCP servers, model providers, defaults, every set of tools. Each one built without this needs its data, ids, rights and screens changed later.
- The design is under "Things in places" below.
- Do: the core keeps places, things, roles and what is hidden where, in one table file with the server as its only writer. A plugin names its kinds in `about()`, and keeps its own data by the thing's id. Two programs can't share one commit, so making and deleting are written down first and tried again, as Pi does between its own stores.

**2. Who asks, and what they may do.** (A6, A7) Done.
- `about()` names every method of a server side, with the shape of what it takes and answers (`roam/shape.blood`, made from the struct) and the lowest role for people and for agents. Empty means only other plugins.
- A call has `by`: a person, the agents of a session, a plugin or Roam. `world/rights.blood` in the server checks the role for each call before the plugin hears of it, and `host/rights.blood` in the plugin's program the version and the shapes. That holds for the page, agents, other plugins and commands.
- The role counts in the place the call comes from, in all of Roam, or in the place that the input names. A place is an id with a parent, so 1 only has to add things to it.
- A session's agents are editors of it, and nothing elsewhere until someone gives them a role. The session is private then, as in Pi.
- A tool is a method with words for the agent. An agent whose role is too low doesn't get it.

**3. A session with several conversations.** (B1, B5) Done.
- A session has the place, the roles, the files, the pictures and the terminals. Its conversations are folders in it, `sessions/SESSION/1`, `2` and so on, each with a log and an agent program of its own. People write in the first.
- One id names a conversation: "SESSION.2". "SESSION" is short for the first. So a branch only needs a new number and where it began.
- A plugin starts others with `host.begin_conversation`. The end of one is a signal for the call that waits for it, or a message to where it was started.
- Stop reaches only the conversation it is pressed in.
- One with a name is a subagent. It can have a folder, a model and tools of its own, and be put away. The plugin `subagents` has the tools and the screens for it.
- A session in a list works, or needs someone, when any of its conversations does.

**4. What is stored of a message and an answer.** (B2) Done.
- An event's id is the number of its line, because a log only grows. The first line has the version of the format. Each event has its time.
- `by` says who wrote a message, as data: a person, an agent or a plugin. The agent gets a `<sender>` block in front of each, as in Pi, and the chat shows what a plugin or an agent wrote as one line that unfolds.
- A message can have a key of its sender, and a second one with that key isn't written. The page sends again with the same key when the connection broke.
- A plugin puts entries of its own in a chat with `host.add`: data, and words for the model if it wants. A part in `chat.entry.PLUGIN/NAME` draws them.
- A tool's answer has its data next to its text, in the shape that the method says.

**5. Tools: names, sets and code mode.** (B7, B8) Done.
- A tool is a method with words, called `PLUGIN__METHOD`, and so no plugin can take the place of another's tool or of Roam's own. A plugin's name can be `acme.reading-list`, and then its tools begin with `acme__reading_list__`.
- A tool says the shape of its answer, and gives it as data next to the text that the model reads. Roam's own do too. One without a shape answers its text.
- `run_call` in `agent/plugin_tools.blood` is the one way to a tool, with hooks, rights and the plugin's own check. A script's call goes through it too.
- The model gets one line for each plugin and looks up the rest. See "Code mode" below.
- Each tool has a switch in each place, all tools of a plugin have one together, and so have scripts. `host/settings.blood` has how the places come together, and `plugins/control` changes them.

**6. Addresses.** (D4) Done.
- Pi's order: the place, then a thing or a message in it, then after `-/` the view with its own part. `#SESSION.2/m/14` is a message of a helper, `#SESSION/-/files/home/me/a.md` a file next to the chat, `#PROJECT` a project, `#-/people` a view of all of Roam.
- `roam.link` in `roam/address.blood` makes them, and `placeNow` in `server/web/app.js` reads them. No plugin writes one by hand.
- `/t/THING` is there for 1. A project has an address and no page yet.
- Left for the screens: a dialog as a step of Back, and an app around a view.

**7. How each chat is doing, in lists.** (A9) Done.
- Each chat has a small file with it, the list carries it, and what each person has seen is kept for them. `host/sessions.blood` (`Facts`, `read_by`), `roam.mood`.
- Left: marks for other things and other marks such as pinned, once there are things (1).

**Can wait, but costs more later:** finer live data (D3), preferences and settings (D5), one shape for many kinds (A5), prompt sections (B6).

### Every decision

"Do" is what we should do: *follow* Pi, *keep* ours, *later*, or *decide*.

**A. The world**

| | Decision | State | Do |
| --- | --- | --- | --- |
| A1 | Places | same | keep |
| A2 | Things and kinds | same | keep |
| A3 | What comes down from above | same | keep |
| A4 | Making, moving, archiving, deleting | same | keep |
| A5 | Many kinds behind one shape | missing | follow, later |
| A6 | Rights for each action | same | keep |
| A7 | Who is asking | same | keep |
| A8 | Roles beyond places | differs | follow the rest |
| A9 | Lists, facts and marks | differs | follow |
| A10 | Requests and the inbox | same | keep |
| A11 | Which role wins | same | keep |

- **A1.** Pi: places in places, each of a kind a plugin adds; a session is a place too. `src/things/{tree,workspace}.ts`. We: the same. `chats` has the kind project. `world/table.blood`.
- **A2.** Pi: a thing has a kind, an id, a name and one place. A plugin declares the kind once and gets Settings, Share, lists, mentions and tools for it. `src/things/{kind,thing-server,store}.ts`. We: the same. `roam/part.blood` (`Kind`), `host/things.blood`, `world/things.blood`, `plugins/things`.
- **A3.** Pi: a thing holds in its place and below. A nearer one adds to it or takes over, and a place can disable it. `src/things/rules.ts` (`accessHere`). We: the same, but a place can't have back what one above it disabled. `world/table.blood` (`held`).
- **A4.** Pi: one way to make, move, archive, restore and delete anything, with hooks a crash can't lose. `src/things/{make,archive,removal}.ts`. We: the same, but for a report of what a move takes away. An archived session's agents rest where they are, as in Pi. `world/{table,things}.blood`, `plugins/things`.
- **A5.** Pi: `Machine`, `ModelProvider`, `AgentTools` and `Vault` are shapes that other plugins fill. `src/things/interface.ts`, `plugins/environments/contract.ts`. We: one kind of computer and the providers of one list, both built in.
- **A6.** Pi: a kind's *ticks* say which role gives which method, for people and agents. What isn't given isn't there. `src/things/{rung-table,admission}.ts`. We: the same for each method of a plugin. `roam/part.blood` (`Method`), `world/rights.blood`.
- **A7.** Pi: every call carries its caller, also an agent. `chord/docs/design.md` section 4. We: the same, as `Call.by`. `host/host.blood`.
- **A8.** Pi: a role on one thing, for a session's agents, a plugin's own roles, admin for a while, several owners. `src/things/{role-at,elevations}.ts`. We: people, groups and a session's agents in places and on things, admin for a while for a session's agents, one owner. `world/{table,roles,rights,requests}.blood`.
- **A9.** Pi: each row has its last activity, whether it works or needs someone, a summary, and marks for each person such as read and pinned. Lists come in pages. `src/things/{row-facts,marks,selection-list}.ts`. We: the host keeps `facts.json` for each chat: last activity, newest answer, failed, needs a person. `read.json` has what each person has seen. The list carries both, all chats each time. `pins.json` has who pinned it. Only for chats, with no marks of plugins and no pages. `host/sessions.blood` (`Facts`), `server/main.blood` (`Seen`).
- **A10.** Pi: an agent, plugin or person asks someone. The question shows in the chat and in the inbox, and the answer wakes who asked. `src/things/request-*.ts`. We: the same, in two places that make one list. What a chat waits with is in its log, and `host/asks.blood` reads it from there, so the card and the inbox can't differ. What a plugin asks on its own is in `roam.db`, and a step tells it the answer until that worked. A question says who may answer: a role in a place, some people, or whoever can make the thing that is asked for. It ends after a week, as in Pi. Where we differ: the agent waits for its answer instead of getting a message later. One answer ends a question, without Pi's votes (quorum, majority, everyone). A person can't ask, which Pi has without a screen for it. The agent isn't told when its admin ran out, because that would start it again. It is refused then, and the refusal says what to ask for. `world/requests.blood`, `roam/part.blood` (`Question`), `plugins/inbox`.
- **A11.** The same rules. Pi's table of cases is our test. Pi: `src/things/role-at.ts`. We: `world/roles.blood`.

**B. The agent (Durable)**

| | Decision | State | Do |
| --- | --- | --- | --- |
| B1 | Conversations in a session | same | keep, add branches |
| B2 | What an entry holds | same | keep |
| B3 | Work that outlives a crash | same | keep |
| B4 | Waiting without a program | same | keep |
| B5 | Helpers report back | same | keep |
| B6 | Prompt sections | differs | follow, later |
| B7 | Tool names and sets | differs | follow |
| B8 | Code mode | same | keep |
| B9 | Sending while it works, and Stop | same | keep |
| B10 | Tools at the same time | same | keep |
| B11 | Context: shorten, hand off, branch | differs | follow, later |
| B12 | Hooks | same | keep, add the rest |

- **B1.** Pi: a main conversation, subagents and branches in one session. `plugins/sessions/agent-thing.ts`, `durable/README.md`. We: the same, without branches yet, but a subagent can begin with a copy of the chat. `host/sessions.blood`, `host/helpers.blood`.
- **B2.** Pi: entries with an id, a kind, data, what the model reads, and an author. A message has a `requestId`. `durable/src/entries.ts`, `plugins/harness/contract.ts` (`InputAuthor`). We: the same, as lines of JSON. `agent/log.blood`, `host/sessions.blood` (`Said`).
- **B3.** Pi: every step is committed before it shows, and a call that was cut off isn't run twice. We: the same with an append-only file. A file is enough for one writer. Pi: `durable/src/harness/scheduler.ts`. We: `agent/{main,log}.blood`.
- **B4.** Pi: a call sleeps for a time or a signal. We: the same, also for hooks. A new message wakes it too. Pi: `durable/src/{signals,timers}.ts`. We: `agent/waits.blood`. A wait can carry a question with answers to press. The server takes one only from a person, checks that the call asks it, and writes down who pressed. No agent can press it, so none approves its own work.
- **B5.** Pi: the answer comes back as a message, also mid-turn. Stop in the main chat doesn't reach subagents. `plugins/subagents/tasks.ts`. We: the same. Each message says where its answer goes, to a conversation or to a call that waits, and the log says which messages an answer was for. `host/helpers.blood` (`Back`, `owed_in`).
- **B6.** Pi: named sections, and only what changed is sent, so the provider's cache holds. `durable/src/harness/prompt.ts`. We: one text made anew each time. A plugin that changes its words costs the whole cache. `agent/main.blood`.
- **B7.** Pi: full names, one namespace for each kind, and sets that a place switches off tool by tool. `plugins/harness/tool-switches.ts`. We: the same names, one namespace for each plugin, and a switch for each tool, for a whole plugin and for scripts. In Pi a place takes over a whole set from the one above it. Here a place says only what is different in it, so a switch further up still counts for all the rest. `agent/plugin_tools.blood`, `host/settings.blood`, `plugins/control/server/switches.blood`.
- **B8.** Pi: most tools are called from a script the model writes, in a sandbox, and scripts outlive a restart. `plugins/harness/codemode.ts`, `durable/src/codemode`. We: the same. `codemode/`, `agent/script.blood`. See "Code mode" below.
- **B9.** Pi: send now or after the run, take a queued message back, and Stop returns what was queued to its writer. `durable/src/harness/inbox.ts`, `plugins/sessions/stop.ts`. We: the same, as events in the log. An `asking` event says what the agent was given, and until then a message can be taken back. A stop gives people their messages back, drops those of other chats' agents, and keeps the rest, as in Pi. `host/queue.blood`, `agent/log.blood` (`claim`, `place_later`).
- **B10.** Pi: the calls of one reply run together, unless a tool says no. `durable/src/types.ts` (`toolExecution`). We: the same, each in a program of its own when there are several. No tool can say no yet. Changes of one file wait for each other. `agent/main.blood` (`run_calls`), `agent/script.blood` (`Hands`).
- **B11.** Pi: shortens early in the background, by hand and with words of your own, starts fresh with a note, and branches at any entry. `durable/src/harness/compaction.ts`. We: shortens when it must and by hand, and starts afresh with a note, as events in the log. Not early in the background, and no branches yet. `agent/shorten.blood`, `host/context.blood`.
- **B12.** Both: before and after a tool, before a request, before shortening. Pi also: before the provider's request, when the model wants to end, after a run. `durable/README.md` "Hooks". We: `roam/part.blood` (`About`). A tool that is named in `must_ask` doesn't run while its plugin is down.

**C. Plugins (Chord)**

| | Decision | State | Do |
| --- | --- | --- | --- |
| C1 | Where a plugin runs | differs | keep, Blood forces it |
| C2 | Its parts: server, page, agent | differs | keep |
| C3 | New code while it runs | same | keep |
| C4 | Places others add to | same | keep |
| C5 | Values and events | same | keep |
| C6 | Jobs | same | keep |
| C7 | Contracts with a version | same | keep |
| C8 | Kept data and its versions | same | keep |
| C9 | Clean-up when something goes | same | keep |
| C10 | On, off, needed, refused | differs | keep |

- **C1.** Pi: all server parts in one process, and one worker for each session. `src/{server,worker}.ts`. We: a program for each plugin and each agent, because one crash in Blood ends the whole program. Calls are JSON over a socket. `plugin/keep.blood`, `host/ask.blood`.
- **C2.** Pi: `server.ts`, `web.tsx` and `worker.ts`. We: `server/` and `page/`. The agent asks the server side, so a plugin's tools run once for all chats. `host/host.blood`.
- **C3.** Pi: a button or a command puts new code in, never a save. We: the same, and code that breaks gives way to the version before it, which Pi doesn't do. Pi: `src/applying.ts`. We: `plugin/{keep,page}.blood`.
- **C4.** Pi: registries. We: `adds` on the server side and slots on the page. Pi: `chord/docs/design.md` section 17. We: `host/added.blood`.
- **C5.** Pi: followed state and events. We: `follows` and `hears`, about 0.1 seconds late. We: `host/news.blood`.
- **C6.** Pi: work that a call starts and that outlives it. We: the same, with safe and unsafe ones. Pi: `chord/src/jobs`. We: `host/jobs.blood`.
- **C7.** Pi: typed contracts, and an older reader still works after a change. `chord/docs/design.md` section 27. We: the same with less to write. `about()` is the contract, and its shapes come from the structs. Whoever uses it names the version in the name, "notes@1/list". The provider keeps an old entry with `until` and answers it in its own `call`, so there is no table of mappings. `plugin apply` keeps a copy of each version and refuses a break. Only what no longer fits needs an entry. What Roam gives plugins is the contract of a plugin called roam, which the server answers on a socket: `host/core.blood`. The page's half is in `STEPS` in `server/web/app.js`. `roam/contract.blood` has the rules. A plugin's source is built with the libraries it was made with, which `plugin apply` keeps for each version of Roam's contract, so an update never breaks one that is only changed a little. `plugin/page.blood` (`libraries`).
- **C8.** Pi: tables, documents and values with versions and steps between them. `docs/data.md`. We: JSON files whose new fields need a default, or a name with a version and a step from each to the next, SQLite with migrations, and a version for each kind of job. An older file stays, because the version before may come back. `roam.db` has migrations. `log.jsonl` has a version, and `session.json` none. `host/doc.blood`.
- **C9.** Pi: when a thing, place, session or person goes, each plugin's step runs until it worked. `src/things/{lifecycle,workspace-changes}.ts`. We: the same for things, places and sessions, when they are archived, restored or deleted. A step is written down with the change and tried until its plugin did it. None for a person yet. `world/things.blood` (`do_steps`).
- **C10.** Pi: a manifest with a title and what it needs, switches, and names nobody else may take. `src/{plugin-manifest,plugin-selection}.ts`. We: `plugin.json` too, with less in it: title, what it is for, what it needs, and for one of others its name and version. A switch is a file in `off/`, so it counts also when nothing else works, and the safe page draws every built-in one all the same. What needs a plugin that is off goes along or is left on purpose, as in Pi. Six can't be off. A name that is taken is refused when a plugin of others is installed. `plugin/known.blood`, `plugins/control`.

**D. The page**

| | Decision | State | Do |
| --- | --- | --- | --- |
| D1 | How it is drawn | differs | keep |
| D2 | How a plugin changes the page | differs | follow in part |
| D3 | Live data | differs | follow, later |
| D4 | Addresses and Back | differs | follow |
| D5 | Commands, preferences, settings | differs | follow the rest |
| D6 | Texts in other languages | differs | keep, decided |
| D7 | Look by named values | same | keep, with Studio |

- **D1.** Pi: React components. We: WebAssembly that answers HTML, and a small core that changes only what differs. A plugin's page code can't reach the network, and a crash stays in its part. `LESSONS.md` has the reasons. `server/web/core.js`.
- **D2.** Pi: replace a part, which gets a *model* of what it draws and the finished pieces; add at a place; or say in place what shows elsewhere. `docs/ui-extension-points.md`. We: the first two, and a part that gives data to whoever draws the place, as rows for Home. A chat's menu has a place for more. The sidebar draws every row itself, so nobody can add to a row. `roam/part.blood` (`gives`), `plugins/sidebar`.
- **D3.** Pi: the server sends each changed value to who holds it, and long lists by page. `chord/docs/design.md` sections 11 and 22. We: the page hears which plugin or which chat changed, but only of what its person may see, and asks again. A chat is read in parts from its end, or around a message that an address names, and older ones come as someone scrolls. The list of chats is in the page whole, its newest with the page itself, and after a change only that chat comes. The sidebar draws a group in pages. Finer changes within a plugin's data are missing. `server/{news,log,list,page}.blood`, `server/web/app.js`.
- **D4.** Pi: `/at/w/PLACE…` with an app, a view and its own part. Back closes a sheet first. `src/things/{view-host,page-view}.ts`, `docs/page.md`. We: the same order after a `#`, without an app. Back closes a sheet first, too. `roam/address.blood`, `server/web/app.js` (`placeNow`).
- **D5.** Pi: a plugin declares a command, a personal setting or a settings page, and the menu, the keys and Settings follow. `src/api/v1/web/commands.ts`, `plugins/preferences`. We: commands the same, but a plugin's code keeps no functions here, so a command presses the element that has its name in `runs`. Pi has pages in the menu, and we open what the button opens. For the rest a slot for rows on the page Preferences, and each plugin keeps its own by the person's id. `server/web/core.js`, `plugins/commands`, `plugins/preferences`, `plugins/chat/server`.
- **D6.** Pi: texts in catalogs. We: English in the code.
- **D7.** Pi: every part draws with Elanor's names for colors, type and room. We: the same, with Studio's values and names, as far as Studio's CSS asks for them. `plugins/frame/page/style.blood`.

**E. Running it**

| | Decision | State | Do |
| --- | --- | --- | --- |
| E1 | Staying up and changing itself | same | keep |
| E2 | Work on other computers | differs | keep |
| E3 | Secrets | differs | follow |
| E4 | Settings in files, and an admin's rules | missing | decide |

- **E1.** Pi: a supervisor, and base changes need a restart. We: `roam` does the same, tries a new core with empty data first, and goes back by itself. Pi: `src/supervisor.ts`. We: `launch/main.blood`.
- **E2.** Pi: a small daemon on the other computer. We: SSH commands, so nothing is put there. It needs Bash there, on Linux or macOS. Pi: `plugins/environments/keeper.ts`. We: `host/computers.blood`.
- **E3.** Pi: an encrypted vault, a value for each thing. Only the server reads it, and a worker gets what one request needs. `plugins/secrets`. We: `keys.json`, which only the owner's account can read, and each agent reads it itself. `ai/keys.blood`.
- **E4.** Pi: `pi.json` and others, read live, with locks an admin sets. `src/config/config-reader.ts`. We: four environment variables.

### Things in places

The design for point 1 (A1 to A4, A8, C9). It follows Pi's `docs/target-api.md`, sections 3, 4, 8 and 11. "Built" at the end says how far it is.

**One table.** A thing has an id, a kind, a name and the place it is in. A place is a thing that can hold others: all of Roam (`roam`), a project, a session. So one set of rules and one set of actions fits all of them. An id is a number that is never used twice, and it says nothing about the kind.

- `roam.db` in the data folder has `things`, `roles`, `lent` (admin for a while), `hides` (what is hidden where), `steps` (what plugins still have to do), `asks` (what plugins ask people) and `book` (people, sign-ins, groups, invites).
- Only the server opens it, with the package `world`. A plugin and an agent ask over `run/roam.sock`. So an agent that was started before an update goes on working with the new server, and no plugin has SQL built in because of this.
- What a session is besides that stays in its folder: its computer, its working folder, its logs. What a thing is besides that is its plugin's.

**Kinds.** A plugin names its kinds in `about()`. Only the name is needed:

    kinds: [roam.Kind { name: "document" }]

| Field | What it says | Without it |
| --- | --- | --- |
| `place` | it can hold things, and `leaf`, that it holds no places | it holds nothing |
| `sets` | it configures its place and what is below. Agents then need admin to make, change, move or hide one | content: agents need editor |
| `one` | a nearer one takes over from those above, and a place has one at most | all of them count, the nearest last |
| `make` | the lowest role that may make one, or `nobody` but its plugin | editor |
| `takes` | the shape of what is needed to make one | only a name |
| `tool` | words for the model, which make it a tool | agents get no tool for it |
| `seed` | there is always one in all of Roam, which can't be moved, archived or deleted | there is none until someone makes it |

- The full name of a kind is `PLUGIN/KIND`. The core has `roam/session`. The plugin `chats` has `chats/project`.
- A method with `kind` is about one thing, which its input names as `thing`. Roam checks the role on that thing, and that it is of that kind.
- For each kind the plugin gets the method `make-KIND` without writing it. The page and the agent use the same one.
- `title` and `icon` say what people see. `Plugin.make` begins what is kept of a new thing, and `Plugin.step` hears what was done with one. Both have an empty body until a plugin writes one.
- The plugin keeps a thing's data in `things/ID`, with `host.thing` and `host.change_thing`. That file goes by itself when the thing is deleted. So a document is a kind, one struct and its methods.

**Who may do what.** The rules for roles stay (A11). A row can now be on a thing too.

- A thing that is used from a place below its own gives at most participant there, unless the role where it lives is higher. So whoever is let into one chat can use what comes down to it, and can't change it for the others.
- To rename: editor of the thing itself. To archive, restore or delete: editor of the place around it, or a person who is admin of the thing. To move: admin of the thing, and editor where it goes. A move changes who sees it, so only who may share it can do it.
- Whoever makes something is admin of it. Agents get no such row, as in Pi.

**What comes down.** A thing holds in its place and in all places below. A place can hide one from above ("Disable here"). For a kind with `one`, that hides all of that kind from above, and a new one in the place takes over ("Override here"). The core works this out once, for the page, for agents and for the plugin (`host.things_at`).

**Making and deleting.** Two programs can't share one commit, so the table has what is under way.

- Make: the row is written but nobody sees it. The plugin gets `make` with the input, and can refuse. Then the thing is there. After a crash in between, the row goes and the plugin gets `gone`.
- Archive, restore and delete take all that is inside along, in one commit. That commit also writes a step for each plugin that has to know.
- A step is tried again until the plugin did it, also after a crash or while the plugin was down. So doing one twice must do no harm. A plugin always gets the steps for its own kinds. With `steps: ["roam/session"]` it gets them for another kind.
- One archive has one time, and a restore brings back what has that time. What was archived before stays in the archive.

**The page and the agent.** The plugin `things` has the list, rename, move, archive, restore, delete, hide and share, for both. So `chats` no longer has its own. `#ID` is a place and `#ID/t/THING` a thing in it. The slot `thing.PLUGIN/KIND` draws it.

**Where we differ from Pi, and why**

- One table and one set of actions, where Pi has things and workspaces apart. We need half of the code, and a document can be archived like a chat.
- A role gives a method directly, without named ticks in between. We have that already (A6).
- What is in the archive can still be read by whoever could before, and not changed. Pi shows nothing of it. Our chats did this already, and it lets a person look before they restore.
- What is inside an archived place can't be restored alone. Pi then restores the places around it too.

**Left out for now**

- A plugin's own roles, and several owners (rest of A8). Nothing we have needs them yet.
- Kinds behind one shape (A5), marks of plugins (rest of A9).
- A place that shuts out everything from above at once ("Inherit things").
- A report of what a move takes away. The dialog says who gets it.
- `made`, a step after a thing is there. `make` and the plugin's own `work` do for what we have.
- Names of places that someone can't see on the way to one that they can. We show the nearest one that they see as the top.

**Built:** the table with people, projects and sessions in it; kinds, making and steps; what comes down, disabling and a nearer one taking over; the plugin `things`, with the settings of a place, the menu of a project or thing and the page around a thing. And `prompt`, `computers` and the keys as things. The contract with plugins is frozen since then. Version 2 of it has what code mode added: `tools` and `how` in `about()`, and `of` in an item of the chat. Version 4 has `roam/save`, for a file from a frame. Version 5 has `roam/earlier` and `roam/later`, for a chat that is read in parts. A plugin that was built before that takes `items` for the whole chat, so while one is there that reads them, the page reads all of it.

### Texts that several write at once

The design for `documents`, and for any other plugin with such a text. It is in `roam/together.blood`.

**What Pi does.** Every letter has an id that lives on when others write around it, and a server in the middle that puts all changes in one order (`src/things/text-*.ts`, 2400 lines with the npm package `articulated`). A page shows its own typing at once, and sends it as "after letter X".

**What we do.** The same server in the middle, without ids for letters. A change is a list of keep, cut and put, over the whole text. Each change that was taken makes the text one version newer.

- A page sends its change with the version it was made on. The server moves it over what others wrote since, and takes it. So nobody waits, and nobody is refused because someone else was faster.
- The page does the same with what comes in: it moves it under what its person typed and didn't send yet. Both sides use one function, in the library, and end at the same text.
- What someone puts in always stays. When one cuts a sentence while another writes in it, the new words stay where the sentence was.
- One change of a page is on its way at a time. What is typed meanwhile is one next change. Each has the page's name and a number, so one that is sent twice counts once.
- The server writes a change to its file before it says yes. The page keeps what it has no yes for, also over a reload, and sends it again until there is one. So a crash of either loses nothing that was on the screen a moment before.
- The last changes are kept, 200 at most. A page that was away for longer compares its last text with today's and goes on from there.
- An agent's `edit` replaces words in the text as it is now. Its `write` names the version it read, and only what differs from that version changes. In Pi, `write` takes away what a person typed in that stretch since.

**Why not Pi's way.** Ids for letters are needed when there is no server that sees everything, or when a change has to find its place after a year. We have the server, and the ids cost memory for each letter, their own shape on disk and a step that makes them new. Our way is about 250 lines, works on plain text, and one test with random writers, delays and lost answers shows that all end the same.

**What it costs.** A page asks for the whole text at each change, so a document has at most 500 KB. Pi has 2 MB. Finer live data (D3) would change that.

### Pages with JavaScript of their own

The design for `widgets`, and for any other plugin that runs HTML with a script in it. It is in `server/web/frame.html`, and in `core.js` under "Frames".

**What Pi does.** The server gives out an address that works once, and serves the widget there with rules that shut it in. Its page hears what the widget asks for and passes it on, 1500 lines of TypeScript for this one plugin.

**What we do.** An `<iframe page="METHOD">` in what a part draws. It loads `/frame`, which is empty and the same for everybody. The page around it asks the plugin for the HTML, as it asks for anything, and hands it over. So the frame needs no sign-in and no address of its own, and the server keeps nothing for it. A part names what the frame may ask of its plugin. That is all a plugin writes for it.

**What keeps it safe.** Whoever writes a widget is a model, or someone who can write to one. So its script is taken for hostile.

- The frame has an origin of its own, `null`, by the `sandbox` in the server's rules for `/frame` and again in the page. One without the other is enough. So it has no cookie, no storage, and can't read or change the page around it. The browser sends no sign-in with what it asks for, also when it walks to one of Roam's addresses by itself.
- Its rules let it load from https and nowhere else, so not from Roam at an http address, nor from other programs on this computer. Where Roam has an https address, it is a stranger there like any other site.
- It can't open windows, leave for another page, or take the whole page elsewhere. A form in it goes nowhere.
- It can only ask the page. The page looks from which frame that comes, takes only the methods that the part names, only those of the part's own plugin, and writes over what the frame says of the widget, the version and the frame's name. So a widget can't speak for another one. The server then checks the person's role, as with every call.
- A file is saved only when the person said yes, under a plain name and as bytes, so nothing in it runs as Roam.
- What it sends goes only to the chat that it is in. In a project it goes nowhere. Else whoever can write a widget there could speak as someone else in a chat of theirs.
- What it reports is told to the agent as data, on one line each, with who reported it.
- Roam's own page is in no frame of anyone (`frame-ancestors`).

`test/chrome/attack.blood` is a widget that tries all of it, some forty ways.

**What it can do, as in Pi.** It can send what it knows to any https address: its state, and the names of who has it open. It can send to the agent without a press. A script that never ends can hold up its frame, and in some browsers the page.

**The state.** One JSON object on the server, which steps change ("set this key"). A frame shows its own change at once and sends it with a number. The server's value says which numbers of each frame are in it. So nothing is shown twice, a change that is sent again after a crash counts once, and the page in between needs to know nothing of it. Pi's page puts the answers and the values in order for that.

### Boards

The design for `canvas`. It is in `plugins/canvas/server`.

**What carries a board: a frame.** A part of ours answers HTML and has no program in the browser. Each move of a finger would go through WebAssembly and a new drawing of the whole board, and a pen can't wait for that. So a board is an `<iframe page="page">`, as a widget is, with a program of its own that draws on two canvases: one with the items, and one with what is being drawn. The core knows nothing of boards. It got one small thing for any frame: `keeps`, a value in this browser, because a frame has no storage.

Measured on an M1, in a headless Chrome with a phone's size: a move is drawn in the same picture in which the page hears of it. With 4000 strokes on the board, moving all of it takes 3 ms a picture, 9 at most, and opening it 0.8 s. A finished stroke is on another page after about 0.1 s, 0.2 at most. No real iPhone was measured.

**How changes are put in order.** Pi has a row for each item and a list that every page follows. We have the same rows, in SQLite, and one number for each board that every change makes one larger.
- Each item has the number of the change that touched it last. A page asks for what is newer than the number it knows. An erased item stays with its number, so a page hears of it and undo has it back where it was.
- The server takes one change after the other. A change names only what it touches, and so two people never undo each other. Nothing has to be moved over something else, as in a text.
- A page gives what it draws an id. So one that is sent twice counts once.
- A page shows what its person did at once, keeps it in a list, and sends it in order. What is in the list lies over what the server says, until the server's number has it. The list is kept in the browser, so it outlives a reload, a crash of the plugin and a server that is away.
- What is under way, such as cursors, half strokes and what each one sees, is only in memory and goes along with the news, ten times a second at most. In Pi it is thirty.

`test/pretend/boards_tests.blood` has two people draw while the plugin and the server are killed and a page is closed.

**For a tidy diagram.** In Pi the agent works out where each word and each end of an arrow goes, from the numbers alone. Here a box has its words in it, and a line can say `from` and `to`. The server finds the place of both, and lines follow a box that moves. The agent sees the board as Pi's does, as a picture with a grid of the board's units.

### Code mode

The model has only Roam's own tools: `read`, `write`, `edit`, `bash`, `wait` and `codemode`. All that plugins give is for scripts. A request has one line for each plugin, and the model looks up the rest with `api()`. So a request with our plugins is 9 kB where it was 25 kB, and one more app costs 40 bytes.

**The engine.** `codemode/` runs one script, and `codemode/run_tests.blood` tests it with stand-in tools.

- `codemode/sandbox` is a program for one script, `bin/codemode`: QuickJS-ng 0.19.0 from its C sources, and Pi's prelude word for word. So `tools`, `ALL_TOOLS`, `text`, `image`, `console`, `store`, `load`, `exit` and the errors are Pi's.
- It has no files, no network, no environment, and can't start programs. macOS (`sandbox_init`) and Linux (seccomp) hold it to that. The tests try both.
- `codemode/run.blood` is for the agent: `open`, `next`, `answer`, `abort`, `close`. `codemode/lines.blood` has the lines between the two programs.
- After a restart it does what Pi does, a replay. The script starts again from its first line, with the same clock, the same random numbers and the answers it had, in their order. A journal for each script has the calls and answers.
- `codemode/source.blood` reads `// @options:`, for the time limit and the length of the output.
- `codemode/{declare,discover,rank,output}.blood` are Pi's `declarations.ts`, `discovery.ts`, `ranking.ts` and `output.ts`. For 110 tools and 24 questions, also with nasty schemas, their answers were the same as Pi's, letter for letter.

**In the agent.** `agent/script.blood`, tested by `test/real/scripts_tests.blood`.

- Each call of a script goes through `run_call`, as one of the model does: hooks, roles, the tools that a subagent was given, and the shapes. A call that was cut off runs again only if its tool is safe.
- Calls beside each other run at the same time, up to 16, each in a program of its own (`agent hand`). So one that breaks down, or that nobody needs any more, ends alone.
- A tool with a shape gives the script its data, also when that says that something failed. One without gives its text, up to 1 MB.
- The conversation's log has each call with `of`, the call of its script. By that the page shows it, and a signal or a person's answer finds it.
- When all that a script waits for waits itself, its program and the agent end. It starts again when one of them can go on, or when its time limit is over. A message of the person wakes each waiting call once.
- `tools` in a plugin's `about()` is its line in each request, and `how` is what comes with `api()`. Without `tools` the line has the names of its tools, so an app that was just made is found.
- `scripts_in` in `agent/script.blood` has the switch and the length of output of a place. Off, an agent has only its direct tools, as in Pi.

**Where it differs from Pi.**

- A program for each script, where Pi has a thread with WebAssembly. A crash or an endless loop ends only that program.
- The journal is one file for each script, with the calls in it, so it checks calls themselves. Pi checks how many there were.
- 128 MB for a script, where Pi has 64. Values take about twice the room here.
- A script can't catch "out of memory". In Pi's older engine it can.
- Functions can call each other about 1000 deep before a `RangeError`.
- A namespace is a plugin, where Pi has one for each kind of thing.
- `wait` is one of the direct tools, because an agent uses it by itself. Pi has schedules for that.
- The tool's words are Pi's but for the time limit, which they show without a number.
- Left out until something needs it: named types in `api()`, `models.*`, and the grammar that lets OpenAI's models write a script without quoting it.

### MCP servers

The design for `mcp`, and for any other plugin whose tools come and go. It follows Pi's `plugins/mcp` and `packages/mcp`.

**Tools that a plugin finds while it runs.** `about()` is made once, and a server says its tools later. So a plugin can have the hook "tools": the agent asks it before each request for groups of tools, and each group is a namespace of its own with a switch of its own. That is all the core knows. Nothing in it speaks of MCP.

**A program for each connection.** `plugins/mcp/server/link.blood` speaks with one server, in a program of its own. A crash in Blood ends the whole program, and what a server says comes from strangers. So one that breaks the reader takes only its own connection along. The plugin starts it when an agent or a page looks at the server, and ends it after ten minutes without use. What it finds stands in a file, so the plugin answers without asking it.

**One that hangs.** A plugin answers 32 calls at a time. So a server gets 8, and all of them together 20, and a call over that waits without a program, as any tool can wait.

**Signing in.** The page asks for the address, the person opens it, and the browser comes back to `/return/mcp`, which needs no sign-in in Roam, because a browser hides who it is on the way there. What counts is the secret in the address, once and for 15 minutes. As in Pi, that needs https or the computer itself, and otherwise the person pastes the last address.

**Where it differs from Pi.**

- Keys. A person can add a header or a variable for a program. Pi's servers have none yet.
- Pi shows a document of its own on pi.dev to those who ask for one instead of signing up. That is another program's name, so we only sign up.
- The tools that a server listed last are kept in a file, so after a rest nothing has to connect before an agent sees them.
- A server of a file is started for a chat by the plugin and not by the agent, and there is no switch for whether agents may change the setting. They need the role admin for it.
- A call may take 5 minutes, where Pi stops after 30 seconds.
- When an agent is stopped, a call that runs at a server goes on there until it is done.

### What a person can do, can the agent?

The rule: yes, by the same methods, within the role of its chat's agents. "People only" needs a reason. In a plugin, the reason is in `people_only` of the method, and `plugin apply` warns when there is none.

A chat's agents are editors of that chat, and nothing elsewhere until a person gives them a role. The agent can ask for that. So "with a role" below means that a person gave one first.

| A person can | The agent | How, or why not | In Pi |
| --- | --- | --- | --- |
| Use an app or any plugin | yes | `NAME__METHOD` | tools of the kind |
| Make, change, apply and undo plugins, turn one off and on | yes, as every command here | `control__apply`, `control__switch` and others, or the command `plugin` | `pi.control` |
| Install or update plugins of others | yes, once the owner said yes | `control__install`, `control__update_source`. What it is and needs is in the question, because a plugin runs as the owner and somebody else wrote it | `pi.control`, without asking |
| Look for updates by itself or not | people only | It is the owner's choice what their computer asks others for | people only |
| Switch the tools of agents, set what new chats start with | with a role: admin there | `control__switch_tool`, `chats__set_defaults` | `pi.harness`, `pi.sessions` |
| Choose light or dark | yes, for the person who asks | `preferences__set` | their settings |
| Change the core and go back | yes | `control__apply_core` and others, or the command `roam` | edit and `restart` |
| Start a chat, see chats | with a role | `chats__make`, `chats__list` | `session.make`, `workspaces` |
| Shorten a chat, start it afresh with a note, see how full it is and what it cost | yes, its own; elsewhere with a role | `context__shorten`, `context__handoff`, `context__figures`. Its words say to do the first two only when the person asks | the last two people only |
| See the steps of a chat, with what the model got | yes, in its own chat | `debug__steps`, `debug__text` | people only |
| Search in what was said | yes, in its own chat; elsewhere with a role | `search__find` | its own chat only |
| Rename and archive a chat, a project or a thing | yes, its own chat; elsewhere with a role | `things__rename`, `things__archive`, `things__restore` | `session.configure`, things tools |
| Move and delete one | with a role around it, and never delete its own chat | `things__move`, `things__delete` | things tools |
| Pin a chat | people only | Each person's pins are their own | none |
| Write to a chat, read its answer, stop it | with a role | `chats__send`, `chats__read`, `chats__stop` | `pi.agent-to-agent`, by networks of places |
| See subagents, write to one, stop it, put it away and bring it back | yes, the chat's main agent | `subagents__list`, `send`, `answer`, `stop`. Starting and changing them is the agent's alone, as in Pi: a person asks for it | `pi.subagents` |
| Choose the model and how much it thinks | yes, in its own chat; elsewhere with a role | `chats__choose`, `modeltools__models` | `session.configure`, `models` |
| Run a command on the page | people only | It is the person's own browser. The agent calls the methods behind it | none |
| Change their own shortcuts | yes, for the person who asks | `commands__set`, `commands__list` | their settings |
| Open a view on the person's page | a document, a widget or a board | `documents__show`, `widgets__show` and `canvas__show`: it opens next to the chat on a desk, unless the person is writing, and a phone has a line to press. Other views it links to in its answer. Later, with tabs | `open` |
| Write in a document, comment on it, answer, bring an earlier text back | yes | `documents__edit`, `write`, `comment`, `reply`, `resolve`, `restore` | tools of the kind |
| Send comments on a document to the agent | people only | It tells the agent what a person said | `send` |
| Use a widget, look at its versions, see who has it open | yes | `widgets__state`, `change_state`, `read`, `frames`, `run` | tools of the kind |
| Paste HTML as a new widget | yes | `widgets__make_widget`, `write`, `edit` | `make` |
| Draw on a board, erase, bring back what was erased | yes | `canvas__draw`, `change`, `erase`, `restore`. It sees one with `canvas__view` | tools of the kind |
| Clear a board, send a view of one to the agent | people only | The one takes everyone's work at once and can't be taken back. The other tells the agent what a person said | people only, `send` |
| Send from a widget to the agent, save a file from one | people only | The one tells the agent what a person did. The other is about the person's own computer | `send` |
| Make a project | with a role | `chats__make_project` | `pi.coding` |
| Give roles, invite, make groups, make private | with a role: admin there | `things__share`, `things__invite`, `things__private`, `things__group` and others | Share tools |
| Take a person out of Roam, sign out a browser, make a link for another one | people only | It is about who someone is. Pi keeps it for people too | none |
| Save a key, or sign in to a provider | people only | An agent never holds a key. It asks for one with `things__request`, and goes on once it is there | `request` |
| Be admin | asks | `things__ask_admin` and `things__drop_admin`. A person says yes, and for how long | `ask-elevation` |
| Read what waits in the inbox | yes, of the chats it can see | `inbox__list` | `requests` |
| Answer a question | people only | An agent would approve its own work | people only |
| See the computers | yes | `computers__list`, without addresses | `things` |
| Let agents work on a computer, remove one | with a role | `computers__agents`, `things__delete` | roles, `remove` |
| Add, try and trust a computer | people only | A person signs in there and compares its key | people only |
| Add an MCP server, change it, connect anew | with a role: admin there | `mcp__make_server`, `mcp__configure`, `mcp__reconnect` | tools of the kind |
| See how MCP servers are doing | yes | `mcp__list`, `mcp__look`, `mcp__files` | the same |
| Sign in to an MCP server, sign out, add a key | people only | An agent never holds a key. It asks with `mcp__ask_sign_in` | `ask_sign_in` |
| Turn the servers of `mcp.json` files on and off | with a role: admin there | `mcp__set_files` | the same |
| Look at files, change and download them | yes | `read`, `write`, `edit`, `bash` | the same |
| Use terminals | yes | `terminals__open`, `send`, `read`, `list`, `close` | the same |
| Look at Git changes | yes | `git` with `bash` | the same |
| Comment on lines of a change | no | Later. The comments are only in the browser until they are sent | `pi.vcs` |
| Read what agents are told | yes | `prompt__here` | `config` |
| Write instructions, turn skills and files off | with a role: admin there | `prompt__write`, `prompt__set` | the same |
| Attach files to a message, name things with `@` | no need | It writes paths and ids. In a message to another chat they are words. In Pi too | the same |
| Send after the work, take a message back | people only | They are about what a person wrote. An agent that writes to another chat is read at its next step | the same |
| Copy and paste, open `/safe` | people only | They are about the person's own browser | none |

Two things to know. The page uses `things` for what a chat's menu does. To write, stop and choose a model it still asks the server itself. And `plugin ask` asks as the owner, for a person at the command line and for trying a plugin, so `people_only` doesn't stop it.

### To decide (Tung)

1. **Settings in files and an admin's rules (E4).** They are for companies. Advice: leave out the admin's part until someone wants it.

## 3. Every plugin

In the order of the alphabet. What we have and Pi doesn't is under "More here".

### pi.agent-to-agent · part

- [x] The main agent lists, messages, reads and stops the agents of other chats, where a person gave it a role
- [ ] A network for each place: only chats in it reach each other
- [ ] A chat's own inbox: open to all of its network, or only replies
- [ ] An admin's agent passes both
- [~] A message shows under the name of the chat it came from. Missing: as data, so it is only a name now
- [ ] Share says whom a person can reach through the agent

### pi.auth · part

- [x] Sign in with OpenRouter in the browser
- [x] Sign in with ChatGPT, by pasting the address it ends at
- [x] Type a key
- [~] A sign-in that failed says why. Missing: other ways to try
- [ ] A code to type on another device, with a QR code
- [ ] One form that every plugin can use, such as for an MCP server
- [ ] The sign-in runs on the server, with Cancel. Here its secret half waits in the browser's tab
- Left out: sign-ins that use another program's app ID

### pi.backup · missing

- [ ] Back up to a folder on any of the computers, as things change
- [ ] Each chat and the server's own data, with how each one stands
- [ ] Pause, go on, and change the place
- [ ] A recovery key
- [ ] Restore a new Roam from a backup, on Home and by command
- Left out: backup to Radius

### pi.canvas · part

- [x] A board in a chat or a place, live for everyone who has it open. Also in New…, in lists, with `@` and on Home
- [x] Pen, text, eraser, colors, three widths
- [x] Undo and redo of your own steps
- [x] Everyone's cursor, and following someone's view
- [x] The agent makes, sees, draws, changes and erases, and people who have the board open watch it draw
- [x] Send a view with a note to the agent
- [x] Clear, for an admin
- [ ] The tools of a board in the command menu, with keys that a person can change. They have Pi's keys while the board has the focus
- [ ] Two people write in one text with a cursor each. Here each writes in a field of their own, and both texts are put together when they are done
- [ ] A switch for each tool, in each place
- Differs: a cleared board can't come back, as in Pi. "Boards" in part 2 has the rest
- More here: words in a box and on a line, lines that hold on to two items, and `restore` for the agent. What was drawn without a connection outlives a reload

### pi.chrome · part

- [x] A crash in one part leaves the rest of the page
- [x] Your name, your browsers, a link for another one, sign out
- [x] Light and dark: as the device has it, or your own choice
- [x] One bar at the top, which plugins add to
- [ ] A sign while the page is offline
- [ ] Your settings, over any page
- [x] Switch app, from every page
- [ ] Bigger and smaller text
- [~] The page of plugins. Missing: the one of an admin's rules
- [ ] The app everyone starts in

### pi.coding · part

- [x] New chat with a folder, a project and a computer
- [~] Projects, also in each other. They have a name, chats, things and roles, and a folder and a model for new chats. Missing: private from the start
- [x] The sidebar: chats below their project by last activity, projects by name, and folds
- [~] On a phone the list comes over the page. Missing: by a swipe
- [~] Views beside the chat: one at a time, half the page. Missing: tabs, splits, more than one
- [~] Share, and who has access. Missing: who is here now
- [x] A start page: where, which model, and the first message makes the chat
- [x] Rename, Move, Archive and Delete from a chat's menu
- [x] Pinned chats
- [x] The archive, with Restore
- [ ] A place's things in the sidebar
- [~] Hide the sidebar. Missing: change its width
- [x] The inbox: what waits, with the same card as in the chat, and the history. It has no Previous and Next, because every card is on the page
- [x] Settings of all of Roam, a project and a chat
- [x] The agent makes a project
- [~] Places for plugins: sidebar sections, a chat's menu, what is next to it, the bar. Missing: a row of the sidebar, more in a project's menu

### pi.commands · part

- [x] Cmd+K: commands and places in one list, the best match first
- [x] A command knows where the focus is. The element nearest to it is pressed, and an open dialog keeps the page's own out
- [x] Keys for commands, also in two steps
- [~] Your own keys, recorded or typed. Missing: import and export, a key that hands the command a value, and Change keys from the menu
- [x] Keys for everyone in a file, `keybindings.json` in the data folder. A wrong entry is left out, and the page says why
- More here: the agent changes someone's keys for them

### pi.context · ported

- [x] The agent searches its own earlier messages, also after a summary or a fresh start
- [x] And reads them back word for word
- [x] Hand off: a fresh start with a note, in the same chat. By the agent when the person asks, and by the person
- [x] Switches for the three, as for every tool
- Differs: a script of the agent can hand off too, because here only scripts call a plugin's tools

### pi.control · ported

- [x] New code goes live in the server, the agents and open pages
- [x] A build that fails leaves the old code
- [x] A new plugin from a working starter
- [x] Restart with a changed core, after a try
- [x] The agent does all this with the commands `plugin` and `roam`, and with tools that answer data
- [x] A page of plugins: state, version, what failed, README. For the owner only
- [x] Turn a plugin off and on. What can't be off says why
- [x] What a plugin needs, and what needs it, before one is turned off or on
- [x] What an apply would change, by file and line
- [x] Plugins from Git or a folder. The owner sees what one is and needs before anything of it is built, and what an update changes. Roam looks once a day whether there is one
- Left out: plugins from npm
- Differs: an agent asks the owner before it installs or updates what others made. A plugin of others is built with the libraries it was made with. There is no command to install one, only the page and the tool
- More here: a version that breaks gives way to the one before it, and `/safe` draws the page as it was shipped

### pi.debug · part

- [~] What the model got: the instructions and its own tools, each time they changed. Missing: by section. Chats from before this have none
- [x] Each request with its tokens, cache and cost, next to the chat as "Steps"
- [x] What fills the context, counted by letters
- [~] The log as it is stored. A step unfolds to its whole text. Missing: the raw events and the state

### pi.docs · part

- [~] The agent knows what it is and where the guide is. It reads all of `PLUGINS.md`. Missing: a list, and one section at a time
- [ ] Each plugin's own docs
- [ ] A switch for the tools

### pi.environments · part

- [x] The computer Roam runs on, and others beside it
- [x] The prompt says where the tools work
- [x] A chat whose computer was removed is refused
- [~] Who may use one: editors in its place, and a switch for agents. Missing: roles for each, and only watching
- [~] Pick the computer and folder for a new chat. Missing: change them later
- [ ] Whether it can be reached now
- [ ] An empty folder for a chat without one
- [ ] A place where plugins add to a computer's settings

### pi.files · part

- [x] Folders and files next to the chat, also on another computer
- [x] The way up as links, and hidden files on request
- [x] Text, Markdown and pictures
- [x] Download, and copy the path
- [ ] Folders as a tree
- [ ] A tab for each file
- [ ] Sound, video, PDF and web pages
- [ ] Colored code, line numbers, open at a line
- [ ] Upload to a folder
- [x] Attach files to a message, also by drop and paste, up to 25 MB. They are copied to the computer the chat works on
- [x] `@` finds files and folders, also among 30,000 and on another computer
- [ ] A path in an answer opens the file
- [ ] Someone who may only look sees the chat's folder
- [ ] Pickers for a folder or a file that other plugins use
- [ ] Other plugins add viewers
- More here: an open folder or file follows changes by itself

### pi.git · part

- [x] What isn't committed, new files too, and the branch's commits
- [x] The branch it started from
- [x] The diff of one commit, or of what isn't committed
- [x] It takes no lock and stops after 15 seconds
- [~] It runs nothing the repository sets up. Filters such as Git LFS still run
- [ ] The diff of several commits
- [ ] A new folder with 100 files or more as one line

### pi.harness · part

- [x] The model and how much it thinks, from the next request on
- [x] Tools, words for the prompt and hooks from plugins
- [x] A hook refuses a call, changes it, or lets it wait for a yes
- [x] Work goes on after a restart
- [x] A busy provider is tried again
- [x] A conversation that gets too long is shortened
- [x] Who wrote a message, also when an agent or a plugin did
- [x] The agent asks a person: answers to press, or words of their own, in the chat and the inbox, also only some people
- [x] Code mode, with its switch and the length of its output in a place. See "Code mode" in part 2
- [x] Tools at the same time
- [x] The output of a command while it runs
- [~] The agent finds, renames, moves, archives and deletes chats. Missing: opens them for the person, and the same for things and places
- [x] The agent gives roles, invites people and makes groups, where it is admin
- [x] The agent asks to be admin for a while, and gives it back
- [~] The agent asks a person to make something, such as a key. Missing: suggestions for the form besides the name, and a new key for a provider that has one there
- [x] A switch for each tool, in each place

### pi.home · part

- [x] A start page, as Studio has it. The apps are in the bar
- [ ] The first run: a model provider, then the model for new chats
- [~] The model for new chats. Missing: the providers there
- [x] What plugins have for the person, as rows
- [ ] A page for guests

### pi.host-bridge · left out

- Left out: what the Mac and Windows apps need from the page. The later iPhone app may need some of it

### pi.html-widgets · part

- [x] The agent makes a widget in a chat or a place, with every version kept, and shows it next to the chat. Also in New…, in lists, with `@` and on Home
- [x] State shared live by everyone and the agent
- [x] Who has it open, with a live value of each
- [x] A widget sends a value to the agent, as the person's message
- [x] It saves a file, after a question
- [x] The agent reads its errors and runs code in it
- [ ] A switch for each tool, in each place
- Differs: `onsubmit` works in a form, which Pi's frame never tells a widget of. The agent sees a value at its next step, where Pi waits until its work is done. An error names the line from the `<script>` on, because the HTML is written into the frame. "Pages with JavaScript of their own" in part 2 has the frame
- More here: plain HTML looks like Roam, light and dark, and a widget has the look's colors. A person can look at the older versions

### pi.layout · missing

- [ ] Splits to resize, and groups of tabs
- [ ] Drag a tab to sort, move or split
- [ ] A preview tab that the next one replaces
- [ ] One view at a time on a phone, with chips
- [ ] Keys for all of it

### pi.markdown-documents · part

- [x] A document in a chat or a place, also in New…, in lists and on Home
- [~] Several people and the agent write at once. Missing: the others' cursors, and undo after someone else wrote
- [x] The agent makes, reads, edits and writes it, and shows it next to the chat
- [x] Comments on selected text, sent to the agent together
- [x] Named with `@`, and the agent reads its text
- [ ] Formulas and diagrams
- [ ] A switch for each tool, in each place
- Differs: a comment is in the document as soon as it is written, for everyone, and sending tells the agent of it. In Pi it is in one browser until it is sent. At most 500 KB, where Pi has 2 MB
- More here: agents comment too, a comment has answers and can be closed, and earlier texts are kept: when another one goes on writing, after ten minutes, and before much of the text goes. The last 50 of each document

### pi.mcp · part

- [x] A server at an address, or a program on this computer
- [x] Signing in to one, also from a question of an agent in the inbox. Also keys that only a person adds, which Pi has not
- [x] Its tools under its own name, with types, and a switch for each. One that is still connecting is said to be, and a call waits for it
- [x] Servers from `mcp.json` files, of Roam, the computer and the project, also on another computer
- [x] The agent adds one, and asks a person to sign in
- [ ] An admin's rules for what servers may reach. They wait for E4

### pi.mentions · part

- [~] A list under `@` while you type: people, chats, projects, things, skills and files in one, the best first. Missing: models, a name with a space in it while you type it, and Tab to go into a folder
- [~] What is named is a link in the chat. Missing: a chip in the message box, where it is only words, and people have no page to open
- [x] The agent gets what each one holds in a `<mention>` block, with its ids, as its own tools could read it
- [ ] A sign in the box when the agent can't read it. The agent is told
- [x] Other plugins add what can be named
- [ ] A path or name in an answer is a chip too

### pi.model-tools · part

- [x] The agent lists image and classifier models
- [x] It asks a classifier
- [x] It makes pictures, which the chat shows, and their price is kept
- [~] Pictures are saved with the chat. Missing: on the computer the chat works on
- [x] Switches

### pi.onboarding · missing

- [ ] A tour through the real Roam, in 12 steps
- [ ] It goes on where you stopped, on any device

### pi.ports · missing

- [ ] An address for a program on a port, for you or for anyone
- [ ] The agent opens, lists and closes them
- [ ] A list for each computer
- Left out: Radius as the way there. So we need a way of our own

### pi.preferences · part

- [~] A person's own choices, kept on the server for every browser: the theme, and the chat's two. Missing: one way for every plugin to keep them
- [x] A plugin adds a choice or a page of them

### pi.prompt · part

- [x] Instructions for all chats, a project or one chat, which add up
- [x] `AGENTS.md` and `CLAUDE.md` from home and every folder above the chat
- [x] Skills from home and the project, also only when named
- [x] `@` names a skill, and the agent gets its text
- [x] `/` fills in a saved prompt, with its arguments
- [x] Lists of what was found, and why a file isn't used
- [x] Each kind off for a place, or only the home folder's, or only the project's
- [x] The agent writes instructions, where a person made it admin
- [x] Several texts for one place, each with a name

### pi.providers · part

- [x] The models of pi.dev's list, with prices, fetched once a day
- [x] The Anthropic and the Chat Completions API
- [~] The Responses, Gemini, Vertex, Mistral, Bedrock and Radius (pi-messages) APIs, written and tested against samples. Missing: a try on a real account
- [x] Thinking, pictures, caching and cost
- [x] A picker with search, and how much the model thinks
- [x] Keys from the environment
- [~] Your own list of models, in a file for all. Missing: one server of your own beside the others, on the page
- [~] One key for each provider in a place, and the nearest one counts. Missing: several in one place
- [ ] The nearest letters in the search ("snnt" for Sonnet)
- [ ] The last models you chose come first
- [ ] Refresh the list
- [ ] Headers, addresses and limits for a model
- [ ] A key from a variable or a command
- [ ] How long the cache holds, and keeping it warm
- [~] The agent lists models. Missing: it changes a provider
- [ ] A model named with `@`

### pi.public-address · part

- [~] One more host name, `ROAM_HOST`, set at the start. Missing: several, on the page
- [ ] Links use that name
- [ ] Listen on more than this computer

### pi.radius · left out

- Left out: machines, remote access, tools, people and backup through Radius. Its models work with a key

### pi.runner · ported

- [x] A program for each chat that works
- [x] It ends when nothing is left to do, and starts again when something is
- [x] After a crash it goes on, and stops trying after three times
- [x] Two never work on one chat
- [x] Stop ends all it started
- More here: a turn goes on while the server restarts

### pi.search · ported

- [x] What was said, in all chats you may read, also in the archive. In the command menu while you type, and on a page of its own
- [x] A result opens the chat at that message, also one far up in a long chat
- [x] The agent searches its own chat with the same index
- [x] Chinese, Japanese and Korean words
- Differs: the newest come first. Pi sorts by how well they fit, which SQLite in Blood can't do yet
- More here: Vietnamese with and without its marks, the agent searches the other chats it has a role in, and what was said is found at once, also in a chat that no agent has open

### pi.secrets · part

- [~] Keys are in a file that only the owner's account can read. Missing: encrypted
- [x] The page never gets a key
- [ ] A secret for each thing, gone with it
- [ ] The key in the Mac's Keychain
- [ ] Change the key, and move to another vault
- [ ] A recovery key

### pi.sessions · part

- [x] Make a chat
- [x] The first message names it
- [x] Several people write in one chat
- [x] A new chat starts with the model, its thinking and the folder that are set for its place, or else with the model chosen last
- [x] Rename
- [x] Archive and restore. Its agents rest meanwhile, and go on after
- [~] Delete, with its files, roles and terminals. Missing: what a plugin that was down keeps of it
- [x] Move to another project
- [ ] Work in another folder
- [x] What is new since you last looked
- [ ] Who is here
- [ ] Messages to the people, which the agent hears later
- [x] What the chat cost, with its subagents and tools
- [ ] Branch a chat
- [x] The agent makes chats, names them and changes their model
- [x] A plugin reads a chat's answers and speaks under its own name

### pi.shell-env · missing

- [ ] Keys from the shell's own settings
- [ ] A change there counts without a restart

### pi.sign-in · part

- [x] A link that signs in another browser, once, within 10 minutes
- [x] An invite asks for a name and gives a role
- [x] Someone who is signed in gets the role as themself
- [x] Your browsers, with sign out. One unused for 400 days ends
- [x] Only a hash of each sign-in is kept
- [~] The owner's link. It works again and again. Missing: once, and 10 minutes
- [ ] A command that prints a fresh link
- [ ] A QR code
- [~] Signing out sends the open page away. Missing: its stream of changes isn't cut
- [ ] The owner signs out someone else

### pi.ssh · part

- [x] Add a computer: address, user, port
- [x] Sign in with Roam's own key
- [x] Or with this computer's SSH setup, for the owner only
- [x] A person compares the host key, and a changed one is a warning
- [x] Try it, and say in words what is wrong
- [x] Commands, files, Git and terminals work there
- [ ] A password, or a key you paste
- [ ] Put Roam's key there with the password
- [~] Change a computer. It can be renamed and moved to another place. Missing: another address
- [ ] Names from the SSH setup to pick from
- [x] The other computer can be a Mac or run Linux

### pi.subagents · part

- [x] Start one with a name, a model, a folder and its tools
- [x] Start with the task alone, or with the chat so far
- [x] Send, read its answer, change, stop, list
- [x] Its answer comes back as a message, also mid-turn
- [x] Once: it is put away when it answered
- [x] An answer in a given shape
- [x] A bar over the message box: how many work, how many failed
- [x] The list: Failed, Running, Done, Archived
- [~] A tab with its chat and a message box. Missing: more than one at a time, which needs the tabs of `pi.layout`
- [x] Open one from the command menu
- [x] A switch
- Differs: a tool that isn't there is refused by name, where Pi leaves it out without a word. On a phone the list is a sheet
- More here: the bar says when one waits for the person

### pi.terminals · part

- [x] Several for each chat, next to it, with colors and what went by
- [x] They outlive the page, new code and a restart
- [x] On the computer the chat works on
- [x] The agent opens, types, waits, reads, lists and closes
- [x] A card in the chat opens the agent's terminal
- [x] A row of keys on a phone
- [x] Closing asks when something runs
- [~] One size for all: the window that was drawn or typed in last. Missing: only typing counts, and a scaled view for the others
- [ ] Mouse clicks in programs
- [ ] Watch only, for someone who may only look
- [ ] The agent reads the screen with what went by
- [ ] Start again in the same place
- [ ] A sign for output you haven't seen
- [ ] A computer's terminals in its settings
- [~] Switches for the tools. Missing: commands

### pi.things · part

- [x] Four roles and none, with Pi's rules
- [x] Groups
- [x] Private places
- [x] Share: who has access, from where, and change it
- [x] Invite links: role, how often, how long, a note, who came, end them
- [x] Take a person out of Roam
- [~] Everyone and all groups, on one page. Missing: a page for each, and all invite links
- [x] A role on one thing
- [x] A role for a chat's agents
- [ ] Roles of a plugin's own
- [~] Admin for a while, for a chat's agents. Missing: for people, a narrower place than was asked for, and a sign in the chat while it lasts
- [ ] More than one owner
- [ ] An invite that joins a group
- [x] New: what can be made here, with its form
- [x] Settings of a place: its things and what comes from above
- [x] Override here, disable here
- [~] Move, for a chat, a project or a thing. Missing: what it would take away
- [~] Forms for an agent's questions. It asks with answers to press or a line to write. Missing: several fields

### pi.tools · part

- [x] `read`, `write`, `edit` and `bash`, here or on the other computer
- [x] `read` looks at pictures
- [x] `read` from a line on, and how many. It says how to go on
- [x] A picture that is too large for a model is made smaller, and a photo is turned upright
- [~] `edit`: several changes at once. Missing: a match when only quotes, dashes or spaces at a line's end differ
- [x] `bash` with a limit the agent sets, else 10 minutes. The chat shows its output while it runs
- [~] A card for each: name, input and output. Missing: diffs, code and a link to the file
- [x] A switch for each, in each place
- [ ] How much output they give

### pi.transcript · part

- [x] The answer while it is written, with Markdown and tables
- [x] Thinking and tools fold away
- [x] Pictures
- [x] What the agent read when a plugin changed a message
- [x] The box keeps what you typed, also when sending failed
- [x] Stop
- [x] A line shows where the chat was shortened or started afresh, and unfolds to what the agent got. Stop cancels a shortening
- [x] A run of work as one line that sums up, and unfolds where it stands
- [~] The steps of a run in a view of their own. They unfold in the chat instead, as Studio wants what unfolds to. Missing: the view beside it
- [x] How much shows, as your own choice
- [x] Copy and Quote
- [x] When a message was sent
- [x] A long chat loads in pieces, from its end or around a message that the address names. Older ones come as you go up, and what you read stays where it is
- [x] A button to the end
- [ ] Colored code and formulas
- [x] A picture opens large
- [x] Send after the run: hold Send, or Alt+Enter. What waits has Edit and Cancel
- [x] Stop puts what was queued back in the box, on whichever browser is there first
- [x] A message can be edited and sent again
- [x] Shorten by hand, with `/compact` and words on what matters, or from the menus
- [x] How full the context is, the cache and the cost. The line has the first and the last, and a press shows all
- [~] A link to one message works. Missing: a button that copies it
- [x] A plugin's own kind of entry

### pi.translations · left out

- Left out: other languages. Texts are in the code, so this gets costlier. Decided

### pi.vcs · part

- [x] Commits and files with their counts of lines
- [x] Comments on lines, sent to the agent together
- [x] A file with many changes starts closed
- [~] Comments not sent yet stay in the browser's tab. Missing: kept on the server
- [ ] Several commits, or all of the branch at once
- [ ] Old and new side by side
- [ ] Colored code, and the changed words marked
- [ ] All lines of a file
- [ ] The files as a tree
- [ ] The agent leaves, answers and resolves comments
- [ ] A comment is found again after an edit
- [ ] The repository of a subagent
- [ ] Other systems than Git

### The base (`src/`) · part

- [x] `roam` starts it again after a crash
- [x] A core that doesn't come up gives way to the one before it
- [x] A crash of a plugin's page code reaches the agent
- [x] Other host names and other sites are refused
- [~] Commands: plugins, and `roam` for the core. Missing: stop, status, sign in, settings
- [ ] Several Roams on one computer, each with its folder
- [ ] Settings in files, read while it runs
- [ ] What an admin allows
- [ ] A name and files for a plugin that nobody else can take
- [ ] Install it on a phone or desktop as an app
- [ ] The page opens without a connection
- [ ] Releases to install. Here you build it
- [ ] Measured times, for finding what is slow

### Chord · part

- [x] New code takes over without a gap in calls
- [x] What a plugin opens is closed in reverse
- [x] Values, events, jobs and places for others
- [x] Work in the background that stops with the plugin
- [~] Live values on the page, asked for again as a whole. Missing: only what changed, to those who may see it
- [~] Tables, files and jobs with steps between versions. Missing: a test that opens old data of each plugin
- [x] Contracts with types and versions
- [ ] An object for each caller, with only what they may use
- [ ] Lists by page that stay live
- [ ] Data for one thing, gone with it

### Durable · part

- [x] A step is stored before the next one
- [x] A cut-off call isn't run twice, unless it is safe
- [x] A call waits for a time or a signal, for days
- [x] New tries, and shortening when the provider says too long
- [x] The log keeps what the model no longer gets
- [~] The cost of each answer, tool and summary. Missing: of requests that failed
- [x] A helper that belongs to a call, or to the chat and goes on after the call
- [x] The same message sent twice counts once
- [~] Several conversations. Missing: branches
- [x] A fresh start with a note
- [ ] Shortening early, in the background
- [ ] A run that failed goes on without a new message
- [ ] A limit on turns
- [ ] Work after a run, such as tests
- [ ] A chat others can only read, a part at a time

## 4. Studio

Tung's look for Pi Roam. It is our default. This is what it does beyond colors. How a plugin is drawn in it is in `PLUGINS.md` under "The look".

### Look

- [x] Colors, corners, type and room by its values, light and dark
- [x] What you work in lies as panes on a quiet ground
- [~] Sheets and dialogs move, and only the thing used moves. Missing: on the way out
- [x] Less motion when the system asks for it
- [x] Plain signs, no emoji

### Creatures

- [x] One for each chat, drawn from its id, the same everywhere
- [x] Asleep, walking while it works, lit when it needs you
- [x] A folded project shows who is awake
- [x] It goes from its row on Home to the title and back

### Home

- [x] The message box on top, and New chat with its aurora
- [x] Needs you, Working, Next, Earlier. What is empty isn't there
- [x] Everything in one list, at most three of a kind
- [x] Rows from plugins, such as what comes up today
- [x] The list holds still while you point at it
- [x] Cmd+J goes there and back

### Around

- [x] The apps by name at the top right, each where you left it
- [~] People, Keys, Computers and Preferences are under the person's name, and the Inbox after the apps. Missing: Settings after the apps
- [x] Needs you in the bar, with a key: to the one that waits longest
- [x] The chat's name on top, whatever is open below
- [x] What can be done with a chat, from its name
- [x] One press archives, with Undo
- [~] The sidebar's foot: hide it. Missing: how much it shows, once there are things
- [x] With the sidebar hidden, its chats stay as creatures

### The chat

- [x] Your words and the answers, and nothing else at the calm levels
- [x] Messages of agents and plugins as one quiet line that unfolds
- [x] Several in a row as one, "4 updates"
- [x] A question, a yes or no and a failure always show, as a card. An answered one is a quiet line
- [x] A picture you sent, over your words
- [x] Copy, Quote and the time come under the pointer or at a press
- [x] What you read stays where it is while more loads

### On a phone

- [~] The bar at the foot: Home, the apps, and the Inbox with a count. Missing: Studio's characters
- [~] A chat ends in one row: replies, a small pill, Stop. Missing: suggested replies and the microphone, which nothing here has yet
- [x] The pill opens the message box, and it goes when left empty
- [x] The way to the chat's end, with a dot for a new answer
- [~] The line with model, branch and cost, when you want it. It has the model, how full the context is and the cost. Missing: branch
- [x] Archive, Rename and Pin at a press on the name
- [~] Room for the keyboard. Tried in Chrome, with a keyboard beside the page and one over it. Missing: a look at it on a real iPhone

### For plugins

- [x] The same creature in a plugin's list
- [~] Panes, tabs and a question's card, by a mark. The card comes by itself for any tool or hook that waits with a question. Missing: panes and tabs
- [ ] What of a plugin stays in the phone's row

## 5. Order of work

Each stage needs the one before it.

**1. The base.** Done.
1. Who asks, and the lowest role of each method (A6, A7)
2. What is stored of a message and an answer (B2)
3. Several conversations in a session (B1), with room for branches
4. Tool names, and answers as data (B7)
5. Addresses, made by one function (D4)
6. How each chat is doing, in the list (A9). Done

These touch the same few files, so one worker does them one after another: `host/`, `agent/log.blood`, `server/main.blood`, `server/web/app.js`. The look of the chat, the message box, Home and the sidebar can go on beside it.

**2. Things.**
1. Places, things and roles in the core, with projects in projects (A1, A2, A8)
2. Rename, move, archive, delete, and clean-up in plugins (A4, C9)
3. What comes down from above, and the Settings of a place (A3)
4. Move `prompt`, `computers` and the keys over. This shows whether it holds
5. A switch for each tool and for code mode (B7, B8). Done

**3. Every day.**
1. Subagents, and tools at the same time (B5, B10). Done
2. Requests and the inbox (A10)
3. Studio's Home, the sidebar and the foot of the phone
4. Preferences and settings (D5). The theme and what new chats start with are there
5. Attach files, `@`, Copy, Quote, send later, Stop gives back. Done
6. Search and the context tools. Done
7. The page of plugins, with on and off. Done

**4. More than coding.**
1. Documents, first alone and then with several writing at once
2. Widgets. Done
3. MCP servers. Done
4. Boards
5. Agents that write to each other
6. Finer live data, once a plugin with much data is slow (D3)

**5. Running it.**
1. The vault, then backup
2. A public name and ports
3. Keys from the shell, a model server of your own
4. What the model got, docs by section, the first run and the tour
