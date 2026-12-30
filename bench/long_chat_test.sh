#!/bin/bash
# usage: long_chat_test.sh BINARY   Drives the whole app through a chat of 1,900 made-up messages in
# tmux, twice at once: working by itself, and with --opencode against bench/fake_server.py. Goes up to
# the first message and back, changes the window's size, and lets pages of earlier messages fail and
# come late. Everything is in a temporary home. Never reaches a real provider. Needs macOS `footprint`.
exec python3 -I - "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")" "$(cd "$(dirname "$0")" && pwd)" <<'PY'
import json, os, re, subprocess, sys, tempfile, threading, time
BINARY, HERE = sys.argv[1:3]
T0, COLS, ROWS = 1798000000000, 100, 90
MODEL = {"id": "glm-bench", "providerID": "bench"}
VOCABULARY = "the map keeps every entry in a bucket and grows when too many of them share one so that looking a key up stays quick".split()


def words(n, seed): return " ".join(VOCABULARY[(seed * 7 + i * (seed % 5 + 1)) % len(VOCABULARY)] for i in range(n))


def ended(body):
    """How a reply ended: a turn goes on after one that called tools."""
    return "tool-calls" if any(p["type"] == "tool" for p in body if isinstance(p, dict)) else "stop"


class Chat:
    """Made-up messages of every kind, in both forms, and the marks they show on the screen, in order."""
    def __init__(self, sid, count):
        self.sid, self.messages, self.marks, turn = sid, [], [], 0
        while len(self.messages) < count: self.turn(turn); turn += 1

    def add(self, kind, body, error=""): self.messages.append((kind, f"msg_{len(self.messages):06d}", body, error))

    def mark(self, letter="a"):
        self.marks.append(f"#{len(self.messages):04d}{letter}")
        return self.marks[-1]

    def tool(self, name, args, text, files=None):
        return {"type": "tool", "id": f"call_{len(self.messages)}_{name}", "name": name, "args": args, "text": text, "files": files}

    def reply(self, n):
        m, kind = self.mark, n % 9
        letters = "bcdefghijklmnopqrstuvwxyz"
        if kind == 0: return f"{m()} Short answer."
        if kind == 1: return "\n\n".join(f"{m(l)} {words(30 + i * 9, n + i)}." for i, l in enumerate("abcde"))
        if kind == 2: return f"{m()} Some code:\n\n```rs\nfn main() {{\n" + "\n".join(f"    let v{i} = compute({i}, \"{words(6 + i * 5 % 17, i)}\") // {m(l)}" for i, l in enumerate(letters[:20])) + "\n}\n```"
        if kind == 3: return f"{m()} A table:\n\n| Mark | What it does | Cost |\n|---|---|---|\n" + "\n".join(f"| {m(l)} | {words(3 + i % 4, i)} | `{i * 37}` |" for i, l in enumerate(letters[:12]))
        if kind == 4: return f"# {m()} A list\n\n" + "\n".join(f"- {m(l)} {words(4 + i * 11 % 30, i)}" for i, l in enumerate(letters[:14]))
        if kind == 5: return f"{m()} 漢字 and émoji: {words(60, n)} 漢字漢字漢字 {words(40, n)}"
        if kind == 6: return f"> {m()} {words(25, n)}\n\n1. {m('b')} one\n2. {m('c')} two\n   - {m('d')} deep {words(20, n)}\n\n***\n\n{m('e')} End."
        if kind == 7: return f"{m()} {words(300, n)}\n\n{words(300, n)} {m('b')}"
        return "\n\n".join(f"{m(l)} Line." for l in "abc")

    def turn(self, n):
        self.add("user", f"{self.mark('u')} Prompt {n}: {words(5 + n * 13 % 60, n)}" if n % 11 else f"{self.mark('u')} First line\n\n{self.mark('v')} {words(80, n)}\n    indented {self.mark('w')}")
        if n % 23 == 5: self.marks.append("Error: Out of credit"); return self.add("assistant", [], "Out of credit")
        group = []
        def close():
            """Everything between two texts is summed up in one row."""
            if group: self.marks.append("+ " + ", ".join(f"{group.count(w)} {w}{'s' * (group.count(w) > 1)}" for w in ("command", "edit", "thought", "read") if w in group))
            group.clear()
        # One turn is longer than a page of messages, so that pages end inside it.
        for step in range(450 if n == 60 else n % 4 + 1):
            pieces = []
            if (n + step) % 2 == 0: group.append("thought"); pieces.append({"type": "thought", "text": f"Let me think about step {step}."})
            if step % 2 == 0: group.append("read"); pieces.append(self.tool("read", {"path": f"src/file{n}.ts"}, "1: hello " * 30))
            else: group.append("command"); pieces.append(self.tool("shell", {"command": f"bun test {n}"}, "\n".join(f"(pass) case {i}" for i in range(14))))
            if (n + step) % 3 == 0:
                group.append("edit"); name = f"src/file{n}.ts"
                patch = f"@@ -{n + 1},4 +{n + 1},5 @@\n let a = 1\n-let old = {n}\n+let new = {n}\n+let more = \"{words(20, n)}\"\n let b = 2"
                pieces.append(self.tool("edit", {"path": name, "oldString": "a", "newString": "b"}, "Edited", [{"file": name, "patch": patch, "status": "modified", "additions": 2, "deletions": 1}]))
            if (n + step) % 5 == 4: close(); pieces.append({"type": "text", "text": self.reply(n + step)})
            self.add("assistant", pieces)
        close()
        self.add("assistant", [{"type": "text", "text": self.reply(n)}])
        if n % 31 == 30: self.marks.append("─ Compaction ─"); self.add("compaction", f"## Goal\n- {self.mark('s')} all of it")

    def answers(self):
        """As the server gives them."""
        out = []
        for i, (kind, mid, body, error) in enumerate(self.messages):
            m = {"id": mid, "type": kind, "time": {"created": T0 + i * 1000}}; out.append(m)
            if kind == "user": m["text"] = body; continue
            if kind == "compaction": m |= {"status": "completed", "reason": "auto", "summary": body}; continue
            m |= {"agent": "build", "model": MODEL, "finish": ended(body), "cost": 0, "tokens": {"input": 60, "output": 40, "reasoning": 0, "cache": {"read": 100, "write": 0}}, "content": [
                p if p["type"] == "text" else {"type": "reasoning", "text": p["text"]} if p["type"] == "thought" else
                {"type": "tool", "id": p["id"], "name": p["name"], "executed": False, "time": m["time"], "state": {"status": "completed", "input": p["args"], "content": [{"type": "text", "text": p["text"]}], "metadata": {"files": p["files"]} if p["files"] else {}}}
                for p in body]}
            m["time"]["completed"] = T0 + i * 1000 + 900
            if error: m["error"] = {"type": "unknown", "message": error}
        return out

    def log(self, directory):
        """As the engine keeps them."""
        about = {"agent": "build", "provider": "bench", "model": "glm-bench"}
        out = [{"type": "info", "id": self.sid, "directory": directory, "title": f"Chat {self.sid}", **about, "created": T0, "updated": T0}]
        for i, (kind, mid, body, error) in enumerate(self.messages):
            line = {"type": kind, "id": mid, "created": T0 + i * 1000, "completed": 0 if kind == "user" else T0 + i * 1000 + 900, "finish": ended(body), "error": error}; out.append(line)
            if kind != "assistant": line["text"] = body; continue
            line |= about | {"tokens": {"input": 60, "output": 40, "cache_read": 100}, "pieces": [
                p if p["type"] != "tool" else {"type": "tool", "id": p["id"], "name": p["name"], "state": "done", "args": json.dumps(p["args"]), "metadata": json.dumps({"files": p["files"]}) if p["files"] else "", "text": p["text"]} for p in body]}
        return "".join(json.dumps(x, ensure_ascii=False, separators=(",", ":")) + "\n" for x in out)


def until(test, seconds=8):
    end = time.time() + seconds
    while time.time() < end:
        if got := test(): return got
        time.sleep(.004)


class App:
    """The app in a tmux of its own. All goes over one connection, because a process for each key is slow."""
    def __init__(self, command, cwd):
        self.tmux = ["tmux", "-u", "-L", f"long{os.getpid()}-{id(self)}", "-f", "/dev/null"]
        subprocess.run(self.tmux + ["new-session", "-d", "-s", "o", "-x", str(COLS), "-y", str(ROWS), "-c", cwd, command], check=True)
        subprocess.run(self.tmux + ["set", "-g", "window-size", "manual"], check=True)
        self.p = subprocess.Popen(self.tmux + ["-C", "attach", "-f", "no-output", "-t", "o"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.pid = int(self.do("display-message -p '#{pane_pid}'")[0])
        self.socket = self.do("display-message -p '#{socket_path}'")[0]

    def do(self, command):
        self.p.stdin.write(command + "\n"); self.p.stdin.flush()
        out, mine = [], False
        for line in self.p.stdout:
            line = line.rstrip("\n")
            # The last number says whether a block answers this connection or is about something else.
            if line.startswith("%begin"): out, mine = [], line.endswith(" 1")
            elif line.startswith(("%end", "%error")):
                if mine: return out
            else: out.append(line)
        raise SystemExit("tmux is gone")

    def screen(self): return self.do("capture-pane -p -t o")
    def keys(self, *names): self.do("send-keys -t o " + " ".join(names))
    def type(self, text): self.do("send-keys -t o -l " + json.dumps(text))
    def wheel(self, n, up): self.do("send-keys -t o -H " + " ".join(f"{ord(c):x}" for c in f"\x1b[<{64 if up else 65};10;10M" * n))
    def sees(self, text, seconds=8): return until(lambda: any(text in l for l in self.screen()), seconds)

    def still(self, wait=.012, part=lambda s: s):
        """The screen once it has stopped changing, or once this part of it has."""
        last, same = None, 0
        while same < 3: s = self.screen(); same = same + 1 if last and part(s) == part(last) else 0; last = s; time.sleep(wait)
        return last

    def size(self, cols, rows, drawn=True):
        """Changes the window's size. tmux tells the app up to a quarter of a second later."""
        self.do(f"resize-window -t o -x {cols} -y {rows}")
        if drawn: time.sleep(.27)
        if drawn and not until(lambda: (s := self.screen()) and len(s) == rows and any(l.startswith("  ╹▀") and len(l) == cols - 2 for l in s[-4:]), 4): raise SystemExit(f"never drawn at {cols}x{rows}")
        return self.still() if drawn else None

    def shows(self, test):
        """Whether the screen is as it should be, soon if not now: a new size can take its time."""
        return bool(until(lambda: test(self.screen())))

    def close(self):
        subprocess.run(self.tmux + ["kill-server"], stderr=subprocess.DEVNULL); self.p.stdin.close(); self.p.wait()
        if os.path.exists(self.socket): os.remove(self.socket)


def prompt_at(s):
    """The first row of the prompt. Above it is one that says how far the newest row is."""
    # tmux can be asked in the middle of a frame, when there is none yet.
    end = max((i for i, l in enumerate(s) if l.startswith("  ╹")), default=len(s))
    while s[end - 1].startswith("  ┃"): end -= 1
    return end


def below(s): return int(m.group(1)) if (m := re.search(r"Jump to latest ↓ (\d+)", s[prompt_at(s) - 1])) else 0


def chat_of(s):
    """The rows of the conversation: what is between the title, or the tabs, and the prompt."""
    return s[1:prompt_at(s) - 1]


# How long a turn took changes when its beginning is read.
def untimed(rows): return [re.sub(r" · [\d.ms ]+$", "", r) for r in rows]
def lines_of(s): return untimed(chat_of(s))


# How long the rules of a table are changes with the width.
def letters(rows): return re.sub(r"[\s┃─│┌┬┐├┼┤└┴┘]", "", "".join(rows))


class Book:
    """Every row seen, by how far it is from the newest one."""
    def __init__(self): self.rows, self.changed = {}, 0
    def note(self, s):
        for i, row in enumerate(reversed(chat_of(s))):
            at = below(s) + i
            if self.rows.get(at, row) != row: self.changed += 1
            self.rows[at] = row
    def whole(self): return len(self.rows) == max(self.rows) + 1
    def text(self): return untimed(self.rows[i] for i in sorted(self.rows, reverse=True))
    def marks(self): return re.findall(r"#\d{4}[a-z]|(?<=^ {5})\+ .*$|Error: Out of credit|─ Compaction ─", "\n".join(self.text()), re.M)


def lasting(rows): return [r for r in rows if " · " not in r]


def climb(a, book, keys):
    """Goes up to the very first message. Counts the times that reading a page moved the view."""
    jumps = 0
    s = a.still(); book.note(s)
    while True:
        before, waits = s, any("Scroll up for earlier messages" in l for l in s)
        keys(a)
        if waits:
            s = until(lambda: (s := a.screen()) and not any("Scroll up for earlier" in l for l in s) and s, 10)
            if not s: raise SystemExit("a page of earlier messages never came")
            s = a.still(.004)
            # All but the first rows, where the turn that goes on further up is summed up anew.
            jumps += below(s) == below(before) and lasting(chat_of(s)[8:]) != lasting(chat_of(before)[8:])
        else:
            s = until(lambda: (s := a.screen()) and below(s) != below(before) and s, .5)
            if not s: return jumps
            # The keys can be split over two frames, and tmux can be asked in the middle of one.
            s = a.still(.003)
        book.note(s)


def descend(a, book, keys):
    s = a.still(); book.note(s)
    while below(s):
        before = below(s); keys(a)
        s = until(lambda: (s := a.screen()) and below(s) != before and s, 4)
        if not s: raise SystemExit("stuck on the way down")
        s = a.still(.003); book.note(s)


def footprint_kb(pid): return int(re.search(r"phys_footprint: (\d+)", subprocess.run(["footprint", "-f", "bytes", "-p", str(pid)], capture_output=True, text=True).stdout).group(1)) // 1024


FAILED, PASSED, LOCK = [], [], threading.Lock()


class Run:
    def __init__(self, served):
        self.served, self.name = served, "server" if served else "alone"
        self.home = tempfile.TemporaryDirectory(prefix="ocb-long."); w = self.w = os.path.realpath(self.home.name)
        for d in ("home", "p", "state"): os.mkdir(f"{w}/{d}")
        address = f"{w}/state/opencode/service.json" if served else f"{w}/address"
        if served:
            json.dump({c.sid: c.answers() for c in CHATS}, open(f"{w}/chats.json", "w"))
            helper = ["fake_server.py", f"{w}/state", "--chats", f"{w}/chats.json", "--rate", "150"]
        else:
            data = f"{w}/home/.local/share/ocb"; os.makedirs(f"{data}/sessions")
            for c in CHATS: open(f"{data}/sessions/{c.sid}.jsonl", "w").write(c.log(f"{w}/p"))
            json.dump({"long": [{"text": "\n\n".join(f"Paragraph {i}: {words(40, i)}." for i in range(60)) + "\n\nThe end of it."}] * 2, "title": [{"text": "T"}] * 9}, open(f"{w}/script.json", "w"))
            helper = ["fake_provider.py", "--script", f"{w}/script.json", "--delay", "0.0015"]
        self.helper = subprocess.Popen(["python3", "-I", f"{HERE}/{helper[0]}", *helper[1:]], stdout=open(f"{w}/address", "w"))
        until(lambda: os.path.exists(address) and os.path.getsize(address), 30)
        env = f"env -i OCB_TEST_ROWS=1 TERM=xterm-256color COLORTERM=truecolor HOME={w}/home PATH=/usr/bin:/bin "
        env += f"XDG_STATE_HOME={w}/state OPENCODE_BIN=/usr/bin/true" if served else f"OCB_TEST_PROVIDER_URL={open(address).read().strip()}/v1 OCB_TEST_PROVIDER_KEY=any"
        self.app = App(f"exec {env} '{BINARY}' {'--opencode' if served else ''} -s ses_long 2>'{w}/err'", f"{w}/p")

    def check(self, name, ok, more=""):
        with LOCK:
            (PASSED if ok else FAILED).append(name)
            print(f"{'ok  ' if ok else 'FAIL'} {self.name}: {name}{'' if ok else ' ' + str(more)}", flush=True)

    def earlier(self, how):
        """What the stand-in does with the next page of earlier messages."""
        with open(f"{self.w}/state/earlier", "w") as f: f.write(how)

    def go(self):
        try:
            self.trip(); self.sizes(); self.stream()
            if self.served: self.pages(); self.box()
            self.check("nothing was written to the terminal", not open(f"{self.w}/err").read())
        except SystemExit as e: self.check(str(e), False, "\n" + "\n".join(self.app.screen()))
        except Exception as e: self.check(repr(e), False)
        finally: self.app.close(); self.helper.kill(); self.helper.wait(); self.home.cleanup()

    def trip(self):
        a, want = self.app, CHATS[0].marks
        if not a.sees(want[-1]): raise SystemExit("the chat never opened")
        time.sleep(.5); bottom, up, down = footprint_kb(a.pid), Book(), Book()
        jumps = climb(a, up, lambda a: a.keys("PageUp"))
        top = footprint_kb(a.pid)
        self.check("Page Up goes to the first message", up.whole() and "#0000u" in " ".join(chat_of(a.screen())))
        self.check("no page moves what is on the screen", jumps == 0, jumps)
        self.check(f"all {len(want)} marks are there once and in order", up.marks() == want, self.first(up.marks(), want))
        descend(a, down, lambda a: a.wheel(25, False))
        self.check("the wheel goes back through the same rows", down.changed == 0 and down.text() == up.text(), (down.changed, self.first(down.text(), up.text())))
        back = footprint_kb(a.pid)
        with LOCK: print(f"     {self.name}: {len(CHATS[0].messages)} messages, {len(up.rows)} rows, memory at the bottom {bottom} KB, at the top {top} KB, back at the bottom {back} KB")
        # A Mac that is short of memory can take its time to have back what was given up.
        self.check("memory grows by little more than the messages", bottom < 7_500 and top - bottom < 6_000 and back - top < 1_000, (bottom, top, back))

    def first(self, got, want):
        n = next((i for i, (g, w) in enumerate(zip(got, want)) if g != w), min(len(got), len(want)))
        return f"at {n}: {got[max(0, n - 2):n + 4]}, wanted {want[max(0, n - 2):n + 4]}"

    def sizes(self):
        a, lost, moved = self.app, [], []
        for i, to in enumerate(((60, 90), (120, 40), (100, 25), (46, 60), (110, 30), (80, 110))):
            # A different place each time: in code, in a table, in a long text, in a change.
            a.keys(*["PageUp"] * (3 + i * 2)); a.wheel(i % 4, True); s = a.still()
            top = letters(lines_of(s))[:16]
            if i % 3 == 2: a.size(37, 50, drawn=False); a.size(118, 20, drawn=False)
            a.size(*to)
            if not a.shows(lambda now: top in letters(lines_of(now))): lost.append((to, top))
            a.size(COLS, ROWS)
            if not a.shows(lambda now: lines_of(now) == lines_of(s)): moved.append(to)
        self.check("the first line stays on the screen at other sizes", not lost, lost)
        self.check("and is where it was at the size before", not moved, moved)
        a.keys(*["PageDown"] * 90); a.still()
        self.check("the newest line stays there at other sizes", all(below(s := a.size(*to)) == 0 and CHATS[0].marks[-1] in " ".join(s) for to in ((70, 40), (COLS, ROWS))))

    def stream(self):
        a = self.app
        if not self.served: a.type("/models"); a.keys("Enter"); a.sees("Search models"); a.type("long"); time.sleep(.2); a.keys("Enter")
        a.type("explain hash maps"); a.keys("Enter"); a.sees("interrupt"); time.sleep(.6)
        a.keys(*["PageUp"] * 20); before = a.still(part=lines_of); time.sleep(.5); until(lambda: below(a.screen()) > below(before)); after = a.still(part=lines_of)
        self.check("a reply streams in below without moving what is read", lines_of(after) == lines_of(before) and below(after) > below(before) > 0, (below(before), below(after)))
        top = letters(lines_of(before))[:16]
        a.size(64, 50); kept = a.shows(lambda now: top in letters(lines_of(now))); small = a.screen()
        a.size(COLS, ROWS); self.check("nor do new sizes meanwhile", kept and a.shows(lambda now: lines_of(now) == lines_of(before)), f"kept {kept}, looked for {top!r}, there was {letters(lines_of(small))[:60]!r}")
        until(lambda: "interrupt" not in a.screen()[-1], 20)
        now = a.still(); self.check("it is still there when the reply is done", lines_of(now) == lines_of(before), self.first(lines_of(now), lines_of(before)) + f", {below(before)} and {below(now)} rows from the end")
        a.keys(*["PageDown"] * 90); a.still()
        self.check("and the end of the reply is below", below(a.screen()) == 0 and a.sees("Compare keys until one matches" if self.served else "The end of it.", 1))

    def to_top(self):
        a = self.app
        for _ in range(400):
            a.keys(*["PageUp"] * 7)
            if any("Scroll up for earlier" in l for l in a.still(.002)): return
        raise SystemExit("never at the top")

    def switch(self, sid):
        a = self.app; a.type("/sessions"); a.sees("/sessions"); a.keys("Enter"); a.sees("Search"); a.type(sid); time.sleep(.3); a.keys("Enter")

    def pages(self):
        a = self.app
        self.switch("ses_other"); self.check("another session opens", a.sees(CHATS[1].marks[-1])); a.still(.05)
        self.earlier("fail"); self.to_top(); a.keys("PageUp")
        self.check("a page that fails says why", a.sees("The page of earlier messages is broken"))
        self.earlier("wait"); a.keys("PageUp"); time.sleep(.2); before = a.still()
        self.check("trying again takes that away", not any("is broken" in l for l in before))
        a.size(60, 40); self.check("a late page does not hold up a new size", a.shows(lambda now: letters(chat_of(before))[60:80] in letters(chat_of(now))))
        a.size(COLS, ROWS); self.earlier(""); until(lambda: not a.sees("Scroll up for earlier", 0.01)); a.still()
        self.check("and does not move the view when it comes", a.shows(lambda now: lasting(chat_of(now)[8:]) == lasting(chat_of(before)[8:])))
        self.earlier("wait"); self.to_top(); a.keys("PageUp"); time.sleep(.2); self.switch("ses_long")
        self.check("a late page does not hold up another session", a.sees("Compare keys until one matches", 3) or a.sees(CHATS[0].marks[-1], 1))
        self.switch("ses_other"); a.sees(CHATS[1].marks[-1]); before = a.still(.05); self.earlier(""); time.sleep(.4)
        self.check("nor does it land in the same session opened again", a.still() == before)
        book = Book(); climb(a, book, lambda a: a.wheel(25, True))
        self.check("which still has all its messages, going up with the wheel", book.marks() == CHATS[1].marks, self.first(book.marks(), CHATS[1].marks))

    def box(self):
        a = self.app; said = lambda: [json.loads(l) for l in open(f"{self.w}/state/requests.jsonl") if "/reply" in l]
        a.type("ask for permission"); a.keys("Enter"); a.sees("Permission required"); time.sleep(.6)
        def low(rows): a.do(f"resize-window -t o -x {COLS} -y {rows}"); until(lambda: len(a.screen()) == rows); time.sleep(.4); return a.still()
        self.check("a request can be answered in a window of three rows", (s := " ".join(low(3))) and "rm -rf build" in s and "Allow once" in s and "Reject" in s, s)
        s = " ".join(low(1)); a.keys("Enter", "Escape"); time.sleep(.3)
        self.check("one row is too small, says so and takes no answer", "too small" in s and not said(), s)
        low(4); a.keys("Right"); s = " ".join(a.still()); a.keys("Left"); a.keys("Enter")
        self.check("what would always be allowed stands there while that is highlighted", "will always allow" in s and "- rm *" in s and "Always allow   Reject" in s.replace("Always allow  Reject", "Always allow   Reject"), s)
        self.check("and Enter gives the answer that is highlighted", until(said) and said()[0]["body"] == '{"decision":"once"}')


began = time.time()
CHATS = [Chat("ses_long", 1900), Chat("ses_other", 700)]
runs = [threading.Thread(target=lambda served=served: Run(served).go()) for served in (False, True)]
for r in runs: r.start()
for r in runs: r.join()
print(f"passed={len(PASSED)} failed={len(FAILED)} seconds={time.time() - began:.0f}")
sys.exit(bool(FAILED))
PY
