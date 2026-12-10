# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# ztk_tkinter.pth imports this module at the start of each Python.
# ZTK_TKINTER=0 leaves the stock Tk.
import os

if os.environ.get("ZTK_TKINTER") != "0":
    import ztk_tkinter

    ztk_tkinter.install()
