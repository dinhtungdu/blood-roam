# What is left

`AGENTS.md` says how to keep this list. What works today, and all of Pi Roam that is missing, is in `PORTING.md`. This is only what comes next.

## Now

One session coordinates, and each piece is made in a worktree of its own under `~/workspace/.worktrees/blood-roam`. In work, at the same time:

- [ ] **Linux again.** Everything in `test/` passes on the Mac. Since then nothing ran on Linux: agents start in another way there now, and SSH uses other options
- [ ] **Things in places**, the last point of "Fix first" in `PORTING.md`. People, roles, projects and chats are in one table. Left: kinds of things, the steps plugins do when something goes, what comes down from above, and `prompt`, `computers` and the keys moved over. After that `roam/contract/1.json` is frozen: a change then needs a new version and an answer for older plugins
- [ ] **Subagents** are built and tested on `work/subagents`. Left: merge them onto the new table, and one try with a real model
- [ ] **Code mode.** Scripts run and go on after a restart, and tools have full names and typed answers. The agent can get it now. `PORTING.md` lists what wiring it in needs
- [ ] **Studio's screens.** Home, the bars, the calm chat and the question card are there. Left are the lines without a mark under "Studio" in `PORTING.md`, and a try on a real phone

## Next

The order for all the rest is in `PORTING.md` under "Order of work".

1. **The base, before more plugins.** Only things in places are left of "Fix first" in `PORTING.md`.
2. **The Studio look.** Match today's page to the owner's [Studio plugin](https://github.com/unreallucas/pi-roam-plugins). Its `docs/look.md` has the rules and `packages/studio` how each screen is built. The base is there: its values, panes on a ground, parts, icons and creatures, as `PLUGINS.md` says under "The look". Now the screens. The parts are listed in `PORTING.md` under "Studio".
3. **Use it on a real phone** and fix what feels slow, before thinking about faster ways to draw.

## To fix or try

- [ ] The stream of changes tells everyone who is signed in the ids of chats they can't see, and the names of plugins. It is `Watch` in `server/main.blood`
- [ ] The agent can't open a view on the page, make a project, share, or comment on a change. `PORTING.md` has the list under "What a person can do, can the agent?"
- [ ] Building an app from a plain request with a real cheap model, now that the starter is a counter
- [ ] A chat that nobody opened never shows a new answer as new, as in Pi. So one that a plugin starts, or that is left before its first answer, stays asleep
- [ ] The box and the row at a chat's foot on a real iPhone: opening it by the keyboard button, the keyboard over the page, Back, and a flick up in a long chat
- [ ] Subagents with a real model from a plain request: whether it goes on without asking again and again. Only the stand-in model used them
- [ ] A pane next to the chat asks plugins as the main conversation, so `@` and `/` in a subagent's box look in the folder of the chat
- [ ] The bars, the list, the sheets and Back on a real iPhone. Only Chrome was tried. The lifted card under the app and the row in use needs Safari 26 to glide, and stands still before
- [ ] The sidebar's width by dragging, the list on a phone by a swipe, and a project's own menu
- [ ] Never tried: a second real computer over SSH, real image and classifier models, real accounts other than Anthropic
- [ ] Code mode on Linux. It compiles there, but `test/codemode.sh` never ran, and the seccomp list in `codemode/sandbox/doors.c` may miss a call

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

- What Roam is for: everything is a plugin, and the agent can build, change and use all of it. What a person can do, the agent can do too, through the same methods and within its role. An exception, such as trusting a computer's key, needs a reason that is written down.
- This is a rewrite of Pi Roam in Blood, not a new design. Its application design and architecture come first, and the look after them. Where we differ, `PORTING.md` says so and why.
- Studio is the default look, not an extra.
- Where Pi Roam has settled a question, its answer counts. So Stop in the main chat doesn't stop its subagents, and code mode is JavaScript.
- A plugin keeps working when another plugin or the core changes. So contracts have versions as in Pi: an older reader is served through a mapping that the provider keeps, or refused with a clear reason, never broken without a word.
- macOS on Apple Silicon and Linux are both supported. The Mac comes first: the owner hosts Roam on one.
- Not wanted: plugins from npm, Radius, and sign-ins that use another program's app ID.
- Left out until someone wants them: Mac and Windows apps, and other languages.
- Sharing and other computers follow Pi Roam's design.
- Roam's screens stay web pages. The iPhone app wraps them. They are not rewritten for a native screen library.
