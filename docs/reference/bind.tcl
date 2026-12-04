# The reference of the command bind. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command bind {
    area widgets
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

        A SEQUENCE is one or more events. Each event is `<MODIFIER-MODIFIER-TYPE-DETAIL>`, with any count of modifiers and an optional detail. A single character such as `a` is the key with that character. `<<NAME>>` is a virtual event of `event`.

        - **Types**: `ButtonPress` (or `Button`), `ButtonRelease`, `Motion`, `Enter`, `Leave`, `KeyPress` (or `Key`), `KeyRelease`, `FocusIn`, `FocusOut`, `Configure`, `Destroy`, `Map`, `Unmap`, `MouseWheel`, `TouchpadScroll`, `Activate`, `Deactivate`, and `Expose`. A scroll of a trackpad in pixels (a trackpad or a Magic Mouse on macOS, a precision touchpad of Windows, a touchpad on Wayland, or a wheel event of a browser in pixels) is `TouchpadScroll`, as in Tk 9; when no tag of the widget binds `TouchpadScroll`, it is `MouseWheel` with 120 for each 100 pixels, so a script for Tk 8.6 scrolls as before. `Visibility`, `Create`, `Reparent`, `Gravity`, `Circulate`, `Property`, and `Colormap` are valid types too, and this page does not check when they occur. A detail with no type is a button number, such as `<1>`, or a key name, such as `<a>`.
        - **Modifiers**: `Control`, `Shift`, `Lock`, `Alt`, `Meta`, `Command`, `Option`, `Mod1` to `Mod5` (`M1` to `M5`), `Button1` to `Button5` (`B1` to `B5`), `Double`, `Triple`, `Quadruple`, and `Any`. `Double` matches the second of two quick presses of the same button or key.
        - **Details**: a button number from 1 to 5 for a button event, and a key name such as `a`, `Return`, or `F9` for a key event.

        Before the script runs, each `%` field in it gets a value of the event.

        - **`%W`**: the widget of the event.
        - **`%x`**, **`%y`**: the position of the pointer in the widget. **`%X`**, **`%Y`**: the position on the screen.
        - **`%b`**: the button number. **`%D`**: the distance of a `MouseWheel` event, and for `TouchpadScroll` the pixels across and down in one number, each positive toward the start of the view: `tk::PreciseScrollDeltas %D` gives them as a list.
        - **`%K`**: the key name. **`%A`**: the text of the key. **`%N`**: the number of the key name. **`%k`**: the key code.
        - **`%s`**: the state of the modifiers. **`%t`**: the time in milliseconds. **`%T`**: the number of the event type.
        - **`%w`**, **`%h`**: the width and the height of a `Configure` event.
        - **`%d`**: the data of a virtual event. **`%#`**: the serial number. **`%E`**: 0. **`%f`**: the focus field of `Enter` and `Leave`, 0. **`%%`**: one `%`.

        A field that the event does not have gives `??`. The script runs at the global level. `break` in a script stops the bindings of the later tags for this event, and `continue` stops only the script of this tag. An error of the script goes to `bgerror`.
    }
    returns {A list of sequences, a script, or an empty string.}
    see {bindtags event focus destroy button}
    difference {The errors of `bind` have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK EVENT KEYSYM`.}
    difference {A query of a SEQUENCE that is not valid gives an error in ztk. Tk 8.6.16 gives an empty string.}
    difference {A TAG that starts with a dot and is not a widget is a valid tag in ztk. Tk 8.6.16 gives the error `bad window path name`.}
    difference {The fields `%a`, `%B`, `%c`, `%i`, `%m`, `%o`, `%p`, `%P`, `%R`, `%S`, and `%v` give their letter in ztk, such as `c` for `%c`. Tk 8.6.16 gives the value of the event or `??`.}
    difference {`%k` is 0 for a key of `event generate` in ztk. Tk 8.6.16 gives the key code of the X server.}
    difference {The list of sequences shows `Mod1` and `Meta` as `Alt`. Tk 8.6.16 keeps the name of the script.}
    difference {An empty SEQUENCE gives the error `no event type or button # or keysym`, and `<<NAME` with no `>>` gives `virtual events may not be composed`. Tk 8.6.16 gives `no events specified in binding` and `missing ">" in virtual binding`.}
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
    error {bind .f <Foo> x} {bad event type or keysym "Foo"} NONE
    error {bind .f <Button-9> x} {bad button number "9"} NONE
    error {bind .f <Key-nokey> x} {bad event type or keysym "nokey"} NONE
    error {bind .f <Key-a x} {missing ">" in binding} NONE
    error {bind .f <<A>><<B>> x} {virtual events may not be composed} NONE
}
