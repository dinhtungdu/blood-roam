# Blood Roam

[Pi Roam](https://pi.dev/roam), rebuilt in [Blood](https://github.com/anomalyco/blood) 0.0.22.

    blood build agent.main -o bin/agent && blood build plugin.main -o bin/plugin && blood build server.main -o bin/server
    ANTHROPIC_API_KEY=... bin/server

It needs `clang` 16 or newer, `curl`, `setsid` and `pkill`, so Linux only for now. The server prints a sign-in link.
The agent can run any command as you, so keep the link private. `test/agent.sh` and `test/server.sh` test the built programs without a key.

- `server/` serves the page and the sessions. It keeps no session in memory, so a restart loses nothing.
- `agent/` answers one session in a process of its own and writes every event to that session's `log.jsonl`.
- `plugin/` makes, builds and runs apps while Roam stays up. A build goes live only after it has drawn its first page.
- `server/web/` is the page: plain HTML, CSS and JavaScript.

## Pi Roam's features

Compared with Pi Roam at `cd9c7cd`. "Part" means the main use works and the rest is missing.

| Pi Roam plugin | Here |
| --- | --- |
| tools, runner | yes |
| sessions, transcript, coding, harness, control, sign-in, environments | part |
| providers | part: Anthropic with an API key |
| prompt (AGENTS.md, skills, templates) | no |
| files, git, vcs, terminals, ports, ssh, shell-env, secrets | no |
| subagents, agent-to-agent, context, mentions, search, model-tools, mcp, debug, docs | no |
| things, people, groups and roles, preferences, commands, layout, home, chrome, onboarding, translations | no |
| canvas, markdown-documents, html-widgets | no |
| auth, radius, public-address, host-bridge, backup | no |
