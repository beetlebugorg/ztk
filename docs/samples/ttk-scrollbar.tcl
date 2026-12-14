# The sample of ttk-scrollbar on its reference page and in the search (tools/samples.tcl).
# size: 240x170
# The common case: a text with no wrap, a vertical bar on its right and a
# horizontal bar below it, in a grid so that the two bars meet the corner.
text .t -wrap none -width 20 -height 6 -yscrollcommand {.ys set} -xscrollcommand {.xs set}
ttk::scrollbar .ys -orient vertical -command {.t yview}
ttk::scrollbar .xs -orient horizontal -command {.t xview}
grid .t .ys -sticky news
grid .xs -sticky ew
grid rowconfigure . 0 -weight 1
grid columnconfigure . 0 -weight 1
for {set i 1} {$i <= 40} {incr i} {
    .t insert end [format "%02d  GET /items/%d?sort=name&page=%d  200 OK\n" $i $i [expr {$i / 10 + 1}]]
}
.t yview moveto 0.2
# The thumb of an overlay bar shows only while the view scrolls or the
# pointer is on the bar (ztk#1447): the pointer rests on the vertical bar.
update
ztk::inject . motion [expr {[winfo x .ys] + [winfo width .ys] / 2}] [expr {[winfo y .ys] + [winfo height .ys] / 2}]
