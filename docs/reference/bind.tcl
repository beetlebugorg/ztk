# The reference of the command bind. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command bind {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {bind TAG}
    synopsis {bind TAG SEQUENCE}
    synopsis {bind TAG SEQUENCE SCRIPT}
    synopsis {bind TAG SEQUENCE +SCRIPT}
    summary {Gives or sets the script that an event of a widget, a class, or another tag runs.}
    description {
        A binding connects an event sequence of a tag to a script. TAG is the name of a widget, a class such as `Button`, `all`, or any other word. Each widget has a list of tags, which `bindtags` gives: by default the widget, its class, its toplevel, and `all`. An event of the widget runs the binding of each tag of the list, in order, that has a SEQUENCE that matches.

        With TAG only, `bind` gives the sequences of TAG that have a binding. With SEQUENCE, it gives the script of that binding, or an empty string. With SCRIPT, it sets the binding and gives an empty string. A SCRIPT that starts with `+` adds its lines to the script of the binding. An empty SCRIPT deletes the binding.

        A SEQUENCE is one or more events. Each event is `<MODIFIER-MODIFIER-TYPE-DETAIL>`, with any count of modifiers and an optional detail. Dashes and spaces separate the fields, and a run of them counts as one, so `<Control- a>` and `<Double 1>` are good. A single character such as `a` is the key with that character; a control character, such as `\x7`, is an error. `<<NAME>>` is a virtual event of `event`.

        - **Types**: `ButtonPress` (or `Button`), `ButtonRelease`, `Motion`, `Enter`, `Leave`, `KeyPress` (or `Key`), `KeyRelease`, `FocusIn`, `FocusOut`, `Configure`, `Destroy`, `Map`, `Unmap`, `MouseWheel`, `TouchpadScroll`, `Activate`, `Deactivate`, and `Expose`. A scroll of a trackpad in pixels (a trackpad or a Magic Mouse on macOS, a precision touchpad of Windows, a touchpad on Wayland, or a wheel event of a browser in pixels) is `TouchpadScroll`, as in Tk 9. The first tag of the widget that binds `TouchpadScroll` or `MouseWheel` takes it, in its own form: a `MouseWheel` binding of a canvas gets it before the `TouchpadScroll` binding of the class `Canvas`. As `MouseWheel` it has 120 for each 100 pixels, so a script for Tk 8.6 scrolls and zooms as before. `Visibility`, `Create`, `Reparent`, `Gravity`, `Circulate`, `Property`, and `Colormap` are valid types too, and this page does not check when they occur. A detail with no type is a button number, such as `<1>`, or a key name, such as `<a>`.
        - **Modifiers**: `Control`, `Shift`, `Lock`, `Alt`, `Meta`, `Command`, `Option`, `Mod1` to `Mod5` (`M1` to `M5`), `Button1` to `Button5` (`B1` to `B5`), `Double`, `Triple`, `Quadruple`, `Any`, and `Extended`. `Double` matches the second of two presses of the same button or key in the same window in 500 milliseconds, and with no detail, of any button or key. A press of a key that is not a modifier ends the count of the clicks. `Alt`, `Meta`, and `Mod1` are the same modifier, and the list of sequences keeps the name of the script. `Extended` is the modifier of a key of the extended keyboard of Windows, and no event of ztk has it.
        - **Details**: a button number from 1 to 5 for a button event, and a key name of X11 such as `a`, `Return`, `F9`, or `gcedilla` for a key event.

        The list of sequences gives each event in one form: the count, then the modifiers in the order `Control`, `Shift`, `Lock`, `Meta`, `Alt`, `B1` to `B5`, `Mod1` to `Mod5`, `Extended`, then the type and the detail, such as `<Double-Alt-Button-1>`. A printable ASCII key with no modifier is the character alone, except `<Key-less>` and `<Key-space>`.

        When the patterns of more than one binding of a tag fit an event, the most specific one runs: the one with more events that name a button or a key, then the longer sequence, where `Double` counts as two events, then the one with more modifiers. Of two equal patterns, the newer binding runs.

        Before the script runs, each `%` field in it gets a value of the event.

        - **`%W`**: the widget of the event.
        - **`%x`**, **`%y`**: the position of the pointer in the widget. **`%X`**, **`%Y`**: the position on the screen.
        - **`%b`**: the button number. **`%D`**: the distance of a `MouseWheel` event, and for `TouchpadScroll` the pixels across and down in one number, each positive toward the start of the view: `tk::PreciseScrollDeltas %D` gives them as a list.
        - **`%K`**: the key name. **`%A`**: the text of the key. **`%N`**: the number of the key name. **`%k`**: the key code: on Windows the virtual key (65 for `a`), on macOS the key code that wish gives there, and else the key code of X11 (38 for `a` on a US keyboard), as Tk gives it on each platform.
        - **`%s`**: the state of the modifiers. **`%t`**: the time in milliseconds. **`%T`**: the number of the event type.
        - **`%w`**, **`%h`**: the width and the height of a `Configure` event.
        - **`%d`**: the data of a virtual event. **`%#`**: the serial number. **`%E`**: 0. **`%f`**: the focus field of `Enter` and `Leave`, 0. **`%M`**: the count of the scripts of earlier tags that ran for this event. **`%%`**: one `%`.

        A field with a space or another special character is one word with backslashes and no braces, as in Tk, so `"%d"` gives the same text in a word in double quotes. An empty field is `{}`.

        A field that the event does not have gives `??`. The script runs at the global level. `break` in a script stops the bindings of the later tags for this event, and `continue` stops only the script of this tag. An error of the script goes to `bgerror`.
    }
    returns {A list of sequences, a script, or an empty string.}
    see {bindtags event focus destroy button}
    difference {Some errors of `bind` still have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK EVENT KEYSYM`.}
    difference {A TAG that starts with a dot and is not a widget is a valid tag in ztk. Tk 8.6.16 gives the error `bad window path name`.}
    difference {The fields `%a`, `%B`, `%c`, `%m`, `%o`, and `%p` give `??` in ztk when the event has no value of `event generate` for them, and `%P` and `%v` always give their letter. Tk 8.6.16 gives the value of the event or `??`.}
    difference {The field `%D` of a virtual event gives the value of `event generate -data` in ztk. Tk 8.6.16 gives it in `%d` only, and `??` for `%D`.}
    difference {`Alt`, `Meta`, and `Mod1` are one modifier in ztk, so a binding of `<Alt-a>` and one of `<Meta-a>` both fit a press of Alt and a. Tk 8.6.16 on X11 gives Alt and Meta the modifier bits of the keys of the keyboard map.}
    example {
        frame .f -width 20 -height 20
        pack .f
        update
        bind .f <Button-1> {set ::at %W:%x:%y:%b}
        event generate .f <Button-1> -x 3 -y 4
        set at
    } {.f:3:4:1}
    example {
        bind .f <Key-a> {set ::key a}
        bind .f
    } {a <Button-1>} -note {`<Key-a>` is shown in its short form `a`.}
    example {bind .f <1>} {set ::at %W:%x:%y:%b} -note {`<1>` and `<Button-1>` are the same sequence.}
    example {
        bind .f <Key-a> {+set ::again 1}
        bind .f <Key-a>
    } "set ::key a\nset ::again 1"
    example {
        bind .f <Key-a> {}
        bind .f
    } <Button-1>
    example {
        frame .k
        bind .k <Meta---a> x
        bind .k {<Double 1>} x
        bind .k <M1-colon> x
        lsort [bind .k]
    } {<Double-Button-1> <Meta-Key-a> <Mod1-Key-colon>} -tcl 8.6 -note {Runs of dashes and spaces separate the fields, and the list keeps the names `Meta` and `Mod1`.}
    example {
        frame .k9
        bind .k9 <M1-colon> x
        bind .k9 <Button-9> y
        lsort [bind .k9]
    } {<Button-9> <Mod1-Key-:>} -tcl 9.1 -note {Tcl 9.1 mode names a printable key by its character and has the buttons 6 to 9.}
    example {
        frame .g -width 20 -height 20
        pack .g
        update
        set ::o {}
        bind .g <Button-1> {lappend ::o widget}
        bind Frame <Button-1> {lappend ::o class}
        bind all <Button-1> {lappend ::o all}
        event generate .g <Button-1>
        set o
    } {widget class all}
    example {
        set ::o {}
        bind .g <Button-1> {lappend ::o widget; break}
        event generate .g <Button-1>
        set o
    } widget -note {`break` stops the bindings of the class and of `all`.}
    example {
        bind .g <<Saved>> {set ::data %d}
        event generate .g <<Saved>> -data report.txt
        set data
    } report.txt
    example {
        bind .g <Configure> {set ::size %wx%h}
        .g configure -width 33
        update
        set size
    } 33x20
    error {bind} {wrong # args: should be "bind window ?pattern? ?command?"} {TCL WRONGARGS}
    error {bind .f <Foo> x} {bad event type or keysym "Foo"} {TK EVENT KEYSYM}
    error {bind .f <Button-9> x} {bad button number "9"} NONE -tcl 8.6
    error {bind .f <Key-nokey> x} {bad event type or keysym "nokey"} {TK EVENT KEYSYM}
    error {bind .f <Key-a x} {missing ">" in binding} NONE
    error {bind .f <<A>><<B>> x} {virtual events may not be composed} NONE
    error {bind .f {} x} {no events specified in binding} NONE
    error {bind .f <<A x} {missing ">" in virtual binding} NONE
    error {bind .f <Expose-1> x} {specified button "1" for non-button event} NONE
    error {bind .f <Expose-a> x} {specified keysym "a" for non-key event} NONE
}
