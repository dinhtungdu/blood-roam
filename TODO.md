# What is left

`AGENTS.md` says how to keep this list. What works today is in the table in `README.md`.

## Now

One session coordinates, and each piece is made in a worktree of its own under `~/workspace/.worktrees/blood-roam`. In work, at the same time:

- [ ] **Mac and Linux, with the Mac first.** It builds on macOS and the unit tests pass. Left: what needs `setsid`, `/proc` and GNU options, and all of `test/` passing on the Mac
- [ ] **`PORTING.md`:** every feature and design decision of Pi Roam, Chord and Durable, and whether it is here, differs or is missing. The order of this list then follows from it
- [ ] **The Studio look**, first the shared base: the values and the creatures

## Next

1. **The Studio look.** Match today's page to the owner's [Studio plugin](https://github.com/unreallucas/pi-roam-plugins). Its `docs/look.md` has the rules and `packages/studio` the values. Start with the plugins `frame`, `sidebar`, `chat` and `composer`.
   - [ ] Colors, corners, type and spacing from `tokens.module.css`, light and dark
   - [ ] A creature for every session, drawn from its id: asleep, walking while it works, lit when it needs the person
   - [ ] Home: the message box, then Needs you, Working, Next, Earlier
   - [ ] Sidebar, title bar and apps at the top right
   - [ ] Phone: a bar at the foot with Home, apps and Inbox, and a message box that rests as a small pill
   - [ ] A calm chat: the person's words and the answer, all else as quiet grey lines, with a setting for how much shows
   - [ ] No emoji. Files still uses two
2. **Subagents** as a built-in plugin in that look. Follow Pi's `subagents` README. `LESSONS.md` lists what is there already.
   - [ ] Tools: spawn, send, answer, update, stop, list. Only the main agent may spawn, update and stop
   - [ ] New in the core: names, a list of allowed tools, starting from a copy of the chat, archive, and an answer that comes back as a message
   - [ ] A bar over the message box, a list with Failed, Running and Done, and a tab with its own message box
3. **Use it on a real phone** and fix what feels slow, before thinking about faster ways to draw.

## Every chat

- [ ] Rename, pin, archive and delete chats, and move them between projects (`sessions`, `coding`)
- [ ] Attach files and pictures to a message (`files`)
- [ ] Mention files and chats with `@`. Skills work already (`mentions`)
- [ ] Shorten a chat by hand, start fresh with a note, and branch a chat (`context`, `sessions`)
- [ ] Copy, quote and token counts (`transcript`)
- [ ] A Yes and No button when a plugin holds a tool call for an answer

## Finding and steering

- [ ] Search in all chats, also for the agent (`search`, `context`)
- [ ] A command menu with Cmd+K, and your own shortcuts (`commands`)
- [ ] Settings: theme, defaults for new chats, which tools the agent has (`preferences`, `chrome`, `harness`)
- [ ] A page that lists plugins, with on, off and undo (`control`)
- [ ] Panes to split, resize and drag (`layout`)
- [ ] What the model got, step by step (`debug`)

## More than coding

- [ ] Documents written together, with comments (`markdown-documents`)
- [ ] Small charts, forms and tools in the chat (`html-widgets`)
- [ ] A drawing board shared with the agent (`canvas`)
- [ ] Tools from MCP servers (`mcp`)
- [ ] Questions from the agent, with buttons (`things`)
- [ ] Agents in different chats write to each other (`agent-to-agent`)

## Every day

- [ ] Encrypted keys. They are in a file only the owner can read (`secrets`)
- [ ] Backup and restore (`backup`)
- [ ] Links to programs you run, such as a dev server (`ports`)
- [ ] Keys from the shell's settings (`shell-env`)
- [ ] The public address set on the page (`public-address`)
- [ ] A tour for new people (`onboarding`)

## Small gaps

- [ ] Files: sound, video and PDF
- [ ] Git: side by side, colored code, several commits at once, comments from the agent
- [ ] Terminals: mouse clicks in programs
- [ ] Models: your own model server, added on the page
- [ ] Guides the agent can search, where it now reads one (`docs`)
- [ ] Look at whether the stream of changes tells a guest the ids of chats they can't see. It was noticed and not checked
- [ ] Never tried: a second real computer over SSH, real image and classifier models, real accounts other than Anthropic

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

- This is a rewrite of Pi Roam in Blood, not a new design. Its application design and architecture come first, and the look after them. Where we differ, `PORTING.md` says so and why.
- Studio is the default look, not an extra.
- macOS on Apple Silicon and Linux are both supported. The Mac comes first: the owner hosts Roam on one.
- Not wanted: plugins from npm, Radius, and sign-ins that use another program's app ID.
- Left out until someone wants them: Mac and Windows apps, and other languages.
- Sharing and other computers follow Pi Roam's design.
- Roam's screens stay web pages. The iPhone app wraps them. They are not rewritten for a native screen library.
