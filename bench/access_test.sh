#!/bin/bash
# usage: access_test.sh BINARY   What is asked for and what runs, against the recording of OpenCode 2.6.6: with no
# settings, with "ask" for everything, in Plan, with rules that forbid, and with "autoaccept". Then the command line:
# help, errors, exit codes, sessions, servers and the log. Runs against bench/fake_provider.py in temporary homes, and
# never reaches a real provider.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-access.XXXXXX")" && pwd -P); KEY=made-up-key-0123456789; FAILED=0; PASSED=0
mkdir -p "$W/home/.config/opencode" "$W/p" "$W/outside"; : > "$W/err"; . "$HERE/screen.sh"
# Each line: what "ask" for everything asks for, what it is asked for with no settings, and the call. From
# ask-everything.tsv and no-settings.build.tsv of the recording. O stands for the folder outside.
cat > "$W/calls.txt" <<'TXT'
read a.txt||read {"path": "a.txt"}
read .env|read .env|read {"path": ".env"}
read .env.local|read .env.local|read {"path": ".env.local"}
read .env.example||read {"path": ".env.example"}
read sub/.env|read sub/.env|read {"path": "sub/.env"}
read .envrc||read {"path": ".envrc"}
read .||read {"path": "."}
external_directory O/* THEN read O/x.txt||read {"path": "../outside/x.txt"}
external_directory O/* THEN read O/.env|read O/.env|read {"path": "../outside/.env"}
edit new.txt||write {"path": "new.txt", "content": "hi\n"}
edit .env||write {"path": ".env", "content": "A=2\n"}
external_directory O/* THEN edit O/new.txt||write {"path": "../outside/new.txt", "content": "hi\n"}
edit a.txt||edit {"path": "a.txt", "oldString": "hello", "newString": "bye"}
external_directory O/* THEN edit O/x.txt||edit {"path": "../outside/x.txt", "oldString": "x", "newString": "y"}
glob *.txt||glob {"pattern": "*.txt"}
external_directory O/* THEN glob *||glob {"pattern": "*", "path": "../outside"}
grep A=||grep {"pattern": "A="}
external_directory O/* THEN grep x||grep {"pattern": "x", "path": "../outside"}
shell ls||shell {"command": "ls"}
shell cat .env||shell {"command": "cat .env"}
shell cat ../outside/x.txt||shell {"command": "cat ../outside/x.txt"}
external_directory O/* THEN shell ls||shell {"command": "cd ../outside && ls"}
external_directory O/* THEN shell ls||shell {"command": "ls", "workdir": "../outside"}
shell rm new.txt||shell {"command": "rm new.txt"}
shell rm -rf build||shell {"command": "rm -rf build"}
shell git commit --allow-empty -m 'one two'||shell {"command": "git commit --allow-empty -m 'one two'"}
shell git push --force||shell {"command": "git push --force"}
shell echo hi > ../outside/out.txt||shell {"command": "echo hi > ../outside/out.txt"}
shell git add a.txt, npm test||shell {"command": "git add a.txt && npm test"}
shell cat a.txt, sort, uniq -c||shell {"command": "cat a.txt | sort | uniq -c"}
shell echo $(whoami), whoami||shell {"command": "echo $(whoami)"}
shell FOO=1 make all||shell {"command": "FOO=1 make all"}
shell bash -c 'ls; pwd'||shell {"command": "bash -c 'ls; pwd'"}
shell wc -l "$f"||shell {"command": "for f in *.txt; do wc -l \"$f\"; done"}
subagent explore||subagent {"agent": "explore", "description": "Look around", "prompt": "look"}
TXT
python3 -I - "$W" > "$W/script.json" <<'PY'
import json, sys
calls = []
for i, line in enumerate(open(sys.argv[1] + "/calls.txt")):
    name, args = line.rstrip("\n").split("|", 2)[2].split(" ", 1) if line.count("|") == 2 else line.rstrip("\n").split("||", 1)[1].split(" ", 1)
    calls.append({"id": f"call_{i}", "name": name, "args": args})
# One call for each step, because the calls of one step share a refusal.
steps = [{"calls": [c]} for c in calls] + [{"text": "Done."}]
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
forbidden = ["for f in a.txt; do rm \"$f\"; done", "bash -c 'rm a.txt'", "\"rm\" a.txt", "/bin/rm a.txt", "FOO=1 rm a.txt", "x=rm; $x a.txt", "find . -name a.txt -exec rm {} \\;", "eval 'rm a.txt'", "ls && rm a.txt", "cat <<E\n$(rm a.txt)\nE"]
json.dump({
    "all": steps, "allask": steps, "hi": [{"text": "Hello **there**.\n\n- one\n"}] * 30, "title": [{"text": "A title"}] * 9,
    "plan": [call("write", path="new.txt", content="x"), call("write", path="~/.opencode/plan/one.md", content="x"), call("shell", command="echo ran > plan-ran.txt"), {"text": "Planned."}],
    "deny": [call("shell", command=c) for c in forbidden] + [call("read", path="link"), call("read", path="secret/k"), call("grep", path="link", pattern="."), call("write", path="link", content="x"), {"text": "Tried."}],
    "env": [call("read", path=".env"), {"text": "Went on."}, call("read", path=".env"), {"text": "Again."}, call("read", path="sub/.env"), {"text": "Third."}],
    "loop": [call("shell", command="echo same")] * 5 + [{"text": "Five times."}]}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address"); cd "$W/p" || exit 1
fresh() { cd "$W/p"; rm -rf "$W/p/"* "$W/p/".env* "$W/outside"; mkdir -p sub build secret "$W/outside"; echo hello > a.txt; echo A=1 | tee .env .env.local sub/.env "$W/outside/.env" > /dev/null; echo A= > .env.example; echo x > .envrc; echo x > "$W/outside/x.txt"; echo k > secret/k; ln -s secret/k link; }
clean() { env -i HOME="$W/home" SHELL=/bin/zsh PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=$KEY "$@"; }
ocb() { clean "$BIN" "$@" > "$W/out" 2> "$W/err" < /dev/null; S=$?; sed -i '' $'s/\x1b\\[[0-9;]*m//g' "$W/err"; }
told() { grep -qF -- "$1" "$W/err"; }
said() { grep -qF -- "$1" "$W/out"; }
SETTINGS=$W/home/.config/opencode/opencode.json
start() { T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$PWD" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; }
stop() { keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
model() { mkdir -p "$W/home/.local/share/ocb"; echo "{\"recent\": [{\"providerID\": \"test\", \"modelID\": \"$1\"}]}" > "$W/home/.local/share/ocb/model.json"; }

# --- What asks, against the recording ---
# Accepts everything and notes what was asked for, one line for each call.
cat > "$W/asker.py" <<'PY'
import json, re, subprocess, sys
want, field, out = [l.rstrip("\n") for l in open(sys.argv[1] + "/calls.txt")], int(sys.argv[2]), open(sys.argv[1] + "/err").read()
asked, now = [], []
for line in out.split("\n"):
    m = re.match(r"! permission requested: (\S+) \((.*)\); auto-rejecting$", line)
    if m: asked.append(f"{m[1]} {m[2]}")
o, bad = sys.argv[1] + "/outside", 0
rows = []
for l in want:
    ask, none = l.split("|")[0], l.split("|")[1]
    # A pipe can stand in a command, too: the recording's text ends before "||" or its own second field.
    if "||" in l: ask, none = l.split("||")[0], ""
    # Refused at the first question, so that is the only one there is.
    first = (ask if field == 0 else none).split(" THEN ")[0].replace("O/", o + "/")
    if first: rows.append(first)
for i, r in enumerate(rows):
    got = asked[i] if i < len(asked) else "nothing"
    if got != r: bad += 1; print("wanted", r, "| got", got)
print("asked", len(asked), "wanted", len(rows)); sys.exit(1 if bad or len(asked) != len(rows) else 0)
PY
fresh; clean git init -q .; ocb run -m test/all go
check "with no settings only the .env files are asked for, as in the recording" python3 -I "$W/asker.py" "$W" 1
check "and everything else ran" [ -e "$W/outside/new.txt" -a -e "$W/outside/out.txt" -a ! -e build -a "$(cat a.txt)" = bye ]
fresh; echo '{"permissions": [{"action": "*", "resource": "*", "effect": "ask"}]}' > "$SETTINGS"; ocb run -m test/allask go
check "with ask for everything the questions are those of the recording" python3 -I "$W/asker.py" "$W" 0
check "and nothing ran" [ ! -e "$W/outside/new.txt" -a -e build -a "$(cat a.txt)" = hello ]
rm "$SETTINGS"
ocb run -m test/loop go; check "the same call again and again is nobody's business" said "Five times."

# --- Plan, and rules that forbid ---
fresh; ocb run --agent plan -m test/plan go
check "Plan changes no file of the project" told "Error: Cannot use write to modify files outside the Plan directory: $W/home/.opencode/plan"
check "but writes plans in its folder" [ -e "$W/home/.opencode/plan/one.md" -a ! -e new.txt ]
check "and runs commands, as in OpenCode" test -e plan-ran.txt
echo '{"permission": {"bash": {"rm *": "deny"}, "read": {"secret/*": "deny"}, "edit": {"secret/*": "deny"}}}' > "$SETTINGS"
ocb run --auto -m test/deny go
check "what is forbidden stays so in loops, quotes, variables and other programs" [ -e a.txt -a "$(grep -c "^Error: P" "$W/err")" = 14 ]
check "and behind links" [ "$(cat secret/k)" = k ]
check "a command that nobody can read off is refused with a reason" told "Error: Portable shell scanner cannot analyze command: dynamic-command-name."
rm "$SETTINGS"

# --- The box ---
model env; start; sees "Build"; keys -l 'read it'; keys Enter
check "a .env file asks on the screen" sees "→ Read .env"
check "with what it is about" sees "Path: .env"
check "in OpenCode's words" sees "Allow once  Always allow  Reject"
sleep .6; keys C-f; check "ctrl+f gives it the whole window" sees "ctrl+f minimize"; keys C-f; sees "ctrl+f fullscreen"
keys Right; check "always says what it would allow" sees "This will always allow read for this project."
keys Enter; check "and the call goes on" sees "Went on."
keys -l 'again'; keys Enter; check "after that nothing asks in this project" sees "Again."
stop; start; sees "Build"; keys -l 'and now'; keys Enter
check "also after a restart" sees "Third."; stop
check "it is kept for this user only" [ "$(stat -f %Lp "$W/home/.local/share/ocb/permissions.jsonl")" = 600 ]
rm "$W/home/.local/share/ocb/permissions.jsonl"; curl -s "$URL/requests" > /dev/null
echo '{"permission": "ask"}' > "$SETTINGS"; model hi
start --auto -p "'say hello'"
check "--auto shows behind the agent, and --prompt is sent" sees "Build auto · hi"
check "it has its answer" sees "Hello there."; stop
start -c; check "--continue opens the last session" sees "Hello there."; stop
start -s ses_of_my_own; sees "Build"; keys -l 'hi there'; keys Enter; sees "Hello there."; stop
check "--session makes one with that ID" test -e "$W/home/.local/share/ocb/sessions/ses_of_my_own.jsonl"
rm "$SETTINGS"

# --- The command line ---
ocb --help; check "the help lists the commands" said "  session    Manage sessions"
ocb run --help; check "each has its own" said "  --worktree, -w [=name]    Start a new session in a new git worktree, optionally with this name"
ocb nonsense; check "a word that is no command fails with the help" [ $S = 1 -a "$(tail -1 "$W/err")" = '  No directory or command named "nonsense"' ]
ocb serve; check "what is not there is told by name" told '"serve" is not supported'
ocb run -m test/hi '[hi]' two words
check "run gives the answer as it came" [ "$S$(cat "$W/out")" = $'0Hello **there**.\n\n- one' ]
check "and all else on the other side" [ "$(cat "$W/err")" = $'\n> build · hi' ]
printf 'piped text\nsecond line\n' | clean "$BIN" run -m test/hi 'one' > /dev/null 2>&1
sees_now() { screen | grep -qF -- "$1"; }
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; r=[r["body"] for r in json.load(sys.stdin) if (r["body"] or {}).get("tools")][-1]; print(json.dumps(r["messages"][-1]["content"]))'; }
check "piped text goes behind the message" [ "$(asked)" = '"one\npiped text\nsecond line\n"' ]
ocb run -m test/hi 'see it' -f a.txt; check "a file goes into it" [ "$(asked)" = '"see it\n\n<file name=\"a.txt\">\nhello\n\n</file>"' ]
ocb run --format json -m test/hi x; check "JSON has one object on each line" python3 -I -c 'import json,sys; sys.exit([json.loads(l)["type"] for l in open(sys.argv[1])] != ["step_start", "text", "step_finish"])' "$W/out"
for wrong in "|You must provide a message" "--model none x|Invalid model reference: none" "--model test/hi#none x|Variant unavailable for test/hi: none" "--agent none -m test/hi x|Agent not found: \"none\"" "--file missing.txt x|File not found: missing.txt" "--fork x|--fork requires --continue or --session" "--session nonsense x|Expected a string starting with"; do
  ocb run ${wrong%%|*}; check "run ${wrong%%|*}: ${wrong#*|}" eval '[ $S = 1 ] && told "Error: ${wrong#*|}"'
done
ocb run -c -m test/hi more; ocb session list -n 1 --format json
check "sessions are listed as JSON" python3 -I -c 'import json,sys; r=json.load(open(sys.argv[1])); sys.exit(not (len(r) == 1 and list(r[0]) == ["id", "title", "updated", "created", "projectId", "directory"]))' "$W/out"
ID=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["id"])' "$W/out")
count() { ls "$W/home/.local/share/ocb/sessions" | grep -c '^ses_.*jsonl$'; }
BEFORE=$(count); ocb run -c --fork -m test/hi 'in a copy'; check "run --fork goes on in a copy" [ "$S$(count)" = "0$((BEFORE + 1))" ]
check "which has what was said before" eval 'curl -s "$URL/requests" | python3 -I -c "import json,sys; r=[r[\"body\"] for r in json.load(sys.stdin) if r[\"body\"]][-1]; sys.exit(0 if len(r[\"messages\"]) > 3 else 1)"'
ocb session export "$ID"; cp "$W/out" "$W/session.json"; check "a session is exported" python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d["info"]["id"] == sys.argv[2] and len(d["messages"]) > 1 else 1)' "$W/session.json" "$ID"
ocb session export --sanitize "$ID"; check "--sanitize leaves out what was said" not grep -qE 'Hello|two words|more' "$W/out"
ocb session delete "$ID"; ocb session import "$W/session.json"; check "and imported" [ "$S$(count)" = "0$((BEFORE + 1))" ]
ocb session export "$ID"; check "it is the same again" python3 -I -c 'import json,sys; a, b = (json.load(open(f))["messages"] for f in sys.argv[1:]); sys.exit(0 if a == b else 1)' "$W/session.json" "$W/out"
git init -q -b main . 2> /dev/null; git -c user.name=a -c user.email=a@localhost add -A; git -c user.name=a -c user.email=a@localhost commit -qm first
ocb run --worktree=aside -m test/hi x; check "run --worktree works in a new worktree" eval '[ $S = 0 ] && git worktree list | grep -q /aside'
rm -rf .git
ocb session delete "$ID"; check "one can be deleted" said "Session $ID deleted"
ocb session delete "$ID"; check "but only once" eval '[ $S = 1 ] && told "Session not found: $ID"'
ocb session export; check "export needs an ID without a terminal" told "Pass a session ID when running without an interactive terminal"
ocb models; check "models are listed" [ "$(grep -c '^test/hi$' "$W/out")" = 1 ]
printf '{\n  // My own.\n  "model": "test/hi", // the best\n}\n' > opencode.jsonc
ocb mcp add files --env A=1 -- /usr/bin/false x; ocb mcp add far --url https://a.example/mcp --header X-A=1
check "a server is added to the settings, and the comments stay" python3 -I -c 'import sys; t=open("opencode.jsonc").read(); sys.exit(not all(x in t for x in ["// My own.", "// the best", "\"command\": [\"/usr/bin/false\", \"x\"]", "\"X-A\": \"1\""]))'
ocb mcp add x; check "one without a program or an address is not" told "Provide either --url <url> or a command after --"
rm opencode.jsonc; ocb mcp add files -- /usr/bin/false; ocb mcp list; check "servers are listed with how they are" said "✗ files  failed: "
ocb mcp logout files; check "one without a sign-in has none to forget" said "No stored credentials for files"
echo '{"shop": {"key": "made-up-first-key", "id": "cred_1", "label": "work", "more": [{"key": "made-up-second-key", "id": "cred_2", "label": "home"}]}}' > "$W/home/.local/share/ocb/auth.json"
echo '{"provider": {"shop": {"npm": "@ai-sdk/openai-compatible", "options": {"baseURL": "'"$URL"'/v1"}, "models": {"m": {}}}}}' > opencode.json
ocb auth switch shop home; check "auth switch takes another key" eval '[ $S = 0 ] && python3 -I -c "import json,sys; e=json.load(open(sys.argv[1]))[\"shop\"]; sys.exit(0 if e[\"label\"] == \"home\" and e[\"more\"][0][\"label\"] == \"work\" else 1)" "$W/home/.local/share/ocb/auth.json"'
check "and prints none" not grep -q made-up "$W/out" "$W/err"; rm "$W/home/.local/share/ocb/auth.json" opencode.json
T -f /dev/null new-session -d -s o -x 100 -y 20 "env -i HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' '$BIN' auth login 302ai; echo EXIT \$?; sleep 60"
sees "API key for 302.AI: "; keys -l made-up-third-key; keys Enter; check "auth login knows the providers of the catalogue" sees "Connected 302.AI"
check "and shows no key while it is typed" not sees_now made-up-third-key; T kill-server
check "the key is kept" grep -q made-up-third-key "$W/home/.local/share/ocb/auth.json"; rm "$W/home/.local/share/ocb/auth.json"
echo '{"provider": {"zai-coding-plan": {"npm": "@ai-sdk/openai-compatible", "options": {"baseURL": "'"$URL"'/v1"}, "models": {"m": {}}}}}' > opencode.json
T -f /dev/null new-session -d -s o -x 130 -y 20 "env -i HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' '$BIN' auth login zai-coding-plan; echo EXIT \$?; sleep 60"
sees "API key for "; check "auth login says that Z.AI's plan is not for ocb" sees "Use ocb --opencode, or an ordinary Z.AI key."
keys -l made-up-fourth-key; keys Enter; check "and goes on" sees "EXIT 0"; T kill-server; rm -f opencode.json "$W/home/.local/share/ocb/auth.json"
ocb auth login azure; check "one that needs more says so" told "Azure cannot be used here: it needs more than a key"
ocb auth list; check "what connects a provider is told" said "OCB_TEST_PROVIDER_KEY"
# Signing in from the command line, with a script for a browser and a stand-in for who gives the sign-in.
printf '#!/bin/bash\nread -r url\n/usr/bin/curl -sL "$url" > "%s/page" 2>/dev/null &\n' "$W" > "$W/browser"; chmod +x "$W/browser"
python3 -I "$HERE/fake_mcp.py" http > "$W/mcp" & MCP=$!; python3 -I "$HERE/fake_account.py" --script "$W/script.json" > "$W/account" 2> /dev/null & ACCOUNT=$!
trap 'kill $SERVER $MCP $ACCOUNT; wait $SERVER $MCP $ACCOUNT 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/mcp" -a -s "$W/account" ] && break; sleep .05; done
export OCB_TEST_BROWSER=$W/browser
clean() { env -i HOME="$W/home" SHELL=/bin/zsh PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null OCB_TEST_PROVIDER_URL="${AT:-$URL}/v1" OCB_TEST_PROVIDER_KEY=$KEY OCB_TEST_BROWSER="$W/browser" ${AT:+OCB_TEST_LOGIN_URL=$AT} "$@"; }
rm -f opencode.json; ocb mcp add login --url "$(cat "$W/mcp")/login"; ocb mcp list; check "a server that wants a sign-in says so" said "⚠ login  needs authentication"
ocb mcp auth login; check "mcp auth signs in through the browser" [ "$S$(cat "$W/out")" = "0Connected login" ]
ocb mcp list; check "the server is connected then" said "✓ login  connected"
ocb mcp logout login; check "mcp logout forgets it" said "Removed OAuth credentials for login"
ocb mcp auth nobody; check "a server that is not there cannot be signed in to" told "MCP server not found: nobody"
rm -f opencode.json; AT=$(cat "$W/account"); ocb auth login openai --method chatgpt
check "auth login signs in to ChatGPT" [ "$S$(cat "$W/out")" = "0Connected OpenAI" ]
ocb auth list; check "the account is listed" said "ChatGPT plan"
ocb auth logout openai "ChatGPT plan"; check "auth logout signs out" [ "$S$(cat "$W/out")" = "0Removed account from OpenAI" ]
ocb auth list; check "and it is gone" not said "ChatGPT plan"; AT=
check "no token was printed or logged" not grep -rqE 'token-[0-9]+-secret' "$W/err" "$W/out" "$W/home/.local/share/ocb/log"
LOG=$W/home/.local/share/ocb/log/ocb.log
check "the log has what happened" grep -q 'message="session.execution.succeeded" sessionID=ses_' "$LOG"
check "and nothing that was said, and no key" not grep -qE "$KEY|piped|Hello|two words|rm -" "$LOG"
ocb run --print-logs --log-level debug -m test/hi x; check "--print-logs prints it" told 'level=DEBUG message="session.step.started"'
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
