"""A headless Chrome of a test's own, used over its debugging port with nothing but Python."""
import base64, json, os, socket, subprocess, sys, time, urllib.request


class Page:
    """A little of the debugging protocol over a WebSocket, for one tab."""

    def __init__(self, port, address):
        path = address.split(f":{port}")[1]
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

    def until(self, code, what, seconds=30):
        end = time.time() + seconds
        while True:
            got = self.run(code)
            if got:
                return got
            if time.time() > end:
                sys.exit(f"FAIL ({what}): it did not come: {code}")
            time.sleep(0.05)

    def press(self, what):
        """A finger on the middle of an element."""
        where = lambda: self.until(f"(() => {{ const r = document.querySelector({json.dumps(what)})?.getBoundingClientRect(); return r?.width && [r.x + r.width / 2, r.y + r.height / 2] }})()", f"{what} to press")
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


class Browser(Page):
    """The program itself, and its first tab."""

    def __init__(self, chrome, port, folder):
        self.port = port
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
        super().__init__(port, page["webSocketDebuggerUrl"])

    def tab(self):
        """Another tab in a window of its own, so that both are drawn."""
        made = self.send("Target.createTarget", url="about:blank", newWindow=True)["targetId"]
        page = next(p for p in json.load(urllib.request.urlopen(f"http://127.0.0.1:{self.port}/json")) if p["id"] == made)
        return Page(self.port, page["webSocketDebuggerUrl"])
