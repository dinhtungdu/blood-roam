"""A board on two pages, for test/canvas.sh: the owner on a phone, Kim on a desk, and the agent between them. They draw at once, while the plugin and the server are
killed, and nothing may be lost. It says how long a stroke takes to its own page and to the other one.

canvas.py CHROME PORT URL TOKEN CHAT BOARD WORK KIM
"""
import base64, json, os, signal, socket, subprocess, sys, tempfile, time, urllib.request

from chrome import Browser
from frames import frame_of

chrome, port, url, token, chat, board, work, kim = sys.argv[1:9]
shots = os.environ.get("SHOTS")


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def soon(get, what, seconds=30):
    end = time.time() + seconds
    while True:
        got = get()
        if got:
            return got
        want(time.time() < end, what, got)
        time.sleep(0.05)


def ask(method, body, at=None):
    asked = urllib.request.Request(f"{url}/api/ask/{method}", data=json.dumps(body).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1", "X-Roam-At": at or chat})
    return json.load(urllib.request.urlopen(asked))


def say(words):
    asked = urllib.request.Request(f"{url}/api/sessions/{chat}/say", data=json.dumps({"text": words}).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1"})
    urllib.request.urlopen(asked).read()


def log():
    asked = urllib.request.Request(f"{url}/api/sessions/{chat}/log/0", headers={"Cookie": f"roam={token}"})
    return [json.loads(line) for line in urllib.request.urlopen(asked).read().decode().splitlines()]


def shot(page, name):
    if shots:
        os.makedirs(shots, exist_ok=True)
        time.sleep(0.6)
        with open(f"{shots}/{name}.png", "wb") as f:
            f.write(base64.b64decode(page.send("Page.captureScreenshot", format="png")["data"]))


class View:
    """A page with the board open, and the frame in it. Places are in pixels of the frame."""

    def __init__(self, page, browser_port):
        self.page, self.port = page, browser_port
        self.open()

    def open(self):
        self.page.run(f"location.hash = '{chat}/t/{board}'")
        self.page.until("!!document.querySelector('.cvs-frame')", "the board")
        self.frame = frame_of(self.port, self.page)
        self.left, self.top = self.page.run("(() => { const r = document.querySelector('.cvs-frame').getBoundingClientRect(); return [r.x, r.y] })()")
        self.phone = self.page.run("innerWidth < 768")

    def run(self, code):
        return self.frame.run(code)

    def until(self, code, what, seconds=30):
        return self.frame.until(code, what, seconds)

    def hand(self, kind, *places):
        """Fingers on a phone, and a mouse on a desk."""
        places = [(x + self.left, y + self.top) for x, y in places]
        if self.phone:
            self.page.send("Input.dispatchTouchEvent", type={"down": "touchStart", "move": "touchMove", "up": "touchEnd"}[kind], touchPoints=[] if kind == "up" else [{"x": x, "y": y, "id": i} for i, (x, y) in enumerate(places)])
        else:
            self.page.send("Input.dispatchMouseEvent", type={"down": "mousePressed", "move": "mouseMoved", "up": "mouseReleased"}[kind], x=places[0][0], y=places[0][1], button="left", buttons=1, clickCount=1)

    def stroke(self, *places):
        self.hand("down", places[0])
        for one in places[1:]:
            self.hand("move", one)
        self.hand("up", places[-1])

    def tap(self, x, y):
        self.hand("down", (x, y))
        self.hand("up", (x, y))

    def press(self, name):
        """A button by the start of its name."""
        what = f"[...document.querySelectorAll('button')].find((b) => (b.getAttribute('aria-label') ?? b.textContent).startsWith({json.dumps(name)}) && b.getClientRects().length && !b.disabled)"
        self.until(f"!!{what}", f"the button {name}")
        x, y = self.run(f"(() => {{ const r = {what}.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] }})()")
        self.tap(x, y)
        time.sleep(0.1)

    def ids(self):
        return self.run("board.items.map((it) => it.id)")

    def where(self, id):
        """Where the middle of an item is now."""
        return self.run(f"(() => {{ const it = board.items.find((one) => one.id === '{id}'), c = board.camera; return [(it.x + it.w / 2 - c.x) * c.zoom, (it.y + it.h / 2 - c.y) * c.zoom] }})()")


def stored():
    return [one["id"] for one in ask("canvas/read", {"thing": board})["items"]]


def same(what):
    """Both pages and the server have the same items, one over the other in the same order."""
    def all_same():
        try:
            now = stored()
        except urllib.error.HTTPError as no:
            # The plugin was killed and starts again after a second.
            if no.code == 503:
                return None
            raise
        return [now] if a.run("board.queue") == 0 and k.run("board.queue") == 0 and a.ids() == now and k.ids() == now else None
    try:
        return soon(all_same, what)[0]
    except SystemExit:
        sys.exit(f"FAIL ({what}): {stored()}\n{a.ids()} {a.run('board.queue')}\n{k.ids()} {k.run('board.queue')}")


def plugin():
    """The program of the plugin: the one that has its socket's name, and that this server started."""
    for line in subprocess.run(["ps", "-A", "-o", "pid=,command="], capture_output=True, text=True).stdout.splitlines():
        if "side/canvas" in line and os.path.realpath(work) in line.replace(work, os.path.realpath(work)):
            return int(line.split()[0])


def server_down():
    with open(f"{work}/server.pid") as f:
        os.kill(int(f.read()), signal.SIGKILL)


def server_up():
    again = subprocess.Popen(["bin/server", url.split(":")[-1]], stderr=subprocess.DEVNULL)
    with open(f"{work}/server.pid", "w") as f:
        f.write(str(again.pid))


one = Browser(chrome, port, tempfile.mkdtemp(prefix="roam-browser"))
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    other = s.getsockname()[1]
# Kim is another person, so in a browser of her own.
two = Browser(chrome, other, tempfile.mkdtemp(prefix="roam-browser"))
try:
    two.send("Network.setCookie", name="roam", value=kim, url=url)
    for page, wide, high in ((one, 390, 844), (two, 1280, 800)):
        page.screen(wide, high)
        page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": "light"}])
        page.send("Page.navigate", url=f"{url}/?token={token}" if page is one else f"{url}/#{chat}")
        page.until("!!document.querySelector('main a, main button')", "the page after signing in")
    a, k = View(one, port), View(two, other)
    before = same("both pages have what the agent drew")
    want(a.run("board.camera.zoom < 1"), "all of it is in sight at first", a.run("board.camera"))

    # A stroke is there under the finger, before anyone is asked, and Kim sees it while it is drawn.
    a.hand("down", (40, 480))
    for i in range(1, 30):
        a.hand("move", (40 + 6 * i, 480 + 3 * (i % 7)))
    k.until("board.others.some((one) => one.drafts.some((it) => it.kind === 'pencil' && it.points.length > 40))", "Kim sees a stroke that is still drawn")
    want(k.run("document.querySelector('.who').textContent") == "Owner", "and who draws it")
    a.hand("up", (220, 480))
    want(len(a.ids()) == len(before) + 1, "it stays when the finger goes")
    mine = same("Kim has it too")[-1]

    # How long it takes: from when the page hears of the finger until the stroke is drawn, and to Kim's page. A headless Chrome brings a finger to any page late, also to an
    # empty one, so that part can only be seen on a real phone.
    a.run("""(() => { globalThis.took = []; paper.addEventListener("pointermove", () => { const heard = performance.now(); requestAnimationFrame(() => took.push(performance.now() - heard)) }); paper.addEventListener("pointerup", () => (globalThis.lifted = Date.now())) })()""")
    k.run("""(() => { let n = board.items.length; const look = () => { if (board.items.length !== n) { n = board.items.length; globalThis.came = Date.now(); globalThis.counted = n } requestAnimationFrame(look) }; look() })()""")
    there = []
    for n in range(8):
        a.stroke(*[(60 + 5 * i, 420 + 4 * n + (i % 5)) for i in range(30)])
        same("a stroke comes to Kim")
        k.until("globalThis.counted === board.items.length", "a picture with it")
        there.append(k.run("came") - a.run("lifted"))
    took = sorted(a.run("took"))
    print(f"canvas: a move is drawn {took[len(took) // 2]:.1f} ms after the page hears of it, 95 of 100 within {took[len(took) * 95 // 100]:.1f} ms; a finished stroke is on the other page after {sorted(there)[4]} ms, at most {max(there)} ms")
    want(took[len(took) // 2] < 25, "a stroke is drawn at once", took)

    # Both draw at once, and the plugin is killed in the middle of it. Every stroke is there once, on both, in one order.
    before = same("before they draw together")
    for n in range(12):
        a.stroke((40 + 20 * n, 560), (50 + 20 * n, 600))
        k.stroke((60 + 25 * n, 500), (70 + 25 * n, 540), (60 + 25 * n, 550))
        if n == 5:
            os.kill(soon(plugin, "the plugin's program"), signal.SIGKILL)
    want(len(same("both have all of it")) == len(before) + 24, "no stroke is lost, and none is there twice", len(stored()) - len(before))

    # The server is gone while they go on. The phone's page is closed meanwhile, and has its strokes again when it is opened.
    before = stored()
    server_down()
    for n in range(4):
        a.stroke((40 + 20 * n, 200), (50 + 20 * n, 240))
        k.stroke((60 + 25 * n, 200), (70 + 25 * n, 240))
    want(len(a.ids()) == len(before) + 4 and a.run("board.queue") > 0, "one draws on without the server", a.ids())
    time.sleep(0.3)
    one.send("Page.navigate", url="about:blank")
    server_up()
    soon(lambda: not subprocess.run(["curl", "-so", "/dev/null", f"{url}/api/version"]).returncode, "the server is up again")
    one.send("Page.navigate", url=f"{url}/")
    one.until("!!document.querySelector('main a, main button')", "the page again")
    a.open()
    want(len(same("what was drawn without the server")) == len(before) + 8, "it all came in, once", len(stored()) - len(before))

    # Undo is about one's own steps, also after the page was opened anew. An eraser takes anyone's.
    last = stored()
    a.press("Undo")
    soon(lambda: len(stored()) < len(last), "undo takes a step back")
    left = same("undo is seen by both")
    want(set(last) - set(left) <= {i["id"] for i in ask("canvas/read", {"thing": board})["items"]} | set(last) and len(last) - len(left) <= 4, "it is one step")
    a.press("Redo")
    soon(lambda: stored() == last, "redo has it back where it was")
    k.page.send("Input.dispatchMouseEvent", type="mouseMoved", x=k.left + 5, y=k.top + 300)
    a.press("See all")
    a.press("Eraser")
    x, y = a.where("i1")
    a.run("0")
    a.stroke((x, y - 4), (x, y), (x, y + 4))
    soon(lambda: "i1" not in stored(), "the eraser takes a box that the agent drew")
    same("it is gone for both")
    a.press("Undo")
    soon(lambda: "i1" in stored(), "an erased box comes back")
    want(next(i for i in ask("canvas/read", {"thing": board})["items"] if i["id"] == "i1")["by"] == "agent", "it is still the agent's")
    same("and is back for both")

    # Two fingers move the board and make it larger, and draw nothing.
    a.press("Pen")
    n, was = len(a.ids()), a.run("board.camera")
    a.hand("down", (150, 300))
    a.hand("down", (150, 300), (250, 300))
    for i in range(1, 11):
        a.hand("move", (150 - 5 * i, 300 + 3 * i), (250 + 5 * i, 300 + 3 * i))
    a.hand("up")
    now = a.run("board.camera")
    want(abs(now["zoom"] / was["zoom"] - 2) < 0.05 and len(a.ids()) == n, "a pinch makes it larger", (was, now))
    # What was between the fingers still is.
    want(abs((was["y"] + 300 / was["zoom"]) - (now["y"] + 330 / now["zoom"])) < 2, "and keeps its place", (was, now))
    k.page.send("Input.dispatchMouseEvent", type="mouseWheel", x=k.left + 100, y=k.top + 100, deltaX=0, deltaY=50)
    k.page.send("Input.dispatchMouseEvent", type="mouseWheel", x=k.left + 100, y=k.top + 100, deltaX=0, deltaY=-50, modifiers=2)
    time.sleep(0.3)

    # Words: typed on the phone, seen by Kim while they are, and changed by her.
    a.press("Text")
    a.tap(120, 250)
    a.until("document.activeElement.tagName === 'TEXTAREA'", "a field to write in")
    one.write("Xin chào")
    k.until("board.others.some((one) => one.drafts.some((it) => it.text === 'Xin chào'))", "Kim sees the words while they are written")
    a.tap(300, 120)
    soon(lambda: any(i.get("text") == "Xin chào" for i in ask("canvas/read", {"thing": board})["items"]), "the words are kept")
    text = same("both have them")[-1]
    # A press beside a field only closes it.
    want(not a.run("document.querySelector('.field')"), "no second text")
    k.press("See all")
    k.press("Text")
    k.tap(*k.where(text))
    k.until("document.activeElement.tagName === 'TEXTAREA'", "a press on words opens them")
    k.run("document.activeElement.setSelectionRange(99, 99)")
    two.write(", Kim")
    k.tap(20, 300)
    soon(lambda: any(i.get("text") == "Xin chào, Kim" for i in ask("canvas/read", {"thing": board})["items"]), "the words are changed")

    # Kim follows the owner's view, until she does something herself.
    k.press("Owner")
    a.press("See all")
    def follows():
        x, y = a.run("[board.camera.x + innerWidth / 2 / board.camera.zoom, board.camera.y + innerHeight / 2 / board.camera.zoom]")
        p, q = k.run("[board.camera.x + innerWidth / 2 / board.camera.zoom, board.camera.y + innerHeight / 2 / board.camera.zoom]")
        return abs(x - p) < 3 and abs(y - q) < 3
    soon(follows, "she sees what the owner sees")
    k.page.send("Input.dispatchMouseEvent", type="mouseWheel", x=k.left + 100, y=k.top + 100, deltaX=0, deltaY=80)
    k.until("document.querySelector('.who[aria-pressed=true]') === null", "and stops by scrolling")

    # The agent draws, and they watch it.
    say('RUN {"name":"canvas__draw","input":{"thing":"' + board + '","items":[' + ",".join(f'{{"kind":"rect","name":"b{i}","x":{i * 160},"y":-300,"w":120,"h":60,"text":"Step {i}","color":"green","fill":"tint"}}' for i in range(6)) + ',{"kind":"line","from":"b0","to":"b1"}]}}')
    k.until("board.others.some((one) => one.who.kind === 'agent' && one.drafts.length > 1)", "the agent draws one after the other")
    want(k.run("[...document.querySelectorAll('.who')].some((el) => el.textContent === 'Agent')"), "it is one of those who are here")
    soon(lambda: sum(1 for i in ask("canvas/read", {"thing": board})["items"] if i.get("text", "").startswith("Step")) == 6, "what it drew is there")
    same("on both pages")
    k.until("!board.others.some((one) => one.who.kind === 'agent')", "it is gone when it is done")

    # A view with a note goes to the agent.
    a.press("See all")
    shot(one, "phone-light")
    a.press("Send to agent")
    a.until("document.activeElement.tagName === 'TEXTAREA'", "the note")
    one.write("Is step 3 right?")
    shot(one, "phone-send")
    a.tap(*a.run("(() => { const r = document.querySelector('.sheet .main').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })()"))
    sent = soon(lambda: next((e for e in log() if e.get("entry") == "canvas/sent" and "Is step 3 right?" in e["text"]), None), "the agent gets it")
    want("<region " in sent["text"] and sent["by"]["name"] == "Owner", "as the person's message", sent)

    # How it looks, and that nothing scrolls sideways.
    for view, page, name in ((a, one, "phone"), (k, two, "desk")):
        want(not page.run("document.documentElement.scrollWidth > innerWidth"), f"{name} doesn't scroll sideways")
        want(view.run("[...document.querySelectorAll('.bar, .top > *, .sheet')].every((e) => { const r = e.getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth })"), f"nothing of the tools is cut off on the {name}")
    a.press("Color and width") if a.run("!!document.querySelector('.pick').getClientRects().length") else None
    shot(one, "phone-colors")
    a.press("Red")
    a.press("Pen")
    k.press("See all")
    shot(two, "desk-light")
    for page, name in ((one, "phone"), (two, "desk")):
        page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": "dark"}])
        shot(page, f"{name}-dark")

    # Only an admin has Clear, and it asks first.
    want(not k.run("!!document.getElementById('clear')"), "Kim has no Clear")
    a.press("Clear")
    shot(one, "phone-clear")
    want(stored(), "nothing goes before the answer")
    a.run("document.querySelector('.sheet .danger').click()")
    soon(lambda: stored() == [], "the board is empty")
    same("for both")
    a.until("!document.getElementById('hint').hidden", "a line on what to do")

    # Who only looks has no tools, and moves the board with one finger.
    ask("things/share", {"thing": chat, "who": next(p["who"] for p in ask("things/shared", {"thing": chat})["people"] if p["name"] == "Kim"), "role": "viewer"}, "roam")
    two.until("!!document.querySelector('.cvs-frame')", "the board for who looks")
    def looks_only():
        try:
            k.frame = frame_of(other, two)
            return not k.run("!!document.querySelector('.bar [aria-pressed]')")
        except SystemExit:
            return False
    soon(looks_only, "no tools")
    was = k.run("board.camera")
    def moves():
        # A browser gives a frame that just came no presses for a moment.
        k.stroke((200, 300), (220, 320), (260, 330))
        return k.run("board.camera") != was
    soon(moves, "a press moves the board")
    want(not k.ids(), "and draws nothing")

    for name, page in (("the phone", one), ("the desk", two), ("the phone's board", a.frame), ("the desk's board", k.frame)):
        page.run("0")
        left = [e for e in page.errors if e and "Failed to load" not in e]
        want(not left, f"no error on {name}", left)
finally:
    for page in (one, two):
        page.program.kill()
