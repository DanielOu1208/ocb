"""A stand-in for AI providers. Speaks OpenAI's Chat Completions and Responses and Anthropic's Messages, streaming.

usage: python3 -I fake_provider.py [--port N] [--key KEY] [--script FILE] [--delay SECONDS] [--catalogue FILE]

Prints its address, such as http://127.0.0.1:51234, then serves until killed or until stdin closes
(with --watch-stdin). Point a provider's base URL at ADDRESS/v1.

  POST */chat/completions, */messages, */responses   a reply, chosen by the model's name (see REPLIES)
  GET  */models                         the models in LISTS, by the key's wire
  GET  /api.json                        a small models.dev catalogue, with the providers of --catalogue FILE.
                                        HERE in it stands for this server's address
  */lmstudio/*, */vllm/*, */ollama/*    those three servers, each with a model or two, until POST /local {"off": true}
  GET  /requests                        every request so far: path, headers and body
  GET  /hung-up                         answers once the client of a stalled reply has left

The model "script" plays the replies of --script FILE one after another: a JSON list of objects like
those in REPLIES. So a test can say: first call these tools, then answer with this text. The file can
also hold an object of such lists, each for the model of that name, for tests that run side by side.

A reply may hold: reasoning, text, calls [{id, name, args}], usage {input, cached, written, output,
reasoning, cost: what was charged, in dollars}, phase, finish, status, message, retry_after, error (sent mid-stream), drop or stall (after that
many events), raw_json (a body that is not a stream), bytewise (one byte per write).
"""
import argparse, json, re, select, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=0)
ap.add_argument("--key", default="")
ap.add_argument("--script", default="")
ap.add_argument("--delay", type=float, default=0)
ap.add_argument("--catalogue", default="")
ap.add_argument("--watch-stdin", action="store_true")
A = ap.parse_args()

TWO_CALLS = [
    {"id": "call_a", "name": "read", "args": '{"path":"src/main.ts"}'},
    {"id": "call_b", "name": "shell", "args": '{"command":"echo \\"hé 🌍\\""}'},
]
USAGE = {"input": 100, "cached": 60, "written": 0, "output": 30, "reasoning": 12}
REPLIES = {
    "text": {"text": "Hello, wörld 🌍! Two\nlines.", "usage": USAGE},
    "bytes": {"reasoning": "Hmm… 漢字", "text": "Hello, wörld 🌍!", "calls": TWO_CALLS, "usage": USAGE, "bytewise": True},
    "tools": {"reasoning": "I should look first.", "text": "Reading.", "calls": TWO_CALLS, "usage": USAGE},
    "no-args": {"calls": [{"id": "call_c", "name": "list", "args": ""}]},
    "redacted": {"redacted": "b3BhcXVl", "text": "Done."},
    "length": {"text": "cut o", "finish": "length"},
    "filtered": {"text": "", "finish": "content_filter"},
    "error-401": {"status": 401, "message": "Incorrect API key provided: KEY. Check it."},
    "error-429": {"status": 429, "message": "Slow down", "retry_after": "7"},
    "error-quota": {"status": 429, "message": "You exceeded your current quota", "code": "insufficient_quota"},
    "error-500": {"status": 500, "message": "The server had an error"},
    "error-html": {"status": 502, "html": "<html><body>Bad gateway</body></html>"},
    "redirect": {"status": 307, "location": "/v1/elsewhere", "message": ""},
    "error-stream": {"text": "Some", "error": "Overloaded"},
    "error-json": {"raw_json": {"code": 500, "msg": "No balance left", "success": False}},
    "drop": {"text": "This will not be finished, sadly", "drop": 3},
    "end-early": {"text": "This ends without saying so", "end": 3},
    "stall": {"text": "Wait for it", "stall": 4},
    "silent": {"text": "never", "stall": 0},
}
LISTS = {
    "openai": {"object": "list", "data": [
        {"id": "big-1", "object": "model"}, {"id": "big-1-2026-01-01"}, {"id": "models/small-2", "object": "model"},
        {"id": "unlisted-3", "context_length": 32000}, {"id": "text-embedding-9"}, {"id": "painter"},
        {"id": "big-1-pro"}, {"id": "responses-only"}, {"id": "vision", "architecture": {"output_modalities": ["image"]}}]},
    "anthropic": {"data": [{"type": "model", "id": "claude-big-1-20260101", "display_name": "Claude Big 1"}], "has_more": False},
}
def entry(name, date, context, output, kind="chat", api="chat-completions"):
    return {"name": name, "type": kind, "release_date": date, "limit": {"context": context, "output": output}, "api": {api: {}}}
CATALOGUE = {
    "other": {"id": "other", "name": "Not \"openai\": {", "models": {"big-1": entry("Wrong", "2020-01-01", 1, 1)}},
    "openai": {"id": "openai", "name": "OpenAI", "models": {
        "big-1": entry("Big One", "2026-01-01", 400000, 128000), "small-2": entry("Small Two", "2026-05-01", 200000, 64000),
        # The list of the provider itself lacks this one, as those of real providers lack some.
        "quiet-4": entry("Quiet Four", "2026-03-01", 128000, 96000),
        "painter": entry("Painter", "2026-05-01", 0, 0, "image"), "responses-only": entry("Pro", "2026-05-01", 1, 1, "chat", "responses")}},
    # One that settings can name without saying where it is.
    "coding-plan": {"id": "coding-plan", "name": "Coding Plan", "env": ["CODING_PLAN_API_KEY"], "npm": "@ai-sdk/anthropic", "api": "HERE/v1", "models": {
        "plan-model": entry("Plan Model", "2026-01-01", 200000, 32000, "chat", "messages")}},
    "anthropic": {"id": "anthropic", "name": "Anthropic", "models": {"claude-big-1": entry("Claude Big 1", "2026-01-01", 1000000, 64000, "chat", "messages")}},
}
if A.catalogue: CATALOGUE |= json.load(open(A.catalogue))
# What the servers on a person's own computer say of their models, by path.
LOCAL = {
    "/lmstudio/api/v1/models": {"models": [
        {"type": "llm", "key": "qwen/studio-one", "display_name": "Studio One", "architecture": "qwen3", "loaded_instances": [{"config": {"context_length": 8192}}, {"config": {"context_length": 4096}}], "max_context_length": 65536, "capabilities": {"vision": True, "trained_for_tool_use": True}},
        {"type": "llm", "key": "asleep", "display_name": "", "loaded_instances": [], "max_context_length": 32768},
        {"type": "embedding", "key": "embed", "display_name": "Embed", "loaded_instances": [], "max_context_length": 512}]},
    "/vllm/v1/models": {"data": [{"id": "served-one", "owned_by": "vllm", "max_model_len": 16384}, {"id": "other", "owned_by": "someone", "max_model_len": 1}]},
    "/ollama/api/tags": {"models": [{"name": "small:latest", "model": "small:latest", "digest": "d1", "details": {"family": "llama"}}, {"name": "vectors", "model": "vectors", "digest": "d2", "details": {"family": "bert"}}]},
}
SHOWN = {"small:latest": {"capabilities": ["completion", "tools", "vision"], "model_info": {"llama.context_length": 40960}}, "vectors": {"capabilities": ["embedding"], "model_info": {"bert.context_length": 512}}}
LOCAL_OFF = [False]
SCRIPTS = json.load(open(A.script)) if A.script else []
NAMED = [] if isinstance(SCRIPTS, list) else [name for name in SCRIPTS if name != "title"]
if isinstance(SCRIPTS, list): SCRIPTS = {"script": SCRIPTS}
LOG, LOCK, HUNG_UP = [], threading.Lock(), threading.Event()
# How many calls each reply of a script with tags had, in the order in which they were asked for.
CALLS = []


def tag_of(body):
    """The last [turn N] or [job N] in what the person or the main agent said."""
    for m in reversed(body["messages"]):
        said = m["content"] if isinstance(m["content"], str) else " ".join(p.get("text", "") for p in m["content"] or [])
        if m["role"] == "user" and (found := re.findall(r"\[((?:turn|job) [\w-]+)\]", said)): return found[-1]
    return ""


def pieces(text, n=5):
    return [text[i:i + n] for i in range(0, len(text), n)]


def interleaved(calls):
    """The arguments' pieces, one call after another, as parallel calls may arrive."""
    rows = [[(i, p) for p in pieces(c["args"], 7)] for i, c in enumerate(calls)]
    return [row[n] for n in range(max(map(len, rows), default=0)) for row in rows if n < len(row)]


def charge(u): return {"cost": u["cost"]} if "cost" in u else {}


def openai_events(r):
    def chunk(delta, finish=None, **more):
        return "data: " + json.dumps({"id": "c1", "object": "chat.completion.chunk", "choices": [{"index": 0, "delta": delta, "finish_reason": finish}], **more}, ensure_ascii=False) + "\n\n"
    yield ": a comment, to be ignored\n\n"
    yield chunk({"role": "assistant", "content": ""})
    field = r.get("reasoning_field", "reasoning_content")
    for p in pieces(r.get("reasoning", "")): yield chunk({field: p, "content": None})
    for p in pieces(r.get("text", "")): yield chunk({"content": p})
    if "error" in r: yield "data: " + json.dumps({"error": {"message": r["error"], "type": "server_error", "code": 503}}) + "\n\n"; return
    calls = r.get("calls", [])
    for i, c in enumerate(calls):
        extra = {"extra_content": {"google": {"thought_signature": c["signature"]}}} if "signature" in c else {}
        yield chunk({"tool_calls": [{"index": i, "id": c["id"], "type": "function", "function": {"name": c["name"], "arguments": ""}, **extra}]})
    for i, p in interleaved(calls): yield chunk({"tool_calls": [{"index": i, "function": {"arguments": p}}]})
    yield chunk({}, r.get("finish", "tool_calls" if calls else "stop"))
    if "usage" in r:
        u = r["usage"]
        yield "data: " + json.dumps({"id": "c1", "choices": [], "usage": {
            "prompt_tokens": u["input"], "completion_tokens": u["output"], "total_tokens": u["input"] + u["output"],
            "prompt_tokens_details": {"cached_tokens": u["cached"], **({"cache_write_tokens": u["written"]} if u.get("written") else {})}, "completion_tokens_details": {"reasoning_tokens": u["reasoning"]}, **charge(u)}}) + "\n\n"
    yield "data: [DONE]\n\n"


STOPS = {"length": "max_tokens", "content_filter": "refusal", "stop": "end_turn", "tool_calls": "tool_use"}


def anthropic_events(r):
    def ev(kind, **more):
        return f"event: {kind}\r\ndata: " + json.dumps({"type": kind, **more}, ensure_ascii=False) + "\r\n\r\n"
    u, at = r.get("usage", dict(USAGE, input=1, cached=0, output=1, reasoning=0)), 0
    yield ev("message_start", message={"id": "m1", "role": "assistant", "content": [], "usage": {
        "input_tokens": u["input"] - u["cached"], "cache_read_input_tokens": u["cached"], "cache_creation_input_tokens": u["written"], "output_tokens": 1}})
    yield ev("ping")
    def block(start, deltas):
        nonlocal at
        yield ev("content_block_start", index=at, content_block=start)
        for d in deltas: yield ev("content_block_delta", index=at, delta=d)
        yield ev("content_block_stop", index=at)
        at += 1
    if r.get("reasoning"):
        yield from block({"type": "thinking", "thinking": "", "signature": ""},
                         [{"type": "thinking_delta", "thinking": p} for p in pieces(r["reasoning"])] + [{"type": "signature_delta", "signature": "c2lnbmVk"}])
    if r.get("redacted"): yield from block({"type": "redacted_thinking", "data": r["redacted"]}, [])
    if r.get("text"): yield from block({"type": "text", "text": ""}, [{"type": "text_delta", "text": p} for p in pieces(r["text"])])
    if "error" in r: yield ev("error", error={"type": "overloaded_error", "message": r["error"]}); return
    calls = r.get("calls", [])
    for c in calls:
        yield from block({"type": "tool_use", "id": c["id"], "name": c["name"], "input": {}}, [{"type": "input_json_delta", "partial_json": p} for p in [""] + pieces(c["args"], 7)])
    finish = r.get("finish", "tool_calls" if calls else "stop")
    yield ev("message_delta", delta={"stop_reason": STOPS[finish]}, usage={"output_tokens": u["output"], "output_tokens_details": {"thinking_tokens": u["reasoning"]}})
    yield ev("message_stop")


def responses_events(r):
    """OpenAI's Responses API: items that begin, grow and end, and the response around them."""
    out = []
    def ev(kind, **more): return f"event: {kind}\ndata: " + json.dumps({"type": kind, **more}, ensure_ascii=False) + "\n\n"
    def item(begin, end, grow):
        n = len(out); out.append(end)
        yield ev("response.output_item.added", output_index=n, item=begin)
        yield from (ev(kind, output_index=n, item_id=begin["id"], **more) for kind, more in grow)
        yield ev("response.output_item.done", output_index=n, item=end)
    yield ev("response.created", response={"id": "resp_1", "status": "in_progress", "output": []})
    if r.get("reasoning") or r.get("redacted"):
        # A thought comes in headed parts, with nothing between them.
        parts = [p for p in r.get("reasoning", "").split("\n\n") if p]
        grow = [x for i, part in enumerate(parts) for x in [("response.reasoning_summary_part.added", {"summary_index": i}), *(("response.reasoning_summary_text.delta", {"summary_index": i, "delta": p}) for p in pieces(part))]]
        whole = {"type": "reasoning", "id": "rs_1", "summary": [{"type": "summary_text", "text": p} for p in parts], "encrypted_content": r.get("redacted", "bG9ja2Vk")}
        yield from item({"type": "reasoning", "id": "rs_1", "summary": []}, whole, grow)
    if r.get("text"):
        said = {"type": "message", "id": "msg_1", "role": "assistant", **({"phase": r["phase"]} if "phase" in r else {})}
        yield from item({**said, "content": []}, {**said, "content": [{"type": "output_text", "text": r["text"]}]}, [("response.output_text.delta", {"content_index": 0, "delta": p}) for p in pieces(r["text"])])
    if "error" in r: yield ev("response.failed", response={"status": "failed", "error": {"code": r.get("code", "server_error"), "message": r["error"]}}); return
    calls = r.get("calls", [])
    at = len(out)
    for i, c in enumerate(calls):
        out.append({"type": "function_call", "id": f"fc_{i}", "call_id": c["id"], "name": c["name"], "arguments": c["args"]})
        yield ev("response.output_item.added", output_index=at + i, item={**out[-1], "arguments": ""})
    for i, p in interleaved(calls): yield ev("response.function_call_arguments.delta", output_index=at + i, item_id=f"fc_{i}", delta=p)
    for i, c in enumerate(calls): yield ev("response.output_item.done", output_index=at + i, item=out[at + i])
    end = {"id": "resp_1", "status": "completed", "output": out}
    if "usage" in r:
        u = r["usage"]
        end["usage"] = {"input_tokens": u["input"], "input_tokens_details": {"cached_tokens": u["cached"]}, "output_tokens": u["output"], "output_tokens_details": {"reasoning_tokens": u["reasoning"]}, "total_tokens": u["input"] + u["output"]}
    why = {"length": "max_output_tokens", "content_filter": "content_filter"}.get(r.get("finish"))
    if why: end |= {"status": "incomplete", "incomplete_details": {"reason": why}}
    yield ev("response.incomplete" if why else "response.completed", response=end)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def log_message(self, *a): pass

    def key(self):
        return self.headers.get("x-api-key") or self.headers.get("authorization", "").removeprefix("Bearer ")

    def plain(self, status, body, kind="application/json", **headers):
        data = body if isinstance(body, bytes) else (body if isinstance(body, str) else json.dumps(body, ensure_ascii=False)).encode()
        self.send_response(status)
        for k, v in {"content-type": kind, "content-length": str(len(data)), **headers}.items(): self.send_header(k.replace("_", "-"), v)
        self.end_headers()
        self.wfile.write(data)

    def note(self, body=None):
        entry = {"path": self.path, "headers": {k.lower(): v for k, v in self.headers.items()}, "body": body}
        with LOCK: LOG.append(entry)

    def wait_for_hang_up(self):
        select.select([self.connection], [], [], 600)
        HUNG_UP.set()

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/requests":
            with LOCK: return self.plain(200, LOG)
        if path == "/calls":
            with LOCK: return self.plain(200, CALLS)
        if path == "/hung-up": return self.plain(200 if HUNG_UP.wait(10) else 408, {})
        self.note()
        if path in LOCAL: return self.plain(200, LOCAL[path]) if not LOCAL_OFF[0] else self.plain(503, {})
        if path == "/api.json": return self.plain(200, json.dumps(CATALOGUE).replace("HERE", f"http://127.0.0.1:{self.server.server_port}"))
        if not path.endswith("/models") or "missing" in path: return self.plain(404, {"error": {"message": "Not found"}})
        if A.key and self.key() != A.key: return self.plain(401, {"error": {"message": "Bad key"}})
        found = LISTS["anthropic" if self.headers.get("x-api-key") else "openai"]
        # Scripts with names are listed too, so that a person or a test can pick one. "eyes" take pictures.
        sees = {"architecture": {"input_modalities": ["text", "image"]}}
        self.plain(200, {**found, "data": found["data"] + [{"id": name, **(sees if name.startswith("eyes") else {})} for name in [*NAMED, *(REPLIES if NAMED else [])]]})

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        body = json.loads(raw)
        if self.path == "/local": LOCAL_OFF[0] = body["off"]; return self.plain(200, {})
        # A script with tags is for long sessions, whose requests are too large to keep all of them.
        self.note(None if isinstance(SCRIPTS.get(body.get("model")), dict) else body)
        if self.path == "/ollama/api/show": return self.plain(200, SHOWN.get(body["model"], {}))
        anthropic, responses = self.path.endswith("/messages"), self.path.endswith("/responses")
        if not anthropic and not responses and not self.path.endswith("/chat/completions"): return self.plain(404, {"error": {"message": "Not found"}})
        r = REPLIES.get(body["model"], REPLIES["text"])
        # Only the call for a chat's title offers no tools. A script of that name answers those.
        offers = body.get("tools") or any(x.get("type") == "additional_tools" for x in body.get("input", []))
        name = "title" if "title" in SCRIPTS and not offers else body["model"]
        if name in SCRIPTS:
            with LOCK:
                steps = SCRIPTS[name].get(tag_of(body), []) if isinstance(SCRIPTS[name], dict) else SCRIPTS[name]
                r = steps.pop(0) if steps else {"text": "The script is over."}
                if isinstance(SCRIPTS[name], dict): CALLS.append(len(r.get("calls", [])))
        if A.key and self.key() != A.key: r = REPLIES["error-401"]
        if "html" in r: return self.plain(r["status"], r["html"], "text/html")
        if "raw_json" in r: return self.plain(200, r["raw_json"])
        if "status" in r: return self.refuse(r, anthropic)
        self.stream(r, (anthropic_events if anthropic else responses_events if responses else openai_events)(r))

    def refuse(self, r, anthropic):
        message = r["message"].replace("KEY", self.key())
        error = {"message": message, "type": "api_error", "code": r.get("code")}
        more = {k: r[k] for k in ("retry_after", "location") if k in r}
        self.plain(r["status"], {"type": "error", "error": error} if anthropic else {"error": error}, **more)

    def stream(self, r, events):
        self.send_response(200)
        self.send_header("content-type", "text/event-stream; charset=utf-8")
        self.send_header("transfer-encoding", "chunked")
        self.end_headers()
        self.wfile.flush()
        self.close_connection = True
        try:
            for n, e in enumerate(events):
                if n == r.get("stall"): return self.wait_for_hang_up()
                if n == r.get("drop"): return self.connection.close()
                if n == r.get("end"): break
                data = e.encode()
                for part in ([data[i:i + 1] for i in range(len(data))] if r.get("bytewise") else [data]):
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(part), part))
                if A.delay: time.sleep(A.delay)
            self.wfile.write(b"0\r\n\r\n")
        except OSError: pass


class Server(ThreadingHTTPServer):
    daemon_threads = True

    # A client that hangs up is part of the tests, not an error to print.
    def handle_error(self, *a): pass


def serve(handler):
    server = Server(("127.0.0.1", A.port), handler)
    print(f"http://127.0.0.1:{server.server_port}", flush=True)
    if A.watch_stdin:
        threading.Thread(target=lambda: (sys.stdin.read(), server.shutdown()), daemon=True).start()
    server.serve_forever()


# bench/fake_account.py builds on this.
if __name__ == "__main__": serve(Handler)
