# The reference of the command tk_popup. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk_popup {
    area widgets
    kind command
    since 1.0.0-beta.1
    synopsis {tk_popup MENU X Y ?ENTRY?}
    summary {Shows a menu as a popup at a point of the screen.}
    description {
        Posts the menu widget MENU with its top left corner at X Y, in the coordinates of the screen, as the menu of a right click. The script of the `-postcommand` of the menu runs first. A click on an entry invokes it and closes the menu, and a click outside the menu closes it. The command gives at once, and the menu stays open.

        A binding of `<Button-3>` usually calls it with the coordinates of the pointer, `%X` and `%Y`. On a touch screen a long press is a `<Button-3>` event, so the same binding opens the menu.

        With ENTRY, ztk passes the entry to the `post` command of the menu.

        On Windows and macOS, the menu is the popup menu of the platform. The other backends draw the menu with the widgets of ztk.
    }
    returns {An empty string.}
    difference {With ENTRY, the entry does not become active: `MENU index active` gives `none`. Tk 8.6.16 places the menu so that ENTRY is at X Y, and makes ENTRY active.}
    difference {A drawn menu after `tk_popup` gives 0 for `winfo ismapped`. In Tk 8.6.16 the posted menu gives 1.}
    difference {An X or a Y that is not an integer gives the `-errorcode` `TCL VALUE NUMBER`. Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    argument MENU {
        type window
        summary {The path of a menu widget.}
    }
    argument X {
        type integer
        summary {The left edge of the menu, in pixels from the left of the screen.}
    }
    argument Y {
        type integer
        summary {The top edge of the menu, in pixels from the top of the screen.}
    }
    argument ENTRY {
        type index
        optional
        summary {An index of an entry of the menu, for the place of the menu in Tk.}
    }
    example {
        menu .m -tearoff 0 -postcommand {set ::opened 1}
        .m add command -label Copy
        .m add command -label Paste
        tk_popup .m 100 80
        .m unpost
        set ::opened
    } 1
    example {
        frame .area -width 200 -height 100
        bind .area <Button-3> {tk_popup .m %X %Y}
        bind .area <Button-3>
    } {tk_popup .m %X %Y} -note {The usual binding of a menu of a right click.}
    error {tk_popup} {wrong # args: should be "tk_popup menu x y ?entry?"} {TCL WRONGARGS}
    error {tk_popup .nope 10 10} {invalid command name ".nope"} {TCL LOOKUP COMMAND .nope}
    error {
        button .b
        tk_popup .b 10 10
    } {bad option "post": must be cget, configure, flash, or invoke} {TCL LOOKUP INDEX option post}
    error {
        menu .m2
        tk_popup .m2 10 y
    } {expected integer but got "y"} {TCL VALUE NUMBER}
}
