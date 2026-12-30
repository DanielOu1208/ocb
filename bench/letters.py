"""Writes engine/letters.blood: what macOS takes for the same letter in the name of a file.

usage: python3 -I bench/letters.py > engine/letters.blood

A name is taken apart into letters and their marks, and capitals do not count. Listed is every letter for which that comes
to something else than the small letter that the standard library knows, without the Korean ones, which are worked out.
"""
import sys, unicodedata as u

def plain(s): return u.normalize("NFD", u.normalize("NFD", s).casefold())
def simple(c): f = c.casefold(); return f if len(f) == 1 else c
rows = [c + plain(c) for c in map(chr, range(0x80, 0x30000)) if not 0xD800 <= ord(c) < 0xE000 and not 0xAC00 <= ord(c) < 0xD7A4 and plain(c) != simple(c)]
print("""namespace engine

// Made by bench/letters.py. Do not change it by hand.

/// Each letter and what it comes to in the name of a file, between blanks.
const LETTERS: str = \"\"\"""")
line = "    "
for r in rows:
    # The last one of a line has a blank behind it as well.
    if len(line) > 150: print(line + " "); line = "    "
    line += " " + r
print(line + ' \n    """')
