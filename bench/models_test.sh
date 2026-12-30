#!/bin/bash
# usage: models_test.sh BINARY   Models in the whole app: what they cost, how hard they think, whose key goes where,
# the lists of models, sessions and projects, /btw and /goal. Against bench/fake_provider.py, in temporary homes.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-models.XXXXXX")" && pwd -P); FAILED=0; PASSED=0; . "$HERE/screen.sh"
trap 'kill $SERVER 2>/dev/null; wait 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT; trap 'exit 1' INT TERM
mkdir -p "$W/p" "$W/home/.config/opencode" "$W/home/.local/share/ocb"; : > "$W/err"
DATA=$W/home/.local/share/ocb
# The catalogue: the models that OpenCode was seen to use, and ninety providers with a model each under addresses of
# their own. The script: usage with every kind of token.
python3 -I - "$HERE/.." "$W" <<'PY'
import json, re, sys
top, w = sys.argv[1:]
rows = json.load(open(f"{top}/testdata/levels.json"))
cat = {}
for r in rows:
    if r["provider"] == "google": continue
    cat.setdefault(r["provider"], {"id": r["provider"], "name": r["provider"].title(), "models": {}})["models"][r["entry_id"]] = r["entry"]
known = set(re.findall(r"^    ([^|]+)\|[^|]+\|[A-Z0-9_ ]+$", open(f"{top}/engine/catalogue.blood").read(), re.M))
ids = sorted(known)[:90]
packages = ["@ai-sdk/openai-compatible", "@ai-sdk/anthropic", "@ai-sdk/openai"]
for i, x in enumerate(ids):
    cat[x] = {"id": x, "name": f"Host {i}", "env": ["X"], "npm": packages[i % 3], "api": f"HERE/at-{x}/v1", "models": {f"m-{x}": {"name": f"Model {i}", "release_date": "2026-01-02", "limit": {"context": 100000, "output": 1000}}}}
# 3 $ for a million tokens in, 15 $ out, 0.30 $ cached, 3.75 $ written; above 200,000 tokens 6, 22.50, 0.60 and 7.50.
dear = {"input": 3, "output": 15, "cache_read": 0.3, "cache_write": 3.75, "tiers": [{"tier": {"size": 200000}, "input": 6, "output": 22.5, "cache_read": 0.6, "cache_write": 7.5}]}
def model(name, **more): return {"name": name, "release_date": "2026-05-01", "limit": {"context": 1000000, "output": 5000}, "cost": dear, **more}
cat["shop"] = {"id": "shop", "name": "Shop", "env": [], "npm": "@ai-sdk/openai-compatible", "models": {
    "costly": model("Costly", reasoning=True, reasoning_options=[{"type": "effort", "values": ["low", "high"]}]), "helper": model("Helper", release_date="2026-04-01"), "charged": model("Charged"),
    "aims": model("Aims"), "tiny": model("Tiny Haiku", family="claude-haiku", release_date="2025-01-01", cost={"input": 0, "output": 0})}}
json.dump(cat, open(f"{w}/catalogue.json", "w"))
json.dump(ids, open(f"{w}/ids.json", "w"))
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
def usage(input, cached, written, output, reasoning, **more): return {"usage": dict(input=input, cached=cached, written=written, output=output, reasoning=reasoning, **more)}
say = lambda verdict, reason: {"text": json.dumps({"verdict": verdict, "reason": reason, "next_step": "write it"}), **usage(0, 0, 0, 0, 0)}
json.dump({
    # 13,000 tokens in: 1,000 new, 10,000 cached, 2,000 written; 500 out, 300 of them thoughts: 0.021 $.
    # 210,001 in, all cached but one: 6 + 126,000 + 100 x 22.50 = 128,256 millionths: 0.128256 $.
    "costly": [{"text": "First.", **usage(13000, 10000, 2000, 500, 300)}, {"text": "Second.", **usage(210001, 210000, 0, 100, 0)},
               {**call("subagent", agent="general", description="help out", prompt="Help"), **usage(0, 0, 0, 0, 0)}, {"text": "Third.", **usage(0, 0, 0, 0, 0)}, {"text": "Fourth.", **usage(0, 0, 0, 0, 0)}] + [{"text": "Because **so**.", **usage(1000, 0, 0, 0, 0)}] * 3,
    # 200,000 in are not above 200,000: 0.6 $ and 1,000 x 15 = 0.615 $.
    "helper": [{"text": "Helped.", **usage(200000, 0, 0, 1000, 0)}] * 3,
    "charged": [{"text": "Charged.", **usage(1000, 0, 0, 10, 0, cost=0.0425)}] * 3,
    "aims": [{**call("shell", command="echo hi"), **usage(0, 0, 0, 0, 0)}, {"text": "Did a part."}, say("continue", "no file yet"), {**call("write", path="done.txt", content="yes"), **usage(0, 0, 0, 0, 0)}, {"text": "Wrote it."}, say("done", "the file is there")],
    "tiny": [{"text": "unused"}] * 40, "title": [{"text": "A small title"}] * 200}, open(f"{w}/script.json", "w"))
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" --catalogue "$W/catalogue.json" > "$W/address" 2> "$W/server.err" & SERVER=$!
for _ in $(seq 200); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address"); cd "$W/p" || exit 1
ENV=(TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=none)
ocb() { env -i "${ENV[@]}" HOME="${H:-$W/home}" "$BIN" run --title "$(printf %s "${@: -1}" | cut -c1-50)" "$@"; }
# Whether a Python expression holds for `all`, every request so far.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; every=json.load(sys.stdin); sys.exit(0 if eval(sys.argv[1], {"all": every, "json": json, "any": any, "every": all, "len": len}) else 1)' "$1"; }

# --- Thinking levels, each against what OpenCode 2.6.6 sent ---
python3 -I - "$URL" "$W" <<'PY'
import json, os, sys
url, w = sys.argv[1:]
wire = {"anthropic": "@ai-sdk/anthropic", "openai": "@ai-sdk/openai", "meta": "@ai-sdk/openai", "xai": "@ai-sdk/xai"}
ids = "anthropic openai meta xai deepseek moonshotai zai".split()
os.makedirs(f"{w}/levels/.config/opencode")
json.dump({"permission": {"bash": "ask"}, "provider": {p: {"npm": wire.get(p, "@ai-sdk/openai-compatible"), "options": {"baseURL": f"{url}/{p}/v1", "apiKey": f"made-up-key-of-{p}"}} for p in ids}}, open(f"{w}/levels/.config/opencode/opencode.json", "w"))
PY
export HERE W BIN URL
cat > "$W/levels.py" <<'PY'
import json, os, subprocess, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
w, url, here, binary = (os.environ[k] for k in ("W", "URL", "HERE", "BIN"))
rows = [r for r in json.load(open(f"{here}/../testdata/levels.json")) if "asks" in r]
env = {"TERM": "dumb", "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin", "HOME": f"{w}/levels", "OCB_TEST_PROVIDER_URL": f"{url}/v1", "OCB_TEST_PROVIDER_KEY": "none"}
def run(job):
    r, level = job
    name = f"{r['provider']}/{r['model']}" + ("" if level == "default" else f"#{level}")
    return subprocess.run([binary, "run", "--model", name, f"mark {name}#"], env=env, cwd=f"{w}/p", capture_output=True, text=True, timeout=60)
jobs = [(r, level) for r in rows for level in r["asks"]]
run(jobs[0])
with ThreadPoolExecutor(4) as pool: list(pool.map(run, jobs[1:]))
asked = json.load(urllib.request.urlopen(f"{url}/requests"))
bad, seen = [], 0
for r, level in jobs:
    name = f"{r['provider']}/{r['model']}" + ("" if level == "default" else f"#{level}")
    mine = [a for a in asked if a["body"] and f"mark {name}#\"" in json.dumps(a["body"]) and a["body"].get("tools")]
    if not mine: bad.append(f"{name}: no request"); continue
    got = {k: v for k, v in mine[0]["body"].items() if k not in ("messages", "input", "system", "tools", "stream", "prompt_cache_key")}
    seen += 1
    if got != r["asks"][level]: bad.append(f"{name}: {json.dumps(got)} and not {json.dumps(r['asks'][level])}")
    cached = mine[0]["body"].get("prompt_cache_key", "")
    if r["provider"] in ("openai", "xai", "meta", "moonshotai") and not cached.startswith("ses_"): bad.append(f"{name}: no prompt_cache_key")
    betas = mine[0]["headers"].get("anthropic-beta", "")
    if r["provider"] == "anthropic" and (("binding" in betas) != ("block_binding" in json.dumps(got)) or "interleaved-thinking" not in betas): bad.append(f"{name}: {betas}")
print(f"{seen} of {len(jobs)}")
print("\n".join(bad[:8]))
sys.exit(1 if bad or seen < 100 else 0)
PY
python3 -I "$W/levels.py" > "$W/err" 2>&1; check "each thinking level of 20 models asks for what OpenCode asks for" [ $? -eq 0 ]
: > "$W/err"

# --- Whose key goes where ---
python3 -I - "$W" "$DATA" <<'PY'
import json, sys
w, data = sys.argv[1:]
ids = json.load(open(f"{w}/ids.json"))
json.dump({x: {"key": f"made-up-key-of-{x}"} for x in ids}, open(f"{data}/auth.json", "w"))
PY
python3 -I - > "$W/err" 2>&1 <<'PY'
import json, os, subprocess, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
w, url, binary = (os.environ[k] for k in ("W", "URL", "BIN"))
ids = json.load(open(f"{w}/ids.json"))
env = {"TERM": "dumb", "SHELL": "/bin/zsh", "PATH": "/usr/bin:/bin", "HOME": f"{w}/home", "OCB_TEST_PROVIDER_URL": f"{url}/v1", "OCB_TEST_PROVIDER_KEY": "made-up-key-of-the-stand-in"}
run = lambda x: subprocess.run([binary, "run", "--model", f"{x}/m-{x}", "hi"], env=env, cwd=f"{w}/p", capture_output=True, text=True, timeout=60)
with ThreadPoolExecutor(4) as pool: ended = list(pool.map(run, ids[::3] + ids[1::9] + ids[2::9]))
bad = [r.stderr for r in ended if r.returncode]
hosts = set()
for a in json.load(urllib.request.urlopen(f"{url}/requests")):
    key = a["headers"].get("x-api-key") or a["headers"].get("authorization", "").removeprefix("Bearer ")
    place = a["path"].split("/")[1]
    if place.startswith("at-"):
        hosts.add(place)
        if key != f"made-up-key-of-{place[3:]}": bad.append(f"{a['path']} got {key}")
    elif "/at-" in a["path"] or key.startswith("made-up-key-of-") and key.removeprefix("made-up-key-of-") not in (place, "the-stand-in"): bad.append(f"{a['path']} got {key}")
print(len(hosts), "providers were asked"); print("\n".join(bad[:9]))
sys.exit(1 if bad or len(hosts) < 40 else 0)
PY
check "with ninety providers of the catalogue connected, each gets its own key and no other" [ $? -eq 0 ]
check "and the catalogue itself gets none" asked 'not any(r["path"] == "/api.json" and ("authorization" in r["headers"] or "x-api-key" in r["headers"]) for r in all)'
rm "$DATA/auth.json"; : > "$W/err"

# --- Money ---
cat > "$W/home/.config/opencode/opencode.json" <<JSON
{"model": "shop/costly", "permission": {"bash": "allow", "edit": "allow"}, "provider": {"shop": {"npm": "@ai-sdk/openai-compatible", "name": "Shop", "options": {"baseURL": "$URL/shop/v1", "apiKey": "made-up-shop-key"}}},
 "agent": {"general": {"model": "shop/helper"}, "deep": {"mode": "primary", "prompt": "Think.", "model": "shop/costly#high"}}}
JSON
start() { T -f /dev/null new-session -d -s o -x 120 -y 40 -c "$PWD" "env -i ${ENV[*]} HOME='$W/home' OCB_TEST_LOCAL_URL=$1 '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "ctrl+p"; }
stop() { keys C-c; sleep .1; screen | grep -q "EXIT 0" || keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
# Without the pause the next key would count as pressed with Alt.
esc() { keys Escape; sleep .2; }
say() { keys -l "$1"; keys Enter; }
start "$URL"
check "the model of the settings is chosen" sees "Costly Shop"
say 'one'; sees "First."
check "cached, written and thought tokens are priced apart" sees '· $0.02 ·'
say 'two'; sees "Second."
check "a request above 200,000 tokens costs the dearer price" sees '$0.15'
say 'three'
check "what a subagent costs is added on the screen" sees '$0.76'
sleep .3
python3 -I - "$DATA" > "$W/err" 2>&1 <<'PY'
import glob, json, sys
costs = {}
for f in glob.glob(sys.argv[1] + "/sessions/**/*.jsonl", recursive=True):
    for l in open(f):
        m = json.loads(l)
        if m.get("cost"): costs[m.get("id")] = (m.get("model"), m["cost"])
print(costs)
# By hand: 0.021, 0.128256 and 0.615 dollars. They are kept in trillionths, or as dollars.
want = {("costly", 21_000_000_000), ("costly", 128_256_000_000), ("helper", 615_000_000_000)}
sys.exit(0 if set(costs.values()) == want else 1)
PY
check "and each is what was worked out by hand" [ $? -eq 0 ]
: > "$W/err"
check "a request for a title sets no limit to what is written" asked 'every(not any(k in r["body"] for k in ("max_tokens", "max_completion_tokens")) for r in all if r["path"].endswith("/chat/completions") and not r["body"].get("tools") and "Reply with only the title" in json.dumps(r["body"])) and any("Reply with only the title" in json.dumps(r["body"]) for r in all if r["body"])'
check "the title was written by the small model of the provider" asked 'any((r["body"] or {}).get("model") == "tiny" and not r["body"].get("tools") for r in all)'
say '/btw why so?'
check "/btw answers in a box" sees "Because so."
check "with the conversation, and without changing it" asked 'any("quick side question" in json.dumps(r["body"]) and "First." in json.dumps(r["body"]) and r["body"]["model"] == "costly" for r in all) and not any("quick side question" in json.dumps(r["body"]) and "Because" in json.dumps(r["body"]) for r in all)'
esc

# --- The list of models ---
say '/models'
check "models stand under their provider, the newest first" sees "Search models"
check "with what they cost, below the list" sees '$3/$15 per 1M · 1M · Reasoning'
check "servers on this computer are asked when the list opens" sees "Studio One"
check "LM Studio's, vLLM's and Ollama's are there" eval 'keys -l "local-nothing"; sleep .2; for _ in $(seq 13); do keys BSpace; done; keys -l served; sees served-one; for _ in 1 2 3 4 5 6; do keys BSpace; done; keys -l small:; sees small:latest'
for _ in 1 2 3 4 5 6; do keys BSpace; done
keys -l 'charged'; sees "Charged Shop"; keys C-f
check "a favourite has a star" sees "unfavorite ctrl+f"
keys Enter
check "a model without levels is used at once" sees "Build · Charged Shop"
say 'four'; sees "Charged."
check "what the provider says it charged goes before the prices" sees '$0.81'
say '/models'; sees "Favorites"
check "favourites come first" eval 'screen | grep -A1 Favorites | grep -q "Charged Shop  *\*"'
keys -l helper; sleep .1; keys Enter; sees "Build · Helper Shop"
keys F2
check "F2 goes through those used lately" sees "Build · Charged Shop"
say '/models'; sees "Search models"; keys -l costly; sleep .1; keys Enter
check "a model with levels asks for one" sees "Select variant"
keys Down; keys Down; keys Enter
check "the level stands behind the provider" sees "Costly Shop · high"
keys C-t
check "Ctrl+T goes on to the next, and after the last to the usual one" eval 'sleep .2; not grep -qF "Shop · high" <(screen)'
keys C-t; sees "Shop · low"
say 'five'; sees "Because so."
check "it is sent" asked '[r["body"].get("reasoning_effort") for r in all if (r["body"] or {}).get("model") == "costly" and r["body"].get("tools")][-1] == "low"'
sleep .2
check "favourites, models used lately and levels are kept as OpenCode keeps them" python3 -I -c '
import json,sys; v=json.load(open(sys.argv[1])); m=lambda x: {"providerID":"shop","modelID":x}
sys.exit(0 if v["favorite"]==[m("charged")] and v["recent"][:3]==[m("costly"),m("helper"),m("charged")] and v["variant"]=={"shop/costly":"low"} else 1)' "$DATA/model.json"

# --- Sessions and projects ---
mkdir "$W/elsewhere"; (cd "$W/elsewhere" && ocb --model shop/helper 'far away' > /dev/null 2>&1)
say '/new'; sees "Ask anything"
check "a new session has the level that was last used" sees "Costly Shop · low"
say 'another'; sees "Because so."; sleep .3
keys C-x; keys l
check "sessions stand under the day" eval 'sees "Search sessions in p" && sees "Today"'
keys C-r; sees "Rename session"; for _ in $(seq 20); do keys BSpace; done; say 'A better name'
check "one can be renamed" sees "A better name"
keys C-d; sees "Press ctrl+d again to confirm"; keys C-d
check "and deleted at the second press" eval 'sleep .4; not grep -qF "A better name" <(screen | sed -n "10,30p")'
keys C-a
check "Ctrl+A has those of all projects" eval 'sees "current directory ctrl+a" && sees "far away" && sees elsewhere'
esc; sleep .1; keys C-o
check "/open has sessions and projects" eval 'sees "Search sessions and projects" && sees "Projects" && sees "elsewhere · now"'
keys -l 'far'; sleep .2; keys Enter
check "and goes to one in another folder" sees "Helped."

# --- A goal ---
say '/new'; sees "Ask anything"
say '/goal '
check "/goal says how it is used" sees "Usage: /goal"
sleep .2; keys C-u; sleep .1; say '/models'; sees "Search models"; keys -l aims; sleep .1; keys Enter; sees "Aims Shop"
say '/goal make done.txt'
check "it shows while it goes on" sees "◎ goal"
check "it goes on until it is met" sees "◎ goal met"
check "and something was done for it" [ -s done.txt ]
check "the reviewer saw the goal and the conversation" asked 'any("You are now the reviewer" in json.dumps(r["body"]) and "make done.txt" in json.dumps(r["body"]) and "Did a part." in json.dumps(r["body"]) for r in all)'
check "each step went on from what was missing" asked 'any("no file yet" in json.dumps(r["body"]) and "Next step: write it" in json.dumps(r["body"]) for r in all)'
stop

# --- All providers ---
rm -r "$W/home/.config"
start "$URL"
sees "Connect an integration" || say '/connect'
check "the providers of the catalogue are listed" sees "302.AI"
keys -l 'host'; sleep .1; for _ in 1 2 3 4; do keys BSpace; done; keys -l 'bedrock'; sees "not here"; keys Enter
check "one that cannot be used says why" sees "ocb cannot use Amazon Bedrock"
say '/connect'; sees "Connect an integration"; keys -l 'abacus'; sleep .1; keys Enter
check "one of the catalogue asks for its key" sees "only sent to Abacus"
say 'made-up-key-of-abacus'
check "and has its models" sees "Abacus is connected"
keys Enter; sleep .3
say 'hello'; sleep .5
check "which get that key" asked '"made-up-key-of-abacus" in json.dumps([r["headers"] for r in all if r["path"].startswith("/at-abacus/")][-1])'
say '/connect'; sees "Connect an integration"; keys -l 'abacus'; sees "✓ connected"; keys Enter; sees "Add account"; keys Enter; sees "only sent to Abacus"
say 'made-up-second-key-1234'; sleep .5; esc; say 'and now'; sleep .5
check "a second key is used from then on" asked '"made-up-second-key-1234" in json.dumps([r["headers"] for r in all if r["path"].startswith("/at-abacus/")][-1])'
say '/connect'; sees "Connect an integration"; keys -l 'abacus'; sees "✓ 2 connections"; keys Enter; sees "default 2"; keys Down; keys Enter; sleep .4; esc; say 'once more'; sleep .5
check "and the first again once it is chosen" asked '"made-up-key-of-abacus" in json.dumps([r["headers"] for r in all if r["path"].startswith("/at-abacus/")][-1])'
stop
check "no key was written anywhere but to the file for keys" eval '[ "$(grep -rl made-up-key-of-abacus "$W/home" | wc -l)" -eq 1 ]'
echo "$PASSED passed, $FAILED failed"; [ $FAILED -eq 0 ]
