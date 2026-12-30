"""Makes engine/catalogue.blood: the providers of OpenCode's catalogue that need only a key.

usage: python3 -I bench/providers.py refs/opencode/packages/core/src/models-dev/snapshot.txt > engine/catalogue.blood

Only names and variables are taken. Where a provider is and which models it has is read from https://models.dev/api.json
once somebody connects it.
"""
import collections, json, sys

# The packages whose APIs are spoken here: PACKAGES in engine/custom.blood.
SPOKEN = {"@ai-sdk/" + x for x in "openai-compatible openai anthropic alibaba cerebras deepinfra deepseek groq mistral togetherai xai gateway cohere".split()} | {"@openrouter/ai-sdk-provider", "venice-ai-sdk-provider", "@saladtechnologies-oss/ai-sdk-provider"}
# These have an address of their own in PROVIDERS, or are sign-ins that belong to OpenCode's own app.
KNOWN = "anthropic openai google opencode openrouter zai zai-coding-plan deepseek groq xai mistral moonshotai ollama lmstudio vllm".split()
SIGN_INS = {"github-copilot", "gitlab"}
# Lists that OpenCode's catalogue hides.
HIDDEN = {"openai-codex", "openai-chatgpt"}

rows, left = [], []
for pid, p in json.load(open(sys.argv[1])).items():
    if pid in KNOWN or pid in HIDDEN: continue
    chat = [m for m in p["models"].values() if m["type"] == "chat" and m.get("status") != "deprecated"]
    kinds = collections.Counter()
    for m in chat:
        api = m["api"].get(m.get("recommended_api")) or next(iter(m["api"].values()), {})
        kinds[((api.get("sdk") or {}).get("aisdk"), api.get("base_url") or "")] += 1
    if not kinds: continue
    package, base = kinds.most_common(1)[0][0]
    keys = [e for e in p["env"] if not e.endswith(("_ACCOUNT", "_ACCOUNT_ID", "_PRODUCT_ID", "_HOST", "_BASE_URL", "_PROJECT", "_PROJECT_ID", "_REGION", "_GATEWAY_ID", "_RESOURCE_NAME", "_LOCATION"))]
    why = ""
    if pid in SIGN_INS: why = "it needs a sign-in that belongs to OpenCode's own app" if pid != "gitlab" else "it needs a sign-in of its own"
    elif len(keys) != len(p["env"]): why = "it needs more than a key: " + ", ".join(p["env"])
    elif not keys: why = "it takes no key"
    elif package not in SPOKEN: why = "this program does not speak its API"
    elif base.startswith("http://"): why = "it runs on this computer: add it to the settings with its address"
    elif "{" in base or "$" in base or not base: why = "it has no address that is the same for everybody"
    if why: left.append((pid, p["name"], why))
    else: rows.append((pid, p["name"], " ".join(keys)))
order = lambda r: r[1].lower()
rows.sort(key=order); left.sort(key=order)
assert not any(set("|\\$") & set(x) for r in rows + left for x in r)
print('''namespace engine

// Made by bench/providers.py from OpenCode's catalogue. Do not change it by hand.
//
// Each is one long text and no list, because a list of texts would take memory of its own from the start.

/// In each line ID, name, and the environment variables that may hold the key.
const CATALOGUE: str = """''')
for r in rows: print("    " + "|".join(r))
print('''    """

/// Those that cannot be used here. In each line ID, name, and why not.
const NOT_HERE: str = """''')
for r in left: print("    " + "|".join(r))
print('''    """''')
