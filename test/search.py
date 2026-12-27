"""Finds messages as a person does and opens them, and uses the figures of a chat, for test/search.sh.

search.py CHROME PORT URL TOKEN LONG AWAY: ids of a long chat and of one in the archive.
"""
import json, sys, tempfile, time
from chrome import Browser

chrome, port, url, token, long_one, away = sys.argv[1:7]


def want(ok, what, got=""):
    if not ok:
        sys.exit(f"FAIL ({what}): {got}")


def fits(what):
    want(not page.run("document.documentElement.scrollWidth > innerWidth"), f"{what} scrolls sideways")


with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
    page = Browser(chrome, port, folder)
    try:
        page.send("Emulation.setDeviceMetricsOverride", width=390, height=800, deviceScaleFactor=1, mobile=True)
        page.send("Emulation.setTouchEmulationEnabled", enabled=True)
        page.send("Page.navigate", url=f"{url}/?token={token}")
        # The command menu has messages under what it finds itself, and Enter takes the marked one.
        page.until("!!document.querySelector('[runs=open]')", "the page")
        page.run("document.querySelector('.command-menu, button[hidden][runs=open]').click()")
        page.until("!!document.querySelector('#command-find')", "the menu")
        page.run("document.querySelector('#command-find').focus()")
        page.write("question 3 thoi")
        page.until("document.querySelector('.message-hit b')?.textContent === 'Question'", "a message while it is typed")
        want(page.run("document.querySelectorAll('.command-found [aria-selected]').length") == 1, "one is marked")
        fits("the menu")
        for kind in ("keyDown", "keyUp"):
            page.send("Input.dispatchKeyEvent", type=kind, key="Enter", code="Enter", windowsVirtualKeyCode=13)
        page.until(f"location.hash.startsWith('#{long_one}.1/m/') && !document.querySelector('dialog[open]')", "it opens its chat")
        # Far up in a long chat, which draws only its end at first.
        page.until("[...document.querySelectorAll('.log .user')].some((el) => { const r = el.getBoundingClientRect(); return el.textContent.includes('Question 3 thời') && r.top > 0 && r.bottom < innerHeight })", "at that message")
        # The page with all of them, and one in the archive, which can be read and restored.
        page.run("location.hash = '-/search/' + encodeURIComponent('cất đi')")
        page.press(".message-hit")
        page.until(f"location.hash.startsWith('#{away}.1/m/')", "a chat in the archive")
        page.until("!!document.querySelector('.put-away button')", "it says where it is")
        want(not page.run("!!document.querySelector('#message')"), "nobody can write in it")
        fits("the chat")
        page.press(".put-away button")
        page.until("!!document.querySelector('.composer')", "it is restored")
        # What the chat holds, and shortening it from the message box.
        page.run("document.querySelector('[runs=figures]').click()")
        page.until("/of 200K tokens/.test(document.querySelector('.context-sheet')?.innerText)", "the figures")
        fits("the sheet")
        time.sleep(0.5)  # a press right after a redraw can miss
        page.press(".context-sheet header button")
        page.until("!document.querySelector('.context-sheet')", "the sheet closes")
        page.press(".write")
        page.write("/compact the till")
        page.until("/the till/.test(document.querySelector('[takes-send]')?.innerText)", "the command")
        time.sleep(0.5)
        page.press(".composer [type=submit], .composer button:not([type=button])")
        page.until("/Summed up/.test(document.querySelector('.log')?.innerText)", "Send does it")
        want(not page.run("document.querySelector('.log').innerText.includes('/compact')"), "it is no message")
        page.run("location.hash += '/-/steps'") if "/m/" not in page.run("location.hash") else page.run(f"location.hash = '{away}/-/steps'")
        page.until("/Was summed up/.test(document.querySelector('.model-steps')?.innerText)", "the steps")
        fits("the steps")
        want(not page.errors, "errors on the page", page.errors)
    finally:
        page.program.terminate()
        page.program.wait()
