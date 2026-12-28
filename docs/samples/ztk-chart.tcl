# The sample of ztk::chart on its reference page and in the search (tools/samples.tcl).
# size: 340x260
ztk::chart .c -title "Tickets per day" -width 316 -height 236 \
    -categories {Mon Tue Wed Thu Fri}
.c series add opened -label Opened -values {12 18 9 15 11}
.c series add closed -label Closed -values {8 14 13 12 16}
.c series add average -kind line -label Average -values {10 16 11 13.5 13.5}
pack .c -padx 12 -pady 12
