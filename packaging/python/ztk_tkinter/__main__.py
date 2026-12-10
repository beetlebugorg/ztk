# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# python -m ztk_tkinter: the level of the stock _tkinter, its path, and
# the paths of the libraries of libztk for that level.
import os
import sys

import ztk_tkinter

if os.environ.get("ZTK_TKINTER") == "0":
    print("off (ZTK_TKINTER=0)")
s = ztk_tkinter.status()
print("level", s["level"] or "none")
print("stock", s["stock"] or "none")
for p in s["libraries"]:
    print("library", p)
sys.exit(0 if s["libraries"] else 1)
