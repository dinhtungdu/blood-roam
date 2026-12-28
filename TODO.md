# What is left

`AGENTS.md` says how to keep this list. What works today, and all of Pi Roam that is missing, is in `PORTING.md`. This is only what comes next.

## Now

Nothing is half done. On 2026-12-28 the owner moved the work from his Mac to Amp. There, first of all:

- [ ] **Run it on Linux.** Nothing ran there since the Mac came first, and Amp is probably Linux. Set it up as `LESSONS.md` says, then `blood check --all-errors`, the build and the whole `blood test`. Look above all at the scripts of agents (the list of allowed calls in `codemode/sandbox/doors.c` never ran), how agents start and stop, SSH, and the news of changed files. Without a Chrome the four tests in `test/chrome` pass and only say that nothing was tested

Then what the owner asked for, two ideas from [blood-web](https://github.com/anomalyco/blood-web), which we looked at as of `0cad9e7`. We keep our own page plugins, because their state is outside the code and they draw in each other's slots:

- [ ] **A safe way to write a page plugin,** next to today's: functions for elements that make every text safe by themselves, as `View` in blood-web's `pkg/web`. Today each plugin has to remember `roam.safe`. Plugins that answer HTML go on working, and the starter shows the new way
- [ ] **Send only what changed:** with that, work out in Blood what is different and send that to the page, in place of HTML that the browser reads and compares. Measure before and after with `blood run measure.main -- page long`

Good to know:

- Versions 1 to 5 of what plugins get are frozen. Version 6 is open until the owner's own Roam runs it. That one is off, on his Mac, and has version 5
- With Blood 0.0.25 the server sides in a `--dev` build are twice as large as before, 199 MB for all. Nobody looked why

- [ ] **Studio's screens.** Home, the bars, the calm chat and the question card are there. Left are the lines without a mark under "Studio" in `PORTING.md`, and a try on a real phone

## Next

The order for all the rest is in `PORTING.md` under "Order of work".

1. **More of Pi's plugins,** now that the base is there. What is in `roam/contract/` and in use is frozen: a change to what plugins get needs a new version and an answer for older plugins.
2. **The Studio look.** Match today's page to the owner's [Studio plugin](https://github.com/unreallucas/pi-roam-plugins). Its `docs/look.md` has the rules and `packages/studio` how each screen is built. The base is there: its values, panes on a ground, parts, icons and creatures, as `PLUGINS.md` says under "The look". Now the screens. The parts are listed in `PORTING.md` under "Studio".
3. **Use it on a real phone** and fix what feels slow, before thinking about faster ways to draw.

## To fix or try

- [ ] The test "a command that is ended here ends there, with all it started" failed once in a whole run on a busy Mac, and passed 6 of 6 alone. If it comes back, look whether a command can outlive its end on another computer
- [ ] "Run commands" off in a place leaves the terminals on, and an agent can run commands in those. The switch should say so, or take them along
- [ ] What a widget's form sends shows as JSON in the chat. A person should read "Monday, Wednesday, Friday"
- [ ] The agent can't open a view on the page or comment on a change. `PORTING.md` has the list under "What a person can do, can the agent?"
- [ ] A chat that nobody opened never shows a new answer as new, as in Pi. So one that a plugin starts, or that is left before its first answer, stays asleep
- [ ] The box and the row at a chat's foot on a real iPhone: opening it by the keyboard button, the keyboard over the page, Back, and a flick up in a long chat
- [ ] Files on a real iPhone: the + with the camera and the library, a photo in HEIC, which a Mac turns into a JPEG, and holding Send
- [ ] A board on a real iPhone: how a stroke feels, two fingers, the keyboard for a text near the foot, and an Apple Pencil. Only Chrome was tried
- [ ] While a board or a widget has the focus, Cmd+K and the other keys of Roam do nothing, because the frame gets them
- [ ] A real model with an attached picture and a `<mention>`
- [ ] A pane next to the chat asks plugins as the main conversation, so `@` and `/` in a subagent's box look in the folder of the chat
- [ ] The bars, the list, the sheets and Back on a real iPhone. Only Chrome was tried. The lifted card under the app and the row in use needs Safari 26 to glide, and stands still before
- [ ] The sidebar's width by dragging, the list on a phone by a swipe, and a project's own menu
- [ ] A subagent has the tools that were on when it was started. One that is switched on later isn't there for it
- [ ] A plugin of others from a real address on the internet, all the way. Fetching one was tried over HTTPS, and never over SSH
- [ ] MCP: signing in to a real server. Three real ones were connected to, two at an address and one as a program, and one that asks for a sign-in was only seen to ask. Also a real model that adds one from a plain request
- [ ] Stop in a chat doesn't tell a plugin, so a long call at an MCP server goes on there
- [ ] Never tried: a second real computer over SSH, real image and classifier models, real accounts other than Anthropic
- [ ] Code mode on Linux. It compiles there, but `codemode/run_tests.blood` and `test/real/scripts_tests.blood` never ran, and the seccomp list in `codemode/sandbox/doors.c` may miss a call. The agent reaches every app through it, so without it no app can be used there

- [ ] Real models: do they hand off only when the person asks, and is their note enough to go on with?

- [ ] With 1,000 chats each part that reads `sessions` gets all of them again when the address changes, which is most of the time that going from one chat to another takes. A part that only needs the chat on screen should read `session`, and a closed dialog should read nothing
- [ ] Twice in some thousand starts something was wrong right after a full build: once the server ran for a minute without starting one plugin, and once a page stayed empty. Neither came back in 900 starts and 110 page loads, also with every core busy. `tools/measure.py` writes down what the server does when it has no plugins
- [ ] A phone whose network changed can keep a dead stream of changes for a while. The server could say something in it now and then, and the page open a new one when nothing came
- [ ] A plugin with `follows` or `hears` looks for news ten times a second. The server knows of them by now and could tell it
- [ ] The first load over a real phone line, and whether Roam's address there is https, without which the page code is four times as large

## Later: an iPhone app

The browser comes first. The app comes after it, for what a page in the browser can't do well. It should be a small native app around the same page, so screens still reload from the server and nothing is written twice.

- [ ] Notifications when a chat needs the person or is done
- [ ] Live Activities: work in progress on the lock screen
- [ ] Work in the background. Agents run on the server, so this is about sending and fetching while the app is closed
- [ ] A better keyboard, without Safari's bar over it, which takes height
- [ ] Shortcuts: an action that sends something to Roam
- [ ] The share sheet: send a link, a text or a picture to Roam from any app

Look at Blood's own screen library again only if long chats, big diffs, terminals or typing stay slow on a real phone. `LESSONS.md` has what that would cost.

## Decided

- Tests and tools are written in Blood, as everything else. A real browser is only for what nothing else can show: that a page comes up, what a phone's keyboard does, and that a widget can't get out of its frame.
- What Roam is for: everything is a plugin, and the agent can build, change and use all of it. What a person can do, the agent can do too, through the same methods and within its role. An exception, such as trusting a computer's key, needs a reason that is written down.
- This is a rewrite of Pi Roam in Blood, not a new design. Its application design and architecture come first, and the look after them. Where we differ, `PORTING.md` says so and why.
- Studio is the default look, not an extra.
- Where Pi Roam has settled a question, its answer counts. So Stop in the main chat doesn't stop its subagents, and code mode is JavaScript.
- A plugin keeps working when another plugin or the core changes. So contracts have versions as in Pi: an older reader is served through a mapping that the provider keeps, or refused with a clear reason, never broken without a word.
- macOS on Apple Silicon and Linux are both supported. The Mac comes first: the owner hosts Roam on one. Nothing is tested on Linux for now, by the owner's choice. Code stays written for both. Before someone runs Roam there, all of `test/` has to pass, above all `codemode/run_tests.blood`, because the seccomp list in `codemode/sandbox/doors.c` never ran.
- Not wanted: plugins from npm, Radius, and sign-ins that use another program's app ID.
- Left out until someone wants them: Mac and Windows apps, and other languages.
- Sharing and other computers follow Pi Roam's design.
- Roam's screens stay web pages. The iPhone app wraps them. They are not rewritten for a native screen library.
