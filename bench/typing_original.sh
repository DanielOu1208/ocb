# The part of typing_test.sh that needs the original OpenCode: what its server makes of what the prompt asks for. To be
# read in by it.
O=$W/oc; COPY=$O/.opencode/bin/opencode; export MODELS="silent"
clean() { "$HERE/clean.sh" "$O" "$URL" "$@"; }
known() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$O/.local/state/opencode/service.json" "$1" 2>/dev/null; }
ours() { case "$(ps -o command= -p "${1:-0}")" in "$COPY "*) return 0;; esac; return 1; }
stop_original() {
  ours "$(known pid)" && clean "$COPY" service stop > /dev/null 2>&1
  local sig p; for sig in TERM TERM KILL; do for p in $(pgrep -f "^$COPY "); do kill -$sig "$p"; done; sleep .2; done
}
trap 'stop_original; T kill-server 2>/dev/null; kill $SERVER; wait $SERVER 2>/dev/null; rm -rf "$W"' EXIT
clean /usr/bin/true; mkdir -p "$O/.opencode/bin"; cp -c "$ORIGINAL" "$COPY"
T -f /dev/null new-session -d -s o -x 100 -y 30 -c "$W/p" "'$HERE/clean.sh' '$O' '$URL' '$BIN' --opencode 2>'$W/err'; echo EXIT \$?; sleep 60"
check "OpenCode's own server starts" sees "Build · silent"
keys -l '!echo from my shell'; keys Enter; check "it runs a command of the person" sees "from my shell"
keys Escape; sleep .2
keys -l 'said too soon'; keys Enter; sees "esc interrupt"; sleep .7; keys Escape; sleep .2; keys Escape
check "a prompt that is stopped before any answer is back" shows "said too soon"
keys C-c; sleep .2; keys -l 'work again'; keys Enter; sees "esc interrupt"; sleep .5
keys -l 'first later'; keys C-x Enter; sees "1 queued"; keys -l 'second later'; keys C-x Enter; check "prompts wait there" sees "2 queued · first later"
keys C-x q; sees "undo ctrl+u"; keys C-u; check "one comes back into the prompt" shows "first later"; keys C-c; sleep .2
keys C-x q; sees "undo ctrl+u"; keys C-d; check "one is deleted" loses "queued"
keys Escape; sleep .2; keys Escape; shows "work again"; keys C-c; sleep .2; keys -l '/cd src'; sees "src/"; sleep .3; keys Enter; sleep .3; keys Enter
check "the session goes to another folder" sees "/src:trunk"
keys C-c; sees "EXIT 0"
