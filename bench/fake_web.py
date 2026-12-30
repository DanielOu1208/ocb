"""Web pages and search services on 127.0.0.1, in place of the real ones.

usage: python3 -I fake_web.py     Prints its address, then serves until it is killed.

Pages are those with which OpenCode's own webfetch was recorded. A search service is under its own host: ADDRESS/mcp.exa.ai/mcp.
  GET  /seen          every request so far: path, headers and body
  POST /set?mode=ok   how services answer from now on: ok, none, quota, or a status such as 429. /set?mode=429&host=mcp.exa.ai
                      is about one of them.
"""
import json, struct, sys, threading, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
from urllib.parse import parse_qs, urlsplit

ARTICLE = """<!doctype html><html><head><title>The page title</title><style>body{color:red}</style><script>var hidden = 1;</script></head>
<body><header><nav><ul><li><a href="/home">Home</a></li><li><a href="https://example.com/about" title="About us">About</a></li></ul></nav></header>
<main><h1>First &amp; foremost</h1><p>A paragraph with <strong>bold</strong>, a <a href="other.html#part">relative link</a> and a line<br>break.   Many    spaces.</p>
<table><tr><th>Name</th><th>Price</th></tr><tr><td>Tea</td><td>2 | 3</td></tr></table></main></body></html>"""
FOUND = [("First page", "https://one.example/a", "2026-11-02T00:00:00.000Z", "Words of the first page.\nA second line."), ("Second page", "https://two.example/b", None, "Words of the second.")]
EXA = "\n\n---\n\n".join(f"Title: {t}\nURL: {u}\nPublished: {p or 'N/A'}\nHighlights:\n{c}" for t, u, p, c in FOUND)
SEEN, MODES, LOCK = [], {}, threading.Lock()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a): pass

    def give(self, status, body=b"", kind="text/html; charset=utf-8", **more):
        body = body if isinstance(body, bytes) else body.encode()
        self.send_response(status)
        for k, v in {"content-type": kind, **more, "content-length": str(len(body))}.items(): self.send_header(k.replace("_", "-"), v)
        self.end_headers()
        self.wfile.write(body)

    def note(self, body=None):
        with LOCK: SEEN.append({"path": self.path, "headers": {k.lower(): v for k, v in self.headers.items()}, "body": body})

    def endless(self, first, more):
        """A page that never ends, in chunks."""
        self.send_response(200); self.send_header("content-type", "text/html"); self.send_header("transfer-encoding", "chunked"); self.end_headers()
        try:
            for part in [first] + [more] * 100_000: self.wfile.write(b"%x\r\n%s\r\n" % (len(part), part))
        except OSError: pass
        self.close_connection = True

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/seen":
            with LOCK: return self.give(200, json.dumps(SEEN), "application/json")
        self.note()
        port = self.server.server_port
        if path == "/article": return self.give(200, ARTICLE)
        if path == "/text": return self.give(200, "plain text\nwith <b>no</b> markup\n", "text/plain")
        if path == "/long": return self.give(200, "".join(f"line {i} of a long page, with some words to fill it\n" for i in range(1, 5001)), "text/plain")
        if path == "/endless": return self.endless(b"<html><body>", b"<p>more</p>" * 8000)
        if path == "/drip":
            self.send_response(200); self.send_header("content-type", "text/plain"); self.send_header("transfer-encoding", "chunked"); self.end_headers()
            try:
                while True: self.wfile.write(b"1\r\n.\r\n"); self.wfile.flush(); time.sleep(.1)
            except OSError: return
        if path.startswith("/hop/"): n = int(path[5:]); return self.give(302, location=f"/hop/{n - 1}" if n > 0 else "/text")
        if path == "/away": return self.give(302, location=f"http://localhost:{port}/text")
        if path == "/tofile": return self.give(302, location="file:///etc/hosts")
        if path == "/topassword": return self.give(302, location=f"http://me:secret@127.0.0.1:{port}/text")
        if path == "/toforbidden": return self.give(302, location="/forbidden/x")
        if path == "/challenge": return self.give(403 if "Mozilla" in self.headers.get("user-agent", "") else 200, "<p>Behind the wall</p>", cf_mitigated="challenge")
        if path == "/png":
            c = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
            return self.give(200, b"\x89PNG\r\n\x1a\n" + c(b"IEND", b""), "image/png")
        self.give(404, "<h1>Not here</h1>")

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        url = urlsplit(self.path)
        if url.path == "/set":
            q = parse_qs(url.query); MODES[q.get("host", ["all"])[0]] = q["mode"][0]
            if "host" not in q: [MODES.pop(k) for k in list(MODES) if k != "all"]
            return self.give(200)
        self.note(json.loads(raw))
        host = url.path.split("/")[1]
        mode = MODES.get(host, MODES.get("all", "ok"))
        if mode.isdigit(): return self.give(int(mode), '{"error": "no"}', "application/json")
        if host in ("api.tavily.com", "api.perplexity.ai"):
            return self.give(200, json.dumps({"results": [{"title": t, "url": u, "content": c, "snippet": c, "date": p} for t, u, p, c in FOUND]}), "application/json")
        text = {"mcp.exa.ai": EXA, "mcp.firecrawl.dev": json.dumps({"data": {"web": [{"url": u, "title": t, "description": c} for t, u, p, c in FOUND]}})}.get(host, json.dumps({"results": [{"url": u, "title": t, "snippet": c} for t, u, p, c in FOUND]}))
        result = {"content": [{"type": "text", "text": "" if mode == "none" else text}], "structuredContent": {"results": [{"url": u, "title": t, "publish_date": p, "excerpts": [c]} for t, u, p, c in FOUND]}}
        if mode == "quota": result = {"isError": True, "content": [{"type": "text", "text": "You have used up the free searches."}]}
        self.give(200, "event: message\ndata: " + json.dumps({"jsonrpc": "2.0", "id": 1, "result": result}) + "\n\n", "text/event-stream", mcp_session_id="made-up-session")


class Server(ThreadingHTTPServer):
    daemon_threads = True
    # Many pages are asked for at once.
    request_queue_size = 128

    # A client that hangs up is part of the tests.
    def handle_error(self, *a): pass


server = Server(("127.0.0.1", 0), Handler)
print(f"http://127.0.0.1:{server.server_port}", flush=True)
server.serve_forever()
