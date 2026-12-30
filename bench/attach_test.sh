#!/bin/bash
# usage: attach_test.sh OCB_BINARY [OPENCODE_BINARY]   Files, folders and pictures that go with a prompt, in
# the whole app in tmux: named with `@`, pasted, and read by the model. Against bench/fake_provider.py, in
# a temporary home, with a program that stands in for the clipboard. With OPENCODE_BINARY the same prompt
# also goes to a copy of the original OpenCode's server.
set -u
full() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
BIN=$(full "$1"); ORIGINAL=${2:+$(full "$2")}; HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-attach.XXXXXX")" && pwd -P); mkdir "$W/home"; FAILED=0; PASSED=0
python3 -I - "$W" <<'PY'
import json, os, struct, subprocess, sys, zlib
W = sys.argv[1]
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
json.dump({"eyes": [{"text": "Seen one."}, {"text": "Seen two."}, call("read", path="pics/small one.png"), {"text": "Seen three."}, {"text": "Seen four."}],
           "blind": [{"text": "Blind one."}], "title": [{"text": "A fine title"}] * 9}, open(W + "/script.json", "w"))
def png(w, h, path):
    raw = b"".join(b"\0" + bytes((x * 7 + y * 13) % 256 for x in range(w * 3)) for y in range(h))
    part = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(raw)) + part(b"IEND", b""))
def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True); open(path, "w").write(text)
# A repository with names of all sorts, folders to ignore, and links that lead outside and in circles.
p = W + "/p"
put(p + "/src/app.ts", "".join(f"line {n}\n" for n in range(1, 31)))
put(p + "/src/deep dir/it's \"漢字\" #1 @me.txt", "odd names\n")
put(p + "/node_modules/x/hidden_by_ignore.js", "no\n"); put(p + "/.gitignore", "node_modules/\n"); put(p + "/tool.bin", "a\0b")
put(W + "/outside/hidden_by_link.txt", "no\n")
os.symlink(W + "/outside", p + "/out"); os.symlink(p, p + "/src/round"); os.symlink(p + "/loop", p + "/loop")
subprocess.run(["git", "init", "-q", p], check=True, env={"PATH": "/usr/bin:/bin", "HOME": W})
os.mkdir(p + "/pics"); png(20, 10, p + "/pics/small one.png"); png(3000, 90, p + "/pics/wide.png"); png(30, 30, W + "/clip.png")
# 50,000 files that are in no repository.
for d in range(500):
    os.makedirs(f"{W}/many/area{d % 20}/part{d}")
    for f in range(100): os.close(os.open(f"{W}/many/area{d % 20}/part{d}/file{f}.txt", os.O_CREAT | os.O_WRONLY))
open(f"{W}/many/area7/part307/needle.txt", "w").write("found me\n"); put(W + "/many/.gitignore", "area7/\n")
PY
printf '#!/bin/sh\ncp "%s/clip.png" "$1"\n' "$W" > "$W/clip"; chmod 755 "$W/clip"
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address"); DATA=$W/home/.local/share/ocb
start() { cd "$1" || exit 1; T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$1" "env -i TERM=xterm-256color COLORTERM=truecolor HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_CLIPBOARD='$W/clip' OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=made-up-key-0123456789 '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "Ask anything"; }
model() { keys -l /models; keys Enter; sees "Search models"; keys -l "$1"; sleep .3; keys Enter; sees "Build · $1"; }
paste() { T set-buffer -- "$1"; T paste-buffer -p -t o; }
prompt() { screen | grep -F "┃  $1" > /dev/null; }
# Types a word with an @ in it, waits until the row that is meant is in the list, and takes it.
pick() { keys -l "$1"; for _ in $(seq 100); do screen | sed 's/  */ /g; s/^ //; s/ $//' | grep -qxF -- "$2" && break; sleep .05; done; sleep .2; keys Enter; }
box() { for _ in $(seq 100); do prompt "$1" && return 0; sleep .05; done; return 1; }
# What the last request to a model with tools says, checked in Python: `m` is its last message as a list of parts.
asked() { python3 -I - "$URL" "$W" "$1" <<'PY'
import base64, json, struct, sys, urllib.request
url, W, test = sys.argv[1:]
r = [r["body"] for r in json.load(urllib.request.urlopen(url + "/requests")) if r["body"] and r["body"].get("tools")][-1]
m = r["messages"][-1]["content"]; m = [{"type": "text", "text": m}] if isinstance(m, str) else m
texts = [p.get("text", "") for p in m]
pictures = [base64.b64decode(p["image_url"]["url"].split(",", 1)[1]) for p in m if p.get("type") == "image_url"]
raw = json.dumps(r)
ok = eval(test); ok or print(json.dumps(r["messages"][-1], ensure_ascii=False)[:1500])
sys.exit(0 if ok else 1)
PY
}

start "$W/p"; model eyes
keys -l 'see @'; check "an @ opens the agents and the files" sees "src/app.ts"
check "agents are there too" sees "@explore"
keys -l hidden_by; check "what is ignored or behind a link is not" sees "No matching files, agents, or references"
for _ in 1 2 3 4 5 6 7 8 9; do keys BSpace; done; keys -l 'app#3-5'; check "lines are asked for behind the name" sees "src/app.ts#3-5"
keys Enter; check "the pick is in the prompt" box "see @src/app.ts#3-5"
keys -l '@漢'; check "an odd name is found by a wide letter" sees "src/deep dir/it's \"漢字\" #1 @me.txt"
keys Enter; pick @src src/; pick @expl '@explore agent'; pick @tool tool.bin
check "several stand in the prompt" sees "@tool.bin"
pick @wide pics/wide.png; sees "@pics/wide.png"; keys BSpace; keys BSpace
check "Backspace takes one out whole" not sees "wide.png"
keys Enter; check "a prompt with files is answered" sees "Seen one."
check "the message shows the lines" sees " file  src/app.ts#3-5"
check "the odd name" sees " file  src/deep dir/it's \"漢字\" #1 @me.txt"
check "the folder" sees " dir  src/"
check "and what is not sent" sees "tool.bin · only its name is sent"
check "the model gets the lines and no more" asked '"\n\nAttached file: src/app.ts#3-5\n\nline 3\nline 4\nline 5" in texts'
check "the file with the odd name" asked 'any(t.endswith("#1 @me.txt\n\nodd names\n") for t in texts)'
check "the names in the folder, without links" asked 'f"\n\nAttached directory: {W}/p/src/\n\ndeep dir/\napp.ts" in texts'
check "a word about the rest" asked 'any("tool.bin" in t and "cannot be sent" in t for t in texts)'
check "and nothing of what was taken out" asked '"wide.png" not in raw and not pictures'

paste "$W/p/pics/small\\ one.png"; check "a dropped picture has a number" box "[Image 1]"
paste "'$W/p/pics/wide.png' $W/p/pics/small\\ one.png"; check "two at once, and one again" box "[Image 1] [Image 2] [Image 1]"
keys C-v; check "so has one on the clipboard" box "[Image 1] [Image 2] [Image 1] [Image 3]"
paste ""; keys -l 'what are these'; keys Enter
check "a prompt waits for its pictures" sees "Seen two."
check "the message names them" sees " file  small one.png"
check "the model sees each once" asked 'len(pictures) == 3'
check "a large one is smaller" asked 'max(len(p) for p in pictures) < 5_000_000 and pictures[1][:3] == b"\xff\xd8\xff"'
check "the small ones are as they were" asked 'pictures[0] == open(W + "/p/pics/small one.png", "rb").read() and pictures[2] == open(W + "/clip.png", "rb").read()'
check "with where they came from" asked 'f"Attached file: {W}/p/pics/small one.png" in texts'
check "what is kept is private" test -z "$(find "$DATA/files" "$DATA/pasted" ! -perm 600 ! -perm 700)"
keys -l 'read a picture'; keys Enter; check "the model can read a picture by itself" sees "Seen three."
check "and gets to see it" asked 'any("image_url" in json.dumps(m) for m in r["messages"][-2:])'
paste "$W/p/pics/none.png"; check "a path that leads nowhere is typed" box "$W/p/pics/none.png"; keys C-c
pick 'now @app' src/app.ts; mv src/app.ts src/gone.ts; keys Enter
check "a file that is gone is told" sees "src/app.ts is not there any more"
check "and the prompt is back" box "now @src/app.ts"; mv src/gone.ts src/app.ts
keys Enter; check "it can be sent again" sees "Seen four."
check "with its file" asked 'any("line 30" in t for t in texts)'
model blind; keys C-v; sees "[Image 1]"; keys Enter; check "a model without eyes answers too" sees "Blind one."
check "it is told that there was a picture" asked 'not pictures and any("does not support image input" in t for t in texts)'
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; T kill-server; sleep .2
check "nothing pasted is left lying about" test -z "$(ls "$DATA/pasted")"

start "$W/many"; keys -l 'in @needle'; SINCE=$(python3 -c 'import time; print(time.time())')
check "one of 50,000 files is found" sees "area7/part307/needle.txt"
python3 -c 'import sys, time; print(f"     after {time.time() - float(sys.argv[1]):.1f} s")' "$SINCE"
keys Enter; box "in @area7/part307/needle.txt"; keys -l '@file99'; check "and any of the others at once" sees "/file99.txt"
keys Escape; sleep .2; keys C-c; keys C-c; check "it quits" sees "EXIT 0"; T kill-server; sleep .2
[ -n "$ORIGINAL" ] && . "$HERE/attach_original.sh"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
