# The level of tkinter on the 9.0 and 9.1 libraries of libztk (ztk#884).
# tools/libztk/tkinter9.sh runs it with a _tkinter built for Tcl 9 and
# compares the lines with the level. It has no .want file, so
# tests/libztk.sh, which runs the 8.6 level, does not run it.
import tkinter
print("TkVersion", tkinter.TkVersion, "TclVersion", tkinter.TclVersion)
try:
    root = tkinter.Tk()
except RuntimeError as e:
    print("RuntimeError", e)
    raise SystemExit(1)
print("patchlevel", root.tk.call("info", "patchlevel"), root.info_patchlevel())
root.destroy()
