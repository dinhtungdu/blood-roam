"""A stand-in for the Anthropic API, for tests without a key.

It asks for the tool calls written in the last message after "RUN ", one JSON object per line, then says it is done.
The first message with BUSY in it gets an "overloaded" error once.
"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Model(BaseHTTPRequestHandler):
    was_busy = False

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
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
        if "BUSY" in str(body["messages"][-1]["content"][-1].get("text")) and not Model.was_busy:
            Model.was_busy = True
            self.send_response(529)
            self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}')
            return
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        last = body["messages"][-1]["content"][-1]
        text = last.get("text", "")
        calls = [json.loads(l[4:]) for l in text.splitlines() if l.startswith("RUN ")]
        say = "On it." if calls else ("Done: " + str(last.get("content", text))[-200:])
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

    def send(self, event):
        self.wfile.write(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n".encode())
        self.wfile.flush()

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Model).serve_forever()
