#!/bin/bash
# usage: typing_test.sh BINARY [ORIGINAL]   The prompt of the whole app in tmux: its keys as plain terminals send them, pastes, earlier
# prompts after a restart, an editor, what is put away, /cd, the window's title and notices. Works by itself against
# bench/fake_provider.py, in a temporary home. With the program of the original OpenCode also against the server of a copy of
# it (typing_original.sh). Never reaches a real provider, the clipboard or the desktop.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
ORIGINAL=${2:-}; [ -n "$ORIGINAL" ] && ORIGINAL=$(cd "$(dirname "$ORIGINAL")" && pwd)/$(basename "$ORIGINAL")
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-typing.XXXXXX")" && pwd -P); H=$W/home; DATA=$H/.local/share/ocb
mkdir -p "$DATA" "$H/.config/opencode" "$W/p/src/deep" "$W/p/other place" "$W/tmp"; cd "$W/p" || exit 1; FAILED=0; PASSED=0
git -c init.defaultBranch=trunk init -q . 2>/dev/null
echo '{"recent":[{"providerID":"test","modelID":"work"}]}' > "$DATA/model.json"
python3 -I - $$ > "$W/script.json" <<'PY'
import json, sys
run = sys.argv[1]
call = lambda name, **args: {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
json.dump({"work": [{"text": "Got it one."}, {"text": "Got it two."}, call("shell", command=f"sleep 71.{run}"), {"text": "Got it three."}, {"text": "Got it four."}, {"text": "Got it five."}, {"text": "Got it six."}],
           "title": [{"text": "A title that is a good deal longer than forty letters"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
trap 'T kill-server 2>/dev/null; kill $SERVER; wait $SERVER 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
echo '{"model": "test/work", "providers": {"test": {"name": "Test", "package": "aisdk:@ai-sdk/openai-compatible", "settings": {"baseURL": "'"$URL"'/v1", "apiKey": "none"}, "models": {"work": {"name": "Work Model", "capabilities": {"tools": true, "input": ["text"], "output": ["text"]}, "limit": {"context": 200000, "output": 16000}}}}}, "permissions": [{"action": "shell", "resource": "*", "effect": "allow"}]}' > "$H/.config/opencode/opencode.json"
# The program writes its second argument into the file it is given, or ends with the number in it.
printf '#!/bin/sh\ncp "$1" "%s/seen"; ls -l "$1" > "%s/mode"; printf "written there\\nin two lines\\n" > "$1"\n' "$W" "$W" > "$W/edit"
printf '#!/bin/sh\nexit 3\n' > "$W/fails"; printf '#!/bin/sh\ncat >> "%s/notices"\n' "$W" > "$W/notify"; chmod +x "$W/edit" "$W/fails" "$W/notify"
start() { T -f /dev/null new-session -d -s o -x "${COLS:-100}" -y 30 -c "$W/p" "env -i TERM=${TERM_IS:-xterm-256color} SHELL=/bin/zsh HOME='$H' TMPDIR='$W/tmp' PATH=/usr/bin:/bin VISUAL='${EDIT:-$W/edit}' OCB_TEST_NOTIFY='$W/notify' OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=none '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "Work Model"; }
stop() { T kill-server 2>/dev/null; sleep .1; }
raw() { T send-keys -t o -l -- "$(printf "$1")"; }
# The rows of the prompt: those between the last two empty ones of its box.
prompt() { screen | awk '/╹/ { for (i = n - 3; i > 0 && row[i] != ""; i--) from = i; for (i = from; i < n - 2; i++) print row[i]; exit } /┃/ { sub(/^ *┃ */, ""); sub(/ *$/, ""); row[n++] = $0; next } { n = 0 }'; }
shows() { for _ in $(seq 60); do [ "$(prompt | head -1)" = "$1" ] && return 0; sleep .05; done; echo "the prompt has: $(prompt | head -1)"; return 1; }
loses() { for _ in $(seq 60); do screen | grep -qF -- "$1" || return 0; sleep .05; done; return 1; }
title() { for _ in $(seq 60); do case "$(T display-message -p -t o '#{pane_title}')" in $1) return 0;; esac; sleep .05; done; T display-message -p -t o '#{pane_title}'; return 1; }
sent() { python3 -I - "$URL/requests" "$1" <<'PY'
import json, sys, urllib.request
want = open(sys.argv[2]).read() if sys.argv[2].startswith("/") else sys.argv[2]
said = [m["content"] for r in json.load(urllib.request.urlopen(sys.argv[1])) if r["body"] for m in r["body"].get("messages", []) if m["role"] == "user"]
sys.exit(0 if want in [t for c in said for t in ([c] if isinstance(c, str) else [b.get("text") for b in c or []])] else 1)
PY
}

start
check "the home screen names the folder and its branch" sees "p:trunk"
check "the window has the app's name" title OpenCode
# What a terminal sends that knows nothing newer: Alt as an Escape before the letter, Ctrl as a number.
keys -l 'one two three'; raw '\033b'; raw '\033\177'; check "alt+b and alt+backspace go by words" shows "one three"
raw '\037'; check "ctrl+_ undoes" shows "one two three"
raw '\001'; raw '\033d'; check "ctrl+a and alt+d" shows "two three"
keys S-Right S-Right S-Right; keys -l 'X'; check "what is selected gives way to a letter" shows "X three"
keys C-j; keys -l 'below'; check "ctrl+j starts a line" sees "below"
keys C-c; sleep .2; check "ctrl+c empties the prompt" sees "Ask anything"
python3 -I -c 'import random; r = random.Random(7); print("".join(r.choice("abcdefghij klmno漢é.,/-") for _ in range(3000)), end="")' > "$W/fast"
split -b 900 "$W/fast" "$W/part."
python3 -I - "$W" <<'PY'
import subprocess, sys
w = sys.argv[1]; text = open(w + "/fast").read()
for i in range(0, len(text), 300): subprocess.run(["tmux", "-S", w + "/tmux", "send-keys", "-t", "o", "-l", "--", text[i:i + 300]], check=True)
PY
sleep .3; keys Enter; check "a prompt typed very fast gets its answer" sees "Got it one."
printf %s "$(cat "$W/fast")" | sed 's/^ *//;s/ *$//' | tr -d '\n' > "$W/whole"; check "no letter of it was lost" sent "$W/whole"
check "the window has the title of the session, cut" title "OC | A title that is a good deal longer th?"

python3 -I -c 'print("".join(f"line {i}\twith a tab\n" for i in range(1, 41)), end="")' > "$W/lines"
T load-buffer "$W/lines"; T paste-buffer -p -t o; check "a long paste is one word" shows "[Pasted ~40 lines]"
keys -l 'and this'; raw '\033b\033b'; keys BSpace BSpace; raw '\037\037'; check "undo brings it back" sees "[Pasted ~40 lines]"
raw '\033[F'; keys Enter; check "it gets its answer" sees "Got it two."
python3 -I -c 'import sys; print(open(sys.argv[1]).read().rstrip() + " and this", end="")' "$W/lines" > "$W/whole"; check "and was sent whole" sent "$W/whole"
T load-buffer "$W/lines"; T paste-buffer -p -t o; T paste-buffer -p -t o; check "the same paste again opens it" sees "line 40"
keys C-c; sleep .2

keys -l 'work for long'; keys Enter; check "a turn works" begun 1
keys -l 'for later'; keys C-x; keys Enter; check "a prompt can wait" sees "1 queued · for later"
keys C-x q; check "and is in a list" sees "delete ctrl+d   undo ctrl+u   steer enter"; keys Escape; sleep .2
keys -l 'exit'; keys C-x Enter; check "not everything can wait" sees "This prompt cannot be queued"
OCB=$(pgrep -P "$(T list-panes -t o -F '#{pane_pid}')" | head -1); keys C-c; sleep .1; keys C-c; check "ctrl+c twice quits" sees "EXIT 0"
check "the window has no title any more" title ""; stop

COLS=60 start; keys Up; check "after a restart Up brings back the last prompt" shows "for later"
keys Up; check "then the one before it" shows "work for long"; keys Up Up; check "and one with its paste" shows "[Pasted ~40 lines] and this"
for _ in 1 2 3 4 5 6; do keys Down; done; sleep .2; check "and Down leads back to nothing" sees "Ask anything"
keys -l '!'; check "an exclamation mark is for the shell" sees "esc exit shell mode"; keys BSpace; check "and Backspace leaves it" sees "ctrl+p commands"

keys -l 'my words'; keys C-x e; check "the editor's text is in the prompt" sees "in two lines"
check "the editor had what was typed" grep -qx "my words" "$W/seen"
check "nobody else could read it" grep -q "^-rw-------" "$W/mode"
check "nothing of it is left" [ -z "$(ls "$W/tmp" | grep '^ocb-.*md')" ]
keys C-p; keys -l 'stash prompt'; sleep .2; keys Enter; check "a prompt is put away" sees "Ask anything"
keys C-p; keys -l 'stash list'; sleep .2; keys Enter; check "it is in the list" sees "written there just now"
keys Enter; check "and comes back" sees "in two lines"; keys C-c
stop; EDIT=$W/fails start; keys -l 'keep me'; keys C-x e; check "an editor that fails says so" sees "Editor exited with code 3"
check "and the prompt stays" shows "keep me"; keys C-c

keys -l '/cd '; check "folders are offered" sees "other place/"; keys -l 'sr'; sleep .2; keys Tab; check "tab goes into one" sees "src/deep/"
keys Down Enter; sleep .3; keys Enter; check "the next session starts there" sees "p/src/deep:trunk"
keys -l '/cd nowhere'; sees "No matching directories"; keys Escape; sleep .2; keys Enter; check "a folder that is not there is told" sees "Directory not found"; stop

echo '{"attention": {"notifications": true}, "keybinds": {"input.redo": "ctrl+y"}, "prompt": {"paste": "full"}}' > "$H/.config/opencode/cli.json"
TERM_IS=xterm start; keys -l 'ab'; raw '\037\031'; check "a key of one's own does it again" shows "ab"; keys C-c
T load-buffer "$W/lines"; T paste-buffer -p -t o; check "a paste stays as it is when the settings say so" sees "line 40"; keys C-c
keys -l 'look away'; raw '\033[O'; keys Enter; check "whoever looks away is told of the end" appears "$W/notices"
check "with the words of OpenCode" grep -q "Session done" "$W/notices"
raw '\033[I'; keys -l 'look here'; keys Enter; sees "Got it six."; sleep .3; check "whoever looks is not" [ "$(grep -c "Session done" "$W/notices")" = 1 ]
for size in "20 6" "30 9" "12 4" "100 30"; do T resize-window -t o -x ${size% *} -y ${size#* }; keys -l 'w'; sleep .15; done; check "every size keeps what is typed" shows "wwww"
keys C-c; sleep .1; keys C-d; check "ctrl+d quits an empty prompt" sees "EXIT 0"; stop
[ -n "$ORIGINAL" ] && . "$HERE/typing_original.sh"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
