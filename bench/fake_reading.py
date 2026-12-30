"""A stand-in for the OpenCode server for bench/reading_test.sh: a long session, and prompts that do one thing each.

usage: python3 -I fake_reading.py STATE_DIR [--turns N]

Writes STATE_DIR/opencode/service.json, so a client started with XDG_STATE_HOME=STATE_DIR finds it. Every request that
changes something, and every one about the project's changes or a command, is logged to STATE_DIR/requests.jsonl. What a
prompt does goes by its first word: `slow`, `back`, `retry`, `fail`, `long`, `link`, `todo`, `kids`. A command goes on until
STATE_DIR/go exists.
"""
import argparse, base64, json, os, queue, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
from urllib.parse import urlparse, parse_qs

ap = argparse.ArgumentParser(); ap.add_argument("state"); ap.add_argument("--turns", type=int, default=700)
A = ap.parse_args()
PASSWORD = "reading-password"; AUTH = "Basic " + base64.b64encode(f"opencode:{PASSWORD}".encode()).decode()
SID, KID, T0 = "ses_read", "ses_kid", 1767225600000
MODEL = {"id": "work", "providerID": "test", "variant": "default"}
now = lambda: int(time.time() * 1000)
tool = lambda key, name, args, text, meta=None: {"type": "tool", "id": key, "name": name, "executed": False, "time": {"created": T0, "ran": T0, "completed": T0 + 5},
    "state": {"status": "completed", "input": args, "content": [{"type": "text", "text": text}], "metadata": meta or {}}}
PATCH = "--- a/a.txt\n+++ b/a.txt\n@@ -1,2 +1,2 @@\n-hello\n+goodbye\n world\n"
WIDE = "@@ -1,3 +1,4 @@\n const one = 1\n-const two = 2\n+const two = 22\n+const three = 3\n const last = 9\n@@ -40,2 +41,2 @@ function far() {\n   return 1\n-}\n+};\n"


def assistant(mid, t, content, **more):
    return {"id": mid, "type": "assistant", "agent": "build", "model": MODEL, "content": content, "finish": "stop", "cost": 0.0001,
            "time": {"created": t, "firstToken": t + 100, "streamed": t + 1100, "completed": t + 1200},
            "tokens": {"input": 60, "output": 40, "reasoning": 2, "cache": {"read": 180, "write": 0}}, **more}


def history():
    out = []
    for n in range(A.turns):
        t = T0 + n * 20000
        out.append({"id": f"msg_{n:05d}_0", "type": "user", "text": f"Prompt number {n} asks for something", "time": {"created": t}})
        out.append(assistant(f"msg_{n:05d}_1", t + 1000, [
            {"type": "reasoning", "text": f"**Looking at {n}**\n\nFirst the file.", "time": {"created": t, "completed": t + 59}},
            tool(f"r{n}", "read", {"path": "a.txt"}, "hello"), tool(f"e{n}", "edit", {"path": "a.txt"}, "Edited", {"files": [{"file": "a.txt", "patch": PATCH, "status": "modified", "additions": 1, "deletions": 1}]}),
            tool(f"s{n}", "shell", {"command": f"sh test.sh {n}"}, "\n".join(f"ok {i} - test number {i}" for i in range(1, 25)))]))
        out.append(assistant(f"msg_{n:05d}_2", t + 3000, [{"type": "text", "text": f"Answer number {n} says that a line which is long enough goes on in the next row of a narrow window, "
            f"and that is no line break. The **end** of {n}.\n\n- first\n- second\n\n```ts\nconst a = {n}\nconst b = 2\n```\n\n| Name | Count |\n|---|--:|\n| cell | {n} |"}]))
    return out


CHATS = {SID: history(), KID: []}
INFO = {SID: {"id": SID, "title": "A long talk", "cost": 0.18, "time": {"created": T0, "updated": T0}}}
listeners, lock, seq = [], threading.Lock(), [0]


def emit(kind, data):
    with lock:
        seq[0] += 1
        body = json.dumps({"id": f"evt_{seq[0]:08d}", "created": now(), "type": kind, "data": data}, ensure_ascii=False)
        for q in listeners: q.put(f"data: {body}\n\n")


def going(): return not os.path.exists(os.path.join(A.state, "go"))


def turn(text, n=[0]):
    n[0] += 1
    m = f"msg_live{n[0]}"; d = lambda **kw: {"sessionID": SID, "assistantMessageID": m, **kw}; s = {"sessionID": SID}
    emit("session.inbox.enqueued", {**s, "inboxID": m + "u", "item": {"type": "user", "payload": {"text": text}, "delivery": "steer"}})
    emit("session.execution.started", s); emit("session.inbox.delivered", {**s, "inboxID": m + "u"})
    emit("session.step.started", d(agent="build", model=MODEL, started=now()))
    def say(words):
        emit("session.step.first-token", d()); emit("session.text.started", d(ordinal=0))
        for i in range(0, len(words), 40): emit("session.text.delta", d(ordinal=0, delta=words[i:i + 40])); time.sleep(.005)
        emit("session.text.ended", d(ordinal=0, text=words)); emit("session.step.streamed", d())
    def end(): emit("session.step.ended", d(finish="stop", cost=0.01, tokens={"input": 100, "output": 300, "reasoning": 0, "cache": {"read": 24800, "write": 0}})); emit("session.execution.succeeded", s)
    def call(key, name, args): emit("session.tool.input.started", d(id=key, name=name)); emit("session.tool.called", d(id=key, input=args, executed=False))
    word = text.split()[0]
    if word == "slow":
        call(m + "c", "shell", {"command": "sh slow.sh"}); lines = []
        for i in range(1, 400):
            lines.append(f"step {i} of 60"); emit("session.tool.progress", d(id=m + "c", metadata={"shellID": "sh_1", "output": "\n".join(lines)}))
            if not going() and i > 14: break
            time.sleep(.05)
        emit("session.tool.success", d(id=m + "c", content=[{"type": "text", "text": "\n".join(lines)}], metadata={"exit": 0})); say("It ran."); return end()
    if word == "back":
        call(m + "c", "shell", {"command": "sh slow.sh", "background": True})
        emit("session.tool.success", d(id=m + "c", content=[], metadata={"shellID": "sh_9", "status": "running"})); say("It runs in the background."); return end()
    if word == "retry":
        emit("session.retry.scheduled", d(attempt=2, at=now() + 4000, error={"type": "provider", "message": "Slow down"})); time.sleep(3)
        emit("session.step.started", d(agent="build", model=MODEL, started=now())); say("Now it worked."); return end()
    if word == "fail":
        e = {"type": "provider", "message": "Incorrect API key provided"}
        emit("session.step.failed", d(error=e, cost=0)); return emit("session.execution.failed", {**s, "error": e})
    if word == "link": say("See [the docs](https://example.com/docs) for more."); return end()
    if word == "todo":
        call(m + "t", "todowrite", {"todos": [{"content": "Read it", "status": "completed"}, {"content": "Change it", "status": "in_progress"}, {"content": "Test it", "status": "pending"}]})
        emit("session.tool.success", d(id=m + "t", content=[], metadata={})); say("Noted."); return end()
    if word == "kids":
        call(m + "k", "subagent", {"agent": "explore", "description": "look around"}); emit("session.created", {"sessionID": KID, "parentID": SID, "title": "look around", "agent": "explore"})
        emit("session.tool.success", d(id=m + "k", content=[], metadata={"sessionID": KID, "status": "running"})); emit("session.usage.updated", {"sessionID": KID, "cost": 0.05}); say("One is at work."); return end()
    say("".join(f"Line {i} of a long answer that goes on and on while it is read.\n\n" for i in range(120)) if word == "long" else "A short answer."); end()


def compact():
    s = {"sessionID": SID}; mid = "msg_sum"
    CHATS[SID].append({"id": mid, "type": "compaction", "status": "running", "summary": "", "time": {"created": now()}})
    emit("session.execution.started", s); emit("session.compaction.started", {**s, "inputID": mid})
    for w in ("Objective\n\n", "- Change the ", "greeting"): time.sleep(.4); emit("session.compaction.delta", {**s, "text": w})
    CHATS[SID][-1] = {"id": mid, "type": "compaction", "status": "completed", "summary": "Objective\n\n- Change the greeting", "time": {"created": now(), "completed": now()}, "tokens": {"input": 24000, "output": 900, "reasoning": 0, "cache": {"read": 0, "write": 0}}}
    emit("session.compaction.ended", {**s, "text": "Objective"}); emit("session.execution.succeeded", s)


DIFFS = {"branch": [("src/new.ts", "@@ -0,0 +1 @@\n+export const fresh = true\n", "added", 1, 0), ("a.txt", PATCH, "modified", 1, 1), ("src/deep/one/wide.ts", WIDE, "modified", 3, 2)],
         "working": [("a.txt", PATCH, "modified", 1, 1)], "committed": [("src/new.ts", "@@ -0,0 +1 @@\n+export const fresh = true\n", "added", 1, 0)], "turn": []}


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def reply(self, data, status=200):
        b = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(status); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def note(self, body=""):
        with lock, open(os.path.join(A.state, "requests.jsonl"), "a") as f: f.write(json.dumps({"method": self.command, "path": self.path, "body": body}) + "\n")
    def do_GET(self):
        if self.headers.get("authorization") != AUTH: return self.reply({"message": "Unauthorized"}, 401)
        u = urlparse(self.path); p, q = u.path, {k: v[0] for k, v in parse_qs(u.query).items()}
        if p == "/api/event":
            self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            box = queue.Queue(); box.put('data: {"id":"evt_0","type":"server.connected","data":{}}\n\n')
            with lock: listeners.append(box)
            try:
                while True: self.wfile.write(box.get().encode()); self.wfile.flush()
            except OSError: pass
            finally:
                with lock: listeners.remove(box)
            self.close_connection = True; return
        if p.startswith("/api/vcs") or p.startswith("/api/shell") or p.endswith("/diff"): self.note()
        if p == "/api/info": return self.reply({"version": "bench", "pid": os.getpid()})
        if p == "/api/model": return self.reply({"data": [{"id": "work", "providerID": "test", "name": "Work Model", "type": "chat", "enabled": True, "limit": {"context": 200000, "output": 16000}}]})
        if p == "/api/provider": return self.reply({"data": [{"id": "test", "name": "Test"}]})
        if p == "/api/agent": return self.reply({"data": [{"id": "build", "name": "Build", "mode": "primary", "hidden": False}]})
        if p == "/api/mcp": return self.reply({"data": [{"name": "files", "status": {"status": "connected"}}, {"name": "web", "status": {"status": "failed", "error": "gone"}}]})
        if p == "/api/session": return self.reply({"data": [] if "parentID" in q else list(INFO.values())})
        if p == "/api/vcs": return self.reply({"data": {"branch": {"current": "main", "default": "main"}}})
        if p == "/api/vcs/base": return self.reply({"data": {"name": "main", "ref": "refs/heads/main", "source": "default"}})
        if p == "/api/vcs/branch": return self.reply({"data": [b for b in ("main", "origin/other") if q.get("search", "") in b]})
        if p == "/api/vcs/diff" or p == f"/api/session/{SID}/diff":
            return self.reply({"data": [dict(zip(("file", "patch", "status", "additions", "deletions"), x)) for x in DIFFS[q.get("mode", "turn")]]})
        if p == "/api/shell/sh_9": return self.reply({"data": {"id": "sh_9", "command": "sh slow.sh", "status": "running" if going() else "exited", **({} if going() else {"exit": 0})}})
        if p == "/api/shell/sh_9/output":
            text = "".join(f"step {i} of 60\n" for i in range(1, 61)) + ("" if going() else "the end\n")
            at = min(int(q.get("cursor", 0)), len(text)); return self.reply({"data": {"output": text[at:], "cursor": len(text), "size": len(text), "truncated": False}})
        if p.endswith("/message"):
            ms = CHATS[p.split("/")[3]]; ms = ms[::-1] if q.get("order") == "desc" or q.get("cursor") else ms
            start, limit = int(q.get("cursor", "0")), int(q.get("limit", 50))
            return self.reply({"data": ms[start:start + limit], "cursor": {"next": str(start + limit)} if start + limit < len(ms) else {}})
        if p.startswith("/api/session/") and p.count("/") == 3: return self.reply({"data": INFO.get(p.split("/")[3], {"id": p.split("/")[3], "title": "look around", "parentID": SID, "time": {"created": T0}})})
        return self.reply({"data": []})
    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length") or 0)).decode()
        if self.headers.get("authorization") != AUTH: return self.reply({"message": "Unauthorized"}, 401)
        self.note(raw); self.reply({"data": {}})
        if self.path.endswith("/prompt"): threading.Thread(target=turn, args=(json.loads(raw)["text"],), daemon=True).start()
        if self.path.endswith("/compact"): threading.Thread(target=compact, daemon=True).start()
        if self.path.endswith("/revert/stage"):
            body = json.loads(raw); files = [] if body.get("files") is False else [{"file": "a.txt", "patch": PATCH, "status": "modified", "additions": 1, "deletions": 1}]
            emit("session.revert.staged", {"sessionID": SID, "revert": {"messageID": body["messageID"], "files": files}})
        if self.command == "DELETE" and self.path.endswith("/revert"): emit("session.revert.cleared", {"sessionID": SID})
    do_DELETE = do_PATCH = do_POST


srv = ThreadingHTTPServer(("127.0.0.1", 0), H); srv.daemon_threads = True
os.makedirs(os.path.join(A.state, "opencode"), exist_ok=True)
path = os.path.join(A.state, "opencode", "service.json")
with open(os.open(path + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
    json.dump({"id": "bench", "version": "bench", "url": f"http://127.0.0.1:{srv.server_port}", "pid": os.getpid(), "password": PASSWORD}, f)
os.rename(path + ".new", path)
srv.serve_forever()
