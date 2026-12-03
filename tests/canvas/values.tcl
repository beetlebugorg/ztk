# The values of item options as `itemcget` gives them back: a width or
# an angle as a double, the turns of an angle cut, and the values with
# an error in Tk.
canvas .c
proc t {name script} {
    if {[catch {uplevel 1 $script} r]} { set r "error: $r" }
    puts "$name: $r"
}
proc get {type coords opt value} {
    set i [.c create $type {*}$coords $opt $value]
    .c itemcget $i $opt
}
foreach {opt v} {-start 45 -start 400 -start -30 -extent 30 -extent 360 -extent -400 -extent 720 -extent 359.5 -width 3 -activewidth 2 -disabledwidth 4 -width 0 -dashoffset 2} {
    t "arc $opt $v" {get arc {0 0 9 9} $opt $v}
}
foreach {opt v} {-smooth 0 -smooth 1 -smooth yes -smooth no -smooth bezier -smooth raw -splinesteps 5 -splinesteps 0 -splinesteps 200 -arrowshape {1 2 3} -width 2.50 -width -2 -activewidth -1 -activewidth {} -width 1x} {
    t "line $opt $v" {get line {0 0 9 9} $opt $v}
}
foreach {opt v} {-dash {4 2} -dash .- -dash {} -dash {0 1} -dash x -dash {300 1} -dashoffset 3} {
    t "line $opt $v" {get line {0 0 9 9} $opt $v}
}
foreach {opt v} {-splinesteps 0 -splinesteps 200 -smooth 1} {
    t "polygon $opt $v" {get polygon {0 0 9 9 0 9} $opt $v}
}
foreach {opt v} {-angle 10 -angle 370 -angle -30 -width 30 -width -5 -underline 2} {
    t "text $opt $v" {get text {0 0} $opt $v}
}
foreach {opt v} {-width 30 -width -5 -height 5} {
    t "window $opt $v" {get window {0 0} $opt $v}
}
foreach {opt v} {-offset 3,4 -outlineoffset n -offset a,4 -offset 3,b -offset 3 -offset #3,4 -offset end -offset en -offset ne -offset c -offset cen -offset {} -offset 3,4,5 -offset { 3, 4} -offset ww -offset -2.6,1.5 -outlineoffset #-1,0 -stipple gray50 -stipple nope -stipple {} -activestipple gray12 -disabledstipple gray75 -outlinestipple gray25 -activeoutlinestipple questhead -disabledoutlinestipple error} {
    t "rectangle $opt $v" {get rectangle {0 0 9 9} $opt $v}
}
foreach {opt v} {-stipple gray50 -stipple bad -offset sw} {
    t "text $opt $v" {get text {0 0} $opt $v}
    t "line $opt $v" {get line {0 0 9 9} $opt $v}
}
t ids {.c find all}
t canvasx {list [.c canvasx 7.5] [.c canvasx -7.5] [.c canvasx -13 5] [.c canvasx 12 0]}
exit
