# Plugins

Everything on Roam's page is drawn by plugins, and a plugin can also run programs on this computer and give the agent tools.
All of it can be changed while Roam runs. The built-in plugins are in `plugins/`, and their source is the best example of each thing.

| Command | What it does |
| --- | --- |
| `plugin new NAME` | makes a plugin that works from the start: a list to tick off, with a server side and a tool. NAME is lowercase letters only |
| `plugin edit NAME` | copies a built-in plugin to the person's folder, to change it |
| `plugin apply NAME` | builds it and puts it live. If that fails, the version before it stays and the output says why |
| `plugin undo NAME` | stops using the person's version, so a built-in one with that name comes back |
| `plugin app NAME` | makes an app: a page of its own in a frame, with its own JavaScript if it wants any |

Prefer the smallest change. To add something, make a new plugin with a part in a place. To change one piece, make a new plugin
with a part that `replaces` it. Use `edit` when most of a built-in plugin must change, because that copy no longer gets Roam's updates.

| The person wants | Make a plugin with |
| --- | --- |
| your commands, or another tool of yours, to look different in the chat | a part in the slot `chat.tool.bash`, or that tool's name. It is drawn once for each call, with the input in `item.input` and the output in `item.text` |
| messages or replies to look different | a part that replaces `chat/user` or `chat/reply` |
| something under a reply, next to Send or in the sidebar | a part in that place, from the list of places below |
| other colors, fonts or spacing | a part in the slot `over` that draws only a `<style>` |
| a new screen | a part in `view.NAME` and a link to it in `sidebar.list`, as `plugin new` makes them |
| you to be able to do something new | a tool on the server side |

If a change makes the page unusable without crashing, open Roam at `/safe`. That page uses only the built-in plugins, so the
person can still ask the agent to fix it.

## A plugin's folder

    NAME/page/     draws parts of the page. It runs in the browser as WebAssembly and can't reach files or the network
    NAME/server/   runs on this computer. Leave it out when nothing needs it, and leave out `page` when it only adds tools

Both use the library `roam`. Read `roam/part.blood` for its functions and `roam/data.blood` for the data.
Never copy a whole built-in plugin to change one part of it: `replaces` does that.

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
    roam.Answer { html: if a.part == "copy" { "<div class=\"item\"><button on-click=\"copy\">Copy</button></div>" } else {
        "<div class=\"item user\" style=\"border-left: 3px solid var(--bad)\">${roam.safe(item.text)}</div>"
    } }
}

@export("part")
pub fn part(input: [u8], mut out: [u8]) -> u64 { roam.serve(input, mut out, { a => answer(a) }) }
```

`plugin apply` says how each part looks on the open page now. Check there that it is on the page and draws what you meant.
A part that is not on the page may only be waiting for its place, such as a view nobody opened.

The code keeps nothing between two questions. What must stay goes in the state, which outlives new versions of the code and
a reload of the page. Read it with `roam.from<T>(a.state) ?? T {}`, so an older shape can't break it. Never keep a password in it.

Always put text through `roam.safe` before it goes in HTML, or through `roam.markdown`, which makes it safe too.
Scripts and `onclick` don't run on the page. Use these attributes instead:

| Attribute | Meaning |
| --- | --- |
| `on-click`, `on-input`, `on-change`, `on-submit`, `on-close` | something happened, with this name. `a.happened.value` is the field's value, or `data-value` when the element has it. For a form, `a.happened.fields` has every field by its `name` |
| `value`, `selected`, `checked` | drawn from the state, they follow it. A field without them keeps what the person typed |
| `enter-sends` | on a textarea: Enter sends its form |
| `keep-end` | on something that scrolls: stays at the end while it grows |
| `key` or `id` | tells apart the items of a list, so each keeps its focus and scrolling when others come and go |

A `<dialog>` opens as soon as it is drawn. Draw it only while the state says it is open, and close it on `on-close`.

`roam.slot(name, key, given)` makes a place for other plugins. `roam.slot_from(name, key, data)` gives its parts one piece of data and
draws only them again when that changes. `roam.built_in("chat/reply", a.given)` draws the part you replaced, to put something around it.

### Places

| Slot | Where | Drawn there now |
| --- | --- | --- |
| `page` | the whole page | `frame/frame` |
| `over` | on top of the page | `frame/problem` |
| `home` | when nothing is picked | `frame/home` |
| `app` | an app's frame | `frame/app` |
| `view.NAME` | the main side at the address `#view/NAME` | yours |
| `sidebar` | the sidebar | `sidebar/sidebar` |
| `sidebar.header` | its top | `keys/keys`, `sidebar/new` (order 200) |
| `sidebar.list` | its middle | `sidebar/sessions` (100), `sidebar/apps` (300) |
| `sidebar.foot` | its end | |
| `chat` | the main side of a session | `chat/chat` |
| `chat.header` | the end of the chat's header | `models/model` |
| `chat.user`, `chat.reply`, `chat.thinking`, `chat.note`, `chat.error` | one item of the chat. `a.given` is a `roam.Item` | `chat/user`, `chat/reply`, … |
| `chat.tool` | any tool call, also a `roam.Item` | `chat/tool` |
| `chat.tool.TOOL` | the calls of one tool, instead of `chat.tool` | |
| `chat.reply.foot` | under a finished reply. `a.given` is its `roam.Item` | |
| `chat.above` | between the chat and the composer | |
| `composer` | the box to write in | `composer/composer` |
| `composer.controls` | next to Send | |
| `composer.below` | under the box | |

A part without an `order` has 100. The page's style is in `plugins/frame/page/style.blood`. Use its classes (`item`, `note`, `error`, `list`, `row`,
`view`, `button`, `primary`) and colors (`--line`, `--soft`, `--quiet`, `--bad`), which follow light and dark. A part can have a `<style>` of its own.
Many people read Roam on a phone: check that nothing is wider than 360 pixels.

### Data

`reads: ["session"]` gets a part data, and draws it again when that changes. The types are in `roam/data.blood`.

`place` (`Place`), `sessions` (`Vec<Session>`), `session` (`Session`, the one on screen), `items` (`Vec<ItemLine>`), `item/KEY` (`Item`),
`apps` (`Vec<App>`), `providers` (`Vec<Provider>`), `sign-in` (`SignIn`), `problem` (`str`) and `now` (`Now`, once a second).

`NAME/METHOD` is what the server side of the plugin NAME answers to METHOD. It is asked again when a file in that plugin's data folder changes.

### Calls

`roam.Call { to, args, then }` does something outside the part. With `then`, the answer comes back as something that happened with that name:
`a.happened.ok` says whether it worked, `a.happened.answer` has the answer, and `a.happened.value` the reason when it failed. Without it, the page shows a failure itself.

| `to` | `args` |
| --- | --- |
| `NAME/METHOD` | anything: it goes to the server side of the plugin NAME |
| `roam/say` | `session`, `text`: sends a message |
| `roam/stop` | `session` |
| `roam/new` | `cwd`: makes a session and opens it. The answer has its `id` |
| `roam/choose` | `session`, `model` ("provider/model"), `level` |
| `roam/go` | `to`: what comes after `#` in the address |
| `roam/copy` | `text`: to the clipboard |
| `roam/key`, `roam/providers`, `roam/sign-in`, `roam/signed-in`, `roam/forget-sign-in`, `roam/forget-problem` | see `plugins/keys` and `plugins/frame` |

## The server side

It is a program that runs once for each question: `NAME METHOD`, with the arguments as JSON on stdin and the answer as JSON on stdout.
To refuse, it prints the reason to stderr and exits with 1. It starts in `plugin-data/NAME`. Keep data there, in files directly in that
folder: they outlive new versions, and a change to one reaches every open page. A call may take 60 seconds, and a tool 10 minutes.

It must answer `about` with a `roam.About`: the tools it gives the agent, and words for the agent's instructions, or nothing (`roam.About {}`).
A tool is called as a method with the tool's name, and then the program also gets the agent's working folder and the session's id as arguments.
What it prints is what the agent reads, so it needn't be JSON. A tool named like one of Roam's own, such as `bash`, takes its place.
New tools are there from the agent's next step on.
