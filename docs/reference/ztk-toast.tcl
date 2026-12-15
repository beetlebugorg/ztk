# The reference of the command ztk::toast. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::toast {
    area widgets
    kind command
    since 1.0.0-beta.2
    synopsis {ztk::toast TEXT ?-duration MS?}
    summary {Shows a short message at the bottom of the main window for a time.}
    description {
        The message is a label with the style class `toast`. It is at the bottom center of `.`. It slides in and out in 220 ms. With `ztk::animate reduce 1`, it shows and goes at once. The label goes away at the end of the time.

        With [`ztk::animate reduce 1`](commands/animate/), the message shows and goes at once. [`ztk::tooltip`](commands/tooltip/) shows a message at a widget, and the page [Dialogs](widgets/dialogs/#the-dialogs-and-ztktoast) has the other messages.

        TEXT is the message. `-duration` is the time in milliseconds that the message stays, after it slides in and before it slides out. The default is 2500.

        All platforms have it: Windows, macOS, Linux on Wayland and on X11, the web, iOS, Android, and headless. A WebAssembly app of `ztk::wasm::run` has no `ztk::toast`.
    }
    returns {The path of the label of the message, such as `.__ztk_toast1`.}
    example {
        button .save -text Save -command {ztk::toast "Saved" -duration 1500}
        pack .save -padx 20 -pady 20
        .save invoke
        winfo class [ztk::toast Done -duration 100]
    } Label
    error {ztk::toast} {wrong # args: should be "ztk::toast text ?arg ...?"} {TCL WRONGARGS}
    error {ztk::toast hi -duration x} {expected integer but got "x"} {TCL VALUE NUMBER}
    error {ztk::toast hi -duration} {value for "-duration" missing} {TK VALUE_MISSING}
    error {ztk::toast hi -foo 1} {bad option "-foo": must be -duration} {TCL LOOKUP INDEX option -foo} -note {`-duration` is the only option.}
}
