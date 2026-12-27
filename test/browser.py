"""Uses the page as a person on a phone does, in a headless Chrome of its own, over its debugging port. For test/browser.sh.

browser.py CHROME PORT URL TOKEN SESSION LONG LEVELS SCRIPTS: ids of an empty chat, one longer than the screen, one that a plugin wrote in, and one with a script.
"""
import base64, json, os, socket, subprocess, sys, tempfile, time, urllib.request

chrome, port, url, token, session, long_one, levels_one, scripts_one = sys.argv[1:9]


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
        where = lambda: until(f"(() => {{ const r = document.querySelector({json.dumps(what)})?.getBoundingClientRect(); return r?.width && [r.x + r.width / 2, r.y + r.height / 2] }})()", f"{what} to press")
        # A page that was just drawn or scrolled still moves, and the finger would land where it was.
        x, y = last = where()
        for _ in range(40):
            time.sleep(0.1)
            x, y = now = where()
            if now == last:
                break
            last = now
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
    want(browser.run("[...document.querySelectorAll('.answers button')].map((b) => b.textContent + (b.matches('.primary') ? ' first' : '')).join()") == "Oak first,Pine,Decline", "the recommended answer comes first")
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
    until("document.querySelectorAll('.step pre')[1]?.textContent.split('\\n').length === 60", "all of it")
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
    # A script is one line with its calls under it, and what it was and gave back unfolds.
    go(scripts_one)
    until("document.querySelector('[key^=run] .words')?.textContent === 'Used stock left 2 times · 2 steps'", "what a script did, on one line")
    browser.press("[key^=run] .quiet-line")
    until("[...document.querySelectorAll('.inside .words')].map((e) => e.textContent).join() === 'Count what is left,Used stock left a,Used stock left b'", "the script and its calls")
    want(box(".inside > .of")[0] > box(".inside .quiet-line")[0], "its calls stand further in")
    browser.press(".inside .quiet-line")
    until("[...document.querySelectorAll('.inside pre')].map((e) => e.textContent.slice(0, 6)).join() === '// Cou,[4,4]'", "the code and what came of it")
    want(not browser.run(SIDEWAYS), "a wide script doesn't scroll the page")
    go(session)


def messages():
    """What goes into a message besides words, and one that waits: files, names, sending after the work, and what a stop gives back."""
    field = "document.querySelector('#message').value"
    key = lambda name, code, **more: [browser.send("Input.dispatchKeyEvent", type=t, key=name, windowsVirtualKeyCode=code, **more) for t in ("keyDown", "keyUp")]
    browser.screen(1280, 800)
    go(session)
    folder = os.path.dirname(tempfile.mkdtemp())
    with open(os.path.join(folder, "wood list.txt"), "w") as f:
        f.write("oak\n")
    root = browser.send("DOM.getDocument")["root"]["nodeId"]
    browser.send("DOM.setFileInputFiles", files=[os.path.join(folder, "wood list.txt")], nodeId=browser.send("DOM.querySelector", nodeId=root, selector=".composer input[type=file]")["nodeId"])
    until("document.querySelector('.attached .file')?.textContent === 'wood list.txt4 B'", "the file in the box")
    picture = "(() => { const d = new DataTransfer(); d.items.add(new File([Uint8Array.from(atob('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='), (c) => c.charCodeAt(0))], 'image.png', { type: 'image/png' })); return d })()"
    browser.run(f"document.querySelector('.log').dispatchEvent(new DragEvent('drop', {{ dataTransfer: {picture}, bubbles: true, cancelable: true }}))")
    until("document.querySelector('.attached img')?.naturalWidth === 1", "a picture that was dropped on the chat")
    browser.run("document.querySelector('#message').focus()")
    browser.write("Read @wood")
    until("[...document.querySelectorAll('.menu .name')].some((n) => n.textContent === 'wood list.txt')", "the file by its name")
    browser.run("[...document.querySelectorAll('.menu button')].find((b) => b.textContent.startsWith('wood list.txt')).click()")
    until(f"{field} === 'Read @wood list.txt '", "the name in the text")
    key("Enter", 13)
    until("document.querySelector('.theirs img')?.naturalWidth === 1 && document.querySelector('.sent-files .name')?.textContent === 'wood list.txt' && document.querySelector('.mentioned')?.textContent === '@wood list.txt'", "all of it in the chat")
    until("!document.querySelector('.stop')", "the end of the turn")
    # While the agent works.
    say(session, 'RUN {"name":"bash","input":{"command":"echo first words; sleep 60"}}')
    until("!!document.querySelector('.stop')", "the agent at work")
    browser.run("document.querySelector('#message').focus()")
    browser.write("soon")
    key("Enter", 13)
    until("document.querySelectorAll('.queued').length === 1", "a message that waits")
    browser.write("after")
    until(f"{field} === 'after'", "the next one")
    key("Enter", 13, modifiers=1)
    until("[...document.querySelectorAll('.queued > span')].map((e) => e.textContent).join() === 'At the next step,Once the work is done'", "one for after the work")
    until("[...document.querySelectorAll('.quiet-line.wide')].at(-1)?.textContent.includes('Running')", "the command")
    browser.run("[...document.querySelectorAll('.quiet-line.wide')].at(-1).click()")
    until("[...document.querySelectorAll('.step pre')].at(-1)?.textContent === 'first words'", "what it prints while it runs")
    browser.run("[...document.querySelectorAll('.queued')].at(-1).querySelector('button').click()")
    until(f"{field} === 'after' && document.querySelectorAll('.queued').length === 1", "the last one back in the box")
    browser.run("document.querySelector('.stop').click()")
    until(f"{field} === 'soon\\n\\nafter' && !document.querySelector('.queued')", "a stop gives back the other")
    want(not browser.run(SIDEWAYS), "nothing scrolls sideways")
    browser.run("(() => { const m = document.querySelector('#message'); m.value = ''; m.dispatchEvent(new Event('input', { bubbles: true })) })()")


def pick(words):
    """Presses what has these words in the menu or sheet that is open."""
    until(f"(() => {{ const one = [...document.querySelectorAll('dialog[open] :is(a, button)')].find((e) => e.textContent.trim() === {json.dumps(words)}); one?.click(); return !!one }})()", f"{words} in the menu")


def click(one):
    """A mouse on an element, once it is there."""
    until(f"(() => {{ const one = {one}; one?.click(); return !!one }})()", f"{one} to click")


def title(of):
    return next((s["title"] for s in json.loads(api("/api/sessions")) if s["id"] == of), None)


SHUT = "!document.querySelector('dialog[open]')"
AT = "location.hash.slice(1)"


def around():
    """The bars, the list and the menus on a phone. Back closes each of them before it leaves the page."""
    browser.screen(390, 844)
    go("")
    until("document.querySelectorAll('.going li').length > 2 && document.querySelector('.home .composer')", "Home with its box and its list")
    want(browser.run("[...document.querySelectorAll('.dock :is(a, button)')].map((e) => e.ariaLabel).join()") == "Home,Chats,Inbox", "a phone's bar at the foot")
    want(box(".dock")[3] == 46 and box(".going li > a")[3] == 60, "their heights", (box(".dock"), box(".going li > a")))
    go(session)
    time.sleep(0.5)  # a press right after a redraw can miss
    browser.press(".to-list")
    until("getComputedStyle(document.querySelector('.sidebar')).visibility === 'visible' && history.state?.over === 1", "the list")
    browser.run("history.back()")
    until("!document.querySelector('.sidebar[on-back]')", "the list closes with Back")
    want(browser.run(AT) == session, "and the page stays", browser.run(AT))
    # From the list to another chat, and one step back.
    browser.press(".dock [aria-current]")
    until("!!document.querySelector('.sidebar[on-back]')", "the list, by a second press on the app")
    time.sleep(0.3)
    click(f"document.querySelector('.entry[data-value=\"{levels_one}\"] a')")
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
    menu = lambda: until(f"(() => {{ const one = {SHUT} && document.querySelector('.bar .named'); if (one) one.click(); return !!one }})()", "the chat's name to press")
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
    click(f"document.querySelector('.entry[data-value=\"{levels_one}\"] .away')")
    until("document.querySelector('.done')?.textContent === 'ArchivedUndo'", "what was done")
    until(f"!document.querySelector('.entry[data-value=\"{levels_one}\"]') && !!document.querySelector('.past')", "it is in the archive")
    click("document.querySelector('.done button')")
    until(f"!!document.querySelector('.entry[data-value=\"{levels_one}\"]') && !document.querySelector('.done')", "it is back")
    click("document.querySelector('.hides')")
    until("document.querySelector('.sidebar').offsetWidth === 52 && document.querySelectorAll('.entry[data-value] .tile').length > 2", "a slim list of creatures")
    click("document.querySelector('.hides')")

    # Home: what a chat is at, by itself, and one creature that goes from its row to the bar.
    key("j", "KeyJ", cmd=True)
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
    click(f"document.querySelector('[key=\"{long_one}\"] a')")
    want(browser.run("!!document.querySelector('body > .tile')"), "its creature is on its way to the bar")
    until("!document.querySelector('body > .tile') && !!document.querySelector('.bar .tile')", "and there")
    key("j", "KeyJ", cmd=True)
    until(f"{AT} === '' && document.querySelector('[runs=home]').hash === '#{long_one}'", "Home again")
    key("j", "KeyJ", cmd=True)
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


def projects():
    """A project in another one, from the settings of the first: made, renamed, moved, put away and back, on a desk and on a phone."""
    rows = "[...document.querySelectorAll('.entry.project .name')].map((n) => n.textContent).join()"
    name = lambda words: browser.run(f"(() => {{ const i = document.querySelector('dialog[open] input'); i.value = {json.dumps(words)}; i.form.requestSubmit() }})()")
    more = lambda one: until(f"(() => {{ const b = [...document.querySelectorAll('.entry.project button')].filter((e) => e.getAttribute('aria-label') === {json.dumps('What to do with ' + one)} && e.offsetWidth).at(-1); b?.click(); return !!b }})()", f"the menu of {one}")
    shop = json.loads(api("/api/ask/chats/make-project", {"name": "Shop", "at": "roam"}))
    browser.screen(1280, 800)
    browser.run(f"location.hash = '{shop}'")
    browser.run("(async () => { for (let n = 0; n < 200 && !document.querySelector('.bar a[href$=\"/-/place\"]'); n++) await new Promise((go) => setTimeout(go, 50)); document.querySelector('.bar a[href$=\"/-/place\"]').click() })()")
    until("document.querySelector('.holds h1')?.textContent === 'Shop'", "the settings of a project")
    click("[...document.querySelectorAll('.holds .row button')].find((b) => b.textContent.includes('New'))")
    pick("Project")
    name("Till")
    until("document.querySelector('.bar-title')?.textContent.includes('Till')", "a new project opens")
    until(f"{rows} === 'Shop,Till'", "it stands under the one it is in")
    want(browser.run("document.querySelectorAll('.entry.project')[1].offsetLeft - document.querySelectorAll('.entry.project')[0].offsetLeft") == 16, "and a step in")
    till = browser.run(AT)
    more("Till")
    pick("Rename")
    name("Counter")
    until(f"{rows} === 'Shop,Counter'", "its new name")
    more("Counter")
    pick("Move…")
    pick("In no other project")
    until(f"{rows} === 'Counter,Shop'", "on its own")
    more("Counter")
    pick("Archive")
    until(f"{AT} === '-/place'", "it is put away, and the person is where it was")
    until("[...document.querySelectorAll('.holds h3')].some((h) => h.textContent === 'In the archive')", "with the archive of the place")
    browser.screen(390, 844)
    until("innerWidth === 390", "a phone")
    want(not browser.run(SIDEWAYS), "the settings don't scroll sideways")
    until("(() => { const b = [...document.querySelectorAll('.holds .entry button')].find((e) => e.getAttribute('aria-label') === 'What to do with Counter'); b?.click(); return !!b })()", "its menu there")
    pick("Restore")
    until("![...document.querySelectorAll('.holds h3')].some((h) => h.textContent === 'In the archive')", "it is back")
    want(till in api("/api/people/me", {}), "among the projects")


def spawn(name, task):
    return "RUN " + json.dumps({"name": "subagents__spawn", "input": {"name": name, "task": task}})


def subagents():
    """The line over the message box, the list, and a subagent next to the chat, with a message box of its own."""
    chip = "document.querySelector('.agents-chip')?.textContent"
    rows = "[...document.querySelectorAll('.agent-row .name')].map((n) => n.textContent).join()"
    beside = "document.querySelector('.half.side .pane.chat')"
    browser.screen(1280, 800)
    go(session)
    want(not browser.run("!!document.querySelector('.agents-chip')"), "no line without subagents")
    say(session, spawn("scout", 'RUN {"name":"bash","input":{"command":"sleep 40"}}') + "\nTHEN\n" + spawn("poet", "a rhyme"))
    until(f"{chip} === 'Subagents · 1 running'", "how many work")
    click("document.querySelector('.agents-chip')")
    until(f"{rows} === 'scout,poet'", "the list, with who works first")
    until("/^\\d+s$/.test(document.querySelector('.agent-row .time').textContent)", "how long it has been at it")
    click("document.querySelector('.agent-row a')")
    until(f"{AT} === '{session}/-/subagents/2' && {SHUT}", "a press closes the list and opens it")
    until(f"{beside}?.querySelector('.composer textarea')?.placeholder === 'Message scout…' && !!{beside}.querySelector('.stop')", "its chat, with its own box")
    want(browser.run("document.querySelector('.tabs .agent-tab').textContent") == "scout", "its name on the tab")
    # What is done there is done to that one, and the main chat stays as it is.
    click(f"{beside}.querySelector('.stop')")
    until(f"!{beside}.querySelector('.stop')", "it stops")
    until(f"{chip} === 'Subagents · 2'", "and the line says so")
    browser.run(f"{beside}.querySelector('#message').focus()")
    browser.write("and you")
    click(f"{beside}.querySelector('.send')")
    until(f"[...{beside}.querySelectorAll('.reply')].some((r) => r.textContent.includes('Done: and you') && r.querySelector('[aria-label=Quote]'))", "its answer to a message from there")
    want(not browser.run("[...document.querySelectorAll('.half:not(.side) .turn')].some((t) => t.textContent.includes('and you'))"), "which the main chat doesn't show")
    click(f"[...{beside}.querySelectorAll('[aria-label=Quote]')].at(-1)")
    until(f"{beside}.querySelector('#message').value.startsWith('> Done: and you')", "a quote goes to the box beside it")
    want(browser.run("document.querySelector('.half:not(.side) #message').value === '' && document.activeElement === document.querySelector('.side #message')"), "and not to the other one")
    browser.run(f"(() => {{ const m = {beside}.querySelector('#message'); m.value = ''; m.dispatchEvent(new Event('input', {{ bubbles: true }})) }})()")

    # Put away, and taken back by a message.
    click("document.querySelector('.agents-chip')")
    until("document.querySelectorAll('.agent-row').length === 2", "the list again")
    click("document.querySelector('.agent-row [aria-label=\"Archive scout\"]')")
    until(f"{rows} === 'poet'", "one is put away")
    until(f"{beside}.querySelector('#message').placeholder === 'Sending restores this subagent'", "its box says what a message does")
    click("document.querySelector('.agents-away')")
    until(f"{rows} === 'poet,scout'", "it is under Archived")
    click("document.querySelector('[aria-label=\"Archive poet\"]')")
    until("document.querySelectorAll('.agents-rows [on-click=restore]').length === 2", "the list stays when all are put away")
    browser.run("document.querySelector('dialog[open]').close()")
    until("!document.querySelector('.agents')", "and the line goes with it")
    api(f"/api/sessions/{session}.2/say", {"text": "back"})
    until(f"{chip} === 'scout'", "a message brings it back, and one alone is called by its name")

    # On a phone one pane has the screen, and the list is a sheet that Back closes.
    browser.screen(390, 844)
    until(f"!!{beside}?.offsetWidth && !document.querySelector('.half:not(.side)').offsetWidth", "the subagent alone")
    want(not browser.run("document.documentElement.scrollWidth > innerWidth"), "nothing scrolls sideways")
    time.sleep(0.3)
    # Its box is a pill over the phone's bar, and Back puts it down before it leaves the pane.
    pill = f"!!{beside}.querySelector('.composer.rests')"
    until(pill, "a pill in the pane")
    x, y, wide, high = box(".side .composer")
    want((x + wide, high) == (378, 46) and y + high < box(".dock")[1] and box(".dock")[3] == 46, "the pill stands over the bar", (x, y, wide, high, box(".dock")))
    browser.press(".side .write")
    until(f"!{pill} && document.activeElement === {beside}.querySelector('#message')", "the box after a press, with the cursor in it")
    want(box(".side .composer")[2] == 366, "it is as wide as the phone", box(".side .composer"))
    time.sleep(0.3)
    browser.run("history.back()")
    until(pill, "the pill after Back")
    want(browser.run(AT) == f"{session}/-/subagents/2", "and the pane stays", browser.run(AT))
    time.sleep(0.3)
    browser.press(".narrow-only")
    until(f"{AT} === '{session}' && !!document.querySelector('.agents-chip')?.offsetWidth", "back to the chat")
    x, y, wide, high = box(".agents-chip")
    px, py, _, tall = box(".composer")
    want(x == 12 and high == 36 and abs(y + high / 2 - py - tall / 2) <= 1 and x + wide < px, "the line is in one row with the pill", (x, y, wide, high, px, py, tall))
    browser.press(".agents-chip")
    until("!!document.querySelector('dialog[open].agents-list')", "a sheet")
    want(box(".agent-row > button")[2:] == [44, 44], "a finger's room for Archive", box(".agent-row > button"))
    browser.run("history.back()")
    until(SHUT, "Back closes it")
    want(browser.run(AT) == session, "and stays in the chat")
    # A press on a row leaves the sheet, and Back from there is the chat again and not the sheet.
    time.sleep(0.3)
    browser.press(".agents-chip")
    until("!!document.querySelector('dialog[open].agents-list')", "the sheet again")
    time.sleep(0.3)
    browser.press(".agent-row > a")
    until(f"{AT} === '{session}/-/subagents/2' && {SHUT} && !!{beside}?.offsetWidth", "the subagent from the sheet")
    time.sleep(0.3)
    browser.run("history.back()")
    until(f"{AT} === '{session}' && {SHUT}", "the chat after Back")


def key(name, code, cmd=False, shift=False, text=""):
    """A key on a keyboard. Cmd is Ctrl for a browser that isn't on a Mac."""
    held = (0 if not cmd else 4 if sys.platform == "darwin" else 2) + (8 if shift else 0)
    number = {"Enter": 13, "Escape": 27}.get(name) or ord(name.upper())
    for kind in ("keyDown" if text else "rawKeyDown", "keyUp"):
        browser.send("Input.dispatchKeyEvent", type=kind, key=name, code=code, modifiers=held, windowsVirtualKeyCode=number, **({"text": text} if text and kind == "keyDown" else {}))


MENU = "document.querySelector('dialog.command-menu[open]')"


def found(what):
    until(f"[...{MENU}?.querySelectorAll('[picks] .name') ?? []][0]?.textContent === {json.dumps(what)}", f"{what} first in the menu")


def commands():
    """The command menu, by keys alone, and a key of one's own."""
    browser.screen(1280, 800)
    go(session)
    until("!!document.querySelector('[runs=rename]')", "commands on the page")
    key("k", "KeyK", cmd=True)
    until(f"!!{MENU} && document.activeElement.id === 'command-find'", "the menu, with the cursor in it")
    found("New chat")
    browser.write("open fi")
    found("Open files")
    key("Enter", "Enter", text="\r")
    until(f"{AT} === '{session}/-/files' && !{MENU}", "a command does what its button does")
    key("k", "KeyK", cmd=True)
    until(f"!!{MENU}", "the menu again")
    key("k", "KeyK", cmd=True)
    until(f"!{MENU}", "the same key closes it")
    time.sleep(0.4)
    key("k", "KeyK", cmd=True)
    until(f"!!{MENU}", "the menu")
    browser.write("keyboard")
    found("Keyboard shortcuts")
    key("Enter", "Enter", text="\r")
    until(f"{AT} === '-/shortcuts' && !{MENU}", "places are in it too")
    click("document.querySelector('[on-click=add][data-value=\"chats/new\"]')")
    until("document.activeElement.matches('[on-chord]')", "a field for the keys")
    key("m", "KeyM", cmd=True)
    key("n", "KeyN", text="n")
    until("document.querySelector('[on-chord]').value === 'mod+m n'", "it writes down what is pressed")
    key("Enter", "Enter", text="\r")
    until("document.querySelectorAll('li[key=\"chats/new\"] .key-of').length === 1 && !document.querySelector('[on-chord]')", "the new key")
    key("m", "KeyM", cmd=True)
    key("n", "KeyN", text="n")
    until(f"{AT} === '-/new'", "both keys, one after the other, do it")
    key("j", "KeyJ", cmd=True)
    until(f"{AT} === ''", "a key that came with a command")
    go("-/shortcuts")
    until("!!document.querySelector('[on-click=reset]')", "a way back")
    click("document.querySelector('[on-click=reset]')")
    until("!document.querySelector('li[key=\"chats/new\"] .key-of')", "it is as it came")


def inbox():
    """A question in the inbox on a phone, answered there, and the same card in its chat."""
    browser.screen(390, 844)
    count = "document.querySelector('.dock .inbox-count')?.textContent"
    say(session, 'RUN {"name":"chat__ask","input":{"question":"Which color?","about":"' + "It is for the shop. " * 12 + '","answers":[{"label":"Red"},{"label":"Blue"}]}}')
    until(f"{count} === '1'", "the phone's bar says that one waits")
    go("-/inbox")
    until("[...document.querySelectorAll('.inbox-list .ask button')].map((b) => b.textContent).join() === 'Red,Blue,Decline'", "the same card as in the chat")
    want(not browser.run("document.documentElement.scrollWidth > innerWidth"), "the inbox fits a phone")
    browser.press(".inbox-list .ask button:nth-of-type(2)")
    until(f"!!document.querySelector('.inbox-none') && !{count}", "nothing waits any more")
    go(session)
    until("[...document.querySelectorAll('.log .how')].at(-1)?.textContent === 'Blue'", "the chat has the answer")
    go("-/inbox/history")
    until("document.querySelector('.inbox-list.past li p')?.textContent === 'Which color? · You answered: Blue'", "and so has the history")


browser = Browser(tempfile.mkdtemp(prefix="roam-browser"))
try:
    phone()
    begin()
    reading()
    levels()
    messages()
    around()
    subagents()
    desk()
    projects()
    commands()
    inbox()
    want(not browser.errors, "no errors on the page", browser.errors)
finally:
    browser.program.kill()
    browser.program.wait()
print("browser: ok")
