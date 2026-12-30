#!/bin/bash
# usage: memory_test.sh BINARY   What the whole app keeps to itself: few threads at rest, memory that comes back after a
# long session and after the diff viewer, next to no CPU while idle, and nothing of how it starts for the commands it
# runs. In a bare terminal, in temporary homes, against bench/fake_provider.py. Needs macOS.
exec python3 -I - "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")" "$(cd "$(dirname "$0")" && pwd)" <<'PY'
import os, subprocess, sys, time
sys.path.insert(0, sys.argv[2])
import work_measure as work
from work_measure import App
BINARY, counts = sys.argv[1], [0, 0]

def check(name, good, *more):
    counts[0 if good else 1] += 1; print(("ok   " if good else "FAIL ") + name, *([] if good else more), flush=True)

def until(test, seconds=10):
    end = time.time() + seconds
    while time.time() < end:
        if test(): return True
        time.sleep(.1)
    return False

# --- At rest ---
a = App(BINARY, [("ses_big", 3000)], delay=.0005)
try:
    check("idle threads end", until(lambda: a.threads() <= 4, 20), a.threads(), "threads")
    home = a.kb(); check("the home screen takes less than 2.8 MB", home < 2800, home, "KB")
    idle = a.cost(lambda: time.sleep(3)); check("and next to no CPU", idle < 1, idle, "million instructions in 3 s")
    a.model("short"); a.ask(); check("a turn needs few threads, and they end too", until(lambda: a.threads() <= 4, 20), a.threads(), "threads")
    turn = a.kb(); a.key("/resume"); a.key("\r"); a.key("Chat ses_big"); a.key("\r", 1); a.ask(); a.many("\x1b[5~", 20)
    a.key("/new"); a.key("\r"); time.sleep(6); left = a.kb()
    check("a session of 3,000 messages is gone from memory once it is closed", left < turn + 900, turn, "KB before,", left, "after")
    # Its commands get the person's variables, and none that this program made for itself.
    a.key("!"); a.key(f"env > {a.w}/env.txt"); a.key("\r"); until(lambda: os.path.exists(f"{a.w}/env.txt") and os.path.getsize(f"{a.w}/env.txt")); time.sleep(.2)
    seen = open(f"{a.w}/env.txt").read()
    check("commands see nothing of how it starts", "PATH=" in seen and not any(x in seen for x in ("Malloc", "BLOOD_THREADS", "OCB_STARTED")), seen)
finally: a.close()

# --- What the person has set stays ---
real = os.execve
os.execve = lambda b, args, env: real(b, args, {**env, "BLOOD_THREADS": "5", "MallocLargeCache": "7"})
a = App(BINARY)
os.execve = real
try:
    a.model("short"); a.key("!"); a.key(f"env > {a.w}/env.txt"); a.key("\r"); until(lambda: os.path.exists(f"{a.w}/env.txt") and os.path.getsize(f"{a.w}/env.txt")); time.sleep(.2)
    seen = open(f"{a.w}/env.txt").read()
    check("but what somebody has set themselves", "BLOOD_THREADS=5" in seen and "MallocLargeCache=7" in seen and "MallocSpaceEfficient" not in seen, seen)
finally: a.close()

# --- The diff viewer ---
a = App(BINARY, [("ses_diff", 100)], ["--session", "ses_diff"], cols=160)
try:
    work.changed_files(a); time.sleep(6); before = a.kb()
    for i in range(30): a.key("/diff", .1); a.key("\r", .3); a.key("q", .1)
    time.sleep(6); left = a.kb(); check("the diff viewer opened 30 times leaves nothing behind", left < before + 500, before, "KB before,", left, "after")
finally: a.close()

print(f"passed={counts[0]} failed={counts[1]}"); sys.exit(1 if counts[1] else 0)
PY
