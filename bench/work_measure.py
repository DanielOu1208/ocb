"""Memory and CPU of the whole app for what bench/alone_measure.sh does not time: short turns, a table, keys, waiting, and
with `long` what is left in memory after a lot of work.

usage: python3 -I work_measure.py BINARY [RUNS] [long]

The app runs in a bare terminal that only reads, so nothing but its own work is there, against bench/fake_provider.py and in
a temporary home. CPU is counted in millions of instructions, the system's work for the app among them: they stay the same
within a few percent whatever else the computer does. Memory is the footprint in KB. Needs macOS.
"""
import ctypes, fcntl, json, os, pty, re, shutil, statistics, struct, subprocess, sys, tempfile, termios, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
FIELDS = """user system idle interrupts pageins wired resident footprint started ended child_user child_system child_idle child_interrupts child_pageins
child_elapsed disk_read disk_written q1 q2 q3 q4 q5 q6 q7 billed serviced logical_writes footprint_peak instructions cycles""".split()
class Usage(ctypes.Structure): _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(f, ctypes.c_uint64) for f in FIELDS] + [("room", ctypes.c_uint64 * 24)]
libproc = ctypes.CDLL("/usr/lib/libproc.dylib")

# Idle threads end one after another, the last some ten seconds after they had something to do.
REST = 11

SECTION = re.search(r'SECTION = """(.*?)"""', open(f"{HERE}/fake_server.py").read(), re.S).group(1)
LONG = "".join(SECTION.format(n=i + 1) for i in range(12))
TABLE = "| Name | What it does | Cost |\n|---|---|--:|\n" + "".join(f"| item {i} | does the thing number {i} for `x{i}` | {i * 3} |\n" for i in range(60)) + "\nDone.\n"
SCRIPTS = {"long": [{"text": LONG}] * 50, "table": [{"text": TABLE}] * 5, "short": [{"text": "Short answer."}] * 2000, "waits": [{"text": "Wait for it", "stall": 1}] * 5, "title": [{"text": "Hash maps"}] * 400}


class App:
    def __init__(self, binary, chats=(), args=(), delay=0.004, cols=120):
        self.w = os.path.realpath(tempfile.mkdtemp(prefix="ocb-work.")); self.p = f"{self.w}/p"; data = f"{self.w}/home/.local/share/ocb"
        os.makedirs(f"{data}/sessions"); os.makedirs(self.p); json.dump(SCRIPTS, open(f"{self.w}/script.json", "w"))
        for name, count in chats: open(f"{data}/sessions/{name}.jsonl", "w").write(saved(name, count, self.p))
        self.server = subprocess.Popen([sys.executable, "-I", f"{HERE}/fake_provider.py", "--script", f"{self.w}/script.json", "--delay", str(delay)], stdout=subprocess.PIPE, text=True)
        env = {"TERM": "xterm-256color", "COLORTERM": "truecolor", "HOME": f"{self.w}/home", "PATH": "/usr/bin:/bin", "OCB_TEST_PROVIDER_URL": self.server.stdout.readline().strip() + "/v1"}
        self.pid, self.fd = pty.fork()
        if self.pid == 0: os.chdir(self.p); os.execve(binary, [binary, *args], env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, cols, 0, 0))
        self.last, self.over = time.time(), False
        threading.Thread(target=self.read, daemon=True).start(); time.sleep(1.5)

    def read(self):
        while not self.over:
            try: os.read(self.fd, 1 << 20)
            except OSError: return
            self.last = time.time()

    def use(self):
        u = Usage()
        if libproc.proc_pid_rusage(self.pid, 4, ctypes.byref(u)): raise SystemExit("the app is gone")
        return u

    def kb(self): return self.use().footprint // 1024
    def threads(self): return len([l for l in subprocess.run(["ps", "-M", "-p", str(self.pid)], capture_output=True, text=True).stdout.split("\n")[1:] if l.strip()])
    def key(self, s, wait=.3): os.write(self.fd, s.encode()); time.sleep(wait)
    def many(self, s, n, gap=.03): return self.cost(lambda: [self.key(s, gap) for _ in range(n)] and time.sleep(.2))
    def model(self, name): self.key("/models"); self.key("\r"); self.key(name); self.key("\r")

    def cost(self, work):
        before = self.use().instructions; work(); return round((self.use().instructions - before) / 1e6, 1)

    def still(self, wait=.5):
        time.sleep(wait)
        while time.time() - self.last < wait: time.sleep(.02)

    def ask(self, wait=.5): self.key("hello"); return self.cost(lambda: (self.key("\r", 0), self.still(wait)))

    def close(self):
        # It is read to the end: a program cannot leave a terminal that nobody reads from.
        os.kill(self.pid, 15)
        for _ in range(200):
            if os.waitpid(self.pid, os.WNOHANG)[0]: break
            time.sleep(.03)
        else: os.kill(self.pid, 9); os.waitpid(self.pid, 0)
        self.over = True; os.close(self.fd); self.server.kill(); self.server.wait(); shutil.rmtree(self.w, ignore_errors=True)


def saved(sid, count, directory):
    """A session as the engine keeps it, with its info at the end too, where a real one has it."""
    about, t0 = {"agent": "build", "provider": "test", "model": "short"}, 1798000000000
    info = {"type": "info", "id": sid, "directory": directory, "title": f"Chat {sid}", **about, "created": t0, "updated": t0}; out = [info]
    for n in range(count // 2):
        at = {"created": t0 + n * 1000, "completed": t0 + n * 1000 + 900}
        out.append({"type": "user", "id": f"msg_{n:06d}a", "created": at["created"], "text": f"Prompt number {n} asks for something"})
        call = {"type": "tool", "id": f"call_{n}", "name": "shell", "state": "done", "args": json.dumps({"command": f"sh test.sh {n}"}), "metadata": "", "text": "\n".join(f"ok {i} - test number {i}" for i in range(20))}
        text = SECTION.format(n=n) if n % 5 == 0 else f"Answer number {n} says that a line which is long enough goes on in the next row of a narrow window.\n\n- **first**\n- second\n"
        out.append({"type": "assistant", "id": f"msg_{n:06d}b", **at, "finish": "stop", "error": "", **about, "tokens": {"input": 60, "output": 40, "cache_read": 100}, "pieces": [call, {"type": "text", "text": text}]})
    return "".join(json.dumps(x, ensure_ascii=False, separators=(",", ":")) + "\n" for x in out + [info])


def say(name, **found): print(name, *(f"{k}={v}" for k, v in found.items()), flush=True)


def turns(binary):
    a = App(binary)
    try:
        start = round(a.use().instructions / 1e6, 1); time.sleep(REST); rest, threads = a.kb(), a.threads()
        a.model("short"); first = a.ask(); short = statistics.median(a.ask() for _ in range(5))
        a.model("table"); table = a.ask(); a.model("long"); long = a.ask(); time.sleep(REST); after = a.kb()
        keys = a.many("a", 40); a.key("\x15"); pages = a.many("\x1b[5~", 20); a.many("\x1b[6~", 20)
        a.model("waits"); a.key("hello"); a.key("\r", 1.5); waits = a.cost(lambda: time.sleep(5))
        return dict(home_at_rest_kb=rest, threads=threads, start_mi=start, first_turn_mi=first, short_turn_mi=short, table_mi=table, long_reply_mi=long, after_at_rest_kb=after, keys40_mi=keys, pages20_mi=pages, waiting5s_mi=waits)
    finally: a.close()


def big_session(binary):
    a = App(binary, [("ses_big", 5000)], ["--session", "ses_big"], .0005)
    try:
        time.sleep(1); opened, cost = a.kb(), round(a.use().instructions / 1e6); a.model("short"); turn = [a.ask() for _ in range(3)][-1]; used = a.kb()
        a.key("/new"); a.key("\r"); time.sleep(7); say("5000_messages", open_mi=cost, open_kb=opened, turn_mi=turn, after_turns_kb=used, new_session_kb=a.kb(), peak_kb=a.use().footprint_peak // 1024)
    finally: a.close()


def ten_tabs(binary):
    a = App(binary, [(f"ses_{i}", 120) for i in range(10)], delay=.0005)
    try:
        start = a.kb()
        for i in range(10): a.key("/resume"); a.key("\r"); a.key(f"Chat ses_{i}"); a.key("\r", .6)
        opened = a.kb(); cost = a.many("\x1b[1;3B", 30, .15); time.sleep(6); say("ten_tabs", start_kb=start, open_kb=opened, switches30_mi=cost, at_rest_kb=a.kb(), peak_kb=a.use().footprint_peak // 1024)
    finally: a.close()


def many_turns(binary, count=300):
    a = App(binary, delay=.0005)
    try:
        a.model("short"); start, seen, costs = a.kb(), [], []
        for i in range(count):
            costs.append(a.ask(.12))
            if i % 100 == 99: seen.append(a.kb())
        time.sleep(6); rest = a.kb(); a.key("/new"); a.key("\r"); time.sleep(6)
        say(f"{count}_turns", start_kb=start, each_100_kb=",".join(map(str, seen)), turn_mi_first=round(statistics.median(costs[1:20]), 1), turn_mi_last=round(statistics.median(costs[-20:]), 1), at_rest_kb=rest, new_session_kb=a.kb(), peak_kb=a.use().footprint_peak // 1024)
    finally: a.close()


def changed_files(a):
    """Six files of 400 lines in the project, committed and then changed in every seventh line."""
    def write(change): [open(f"{a.p}/f{i}.ts", "w").write("".join(f"const a{j} = {j * 2 if change and j % 7 == 0 else j} // some code\n" for j in range(400))) for i in range(6)]
    write(False); env = {"HOME": f"{a.w}/home", "PATH": "/usr/bin:/bin"}
    for words in (["init", "-q"], ["add", "-A"], ["-c", "user.name=ocb", "-c", "user.email=ocb@localhost", "commit", "-q", "-m", "x"]): subprocess.run(["git", *words], cwd=a.p, env=env, check=True)
    write(True)


def diff_viewer(binary, count=50):
    a = App(binary, [("ses_diff", 100)], ["--session", "ses_diff"], cols=160)
    try:
        changed_files(a); time.sleep(1); start = a.kb(); seen = []
        def go():
            for i in range(count):
                a.key("/diff", .1); a.key("\r", .5)
                if i == 0: seen.append(a.kb())
                a.key("q", .15)
        cost = a.cost(go); time.sleep(6); say(f"diff_viewer_{count}_times", start_kb=start, open_kb=seen[0], once_mi=round(cost / count, 1), at_rest_kb=a.kb(), peak_kb=a.use().footprint_peak // 1024)
    finally: a.close()


if __name__ == "__main__":
    binary = os.path.abspath(sys.argv[1]); runs = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    all_runs = [turns(binary) for _ in range(runs)]
    say(f"median_of_{runs}", **{k: round(statistics.median(r[k] for r in all_runs), 1) for k in all_runs[0]})
    if "long" in sys.argv[3:]:
        for part in (big_session, ten_tabs, many_turns, diff_viewer): part(binary)
