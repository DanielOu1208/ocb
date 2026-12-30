#!/bin/bash
# usage: joined_test.sh BINARY   Several everyday features at once, each time also with a kill in the middle: undo
# after commands in the background and after subagents, an own command with a skill and a thinking level, a goal with a
# prompt that waits, a session of OpenCode that is copied, --auto below a subagent, a summary while a command runs, a
# request while something is selected, another theme over the diff viewer. Runs in tmux against bench/fake_provider.py
# in a temporary home and repository, and never reaches a real provider.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-joined.XXXXXX")" && pwd -P); H=$W/home; P=$W/p; DATA=$H/.local/share/ocb; OWN=$H/.config/opencode
mkdir -p "$P" "$OWN/skills/tidy" "$OWN/commands" "$H/.local/share/opencode"; cd "$P" || exit 1; FAILED=0; PASSED=0; . "$HERE/screen.sh"; : > "$W/err"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@localhost GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@localhost
python3 -I - $$ > "$W/script.json" <<'PY'
import json, sys
run = sys.argv[1]
def one(name, _id="call_1", **args): return {"id": _id, "name": name, "args": json.dumps(args)}
def call(name, **args): return {"calls": [one(name, **args)]}
def edit(old, new): return call("edit", path="a.txt", oldString=old, newString=new)
def use(n, **more): return {"usage": {"input": n, "cached": 0, "written": 0, "output": 5, "reasoning": 0}, **more}
helper = lambda about, job: call("subagent", agent="general", description=about, prompt=job)
json.dump({
    "back": [{"calls": [one("edit", "call_1", path="a.txt", oldString="hello", newString="goodbye"), one("shell", "call_2", command="sleep 0.7; echo late > late.txt", background=True)]}, {"text": "It is at work."}, {"text": "It is done."}],
    "boss": [helper("change it", "Change the file"), {"text": "Somebody does it."}, {"text": "I read the report."}, helper("run it", "Run the thing"), {"text": "It is run."}, {"text": "It has run."}],
    "kid": [edit("hello", "changed below"), {"text": "Changed below."}, {"calls": [one("shell", command="echo ran > ran.txt")]}, {"calls": [one("shell", command="for x in 1; do rm -rf keep; done")]}, {"text": "Ran it."}],
    "own": [{"text": "Shipped."}, {"text": "Shipped again."}],
    "aim": [call("shell", command="sleep 1; echo one"), {"text": "One."}, {"text": "The later one."}, {"text": json.dumps({"verdict": "continue", "reason": "two is missing", "next_step": "say two"})}, {"text": "Two."}, {"text": json.dumps({"verdict": "done", "reason": "both are there"})}, {"text": "Alone."},
        call("shell", command=f"sleep 71.{run}"), {"text": "From the command line."}, {"text": "And once more."}],
    "small": [use(9_000, **{"calls": [one("shell", command=f"echo begun; sleep 72.{run}", background=True)]}), use(9_100, text="It runs."), {"text": "## Objective\n- wait for it"}, {"text": "After the summary."}, {"text": "I heard that it ended."}],
    "asks": [{"text": "Some words to take."}, call("shell", command="echo asked > asked.txt"), {"text": "It was allowed."}],
    "typed": [{"text": "While it runs."}, {"text": "I saw it."}],
    "work": [{"text": "In the copy of theirs."}],
    "parts": [{"text": "never", "stall": 0}, call("shell", command="echo from the box; sleep 73." + run), {"text": "Slept."}, {"text": "Later one."}, edit("hello", "from the turn"), {"text": "Edited."}],
    "title": [{"text": "A title"}] * 40}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address" 2> "$W/server.err" & SERVER=$!
trap 'T kill-server 2>/dev/null; kill $SERVER; wait $SERVER 2>/dev/null; left=$(pgrep -f "^sleep 7[1-3]\.$$\$") && kill $left; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
cat > "$OWN/opencode.json" <<JSON
{"model": "near/back", "small_model": "near/title", "permission": {"rm *": "deny", "bash": {"*": "allow", "rm *": "deny"}}, "agent": {"general": {"model": "near/kid"}},
 "provider": {"near": {"npm": "@ai-sdk/openai-compatible", "options": {"baseURL": "$URL/v1", "apiKey": "made-up-key"},
  "models": {"back": {}, "boss": {}, "kid": {}, "own": {"variants": {"deep": {"reasoningEffort": "high"}}}, "aim": {}, "small": {"limit": {"context": 100000, "output": 8000}}, "asks": {}, "typed": {}, "work": {}, "parts": {}}}}}
JSON
printf -- '---\nmodel: near/own#deep\ndescription: Ships it\n---\nShip $1' > "$OWN/commands/ship.md"
printf -- '---\nname: tidy\ndescription: Tidies up\n---\nSweep every corner.' > "$OWN/skills/tidy/SKILL.md"
printf '#!/bin/sh\ncat > "%s/clip"\n' "$W" > "$W/clipboard"; chmod +x "$W/clipboard"
# begin MODEL [ARGUMENTS]: the app with this model.
begin() { local m=$1; shift; mkdir -p "$DATA"; echo "{\"recent\":[{\"providerID\":\"near\",\"modelID\":\"$m\"}]}" > "$DATA/model.json"; sed -i '' "s|\"model\": \"near/[a-z]*\", \"small|\"model\": \"near/$m\", \"small|" "$OWN/opencode.json"; start "$@"; }
start() { T -f /dev/null new-session -d -s o -x 120 -y 40 -c "$P" "env -i ${E[*]} '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; PANE=$(T list-panes -t o -F '#{pane_pid}'); sees " near"; }
E=(TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME="$H" TMPDIR="$W" PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=none OCB_TEST_CLIPBOARD="$W/clipboard")
app() { pgrep -P "$PANE" | head -1; }
# The first Ctrl+C may only clear the prompt. A second one that comes too late would end the shell of the window.
stop() { keys C-c; for _ in $(seq 12); do screen | grep -q "EXIT 0" && break; sleep .05; done; screen | grep -q "EXIT 0" || keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
crash() { kill -KILL "$(app)"; sees "EXIT 137"; T kill-server; sleep .2; }
newest() { ls -t "$DATA/sessions" | grep jsonl | head -1 | sed 's/.jsonl//'; }
say() { keys -l "$1"; sleep .1; keys Enter; }
leader() { keys C-x; sleep .1; keys "$1"; }
until_() { for _ in $(seq 120); do "$@" && return 0; sleep .05; done; return 1; }
has() { until_ grep -qs "$2" "$1"; }
# asked MODEL EXPRESSION: about the requests to a model so far.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; rows=[r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"].get("model")==sys.argv[1]]; sys.exit(0 if eval(sys.argv[2], {"all": rows, "json": json, "any": any, "len": len}) else 1)' "$1" "$2"; }
hexed() { printf "$1" | xxd -p | sed 's/../& /g'; }
mouse() { T send-keys -t o -H $(hexed "\033[<$1;$(($2 + 1));$(($3 + 1))$4"); }
at() { screen | python3 -I -c 'import sys
for y, l in enumerate(sys.stdin.read().split("\n")):
    if sys.argv[1] in l: print(l.index(sys.argv[1]), y); break' "$1"; }

git init -q -b main .; printf 'hello\nworld\n' > a.txt; mkdir keep; echo dear > keep/it.txt; git add -A; git commit -qm first

# --- Undo, after what goes on in the background ---
begin back; say 'start'; check "a command goes on in the background" sees "It is at work."
check "and its end is told" sees "It is done."; ID=$(newest)
say /undo; check "an undo takes back what the turn itself changed" has a.txt hello
check "and leaves what came after it" [ "$(cat late.txt)" = late ]
crash; start -s "$ID"; check "after a crash it is still undone" sees "1 message reverted"
leader r; check "and a redo brings it again" has a.txt goodbye
stop; git checkout -q a.txt; rm late.txt

# --- Subagents, with --auto, and undo ---
begin boss --auto; say 'have it changed'; check "a subagent changes a file" has a.txt "changed below"
sees "I read the report."; ID=$(newest); say /undo; check "an undo of the prompt says that a subagent's change stays" told "changed by a subagent"
check "and it does" grep -q "changed below" a.txt
for _ in 1 2 3; do keys C-u; sleep .05; done
say 'run it'; check "with --auto a subagent asks nobody" has ran.txt ran
check "but what is forbidden stays so" sees "It has run."; check "in a loop as well" [ "$(cat keep/it.txt)" = dear ]
check "and its model hears why" asked kid 'any("ermission denied" in json.dumps(x) or "deny" in json.dumps(x) for x in all)'
stop; git checkout -q a.txt; rm ran.txt

# --- An own command, with a skill and a level ---
begin back; keys -l '/ship this @tidy'; sleep .3; keys Escape; sleep .2; keys Enter; check "an own command goes to its model" sees "Shipped."
check "with the level that it names" asked own 'all[-1].get("reasoning_effort") == "high"'
check "and the skill in it" asked own 'any("Sweep every corner." in json.dumps(x) for x in all) and any("Ship this @tidy" in json.dumps(x) for x in all)'
check "the level stands under the prompt" sees "· deep"; ID=$(newest)
crash; start -s "$ID"; check "after a crash, too" sees "· deep"
say 'again'; check "and counts there" sees "Shipped again."; check "with the next request" asked own 'len(all) == 2 and all[-1].get("reasoning_effort") == "high"'
stop

# --- A goal, and a prompt that waits ---
begin aim; say '/goal say one and two'; sees "◎ goal"; sleep .2; keys -l 'one more thing'; sleep .1; leader Enter
check "a prompt can wait while a goal is worked for" sees "1 queued"
check "it is answered before the goal is looked at" sees "The later one."
check "the goal goes on until it is met" sees "◎ goal met"; sees "Two."
check "with what its reviewer found missing" asked aim 'any("two is missing" in json.dumps(x["messages"][-1]) for x in all)'
stop
run() { env -i "${E[@]}" "$BIN" run "$@" > "$W/out" 2> "$W/err"; }
run -c 'go on alone'; check "run -c goes on with a session whose goal is met" [ "$(cat "$W/out")" = Alone. ]
begin aim; say '/goal never ends'; begun 1; ID=$(newest); crash; check "a crash ends the command of a goal" gone 1
run -c 'and now'; check "run -c after a crash with a goal answers once" [ "$(cat "$W/out")" = "From the command line." ]
check "the goal rests" grep -q 'paused' "$DATA/sessions/$ID.jsonl"
start -s "$ID"; check "and the screen says so" sees "◎ goal paused"; stop

# --- A summary while a command runs ---
begin small; say 'start it'; check "a command runs" begun 2; sees "It runs."
say /compact; check "a summary is written meanwhile" sees "─ Compaction"; sleep .2
check "the command still runs, and is counted" sees "↓ 1 shell"
say 'go on'; check "the session goes on" sees "After the summary."; ID=$(newest)
crash; check "a crash ends it" gone 2; start -s "$ID"; say 'what of it'; check "and the next prompt tells the model" sees "I heard that it ended."
check "in the words of the report" asked small 'any("restarted" in json.dumps(x["messages"][-3:]) for x in all[-1:])'
stop

# --- What the person runs, and a prompt meanwhile ---
begin typed; keys -l '!'; keys -l 'sleep 1.2; echo typed out$((1+1))put'; keys Enter; sleep .3
say 'meanwhile'; check "a prompt is answered while a command of the person runs" sees "While it runs."
check "whose output comes later" sees "typed out2put"
say 'and now'; check "and the model hears of it" sees "I saw it."; check "with what it printed" asked typed '"typed out2put" in json.dumps(all[-1]) and "executed by the user" in json.dumps(all[-1])'
stop

# --- A request while something is selected ---
sed -i '' 's/"bash": {"\*": "allow"/"bash": {"*": "ask"/' "$OWN/opencode.json"; echo '{"terminal":{"copy":"manual"}}' > "$OWN/cli.json"
begin asks; say 'talk'; sees "Some words to take."; say 'run something'
set -- $(at "Some words"); mouse 0 "$1" "$2" M; mouse 32 $(($1 + 9)) "$2" M; mouse 0 $(($1 + 9)) "$2" m
check "a request comes while something is selected" sees "Allow once"; sleep .6
keys C-c; check "ctrl+c copies what is selected" has "$W/clip" "Some words"
check "and answers nothing" sees "Allow once"
keys Enter; check "enter still answers the request" sees "It was allowed."; check "and the command has run" has asked.txt asked
stop; rm asked.txt "$OWN/cli.json"; sed -i '' 's/"bash": {"\*": "ask"/"bash": {"*": "allow"/' "$OWN/opencode.json"

# --- Another theme over the diff viewer ---
echo changed > a.txt; begin back; keys -l /diff; sleep .2; keys Enter; check "the diff viewer opens on the first screen" sees "+ changed"
T capture-pane -e -p -t o > "$W/before"; keys C-p; sees "Commands"; keys -l 'switch theme'; sleep .2; keys Enter; sees "Search themes"; keys -l github; sleep .3; keys Enter; sleep .4
check "it stays there with another theme" sees "+ changed"
check "in other colours" eval 'T capture-pane -e -p -t o > "$W/after"; ! cmp -s "$W/before" "$W/after"'
check "that can be read" python3 -I "$HERE/contrast.py" read 0d1117 "$W/after"
crash; start; check "after a crash the theme is still that" eval 'say /themes; until_ eval "screen | grep -q \"github .*current\""'; keys Escape; sleep .2; stop; git checkout -q a.txt

# --- A copy of a session of OpenCode ---
sed "s|FOLDER|$P|g" "$HERE/../testdata/opencode.sql" | sqlite3 "$H/.local/share/opencode/opencode.db"; shasum "$H/.local/share/opencode/opencode.db" > "$W/db"
begin work; say /sessions; check "a session of OpenCode says that it is one" sees "OpenCode"
keys -l "$(sqlite3 "$H/.local/share/opencode/opencode.db" "select title from session_v2 where parent_id is null and time_archived is null limit 1")"; sleep .5; keys Enter; sees "a question from before"
say /fork; sees "Full session"; keys Enter; check "it can be copied" sees "(fork"
say 'on in the copy'; check "and the copy goes on" sees "In the copy of theirs."
crash; start -c; check "also after a crash" sees "In the copy of theirs."
check "their database is as it was" [ "$(shasum "$H/.local/share/opencode/opencode.db")" = "$(cat "$W/db")" ]
stop

# --- What the screen of one part asks of the engine of another ---
mkdir sub; begin parts; say 'think about it'; sleep .5; keys Escape; sleep .1; keys Escape
check "a prompt that is stopped before any answer comes back" until_ eval '[ "$(screen | grep -c "think about it")" = 1 ] && ! screen | grep -q interrupt'
for _ in 1 2; do keys C-u; sleep .05; done
say 'run it'; begun 3; check "how a command goes to the background is said" sees "to move running work to the background"
keys -l 'for later'; sleep .1; leader Enter; sees "1 queued"; leader q; check "what waits is listed" sees "1 of 1"
keys C-u; check "and can be taken back into the prompt" until_ eval 'screen | grep -q "┃  for later" && ! screen | grep -q "1 queued"'
for _ in 1 2; do keys C-u; sleep .05; done
keys C-b; sees "↓ 1 shell"; keys Down; sleep .3; keys Enter; check "the output of a command opens in its box" sees "from the box"; keys Escape; sleep .2
keys Down; sleep .3; keys C-d; gone 3; keys Escape; sleep .3; sees "Later one."
say 'edit it'; sees "Edited."; keys -l /diff; sleep .2; keys Enter; check "the diff viewer shows what the turn changed" sees "+ from the turn"; keys q; sleep .2
say '/cd sub'; sleep .3; keys Enter; check "/cd moves an open session" sees "/p/sub"; ID=$(newest)
check "for good" grep -q "$P/sub" "$DATA/sessions/$ID.jsonl"; stop; git checkout -q a.txt
git worktree add -q --detach "$W/tree" HEAD; begin parts; say /open; check "/open lists the project" sees "Projects"
keys -l "$(basename "$P")"; sleep .4; keys Down; sleep .1; keys Right; check "and its worktrees" sees "Worktrees"; check "with each of them" until_ eval 'screen | grep -q "tree "'
keys Escape; sleep .2; keys Escape; sleep .2; stop; git worktree remove --force "$W/tree"
check "the stand-in had nothing to complain about" [ ! -s "$W/server.err" ]
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
