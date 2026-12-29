# Changing Roam and building on it

Roam is a small core with plugins on it. Everything on the page is drawn by plugins, and a plugin can also run on this computer, keep data,
work in the background, give the agent tools and change how the agent works. All of it changes while Roam runs.
An app is a plugin with a server side that keeps its data, methods to use it, and a page. A button on the page calls a method, and you call the same one from a `codemode` script with `await tools.NAME__METHOD(args)`: for you, that is pressing the button.
What a person can do in an app, you can do too. Your scripts have its tools from your next step on, also in the middle of an answer, and open pages show at once what you did.
The files this guide names, such as `host/news.blood`, are next to it, in the folder it is in. That is the code plugins are built with. `core/source` in Roam's data folder is only a copy to change the core in, and may be old.
The built-in plugins are in `plugins/`, and their source is the best example of each thing. The last part is about the core.

| Command | What it does |
| --- | --- |
| `plugin new NAME` | makes a small app that works from the start: a number and a button, on the page and as tools. NAME is lowercase letters and digits, with dashes and dots between them, such as `notes` or `acme.reading-list` |
| `plugin edit NAME` | copies a built-in plugin to the person's folder, to change it |
| `plugin apply NAME` | builds it and puts it live, and shows the tools that your scripts have now, with what they take and answer. If that fails, the version before it stays and the output says why. It warns of what a person can do in it and you can't |
| `plugin undo NAME` | stops using the person's version, so a built-in one with that name comes back |
| `plugin update NAME` | has a plugin that was made for an older Roam built with today's libraries. Only when it needs something new from them |
| `plugin list` | every plugin: how it is doing and what it is for |
| `plugin changes NAME` | the lines that `plugin apply` would put live |
| `plugin off NAME`, `plugin on NAME` | turns plugins off and on again. What they kept stays |
| `plugin ask NAME METHOD JSON` | asks the running server side and prints the answer. From your shell it asks as you, with the role of this chat's agents, and from a person's as the owner. JSON can be left out |

Your scripts have the same as `control__list`, `control__look`, `control__apply` and so on, with answers as data. `control__install` takes plugins of others from a Git repository or a folder, once the owner said yes.

Before you say that it works, try it with its tools: do what the person would do, then read back what the page would show. `plugin ask` does the same for a method you have no tool for. That also goes for what
should happen by itself after something in another plugin. Undo what you only did to try it.

Prefer the smallest change. To add something, make a new plugin with a part in a place. To change one piece, make a new plugin
with a part that `replaces` it. Use `edit` when most of a built-in plugin must change, because that copy no longer gets Roam's updates.

| The person wants | Make a plugin with |
| --- | --- |
| your commands, or another tool of yours, to look different in the chat | a part in the slot `chat.tool.bash`, or `chat.tool.PLUGIN__METHOD` for a plugin's tool. It is drawn once for each call, with the input in `item.input` and the output in `item.text` |
| messages or replies to look different | a part that replaces `chat/user` or `chat/reply` |
| something under a reply, next to Send, in the bar or in the sidebar | a part in that place, from the list of places below |
| other colors, fonts or spacing | a part in the slot `over` that draws only a `<style>` |
| an app, or a new screen | `plugin new`, and change what it made: the methods on the server side, and a part in `view.NAME`. A view is an app: it stands in the bar by itself, under the `title` and `icon` of its part |
| an app to show on Home what is there for the person | a part in `home.rows`, as described under "Home" |
| something more in a chat's menu | a part in `chat.menu` |
| something next to the chat, such as a preview | a pane: a link in `side.tabs` and a part in `side.NAME` |
| you to be able to do something new | a tool on the server side |
| you to use an MCP server | nothing: add it with your `mcp` tools |
| something people make several of, each with a name, a place and roles of its own: documents, boards, lists | a kind of thing on the server side |
| one app to react to another | `follows` or `hears` on the server side |
| an app with a lot of data, or one to search in | tables on the server side |
| something that takes long, with its progress on the page | a job on the server side |
| something to happen by itself: every hour, when a file changes, while nobody looks | `work` on the server side |
| a chart, a form, a checklist, a game or a small tool, now | nothing: make a widget with your `widgets` tools |
| a diagram or a sketch to go on with together, now | nothing: draw on a board with your `canvas` tools |
| you to do something later or again and again, in this chat | nothing: use your `wait` tool |
| a tool that needs an answer from the person or from outside, which can take days | a tool that waits |
| helpers that work next to you | nothing: use your `subagents` tools |
| an app that has an agent do something | a conversation started by the server side |
| you to know something, or to work in some way, in every chat | nothing: write it down as instructions, as your own instructions say. A guide for one kind of task is a skill: a folder with a `SKILL.md` in `~/.agents/skills` |
| you to always or never do something, whatever you are told | a hook on the server side, with `must_ask` when nothing may get past it |
| something to happen to what they write before you read it, such as a short name that stands for more | the hook `message`, with a list of the names in `composer.menu` |
| something of yours to be named with `@` in a message | an entry in the place `mentions@1/types`, as described under "Names in a message" |
| another way of storing sessions, calling models or starting you | a change to the core, with `roam edit` |

## A plugin's folder

    NAME/plugin.json   its title, what it is for in a sentence, and what it can't work without: {"title": "Costs", "about": "What was spent, and on what.", "needs": []}
    NAME/README.md     what it does and how to use it, for people and for agents. The page of plugins shows it
    NAME/page/     draws parts of the page. It runs in the browser as WebAssembly and can't reach files or the network
    NAME/server/   keeps running on this computer. Leave it out when nothing needs it, and leave out `page` when it only adds tools

Both use the library `roam`, and the server side also uses `host`. Read `roam/part.blood` for its functions and `roam/data.blood` for the data.
Never copy a whole built-in plugin to change one part of it: `replaces` does that.

`needs` in `plugin.json` names only plugins without which nothing of yours works, such as the one whose place all of it is drawn in. Turning one of them off then asks about yours too. What you only use when it is there doesn't belong in it.
Any plugin can be off, so what you read of another can be missing.

**To share a plugin**, put its folder in a Git repository, at the top or several in `plugins/`, with a `name` in its `plugin.json` that begins with yours, such as `ann.clock`, and a `version` if you like. Keep the file `roam`, which `plugin apply` writes: it says for which version of Roam's libraries it was made, and every Roam builds it with those.
Others install it by the repository's address, see its texts first, and get what you change there as an update. A folder on this computer can be used in the same way, where it is.

Blood in short: a list in a struct or one you `push` to is a `Vec<T>`, and `[T]` is only for a parameter that is read. An empty one needs its type:
`let out: Vec<Line> = []`. Compare `u64` with `u64`, as in `let i: u64 = 0`. A struct in a state or in data needs `@derive(std.Json)`, and `pub` fields. Variables are `let x = 1` and can change without `mut`. `${...}` in a text puts a value in, and `$$` is a dollar sign.
Text has no `+`, so add to one with `text.push(more)`. `x ?? other` gives another value when there is none or it failed. `if x is .Some(v) { }`
opens an option, and `match` has arms like `"a" => b`. There are no `if let`, `?.` or stored closures, and passing a value on often needs `.clone()`.

## The page side

The page asks one function everything, and `a.what` says what it wants:

- `parts`: the list of parts, each with its `name`, the `slot` it is drawn in, an `order`, the data it `reads`, and what it `replaces`.
- `draw`: the HTML of the part `a.part`. `a.given` is what the slot gives it, `a.state` its state, and `roam.data<T>(a, "name")` the data it reads.
- `happened`: the person did something. Answer with a new state (`roam.state(...)`), with `calls`, or both.

This plugin puts a Copy button under every reply, and draws the person's messages in another way. It has only a `page` side:

```blood
namespace mine.page

@derive(std.Json)
struct Copy { pub text: str }

fn answer(a: roam.Asked) -> roam.Answer {
    if a.what == "parts" { return roam.Answer { parts: [
        roam.Part { name: "copy", slot: "chat.reply.foot" },
        roam.Part { name: "user", slot: "chat.user", replaces: "chat/user" },
    ] } }
    // Both get the item from their slot. Say what happened before drawing: it is asked with the same `a.part`.
    let item = roam.from<roam.Item>(a.given) ?? return roam.Answer {}
    if a.what == "happened" { return roam.Answer { calls: [roam.Call { to: "roam/copy", args: roam.json(Copy { text: item.text.clone() }) }] } }
    roam.Answer { html: roam.view { v => v.el("div") { v =>
        if a.part == "copy" {
            v.class("item")
            v.el("button") { v =>
                v.on("click", "copy")
                v.text("Copy")
            }
        } else {
            v.class("item user")
            v.attr("style", "background: var(--semantic-color-background-fill-secondary-negative)")
            v.text(item.text)
        }
    } } }
}

@export("part")
pub fn part(input: [u8], mut out: [u8]) -> u64 { roam.serve(input, mut out, { a => answer(a) }) }
```

`plugin apply` says how each part looks on the open page now. Check there that it is on the page and draws what you meant.
A part that is not on the page may only be waiting for its place, such as a view nobody opened.

The code keeps nothing between two questions. What must stay goes in the state, which outlives new versions of the code and
a reload of the page. Read it with `roam.from<T>(a.state) ?? T {}`, so an older shape can't break it. Never keep a password in it.

Write HTML with `roam.view { v => ... }`, which makes every text safe by itself, also in an attribute:

| In a `roam.view` | It writes |
| --- | --- |
| `v.el("li") { v => ... }` | an element, with what is written in the braces inside it. Conditions, loops and functions of your own that take `mut v: roam.View` go in there too. Call those with `row(mut v, item)` |
| `v.say("small", text)` | an element that holds only a text |
| `v.text(text)` | a text |
| `v.class("name")`, `v.attr("href", to)`, `v.has("disabled", !may)` | an attribute of the element they stand in. `has` writes it only when it is true |
| `v.on("click", "add")` | `on-click="add"`, and so for every name in the table below that begins with `on-` |
| `v.html(...)` | HTML as it is, for what `roam.icon`, `roam.creature`, `roam.slot` and `roam.markdown` give. Never for a text that someone wrote |

HTML can also be a text of your own, as most built-in plugins still have it. Then every text goes through `roam.safe` first. `roam.markdown` makes a text safe too. A link in Markdown can also go to a place in Roam: `[costs](#-/costs)`.
Scripts and `onclick` don't run on the page. Use these attributes instead:

| Attribute | Meaning |
| --- | --- |
| `on-click`, `on-contextmenu`, `on-input`, `on-change`, `on-submit`, `on-focusout`, `on-close` | something happened, with this name. `a.happened.value` is the field's value, or `data-value` when the element has it. For a form, `a.happened.fields` has every field by its `name` |
| `value`, `selected`, `checked` | drawn from the state, they follow it. A field without them keeps what the person typed |
| `enter-sends` | on a textarea: Enter sends its form. Under a finger it is a new line |
| `on-hold` | on a button: a second way, for who holds it for a moment, presses it with the right button, or presses Alt+Enter in its form. `title` should say what it does |
| `takes-files` | on an element with an `<input type="file">`: files that are chosen, pasted in it or dropped near it are sent to Roam at once, and this name is told how each goes. `a.happened.fields` has its `key`, `name`, `size` and `state`: sending (`sent` is the percentage), sent (`file` is what `roam/say` takes, at `/api/uploads/FILE` until then, and `picture` isn't empty when a browser can show it) or failed (`why`) |
| `cursor` | on a textarea with a `value`: where the cursor goes after you changed the text, as the browser counts letters. `a.happened.fields` of `on-input` has the text up to the cursor in `before` |
| `keep-end` | on something that scrolls and holds everything in one element: stays at the end while it grows. Further up, what the person reads stays where it is. With `keep-end="later"` its end isn't the end, because more comes after it that isn't there yet: then nothing is held at the end |
| `on-write` | on a textarea in which others write too: tells every change, with the text it has now in `a.happened.value` and the one before in `a.happened.fields` as `was`. When its `value` changes from elsewhere, the cursor and the selection stay at their words. See "A text that several write" |
| `on-select` | words in it were selected, which `a.happened.value` has, or none are any more. Give what is in it `data-from` and `data-to`, such as where a paragraph stands in its text: `a.happened.fields` has the `from` of the first one, the `to` of the last one, and as `before` what stands before the words in the first one |
| `on-fresh` | with a `key` and `data-at`, a time in milliseconds: told once when it came on the page within ten seconds after that time, to open something that an agent just made. Never on a phone, nor while the person is writing |
| `page` | on an `<iframe>`: the method of your plugin that gives HTML with a script of its own. See "HTML with a script of its own" |
| `on-keys` | on a textarea: it keeps nothing and tells every key, for a game, an editor or a terminal. `a.happened.fields` has `key` (the browser's name, with `ctrl`, `alt` and `shift` when they are held), `text` or `paste` |
| `picks` | on a list of buttons in a form: the arrow keys go through them while the person types in the form's field, Enter or Tab presses the marked one, and Escape hides the list until it is drawn again |
| `on-leave` | the person is done with the element: the `focus` went elsewhere, a `press` or a `scroll` beside it, or a phone's `keyboard` was put down. `a.happened.value` has which |
| `on-focus` | the cursor came into it |
| `on-seen` | it came in sight, or nearly, told once. For the rest of a long list. Give the next one another `key` |
| `focuses` | on a button: puts the cursor at the end of the field with this id, after what the press changed was drawn |
| `end-of` | on a button: goes to the end of the element with `keep-end` that has this id, and has `data-now-shown` while there is more below |
| `high-as` | the element's height as a CSS variable, such as `--chat-foot`, for what must keep clear of it. With `high-for`, the `id` of an element, only that one has it, which is much quicker where a lot stands. Say then `@property --NAME { syntax: "<length>"; inherits: false; initial-value: 0px }` in your style |
| `at-rest` | takes the cursor away from what is in it |
| `on-size` | how many letters fit in the element, as `80x24`. Told when it comes on the page and when that changes |
| `keep-focus` | on a button: pressing it leaves the focus, and a phone's keyboard, where it is |
| `on-escape` | on a field: Escape was pressed in it |
| `at-press` | on a `<dialog class="pop">`: a menu at what was pressed, with `at-press="end"` ending there. On a phone it is a sheet |
| `on-back` | on something that lies over the page and isn't a dialog: the browser's Back tells this name instead of leaving the page. A dialog closes by itself |
| `runs` | on a link or button, also a `hidden` one: the name of a command that presses it. See "Commands and keys" |
| `on-chord` | on a field: tells the keys pressed in it as text, as `mod+shift+e`, two within a second as `mod+k s`. Plain letters are typed |
| `keep-still` | on a list whose rows have a `key`: while a person points at it or scrolls, rows stay in their places, and what changed is drawn a moment later |
| `flies` | on an element that stands for one thing on two pages, with that thing's id: it moves from where it was to where it is |
| `autofocus` | on a field: gets the focus when it comes on the page, except on a phone |
| `key` or `id` | tells apart the items of a list, so each keeps its focus and scrolling when others come and go |

In a form's list with `picks` the first is marked until the person goes to another one. Buttons that other plugins add in a slot inside it count too.

With `takes-send` on such a list, sending the form presses the marked button, for a text that is a command and no message.

A list that loses items at one end needs a `key` on each item and on what stands after it, or the fields after it are made anew.

A `<dialog>` opens as soon as it is drawn. Draw it only while the state says it is open, and close it on `on-close`. A press beside it and the browser's Back close it too. Don't open one from another: change what is in it.

A part that offers something where nobody draws it answers `gives` instead of `html`, as in `roam.Answer { gives: .Some(roam.json(rows)) }`. Whoever offers the place reads all of them as `parts/SLOT`, one list, with `from` in each for the plugin it is from. It is worked out again when something those parts read changes.

`roam.slot(name, key, given)` makes a place for other plugins. `roam.slot_from(name, key, data)` gives its parts one piece of data and
draws only them again when that changes. The data can end in an argument, as in `"files/list/$path"`, which the server side gets as one text.
`roam.slot_about(name, key, method, args, given)` gives the parts data and something besides that you know, such as the thing it is about, which they read with `roam.beside<T>(a)`.
In a search that changes with each letter, put `keeps` on the `<roam-slot>`: what is there stays until the next answer came.
When it says no, the parts get `{ "problem": "why" }`. An answer with `"final": true` never changes, so it isn't asked for again. `roam.built_in("chat/reply", a.given)` draws the part you replaced, to put something around it.

### Places

| Slot | Where | Drawn there now |
| --- | --- | --- |
| `page` | the whole page | `frame/frame` |
| `over` | on top of the page | `frame/problem`, `frame/done`, `chats/menu`, `people/share` |
| `bar.title` | the start of the bar over the page | `frame/title` (100), `frame/beside` (200) |
| `bar.end` | its end | `frame/waiting` (100), `frame/apps` (200), `inbox/sign` (300), `frame/person` (900) |
| `dock` | a phone's bar at the foot | `frame/dock` |
| `dock.end` | the end of that bar, for what is on every page | `inbox/dock` |
| `person.menu` | the end of the menu under the person's name | `commands/person` (50) |
| `home` | Home, at the empty address | `home/home` |
| `home.rows` | rows for Home, given and not drawn | |
| `start` | where a chat begins, on Home, at `#-/new`, and at a project's address | `home/start` |
| `view.NAME` | the page of an app, when `place.view` is NAME in all of Roam, at the address `#-/NAME`. What follows is in `place.what` | yours. `people/view`, `keys/keys`, `computers/view`, `control/view` and `preferences/view` are settings |
| `side.place` | the settings of the place, next to a chat and at `#PROJECT/-/place` | `things/beside` |
| `thing.PLUGIN/KIND` | what is in a thing, at its address `#PLACE/t/THING`, under its name, which stays while the rest goes by. `a.given` is the `roam.Thing`, with the person's `role` on it. Read what you keep of it with `slot_from` | yours |
| `make.PLUGIN/KIND` | the form for a new thing, for a kind that needs more than a name. `a.given` is the place as a `roam.Thing`. Once it is made, tell `things/place` with `roam/part`: `made`, with the id as its value. That closes the form and opens the thing | yours |
| `place.project` | instead of `start`, the main side at a project's address. The project is `place.at` | |
| `chat.menu` | the end of a chat's menu. `a.given` has the `session` | `context/menu` |
| `sidebar` | the sidebar, which only the chats have | `sidebar/sidebar` |
| `sidebar.header` | its top | `commands/search` (order 100), `sidebar/new` (200) |
| `sidebar.list` | its middle | `sidebar/sessions` (100) |
| `sidebar.foot` | its end | |
| `side.tabs` | the links at the top of what is next to the chat. Link to `roam.link(place.with("NAME", ""))`, and draw it as open with `roam.current(place.view == "NAME")` | `subagents/tab` (50), `files/tab` (100), `changes/tab` (200), `terminals/tab` (300), `prompt/tab` (400), `debug/tab` (500) |
| `side.NAME` | what is next to the chat when `place.view` is NAME, at `#SESSION/-/NAME`. What follows in the address is in `place.what`, for you to say what is open | `subagents/pane`, `files/pane`, `changes/pane`, `terminals/pane`, `prompt/pane`, `debug/pane` as `steps` |
| `chat` | the main side of a session | `chat/chat` |
| `chat.header` | after the chat's name in the bar | |
| `people.access` | who may do what in a place. `a.given` is a `roam.Access` | `people/access` |
| `chat.user`, `chat.reply`, `chat.thinking`, `chat.summary`, `chat.fresh`, `chat.note`, `chat.error` | one item of the chat. `a.given` is a `roam.Item` | `chat/user`, `chat/reply`, … |
| `chat.entry` | something that a plugin put in the chat, as one quiet line | `chat/entry` |
| `chat.entry.PLUGIN/ENTRY` | one kind of those, instead of `chat.entry`. Then it always shows | |
| `chat.tool` | any tool call, also a `roam.Item`, among the steps that a press unfolds | `chat/tool` |
| `chat.tool.TOOL` | the calls of one tool, such as `chat.tool.terminals__open`, instead of `chat.tool`. While the call waits for a person without a question of its own, it stands in the chat | |
| `chat.result` | under the steps: what a call made for everybody to see, such as pictures | `chat/result` |
| `chat.ask` | a call that asks a person something, or did | `chat/ask` |
| `chat.working`, `chat.clock`, `chat.only` | the pieces of a line of steps: what goes on now, for how long, and what the only step holds | `chat/working`, … |
| `preferences` | what a person sets for themself, as `<h3>` and `<ul class="rows">` on the page Preferences | `preferences/theme` (50), `chat/detail` (100), `commands/way` (200) |
| `place.sets` | what is set for a place and holds below it, as `<h3>` and `<ul class="rows">` in its settings. `a.given` is the place as a `roam.Thing` | `chats/defaults` (100), `control/tools` (200) |
| `menu.places` | places for the command menu, given and not drawn | `subagents/places` |
| `menu.found` | what else fits what is typed in the command menu, as `<button type="button">`s. `a.given` has the `text`, and `none` when no command or chat fits | `search/menu` |
| `keys` | changes to the keys of commands, given and not drawn, as `roam.KeyChange` | `commands/given` |
| `chat.reply.foot` | under a finished reply. `a.given` is its `roam.Item` | |
| `chat.above` | between the chat and the composer | `subagents/bar` (50) |
| `composer` | the box to write in. With `{"start":{"at":"roam","cwd":"","on":""}}` as `a.given` its first message makes a chat there | `composer/composer` |
| `composer.menu` | above the box, while something is typed. `a.given` has the `text` so far, and in `word` the word at the cursor, such as `@rea` | `mentions/menu`, `prompt/menu`, `context/slash` |
| `mentions.list` | the list under `@`, with what was found as `a.given` | `mentions/list` |
| `composer.controls` | next to Send | |
| `composer.below` | under the box | `models/model` (100), `context/line` (200) |

A part without an `order` has 100. One with `kept: true` keeps its state in this browser for good, which is for how the person set something up, such as what they folded.

### Apps

Every part in a slot `view.NAME` is an app: it stands by its `title` at the top right, and by its `icon` (one of `roam.icons`) in a phone's bar at the foot. A press goes back to where the person left it. A view that is seldom needed isn't an app but one of the settings, under the person's name: give its part `settings` with the lowest role in all of Roam that sees it there, or "none" for everybody. With `settings: "hidden"` it is in neither, and your plugin has a way there of its own.

### Home

Home is one list of what is there for the person, and any app can add to it. Its part in `home.rows` reads its data and gives rows:

```blood
struct Row { pub id: str, pub name: str, pub line: str = "", pub when: str = "last", pub at: i64 = 0, pub icon: str = "", pub to: str = "" }
```

`when` is `now` for something at work, `next` for what comes up today, or `last`. `at` is the time it was touched, or comes, in milliseconds. `line` is one quiet line, and `to` its address, from `roam.link`. Give `[]` when there is nothing. Home decides the order, the look and how many fit.

### Commands and keys

What a person can do on a page can also be a command: Cmd+K, or Ctrl+K, finds it by its name, and it can have a key. Name it next to the parts, and put its name in `runs` on what does it:

```blood
return roam.Answer { parts: [...], commands: [
    roam.Command { name: "add", title: "Add an expense", icon: roam.icons.ADD, keys: ["mod+shift+e"], terms: ["Cost"] },
] }
// and where it is drawn
"<button on-click=\"open\" runs=\"add\">Add</button>"
```

A command can be done while such an element is on the page, and doing it presses that element. For one that has no button of its own there, draw a `hidden` one in the slot `over`. With several, the one nearest to the cursor counts, and while a dialog is open only what is in it.
A title is a verb and what it is about, and ends with "…" when it asks for more first. `keys` are ctrl, alt, shift, super or `mod` (Cmd on a Mac and Ctrl elsewhere) with one more key, or two steps with a space between. Give few, because the browser needs its own. People change them for themselves under Preferences, and `keybindings.json` in Roam's data folder changes them for everyone.
Another plugin's command is "PLUGIN/NAME": `roam/run` does it. The data `commands` has all of them, with their keys, and `here` for those that can be done now.

Chats, projects and apps are in the menu too. To add places of your own, make a part in the slot `menu.places` that answers `gives` with a list of `{ name, line, icon, to }`, where `to` is from `roam.link`.

### The look

`plugins/frame/page/style.blood` has the values and what is drawn with them, and `around.blood` next to it what stands around the work: the bars, the sidebar, Home and menus. It is a ground with panes on it: the sidebar and the bars are the ground, and what a person works in is a pane.

- **A page of its own**: `roam.page("Books", html)` gives a pane and the name at its top, which on a phone is in the bar. Something next to the chat is in a pane already.
- **Colors, corners and sizes** are CSS variables. The ones you need most: `--studio-ink`, `--semantic-color-text-secondary` (second ink), `--studio-hair` (a hairline), `--semantic-color-background-surface` (a quiet card), `--studio-raised` with `--studio-lift` (a raised one),
  `--studio-failed`, `--studio-needs`, `--studio-corner` (a control or row), `--studio-pane-radius` (a card), and `--studio-small`, `--studio-text` and `--studio-work` (12, 13 and 15 pixels on a desk, 12, 14 and 16 on a phone). They follow light and dark, so never write a color of your own.
- **Buttons**: `<button>` is a quiet fill. `primary` is the one main button of a screen, `danger` deletes, and `quiet` has no ground. `quiet sign` is for only an icon and needs an `aria-label`. A link looks like a button with the class `button`.
- **Rows**: in `<div class="list">`, a link or button is a row to press, as in the sidebar: an icon or creature, then `<span class="name">`, then `<span class="time">`. `<ul class="rows">` is one card of settings with a hairline between two, with a `<small>` for what is said about one and a button, a select or a field at its end. `<span class="grow">` or `<label class="grow">` holds the words before it, and `<input type="checkbox" role="switch">` is a switch.
- **More classes**: `row` (buttons side by side), `line` (a field with its button), `check` (a checkbox with its words), `group` (words under a heading, on the rows' edge), `note`, `error`, `needs` (what waits on the person, in amber), `item` (one piece of a chat), `fades` (around what scrolls, so that it fades out at both ends), `filebar` (a line at the foot of a pane, or with `head` at its top). `<dialog>` is a sheet on a phone.
- **Icons**: `roam.icon(roam.icons.FOLDER)`. `roam/icons.blood` lists them. No emoji and no arrows in the text.
- **Creatures** stand for sessions and nothing else: `roam.creature(s.id, roam.mood(s), 16)`, or 24 in a list with two lines. The same id gives the same creature everywhere, and it walks while its session works.
- **Times** in a list: `roam.ago(s.touched, now)`, with `now` from the data `minute`. `<time at="$ms"></time>` is filled in by the page on the person's own clock: "14:05", "Yesterday 14:05".
- **A quiet line** in the chat: `<div class="item quiet-line">`, or a `<button class="quiet-line" aria-expanded=...>` for one that unfolds, with an icon, a `<span class="words">` that is cut when it is long, and what must not be cut after it.

Spacing is 2, 4, 6, 8, 12, 16, 24 or 32 pixels. A part can have a `<style>` of its own. Many people read Roam on a phone: check that nothing is wider than 360 pixels, and that what is pressed is at least 36 high there.

### Addresses

Never write an address yourself. `roam.link(roam.Place { ... })` makes it, for `href` and for `roam/go`, and the part's data `place` says which one is open now:

| Address | How to make it |
| --- | --- |
| a session, or another conversation in it | `roam.link(roam.Place { at: s.id.clone() })`, with a conversation's id for that one |
| a message | `roam.link(roam.Place { at: item.conversation.clone(), message: item.id.clone() })`. The chat scrolls to it |
| your view of all of Roam | `roam.link(roam.Place { view: "notes" })` |
| your pane next to the chat that is open | `roam.link(place.with("notes", "what/is/open"))` |
| a project | `roam.link(roam.Place { at: project.id })` |
| a thing | `roam.link_to(thing)`, for a `roam.Thing` |

What is open in your view belongs in `what` and not in the state, so Back, a reload and a shared link lead there. The text is encoded, and slashes in it stay. Outside of the page, as in an invite, put `me.origin` and `/` in front.

### Data

`reads: ["session"]` gets a part data, and draws it again when that changes. The types are in `roam/data.blood`.

`place` (`Place`), `sessions` (`Vec<Session>`), `session` (`Session`, the one on screen), `items` (`Vec<ItemLine>`, as far as the chat was read: `session.earlier` and `session.later` say whether there is more), `item/KEY` (`Item`), `slots` (`Vec<str>`, the slots that some part is drawn in),
`archived` (`Vec<Session>`, the ones that were put away), `apps` (`Vec<App>`), `commands` (`Vec<KnownCommand>`), `narrow` (`bool`, whether it is as narrow as a phone), `choice` (the `model` and `level` the next chat starts with), `picked` (the same for the next chat in the place `at`, when that has a model of its own), `doing/SESSION` (`str`, one line of what its agent is at),
`requests` and `requests/past` (`Vec<Request>`, what waits for this person's answer, wherever it was asked, and the latest that are over), `minute` (`i64`, the time, once a minute), `offset` (`i64`, the minutes to add for the person's own clock, as `roam.clock(at, offset)` does), `me` (`Me`, the person who looks at the page), `access/PLACE` (`Access`, who may do what there), `providers` (`Vec<Provider>`), `sign-in` (`SignIn`), `problem` (`str`), `now` (`Now`, once a second) and `visit` (`str`, a name for this visit of the page that no other one has).

A `Session` in the list says how it is doing: `state` is `working`, `needs-you`, `failed` or empty, and `touched`, `answered` and `read` are times. `roam.mood` makes one word of them.

A file is at `/api/raw/PATH?at=SESSION`, for an `<img>` or a download, from the computer that session works on. `roam.address(path)` makes a path fit for an address.

`NAME/METHOD` is what the server side of your plugin NAME answers to METHOD. For another plugin, say which version of it this is written for: `NAME@1/METHOD`. It is asked again when a file in that plugin's data folder changes, and when another session comes on screen.
It knows that session from `c.session`, so let the answer name it when it depends on it. Someone whose role is too low for METHOD gets no such data.

### Calls

`roam.Call { to, args, then }` does something outside the part. With `then`, the answer comes back as something that happened with that name:
`a.happened.ok` says whether it worked, `a.happened.answer` has the answer, and `a.happened.value` the reason when it failed. Without it, the page shows a failure itself.
With `again: true` the page makes it again and again while the server or the plugin can't be reached. It may then arrive twice, so only for a method that counts it once.

| `to` | `args` |
| --- | --- |
| `NAME/METHOD` | anything: it goes to the server side of your plugin NAME. For another plugin it is `NAME@1/METHOD` |
| `roam/say` | `conversation`, `text`: sends a message. `files` are attached ones, `mentions` what the text names (`roam.Mention`), and with `later` an agent at work reads it when it is done |
| `roam/earlier`, `roam/later` | `conversation`: reads the part of a long chat that is before what `items` has, or after it. `roam/later` with `end` goes to the end of the chat. `chat/chat` does this |
| `roam/take` | `conversation`, `message` (an item's `id`): takes back a message that the agent hasn't read, which only who wrote it can. With `edit` it goes back into the box |
| `roam/stop` | `conversation` |
| `roam/answer` | `conversation`, `call`, `value`: a person's answer to what a tool call asks. For what a plugin asks on its own `conversation` is empty and `call` the request's `id`. The usual card does this |
| `roam/new` | `text` (the first message, with `files` and `mentions` as in `roam/say`), `model` and `level`, `cwd`, `at` (the place it goes to, "roam" or a project), `on` (a computer's id): makes a session and opens it. The answer has its `id` |
| `roam/done` | `said`, and `undo`: another call, as `{ to, args }`. Says for seven seconds in the bar what a press did, with Undo |
| `roam/people` | `what` and what it needs: see `plugins/people` |
| `roam/choose` | `conversation`, `model` ("provider/model"), `level`. With an empty conversation it is what the next chat starts with, and with `at` too only the next one in that place |
| `roam/part` | `part`, `name`, `value`: tells another part on the page something, as if it happened there. `composer/composer` takes `put` with a new text for the box, `name` with a `roam.Mention` for the word at the cursor, `back` with a message as `{text, files, mentions}`, and `chats/menu` takes `open` with a session's id and shows what can be done with it |
| `roam/go` | `to`: an address from `roam.link` |
| `roam/save` | `frame` and `yes`: the person's answer to a file that something in a frame wants to save |
| `roam/run` | `command`: does a command, by its full name such as `commands/open` |
| `roam/copy` | `text`: to the clipboard |
| `roam/paste` | none. The answer is the clipboard's text, if the person allows it |
| `roam/providers`, `roam/sign-in`, `roam/signed-in`, `roam/forget-sign-in`, `roam/forget-problem` | see `plugins/keys` and `plugins/frame` |

### People and roles

Several people can use one Roam. Each has a role in all of Roam, in a project or in one session: `viewer` looks, `participant` also writes to the agent and uses what people make together, `editor` also uses files and terminals and changes how things work,
and `admin` also decides who gets in. `session.role` says what the person may do in the session on screen, and `me.role` in all of Roam. Leave out what they can't use: `roam.may(s.role, "editor")`.
The server checks every request, so forgetting it only shows a button that gets refused.

Each method of a server side says the lowest role it needs, for people and for agents, and Roam checks that before your code hears of the call. See "Methods" below.
Everyone who may ask gets the same data, so a plugin with something private for each person must keep it by `c.by.id`.

The agents of a session are editors of that session and nothing anywhere else, until a person gives them a role in a project or in all of Roam under Share. Their session is private then.
An agent asks for more itself, with `things__ask_admin`: a person who manages that chat or a place around it makes it admin there for an hour, a day, or until they take it back.

In Blood's own names a dash is `_`: the plugin `acme.reading-list` has the namespaces `acme.reading_list.page` and `acme.reading_list.server`. `plugin new` writes them so.

### A text that several write

When people and agents write in one text at the same time, nobody's words may be lost. `roam/together.blood` does that, and `plugins/documents` shows all of it:

- The server side keeps a `roam.together.Text` with the thing. `text.take(sent)` takes what a page sends, `text.make(change)` makes a change of an agent, and `roam.together.between(old, new)` finds the change between two texts, word by word.
- The page keeps a `roam.together.Mine` in its state, and draws `mine.shown()` in a textarea with `on-write`. `mine.write(was, now)` takes what the person typed, `mine.learn(text)` what the server has, and `mine.next(page)` gives the next thing to send. For `page` use the data `visit`.
- `roam.together.moved(at, change, past)` says where a place in the text is after a change, for a comment or a mark.
- Send with `again: true` in the call, so that it goes on trying while the server or your plugin is down. A change that comes twice counts once.

A method gets and answers the whole text, so this is for texts of some hundred KB at most. `roam.markdown_blocks(text)` draws Markdown and says where each paragraph stands in it.

### HTML with a script of its own

For a chart, a form or a small tool that you make for a person, make a widget with the tools `widgets`, and no plugin. This is for a plugin that has such HTML itself, for instance from elsewhere, or a drawing library that needs JavaScript.

```html
<iframe key="v3" title="Map" page="html" with='{"thing":"7"}' gets="places" calls="move" gone="closed" look="--studio-ink --studio-blue" on-save="save"></iframe>
```

It runs in a frame that can't reach Roam, the person's sign-in or the page around it, whatever is in it. All methods it names are your plugin's own, and what `with` says is in each question to them, over anything that the frame says:

- `page` is asked for the HTML, and answers `{"html": "…"}`. `key` has to change when another HTML should run.
- `gets` are methods whose answers the frame has, now and whenever they change. As a part does, it gets `{ "problem": "why" }` when your plugin says no or is down before it said anything. `calls` are the ones it may ask, and each gets `frame` too, a name for this opening of it. A call can arrive twice, so give it a number and count it once. `gone` is told when the frame closes.
- `look` names CSS variables of the look that it gets.
- `keeps` lets it keep one value in this browser, up to 1 MB, for the next time that it is opened with the same `with`: what it couldn't send yet, or where the person was. In the frame `roam.keep(value)` keeps it, and `roam.kept` is what was kept, or null.
- `on-save` hears that it wants to save a file. `a.happened.fields` has the `frame`, a `name` and the `size`. Ask the person, and answer with `roam/save`. When `frame` is empty, the frame that asked is gone.

In the frame, `roam.watch("places", (value) => …)`, `await roam.call("move", { … })` and `await roam.save(blob, name)` do that. `plugins/widgets` shows all of it, and `plugins/canvas` one that draws first and sends after it.

## The server side

It is one program that stays up, and starts in `plugin-data/NAME`. `plugin new` shows all of it. A layer of `host.Plugin` has two functions:

- `call(c)` answers a call. `c.method` is what was asked and `c.input` is JSON. An agent's tool call also has its folder in `c.cwd`. `c.session` is the session the call comes from, `c.conversation` which of its conversations, and
  `c.by` says who asks: its `kind` is person, agent, plugin or roam, with an `id` and a `name`. Several calls can run at once. To refuse, `fail host.Refused { message }`. A call from the page may take 60 seconds, and a tool 10 minutes.
- `work()` runs in the background as soon as the plugin is live. It answers after how many milliseconds it wants to run again, or `.None` for never. It never overlaps itself.

What the layer makes with `let` is opened in order before the first call, and what it closes with `defer` is closed in reverse after the last one: a file, a program, a connection.
A `let` takes one plain function call, so give it a function of its own, as `open_kept()` in the starter.

`main` is always the same: `host.run(about()) { provide { Mine } { host.serve()? } }?`. Every service the layer needs, such as `std.sys.Clock`, is named in its `needs`. A function of your own names what it uses too, as in
`fn begin(c: host.Call) -> str needs { std.sys.Fs } fails { host.Refused }`, and a call to one that can fail ends in `?`.

### Methods

`about()` names every method that can be asked. One that isn't there is refused, so your code only gets calls that fit:

```blood
@derive(std.Json, roam.Shape)
struct Expense {
    /// What it was for.
    pub text: str
    pub cents: i64 = 0
}

fn about() -> roam.About {
    roam.About { methods: [
        roam.Method { name: "list", answers: roam.shape<Vec<Expense>>(), people: "viewer", agents: "viewer", tool: "What was spent." }
        roam.Method { name: "add", takes: roam.shape<Expense>(), people: "participant", agents: "participant", tool: "Write down what something cost." }
        roam.Method { name: "limit", takes: roam.shape<i64>(), people: "admin", agents: "admin", at: "roam", tool: "Change how much may be spent." }
        roam.Method { name: "sign", takes: roam.shape<i64>(), people: "admin", at: "roam", people_only: "a person answers for it with their name" }
    ] }
}
```

- `takes` and `answers` are the shapes of the input and the answer, made from the type itself with `@derive(roam.Shape)`. An input that doesn't fit is refused with the field's name, and so is an answer.
  A field with a default can be left out. For a field that `std.Json` renames, say `@roam.Shape(name: "type")`, and for a text that can only be some words `@roam.Shape(one_of: "a,b")`. Leave a shape out when there is nothing to say.
- `people` and `agents` are the lowest role: `viewer` for looking, `participant` for writing what everybody writes, `editor` for changing how it works or for reaching files, `admin` for what only someone in charge should do.
  Empty means none of them, and then only other plugins and Roam ask it. For what changes what agents may do or are told, use `editor` for people and `admin` for agents.
- **Whatever people may ask, give agents too**, with a role in `agents` and words in `tool`, also for reading what the page shows. Leave it out only when a person has to do it, and say why in `people_only`: an agent that tries reads the reason.
- The role counts in the session the call comes from, or in all of Roam when it comes from no session. `at: "roam"` asks for the role in all of Roam. `at: "input"` asks for the one in the place that
  the field `at` of the input names: "roam", or the id of a project or a session. `kind: "page"` is for a method about one thing of that kind. For anything finer, `host.may(c, at, "editor")` says it, with `host.Reach` in the `needs`.
- With words in `tool`, the method is also a tool of the agent, called `PLUGIN__METHOD`, as `costs__add`. For the plugin `acme.reading-list` it is `acme__reading_list__add`, with at most 64 letters. The words, and the `///` above each field, are what the model knows of it. An agent whose role is too low doesn't get it.
  Only scripts call it. A request to the model has one line for all tools of a plugin, `tools` in `about()`, and a model that wants them looks them up with `api("PLUGIN")`, in a script too.
  With `main: true` only the agent that people write to gets it, and not the ones that were started next to it.
  What the method answers is what the agent reads. With `safe: true` it simply runs again when the agent was cut off in the middle of it. Leave that out when running it twice does harm.

**What must last** goes in a file of its folder. `host.open("lines", start)` reads `lines.json` or begins with `start`, and gives the value in a lock.
Inside `lines.with { mut all => ... }` read or change it, and `host.save("lines", all)?` keeps it. Give new fields a default, so older data still opens. A `?` in there leaves the whole function.
When a change of the type can't be read from older data even with defaults, name it "lines@2" and turn the old data into the new with a step for each version:
`host.open_from("lines@2", start, { version, text => ... })` gets the JSON of version 1 and answers that of version 2. The older file stays, so the version before finds its data when it has to come back.
Saving also makes every open page ask again for the data it reads. For data that is only in memory, `host.tell()` does that.

A file is written whole at each change, which is right for some hundred lines. **For more, or to search and add up, use tables**, as described below.

**What must happen even if the computer goes down** is a job, as described below. A reminder is an entry with a time in what you keep, and `work` looks for the ones that are due.

**New code** takes over without a gap. Calls that run get 5 seconds to finish on the old code, and calls that come meanwhile wait for the new code. Then the new program starts, so everything
in memory starts over and only what was saved is there. A program that crashes starts again after 1 second, then 2, 4, up to a minute. New code that crashes in its first 10 seconds
gives way to the version before it. What it writes to stderr is in `run/NAME.log`.

**A program that must outlive all this**, as a terminal's shell does, needs a process of its own: start it `detached`, let it answer with `host.serve_until`, and ask it with `host.ask`.
`plugins/terminals/server` shows how.

### Things

A thing is something of a kind that people make several of: a document, a board, a list. It has an id, a name, and a place: all of Roam, a project or a chat. Roam does the renaming, moving, sharing, archiving and deleting,
for people and for you, with the tools of `things`. The plugin only names the kind and keeps what is in it:

```blood
@derive(std.Json, roam.Shape)
struct Page { pub text: str = "" }

@derive(std.Json, roam.Shape)
struct Which { pub thing: str }

fn about() -> roam.About {
    roam.About { kinds: [roam.Kind { name: "page", tool: "Make a page." }], methods: [
        roam.Method { name: "read", takes: roam.shape<Which>(), answers: roam.shape<Page>(), people: "viewer", agents: "viewer", kind: "page", tool: "Read a page." }
    ] }
}
```

- The plugin `notes` has the method `make-page` with that, and you the tool `notes__make_page`. It takes a `name`, and as `at` the place, which is where it is asked when it is left out. It answers the id.
- A method with `kind: "page"` gets the id in the field `thing`. Roam checks that it is a page and what the role on it allows. A page in a project can be used in all chats there: people of such a chat can read and write it,
  and only who has a role in the project can rename or move it.
- `host.thing(id, Page {})` reads what you keep of a thing, or answers the second one when there is nothing yet. `host.change_thing(id, Page {}, { mut p => p.text = text.clone() })?` changes it, one change at a time. Call that in a named `fn`,
  not right in the layer. `host.with_thing(id, Page {}, { mut p => ... })?` is the same for a change that can fail, or that answers something. When it fails nothing is kept. `host.save_thing(id, page)?` writes it whole. All of it is in `things/ID.json` and goes with the thing.
- What holds in a place comes from above too: `host.in_effect(c.from())?` are your things that count there, from far to near, for what every chat in it should follow. `host.things_at(c, at)?` has all of them, also those that the place disabled.
  People disable one from above in the settings of a place, and make a nearer one for a kind with `one: true`.
- `host.things_in(c, at)?` lists what is right in a place, as far as who asks can see it. A `kind` in there is "notes/page".
- `takes: roam.shape<Page>()` in the kind asks for more than a name, in the field `input`. Write `fn make(n: host.New) fails { host.Refused }` in the layer to keep it, or to refuse. Nobody sees the thing before that worked.
- `sets: true` is for a kind that says how agents in a place work. They need the role admin to make or change one. `one: true` allows one in a place. `place: true` lets it hold things and other places, and with `leaf: true` only things.
- `seed: true` has one of it in all of Roam from the start, which stays, for a kind with `one: true` that says how something works everywhere.
- `make: "participant"` lets more people make one, and `make: "nobody"` leaves it to the plugin, with `host.make_thing`. Without words in `tool` agents can't make one.

**When one is archived, restored or deleted**, write `fn step(s: host.Step) fails { host.Refused }` in the layer for anything of your own that has to follow, such as a program to end. `s.what` is archive, restore or gone.
If it fails it is tried again until it worked, also after a crash or while your plugin wasn't running, so doing it twice must do no harm. `steps: ["roam/session"]` in `about()` has it told of chats too, or of another plugin's kind.

### Tables

Tables are SQLite, in `tables.db` of the plugin's folder. Add both packages to `deps` in `server/package.blood`:

```blood
Dep { name: "sql", source: .Blood, caps: [.Clock] }
Dep { name: "sql.sqlite", source: .Blood, caps: [.Clock, .Fs, .Stdio] }
```

Open the file for each call. That takes 2 milliseconds, and many calls can do it at once. Values as `$text` in a `sql"..."` are safe, so never build SQL from text yourself.

```blood
@derive(sql.Row, std.Json)
struct Line { pub id: i64, pub text: str, pub cents: i64 }

fn tables() -> bool needs { std.sys.Clock, std.sys.Fs } fails { sql.Error } {
    provide { sql.sqlite.Open("tables.db", trusted: true) } {
        let _ = sql.migrate([sql.Migration { version: 1, name: "lines", up: "CREATE TABLE lines(id INTEGER PRIMARY KEY, text TEXT NOT NULL, cents INTEGER NOT NULL)" }])?
    }
    true
}

fn answer(c: host.Call) -> str needs { sql.Db } fails { sql.Error, host.Refused } {
    if c.method == "add" {
        let line = std.json.decode<Line>(c.input) catch { std.json.Bad { .. } => fail host.Refused { message: "a line needs a text and cents" } }
        return "${sql"INSERT INTO lines(text, cents) VALUES(${line.text}, ${line.cents})".exec()?}"
    }
    let like = "%${std.json.decode<str>(c.input) ?? ""}%"
    std.json.encode(sql"SELECT id, text, cents FROM lines WHERE text LIKE $like ORDER BY id DESC LIMIT 50".query_as<Line>()?)
}

layer Mine: host.Plugin needs { std.sys.Clock, std.sys.Fs } fails { sql.Error } {
    let ready: bool = tables()?

    fn call(c: host.Call) -> str fails { host.Refused } {
        try { provide { sql.sqlite.Open("tables.db", trusted: true) } { answer(c)? } } catch {
            host.Refused { message } => fail host.Refused { message }
            e => fail host.Refused { message: "the tables: $e" }
        }
    }
    fn work() -> Option<i64> { .None }
}
```

`main` then `fails { std.sys.IoError, sql.Error }`. To change the tables later, add a new `Migration` at the end with the next version. Never change one that ran. One number comes from `.scalar<i64>()?`,
and several writes that belong together go in `sql.tx_write(|mut tx: sql.Tx| -> () { let _ = tx.exec(sql"...")? })?`.

Open pages show changes by themselves, as with files. Always give a `LIMIT`: a part reads `"NAME/find/$words"` with what was typed, and gets only the rows it shows.
The first build with tables takes about half a minute.

### Jobs

A job is work that goes on after the call that started it: an import, a download, a long command. The page can show how far it is, and it outlives a crash and new code.

- `about()` names the kinds: `jobs: [roam.Job { name: "import", safe: true, most: 1 }]`. `most` is how many of a kind run at the same time, and the others wait. `safe` says it can run again without harm.
- `host.start("import", json, key)?` in a call starts one and answers its id at once. With a key that isn't empty, a second start while the first isn't done gives the first one.
- `fn run(j: host.Job) -> str fails { host.Refused }` in the layer, next to `call`, does the work. `j.name` is the kind and `j.args` the JSON. Keep how far it is with `host.progress(j.id, json)?`, and look at `host.stopping(j.id)`
  between steps: when it is true, `fail` soon.
- `fn finish(e: host.Ended) fails { host.Refused }` keeps what came of it. `e.why` is empty when it worked, with the answer of `run` in `e.text`. Otherwise it is `failed`, `stopped` or `cut off`, with the reason in `e.text`.
- `host.jobs()` lists the ones that aren't done, with `phase` and `state`, for a page to show. `host.stop(id)?` asks one to stop.

When the `args` of a kind change, make its `version` one more. A job that was started before comes with `j.version` of then and the args it had, and `run` and `finish` handle both.
A safe job that was cut off by a crash or new code runs again, and `j.state` is the progress it kept last, so go on from there. One that isn't safe goes to `finish` as `cut off`.
After five crashes without progress it is given up. A `finish` that fails is tried again, so doing it twice must do no harm: with tables, write `e.id` in the same transaction as the result.

### Other computers

A session can work on another computer, which Roam reaches over SSH. `s.on` has its name on the page. The server side always runs here, so one that reads files or runs commands for a session must go there itself:

- `host.computer(c)?` (which needs `host.Reach`) says which computer a call is about, or none for this one. It says no when agents may not work there, or when it was removed.
- `host.command("../..", on, cwd, ["git", "status"])?` makes a command for either, to run with `std.sys.Process.run_status`. The words are never read by a shell. Stopping it, or its timeout, ends it there too.
- `host.talking("../..", on, cwd, words)?` is the same for a program that you talk to through its stdin, for as long as it runs. Closing its stdin ends it there too.
- `host.run_there("../..", computer, words, seconds)?` runs one there and answers what it printed. `host.read_there` and `host.write_there` move whole files.

`plugins/files/server` and `plugins/changes/server` show all of it. The agent's own tools `read`, `write`, `edit` and `bash` do this by themselves.

### What it adds to the agent

`about()` answers a `roam.About`:

- `methods`: the ones with words in `tool` are the agent's tools, as described above. To change what a tool of Roam does, such as `bash`, use the hooks `before_tool` and `after_tool`.
- `tools`: one line on what its tools are for and when to use them. Each request to the model has this line in place of the tools. Without it the line has their names, which is enough for a small app.
- `how`: what to know before using them, such as an order of steps. The agent reads it with the tools when it looks them up. Longer than 400 letters it has to ask for it.
- `prompt`: words for the agent's instructions, always the same. They are in every request, so what is only about the tools belongs in `how`.
- `hooks`: what the agent asks this plugin while it works. `"prompt"` is asked before every answer, for words that change, such as the open tasks. `"before_tool"` and `"after_tool"` get a
  `roam.ToolCall`, with the tool's full name, and answer a `roam.Hooked`: refuse the call, change what it gets, or change what the agent reads. Answer `{}` to leave it as it is.
  While the plugin is down its hooks are left out, so a broken one can't stop you from repairing it. When a tool must never run without `"before_tool"`, name it in `must_ask`, as in `must_ask: ["bash"]`: it is refused then. Name only those, because what you need for the repair has to stay.
  `"message"` gets a `roam.Message` once for each message of a person, and answers in `text` what you read instead. The chat still shows what they wrote, and under it what you read. `plugins/prompt/server` uses it for saved prompts and skills.
  `mentions` is what the message names and `files` has the paths of the attached ones. What you should read after the message goes in `pieces`, each a text or a picture in the session's folder of pictures. `plugins/mentions/server` does that.
  `"before_shorten"` gets a `roam.ToShorten` when a conversation gets too long for the model: answer a summary of your own as `text`, refuse, or `{}` for the usual one. `focus` has what a person wants kept in it, when they asked for it.
  `"tools"` and `"tool"` are for tools that come and go while it runs, as described below.
- `jobs`, `adds`, `follows` and `hears`: its kinds of job, what it adds to other plugins, and what it wants to know of them, each described in its own part here.

### Tools that come and go

`about()` is asked once, so it can only name tools that are always there. A plugin that finds out about tools while it runs, such as those of a server it speaks with, has the two hooks "tools" and "tool":

- `"tools"` is asked before every request to the model, and answers a list of `roam.ToolGroup`, for the place or chat that the call comes from. Answer from what you know, because everything waits for it. Each group is a namespace of its own: "docs" of the plugin `mcp` is `mcp__docs`, and its tool "find" `mcp__docs__find`.
  `words` and `how` are as `tools` and `how` above, and `takes` and `answers` are JSON Schemas of any kind. A name has only letters, digits and `_`, and the whole of it at most 64.
- `"tool"` gets a `roam.GroupCall` when one is called, and answers as a method with `tool` does. It can wait too.
- With `pending: true` and no tools the group is said to be on its way. A script that calls one of its tools by name waits up to a minute for it.

People switch each of them, or a whole group, as any other tool, and a subagent can be given a group by its name. `host.tool_groups(at)?` has the groups of all plugins in a place. `plugins/mcp/server` shows all of it.

### Coming back from another site

A sign-in at another site ends by sending the browser to an address of yours. `/return/NAME` is one for the plugin NAME. Its `call` gets the method `returned` with a `roam.Returning`, which has what stood after the `?`, and answers a `roam.Returned` for the page that the person sees there.
Anybody can open that address, and Roam doesn't know who does. So put a long random text in the address you send people away with, as `state`, and take only what brings it back, once. `returned` isn't in `about()`, and `c.by.kind` is `roam`.

### Names in a message

With `@` a person names a file, a chat, a project, a person, a skill or any thing that isn't a setting, and you read what it is in a `<mention>` block after the message. Things of every kind are in that list by themselves, and you get their id and name.
A plugin says more in `about()`, with `adds: [roam.Add { to: "mentions@1/types", value: roam.json(roam.MentionType { kind: "page", expand: "expand" }) }]`:

- `kind` is the name of one of its kinds of things, or of something else that it has. For something else give `search` too: a method that takes a `roam.Find` and answers `Vec<roam.Found>`. `people: "viewer"` lets everybody who looks at the chat find them. `roam.fits(typed, name)` says how well a name fits.
- `expand` is a method that takes a `roam.Expand` and answers a `roam.Expanded`: the text, a picture, or why there is none. It is asked as the agents of the chat, so it needs `agents: "viewer"`. Of a thing, `of` is `{"thing": ID}`. Keep to `bytes` and `lines`, and say in `cut` how to get the rest.

`roam/mention.blood` has these shapes, and `plugins/files/server` both methods.

### A tool that answers more than text

`host.answer(roam.ToolAnswer { text, data, images, usage, failed })` is for a tool that says something in words and as data, makes pictures or uses another model.
Give a tool a shape in `answers`: then its answer is also data, which a part in `chat.tool.PLUGIN__METHOD` has in `item.data`. A script of the agent gets the data and not the text, so one without a shape gives it only text. A tool that answers JSON needs nothing more. For one that answers words, put the JSON in `data`.
A field that `std.Json` leaves out when it is empty needs a default, or the shape says it is always there. Put the pictures in `host.images_dir(c.session)`, and name the files in `images`: they show in the chat.
`usage` is what it cost, as `roam.json` of an `ai.Usage`. `plugins/modeltools/server` shows all of it.

### A tool that waits

A tool can wait for days without a program running: for a time, for something from outside, or for the person. It answers `host.wait(...)`, and is asked again with the same input once there is a reason:

```blood
if c.method == "send" {
    // The `value` of the answer that was pressed, or its words when it has none.
    if c.wake == "signal" { return if c.value == "true" { send_all()? } else { "\"They don't want it sent.\"" } }
    if c.wake == "message" { return "\"They wrote a message instead of an answer.\"" }
    return host.wait(roam.Wait { text: "for a yes", ask: .Some(roam.Question {
        question: "May I send the 14 invoices?", about: "They are for December, 3,480.00 in all.", answers: [
            // The recommended one first: it is the main button. `why` is half a line under it.
            roam.Reply { label: "Send them", why: "All of them add up", value: .Bool { value: true } },
            roam.Reply { label: "Not now", value: .Bool { value: false } },
        ] }) })
}
```

With `ask` nothing else is needed: the chat shows an amber card with the question and the answers, everyone who may write there can press one, only the first press counts, and the card becomes one quiet line.
Agents can't press it, because an agent would then approve its own work. For another kind of answer, such as a form, leave `ask` out, set `person: true`, draw it in `chat.tool.NAME__send`, and have a method of yours give the answer with `host.signal`.

- `c.wake` is empty the first time, then `signal`, `time` (the `until` of the wait is there, in milliseconds) or `message` (the person wrote something, which you read once every tool has answered).
  Handle each: on `message`, answer what there is so far, or wait on.
- `c.conversation` and `c.call` together say where a signal goes. Keep them when something else sends it later. On the page, a part in `chat.tool.TOOL` has them in `item.conversation` and `item.call`, and `item.waits` isn't empty while the tool waits. The usual line already says in amber what it waits for when that is a person.
- `c.answerer` is the person who answered, when the signal is an answer to `ask`.
- `person: true` in the wait, and `ask` too, says that a person has to do something first. The list then shows that this session needs them, and it is in their inbox.
- More for a `roam.Question`: `write: true` lets them write an answer, which is the signal as a text. `decline: true` adds Decline, and the signal is then `null`. `at` and `least` say which role in which place may answer, as admin of a project,
  and `to` has the ids of the only people who may. With `made: .Some(roam.Made { kind: "keys/key", at: "roam" })` the call goes on by itself once a person made such a thing there, with `{"thing": ID}`. An answer with `to`, an address, leads to where they do that.
- To let a question end when nobody answers, give the wait an `until`, such as now and `host.WEEK_MS`, and handle `time`.
- A tool waits in a script as it does outside of one. The script waits with it, without a program too, and its other calls go on.
- `host.signal(conversation, call, json)?` can come before the tool waits: it is kept. It says no when the call is over, as after Stop.
- `state: json` in the wait comes back in `c.state`. The program may be a new one by then, so keep nothing in memory.
- The hook `before_tool` can wait too, with `wait` in its `roam.Hooked`: for a yes before a command runs, also with `ask`. It is asked again with `c.wake` and `c.value`, and then lets the tool run or refuses.

### Asking people on its own

A plugin that asks something outside of a chat, as in `work`, calls `host.ask_people(question, key, lasts)?`. It is a `roam.Question` as above, with the role `least` in the place `at`, or participant in all of Roam. It is only in the inbox, on Home and in the bar of those who may answer.
A second one with the same `key` is the first one. It ends after `lasts` milliseconds, or a week with 0, and `host.withdraw(id)?` takes it back. Once it is over, `call` gets the method `answered` with a `roam.Request`: its `key`, its `state` (answered, declined or expired), the `value`, and who gave it in `answerer`.
That comes also after days and a restart, and again until it worked, so doing it twice must do no harm. `answered` isn't in `about()`.

`host.requests(c, past)?` lists what waits for whoever asks, and the page's data `requests` and `requests/past` have the same for the person.

### Conversations of its own

A session is a chat's place, with a folder, roles, files and terminals. In it are conversations, each with an agent of its own that has all the tools. People write in the first one, and a server side can start others, such as for a helper.
A conversation's id is "SESSION.NUMBER". The session's id alone means its first one. `c.conversation` is the one a call comes from. The layer needs `host.Reach`.

- `host.begin_conversation(host.Begin { text, parent: c.conversation })?` starts one in the same session and answers its id. `text` is all its agent knows, so say everything it needs. `title`, `model` ("provider/model") and `level` can be left out. It isn't in the sidebar.
  Without a `parent` it begins a new session, which needs a `cwd`.
- With `call: c.call` as well, the chat links to it under that tool call, and that call gets a signal when it is done: a `host.ConversationNow`, with `how` (done, failed or stopped) and `text`, its last reply.
  A call that starts several gives each a `key`. The same call and key never start a second one, so such a tool can be `safe: true`.
- With `report: true` its last reply comes to the parent as a message from it, whenever it is done and no call waits for it. So a tool can start one and answer at once, and the agent there hears of it later.
- `name` makes it a helper that people and agents know by that name, as the plugin subagents has them. No two in a session have the same, but for those that were put away. For such a one, or for any message:
  - `back: .Some(host.Back { conversation, call })`, in `Begin` for the first message and in `host.Said` for later ones, says where the answer to that message goes: as a message to that conversation, or with a `call` as the signal of that call.
    Each answer goes there once, also after a crash. With `reply: true` the answer must have the shape in `Begin.reply`, a JSON Schema: the agent there gets a tool `reply` for it, and `ConversationNow.result` has the answer. With `once: true` whoever answers is put away then.
  - `cwd` and `on` give it a folder and a computer of its own, and `tools` the only tools it gets: their full names, or a plugin's name for all of its tools. `host.tool_sets(session)?` lists them. `fork: true` lets it begin with all that was said in the parent before the turn that is under way.
  - `host.adjust(host.Adjust { conversation, what })?` puts it away or takes it out again, stops it, and changes its folder and its tools. `what` is `archive`, `restore`, `stop`, `place` or `tools`.
- `from` and `by` with the kind `conversation` pass on what another agent of the session wrote. Otherwise it is your plugin's own.
- `host.defaults_at(place)?` has the model and the folder that people set for new chats in a place. Use them for one that you begin without a `parent`.
- Stop in the chat doesn't stop the ones it started. `host.stop_conversation(id)?` does.
- `host.say(id, text)?` sends it a message, under your plugin's name. `host.add(id, host.Said { text, key })?` does the same once for each `key`, however often it is called. `host.conversation_now(id)?` says how it does, with its last reply.
  `host.session(id)?` has the session's title and folder, `host.change(host.Change { session, what, value })?` renames, archives, moves or deletes one, `host.conversations(session)?` lists all of them, and `host.conversation(id)?` says who started one.
- `steps: ["roam/session"]` in `about()` has your plugin's `step` told of a session that was archived, restored or deleted, for what it keeps of it. See "Things" below.
- `hears: ["roam@1/settled"]` is told of every conversation that has nothing left to do, with a `host.ConversationNow` as the value.

A plugin can also put something of its own in a chat: `host.add(c.conversation, host.Said { entry: "added", data: json })?`. With a `text` the agent reads that and answers. Without one only the chat shows it, as one line.
To draw it yourself, make a part in the slot `chat.entry.PLUGIN/added`. It gets a `roam.Item` with your `data`.
When it is what a person did in your plugin, say `by: c.by.clone()`, and it is theirs. Check with `host.may` first that they may write there.

So a tool that has a helper do something is: start a conversation with `parent` and `call` when `c.wake` is empty, then wait. On `signal`, answer its `text`. On `message`, wait on. When the agent calls it several times at once, in one script or in several of one reply, the helpers work at the same time.
A helper has the same tools, so it could start helpers too. To forbid that, give the method `main: true`.
On the page, `roam.chat(id)` in a part shows the chat of another conversation of the session with a message box of its own, next to the main one.

**What was said** in any conversation is there word for word, for a plugin that searches in it or sums it up. `host.logs()?` says how long each log is, so you only read those that grew, and `host.said(host.ToRead { conversation, from, most })?` gives the messages from a number on.
Neither looks at who may see them: before you show any, compare with `host.chats_of(c)?`, which has every chat that who asks can see. `plugins/search/server` does all of that. To find something, ask it: `host.other_for(c, "search@1", "find", json)`.
With `steps: true` there is also what each request to the model had and cost, as `plugins/debug` shows it.

**What an agent has in its head**: `host.spent(session)?` says for each conversation how full its context is, what fills it and what it cost. `host.shorten(c, conversation, text)?` has one summed up, with `text` on what matters, and `host.fresh(c, conversation, note)?` starts one afresh: its agent goes on with the note and nothing from before it. Both wait until the step under way is over, and the chat still shows everything.

`host.add` can also send files that are in the session's folder `files` already, and `later: true` has an agent at work read it when it is done.

People can switch each tool off in a place, or all tools of a plugin, and then no agent there has it. It says so when one calls it all the same.

New tools and hooks are there from the agent's next step on. A plugin that isn't running adds nothing, but the tools in its `must_ask` are refused then.

### Asking another plugin

`host.other("NAME@1", "method", json)` asks the server side of another plugin, so apps can build on each other. It lets this plugin do everything. `host.other_for(c, "NAME@1", "method", json)` asks
in the name of whoever made the call `c`, so they can't do more this way than by themselves. The number is the version of the other plugin that you write this for, as `version` in its `about()` says. The layer then needs `host.Reach`. A page asks any plugin with `NAME@1/METHOD` too, and its own with `NAME/METHOD`.
A plugin without a `version` promises nothing to others yet. If it is the person's own, give it `version: 1`.

### Changing what others use

Another plugin may use what yours has, and it isn't built again when yours changes. So `about()` has a version once others use it, and `plugin apply` keeps a copy of each version
in the plugin's folder `contract`. Leave `version` out for a plugin that nobody else uses: then change it as you like.

1. Make `version` one more whenever a method, an event or a place changes, comes or goes. `plugin apply` refuses it otherwise, and names what changed.
2. More fields that can be left out, and more methods, need nothing else. For anything that no longer fits those who were made for an older version, keep a second entry as it was, with `until`:

```blood
roam.About { version: 3, methods: [
    roam.Method { name: "list", answers: roam.shape<Vec<Item>>(), people: "viewer" }
    // For whoever was made for version 1 or 2.
    roam.Method { name: "list", until: 2, answers: roam.shape<Vec<OldItem>>(), people: "viewer" }
    // A method that is gone, and that nothing can stand in for.
    roam.Method { name: "drop", until: 2, refuse: true }
], events: [
    roam.Value { name: "sold", shape: roam.shape<Item>() }
    roam.Value { name: "sold", until: 2, shape: roam.shape<OldItem>() }
] }
```

3. `call(c)` answers the old entry too. `c.version` is its `until`, and 0 for today's: `if c.method == "list" && c.version == 2 { ... }`. Its input and answer have the old shapes.
   An event is sent only once, as it is today. For those who know the old one, `call(c)` gets the method `event/sold` with today's value and answers it in the old shape.
4. `oldest: 3` ends all that was before version 3.

Whoever can't be answered any more gets a refusal that names the plugin, the method and both versions, and never a wrong value. It works again by itself once a version that fits is live.
What Roam itself gives plugins, such as `roam.Session`, follows the same rules since version 1, which is kept in `roam/contract/1.json`, so plugins that were built with an older Roam go on working.
Building one again changes nothing about that: its file `roam` has the version of the libraries it was made for, and `plugin apply` builds it with those, and with the Blood they were made with, because a newer Blood can refuse code that was right before. Roam comes with those of every older version, in `libraries/`. When that Blood isn't on this computer, `plugin apply` gets it once, which needs a network, and says so when it can't. `plugin update NAME` moves it to today's, when it wants something new from them. `host/core.blood` has all of it.
Only the shapes are looked at. When a field keeps its shape but means something else, give it another name.

### The plugins themselves

`host.plugins()?` lists every plugin with how it is doing, `host.plugin_changes(name)?` says what applying one would change, and `host.change_plugins(c, host.PluginAct { what, names })?` does what the command `plugin` does, in the name of whoever made this call. Of people only the owner may do that. `host.home()?` is the folder of the Roam that runs. `plugins/control/server` uses all of them.

### A place for other plugins

A server side can offer a place that others add to, as a slot is on the page. A search plugin can offer the place `sources`, and any app adds itself. The search plugin says `offers: [roam.Value { name: "sources", shape: roam.shape<Source>() }]` in its `about()`,
and asks `host.added("sources")` each time it needs them. The others say `adds: [roam.Add { to: "search@1/sources", value: json }]`. Each has `from`, the plugin's name, and its `value`, such as the name of a method to ask with `host.other`.

### Hearing from another plugin

A server side can also be told when something changes in another plugin, so apps react to each other without asking again and again. It names what it wants in `about()`:

- `follows: ["habits@1/list"]` is a live value: what version 1 of the plugin habits answers to `list`. Your `call` gets the method `followed` with the value when your program starts, and with the newest one
  each time it changes. Values in between may be left out. This is the right one nearly always, because nothing is missed while a program is down, and the other plugin needs no change.
- `hears: ["habits@1/ticked"]` is an event: something that happened once. Your `call` gets the method `heard` for each one, in order. The other plugin sends it with `host.emit("ticked", json)?`, and names it in its `about()`: `events: [roam.Value { name: "ticked", shape: roam.shape<Habit>() }]`.
  Events are not kept for a program that isn't running.

Both come within about a tenth of a second, one at a time, and what you answer is not read. The input is a `host.News`:

```blood
if c.method == "followed" {
    let news = std.json.decode<host.News>(c.input) ?? return "null"
    let habits = std.json.decode<Vec<Habit>>(news.value.encode()) ?? []
    // news.name is "habits@1/list". Compare with what you saved before to see what is new.
    return "null"
}
```

What keeps a plugin from hearing something, such as a version that doesn't fit, is in its log, `run/NAME.log`.
A followed value is also told once at every start, when nothing changed, so doing the same for it twice must do no harm. A value is noticed when a file in the other plugin's data folder changes or it called `host.tell()`.

A server side can also use Roam's own library for models: add `Dep { name: "ai", caps: [.Clock, .Env, .Fs, .Process, .Random] }` to its `package.blood`. It reads the environment, which several calls can't share, so give the layer a copy:
`layer Mine(env: std.sys.EnvMap)`, made with `provide { Mine(std.sys.Env.snapshot()) }`, and `provide { std.sys.Env.Fixed(env.clone()) } { ... }` around what uses it. `plugins/modeltools/server` shows this. `ai.send` in `agent/main.blood` asks a chat model.

## Roam's core

What isn't a plugin is the core: `server/` (sessions, addresses, sign-in), `server/web/` (the JavaScript that swaps plugins and gives them data), `agent/` (you: the loop, the tools, the instructions),
`ai/` (the models), `keys/`, `plugin/`, `host/` and `roam/` (the libraries plugins use), and the built-in plugins with this guide.

| Command | What it does |
| --- | --- |
| `roam edit` | copies all of it to `core/source` in Roam's data folder, with a Git history of its own |
| `roam apply` | builds the copy, starts it once with an empty data folder to try it, and then puts it live. It takes about a minute |
| `roam undo` | goes back to Roam as it was shipped. The copy stays |

Your scripts have the same as `control__core`, `control__edit_core`, `control__apply_core` and `control__undo_core`. Applying waits until the new Roam runs, also through its restart.

The page is gone for less than a second and then loads itself again. You keep working through it, but this answer still runs on the old code: your own changes to `agent/` count from the next message.
A version that doesn't come up gives way to the one before it. Change the core only when a plugin can't do it, because the copy no longer gets Roam's updates.
The person's own plugins have `roam/` and `host/` built in as they were. A change to what these give plugins makes another version of it, `VERSION` in `roam/contract.blood`, and the build says what older plugins still need. Another Blood in `workspace.blood` makes another version too. The libraries of the version before go into `libraries/` with `blood run tools.keep_libraries.main -- VERSION COMMIT`, which also writes down their Blood.
To give the person's plugins something new from these libraries, apply them again.

If a change makes the page unusable without crashing, open Roam at `/safe`. That page is drawn by Roam as it was shipped, so the person can still ask you to fix it.
