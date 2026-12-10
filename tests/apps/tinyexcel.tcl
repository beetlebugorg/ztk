# Runs the "Tiny Excel-like app in plain Tcl/Tk" of the Tcler's Wiki (the
# code of revision 52 of its page) and uses it as a person does: a click
# on a cell, a typed value or formula, and the key Tab to the next cell.
# The checks read the cells: a formula =B1+B2 computes the sum, a new
# value of B1 changes it, a focus on the cell shows the formula again,
# and a formula of other formulas follows them.
# Use: ztk --headless --windowingsystem x11 --allow package,clock,event,env,exec tests/apps/tinyexcel.tcl FILE ?SHOTS?
# FILE is the extracted code of the page (tools/fetch-apps.tcl).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
lassign $argv file app::shots
set argv {}

app::try "the spreadsheet starts" {
    uplevel #0 [list source $file]
}
app::settle 200
set cells [llength [lsearch -all [winfo children .] .cell*]]
app::check [expr {$cells == 36}] "the window has 6 rows of 6 cells: $cells"
app::check [expr {[.labelA0 cget -text] eq "A" && [.label6 cget -text] eq "6"}] "the labels name the columns and the rows"

# Types a value into a cell, as a person does: a click on the cell, the
# text, and the key Tab, which moves the focus and stores the value.
proc enter {cell text} {
    app::click .cell$cell
    app::type . $text
    app::key . Tab
    app::settle 50
}
enter B1 2
enter B2 3
enter B3 =B1+B2
app::check [expr {[.cellB3 get] eq "5"}] "=B1+B2 gives 5: [.cellB3 get]"
enter B1 10
app::check [expr {[.cellB3 get] eq "13"}] "a new value of B1 gives 13: [.cellB3 get]"
enter C1 =B3*2
app::check [expr {[.cellC1 get] eq "26"}] "=B3*2 follows the formula of B3: [.cellC1 get]"
# A pause longer than the time of a double click: else the click on B3
# is the second click of a double click, which selects a word and leaves
# the focus where it is, as in Tk.
app::settle 600
app::click .cellB3
app::settle 50
app::check [expr {[.cellB3 get] eq "=B1+B2"}] "a focus on B3 shows its formula: [.cellB3 get]"
app::key . Tab
app::settle 50
app::check [expr {[.cellB3 get] eq "13"}] "Tab shows the value again: [.cellB3 get]"
app::shot . tinyexcel
app::noErrors "the spreadsheet"
app::done
