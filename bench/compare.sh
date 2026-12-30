#!/bin/bash
# usage: compare.sh OCB_BINARY OPENCODE_BINARY [RUNS] [--sessions N] [--json FILE]
# Measures ocb beside the original OpenCode, each as it is out of the box: a copy of the program, a
# new home (bench/clean.sh), the same project, terminal, prompt and streamed reply. They take turns.
# A run takes about two minutes. --sessions adds N long work sessions of 118 tool calls for each app
# (bench/work_session.py), about eight minutes for both. Needs macOS, tmux 3.2 or newer and git. Run it alone on a quiet Mac.
exec python3 -I - "$(cd "$(dirname "$0")" && pwd)" "$@" <<'PY'
import argparse, base64, ctypes, hashlib, json, os, re, select, shlex, shutil, signal, statistics, subprocess, sys, tempfile, time, urllib.request

ap = argparse.ArgumentParser(prog="compare.sh")
ap.add_argument("here"); ap.add_argument("ocb"); ap.add_argument("opencode"); ap.add_argument("runs", nargs="?", type=int, default=5)
ap.add_argument("--json", default=""); ap.add_argument("--sessions", type=int, default=0)
A = ap.parse_args(sys.argv[1:])
PARTS, TURNS, LATER, IDLE, ROUNDS = 12, 100, 3, 10, 4
sys.path.insert(0, A.here); sys.dont_write_bytecode = True
import work_session
PROMPT = "explain hash maps"
PART = """## Part {n}: how a hash map finds things w{n}a

A **hash map** turns a key into a *number*, then uses `hash(key) % size` to pick a bucket. That is why lookups stay fast even when the map holds millions of entries — 漢字 and émoji included w{n}b

- Buckets hold the entries that landed together w{n}c
- A `load factor` near 0.75 triggers a resize w{n}d
- Collisions are resolved by [chaining](https://example.com/chaining) or probing w{n}e

| Operation | Average | Worst |
|---|---|---|
| get w{n}f | O(1) | O(n) |
| `set` w{n}g | O(1) | O(n) |

```ts
class HashMap<V> {{ // w{n}h
  private buckets: [string, V][][] = Array.from({{ length: 16 }}, () => []) // w{n}i
  get(key: string): V | undefined {{
    // walk the bucket until the key matches w{n}j
    return this.buckets[hash(key) % 16].find(([k]) => k === key)?.[1] // w{n}k
  }}
}}
```

1. Hash the key w{n}l
2. Find the bucket w{n}m
3. Compare keys until one matches w{n}n

"""
END = "The end of the reply."
REPLY = "".join(PART.format(n=n + 1) for n in range(PARTS)) + END
WORDS = set(re.findall(r"w\d+[a-n]", REPLY))
def last_of(turn): return f"This was answer {turn}."
SCRIPT = {"long": [{"text": REPLY}] * (2 * A.runs), "turns": [{"text": PART.format(n=n + 1) + last_of(n + 1)} for n in range(TURNS)] * 2,
          "title": [{"text": "Hash maps"}] * (2 * A.runs + 2 * TURNS)}

# --- what the system knows about processes ---

libproc, libc = ctypes.CDLL("/usr/lib/libproc.dylib"), ctypes.CDLL(None)
FIELDS = """user system idle interrupts pageins wired resident footprint started ended child_user child_system child_idle child_interrupts child_pageins
child_elapsed disk_read disk_written q1 q2 q3 q4 q5 q6 q7 billed serviced logical_writes footprint_peak instructions cycles billed_energy serviced_energy footprint_since runnable""".split()
class Usage(ctypes.Structure): _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(f, ctypes.c_uint64) for f in FIELDS] + [("room", ctypes.c_uint64 * 20)]
class Short(ctypes.Structure): _fields_ = [("pid", ctypes.c_uint32), ("parent", ctypes.c_uint32), ("group", ctypes.c_uint32), ("status", ctypes.c_uint32), ("name", ctypes.c_char * 16), ("room", ctypes.c_uint32 * 16)]
class Base(ctypes.Structure): _fields_ = [("n", ctypes.c_uint32), ("d", ctypes.c_uint32)]
base = Base(); libc.mach_timebase_info(ctypes.byref(base))
def ms(ticks): return ticks * base.n / base.d / 1e6
def usage(pid):
    u = Usage(); return u if libproc.proc_pid_rusage(pid, 4, ctypes.byref(u)) == 0 else None
def path_of(pid):
    b = ctypes.create_string_buffer(4096); return b.value.decode(errors="replace") if libproc.proc_pidpath(pid, b, 4096) > 0 else ""
def short(pid):
    """None for a process that has ended, also while its parent has yet to take note, when usage() still tells."""
    s = Short(); return s if libproc.proc_pidinfo(pid, 13, ctypes.c_uint64(0), ctypes.byref(s), 64) == 64 else None

class Family:
    """The processes of the app being measured: its screen, its server and whatever they start. They
    are known by a parent in the family, or by a program that lies in this run's own directory."""
    def __init__(self): self.kin, self.strangers = {}, set()
    def add(self, pid, role):
        u, s = usage(pid), short(pid)
        if u and s: self.kin[pid] = {"role": role, "started": u.started, "last": u, "parent": s.parent, "name": s.name.decode()}
        self.strangers.clear()
    def look(self):
        ids = (ctypes.c_int * 8192)(); n = libproc.proc_listallpids(ids, ctypes.sizeof(ids)); found = True
        while found:
            found = False
            for pid in ids[:n]:
                if pid in self.kin or pid in self.strangers: continue
                s = short(pid)
                if s and ((s.parent in self.kin and not self.kin[s.parent].get("gone")) or path_of(pid).startswith(ROOT + "/bin/")):
                    self.kin[pid] = {"role": "helpers", "started": 0, "last": Usage(), "parent": s.parent, "name": s.name.decode()}; found = True
                else: self.strangers.add(pid)
        for pid, k in self.kin.items():
            u = usage(pid)
            if u and k["started"] in (0, u.started):
                k["started"], k["last"], k["gone"] = u.started, u, False
                k["name"] = os.path.basename(path_of(pid)) or k["name"]
            else: k["gone"] = True
        self.strangers.intersection_update(ids[:n])
    def alive(self): return {pid: k for pid, k in self.kin.items() if not k.get("gone")}
    def others(self): return {pid: k["name"] for pid, k in self.alive().items() if pid != os.getpid() and short(pid)}
    def cpu(self):
        """CPU time in ms so far. A child that has ended is counted by the parent that waited for it."""
        self.look(); out = dict.fromkeys(ROLES, 0.0)
        for pid, k in self.kin.items():
            u = k["last"]
            if not k.get("gone"): out[k["role"]] += ms(u.user + u.system); out["helpers"] += ms(u.child_user + u.child_system)
            elif k["parent"] not in self.kin: out["helpers"] += ms(u.user + u.system + u.child_user + u.child_system)
        return out
    def memory(self):
        """What `footprint` says of each process now, in KB."""
        self.look(); pids = [pid for pid in self.alive() if short(pid)]
        said = subprocess.run(["footprint", "-f", "bytes", "--noCategories", *(x for p in pids for x in ("-p", str(p)))], capture_output=True, text=True).stdout
        out = dict.fromkeys(ROLES, 0)
        for pid, size in re.findall(r"\[(\d+)\]: .*Footprint: (\d+) B", said): out[self.kin[int(pid)]["role"]] += int(size) / 1024
        assert all(f"[{p}]" in said for p in pids if short(p)), "footprint did not tell of every process:\n" + said
        return out
    def forget_peaks(self):
        self.look(); self.most = self.most_helpers = 0
        for pid in self.alive(): libproc.proc_reset_footprint_interval(pid)
    def watch(self):
        """One look at the memory of all, for the highest sums."""
        self.look(); now = [(k["role"], k["last"].footprint / 1024) for k in self.alive().values()]
        self.most = max(self.most, sum(kb for _, kb in now)); self.most_helpers = max(self.most_helpers, sum(kb for role, kb in now if role == "helpers"))
    def peaks(self):
        """The highest that the screen and the server were, by the kernel's own count, and that all helpers were together."""
        self.look(); out = dict.fromkeys(ROLES, 0)
        for k in self.alive().values(): out[k["role"]] = k["last"].footprint_since / 1024
        return {**out, "helpers": self.most_helpers}
    def stop(self):
        """Ends them all, by the IDs seen here and only while they are still the same processes."""
        for sig, wait in ((signal.SIGTERM, 3), (signal.SIGKILL, 3)):
            until = time.time() + wait; self.strangers.clear(); self.look()
            for pid in self.alive():
                if pid == os.getpid(): continue
                try: os.kill(pid, sig)
                except ProcessLookupError: pass
            while self.others() and time.time() < until: time.sleep(.05); self.look()
        left = self.others(); self.kin.clear()
        if left: print("COULD NOT STOP", left, file=sys.stderr)
ROLES = ("screen", "server", "helpers")

class Terminal:
    """A tmux server of our own, driven through its control mode: no polling, and no process per key."""
    def __init__(self):
        env = {"PATH": "/usr/bin:/bin", "HOME": ROOT, "TERM": "xterm-256color"}
        self.p = subprocess.Popen([TMUX, "-u", "-S", ROOT + "/tmux", "-f", "/dev/null", "-C", "new-session", "-s", "o", "-x", "120", "-y", "40", "cat"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True, env=env)
        self.rest, self.block, self.answers, self.sent, self.done, self.pane, self.out = b"", None, {}, 0, -1, "", b""
        while self.done < 0: self.pump(5)
        self.ask("set -g window-size manual"); self.ask("set -g default-size 120x40"); self.server = int(self.ask("display-message -p '#{pid}'"))
    def pump(self, wait=0.0):
        if not select.select([self.p.stdout], [], [], wait)[0]: return
        data = os.read(self.p.stdout.fileno(), 1 << 16)
        if not data: raise SystemExit("tmux has ended")
        *lines, self.rest = (self.rest + data).split(b"\n")
        for line in lines:
            if self.block is not None:
                if line.startswith((b"%end ", b"%error ")):
                    self.done += 1; self.answers[self.done] = b"\n".join(self.block).decode(errors="replace"); self.block = None; self.answers.pop(self.done - 200, None)
                else: self.block.append(line)
            elif line.startswith(b"%begin "): self.block = []
            elif line.startswith(b"%output ") and line.split(b" ", 2)[1].decode() == self.pane:
                self.out = (self.out + re.sub(rb"\\([0-7]{3})", lambda m: bytes([int(m[1], 8)]), line.split(b" ", 2)[2]))[-1 << 16:]
    def tell(self, command): self.p.stdin.write(command.encode() + b"\n"); self.p.stdin.flush(); self.sent += 1; return self.sent
    def ask(self, command):
        n = self.tell(command)
        while self.done < n: self.pump(1)
        return self.answers[n]
    def keys(self, *names): self.ask(f"send-keys -t {self.pane} " + " ".join(names))
    def type(self, text): self.ask(f"send-keys -t {self.pane} -l {shlex.quote(text)}")
    def screen(self): return self.ask(f"capture-pane -p -t {self.pane}")
    def until(self, what, seconds, each=None, name=""):
        """Waits for text on the screen, or for a condition on it."""
        end = time.time() + seconds; fits = what if callable(what) else lambda s: what in s
        while time.time() < end:
            if fits(self.screen()): return
            for _ in range(8):
                self.pump(.025)
                if each: each()
        raise SystemExit(f"{self.app}: did not see {name or what!r} within {seconds} s. The screen:\n{self.screen()}")

# --- the two apps ---

def clean(home, program, *args): return [A.here + "/clean.sh", home, URLS["fast" if "seeded" in home else "work" if "/work-" in home else "slow"], f"{ROOT}/bin/{program}", *args]
def run_clean(home, program, *args):
    p = subprocess.run(clean(home, program, *args), cwd=ROOT + "/p", env=ENV, capture_output=True, text=True, stdin=subprocess.DEVNULL, start_new_session=True)
    if p.returncode: raise SystemExit(f"{program} {' '.join(args)} failed: {p.stdout}{p.stderr}")
    return p
def registration(home):
    try: return json.load(open(home + "/.local/state/opencode/service.json"))
    except (OSError, ValueError): return None

def in_time(began):
    if time.perf_counter() - began > 60: raise SystemExit(f"{TERM.app} did not start within 60 s. The screen:\n{TERM.screen()}")
def launch(app, home, *args, project="p"):
    """Starts it in the terminal. Returns when it is sure to be the program itself that runs."""
    with open(ROOT + "/go", "w") as f: f.write(f"stty -echo\nexport MODELS='{ENV['MODELS']}' MARK=@go@\nexec {shlex.join(clean(home, app, *args))}\n")
    TERM.app, TERM.out = app, b""
    TERM.pane, pid = TERM.ask(f"new-window -P -F '#{{pane_id}} #{{pane_pid}}' -c {ROOT}/{project} 'exec /bin/bash {ROOT}/go'").split()
    began = time.perf_counter()
    while b"@go@" not in TERM.out: TERM.pump(.5); in_time(began)
    began = time.perf_counter(); FAMILY.add(int(pid), "screen"); return int(pid), began

def first_key(began):
    """Types ß until it shows. A start is over when the prompt takes typing, not when it is drawn."""
    typed = 0
    while b"\x1b[?1049h" not in TERM.out: TERM.pump(.02); in_time(began)
    while "ß".encode() not in TERM.out:
        TERM.tell(f"send-keys -t {TERM.pane} -l ß"); typed += 1; until = time.perf_counter() + .005
        while (left := until - time.perf_counter()) > 0 and "ß".encode() not in TERM.out: TERM.pump(left)
        in_time(began)
    took = (time.perf_counter() - began) * 1000
    TERM.until("ß", 2); TERM.keys("-N", str(typed), "BSpace"); TERM.until(lambda s: "ß" not in s, 5, name="an empty prompt"); return took
def know_server(home):
    """Takes in the server that this home's program started, and nobody else's."""
    if (r := registration(home)) and path_of(r["pid"]) == ROOT + "/bin/opencode": FAMILY.add(r["pid"], "server")
    elif TERM.app == "opencode": raise SystemExit("the original's server was not found")

def settle():
    """Waits until all of it has used less than 2 % of a CPU for two seconds, for 30 at most."""
    calm, before = 0, sum(FAMILY.cpu().values())
    for _ in range(30):
        time.sleep(1); now = sum(FAMILY.cpu().values()); calm = calm + 1 if now - before < 20 else 0; before = now
        if calm == 2: return
    print(f"{TERM.app} did not come to rest within 30 s", file=sys.stderr)

def leave(pid):
    TERM.keys("C-c"); until = time.time() + 5
    while time.time() < until and usage(pid): TERM.pump(.02)
    if usage(pid): print(f"{TERM.app}: Ctrl-C did not end it", file=sys.stderr); os.kill(pid, signal.SIGKILL)
def stop_server(app, home):
    if app == "opencode": run_clean(home, app, "service", "stop")
    FAMILY.stop()

def read_back():
    """Which of the reply's words can be read on the screen, from its end up to the prompt."""
    seen = set()
    for _ in range(80):
        shown = TERM.screen(); seen |= WORDS & set(re.findall(r"w\d+[a-n]", shown))
        if seen == WORDS: break
        TERM.keys("PageUp"); time.sleep(.05); TERM.pump()
    return seen

def on_disk(path, skip=()):
    total = 0
    for at, dirs, files in os.walk(path):
        dirs[:] = [d for d in dirs if os.path.join(at, d) not in skip]
        total += sum(os.lstat(os.path.join(at, f)).st_blocks * 512 for f in files)
    return total / 1024

def by_role(name, values, row, total=None):
    for r in ROLES: row[f"{name}.{r}"] = values[r]
    row[f"{name}.all"] = sum(values.values()) if total is None else total

def rest(name, row):
    """The CPU of an app at rest, and its memory at the end of that, when OpenCode has given back what it can."""
    settle(); cpu = FAMILY.cpu(); time.sleep(IDLE); after = FAMILY.cpu()
    by_role(name + "_idle_cpu_ms", {r: after[r] - cpu[r] for r in ROLES}, row); by_role(name + "_kb", FAMILY.memory(), row)

def measure(app, n):
    home, row = f"{ROOT}/{app}-{n}", {"app": app, "run": n, "load": round(os.getloadavg()[0], 2), "program_kb": os.path.getsize(f"{ROOT}/bin/{app}") / 1024}
    subprocess.run([A.here + "/clean.sh", home, URLS["slow"], "/usr/bin/true"], env=ENV, check=True)
    before = on_disk(home)
    # The very first start, the home screen, then one long reply.
    pid, began = launch(app, home); row["start_ms.first"] = first_key(began); know_server(home)
    rest("home", row)
    TERM.type(PROMPT); time.sleep(.3); FAMILY.forget_peaks(); cpu = FAMILY.cpu(); began = time.perf_counter(); TERM.keys("Enter")
    TERM.until(lambda s: END in s and "interrupt" not in s, 120, FAMILY.watch, "the end of the reply"); row["reply_s"] = time.perf_counter() - began
    settle(); after = FAMILY.cpu(); by_role("reply_cpu_ms", {r: after[r] - cpu[r] for r in ROLES}, row)
    by_role("peak_kb", FAMILY.peaks(), row, FAMILY.most); rest("after", row)
    row["helpers"] = sorted({k["name"] for k in FAMILY.kin.values() if k["role"] == "helpers"})
    seen = read_back(); row["words"] = f"{len(seen)} of {len(WORDS)}"
    if seen != WORDS: raise SystemExit(f"{app}: the reply is not whole on the screen, missing {sorted(WORDS - seen)[:20]}")
    leave(pid)
    row["written_kb.home"] = on_disk(home, [home + "/tmp"]) - before; row["written_kb.temporary"] = on_disk(home + "/tmp")
    # Later starts in the same home, with the server still there and without it.
    warm, cold = [], []
    for _ in range(LATER):
        pid, began = launch(app, home); warm.append(first_key(began)); know_server(home); leave(pid)
    for _ in range(LATER):
        stop_server(app, home); pid, began = launch(app, home); cold.append(first_key(began)); know_server(home); leave(pid)
    row["start_ms.server_running"], row["start_ms.server_stopped"] = statistics.median(warm), statistics.median(cold)
    stop_server(app, home); shutil.rmtree(home)
    # A long chat, opened by a program that has just started.
    home = f"{ROOT}/{app}-seeded"
    pid, _ = launch(app, home, "--session", CHATS[app]); TERM.until(last_of(TURNS), 60); know_server(home)
    rest("chat", row); leave(pid); stop_server(app, home)
    return row

def asked():
    with OPENER.open(URLS["work"] + "/calls", timeout=30) as reply: return json.load(reply)
def work(app, n):
    """One long session as a person has them: search, read, edit, run commands, subagents, a new file, long answers."""
    home, project, row = f"{ROOT}/work-{app}-{n}", f"project-{app}-{n}", {"app": app, "run": n, "load": round(os.getloadavg()[0], 2)}
    steps, prompts = work_session.session(ROUNDS); work_session.project(f"{ROOT}/{project}")
    with open(ROOT + "/work.json", "w") as f: json.dump({"main": steps, "title": [{"text": "Step functions"}] * 999}, f)
    URLS["work"] = provider(.002, "work.json")
    subprocess.run([A.here + "/clean.sh", home, URLS["work"], "/usr/bin/true"], env={**ENV, "MODELS": "main", "CONTEXT": "4000000"}, check=True)
    pid, began = launch(app, home, project=project); first_key(began); know_server(home); settle(); time.sleep(IDLE)
    cpu, most, took = FAMILY.cpu(), 0, 0
    for i, (prompt, _) in enumerate(prompts):
        FAMILY.forget_peaks(); began = time.perf_counter(); TERM.type(prompt); time.sleep(.2); TERM.keys("Enter")
        TERM.until(lambda s: f"End of turn {i + 1}." in s, 400, FAMILY.watch, f"the end of turn {i + 1}")
        # Until nothing has been asked for 1.5 s and the app says that it is done.
        count, since = len(asked()), time.perf_counter()
        while time.perf_counter() - since < 1.5:
            for _ in range(8): TERM.pump(.025); FAMILY.watch()
            if (now := len(asked())) != count or "interrupt" in TERM.screen(): count, since = now, time.perf_counter()
            if since - began > 400: raise SystemExit(f"{app}: turn {i + 1} does not end. The screen:\n{TERM.screen()}")
        took += time.perf_counter() - began; most = max(most, FAMILY.most)
    settle(); time.sleep(IDLE); by_role("work_kb", FAMILY.memory(), row); after = FAMILY.cpu()
    by_role("work_cpu_ms", {r: after[r] - cpu[r] for r in ROLES}, row); row["work_peak_kb"], row["work_s"], row["calls"] = most, took, sum(asked())
    if row["calls"] != sum(n for _, n in prompts) + sum(len(s.get("calls", [])) for tag, all in steps.items() if tag.startswith("job") for s in all): raise SystemExit(f"{app}: the session had {row['calls']} calls")
    leave(pid); stop_server(app, home); shutil.rmtree(home); shutil.rmtree(f"{ROOT}/{project}"); return row

def seed(app):
    """A chat of 200 messages, made by the app's own engine: 100 prompts and their replies."""
    home, prompt = f"{ROOT}/{app}-seeded", "Prompt {}: tell me more about hash maps, please."
    subprocess.run([A.here + "/clean.sh", home, URLS["fast"], "/usr/bin/true"], env=ENV, check=True)
    if app == "ocb":
        told = run_clean(home, app, "run", "--format", "json", "--model", "test/turns", prompt.format(1)).stdout; chat = json.loads(told.splitlines()[0])["sessionID"]
        for n in range(2, TURNS + 1): run_clean(home, app, "run", "--session", chat, prompt.format(n))
    else:
        run_clean(home, app, "service", "start"); r = registration(home)
        if path_of(r["pid"]) != ROOT + "/bin/opencode": raise SystemExit("the original's server was not found")
        def post(path, body):
            q = urllib.request.Request(r["url"] + path, json.dumps(body).encode(), {"content-type": "application/json", "authorization": "Basic " + base64.b64encode(f"opencode:{r['password']}".encode()).decode()})
            with OPENER.open(q, timeout=60) as reply: text = reply.read(); return json.loads(text) if text else None
        chat = post("/api/session", {"location": {"directory": ROOT + "/p"}, "model": {"id": "turns", "providerID": "test"}})["data"]["id"]
        for n in range(1, TURNS + 1): post(f"/api/session/{chat}/prompt", {"text": prompt.format(n)}); post(f"/api/experimental/session/{chat}/wait", {})
        run_clean(home, app, "service", "stop")
    # What the app sent with the last prompt shows that its chat holds all the others.
    with OPENER.open(URLS["fast"] + "/requests") as reply: bodies = [q["body"] for q in json.load(reply) if q["body"] and q["body"].get("tools")]
    sent = [m["role"] for m in bodies[-1]["messages"] if m["role"] in ("user", "assistant")]
    if len(bodies) % TURNS or len(sent) < 2 * TURNS - 1: raise SystemExit(f"{app}: the long chat has {len(sent) + 1} messages after {len(bodies)} requests")
    return chat

# --- the whole of it ---

def said(*command): return subprocess.run(command, capture_output=True, text=True).stdout.strip()
def digest(path):
    with open(path, "rb") as f: return hashlib.file_digest(f, "sha256").hexdigest()
def provider(delay, script="script.json"):
    p = subprocess.Popen(["python3", "-I", A.here + "/fake_provider.py", "--script", f"{ROOT}/{script}", "--delay", str(delay), "--watch-stdin"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, start_new_session=True)
    PROVIDERS.append(p)  # it ends when its input closes
    return p.stdout.readline().strip()

LABELS = {"start_ms.first": "first start in a new home, ms", "start_ms.server_running": "later start, server running, ms", "start_ms.server_stopped": "later start, server not running, ms",
          "home_kb": "memory, home screen, MB", "peak_kb": "memory, peak while streaming, MB", "after_kb": "memory, after the reply, MB", "chat_kb": f"memory, chat of {2 * TURNS} messages opened, MB",
          "reply_cpu_ms": "CPU for the streamed reply, ms", "reply_s": "  which took, s", "home_idle_cpu_ms": f"CPU over {IDLE} idle seconds, home, ms", "after_idle_cpu_ms": f"CPU over {IDLE} idle seconds, after reply, ms",
          "chat_idle_cpu_ms": f"CPU over {IDLE} idle seconds, long chat, ms", "program_kb": "the program on disk, MB", "written_kb.home": "written to its home, MB", "written_kb.temporary": "written to temporary files, MB"}
WORK_LABELS = {"work_kb": "memory at rest after it, MB", "work_peak_kb": "memory at the busiest moment, MB", "work_cpu_ms": "CPU for all of it, ms", "work_s": "  which took, s"}
NOTES = f"""Notes
- A start is over when a typed character shows. For OpenCode the later start with the server running is the usual one: its server stays after the window closes. ocb has no server, so its two later starts are the same thing.
- Memory is phys_footprint, without the terminal's own (tmux). In ocb the engine runs in the screen's process. A peak in the first line is the highest sum at one moment, and below it the highest of each, so those may add up to more.
- The long chat is opened and not scrolled. ocb loads all of it at once, and OpenCode the newest messages first.
- CPU of the helpers includes those that have ended, such as curl for ocb. The reply counts until the app is at rest, so OpenCode's title, snapshot and database work is in it, as is ocb's title.
- OpenCode keeps its defaults: title, snapshots, file watcher, built-in plugins. Off are only updates, the download of the model list (it uses its built-in one) and its free online models. ocb downloads a model list once a day, and that is not in the numbers either: the made-up provider has its own.
- Both programs were copied and run once before, so that no run pays for macOS checking the program itself. The first start is in a new home with an empty temporary directory. There OpenCode also unpacks 16.5 MB of libraries, which macOS then checks: more than half of that number. It happens again only when the system has cleared that directory.
- All is for one window. A second window of OpenCode shares its server, and a second ocb is a whole app again."""

def table(rows, labels):
    def cell(app, key):
        v = [r[key] / (1024 if "_kb" in key else 1) for r in rows if r["app"] == app]; show = "{:,.0f}" if min(v) >= 100 else "{:,.1f}" if min(v) >= 1 or not any(v) else "{:,.2f}"
        return f"{show.format(statistics.median(v))}  ({show.format(min(v))} – {show.format(max(v))})"
    out = [f"{'median (lowest – highest)':46}{'ocb':>24}{'OpenCode':>28}"]
    for name, label in labels.items():
        out += [f"{text:46}{cell('ocb', key):>24}{cell('opencode', key):>28}" for text, key in ((label, name), (label, name + ".all"), *((f"    {r}", f"{name}.{r}") for r in ROLES))
                if key in rows[0] and (not text.startswith("    ") or any(r[key] for r in rows))]
    return "\n".join(out)

def main():
    global URLS, ENV, TERM, FAMILY, CHATS, OPENER
    os.makedirs(ROOT + "/bin"); os.makedirs(ROOT + "/p/src")
    for name, source in (("ocb", A.ocb), ("opencode", A.opencode)): subprocess.run(["cp", "-c", source, f"{ROOT}/bin/{name}"], check=True)
    original = digest(A.opencode)
    for n in range(200): open(f"{ROOT}/p/src/file{n}.ts", "w").write(f"export const value{n} = {n}\n" * 20)
    git = ["env", "-i", "PATH=/usr/bin:/bin", "HOME=" + ROOT, "git", "-C", ROOT + "/p", "-c", "user.name=bench", "-c", "user.email=bench@localhost"]
    for args in (["init", "-q"], ["add", "."], ["commit", "-qm", "start"]): subprocess.run(git + args, check=True)
    json.dump(SCRIPT, open(ROOT + "/script.json", "w"))
    OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    URLS = {"slow": provider(.004), "fast": provider(0)}; ENV = {"PATH": "/usr/bin:/bin:" + os.path.dirname(shutil.which("python3")), "MODELS": "long turns"}
    FAMILY = Family(); TERM = Terminal()
    about = {"date": time.strftime("%Y-%m-%d %H:%M"), "mac": f"{said('sysctl', '-n', 'hw.model')}, {said('sysctl', '-n', 'machdep.cpu.brand_string')}, {int(said('sysctl', '-n', 'hw.memsize')) >> 30} GB",
             "macos": f"{said('sw_vers', '-productVersion')} ({said('sw_vers', '-buildVersion')})", "load_before": [round(x, 2) for x in os.getloadavg()], "terminal": "tmux, 120x40",
             "reply": f"{len(REPLY)} characters in {len(REPLY) // 5 + 1} pieces, 4 ms apart", "sha256": {"ocb": digest(A.ocb), "opencode": original}}
    for app in ("ocb", "opencode"): about[app] = run_clean(f"{ROOT}/{app}-version", app, "--version").stdout.strip()
    print("\n".join(f"{k}: {v}" for k, v in about.items()), flush=True)
    CHATS = {app: seed(app) for app in ("ocb", "opencode")}; rows = []
    for n in range(1, A.runs + 1):
        for app in ("ocb", "opencode") if n % 2 else ("opencode", "ocb"):
            rows.append(row := measure(app, n))
            print(f"{app} run {n}:", " ".join(f"{k}={v:.0f}" if isinstance(v, float) else f"{k}={v}".replace(" ", "") for k, v in row.items() if k not in ("app", "run")), flush=True)
    sessions = []
    for n in range(1, A.sessions + 1):
        for app in ("ocb", "opencode") if n % 2 else ("opencode", "ocb"):
            sessions.append(row := work(app, n)); print(f"{app} work session {n}:", " ".join(f"{k}={v:.0f}" for k, v in row.items() if k not in ("app", "run")), flush=True)
    rows.sort(key=lambda r: (r["app"], r["run"])); sessions.sort(key=lambda r: (r["app"], r["run"])); about["load_after"] = [round(x, 2) for x in os.getloadavg()]
    if digest(A.opencode) != original: raise SystemExit(A.opencode + " has changed meanwhile")
    print(f"\n{table(rows, LABELS)}")
    if sessions: print(f"\nA work session of {sessions[0]['calls']} tool calls\n{table(sessions, WORK_LABELS)}")
    print(f"\n{NOTES}")
    if A.json:
        def middle(rows): return {app: {k: dict(zip(("median", "lowest", "highest"), (f([r[k] for r in rows if r["app"] == app]) for f in (statistics.median, min, max)))) for k in rows[0] if isinstance(rows[0][k], (int, float)) and k != "run"} for app in ("ocb", "opencode")}
        with open(A.json, "w") as f: json.dump({"about": about, "medians": middle(rows), "runs": rows, "session_medians": middle(sessions) if sessions else {}, "sessions": sessions, "notes": NOTES.splitlines()[1:]}, f, indent=1, ensure_ascii=False)

TMUX = shutil.which("tmux") or sys.exit("tmux is needed")
TERM = None; PROVIDERS = []
ROOT = os.path.realpath(tempfile.mkdtemp(prefix="ocb-compare."))
def interrupted(n, _): raise SystemExit(128 + n)
SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
for s in SIGNALS: signal.signal(s, interrupted)
try: main()
finally:
    # Nothing may cut this short, or it would leave a server behind.
    for s in SIGNALS: signal.signal(s, signal.SIG_IGN)
    # All that descends from this script or from its tmux, and all that runs from its directory. It may
    # have been interrupted right after a start, before it knew of the new process.
    everything = Family(); everything.add(os.getpid(), "helpers")
    if TERM: everything.add(TERM.server, "helpers")
    everything.stop(); subprocess.run([TMUX, "-S", ROOT + "/tmux", "kill-server"], stderr=subprocess.DEVNULL)
    shutil.rmtree(ROOT, ignore_errors=True)
    if os.path.exists(ROOT): print("could not remove " + ROOT, file=sys.stderr)
PY
