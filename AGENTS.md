# Working on Blood Roam

This is [Pi Roam](https://pi.dev/roam) rebuilt in Blood. The aim is everything a person can do in Pi Roam, with native speed, and software that can change itself while it runs.

Read [README.md](README.md) for the parts, [PORTING.md](PORTING.md) for what is ported and where our design differs, [TODO.md](TODO.md) for what is next, [LESSONS.md](LESSONS.md) before writing Blood, and [PLUGINS.md](PLUGINS.md) before touching a plugin.

## Keep the to-do list up to date

`TODO.md` says what is left. It is only useful when it is true, so this is part of every change:

- Before you start, read it, and move what you take to "Now".
- When something works and is tested, take it off the list in the same commit. If only a part works, write what is still missing.
- When you find something that needs doing and don't do it now, add it.
- When the owner decides something, write it under "Decided", and change what it contradicts.
- Before you stop, make "Now" say where you are, so someone on another machine can go on.

Also in the same commit: update `PORTING.md` when a feature or a design decision changes, `PLUGINS.md` when plugins can do something new, and `LESSONS.md` when something cost you time. Change the old text. Don't add notes about changes.

In `PORTING.md`, change the mark of the line, the state after the plugin's name, and the counts at the top. The same counts are in `README.md`. A line gets `[x]` only when you saw it work. When you port a plugin, look at Pi's own README again, because Pi changes too.

## Rules

- **Plugins first.** The core is only what must work for the agent to repair the rest. Everything else is a plugin. When a plugin can't do something, give the core a small general piece that any plugin can use.
- **Match Pi Roam's design**, and Chord and Durable below it. Read their source before you design something.
- **Roam is for any software**, not only for coding.
- **The simplest thing that fully works.** Ask the owner before adding much code for a rare race or an unlikely attack.
- Write comments, commit messages and docs in plain English with short sentences.
- The person decides from pictures, often on a phone. Check every screen at 390 and 1280 pixels, light and dark. Nothing may scroll sideways.

## Build and test

It needs Blood 0.0.25, on a Mac with Apple Silicon or on Linux. `workspace.blood` names it, so whichever `blood` is the usual one on your computer runs that one, and gets it or says how when it isn't there. `LESSONS.md` says how to install it.

    export PATH=$HOME/.blood/bin:$PATH BLOOD_CALLS=off; unset ROAM_DATA
    blood pkg fetch                 # once in a new clone or worktree
    blood check --all-errors        # all errors at once
    blood test --skip-tag real      # everything that needs no build, in seconds
    blood lint 2>&1 | grep warning  # an old silent_catch warning in server/main.blood is known
    blood run tools.build.main -- --dev --tests   # into bin/, only what changed. The first time takes minutes
    blood test                      # all, also what starts the programs in bin/, which has the tag "real"
    for t in widgets canvas mcp control search; do test/$t.sh || break; done   # about 10 minutes

The tests use a stand-in model and need no key. Those with the tag `real` run what is in `bin/`, so build first, and don't change or check the code while a build or a test runs. Each has a port and a data folder of its own, so they run side by side, also those of several worktrees.

`LESSONS.md` says under "Testing" how to write one. Take the cheapest that can show the rule: a function by itself, then `test/inside` or `test/pretend` for the page, then a real program in `test/real`, and a browser in `test/chrome` last. Break the code once by hand to see that a new test can fail. `blood test -k "WORDS"` runs only the tests with these words in their name.

What runs in a shell must work on both systems: a Mac has Bash 3.2 and other options for `stat`, `sed -i`, `find` and `base64`. `LESSONS.md` has the list.

To try it: `ROAM_DATA=/tmp/roam-try ANTHROPIC_API_KEY=... ROAM_MODEL=anthropic/claude-haiku-5-5 bin/roam 8801`. Use a cheap model. Before you call a feature for the agent done, let a real model use it once from a plain request. That found mistakes the tests did not.

## Commits

- Commit and push finished, tested work to `main`. Never force-push.
- Work in a clone of https://github.com/dinhtungdu/blood-roam. It is public: no keys, no private notes, and only the owner's public email. In a new clone, first run `git config user.email dinhtungdu@gmail.com`.
- There is also a private copy, `ampcode.com/@000/blood-roam`, with the same files and other commit IDs. **Never push its history to GitHub.** If you did work there, `blood run tools.github_copy.main -- FROM TO` makes a copy that can be pushed.
