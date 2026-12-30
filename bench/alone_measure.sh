#!/bin/bash
# usage: alone_measure.sh BINARY [RUNS] [long]   Memory and CPU of the whole app working by itself: the
# screen, the engine and what it saves. Streams a long reply from bench/fake_provider.py. The replies come
# through curl, one for each request. Its CPU is given apart, and its memory is in none of the numbers.
# Then bench/work_measure.py: memory at rest, and instructions for short turns, a table, keys and waiting. With
# `long` also a session of 5,000 messages, ten tabs, 300 turns and the diff viewer opened 50 times, in five minutes.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); RUNS=${2:-3}; HERE=$(cd "$(dirname "$0")" && pwd)
W=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ocb-alone.XXXXXX")" && pwd -P); mkdir "$W/home" "$W/p"; cd "$W/p" || exit 1
python3 -I - "$HERE" > "$W/script.json" <<'PY'
import json, re, sys
src = open(sys.argv[1] + "/fake_server.py").read()
section = re.search(r'SECTION = """(.*?)"""', src, re.S).group(1)
reply = "".join(section.format(n=i + 1) for i in range(12))
json.dump({"long": [{"text": reply}] * 20, "title": [{"text": "Hash maps"}] * 20}, sys.stdout)
PY
python3 -I "$HERE/fake_provider.py" --script "$W/script.json" --delay 0.004 > "$W/address" & SRV=$!
trap 'kill $SRV; wait $SRV 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/address" ] && break; sleep .05; done
T() { tmux -S "$W/tmux" "$@"; }
# CPU time so far in ms: of the app, and of all it started that has ended.
cpu() { python3 -I - "$1" <<'PY'
import ctypes, sys
lib, use, base = ctypes.CDLL("/usr/lib/libproc.dylib"), (ctypes.c_uint64 * 64)(), (ctypes.c_uint32 * 2)()
if lib.proc_pid_rusage(int(sys.argv[1]), 4, ctypes.byref(use)): sys.exit("the app is gone")
ctypes.CDLL(None).mach_timebase_info(ctypes.byref(base))
print(*(round((use[i] + use[i + 1]) * base[0] / base[1] / 1e6) for i in (2, 12)))
PY
}
kb() { footprint -p "$1" 2>/dev/null | awk -v want="$2" '$0 ~ want {v=$2; u=$3; if (u=="MB") v*=1024; printf "%d", v; exit}'; }
for r in $(seq "$RUNS"); do
  T -f /dev/null new-session -d -s o -x 120 -y 40 -c "$W/p" "exec env -i TERM=xterm-256color COLORTERM=truecolor HOME='$W/home' PATH=/usr/bin:/bin OCB_TEST_PROVIDER_URL='$(cat "$W/address")/v1' '$BIN'"; sleep 1.5
  P=$(T list-panes -t o -F '#{pane_pid}'); home=$(kb "$P" 'phys_footprint:')
  T send-keys -t o /models Enter; sleep .3; T send-keys -t o -l long; sleep .3; T send-keys -t o Enter; sleep .3
  T send-keys -t o -l 'explain hash maps'; sleep .2; read -r a x < <(cpu "$P"); T send-keys -t o Enter; sleep 2
  while T capture-pane -p -t o | grep -q interrupt; do sleep .3; done; sleep .5; read -r b y < <(cpu "$P")
  after=$(kb "$P" 'phys_footprint:'); peak=$(kb "$P" 'phys_footprint_peak:'); sleep 5; read -r c _ < <(cpu "$P")
  echo "run=$r home_kb=$home after_stream_kb=$after peak_kb=$peak stream_cpu_ms=$((b-a)) curl_cpu_ms=$((y-x)) idle5s_cpu_ms=$((c-b)) $(T capture-pane -p -t o | grep -oE 'Build · .*s$')"
  T kill-server; sleep .2
done
python3 -I "$HERE/work_measure.py" "$BIN" "$RUNS" ${3:-}
