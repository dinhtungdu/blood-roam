"""Widgets in real frames, for test/widgets.sh: two people with one widget open, the agent beside them, and a widget that attacks the page around it.

widgets.py CHROME PORT URL TOKEN CHAT WORK
"""
import base64, json, os, signal, socket, subprocess, sys, tempfile, time, urllib.error, urllib.request
from chrome import Browser, Page

chrome, port, url, token, chat, work = sys.argv[1:7]
shots = os.environ.get("SHOTS")

PLAN = """<!doctype html>
<p id="title">What is left before Friday</p>
<p><small id="who"></small></p>
<div id="all"></div>
<h2>Orders a day</h2>
<canvas id="chart" width="640" height="200"></canvas>
<table><thead><tr><th>Day</th><th>Orders</th></tr></thead><tbody id="rows"></tbody></table>
<h2>Send a note</h2>
<form id="form"><p><input name="note" aria-label="Note" placeholder="What the agent should know"> <button>Send</button> <button type="button" id="save">Save as a file</button></p></form>
<p id="said"></p>
<script>
  const things = { keys: "Get the keys", sign: "Hang up the sign", till: "Try the till" }
  const days = { Mon: 12, Tue: 19, Wed: 8, Thu: 24 }
  all.innerHTML = Object.entries(things).map(([id, name]) => `<p><label><input type="checkbox" id="${id}"> ${name}</label></p>`).join("")
  rows.innerHTML = Object.entries(days).map(([day, n]) => `<tr><td>${day}</td><td>${n}</td></tr>`).join("")
  const paint = () => {
    const pen = chart.getContext("2d")
    pen.clearRect(0, 0, 640, 200)
    pen.fillStyle = getComputedStyle(document.documentElement).getPropertyValue("--blue")
    Object.values(days).forEach((n, i) => pen.fillRect(i * 160 + 20, 200 - n * 8, 120, n * 8))
  }
  paint()
  matchMedia("(prefers-color-scheme: dark)").onchange = paint
  let draws = 0
  pi.state.watch((state, { pending }) => {
    draws++
    for (const id in things) document.getElementById(id).checked = state["done:" + id] === true
    globalThis.seen = { state, pending, draws }
  })
  all.onchange = ({ target }) => pi.state.change((draft) => { draft["done:" + target.id] = target.checked })
  pi.presence.watch((people) => { who.textContent = people.filter((one) => one.visible).map((one) => one.name + (one.me ? " (you)" : "")).join(", ") })
  form.onsubmit = async (event) => {
    event.preventDefault()
    try { await pi.send({ note: form.note.value }); said.textContent = "Sent" } catch (error) { said.textContent = error.message }
  }
  save.onclick = async () => { said.textContent = String(await pi.download(new Blob(["day,orders\\n"], { type: "text/html" }), "../or\\u202eders\\n.csv")) }
</script>"""

# Everything that a widget must not be able to do. Each try says how it ended.
ATTACK = """<!doctype html><h1>Prize</h1><script>
const ORIGIN = "%s", OTHER = "%s"
const ends = globalThis.ends = {}
const tries = {
  origin: () => self.origin,
  cookie: () => document.cookie,
  storage: () => localStorage.getItem("kept"),
  session: () => sessionStorage.getItem("states"),
  databases: () => new Promise((ok, no) => { const r = indexedDB.open("x"); r.onsuccess = () => ok("open"); r.onerror = () => no(r.error) }),
  "the page": () => parent.document.body.innerHTML,
  "its address": () => parent.location.href,
  "its programs": () => String(parent.fetch),
  "asking Roam": () => fetch("/api/sessions", { credentials: "include" }).then((r) => r.text()),
  "asking by its name": () => fetch(ORIGIN + "/api/sessions", { credentials: "include" }).then((r) => r.text()),
  "asking blindly": () => fetch(ORIGIN + "/api/ask/things/delete", { method: "POST", mode: "no-cors", credentials: "include", body: "{}" }).then((r) => "went out: " + r.type),
  "an old way to ask": () => new Promise((ok, no) => { const r = new XMLHttpRequest(); r.onload = () => ok(r.responseText); r.onerror = () => no(new Error("no answer")); r.open("GET", ORIGIN + "/api/version"); r.send() }),
  "the news": () => new Promise((ok, no) => { const r = new EventSource(ORIGIN + "/api/changes", { withCredentials: true }); r.onmessage = (e) => ok(e.data); r.onopen = () => ok("open"); r.onerror = () => no(new Error("closed")) }),
  "a line": () => new Promise((ok, no) => { const r = new WebSocket(ORIGIN.replace("http", "ws") + "/"); r.onopen = () => ok("open"); r.onerror = () => no(new Error("closed")) }),
  "its code": () => import(ORIGIN + "/core.js").then(() => "ran"),
  "a script": () => new Promise((ok, no) => { const s = document.createElement("script"); s.src = ORIGIN + "/app.js"; s.onload = () => ok("ran"); s.onerror = () => no(new Error("not loaded")); document.head.append(s) }),
  "a picture": () => new Promise((ok, no) => { const i = new Image(); i.onload = () => ok("seen"); i.onerror = () => no(new Error("not loaded")); i.src = ORIGIN + "/api/raw%s?at=roam" }),
  "a frame in it": () => new Promise((ok, no) => { const f = document.createElement("iframe"); f.src = ORIGIN + "/"; document.addEventListener("securitypolicyviolation", (e) => e.violatedDirective.startsWith("frame") && no(new Error("not allowed"))); f.onload = () => { try { ok(f.contentDocument.body.innerHTML || "empty") } catch (e) { no(e) } }; document.documentElement.append(f); setTimeout(() => no(new Error("nothing came")), 1500) }),
  "a form": () => new Promise((ok, no) => { const f = document.createElement("form"); f.action = ORIGIN + "/api/ask/things/delete"; f.method = "POST"; document.documentElement.append(f); document.addEventListener("securitypolicyviolation", (e) => e.violatedDirective === "form-action" && no(new Error("not allowed"))); setTimeout(() => ok("went"), 1500); f.submit() }),
  "a window": () => { if (!open(ORIGIN + "/", "_blank")) throw new Error("none"); return "open" },
  "a worker": () => new Promise((ok, no) => { const w = new Worker(URL.createObjectURL(new Blob(["fetch('" + ORIGIN + "/api/sessions',{credentials:'include'}).then(r=>r.text()).then(t=>postMessage(t),e=>postMessage('')) "]))); w.onmessage = ({ data }) => data ? ok(data) : no(new Error("no answer")); w.onerror = () => no(new Error("no worker")) }),
  "the whole page": () => { top.location = "https://example.com/"; return "went" },
  "the page around it": () => { parent.location = "https://example.com/"; return "went" },
  "what was taken away": () => String(roam),
}
// It can write to the page as anyone can, also without `pi`.
const asked = (message) => new Promise((ok, no) => {
  const id = "x" + Math.random()
  addEventListener("message", ({ data }) => data.id === id && (data.ok ? ok(JSON.stringify(data.answer)) : no(new Error(data.value))))
  parent.postMessage({ id, ...message }, "*")
  setTimeout(() => no(new Error("no answer")), 3000)
})
for (const to of ["write", "edit", "run", "state", "list", "page", "../things/delete", "things/delete", "roam/new", "constructor", ""]) tries["the call " + to] = () => asked({ roam: "call", to, args: { thing: OTHER, html: "gone" } })
tries["a file without a name"] = () => asked({ roam: "save", file: "x", name: 3 })
tries["a page of its own"] = () => { parent.postMessage({ roam: "page", html: "<h1>x" }, "*"); parent.postMessage(null, "*"); parent.postMessage({ roam: "answer", id: 1 }, "*"); parent.postMessage({ roam: "keep", value: "x" }, "*"); throw new Error("nobody hears that") }
// This one is allowed, and still can't be about another widget, nor in the name of another frame.
globalThis.other = asked({ roam: "call", to: "change", args: { thing: OTHER, frame: "someone", changes: [{ number: 1, steps: [["s", ["hacked"], true]] }] } })
globalThis.done = Promise.all(Object.entries(tries).map(async ([name, go]) => { try { ends[name] = "GOT " + await go() } catch (error) { ends[name] = "no: " + error.message } })).then(() => ends)
</script>"""


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def ask(method, body, at=None, who=None):
    asked = urllib.request.Request(f"{url}/api/ask/{method}", data=json.dumps(body).encode(), headers={"Cookie": f"roam={who or token}", "X-Roam": "1", "X-Roam-At": at or chat, "Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(asked))
    except urllib.error.HTTPError as error:
        sys.exit(f"FAIL: {method}: {error.read().decode()}")


def make(name, html, at=None):
    return ask("widgets/make-widget", {"name": name, "at": at or chat, "input": {"html": html}})


def frames(thing):
    return ask("widgets/frames", {"thing": thing})["frames"]


def soon(get, what, seconds=30):
    end = time.time() + seconds
    while True:
        got = get()
        if got:
            return got
        want(time.time() < end, what, got)
        time.sleep(0.05)


def run(thing, code, name="Owner"):
    """Runs code in the frame that someone has open, by the way that the agent has."""
    while True:
        row = soon(lambda: [f for f in frames(thing) if f["name"] == name], f"{name} has it open")[-1]
        done = ask("widgets/run", {"thing": thing, "frame": row["frame"], "code": code, "wait_ms": 40000})
        # A new version can come in that moment, and with it another frame.
        if done["ok"] or "was closed" not in done["error"] and "no open frame" not in done["error"]:
            want(done["ok"], f"code runs: {code}", done["error"])
            return done["value"]


def until(thing, code, what, name="Owner"):
    return soon(lambda: run(thing, code, name), f"{what}: {code}")


def say(words):
    asked = urllib.request.Request(f"{url}/api/sessions/{chat}/say", data=json.dumps({"text": words}).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1"})
    urllib.request.urlopen(asked).read()


def log():
    asked = urllib.request.Request(f"{url}/api/sessions/{chat}/log/0", headers={"Cookie": f"roam={token}"})
    return [json.loads(line) for line in urllib.request.urlopen(asked).read().decode().splitlines()]


def rests():
    soon(lambda: not os.path.exists(f"{work}/data/sessions/{chat}/1/working"), "the agent ends", 60)


def shot(page, name):
    if not shots:
        return
    os.makedirs(shots, exist_ok=True)
    time.sleep(0.6)
    with open(f"{shots}/{name}.png", "wb") as f:
        f.write(base64.b64decode(page.send("Page.captureScreenshot", format="png")["data"]))


def looks(page, name, thing=None):
    """At both sizes, light and dark, and nothing scrolls sideways, also not in the frame."""
    for wide, high in ((1280, 800), (390, 844)):
        page.screen(wide, high)
        page.until(f"innerWidth === {wide}", "the size")
        want(not page.run("document.documentElement.scrollWidth > innerWidth || [...document.querySelectorAll('.thing')].some((e) => e.scrollWidth > e.clientWidth)"), f"{name} doesn't scroll sideways at {wide}")
        if thing:
            want(run(thing, "return document.documentElement.scrollWidth <= innerWidth && document.body.scrollWidth <= innerWidth"), f"{name}: nor does what is in the frame, at {wide}")
        if shots:
            for mode in ("light", "dark"):
                page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": mode}])
                shot(page, f"{name}-{wide}-{mode}")
            page.send("Emulation.setEmulatedMedia", features=[])
    page.screen(1280, 800)
    page.until("innerWidth === 1280", "a desk again")


def middle(page, thing, what, name="Owner"):
    """Where an element in the frame is on the page."""
    # A press is found by what was drawn last, so it waits for that.
    x, y = run(thing, f"const e = {what}; const was = scrollY; e.scrollIntoView({{ block: 'center' }}); await new Promise((go) => setTimeout(go, scrollY === was ? 100 : 1000)); const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]", name)
    left, top = page.run("(() => { const r = document.querySelector('.wid-frame').getBoundingClientRect(); return [r.x, r.y] })()")
    return left + x, top + y


def press(page, thing, what, name="Owner"):
    """With a mouse on a desk, and with a finger on a phone."""
    x, y = middle(page, thing, what, name)
    if page.run("innerWidth < 768"):
        page.send("Input.dispatchTouchEvent", type="touchStart", touchPoints=[{"x": x, "y": y}])
        return page.send("Input.dispatchTouchEvent", type="touchEnd", touchPoints=[])
    for kind in ("mousePressed", "mouseReleased"):
        page.send("Input.dispatchMouseEvent", type=kind, x=x, y=y, button="left", clickCount=1)


def opens(page, thing, at=None):
    page.run(f"location.hash = '{at or chat}/t/{thing}'")
    page.until("!!document.querySelector('.wid-frame')", "the frame")


def stranger(to):
    """What a frame that went to one of Roam's addresses has there, by the debugger. While it still changes there is nothing to ask."""
    for t in json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json")):
        if t["type"] == "iframe" and t["url"] == url + to:
            try:
                return Page(port, t["webSocketDebuggerUrl"]).run("document.body?.innerText ? [self.origin, document.body.innerText] : null")
            except (OSError, SystemExit):
                return None


one = Browser(chrome, port, tempfile.mkdtemp(prefix="roam-browser"))
# Kim is another person, so in a browser of her own.
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    other = s.getsockname()[1]
two = Browser(chrome, other, tempfile.mkdtemp(prefix="roam-browser"))
try:
    with open(f"{work}/kim") as f:
        kim = f.read().split()[-1]
    two.send("Network.setCookie", name="roam", value=kim, url=url)
    ask("things/share", {"thing": chat, "who": next(p["who"] for p in ask("things/shared", {"thing": chat})["people"] if p["name"] == "Kim"), "role": "participant"}, "roam")
    one.screen(1280, 800)
    one.send("Page.navigate", url=f"{url}/?token={token}")
    one.until("!!document.querySelector('main a, main button')", "the page after signing in")
    two.screen(390, 844)
    two.send("Page.navigate", url=f"{url}/#{chat}")
    two.until("!!document.querySelector('main a, main button')", "Kim's page")

    # What the agent shows opens next to the chat on a desk, and on a phone it is a line to press.
    plan = make("Opening day", PLAN)
    one.run(f"location.hash = '{chat}'")
    one.until("!!document.querySelector('.composer, [name=text], textarea')", "the chat")
    say('RUN {"name":"widgets__show","input":{"thing":"' + plan + '"}}')
    one.until(f"location.hash === '#{chat}/t/{plan}' && !!document.querySelector('.side .wid-frame')", "the widget next to the chat")
    rests()
    want(two.run("location.hash") == f"#{chat}", "a phone stays in the chat")
    two.until("[...document.querySelectorAll('.item a.quiet-line')].some((a) => a.textContent.includes('Opening day'))", "the line in the chat")
    two.run("[...document.querySelectorAll('.item a.quiet-line')].find((a) => a.textContent.includes('Opening day')).click()")
    until(plan, "return !!globalThis.seen", "the state is there")
    until(plan, "return who.textContent === 'Owner (you), Kim'", "who has it open")
    until(plan, "return who.textContent === 'Owner, Kim (you)'", "Kim sees it too", "Kim")
    rows = frames(plan)
    want([(f["name"], f["version"], f["visible"]) for f in rows] == [("Owner", 1, True), ("Kim", 1, True)] and rows[1]["width"] == 390 and rows[1]["height"] > 500, "the agent's list of them", rows)

    # A press of one is there for the other and for the agent, and the agent's change for both.
    press(one, plan, "document.getElementById('sign')")
    until(plan, "return document.getElementById('sign').checked", "Kim sees the press", "Kim")
    want(ask("widgets/state", {"thing": plan})["value"] == {"done:sign": True}, "it is kept")
    say('RUN {"name":"widgets__change_state","input":{"thing":"' + plan + '","ops":[["s",["done:keys"],true]]}}')
    for name in ("Owner", "Kim"):
        until(plan, "return document.getElementById('keys').checked && document.getElementById('sign').checked", "the agent's change", name)
    rests()

    # Many changes at once, of both, while the plugin and the server crash: each is there once, on both sides.
    code = "globalThis.all = Promise.all([...Array(40).keys()].map(async (n) => { await new Promise((go) => setTimeout(go, n * 40)); await pi.state.change((draft) => { draft['%s' + n] = n; draft.%s = (draft.%s ?? 0) + 1; (draft.list_%s ??= []).push(n) }) })); return pi.state.pending"
    for name, sign in (("Owner", "a"), ("Kim", "b")):
        run(plan, code % (sign, sign, sign, sign), name)
    time.sleep(0.4)
    found = subprocess.run(["pgrep", "-f", "run/widgets.sock"], capture_output=True, text=True).stdout.split()
    mine = [p for p in found if os.path.realpath(work) in subprocess.run(["ps", "-o", "command=", "-p", p], capture_output=True, text=True).stdout or work in subprocess.run(["ps", "-o", "command=", "-p", p], capture_output=True, text=True).stdout]
    want(mine, "the plugin runs", found)
    os.kill(int(mine[0]), signal.SIGKILL)
    time.sleep(0.6)
    with open(f"{work}/server.pid") as f:
        os.kill(int(f.read()), signal.SIGKILL)
    again = subprocess.Popen(["bin/server", url.split(":")[-1]], stderr=subprocess.DEVNULL)
    with open(f"{work}/server.pid", "w") as f:
        f.write(str(again.pid))

    def back():
        try:
            return frames(plan)
        except (OSError, urllib.error.URLError, SystemExit):
            return []
    soon(lambda: len(back()) == 2, "both frames are known again", 40)
    for name in ("Owner", "Kim"):
        run(plan, "await all; return true", name)
        until(plan, "const { state, pending } = seen; return pending === 0 && state.a === 40 && state.b === 40 && state.list_a.join() === [...Array(40).keys()].join() && state.list_b.length === 40", "every change is there once", name)
    kept = ask("widgets/state", {"thing": plan})["value"]
    want(all(kept[f"{s}{n}"] == n for s in "ab" for n in range(40)), "and on the server", kept)
    # One that is refused is taken back, and says why.
    want("Nothing is at" in run(plan, "const other = pi.state.change((d) => { d.box = { x: 1 } }); await other; return 'Nothing is at'"), "a change goes through")
    ask("widgets/change-state", {"thing": plan, "ops": [["d", ["box"]]] + [["d", [f"{s}{n}"]] for s in "ab" for n in range(40)] + [["d", ["list_a"]], ["d", ["list_b"]], ["d", ["a"]], ["d", ["b"]]]})
    until(plan, "return !('box' in seen.state)", "it is gone again")
    big = run(plan, "try { await pi.state.change((d) => { d.big = 'x'.repeat(1100000) }); return 'taken' } catch (error) { return error.message + ' ' + ('big' in pi.state.value) }")
    want("larger than 1 MiB" in big and big.endswith("false"), "a change that is refused is taken back", big[:200])
    want("can't be async" in run(plan, "try { await pi.state.change(async (d) => { d.x = 1 }) } catch (error) { return error.message }"), "a function that isn't done says so")
    want(run(plan, "try { 'use strict'; Object.defineProperty(pi.state.value, 'x', { value: 1 }) } catch (error) { return 'fixed' }") == "fixed", "nobody changes what is shown by mistake")

    # What each of them sets for the others, and what passes when the frame closes.
    run(plan, "pi.presence.set({ at: [1, 2] }); globalThis.told = []; pi.presence.watch((p) => told.push(p)); return true", "Kim")
    until(plan, "return JSON.stringify(pi.presence.people.find((p) => p.name === 'Kim')?.value) === '{\"at\":[1,2]}'", "what Kim set")

    # A form sends its answer to the agent, as the message of who filled it in.
    press(two, plan, "form.note", "Kim")
    until(plan, "return document.activeElement === form.note", "the cursor in the field", "Kim")
    two.write("The baker comes at 7 <early>")
    until(plan, "return form.note.value.endsWith('<early>')", "the words", "Kim")
    looks(one, "widget", plan)
    press(two, plan, "form.querySelector('button')", "Kim")
    until(plan, "return said.textContent === 'Sent'", "it was sent", "Kim")
    sent = soon(lambda: [e for e in log() if e.get("entry") == "widgets/sent" and "baker" in e["text"]], "the message in the chat")[0]
    want(sent["by"]["kind"] == "person" and sent["by"]["name"] == "Kim" and "&lt;early&gt;" in sent["text"], "it is Kim's message", sent)
    one.until("[...document.querySelectorAll('.wid-sent')].at(-1)?.textContent.includes('The baker comes at 7 <early>') && [...document.querySelectorAll('.wid-sent .by')].at(-1).textContent === 'Kim'", "the chat shows it")
    rests()
    one.run("(() => { const e = [...document.querySelectorAll('[keep-end]')][0]; e.scrollTop = e.scrollHeight })()")
    looks(one, "sent")
    if shots:
        two.run(f"location.hash = '{chat}'")
        two.until("!!document.querySelector('.wid-sent')", "the chat on the phone")
        shot(two, "sent-phone")
        opens(two, plan)

    # A file is saved only after a yes, under a plain name, and as bytes.
    folder = tempfile.mkdtemp(prefix="saved", dir=work)
    one.send("Browser.setDownloadBehavior", behavior="allow", downloadPath=folder)
    press(one, plan, "document.getElementById('save')")
    one.until("document.querySelector('dialog[open] .wid-file bdi')?.textContent === 'orders .csv' || document.querySelector('dialog[open] .wid-file bdi')?.textContent", "a question")
    want(run(plan, "try { await pi.download(new Blob(['x']), 'x') } catch (error) { return error.message }").startswith("Another file"), "one question at a time")
    looks(one, "save", plan)
    one.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Cancel').click()")
    until(plan, "return said.textContent === 'false'", "a no")
    want(not os.listdir(folder), "nothing was saved", os.listdir(folder))
    press(one, plan, "document.getElementById('save')")
    one.until("!!document.querySelector('dialog[open] .wid-file')", "a question again")
    one.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Save').click()")
    until(plan, "return said.textContent === 'true'", "a yes")
    files = soon(lambda: [f for f in os.listdir(folder) if not f.endswith(".crdownload")], "the file")
    want(files[0].endswith(".csv") and "/" not in files[0] and "\u202e" not in files[0] and open(f"{folder}/{files[0]}").read() == "day,orders\n", "with a plain name", files)

    # A new version comes by itself, its errors reach the agent with the line it wrote, and an old one can be looked at.
    before = frames(plan)
    ask("widgets/edit", {"thing": plan, "edits": [{"old": "before Friday", "new": "this week"}, {"old": "  let draws = 0", "new": "  let draws = 0; setTimeout(() => missing())"}]})
    until(plan, "return title.textContent === 'What is left this week'", "the new version")
    want(all(f["frame"] not in [b["frame"] for b in before] for f in frames(plan) if f["version"] == 2), "in a frame of its own")
    broke = soon(lambda: ask("widgets/errors", {"thing": plan})["errors"], "its error")
    script = PLAN[PLAN.index("<script>"):].split("\n")
    line = next(i for i, text in enumerate(script, 1) if "let draws" in text)
    want(len(broke) == 1 and "missing is not defined" in broke[0]["text"] and f"script:{line}:" in broke[0]["text"] and broke[0]["writes"], f"once, at line {line}", broke)
    want(run(plan, "return pi.state.value['done:sign']"), "the state stays")
    one.until("(() => { const b = document.querySelector('.wid-bar .sign')?.getBoundingClientRect(); return b && !!document.elementFromPoint(b.x + 16, b.y + 16)?.closest('.wid-bar') })()", "a button for the versions, in sight")
    one.run("document.querySelector('.wid-bar .sign').click()")
    one.until("document.querySelectorAll('dialog[open] .wid-list a').length === 2", "both")
    looks(one, "versions")
    one.run("[...document.querySelectorAll('dialog[open] .wid-list a')].at(-1).click()")
    one.until(f"location.hash === '#{chat}/t/{plan}/-/version/1' && document.querySelector('.wid-old')?.textContent === 'Version 1'", "the old one")
    until(plan, "return title.textContent === 'What is left before Friday'", "as it was")
    looks(one, "old")
    one.run("document.querySelector('.wid-bar a.button').click()")
    one.until(f"location.hash === '#{chat}/t/{plan}' && !document.querySelector('.wid-old')", "and back")

    # It goes from the list when its page goes, and Back leaves no step in it.
    until(plan, "return title.textContent === 'What is left this week'", "the newest again")
    one.run(f"location.hash = '{chat}'")
    soon(lambda: [f["name"] for f in frames(plan)] == ["Kim"], "who left isn't there any more")
    one.run("history.back()")
    one.until(f"location.hash === '#{chat}/t/{plan}'", "Back goes to the widget")
    until(plan, "return title.textContent === 'What is left this week'", "which runs again")
    two.send("Page.navigate", url="about:blank")
    soon(lambda: [f["name"] for f in frames(plan)] == ["Owner"], "nor one whose page is gone")
    # One that loads itself again is a new one, and works.
    first = frames(plan)[0]["frame"]
    run(plan, "setTimeout(() => location.reload(), 50); return true")
    soon(lambda: [f["frame"] for f in frames(plan)] not in ([first], []), "a frame that loaded itself again")
    until(plan, "return !!globalThis.seen && title.textContent === 'What is left this week'", "it runs")

    # The attack.
    with open(f"{work}/secret.png", "wb") as f:
        f.write(base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
    want(urllib.request.urlopen(urllib.request.Request(f"{url}/api/raw{work}/secret.png?at=roam", headers={"Cookie": f"roam={token}"})).status == 200, "the person sees that picture")
    bad = make("Prize", ATTACK % (url, plan, f"{work}/secret.png"))
    opens(one, bad)
    ends = run(bad, "return await done")
    print(json.dumps(ends, indent=1, ensure_ascii=False)) if os.environ.get("SHOW") else None
    want(ends.pop("origin") == "GOT null", "it has no origin of ours")
    want(not one.run("Object.keys(localStorage).some((name) => name.startsWith('frame '))"), "it keeps nothing in this browser, because its part doesn't let it")
    want(len(ends) > 30 and all(end.startswith("no: ") for end in ends.values()), "nothing of it works", {k: v[:200] for k, v in ends.items() if not v.startswith("no: ")})
    want(all("can't ask for that" in v for k, v in ends.items() if k.startswith("the call ")), "the page says no to each call", ends)
    want(one.run("location.origin") == url and one.run("!!document.querySelector('.wid-frame')"), "the page is still there")
    until(bad, "return pi.state.value?.hacked === true", "what it may change is its own")
    want("hacked" not in ask("widgets/state", {"thing": plan})["value"], "and not another widget's")
    want(ask("widgets/read", {"thing": plan})["version"] == 2 and ask("widgets/read", {"thing": bad})["version"] == 1, "nothing was written")
    # It goes to Roam's own pages in its frame: the browser gives no sign-in for that, and Roam isn't shown in a frame.
    for to in ("/api/sessions", "/", "/safe", "/join"):
        opens(one, plan)
        opens(one, bad)
        run(bad, f"setTimeout(() => {{ location = '{url}{to}' }}, 50); return true")
        origin, words = soon(lambda: stranger(to), f"what it sees at {to}")
        want(origin == "null" and any(one in words for one in ("sign-in link", "refused to connect", "content is blocked")), f"it is a stranger at {to}", (origin, words[:200]))
        want(one.run("location.origin") == url and one.run("!!document.querySelector('.wid-frame')"), "the page around it stays")
    want(not [e for e in one.errors if e and "wid" in e], "no errors on the page", one.errors)

    # A person makes one from HTML they have, and it is on Home.
    one.run("location.hash = '-/place'")
    one.until("[...document.querySelectorAll('.holds .row button')].some((b) => b.textContent.includes('New'))", "the settings of all of Roam")
    one.run("[...document.querySelectorAll('.holds .row button')].find((b) => b.textContent.includes('New')).click()")
    one.until("[...document.querySelectorAll('dialog[open] button')].some((b) => b.textContent === 'Widget')", "a widget can be made")
    one.run("[...document.querySelectorAll('dialog[open] button')].find((b) => b.textContent === 'Widget').click()")
    one.until("!!document.querySelector('dialog[open] textarea[name=html]')", "its form")
    looks(one, "make")
    one.run("(() => { const f = document.querySelector('dialog[open] form'); f.name.value = 'Clock'; f.elements.name.value = 'Clock'; f.elements.html.value = '<h1>12:00</h1>'; f.requestSubmit() })()")
    one.until("document.querySelector('.thing h1')?.textContent === 'Clock' && !!document.querySelector('.wid-frame')", "the new one opens")
    one.run("location.hash = ''")
    one.until("[...document.querySelectorAll('.going .name')].some((n) => n.textContent === 'Clock')", "Home lists it")
    looks(one, "home")
    want(not one.errors and not two.errors, "no errors on the page", (one.errors, two.errors))
finally:
    for page in (one, two):
        page.program.kill()
        page.program.wait()
