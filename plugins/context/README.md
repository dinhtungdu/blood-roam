# Context and cost

Under the message box stands how full the model's context is and what the chat cost. A press shows what fills it, the cache, and the cost of each subagent.

- **Shorten** sums up all but the newest part for the agent. You can say what matters in it. `/compact` in the message box does the same.
- **Start afresh** has the agent go on with a note and nothing from before it. Write the note, or let the agent write it. `/handoff` in the message box does the same.

You still see the whole chat after both.

## For agents

`context__search` and `context__read` find the agent's own earlier messages and give them word for word, also after they were summed up. The search needs the plugin Search. `context__handoff` and `context__shorten` are for when the person asks, and `context__figures` says how full it is.
