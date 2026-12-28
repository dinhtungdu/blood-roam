"""Measures how light and how fast the built Roam is, so that a change can be compared with what was before it.

    python3 tools/measure.py [idle] [news] [page] [long] [--bin FOLDER] [--chats 3,1000] [--messages 10000]

It starts bin/roam with a data folder and a port of its own, and ends it. All times are the middle of several tries.
- idle: what all programs together use while nobody does anything, with a page open: CPU, wake-ups, memory.
- news: how long until an open page hears of a change.
- page: the first load on a phone over a slow line (1.6 Mbit/s, 150 ms) with a processor four times slower, and once more with what the browser kept.
- long: a chat of many messages on that phone: opening it, a far message by its address, scrolling back, an answer coming in, and typing.
`page` and `long` need a Chrome, as test/browser.sh does.
"""
import argparse, ctypes, http.client, json, os, random, shutil, signal, socket, statistics, subprocess, sys, tempfile, threading, time

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, "..", "test"))
from chrome import Browser

args = argparse.ArgumentParser()
args.add_argument("what", nargs="*", default=[])
args.add_argument("--bin", default=os.path.join(here, "..", "bin"))
args.add_argument("--chats", default="3,1000")
args.add_argument("--messages", type=int, default=10_000)
args.add_argument("--seconds", type=int, default=20)
args = args.parse_args()
what = args.what or ["idle", "news", "page", "long"]
CHROMES = [os.environ.get("CHROME"), shutil.which("google-chrome"), shutil.which("chromium"), "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Chromium.app/Contents/MacOS/Chromium"]
chrome = next((one for one in CHROMES if one and os.path.exists(one)), None)


def tell(name, value):
    print(f"{name:<58} {value}", flush=True)


def free_port():
    while True:
        port = random.randrange(10000, 30000)
        with socket.socket() as s:
            try:
                s.bind(("127.0.0.1", port))
                return port
            except OSError:
                pass


# ---- What the system says of a program

class Usage(ctypes.Structure):
    """rusage_info_v0 of a Mac's libproc."""
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in ("user", "system", "idle_wakes", "wakes", "pageins", "wired", "resident", "footprint", "start", "abstime")]


def usage(pid):
    """Seconds of CPU, wake-ups and bytes of memory of a program. None when it is gone."""
    if sys.platform == "darwin":
        out = Usage()
        if ctypes.CDLL("/usr/lib/libproc.dylib").proc_pid_rusage(pid, 0, ctypes.byref(out)):
            return None
        class Base(ctypes.Structure):
            _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]
        base = Base()
        ctypes.CDLL(None).mach_timebase_info(ctypes.byref(base))
        return (out.user + out.system) * base.numer / base.denom / 1e9, out.wakes, out.footprint
    try:
        with open(f"/proc/{pid}/stat") as f:
            fields = f.read().rsplit(")", 1)[1].split()
        with open(f"/proc/{pid}/status") as f:
            status = dict(line.split(":", 1) for line in f)
        return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK"), int(status["voluntary_ctxt_switches"]), int(status["VmRSS"].split()[0]) * 1024
    except OSError:
        return None


def family(top):
    rows = [line.split(None, 2) for line in subprocess.run(["ps", "-A", "-o", "pid=,ppid=,comm="], capture_output=True, text=True).stdout.splitlines()]
    out, more = {}, [top]
    while more:
        pid = more.pop()
        for one, parent, name in rows:
            if int(one) == pid:
                out[pid] = os.path.basename(name)
            if int(parent) == pid:
                more.append(int(one))
    return out


# ---- A Roam of its own

class Roam:
    def __init__(self, chats):
        self.work = os.path.realpath(tempfile.mkdtemp())
        self.data = f"{self.work}/data"
        self.port = free_port()
        self.url = f"http://127.0.0.1:{self.port}"
        env = {**os.environ, "ROAM_DATA": self.data, "ANTHROPIC_API_KEY": "test-key", "ANTHROPIC_BASE_URL": "http://127.0.0.1:1", "ROAM_MODELS": os.path.join(here, "..", "test", "models.json"), "ROAM_MODEL": "anthropic/test"}
        env.pop("ROAM_CONVERSATION", None)
        self.program = subprocess.Popen([os.path.join(args.bin, "roam"), str(self.port)], env=env, stdout=subprocess.DEVNULL, stderr=open(f"{self.work}/err", "w"))
        until = time.time() + 60
        while True:
            try:
                with open(f"{self.data}/token") as f:
                    self.token = f.read().strip()
                if self.ask("GET", "/api/version")[0] == 200:
                    break
            except OSError:
                pass
            if time.time() > until:
                sys.exit("Roam did not start: " + open(f"{self.work}/err").read())
            time.sleep(0.1)
        until = time.time() + 60
        while len(family(self.program.pid)) < 10:
            if time.time() > until:
                server = next(pid for pid, name in family(self.program.pid).items() if name == "server")
                subprocess.run(["sample", str(server), "1", "-file", "/tmp/roam-without-plugins.txt"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                sys.exit("Roam runs, but its plugins don't. What the server does is in /tmp/roam-without-plugins.txt")
            time.sleep(0.2)
        self.chats = [json.loads(self.ask("POST", "/api/sessions", {"cwd": self.work})[1])["id"] for _ in range(chats)]
        for i, id in enumerate(self.chats):
            fill(f"{self.data}/sessions/{id}/1/log.jsonl", 4, i)

    def ask(self, method, path, body=None, **headers):
        line = http.client.HTTPConnection("127.0.0.1", self.port, timeout=120)
        line.request(method, path, None if body is None else json.dumps(body), {"Cookie": f"roam={self.token}", "X-Roam": "1", "Content-Type": "application/json", **headers})
        res = line.getresponse()
        return res.status, res.read()

    def rest(self):
        """Waits until all plugins run and have done what they begin with, such as reading every chat for the search."""
        until = time.time() + 300
        quiet = 0
        while time.time() < until and quiet < 3:
            spent = lambda: sum(u[0] for u in map(usage, family(self.program.pid)) if u)
            before = spent()
            time.sleep(3)
            quiet = quiet + 1 if spent() - before < 0.2 and time.time() > until - 285 else 0

    def end(self):
        self.program.send_signal(signal.SIGTERM)
        try:
            self.program.wait(20)
        except subprocess.TimeoutExpired:
            self.program.kill()
        shutil.rmtree(self.work, ignore_errors=True)


WORDS = "the report was sent to every shop before noon and nobody had to ask again because the numbers were right this time".split()


def fill(path, messages, seed):
    """Adds a conversation as agents write them: the pieces of an answer, a tool call now and then, and the answer."""
    r = random.Random(seed)
    at = int(time.time() * 1000) - messages * 60_000 - 3_600_000
    said = lambda n: " ".join(r.choice(WORDS) for _ in range(n))
    with open(path, "rb") as f:
        n = sum(1 for _ in f)
    with open(path, "a") as f:
        def put(**e):
            nonlocal n
            n += 1
            f.write(json.dumps({"failed": False, "seen": 0, **e}, separators=(",", ":")) + "\n")
        for m in range(messages // 2):
            at += 120_000
            put(kind="user", text=f"Question {m}: {said(15)}", by={"kind": "person", "id": "1", "name": "Owner"}, at=at)
            put(kind="asking", seen=n, at=at)
            if m % 3 == 0:
                put(kind="assistant", seen=n, blocks=[{"kind": "call", "id": f"c{m}", "name": "bash", "input": json.dumps({"command": f"ls {said(3)}"})}], at=at + 1000)
                put(kind="call", call_id=f"c{m}", at=at + 1000)
                put(kind="result", call_id=f"c{m}", text="\n".join(said(8) for _ in range(20)), at=at + 2000)
            text = f"Answer {m}: {said(60)}\n\n- {said(8)}\n- **{said(4)}**\n\n{said(40)}"
            for i in range(0, len(text), 60):
                put(kind="delta", text=text[i : i + 60])
            put(kind="assistant", seen=n, blocks=[{"kind": "text", "text": text}], at=at + 5000)
            put(kind="done", at=at + 5000)


class Stream:
    """What an open page hears, with the time of each."""

    def __init__(self, roam):
        self.line = socket.create_connection(("127.0.0.1", roam.port))
        self.line.sendall(f"GET /api/changes HTTP/1.1\r\nHost: 127.0.0.1:{roam.port}\r\nCookie: roam={roam.token}\r\n\r\n".encode())
        self.got, self.all, self.open = b"", [], True
        threading.Thread(target=self.listen, daemon=True).start()
        time.sleep(1)

    def listen(self):
        while self.open:
            try:
                more = self.line.recv(65536)
            except OSError:
                return
            if not more:
                return
            now = time.perf_counter()
            self.got += more
            *whole, self.got = self.got.split(b"\n\n")
            self.all += [(now, one.decode()) for one in whole]

    def wait(self, text, since, seconds=5):
        while time.perf_counter() < since + seconds:
            for at, one in self.all:
                if at >= since and text in one:
                    return (at - since) * 1000
            time.sleep(0.0005)
        return float("inf")

    def close(self):
        self.open = False
        self.line.close()


def idle(roam, chats):
    page = Stream(roam)
    roam.rest()
    all = family(roam.program.pid)
    before = {pid: usage(pid) for pid in all}
    time.sleep(args.seconds)
    after = {pid: usage(pid) for pid in all}
    rows = [(all[pid], (after[pid][0] - before[pid][0]) / args.seconds * 100, (after[pid][1] - before[pid][1]) / args.seconds, after[pid][2] / 1e6) for pid in all if before[pid] and after[pid]]
    server = [r for r in rows if r[0] == "server"]
    rest = [r for r in rows if r[0] != "server"]
    tell(f"idle, {chats} chats: the server", f"{sum(r[1] for r in server):.2f}% of a core, {sum(r[2] for r in server):.0f} wake-ups a second, {sum(r[3] for r in server):.0f} MB")
    tell(f"idle, {chats} chats: the {len(rest)} other programs", f"{sum(r[1] for r in rest):.2f}% of a core, {sum(r[2] for r in rest):.0f} wake-ups a second, {sum(r[3] for r in rest):.0f} MB")
    tell("  the busiest of them", ", ".join(f"{name} {cpu:.2f}%" for name, cpu, _, _ in sorted(rest, key=lambda r: -r[1])[:4]))
    page.close()


def news(roam, chats):
    page = Stream(roam)
    took = {"a line in a chat": [], "what a plugin keeps": [], "how a chat is": []}
    chat = roam.chats[len(roam.chats) // 2]
    # Whoever hears of a plugin has asked it something.
    roam.ask("POST", "/api/ask/chat/settings", {})
    # What a page shows it has read.
    roam.ask("GET", f"/api/sessions/{chat}/part/end/0")
    rested = []
    for _ in range(4):
        time.sleep(12 + random.random())
        now = time.perf_counter()
        with open(f"{roam.data}/sessions/{chat}/1/log.jsonl", "a") as f:
            f.write('{"kind":"model","model":"anthropic/test","text":"low"}\n')
        rested.append(page.wait(f"{chat}.1", now))
    tell(f"news, {chats} chats: a line in a chat after a rest", f"{statistics.median(rested):.0f} ms, at most {max(rested):.0f} ms")
    for i in range(20):
        time.sleep(0.15 + random.random() / 5)
        now = time.perf_counter()
        with open(f"{roam.data}/sessions/{chat}/1/log.jsonl", "a") as f:
            f.write('{"kind":"model","model":"anthropic/test","text":"low"}\n')
        took["a line in a chat"].append(page.wait(f"{chat}.1", now))
        time.sleep(0.15 + random.random() / 5)
        now = time.perf_counter()
        for name, to, text, hears in (("what a plugin keeps", "plugin-data/chat/measured.json", str(i), "chat"), ("how a chat is", f"sessions/{chat}/1/facts.json", json.dumps({"touched": i + 1}), "sessions")):
            now = time.perf_counter()
            with open(f"{roam.data}/{to}.new", "w") as f:
                f.write(text)
            os.rename(f"{roam.data}/{to}.new", f"{roam.data}/{to}")
            took[name].append(page.wait(hears, now))
            time.sleep(0.15)
    for name, all in took.items():
        tell(f"news, {chats} chats: {name}", f"{statistics.median(all):.0f} ms, at most {max(all):.0f} ms")
    tries = []
    size = 0
    for _ in range(5):
        now = time.perf_counter()
        size = len(roam.ask("GET", "/api/sessions")[1])
        tries.append((time.perf_counter() - now) * 1000)
    tell(f"news, {chats} chats: the list of chats", f"{statistics.median(tries):.0f} ms, {size / 1000:.0f} kB")
    page.close()


# ---- On a phone

# Notes when something is on the page for the first time, painted.
WATCH = """
globalThis.came = {}
globalThis.wants = { something: 'main a, main button, main textarea', chats: '.list a, .home a[href^="#1"]', whole: '.dock a' }
const look = () => { for (const [name, what] of Object.entries(wants)) if (!(name in came)) { const el = document.querySelector(what); if (el?.getClientRects().length) came[name] = performance.now() } requestAnimationFrame(look) }
requestAnimationFrame(look)
"""


def phone(roam, folder):
    page = Browser(chrome, free_port(), folder)
    page.screen(390, 844)
    page.send("Network.enable")
    page.send("Page.navigate", url=f"{roam.url}/?token={roam.token}")
    page.until("!!document.querySelector('main a, main button')", "the page after signing in", 90)
    time.sleep(2)
    return page


def slow(page, on):
    page.send("Network.emulateNetworkConditions", offline=False, latency=150 if on else 0, downloadThroughput=200_000 if on else -1, uploadThroughput=90_000 if on else -1)
    page.send("Emulation.setCPUThrottlingRate", rate=4 if on else 1)


def first_load(roam, chats):
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        page = phone(roam, folder)
        page.send("Page.addScriptToEvaluateOnNewDocument", source=WATCH)
        for name in ("first", "again"):
            if name == "first":
                page.send("Network.clearBrowserCache")
            page.run("sessionStorage.clear()")
            page.send("Page.navigate", url="about:blank")
            slow(page, True)
            page.send("Page.navigate", url=roam.url)
            page.until("globalThis.came?.something", "something on the page", 400)
            shown = page.run("came.something")
            count = "(() => { const all = [...performance.getEntriesByType('navigation'), ...performance.getEntriesByType('resource')]%s; return [all.length, all.reduce((sum, r) => sum + r.transferSize, 0)] })()"
            early = page.run(count % ".filter((r) => r.responseEnd && r.responseEnd <= came.something)")
            time.sleep(8)
            all = page.run(count % "")
            came = page.run("came")
            tell(f"page, {chats} chats, {name} time: something shows after", f"{shown / 1000:.2f} s, {early[0]} requests, {early[1] / 1000:.0f} kB")
            tell(f"page, {chats} chats, {name} time: the chats show after", f"{came.get('chats', float('inf')) / 1000:.2f} s, and in all {all[0]} requests, {all[1] / 1000:.0f} kB")
            slow(page, False)
        page.program.terminate()
        page.program.wait()


def busy(page, name, act):
    """How much of the time the page had something to do meanwhile, and for how long at a stretch. For 50 ms and more a finger notices it."""
    page.run("globalThis.long_ = []; globalThis.sees_ ??= new PerformanceObserver((l) => long_.push(...l.getEntries().map((e) => e.duration))).observe({ type: 'longtask' }) ?? true")
    page.send("Performance.enable")
    spent = lambda: next(m["value"] for m in page.send("Performance.getMetrics")["metrics"] if m["name"] == "TaskDuration")
    before, since = spent(), time.time()
    act()
    share = (spent() - before) / (time.time() - since)
    all = page.run("long_")
    tell(name, f"{share * 100:.0f}% busy, {len(all)} times for 50 ms or more, the longest {max(all, default=0):.0f} ms")


def long_chat(roam):
    chat, other = roam.chats[0], roam.chats[1]
    log = f"{roam.data}/sessions/{chat}/1/log.jsonl"
    fill(log, args.messages, 1)
    tell("long: the log", f"{os.path.getsize(log) / 1e6:.0f} MB")
    with open(log) as f:
        far = next(i for i, line in enumerate(f) if '"text":"Question 40:' in line)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        page = phone(roam, folder)
        shows = lambda text: f"[...document.querySelectorAll('#log .turn')].some((el) => el.textContent.includes({json.dumps(text)}) && el.getBoundingClientRect().height)"
        opened = lambda to, text: page.run(f"new Promise((done) => {{ const from = performance.now(); location.hash = {json.dumps(to)}; const look = () => ({shows(text)}) ? requestAnimationFrame(() => done(performance.now() - from)) : performance.now() - from > 120000 ? done(Infinity) : requestAnimationFrame(look); look() }})")
        last = f"Answer {args.messages // 2 - 1}:"
        page.send("Emulation.setCPUThrottlingRate", rate=4)
        tries = {"opening it": [], "a short chat": [], "back to Home": []}
        for i in range(3):
            tries["opening it"].append(opened(chat, last))
            time.sleep(1)
            tries["a short chat"].append(opened(other, "Answer 1:"))
            time.sleep(1)
            tries["back to Home"].append(page.run("new Promise((done) => { const from = performance.now(); location.hash = ''; const look = () => document.querySelector('.home') ? requestAnimationFrame(() => done(performance.now() - from)) : requestAnimationFrame(look); look() })"))
            time.sleep(1)
        for name, all in tries.items():
            tell(f"long: {name}", f"{statistics.median(all):.0f} ms")
        tell("long: a far message by its address", f"{opened(f'{chat}/m/{far}', 'Question 40:'):.0f} ms")
        time.sleep(2)
        opened(other, "Answer 1:")
        opened(chat, last)
        time.sleep(2)
        def back():
            for _ in range(40):
                page.run("(document.getElementById('log').scrollTop -= 700, new Promise((go) => setTimeout(go, 100)))")

        busy(page, "long: 28,000 pixels back in 4 s", back)
        page.run("(() => { const l = document.getElementById('log'); l.scrollTop = l.scrollHeight })()")
        time.sleep(1)

        def answer():
            # An agent opens the file for each event. The system tells of a change once it is closed.
            def put(**e):
                with open(log, "a") as f:
                    f.write(json.dumps(e) + "\n")
            put(kind="user", text="Go on", by={"kind": "person", "id": "1", "name": "Owner"}, at=int(time.time() * 1000))
            for i in range(50):
                put(kind="delta", text=" ".join(WORDS[:8]) + " ")
                time.sleep(0.1)

        busy(page, "long: an answer coming in for 5 s", answer)
        page.press(".write")
        page.until("document.activeElement.matches('textarea')", "the field")
        keys = page.run("""(async () => { const out = []; const el = document.activeElement
          for (const letter of 'How are the numbers of today?') { const from = performance.now(); el.setRangeText(letter, el.value.length, el.value.length, 'end'); el.dispatchEvent(new InputEvent('input', { bubbles: true })); out.push(performance.now() - from); await new Promise((go) => setTimeout(go, 60)) }
          return out })()""")
        tell("long: a letter typed", f"{statistics.median(keys):.0f} ms, at most {max(keys):.0f} ms")
        page.program.terminate()
        page.program.wait()


for count in [int(n) for n in args.chats.split(",")]:
    roam = Roam(count)
    try:
        if "idle" in what:
            idle(roam, count)
        if "news" in what:
            news(roam, count)
        if "page" in what and chrome:
            first_load(roam, count)
    finally:
        roam.end()
if "long" in what and chrome:
    roam = Roam(3)
    try:
        long_chat(roam)
    finally:
        roam.end()
