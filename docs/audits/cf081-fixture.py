#!/usr/bin/env python3
"""CF-081 fixture maker — build corrupted copies of docs/BOARD.md for the red arms.

Usage: python3 docs/audits/cf081-fixture.py <mode> <src> <dst>

Modes:
  bump-rows  add 7 to the NEWEST snapshot bullet's task-row count (first match: bullets are
             newest-first, so the arm stays correct when a newer bullet is ever prepended)
  bad-tip    replace the NEWEST snapshot bullet's tip label with `ac844cb`, the non-object
             the block itself documents

Exits 1 when the edit did not apply, so a decaying fixture fails the arm loudly instead of
silently testing the shipped block.
"""

import re
import sys

mode, src, dst = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(src, encoding="utf-8").read()
if mode == "bump-rows":
    new, n = re.subn(
        r"\*\*(\d+) task rows",
        lambda m: f"**{int(m.group(1)) + 7} task rows",
        text,
        count=1,
    )
elif mode == "bad-tip":
    new, n = re.subn(r"at tip `[0-9a-f]+`", "at tip `ac844cb`", text, count=1)
else:
    print(f"cf081-fixture: unknown mode {mode}", file=sys.stderr)
    sys.exit(2)
if n != 1:
    print("cf081-fixture: the fixture edit did not apply exactly once", file=sys.stderr)
    sys.exit(1)
open(dst, "w", encoding="utf-8").write(new)
