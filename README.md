# Blood Roam

[Pi Roam](https://pi.dev/roam), rebuilt in [Blood](https://github.com/anomalyco/blood) 0.0.22.

    ./build.sh
    ANTHROPIC_API_KEY=... ROAM_MODEL=anthropic/claude-haiku-5-5 bin/server

It needs `clang` 16 or newer, `curl`, `setsid` and `pkill`, so Linux only for now. The server prints a sign-in link.
The agent can run any command as you, so keep the link private. `test/agent.sh` and `test/server.sh` test the built programs without a key.

- `server/` serves the page and the sessions. It keeps no session in memory, so a restart loses nothing.
- `agent/` answers one session in a process of its own and writes every event to that session's `log.jsonl`. Pictures go in `images/` next to it.
- `ai/` talks to the models: one message format, one file per provider API, prices, and pi.dev's model list, which it fetches once a day.
  It also keeps the keys people save, in `keys.json`, which only the owner can read. A saved key wins over the environment.
  `ROAM_MODELS` names a list of your own instead.
- `keys/` lists the models there are keys for, and saves keys and sign-ins. The server runs it as a program of its own.
- `plugins/` draws the whole page: the frame, the sidebar, the chat, the composer, the model picker and the keys. The agent can change or replace
  any of it while the page is open. [PLUGINS.md](PLUGINS.md) says how, and is what the agent reads.
- `roam/` is the library plugins use, also for Markdown. `starter/` is what a new plugin begins as.
- `plugin/` makes, builds and undoes plugins and apps while Roam stays up. A build that crashes gives way to the version before it.
- `server/web/` is what's left in JavaScript: `core.js` swaps the plugins and draws their HTML, and `app.js` gives them data and does what they ask for.

If a change of your own makes the page unusable, open `/safe`: it shows only the built-in plugins.

## Pi Roam's features

Compared with Pi Roam at `cd9c7cd`. "Part" means the main use works and the rest is missing.

| Pi Roam plugin | Here |
| --- | --- |
| tools, runner | yes |
| sessions, transcript, coding, harness, control, sign-in, environments | part |
| providers | part: models on the Anthropic, OpenAI Chat Completions, OpenAI Responses (also on Azure), Gemini, Vertex (with a key), Mistral, Amazon Bedrock and pi-messages (Radius) APIs, with thinking, images, caching and cost. A model and thinking picker, saved keys, sign-in with ChatGPT and OpenRouter, and new tries when a provider is busy. Missing: the other sign-ins, the Codex API, Google AI Ultra (Google must approve each app), classifiers on llama.cpp. Image and classifier models work on every API in pi.dev's list. Only the first two chat APIs have been tried on a real account |
| prompt (AGENTS.md, skills, templates) | no |
| files, git, vcs, terminals, ports, ssh, shell-env, secrets | no |
| model-tools | part: the agent lists image and classifier models, asks classifiers and makes pictures, which show in the chat. Missing: the switches that turn these tools off |
| subagents, agent-to-agent, context, mentions, search, mcp, debug, docs | no |
| things, people, groups and roles, preferences, commands, layout, home, chrome, onboarding, translations | no |
| plugins (Chord) | part: page parts, a server side, agent tools and instructions, live swaps with a way back. Missing: server programs that keep running, hooks into the agent's turn, plugins from npm |
| canvas, markdown-documents, html-widgets | no |
| auth, radius, public-address, host-bridge, backup | no |
