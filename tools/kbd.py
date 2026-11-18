#!/usr/bin/env python3
"""Print drive.sh commands that type TEXT on JFKeyboard's lowercase page
(cursor starts on 'q') and finish with Play/Pause (Done)."""
import sys
ROWS = ["1234567890", "qwertyuiop", "asdfghjkl-", "zxcvbnm.:/"]
UP, DOWN, SELECT, LEFT, RIGHT, PLAY = 3, 4, 5, 6, 7, 10
r, c, out = 1, 0, []
for ch in sys.argv[1]:
    tr = next(i for i, row in enumerate(ROWS) if ch in row)
    tc = ROWS[tr].index(ch)
    out += [f"key {UP if tr < r else DOWN}"] * abs(tr - r)
    out += [f"key {LEFT if tc < c else RIGHT}"] * abs(tc - c)
    out.append(f"key {SELECT}")
    r, c = tr, tc
out.append(f"key {PLAY}")
print("\n".join(out))
