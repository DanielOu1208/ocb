"""A stand-in for the OpenCode server that always tells the same story.

usage: python3 -I fake_server.py STATE_DIR [--turns N] [--rate DELTAS_PER_SECOND] [--hang PATH_PART] [--chats FILE]

Writes STATE_DIR/opencode/service.json, so a client started with XDG_STATE_HOME=STATE_DIR finds it.
A prompt streams a fixed reply. Every request that changes something is logged to STATE_DIR/requests.jsonl.

FILE holds an object of chats by session ID, each a list of messages, oldest first. While the file
STATE_DIR/earlier says "fail", a page of earlier messages is refused, and while it says "wait" it is late.
"""
import argparse, base64, json, os, queue, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
from urllib.parse import urlparse, parse_qs

ap = argparse.ArgumentParser()
ap.add_argument("state"); ap.add_argument("--turns", type=int, default=33)
ap.add_argument("--rate", type=float, default=100); ap.add_argument("--hang", default="")
ap.add_argument("--delay-models", type=float, default=0); ap.add_argument("--chats", default="")
A = ap.parse_args()
PASSWORD = "bench-password"
AUTH = "Basic " + base64.b64encode(f"opencode:{PASSWORD}".encode()).decode()
SID = "ses_bench"
MODEL = {"id": "glm-bench", "providerID": "bench", "variant": "default"}
T0 = 1767225600000

SECTION = """## Part {n}: how a hash map finds things

A **hash map** turns a key into a *number*, then uses `hash(key) % size` to pick a bucket. That is why lookups stay fast even when the map holds millions of entries — 漢字 and émoji included.

- Buckets hold the entries that landed together
- A `load factor` near 0.75 triggers a resize
- Collisions are resolved by [chaining](https://example.com/chaining) or probing

| Operation | Average | Worst |
|---|---|---|
| get | O(1) | O(n) |
| `set` | O(1) | O(n) |

```ts
class HashMap<V> {{
  private buckets: [string, V][][] = Array.from({{ length: 16 }}, () => [])
  get(key: string): V | undefined {{
    // walk the bucket until the key matches
    return this.buckets[hash(key) % 16].find(([k]) => k === key)?.[1]
  }}
}}
```

1. Hash the key
2. Find the bucket
3. Compare keys until one matches

"""
REPLY = "".join(SECTION.format(n=i + 1) for i in range(12))
PATCH = "--- a/src/map.ts\n+++ b/src/map.ts\n@@ -1,6 +1,7 @@\n import { hash } from './hash'\n \n-export const SIZE = 8\n+export const SIZE = 16\n+export const LOAD = 0.75\n \n export function slot(key: string) {\n   return hash(key) % SIZE\n"


def tool(key, name, args, out, meta=None):
    return {"type": "tool", "id": key, "name": name, "executed": False, "time": {"created": T0, "ran": T0, "completed": T0 + 5},
            "state": {"status": "completed", "input": args, "content": [{"type": "text", "text": out}], "metadata": meta or {"truncated": False}}}


EDIT = {"files": [{"file": "src/map.ts", "patch": PATCH, "status": "modified", "additions": 2, "deletions": 1}], "truncated": False}


def history():
    out = []
    for n in range(A.turns):
        t = T0 + n * 20000
        a = lambda k, content, **kw: {"id": f"msg_{n:05d}_{k}", "type": "assistant", "agent": "build", "model": MODEL, "content": content, "finish": "stop" if k == 4 else "tool-calls", "cost": 0,
                                      "time": {"created": t + k * 1000, "completed": t + k * 1000 + 900},
                                      "tokens": {"input": 60, "output": 40, "reasoning": 30, "cache": {"read": 14000 + n * 100, "write": 0}}}
        out.append({"id": f"msg_{n:05d}_0", "type": "user", "text": f"Prompt {n}: make the map bigger, then run the tests and tell me what changed.", "time": {"created": t}})
        out.append(a(1, [{"type": "reasoning", "text": "Let me read the file before changing it."}, tool(f"c{n}a", "read", {"path": "src/map.ts"}, "1: export const SIZE = 8")]))
        out.append(a(2, [tool(f"c{n}b", "edit", {"path": "src/map.ts", "oldString": "8", "newString": "16"}, "Edited src/map.ts", EDIT)]))
        out.append(a(3, [tool(f"c{n}c", "shell", {"command": "bun test"}, "\n".join(f"(pass) case {i}" for i in range(14)))]))
        out.append(a(4, [{"type": "text", "text": SECTION.format(n=n + 1)}]))
        out.append({"id": f"msg_{n:05d}_5", "type": "idle", "outcome": "succeeded", "time": {"created": t + 5000}})
    return out


CHATS = {**(json.load(open(A.chats)) if A.chats else {}), SID: history()}
MODELS = [{"id": "glm-bench", "providerID": "bench", "name": "GLM Bench", "type": "chat", "enabled": True, "limit": {"context": 1048576, "output": 65536}}]
for i in range(463):
    MODELS.append({"id": f"vendor-{i % 40}/model-{i}", "modelID": f"vendor-{i % 40}/model-{i}", "providerID": f"provider-{i % 9}", "type": "chat", "family": f"family-{i % 30}",
                   "name": f"Model {i}", "compatibility": {"supportsSystemUpdates": True}, "package": "@opencode/ai/providers/openrouter", "settings": {"baseURL": "https://example.com/api/v1"},
                   "headers": {"HTTP-Referer": "https://example.com/", "X-Title": "bench"},
                   "capabilities": {"tools": True, "input": ["text", "image"], "output": ["text"], "temperature": True},
                   "variants": [{"id": v, "settings": {"reasoning": {"effort": v}}} for v in ("none", "low", "medium", "high")],
                   "time": {"released": T0}, "cost": [{"input": 0.03, "output": 0.14, "cache": {"read": 0.001, "write": 0}}], "status": "active", "enabled": True,
                   "limit": {"context": 1048576, "input": 983040, "output": 65536}})
STARTED = time.time()
listeners, lock, seq = [], threading.Lock(), [0]


def emit(kind, data, created=None):
    with lock:
        seq[0] += 1
        body = {"id": f"evt_{seq[0]:08d}", "created": created or int(time.time() * 1000), "type": kind, "location": {"directory": os.getcwd()}, "data": data}
        for q in listeners: q.put("data: " + json.dumps(body, ensure_ascii=False) + "\n\n")


def page(sid, order, limit, cursor):
    """A page of a chat and where the next one starts, or nothing when it cannot be had."""
    if cursor:
        order, _, start = cursor.partition(".")
        while earlier() == "wait": time.sleep(.01)
        if earlier() == "fail": return None
    ms = CHATS.get(sid, [])
    ms = ms[::-1] if order == "desc" else ms
    start = int(start) if cursor else 0
    end = start + limit
    return {"data": ms[start:end], "cursor": {"next": f"{order}.{end}"} if end < len(ms) else {}}


def earlier():
    try: return open(os.path.join(A.state, "earlier")).read().strip()
    except OSError: return ""


def turn(sid, text, n=[0]):
    n[0] += 1
    m = f"msg_live{n[0]}"
    d = lambda **kw: {"sessionID": sid, "assistantMessageID": m, **kw}
    emit("session.inbox.enqueued", {"sessionID": sid, "inboxID": m + "u", "item": {"type": "user", "payload": {"text": text}, "delivery": "steer"}})
    emit("session.execution.started", {"sessionID": sid})
    emit("session.inbox.delivered", {"sessionID": sid, "inboxID": m + "u"})
    emit("session.step.started", d(agent="build", model=MODEL, started=int(time.time() * 1000)))
    if "ask me" in text:
        emit("form.created", {"form": {"id": "frm_1", "sessionID": sid, "title": "Pick a colour", "fields": [
            {"key": "colour", "type": "string", "title": "Colour", "description": "Which colour should the button be?", "required": True, "custom": True,
             "options": [{"value": "red", "label": "Red", "description": "Like blood"}, {"value": "blue", "label": "Blue"}]},
            {"key": "sizes", "type": "multiselect", "title": "Sizes", "options": [{"value": "s", "label": "Small"}, {"value": "l", "label": "Large"}]},
            {"key": "ok", "type": "boolean", "title": "Ship it?"}]}})
        return
    if "permission" in text:
        emit("permission.asked", {"id": "per_1", "sessionID": sid, "action": "shell", "resources": ["rm -rf build"], "save": ["rm *"]})
        return
    emit("session.reasoning.started", d(ordinal=0))
    for w in ("Thinking about ", "how to explain ", "this clearly."): emit("session.reasoning.delta", d(ordinal=0, delta=w)); time.sleep(1 / A.rate)
    emit("session.reasoning.ended", d(ordinal=0, text="Thinking about how to explain this clearly."))
    emit("session.tool.input.started", d(id="live_edit", name="edit"))
    emit("session.tool.called", d(id="live_edit", input={"path": "src/map.ts"}, executed=False))
    emit("session.tool.success", d(id="live_edit", content=[{"type": "text", "text": "Edited"}], metadata=EDIT, executed=False))
    emit("session.text.started", d(ordinal=0))
    for i in range(0, len(REPLY), 12):
        emit("session.text.delta", d(ordinal=0, delta=REPLY[i:i + 12])); time.sleep(1 / A.rate)
    emit("session.text.ended", d(ordinal=0, text=REPLY))
    emit("session.step.ended", d(finish="stop", tokens={"input": 52, "output": 900, "reasoning": 30, "cache": {"read": 15000, "write": 0}}, cost=0))
    emit("session.execution.succeeded", {"sessionID": sid})


# What the event stream of OpenCode 2.6.6 takes as "types". It refuses the stream for any other name.
PUBLIC = set("""
agent.updated artifact.updated command.updated config.updated credential.switched credential.updated experimental.job.updated experimental.mcp.event
experimental.push.updated filesystem.changed form.cancelled form.created form.replied installation.update-available installation.updated
integration.updated location.shutdown mcp.resources.changed mcp.status.changed model.updated permission.asked permission.replied plugin.updated
project.updated provider.updated pty.created pty.deleted pty.exited pty.updated reference.updated session.agent.selected session.archived
session.asset.added session.asset.removed session.asset.updated session.compaction.delta session.compaction.ended session.compaction.failed
session.compaction.started session.created session.deleted session.execution.failed session.execution.interrupted session.execution.started
session.execution.succeeded session.forked session.idle session.inbox.cancelled session.inbox.delivered session.inbox.delivery.changed
session.inbox.enqueued session.instructions.updated session.message.content.updated session.metadata.updated session.model.selected session.moved
session.permissions session.reasoning.delta session.reasoning.ended session.reasoning.started session.renamed session.retry.scheduled
session.revert.cleared session.revert.committed session.revert.staged session.shell.ended session.shell.started session.skill.activated session.status
session.step.ended session.step.failed session.step.first-token session.step.started session.step.streamed session.synthetic session.text.delta
session.text.ended session.text.started session.tool.called session.tool.durable session.tool.failed session.tool.input.delta session.tool.input.ended
session.tool.input.started session.tool.progress session.tool.success session.unarchived session.usage.recorded session.usage.updated session.viewed
shell.created shell.deleted shell.exited skill.updated tui.command.execute tui.prompt.append tui.session.select tui.toast.show vcs.branch.updated
websearch.updated worktree.resolved worktree.updated
""".split())


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def reply(self, data, status=200):
        b = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(status); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def gate(self):
        if self.headers.get("authorization") != AUTH: self.reply({"message": "Unauthorized"}, 401); return False
        if A.hang and A.hang in self.path: time.sleep(3600)
        return True
    def do_GET(self):
        if not self.gate(): return
        u = urlparse(self.path); p = u.path; q = parse_qs(u.query)
        if p == "/api/event" and not PUBLIC.issuperset(q.get("types", [])): return self.reply({"message": "Unknown event type"}, 400)
        if p == "/api/event":
            self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            box = queue.Queue(); box.put('data: {"id":"evt_0","type":"server.connected","data":{}}\n\n')
            with lock: listeners.append(box)
            want = set(q.get("types", []))
            try:
                while True:
                    m = box.get()
                    if want and '"server.connected"' not in m and json.loads(m[6:])["type"] not in want: continue
                    self.wfile.write(m.encode()); self.wfile.flush()
            except OSError: pass
            finally:
                with lock: listeners.remove(box)
            self.close_connection = True; return
        if p == "/api/info": return self.reply({"version": "bench", "pid": os.getpid()})
        if p == "/api/model": return self.reply({"data": MODELS if time.time() - STARTED >= A.delay_models else []})
        if p == "/api/provider": return self.reply({"data": [{"id": "bench", "name": "Bench"}] + [{"id": f"provider-{i}", "name": f"Provider {i}"} for i in range(9)]})
        if p == "/api/agent": return self.reply({"data": [{"id": "build", "name": "Build", "mode": "primary", "hidden": False}, {"id": "plan", "name": "Plan", "mode": "primary", "hidden": False}]})
        if p == "/api/command": return self.reply({"data": [{"name": "review", "description": "review changes"}]})
        if p == "/api/session": return self.reply({"data": [{"id": SID, "title": "Benchmark session"}] + [{"id": s, "title": f"Chat {s}"} for s in CHATS if s != SID]})
        if p.endswith("/message"):
            found = page(p.split("/")[3], q.get("order", ["asc"])[0], int(q.get("limit", ["50"])[0]), q.get("cursor", [""])[0])
            return self.reply(found) if found else self.reply({"message": "The page of earlier messages is broken"}, 500)
        if p.startswith("/api/session/") and p.count("/") == 3: return self.reply({"data": {"id": p.split("/")[3], "title": "Benchmark session", "time": {"created": T0, "updated": T0, "busy": T0, "idle": T0 + 1}}})
        return self.reply({"data": []})
    def do_POST(self):
        n = int(self.headers.get("content-length") or 0); raw = self.rfile.read(n).decode()
        if not self.gate(): return
        with lock, open(os.path.join(A.state, "requests.jsonl"), "a") as f: f.write(json.dumps({"method": self.command, "path": self.path, "body": raw}) + "\n")
        if self.path == "/api/session": return self.reply({"data": {"id": "ses_new", "title": ""}})
        self.reply({"data": {}})
        if self.path.endswith("/prompt"): threading.Thread(target=turn, args=(self.path.split("/")[3], json.loads(raw)["text"]), daemon=True).start()
    do_DELETE = do_PATCH = do_POST


srv = ThreadingHTTPServer(("127.0.0.1", 0), H); srv.daemon_threads = True
os.makedirs(os.path.join(A.state, "opencode"), exist_ok=True)
path = os.path.join(A.state, "opencode", "service.json")
with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
    json.dump({"id": "bench", "version": "bench", "url": f"http://127.0.0.1:{srv.server_port}", "pid": os.getpid(), "password": PASSWORD}, f)
srv.serve_forever()
