#!/bin/bash
# usage: theme_tab_test.sh BINARY   Themes and tabs in the whole app, in tmux, against
# bench/fake_provider.py, in temporary homes. Puts every theme on, on a dark and on a light terminal,
# and works out from the colours that are really drawn whether each letter can be read.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
TOP=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-theme.XXXXXX")" && pwd -P); KEY=made-up-key-0123456789; FAILED=0; PASSED=0
python3 -I - > "$TOP/script.json" <<'PY'
import json, sys
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
CODE = "# A heading\n\nSome **text** with `code` and [a link](https://example.com).\n\n> quoted\n\n- one\n\n| a | b |\n|---|---|\n| c | 1 |\n\n```ts\n// why\nexport class Map<T> { size: number = 16; get(k: string) { return this.items[k] ?? 'none' } }\n```\n"
json.dump({
    "work": [{"text": "First reply."}, call("shell", command="sleep 2; echo ran"), {"text": "Second reply."}],
    "everything": [{"reasoning": "Hm.", "text": "I look.", **call("read", path="a.ts")}, call("edit", path="a.ts", oldString="const size: number = 8 // old", newString="const size: number = 16 // new\nlet name = 'x'"), {"text": CODE}, call("shell", command="ls")],
    "title": [{"text": "Alpha"}, {"text": "Beta"}] + [{"text": "Gamma"}] * 9}, sys.stdout)
PY
# Each part has a directory, a provider and a terminal of its own, so they run side by side.
begin() { W=$TOP/$1; mkdir -p "$W/home/.config/opencode" "$W/p"; echo '{"permission": {"bash": "ask"}}' > "$W/home/.config/opencode/opencode.json"; cd "$W/p" || exit 1; printf 'import x\nconst size: number = 8 // old\nexport {}\n' > a.ts
  python3 -I "$HERE/fake_provider.py" --key $KEY --script "$TOP/script.json" > "$W/address" & SERVER=$!
  trap 'kill $SERVER; wait $SERVER 2>/dev/null; T kill-server 2>/dev/null' EXIT; trap 'exit 1' INT TERM
  for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done; URL=$(cat "$W/address"); DATA=$W/home/.local/share/ocb
  : > "$W/tmux.conf"; }
# start [BACKGROUND TEXT]: the app on a terminal with these colours.
start() { printf 'set -g escape-time 0\nset -g window-style "bg=#%s,fg=#%s"\nset -g pane-colours[1] "#b03030"\nset -g pane-colours[6] "#2aa198"\n' "${1:-101010}" "${2:-dddddd}" > "$W/tmux.conf"
  T -f "$W/tmux.conf" new-session -d -s o -x 120 -y 60 -c "$W/p" "env -i ${ALSO:-} TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "ctrl+p"; sleep .2; }
stop() { keys C-c; sleep .1; screen | grep -q "EXIT 0" || keys C-c; sees "EXIT 0"; T kill-server; sleep .2; }
. "$HERE/screen.sh"
snap() { T capture-pane -e -N -p -t o > "$W/$1"; }
# The colours of a text and of what it stands on, or of the page.
at() { snap now; python3 -I "$HERE/contrast.py" at "$1" "$W/now"; }
page() { snap now; python3 -I "$HERE/contrast.py" page "$W/now"; }
page_is() { for _ in $(seq 40); do [ "$(page)" = "$1" ] && return 0; sleep .05; done; echo "     the page is $(page)"; return 1; }
on_is() { for _ in $(seq 40); do [ "$(at "$1" | cut -d' ' -f2)" = "$2" ] && return 0; sleep .05; done; echo "     it is $(at "$1")"; return 1; }
not_seen() { for _ in $(seq 100); do screen | grep -qF -- "$1" || return 0; sleep .02; done; return 1; }
top() { screen | head -1; }
strip() { for _ in $(seq 100); do top | grep -qF -- "$1" && return 0; sleep .05; done; echo "     the first row is $(top)"; return 1; }
pick() { keys -l /themes; keys Enter; sees Search; keys -l "$1"; sleep .1; }
model() { keys -l /models; keys Enter; sees "Search models"; keys -l "$1"; sleep .3; keys Enter; sleep .2; }

choosing() { begin choosing; start
  check "it starts in blood" page_is 0a0607
  check "and keeps nothing for that" not ls "$DATA/theme.json" "$DATA/tabs.jsonl" 2>/dev/null
  keys -l /themes; keys Enter; check "/themes lists them, from blood on" on_is blood f0384b
  keys Down; check "moving shows a theme at once" on_is "Search themes" 1a1a1a
  keys Escape; check "escape goes back" page_is 0a0607
  check "without saving anything" not test -e "$DATA/theme.json"
  pick githu; check "typing shows the first hit" on_is "   esc" 010409
  keys Enter; check "enter keeps it" page_is 0d1117
  check "the choice is saved here" grep -q '"name":"github"' "$DATA/theme.json"
  check "and not in OpenCode's settings" not test -e "$W/home/.config/opencode/cli.json"
  stop; start; check "the next start has it" page_is 0d1117; stop
  ALSO=NO_COLOR=1; start; check "NO_COLOR takes no colours away" page_is 0d1117; stop; ALSO=
  start ffffff 222222; check "a light terminal gets its light colours" page_is ffffff; stop
  mkdir -p "$W/home/.config/opencode/themes" "$W/p/.opencode/themes"
  echo '{"theme": {"mode": "dark", "name": "nord"}, /* mine */ "tabs": {"mode": "off"}}' > "$W/home/.config/opencode/cli.json"
  start ffffff 222222; check "theme.mode in cli.json comes first, but not the name" page_is 0d1117
  python3 -I - "$W/home/.config/opencode/themes/mine.json" "$W/p/.opencode/themes/mine.json" <<'PY'
import json, sys
names = "text markdownText textMuted primary error warning syntaxFunction markdownCode syntaxKeyword syntaxVariable syntaxOperator syntaxNumber syntaxType diffHighlightAdded diffHighlightRemoved markdownLink background backgroundPanel backgroundElement diffAddedBg diffRemovedBg".split()
for path, page in zip(sys.argv[1:], ("#111111", "deep")):
    dark = {"background": page, "backgroundPanel": "#000000", "backgroundElement": "#202020", "diffAddedBg": "#002000", "diffRemovedBg": "#200000"}
    json.dump({"defs": {"deep": "#030405"}, "theme": {n: dark.get(n, "#010101" if n == "text" else "#dddddd") for n in names}}, open(path, "w"))
PY
  echo '{"theme": {' > "$W/home/.config/opencode/themes/torn.json"
  pick mine; keys Enter; check "a theme from a file, and the project's counts more" page_is 030405
  # Its text is black on black. A project must not be able to hide what a question asks.
  check "a theme cannot make text vanish" python3 -I "$HERE/contrast.py" read 030405 "$W/now"
  pick torn; check "a broken one says what is wrong with it" sees "torn.json cannot be used: line 2 is not valid JSON"
  keys Enter; sleep .2; check "and leaves the one there was" page_is 030405
  stop; rm "$W/home/.config/opencode/cli.json"
  start 002b36 839496; pick syste; keys Enter; check "the system theme leaves the page to the terminal" page_is own
  check "and takes its colours" [ "$(at Build | cut -d' ' -f1)" = 2aa198 ]; stop; }

moving() { begin moving; start; model work
  keys -l one; keys Enter; sees "First reply."; sees Alpha
  check "one session has a tab, too" grep -qF "Alpha" <(top)
  check "and keeps no tabs" not test -e "$DATA/tabs.jsonl"
  keys -l /new; keys Enter; sleep .2; check "and so has a new session after it" grep -qF "New session" <(top)
  keys -l two; keys Enter; check "the second one brings it" strip Alpha
  sees "Permission required"; sleep .6
  keys M-Up; check "a session that asks can be left" sees "First reply."
  check "and its tab says so" strip "! "
  keys C-x; keys 2; check "ctrl+x 2 goes to the second tab" sees "Permission required"; sleep .6
  keys Enter; sleep .3; keys M-Up; check "a tab shows that its session works" strip "⠋ Beta"
  check "and that it is done" strip "• Beta"
  keys -l half; keys M-Down; check "alt+down goes to the next one" sees "Second reply."
  check "what was typed stays where it was" not grep -q half <(screen)
  keys M-Down; check "and is there on coming back" sees half; keys C-c
  keys C-x; keys w; check "ctrl+x w closes a tab" sees "Second reply."
  check "one that is left stays" grep -qF " +" <(top)
  keys C-p; sees Commands; keys -l "reopen closed"; sleep .1; keys Enter; check "the list of commands opens it again" strip Alpha
  check "both are kept" grep -q '"title":"Alpha".*"title":"Beta"' "$DATA/tabs.jsonl"
  check "for this directory" grep -qF "\"directory\":\"$W/p\"" "$DATA/tabs.jsonl"
  stop; sed -i '' 's/"tabs":\[/&{"sessionID":"ses_gone","title":"Nowhere"},/' "$DATA/tabs.jsonl"
  start; check "the next start has them" strip "+ New session"; sleep .3
  check "but not one whose session is gone" not grep -qF Nowhere <(top)
  keys C-x; keys 1; check "and goes to them" sees "First reply."
  stop; mkdir -p "$W/home/.config/opencode"; echo '{"tabs": {"mode": "off"}}' > "$W/home/.config/opencode/cli.json"
  start; check "tabs.mode off takes them away" not grep -qF Alpha <(top); stop; }

# reading NAME BACKGROUND TEXT: every theme on this terminal, with a chat, a menu, a question and tabs.
reading() { begin "$1"; start "$2" "$3"; model everything; local name names files=
  keys -l one; keys Enter; sees "// why"; keys -l /new; keys Enter; sleep .2; keys -l two; keys Enter; sees "Permission required"
  names="blood system $(sed -n 's/^const THEMES.*= \[\(.*\)\]$/\1/p' "$HERE/../shades.blood" | tr -d '",')"
  for name in $names; do
    keys M-Up; sees "// why"; keys -l /themes; keys Enter; sees Search; keys -l "$name"; not_seen Search
    # What was typed is in another name as well, and that one comes first.
    [ "$name" = orng ] && keys Down
    sleep .05; snap "$name.menu"; keys Enter; not_seen "   esc"; snap "$name.chat"; keys M-Down; sees "Permission required"; snap "$name.ask"
    files="$files $W/$name.menu $W/$name.chat $W/$name.ask"
  done
  keys Escape; sleep .2; keys -l /new; keys Enter; sees "Ask anything"; snap blank
  check "$(wc -w <<< "$names" | tr -d ' ') themes can be read on a $1 terminal" python3 -I "$HERE/contrast.py" read "$2" $files "$W/blank"
  check "and they were really put on" [ "$(for name in $names; do python3 -I "$HERE/contrast.py" at "why" "$W/$name.chat"; done | sort -u | wc -l)" -gt 25 ]
  [ -z "${KEEP:-}" ] || { mkdir -p "$KEEP/$1"; cp $files "$W/blank" "$KEEP/$1/"; }; }

# Each part tells how it went in its last line.
part() { "$@"; echo "passed=$PASSED failed=$FAILED"; }
trap 'kill $(jobs -p) 2>/dev/null; wait; rm -rf "$TOP"' EXIT; trap 'exit 1' INT TERM
for p in "choosing" "moving" "reading dark 101010 dddddd" "reading light ffffff 222222"; do ( part $p ) > "$TOP/${p//[^a-z]/_}.out" 2>&1 & done; wait
cat "$TOP"/*.out | grep -v '^passed='
SUM=$(cat "$TOP"/*.out | sed -n 's/^passed=\([0-9]*\) failed=\([0-9]*\)$/\1 \2/p' | awk '{p+=$1; f+=$2; n++} END {print p+0, f+0, n+0}')
read -r P F N <<< "$SUM"; echo "passed=$P failed=$F"; [ "$F" = 0 ] && [ "$N" = 4 ]
