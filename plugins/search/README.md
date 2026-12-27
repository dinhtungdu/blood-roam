# Search

What you type in the command menu is also looked for in all messages, and "Search messages…" opens a page with a field. A press on one opens its chat there, also in the archive.

- All words have to be in one message. "Quoted words" stand next to each other. The newest come first.
- Marks don't matter: "tieng viet" finds "tiếng Việt". With marks, those with the same ones come first. Chinese, Japanese and Korean words are found inside a sentence.
- Only chats that you can see are found.

The index is `tables.db` in this plugin's data folder. It is made from the chats, so it can be deleted, and is then made anew.

## For agents

`search__find` searches the chats that the agent has a role in. That is its own, and others where a person gave it one.
