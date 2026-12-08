# Which Tcl library the process has after tkinter.Tcl(): "ours" when
# each loaded Tcl or Tk library is in the folder of ztk_tkinter, else
# "stock" with the paths (ztk#886, ztk#890).
import os, re, sys, tkinter

tkinter.Tcl().eval("info patchlevel")
if sys.platform == "win32":
    import ctypes, ctypes.wintypes as w
    psapi, k32 = ctypes.WinDLL("psapi"), ctypes.WinDLL("kernel32")
    k32.GetCurrentProcess.restype = w.HANDLE
    psapi.EnumProcessModules.argtypes = [w.HANDLE, ctypes.c_void_p, w.DWORD, ctypes.POINTER(w.DWORD)]
    psapi.GetModuleFileNameExW.argtypes = [w.HANDLE, w.HMODULE, w.LPWSTR, w.DWORD]
    mods, need = (w.HMODULE * 2048)(), w.DWORD()
    me = k32.GetCurrentProcess()
    psapi.EnumProcessModules(me, mods, ctypes.sizeof(mods), ctypes.byref(need))
    buf = ctypes.create_unicode_buffer(1024)
    paths = []
    for h in mods[: need.value // ctypes.sizeof(w.HMODULE)]:
        psapi.GetModuleFileNameExW(me, h, buf, 1024)
        paths.append(buf.value)
else:
    with open("/proc/self/maps") as f:
        paths = sorted({l.split()[-1] for l in f if "/" in l})
pat = re.compile(r"(^|[/\\])(lib)?(tcl|tk)[0-9.]*t?(tk[0-9.]*)?\.(dll|so|dylib)", re.I)
libs = sorted({p for p in paths if pat.search(p)})
if libs and all("ztk_tkinter" in p for p in libs):
    print("ours", len(libs))
else:
    print("stock", *libs)
