package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 button .b -text b; $c .e; .e insert 0 hello; button .z -text z; pack .b .e .z; update; focus -force .b; update
 .e icursor 2
 event generate .b <Tab>; update
 puts "$c focus [focus] sel [.e selection present] ins [.e index insert]"
 event generate .e <Tab>; update; puts " after focus [focus] sel [.e selection present] ins [.e index insert]"
 event generate .z <Shift-Tab>; update; puts " back focus [focus] sel [.e selection present] ins [.e index insert]"
 destroy .b .e .z
}
ttk::combobox .e -state readonly -values {aa bb}; button .b; .e set aa; pack .b .e; update; focus -force .b; update; event generate .b <Tab>; update; puts "ro focus [focus] sel [.e selection present]"
destroy .e .b
button .b; ttk::entry .e; pack .b .e; bind .e <<TraverseIn>> {puts "TraverseIn %W"}; bind .b <<TraverseOut>> {puts "TraverseOut %W"}; bind .e <<TraverseOut>> {puts "TraverseOut %W"}
update; focus -force .b; update; event generate .b <Tab>; update; event generate .e <Tab>; update
update
puts END
exit
