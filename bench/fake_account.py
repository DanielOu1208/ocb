"""A stand-in for OpenAI with accounts: its sign-in, its tokens, and its API as a ChatGPT plan has it.

usage: python3 -I fake_account.py [the options of fake_provider.py]

Everything of fake_provider.py is there too. ADDRESS is what OCB_TEST_LOGIN_URL needs, and ADDRESS/v1
what OCB_TEST_PROVIDER_URL needs.

  GET  /api/accounts/authorize     sends the browser back at once, as someone who agrees would be
  POST /api/accounts/oauth/token   codes and refresh tokens, each good for one use
  POST /api/accounts/oauth/revoke
  GET  /.well-known/openid-configuration, /.well-known/jwks.json
  POST /set                        changes how it behaves: a JSON object over MODE. "end" ends all sign-ins
  GET  /seen                       what it was asked for, tokens and codes included, in order

It is as strict as OpenAI's pages say it is: https://developers.openai.com/siwc/token-sharing-open-source
A request with a token that is good gets the plan's rules, one with another key those of fake_provider.py.
"""
import base64, hashlib, importlib.util, json, os, subprocess, sys, tempfile, threading, time
from urllib.parse import parse_qs, quote, urlsplit

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("fake_provider", os.path.join(os.path.dirname(os.path.abspath(__file__)), "fake_provider.py"))
base = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(base)

PLAN = "chatgpt.tokens.use.direct"
SCOPES = f"openid profile email offline_access resource.invoke {PLAN}"
MODE = {
    "email": "me@example.com", "sub": "user-1", "deny": "", "scope": SCOPES, "lasts": 3600, "says": 0, "nonce": "", "aud": "", "iss": "", "alg": "RS256", "other_key": False, "client": "",
    # How long a token lasts, and how long the server says it does. Statuses to answer the API and revocation with, and a code for the API's error.
    "refuse": 0, "code": "", "revoke": 200, "bad_code": False, "max_body": 1_048_576,
}
NOT_FOR_PLANS = ["background", "conversation", "max_output_tokens", "max_tool_calls", "metadata", "moderation", "multi_agent", "prompt", "prompt_cache_retention",
                 "safety_identifier", "temperature", "top_logprobs", "top_p", "truncation", "user", "previous_response_id"]
MODELS = [
    {"slug": "plan-big", "display_name": "Plan Big", "visibility": "list", "supported_in_api": True, "context_window": 400000, "input_modalities": ["text", "image"]},
    {"slug": "plan-secret", "display_name": "Hidden", "visibility": "hide", "supported_in_api": True, "context_window": 1000, "input_modalities": ["text"]},
    {"slug": "plan-small", "display_name": "Plan Small", "visibility": "list", "supported_in_api": True, "context_window": 100000, "input_modalities": ["text"]},
]
CLIENTS, CODES, REFRESH, ACCESS, SEEN, LOCK = {}, {}, {}, {}, [], threading.Lock()
b64 = lambda data: base64.urlsafe_b64encode(data).rstrip(b"=").decode()


class Key:
    """An RSA key made for this run. openssl signs with it."""
    def __init__(self):
        self.pem = subprocess.run(["/usr/bin/openssl", "genrsa", "2048"], capture_output=True, check=True).stdout
        n = subprocess.run(["/usr/bin/openssl", "rsa", "-noout", "-modulus"], input=self.pem, capture_output=True, check=True).stdout
        self.n = bytes.fromhex(n.decode().strip().split("=")[1])

    def sign(self, data):
        with tempfile.NamedTemporaryFile() as f:
            f.write(self.pem); f.flush()
            return subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", f.name], input=data, capture_output=True, check=True).stdout


KEY, STRANGER = Key(), Key()


def id_token(issuer, client, nonce):
    head = {"alg": MODE["alg"], "typ": "JWT", "kid": "k1"}
    said = {"iss": MODE["iss"] or issuer, "aud": MODE["aud"] or client, "sub": MODE["sub"], "email": MODE["email"], "nonce": MODE["nonce"] or nonce, "iat": int(time.time()), "exp": int(time.time()) + 600}
    text = f"{b64(json.dumps(head).encode())}.{b64(json.dumps(said).encode())}"
    return f"{text}.{b64((STRANGER if MODE['other_key'] else KEY).sign(text.encode()))}"


class Handler(base.Handler):
    @property
    def address(self): return f"http://127.0.0.1:{self.server.server_port}"

    def saw(self, what, fields):
        with LOCK: SEEN.append({"what": what, **fields})

    def fields(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0))).decode()
        return {k: v[0] for k, v in parse_qs(raw).items()}

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/seen":
            with LOCK: return self.plain(200, SEEN)
        if url.path == "/.well-known/openid-configuration":
            return self.plain(200, {"issuer": self.address, "revocation_endpoint": self.address + "/api/accounts/oauth/revoke", "jwks_uri": self.address + "/.well-known/jwks.json"})
        if url.path == "/.well-known/jwks.json":
            return self.plain(200, {"keys": [{"kty": "EC", "kid": "k1"}, {"kty": "RSA", "kid": "k1", "use": "sig", "alg": "RS256", "n": b64(KEY.n), "e": "AQAB"}]})
        if url.path == "/api/accounts/authorize": return self.authorize({k: v[0] for k, v in parse_qs(url.query).items()})
        if url.path == "/v1/models" and self.plan():
            self.saw("models", {})
            if self.plan() == "ended": return self.plain(401, {"detail": "Token expired"})
            return self.plain(200, {"models": MODELS})
        super().do_GET()

    def authorize(self, q):
        self.saw("authorize", q)
        back = q.get("redirect_uri", "")
        wrong = [k for k in ("state", "nonce", "code_challenge", "ext_agent_host_id") if not q.get(k)]
        new = q.get("client_id") == "dynamic_agent_client"
        if not back.startswith("http://127.0.0.1:") or not back.endswith("/auth/callback"): wrong.append("redirect_uri")
        if q.get("response_type") != "code" or q.get("code_challenge_method") != "S256" or q.get("resource") != "https://api.openai.com/v1" or q.get("scope", "").split() != SCOPES.split(): wrong.append("fields")
        if new != ("agent_name_hint" in q) or (not new and q.get("client_id") not in CLIENTS): wrong.append("client_id")
        if wrong: return self.plain(400, {"wrong": wrong})
        if MODE["deny"]: return self.go(f"{back}?error={MODE['deny']}&state={quote(q['state'])}")
        with LOCK:
            client = f"oaiapp_{len(CLIENTS) + 1}" if new else q["client_id"]
            if new: CLIENTS[client] = MODE["sub"]
            code = f"code-{len(CODES) + 1}-secret"
            CODES[code] = {**q, "client_id": client}
        named = MODE["client"] or (client if new else "")
        self.go(f"{back}?code={code}&scope={quote(MODE['scope'])}&state={quote(q['state'])}" + (f"&client_id={named}" if named else ""))

    def go(self, to):
        self.send_response(302); self.send_header("location", to); self.send_header("content-length", "0"); self.end_headers()

    def do_POST(self):
        if self.path == "/set":
            MODE.update(json.loads(self.rfile.read(int(self.headers.get("content-length", 0)))))
            # As if the person had ended the sign-in in the settings of ChatGPT.
            if MODE.pop("end", False):
                with LOCK: REFRESH.clear(); ACCESS.update(dict.fromkeys(ACCESS, 0))
            return self.plain(200, MODE)
        if self.path == "/api/accounts/oauth/token": return self.tokens(self.fields())
        if self.path == "/api/accounts/oauth/revoke":
            f = self.fields(); self.saw("revoke", f)
            if MODE["revoke"] == 200: REFRESH.pop(f.get("token"), None)
            return self.plain(MODE["revoke"], b"")
        if self.path == "/v1/responses" and self.plan(): return self.use_plan()
        super().do_POST()

    def tokens(self, f):
        self.saw("token", f)
        if f.get("resource") != "https://api.openai.com/v1": return self.plain(400, {"error": "invalid_target"})
        with LOCK:
            if f.get("grant_type") == "authorization_code":
                q = CODES.pop(f.get("code"), None)
                proof = b64(hashlib.sha256(f.get("code_verifier", "").encode()).digest())
                if MODE["bad_code"] or not q or q["client_id"] != f.get("client_id") or q["redirect_uri"] != f.get("redirect_uri") or q["code_challenge"] != proof: return self.plain(400, {"error": "invalid_grant"})
                client, more = q["client_id"], {"id_token": id_token(self.address, q["client_id"], q["nonce"])}
            else:
                client, more = REFRESH.pop(f.get("refresh_token"), None), {}
                if not client or client != f.get("client_id"): return self.plain(400, {"error": "invalid_grant"})
            n = len(ACCESS) + 1
            access, refresh = f"access-token-{n}-secret", f"refresh-token-{n}-secret"
            ACCESS[access], REFRESH[refresh] = time.time() + MODE["lasts"], client
        self.plain(200, {"access_token": access, "refresh_token": refresh, "token_type": "Bearer", "expires_in": MODE["says"] or MODE["lasts"], "scope": MODE["scope"], **more})

    def plan(self):
        """Whether the request has a token, and whether that has ended."""
        until = ACCESS.get(self.key())
        return "" if until is None else "good" if until > time.time() else "ended"

    def use_plan(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        if self.plan() == "ended": return self.plain(401, {"detail": "Token expired"})
        if len(raw) > MODE["max_body"]: return self.plain(413, {"detail": "Request body too large"})
        if MODE["refuse"]: return self.plain(MODE["refuse"], {"error": {"message": "Refused", "code": MODE["code"]}} if MODE["code"] else {"detail": "Refused"})
        body = json.loads(raw); self.note(body)
        wrong = [k for k in NOT_FOR_PLANS if k in body]
        if body.get("store") is not False or body.get("stream") is not True or not isinstance(body.get("input"), list): wrong.append("store, stream or input")
        if any(t.get("type") != "namespace" for t in body.get("tools", [])): wrong.append("tools")
        if any(x.get("role") == "system" for x in body["input"]): wrong.append("role")
        if wrong: return self.plain(400, {"error": {"code": "subscription_sharing_unsupported_capability", "message": f"Unsupported: {', '.join(wrong)}", "param": wrong[0]}})
        r = base.REPLIES.get(body["model"], base.REPLIES["text"])
        offers = any(x.get("type") == "additional_tools" for x in body["input"])
        name = "title" if "title" in base.SCRIPTS and not offers else body["model"]
        if name in base.SCRIPTS:
            with base.LOCK: r = base.SCRIPTS[name].pop(0) if base.SCRIPTS[name] else {"text": "The script is over."}
        if "status" in r: return self.refuse(r, False)
        self.stream(r, base.responses_events(r))


base.serve(Handler)
