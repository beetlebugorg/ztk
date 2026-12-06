# The sample of text on its reference page and in the search (tools/samples.tcl).
# size: 320x200
text .t -width 34 -height 9 -wrap word -font TkDefaultFont -yscrollcommand {.s set} -undo 1
scrollbar .s -command {.t yview}
font create ::sample::bold {*}[font actual TkDefaultFont] -weight bold
.t tag configure b -font ::sample::bold
.t tag configure red -foreground #dc2626
.t tag configure u -underline 1
.t tag configure code -font TkFixedFont -foreground #7c3aed
.t insert end "Text" b " with " {} "tags" red ": bold, color, and an " {} "underline" u ".\n"
.t insert end "Code: " {} "puts hello" code "\n"
image create photo ::sample::dot -width 14 -height 14
::sample::dot put #2563eb -to 0 0 14 14
::sample::dot put #ffffff -to 4 4 10 10
.t insert end "An image: "
.t image create end -image ::sample::dot
.t insert end " and a window: "
button .t.b -text "OK" -padx 4 -pady 0
.t window create end -window .t.b
.t insert end "\nThe quick brown fox jumps over the lazy dog. A second line, and a third line that wraps at the edge of the view.\nLine five\nLine six\nLine seven\nLine eight"
.t tag add sel 6.0 6.4
.t mark set insert 6.4
focus .t
pack .s -side right -fill y -pady 10 -padx {0 10}
pack .t -side left -fill both -expand 1 -pady 10 -padx {10 0}
