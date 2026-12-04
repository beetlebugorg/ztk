# The reference of the command destroy. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command destroy {
    area windows
    kind command
    since 1.0.0-beta.1
    synopsis {destroy ?WINDOW ...?}
    summary {Deletes widgets, with each of their descendants and their widget commands.}
    description {
        Deletes each WINDOW in the order of the call. The descendants of a widget go with it, and the command of each widget is deleted. The widget leaves its geometry manager, and the layout of its container changes. A `<Destroy>` binding runs for each deleted widget.

        A name of a widget that does not exist gives no error, so a script can call `destroy` on a widget that is already gone. `destroy .` deletes the main window and ends the application.
    }
    returns {An empty string.}
    see {pack grid place}
    noerrors {A name that is not a widget, or no name, gives no error.}
    example {
        frame .a
        frame .a.b
        destroy .a
        list [winfo exists .a] [winfo exists .a.b]
    } {0 0} -note {The child goes with its parent.}
    example {
        button .ok
        destroy .ok
        info commands .ok
    } {} -note {The widget command is gone.}
    example {
        frame .c
        destroy .c .nope
        destroy .c
    } {} -note {A widget that does not exist gives no error.}
    example {
        frame .e
        frame .e.f
        bind .e <Destroy> {lappend ::gone %W}
        destroy .e
        set gone
    } .e
    example {destroy} {}
}
