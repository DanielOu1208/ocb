#!/bin/bash
# usage: engine_measure.sh BINARY [RUNS]   Measures `ocb run` against bench/fake_provider.py: the binary, a
# long reply, waiting for a silent model, and the time to the first output. The numbers are of the
# program alone; curl, which it starts, is given apart. Needs macOS `footprint`.
exec python3 -I - "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")" "$(cd "$(dirname "$0")" && pwd)" "${2:-5}" <<'PY'
import json, os, re, signal, statistics, subprocess, sys, tempfile, time
binary, here, runs = sys.argv[1], sys.argv[2], int(sys.argv[3])
DELTAS, WAIT = 42_000, 10
work = tempfile.TemporaryDirectory(prefix="ocb-measure."); w = os.path.realpath(work.name); os.mkdir(w + "/home"); os.mkdir(w + "/project")
# After the text the model stays silent, so that everything can be read before the program ends.
long = {"text": "word " * DELTAS, "stall": DELTAS + 2}
json.dump({"long": [long] * runs}, open(w + "/script.json", "w"))
server = subprocess.Popen(["python3", "-I", here + "/fake_provider.py", "--script", w + "/script.json", "--watch-stdin"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
env = {"HOME": w + "/home", "PATH": "/usr/bin:/bin", "OCB_TEST_PROVIDER_URL": server.stdout.readline().strip() + "/v1"}
def start(model, out=subprocess.DEVNULL): return subprocess.Popen([binary, "run", "--model", "test/" + model, "hello"], cwd=w + "/project", env=env, stdout=out, stderr=subprocess.DEVNULL)
def said(*command): return subprocess.run(command, capture_output=True, text=True).stdout
def cpu_ms(pid):
    minutes, seconds = said("ps", "-o", "cputime=", "-p", str(pid)).strip().rsplit(":", 1)
    return round((int(minutes) * 60 + float(seconds)) * 1000)
def footprint_kb(pid, what):
    n, unit = re.search(what + r": (\d+(?:\.\d+)?) (\w+)", said("footprint", "-p", str(pid))).groups()
    return round(float(n) * {"KB": 1, "MB": 1024}[unit])
def curl_of(pid): return int(said("pgrep", "-P", str(pid)).split()[0])
def stop(p): p.send_signal(signal.SIGINT); p.wait()
def long_reply():
    path = w + "/out"; began = time.time()
    with open(path, "w") as out: p = start("long", out)
    while os.path.getsize(path) < DELTAS * 5 - 1: time.sleep(.005)
    took = time.time() - began; time.sleep(.2)
    row = {"long_ms": round(took * 1000), "long_cpu_ms": cpu_ms(p.pid), "long_curl_cpu_ms": cpu_ms(curl_of(p.pid)), "long_kb": footprint_kb(p.pid, "phys_footprint"), "long_peak_kb": footprint_kb(p.pid, "phys_footprint_peak")}
    stop(p); return row
def waiting():
    p = start("silent"); time.sleep(1); before = cpu_ms(p.pid); time.sleep(WAIT)
    row = {f"wait_{WAIT}s_cpu_ms": cpu_ms(p.pid) - before, "wait_kb": footprint_kb(p.pid, "phys_footprint"), "wait_peak_kb": footprint_kb(p.pid, "phys_footprint_peak"), "wait_curl_kb": footprint_kb(curl_of(p.pid), "phys_footprint")}
    began = time.time(); stop(p); row["stop_ms"] = round((time.time() - began) * 1000); return row
def first_output():
    began = time.time(); p = start("text", subprocess.PIPE); p.stdout.read(1); took = time.time() - began
    p.communicate(); return {"first_output_ms": round(took * 1000, 1), "whole_run_ms": round((time.time() - began) * 1000, 1)}
print(f"binary_bytes={os.path.getsize(binary)}")
for name, act, times in (("long reply", long_reply, runs), ("waiting", waiting, min(runs, 3)), ("short reply", first_output, runs * 4)):
    rows = [act() for _ in range(times)]
    print(f"{name}, median of {times}:", " ".join(f"{k}={statistics.median(r[k] for r in rows):g}" for k in rows[0]))
server.stdin.close(); server.wait()
PY
