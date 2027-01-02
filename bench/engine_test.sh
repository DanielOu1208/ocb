#!/bin/bash
# usage: engine_test.sh BINARY [--smoke]   Runs `ocb run` from end to end against bench/fake_provider.py, over
# both APIs, in a temporary home and project. Never reaches a real provider: OCB_TEST_PROVIDER_URL
# replaces them all, and the environment is empty otherwise. Prints a line per check.
# --smoke stops after replies, tools, permissions and resuming a session on each API.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-engine.XXXXXX")" && pwd -P); mkdir "$W/home"
KEY=made-up-key-0123456789; FAILED=0; PASSED=0

python3 -I - > "$W/script.json" <<'PY'
import json
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
work = [
    {"reasoning": "First the file.", "text": "I will look.", **call("read", path="a.txt")},
    call("edit", path="a.txt", oldString="hello", newString="goodbye"),
    call("shell", command="cat a.txt; echo ran > ran.txt"),
    {"text": "The file now says goodbye."},
]
refuse = [call("shell", command="touch made.txt"), {"text": "I could not make it."}]
def two(name): return [call("write", path=name + ".txt", content=name * 1000), call("shell", command="sleep 0.3; wc -c < " + name + ".txt"), {"text": name + " is done."}]
json.dump({
    # Everything is played once for each API.
    "work": work * 2, "refuse": refuse * 2, "chat": [{"text": "Blue."}, {"text": "I said blue."}] * 2,
    "too-long": [{"status": 400, "message": "prompt is too long: 210000 tokens > 200000 maximum"}, {"text": "## Objective\n- one"}, {"text": "It fits now."}] * 2,
    "busy": [{"status": 429, "message": "Slow down", "retry_after": "1"}, {"text": "Here I am."}] * 2,
    "long-command": [call("shell", command="echo begun > begun.txt; sleep 61 & sleep 62")] * 2,
    "two-a": two("a"), "two-b": two("b"),
    "env": [call("shell", command="env; echo ran", workdir="sub"), {"text": "Seen."}] * 2,
    "broken": [{"text": "This will not be finished", "drop": 4}, {"text": "Whole."}] * 2,
    "long-text": [{"text": "x" * 400_000}],
    "hangup": [call("shell", command="echo begun > begun.txt; sleep 63")],
    "nohup": [call("shell", command="echo begun > begun.txt; sleep 1; echo survived"), {"text": "Still here."}],
}, __import__("sys").stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
trap 'kill $SERVER; wait $SERVER 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
URL=$(cat "$W/address")
if [ -z "$URL" ]; then echo "The test provider did not start" >&2; exit 1; fi

# Starts each test in a project of its own.
project() { P=$W/$1; mkdir "$P"; cd "$P" || exit 1; printf 'hello\nworld\n' > a.txt; }
ocb() { env -i HOME="$W/home" PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY="${USE_KEY:-$KEY}" "$BIN" run --title "A run" "$@"; }
# Runs it, keeping what it prints in $W/out and $W/err and its status in $S.
go() { ocb "$@" > "$W/out" 2> "$W/err"; S=$?; }
# check NAME COMMAND...   passes when the command does.
check() { local name=$1; shift; if "$@"; then PASSED=$((PASSED+1)); echo "ok   $name"; else FAILED=$((FAILED+1)); echo "FAIL $name"; sed 's/^/     out: /' "$W/out"; sed 's/^/     err: /' "$W/err"; fi; }
finish() { echo "passed=$PASSED failed=$FAILED"; exit "$((FAILED != 0))"; }
said() { [ "$(cat "$W/out")" = "$1" ]; }
told() { sed $'s/\x1b\\[[0-9;]*m//g' "$W/err" | grep -qF -- "$1"; }
ended() { [ "$S" = "$1" ]; }
# The last request to a model, or the one before it with -2.
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; print(json.dumps([r["body"] for r in json.load(sys.stdin) if r["body"]][int(sys.argv[1])], ensure_ascii=False))' "${1:--1}"; }
asked_with() { asked | grep -qF -- "$1"; }
not() { ! "$@"; }
# Every process below $1.
below() { local c; for c in $(pgrep -P "$1"); do echo "$c"; below "$c"; done; }
gone() { local c; for c in $1; do kill -0 "$c" 2>/dev/null && return 1; done; return 0; }
wait_for() { for _ in $(seq 200); do "$@" && return 0; sleep .02; done; return 1; }

for api in test test-anthropic; do
  project "plain-$api"
  go --model $api/text say hello
  check "$api: a plain reply" said $'Hello, wörld 🌍! Two\nlines.'
  check "$api: ends with 0" ended 0

  project "work-$api"
  go --model $api/work --auto change the greeting
  check "$api: reads, edits, runs and answers" said $'I will look.\nThe file now says goodbye.'
  check "$api: ends with 0" ended 0
  check "$api: the file was edited" grep -qx goodbye a.txt
  check "$api: the command ran" grep -qx ran ran.txt
  check "$api: every call is told" eval 'told "→ Read a.txt" && told "← Edit a.txt" && told "$ cat a.txt; echo ran > ran.txt"'
  check "$api: the model saw the output" asked_with 'goodbye\nworld'

  project "refuse-$api"; echo '{"permission": {"bash": "ask"}}' > opencode.json
  go --model $api/refuse make a file
  check "$api: a refused command is told" told '! permission requested: shell (touch made.txt); auto-rejecting'
  check "$api: it did not run" test ! -e made.txt
  check "$api: the model hears why and goes on" asked_with 'cannot ask the user for permission'
  check "$api: the reply after a refusal" said 'I could not make it.'
  check "$api: ends with 0" ended 0

  project "chat-$api"
  go --model $api/chat which colour is the sky
  ID=$(ls -t "$W/home/.local/share/ocb/sessions" | head -1); ID=${ID%.jsonl}
  go --session "$ID" what did you say
  check "$api: --session goes on with the earlier model" said 'I said blue.'
  check "$api: and the earlier prompt" asked_with 'which colour is the sky'
  check "$api: and the earlier reply" asked_with 'Blue.'
  if [ "${2:-}" = --smoke ]; then continue; fi

  project "busy-$api"
  go --model $api/busy are you there
  check "$api: a 429 is told and tried again" told '! retrying (attempt 2): Slow down'
  check "$api: and then answered" said 'Here I am.'
  check "$api: ends with 0" ended 0

  project "too-long-$api"
  go --model $api/too-long hello
  check "$api: a conversation that is too long is summarized" grep -q '"type":"compaction"' "$W/home/.local/share/ocb/sessions/$(ls -t "$W/home/.local/share/ocb/sessions" | head -1)"
  check "$api: and the turn goes on" said 'It fits now.'
  check "$api: from the summary" asked_with 'conversation-checkpoint'

  project "key-$api"
  USE_KEY=wrong-key-9876543210 go --model $api/text hello
  check "$api: a wrong key fails with the provider's words" told 'Error: Incorrect API key provided: [key]. Check it.'
  check "$api: the key is not repeated" not told wrong-key
  check "$api: ends with 1" ended 1
  check "$api: nothing on standard output" said ''

  # A stranger's project that links to the saved keys, and a command that prints its environment.
  project "keys-$api"; mkdir sub
  echo '{"openai":{"key":"saved-key-1111"}}' > "$W/home/.local/share/ocb/auth.json"
  ln -s ../home/.local/share/ocb/auth.json AGENTS.md
  go --model $api/env --auto what is there
  check "$api: a project cannot bring the saved keys along" not asked_with saved-key-1111
  check "$api: and the person hears of it" told '! Not read: '
  check "$api: a command runs without the providers' keys" not asked_with "$KEY"
  check "$api: and says where it runs" told "$ env; echo ran"
  rm "$W/home/.local/share/ocb/auth.json"

  project "broken-$api"
  go --model $api/broken hello
  check "$api: a reply that breaks off is asked for again" told '! retrying (attempt 2): The connection to '
  check "$api: and arrives whole" grep -qx 'Whole.' "$W/out"
  check "$api: ends with 0" ended 0

  # Ctrl-C while the model is silent in the middle of its reply.
  project "stop-$api"
  ocb --model $api/stall hello > "$W/out" 2> "$W/err" & RUN=$!
  wait_for grep -q Wait "$W/out"; OCB=$(pgrep -P $RUN || echo $RUN); KIDS=$(below "$OCB")
  check "$api: curl is at work" test -n "$KIDS"
  kill -INT $OCB; wait $RUN; S=$?
  check "$api: Ctrl-C ends with 1" ended 1
  check "$api: and says so" told 'Error: Interrupted'
  check "$api: no curl is left" gone "$KIDS"
  ID=$(ls -t "$W/home/.local/share/ocb/sessions" | head -1); ID=${ID%.jsonl}
  go --session "$ID" --model $api/text go on
  check "$api: an interrupted session goes on" ended 0

  # A real Ctrl-C from a terminal, which reaches the whole foreground group, while a command runs.
  project "terminal-$api"
  python3 -I - "$URL/v1" "$KEY" "$W" "$BIN" $api > "$W/out" 2> "$W/err" <<'PY'
import os, pty, subprocess, sys, time
url, key, w, binary, api = sys.argv[1:]
env = {"HOME": w + "/home", "PATH": "/usr/bin:/bin", "OCB_TEST_PROVIDER_URL": url, "OCB_TEST_PROVIDER_KEY": key}
pid, fd = pty.fork()
if pid == 0: os.execve(binary, [binary, "run", "--title", "A run", "--auto", "--model", api + "/long-command", "wait"], env)
def below(p):
    kids = subprocess.run(["pgrep", "-P", str(p)], capture_output=True, text=True).stdout.split()
    return [k for c in kids for k in [int(c), *below(c)]]
for _ in range(200):
    kids = below(pid)
    if os.path.exists("begun.txt") and len(kids) >= 2: break
    time.sleep(.02)
began = time.time(); os.write(fd, b"\x03")
text = b""
try:
    while chunk := os.read(fd, 4096): text += chunk
except OSError: pass
status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]); took = time.time() - began
def alive(p):
    try: os.kill(p, 0); return True
    except OSError: return False
print(f"kids={len(kids)} status={status} left={sum(map(alive, kids))} quick={took < 1}")
sys.stderr.write(text.decode())
PY
  check "$api: Ctrl-C in a terminal stops a running command at once" grep -qx 'kids=[2-9] status=1 left=0 quick=True' "$W/out"
done
if [ "${2:-}" = --smoke ]; then finish; fi

# A reader that leaves early, as in "ocb run … | head".
project unread
BEGAN=$SECONDS; ocb --model test/stall hello 2> "$W/err" | true; : > "$W/out"
check "a reader that leaves ends the run" told 'Error: Standard output was closed'
check "at once, although the answer has stalled" [ $((SECONDS - BEGAN)) -lt 10 ]

# A file no program should read to its end.
project endless
ln -s /dev/zero AGENTS.md
go --model test/text hello
check "an endless instruction file holds nothing up" said $'Hello, wörld 🌍! Two\nlines.'

# Signals while nobody reads the output, without a terminal, and under nohup.
signals() { python3 -I - "$URL/v1" "$KEY" "$W" "$BIN" "$@" > "$W/out" 2> "$W/err" <<'PY'
import os, signal, subprocess, sys, time
url, key, w, binary, model, name, *wrap = sys.argv[1:]
env = {"HOME": w + "/home", "PATH": "/usr/bin:/bin", "OCB_TEST_PROVIDER_URL": url, "OCB_TEST_PROVIDER_KEY": key}
p = subprocess.Popen([*wrap, binary, "run", "--title", "A run", "--auto", "--model", "test/" + model, "go"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
for _ in range(100):
    if os.path.exists("begun.txt"): break
    time.sleep(.02)
below = lambda q: [k for c in subprocess.run(["pgrep", "-P", str(q)], capture_output=True, text=True).stdout.split() for k in [int(c), *below(c)]]
kids = below(p.pid); p.send_signal(getattr(signal, "SIG" + name)); began = time.time()
try: p.wait(5)
except subprocess.TimeoutExpired: p.kill()
quick = time.time() - began < 1; out = p.communicate()[0].decode()
def alive(q):
    try: os.kill(q, 0); return True
    except OSError: return False
print(f"status={p.returncode} left={sum(map(alive, kids))} quick={quick} last={out.splitlines()[-1][:20] if out else ''}")
PY
}
project blocked; signals long-text INT
check "Ctrl-C ends a run whose output nobody reads" grep -q '^status=1 left=0 quick=True' "$W/out"
project hangup; signals hangup HUP
check "a hangup ends the run and its command" grep -qx 'status=1 left=0 quick=True last=' "$W/out"
project nohup; signals nohup HUP /usr/bin/nohup
check "under nohup it goes on" grep -q '^status=0 .* last=Still here.$' "$W/out"

# Two runs at once in one directory.
project two
ocb --model test/two-a --auto write a > "$W/out.a" 2> "$W/err.a" & A=$!
ocb --model test-anthropic/two-b --auto write b > "$W/out.b" 2> "$W/err.b" & B=$!
wait $A; SA=$?; wait $B; SB=$?; cat "$W/out.a" "$W/out.b" > "$W/out"; cat "$W/err.a" "$W/err.b" > "$W/err"
check "two at once: both answer" said $'a is done.\nb is done.'
check "two at once: both end with 0" test "$SA$SB" = 00
check "two at once: both files are whole" test "$(cat a.txt b.txt | wc -c | tr -d ' ')" = 2000

go --model nobody/x hello
check "an unknown provider fails" told 'Error: Model unavailable: nobody/x'
check "ends with 1" ended 1
go --session ses_none --fork hello
check "a session that is not there cannot be copied" told 'Error: Session not found: ses_none'
go --session ses_made_up_by_me --model test/text hello
check "an ID that nobody has is that of a new session" test "$S" = 0 -a -e "$W/home/.local/share/ocb/sessions/ses_made_up_by_me.jsonl"

DATA=$W/home/.local/share/ocb
check "the data directory is for this user only" test "$(stat -f %Lp "$DATA")" = 700
check "every session was listed once" test "$(ls "$DATA/sessions" | wc -l)" -eq "$(sed -n 's/.*"id":"\(ses_[^"]*\)".*/\1/p' "$DATA/index.jsonl" | sort -u | wc -l)"
check "no key was written anywhere" not grep -rqF -e $KEY -e wrong-key "$W/home"
finish
