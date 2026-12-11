# The sample of frame on its reference page and in the search (tools/samples.tcl).
# size: 240x140
frame .f -relief groove -borderwidth 2 -padx 10 -pady 10
label .f.a -text "Width"
entry .f.b -width 10
label .f.c -text "Height"
entry .f.d -width 10
grid .f.a .f.b -sticky w -pady 2
grid configure .f.a -padx {0 8}
grid .f.c .f.d -sticky w -pady 2
grid configure .f.c -padx {0 8}
tk accessible set_acc_name .f.b Width
tk accessible set_acc_name .f.d Height
pack .f -padx 16 -pady 16 -fill both -expand 1
