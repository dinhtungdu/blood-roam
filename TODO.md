# What is left

`AGENTS.md` says how to keep this list. What works today, and all of Pi Roam that is missing, is in `PORTING.md`. This is only what comes next.

## Now

One session coordinates, and each piece is made in a worktree of its own under `~/workspace/.worktrees/blood-roam`. In work, at the same time:

- [ ] **Linux again.** Everything in `test/` passes on the Mac. Since then nothing ran on Linux: agents start in another way there now, and SSH uses other options
- [ ] **The core's design, as Pi has it**, before any more plugins. In the order of "Fix first" in `PORTING.md`. Who asks, contracts with versions and what an entry holds are done. Left: several conversations in a session (3), tool names and typed answers (5), addresses (6), then things in places (1)
- [ ] **Code mode.** Scripts run and go on after a restart. The agent gets it once tools have full names and typed answers. `PORTING.md` lists what wiring it in needs
- [ ] **The agent can use what a person can use.** An app made with `plugin app` has only a page, so the agent that built a counter couldn't press it. One kind of plugin with methods for both, a check at `plugin apply`, and a list of what else in Roam only a person can do
- [ ] **Studio's screens.** The base is there: values, panes, creatures, icons. Next are Home, the calm chat, the foot of the phone and the apps at the top right, as `PORTING.md` lists under "Studio"

## Next

The order for all the rest is in `PORTING.md` under "Order of work".

1. **The base, before more plugins.** The seven points under "Fix first" in `PORTING.md`.
2. **The Studio look.** Match today's page to the owner's [Studio plugin](https://github.com/unreallucas/pi-roam-plugins). Its `docs/look.md` has the rules and `packages/studio` how each screen is built. The base is there: its values, panes on a ground, parts, icons and creatures, as `PLUGINS.md` says under "The look". Now the screens. The parts are listed in `PORTING.md` under "Studio".
3. **Subagents** as a built-in plugin in that look. Follow Pi's `subagents` README. `LESSONS.md` lists what is there already.
4. **Use it on a real phone** and fix what feels slow, before thinking about faster ways to draw.

## To fix or try

- [ ] The stream of changes tells everyone who is signed in the ids of chats they can't see, and the names of plugins. It is `Watch` in `server/main.blood`
- [ ] The agent can't open a view on the page, make a project, share, or comment on a change. `PORTING.md` has the list under "What a person can do, can the agent?"
- [ ] `plugin ask` asks as the owner, so an agent can get past `people_only` with it
- [ ] Building an app from a plain request with a real cheap model, now that the starter is a counter
- [ ] A chat that nobody opened never shows a new answer as new, as in Pi. So one that a plugin starts, or that is left before its first answer, stays asleep
- [ ] The server that `roam apply` starts to try a new core can stay behind. One did after `test/roam.sh` on a busy Mac, with its stdin still open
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
