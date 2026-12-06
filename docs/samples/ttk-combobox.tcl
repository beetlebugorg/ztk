# The sample of ttk-combobox on its reference page and in the search (tools/samples.tcl).
# size: 240x220
ttk::combobox .c -values {Apple Banana Cherry Date} -state readonly
.c set Banana
place .c -x 16 -y 16 -width 200
update; update
set x [expr {[winfo rootx .c] - [winfo rootx .] + 180}]
set y [expr {[winfo rooty .c] - [winfo rooty .] + 10}]
ztk::inject . motion $x $y; ztk::inject . press 1 $x $y; ztk::inject . release 1 $x $y
