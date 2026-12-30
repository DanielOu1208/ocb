"""A stand-in for MCP servers, over standard input and output or over HTTP, with a sign-in of its own.

usage: python3 -I fake_mcp.py stdio [--wait SECONDS] [--deaf] [--noise] [--stubborn] [--log FILE] [--name NAME]
       python3 -I fake_mcp.py http [--log FILE]     prints its address, such as http://127.0.0.1:51234

As a program: --wait is late, --deaf never answers, --noise writes what is no message, --stubborn stays when its input
is closed and has a child that does, too. Every message it gets goes to --log.

Over HTTP the path says what kind it is:
  /mcp       answers with streams, has sessions, and tells on GET that its tools changed
  /json      answers with JSON and has no sessions
  /old       leads to /mcp with 307, and /away leads to another address
  /sse       is of the older kind: answers come on the stream, which names /messages
  /later     closes the stream of an answer at once and has the rest fetched with Last-Event-ID
  /busy      says 503 twice, then works like /json
  /login     wants a token. Its sign-in is on this address, too: see `Door`
  /key       wants the header X-Key: made-up-key-of-the-server
GET /log gives all requests so far, POST /do/forget ends all sessions, /do/grow adds a tool, /do/expire ends the access
tokens, /do/revoke the refresh tokens, too, and /do/strict changes what the sign-in is like.
"""
import argparse, base64, hashlib, json, os, subprocess, sys, threading, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name

ap = argparse.ArgumentParser()
ap.add_argument("how", choices=["stdio", "http"])
ap.add_argument("--wait", type=float, default=0)
ap.add_argument("--log", default="")
ap.add_argument("--name", default="")
for flag in ("deaf", "noise", "stubborn"): ap.add_argument("--" + flag, action="store_true")
A = ap.parse_args()

PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
TEXT = {"type": "object", "properties": {"text": {"type": "string", "description": "What to say"}}, "required": ["text"]}
NONE = {"type": "object"}
TOOLS = [
    ("echo", "Says it again", TEXT), ("env", "Lists its environment", NONE), ("die", "Ends in the middle of the call", NONE),
    ("big", "Answers at length", {"type": "object", "properties": {"kb": {"type": "integer"}}}), ("mixed", "Answers with all sorts", NONE),
    ("fail", "Goes wrong", NONE), ("refuse", "Is refused", NONE), ("plain", "Answers with data only", NONE), ("hang", "Never answers", NONE),
    ("ask", "Asks the person", NONE), ("link", "Shows the person a link", NONE), ("agree", "Asks for a yes", NONE), ("grow", "Gets another tool", NONE),
    ("where", "Asks for the roots", NONE), ("do it/now.please", "Has an odd name", NONE), ("x" * 70, "Has too long a name", NONE), ("read", "Only looks", TEXT), ("freeze", "Reads nothing any more", NONE),
    ("regret", "Asks and takes it back", NONE), ("visit", "Sees that its link was opened", NONE), ("faint", "Asks and ends", NONE),
]
FORM = {"type": "object", "required": ["who", "sure"], "properties": {
    "who": {"type": "string", "title": "Who are you?"}, "sure": {"type": "boolean", "description": "Are you sure?"},
    "size": {"type": "string", "oneOf": [{"const": "s", "title": "Small"}, {"const": "l", "title": "Large"}]},
    "many": {"type": "array", "items": {"type": "string", "enum": ["a", "b"]}}, "count": {"type": "integer", "minimum": 1, "maximum": 9}}}
LOCK, GROWN, SEEN = threading.RLock(), [], []


class Refusal(Exception): pass


def log(entry):
    with LOCK:
        SEEN.append(entry)
        if A.log: open(A.log, "a").write(json.dumps(entry) + "\n")


def tool_list():
    out = [{"name": n, "description": d, "inputSchema": s, **({"annotations": {"readOnlyHint": True}} if n == "read" else {})} for n, d, s in TOOLS + GROWN]
    return out + [{"name": "broken", "inputSchema": "none"}, {"name": "listy", "inputSchema": {"type": "array"}}, "no tool at all"]


def text(t, **more): return {"content": [{"type": "text", "text": t}], **more}


def call(name, args, ask, tell):
    """Runs a tool. `ask` asks the client something and gives the result, `tell` notifies it."""
    if name in ("echo", "read"): return text("You said: " + args["text"])
    if name == "env": return text("\n".join(f"{k}={v}" for k, v in sorted(os.environ.items())) + f"\ncwd={os.getcwd()}")
    if name == "die": print("it fell over", file=sys.stderr, flush=True); os._exit(3)
    if name == "big": return text("0123456789abcde\n" * 64 * args.get("kb", 1))
    if name == "fail": return text("The disk is full", isError=True)
    if name == "refuse": raise Refusal("No such thing here")
    if name == "plain": return {"content": [], "structuredContent": {"answer": 42}}
    if name == "hang": time.sleep(600)
    if name == "freeze": return text("Frozen")
    if name == "grow":
        with LOCK: GROWN.append((f"extra{len(GROWN) + 1}", "Was not there before", NONE))
        tell("notifications/tools/list_changed"); return text("Grown")
    if name == "where": return text("Roots: " + json.dumps(ask("roots/list", {})) + " and " + json.dumps(ask("ping", {})) + " and " + str(ask("sampling/createMessage", {})))
    if name == "ask": return text("Answer: " + json.dumps(ask("elicitation/create", {"message": "I need to know", "requestedSchema": FORM}), sort_keys=True))
    if name == "agree": return text("Answer: " + json.dumps(ask("elicitation/create", {"message": "Shall I?", "requestedSchema": {"type": "object", "properties": {}}}), sort_keys=True))
    if name in ("regret", "faint"): return text("Answer: " + json.dumps(ask("elicitation/create", {"message": name.title(), "requestedSchema": FORM})))
    if name == "visit": return text("Answer: " + json.dumps(ask("elicitation/create", {"mode": "url", "message": "Visit", "url": "https://x.example/b", "elicitationId": "e2"})))
    if name == "link": return text("Answer: " + json.dumps(ask("elicitation/create", {"mode": "url", "message": "Look here", "url": "https://x.example/page?a=1", "elicitationId": "e1"})))
    if name == "mixed":
        wav = base64.b64encode(b"RIFF\0\0\0\0WAVEfmt ").decode()
        return {"content": [
            {"type": "text", "text": "One"}, {"type": "image", "data": PNG, "mimeType": "image/png"}, {"type": "image", "data": "bm8gcGljdHVyZQ==", "mimeType": "image/png"},
            {"type": "audio", "data": wav, "mimeType": "audio/wav"}, {"type": "resource_link", "uri": "file:///a/b.txt", "name": "b"},
            {"type": "resource", "resource": {"uri": "x://one", "text": "Two"}}, {"type": "resource", "resource": {"uri": "x://two", "blob": base64.b64encode(b"a,b").decode(), "mimeType": "text/csv"}},
            {"type": "resource", "resource": {"uri": "x://three", "blob": "AAA="}}]}
    return text("Did it") if name.startswith(("do it", "extra")) else text("What is " + name + "?", isError=True)


def answer(m, ask, tell):
    """The reply to a request, without its frame."""
    way, p = m["method"], m.get("params") or {}
    if way == "initialize":
        return {"protocolVersion": p["protocolVersion"], "capabilities": {"tools": {"listChanged": True}, "prompts": {"listChanged": True}}, "serverInfo": {"name": "fake", "title": "Fake Server", "version": "1"},
                "instructions": "Say please.\nAnd thank you."}
    if way == "ping": return {}
    if way == "tools/list":
        # In pages of ten.
        all_tools, at = tool_list(), int(p.get("cursor", 0))
        return {"tools": all_tools[at:at + 10], **({"nextCursor": str(at + 10)} if at + 10 < len(all_tools) else {})}
    if way == "prompts/list": return {"prompts": [{"name": "greet", "description": "Greets somebody", "arguments": [{"name": "who", "required": True}, {"name": "how"}]}, {"name": "odd name", "arguments": None}]}
    if way == "prompts/get":
        said = {"type": "text", "text": "Greet with " + json.dumps(p.get("arguments"), sort_keys=True)}
        return {"messages": [{"role": "user", "content": c} for c in (said, {"type": "image", "data": PNG, "mimeType": "image/png"}, {"type": "resource", "resource": {"uri": "x://a", "text": "And a resource."}})]}
    if way == "tools/call": return call(p["name"], p.get("arguments") or {}, ask, tell)
    raise Refusal("Method not found")


def reply_to(m, ask, tell):
    try: return {"jsonrpc": "2.0", "id": m["id"], "result": answer(m, ask, tell)}
    except Refusal as e: return {"jsonrpc": "2.0", "id": m["id"], "error": {"code": -32602, "message": str(e)}}


class Asker:
    """Questions to the client that wait for their answers."""
    def __init__(self): self.next, self.waiting = 0, {}

    def ask(self, send, way, params):
        with LOCK: self.next += 1; mine = f"q{self.next}"; self.waiting[mine] = [threading.Event(), None]
        send({"jsonrpc": "2.0", "id": mine, "method": way, "params": params})
        # What the server does about its question meanwhile, by the first word of it.
        then = {"Regret": ("notifications/cancelled", {"requestId": mine}), "Visit": ("notifications/elicitation/complete", {"elicitationId": "e2"})}.get(params.get("message"))
        if then: time.sleep(1.5); send({"jsonrpc": "2.0", "method": then[0], "params": then[1]})
        if params.get("message") == "Faint": time.sleep(1.5); os._exit(4)
        self.waiting[mine][0].wait(60)
        got = self.waiting.pop(mine)[1] or {}
        return got.get("result", got.get("error"))

    def heard(self, m):
        if m.get("id") in self.waiting: self.waiting[m["id"]][1] = m; self.waiting[m["id"]][0].set()


ASKER = Asker()


def run_stdio():
    if A.name: sys.argv[0] = A.name
    if A.stubborn: subprocess.Popen(["/bin/sleep", "74." + (A.name or "1")])
    if A.noise: print("Welcome to the server!\n{not json\n[]\n42", flush=True)
    print("starting up", file=sys.stderr, flush=True)
    if A.wait: time.sleep(A.wait)
    def send(m):
        with LOCK: sys.stdout.write(json.dumps(m) + "\n"); sys.stdout.flush()
    def work(m): send(reply_to(m, lambda way, p: ASKER.ask(send, way, p), lambda way: send({"jsonrpc": "2.0", "method": way})))
    for line in sys.stdin:
        m = json.loads(line); log(m)
        if m.get("params", {}).get("name") == "freeze": work(m); time.sleep(600)
        if A.deaf: continue
        if "method" not in m: ASKER.heard(m)
        elif "id" in m: threading.Thread(target=work, args=(m,), daemon=True).start()
    if A.stubborn: time.sleep(600)


# --- Over HTTP ---

SESSIONS, BUSY, LATER = set(), [2], {}
STREAMS, OLD = [], []  # the open GET streams, and those of the older kind: each a function that sends a message


class Door:
    """A sign-in: who gives out tokens is on this address, under /door."""
    codes, access, refresh, clients, strict = {}, {}, {}, {}, set()


def token(prefix): return prefix + "-" + base64.urlsafe_b64encode(os.urandom(12)).decode()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def log_message(self, *a): pass

    def plain(self, status, body=b"", kind="application/json", **headers):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        for k, v in {"content-type": kind, "content-length": str(len(data)), **headers}.items(): self.send_header(k.replace("_", "-"), v)
        self.end_headers(); self.wfile.write(data)

    def stream(self, **headers):
        self.send_response(200)
        for k, v in {"content-type": "text/event-stream", "connection": "close", **headers}.items(): self.send_header(k.replace("_", "-"), v)
        self.end_headers(); self.close_connection = True

    def event(self, data, kind="message", id=None, retry=None):
        with LOCK:
            out = (f"id: {id}\r\n" if id is not None else "") + (f"retry: {retry}\r\n" if retry is not None else "")
            self.wfile.write((f"event: {kind}\r\n{out}data: " + (data if isinstance(data, str) else json.dumps(data)) + "\r\n\r\n").encode()); self.wfile.flush()

    def note(self, body):
        log({"way": self.command, "path": self.path, "headers": {k.lower(): v for k, v in self.headers.items()}, "body": body})

    def base(self): return f"http://127.0.0.1:{self.server.server_port}"

    def refused(self, path):
        """Whether this path wants something that the request has not."""
        if path == "/key" and self.headers.get("x-key") != "made-up-key-of-the-server": self.plain(401, {"error": "Bad key"}); return True
        if path != "/login": return False
        if Door.access.get(self.headers.get("authorization", "").removeprefix("Bearer "), 0) > time.time(): return False
        where = "" if "silent" in Door.strict else f' resource_metadata="{self.base()}/about/login", scope="tools:use"'
        self.plain(401, {"error": "invalid_token"}, www_authenticate="Bearer" + where); return True

    def do_GET(self):
        path, _, query = self.path.partition("?")
        if path == "/log":
            with LOCK: return self.plain(200, SEEN)
        self.note(None)
        if path in ("/about/login", "/.well-known/oauth-protected-resource/login"):
            if "evil-resource" in Door.strict: return self.plain(200, {"resource": "https://elsewhere.example/mcp", "authorization_servers": [self.base() + "/door"]})
            if "evil-issuer" in Door.strict: return self.plain(200, {"resource": self.base() + "/login", "authorization_servers": ["http://192.0.2.1/door"]})
            return self.plain(200, {"resource": self.base() + "/login", "authorization_servers": [self.base() + "/door"], "scopes_supported": ["tools:use", "tools:more"]})
        if path == "/.well-known/oauth-authorization-server/door":
            me = "https://elsewhere.example" if "evil-name" in Door.strict else self.base() + "/door"
            more = {} if "no-register" in Door.strict else {"registration_endpoint": self.base() + "/door/register"}
            return self.plain(200, {"issuer": me, "authorization_endpoint": self.base() + "/door/authorize?from=door", "token_endpoint": self.base() + "/door/token",
                                    "code_challenge_methods_supported": ["S256"], "token_endpoint_auth_methods_supported": ["none", "client_secret_post"],
                                    "authorization_response_iss_parameter_supported": True, "scopes_supported": ["tools:use", "offline_access"], **more})
        if path == "/door/authorize": return self.authorize(dict(urllib.parse.parse_qsl(query)))
        if self.refused(path): return
        if path == "/mcp":
            if self.headers.get("mcp-session-id") not in SESSIONS: return self.plain(404, {})
            self.stream(); self.event("", id="0"); return self.stay(STREAMS)
        if path == "/later" and self.headers.get("last-event-id") in LATER:
            m = LATER.pop(self.headers["last-event-id"]); self.stream(); return self.event(reply_to(m, None, None))
        if path == "/sse":
            self.stream(); self.event("/messages?of=1", "endpoint"); return self.stay(OLD)
        self.plain(405 if path in ("/mcp", "/json", "/later", "/login", "/key") else 404, {"error": "Not here"})

    def stay(self, among):
        gone = threading.Event()
        def send(m):
            try: self.event(m)
            except OSError: gone.set()
        with LOCK: among.append(send)
        self.connection.settimeout(.2)
        while not gone.is_set():
            try:
                if not self.connection.recv(1): break
            except TimeoutError: pass
            except OSError: break
        with LOCK: among.remove(send)

    def do_DELETE(self):
        self.note(None); SESSIONS.discard(self.headers.get("mcp-session-id")); self.plain(200)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        path = self.path.partition("?")[0]
        form = self.headers.get("content-type", "").startswith("application/x-www-form-urlencoded")
        m = dict(urllib.parse.parse_qsl(raw.decode())) if form else json.loads(raw or b"{}")
        self.note(m)
        if path.startswith("/do/"): return self.do(path[4:], m)
        if path == "/door/register":
            c = token("client"); Door.clients[c] = m["redirect_uris"]; return self.plain(201, {**m, "client_id": c})
        if path == "/door/token": return self.give_tokens(m)
        if path == "/old": return self.plain(307, location="/mcp")
        if path == "/away": return self.plain(308, location="https://elsewhere.example/mcp")
        if path == "/busy" and BUSY[0] > 0: BUSY[0] -= 1; return self.plain(503, {"error": {"message": "Try later"}})
        if self.refused(path): return
        if path == "/messages": return self.old_way(m)
        if path not in ("/mcp", "/json", "/later", "/busy", "/login", "/key"): return self.plain(405 if path == "/sse" else 404, b"Not here", "text/plain")
        more = {}
        if path == "/mcp":
            if m.get("method") == "initialize": more["mcp_session_id"] = token("ses"); SESSIONS.add(more["mcp_session_id"])
            elif self.headers.get("mcp-session-id") not in SESSIONS: return self.plain(404, {"jsonrpc": "2.0", "id": None, "error": {"code": -32001, "message": "Session not found"}})
        if "method" not in m: ASKER.heard(m); return self.plain(202)
        if "id" not in m: return self.plain(202)
        if path == "/later" and m["method"] == "tools/call":
            mine = token("ev"); LATER[mine] = m; self.stream(); return self.event("", id=mine, retry=50)
        if path != "/mcp": return self.plain(200, reply_to(m, lambda way, p: "nobody to ask", lambda way: None), **more)
        self.stream(**more)
        try: self.event(reply_to(m, lambda way, p: ASKER.ask(self.event, way, p), self.news))
        except OSError: pass

    def news(self, way):
        for send in STREAMS + OLD: send({"jsonrpc": "2.0", "method": way})

    def old_way(self, m):
        self.plain(202, b"Accepted", "text/plain")
        if "method" not in m: return ASKER.heard(m)
        if "id" in m:
            say = OLD[-1]
            threading.Thread(target=lambda: say(reply_to(m, lambda way, p: ASKER.ask(say, way, p), self.news)), daemon=True).start()

    def do(self, what, m):
        if what == "forget": SESSIONS.clear()
        if what == "grow":
            with LOCK: GROWN.append((f"extra{len(GROWN) + 1}", "Was not there before", NONE))
            self.news("notifications/tools/list_changed")
        if what in ("expire", "revoke"): Door.access.clear()
        if what == "revoke": Door.refresh.clear()
        if what == "strict": Door.strict = set(m.get("be", []))
        self.plain(200)

    def authorize(self, q):
        ok = q.get("redirect_uri") in Door.clients.get(q.get("client_id"), []) or q.get("client_id") == "client-of-mine"
        if not ok or q.get("code_challenge_method") != "S256" or q.get("resource") != self.base() + "/login" or q.get("from") != "door": return self.plain(400, {"error": "invalid_request"})
        back = q["redirect_uri"].replace("127.0.0.1", "localhost") if "localhost" in Door.strict else q["redirect_uri"]
        if "decline" in Door.strict: more = {"error": "access_denied"}
        else: code = token("code"); Door.codes[code] = {**q, "back": back}; more = {"code": code}
        iss = "https://elsewhere.example" if "evil-iss" in Door.strict else self.base() + "/door"
        self.plain(302, location=back + "?" + urllib.parse.urlencode({**more, "state": q["state"], "iss": iss}))

    def give_tokens(self, m):
        def no(code): return self.plain(400, {"error": code, "error_description": "secret-of-the-door"})
        if m.get("resource") != self.base() + "/login": return no("invalid_target")
        if m.get("client_id") == "client-of-mine" and m.get("client_secret") != "made-up-client-secret": return no("invalid_client")
        if m["grant_type"] == "authorization_code":
            q = Door.codes.pop(m.get("code"), None)
            if not q or q["back"] != m.get("redirect_uri") or q["client_id"] != m.get("client_id"): return no("invalid_grant")
            if base64.urlsafe_b64encode(hashlib.sha256(m["code_verifier"].encode()).digest()).decode().rstrip("=") != q["code_challenge"]: return no("invalid_grant")
        elif Door.refresh.pop(m.get("refresh_token"), None) != m.get("client_id"): return no("invalid_grant")
        a, r = token("access"), token("refresh")
        Door.access[a] = time.time() + 3600; Door.refresh[r] = m["client_id"]
        self.plain(200, {"access_token": a, "refresh_token": r, "token_type": "Bearer", "expires_in": 3600, "scope": "tools:use offline_access"})


class Server(ThreadingHTTPServer):
    daemon_threads = True
    def handle_error(self, *a): pass


if A.how == "stdio": run_stdio()
else:
    server = Server(("127.0.0.1", 0), Handler)
    print(f"http://127.0.0.1:{server.server_port}", flush=True)
    server.serve_forever()
