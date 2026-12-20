# The error codes of the canvas: each case, its return code, the
# errorCode, and the message. errcode.tcl and tk9-errcode.tcl are the same
# script; this one runs against Tk 8.6 (its .out is of Tk 8.6.14), tk9-errcode against Tk 9.1.0.
canvas .c
pack .c
.c create rectangle 10 10 50 50 -tags r
.c create line 0 0 10 10 -tags l
.c create text 5 5 -text hi -tags t
.c create arc 0 0 20 20 -tags a
.c create polygon 0 0 10 0 10 10 -tags p
set cases {
    {.c create bogus 1 2}
    {.c create}
    {.c create rectangle 1 2}
    {.c create line 1}
    {.c create arc 1 2 3}
    {.c create text}
    {.c create polygon 1 2}
    {.c create bitmap}
    {.c create image}
    {.c create window}
    {.c create oval 1 2 3}
    {.c create rectangle 1 2 3 4 -bogus 1}
    {.c create rectangle 1 2 3 4 -fill}
    {.c create rectangle 1 2 3 4 -fill nocolor}
    {.c create arc 1 2 3 4 -style bogus}
    {.c create line 1 2 3 4 -arrow bogus}
    {.c create line 1 2 3 4 -arrowshape {1 2}}
    {.c create line 1 2 3 4 -capstyle bogus}
    {.c create line 1 2 3 4 -joinstyle bogus}
    {.c create text 1 2 -anchor bogus}
    {.c create text 1 2 -justify bogus}
    {.c create rectangle 1 2 3 4 -state bogus}
    {.c create rectangle 1 2 3 4 -width -1}
    {.c create rectangle 1 2 3 4 -width x}
    {.c create rectangle 1 2 3 4 -dash bogus}
    {.c create rectangle 1 2 3 4 -stipple bogus}
    {.c create rectangle 1 2 3 4 -offset bogus}
    {.c create rectangle 1 x 3 4}
    {.c coords r 1 2 3}
    {.c coords r x 2 3 4}
    {.c coords l 1}
    {.c coords t 1 2 3}
    {.c coords a 1 2}
    {.c itemconfigure r -bogus 1}
    {.c itemconfigure r -fill}
    {.c itemcget r -bogus}
    {.c itemcget nosuch -fill}
    {.c}
    {.c configure -bogus}
    {.c configure -scrollregion {1 2 3}}
    {.c scale r 0 0 x 1}
    {.c scale r 0 0 1}
    {.c move r x 1}
    {.c moveto r x 1}
    {.c find bogus}
    {.c find withtag}
    {.c find closest x 1}
    {.c find above}
    {.c find enclosed 1 2 3}
    {.c find overlapping 1 2 3 x}
    {.c addtag x bogus}
    {.c bind r <1> {} extra}
    {.c index t bogus}
    {.c index r 0}
    {.c insert r 0 x}
    {.c insert t bogus x}
    {.c dchars t bogus}
    {.c icursor t bogus}
    {.c select bogus}
    {.c select from t bogus}
    {.c xview bogus}
    {.c xview moveto x}
    {.c xview scroll 1 bogus}
    {.c scan bogus 1 2}
    {.c canvasx x}
    {.c canvasy 1 x}
    {.c postscript -bogus 1}
    {.c postscript -colormode bogus}
    {.c postscript -pageanchor bogus}
    {.c raise r nosuch}
    {.c lower r nosuch}
    {.c gettags}
    {.c delete}
    {.c dtag}
    {.c focus a b}
    {.c type}
    {.c bbox}
    {.c itemconfigure}
    {.c lower}
    {.c raise}
    {.c imove l 0 x 1}
    {.c imove r 0 1 1}
    {.c rchars l 0 bogus x}
    {.c rchars r 0 1 x}
    {.c find withtag {a &&}}
    {.c find withtag {(a}}
    {.c find withtag {a ^^ b}}
    {.c create line 1 2 3 4 -smooth bogus}
    {.c create line 1 2 3 4 -splinesteps x}
    {.c create text 1 2 -font {}}
    {.c create text 1 2 -underline x}
    {.c create text 1 2 -angle x}
    {.c create image 1 2 -image nosuch}
    {.c create window 1 2 -window nosuch}
    {.c create bitmap 1 2 -bitmap nosuch}
    {.c itemconfigure a -start x}
    {.c itemconfigure a -extent x}
}
foreach c $cases {
    set rc [catch $c msg opts]
    puts [list $c $rc [expr {$rc ? [dict get $opts -errorcode] : {}}] $msg]
}
exit
