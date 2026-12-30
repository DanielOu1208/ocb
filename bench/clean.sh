#!/bin/bash
# usage: MODELS="FIRST MORE..." clean.sh HOME PROVIDER_URL PROGRAM [ARGS...]
# Runs ocb, or a COPY of the original OpenCode, so that neither sees anything of yours nor reaches
# anything but bench/fake_provider.py: an empty environment, and a home of its own that is made here
# when it is missing. Both get the same models from the same provider, and the first one is chosen.
# MARK is printed right before the program starts, for measuring. CONTEXT is how many tokens the models hold.
set -u
H=$1 URL=$2; shift 2
if [ ! -d "$H" ]; then
  umask 077; mkdir -p "$H/.config/opencode" "$H/.local/share/ocb" "$H/.local/state" "$H/.cache" "$H/tmp"
  # OpenCode's server listens on a fixed port, which your own server may have. This one gets a free port.
  python3 -I - "$H" "$URL" $MODELS <<'PY'
import json, os, socket, sys
home, url, *models = sys.argv[1:]
free = socket.socket(); free.bind(("127.0.0.1", 0))
model = lambda name: {"name": name, "capabilities": {"tools": True, "input": ["text"], "output": ["text"]}, "limit": {"context": int(os.environ.get("CONTEXT", 200000)), "output": 16000}}
def put(path, value): json.dump(value, open(f"{home}/{path}", "w"))
put(".config/opencode/service.json", {"port": free.getsockname()[1]})
put(".config/opencode/opencode.json", {"update": "disable", "model": "test/" + models[0], "providers": {"test": {
    "name": "Test", "package": "aisdk:@ai-sdk/openai-compatible", "settings": {"baseURL": url + "/v1", "apiKey": "none"},
    "models": {name: model(name) for name in models}}}})
# Calls are open without a click, so that tests see them.
put(".config/opencode/cli.json", {"session": {"verbosity": "medium"}})
put(".local/share/ocb/model.json", {"recent": [{"providerID": "test", "modelID": models[0]}]})
PY
fi
printf '%s' "${MARK:-}"
# The three switches are OpenCode's own: no update, no download of the model list (it has one built in),
# and none of its free models, which are real ones.
exec env -i TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/zsh PATH=/usr/bin:/bin HOME="$H" TMPDIR="$H/tmp" \
  XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" XDG_STATE_HOME="$H/.local/state" XDG_CACHE_HOME="$H/.cache" \
  OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_FREE_MODELS=1 \
  OCB_TEST_PROVIDER_URL="$URL/v1" "$@"
