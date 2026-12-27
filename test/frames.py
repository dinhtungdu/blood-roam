"""What runs in a frame of a page, for the tests: its own programs, over the browser's debugging port."""
import json, time, urllib.request

from chrome import Page


def frame_of(browser_port, page, seconds=30):
    """The frame that is open in a tab. It has an origin of its own, so the browser has it as another target."""
    end = time.time() + seconds
    seen = None
    while time.time() < end:
        tree = page.send("Page.getFrameTree")["frameTree"]
        own = {tree["frame"]["id"]}
        seen = page.run("[location.hash, document.querySelectorAll('iframe').length]")
        for one in json.load(urllib.request.urlopen(f"http://127.0.0.1:{browser_port}/json")):
            if one["type"] == "iframe" and one.get("parentId") in own:
                frame = Page(browser_port, one["webSocketDebuggerUrl"])
                if frame.run("Boolean(globalThis.board?.camera)"):
                    return frame
                seen.append(frame.errors + [frame.run("document.body.innerText")])
        time.sleep(0.1)
    raise SystemExit(f"FAIL: the frame did not open: {seen}")
