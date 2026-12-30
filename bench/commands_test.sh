#!/bin/bash
# usage: commands_test.sh BINARY   The person's own words from end to end: commands, skills, AGENTS.md, references and
# the boxes for settings and status. Runs against bench/fake_provider.py in a temporary home.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-commands.XXXXXX")" && pwd -P); C=$W/home/.config/opencode; mkdir -p "$C/commands/sub" "$C/skills/look/more" "$W/home/.claude/skills/tidy" "$W/lib/in" "$W/p/.git" "$W/p/sub"
KEY=made-up-key-0123456789; FAILED=0; PASSED=0; cd "$W/p" || exit 1
echo 'ref: refs/heads/main' > .git/HEAD; echo 'Rule one.' > AGENTS.md; echo 'Rule of sub.' > sub/AGENTS.md; echo hello > sub/a.txt; echo beside > "$W/lib/in/b.txt"
python3 -I - > "$W/script.json" <<'PY'
import json, sys
def call(name, **args): return {"calls": [{"id": "call_" + name, "name": name, "args": json.dumps(args)}]}
json.dump({
    "work": [{"text": f"Answer {n}."} for n in range(1, 7)] + [call("read", path="sub/a.txt"), call("skill", id="look"), {"text": "Answer 7."}] + [{"text": f"Answer {n}."} for n in range(8, 20)],
    "kid": [{"text": "The kid is done."}] * 3, "title": [{"text": "A title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
# A repository to refer to, and a page server that has it, some instructions and a list of skills.
g() { env -i HOME="$W/home" PATH=/usr/bin:/bin GIT_CONFIG_NOSYSTEM=1 git -c user.name=t -c user.email=t@localhost "$@"; }
mkdir -p "$W/git/team"; g init -q -b main "$W/git/team/docs.git"; echo first > "$W/git/team/docs.git/guide.txt"; g -C "$W/git/team/docs.git" add -A; g -C "$W/git/team/docs.git" commit -qm one
python3 -I - "$W/git" > "$W/pages" <<'PY' &
import http.server, os, subprocess, sys, time
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
class H(http.server.BaseHTTPRequestHandler):
    def git(self, body=b""):
        path, _, query = self.path.partition("?")
        env = {"PATH": "/usr/bin:/bin", "HOME": "/nonexistent", "GIT_PROJECT_ROOT": sys.argv[1], "GIT_HTTP_EXPORT_ALL": "1", "PATH_INFO": path, "QUERY_STRING": query, "REQUEST_METHOD": self.command, "CONTENT_TYPE": self.headers.get("content-type", ""),
               "CONTENT_LENGTH": str(len(body)), "GIT_PROTOCOL": self.headers.get("git-protocol", ""), "HTTP_CONTENT_ENCODING": self.headers.get("content-encoding", ""), "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "safe.directory", "GIT_CONFIG_VALUE_0": "*"}
        head, _, rest = subprocess.run(["git", "http-backend"], input=body, capture_output=True, env=env).stdout.partition(b"\r\n\r\n")
        fields = dict(l.split(": ", 1) for l in head.decode().split("\r\n") if ": " in l)
        self.send_response(int(fields.pop("Status", "200").split()[0]))
        for k, v in fields.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(rest)
    def do_POST(self):
        if self.headers.get("transfer-encoding") == "chunked":
            body = b""
            while n := int(self.rfile.readline(), 16): body += self.rfile.read(n); self.rfile.readline()
        else: body = self.rfile.read(int(self.headers.get("content-length", 0)))
        self.git(body)
    def do_GET(self):
        if self.path.startswith("/team/slow"): time.sleep(60)
        if self.path.startswith("/team/"): return self.git()
        kept = {"/skills/index.json": b'{"skills": [{"name": "afar", "version": "1", "files": ["SKILL.md", "more/a.txt"]}, {"name": "../up", "files": ["SKILL.md"]}]}', "/skills/afar/SKILL.md": b"---\nname: afar\ndescription: From an address\n---\nGo far.\n", "/skills/afar/more/a.txt": b"a"}
        if self.path.startswith("/skills/"): self.send_response(200 if self.path in kept else 404); self.end_headers(); self.wfile.write(kept.get(self.path, b"")); return
        if self.path == "/old": self.send_response(302); self.send_header("location", "/rules"); self.end_headers(); return
        self.send_response(200); self.end_headers(); self.wfile.write(b"Rule of the page.\n")
    def log_message(self, *a): pass
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); print(f"http://127.0.0.1:{s.server_port}", flush=True); s.serve_forever()
PY
PAGES=$!
. "$HERE/screen.sh"
trap 'T kill-server 2>/dev/null; kill $SERVER $PAGES; wait $SERVER $PAGES 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && [ -s "$W/pages" ] && break; sleep .05; done
URL=$(cat "$W/address"); PAGE=$(cat "$W/pages")
cat > "$C/opencode.json" <<JSON
{"model": "test/work", "agent": {"kid": {"mode": "subagent", "model": "test/kid"}}, "permissions": [{"action": "skill", "resource": "hidden", "effect": "deny"}],
 "instructions": ["docs/*.md", "$PAGE/old"], "skills": ["$PAGE/skills"], "references": {"lib": {"path": "$W/lib", "description": "A library"}, "docs": {"repository": "$PAGE/team/docs.git", "description": "The docs"}, "gone": "$PAGE/team/gone.git", "slow": "$PAGE/team/slow.git"}, "mcp": {"fake": {"type": "local", "command": ["python3", "-I", "$HERE/fake_mcp.py", "stdio"]}}, "commands": {"json": {"template": "from the settings \$1"}}}
JSON
mkdir docs; echo 'Rule of docs.' > docs/x.md
printf -- '---\ndescription: Ship it\n---\nShip $1 then $2 at !`echo here; echo $((40+2))`\n' > "$C/commands/ship.md"
printf 'Deep text' > "$C/commands/sub/deep.md"; ln -s . "$C/commands/loop"; printf -- '---\na: [\n---\nx' > "$C/commands/broken.md"
printf -- '---\ndescription: Asks the kid\nagent: kid\n---\nLook at $ARGUMENTS\n' > "$C/commands/ask.md"
printf -- '---\nname: Look\ndescription: How to look\n---\nLook twice.\n' > "$C/skills/look/SKILL.md"; echo x > "$C/skills/look/more/x.sh"; ln -s .. "$C/skills/look/more/up"
printf -- '---\nname: tidy\ndescription: Tidy up\n---\nTidy.\n' > "$W/home/.claude/skills/tidy/SKILL.md"
mkdir "$C/skills/hidden"; printf -- '---\nname: hidden\ndescription: Never told\n---\nNo.\n' > "$C/skills/hidden/SKILL.md"
start() { T -f /dev/null new-session -d -s o -x 110 -y 44 -c "$W/p" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY OCB_TEST_CLIPBOARD='$W/clip.sh' '$BIN' $* 2>'$W/err'; echo EXIT \$?; sleep 60"; }
printf '#!/bin/sh\ncat > "%s"\n' "$W/clip" > "$W/clip.sh"; chmod +x "$W/clip.sh"
# What the model was sent last: `system`, or the text of everything behind it.
sent() { curl -s "$URL/requests" | python3 -I -c '
import json, sys
def text(c): return c if isinstance(c, str) else "".join(x.get("text", "") for x in c or [])
bodies = [r["body"] for r in json.load(sys.stdin) if r["body"] and r["body"].get("model") == sys.argv[2]]
ms = bodies[-1]["messages"]
print(text(ms[0]["content"]) if sys.argv[1] == "system" else "\n=====\n".join(m["role"] + ": " + text(m["content"]) for m in ms[1:]))' "$1" "${2:-work}"; }
has() { sent "$1" "${3:-work}" > "$W/sent"; grep -qF -- "$2" "$W/sent"; }
lacks() { ! has "$@"; }
type_in() { keys -l -- "$1"; sleep .1; }
# Closes a list above the prompt and empties that.
empty() { keys Escape; sleep .1; keys C-c; sleep .1; }
says() { type_in "$1"; keys Enter; }

start; check "the prompt is there" sees "Ask anything"
type_in "/shi"; check "an own command is in the slash menu with what it does" sees "Ship it"
empty
says "/ship one 'two three' four"; check "it goes to the model" sees "Answer 1."
check "with its arguments and what it ran" has all "user: Ship one then two three four at here
42"
check "a model is told the rules of the project" has system "Instructions from: $W/p/AGENTS.md
Rule one."
check "those of a pattern and of a page that has moved" eval 'has system "Rule of docs." && has system "Instructions from: $PAGE/old
Rule of the page."'
check "it is told of the skills, by name" eval 'has system "<id>look</id>
    <name>Look</name>
    <description>How to look</description>" && has system "<id>tidy</id>"'
check "but not of a forbidden one" lacks system "Never told"
check "and of a reference" has system "<path>$W/lib</path>"
sent system > "$W/first"
D=$W/home/.local/share/ocb
check "a repository is fetched" eval 'appears "$D/repos/127.0.0.1/${PAGE##*:}/team/docs/guide.txt" && has system "<path>$D/repos/127.0.0.1/${PAGE##*:}/team/docs</path>"'
check "one that is not there is told" told "cannot be fetched: "
check "and the skills at an address" eval 'appears "$D"/skills/*/afar/more/a.txt && [ ! -e "$D/skills/up" ]'
says "/sub/deep and more"; sees "Answer 2."; check "one in a folder, without a place for arguments" has all "Deep text

and more"
says "/json x"; sees "Answer 3."; check "one from the settings" has all "from the settings x"
type_in "/fake:gr"; check "a prompt of an MCP server is a command" sees "Greets somebody"; empty
says "/fake:greet"; sleep .1; keys Enter; check "which says what it needs" told "/fake:greet needs who. Usage: /fake:greet <who> [how]"; keys C-c; sleep .1
says "/fake:greet 'my friend'"; sees "Answer 4."; check "and goes to the model with that" has all 'user: Greet with {"who": "my friend"}

And a resource.'
says "/ask cats"; check "one for a subagent starts one" sees "Asks the kid"; sees "Answer 5."
check "with the text of the command" has all "You are a subagent spawned by another session.
Look at cats" kid
check "whose answer comes back" has all "The kid is done."
type_in "use @lo"; check "an @ lists skills" sees "How to look"; keys Enter; sleep .1; keys Enter; sees "Answer 6."
check "one that was picked goes along" has all '<skill_content name="Look">
# Skill: Look

Look twice.'
# While a turn runs, and between two.
echo 'Rule two.' > AGENTS.md; printf -- '---\nname: fresh\ndescription: Just made\n---\nNew.\n' > "$W/p/fresh.md"; mkdir -p .opencode/skills .opencode/commands; mv fresh.md .opencode/skills/; echo 'made later' > .opencode/commands/later.md
says "look into sub"; sees "Answer 7."
check "skills that came meanwhile are told" has all "<system-update>
New skills are available in addition to those previously listed:"
check "and so is what changed" eval 'has all "&lt;id&gt;fresh&lt;/id&gt;" && has all "&lt;id&gt;afar&lt;/id&gt;" && has all "The instructions changed:
Instructions from: $W/p/AGENTS.md
Rule two."'
check "the beginning stays as it was" cmp -s "$W/first" <(sent system)
check "the rules of a folder come when something in it is read" has all "user: Instructions from: $W/p/sub/AGENTS.md
Rule of sub."
check "the person sees both" eval 'sees "Loaded sub/AGENTS.md" && sees "Instructions updated: core/skill-guidance, core/instructions"'
check "the tool for skills gives the text and the files" eval 'has all "tool: <skill_content name=\"Look\">" && has all "<file>$C/skills/look/more/x.sh</file>"'
type_in "/lat"; check "a command that was made meanwhile is there" sees "/later"; empty
type_in "see @lib/in/"; check "a reference is gone into" sees "lib/in/b.txt"; keys Enter; sleep .1; keys Enter; sees "Answer 8."
check "and its file goes along" has all "beside"
# Boxes
says "/skills"; check "/skills lists them" eval 'sees "Skills" && sees "Tidy up"'; type_in "tidy"; sleep .1; keys Enter
check "and puts one into the prompt" sees "@tidy"; keys C-c; sleep .1
says "/settings"; check "/settings shows what there is" eval 'sees "Appearance" && sees "Color mode"'
type_in "verbos"; sleep .1; keys Right; check "right changes a setting" sees "‹ medium ›"
check "it is saved in ocb's own file, and OpenCode's stays as it is" eval 'grep -q "\"verbosity\":\"medium\"" "$W/home/.local/share/ocb/cli.json" && [ ! -e "$C/cli.json" ]'
keys Left; sees "‹ low ›"; keys Escape; sleep .1
says "/status"; check "/status" sees "1 MCP server"; keys Escape; sleep .1
says "/help"; check "/help" sees "to see all available actions"; keys Enter; sleep .1; check "enter closes it" not grep -q "available actions" <(screen)
says "/debug"; check "/debug" sees "Share this when reporting an issue"; keys c; check "c copies it" eval 'appears "$W/clip" && sleep .1 && grep -q "^Model: test/work" "$W/clip"'; keys Escape; sleep .1
echo '{ broken' > "$W/p/opencode.json"; says "/reload"; check "/reload reads everything again" sees "Configuration reloaded"
keys C-c; check "it closes, and does not wait for what is still being fetched" sees "EXIT 0"
check "nothing of it goes on" eval '! pgrep -f "$PAGE/team/slow.git" > /dev/null'
check "nothing wrong was written on the way" [ ! -s "$W/err" ]
[ -n "${KEEP:-}" ] && screen > "$KEEP"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
