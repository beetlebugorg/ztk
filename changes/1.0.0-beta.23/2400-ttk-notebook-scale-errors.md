- ttk::notebook, ttk::panedwindow, ttk::progressbar, ttk::scale, and
  scale give the error codes of wish: `TCL VALUE NUMBER` for a bad
  number, and `TTK SLAVE MANAGER` (Tcl 8.6) or `TTK MANAGED MANAGER`
  (Tcl 9.1) for a window that the widget does not manage. At Tcl 9.1
  the default of `-from` and `-value` of ttk::scale is `0.0`. (#2400)
