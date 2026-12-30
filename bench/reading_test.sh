#!/bin/bash
# usage: reading_test.sh BINARY   Reads in tmux, with a real mouse: the sidebar, selecting, long output, toasts, the
# timeline and the diff viewer, in a session of 2,100 messages from bench/fake_reading.py. Everything is in a temporary
# home, with stand-ins for the clipboard and the browser. Never reaches a real server. Needs macOS `footprint`.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-reading.XXXXXX")" && pwd -P); mkdir "$W/home" "$W/state" "$W/p"; cd "$W/p" || exit 1; mkdir .git; echo "ref: refs/heads/main" > .git/HEAD
FAILED=0; PASSED=0
for f in clip url; do printf '#!/bin/bash\ncat > "%s/%s.new"; mv "%s/%s.new" "%s/%s"\n' "$W" $f "$W" $f "$W" $f > "$W/$f.sh"; chmod +x "$W/$f.sh"; done
python3 -I "$HERE/fake_reading.py" "$W/state" > "$W/server.txt" 2>&1 & SERVER=$!
. "$HERE/screen.sh"
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/state/opencode/service.json" ] && break; sleep .05; done
mkdir -p "$W/home/.config/opencode"
start() { T -f /dev/null new-session -d -s o -x "$1" -y "$2" -c "$W/p" "exec env -i TERM=xterm-256color COLORTERM=truecolor FORCE_HYPERLINK=1 HOME='$W/home' PATH=/usr/bin:/bin XDG_STATE_HOME='$W/state' OCB_TEST_PROVIDER_URL=http://127.0.0.1:9 OCB_TEST_CLIPBOARD='$W/clip.sh' OCB_TEST_BROWSER='$W/url.sh' '$BIN' --opencode -s ses_read 2>'$W/err'"; T set -g window-size manual; APP=$(T list-panes -t o -F '#{pane_pid}'); }
hexed() { printf "$1" | xxd -p | fold -w2 | tr '\n' ' '; }
# The mouse, with columns and rows counted from 0: down 3 5, over 9 5, up 9 5.
down() { T send-keys -t o -H $(hexed "\033[<0;$(($1 + 1));$(($2 + 1))M"); }
over() { T send-keys -t o -H $(hexed "\033[<32;$(($1 + 1));$(($2 + 1))M"); }
hover() { T send-keys -t o -H $(hexed "\033[<35;$(($1 + 1));$(($2 + 1))M"); }
up() { T send-keys -t o -H $(hexed "\033[<0;$(($1 + 1));$(($2 + 1))m"); }
click() { down $1 $2; up $1 $2; }
drag() { down $1 $2; over $3 $4; up $3 $4; }
# Column and row of a text on the screen: the last place that has it.
at() { screen | python3 -I -c '
import sys, unicodedata
found = "0 0"
for y, l in enumerate(sys.stdin.read().split("\n")):
    x = l.rfind(sys.argv[1])
    if x >= 0: found = f"{sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in l[:x])} {y}"
print(found)' "$1"; }
gone_from() { for _ in $(seq 100); do screen | grep -qF -- "$1" || return 0; sleep .05; done; return 1; }
has() { for _ in $(seq 60); do [ -e "$W/$1" ] && [ "$(cat "$W/$1")" = "$2" ] && return 0; sleep .05; done; echo "     $1: $(cat "$W/$1" 2>/dev/null)"; return 1; }
asked() { for _ in $(seq 60); do grep -qF -- "$1" "$W/state/requests.jsonl" 2>/dev/null && return 0; sleep .05; done; return 1; }
size() { T resize-window -t o -x "$1" -y "$2"; sleep .4; }
memory() { footprint -f bytes -p "$APP" | sed -n 's/.*phys_footprint: \([0-9]*\) .*/\1/p' | head -1; }
marked() { for _ in $(seq 40); do T capture-pane -e -p -t o | LC_ALL=C grep -E $'\033\\[([0-9;]*;)?7(;[0-9;]*)?m' | grep -qF -- "$1" && return 0; sleep .05; done; return 1; }
say() { keys -l "$1"; keys Enter; }

start 160 44
check "a long session opens at its end" sees "Answer number 699 says"
check "the sidebar is there in a wide window" sees "Context"
check "with the tokens, what they cost and the servers" sees "\$0.18 spent"
check "and the branch" sees ":main"
keys C-x b; check "Ctrl+X B hides it" gone_from "\$0.18 spent"
check "and that is remembered" grep -q '"sidebar":"hide"' "$W/home/.local/share/ocb/cli.json"
keys C-x b; check "and shows it again" sees "\$0.18 spent"
size 100 44; check "in a narrow window it lies over the conversation" sees "\$0.18 spent"
keys C-x b; check "and goes" gone_from "\$0.18 spent"

set -- $(at "+ 1 command, 1 edit, 1 thought, 1 read"); click "$1" "$2"
check "a click opens the work of a turn" sees "← Edit a.txt"
check "its row stays under the mouse" [ "$(at "− 1 command, 1 edit")" = "$1 $2" ]
set -- $(at "earlier lines"); click "$1" "$2"; check "a click on a command shows all of its output" sees "ok 1 - test number 1"
keys End; sleep .2

set -- $(at "Answer number 699"); drag $(($1 + 7)) "$2" $(($1 + 16)) "$2"
check "dragging copies what is under the mouse" has clip "number 699"
check "and says so" sees "Copied to clipboard"
check "it is marked on the screen" marked "Answer"
size 61 44; check "it stays marked at another width" marked "Answer"
size 130 44; size 100 44; keys Escape; sleep .2; check "Escape ends that" not marked "Answer"
set -- $(at "Answer number 699"); END=$(at "second"); drag "$1" "$2" $((${END% *} + 5)) "${END#* }"
check "wrapped lines are copied as one, without bars" has clip "Answer number 699 says that a line which is long enough goes on in the next row of a narrow window, and that is no line break. The end of 699.

- first
- second"
keys Escape; sleep .6; set -- $(at "Answer number"); click "$1" "$2"; click "$1" "$2"; check "a double click copies a word" has clip "Answer"
keys Escape; sleep .6; set -- $(at "Answer number 699"); down "$1" "$2"; over "$1" 0; sleep 1.2; over 60 0; sleep .3; up 60 0; keys Escape; sleep .6
check "dragging to the edge scrolls on" sees "Jump to latest"
keys End; check "End goes back to the newest row" gone_from "Jump to latest"

say "link please"; sees "for more."; set -- $(at "the docs"); click $(($1 + 2)) "$2"; check "a click opens a link" has url "https://example.com/docs"
check "the terminal knows its address too" grep -q 'https://example.com/docs' <(T capture-pane -e -p -t o | LC_ALL=C grep -a ']8;')

say "slow one"; check "a command of the model says that it runs" sees "Running command…"
set -- $(at "Running command"); click "$1" "$2"; check "a click shows its output while it runs" sees "earlier lines)"
touch "$W/state/go"; check "and it ends" sees "It ran."; rm "$W/state/go"
say "back there"; sees "It runs in the background."
SUM=$(screen | grep -n "+ 1 command" | tail -1 | cut -d: -f1); click 7 $((SUM - 1)); sleep .2; keys End; check "one in the background says so" sees " Background"
set -- $(at "sh slow.sh"); click "$1" "$2"; check "a click opens the box with its output" sees "Shell output"
check "which has the end of it" sees "step 60 of 60"
keys o; check "O copies the output" sees "✓ copied"
touch "$W/state/go"; check "it notices that the command ended" sees "Exited · code 0"
keys Escape; check "Escape closes it" gone_from "Shell output"

say "retry it"; check "a wait for another try is counted down" sees "Retrying in 3s · attempt 2 · Slow down"; sees "Now it worked."
say "fail it"; check "a failure is told at the top right" sees "Session failed"
set -- $(at "Session failed"); hover "$1" "$2"; sleep 5.5; check "it stays under the mouse" sees "Session failed"
click "$1" "$2"; check "and a click takes it away" gone_from "Session failed"
size 160 44; keys C-x b; sees "spent"; say "todo list"; check "things to do stand in the sidebar" sees "[•] Change it"
say "kids at work"; check "and what subagents cost" sees "\$0.05 subagents"

T resize-window -t o -x 160 -y 40; keys C-x g; check "the timeline lists the prompts" sees "Search timeline"
check "all of them, also those not read yet" gone_from "Loading session history"
keys -l "number 7 asks"; sleep .8; keys Enter; check "Enter leads to what can be done with one" sees "Search actions"
check "and the chat has gone there" sees "Prompt number 7 asks"
keys Down; keys Enter; check "undoing hides what came after" sees "messages reverted"
check "and gives the prompt back" sees "┃  Prompt number 7 asks for something"
set -- $(at "messages reverted"); click "$1" "$2"; check "a click brings it all again" gone_from "messages reverted"
keys C-g; check "Ctrl+G goes to the first message" sees "Prompt number 0 asks"; keys End

BEFORE=$(memory); say "/diff"; check "/diff opens beside the chat" sees "ctrl+x ← focus prompt"
check "with folders first" sees "src/deep/one/wide.ts"
keys f; check "F gives it the whole screen, with a list of files" sees "≡ wide.ts"
size 70 30; check "it fits a narrow window" sees "escape close"; size 160 40
keys d; check "D offers other sources" sees "Local changes only"; keys Down; keys Down; keys Enter; check "and one of them is shown" sees "Uncommitted · vs HEAD"
keys q; check "Q closes it" gone_from "Uncommitted"; sleep .3
AFTER=$(memory); check "and nothing of it stays in memory" [ $((AFTER - BEFORE)) -lt 700000 ]
for w in 20 33 61 107 121 300; do size $w 30; done; size 160 40; check "windows of any width are drawn" sees "One is at work."
A=$(ps -o cputime= -p "$APP"); sleep 2; check "it does nothing while nothing happens" [ "$A" = "$(ps -o cputime= -p "$APP")" ]
check "nothing was written to the terminal" not test -s "$W/err"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
