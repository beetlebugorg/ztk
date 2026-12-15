# The reference of the command ztk::titlebar. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::titlebar {
    area widgets
    kind command
    since 1.0.0-beta.15
    synopsis {ztk::titlebar WINDOW}
    summary {Puts widgets in the title bar of a toplevel, as the unified toolbar of macOS.}
    description {
        The command makes a frame of the class `Titlebar` in the title bar of WINDOW at the first call, and gives its path; a second call gives the same frame. `pack`, `grid`, `place`, and `ztk::flex` work in it as in any frame. The content of the window goes up under the title bar, and the other content of WINDOW goes below the frame.

        The parts of the system keep their place: on macOS the window buttons stay at the left, and the frame starts after them. The frame has the height of the title bar of the system, or the height that its content asks for, the larger. A press on the empty part of the bar moves the window, and a double click there zooms or minimizes it as the system does. A press on a child goes to the child. `destroy` of the frame gives the title bar back to the system.

        macOS and the headless backend have it. The other platforms give the error code `ZTK TITLEBAR UNAVAILABLE`.
    }
    returns {The path of the frame, such as `.titlebar`. When a widget of that name exists, the name gets a number, such as `.titlebar2`.}
    see {wm {ztk::mac::titlebar}}
    example {
        set tb [ztk::titlebar .]
        ttk::button $tb.new -text New
        pack $tb.new -side right
        update
        list $tb [winfo manager $tb] [expr {[winfo y $tb.new] < [winfo height $tb]}]
    } {.titlebar titlebar 1}
    error {ztk::titlebar} {wrong # args: should be "ztk::titlebar window"} {TCL WRONGARGS}
    error {frame .f; ztk::titlebar .f} {".f" is not a toplevel} NONE
    error {ztk::titlebar .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
}
