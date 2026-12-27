"""Uses the page of plugins, the switches for tools, what new chats start with and the theme in a headless Chrome, for test/control.sh.

control.py CHROME PORT URL TOKEN PROJECT REPO DATA. SHOTS names a folder for pictures of each at both sizes, light and dark.
"""
import base64, json, os, subprocess, sys, tempfile, time, urllib.request
from chrome import Browser

chrome, port, url, token, project, repo, data = sys.argv[1:8]
shots = os.environ.get("SHOTS")


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def ask(method, body=None):
    asked = urllib.request.Request(f"{url}/api/ask/{method}", data=json.dumps(body).encode(), headers={"Cookie": f"roam={token}", "X-Roam": "1", "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(asked))


def plugin(name):
    return next((p for p in ask("control/list")["plugins"] if p["name"] == name), None)


def looks(name):
    """At both sizes, light and dark, and nothing scrolls sideways."""
    for wide, high in ((1280, 900), (390, 844)):
        page.screen(wide, high)
        page.until(f"innerWidth === {wide}", "the size")
        time.sleep(0.4)
        side = page.run("[document.documentElement, ...document.querySelectorAll('.view, .pane, dialog')].filter((e) => e.scrollWidth > e.clientWidth).map((e) => e.className || e.tagName).join()")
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
    page.until(f"(document.querySelector({json.dumps(what)})?.textContent ?? '').includes({json.dumps(words)})", name, 120)


def press(what):
    page.until(f"!!document.querySelector({json.dumps(what)})", f"{what} to press")
    page.run(f"document.querySelector({json.dumps(what)}).scrollIntoView({{ block: 'center' }})")
    page.press(what)


def git(*words):
    subprocess.run(["git", "-C", repo, "-c", "user.name=Ann", "-c", "user.email=ann@example.com", *words], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


page = Browser(chrome, port, tempfile.mkdtemp())
page.screen(390, 844)
page.send("Page.navigate", url=f"{url}/?token={token}")
page.until("!!document.querySelector('main a, main button')", "the page after signing in")

# The list. A press on a switch turns one off, and says first what can't be without it.
go("-/plugins", ".plugins .plugin")
looks("list")
SWITCH = "input[data-value^=\"%s \"]"
press(SWITCH % "inbox")
page.until("document.querySelector('input[data-value=\"inbox off\"]:not(:checked)') !== null", "Inbox is off")
page.until("!document.querySelector('.dock [aria-label^=Inbox]')", "and gone from the bar at once")
want(plugin("inbox")["state"] == "off", "Roam says the same")
press(SWITCH % "inbox")
page.until("document.querySelector('.dock [aria-label^=Inbox]') !== null", "Inbox is back")
press(SWITCH % "chats")
says("dialog", "Sidebar can't work without it", "who needs it is said first")
looks("others")
press("dialog button.primary")
page.until("!document.querySelector('dialog') && document.querySelectorAll('input[data-value$=\" off\"]').length === 2", "both are off")
press(SWITCH % "sidebar")
says("dialog", "It can't work without Chats and projects", "and what it needs")
press("dialog button.primary")
page.until("!document.querySelector('dialog') && !document.querySelector('input[data-value$=\" off\"]')", "both are on")

# One of others: what it is, before anything of it runs, and then its page.
press("button[on-click=add]")
page.until("!!document.querySelector('dialog input[name=source]')", "a field for the address")
page.run("document.querySelector('dialog input[name=source]').focus()")
page.write(f"file://{repo}#good")
press("dialog form button.primary")
says("dialog", "It runs as you", "what it is")
want(plugin("ann.clock") is None, "nothing is there before the yes")
looks("install")
press("dialog button[on-click=install]")
page.until("[...document.querySelectorAll('.plugin .name')].some((n) => n.textContent === 'Clock') && !document.querySelector('.how')", "it is installed", 180)
looks("sources")
go("-/plugins/ann.clock", ".about")
says(".about", "Reads the time.", "its README")

# An update of it, seen first.
git("checkout", "-q", "good")
with open(f"{repo}/plugins/clock/README.md", "a") as f:
    f.write("\nIt can ring too.\n")
git("commit", "-qam", "Say that it rings")
go("-/plugins", ".plugins .plugin")
press("button[on-click=check]")
press("button[on-click=see-update]")
says("dialog", "Say that it rings", "what is new")
looks("update")
press("dialog button.primary")
page.until("!document.querySelector('dialog') && !document.querySelector('button[on-click=see-update]')", "it is up to date", 180)
go("-/plugins/ann.clock", ".about")
says(".about", "It can ring too.", "the new README")

# A copy of one of Roam's, changed, applied and given back.
go("-/plugins/inbox", "button[on-click=edit]")
press("button[on-click=edit]")
page.until("!!document.querySelector('button[on-click=apply]')", "a copy that isn't live")
with open(f"{data}/plugins/inbox/page/inbox.blood", "a") as f:
    f.write("// mine\n")
press("button[on-click=apply]")
page.until("!!document.querySelector('button[on-click=undo]') && !document.querySelector('button[on-click=apply]')", "it is live", 180)
want(plugin("inbox")["uses_own"], "and in use")
# It is live before the job is over, which still looks how the page draws it.
while ask("control/list")["doing"]:
    time.sleep(0.1)
with open(f"{data}/plugins/inbox/page/inbox.blood", "a") as f:
    f.write("broken\n")
page.send("Page.reload")
page.until("!!document.querySelector('button[on-click=apply]')", "a source that changed can be applied")
says(".view", "page/inbox.blood", "which files")
looks("changed")
time.sleep(0.5)
press("button[on-click=apply]")
says(".wrong", "Inbox wasn't applied", "why it wasn't")
press(".wrong summary")
looks("wrong")
press("button[on-click=undo]")
page.until("!document.querySelector('button[on-click=undo]')", "Roam's is back")

# Tools of agents and what new chats start with, in the settings of a place.
go(f"{project}/-/place", ".tools-here")
press("input[data-value='bash on']")
page.until("document.querySelector(\"input[data-value='bash off']:not(:checked)\") !== null", "a tool is off")
want([t for t in ask("control/tools", {"at": project})["sets"][0]["tools"] if t["name"] == "bash"][0]["on"] is False, "Roam says the same")
page.run("document.querySelector('.set summary').click()")
looks("place")
press("input[data-value='bash off']")
page.until("document.querySelector(\"input[data-value='bash on']:checked\") !== null", "and on")
page.run("(() => { const s = document.getElementById('default-model'); s.value = 'anthropic/test'; s.dispatchEvent(new Event('change', { bubbles: true })) })()")
page.until("!!document.getElementById('default-level')", "a model of its own")
want(ask("chats/defaults", {"at": project})["own"]["model"] == "anthropic/test", "is kept")
page.run("(() => { const s = document.getElementById('default-folder'); s.value = '/nowhere/at/all'; s.dispatchEvent(new Event('change', { bubbles: true })) })()")
says(".holds", "There is no folder /nowhere/at/all", "a folder that isn't there")
folder = os.path.dirname(data)
page.run(f"(() => {{ const s = document.getElementById('default-folder'); s.value = {json.dumps(folder)}; s.dispatchEvent(new Event('change', {{ bubbles: true }})) }})()")
go(project, ".where-to")
says(".where-to", folder, "where a chat begins says the folder")

# The model that is set for the place is there too. Another one that is picked is only for the next chat.
ask("chats/set-defaults", {"at": project, "model": "anthropic/small", "level": "off"})
BUTTON = ".below button[runs=model]"
says(BUTTON, "Small", "the model that is set")
for model, name in (("anthropic/test", "Test"), ("anthropic/small", "Small")):
    if name == "Test":
        press(BUTTON)
        press("dialog button[data-value='anthropic/test']")
        says(BUTTON, "Test", "the one that was picked")
        page.run("document.querySelector('dialog')?.close()")
        page.until("!document.querySelector('dialog')", "the list closes")
    page.run("document.getElementById('message').focus()")
    page.write("Good morning")
    page.until("!document.querySelector('.send').disabled", "Send")
    press(".send")
    page.until(f"!location.hash.includes({json.dumps(project)}) && !!document.querySelector('.composer')", "the new chat")
    says(BUTTON, name, "the chat has it")
    chat = page.run("location.hash.slice(1)")
    go(project, ".where-to")
    says(BUTTON, "Small", "and the next one has what is set")
want(json.loads(urllib.request.urlopen(urllib.request.Request(f"{url}/api/choice", headers={"Cookie": f"roam={token}"})).read())["model"] != "anthropic/small", "what was used last elsewhere stays")

# A chat has the switches next to it, and nothing about new chats.
go(f"{chat}/-/place", ".tools-here")
want(not page.run("!!document.getElementById('default-model')"), "no chat starts in a chat")
looks("chat")

# The theme, also right after a reload.
go("-/preferences", "#theme")
looks("preferences")
# This computer can be dark itself.
page.send("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": "light"}])
page.run("(() => { const s = document.getElementById('theme'); s.value = 'dark'; s.dispatchEvent(new Event('change', { bubbles: true })) })()")
DARK = "getComputedStyle(document.documentElement).backgroundColor === 'rgb(11, 11, 12)'"
page.until(DARK, "the page is dark")
page.send("Page.reload")
page.until("document.querySelector('meta[name=color-scheme]')?.content === 'dark'", "it begins dark")
page.until(DARK, "and stays so")
want(not page.errors, "nothing broke on the page", page.errors)
page.program.terminate()
