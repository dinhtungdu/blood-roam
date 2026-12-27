"""Uses the page as a person on a phone does, in a headless Chrome of its own, over its debugging port. For test/browser.sh.

browser.py CHROME PORT URL TOKEN SESSION LONG LEVELS: ids of an empty chat, one longer than the screen, and one that a plugin wrote in.
"""
import base64, json, os, socket, subprocess, sys, tempfile, time, urllib.request

chrome, port, url, token, session, long_one, levels_one = sys.argv[1:8]


class Browser:
    """A little of the debugging protocol over a WebSocket, so that the test needs nothing but Python."""

    def __init__(self, folder):
        self.program = subprocess.Popen([chrome, "--headless=new", f"--remote-debugging-port={port}", f"--user-data-dir={folder}", "--no-first-run", "--disable-features=BackForwardCache", "--no-sandbox", "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(150):
            try:
                pages = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json"))
                page = next(p for p in pages if p["type"] == "page")
                break
            except (OSError, StopIteration):
                time.sleep(0.2)
        else:
            sys.exit("FAIL: the browser did not start")
        path = page["webSocketDebuggerUrl"].split(f":{port}")[1]
        self.line = socket.create_connection(("127.0.0.1", int(port)))
        self.line.sendall(f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
        self.got = b""
        while b"\r\n\r\n" not in self.got:
            self.got += self.line.recv(4096)
        self.got = self.got.split(b"\r\n\r\n", 1)[1]
        self.last = 0
        self.errors = []
        for name in ("Page", "Runtime"):
            self.send(f"{name}.enable")

    def take(self, size):
        while len(self.got) < size:
            more = self.line.recv(65536)
            if not more:
                sys.exit("FAIL: the browser went away")
            self.got += more
        out, self.got = self.got[:size], self.got[size:]
        return out

    def message(self):
        text = b""
        while True:
            first, size = self.take(2)
            size &= 127
            if size > 125:
                size = int.from_bytes(self.take(2 if size == 126 else 8), "big")
            text += self.take(size)
            if first & 128:
                return json.loads(text)

    def send(self, method, **params):
        self.last += 1
        text = json.dumps({"id": self.last, "method": method, "params": params}).encode()
        size = len(text)
        head = bytes([0x81, 128 | size]) if size < 126 else bytes([0x81, 254]) + size.to_bytes(2, "big") if size < 65536 else bytes([0x81, 255]) + size.to_bytes(8, "big")
        self.line.sendall(head + b"\0\0\0\0" + text)  # a mask of zeros changes nothing
        while True:
            m = self.message()
            if m.get("method") == "Runtime.exceptionThrown":
                self.errors.append(m["params"]["exceptionDetails"].get("exception", {}).get("description"))
            if m.get("method") == "Runtime.consoleAPICalled" and m["params"]["type"] == "error":
                self.errors.append(" ".join(str(a.get("value") or a.get("description")) for a in m["params"]["args"]))
            if m.get("id") == self.last:
                if "error" in m:
                    sys.exit(f"FAIL: {method}: {m['error']['message']}")
                return m["result"]

    def run(self, code):
        out = self.send("Runtime.evaluate", expression=code, awaitPromise=True, returnByValue=True)
        if "exceptionDetails" in out:
            sys.exit(f"FAIL: {code}: {out['exceptionDetails']['exception'].get('description')}")
        return out["result"].get("value")

    def screen(self, wide, high):
        self.send("Emulation.setDeviceMetricsOverride", width=wide, height=high, deviceScaleFactor=1, mobile=wide < 768)
        self.send("Emulation.setTouchEmulationEnabled", enabled=wide < 768)

    def press(self, what):
        """A finger on the middle of an element."""
        x, y = until(f"(() => {{ const r = document.querySelector({json.dumps(what)})?.getBoundingClientRect(); return r?.width && [r.x + r.width / 2, r.y + r.height / 2] }})()", f"{what} to press")
        self.send("Input.dispatchTouchEvent", type="touchStart", touchPoints=[{"x": x, "y": y}])
        self.send("Input.dispatchTouchEvent", type="touchEnd", touchPoints=[])

    def write(self, text):
        self.send("Input.insertText", text=text)


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def until(code, what, seconds=30):
    end = time.time() + seconds
    while True:
        got = browser.run(code)
        if got:
            return got
        want(time.time() < end, what, f"it did not come: {code}")
        time.sleep(0.05)


def go(to):
    browser.run(f"location.hash = {json.dumps(to)}")
    until("!!document.querySelector('.view, .composer')", f"the page {to}")


def box(what):
    got = browser.run(f"(() => {{ const r = document.querySelector({json.dumps(what)})?.getBoundingClientRect(); return r && [r.x, r.y, r.width, r.height] }})()")
    want(got, f"{what} is on the page")
    return got


def api(path, body=None):
    data = None if body is None else json.dumps(body).encode()
    asked = urllib.request.Request(url + path, data=data, headers={"Cookie": f"roam={token}", "X-Roam": "1", "Content-Type": "application/json"})
    return urllib.request.urlopen(asked).read().decode()


def say(to, text):
    api(f"/api/sessions/{to}/say", {"text": text})


RESTS = "document.querySelector('.composer.rests') !== null"
WHOLE = "document.querySelector('.composer:not(.rests)') !== null"
SIDEWAYS = "(() => { const l = document.getElementById('log'); return document.documentElement.scrollWidth > innerWidth || !!l && l.scrollWidth > l.clientWidth })()"


def pill():
    x, _, wide, high = box(".composer")
    want(browser.run(RESTS) and high == 46 and wide < 160 and x + wide == 378, "the empty box is a pill at the right", (x, wide, high))


def phone():
    browser.screen(390, 844)
    browser.send("Page.navigate", url=f"{url}/?token={token}")
    until("!!document.querySelector('main a, main button')", "the page after signing in")
    go(session)
    until(RESTS, "a pill")
    pill()
    want(not browser.run("document.activeElement.matches('textarea')"), "nothing brings up the keyboard by itself")

    # The press itself puts the cursor in the field, and the box is whole at once.
    browser.press(".write")
    until(WHOLE, "the box after a press")
    want(browser.run("document.activeElement.id") == "message", "the cursor is in the field")
    want(box(".composer")[2] == 366, "the box is as wide as the phone", box(".composer"))
    browser.screen(390, 500)
    until("document.documentElement.dataset.keyboard === 'beside'", "a sign of the keyboard")
    x, y, wide, high = box(".composer")
    want(y + high <= 500, "the box stands over the keyboard", (y, high))
    browser.screen(390, 844)
    until(f"!document.documentElement.dataset.keyboard && {RESTS}", "the pill, once the keyboard was put down")
    want(browser.run("document.activeElement === document.body"), "and the cursor is gone")

    # An iPhone lays its keyboard over the page, which stays as high as it was.
    browser.press(".write")
    until(WHOLE, "the box")
    browser.run("Object.defineProperty(visualViewport, 'height', { configurable: true, get: () => 500 }); visualViewport.dispatchEvent(new Event('resize'))")
    until("document.documentElement.dataset.keyboard === 'over'", "a sign of a keyboard over the page")
    want(not browser.run("document.querySelector('.dock').offsetHeight"), "the bar at the foot makes way")
    want(browser.run(WHOLE) and browser.run("document.activeElement.id") == "message", "the box stays, with the cursor in it")
    browser.run("delete visualViewport.height; visualViewport.dispatchEvent(new Event('resize'))")
    until(RESTS, "the pill, once that keyboard was put down")

    # Back puts it away and stays in the chat.
    browser.press(".write")
    until(WHOLE, "the box again")
    time.sleep(0.3)
    browser.run("history.back()")
    until(RESTS, "the pill after Back")
    want(browser.run("location.hash") == f"#{session}", "Back stays in the chat", browser.run("location.hash"))

    # With words in it the box stays as it is.
    browser.press(".write")
    browser.write("RUN {\"name\":\"chat__ask\",\"input\":{\"question\":\"Which wood?\",\"answers\":[{\"label\":\"Oak\",\"why\":\"It lasts\"},{\"label\":\"Pine\"}]}}")
    until("!document.querySelector('.send').disabled", "Send")
    browser.run("document.activeElement.blur()")
    time.sleep(0.3)
    want(browser.run(WHOLE), "a box with words in it stays")
    browser.press(".send")
    until(RESTS, "the pill after sending")

    # The question of a tool that waits, and one line once it is answered.
    until("document.querySelector('.ask strong')?.textContent === 'Which wood?'", "a card with the question")
    want(browser.run("[...document.querySelectorAll('.answers button')].map((b) => b.textContent + b.className).join()") == "Oakprimary,Pine", "the recommended answer comes first")
    browser.press(".answers .primary")
    until("document.querySelector('.quiet-line .how')?.textContent === 'Oak'", "the answer as a quiet line")
    until("[...document.querySelectorAll('.reply')].some((r) => r.textContent.includes('Done:') && r.textContent.includes('Oak'))", "the agent goes on with it")
    until("!document.querySelector('.stop')", "the end of the turn")

    # Quote puts the answer in the box. A press on the answer shows it on a phone.
    want(browser.run("document.querySelector('.final .answer-foot').offsetWidth") == 1, "what is under an answer takes no room")
    browser.press(".final p")
    until("document.querySelector('.final .answer-foot').offsetWidth > 100", "what is under an answer")
    want(browser.run("/^\\d\\d:\\d\\d$/.test(document.querySelector('.answer-foot time').textContent)"), "its time")
    browser.send("Browser.grantPermissions", origin=url, permissions=["clipboardReadWrite", "clipboardSanitizedWrite"])
    browser.press(".answer-foot [aria-label=Copy]")
    until("!!document.querySelector('.copied')", "a sign that it was copied")
    want(browser.run("navigator.clipboard.readText()").startswith("Done: "), "the answer is in the clipboard", browser.run("navigator.clipboard.readText()"))
    browser.press(".answer-foot [aria-label=Quote]")
    until("document.getElementById('message').value.startsWith('> ')", "the quote")
    browser.run("(() => { const m = document.getElementById('message'); m.value = ''; m.dispatchEvent(new Event('input', { bubbles: true })); m.blur() })()")
    until(RESTS, "the pill once more")


def begin():
    """The same box where a chat isn't there yet. It is whole, and its first message makes the chat."""
    go("-/new")
    until(WHOLE + " && !document.querySelector('.write')", "a whole box")
    browser.press("#message")
    browser.write("Say hi")
    browser.press(".send")
    until("/^#\\d+$/.test(location.hash)", "the new chat")
    until("document.querySelector('.user')?.textContent.startsWith('Say hi') && [...document.querySelectorAll('.reply')].some((r) => r.textContent.includes('Done: Say hi'))", "its first message and the answer")
    until(RESTS, "a pill there")


def reading():
    go(long_one)
    until("document.querySelectorAll('.turn').length > 20", "a long chat")
    time.sleep(0.5)
    left = "(() => { const l = document.getElementById('log'); return Math.round(l.scrollHeight - l.scrollTop - l.clientHeight) })()"
    want(browser.run(left) <= 1, "a chat opens at its end", browser.run(left))
    want(not browser.run("document.querySelector('.to-end').offsetWidth"), "no way to the end when it is there")
    want(browser.run("document.querySelector('.turn:last-child').getBoundingClientRect().bottom <= document.querySelector('.composer').getBoundingClientRect().top"), "the last words end over the pill")

    # What is unfolded stays where it was pressed, also at the end.
    line = "document.querySelector('.turn:nth-last-child(2) > .quiet-line')"
    before = browser.run(f"{line}.getBoundingClientRect().top")
    browser.press(".turn:nth-last-child(2) > .quiet-line")
    until(f"{line}.ariaExpanded === 'true' && !!document.querySelector('.step pre')", "the step of a run")
    time.sleep(0.2)
    want(abs(browser.run(f"{line}.getBoundingClientRect().top") - before) <= 1, "it stays where it was pressed", (before, browser.run(f"{line}.getBoundingClientRect().top")))
    want(browser.run("document.querySelectorAll('.step pre')[1].textContent.split('\\n').length") == 12, "a long output shows twelve lines first")
    want(browser.run("document.querySelectorAll('.step pre')[1].textContent.startsWith('Error: ')"), "from what went wrong on")
    browser.run("document.querySelector('.step .more').scrollIntoView({ block: 'center' })")
    browser.press(".step .more")
    until("document.querySelectorAll('.step pre')[1].textContent.split('\\n').length === 60", "all of it")
    time.sleep(0.5)
    browser.run(f"{line}.scrollIntoView({{ block: 'center' }})")
    browser.press(".turn:nth-last-child(2) > .quiet-line")
    until(f"{line}.ariaExpanded === 'false'", "it folds again")
    time.sleep(0.5)

    # Further up: the way to the end stands in the row with the pill, and what is read stays while more comes at both ends.
    browser.run("document.getElementById('log').scrollTop -= 1500")
    until("!!document.querySelector('.to-end').offsetWidth", "the way to the end")
    x, y, wide, high = box(".to-end")
    px, py, _, tall = box(".composer")
    want((y, high, x + wide + 8) == (py, tall, px), "it is left of the pill, 8 away, and as high", (x, y, wide, high, px, py, tall))
    row = "(() => { const top = document.getElementById('log').getBoundingClientRect().top; window.row ??= [...document.querySelectorAll('.turn')].find((t) => t.getBoundingClientRect().top > top); return Math.round(window.row.getBoundingClientRect().top) })()"
    before = browser.run(row)
    say(long_one, "Say more")
    until("[...document.querySelectorAll('.reply')].at(-1).textContent.includes('Done: Say more')", "an answer below")
    want(browser.run(row) == before, "what is read stays while an answer is written", (before, browser.run(row)))
    until("!!document.querySelector('.to-end.unseen')", "a dot for an answer that wasn't seen")
    count = browser.run("document.querySelectorAll('.turn').length")
    browser.run("(() => { const l = document.getElementById('log'); l.scrollTop = 500; window.row = undefined })()")
    until(f"document.querySelectorAll('.turn').length > {count} + 20", "older rows")
    time.sleep(0.3)
    want(browser.run("document.getElementById('log').scrollTop") > 1000, "and they come over what is read, without moving it", browser.run("document.getElementById('log').scrollTop"))
    browser.press(".to-end")
    until(f"{left} <= 1 && !document.querySelector('.to-end').offsetWidth", "the end")
    until("!document.querySelector('.to-end.unseen')", "the answer was seen")
    want(not browser.run(SIDEWAYS), "nothing scrolls sideways")


def levels():
    """How much shows, by the level that is kept for the person. The last chat has three lines of a plugin's in it."""
    kinds = "[...document.querySelectorAll('.turn')].map((t) => t.getAttribute('key').split(' ')[0]).join()"
    go(levels_one)
    for level, rows in ((2, "item,run,item"), (4, "item,updates,item,item"), (3, "item,updates,run,item"), (1, "item,run,item")):
        api("/api/ask/chat/set", {"detail": level})
        until(f"{kinds} === '{rows}'", f"level {level}")
    api("/api/ask/chat/set", {"detail": 3})
    until("document.querySelector('[key^=updates] .words')?.textContent === '3 updates'", "three messages as one line")
    browser.press("[key^=updates] .quiet-line")
    until("document.querySelectorAll('.inside .quiet-line').length === 3", "the three")
    want(box(".inside .quiet-line")[3] == 28 and browser.run("(() => { const [a, b] = document.querySelectorAll('.inside .quiet-line'); return b.getBoundingClientRect().top - a.getBoundingClientRect().top })()") == 36, "a quiet line is 28 high and 36 to the next")
    go("-/preferences")
    until("document.querySelector('select[on-change=detail]')?.value === '3'", "the level in the preferences")
    want(not browser.run(SIDEWAYS), "the preferences don't scroll sideways")
    api("/api/ask/chat/set", {"detail": 2})
    go(session)


def pick(words):
    """Presses what has these words in the menu or sheet that is open."""
    until(f"(() => {{ const one = [...document.querySelectorAll('dialog[open] :is(a, button)')].find((e) => e.textContent.trim() === {json.dumps(words)}); one?.click(); return !!one }})()", f"{words} in the menu")


def title(of):
    return next((s["title"] for s in json.loads(api("/api/sessions")) if s["id"] == of), None)


SHUT = "!document.querySelector('dialog[open]')"
AT = "location.hash.slice(1)"


def around():
    """The bars, the list and the menus on a phone. Back closes each of them before it leaves the page."""
    browser.screen(390, 844)
    go("")
    until("document.querySelectorAll('.going li').length > 2 && document.querySelector('.home .composer')", "Home with its box and its list")
    want(browser.run("[...document.querySelectorAll('.dock :is(a, button)')].map((e) => e.ariaLabel).join()") == "Home,Chats", "a phone's bar at the foot")
    want(box(".dock")[3] == 46 and box(".going li > a")[3] == 60, "their heights", (box(".dock"), box(".going li > a")))
    go(session)
    browser.press(".to-list")
    until("getComputedStyle(document.querySelector('.sidebar')).visibility === 'visible'", "the list")
    time.sleep(0.3)
    browser.run("history.back()")
    until("!document.querySelector('.sidebar[on-back]')", "the list closes with Back")
    want(browser.run(AT) == session, "and the page stays", browser.run(AT))
    # From the list to another chat, and one step back.
    browser.press(".dock [aria-current]")
    until("!!document.querySelector('.sidebar[on-back]')", "the list, by a second press on the app")
    time.sleep(0.3)
    browser.run(f"document.querySelector('.entry[data-value=\"{levels_one}\"] a').click()")
    until(f"{AT} === '{levels_one}' && !document.querySelector('.sidebar[on-back]')", "the other chat, and no list")
    time.sleep(0.3)
    browser.run("history.back()")
    until(f"{AT} === '{session}'", "the chat before, one step back")
    # What can be done with a chat is behind its name.
    browser.press(".named")
    until("document.querySelectorAll('.acts-row > button').length === 4", "the usual few and More")
    pick("Rename")
    until("!!document.querySelector('dialog[open] input')", "a field in the same sheet")
    browser.run("(() => { const i = document.querySelector('dialog[open] input'); i.value = 'Wood'; i.form.requestSubmit() })()")
    until("document.querySelector('.bar .named').textContent === 'Wood'", "the new name in the bar")
    want(title(session) == "Wood" and browser.run(SHUT), "it is kept", title(session))
    want(not browser.run(SIDEWAYS), "nothing scrolls sideways")
    browser.press(".dock a")
    until("!!document.querySelector('.home')", "Home")
    browser.press(".dock div a")
    until(f"{AT} === '{session}'", "the chat it was left at")


def desk():
    browser.screen(1280, 800)
    until("document.querySelector('.composer').offsetWidth > 700", "a desk")
    menu = lambda: until("(() => { const one = document.querySelector('.bar .named'); one?.click(); return !!one })()", "the chat's name to press")
    menu()
    pick("Pin")
    until("document.querySelector('.side-list h2')?.textContent === 'Pinned' && document.querySelector('.entry[data-value]').textContent.startsWith('Wood')", "a pinned chat at the top")
    # Its name is written anew where it stands. Escape keeps the old one.
    menu()
    pick("Rename")
    until("document.activeElement.matches('.bar .naming')", "the name as a field")
    browser.run("document.activeElement.value = 'No'")
    browser.send("Input.dispatchKeyEvent", type="keyDown", key="Escape", code="Escape", windowsVirtualKeyCode=27)
    until("!document.querySelector('.naming')", "no field after Escape")
    want(title(session) == "Wood", "the old name stays", title(session))
    # One press archives, and for a moment another takes it back.
    browser.run(f"document.querySelector('.entry[data-value=\"{levels_one}\"] .away').click()")
    until("document.querySelector('.done')?.textContent === 'ArchivedUndo'", "what was done")
    until(f"!document.querySelector('.entry[data-value=\"{levels_one}\"]') && !!document.querySelector('.past')", "it is in the archive")
    browser.run("document.querySelector('.done button').click()")
    until(f"!!document.querySelector('.entry[data-value=\"{levels_one}\"]') && !document.querySelector('.done')", "it is back")
    browser.run("document.querySelector('.hides').click()")
    until("document.querySelector('.sidebar').offsetWidth === 52 && document.querySelectorAll('.entry[data-value] .tile').length > 2", "a slim list of creatures")
    browser.run("document.querySelector('.hides').click()")

    # Home: what a chat is at, by itself, and one creature that goes from its row to the bar.
    key = "dispatchEvent(new KeyboardEvent('keydown', { key: 'j', ctrlKey: true }))"
    browser.run(key)
    until(f"{AT} === ''", "Home by a key")
    say(long_one, 'RUN {"name":"bash","input":{"command":"sleep 4"}}')
    until(f"document.querySelector('[key=\"{long_one}\"] .at')?.textContent === 'Running sleep 4'", "a line of what it is at")
    until(f"[...document.querySelectorAll('.going section')].some((s) => s.querySelector('h2')?.textContent === 'Working' && s.querySelector('[key=\"{long_one}\"]'))", "among the ones at work")
    # Under a pointer that moves, no row changes its place.
    rows = "[...document.querySelectorAll('.going [key]')].map((l) => l.getAttribute('key')).join()"
    x, y, wide, high = box(".going li")
    before = browser.run(rows)
    end = time.time() + 6
    while time.time() < end:
        browser.send("Input.dispatchMouseEvent", type="mouseMoved", x=x + 40 + int(time.time() * 10) % 9, y=y + 20)
        want(browser.run(rows) == before, "the list holds still while it is pointed at", (before, browser.run(rows)))
        time.sleep(0.1)
    until(f"{rows} !== {json.dumps(before)}", "and moves on after")
    browser.run(f"document.querySelector('[key=\"{long_one}\"] a').click()")
    want(browser.run("!!document.querySelector('body > .tile')"), "its creature is on its way to the bar")
    until("!document.querySelector('body > .tile') && !!document.querySelector('.bar .tile')", "and there")
    browser.run(key)
    until(f"{AT} === ''", "Home again")
    browser.run(key)
    until(f"{AT} === '{long_one}'", "and back where it was")
    want(not browser.run(SIDEWAYS), "nothing scrolls sideways")
    # A deleted one leads to where chats begin.
    go(levels_one)
    until(f"document.querySelector('.bar .named')?.textContent === {json.dumps(title(levels_one))}", "its name")
    menu()
    pick("Delete…")
    pick("Delete chat")
    until(f"{AT} === '-/new'", "a place that is there")
    # The page leaves at once, and the server deletes it meanwhile.
    end = time.time() + 30
    while title(levels_one) is not None and time.time() < end:
        time.sleep(0.05)
    want(title(levels_one) is None, "it is gone")


browser = Browser(tempfile.mkdtemp(prefix="roam-browser"))
try:
    phone()
    begin()
    reading()
    levels()
    around()
    desk()
    want(not browser.errors, "no errors on the page", browser.errors)
finally:
    browser.program.kill()
    browser.program.wait()
print("browser: ok")
