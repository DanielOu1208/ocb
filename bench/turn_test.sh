#!/bin/bash
# usage: turn_test.sh BINARY   What a turn can use and how it runs, in the whole app: commands that go on in the
# background, flood, will not end or are left by a crash, pages, searches and patches. It drives the app in tmux and with
# `ocb run`, against bench/fake_provider.py and bench/fake_web.py, in a temporary home and project. Never reaches a
# real provider, page or search service.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-turn.XXXXXX")" && pwd -P); mkdir -p "$W/home/.config/opencode" "$W/p"; cd "$W/p" || exit 1
printf 'hello\nworld\n' > a.txt; KEY=made-up-key-0123456789; FAILED=0; PASSED=0; : > "$W/err"
python3 -I "$HERE/fake_web.py" > "$W/web" & WEB=$!
for _ in $(seq 100); do [ -s "$W/web" ] && break; sleep .05; done; PAGES=$(cat "$W/web")
python3 -I - $$ "$PAGES" > "$W/script.json" <<'PY'
import json, sys
run, web = sys.argv[1:]
def one(name, _id, **args): return {"id": _id, "name": name, "args": json.dumps(args)}
def use(n, **more): return {"usage": {"input": n, "cached": 0, "written": 0, "output": 5, "reasoning": 0}, **more}
def sh(command, **more): return {"calls": [one("shell", "call_1", command=command, **more)]}
json.dump({
    "work": [
        sh(f"echo first line; sleep 71.{run}"), {"text": "It goes on without me."},
        {"text": "I heard that it was ended."},
        {"calls": [one("shell", f"call_{i}", command=f"echo up {i}; sleep 7{i}.{run}", background=True) for i in (2, 3, 4)]}, {"text": "Three are up."}, {"text": "Two are left."},
        sh(f"trap '' TERM; echo stubborn; sleep 75.{run}; sleep 75.{run}"), {"text": "Going on after the stop."},
        sh(f"echo begun; sleep 76.{run}", background=True), {"text": "One more is up."},
        {"text": "It is gone, I read."}],
    "flood": [sh("yes 'a line that says very little' | head -c 200000000; echo THE-END"), {"text": "That was a lot."}],
    "later": [sh("sleep 0.6; echo done late; exit 3", background=True), {"text": "I wait."}, {"text": "It ended."}],
    "pages": [{"calls": [one("webfetch", f"call_{n}", **a) for n, a in enumerate([
        {"url": web + "/article"}, {"url": web + "/article#x", "format": "text"}, {"url": web + "/text"}, {"url": web + "/long"}, {"url": web + "/endless"}, {"url": web + "/drip", "timeout": 1},
        {"url": web + "/hop/9"}, {"url": web + "/hop/10"}, {"url": web + "/away"}, {"url": web + "/tofile"}, {"url": web + "/topassword"}, {"url": web + "/toforbidden"},
        {"url": web + "/forbidden/y"}, {"url": web + "/challenge"}, {"url": web + "/png"}, {"url": "file:///etc/hosts"}, {"url": web + "/text", "timeout": 121}])]}, {"text": "I read them."}],
    "search": [{"calls": [one("websearch", "call_1", query="tea prices"), one("websearch", "call_2", query="milk prices")]}, {"text": "Tea is cheap."}, {"calls": [one("websearch", "call_3", query="more tea")]}, {"text": "Still cheap."}],
    "gpt-patch": [{"calls": [one("patch", "call_1", patchText="*** Begin Patch\n*** Update File: a.txt\n@@\n-hello\n+goodbye\n*** Add File: made/b.txt\n+new\n*** End Patch")]}, {"text": "Patched."}],
    "tight": [use(10_000, text="Answer one."), use(50_000, text="Answer two."), use(50_100, text="## Objective\n- count the answers"), use(85_000, text="Answer three."), use(20_000, text="Answer four."),
        use(20_100, text="Sure, here it is!"), use(20_200, text="## Objective\n- count them again"), use(300, text="Answer five.")],
    "title": [{"text": "A fine title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
. "$HERE/screen.sh"
trap 'kill $SERVER $WEB; wait $SERVER $WEB 2>/dev/null; T kill-server 2>/dev/null; left=$(pgrep -f "^sleep 7[1-6]\.$$\$") && kill $left; rm -rf "$W"' EXIT
for _ in $(seq 100); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
echo "{\"permission\":{\"*\":\"allow\",\"webfetch\":{\"*\":\"allow\",\"$PAGES/forbidden/*\":\"deny\"}},\"provider\":{\"test\":{\"models\":{\"tight\":{\"limit\":{\"context\":100000,\"output\":8000}}}}}}" > "$W/home/.config/opencode/opencode.json"
mkdir -p "$W/home/.local/share/ocb"; echo '{"recent":[{"providerID":"test","modelID":"work"}]}' > "$W/home/.local/share/ocb/model.json"
E=(env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME="$W/home" PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY=$KEY OCB_TEST_SEARCH_URL="$PAGES" EXA_API_KEY=made-up-search-key)
app() { pgrep -P "$PANE" | head -1; }
start() { T -f /dev/null new-session -d -s o -x 110 -y 36 -c "$W/p" "$(printf "'%s' " "${E[@]}" "$BIN" "$@") 2>'$W/err'; echo EXIT \$?; sleep 60"; PANE=$(T list-panes -t o -F '#{pane_pid}'); }
type() { keys -l "$1"; sleep .15; keys Enter; }
# Every text that was sent to a model as its last request.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; b=[r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"]["model"]==sys.argv[1] and r["body"].get("tools")]; print("\n".join(json.dumps(m, ensure_ascii=False) for m in b[-1]["messages"]))' "$1"; }
sees_now() { screen | grep -qF -- "$1"; }
asked_with() { for _ in $(seq 60); do asked "$1" | grep -qF -- "$2" && return 0; sleep .05; done; return 1; }

start; check "the app starts" sees "work"
type 'run it'; check "a command of the model runs" begun 1
sleep .3; keys C-b; check "ctrl+b lets it go on in the background" sees "It goes on without me."
check "it still runs, and is counted" sees "↓ 1 shell"
check "the model was told both" asked_with work "User requested that active blocking work be moved to the background."
keys Down; check "down lists it" sees "echo first line; sleep 71"
keys C-d; check "ctrl+d ends it" gone 1; sleep .3; keys Escape; sleep .3; check "the model hears of it" sees "I heard that it was ended."
type 'three'; check "several go on at once" begun 234; check "all are counted" sees "↓ 3 shells"
keys Down; sleep .2; keys C-d; check "one of them is ended" sees "↓ 2 shells"; sleep .3; keys Escape; sleep .2; check "and the others go on" [ "$(pgrep -f "^sleep 7[234]\.$$\$" | wc -l)" -eq 2 ]
OCB=$(app); kill -KILL "$OCB"; T kill-server; check "after a crash nothing goes on" gone 234
SID=$(ls -t "$W/home/.local/share/ocb/sessions" | sed 's/.jsonl//' | head -1)
start -s "$SID"; check "the session opens again" sees "Three are up."
type 'stubborn'; check "a command that ignores being told to stop runs" begun 5
check "and what the crash ended is told first" asked_with work "Command cancelled because the server restarted"
sleep .3; keys Escape; sleep .2; keys Escape; check "two escapes stop the turn at once" sees "interrupted"
check "the command is ended all the same" gone 5
type 'go on'; check "the session goes on" sees "Going on after the stop."
check "the model reads what there was" asked_with work "it is still being stopped"
type 'one more'; check "another one is up" begun 6; sees "One more is up."
OCB=$(app); type '/exit'; check "quitting ends it" gone 6; check "and the app" ended "$OCB"
check "no program is left waiting for its lock" [ -z "$(pgrep -f "$W/home/.local/share/ocb/running")" ]

# What a command leaves behind goes on, as in OpenCode, and memory stays as it is however much one prints.
ocb() { "${E[@]}" "$BIN" run --title "A run" "$@" > "$W/out" 2> "$W/err"; }
( ocb --model test/flood 'flood' ) & RUN=$!; MOST=0
while kill -0 $RUN 2>/dev/null; do for p in $(pgrep -f "$BIN run --title A run --model test/flood"); do n=$(ps -o rss= -p "$p" | tr -d ' '); [ "${n:-0}" -gt $MOST ] && MOST=$n; done; sleep .02; done
check "a command that prints 200 MB is answered" grep -q "That was a lot." "$W/out"
check "with its start, its end and the place of all of it" asked_with flood "THE-END"
check "in no more than 12 MB of memory ($MOST KB)" [ "$MOST" -lt 12000 ]
ocb --model test/later 'later'
check "run waits for a command in the background, and prints what follows" [ "$(cat "$W/out")" = $'I wait.\nIt ended.' ]
check "its end is told in OpenCode's words" asked_with later 'state=\"completed\" command=\"sleep 0.6; echo done late; exit 3\">\ndone late\n\n\nExit code: 3\n</background-result>'

# Pages. What each call gave, by its place in the reply.
ocb --model test/pages 'read them'
answer() { asked "$1" | python3 -I -c 'import json,sys; m=[json.loads(l) for l in sys.stdin]; t={x["tool_call_id"]: x["content"] for x in m if x["role"]=="tool"}["call_"+sys.argv[1]]; print(json.loads(t)["error"]["message"] if t.startswith("{\"error\":{") else t)' "$2"; }
gives() { [ "$(answer "$1" "$2")" = "$3" ]; }
begins() { [[ "$(answer "$1" "$2")" == "$3"* ]]; }
none() { local n; for n in "$@"; do answer pages "$n" | grep -q '^Unable to fetch ' || return 1; done; }
check "a page comes as Markdown" gives pages 0 $'- [Home](/home)\n\n- [About](https://example.com/about "About us")\n\n# First & foremost\n\nA paragraph with **bold**, a [relative link](other.html#part) and a line  \nbreak. Many spaces.\n\n| Name | Price |\n| --- | --- |\n| Tea | 2 \\| 3 |'
check "or as text" begins pages 1 $'The page title\nHomeAbout'; check "a text as it is" gives pages 2 $'plain text\nwith <b>no</b> markup'
check "a long one is cut, and kept whole" [ "$(wc -l < "$(answer pages 3 | sed -n 's/.*full output saved to \(.*\)\]$/\1/p')" | tr -d ' ')" = 5000 ]
check "one without an end is given up, and one that drips" none 4 5
check "ten redirects are followed, to other hosts too" [ "$(answer pages 6)$(answer pages 8)" = $'plain text\nwith <b>no</b> markupplain text\nwith <b>no</b> markup' ]
check "not eleven, nor to files, passwords or what a rule forbids" none 7 9 10 11; check "a rule forbids a page itself" begins pages 12 "Permission denied: webfetch"
check "who asks for proof of a person hears who this is" gives pages 13 "Behind the wall"; check "a picture is no page, nor is a file" none 14 15
check "wrong arguments are told" begins pages 16 $'Invalid arguments for tool "webfetch":\n- timeout: Expected a value less than or equal to 120'
seen() { curl -s "$PAGES/seen" | python3 -I -c 'import json,sys; seen=json.load(sys.stdin); sys.exit(0 if eval(sys.argv[1]) else 1)' "$1"; }
check "what a rule forbids was never asked for" seen 'not any(x["path"].startswith("/forbidden") for x in seen)'
check "and nobody else's name was used" seen 'not any("opencode" in x["headers"].get("user-agent", "").lower() for x in seen)'

# The first search asks, once for both calls, and the answer is kept.
T kill-server 2>/dev/null; echo '{"recent":[{"providerID":"test","modelID":"search"}]}' > "$W/home/.local/share/ocb/model.json"; start; sees "search"
type 'search'; check "the first search asks" sees "Allow search via Exa, Firecrawl, Parallel, Tavily"; sleep .6
keys Down; keys Enter; check "another service can be chosen" sees "Choose a provider for web search."; sleep .6
keys Enter; check "then it searches, both times" sees "Tea is cheap."; check "with what was found" begins search 1 $'## [First page](https://one.example/a)\nPublished: 2026-11-02T00:00:00.000Z\n\nWords of the first page.'
type 'again'; check "the next one does not ask" sees "Still cheap."
check "Exa got the key, and only Exa" seen 'len([x for x in seen if x["path"] == "/mcp.exa.ai/mcp?exaApiKey=made-up-search-key"]) == 3 and str(seen).count("made-up-search-key") == 3'
keys C-c; sees "EXIT"; T kill-server 2>/dev/null

ocb --model test/gpt-patch 'patch it'
check "a model that writes patches changes files with one" gives gpt-patch 1 $'Success. Updated the following files:\nM a.txt\nA made/b.txt'
check "and they are changed" [ "$(cat a.txt made/b.txt)" = $'goodbye\nworld\nnew' ]
offers() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; b=[r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"]["model"]==sys.argv[1] and r["body"].get("tools")]; print(" ".join(t["function"]["name"] for t in b[-1]["tools"]))' "$1"; }
check "it is offered that tool and not the others" [ "$(offers gpt-patch)" = "glob grep patch question read shell skill subagent webfetch websearch" ]
check "other models get the others" [ "$(offers work)" = "edit glob grep question read shell skill subagent webfetch websearch write" ]

# A model with room for 100,000 tokens: the summary is needed at 84,000, and begun long before that.
echo '{"recent":[{"providerID":"test","modelID":"tight"}]}' > "$W/home/.local/share/ocb/model.json"; start; sees "tight"
sent() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; b=[r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"]["model"]=="tight" and r["body"].get("tools")]; t=[[m["content"] for m in x["messages"][1:]] for x in b]; sys.exit(0 if eval(sys.argv[1]) else 1)' "$1"; }
sent_soon() { for _ in $(seq 60); do sent "$1" && return 0; sleep .05; done; return 1; }
type 'number one'; sees "Answer one."; type 'number two'; sees "Answer two."
check "a summary is written ahead, of all before the last reply" sent_soon 'len(t) == 3 and t[2][:3] == ["number one", "Answer one.", "number two"] or len(t) == 3 and t[2][0] == "number one" and "You MUST summarize the conversation above" in t[2][-1]'
sleep .3; type 'number three'; check "nobody sees it yet" sees "Answer three."; check "nor anything about it" not sees_now "Compact"
type 'number four'; check "it takes the place of what was said once there is no room" sees "Answer four."; check "and the screen says so" sees "─ Compaction ·"
check "with the newest messages beside it, and no other request" sent 'len(t) == 5 and "<summary>\n## Objective\n- count the answers\n</summary>\n\n<recent-context>\n[Assistant]: Answer two.\n\n[User]: number three\n\n[Assistant]: Answer three.\n\n[User]: number four\n</recent-context>" in t[4][0]'
type '/compact'; check "/compact asks for one, and again when the first is none" sent_soon 'len(t) == 7 and t[5][-1].startswith("Update the existing checkpoint") and "did not fill in the required summary template" in str(t[6][-2:])'
sleep .4; type 'number five'; check "and the session goes on from it" sees "Answer five."; check "in OpenCode's words" sent '"<summary>\n## Objective\n- count them again\n</summary>" in t[7][0]'
keys C-c; sees "EXIT"; T kill-server 2>/dev/null
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
