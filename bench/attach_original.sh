# The part of attach_test.sh that needs the original OpenCode. To be read in by it.
O=$W/oc; COPY=$O/.opencode/bin/opencode; export MODELS="eyes blind"
clean() { "$HERE/clean.sh" "$O" "$URL" "$@"; }
known() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$O/.local/state/opencode/service.json" "$1" 2>/dev/null; }
ours() { case "$(ps -o command= -p "${1:-0}")" in "$COPY "*) return 0;; esac; return 1; }
stop_original() {
  ours "$(known pid)" && clean "$COPY" service stop > /dev/null 2>&1
  local sig p; for sig in TERM TERM KILL; do for p in $(pgrep -f "^$COPY "); do kill -$sig "$p"; done; sleep .2; done
}
trap 'stop_original; kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
clean /usr/bin/true; mkdir -p "$O/.opencode/bin"; cp -c "$ORIGINAL" "$COPY"
# This one's models take pictures.
python3 -I - "$O/.config/opencode/opencode.json" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
for m in c["providers"]["test"]["models"].values(): m["capabilities"]["input"] = ["text", "image", "pdf"]
json.dump(c, open(sys.argv[1], "w"))
PY
printf '#!/bin/sh\nOCB_TEST_CLIPBOARD="%s/clip" exec "%s" --opencode\n' "$W" "$BIN" > "$W/theirs"; chmod 755 "$W/theirs"
T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/p" "'$HERE/clean.sh' '$O' '$URL' '$W/theirs' 2>'$W/err'; echo EXIT \$?; sleep 60"
check "OpenCode's own server starts" sees "Build · eyes"
keys -l 'see @app#3-5'; check "it finds files" sees "src/app.ts#3-5"; sleep .5; keys Enter
check "the pick is in the prompt" box "see @src/app.ts#3-5"
keys -l '@漢'; check "it finds an odd name" sees "src/deep dir/it's \"漢字\" #1 @me.txt"; sleep .5; keys Enter; keys -l '@expl'; sleep .5; keys Enter
keys C-v; check "a picture gets its number" sees "[Image 1]"
paste "$W/p/pics/small\\ one.png"; check "and one that is dropped" sees "[Image 1] [Image 2]"
keys Enter; check "its server takes the prompt" sees "The script is over."
check "the message shows the lines" sees " file  src/app.ts#3-5"
check "the odd name" sees " file  src/deep dir/it's \"漢字\" #1 @me.txt"
check "and the pictures" sees " file  clipboard"
check "the model gets the lines" asked '"\n\nAttached file: src/app.ts#3-5\n\nline 3\nline 4\nline 5" in texts'
check "the file with the odd name" asked 'any(t.endswith("#1 @me.txt\n\nodd names\n") for t in texts)'
check "and sees the pictures" asked 'pictures == [open(W + "/clip.png", "rb").read(), open(W + "/p/pics/small one.png", "rb").read()]'
check "OpenCode places the mentions by the same count" python3 -I - "$O/.local/share/opencode" <<'PY'
import glob, sys
found = b"".join(open(f, "rb").read() for f in glob.glob(sys.argv[1] + "/*.db*"))
sys.exit(0 if b'"text":"@src/app.ts#3-5"' in found and b'"start":4' in found else 1)
PY
keys C-c; check "Ctrl-C quits" sees "EXIT 0"; T kill-server; sleep .2
check "nothing pasted is left lying about" test -z "$(ls "$O/.local/share/ocb/pasted")"
