"""A stand-in for the Anthropic API and for OpenRouter's image and classifier APIs, for tests without a key.

It asks for the tool calls written in the last message after "RUN ", one JSON object per line, then says it is done.
To "HOW MANY" it says how many messages it was given. A line "THEN" starts the calls of its next answer. Like a real model, it can only call the tools it was given then.
A tool that only scripts can call is called by a script that answers what the tool did. After "RUN! " it is called directly.
The first message with BUSY in it gets an "overloaded" error once.
"""
import base64, json, struct, sys, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def png(color, size=120):
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = (b"\0" + bytes(color) * size) * size
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


class Model(BaseHTTPRequestHandler):
    was_busy = False

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        if self.path in ("/images", "/systemone"):
            return self.media(body)
        if self.headers.get("x-api-key") != "test-key":
            self.send_response(401)
            self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"message":"bad key"}}')
            return
        # The real API wants the results first in the message right after the calls, so this does too.
        open_calls = []
        for m in body["messages"]:
            first = [b.get("tool_use_id") for b in m["content"][: len(open_calls)]]
            if first != open_calls:
                break
            open_calls = [b["id"] for b in m["content"] if b["type"] == "tool_use"]
        if open_calls:
            self.send_response(400)
            self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"message":"tool call without a result"}}')
            return
        # Too long until it was shortened.
        if "TOOLONG" in str(body["messages"][-1]) and "<summary>" not in str(body["messages"]) and "<conversation>" not in str(body["messages"]):
            self.send_response(400)
            self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"message":"prompt is too long: 213462 tokens > 200000 maximum"}}')
            return
        if "BUSY" in str(body["messages"][-1]["content"][-1].get("text")) and not Model.was_busy:
            Model.was_busy = True
            self.send_response(529)
            self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}')
            return
        last = body["messages"][-1]["content"][-1]
        text = last.get("text", "")
        # How often it answered since that message says which of its steps comes now.
        step = 0
        for m in reversed(body["messages"]):
            step += m["role"] == "assistant"
            if m["role"] == "user" and m["content"][-1]["type"] == "text":
                steps = m["content"][-1]["text"].split("\nTHEN\n")
                break
        now = steps[step] if step < len(steps) else ""
        given = [t["name"] for t in body.get("tools") or []]
        calls = [json.loads(l[4:]) for l in now.splitlines() if l.startswith("RUN ")]
        for c in calls:
            if "__" in c["name"] and c["name"] not in given and "codemode" in given:
                c["input"] = {"code": f"return await tools.{c['name']}({json.dumps(c['input'])})"}
                c["name"] = "codemode"
        lacks = [c["name"] for c in calls if step and c["name"] not in given]
        calls += [json.loads(l[5:]) for l in now.splitlines() if l.startswith("RUN! ")]
        if lacks:
            self.send_response(400)
            self.end_headers()
            self.wfile.write(json.dumps({"type": "error", "error": {"message": f"the model was not given {lacks}"}}).encode())
            return
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        if text.startswith("<conversation>"):
            calls = []
        say = f"SUMMARY of {text.count('[User]')} messages, {text.count('[Earlier summary]')} earlier." if text.startswith("<conversation>") else "On it." if calls else ("Done: " + str(last.get("content", text))[-200:])
        if text.endswith("HOW MANY") or text.endswith("HOW MANY\n</handoff>"):
            say = f"I was given {len(body['messages'])}."
        self.send({"type": "message_start", "message": {"usage": {"input_tokens": 1000, "output_tokens": 1}}})
        self.send({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
        for word in say.split(" "):
            self.send({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": word + " "}})
            time.sleep(0.05)
        for i, c in enumerate(calls, 1):
            uid = f"t{len(body['messages'])}_{i}"
            self.send({"type": "content_block_start", "index": i, "content_block": {"type": "tool_use", "id": uid, "name": c["name"], "input": {}}})
            raw = json.dumps(c["input"])
            for at in range(0, len(raw), 7):
                self.send({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": raw[at : at + 7]}})
        self.send({"type": "message_delta", "delta": {"stop_reason": "tool_use" if calls else "end_turn"}, "usage": {"output_tokens": 200}})

    def media(self, body):
        """Draws two pictures, or answers yes to every question. What it was asked is in the answer's words or numbers."""
        status, answer = 200, {}
        if self.headers.get("authorization") != "Bearer media-key":
            status, answer = 401, {"error": {"message": "bad media key"}}
        elif self.path == "/images" and "forbidden" in body["prompt"]:
            answer = {"error": {"message": "that prompt is not allowed"}, "usage": {"cost": 0.01}}
        elif self.path == "/images":
            blue = base64.b64encode(png((40, 90, 200))).decode()
            svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9" width="120" height="120"><script>parent.hacked=1</script><circle cx="4.5" cy="4.5" r="4" fill="#a3222e"/></svg>'
            answer = {"data": [{"b64_json": blue, "media_type": "image/png"}, {"b64_json": base64.b64encode(svg.encode()).decode(), "media_type": "image/svg+xml"}], "usage": {"cost": 0.04}}
        else:
            pictures = len(body["state"]) - 1 if isinstance(body["state"], list) else 0
            answers = {id: {"type": "noul", "noul": 0.5 + pictures / 4} for id in body["questions"]}
            answer = {"answers": answers, "usage": {"input_tokens": 1000, "output_tokens": 0}}
        self.send_response(status)
        self.end_headers()
        self.wfile.write(json.dumps(answer).encode())

    def send(self, event):
        self.wfile.write(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n".encode())
        self.wfile.flush()

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Model).serve_forever()
