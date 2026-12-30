#!/bin/bash
# usage: original_test.sh OCB_BINARY OPENCODE_BINARY   Drives `ocb --opencode` in tmux with the server of
# the original OpenCode, not with bench/fake_server.py. The server is a copy of the program in a home
# of its own (bench/clean.sh), so yours stays out of it. Its models come from bench/fake_provider.py.
set -u
full() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
BIN=$(full "$1"); ORIGINAL=$(full "$2"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-original.XXXXXX")" && pwd -P); H=$W/home; COPY=$H/.opencode/bin/opencode; mkdir "$W/p"; cd "$W/p" || exit 1
printf 'hello\nworld\n' > a.txt; FAILED=0; PASSED=0; export MODELS="other work"
# The original runs commands without asking, unless a project wants to be asked.
echo '{"permissions": [{"action": "shell", "resource": "*", "effect": "ask"}]}' > opencode.json
python3 -I - $$ > "$W/script.json" <<'PY'
import json, sys
run = sys.argv[1]
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
long = "".join(f"- Line {n} of the long reply\n" for n in range(1, 81))
json.dump({
    "other": [],
    "work": [{"text": long}, {"reasoning": "First the file.", "text": "I will look.", **call("read", path="a.txt")},
             call("edit", path="a.txt", oldString="hello", newString="goodbye"),
             call("shell", command="cat a.txt; echo ran > ran.txt"), {"text": "The file now says **goodbye**."},
             call("shell", command="touch refused.txt"),
             call("shell", command=f"echo begun > begun.txt; sleep 71.{run} & sleep 72.{run}"), {"text": "Here again."},
             {"text": "And after a new start."}],
    "title": [{"text": "A fine title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" --delay 0.005 > "$W/address" & PROVIDER=$!
. "$HERE/screen.sh"
clean() { "$HERE/clean.sh" "$H" "$URL" "$@"; }
known() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$H/.local/state/opencode/service.json" "$1" 2>/dev/null; }
ours() { case "$(ps -o command= -p "${1:-0}")" in "$COPY "*) return 0;; esac; return 1; }
finish() {
  T kill-server 2>/dev/null; ours "$(known pid)" && clean "$COPY" service stop > /dev/null 2>&1
  # What still runs from this test's own directory, such as a server that was just about to start.
  local sig p; for sig in TERM TERM KILL; do for p in $(pgrep -f "^$COPY "); do kill -$sig "$p"; done; sleep .2; done
  kill $PROVIDER; wait $PROVIDER 2>/dev/null; rm -rf "$W"
}
trap finish EXIT
for _ in $(seq 100); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
clean /usr/bin/true; mkdir -p "$H/.opencode/bin"; cp -c "$ORIGINAL" "$COPY"; VERSION=$(clean "$COPY" --version)
start() { T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/p" "'$HERE/clean.sh' '$H' '$URL' '$BIN' --opencode $* 2>'$W/err'; echo EXIT \$?; sleep 60"; }
streaming() { sees "Line 5 of the long reply" && ! screen | grep -q "Line 80 of"; }
serving() { local p; for _ in $(seq 100); do p=$(known pid); ours "$p" && return 0; sleep .05; done; return 1; }

echo "$VERSION"
start; check "without a server it starts OpenCode's own" serving; OPENCODE=$(known pid)
check "which is the version meant" test "$VERSION" = "opencode v$(known version)"
check "the prompt is there" sees "Build"
check "the model of OpenCode's settings is shown" sees "Build · other"
keys -l /models; keys Enter; check "the models are listed" sees "Search models"
keys -l work; sleep .3; keys Enter; check "a model of the settings has levels, with OpenCode too" sees "Select variant"; keys Enter; check "the picked model is under the prompt" sees "Build · work"
keys -l 'a long one'; keys Enter; check "the reply shows while it is written" streaming
check "and arrives to its end" sees "Line 80 of the long reply"
check "the session gets its title" sees "A fine title"
keys -l 'change the file'; keys Enter
check "a change shows as a diff" sees "+ goodbye"
check "a command waits for permission" sees "cat a.txt; echo ran > ran.txt"
check "it has not run yet" not test -e ran.txt
sleep .6; keys Enter; check "allowing it runs it" appears ran.txt
check "the reply after it arrives" sees "The file now says goodbye."
check "the file was changed" grep -q goodbye a.txt
keys -l 'once more'; keys Enter; check "the next command waits too" sees "touch refused.txt"
sleep .6; keys Escape; sleep .8; check "escape refuses it" not test -e refused.txt
keys -l 'run long'; keys Enter; sees "sleep 71"; sleep .6; keys Enter; appears begun.txt
check "a long command runs, and what it started" begun 12
keys Escape; sleep .2; keys Escape; check "two escapes stop a command and all it started" gone 12
check "it says so" sees "interrupted"
keys -l 'go on'; keys Enter; check "the session goes on after that" sees "Here again."
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; T kill-server; sleep .2
check "the server stays, as with OpenCode's own screen" ours "$OPENCODE"
start; sees "Build · "; keys -l /sessions; keys Enter; check "the session is listed" sees "A fine title"
sleep .3; keys Enter; check "the session opens again" sees "Here again."
check "the model used last is back" sees "Build · work"
keys -l 'and now'; keys Enter; check "and goes on" sees "And after a new start."
check "all with the same server" test "$(known pid)" = "$OPENCODE"
keys -l /stats; sleep .3; keys Enter; check "/stats shows what OpenCode counted" sees "TOKENS"
check "in its calendar" eval 'screen | grep -q "■"'; keys Escape; sees "And after a new start."
keys -l '/exit'; keys Enter; check "/exit quits" sees "EXIT 0"
check "nothing is left running" gone 12
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
