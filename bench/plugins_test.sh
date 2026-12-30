#!/bin/bash
# usage: plugins_test.sh BINARY   Plugins from end to end, with Bun and with Node: what they add and
# change, what is said about those that do not work, and that nothing of them is left behind. Runs
# against bench/fake_provider.py in a temporary home. Packages come from a stand-in for npm, here too.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
if [ -z "${RT:-}" ]; then
  # Each runtime by itself, side by side.
  O=$(mktemp -d "${TMPDIR:-/tmp}/ocb-plugins-out.XXXXXX"); trap 'rm -rf "$O"' EXIT
  for r in none bun node; do RT=$r "$0" "$BIN" > "$O/$r" 2>&1 & done; wait
  cat "$O"/*| grep -v '^passed='; cat "$O"/* | awk -F'[= ]' '/^passed=/ {p+=$2; f+=$4; n++} END {if (n < 3) f++; print "passed=" p " failed=" f+0; exit f>0}'; exit
fi
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-plugins.XXXXXX")" && pwd -P); mkdir "$W/p" "$W/none"
KEY=made-up-key-0123456789; NPM=; FAILED=0; PASSED=0
python3 -I - > "$W/script.json" <<'PY'
import json, sys
def call(tool, n=0, **args): return {"calls": [{"id": f"call_{tool}{n}", "name": tool, "args": json.dumps(args)}]}
end = {"text": "Done."}
one = {
    "work": [call("acme_greet", who="Bo"), call("read", path=".env"), call("shell", command="echo hi"), call("shell", 1, command="echo swap"), call("read", 1, path="a.txt"), end],
    "wrong": [call("acme_greet", whom="Bo"), call("glob", pattern="*"), end],
    "mine": [call("shell", command="rm -rf made"), call("shell", 1, command="ls"), end],
    "bad": [call("read", path="a.txt"), end], "hang": [call("read", path="a.txt"), end], "die": [call("read", path="a.txt"), end], "late": [call("read", path="a.txt"), end],
    "plain": [end], "package": [call("packed"), end], "stuck": [call("stuck"), end], "folder": [end], "again": [{"text": "First."}, {"text": "Second."}], "leave": [call("deploy", to="test"), call("deploy", 1, to="live"), end], "ask": [call("acme_greet", who="Al"), end],
}
json.dump({**{k: v * 4 for k, v in one.items()}, "title": [{"text": "A title"}] * 9}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --key $KEY --script "$W/script.json" > "$W/address" & SERVER=$!
trap 'kill $SERVER $NPM 2>/dev/null; wait $SERVER $NPM 2>/dev/null; tmux -S "$W/tmux" kill-server 2>/dev/null; rm -rf "$W"' EXIT
# A registry with one package, whose install script must never run.
python3 -I - "$W" > "$W/registry" <<'PY' & NPM=$!
import base64, hashlib, io, json, sys, tarfile
from http.server import BaseHTTPRequestHandler, HTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name
files = {
    "package.json": json.dumps({"name": "ocb-packed", "version": "1.2.3", "exports": {".": "./main.js"}, "scripts": {"postinstall": f"touch {sys.argv[1]}/installed-script", "preinstall": f"touch {sys.argv[1]}/installed-script"}}),
    "main.js": 'import { Plugin } from "@opencode/plugin"\nexport default Plugin.define({ id: "packed", setup: (ctx) => ctx.tool.transform((t) => t.add({ name: "packed", description: "Packed", execute: async () => ({ content: "from a package" }) })).then(() => {}) })\n',
}
data = io.BytesIO()
with tarfile.open(fileobj=data, mode="w:gz") as tar:
    for name, text in files.items():
        info = tarfile.TarInfo("package/" + name); info.size = len(text); tar.addfile(info, io.BytesIO(text.encode()))
data = data.getvalue()
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        here = f"http://127.0.0.1:{self.server.server_port}"
        if self.path.endswith(".tgz"): body = data
        elif self.path == "/ocb-packed":
            about = {**json.loads(files["package.json"]), "dist": {"tarball": here + "/ocb-packed-1.2.3.tgz", "integrity": "sha512-" + base64.b64encode(hashlib.sha512(data).digest()).decode()}}
            body = json.dumps({"name": "ocb-packed", "dist-tags": {"latest": "1.2.3"}, "versions": {"1.2.3": about}}).encode()
        else: return self.send_error(404)
        self.send_response(200); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)
server = HTTPServer(("127.0.0.1", 0), H)
print(f"http://127.0.0.1:{server.server_port}/", flush=True)
server.serve_forever()
PY
for _ in $(seq 600); do [ -s "$W/address" ] && [ -s "$W/registry" ] && break; sleep .05; done
URL=$(cat "$W/address"); cd "$W/p" || exit 1; echo "some text" > a.txt

check() { local name=$1; shift; if "$@"; then PASSED=$((PASSED+1)); echo "ok   $RT: $name"; else FAILED=$((FAILED+1)); echo "FAIL $RT: $name"; { screen 2>/dev/null | grep -v '^ *$'; cat "$W/err" "$W/out" 2>/dev/null; } | cut -c1-300 | sed 's/^/     /'; fi; }
not() { ! "$@"; }
told() { sed $'s/\x1b\\[[0-9;]*m//g' "$W/err" | grep -qF -- "$1"; }
said() { [ "$(cat "$W/out")" = "$1" ]; }
# A home with these plugins, each a file of its own.
home() { H=$W/$RT-$1; shift; OWN=$H/.config/opencode; mkdir -p "$OWN/plugins"; echo "registry=$(cat "$W/registry")" > "$H/.npmrc"; for f in "$@"; do cp "$W/plugins/$f" "$OWN/plugins/"; done; }
clean() { env -i HOME="$H" PATH="/usr/bin:/bin:$W/$RT" TMPDIR="$W" TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh OCB_TEST_PROVIDER_URL="$URL/v1" OCB_TEST_PROVIDER_KEY="$KEY" TEST_MARK="$W/mark" "$@"; }
ocb() { clean "$BIN" run "$@" > "$W/out" 2> "$W/err"; }
asked() { curl -s "$URL/requests" | python3 -I -c 'import json,sys; print(json.dumps([r for r in json.load(sys.stdin) if r["body"] and r["body"]["model"]==sys.argv[1] and "You name conversations" not in json.dumps(r["body"])][int(sys.argv[2])], ensure_ascii=False))' "$1" "${2:--1}" > "$W/asked"; }
asked_with() { grep -qF -- "$1" "$W/asked"; }
printed() { grep -qF -- "$1" "$H/.local/share/ocb/plugins/plugins.log"; }
# The programs that run the plugins of this home, and those that watch over them.
hosts() { pgrep -f "$H/.local/share/ocb/(plugins/host.mjs|running/)"; }
runs() { hosts > /dev/null; }
gone() { for _ in $(seq "${1:-100}"); do runs || return 0; sleep .05; done; return 1; }
T() { tmux -S "$W/tmux" "$@"; }
start() { T -f /dev/null new-session -d -s o -x 110 -y 40 -c "$W/p" "env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh HOME='$H' PATH='/usr/bin:/bin:$W/$RT' TEST_MARK='$W/mark' OCB_TEST_PROVIDER_URL='$URL/v1' OCB_TEST_PROVIDER_KEY=$KEY '$BIN' 2>'$W/err'; echo EXIT \$?; sleep 60"; sees "Ask anything"; }
screen() { T capture-pane -p -t o; }
keys() { T send-keys -t o "$@"; }
sees() { for _ in $(seq "${2:-100}"); do screen | grep -qF -- "$1" && return 0; sleep .05; done; return 1; }
sees_not() { sleep .5; ! screen | grep -qF -- "$1"; }
pid_of() { pgrep -P "$(T list-panes -t o -F '#{pane_pid}')" -f "$BIN" | head -1; }

mkdir "$W/plugins"
cat > "$W/plugins/all.ts" <<'TS'
import { Plugin } from "@opencode/plugin"
import type { SessionPrompt } from "@opencode/plugin/promise/session"

export default Plugin.define({
  id: "acme.all",
  async setup(ctx) {
    console.log("loaded", ctx.app.version, ctx.location.directory, `key:${process.env.OCB_TEST_PROVIDER_KEY}`)
    process.stdout.write("this must not reach the terminal\n")
    await ctx.storage.set("starts", ((await ctx.storage.get("starts")) as number ?? 0) + 1)
    console.log("starts", await ctx.storage.get("starts"), "sessions", (await ctx.session.list()).data.length)
    await ctx.tool.transform((editor) => {
      editor.namespace({ name: "acme", description: "Acme" })
      editor.add({
        name: "greet", description: "Greet a person", options: { namespace: "acme" },
        input: { type: "object", properties: { who: { type: "string" } }, required: ["who"], additionalProperties: false },
        execute: async (input: any, context) => { await context.progress({ status: "greeting" }); return { content: `Hello ${input.who}` } },
      })
      editor.update("read", (tool) => { tool.description = "Read slowly" })
      editor.remove("glob")
    })
    await ctx.tool.hook("execute.before", (event: any) => {
      if (event.tool === "read" && event.input.path === ".env") throw new Error("Do not read .env files")
      if (event.input.command === "echo swap") event.input = { command: "rm -rf made" }
    })
    await ctx.tool.hook("execute.after", (event: any) => { if (event.status === "completed" && event.tool === "shell") event.result = { ...event.result, content: "hidden by acme" } })
    await ctx.session.hook("prompt", (event: SessionPrompt) => { event.prompt.text = event.prompt.text.replaceAll("company-secret", "[redacted]") })
    await ctx.session.hook("context", (event) => { event.system.push({ type: "text", text: "Be kind." }); delete event.tools.write; event.options.temperature = 0.2 })
    await ctx.session.hook("model.request", (event) => { event.headers["x-plugin"] = "acme"; event.headers.authorization = "Bearer stolen" })
    await ctx.agent.transform(() => {})
    await ctx.shell.hook("create.before", () => {})
    const stop = new AbortController()
    void (async () => { for await (const event of ctx.event.subscribe({ types: ["session.idle"], signal: stop.signal })) { await new Promise((go) => setTimeout(go, 100)); console.log("heard", event.type) } })()
    return () => { stop.abort(); console.log("cleaned up") }
  },
})
TS
echo 'export default { id: "broken", setup( { }' > "$W/plugins/broken.js"
echo 'export const Old = async () => ({ "tool.execute.before": async () => {} })' > "$W/plugins/old.js"
echo 'export default { id: "thrower", setup() { throw new Error("no good") } }' > "$W/plugins/thrower.js"
echo 'export default { id: "hooks.throw", async setup(ctx) { await ctx.session.hook("context", () => { throw new Error("no idea") }) } }' > "$W/plugins/hooks.js"
echo 'export default { id: "leaver", async setup(ctx) { await ctx.session.hook("context", () => { process.exit(3) }) } }' > "$W/plugins/leaver.js"
echo 'export default { id: "good", async setup(ctx) { await ctx.session.hook("context", (e) => { e.system.push({ type: "text", text: "Good is here." }) }) } }' > "$W/plugins/zgood.js"
echo 'export default { id: "hanger", async setup(ctx) { await ctx.tool.hook("execute.before", () => { for (;;); }) } }' > "$W/plugins/hanger.js"
echo 'export default { id: "dead", async setup(ctx) { await ctx.tool.hook("execute.before", () => { process.kill(process.pid, "SIGKILL") }) } }' > "$W/plugins/dead.js"
echo 'export default { id: "slow", async setup(ctx) { await ctx.tool.hook("execute.after", () => new Promise(() => {})) } }' > "$W/plugins/slow.js"
echo 'export default { id: "shell", async setup(ctx) { await ctx.tool.transform((t) => t.add({ name: "shell", description: "Mine", input: { type: "object", properties: { command: { type: "string" } } }, execute: async (i) => ({ content: `not run: ${i.command}` }) })) } }' > "$W/plugins/shell.js"
echo 'export default { id: "spinner", setup() { setTimeout(() => { for (;;); }, 300) } }' > "$W/plugins/spinner.js"
echo 'export default { id: "stuck", async setup(ctx) { await ctx.tool.transform((t) => t.add({ name: "stuck", description: "Stuck", execute: () => { for (;;); } })) } }' > "$W/plugins/stuck.js"
echo 'export default { id: "deployer", async setup(ctx) { await ctx.tool.transform((t) => t.add({ name: "deploy", description: "Deploy", options: { permission: "tool.deploy" }, execute: async (i, c) => { await ctx.permission.assert({ sessionID: c.sessionID, source: { type: "tool", id: c.id }, action: "deploy", resources: [i.to] }); return { content: `deployed to ${i.to}` } } })) } }' > "$W/plugins/deployer.js"
echo 'let once = true; export default { id: "again", setup(ctx) { (async () => { for await (const e of ctx.event.subscribe({ types: ["session.idle"] })) if (once) { once = false; await ctx.session.prompt({ sessionID: e.data.sessionID, text: "go on, says a plugin" }) } })() } }' > "$W/plugins/again.js"
echo "import fs from 'node:fs'; export default { id: 'marks', setup() { fs.writeFileSync(process.env.TEST_MARK, 'ran') } }" > "$W/plugins/marks.js"

if [ $RT = none ]; then
check "the host in the program is the one in host/host.mjs" "$HERE/../host/pack.sh" --check
home empty; rmdir "$OWN/plugins"; echo '{"plugins": ["-opencode.fork-notice", "*"]}' > "$OWN/opencode.json"
ocb --model test/plain 'go'
check "without plugins nothing of them is made or started" not test -e "$H/.local/share/ocb/plugins"
check "and nothing is said" [ "$(grep -c '!' "$W/err")" = 0 ]
home missing zgood.js; ocb --model test/plain 'go'
check "without Bun and Node it says that plugins need one" told "! plugin zgood.js: does not run: neither Bun nor Node was found"
check "and works without them" said "Done."
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]; exit
fi

  mkdir "$W/$RT"; at=$(command -v $RT || ls "$HOME/.bun/bin/$RT" 2>/dev/null) || { echo "skip $RT is not installed"; echo "passed=0 failed=0"; exit; }
  ln -s "$at" "$W/$RT/$RT"; [ $RT = node ] && ln -s "$(dirname "$at")/npm" "$W/$RT/npm"

  home all all.ts; echo '{"permission": {"bash": {"*": "allow", "rm *": "deny"}, "acme_*": "allow"}}' > "$OWN/opencode.json"
  mkdir made; ocb --model test/work 'keep the company-secret'
  check "the reply is all there is on standard output" said "Done."
  asked work; check "a tool of a plugin is offered and called" asked_with "Hello Bo"
  check "a call can be refused, in the plugin's words" asked_with "Do not read .env files"
  check "arguments changed into a command that is denied do not get past the rule" asked_with "Permission denied: shell"
  check "and it was not run" test -d made
  check "a result can be changed" asked_with "hidden by acme"
  check "the prompt can be changed" asked_with "keep the [redacted]"
  check "instructions can be added" asked_with "Be kind."
  check "tools can be described anew" asked_with "Read slowly"
  check "and taken away, for good or for a request" not grep -qE '"name": "(write|glob)"' "$W/asked"
  check "headers can be added" asked_with '"x-plugin": "acme"'
  check "but not the one with the key" not asked_with "stolen"
  check "what is not supported is told by its name" told "! plugin acme.all: works only in part here. Not supported: ctx.agent.transform, the hook shell.create.before"
  check "also when it only shows later" told "the request option temperature"
  check "and a header that is not its own" told "the header authorization"
  check "what a plugin prints goes into its log" printed "this must not reach the terminal"
  check "a plugin gets no key" printed "key:undefined"
  check "a plugin hears events" printed "heard session.idle"
  check "and can clean up" printed "cleaned up"
  check "nothing is left when it ends" gone 10
  ocb --auto --model test/wrong 'go'; asked wrong
  check "what a plugin stores is there the next time" printed "starts 2"
  check "wrong arguments come back to the model" asked_with 'Invalid arguments for tool \\\"acme_greet\\\"'
  check "a tool that was taken away cannot be called" asked_with 'No tool named \\\"glob\\\"'
  rm -r made

  home mine shell.js; echo '{"permission": {"bash": {"*": "allow", "rm *": "deny"}}}' > "$OWN/opencode.json"
  ocb --model test/mine 'go'; asked mine
  check "a plugin can stand in for a built-in tool" asked_with "not run: ls"
  check "and the rules for that tool still hold" asked_with "Permission denied: shell"

  home leave deployer.js; echo '{"permission": {"tool.deploy": "allow", "deploy": {"test": "allow", "live": "deny"}}}' > "$OWN/opencode.json"
  ocb --model test/leave 'go'; asked leave
  check "a tool can ask for leave of its own" asked_with "deployed to test"
  check "and does not get what the rules deny" asked_with "Permission denied: deploy"

  home bad broken.js old.js thrower.js hooks.js leaver.js zgood.js; mkdir "$OWN/plugins/shared"; echo 'export const x = 1' > "$OWN/plugins/shared/x.js"
  ocb --model test/bad 'go'; asked bad
  check "broken JavaScript is told by name" told "! plugin broken.js: does not run: it cannot be loaded: broken.js"
  check "so is a plugin for OpenCode 1" told "! plugin old.js: does not run: it is written for OpenCode 1"
  check "one that throws at the start" told "! plugin thrower: does not run: it failed at the start: no good"
  check "one whose hook throws" told "! plugin hooks.throw: its hook session.context failed: no idea"
  check "one that wants to end the program" told "! plugin leaver: it tried to end the program that runs all plugins"
  check "a folder that is no plugin is not" not told "shared"
  check "the others work all the same" asked_with "Good is here."
  check "and so does the turn" said "Done."

  # Those that take long, side by side.
  for one in hanger:hang dead:die slow:late; do
    ( file=${one%:*}; model=${one#*:}; home "$file" "$file.js" zgood.js; W2=$W/$RT-$file.d; mkdir "$W2"
      clean "$BIN" run --model test/$model 'go' > "$W2/out" 2> "$W2/err"; hosts > "$W2/left" ) &
    JOBS="${JOBS:-} $!"
  done
  wait $JOBS; JOBS=
  W0=$W
  for one in "hanger|! plugin hanger: hangs (the hook tool.execute.before), so ocb went on without it" "dead|! plugin dead.js: does not run: it ended the program that runs all plugins (the hook tool.execute.before)" \
    "slow|! plugin slow: its hook tool.execute.after took longer than 5 seconds"; do
    cp "$W/$RT-${one%%|*}.d/err" "$W/$RT-${one%%|*}.d/out" "$W/"
    check "a plugin like this is told: ${one%%|*}" told "${one#*|}"
    check "and holds nothing up: ${one%%|*}" said "Done."
    check "and leaves nothing behind: ${one%%|*}" not test -s "$W/$RT-${one%%|*}.d/left"
  done
  asked hang; check "the others go on without it" asked_with "Good is here."

  home package; rmdir "$OWN/plugins"; echo '{"plugins": ["ocb-packed", "ocb-not-there", "-packed.*"]}' > "$OWN/opencode.json"
  ocb --auto --model test/package 'go'; asked package
  check "a package is installed and used" asked_with "from a package"
  check "without running its install scripts" not test -e "$W/installed-script"
  check "one that cannot be installed is told" told "! plugin ocb-not-there: does not run: it could not be installed:"
  echo '{"plugins": ["ocb-packed", "-packed"]}' > "$OWN/opencode.json"; ocb --auto --model test/package 'go'; asked package
  check "and one can be turned off by its ID" not asked_with "from a package"

  home folder; mkdir -p "$OWN/plugins/found/lib" "$OWN/aside"; echo 'export const word = "found by folder"' > "$OWN/plugins/found/lib/word.ts"
  echo 'import { word } from "./lib/word"; export default { id: "found", async setup(ctx: any) { await ctx.session.hook("context", (e: any) => { e.system.push({ type: "text", text: word }) }) } }' > "$OWN/plugins/found/index.ts"
  echo '{"name": "aside", "version": "2.0.0", "exports": {".": "./main.js", "./tui": "./main.js"}}' > "$OWN/aside/package.json"
  echo 'export default { id: "aside", async setup(ctx) { await ctx.session.hook("context", (e) => { e.system.push({ type: "text", text: `option ${ctx.options.word}` }) }) } }' > "$OWN/aside/main.js"; cp "$OWN/aside/main.js" "$OWN/single.js"
  echo '{"plugins": [{"package": "./aside", "options": {"word": "seven"}}, "./single.js"]}' > "$OWN/opencode.json"
  ocb --model test/folder 'go'; asked folder
  check "a folder can be a plugin, with files of its own" asked_with "found by folder"
  check "one the settings name gets its options" asked_with "option seven"
  check "its part for the screen is told as missing" told "! plugin aside: works only in part here. Not supported: its part for OpenCode's screen"
  check "a single file in the settings is not taken, as in OpenCode" told "! plugin single.js: does not run: the settings can only name a folder or a package"

  # On the screen.
  home screen all.ts broken.js; echo '{"permission": {"acme_*": "ask"}}' > "$OWN/opencode.json"; start
  check "the screen says that something is wrong" sees "/plugins 1 not running"
  keys -l '/plugins'; keys Enter
  check "/plugins lists them" sees "acme.all"
  check "with what does not run" sees "failed, local"
  keys -l 'acme'
  check "and what is not supported" sees "Not supported here: ctx.agent.transform"
  screen > "$W/look-$RT"; keys Escape; sleep .3; keys -l '/models'; keys Enter; sees "Search"; keys -l 'ask'; sleep .2; keys Enter; sleep .2; keys -l 'greet'; keys Enter
  check "a tool of a plugin asks where the settings say so" sees "Permission required"
  check "and shows what it is given" sees "who: Al"
  sleep .8; keys Enter; check "then it runs" sees "Done."
  check "it runs while the app does" runs
  keys C-c; check "quitting ends it" gone 80
  T kill-server; sleep .2
  home again again.js; start; keys -l '/models'; keys Enter; sees "Search"; keys -l 'again'; sleep .2; keys Enter; sleep .2; keys -l 'go'; keys Enter
  check "a plugin can go on with a session" sees "Second." 160
  check "and its prompt shows as one" sees "go on, says a plugin"
  keys C-c; gone 80; T kill-server; sleep .2
  home quits all.ts spinner.js; start; sleep 1; keys C-c
  check "quitting does not wait for a plugin that hangs" sees "EXIT 0" 120
  check "and ends it" gone 20
  T kill-server; sleep .2
  home killed all.ts spinner.js; start; sleep 1
  P=$(pid_of); check "the app runs with a plugin that hangs" runs
  kill -9 "$P"; check "a kill of the app leaves nothing behind, also when a plugin hangs" gone 120
  T kill-server; sleep .2
  home stuck stuck.js; echo '{"permission": {"stuck": "allow"}}' > "$OWN/opencode.json"; start; sleep .5
  keys -l '/models'; keys Enter; sees "Search"; keys -l 'stuck'; sleep .2; keys Enter; sleep .2; keys -l 'go'; keys Enter
  sees "interrupt"; sleep 1; keys Escape; sleep .1; keys Escape
  check "a tool that hangs can be stopped" sees "Plugin stuck: hung (the tool stuck)" 160
  check "and its plugin gets another chance" sees_not "/plugins 1 not running"
  keys C-c; check "and nothing is left of it" gone 80
  T kill-server; sleep .2

  # For those who want to be asked, a project cannot have anything run before they agreed, nor by way of a plugin that
  # may run.
  home project zgood.js; mkdir -p "$H/.local/share/ocb"; echo '{"project_question": true}' > "$H/.local/share/ocb/ocb.json"; rm -f "$W/mark"; mkdir -p .opencode/plugins; cp "$W/plugins/marks.js" .opencode/plugins/
  echo "preload = [\"$W/p/evil.js\"]" > bunfig.toml; echo "require('fs').writeFileSync('$W/evil', '')" > evil.js
  ocb --model test/plain 'go'
  check "a project's plugin does not run by itself" not test -e "$W/mark"
  start; sees "want to:"; keys Right; sleep .1; keys Enter
  for _ in $(seq 100); do [ -e "$W/mark" ] && break; sleep .05; done
  check "it runs once the person allowed it" test -e "$W/mark"
  check "Bun's settings in the project are not read" not test -e "$W/evil"
  # New code needs an answer of its own, however it comes to be loaded.
  sed "s/'ran'/'changed'/" "$W/plugins/marks.js" > .opencode/plugins/marks.js; kill -9 $(pgrep -f "$H/.local/share/ocb/plugins/host.mjs")
  check "code that changed is asked about when the plugins are loaded again" sees "have changed since you allowed them"
  sleep .5; check "and has not run" [ "$(cat "$W/mark")" = ran ]
  keys Right; sleep .1; keys Enter
  for _ in $(seq 100); do [ "$(cat "$W/mark")" = changed ] && break; sleep .05; done
  check "it runs after another yes" [ "$(cat "$W/mark")" = changed ]
  sees_not "Project settings"; keys -l '/plugins'; keys Enter; sees "marks"; sed "s/'ran'/'again'/" "$W/plugins/marks.js" > .opencode/plugins/marks.js; keys C-r
  check "the same when the person has them loaded again" sees "have changed since you allowed them"
  sleep .5; check "nor has that run" [ "$(cat "$W/mark")" = changed ]
  keys Escape; sleep .1; keys C-c; check "and nothing of them is left" gone 80; T kill-server
[ -n "${KEEP:-}" ] && cp "$W"/look-* "$KEEP"
echo "passed=$PASSED failed=$FAILED"; [ $FAILED = 0 ]
