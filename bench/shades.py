"""Writes shades.blood: the colours of OpenCode's themes that ocb draws with, as numbers.

usage: python3 -I bench/shades.py OPENCODE/packages/tui/src/theme > shades.blood

Every theme has a row for dark and one for light. A row is in the order `ROW` in theme.blood tells. The
numbers are the theme's own: what is hard to read is mended by `Palette.of`, when a theme is put on.
The names below are the same as in themefile.blood.
"""
import json, os, re, sys

HERE = sys.argv[1]
NONE = 0xFF000000
OLD = ["text", "markdownText", "textMuted", "primary", "error", "warning", "syntaxFunction", "markdownCode", "syntaxKeyword", "syntaxVariable",
       "syntaxOperator", "syntaxNumber", "syntaxType", "diffHighlightAdded", "diffHighlightRemoved", "markdownLink", "background", "backgroundPanel",
       "backgroundElement", "diffAddedBg", "diffRemovedBg", "backgroundMenu", "selectedListItemText"]
NEW = ["text.base", "markdown.text", "text.muted", "text.action.primary.$selected", "text.feedback.error.base", "text.feedback.warning.base", "syntax.function",
       "markdown.code", "syntax.keyword", "syntax.variable", "syntax.operator", "syntax.number", "syntax.type", "diff.highlight.added",
       "diff.highlight.removed", "markdown.link", "background.base", "background.raised.base", "background.raised.high", "diff.background.added",
       "diff.background.removed", None, None]


def number(text):
    if text in ("none", "transparent"): return NONE
    h = text[1:]
    if len(h) in (3, 4): h = "".join(c * 2 for c in h)
    clear = 255 - int(h[6:8], 16) if len(h) == 8 else 0
    return clear << 24 | int(h[:6], 16)


def old(theme, mode):
    defs, colours = theme.get("defs", {}), theme["theme"]
    def find(v):
        if isinstance(v, dict): return find(v[mode])
        if v in ("none", "transparent") or v.startswith("#"): return number(v)
        return find(defs[v] if v in defs else colours[v])
    return [find(colours[k]) if k in colours else NONE for k in OLD]


def new(theme, mode):
    def step(path):
        out = None
        for layer in (theme["base"], theme[mode]):
            for part in path.split("."): layer = layer.get(part) if isinstance(layer, dict) else None
            out = layer if layer is not None else out
        return out
    def find(path):
        if path.startswith("hue."):
            _, name, at = path.split(".")
            while isinstance(step("hue." + name), str): name = step("hue." + name)[5:]
            path = f"hue.{name}.{at}"
        v = step(path)
        return find(v[1:]) if v.startswith("$") else number(v)
    return [NONE if k is None else find(k) for k in NEW]


rows = {}
# Only the themes on OpenCode's own list: the folder has one more, which `opencode-classic` replaced.
listed = re.search(r"DEFAULT_THEMES[^{]*\{(.*?)\n\}", open(os.path.join(HERE, "v1.ts")).read(), re.S).group(1)
for name in re.findall(r'^\s*(?:\["([^"]+)"\]: \w+|(\w+)),$', listed, re.M):
    name = name[0] or name[1]
    theme = json.load(open(os.path.join(HERE, "assets", name + ".json")))
    rows[name] = [old(theme, m) for m in ("dark", "light")]
for name in ("opencode", "opencode-classic"):
    theme = json.load(open(os.path.join(HERE, "assets", "v2", name + ".json")))
    rows[name] = [new(theme, m) for m in ("dark", "light")]

names = sorted(rows)
print("namespace ocb\n\n// Made by bench/shades.py from OpenCode's theme files. Do not edit by hand.\n")
print("/// OpenCode's themes, by name.")
print(f"const THEMES: [str; {len(names)}] = [{', '.join(json.dumps(n) for n in names)}]\n")
print("/// Their colours: a row for dark and one for light, each in the order that `ROW` tells.")
print(f"const TABLE: [u32; {len(names) * 2 * len(OLD)}] = [")
for n in names:
    for m, row in zip(("dark", "light"), rows[n]):
        print(f"    // {n}, {m}\n    " + ", ".join(f"0x{c:06x}" for c in row) + ",")
print("]")
