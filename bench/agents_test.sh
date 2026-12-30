#!/bin/bash
# usage: agents_test.sh BINARY [OPENCODE_BINARY]   Subagents from end to end: `ocb run` waiting for them, a
# program that is killed while they work, and the screen going to one and back. With the second one also
# the screen with the server of the original OpenCode, a copy in a home of its own (bench/clean.sh). Runs
# against bench/fake_provider.py in a temporary home, and never reaches a real provider.
set -u
full() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
BIN=$(full "$1"); ORIGINAL=${2:+$(full "$2")}; HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-agents.XXXXXX")" && pwd -P); mkdir -p "$W/home/.config/opencode" "$W/p"; cd "$W/p" || exit 1
# So that calls are open without a click.
printf '{"session":{"verbosity":"medium"}}' > "$W/home/.config/opencode/cli.json"
printf 'hello\n' > a.txt; KEY=made-up-key-0123456789; FAILED=0; PASSED=0
python3 -I - $$ > "$W/script.json" <<'PY'
import json, sys
run = sys.argv[1]
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
def agents(*list): return {"calls": [{"id": f"call_{i}", "name": "subagent", "args": json.dumps({"agent": a, "description": d, "prompt": "Please " + d})} for i, (a, d) in enumerate(list)]}
def child(name, last): return [call("shell", command=f"sleep 0.{4 if name == 'one' else 5}; echo {name} >> done.txt"), {"text": last}]
json.dump({
    "two": [agents(("one", "count the files"), ("other", "read the notes")), {"text": "Both are at work."}, {"text": "I have heard from one."}, {"text": "I have heard from both."}],
    "one": child("one", "There is 1 file."), "other": child("other", "The notes say hello."),
    "asks": [agents(("asker", "touch a file")), {"text": "Waiting."}, {"text": "It was not allowed to."}],
    "asker": [call("shell", command="touch made.txt"), {"text": "I was refused."}],
    "nested": [agents(("lead", "do it all")), {"text": "Handed on."}, {"text": "All of it is done."}],
    "lead": [agents(("one2", "do a part")), {"text": "Handed on again."}, {"text": "The part is done."}], "one2": child("one2", "Part."),
    "fails": [agents(("broken", "break")), {"text": "Waiting."}, {"text": "It broke."}], "broken": [{"status": 400, "message": "This model is gone"}],
    "killed": [agents(("slow", "take long")), {"text": "It takes long."}, {"text": "I will start it again."}],
    "slow": [call("shell", command=f"echo begun > begun.txt; sleep 71.{run}")] * 9,
    "stops": [agents(("slow", "take long")), {"text": "Waiting."}],
    "shows": [agents(("slow", "take long"), ("screener", "find the file")), {"text": "Two are at work."}, {"text": "The file is a.txt."}, {"text": "All right."},
              agents(("picky", "remove the file")), {"text": "It is being removed."}, {"text": "It is gone."}],
    "picky": [call("shell", command="rm a.txt"), {"text": "I moved it away."}],
    "boss": [agents(("kid", "find the file")), {"text": "It is at work."}, {"text": "The file is a.txt."}],
    "kid": [call("shell", command="echo looked > looked.txt", description="look"), {"text": "Found **a.txt**."}],
    "screener": [call("shell", command="echo looked > looked.txt"), {"text": "Found **a.txt**."}], "title": [{"text": "A fine title"}] * 19}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
leftover() { pgrep -f "sleep 71\.$$([^0-9]|\$)"; }
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; for p in $(leftover); do kill $p; done; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address"); : > "$W/err"
python3 -I -c 'import json, sys
kids = {n: {"mode": "subagent", "model": "test/" + n, "description": "Does " + n} for n in "one other asker one2 broken slow screener picky".split()}
json.dump({"permissions": [{"action": "shell", "resource": "*", "effect": "ask"}], "agent": {**kids, "lead": {"mode": "all", "model": "test/lead"}}}, sys.stdout)' > "$W/home/.config/opencode/opencode.json"
ocb() { env -i HOME="$W/home" PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY="$KEY" "$BIN" run "$@"; }
go() { ocb "$@" > "$W/out" 2> "$W/err"; S=$?; }
check() { local name=$1; shift; if "$@"; then PASSED=$((PASSED+1)); echo "ok   $name"; else FAILED=$((FAILED+1)); echo "FAIL $name"; { screen 2>/dev/null | grep -v '^ *$'; cat "$W/err" "$W/out" 2>/dev/null; } | sed 's/^/     /'; fi; }
said() { [ "$(cat "$W/out")" = "$1" ]; }
told() { sed $'s/\x1b\\[[0-9;]*m//g' "$W/err" | grep -qF -- "$1"; }
# What the model of this name was sent last, and how often something stands in that.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; print(json.dumps([r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"]["model"] == sys.argv[1]][-1], ensure_ascii=False))' "$1"; }
asked_with() { asked "$1" | grep -qF -- "$2"; }
times() { asked "$1" | grep -oE -- "$2" | wc -l | tr -d ' '; }
# The newest session that nobody else started.
session() { env -i HOME="$W/home" PATH=/usr/bin:/bin "$BIN" session list -n 1 | cut -f1; }
DATA=$W/home/.local/share/ocb/sessions

go --auto --model test/two look around
check "a run waits for its subagents and the answers after them" grep -qE '^I have heard from (one|both)\.$' <(tail -1 "$W/out")
check "both did their work" test "$(sort done.txt | tr '\n' ' ')" = "one other "
check "it ends with 0" test $S = 0
check "it says whom it starts" told '✓ count the files One Agent'
check "that it waits" told 'waiting for 2 background jobs'
check "and who has reported" told 'waiting for 1 background job'
check "the model reads both reports" test "$(times two 'state=.{2}completed')" = 2
check "a subagent starts with nothing but its task" not asked_with one 'look around'
check "the tool names the agents there are" asked_with two '- one: Does one'
check "each has a session of its own" test "$(ls "$DATA" | wc -l | tr -d ' ')" = 3

go --model test/asks try it
check "a subagent that needs permission is refused, and goes on" told '! permission requested: shell (touch made.txt); auto-rejecting'
check "it did not run" not test -e made.txt
check "the answer comes all the same" test "$(tail -1 "$W/out")" = "It was not allowed to."

go --auto --model test/nested all of it
check "a run waits for the subagents of subagents" said $'Handed on.\nAll of it is done.'
check "one report has all that the one in between said" asked_with nested 'Handed on again.\n\nThe part is done.'

go --auto --model test/fails try
check "a subagent that fails is reported" told '✓ break'
check "with the reason" asked_with fails 'This model is gone'
check "and the run goes on" test "$S$(tail -1 "$W/out")" = "0It broke."

# Killed in the middle, and started again.
ocb --auto --model test/killed go > "$W/out" 2> "$W/err" & RUN=$!
appears begun.txt; OCB=$(pgrep -P $RUN || echo $RUN); ID=$(session); sleep .3
kill -9 $OCB; { wait $RUN; } 2>/dev/null; for p in $(leftover); do kill $p; done; rm -f begun.txt
check "the parent's session has word of it already" grep -q 'The program was closed before this subagent was done' "$DATA/$ID.jsonl"
go --auto --session "$ID" --model test/killed go on
check "after a kill the parent hears that a subagent was cut short" test "$(times killed 'The program was closed before this subagent was done')" = 1
check "and goes on" grep -q 'I will start it again.' "$W/out"

# Ctrl-C while only a subagent works.
ocb --auto --model test/stops go > "$W/out" 2> "$W/err" & RUN=$!
appears begun.txt; for _ in $(seq 100); do told 'waiting for 1' && break; sleep .05; done; OCB=$(pgrep -P $RUN || echo $RUN)
kill -INT $OCB; wait $RUN; S=$?
check "Ctrl-C ends a run that waits" test $S = 1
check "and what its subagent was doing" gone 1
rm -f begun.txt

# The screen.
T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/p" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"
sees "Build · "; keys -l /models; keys Enter; sees "Search models"; keys -l shows; sleep .3; keys Enter; sleep .3
keys -l 'where is it'; keys Enter
check "a subagent shows with its agent and its task" sees "Screener Subagent — find the file"
check "its question is asked in the session that started it" sees "· from "
[ -n "${KEEP:-}" ] && screen > "$KEEP.ask"
for _ in 1 2; do sees "Permission required"; sleep .6; keys Enter; sleep .4; done
check "allowing it lets it go on" appears looked.txt
check "its report shows in the conversation" sees "↳ Screener finished · find the file"
check "the parent answers it" sees "The file is a.txt."
check "how many are at work stands under the prompt" sees "↓ 1 subagent"
keys Down; check "down lists those at work" sees "Slow: take long"
check "not the others" not grep -q "Screener: " <(screen)
[ -n "${KEEP:-}" ] && screen > "$KEEP.list"
keys C-a; check "ctrl+a lists the others" sees "Screener: find the file"
keys Enter; check "enter goes to one" sees "Found a.txt."
check "with a way back" sees "↑ parent"
[ -n "${KEEP:-}" ] && screen > "$KEEP.child"
keys Right; check "right goes to the next one" sees "sleep 71.$$"
keys Up; check "up goes back to the parent" sees "The file is a.txt."
appears begun.txt; keys Down; sees "Slow: take long"; keys C-d; check "ctrl+d stops one" gone 1
check "and none is at work any more" sees "No active subagents"
keys Escape; sleep .3; check "the parent hears of that" sees "! Slow cancelled · take long"
check "and answers" sees "All right."
keys -l 'remove it'; keys Enter; check "another one asks" sees "rm a.txt"
sleep .6; keys Escape; check "refusing it asks what to do instead" sees "Reject permission"
keys -l 'move it away instead'; keys Enter; check "it goes on with that" sees "It is gone."
check "it has read why" asked_with picky 'move it away instead'
check "and the file is still there" test -e a.txt
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; T kill-server; sleep .2
check "nothing is left running" gone 1

original() {
  local H=$W/other COPY=$W/other/.opencode/bin/opencode; export MODELS="boss kid"; mkdir "$W/q"; cd "$W/q" || return
  # The settings that clean.sh makes have no key.
  python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address2" & local OPEN=$!
  for _ in $(seq 100); do [ -s "$W/address2" ] && break; sleep .05; done; URL=$(cat "$W/address2")
  clean() { "$HERE/clean.sh" "$H" "$URL" "$@"; }
  known() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["pid"])' "$H/.local/state/opencode/service.json" 2>/dev/null; }
  ours() { case "$(ps -o command= -p "${1:-0}")" in "$COPY "*) return 0;; esac; return 1; }
  echo '{"agents": {"kid": {"mode": "subagent", "model": "test/kid", "description": "Does a thing"}}, "permissions": [{"action": "shell", "resource": "*", "effect": "ask"}]}' > opencode.json
  clean /usr/bin/true; mkdir -p "$H/.opencode/bin"; cp -c "$ORIGINAL" "$COPY"
  T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/q" "'$HERE/clean.sh' '$H' '$URL' '$BIN' --opencode 2>'$W/err'; echo EXIT \$?; sleep 60"
  sees "Build · "; keys -l 'where is it'; keys Enter
  check "original: a subagent shows with its agent and its task" sees "Kid Subagent — find the file"
  check "original: its question is asked in the session that started it" sees "· from "
  sleep .6; keys Enter; check "original: its report shows" sees "↳ Kid finished · find the file"
  check "original: the parent answers it" sees "The file is a.txt."
  keys Down; sees "No active subagents"; keys C-a; check "original: the list has it" sees "Kid: find the file"
  keys Enter; check "original: enter goes to it" sees "Found a.txt."
  keys Up; check "original: up goes back" sees "The file is a.txt."
  keys C-c; sees "EXIT 0"; T kill-server 2>/dev/null; ours "$(known)" && clean "$COPY" service stop > /dev/null 2>&1
  # What still runs from this test's own directory.
  local sig p; for sig in TERM TERM KILL; do for p in $(pgrep -f "^$COPY "); do kill -$sig "$p"; done; sleep .2; done
  kill $OPEN; wait $OPEN 2>/dev/null
}
[ -n "$ORIGINAL" ] && original
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
