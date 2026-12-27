# MCP servers

An MCP server gives the agents more tools. It is at an address on the web, or a program that Roam starts on its own computer. It holds in the place it is in and below: a chat, a project, or all of Roam.

## Adding one

- **A person**: New… in the settings of a place, then MCP server. One field takes the address or the command, such as `npx -y @modelcontextprotocol/server-everything`.
- **An agent**: `mcp__make_server`. It needs the role admin in the place, also in its own chat, because this changes what agents can do there. It asks for the role with `things__ask_admin`.
- **A file**: `mcp.json`, see below.

A program runs as the owner of the computer, in the home folder or the one you name. A server at an address speaks Streamable HTTP. The older way over SSE isn't there, as in Pi.

## Its tools

Scripts have the tools of a server in a namespace of its own, `mcp__NAME`, with types for what they take and answer. `NAME` is the server's name with only letters, digits and `_`, or the one you give under "Name for scripts". Of two with the same name the nearer one keeps it, and the other gets a few letters behind it.

A call answers `{ content, structuredContent, isError }`. A tool that failed says so in `isError`, and doesn't throw.

Each tool has a switch in each place, under "Tools of agents", and all tools of a server have one together. To take a whole server away from a place, disable it there.

A connection begins when an agent or a page needs it, and ends after ten minutes without use. While a server is still connecting, its line says so, and a call of one of its tools by name waits up to a minute. One that can't be reached is tried again after 1 second, then 2, 4, up to a minute. Its tools stay meanwhile.

A call may take 5 minutes, or what `timeout` in a file says. A server gets 8 calls at a time and all of them together 20. More wait for their turn.

## Signing in, and keys

A server that wants a sign-in says so on its page. Press Sign in, then open the page of whoever signs people in. When Roam is open at an https address, or on the computer it runs on, the browser comes back by itself. Otherwise the last page can't be opened: copy its address and paste it.

An agent can't sign in. It calls `mcp__ask_sign_in`, which puts a question in the chat and in the inbox, and it goes on once the server is connected.

Under Keys you add what a server wants besides: a header for one at an address, such as `Authorization`, and a variable for a program, such as `API_KEY`. After that only its name is shown. Another address or command doesn't get the keys or the sign-in of the one before.

Both are in `plugin-data/mcp/secrets.json`, which only the owner's account can read. An agent with `bash` runs as that account, so this keeps keys out of chats and pages, and not from an agent that looks for them.

A server that only knows programs somebody added there by hand can't be signed in to. If it takes a key, use that.

## mcp.json files

| File | Whose servers | When |
| --- | --- | --- |
| `mcp.json` in Roam's data folder | all of Roam. Each is a server like any other, and the file changes how it is reached | always |
| `~/.config/pi/mcp.json` on the computer a chat works on | that chat | on, unless you turn it off |
| `.pi/mcp.json` in the folder of a chat | that chat | off, until you turn it on for a place |

The two switches are the thing "mcp.json files" in the settings of a place. Seen from a chat, it also shows what the files there say and why an entry was left out.

```json
{ "mcpServers": {
  "docs": { "url": "https://mcp.example.com/mcp" },
  "everything": { "command": "npx", "args": ["-y", "@modelcontextprotocol/server-everything"], "cwd": "/srv/mcp" }
} }
```

An entry can also have `enabled`, `description` and `timeout` in seconds, and in the last two files `env`. The project's file can turn the computer's servers on and off, and not change them. No file can hold a key, a sign-in or `${NAME}`, because whoever writes a file would then say where a key goes.

When a chat works on another computer, the servers of its files run there, and their requests leave from there.

## What a server can do to you

What a server says is data. The agent reads that with its tools, and its own words stand in quotes. That doesn't make a bad server harmless: a program runs as you, and what a tool answers can still mislead an agent. Add only servers you trust.

A server that hangs, ends or answers nonsense takes nothing else along. Each has a program of its own that speaks with it, in `server/link.blood`.
