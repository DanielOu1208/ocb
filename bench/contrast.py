"""What colours are really on a screen that "tmux capture-pane -e -N -p" wrote down.

usage: python3 -I contrast.py at TEXT FILE          the colours of TEXT and of what it stands on
       python3 -I contrast.py page FILE             the colour of the free space at the bottom right
       python3 -I contrast.py read BEHIND FILE...   every text that cannot be made out, status 1 if any

A colour that is the terminal's own is called "own", and BEHIND is what that looks like. A file whose
name ends in .menu has a box that Escape closes on it, and only that is looked at: the rest is dimmed.
"""
import re, sys

SHAPES = set("█▀▄╹┃─│┼ ")
# The word under the logo starts out faint in blood's own palette, which was approved as it is.
APPROVED = {("7d1a27", "0a0607"), ("9c2130", "0a0607")}


def cells(path):
    rows, fg, bg, turned = [], "own", "own", False
    for line in open(path, encoding="utf-8").read().split("\n"):
        row = []
        for esc, char in re.findall(r"\x1b\[([0-9;:]*)m|(.)", line):
            if char:
                row.append((char, bg, fg) if turned else (char, fg, bg)); continue
            n = [int(x or 0) for x in re.split("[;:]", esc)]
            while n:
                c = n.pop(0)
                if c == 0: fg = bg = "own"; turned = False
                elif c == 39: fg = "own"
                elif c == 49: bg = "own"
                elif c in (7, 27): turned = c == 7
                elif c in (38, 48):
                    assert n.pop(0) == 2, "not a 24-bit colour"
                    v = "%02x%02x%02x" % (n.pop(0), n.pop(0), n.pop(0))
                    if c == 38: fg = v
                    else: bg = v
        rows.append(row)
    return rows


def find(rows, text):
    for y, row in enumerate(rows):
        x = "".join(c[0] for c in row).find(text)
        if x >= 0: return y, x
    sys.exit(f"{text!r} is not on the screen")


def light(c):
    part = lambda v: v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
    r, g, b = (part(int(c[i:i + 2], 16) / 255) for i in (0, 2, 4))
    return .2126 * r + .7152 * g + .0722 * b


def contrast(a, b):
    a, b = sorted((light(a), light(b)))
    return (b + .05) / (a + .05)


def box(rows):
    """The cells of the box that Escape closes: all that is as wide as its row, up and down."""
    y, x = find(rows, "   esc"); x += 3
    panel = rows[y][x][2]
    left = x
    while left > 0 and rows[y][left - 1][2] == panel: left -= 1
    right = x
    while right + 1 < len(rows[y]) and rows[y][right + 1][2] == panel: right += 1
    inside = lambda y: 0 <= y < len(rows) and len(rows[y]) > left and rows[y][left][2] == panel
    top, end = y, y
    while inside(top - 1): top -= 1
    while inside(end + 1): end += 1
    return [r[left:right + 1] for r in rows[top:end + 1]]


what = sys.argv[1]
if what == "at":
    rows = cells(sys.argv[3]); y, x = find(rows, sys.argv[2]); print(*rows[y][x][1:])
elif what == "page":
    print([r for r in cells(sys.argv[2]) if r][-1][-1][2])
else:
    behind, bad, seen = sys.argv[2], set(), 0
    for path in sys.argv[3:]:
        rows = cells(path)
        for row in box(rows) if path.endswith(".menu") else rows:
            for char, fg, bg in row:
                if char in SHAPES or (fg, bg) in APPROVED: continue
                seen += 1
                c = contrast(behind if fg == "own" else fg, behind if bg == "own" else bg)
                if c < 2.99: bad.add(f"{path.split('/')[-1]}: {char!r} {fg} on {bg}: {c:.2f}")
    print("\n".join(sorted(bad)) or f"{seen} letters, all of them can be read")
    sys.exit(1 if bad or not seen else 0)
