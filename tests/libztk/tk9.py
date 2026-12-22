# The differences of Tcl/Tk 9 that a tkinter program sees (ztk#885),
# each with the result of Tcl/Tk 9. tools/libztk/tkinter9.sh runs it at
# 9.0 and 9.1; it has no .want file, so tests/libztk.sh, which runs
# 8.6, does not run it.
import os, sys, tempfile, tkinter

def check(name, got, want):
    print(name, "ok" if got == want else "FAIL: got %r, want %r" % (got, want))

root = tkinter.Tk()
tk = root.tk

# 1. A channel has -profile strict: an invalid UTF-8 byte is an error.
with tempfile.TemporaryDirectory() as d:
    p = os.path.join(d, "bad.txt")
    with open(p, "wb") as f:
        f.write(b"ab\xffcd")
    ch = tk.call("open", p)
    try:
        tk.call("read", ch)
        err = False
    except tkinter.TclError:
        err = True
    finally:
        tk.call("close", ch)
    check("strict", err, True)

# 2. No tilde expansion: ~ is a plain name. file home gives the home.
check("tilde", tk.getboolean(tk.call("file", "exists", "~")), False)
check("home", str(tk.call("file", "home")), os.path.expanduser("~"))

# 3. set in a namespace sets the variable of the namespace, also when a
# global of the name exists.
tk.call("set", "::x", 0)
tk.call("namespace", "eval", "ns", "set x 1")
check("namespace", (str(tk.call("set", "::x")), str(tk.call("set", "::ns::x"))), ("0", "1"))

# 4. Index arithmetic of listbox, text, and entry.
lb = tkinter.Listbox(root)
lb.insert("end", "a", "b", "c")
check("listbox", lb.index("end-1"), 2)
t = tkinter.Text(root)
t.insert("1.0", "hello")
check("text", t.index("1.0+2c"), "1.2")
e = tkinter.Entry(root)
e.insert(0, "hello")
check("entry", e.index("2+1"), 3)

# 5. The windowing system of the platform (ztk#867).
want = {"darwin": "aqua", "win32": "win32"}.get(sys.platform, "x11")
check("windowingsystem", str(tk.call("tk", "windowingsystem")), want)
root.destroy()

# 6. A class name out of the BMP: _tkinter checks it only at 8.
try:
    r = tkinter.Tk(className="a\U0001F600")
    check("classname", r.winfo_class(), "A\U0001F600")
    r.destroy()
except Exception as ex:
    check("classname", repr(ex), "no error")
