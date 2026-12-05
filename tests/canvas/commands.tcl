# The subcommands of the canvas that Tk 8.6 and Tk 9 share, with no
# result that depends on the metrics of a font. Each line is a name and
# the result, or the message of the error.
canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0
pack .c
update
proc t {name script} {
    if {[catch {uplevel 1 $script} r]} { set r "error: $r" }
    puts "$name: $r"
}
t sub-bad {.c frob}
t create-bad {.c create blob 0 0}
t create-few {.c create line 0 0}
t create-odd {.c create polygon 0 0 1 1 2}
set r [.c create rectangle 10 10 50 40 -tags {box a}]
set o [.c create oval 60 10 90 40 -tags {round a}]
set l [.c create line 0 0 100 50 120 60 -tags {path b}]
set p [.c create polygon 10 60 40 60 25 90 -tags {tri b}]
set x [.c create text 150 20 -text hello -tags {word}]
t type {list [.c type $r] [.c type $o] [.c type $l] [.c type $p] [.c type $x] [.c type nothere]}
t coords-get {.c coords $l}
t coords-set {.c coords $r 12 12.5 52 42; .c coords $r}
t coords-list {.c coords $r {10 10 50 40}; .c coords $r}
t coords-bad {.c coords $r 1 2 3}
t bbox-rect {.c bbox $r}
t bbox-oval {.c bbox $o}
t bbox-line {.c bbox $l}
t bbox-two {.c bbox $r $o}
t bbox-none {.c bbox nothere}
t find-all {.c find all}
t find-withtag {.c find withtag a}
t find-above {.c find above $r}
t find-below {.c find below $o}
t find-closest {.c find closest 30 25}
t find-closest-halo {.c find closest 55 25 10}
t find-enclosed {.c find enclosed 0 0 100 50}
t find-overlapping {.c find overlapping 45 20 65 30}
t find-bad {.c find nearest 0 0}
t expr-and {.c find withtag {a && round}}
t expr-or {.c find withtag {box || tri}}
t expr-not {.c find withtag {!a}}
t expr-xor {.c find withtag {a ^ round}}
t expr-paren {.c find withtag {(a || b) && !path}}
t expr-bad {.c find withtag {a &&}}
t addtag-withtag {.c addtag both withtag a; .c find withtag both}
t addtag-above {.c addtag up above $r; .c find withtag up}
t addtag-all {.c addtag every all; llength [.c find withtag every]}
t addtag-enclosed {.c addtag in enclosed 0 0 55 45; .c find withtag in}
t gettags {.c gettags $r}
t dtag {.c dtag $r both; .c gettags $r}
t dtag-all {.c dtag all every; .c find withtag every}
t raise {.c raise $r; .c find all}
t lower {.c lower $r; .c find all}
t raise-above {.c raise $r $o; .c find all}
t lower-below {.c lower $x $l; .c find all}
t move {.c move $r 5 -5; .c coords $r}
t moveto {.c moveto $r 100 70; .c coords $r}
t moveto-empty {.c moveto $r {} 10; .c coords $r}
t scale {.c scale $o 60 10 2 0.5; .c coords $o}
t index-end {.c index $l end}
t index-num {.c index $l 3}
t index-text-end {.c index $x end}
t index-text-num {.c index $x 2}
t index-bad {.c index $x foo}
t index-at-line {list [.c index $l @0,0] [.c index $l @100,50] [.c index $l @200,200]}
t index-at-poly {.c index $p @40,60}
t insert-line {.c insert $l 2 {10 20}; .c coords $l}
t dchars-line {.c dchars $l 2 3; .c coords $l}
t insert-text {.c insert $x 2 XY; .c itemcget $x -text}
t dchars-text {.c dchars $x 1 2; .c itemcget $x -text}
t rchars-text {.c rchars $x 0 1 AB; .c itemcget $x -text}
t rchars-line {.c rchars $l 0 1 {5 5}; .c coords $l}
t icursor {.c icursor $x 2; .c index $x insert}
t focus-get {.c focus}
t focus-set {.c focus $x; .c focus}
t focus-clear {.c focus {}; .c focus}
t select-item {.c select item}
t select-from-to {.c select from $x 1; .c select to $x 3; list [.c select item] [.c index $x sel.first] [.c index $x sel.last]}
t select-adjust {.c select adjust $x 0; list [.c index $x sel.first] [.c index $x sel.last]}
t select-clear {.c select clear; .c select item}
t itemcget {.c itemcget $r -tags}
t itemcget-bad {.c itemcget $r -bogus}
t itemconfigure-one {.c itemconfigure $r -width}
t itemconfigure-set {.c itemconfigure $r -width 3 -fill red; list [.c itemcget $r -width] [.c itemcget $r -fill]}
t itemconfigure-bad {.c itemconfigure $r -fill nocolor}
t state-hidden {.c itemconfigure $o -state hidden; .c find overlapping 60 10 90 40}
t state-bad {.c itemconfigure $o -state gone}
t canvasx {list [.c canvasx 10] [.c canvasx 13 5] [.c canvasy 7.5]}
.c configure -scrollregion {0 0 400 300}
t xview {.c xview}
t yview {.c yview}
t xview-moveto {.c xview moveto 0.25; .c xview}
t yview-scroll {.c yview scroll 1 units; .c yview}
t xview-scroll-pages {.c xview scroll 1 pages; .c xview}
t canvasx-scrolled {.c canvasx 0}
t xview-bad {.c xview scroll 1 lines}
t bind-list {.c bind $r <Button-1> {puts hi}; .c bind $r}
t bind-get {.c bind $r <Button-1>}
t bind-tag {.c bind box <Enter> {}; .c bind box}
t imove {.c imove $l 0 1 2; .c coords $l}
t delete {.c delete $p nothere; .c find all}
t delete-tag {.c delete b; .c find all}
t cget {.c cget -scrollregion}
t configure-one {.c configure -confine}
# ztk#853: the checks of coordinates and of the factors.
.c delete all
t corners-rect {.c coords [.c create rectangle 10 10 5 5]}
t corners-oval {.c coords [.c create oval 10 5 5 10]}
t corners-arc {.c coords [.c create arc 10 10 5 5]}
t corners-set {set q [.c create rectangle 1 1 2 2]; .c coords $q 9 9 3 3; .c coords $q}
t poly-one {.c coords [.c create polygon 5 5]}
t poly-two {.c coords [.c create polygon 0 0 40 0]}
t poly-none {.c create polygon}
t poly-odd {.c create polygon 0}
t scale-zero-x {.c scale all 0 0 0 1}
t scale-zero-y {.c scale all 0 0 1 0}
t raise-nothing {.c raise all nothing}
t lower-nothing {.c lower all nothing}
t coords-bad {.c coords $q x 1 2 3}
t move-bad {.c move all x 1}
t arrowshape-two {.c create line 0 0 1 1 -arrowshape {1 2}}
t arrowshape-bad {.c create line 0 0 1 1 -arrowshape {1 2 x}}
foreach wd {0 1 2 3 4 5 7.5} {
    t "bbox-poly-width $wd" {.c bbox [.c create polygon 10 10 50 10 30 40 -outline black -width $wd]}
    t "bbox-line-width $wd" {.c bbox [.c create line 10 10 50 10 30 40 -width $wd]}
}
t bbox-poly-nooutline {.c bbox [.c create polygon 10 10 50 10 30 40 -outline {} -fill red -width 5]}
foreach {st ex style wd} {30 120 pieslice 3 30 120 chord 1 30 120 arc 1 0 90 pieslice 1 45 270 arc 2 300 -100 chord 4 200 -330 pieslice 1 10 0 arc 1} {
    t "bbox-arc $st $ex $style $wd" {.c bbox [.c create arc 10 10 90 70 -start $st -extent $ex -style $style -width $wd]}
}
t bbox-arc-nooutline {.c bbox [.c create arc 10 10 90 90 -start 30 -extent 120 -outline {} -fill red]}
frame .c.f -width 30 -height 20
t bbox-window-unmapped {.c bbox [.c create window 100 100 -window .c.f -anchor center -width 50]}
frame .c.g -width 30 -height 20
t bbox-window-height {.c bbox [.c create window 100 100 -window .c.g -anchor nw -height 40]}
canvas .v -width 300 -height 200
pack .v
update
t view-region {.v configure -scrollregion {0 0 1000 800}; .v xview}
t view-increment {.v configure -xscrollincrement 10 -yscrollincrement 7; list [.v xview] [.v yview] [.v canvasx 0] [.v canvasy 0]}
t view-all {.v configure -scrollregion {0 0 900 700} -xscrollincrement 20 -confine 1; list [.v xview] [.v canvasx 0]}
destroy .v
.c delete all
.c create line 1 2 3 4 -tags e1
.c create line 10 10 100 10 -arrow both -arrowshape {12 15 5} -width 4 -tags e2
.c create polygon 5 5 -tags e3
.c create polygon 0 0 40 0 -tags e4
.c create rectangle 10 10 50 50 -tags e5
.c create oval 60 60 90 90 -fill red -tags e6
t find-enclosed {.c find enclosed 0 0 100 100}
t find-enclosed-tight {.c find enclosed 9.5 9.5 50.5 50.5}
t find-overlapping {.c find overlapping 0 0 20 20}
t find-overlapping-hole {.c find overlapping 20 20 30 30}
t find-overlapping-fill {.c find overlapping 70 70 72 72}
t find-overlapping-near {.c find overlapping 88 60 89 61}
t find-overlapping-all {.c find overlapping -1000 -1000 1000 1000}
t arrowshape-four {.c create line 0 0 1 1 -arrowshape {1 2 3 4}}
exit
