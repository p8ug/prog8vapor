#!/usr/bin/env python3
"""
Where a build's memory goes, from p8c's map of it (p8c -map: name.p8map).

    python3 tools/memmap.py build/map/vaporc64.p8map [more maps ...]

For each map: what is left, the blocks by what they take (code, and what
they keep: variables and texts), and the largest single things.
"""
import sys
from collections import defaultdict


def read(path):
    info, things = {}, []
    for line in open(path):
        words = line.split()
        if not words:
            continue
        kind = words[0]
        if kind in ("code", "data", "var"):
            things.append((kind, int(words[2]), words[3], " ".join(words[4:])))
        elif kind == "region":
            info[words[1]] = (int(words[2], 16), int(words[3], 16))
        elif kind in ("limit",):
            info[kind] = int(words[1], 16)
        elif kind in ("free",):
            info[kind] = int(words[1])
        elif kind in ("program", "target"):
            info[kind] = words[1]
    return info, things


def show(path, top=12):
    info, things = read(path)
    blocks = defaultdict(lambda: [0, 0])
    for kind, size, block, _ in things:
        blocks[block][0 if kind == "code" else 1] += size
    used = sum(code + kept for code, kept in blocks.values())
    print(f"{info.get('program', path)} ({info.get('target', '?')}): {used} bytes of code and what it keeps, "
          f"{info.get('free', '?')} free below ${info.get('limit', 0):04x}")
    print(f"  {'block':24} {'code':>6} {'kept':>6} {'both':>6}")
    for block, (code, kept) in sorted(blocks.items(), key=lambda item: -sum(item[1]))[:top]:
        print(f"  {block:24} {code:6} {kept:6} {code + kept:6}")
    rest = sorted(blocks.items(), key=lambda item: -sum(item[1]))[top:]
    if rest:
        print(f"  {'(' + str(len(rest)) + ' more)':24} {sum(c for _, (c, k) in rest):6} {sum(k for _, (c, k) in rest):6} {sum(c + k for _, (c, k) in rest):6}")
    print("  the largest single things:")
    for kind, size, block, name in sorted(things, key=lambda thing: -thing[1])[:top]:
        print(f"  {size:6}  {kind:4}  {block}.{name}")
    print()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for path in sys.argv[1:]:
        show(path)
