<!-- area: Platforms -->
- **Two more answers of Tk on Windows** (#2400): as win32, `toplevel
  -use` of a window that does not exist says "doesn't exist" in Tcl 8.6
  when the toplevel is made, and `configure` of a menu in Tcl 9 lists
  the defaults of wish 9.1 (0 for the borders and TkMenuFont). The
  fuzzer record of Windows has 185 more calls whose result comes from
  the host, such as the errorcode of a value that is no integer at the
  level 8.6.
