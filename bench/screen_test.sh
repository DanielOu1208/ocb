#!/bin/bash
# usage: screen_test.sh BINARY   Drives the whole app in tmux, working by itself, against
# bench/fake_provider.py, in a temporary home and project. Never reaches a real provider.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-screen.XXXXXX")" && pwd -P); mkdir -p "$W/home/.config/opencode" "$W/p"; cd "$W/p" || exit 1
# So that changes and commands are open without a click.
printf '{"session":{"verbosity":"medium"}}' > "$W/home/.config/opencode/cli.json"
printf 'hello\nworld\n' > a.txt; KEY=made-up-key-0123456789; FAILED=0; PASSED=0
python3 -I - $$ > "$W/script.json" <<'PY'
import json, sys
run = sys.argv[1]
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
json.dump({
    "work": [{"reasoning": "First the file.", "text": "I will look.", **call("read", path="a.txt")},
             call("edit", path="a.txt", oldString="hello", newString="goodbye"),
             call("shell", command="cat a.txt; echo ran > ran.txt"), {"text": "The file now says **goodbye**."},
             call("shell", command="touch refused.txt"),
             call("shell", command=f"echo begun > begun.txt; sleep 71.{run} & sleep 72.{run}"), {"text": "Here again."},
             {"text": "I read all of it."}, call("shell", command=f"echo begun > begun2.txt; sleep 73.{run}"), {"text": "Back after the kill."},
             {"text": "word " * 3000 + "\n\nThat was all at once."}, call("shell", command=f"echo begun > begun3.txt; sleep 74.{run} & sleep 74.{run}")],
    "title": [{"text": "A fine title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
app() { pgrep -P "$PANE" | head -1; }
start() { T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/p" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=none '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; PANE=$(T list-panes -t o -F '#{pane_pid}'); }

mkdir -p "$W/home/.config/opencode"; echo '{"permission": {"bash": "ask"}}' > "$W/home/.config/opencode/opencode.json"
start
check "the first start asks for a provider" sees "Connect an integration"
keys Enter; check "a provider opens the box for its key" sees "Paste your key"
keys -l wrong-key; keys Enter; check "a wrong key is told" sees "did not accept this key"
T set-buffer "$KEY"; T paste-buffer -p -t o; check "a pasted key is not shown" sees "${#KEY} characters"
check "no part of the key is on the screen" not sees "made-up"
keys Enter; check "the right key leads to its models" sees "Search models"
check "the key file is private" [ "$(stat -f %Lp "$W/home/.local/share/ocb/auth.json")" = 600 ]
keys -l work; sleep .3; screen > "$W/models"; keys Enter; sleep .3
check "the picked model is under the prompt" sees "Build · work"
keys -l 'change the file'; keys Enter
check "a change shows as a diff" sees "+ goodbye"
check "a command waits for permission" sees "cat a.txt; echo ran > ran.txt"
check "it has not run yet" not test -e ran.txt
sleep .6; keys Enter; check "allowing it runs it" appears ran.txt
check "the reply arrives" sees "The file now says goodbye."
check "the file was changed" grep -q goodbye a.txt
keys -l 'once more'; keys Enter; check "the next command waits too" sees "touch refused.txt"
sleep .3; keys Escape; sleep .8; check "escape refuses it" not test -e refused.txt
keys -l 'run long'; keys Enter; sees "sleep 71"; sleep .6; keys Enter; appears begun.txt
check "a long command runs, and what it started" begun 12
keys Escape; sleep .2; keys Escape; check "two escapes stop a command and all it started" gone 12
check "it says so" sees "interrupted"
keys -l 'go on'; keys Enter; check "the session goes on after that" sees "Here again."
python3 -I -c 'print("".join(f"{i} 漢字 and\tmore words\n" for i in range(60000)) + "THE-END", end="")' > "$W/big"
T load-buffer "$W/big"; T paste-buffer -p -t o; check "a paste of 1.7 MB arrives" sees "[Pasted ~60001 lines]"
SID=$(ls "$W/home/.local/share/ocb/sessions" | sed 's/.jsonl//' | head -1)
check "nothing in it counts as Enter" not grep -q THE-END "$W/home/.local/share/ocb/sessions/$SID.jsonl"
keys Enter; check "a prompt that long gets its answer" sees "I read all of it."
check "all of it was saved and sent" python3 -I - "$W/big" "$W/home/.local/share/ocb/sessions/$SID.jsonl" "$URL/requests" <<'PY'
import json, sys, urllib.request
want = open(sys.argv[1]).read()
saved = [json.loads(l).get("text") for l in open(sys.argv[2])]
# "work" is a model of both test providers. Anthropic's takes messages as lists of blocks.
said = [m["content"] for r in json.load(urllib.request.urlopen(sys.argv[3])) if r["body"] for m in r["body"]["messages"]]
sent = [t for c in said for t in ([c] if isinstance(c, str) else [b.get("text") for b in c or []])]
sys.exit(0 if want in saved and want in sent else 1)
PY
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; T kill-server; sleep .2
start -s "$SID"; check "the session opens again" sees "I read all of it."
check "the model used last is back" sees "Build · work"
keys -l 'run and be killed'; keys Enter; sees "sleep 73"; sleep .6; keys Enter; appears begun2.txt
check "another long command runs" begun 3
OCB=$(app); kill -HUP "$OCB"; check "closing the window ends its commands" gone 3
check "and the app" ended "$OCB"
T kill-server; sleep .2; start -s "$SID"; sees "run and be killed"; keys -l 'and now'; keys Enter
check "that session still goes on" sees "Back after the kill."
keys -l 'all at once'; keys Enter; check "a reply that comes all at once shows by itself" sees "That was all at once."
keys -l '/exit'; keys Enter; check "/exit quits" sees "EXIT 0"
check "nothing is left running" gone 123
T kill-server; sleep .2; start -s "$SID"; sees "That was all at once."; keys -l 'run and be left'; keys Enter; sees "sleep 74"; sleep .6; keys Enter; appears begun3.txt
OCB=$(app); keys C-c; sleep .03; keys C-c; ended "$OCB"
check "two quick Ctrl-C leave nothing running either" gone 4
T kill-server 2>/dev/null; sleep .2; start; sees "Build · work"
python3 -I -c 'import fcntl, sys, time; f = open(sys.argv[1], "a"); fcntl.flock(f, 2); print("held", flush=True); time.sleep(20)' "$W/home/.local/share/ocb/index.jsonl" > "$W/held" & LOCK=$!
until [ -s "$W/held" ]; do sleep .05; done
OCB=$(app); keys -l 'do not lose this'; keys Enter; sleep .2; keys C-c; sleep .3; keys C-c
check "a second Ctrl-C does not wait for a disk that is stuck" ended "$OCB"
check "and gives the prompt back" grep -q 'do not lose this' "$W/err"; kill $LOCK; wait $LOCK 2>/dev/null
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
