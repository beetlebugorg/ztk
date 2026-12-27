# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the errors of ttk::style element create image against the
# messages and codes of ttkImage.c, ttkState.c, and tkImage.c of Tk.
# Run it with the ztk program and the flag --headless, at each level
# (--tcl 8.6 and --tcl 9.1): Tk 9 says "does not exist" for an image.
set none [expr {$tk_version >= 9 ? "does not exist" : "doesn't exist"}]
image create photo good -width 4 -height 4
set fails 0
proc check {script code result} {
    global fails
    set rc [catch {uplevel #0 $script} msg opts]
    set got [expr {$rc ? [list $msg [dict get $opts -errorcode]] : "ok"}]
    set want [expr {$code eq "" ? "ok" : [list $result $code]}]
    if {$got ne $want} {
        puts "FAIL: $script\n  got:  $got\n  want: $want"
        incr fails
    }
}
check {ttk::style element create E1 image} {TTK IMAGE BASE} {Must supply a base image}
check {ttk::style element create E2 image {}} {TTK IMAGE SPEC} {image specification must contain an odd number of elements}
check {ttk::style element create E3 image {good pressed}} {TTK IMAGE SPEC} {image specification must contain an odd number of elements}
check {ttk::style element create E4 image nosuch} {TK LOOKUP IMAGE nosuch} "image \"nosuch\" $none"
check {ttk::style element create E5 image {good pressed nosuch}} {TK LOOKUP IMAGE nosuch} "image \"nosuch\" $none"
check {ttk::style element create E6 image {good bogus good}} {TTK VALUE STATE} {Invalid state name bogus}
check {ttk::style element create E7 image good -width} {TTK IMAGE VALUE} {Value for -width missing}
check {ttk::style element create E8 image good -bogus 1} {TCL LOOKUP INDEX option -bogus} {bad option "-bogus": must be -border, -height, -padding, -sticky, or -width}
check {ttk::style element create E9 image {good pressed good} -width 3} {} {}
puts [expr {$fails ? "failed" : "ok"}]
exit [expr {$fails ? 1 : 0}]
