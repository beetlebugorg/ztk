# The reference of the command lower. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command lower {
    area windows
    kind command
    since 1.0.0-beta.1
    synopsis {lower WINDOW ?BELOWTHIS?}
    summary {Moves a widget below its siblings in the stacking order.}
    description {
        With no BELOWTHIS, WINDOW goes to the bottom of the stacking order of its siblings, and the other siblings are drawn on top of it where they overlap. With BELOWTHIS, WINDOW goes just below it. BELOWTHIS is a sibling of WINDOW or a descendant of a sibling. For a toplevel, `lower` puts it at the bottom of the stacking order of `wm stackorder`, and BELOWTHIS has no effect. `winfo children` gives the children from the bottom of the order to the top.
    }
    returns {An empty string.}
    see {raise place}
    difference {Some errors of `lower` still have the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL WRONGARGS` or `TK LOOKUP WINDOW`.}
    example {
        frame .l1
        frame .l2
        frame .l3
        foreach w {.l1 .l2 .l3} { place $w -x 0 -y 0 }
        lower .l3
        winfo children .
    } {.l3 .l1 .l2}
    example {
        lower .l2 .l1
        winfo children .
    } {.l3 .l2 .l1}
    error {lower} {wrong # args: should be "lower window ?belowThis?"} NONE
    error {lower .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    error {lower .l1 .l2 .l3} {wrong # args: should be "lower window ?belowThis?"} NONE
}
