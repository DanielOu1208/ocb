#!/bin/bash
# usage: history_test.sh BINARY [OPENCODE_BINARY]   Undo and redo in the whole app, also after a kill in the
# middle of one; copies, names, exports and worktrees; and the sessions of OpenCode, which are only read. Runs
# in tmux against bench/fake_provider.py with temporary homes and repositories, and never reaches a real
# provider. With the second argument a copy of that program makes the database of sessions, in a home of its
# own (bench/clean.sh); without it, one is made from testdata/opencode.sql.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); ORIGINAL=${2:-}; HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-history.XXXXXX")" && pwd -P); H=$W/home; P=$W/p; DATA=$H/.local/share/ocb
mkdir -p "$P" "$H/.config/opencode"; cd "$P" || exit 1; FAILED=0; PASSED=0; . "$HERE/screen.sh"; : > "$W/err"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@localhost GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@localhost GIT_OPTIONAL_LOCKS=0
python3 -I - > "$W/script.json" <<'PY'
import json, sys
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
def edit(old, new): return call("edit", path="a.txt", oldString=old, newString=new)
json.dump({
    "work": [edit("hello", "goodbye"), call("shell", command="mkdir -p src; echo new > src/new.ts; echo log > x.log; rm old.txt"), {"text": "Changed it."},
             {"text": "A short answer."}, {"text": "Asked anew."},
             edit("hello", "third"), {"text": "Third time."},
             call("shell", command="for i in $(seq 1500); do echo new$i > many/f$i; done; rm gone/*; echo done > done.txt"), {"text": "Many files."},
             {"text": "In the copy."}, {"text": "After OpenCode."}, {"text": "In the worktree."}] + [{"text": "More."}] * 5,
    "theirs": [{"text": "An answer of old."}, edit("hello", "goodbye"), call("shell", command="echo new > new.ts; rm old.txt"), {"text": "Changed there."}, {"text": "In their copy."}],
    "title": [{"text": "A fine title"}] * 30}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address" 2> "$W/server.err" & SERVER=$!
finish() {
  T kill-server 2>/dev/null; kill $SERVER; wait $SERVER 2>/dev/null
  local p; for p in $(pgrep -f "^$W/original/.opencode/bin/opencode "); do kill -TERM "$p"; done
  [ -z "$ORIGINAL" ] || { sleep .5; for p in $(pgrep -f "^$W/original/.opencode/bin/opencode "); do kill -KILL "$p"; done; }
  rm -rf "$W"
}
trap finish EXIT
for _ in $(seq 200); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
cat > "$H/.config/opencode/opencode.json" <<JSON
{"model": "near/work", "permission": {"bash": "allow", "edit": "allow"}, "provider": {"near": {"npm": "@ai-sdk/openai-compatible", "options": {"baseURL": "$URL/v1", "apiKey": "made-up-key"}, "models": {"work": {"name": "Work"}}}}}
JSON
printf '#!/bin/sh\ncat > "%s/clip"\n' "$W" > "$W/clipboard"; chmod +x "$W/clipboard"
start() { T -f /dev/null new-session -d -s o -x 110 -y 40 -c "${1:-$P}" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$H' TMPDIR='$W' PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=none OCB_TEST_CLIPBOARD='$W/clipboard' '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; PANE=$(T list-panes -t o -F '#{pane_pid}'); }
app() { pgrep -P "$PANE" | head -1; }
stop() { keys C-c; sleep .1; screen | grep -q "EXIT 0" || keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
say() { keys -l "$1"; sleep .1; keys Enter; }
leader() { keys C-x; sleep .1; keys "$1"; }
until_() { for _ in $(seq 100); do "$@" && return 0; sleep .05; done; return 1; }
# Everything in a folder but .git, and everything in the project's .git, byte for byte.
files() { find "${1:-.}" -name .git -prune -o -type f -print0 | sort -z | xargs -0 shasum; }
git_dir() { find .git -print0 | sort -z | xargs -0 ls -ld | awk '{print $1,$5,$NF}'; find .git -type f -print0 | sort -z | xargs -0 shasum; }
same() { [ "$(files 2> /dev/null)" = "$(cat "$1")" ]; }
# What is typed: the last block with a bar at its side.
box() { screen | tail -r | awk '/╹/ {on=1; next} on && !/┃/ {exit} on' | tail -r | tr -d '┃' | sed 's/ *$//' | tr '\n' ' '; }
holds() { until_ eval "box | grep -q -- '$1'"; }
clear_box() { for _ in 1 2 3 4 5 6; do keys C-u; sleep .05; keys BSpace; sleep .05; done; }

git init -q -b main .; printf 'hello\nworld\n' > a.txt; echo old > old.txt; echo '*.log' > .gitignore; mkdir many gone
for i in $(seq 1500); do echo old > "many/f$i"; done; for i in $(seq 50); do echo old > "gone/g$i"; done
git add -A; git commit -qm first; git_dir > "$W/git"; echo mine > mine.txt; files > "$W/start"

start; sees "Work near"
say 'change it'; check "the work is done" sees "Changed it."
files > "$W/end"; check "with files" grep -q goodbye a.txt
say 'and thanks'; sees "A short answer."
say /undo; check "an undo puts the prompt back" holds "and thanks"
check "a prompt that changed no files leaves them" same "$W/end"
leader u; check "the next one sets the files back" until_ [ ! -e src/new.ts ]
check "all of them" until_ eval 'echo log > "$W/log"; grep -q hello a.txt && [ -e old.txt ] && ! [ -e src/new.ts ]'
check "and that prompt is behind the first" holds "and thanks *change it"
check "what git ignores stays" [ "$(cat x.log)" = log ]
check "and so does what the person has beside it" [ "$(cat mine.txt)" = mine ]
leader r; check "a redo brings the files again" until_ same "$W/end"
check "and takes the prompts out of the box" until_ eval '! box | grep -q "and thanks"'
leader u; sleep .1; leader u; holds "and thanks *change it"; clear_box
say 'another way'; check "the next prompt goes on from there" sees "Asked anew."
curl -s "$URL/requests" > "$W/requests"
check "the model does not hear of what was undone" python3 -I - "$W/requests" <<'PY'
import json, sys
last = [r["body"] for r in json.load(open(sys.argv[1])) if r["body"] and "another way" in json.dumps(r["body"]) and r["body"].get("tools")][-1]
sys.exit(1 if "change it" in json.dumps(last["messages"]) or "Changed it" in json.dumps(last["messages"]) else 0)
PY
check "the project's .git is as it was" [ "$(git_dir)" = "$(cat "$W/git")" ]

# Somebody else changes a file.
rm -f x.log; say 'a third'; sees "Third time."; echo by hand >> a.txt; files > "$W/hand"
say /undo; check "a file that somebody else changed is told" sees "a.txt was changed since"
check "and nothing is touched" same "$W/hand"
keys m; check "the messages can go alone" holds "a third"
check "then the files stay" same "$W/hand"
leader r; sleep .4; printf 'third\nworld\n' > a.txt
say /undo; check "as it was left, it can be undone" until_ grep -q hello a.txt
holds "a third"; clear_box

# A kill in the middle.
files > "$W/before"; say 'many'; FROM=$(python3 -I -c 'import time; print(time.time())')
sees "Many files." || sees "Many files."; check "many files change" sees "Many files."
python3 -I -c "import time; print(f'the step with 1500 files took {time.time() - $FROM:.1f} s')"
files > "$W/after"; SID=$(ls -t "$DATA/sessions" | head -1 | sed 's/.jsonl//'); APP=$(app)
say /undo
python3 -I - "$P" "$APP" "$DATA/sessions/$SID.jsonl" <<'PY'
# Kills it as soon as some files were set back and others were not.
import os, signal, sys, time
top, pid, log = sys.argv[1], int(sys.argv[2]), sys.argv[3]
names = [f"{top}/many/f{i}" for i in range(1, 1501)]
until = time.time() + 20
def old(name):
    try: return open(name).read() == "old\n"
    except OSError: return False
while time.time() < until:
    if old(sorted(names)[400]): break
os.kill(pid, signal.SIGKILL)
time.sleep(.3)
done = sum(old(n) for n in names)
print(f"{done} of {len(names)} files were set back when it was killed")
PY
check "the session knows of the undo that was cut short" grep -q '\\"pending\\":true' "$DATA/sessions/$SID.jsonl"
check "every file is whole" [ -z "$(find many -type f -size 0)" ]
T kill-server; sleep .2; start; sees "Work near"; say /sessions; sees "A fine title"; keys Enter
check "the session is there again" sees "1 message reverted"
sleep .5; leader r; check "a redo after the kill brings all of it" until_ same "$W/after"
leader u; check "and an undo sets all of it back" until_ same "$W/before"
# The files are set a moment before the last of it is cleared away.
cleared() { [ -z "$(find "$DATA/snapshots" -name 'out-*' -o -name '*.lock' -path '*index*')" ]; }
check "nothing is left of the kill" until_ cleared
check "the project's .git is still as it was" [ "$(git_dir)" = "$(cat "$W/git")" ]
holds many; clear_box

# Copies, names, exports.
say /fork; check "a copy can end before a prompt" sees "Full session"
screen > "$W/fork"; check "with the time of each" grep -qE 'another way .*[0-9]:[0-9][0-9] [AP]M' "$W/fork"
keys Enter; check "a copy has the messages" sees "Forked session"; check "and a name of its own" sees "(fork #1)"
say 'in the copy'; check "it goes on by itself" sees "In the copy."
check "the first session does not have that" not grep -q "In the copy" "$DATA/sessions/$SID.jsonl"
sees "A fine title (fork"; keys -l '/rename '; sleep .2; keys Enter
check "/rename alone has a model find a name" until_ eval '! screen | grep -qF "(fork"'
keys C-r; check "ctrl+r opens a box for the name" sees "Rename session"
keys C-u; sleep .1; keys -l 'Other name'; keys Enter; check "the session has it" sees "Other name"
say /export; check "a session can be exported" sees "Export session"
screen > "$W/export"; check "with the choices of OpenCode" eval 'for x in "‹ markdown ›" "Location" "Thinking" "Tools" "copy c   save to file enter"; do grep -qF "$x" "$W/export" || exit 1; done'
keys Enter; check "it says where the file is" sees "Saved to"
MD=$(ls session-*.md 2>/dev/null); check "the file can be read" eval 'grep -q "^# Other name" "$MD" && grep -q "^## User" "$MD" && grep -q "In the copy." "$MD"'
keys c; check "its path can be copied" until_ eval '[ "$(cat "$W/clip" 2>/dev/null)" = "$P/$MD" ]'; keys Enter; rm -f "$MD"; sleep .2
say /export; sleep .2; keys Right; sleep .1; keys c; check "as JSON to the clipboard" until_ eval 'python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d[\"info\"][\"title\"]==\"Other name\" and d[\"messages\"][-1][\"content\"][0][\"text\"]==\"In the copy.\" else 1)" "$W/clip" 2>/dev/null'

# Worktrees.
say /worktrees; check "the worktrees of the project" sees "Current"
keys C-a; check "a new one gets a name" sees "Name worktree"; keys -l 'My Tree'; keys Enter
check "it is made beside ocb's own files" until_ eval 'ls -d "$DATA"/worktree/*/my-tree > "$W/tree" 2>/dev/null'
TREE=$(cat "$W/tree"); check "and the next session is in it" sees "/my-tree "; check "with the files of the last commit" [ "$(cat "$TREE/a.txt")" = "$(git show HEAD:a.txt)" ]
say 'over there'; check "a session starts in it" sees "After OpenCode."
echo dirty > "$TREE/dirty.txt"; say /worktrees; check "it is the current one now" sees "Current"
sleep .5; keys C-d; check "deleting asks once more" sees "again to confirm"
keys C-d; check "changes in it are told" sees "Delete worktree?"; check "with their names" sees "A dirty.txt"
keys d; check "then it goes" until_ [ ! -e "$TREE" ]
stop

# The sessions of OpenCode.
OC=$H/.local/share/opencode; mkdir -p "$OC"
if [ -n "$ORIGINAL" ]; then
  O=$W/original; mkdir -p "$W/q"; export MODELS=theirs
  "$HERE/clean.sh" "$O" "$URL" /usr/bin/true; mkdir -p "$O/.opencode/bin"; cp "$ORIGINAL" "$O/.opencode/bin/opencode"
  (cd "$W/q" && "$HERE/clean.sh" "$O" "$URL" "$O/.opencode/bin/opencode" run --standalone 'a question for the original' > "$W/said" 2>&1)
  WANT="a question for the original"
  cp "$O/.local/share/opencode/opencode.db"* "$OC/"; FROM=$W/q
else
  sed "s|FOLDER|$P|g" "$HERE/../testdata/opencode.sql" | sqlite3 "$OC/opencode.db"; WANT="a question from before"; FROM=$P
fi
prints() { shasum "$OC/opencode.db"; [ ! -s "$OC/opencode.db-wal" ] || shasum "$OC/opencode.db-wal"; }
prints > "$W/db"
read_db() { sqlite3 -readonly "file:$OC/opencode.db?$([ -s "$OC/opencode.db-wal" ] && echo mode=ro || echo immutable=1)" "$1"; }
OLD=$(read_db "select id from session_v2 where parent_id is null and directory='$FROM' and time_archived is null limit 1"); TITLE=$(read_db "select title from session_v2 where id='$OLD'")
start "$FROM"; sees "Work near"; say /sessions; sleep .5; keys -l "$TITLE"
check "the sessions of OpenCode are in the list" until_ eval '[ "$(screen | grep -cF "$TITLE")" -ge 2 ]'
keys Enter; check "one of them opens" sees "$WANT"
check "it is copied" until_ [ -s "$DATA/sessions/$OLD.jsonl" ]
say 'go on here'; check "and goes on here" sees "In the worktree."
check "their database is as it was" [ "$(prints)" = "$(cat "$W/db")" ]
stop

# The same with OpenCode's own server.
if [ -n "$ORIGINAL" ]; then
  cd "$W/q" || exit 1; git init -q -b main .; printf 'hello\nworld\n' > a.txt; echo old > old.txt; git add -A; git commit -qm first; files > "$W/start"
  T -f /dev/null new-session -d -s o -x 110 -y 40 -c "$W/q" "'$HERE/clean.sh' '$O' '$URL' env OCB_TEST_CLIPBOARD='$W/clipboard' '$BIN' --opencode 2>'$W/err'; echo EXIT \$?; sleep 60"
  sees "Build · "; say 'change it'; check "OpenCode's server does the work" sees "Changed there."; sleep .5; files > "$W/end"
  say /undo; check "its undo sets the files back" until_ same "$W/start"; check "and the prompt is in the box" holds "change it"
  leader r; check "its redo brings them again" until_ same "$W/end"
  say '/rename Renamed'; check "its sessions can be named" sees "  Renamed"
  say /export; sleep .3; keys c; check "and exported" until_ grep -q "^# Renamed" "$W/clip"
  say /fork; sees "Full session"; keys Enter; check "and copied" sees "(fork #1)"
  say 'in the copy'; check "and the copy goes on" sees "In their copy."
  say /worktrees; check "and its worktrees are listed" sees "Current"; keys Escape; sleep .2; keys C-c; sees "EXIT 0"; T kill-server
fi
check "the stand-in had nothing to complain about" [ ! -s "$W/server.err" ]
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
