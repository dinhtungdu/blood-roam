# Blood Roam

[Pi Roam](https://pi.dev/roam), rebuilt in [Blood](https://github.com/anomalyco/blood) 0.0.22.

To work on it, start with [AGENTS.md](AGENTS.md). [TODO.md](TODO.md) has what is left, and [LESSONS.md](LESSONS.md) what we learned.

    ./build.sh
    ANTHROPIC_API_KEY=... ROAM_MODEL=anthropic/claude-haiku-5-5 bin/roam

It needs `clang` 16 or newer, `curl`, `git`, `ps`, `setsid` and `pkill`, so Linux only for now. For other computers it needs `ssh`, and they need Bash and the GNU tools. It prints a sign-in link.
The agent can run any command as you, so keep the link private, and let only people write to it who may do the same. `test/agent.sh`, `test/server.sh`, `test/people.sh`, `test/computers.sh` (which needs `sshd`), `test/prompt.sh` and `test/roam.sh` test the built programs without a key.

- `launch/` is the `roam` command. It keeps the server running, and `roam edit`, `apply` and `undo` let Roam rebuild itself. A version that
  does not come up gives way to the one before it.
- `server/` serves the page and the sessions. It keeps no session in memory, so a restart loses nothing.
- `agent/` answers one session in a process of its own and writes every event to that session's `log.jsonl`.
  An agent whose tools all wait ends too, and the server starts one again when it is time. A tool call is written down before it runs. When an agent is cut off, the server starts another one that goes on from there. Pictures go in `images/` next to it.
- `people/` has the rules for who may do what: people, groups, projects, invites and signed-in browsers, in `people.json`. The server checks every request with them.
- `ai/` talks to the models: one message format, one file per provider API, prices, and pi.dev's model list, which it fetches once a day.
  It also keeps the keys people save, in `keys.json`, which only the owner can read. A saved key wins over the environment.
  `ROAM_MODELS` names a list of your own instead.
- `keys/` lists the models there are keys for, and saves keys and sign-ins. The server runs it as a program of its own.
- `plugins/` draws the whole page: the frame, the sidebar, the chat, the composer, the model picker, the keys, and next to the chat files, Git changes, terminals and instructions. `plugins/modeltools` gives the agent its tools for image and classifier models. The agent can change or replace
  any of it while the page is open. [PLUGINS.md](PLUGINS.md) says how, and is what the agent reads.
- `host/` keeps a plugin's server side: a program that stays up, takes calls, works in the background and keeps data.
- `roam/` is the library plugins use, also for Markdown. `starter/` is what a new plugin begins as.
- `plugin/` makes, builds and undoes plugins and apps while Roam stays up. A build that crashes gives way to the version before it.
- `server/web/` is what's left in JavaScript: `core.js` swaps the plugins and draws their HTML, and `app.js` gives them data and does what they ask for.

If a change of your own makes the page unusable, open `/safe`: Roam as it was shipped draws it.

## What is core, and what is a plugin

The core is what must work for the agent to repair the rest: the server with its sign-in and roles, the sessions' logs, the agent's loop with shortening and waiting, the models' APIs, and the building and running of plugins.
It also has the agent's four hands, `read`, `write`, `edit` and `bash`, and `wait`. A plugin's tool with the same name takes their place. Everything else is a plugin, and new things should be too.

## Pi Roam's features

Compared with Pi Roam at `cd9c7cd`. "Part" means the main use works and the rest is missing.

| Pi Roam plugin | Here |
| --- | --- |
| tools, runner | yes |
| sessions, transcript, coding, harness, control, sign-in, environments | part |
| providers | part: models on the Anthropic, OpenAI Chat Completions, OpenAI Responses (also on Azure), Gemini, Vertex (with a key), Mistral, Amazon Bedrock and pi-messages (Radius) APIs, with thinking, images, caching and cost. A model and thinking picker, saved keys, sign-in with ChatGPT and OpenRouter, and new tries when a provider is busy. Missing: the other sign-ins, the Codex API, Google AI Ultra (Google must approve each app), classifiers on llama.cpp. Image and classifier models work on every API in pi.dev's list. Only the first two chat APIs have been tried on a real account |
| prompt | part: instructions for all chats, a project or one chat, AGENTS.md files, skills, which a message can name with `@`, and saved prompts with `/`, from the computer the session works on. Each can be turned off for a chat, a project or everything. Missing: several texts for one place, and a switch for only the home folder's files |
| files | part: folders, text, Markdown and pictures next to the chat, which follow changes, and downloads. Missing: uploads, `@` mentions, sound, video and PDF |
| git, vcs | part: what isn't committed, the branch's commits and their diffs, and comments on lines that go to the agent together. Missing: spans of commits, old and new side by side, colored code, comments the agent leaves or answers |
| terminals | part: terminals next to the chat that outlive restarts and crashes of Roam, which the person and the agent both use, with a row of keys on a phone. Missing: mouse clicks in programs |
| ssh | part: a session can work on another computer, with its commands, files, Git and terminals there. Host keys are only trusted by a person, and agents can be kept off a computer. Roam signs in with its own key or with your SSH setup. Missing: passwords and pasted keys, moving a session to another computer |
| ports, shell-env, secrets | no |
| model-tools | part: the agent lists image and classifier models, asks classifiers and makes pictures, which show in the chat. Missing: the switches that turn these tools off |
| subagents, agent-to-agent | no plugin of its own, but a plugin can start sessions that belong to another one and wait for them, so the agent can build it |
| context, mentions, search, mcp, debug, docs | no |
| things: people, groups, roles, invites | part: roles in all of Roam, a project or a session, with Pi Roam's rules, groups, private sessions, invite links, signed-in browsers and links for another one. Missing: roles for the agents of a session, and roles on single things such as a key |
| preferences, commands, layout, home, chrome, onboarding, translations | no |
| plugins (Chord) | part: page parts, server sides that keep running and restart after a crash, background work, kept data, calls, live values and events between plugins, agent tools, instructions and hooks, tables (SQLite), jobs that outlive a crash and new code, places on the server side that other plugins add to, live swaps with a way back. Left out on purpose: plugins from npm, and versions of what one plugin gives another |
| the agent's work after a crash (Durable) | part: it goes on from the last finished step, and a command that was cut off does not run twice. A tool can wait for a time, a signal or the person for days without a program running, also before it runs, and sessions can belong to a tool call of another one. A conversation that gets too long for the model is summed up by it, and the page keeps all of it. A plugin can write that summary instead, or refuse. Missing: branches of one conversation, and shortening one by hand |
| canvas, markdown-documents, html-widgets | no |
| auth, radius, public-address, host-bridge, backup | no |

## License

[MIT](LICENSE). Blood Roam is a rewrite of [Pi Roam](https://pi.dev/roam) by Earendil Inc., which is under the MIT license too.
