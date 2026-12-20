# Pictures of ztk::chart for review: bars with a dashed average line,
# and a line chart with a gap, each light and dark.
set out [lindex $argv 0]
proc shot {name scheme} {
    ztk::style scheme $scheme
    update
    image create photo img -data [ztk::snapshot .f]
    img write [file join $::out chart-$name-$scheme.png] -format png
    image delete img
}
frame .f -padx 8 -pady 8
pack .f
ztk::chart .f.c -title "Tickets per day" -categories {Mon Tue Wed Thu Fri} -width 420 -height 260
.f.c series add open -values {3 5 2 6 4} -label Open
.f.c series add closed -values {1 2 4 3 5} -label Closed
.f.c series add avg -kind line -values {2 3.5 3 4.5 4.5} -label Average -dash 1
pack .f.c
foreach s {light dark} { shot bars $s }
destroy .f.c
ztk::chart .f.c -title "Active users" -categories {Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec} -width 420 -height 260 -yformat short
.f.c series add web -kind line -label Web -values {12000 13500 15200 14800 {} 17900 19400 21000 20500 23800 25100 27600}
.f.c series add app -kind line -label App -values {4000 5200 6100 7900 9200 10100 11800 12600 14900 15300 17200 18800}
pack .f.c
foreach s {light dark} { shot lines $s }
exit
