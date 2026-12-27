"""Two pages and an agent write in one document at the same time, for test/documents.sh. While they do, the plugin and the server are killed.

documents.py CHROME PORT URL TOKEN CHAT DOCUMENT WORK
"""
import json, os, random, signal, subprocess, sys, tempfile, time, urllib.request
from chrome import Browser

chrome, port, url, token, chat, plan, work = sys.argv[1:8]
shots = os.environ.get("SHOTS")
FIELD = "document.querySelector('.doc-field')"


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def ask(method, body, at="roam"):
    asked = urllib.request.Request(f"{url}/api/ask/{method}", data=json.dumps(body).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1", "X-Roam-At": at, "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(asked))


def text():
    return ask("documents/read", {"thing": plan})["text"]


def say(words):
    asked = urllib.request.Request(f"{url}/api/sessions/{chat}/say", data=json.dumps({"text": words}).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1"})
    urllib.request.urlopen(asked).read()


def rests():
    end = time.time() + 60
    while os.path.exists(f"{work}/data/sessions/{chat}/1/working"):
        want(time.time() < end, "the agent ends")
        time.sleep(0.1)


def shot(page, name):
    if not shots:
        return
    import base64
    os.makedirs(shots, exist_ok=True)
    time.sleep(0.5)
    with open(f"{shots}/{name}.png", "wb") as f:
        f.write(base64.b64decode(page.send("Page.captureScreenshot", format="png")["data"]))


def looks(page, name):
    """At both sizes, light and dark, and nothing scrolls sideways."""
    for wide, high in ((1280, 800), (390, 844)):
        page.screen(wide, high)
        page.until(f"innerWidth === {wide}", "the size")
        side = page.run("document.documentElement.scrollWidth > innerWidth || [...document.querySelectorAll('.thing')].some((e) => e.scrollWidth > e.clientWidth)")
        want(not side, f"{name} doesn't scroll sideways at {wide}")
        if shots:
            for mode in ("light", "dark"):
                page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": mode}])
                shot(page, f"{name}-{wide}-{mode}")
            page.send("Emulation.setEmulatedMedia", features=[])


def pids(pattern):
    return [int(p) for p in subprocess.run(["pgrep", "-f", pattern], capture_output=True, text=True).stdout.split()]


def plugin():
    end = time.time() + 30
    while True:
        # Its socket is in its arguments, and only there.
        found = pids(f"{work}/data/run/documents.sock") or pids(f"{os.path.realpath(work)}/data/run/documents.sock")
        if found:
            return found[0]
        want(time.time() < end, "the plugin runs")
        time.sleep(0.05)


def type_at(page, before, words):
    """Puts the cursor right before some words, and types."""
    ok = page.run(f"(() => {{ const f = {FIELD}; f.focus(); const at = f.value.indexOf({json.dumps(before)}); f.setSelectionRange(at, at); return at >= 0 }})()")
    want(ok, f"{before} is in the field", page.run(f"{FIELD}.value"))
    page.write(words)


def type_somewhere(page, words):
    """At the start of any word, so that no word is written in the middle of another one."""
    page.run(f"(() => {{ const f = {FIELD}; f.focus(); const all = [0]; for (let i = 1; i <= f.value.length; i++) if (/\\s/.test(f.value[i - 1])) all.push(i); const at = all[Math.floor({random.random()} * all.length)]; f.setSelectionRange(at, at) }})()")
    page.write(words)


def same(*pages):
    """Every page and the server have one text."""
    end = time.time() + 40
    while True:
        now = text()
        fields = [p.run(f"{FIELD}?.value") for p in pages]
        if all(f == now for f in fields) and not any(p.run("!!document.querySelector('.doc-state')") for p in pages):
            return now
        want(time.time() < end, "all have the same text", (now, fields))
        time.sleep(0.1)


one = Browser(chrome, port, tempfile.mkdtemp(prefix="roam-browser"))
try:
    two = one.tab()
    for page, (wide, high) in ((one, (1280, 800)), (two, (390, 844))):
        page.screen(wide, high)
        page.send("Page.navigate", url=f"{url}/?token={token}")
        page.until("!!document.querySelector('main a, main button')", "the page after signing in")

    # What the agent shows opens next to the chat on a desk, once, and on a phone it is a line to press.
    for page in (one, two):
        page.run(f"location.hash = '{chat}'")
        page.until("!!document.querySelector('.doc-link')", "the line of what was shown before")
    say('RUN {"name":"documents__show","input":{"thing":"' + plan + '"}}')
    one.until(f"location.hash === '#{chat}/t/{plan}' && !!document.querySelector('.side .doc-text h1')", "the document next to the chat")
    want(two.run("location.hash") == f"#{chat}", "a phone stays in the chat")
    rests()
    two.run("[...document.querySelectorAll('.doc-link')].at(-1).click()")
    two.until("!!document.querySelector('.doc-text h1')", "the document on the phone")
    looks(one, "read")
    one.screen(1280, 800)
    one.until("innerWidth === 1280", "a desk again")

    # Writing: each sees the other's words, and their own cursor stays at its word.
    for page in (one, two):
        page.run("[...document.querySelectorAll('.doc-bar button')].find((b) => b.textContent === 'Edit').click()")
        page.until(f"!!{FIELD} && document.activeElement === {FIELD}", "the field, with the cursor in it")
    before = text()
    type_at(one, "oat milk", "wrong ")
    two.until(f"{FIELD}.value.includes('wrong oat')", "a word on the other page")
    one.run("document.execCommand('undo')")
    want(same(one, two) == before, "the browser's own undo takes it back everywhere", text())
    type_at(one, "oat milk", "good ")
    two.until(f"{FIELD}.value.includes('buy good oat milk')", "the other page sees it")
    two.run(f"(() => {{ const f = {FIELD}; const at = f.value.indexOf('home'); f.setSelectionRange(at, at + 4) }})()")
    type_at(one, "# The plan", "Top é🙂\n\n")
    two.until(f"{FIELD}.value.startsWith('Top é🙂')", "and what comes in over it")
    want(two.run(f"(() => {{ const f = {FIELD}; return f.value.slice(f.selectionStart, f.selectionEnd) }})()") == "home", "what was selected there stays selected")

    # Two changes that come at once, on both sides of the cursor, leave it at its word.
    two.run(f"(() => {{ const f = {FIELD}; const at = f.value.indexOf('call Kim'); f.setSelectionRange(at, at) }})()")
    ask("documents/edit", {"thing": plan, "edits": [{"old": "# The plan", "new": "# This is the plan"}, {"old": "home", "new": "all the way home"}]})
    two.until(f"{FIELD}.value.includes('all the way home')", "both changes")
    want(two.run(f"(() => {{ const f = {FIELD}; return f.value.slice(f.selectionStart, f.selectionStart + 8) }})()") == "call Kim", "the cursor between two changes")
    ask("documents/edit", {"thing": plan, "edits": [{"old": "# This is the plan", "new": "# The plan"}, {"old": "all the way home", "new": "home"}]})
    two.until(f"{FIELD}.value.includes('- walk home')", "and back")

    # A letter that takes several keys isn't broken off by what comes in, and nothing of either is lost.
    two.run(f"(() => {{ const f = {FIELD}; const at = f.value.indexOf('home'); f.setSelectionRange(at, at) }})()")
    two.send("Input.imeSetComposition", text="に", selectionStart=1, selectionEnd=1)
    type_at(one, "# The plan", "Meanwhile\n\n")
    time.sleep(0.6)
    want(not two.run(f"{FIELD}.value.includes('Meanwhile')"), "the field waits")
    two.send("Input.imeSetComposition", text="にほ", selectionStart=2, selectionEnd=2)
    time.sleep(0.3)
    two.write("日本 ")
    got = same(one, two)
    want("walk 日本 home" in got and "Meanwhile" in got, "both are there", got)

    # All at once, with crashes: every word that anyone wrote is there exactly once.
    random.seed(int(os.environ.get("SEED", "5")))
    marks = []
    lines = []
    for n in range(12):
        lines.append('RUN {"name":"documents__edit","input":' + json.dumps({"thing": plan, "edits": [{"old": "home", "new": f"home agent{n}."}]}) + "}")
    say("\nTHEN\n".join(lines))
    server = None
    for n in range(90):
        for page, name in ((one, "a"), (two, "b")):
            mark = f"{name}{n}."
            type_somewhere(page, f"{mark} ")
            marks.append(mark)
        if n in (15, 40):
            os.kill(plugin(), signal.SIGKILL)
        if n == 60:
            with open(f"{work}/server.pid") as f:
                os.kill(int(f.read()), signal.SIGKILL)
            server = subprocess.Popen(["bin/server", url.split(":")[-1]], stderr=subprocess.DEVNULL)
            with open(f"{work}/server.pid", "w") as f:
                f.write(str(server.pid))
        time.sleep(random.random() * 0.12)
    rests()
    got = same(one, two)
    # While the plugin is down the agent's tool isn't there, and it is told so. What it was told is done has to be done.
    log = urllib.request.Request(f"{url}/api/sessions/{chat}/log/0", headers={"Cookie": f"roam={token}"})
    events = [json.loads(l) for l in urllib.request.urlopen(log).read().decode().splitlines()]
    calls = [json.dumps(b) for e in events if e["kind"] == "assistant" for b in e["blocks"] if b["kind"] == "call" and "home agent" in b["input"]]
    ends = [e for e in events if e["kind"] == "result" and any(f'"id": "{e["call_id"]}"' in c for c in calls)]
    want(len(calls) == 12 and len(ends) == 12, "each step of the agent ended", (len(calls), len(ends)))
    agents = [(f"agent{n}.", not e["failed"]) for n, e in enumerate(ends)]
    want(sum(ok for _, ok in agents) > 4, "the agent wrote too", agents)
    marks += [m for m, ok in agents if ok]
    want(not [m for m, ok in agents if got.split().count(m) > 1], "no edit of the agent came twice", got)
    wrong = [m for m in marks if got.split().count(m) != 1]
    want(not wrong, "every word is there once", (wrong, got))

    # What the server didn't get yet outlives a reload of the page.
    held = plugin()
    os.kill(held, signal.SIGSTOP)
    type_at(two, "Meanwhile", "unsaved ")
    two.until("getComputedStyle(document.querySelector('.doc-state')).visibility === 'visible'", "it says that it isn't saved")
    shot(two, "not-saved-390")
    two.send("Page.reload")
    time.sleep(1)
    os.kill(held, signal.SIGCONT)
    two.until(f"{FIELD}?.value.includes('unsaved Meanwhile')", "it is there after a reload")
    got = same(one, two)
    want(got.count("unsaved Meanwhile") == 1, "and saved once", got)
    looks(one, "write")

    # Reading again, a comment on words, an answer from the agent, and off to it.
    ask("documents/edit", {"thing": plan, "edits": [{"old": got, "new": "# The plan\n\nWe **move** to the new shop on Friday. Everybody brings a box, and Kim has the keys.\n\n- buy oat milk\n- call Kim\n- walk home\n\n| What | Who |\n| --- | --- |\n| Boxes | everybody |\n| Keys | Kim |\n"}]})
    for page in (one, two):
        page.run("[...document.querySelectorAll('.doc-bar button')].find((b) => b.textContent === 'Done').click()")
        page.until("!!document.querySelector('.doc-text table')", "the text to read")
    one.screen(1280, 800)
    pick = "(() => { const p = document.querySelector('.doc-text p'); const at = [...p.childNodes].find((n) => n.data?.includes('Everybody')); const from = at.data.indexOf('Kim has'); const r = document.createRange(); r.setStart(at, from); r.setEnd(at, from + 16); getSelection().removeAllRanges(); getSelection().addRange(r) })()"
    one.run(pick)
    one.until("!!document.querySelector('.doc-pick button')", "a button for the words")
    looks(one, "picked")
    one.screen(1280, 800)
    one.run("document.querySelector('.doc-pick button').click()")
    one.until("document.querySelector('dialog[open] textarea') !== null", "a form for the comment")
    want(one.run("document.querySelector('dialog[open] blockquote').textContent") == "“Kim has the keys”", "with the words", one.run("document.querySelector('dialog[open] blockquote').textContent"))
    one.run("document.querySelector('dialog[open] textarea').focus()")
    one.write("Since when? I thought that Ana has them.")
    looks(one, "comment")
    one.screen(1280, 800)
    one.run("document.querySelector('dialog[open] form').requestSubmit()")
    for page in (one, two):
        page.until("document.querySelector('.doc-text mark')?.textContent === 'Kim has the keys'", "the words are marked on both pages")
    comment = ask("documents/read", {"thing": plan})["comments"][0]["id"]
    looks(one, "commented")
    two.run("document.querySelector('.doc-send button').click()")
    say_reply = 'RUN {"name":"documents__reply","input":' + json.dumps({"thing": plan, "comment": comment, "text": "Since Monday. Ana gave them to Kim."}) + "}"
    two.until("!document.querySelector('.doc-send')", "it was sent")
    one.until("[...document.querySelectorAll('.doc-sent')].at(-1)?.textContent.includes('Since when?')", "the chat shows what was sent")
    looks(one, "sent")
    one.screen(1280, 800)
    rests()
    say(say_reply)
    two.until("document.querySelector('.doc-comments .name')?.textContent === 'Since Monday. Ana gave them to Kim.'", "the agent's answer")
    rests()
    two.run("document.querySelector('.doc-text mark').click()")
    two.until("document.querySelectorAll('dialog[open] .doc-words li').length === 2", "a press on the words opens it")
    looks(two, "answered")
    two.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Resolve').click()")
    two.until("!document.querySelector('dialog[open]') && !document.querySelector('.doc-text mark') && document.querySelector('.doc-comments summary')?.textContent === '2 resolved'", "and it can be closed")

    # Earlier texts.
    one.screen(1280, 800)
    one.run("document.querySelector('.doc-bar [aria-label=\"Earlier texts\"]').click()")
    one.until("document.querySelectorAll('dialog[open] .list button').length > 1", "a list of them")
    looks(one, "history")
    one.run("document.querySelector('dialog[open] .list button').click()")
    one.until("document.querySelector('dialog[open] .doc-old')?.textContent.includes('Meanwhile')", "the newest one")
    looks(one, "earlier")
    one.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Bring this back').click()")
    two.until("!document.querySelector('.doc-text table') && document.querySelector('.doc-text').textContent.includes('Meanwhile')", "it is back, on the other page too")

    # Home, and New….
    one.screen(1280, 800)
    one.run("location.hash = ''")
    one.until("[...document.querySelectorAll('.going .name')].some((n) => n.textContent === 'Plan')", "Home lists it")
    looks(one, "home")
    one.screen(1280, 800)
    one.run("location.hash = '-/place'")
    one.until("[...document.querySelectorAll('.holds .row button')].some((b) => b.textContent.includes('New'))", "the settings of all of Roam")
    one.run("[...document.querySelectorAll('.holds .row button')].find((b) => b.textContent.includes('New')).click()")
    one.until("[...document.querySelectorAll('dialog[open] button')].some((b) => b.textContent === 'Document')", "a document can be made")
    one.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Document').click()")
    one.until("!!document.querySelector('dialog[open] input[name=name]')", "its name")
    one.run("(() => { const i = document.querySelector('dialog[open] input[name=name]'); i.value = 'Notes'; i.form.requestSubmit() })()")
    one.until("document.querySelector('.thing h1')?.textContent === 'Notes' && document.querySelector('.doc .note')?.textContent === 'Nothing is written yet.'", "the new one opens")
    looks(one, "empty")
    for page in (one, two):
        want(not page.errors, "no errors on the page", page.errors)
finally:
    one.program.kill()
    one.program.wait()
