# The reference of the command raise. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command raise {
    area windows
    kind command
    since 1.0.0-beta.1
    synopsis {raise WINDOW ?ABOVETHIS?}
    summary {Moves a widget above its siblings in the stacking order.}
    description {
        Each container keeps its children in a stacking order. A widget higher in the order is drawn on top of a lower one where the two overlap, such as two widgets of `place` at the same position. `winfo children` gives the children from the bottom of the order to the top.

        With no ABOVETHIS, WINDOW goes to the top of the order of its siblings. With ABOVETHIS, WINDOW goes just above it. ABOVETHIS is a sibling of WINDOW or a descendant of a sibling. For a toplevel, `raise` puts it on top of the stacking order of `wm stackorder`, and ABOVETHIS has no effect.
    }
    returns {An empty string.}
    see {lower place}
    difference {Some errors of `raise` still have the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL WRONGARGS` or `TK LOOKUP WINDOW`.}
    example {
        frame .r1
        frame .r2
        frame .r3
        foreach w {.r1 .r2 .r3} { place $w -x 0 -y 0 }
        raise .r1
        winfo children .
    } {.r2 .r3 .r1}
    example {
        raise .r3 .r2
        winfo children .
    } {.r2 .r3 .r1}
    example {
        raise .r2 .r1
        winfo children .
    } {.r3 .r1 .r2}
    error {raise} {wrong # args: should be "raise window ?aboveThis?"} NONE
    error {raise .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    error {
        frame .r4
        raise .r4 .nope
    } {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
}
