# The level of a _tkinter file (rule 3 of ztk#886), with small fake
# files: the first match in the order 9.1, 9.0, 8.6 gives the level.
import os, sys, tempfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "packaging", "python"))
from ztk_tkinter import level_of

cases = [
    b"\0libtcl8.6.so\0libtk8.6.so\0",
    b"\0libtcl9.0.so\0libtcl9tk9.0.so\0",
    b"\0libtcl9.1.so\0",
    b"\0tcl86t.dll\0tk86t.dll\0",
    b"\0TCL86T.DLL\0",
    b"\0tcl90.dll\0tcl9tk90.dll\0libtommath.dll\0",
    b"\0tcl91.dll\0",
    b"\0/Library/Frameworks/Tcl.framework/Versions/8.6/Tcl\0",
    b"\0libtcl8.6.so\0libtcl9.0.so\0",
    b"\0libpython3.so\0",
]
with tempfile.TemporaryDirectory() as d:
    for i, data in enumerate(cases):
        p = os.path.join(d, "_tkinter%d" % i)
        with open(p, "wb") as f:
            f.write(data)
        with open(p, "rb") as f:
            print(data.strip(b"\0").split(b"\0")[0].decode(), level_of(f.read()))
