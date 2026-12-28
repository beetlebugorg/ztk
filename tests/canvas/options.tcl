# The options of the canvas and of each item type, with their defaults:
# the list of `configure` and `itemconfigure` with no option.
canvas .c
proc show {what list} {
    foreach o $list {
        # Tk on Windows gives the color of the system where Tk on X11
        # gives black, and ztk writes that black as #000000.
        set d [string map {SystemButtonText black #000000 black} [lindex $o 3]]
        puts "$what [lrange $o 0 2] [list $d]"
    }
}
# The defaults of the canvas come from the platform: only the name,
# the database name and the class.
foreach o [.c configure] { puts "canvas [lrange $o 0 2]" }
set items {
    arc {10 10 50 50}
    bitmap {10 10}
    image {10 10}
    line {10 10 50 50}
    oval {10 10 50 50}
    polygon {10 10 50 50 10 50}
    rectangle {10 10 50 50}
    text {10 10}
    window {10 10}
}
foreach {type coords} $items {
    set id [.c create $type {*}$coords]
    show $type [.c itemconfigure $id]
}
exit
