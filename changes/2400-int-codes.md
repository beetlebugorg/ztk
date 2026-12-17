<!-- area: Tk compatibility -->
- **Integer arguments give the error codes of Tcl 8.6.** In Tcl 8.6 mode, listbox `nearest` and `xview`, ttk `sashpos`, and the size of a font give `TCL VALUE INTEGER` for a bad word and `ARITH IOVERFLOW` for a number past 32 bits, as wish 8.6 does.
