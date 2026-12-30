#!/bin/bash
# usage: pack.sh [--check]   Puts host.mjs into the program, as engine/plugin_script.blood. Run it after
# every change to host.mjs. With --check it only says whether that was done.
set -eu
cd "$(dirname "$0")"
OUT=../engine/plugin_script.blood
packed() {
  printf '%s\n' 'namespace engine' '' '// Made by host/pack.sh from host/host.mjs. Change that file, not this one.' '' \
    '/// The program that runs the plugins, for Bun or Node.' 'const HOST_SCRIPT: str = r###"'"$(cat host.mjs)" '"###'
}
if grep -q '"###' host.mjs; then echo 'host.mjs must not hold "###' >&2; exit 1; fi
if [ "${1:-}" = --check ]; then packed | cmp -s - "$OUT" || { echo "engine/plugin_script.blood is not made from host/host.mjs. Run host/pack.sh" >&2; exit 1; }
else packed > "$OUT"; fi
