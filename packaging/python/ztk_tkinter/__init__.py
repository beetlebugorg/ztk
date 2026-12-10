# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
"""The stock _tkinter of this Python on libztk (ztk#886, ztk#890).

`install()` puts a finder at the front of `sys.meta_path`. At the first
import of `_tkinter`, the finder reads the file of the stock module,
finds the Tcl level that the module links (8.6, 9.0, or 9.1), and loads
the Tcl and the Tk library of libztk of that level from `lib/LEVEL/` of
this package. Then it gives the import back to the other finders: the
stock module loads, and the system gives it the libraries that are in
memory, by their names. No file of the Python install changes.

`ztk_tkinter.pth` calls `install()` at the start of each Python, unless
`ZTK_TKINTER=0`. `python -m ztk_tkinter` prints the level, the stock
module, and the libraries.
"""

import importlib.machinery
import os
import sys

__all__ = ["install", "status", "level_of"]

_HERE = os.path.dirname(os.path.abspath(__file__))

# The first match gives the level, in this order (rule 3 of ztk#886).
_LEVELS = (
    (b"libtcl9.1", "9.1"),
    (b"tcl91.dll", "9.1"),
    (b"libtcl9.0", "9.0"),
    (b"tcl90.dll", "9.0"),
    (b"libtcl8.6", "8.6"),
    (b"tcl86t.dll", "8.6"),
    (b"Tcl.framework/Versions/8.6", "8.6"),
)

# The Tcl and the Tk library of each level, in the order of the load,
# with the names that _tkinter links.
if sys.platform == "win32":
    _NAMES = {
        "8.6": ("tcl86t.dll", "tk86t.dll"),
        "9.0": ("tcl90.dll", "tcl9tk90.dll"),
        "9.1": ("tcl91.dll", "tcl9tk91.dll"),
    }
else:
    _ext = "dylib" if sys.platform == "darwin" else "so"
    _NAMES = {
        "8.6": ("libtcl8.6." + _ext, "libtk8.6." + _ext),
        "9.0": ("libtcl9.0." + _ext, "libtcl9tk9.0." + _ext),
        "9.1": ("libtcl9.1." + _ext, "libtcl9tk9.1." + _ext),
    }


def level_of(data):
    """The Tcl level of the bytes of a _tkinter file, or None.

    A Windows DLL name matches in any case."""
    low = data.lower()
    for name, level in _LEVELS:
        if name in data or (name.endswith(b".dll") and name in low):
            return level
    return None


def _warn(text):
    sys.stderr.write("ztk-tkinter: %s\n" % text)


class _Finder:
    """Acts only on the name `_tkinter`, and only one time."""

    def __init__(self):
        self.done = False
        self.level = None
        self.stock = None
        self.libraries = []
        self.handles = []

    def probe(self):
        """The stock module, its level, and our libraries, with no load.
        Gives False when there is no library to load."""
        if "_tkinter" in sys.builtin_module_names:
            return False
        spec = importlib.machinery.PathFinder.find_spec("_tkinter")
        if spec is None or not spec.origin or not os.path.isfile(spec.origin):
            return False
        self.stock = spec.origin
        with open(spec.origin, "rb") as f:
            self.level = level_of(f.read())
        if self.level is None:
            _warn("no Tcl level in %s; the stock Tk runs" % spec.origin)
            return False
        folder = os.path.join(_HERE, "lib", self.level)
        self.libraries = [os.path.join(folder, n) for n in _NAMES[self.level]]
        missing = [p for p in self.libraries if not os.path.isfile(p)]
        if missing:
            _warn("no %s; the stock Tk runs" % missing[0])
            return False
        return True

    def load(self):
        import ctypes

        for path in self.libraries:
            if sys.platform == "win32":
                self.handles.append(ctypes.WinDLL(path))
            else:
                self.handles.append(ctypes.CDLL(path, mode=ctypes.RTLD_GLOBAL))

    def find_spec(self, name, path=None, target=None):
        if name != "_tkinter" or self.done:
            return None
        self.done = True
        try:
            if self.probe():
                self.load()
        except OSError as e:
            _warn("%s; the stock Tk runs" % e)
        return None


_finder = None


def install():
    """Puts the finder at the front of `sys.meta_path`, one time."""
    global _finder
    if _finder is None:
        _finder = _Finder()
        sys.meta_path.insert(0, _finder)


def status():
    """A dict: `level`, `stock` (the path of the stock module),
    `libraries` (our paths), and `loaded` (whether the finder loaded
    them)."""
    f = _finder
    if f is None or not f.done:
        f = _Finder()
        f.probe()
    return {
        "level": f.level,
        "stock": f.stock,
        "libraries": list(f.libraries),
        "loaded": bool(f.handles),
    }
