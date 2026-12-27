"""Uses the pages of MCP servers in a headless Chrome, for test/mcp.sh.

mcp.py CHROME PORT URL TOKEN CHAT SERVER PROGRAM: a chat of a folder with an mcp.json, the address of the stand-in server and the command that starts it.
SHOTS names a folder for pictures of each page at both sizes, light and dark.
"""
import base64, json, os, sys, tempfile, time, urllib.request
from chrome import Browser

chrome, port, url, token, chat, server, program = sys.argv[1:8]
shots = os.environ.get("SHOTS")


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def ask(method, body=None):
    asked = urllib.request.Request(f"{url}/api/ask/{method}", data=json.dumps(body).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1", "X-Roam-At": chat, "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(asked))


def looks(name):
    """At both sizes, light and dark, and nothing scrolls sideways."""
    for wide, high in ((1280, 900), (390, 844)):
        page.screen(wide, high)
        page.until(f"innerWidth === {wide}", "the size")
        time.sleep(0.4)
        side = page.run("[document.documentElement, ...document.querySelectorAll('.view, .pane, .thing, dialog, .mcp')].filter((e) => e.scrollWidth > e.clientWidth).map((e) => e.className || e.tagName).join()")
        want(not side, f"{name} doesn't scroll sideways at {wide}", side)
        for mode in ("light", "dark") if shots else ():
            page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": mode}])
            time.sleep(0.4)
            os.makedirs(shots, exist_ok=True)
            with open(f"{shots}/{name}-{wide}-{mode}.png", "wb") as f:
                f.write(base64.b64decode(page.send("Page.captureScreenshot", format="png")["data"]))
    page.send("Emulation.setEmulatedMedia", features=[])


def go(to, there):
    page.run(f"location.hash = {json.dumps(to)}")
    page.until(f"!!document.querySelector({json.dumps(there)})", f"the page {to}")


def says(what, words, name):
    page.until(f"(document.querySelector({json.dumps(what)})?.textContent ?? '').includes({json.dumps(words)})", name, 60)


def press(what):
    page.until(f"!!document.querySelector({json.dumps(what)})", f"{what} to press")
    page.run(f"document.querySelector({json.dumps(what)}).scrollIntoView({{ block: 'center' }})")
    page.press(what)


def fill(what, words):
    page.until(f"!!document.querySelector({json.dumps(what)})", f"{what} to write in")
    page.run(f"document.querySelector({json.dumps(what)}).focus()")
    page.write(words)


def add(way):
    go(f"{chat}/-/place", ".holds button[on-click=new]")
    time.sleep(0.6)
    press(".holds button[on-click=new]")
    time.sleep(0.6)
    press("dialog button[data-value='mcp/server']")
    fill(".mcp-new input[name=way]", way)


page = Browser(chrome, port, tempfile.mkdtemp())
page.screen(390, 844)
page.send("Page.navigate", url=f"{url}/?token={token}")
page.until("!!document.querySelector('main a, main button')", "the page after signing in")

# A program: one field for how it is reached, and a name that comes by itself.
add(program)
says(".mcp-new .note", "Starts a program", "what a command does is said")
page.until("document.querySelector('.mcp-new input[name=name]').placeholder === 'env' || document.querySelector('.mcp-new input[name=name]').placeholder.length > 0", "a name for it")
looks("new")
fill(".mcp-new input[name=name]", "Shop tools")
press(".mcp-new button.primary")
page.until("location.hash.includes('/t/') && document.querySelectorAll('.mcp .rows li').length > 3", "its page, with its tools")
says(".mcp", "Add numbers", "a tool by its title")
want(not page.run("!!document.querySelector('.mcp [on-click=all]')"), "eight tools need no button for more")
looks("server")

# A key: what was typed is gone at once, and only its name stays.
fill(".mcp input[name=name]", "API_KEY")
fill(".mcp input[name=value]", "s3cret-page")
press(".mcp form.line button")
says(".mcp .who", "API_KEY", "the key's name")
page.until("document.querySelector('.mcp input[name=value]').value === ''", "an empty field again")
want("s3cret-page" not in page.run("document.documentElement.outerHTML + JSON.stringify({ ...sessionStorage }) + JSON.stringify({ ...localStorage })"), "the key is nowhere on the page")
press(".mcp [on-click=drop-key]")
page.until("!document.querySelector('.mcp .who')", "and gone again")

# One that can't be reached says why, and what was really said a press away.
add("http://127.0.0.1:1/mcp")
want(page.until("document.querySelector('.mcp-new input[name=name]').placeholder", "a name") == "127.0.0.1", "the name of an address")
press(".mcp-new button.primary")
says(".mcp-wrong", "can't be reached", "why it doesn't work")
press(".mcp-wrong summary")
page.until("document.querySelector('.mcp-wrong pre').offsetHeight > 0", "the details")
looks("failed")

# Signing in: Roam asks for the page, the person opens it, and is back.
add(f"{server}/auth/mcp")
fill(".mcp-new input[name=name]", "Notes")
press(".mcp-new button.primary")
says(".mcp .needs", "waits for you to sign in", "it asks for a person")
looks("sign-in")
press(".mcp [on-click=sign-in]")
page.until("!!document.querySelector('.mcp a.primary')", "the way to the page")
looks("sign-in-open")
to = page.run("document.querySelector('.mcp a.primary').href")
want(to.startswith(server) and page.run("document.querySelector('.mcp a.primary').target") == "_blank", "it opens elsewhere", to)
other = page.tab()
other.screen(390, 844)
other.send("Page.navigate", url=to)
other.until("document.querySelector('h1')?.textContent === 'You are signed in to Notes'", "the page after it")
if shots:
    with open(f"{shots}/returned-390.png", "wb") as f:
        f.write(base64.b64decode(other.send("Page.captureScreenshot", format="png")["data"]))
want(other.run("document.querySelector('a').getAttribute('href')").startswith(f"/#{chat}/t/"), "the way back")
page.until("!document.querySelector('.mcp .needs') && !!document.querySelector('.mcp [on-click=sign-out]')", "the first page has it without a reload")
says(".mcp", "Add numbers", "its tools")
looks("signed-in")
press(".mcp [on-click=sign-out]")
says(".mcp .needs", "waits for you to sign in", "signed out")

# Another address in place.
go(f"{chat}/-/place", ".holds .entry")
looks("place")

# The files: what runs in this chat, what was left out, and the project's file that is there and off.
files = ask("mcp/files", {})["thing"]
go(f"{chat}/t/{files}", ".mcp input[role=switch]")
says(".mcp", "it is there", "the project's file is there")
page.until("[...document.querySelectorAll('.mcp summary small')].some((s) => s.textContent === '8 tools')", "a server of a file")
says(".mcp", "Left out:", "and why one isn't")
looks("files")
press(".mcp input[on-change=project]")
page.until("document.querySelector('.mcp input[on-change=project]').checked && document.querySelector('.mcp').textContent.includes('shop')", "the project's servers come")
want(ask("mcp/files", {})["project"] is True, "Roam says the same")
want(not page.errors, "nothing broke on the page", page.errors)
page.program.terminate()
