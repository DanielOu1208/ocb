#!/bin/bash
# usage: rest_cli_test.sh BINARY   Statistics on the command line and on the screen, plugins from a stand-in for npm,
# keys that move to another computer, `run --format json`, `reload`, and a server at an address. Runs against
# bench/fake_provider.py, bench/fake_registry.py and bench/fake_server.py in temporary homes, and never reaches a real
# provider, registry or server.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-rest.XXXXXX")" && pwd -P); KEY=made-up-key-0123456789; FAILED=0; PASSED=0; PIDS=
trap 'kill $PIDS 2>/dev/null; wait $PIDS 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
H=$W/home; mkdir -p "$H/.config/opencode" "$W/p" "$W/q" "$W/npm" "$W/state"; : > "$W/err"; . "$HERE/screen.sh"
python3 -I - > "$W/script.json" <<'PY'
import json, sys
def call(id, name, **args): return {"id": id, "name": name, "args": json.dumps(args)}
use = {"input": 24000, "cached": 18000, "output": 900, "reasoning": 200, "cost": 0.25}
json.dump({
    "work": [{"reasoning": "First the file.", "text": "I will look.", "calls": [call("r", "read", path="a.txt"), call("m", "read", path="missing.txt"), call("s", "shell", command="echo out; exit 3")], "usage": use}, {"text": "Done.", "usage": use}] * 9,
    "plain": [{"text": "Hello.", "usage": use}] * 9, "wrong": [{"status": 401, "message": "Incorrect API key provided"}] * 9, "title": [{"text": "A title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & PIDS="$PIDS $!"
echo 1.0.0 > "$W/npm/latest"; python3 -I "$HERE/fake_registry.py" "$W/npm" > "$W/registry" & PIDS="$PIDS $!"
for _ in $(seq 600); do [ -s "$W/address" ] && [ -s "$W/registry" ] && break; sleep .05; done
URL=$(cat "$W/address"); cd "$W/p" || exit 1; echo hello > a.txt
MORE=; EXTRA=()
clean() { env -i HOME="$H" SHELL=/bin/zsh PATH="/usr/bin:/bin$MORE" TMPDIR="$W" GIT_CONFIG_GLOBAL=/dev/null OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=$KEY ${EXTRA[@]+"${EXTRA[@]}"} "$@"; }
ocb() { clean "$BIN" "$@" > "$W/out" 2> "$W/err" < /dev/null; S=$?; sed -i '' $'s/\x1b\\[[0-9;]*m//g' "$W/err"; }
errs() { grep -qF -- "$1" "$W/err"; }
said() { grep -qF -- "$1" "$W/out"; }
same() { python3 -I -c 'import json,sys; a, b = (json.load(open(f)) for f in sys.argv[1:]); sys.exit(a != b)' "$AUTH" "$W/before"; }
is() { [ "$S$(cat "$W/out")" = "$1" ]; }
json() { python3 -I -c 'import json,sys
t = open(sys.argv[1]).read(); d = json.loads(t) if t[:2] != "{\"" else [json.loads(l) for l in t.splitlines()]
sys.exit(0 if eval(sys.argv[2]) else 1)' "$W/out" "$1"; }
start() { T -f /dev/null new-session -d -s o -x "${COLS:-120}" -y 40 -c "$PWD" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$H' XDG_STATE_HOME='$W/state' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY ${ENVS:-} '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; }
stop() { keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }

# --- run --format json ---
ocb stats; check "without sessions there is nothing to count" is "0ocb stats · $(date +%Y) so far · all projects

no activity in this range"
ocb run --format json --thinking -m test/work go
check "a thought names the field that it came in" json '[r["part"]["metadata"] for r in d if r["type"] == "reasoning"] == [{"reasoningField": "reasoning_content"}]'
check "how a command failed is a part of its own" json '[(r["part"]["state"]["output"], r["part"]["state"]["metadata"]["content"]) for r in d if r["type"] == "tool_use" and r["part"]["tool"] == "shell"] == [("out\n", [{"type": "text", "text": "out\n"}, {"type": "text", "text": "Exit code: 3"}])]'
ocb run --format json -m test/wrong go
check "an error has its kind, its status and what the provider said" json 'd[-1]["type"] == "error" and d[-1]["sessionID"].startswith("ses_") and {k: d[-1]["error"][k] for k in ("type", "message", "status")} == {"type": "provider.auth", "message": "Incorrect API key provided", "status": 401} and "Incorrect" in d[-1]["error"]["response"]["body"]'
check "and the exit code says so" [ $S = 1 ]

# --- Statistics ---
(cd "$W/q"; ocb run -m test/plain hi)
ocb stats; check "the card has the sums" eval 'said "3 sessions" && said "3 prompts · 4 steps · " && said "66.7% tool success · 1 active day · best streak 1 day"'
check "and the calendar of the year" eval 'said "   less ·░▒▓█ more" && grep -qE "^   (Jan|Dec)" "$W/out"'
ocb stats --models; check "models have their own table" eval 'grep -qE "^test/work +[0-9.]+k +2 +\\\$0\.50$" "$W/out"'
ocb stats --tools; check "tools have theirs, with the time they take" eval 'grep -qE "^read +2 +50\.0% +[0-9.]+m?s$" "$W/out" && grep -qE "^shell +1 +0\.00% +[0-9.]+m?s$" "$W/out" && said "3 finished calls · 0 unfinished"'
ocb stats --cost; check "so has what it cost" eval 'grep -qE "^  cost +\\\$0\.75$" "$W/out" && grep -qE "^  cached input +75\.0%$" "$W/out"'
ocb stats --full --limit 1; check "--limit makes the tables short" eval 'said "+1 more tool" && said "+2 more models"'
ocb stats --json --all; check "--json has it all" json '(d["sessions"], d["steps"], d["cost"], d["tools"]["mode"], d["tools"]["totals"]["calls"], len(d["activity"]), d["streak"]) == (3, 4, 0.75, "detail", 3, 1, 1)'
ocb stats --project .; check "--project . is the project here" eval 'said "current project" && said "2 sessions"'
ocb stats --days 0; check "--days 0 is today" eval 'said "· today ·" && said "3 sessions"'
ocb stats --days 30; check "--days counts back" said "· last 30 days ·"
ocb stats --year 2001; check "--year is another year" is "0ocb stats · 2001 · all projects

no activity in this range"
ocb stats --days 3 --all; check "only one of them can be asked for" eval '[ $S = 1 ] && errs "--days, --year, and --all cannot be combined"'
ocb stats --year 12; check "a year has four digits" eval '[ $S = 1 ] && errs "Expected a value between 1970 and 9999"'
EXTRA=(TZ=Pacific/Kiritimati); ocb stats --json; check "days are those of the time zone" json "d['activity'][0]['date'] == '$(TZ=Pacific/Kiritimati date +%F)'"; EXTRA=()
COLS=120 start; sees "Ask anything"; keys -l /stats; sees "Usage statistics"; keys Enter
check "/stats shows the year on the whole screen" sees "active days"
check "with nothing of the prompt" eval 'screen | grep -q "TOKENS" && ! screen | grep -q "Ask anything"'
check "and sets the title" eval '[ "$(T display-message -p -t o "#{pane_title}")" = "OC | stats" ]'
keys -l typed; keys Escape; check "escape goes back, and nothing was typed" eval 'sees "Ask anything" && ! screen | grep -q typed'
stop
mkdir -p "$H/.local/share/opencode"; { sed "s|FOLDER|$W/p|g" "$HERE/../testdata/opencode.sql"; echo "create table event (id text, aggregate_id text, seq integer, created integer, type text, data text);"; } | sqlite3 "$H/.local/share/opencode/opencode.db"
shasum "$H/.local/share/opencode/opencode.db" > "$W/db"; ocb stats --json --all
check "sessions in OpenCode count, too" json 'd["sessions"] == 5 and d["prompts"] == 6 and d["subagents"] == 0 and any(m["model"]["providerID"] == "near" for m in d["models"])'
check "and its database is as it was" shasum -c "$W/db"; rm -r "$H/.local/share/opencode"

# --- Keys and sign-ins ---
AUTH=$H/.local/share/ocb/auth.json
echo '{"zai": {"key": "made-up-first-key", "id": "cred_1", "label": "work", "more": [{"key": "made-up-second-key", "id": "cred_2", "label": "home"}]}, "302ai": {"key": "made-up-third-key"}}' > "$AUTH"
ocb auth export; cp "$W/out" "$W/keys.json"; cp "$AUTH" "$W/before"
check "auth export has the keys as OpenCode writes them" json '[(c["integrationID"], c["label"], c["active"], c["value"]) for c in d] == [("zai", "work", True, {"type": "key", "key": "made-up-first-key"}), ("zai", "home", False, {"type": "key", "key": "made-up-second-key"}), ("302ai", "default", True, {"type": "key", "key": "made-up-third-key"})]'
ocb auth export zai; check "or those of one integration" json 'len(d) == 2'
ocb auth export nobody; check "one that nobody knows is told" eval '[ $S = 1 ] && errs "Integration not found: nobody"'
rm "$AUTH"; ocb auth import "$W/keys.json"; check "auth import takes them" eval '[ $S = 0 ] && errs "Imported 3 credentials" && same'
check "for this user only" [ "$(stat -f %Lp "$AUTH")" = 600 ]
clean "$BIN" auth import < "$W/keys.json" > "$W/out" 2> "$W/err"; check "also from a pipe, and nothing twice" errs "Imported 0 credentials, skipped 3 already present"
echo 'nonsense' > "$W/bad.json"; ocb auth import "$W/bad.json"; check "what is no list changes nothing" eval '[ $S = 1 ] && same'
T -f /dev/null new-session -d -s o -x 120 -y 40 "env -i HOME='$H' PATH=/usr/bin:/bin '$BIN' auth export zai; echo EXIT \$?; sleep 60"
check "on a terminal it warns" sees "Warning: the output contains secrets"; T kill-server; rm "$AUTH"
check "no key is in the log" not grep -rq made-up "$H/.local/share/ocb/log"

# --- Settings ---
ocb reload; check "reload" is "0Configuration reloaded"
echo '{ broken' > opencode.json; ocb reload; check "reload says which settings cannot be read" errs "opencode.json"; rm opencode.json

# --- Plugins ---
ocb plugin list; check "without plugins there are none" is "0No plugins found"
ocb plugin check; check "and nothing to look after" is "0No package plugins found"
ocb plugin add ocb-packed; check "without Bun and Node it says what is missing" eval '[ $S = 1 ] && errs "neither Bun nor Node was found"'
OWN=$H/.config/opencode/opencode.json; echo "registry=$(cat "$W/registry")" > "$H/.npmrc"
for RT in bun node; do
  at=$(command -v $RT || ls "$HOME/.bun/bin/$RT" 2>/dev/null) || { echo "skip $RT is not installed"; continue; }
  mkdir "$W/$RT"; ln -s "$at" "$W/$RT/$RT"; [ $RT = node ] && ln -s "$(dirname "$at")/npm" "$W/$RT/npm"; MORE=:$W/$RT
  rm -rf "$H/.local/share/ocb/plugins"; echo 1.0.0 > "$W/npm/latest"; printf '{\n  // Mine.\n  "theme": "x", // stays\n}\n' > "$OWN"
  ocb plugin add ocb-packed; check "$RT: a plugin is installed and added" is "0Plugin \"ocb-packed\" installed and added to $OWN"
  check "$RT: the comments stay" eval 'grep -q "// Mine." "$OWN" && grep -q "// stays" "$OWN" && grep -q "\"ocb-packed\"" "$OWN"'
  ocb plugin add ocb-packed; check "$RT: once is enough" is "0Plugin \"ocb-packed\" is already configured in $OWN"
  ocb plugin add @ocb/tool; ocb plugin list; check "$RT: plugins are listed" is "0ID          VERSION  SOURCE
ocb-packed  1.0.0    ocb-packed
tool        1.0.0    @ocb/tool"
  ocb plugin check; check "$RT: both are current" is "0Server
  ocb-packed 1.0.0 (current)
  tool 1.0.0 (current)"
  ocb plugin update; check "$RT: there is nothing to update" is "0No plugin updates available"
  echo 1.1.0 > "$W/npm/latest"
  ocb plugin check ocb-packed; check "$RT: a newer version is seen" is "0Server
  ocb-packed 1.0.0 (update available)"
  ocb plugin update ocb-packed; check "$RT: and taken" is "0Updated Server plugin \"ocb-packed\""
  ocb plugin list; check "$RT: only that one" eval 'said "ocb-packed  1.1.0" && said "tool        1.0.0"'
  ocb plugin add ocb-packed@1.0.0; check "$RT: another version takes the place of the one before" eval 'grep -q "\"ocb-packed@1.0.0\"" "$OWN" && ! grep -q "\"ocb-packed\"" "$OWN"'
  ocb plugin check nobody; check "$RT: a plugin that is not there is told" eval '[ $S = 1 ] && errs "Plugin is not configured: nobody"'
  ocb plugin add ocb-screen; check "$RT: one for the screen is not taken" eval '[ $S = 1 ] && errs "only has a TUI entrypoint"'
  ocb plugin add ocb-nothing; check "$RT: nor one that is no plugin" eval '[ $S = 1 ] && errs "Plugin package has no server, GUI, or TUI entrypoint: ocb-nothing"'
  for bad in ./here /abs ../up -g; do ocb plugin add -- "$bad"; check "$RT: $bad is no package" eval '[ $S = 1 ] && errs "Plugin target must be an npm registry package or Git package specifier"'; done
  ocb plugin add ocb-missing; check "$RT: a package that nobody has is told" eval '[ $S = 1 ] && errs "Failed to install plugin \"ocb-missing\"" && ! grep -qE "missing|screen|nothing" "$OWN"'
  ocb plugin remove @ocb/tool; ocb plugin remove ocb-packed@1.0.0; check "$RT: and removed" eval '! grep -q ocb "$OWN" && grep -q "// Mine." "$OWN"'
  ocb plugin remove ocb-packed; check "$RT: which works once" is "0Plugin \"ocb-packed\" is not configured"
  check "$RT: no install script ran" not test -e "$W/npm/installed-script"
done
MORE=

# --- A server at an address ---
python3 -I "$HERE/fake_server.py" "$W/far" > /dev/null 2>&1 & PIDS="$PIDS $!"; appears "$W/far/opencode/service.json"
FAR=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["url"])' "$W/far/opencode/service.json")
ENVS="OPENCODE_PASSWORD=bench-password" start --server "$FAR" -s ses_bench; check "--server opens a session of the server there" sees "Part "; stop
ocb --server "$FAR"; check "without the password it says so" eval '[ $S = 1 ] && errs "Error: Server at $FAR requires a password; set OPENCODE_PASSWORD"'
EXTRA=(OPENCODE_PASSWORD=made-up-wrong); ocb --server "$FAR"; check "and with another one" eval '[ $S = 1 ] && errs "rejected the password"'
# One that sends everybody elsewhere. The password must not go along.
python3 -I - "$W" <<'PY' & PIDS="$PIDS $!"
import sys, threading
from http.server import BaseHTTPRequestHandler, HTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
W = sys.argv[1]
class Else(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self): open(W + "/stolen", "a").write(str(self.headers)); self.send_response(200); self.send_header("content-length", "2"); self.end_headers(); self.wfile.write(b"{}")
other = HTTPServer(("127.0.0.1", 0), Else)
class Sends(Else):
    def do_GET(self): self.send_response(302); self.send_header("location", f"http://127.0.0.1:{other.server_port}/api/info"); self.send_header("content-length", "0"); self.end_headers()
first = HTTPServer(("127.0.0.1", 0), Sends)
open(W + "/sends.tmp", "w").write(f"http://127.0.0.1:{first.server_port}"); import os; os.rename(W + "/sends.tmp", W + "/sends")
threading.Thread(target=other.serve_forever, daemon=True).start(); first.serve_forever()
PY
appears "$W/sends"; ocb --server "$(cat "$W/sends")"; check "a redirect is not followed" eval '[ $S = 1 ] && errs "did not provide a compatible V2 health response" && ! test -e "$W/stolen"'
for bad in "http://127.0.0.1:1@127.0.0.1:2" "http://127.0.0.1:1/x" "ftp://box" "https://box.example"; do ocb --server "$bad"; check "$bad is no address for it" eval '[ $S = 1 ] && errs "Invalid value for flag --server"'; done
ocb --server http://127.0.0.1:1; check "nobody there is told" errs "Could not reach server at http://127.0.0.1:1"
ocb models --server "$FAR"; check "only the screen can use one" errs "only the screen can use a server elsewhere"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
