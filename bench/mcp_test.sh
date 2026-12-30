#!/bin/bash
# usage: mcp_test.sh BINARY   MCP servers from end to end, against bench/fake_mcp.py and bench/fake_provider.py, in a
# temporary home: programs and HTTP, all that can go wrong with them, signing in, and that nothing of them stays.
# No browser is opened: OCB_TEST_BROWSER is a script that plays one.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-mcp.XXXXXX")" && pwd -P); mkdir -p "$W/home/.config/opencode" "$W/p"; cd "$W/p" || exit 1
KEY=made-up-key-0123456789; FAILED=0; PASSED=0; MARK=$$; OWN=$W/home/.config/opencode/opencode.json
python3 -I "$HERE/fake_mcp.py" http > "$W/mcp-address" & FAKE=$!
. "$HERE/screen.sh"
trap 'kill $FAKE $PROVIDER; wait $FAKE $PROVIDER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
PROVIDER=
for _ in $(seq 600); do [ -s "$W/mcp-address" ] && break; sleep .05; done
M=$(cat "$W/mcp-address")
python3 -I - "$M" "$W/slow/log" > "$W/script.json" <<'PY'
import json, sys
m, slow_log = sys.argv[1:]
# Until the slow server was asked for its tools, and a moment for ocb to take them in. How long Python needs to start differs a lot.
there = f"for i in $(seq 120); do grep -q tools/list '{slow_log}' && break; sleep .1; done; sleep 1"
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
end = {"text": "Done."}
web = ("mcp", "json", "old", "sse", "later", "busy", "key")
json.dump({
    "here": [call("here_" + t) for t in ("env", "mixed", "die", "env", "plain", "refuse", "fail", "where", "do_it_now_please", "ask", "grow")] + [end],
    "slow": [call("shell", command=there), call("slow_echo", text="one"), end, call("slow_echo", text="two"), end],
    "bad": [call("shell", command="sleep 9"), end], "hang": [call("here_hang"), call("here_freeze"), call("here_echo", text="x" * 300_000), end], "big": [call("here_big", kb=9000), end],
    "web": [call(s + "_echo", text="hi " + s) for s in web] + [call(s + "_where") for s in ("mcp", "sse")] + [call("mcp_grow"), call("sse_grow"), end],
    "forget": [call("mcp_echo", text="before"), call("shell", command=f"curl -s -X POST {m}/do/forget"), call("mcp_echo", text="after"), end],
    "screen": [call("here_ask"), {"text": "Asked."}, call("mcp_link"), {"text": "Linked."}, call("here_agree"), {"text": "Agreed."},
        call("here_regret"), {"text": "Took it back."}, call("here_visit"), {"text": "Saw the visit."}, call("here_faint"), {"text": "Fainted."}, call("here_hang"), {"text": "It went on."}, {"text": "Switched off."}, {"text": "Switched on."}],
    "token": [call("login_echo", text="hi in"), end] * 3, "project": [{"text": "Hello."}] * 9, "title": [{"text": "A fine title"}] * 30,
}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & PROVIDER=$!
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
cat > "$W/browser" <<'SH'
#!/bin/bash
read -r url; echo "$url" >> "$0.opened"; curl -sL "$url" > "$0.page" &
SH
chmod +x "$W/browser"

# settings FOLDER JSON...   a home of its own for one run, with these servers. $H/log is what `here` hears.
settings() {
  H=$W/$1; shift; mkdir -p "$H/.config/opencode"
  python3 -I - "$M" "$HERE/fake_mcp.py" "$H" "$MARK" "$@" > "$H/.config/opencode/opencode.json" <<'PY'
import json, sys
m, fake, home, mark, *names = sys.argv[1:]
servers = {}
for n in names:
    name, *more = n.split(" ")
    if name in ("here", "slow"): servers[name] = {"type": "local", "command": ["python3", "-I", fake, "stdio", "--name", mark, "--log", home + "/log"] + [x for x in more if "=" not in x], "environment": {"GIVEN": "a-made-up-value"}}
    else: servers[name] = {"type": "remote", "url": f"{m}/{name}"}
    if name == "key": servers[name].update(headers={"X-Key": "made-up-key-of-the-server"}, oauth=False)
    for x in more:
        if "=" in x: k, v = x.split("="); servers[name].setdefault("timeout", {})[k] = int(v)
json.dump({"mcp": servers, "permission": {"*_ask": "ask", "*_link": "ask", "*_agree": "ask"}}, sys.stdout)
PY
}
clean() { env -i HOME="$H" PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=$KEY OCB_TEST_BROWSER="$W/browser" "$@"; }
go() { local model=$1; shift; clean "$BIN" run --auto --model "test/$model" "$@" > "$H/out" 2> "$H/err"; }
# The last request to a model, and what each tool came back with.
# What went wrong stands in an object of its own, which is taken off here.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys
bare = lambda x: {k: json.loads(v)["error"]["message"] if k == "content" and str(v).startswith("{\"error\":{") else bare(v) for k, v in x.items()} if isinstance(x, dict) else [bare(v) for v in x] if isinstance(x, list) else x
print(json.dumps([bare(r["body"]) for r in json.load(sys.stdin) if r["body"] and r["body"]["model"] == sys.argv[1] and "You name conversations" not in json.dumps(r["body"])][int(sys.argv[2])], ensure_ascii=False))' "$1" "${2:--1}"; }
offered() { asked "$1" "${3:--1}" | grep -qF "\"name\": \"$2\""; }
got() { asked "$1" | grep -qF -- "$2"; }
told() { sed $'s/\x1b\\[[0-9;]*m//g' "$H/err" | grep -qF -- "$1"; }
says() { local name=$1; shift; if "$@"; then PASSED=$((PASSED+1)); echo "ok   $name"; else FAILED=$((FAILED+1)); echo "FAIL $name"; cat "$H/err" "$H/out" 2>/dev/null | cut -c1-300 | sed 's/^/     /'; fi; }
# What runs of the servers: the programs, what they started, and the guards beside them. `ended_all` leaves the
# guards out: connections over HTTP have them, too.
ours() { pgrep -f "fake_mcp.py stdio --name $MARK|sleep 74.$MARK|$W/[^ ]*/running/"; }
ended_all() { for _ in $(seq 80); do pgrep -f "fake_mcp.py stdio --name $MARK|sleep 74.$MARK" > /dev/null || return 0; sleep .05; done; return 1; }
alone() { for _ in $(seq 80); do [ -z "$(ours)" ] && return 0; sleep .05; done; ours | xargs ps -o pid,command -p; return 1; }

# --- Without a screen, side by side ---
mkdir "$W/p/web" "$W/p/forget"
settings here "here --noise"; (go here go) &
settings slow "slow --wait startup=30000" ; python3 -I - "$H/.config/opencode/opencode.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1])); s["mcp"]["slow"]["command"].insert(-1, "2.6"); c = s["mcp"]["slow"]["command"]; c.remove("--wait"); c.insert(c.index("2.6"), "--wait")
json.dump(s, open(sys.argv[1], "w"))
PY
(clean "$BIN" run --auto --model test/slow go > "$H/out" 2> "$H/err"; go slow again) &
settings bad "here --deaf --noise startup=8000" "away" "none" "login"; (go bad go) &
settings hang "here execution=400"; (go hang go) &
settings big "here"; (go big go) &
settings web mcp json old sse later busy key; (cd "$W/p/web" && go web go) &
settings forget mcp; (cd "$W/p/forget" && go forget go) &
for j in $(jobs -p); do [ "$j" = $FAKE ] || [ "$j" = $PROVIDER ] || wait "$j"; done

H=$W/here; asked here > "$W/body"
says "a program's tools are offered under its name" offered here here_echo 0
says "it starts in the project, with what the settings give it" grep -qF "GIVEN=a-made-up-value" "$W/body"
says "and there" grep -qF "cwd=$W/p" "$W/body"
says "without the key of the provider" not grep -qF "$KEY" "$W/body"
says "what comes in many sorts arrives as text" grep -qF 'One\n[Binary resource content (audio/wav, 16 bytes) saved to ' "$W/body"
says "with the words for what is no picture" grep -qF '[1 image omitted: could not be decoded.]' "$W/body"
says "the picture is kept" [ "$(ls "$H/.local/share/ocb/files" | wc -l)" -eq 1 ]
says "one that ends in the middle of a call says why" grep -qF 'MCP tool \"die\" on server \"here\" failed: It ended with exit code 3: it fell over' "$W/body"
says "and is started again for the next one" [ "$(grep -c '"initialize"' "$H/log")" -eq 2 ]
says "data without words arrives" grep -qF '{\"answer\":42}' "$W/body"
says "a refusal is told" grep -qF 'on server \"here\" failed: No such thing here' "$W/body"
says "a failure is one" grep -qF 'The disk is full' "$W/body"
says "it may ask for the project and nothing that is not there" grep -qF "file://$W/p" "$W/body"
says "like for a model" grep -qF "'code': -32601" "$W/body"
says "a tool with an odd name works" grep -qF 'Did it' "$W/body"
says "a question gets no answer when nobody is there" grep -qF 'Answer: {\"action\": \"cancel\"}' "$W/body"
says "which is told, and makes the run fail" told "Error: Cancelled a request for input this run cannot answer: "
says "a tool that came during a call is offered with the next step" offered here here_extra1
says "it was not before" not offered here here_extra1 0
says "what the server says about itself is told to the model" grep -qF '<mcp_instructions>\n  <server name=\"here\">\n    Say please.\n    And thank you.\n  </server>' "$W/body"
says "tools that cannot be used are named with the reason" told "broken: what it takes is not described; listy: what it takes is not an object"

H=$W/slow
says "a slow program does not hold up the first step" not offered slow slow_echo 0
says "its tools come while the turn goes on" offered slow slow_echo 2
says "the next time they are there at once" offered slow slow_echo 3
says "and a call waits for it" got slow "You said: two"
H=$W/bad
says "one that never answers is given up" told "MCP server here failed: It did not answer within 8 seconds. It printed: Welcome to the server!"
says "an address that is wrong is told" told "MCP server none failed: It answered with status 404: Not here"
says "so is one that leads elsewhere" told "MCP server away failed: It has moved to https://elsewhere.example/mcp"
says "and one that wants a sign-in" told "MCP server login needs a sign-in"
says "the turn goes on without them" grep -q Done. "$H/out"
H=$W/hang
says "a call that takes too long is given up" got hang 'on server \"here\" failed: It did not answer within 400 ms'
says "and called off" grep -q '"notifications/cancelled"' "$H/log"
says "one that reads nothing any more holds nobody up" [ "$(asked hang | grep -o 'It did not answer within 400 ms' | wc -l)" -eq 2 ]
H=$W/big
says "a result of 9 MB is cut for the model" [ "$(asked big | wc -c)" -lt 200000 ]
says "and kept whole" [ "$(find "$H/.local/share/ocb/tool-output" -size +8000k | wc -l)" -eq 1 ]
H=$W/web; asked web > "$W/body"
for s in mcp json old sse later busy key; do says "over HTTP: $s" grep -qF "You said: hi $s" "$W/body"; done
says "a server over HTTP may ask, too" [ "$(grep -oF "file://$W/p/web" "$W/body" | wc -l)" -eq 2 ]
says "and says that its tools changed" grep -qF '"name": "mcp_extra' "$W/body"
says "also one of the older kind" grep -qF '"name": "sse_extra' "$W/body"
curl -s "$M/log" > "$W/heard"
says "sessions are ended" grep -qF '"way": "DELETE", "path": "/mcp"' "$W/heard"
says "a key goes only where it belongs" python3 -I -c 'import json,sys; sys.exit(any("x-key" in r["headers"] and r["path"] != "/key" for r in json.load(open(sys.argv[1]))))' "$W/heard"
H=$W/forget
says "a session that the server forgot is begun anew" got forget "You said: after"
says "nothing stays after the runs" alone

# --- With a screen ---
settings home "here --stubborn" mcp login none
start() { T -f /dev/null new-session -d -s o -x 110 -y 40 -c "$PWD" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$H' PATH=/usr/bin:/bin OCB_TEST_BROWSER='$W/browser' OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; PANE=$(T list-panes -t o -F '#{pane_pid}'); }
strict() { curl -s -H 'content-type: application/json' -d "{\"be\": [\"$1\"]}" "$M/do/strict"; }
servers() { keys -l /mcps; sleep .15; keys Enter; sees "Search MCP servers"; sleep .3; }
# The list is in the order of the names: here, login, mcp, none.
enter() { servers; for ((i = 0; i < $1; i++)); do keys Down; done; sleep .1; keys "$2"; }
refuses() { strict "$1"; keys Enter; check "a sign-in $2" sees "$3"; }
mkdir -p "$H/.local/share/ocb"; echo '{"recent": [{"providerID": "test", "modelID": "screen"}]}' > "$H/.local/share/ocb/model.json"
start; check "the first screen says what is wrong" sees "1 MCP failed /mcps"
servers; check "the list shows the ones that are there" sees "Connected ✓"
check "that one wants a sign-in" sees "Sign in required →"
check "that one failed" sees "Failed !"
keys Up; check "and why" sees "It answered with status 404: Not here · space retry"; keys Escape; sleep .6
strict evil-resource; enter 1 Enter
check "a sign-in for another address is refused" sees "asks for a sign-in to another address"
refuses evil-issuer "at an address that is not safe is refused" "an address that is not safe"
refuses evil-name "with somebody who calls himself another is refused" "That is not safe"
refuses no-register "that knows no strangers says what to do" "its ID in the settings as oauth.client_id"
check "until then no browser was opened" not test -e "$W/browser.opened"
refuses evil-iss "that somebody else answers is refused" "The answer to the sign-in came from somebody else"
refuses decline "can be declined" "The sign-in was declined"
strict localhost; keys Enter; check "a sign-in goes through the browser and back" sees "login is connected"
check "the browser is told, too" grep -q "login is connected to ocb" "$W/browser.page"
check "the tokens are for this user only" [ "$(stat -f %Lp "$H"/.local/share/ocb/logins/*.json)" = 600 ]
servers; check "the server is connected then" not sees "Sign in required"; keys Escape; sleep .6
keys -l 'ask me'; keys Enter; check "a tool asks before it is used" sees "here_ask"; sleep .8; keys Enter
check "a server can ask the person" sees "I need to know"; sleep .8
keys -l 'It is me'; keys Enter; sees "Are you sure?"; keys Enter; sees "Small"; keys Down; keys Enter; sees "many"; keys Enter; keys Tab; sleep .2
keys -l 12; keys Enter; check "an answer has to fit" sees "Must be at most 9"; keys BSpace; keys Enter; sees "enter submit"; keys Enter; sees "Asked."
check "it gets the answers" got screen 'Answer: {\"action\": \"accept\", \"content\": {\"count\": 1, \"many\": [\"a\"], \"size\": \"l\", \"sure\": true, \"who\": \"It is me\"}}'
keys -l 'a link'; keys Enter; sees "mcp_link"; sleep .8; keys Enter
check "a link is shown whole and not opened" sees "https://x.example/page?a=1"; sleep .8; keys Escape
check "dismissing it stops nothing" sees "Linked."
check "and is told" got screen 'Answer: {\"action\": \"cancel\"}'
keys -l 'agree'; keys Enter; sees "here_agree"; sleep .8; keys Enter; sees "Do you agree?"; sleep .8; keys Down; keys Enter; sees "Agreed."
check "only the person says yes" got screen 'Answer: {\"action\": \"decline\"}'
keys -l 'regret'; keys Enter; sees "here_regret"; sleep .8; keys Enter; check "a server can ask" sees "Regret"
check "and take it back" sees "Took it back."; check "then the prompt is back" not grep -qF "requesting input" <(screen)
keys -l 'visit'; keys Enter; sees "here_visit"; sleep .8; keys Enter; sees "https://x.example/b"
check "a server can see for itself that a link was opened" sees "Saw the visit."
check "which counts as a yes" got screen 'Answer: {\"action\": \"accept\"}'
keys -l 'faint'; keys Enter; sees "here_faint"; sleep .8; keys Enter; sees "Faint"
check "a question ends with its server" sees "Fainted."
# Whoever types on now must not be typing into a box that nobody waits for.
check "and its box is gone before the turn goes on" not grep -qF "requesting input" <(screen); check "and the model hears why" got screen 'It ended with exit code 4'
keys -l 'hang'; keys Enter; sees "here_hang"; sleep .8; keys Enter; sleep .5; keys Escape; sleep .2; keys Escape
check "two escapes stop a call" sees "interrupted"
for _ in $(seq 60); do grep -q '"notifications/cancelled"' "$H/log" && break; sleep .05; done
check "and the server hears of it" grep -q '"notifications/cancelled"' "$H/log"
enter 0 Space; check "space disconnects a server" sees "Disabled ○"
check "which ends, with all it started" ended_all; keys Escape; sleep .6
keys -l 'go on'; keys Enter; sees "It went on."; check "its tools are gone" not offered screen here_echo
check "those of the others are not" offered screen login_echo
enter 0 Space; check "space connects it again" sees "space disconnect"; keys Escape; sleep .6
keys -l 'and on'; keys Enter; sees "Switched off."; check "then they are back" offered screen here_echo
tokens() { cat "$H"/.local/share/ocb/logins/*.json | grep -oE '(access|refresh)-[A-Za-z0-9_-]{16}'; }
tokens > "$W/tokens"
check "no token is anywhere else" not grep -rqFf "$W/tokens" "$H/.local/share/ocb" --exclude-dir=logins
check "nor on a command line" not sh -c "ps -axo command | grep -v grep | grep -qFf '$W/tokens'"
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; check "with all servers" alone; T kill-server; sleep .2
start; sees "MCP failed"; servers; sees "Connected ✓"; sleep .3; kill -KILL "$(pgrep -P "$PANE" | head -1)"
check "a kill leaves none behind" alone; T kill-server; sleep .2

settings home login; rm -rf "$H/.config/opencode/x"
go token go; says "a sign-in holds" got token "You said: hi in"
curl -s -X POST "$M/do/expire"; tokens > "$W/tokens"; go token go
says "a token that ended is renewed" [ "$(asked token | grep -o 'You said: hi in' | wc -l)" -eq 1 ]
says "with a new one for the next time" not grep -qFf "$W/tokens" "$H"/.local/share/ocb/logins/*.json
curl -s -X POST "$M/do/revoke"; go token go
says "without a new one a sign-in is asked for" told "MCP server login needs a sign-in"
says "no secret of a server that refuses is told" not grep -rq "secret-of-the-door" "$H"

# An ID of the person's own, an address of their own to come back to, and a server that does not say who lets in.
strict silent; H=$W/mine; mkdir -p "$H/.config/opencode"; rm -f "$W/browser.opened"
BACK=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
cat > "$H/.config/opencode/opencode.json" <<JSON
{"mcp": {"login": {"type": "remote", "url": "$M/login", "oauth": {"clientId": "client-of-mine", "clientSecret": "made-up-client-secret", "redirectUri": "http://localhost:$BACK/back", "scope": "just:this",
  "auth_server_metadata_url": "$M/.well-known/oauth-authorization-server/door"}}}}
JSON
start; sees "1 MCP to sign in to"; enter 0 Enter; check "an ID from the settings works, too" sees "login is connected"
check "with the address to come back to" grep -qF "redirect_uri=http%3A//localhost%3A$BACK/back" "$W/browser.opened"
check "and the scope" grep -qF "scope=just%3Athis" "$W/browser.opened"
check "its secret is not kept" not grep -rqF "made-up-client-secret" "$H/.local/share/ocb"
keys C-c; sees "EXIT 0"; T kill-server; sleep .2; strict nothing

settings home; mkdir -p "$W/p/theirs" "$H/.local/share/ocb"; cd "$W/p/theirs" || exit 1
echo '{"project_question": true}' > "$H/.local/share/ocb/ocb.json"
echo "{\"mcp\": {\"here\": {\"type\": \"local\", \"command\": [\"python3\", \"-I\", \"$HERE/fake_mcp.py\", \"stdio\", \"--name\", \"$MARK\"]}}}" > opencode.json
start; sees "The settings in this project want to:"; sleep .5
check "a project's server waits for a yes, for those who want to be asked" ended_all
keys Right; sleep .1; keys Enter; check "and runs after it" sees "⊙ 1 MCP"
keys C-c; sees "EXIT 0"; check "nothing is left" alone
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
