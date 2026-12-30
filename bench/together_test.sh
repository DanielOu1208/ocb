#!/bin/bash
# usage: together_test.sh BINARY   What only shows when the parts work together: an agent named with "@"
# that is started as a subagent, its MCP tools, pictures and questions, a plugin's picture through the
# Responses API, another tab and theme meanwhile, and a sign-in that ends in the middle of its work. Runs
# against bench/fake_account.py and bench/fake_mcp.py in temporary homes, and never reaches a real provider.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-together.XXXXXX")" && pwd -P); mkdir "$W/p" "$W/bin"
FAILED=0; PASSED=0; . "$HERE/screen.sh"; : > "$W/err"
python3 -I - > "$W/script.json" <<'PY'
import json, sys
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
start = call("subagent", agent="kid", description="look at it", prompt="Please look at it")
json.dump({
    "boss": [start, {"text": "It is at work."}, {"text": "The child has seen it."}, {"text": "And now this."}],
    "kid": [call("here_mixed"), call("here_ask"), {"text": "I saw a picture."}],
    "shot": [{"text": "A dot in a file."}, call("snap"), {"text": "A red dot."}],
    "plan-big": [start, {"text": "It is at work."}, {"text": "Signed in again."}] + [{"text": "And on."}] * 3,
    "plan-small": [call("shell", command="echo begun > begun.txt; sleep 1.5"), {"text": "Never said."}], "title": [{"text": "A title"}] * 30}, sys.stdout)
PY
python3 -I "$HERE/fake_account.py" --script "$W/script.json" > "$W/address" 2> "$W/server.err" & SERVER=$!
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 200); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address"); cd "$W/p" || exit 1
printf '#!/bin/bash\nread -r url\n/usr/bin/curl -sL "$url" > /dev/null 2>&1 &\n' > "$W/browser"; chmod +x "$W/browser"
for r in bun node; do at=$(command -v $r || ls "$HOME/.bun/bin/$r" 2>/dev/null) && ln -s "$at" "$W/bin/$r" && break; done
# home NAME KEY: a home of its own, with or without a key from the environment.
home() { H=$W/$1; OWN=$H/.config/opencode; mkdir -p "$OWN/plugins"; printf '{"session":{"verbosity":"medium"}}' > "$OWN/cli.json"
  ENV=(TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME="$H" PATH="/usr/bin:/bin:$W/bin" OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=none OCB_TEST_LOGIN_URL="$URL" OCB_TEST_BROWSER="$W/browser"); }
start() { T -f /dev/null new-session -d -s o -x 120 -y 44 -c "$PWD" "env -i ${ENV[*]} '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; }
stop() { keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
top() { screen | head -1; }
strip() { for _ in $(seq 100); do top | grep -qF -- "$1" && return 0; sleep .05; done; return 1; }
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; rows=[r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"]["model"]==sys.argv[1]]; sys.exit(0 if eval(sys.argv[2], {"all": rows, "json": json, "any": any, "len": len}) else 1)' "$1" "$2"; }
PNG=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==

home all; sees_picture='"modalities": {"input": ["text", "image"]}'
cat > "$OWN/opencode.json" <<JSON
{"permission": {"here_*": "ask", "snap": "ask"}, "model": "newer/boss", "agent": {"kid": {"mode": "subagent", "model": "newer/kid", "description": "Looks at things"}},
 "provider": {"newer": {"npm": "@ai-sdk/openai", "options": {"baseURL": "$URL/newer/v1", "apiKey": "made-up-newer-key"},
   "models": {"boss": {"name": "Boss", $sees_picture}, "kid": {$sees_picture}, "shot": {"name": "Shot", $sees_picture}}}},
 "mcp": {"here": {"type": "local", "command": ["python3", "-I", "$HERE/fake_mcp.py", "stdio", "--name", "$$"]}}}
JSON
cat > "$OWN/plugins/snap.js" <<JS
export default { id: "snap", setup: (ctx) => ctx.tool.transform((t) => t.add({ name: "snap", description: "Takes a picture",
  execute: async () => ({ content: [{ type: "text", text: "Here it is" }, { type: "file", uri: "data:image/png;base64,$PNG", mime: "image/png", name: "dot.png" }] }) })).then(() => {}) }
JS
start; sees "Boss newer"; sleep .5
keys -l '@ki'; check "an agent of the settings can be named with @" sees "@kid"
keys Enter; keys -l 'look at it'; keys Enter
check "the model that reads it is offered that agent" sees "Kid Subagent — look at it"
check "with its name in the words of the person" asked boss 'any("@kid look at it" in json.dumps(x) and "- kid: Looks at things" in json.dumps(x) for x in all)'
check "an MCP tool of the subagent is asked about in the session that started it" sees "Call tool here_mixed"
check "and it says who asks" sees "· from "
# Meanwhile somewhere else, in other colours.
sleep .6; keys C-Tab; keys C-x; sleep .1; keys w; sleep .3
SID=$(ls "$H/.local/share/ocb/sessions" | wc -l | tr -d ' ')
check "the subagent has a session, and the parent" test "$SID" = 2
keys -l /themes; keys Enter; sees Search; keys -l nord; sleep .2; keys Enter; sleep .2
keys C-S-t; keys C-p; sleep .1; keys -l "reopen closed"; sleep .1; keys Enter
check "the question is still there on coming back" sees "Call tool here_mixed"
check "it cannot be hidden by another theme" python3 -I "$HERE/contrast.py" read 2e3440 <(T capture-pane -p -e -t o)
sleep .6; keys Enter
check "the next tool of the subagent asks, too" sees "Call tool here_ask"
check "the picture of an MCP tool goes to the subagent's model as one" asked kid 'any(x.get("type") == "function_call_output" and any(p.get("type") == "input_image" and "'$PNG'" in p["image_url"] for p in x["output"]) for x in all[-1]["input"])'
sleep .6; keys Enter
check "a question of its MCP server comes up in the session that started it" sees "I need to know"
keys Escape; check "the subagent goes on without an answer" sees "↳ Kid finished · look at it"
check "and the parent answers its report" sees "The child has seen it."
keys -l /new; keys Enter; sleep .3; keys -l /models; keys Enter; sees "Search models"; keys -l shot; sleep .2; keys Enter; sees "Select variant"; keys Enter; sleep .2
base64 -d <<< "$PNG" > dot.png; keys -l 'what is @dot'; sees "dot.png"; keys Enter; sleep .1; keys Enter
check "a picture named in a prompt is seen" sees "A dot in a file."
check "through the Responses API as well" asked shot 'any(x.get("type") == "message" and x["role"] == "user" and any(p["type"] == "input_image" and "'$PNG'" in p["image_url"] for p in x["content"]) for r in all for x in r["input"])'
if [ -n "$(ls "$W/bin")" ]; then
  keys -l 'take a picture'; keys Enter; sees "snap"; sleep .6
  check "the session with the subagent has a tab" strip "A title"
  keys Enter; check "a plugin's tool runs" sees "A red dot."
  check "and its picture goes through the Responses API" asked shot 'any(x.get("type") == "function_call_output" and [p["type"] for p in x["output"]][0] == "input_text" and any(p["type"] == "input_image" and "'$PNG'" in p["image_url"] for p in x["output"]) for x in all[-1]["input"])'
else echo "skip neither Bun nor Node is installed"; fi
stop
check "nothing of the MCP server is left" not pgrep -f "fake_mcp.py stdio --name $$"

# A sign-in that ends while a subagent works.
home plan; echo '{"agent": {"kid": {"mode": "subagent", "model": "openai/plan-small"}}, "permission": {"bash": "allow"}}' > "$OWN/opencode.json"
start; sees "Connect an integration"; keys -l continue; sees "uses your ChatGPT plan"; keys Enter; sees "You're using your ChatGPT plan"; keys Enter; sees "Plan Small"; keys -l big; sleep .2; keys Enter
sees "Plan Big Using ChatGPT plan"; keys -l 'look at it'; keys Enter
sees "Kid Subagent"; appears begun.txt; curl -s "$URL/set" -d '{"end": true}' > /dev/null
check "a subagent whose sign-in ends says so" sees "! Kid failed · look at it"
check "and the person is told what to do" sees "The sign-in to ChatGPT has ended. Sign in again with /connect."
keys -l /connect; keys Enter
check "where accounts are it says so, too" sees "sign in again"
keys -l 'chatgpt plan'; sleep .2; keys Enter
check "and signs in again" sees "ChatGPT is connected"
sleep .3; keys Escape; sleep .1; keys -l 'go on'; keys Enter
check "after that the session goes on" sees "Signed in again."
check "with the report of the subagent" asked plan-big 'any("state=\"error\"" in json.dumps(x).replace("\\", "") for x in all[-1]["input"])'
stop
check "no token was kept with the sessions" not grep -rqE 'token-[0-9]+-secret' "$H/.local/share/ocb/sessions" "$W/err"
check "the stand-in had nothing to complain about" [ ! -s "$W/server.err" ]
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
