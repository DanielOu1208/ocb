#!/bin/bash
# usage: rest_look_test.sh BINARY   What was left of the screen, in the whole app: the file that is open in an editor or in Zed, tabs down
# the side, the scrollbar, how long a thought took, a formatter that is not there, and the box of a goal. Against
# bench/fake_provider.py and bench/fake_editor.py, in a temporary home. No real editor or provider is reached.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-rest.XXXXXX")" && pwd -P); H=$W/home; DATA=$H/.local/share/ocb
mkdir -p "$DATA" "$H/.config/opencode" "$W/p/src"; cd "$W/p" || exit 1; FAILED=0; PASSED=0; : > "$W/err"; : > "$W/heard"
git -c init.defaultBranch=trunk init -q . 2>/dev/null
echo '{"recent":[{"providerID":"test","modelID":"work"}]}' > "$DATA/model.json"
python3 -I - > "$W/script.json" <<'PY'
import json, sys
call = lambda name, **args: {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
say = lambda verdict, reason: {"text": json.dumps({"verdict": verdict, "reason": reason, "next_step": "go on"})}
json.dump({"work": [{"text": f"Answer {i}."} for i in range(1, 7)] + [
    {"reasoning": "Thinking of rows. " * 40, "bytewise": True, "text": "\n\n".join(f"Row {i} of many." for i in range(60))},
    call("write", path="src/new.ts", content="let a = 1"), {"text": "Written."},
    {"text": "Began."}, say("blocked", "Needs a word from you"), {"text": "Later."}], "title": [{"text": "A title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
mkfifo "$W/say"; python3 -I "$HERE/fake_editor.py" "$H" "$W/p" "$W/heard" < "$W/say" > "$W/port" & EDITOR_IS=$!
exec 7> "$W/say"
trap 'T kill-server 2>/dev/null; exec 7>&-; kill $SERVER $EDITOR_IS 2>/dev/null; wait 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/address" ] && [ -s "$W/port" ] && break; sleep .05; done
URL=$(cat "$W/address")
echo '{"model": "test/work", "providers": {"test": {"name": "Test", "package": "aisdk:@ai-sdk/openai-compatible", "settings": {"baseURL": "'"$URL"'/v1", "apiKey": "none"}, "models": {"work": {"name": "Work Model", "capabilities": {"tools": true, "input": ["text"], "output": ["text"]}, "limit": {"context": 200000, "output": 16000}}}}}}' > "$H/.config/opencode/opencode.json"
start() { T -f /dev/null new-session -d -s o -x "${COLS:-110}" -y "${ROWS:-30}" -c "$W/p" "env -i ${MORE:-} TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$H' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=none '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "Work Model"; }
stop() { T kill-server 2>/dev/null; sleep .1; }
loses() { for _ in $(seq 100); do screen | grep -qF -- "$1" || return 0; sleep .05; done; return 1; }
heard() { for _ in $(seq 100); do [ "$(grep -c "^$1\$" "$W/heard")" -eq "$2" ] && return 0; sleep .05; done; cat "$W/heard"; return 1; }
said() { printf '%s\n' "$1" >&7; }
shows() { said '{"jsonrpc":"2.0","method":"selection_changed","params":{"text":"'"$2"'","filePath":"'"$W/p/src/$1"'","selection":{"start":{"line":'"$3"',"character":0},"end":{"line":'"$4"',"character":'"$5"'},"isEmpty":false}}}'; }
raw() { T send-keys -t o -l -- "$(printf "$1")"; }
kept() { for _ in $(seq 40); do grep -qF -- "$1" "$DATA/cli.json" && return 0; sleep .05; done; cat "$DATA/cli.json"; return 1; }
# The words in the first rows of the tabs down the side, with ; between the rows.
at_left() { local n; n=$(printf %s "$1" | tr -cd ';' | wc -c); for _ in $(seq 60); do [ "$(screen | cut -c1-40 | sed -n "2,$((n + 2))p" | sed 's/^ *//;s/ *$//' | paste -sd ';' -)" = "$1" ] && return 0; sleep .05; done; screen | cut -c1-40 | sed -n "2,$((n + 2))p"; return 1; }
# What the last request of a chat says for the person, each message on a row.
sent() { python3 -I - "$URL/requests" "$1" "${2:-1}" <<'PY'
import json, sys, urllib.request
body = [r["body"] for r in json.load(urllib.request.urlopen(sys.argv[1])) if r["body"] and r["body"].get("tools")][-1]
said = [t for m in body["messages"] if m["role"] == "user" for t in ([m["content"]] if isinstance(m["content"], str) else [b.get("text", "") for b in m["content"]])]
n = "\n".join(said).count(sys.argv[2])
if n != int(sys.argv[3]): print(n, said)
sys.exit(0 if n == int(sys.argv[3]) else 1)
PY
}

# --- The file that is open in the editor ---
shows main.rs "let a = 1;" 3 5 10
start
check "an editor that has the folder open is found, and greeted" heard "notifications/initialized" 1
check "what is selected there stands under the prompt" sees "main.rs#3-5"
keys -l 'what is this'; keys C-x; keys Enter; check "it cannot wait in a queue" told "Editor context cannot be queued"
keys Enter; check "the prompt has its answer" sees "Answer 1."
check "the model was told of it" sent 'Note: The user selected #3-5 from "'"$W/p/src/main.rs"'". ```let a = 1;```'
check "the conversation does not show that" not sees "The user selected"
check "it still stands there" sees "main.rs#3-5"
keys -l 'and now'; keys Enter; check "a second prompt" sees "Answer 2."
check "it was not told again" sent "The user selected"
shows other.ts "" 7 7 0; check "another file is open" sees "other.ts"
keys -l 'this one'; keys Enter; check "a third prompt" sees "Answer 3."
check "the model hears which" sent 'The user opened the file "'"$W/p/src/other.ts"'"'
said '{"jsonrpc":"2.0","method":"at_mentioned","params":{"filePath":"'"$W/p/src/other.ts"'","lineStart":2,"lineEnd":4}}'
check "a file that is sent over is in the prompt" sees "@src/other.ts#2-4"
keys C-c
shows third.py "x" 1 1 1; check "a third file" sees "third.py#1"
keys C-p; sleep .2; keys -l 'remove editor'; check "there is a command to leave it out" sees "Remove editor context"; keys Enter
check "then it is gone" loses "third.py"
said drop; check "the editor goes away" heard left 1
sleep .3; keys -l 'x'; keys BSpace; T send-keys -t o -l "$(printf '\033[I')"
check "and is found when the window is looked at again" heard "notifications/initialized" 2
echo '{"prompt": {"editor": false}}' > "$DATA/cli.json"; sleep 2; keys -l 'x'; check "switched off ocb hangs up" heard left 2
rm "$DATA/cli.json"; sleep 2; keys BSpace; T send-keys -t o -l "$(printf '\033[I')"; check "and switched on it is back" heard "notifications/initialized" 3
shows fourth.go "y" 2 2 1; check "with what is open now" sees "fourth.go#2"
keys -l 'once more'; keys Enter; check "a prompt goes on working after all that" sees "Answer 4."
keys -l 'exit'; keys Enter; check "and it ends at once" sees "EXIT 0"
stop
echo '{"prompt": {"editor": false}}' > "$DATA/cli.json"; start; sleep .5
check "switched off nobody asks for it" heard "notifications/initialized" 3
check "and nothing is shown" not sees "fourth.go"
stop; rm "$DATA/cli.json"

# --- Tabs down the side ---
echo '{"tabs": {"layout": "vertical"}}' > "$DATA/cli.json"; COLS=150 start
keys -l 'first of all'; keys Enter; check "a first session" sees "Answer 5."
check "its tab is at the left, with its project" at_left "A title;p;;+ New session"
keys C-x; keys n; check "a new one has a place there" sees " + New session"
keys -l 'second of all'; keys Enter; check "a second session" sees "Answer 6."
check "both stand below each other" at_left "A title;p;;A title;p;;+ New session"
click() { T send-keys -t o -l "$(printf '\033[<0;%d;%dM\033[<0;%d;%dm' $1 $2 $1 $2)"; }
click 5 2; check "a click opens the first" sees "Answer 5."
raw '\033[105;5u'; sleep .2; raw '\033[1;3B'; check "alt+down goes to the next" sees "Answer 6."
click 60 28; keys -l 'typed'; check "the prompt beside them works" sees "typed"
raw '\033[<0;42;9M\033[<32;30;9M\033[<0;30;9m'; check "their edge can be pulled" kept '"width":30'
stop; COLS=90 start; check "in a narrower window they are at the top" sees " +"
check "and not at the side" not at_left "A title;p;;A title;p;;+ New session"
stop; rm "$DATA/cli.json"

# --- The scrollbar, thoughts, a formatter and a goal ---
echo '{"session": {"scrollbar": true, "verbosity": "medium"}, "tabs": {"mode": "off"}}' > "$DATA/cli.json"; COLS=110 start
bar() { screen | python3 -I -c 'import sys; print("\n".join(l.rstrip("\n").ljust(110)[107] for l in sys.stdin))' | sed -n "2,24p" | tr -d '\n'; }
bar_is() { for _ in $(seq 60); do case "$(bar)" in $1) return 0;; esac; sleep .05; done; echo "the bar: $(bar | tr ' ' .)"; return 1; }
keys -l 'many rows'; keys Enter; check "a long answer" sees "Row 59 of many."
check "the bar has its grip at the end" bar_is " *[▄█]█*"
keys Home; check "at the beginning it is at the top" bar_is "█*[▀█] *"
check "a thought says how long it took" sees "Thought · "
took=$(screen | grep -o 'Thought · [0-9.]*m\{0,1\}s'); echo "     $took"
raw '\033[<0;108;23M\033[<0;108;23m'; check "a click below the grip goes there" sees "Row 59 of many."
echo '{"devDependencies": {"prettier": "3"}}' > package.json
python3 -I -c 'import json,sys; p=sys.argv[1]; v=json.load(open(p)); v["formatter"]=True; json.dump(v,open(p,"w"))' "$H/.config/opencode/opencode.json"
keys -l 'write a file'; keys Enter; check "a file is written" sees "Written."
check "a formatter that is not there is told of" told "The formatter prettier is set up here but not installed"
keys -l '/goal make it so'; keys Enter; check "a goal that needs the person rests" sees "◎ goal paused"
at=$(screen | grep -n '◎ goal' | cut -d: -f1); col=$(screen | grep '◎ goal' | python3 -I -c 'import sys; print(sys.stdin.read().index("◎") + 2)')
click $col $at; check "a click on it opens its box" sees "Needs a word from you"
check "with what can be done" sees "resume r"
keys x; check "and it can be cleared there" loses "◎ goal"
stop; start -c; sees "Later." || sees "Began."; keys Home
check "after a restart the thought still says how long it took" sees "$took"
stop; rm "$DATA/cli.json"

# --- Zed ---
exec 7>&-; wait $EDITOR_IS 2>/dev/null; printf 'one\ntwo\nthree\n' > "$W/p/zed.txt"
/usr/bin/sqlite3 "$W/zed.db" "create table items(item_id, workspace_id, pane_id, kind, active); create table panes(pane_id, workspace_id, active); create table workspaces(workspace_id, paths, timestamp); create table editors(item_id, workspace_id, buffer_path, contents); create table editor_selections(editor_id, workspace_id, start, end); insert into workspaces values (1, '$W/p', '2026-01-01'); insert into panes values (5, 1, 1); insert into items values (7, 1, 5, 'Editor', 1); insert into editors values (7, 1, '$W/p/zed.txt', null); insert into editor_selections values (7, 1, 4, 7);"
MORE="ZED_TERM=true OPENCODE_ZED_DB=$W/zed.db" start; check "in Zed's terminal its database says what is selected" sees "zed.txt#2"
/usr/bin/sqlite3 "$W/zed.db" "update editor_selections set start = 0, end = 13"; sleep 1.1
raw '\033[I'; check "and what is selected when the window is looked at again" sees "zed.txt#1-3"
keys -l 'in zed'; keys Enter; sees "Later." || sees "The script is over."; check "the model is told" sent 'The user selected #1-3 from "'"$W/p/zed.txt"'"'
stop; start; sleep .5; check "elsewhere nobody asks Zed" not sees "zed.txt"
stop

echo "$PASSED passed, $FAILED failed"; [ $FAILED -eq 0 ]
