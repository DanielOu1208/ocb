#!/bin/bash
# usage: measure.sh BINARY [RUNS] [OPTIONS]   Prints one line per run, then medians. Needs tmux and macOS `footprint`.
# Every run draws the same made-up chat and the same streamed reply, so runs can be compared.
set -u
BIN=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); RUNS=${2:-3}; ARGS=${3---opencode}; HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/ocb-bench.XXXXXX"); cd "$W" || exit 1
# The app must not read the real home or start the real server. This also makes the footer show "~", so
# that the hash of the last screen does not change with the name of the temporary directory.
export HOME=$(pwd -P) OPENCODE_BIN=/usr/bin/true
python3 -I "$HERE/fake_server.py" "$W/state" --rate 100 & SRV=$!
trap 'kill $SRV; wait $SRV 2>/dev/null; T kill-server 2>/dev/null; rm -rf "$W"' EXIT
for _ in $(seq 600); do [ -s "$W/state/opencode/service.json" ] && break; sleep .05; done
T() { tmux -S "$W/tmux" "$@"; }
cpu() { ps -o cputime= -p "$1" | awk -F: '{printf "%d", ($1*60+$2)*1000}'; }
kb() { footprint -p "$1" 2>/dev/null | awk -v want="$2" '$0 ~ want {v=$2; u=$3; if (u=="MB") v*=1024; if (u=="GB") v*=1048576; printf "%d", v; exit}'; }
screen() { T capture-pane -p -t o; }
for r in $(seq "$RUNS"); do
  T -f /dev/null new-session -d -s o -x 120 -y 40 -e XDG_STATE_HOME="$W/state" "exec '$BIN' $ARGS"; sleep 2.5
  P=$(T list-panes -t o -F '#{pane_pid}'); home=$(kb "$P" 'phys_footprint:'); hpeak=$(kb "$P" 'phys_footprint_peak:'); T kill-server
  T -f /dev/null new-session -d -s o -x 120 -y 40 -e XDG_STATE_HOME="$W/state" "exec '$BIN' $ARGS -s ses_bench"; sleep 2.5
  P=$(T list-panes -t o -F '#{pane_pid}'); chat=$(kb "$P" 'phys_footprint:'); load=$(cpu "$P")
  T send-keys -t o 'explain hash maps'; sleep .2; T send-keys -t o Enter; a=$(cpu "$P"); sleep 3
  while screen | grep -q interrupt; do sleep .5; done; sleep .5; b=$(cpu "$P")
  after=$(kb "$P" 'phys_footprint:'); peak=$(kb "$P" 'phys_footprint_peak:'); screen > "$W/screen.$r"; sleep 5; c=$(cpu "$P")
  sum=$(sed -E 's/· [0-9.]+m?s//' "$W/screen.$r" | shasum | cut -c1-8)
  echo "run=$r home_kb=$home home_peak_kb=$hpeak chat_kb=$chat after_stream_kb=$after peak_kb=$peak load_cpu_ms=$load stream_cpu_ms=$((b-a)) idle5s_cpu_ms=$((c-b)) screen=$sum" | tee -a "$W/out"
  T kill-server
done
python3 -I - "$W/out" <<'PY'
import sys,statistics as s
rows=[dict(p.split("=") for p in l.split()) for l in open(sys.argv[1])]
print("MEDIAN", " ".join(f"{k}={s.median(int(r[k]) for r in rows):.0f}" for k in rows[0] if k not in("run","screen")), "screens="+",".join(sorted({r["screen"] for r in rows})))
PY
