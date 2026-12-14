<!-- area: Widgets -->
- **The Zig API takes the Tcl level of the script language** (#1868). `ztk.Ui.init` has the new option `.tcl = "9.1"` (also "9.0" and "8.6"). With it, the Zig API sets an option that only Tcl 9.1 has, such as `.locale` of an entry. With no `.tcl`, the level stays the default of ztcl.
